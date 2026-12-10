import Foundation
import Observation

/// Una declaración encontrada en el proyecto (función, clase, constante, tabla…).
struct ProjectSymbol: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let kind: String
    let url: URL
    let relativePath: String
    let line: Int
    /// Posición del nombre en el archivo (UTF-16), para abrir el archivo justo ahí.
    let range: NSRange
}

/// Índice de símbolos del proyecto: sirve para ir a una función o clase (⌘T) y para autocompletar con nombres del proyecto.
@MainActor
@Observable
final class ProjectIndex {
    static let shared = ProjectIndex()

    private(set) var symbols: [ProjectSymbol] = []
    private(set) var isBuilding = false
    /// Nombres únicos para autocompletar.
    @ObservationIgnored private(set) var names: [String] = []
    @ObservationIgnored private var builtRoot: URL?
    @ObservationIgnored private var builtAt = Date.distantPast
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var pending: Task<Void, Never>?

    /// Reconstruye si es otro proyecto o el índice tiene más de un minuto.
    func ensureFresh(root: URL?) {
        guard let root else { clear(); return }
        if builtRoot?.standardizedFileURL != root.standardizedFileURL || Date().timeIntervalSince(builtAt) > 60 {
            rebuild(root: root)
        }
    }

    /// Tras guardar un archivo: reconstruye pasados unos segundos (agrupa varios guardados seguidos).
    func noteSaved(root: URL?) {
        guard let root else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            self?.rebuild(root: root)
        }
    }

    func clear() {
        task?.cancel()
        symbols = []
        names = []
        builtRoot = nil
        isBuilding = false
    }

    func rebuild(root: URL) {
        task?.cancel()
        isBuilding = true
        builtRoot = root
        task = Task { [weak self] in
            let found = await Task.detached(priority: .utility) {
                ProjectIndex.scan(Workspace.enumerateFiles(root: root, limit: 20_000))
            }.value
            guard !Task.isCancelled, let self else { return }
            self.symbols = found
            var seen = Set<String>()
            var list: [String] = []
            for symbol in found where symbol.kind != "heading" && !symbol.name.contains(" ") && seen.insert(symbol.name).inserted {
                list.append(symbol.name)
                if list.count >= 8_000 { break }
            }
            self.names = list
            self.builtAt = Date()
            self.isBuilding = false
        }
    }

    // MARK: - Lectura de los archivos

    private struct Pattern {
        let kind: String
        let regex: NSRegularExpression
    }

    nonisolated private static func patterns(for language: Language) -> [Pattern] {
        func make(_ kind: String, _ pattern: String, _ options: NSRegularExpression.Options = [.anchorsMatchLines]) -> Pattern? {
            (try? NSRegularExpression(pattern: pattern, options: options)).map { Pattern(kind: kind, regex: $0) }
        }
        let list: [Pattern?]
        switch language {
        case .php:
            list = [
                make("function", #"\bfunction\s+&?\s*([A-Za-z_][A-Za-z0-9_]*)\s*\("#),
                make("class", #"^\s*(?:abstract\s+|final\s+)*(?:class|interface|trait|enum)\s+([A-Za-z_][A-Za-z0-9_]*)"#),
                make("const", #"\bconst\s+([A-Z_][A-Z0-9_]*)\s*="#),
                make("const", #"\bdefine\(\s*['"]([A-Za-z_][A-Za-z0-9_]*)['"]"#)
            ]
        case .javascript, .typescript:
            list = [
                make("function", #"\bfunction\*?\s+([A-Za-z_$][\w$]*)\s*\("#),
                make("function", #"\b(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*=\s*(?:async\s*)?(?:\([^)]*\)|[A-Za-z_$][\w$]*)\s*=>"#),
                make("class", #"\b(?:class|interface|enum)\s+([A-Za-z_$][\w$]*)"#),
                make("class", #"^\s*(?:export\s+)?type\s+([A-Za-z_$][\w$]*)\s*[=<]"#)
            ]
        case .swift:
            list = [
                make("function", #"\bfunc\s+([A-Za-z_][A-Za-z0-9_]*)"#),
                make("class", #"\b(?:class|struct|enum|protocol|actor|typealias)\s+([A-Za-z_][A-Za-z0-9_]*)"#)
            ]
        case .python:
            list = [
                make("function", #"^\s*(?:async\s+)?def\s+([A-Za-z_]\w*)"#),
                make("class", #"^\s*class\s+([A-Za-z_]\w*)"#)
            ]
        case .kotlin:
            list = [
                make("function", #"\bfun\s+(?:<[^>]*>\s*)?(?:[A-Za-z_][\w.]*\.)?([A-Za-z_]\w*)\s*\("#),
                make("class", #"\b(?:class|object|interface)\s+([A-Za-z_]\w*)"#)
            ]
        case .css:
            list = [
                make("class", #"\.([A-Za-z_][\w-]+)(?=[^{};\n]*\{)"#),
                make("variable", #"(--[A-Za-z][\w-]*)\s*:"#)
            ]
        case .sql:
            list = [make("table", #"\bcreate\s+(?:virtual\s+)?(?:table|view|index)\s+(?:if\s+not\s+exists\s+)?["`\[]?([A-Za-z_]\w*)"#, [.anchorsMatchLines, .caseInsensitive])]
        case .markdown:
            list = [make("heading", #"^#{1,6}\s+(.+?)\s*$"#)]
        default:
            list = []
        }
        return list.compactMap { $0 }
    }

    nonisolated static func scan(_ files: [QuickOpenItem]) -> [ProjectSymbol] {
        var result: [ProjectSymbol] = []
        var cache: [Language: [Pattern]] = [:]
        for file in files {
            if Task.isCancelled { break }
            let language = Language.detect(for: file.url)
            if cache[language] == nil { cache[language] = patterns(for: language) }
            guard let list = cache[language], !list.isEmpty else { continue }
            let size = (try? file.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            guard size > 0, size <= 1_000_000, let data = try? Data(contentsOf: file.url),
                  !data.prefix(4000).contains(0),
                  let text = String(data: data, encoding: .utf8) else { continue }
            let string = text as NSString
            var found: [(String, String, NSRange)] = []
            for pattern in list {
                pattern.regex.enumerateMatches(in: text, range: NSRange(location: 0, length: string.length)) { match, _, _ in
                    guard let match, match.numberOfRanges > 1 else { return }
                    let range = match.range(at: 1)
                    guard range.location != NSNotFound, range.length > 0 else { return }
                    found.append((pattern.kind, string.substring(with: range), range))
                }
            }
            guard !found.isEmpty else { continue }
            found.sort { $0.2.location < $1.2.location }
            var line = 1
            var scanned = 0
            for (kind, name, range) in found {
                while scanned < range.location {
                    let newline = string.range(of: "\n", options: .literal, range: NSRange(location: scanned, length: range.location - scanned))
                    if newline.location == NSNotFound { break }
                    line += 1
                    scanned = newline.location + 1
                }
                scanned = max(scanned, range.location)
                result.append(ProjectSymbol(name: name, kind: kind, url: file.url, relativePath: file.relativePath, line: line, range: range))
            }
            if result.count > 40_000 { break }
        }
        return result
    }
}
