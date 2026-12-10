import Foundation
import Observation

struct SearchMatch: Identifiable, Hashable {
    let id = UUID()
    let line: Int
    /// Rango de la coincidencia en el archivo (UTF-16).
    let range: NSRange
    /// Texto de la línea para mostrar (sin sangría inicial y recortado si es muy largo).
    let preview: String
    /// Rango de la coincidencia dentro de `preview` (UTF-16).
    let previewMatch: NSRange
}

struct SearchFileResult: Identifiable {
    let url: URL
    let name: String
    let relativePath: String
    let matches: [SearchMatch]
    var id: URL { url }
}

/// Búsqueda de texto en todos los archivos de la carpeta abierta.
@MainActor
@Observable
final class ProjectSearch {
    var query = ""
    var caseSensitive = false
    var useRegex = false
    /// Filtros de ruta separados por comas: «*.php, src/» (incluir) y «vendor/, *.min.js» (excluir).
    var include = ""
    var exclude = ""
    /// Texto de reemplazo (en modo regex admite $1, $2…).
    var replacement = ""
    /// Archivos que el usuario ha desmarcado: no se tocan al reemplazar.
    var excluded: Set<URL> = []

    private(set) var results: [SearchFileResult] = []
    private(set) var isSearching = false
    private(set) var totalMatches = 0
    private(set) var isTruncated = false
    private(set) var errorMessage: String?
    private(set) var hasSearched = false

    @ObservationIgnored private var task: Task<Void, Never>?

    nonisolated static let maxMatches = 5_000
    nonisolated static let maxMatchesPerFile = 300
    nonisolated static let maxFileSize = 2 * 1024 * 1024

    /// Resultados que se reemplazarían (sin los archivos desmarcados).
    var includedResults: [SearchFileResult] { results.filter { !excluded.contains($0.url) } }
    var includedMatches: Int { includedResults.reduce(0) { $0 + $1.matches.count } }

    func toggle(_ url: URL) {
        if excluded.contains(url) { excluded.remove(url) } else { excluded.insert(url) }
    }

    /// Expresión y plantilla de reemplazo según las opciones actuales (nil si la expresión no es válida).
    func replacementEngine() -> (regex: NSRegularExpression, template: String)? {
        let pattern = useRegex ? query : NSRegularExpression.escapedPattern(for: query)
        guard let regex = try? NSRegularExpression(pattern: pattern, options: caseSensitive ? [] : [.caseInsensitive]) else { return nil }
        return (regex, useRegex ? replacement : NSRegularExpression.escapedTemplate(for: replacement))
    }

    /// Cómo quedaría la línea de una coincidencia: texto antes, lo que se quita, lo que se pone y texto después.
    func replacementPreview(for match: SearchMatch) -> (before: String, old: String, new: String, after: String)? {
        guard let engine = replacementEngine(), let range = Range(match.previewMatch, in: match.preview) else { return nil }
        let line = match.preview as NSString
        let old = String(match.preview[range])
        var new = replacement
        if let found = engine.regex.firstMatch(in: match.preview, options: [], range: match.previewMatch) {
            new = engine.regex.replacementString(for: found, in: match.preview, offset: 0, template: engine.template)
        }
        return (line.substring(to: match.previewMatch.location), old, new,
                line.substring(from: match.previewMatch.location + match.previewMatch.length))
    }

    func clear() {
        task?.cancel()
        excluded = []
        results = []
        totalMatches = 0
        isTruncated = false
        errorMessage = nil
        isSearching = false
        hasSearched = false
    }

    func run(in root: URL?) {
        task?.cancel()
        let text = query
        let includeText = include, excludeText = exclude
        guard let root, !text.isEmpty else {
            clear()
            return
        }

        let pattern = useRegex ? text : NSRegularExpression.escapedPattern(for: text)
        let options: NSRegularExpression.Options = caseSensitive ? [.anchorsMatchLines] : [.anchorsMatchLines, .caseInsensitive]
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            results = []
            totalMatches = 0
            errorMessage = String(localized: "The regular expression isn’t valid")
            hasSearched = true
            return
        }

        errorMessage = nil
        isSearching = true
        excluded = []

        // La búsqueda va en segundo plano; el resultado se aplica en el hilo principal.
        task = Task { [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) {
                var files = Workspace.enumerateFiles(root: root, limit: 30_000)
                let keep = PathFilter(include: includeText, exclude: excludeText)
                if !keep.isEmpty { files = files.filter { keep.allows($0.relativePath) } }
                return ProjectSearch.search(files, regex: regex)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.results = outcome.results
            self.totalMatches = outcome.total
            self.isTruncated = outcome.truncated
            self.isSearching = false
            self.hasSearched = true
        }
    }

    nonisolated static func search(_ files: [QuickOpenItem], regex: NSRegularExpression)
        -> (results: [SearchFileResult], total: Int, truncated: Bool) {
        var results: [SearchFileResult] = []
        var total = 0

        for file in files {
            if Task.isCancelled { break }
            if total >= maxMatches { return (results, total, true) }

            let size = (try? file.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            guard size > 0, size <= maxFileSize,
                  let data = try? Data(contentsOf: file.url),
                  !data.prefix(8000).contains(0) else { continue }
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) else { continue }

            let string = text as NSString
            let found = regex.matches(in: text, options: [], range: NSRange(location: 0, length: string.length))
            guard !found.isEmpty else { continue }

            var matches: [SearchMatch] = []
            var lineNumber = 1
            var scanned = 0

            for match in found {
                let range = match.range
                guard range.length > 0 else { continue }

                // Avanzar el contador de líneas hasta la coincidencia.
                while scanned < range.location {
                    let newline = string.range(of: "\n", options: .literal, range: NSRange(location: scanned, length: range.location - scanned))
                    if newline.location == NSNotFound { break }
                    lineNumber += 1
                    scanned = newline.location + 1
                }
                scanned = max(scanned, range.location)

                let lineRange = string.lineRange(for: NSRange(location: range.location, length: 0))
                var lineText = string.substring(with: lineRange)
                while lineText.hasSuffix("\n") || lineText.hasSuffix("\r") { lineText.removeLast() }
                let lineNS = lineText as NSString

                var matchInLine = NSRange(location: range.location - lineRange.location, length: range.length)
                matchInLine.length = max(0, min(matchInLine.length, lineNS.length - matchInLine.location))

                // Quitar la sangría.
                var leading = 0
                while leading < lineNS.length, leading < matchInLine.location {
                    let character = lineNS.character(at: leading)
                    if character == 32 || character == 9 { leading += 1 } else { break }
                }
                var preview = lineNS.substring(from: leading)
                matchInLine.location -= leading

                // Recortar líneas muy largas alrededor de la coincidencia.
                let previewNS = preview as NSString
                if previewNS.length > 240 {
                    let start = max(0, matchInLine.location - 60)
                    let length = min(240, previewNS.length - start)
                    preview = (start > 0 ? "…" : "") + previewNS.substring(with: NSRange(location: start, length: length))
                    matchInLine.location = matchInLine.location - start + (start > 0 ? 1 : 0)
                    matchInLine.length = min(matchInLine.length, (preview as NSString).length - matchInLine.location)
                }

                matches.append(SearchMatch(line: lineNumber, range: range, preview: preview, previewMatch: matchInLine))
                total += 1
                if matches.count >= maxMatchesPerFile || total >= maxMatches { break }
            }

            if !matches.isEmpty {
                results.append(SearchFileResult(url: file.url, name: file.name, relativePath: file.relativePath, matches: matches))
            }
        }

        results.sort { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
        return (results, total, total >= maxMatches)
    }
}

/// Filtros de ruta para la búsqueda: patrones con * y ?, nombres de carpeta («src/») y rutas.
struct PathFilter: Sendable {
    private let includes: [String]
    private let excludes: [String]

    init(include: String, exclude: String) {
        func tokens(_ text: String) -> [String] {
            text.split(whereSeparator: { $0 == "," || $0 == "\n" })
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        includes = tokens(include)
        excludes = tokens(exclude)
    }

    var isEmpty: Bool { includes.isEmpty && excludes.isEmpty }

    func allows(_ relativePath: String) -> Bool {
        if excludes.contains(where: { Self.matches($0, relativePath) }) { return false }
        return includes.isEmpty || includes.contains(where: { Self.matches($0, relativePath) })
    }

    private static func matches(_ token: String, _ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent
        var pattern = token
        if pattern.hasPrefix("./") { pattern.removeFirst(2) }
        let isFolder = pattern.hasSuffix("/")
        if isFolder { pattern.removeLast() }
        let hasWildcard = pattern.contains("*") || pattern.contains("?")
        if !pattern.contains("/") {
            // Un nombre suelto: coincide con el archivo o con cualquier carpeta de la ruta.
            if !isFolder, fnmatch(pattern, name, 0) == 0 { return true }
            let folders = path.split(separator: "/").dropLast().map(String.init)
            return folders.contains { fnmatch(pattern, $0, 0) == 0 }
        }
        if fnmatch(pattern, path, 0) == 0 { return true }
        return !hasWildcard ? path.hasPrefix(pattern + "/") : fnmatch(pattern + "/*", path, 0) == 0
    }
}
