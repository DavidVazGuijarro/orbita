import SwiftUI
import Observation

enum GitFileStatus {
    case modified, added, untracked, deleted, renamed, conflicted

    var letter: String {
        switch self {
        case .modified: return "M"
        case .added: return "A"
        case .untracked: return "U"
        case .deleted: return "D"
        case .renamed: return "R"
        case .conflicted: return "!"
        }
    }

    var color: Color {
        switch self {
        case .modified, .renamed: return .orange
        case .added, .untracked: return .green
        case .deleted, .conflicted: return .red
        }
    }

    var title: String {
        switch self {
        case .modified: return String(localized: "Modificado")
        case .added: return String(localized: "Añadido")
        case .untracked: return String(localized: "Nuevo (sin seguimiento)")
        case .deleted: return String(localized: "Eliminado")
        case .renamed: return "Renombrado"
        case .conflicted: return String(localized: "En conflicto")
        }
    }
}

/// Cambio de una línea respecto al último commit, para las marcas del margen.
struct GitLineChange: Hashable {
    enum Kind { case added, modified, deleted }
    let kind: Kind
    /// Líneas afectadas (empezando en 1). Para `deleted`, la línea tras la que se borró.
    let lines: ClosedRange<Int>
}

/// Estado de git de la carpeta abierta.
@MainActor
@Observable
final class GitState {
    static let shared = GitState()

    private(set) var isRepository = false
    private(set) var branch: String?
    private(set) var statuses: [String: GitFileStatus] = [:]
    private(set) var changedFolders: Set<String> = []
    private(set) var changeCount = 0

    @ObservationIgnored private var task: Task<Void, Never>?

    func refresh(root: URL?) {
        task?.cancel()
        guard let root else {
            reset()
            return
        }

        // Git va en segundo plano (`which` lee el PATH del usuario y puede tardar); el resultado, en el hilo principal.
        task = Task { [weak self] in
            let snapshot = await Task.detached(priority: .utility) {
                Shell.which("git").flatMap { GitState.readSnapshot(git: $0, root: root) }
            }.value
            guard !Task.isCancelled, let self else { return }
            guard let snapshot else {
                self.reset()
                return
            }
            self.isRepository = true
            self.branch = snapshot.branch
            self.statuses = snapshot.statuses
            self.changedFolders = snapshot.folders
            self.changeCount = snapshot.statuses.count
        }
    }

    private func reset() {
        isRepository = false
        branch = nil
        statuses = [:]
        changedFolders = []
        changeCount = 0
    }

    func status(for url: URL) -> GitFileStatus? {
        statuses[url.standardizedFileURL.path(percentEncoded: false)]
    }

    func folderHasChanges(_ url: URL) -> Bool {
        changedFolders.contains(url.standardizedFileURL.path(percentEncoded: false))
    }

    // MARK: - Lectura (en segundo plano)

    private struct Snapshot {
        let branch: String?
        let statuses: [String: GitFileStatus]
        let folders: Set<String>
    }

    nonisolated private static func readSnapshot(git: String, root: URL) -> Snapshot? {
        guard let topResult = Shell.runSync(git, ["rev-parse", "--show-toplevel"], cwd: root),
              topResult.succeeded else { return nil }
        let top = topResult.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !top.isEmpty else { return nil }

        var branch = Shell.runSync(git, ["rev-parse", "--abbrev-ref", "HEAD"], cwd: root)?
            .output.trimmingCharacters(in: .whitespacesAndNewlines)
        if branch == "HEAD" {
            let short = Shell.runSync(git, ["rev-parse", "--short", "HEAD"], cwd: root)?
                .output.trimmingCharacters(in: .whitespacesAndNewlines)
            branch = short.map { "(\($0))" }
        }
        if branch?.isEmpty ?? true { branch = nil }

        var statuses: [String: GitFileStatus] = [:]
        var folders = Set<String>()
        let topURL = URL(fileURLWithPath: top, isDirectory: true).standardizedFileURL
        let topPath = topURL.path(percentEncoded: false)

        if let result = Shell.runSync(git, ["status", "--porcelain=v1", "-z", "--untracked-files=all"], cwd: root),
           result.succeeded {
            let entries = result.output.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)
            var index = 0
            while index < entries.count {
                let entry = entries[index]
                index += 1
                guard entry.count > 3 else { continue }
                let x = entry[entry.startIndex]
                let y = entry[entry.index(after: entry.startIndex)]
                let path = String(entry.dropFirst(3))

                let status: GitFileStatus
                if x == "?" { status = .untracked }
                else if x == "U" || y == "U" || (x == "A" && y == "A") || (x == "D" && y == "D") { status = .conflicted }
                else if x == "R" || x == "C" {
                    status = .renamed
                    index += 1 // la siguiente entrada es la ruta original
                }
                else if x == "A" { status = .added }
                else if x == "D" || y == "D" { status = .deleted }
                else { status = .modified }

                let absolute = topURL.appendingPathComponent(path).standardizedFileURL.path(percentEncoded: false)
                statuses[absolute] = status

                // Marcar las carpetas que contienen cambios.
                var parent = (absolute as NSString).deletingLastPathComponent
                while parent.count >= topPath.count, parent.hasPrefix(topPath) {
                    folders.insert(parent)
                    let next = (parent as NSString).deletingLastPathComponent
                    if next == parent { break }
                    parent = next
                }
            }
        }

        return Snapshot(branch: branch, statuses: statuses, folders: folders)
    }

    /// Diferencias por línea del archivo guardado respecto a HEAD.
    nonisolated static func lineChanges(for file: URL) -> [GitLineChange] {
        guard let git = Shell.which("git") else { return [] }
        let directory = file.deletingLastPathComponent()
        guard let result = Shell.runSync(git, ["diff", "--no-color", "--no-ext-diff", "--unified=0", "HEAD", "--", file.lastPathComponent], cwd: directory),
              result.succeeded else { return [] }

        var changes: [GitLineChange] = []
        let hunk = try? NSRegularExpression(pattern: #"^@@ -\d+(?:,(\d+))? \+(\d+)(?:,(\d+))? @@"#, options: [.anchorsMatchLines])
        let text = result.output as NSString
        hunk?.enumerateMatches(in: result.output, range: NSRange(location: 0, length: text.length)) { match, _, _ in
            guard let match else { return }
            func number(_ index: Int, default value: Int) -> Int {
                let range = match.range(at: index)
                guard range.location != NSNotFound else { return value }
                return Int(text.substring(with: range)) ?? value
            }
            let oldCount = number(1, default: 1)
            let newStart = number(2, default: 0)
            let newCount = number(3, default: 1)

            if newCount == 0 {
                changes.append(GitLineChange(kind: .deleted, lines: max(newStart, 1)...max(newStart, 1)))
            } else if oldCount == 0 {
                changes.append(GitLineChange(kind: .added, lines: newStart...(newStart + newCount - 1)))
            } else {
                changes.append(GitLineChange(kind: .modified, lines: newStart...(newStart + newCount - 1)))
            }
        }
        return changes
    }
}
