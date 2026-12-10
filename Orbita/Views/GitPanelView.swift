import SwiftUI
import AppKit

/// Estado y acciones del panel de control de código (git) de la barra lateral.
@MainActor
@Observable
final class GitPanelModel {
    struct Entry: Identifiable, Hashable {
        let path: String          // relativa a la raíz del repositorio
        let status: GitFileStatus
        var id: String { path }
        var name: String { (path as NSString).lastPathComponent }
        var folder: String { (path as NSString).deletingLastPathComponent }
    }
    struct Commit: Identifiable {
        let hash: String, subject: String, author: String, when: String
        var id: String { hash }
    }

    struct Stash: Identifiable {
        let ref: String, subject: String
        var id: String { ref }
    }

    private(set) var stashes: [Stash] = []
    private(set) var staged: [Entry] = []
    private(set) var changes: [Entry] = []
    private(set) var branches: [String] = []
    private(set) var branch = ""
    private(set) var history: [Commit] = []
    private(set) var ahead = 0
    private(set) var behind = 0
    private(set) var isRepository = true
    private(set) var isBusy = false
    var errorText: String?
    var message = ""
    private(set) var top: URL?

    @ObservationIgnored private var root: URL?
    @ObservationIgnored private var gitPath: String?

    func refresh(root: URL?) async {
        self.root = root
        guard let root else { isRepository = false; return }
        let snapshot = await Task.detached(priority: .utility) { () -> Snapshot? in
            guard let git = Shell.which("git") else { return nil }
            return Self.read(git: git, root: root)
        }.value
        guard let snapshot else { isRepository = false; staged = []; changes = []; return }
        isRepository = true
        gitPath = snapshot.git
        top = snapshot.top
        staged = snapshot.staged
        changes = snapshot.changes
        branches = snapshot.branches
        branch = snapshot.branch
        history = snapshot.history
        stashes = snapshot.stashes
        ahead = snapshot.ahead
        behind = snapshot.behind
    }

    func url(for entry: Entry) -> URL? { top?.appendingPathComponent(entry.path) }

    // MARK: - Acciones

    func stage(_ paths: [String]) async { await run([["add", "--"] + paths]) }

    func unstage(_ paths: [String]) async {
        // Sin ningún commit todavía `restore --staged` no funciona: se quita del índice.
        await run([["restore", "--staged", "--"] + paths], fallback: [["rm", "--cached", "-q", "--"] + paths])
    }

    func discard(_ entry: Entry) async {
        if entry.status == .untracked { return }
        await run([["restore", "--", entry.path]])
    }

    func commit() async {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !staged.isEmpty else { return }
        if await run([["commit", "-F", "-"]], input: text) { message = "" }
    }

    func push() async { await run([["push"]]) }
    func pull() async { await run([["pull", "--ff-only"]]) }
    func switchBranch(_ name: String) async { if name != branch { await run([["switch", name]]) } }
    func createBranch(_ name: String) async { await run([["switch", "-c", name]]) }
    func merge(_ name: String) async { await run([["merge", "--no-edit", name]]) }
    func deleteBranch(_ name: String) async { await run([["branch", "-d", name]]) }

    func stashPush(_ message: String) async {
        var args = ["stash", "push", "--include-untracked"]
        if !message.isEmpty { args += ["-m", message] }
        await run([args])
    }
    func stashApply(_ ref: String) async { await run([["stash", "pop", ref]]) }
    func stashDrop(_ ref: String) async { await run([["stash", "drop", ref]]) }

    /// Resuelve un conflicto quedándose con la versión propia («ours») o la ajena («theirs») y lo prepara.
    func resolve(_ entry: Entry, keepMine: Bool) async {
        await run([["checkout", keepMine ? "--ours" : "--theirs", "--", entry.path], ["add", "--", entry.path]])
    }

    /// Autor y fecha de cada línea del archivo (git blame).
    func blame(_ entry: Entry) async -> String {
        guard let git = gitPath, let top else { return "" }
        let path = entry.path
        return await Task.detached(priority: .userInitiated) { () -> String in
            guard let result = Shell.runSync(git, ["blame", "--date=short", "-w", "--", path], cwd: top) else { return "" }
            if !result.succeeded { return result.error.isEmpty ? result.output : result.error }
            return String(result.output.prefix(300_000))
        }.value
    }

    /// Ejecuta una o varias órdenes de git; si una falla, prueba `fallback` y, si tampoco, muestra el error.
    @discardableResult
    private func run(_ commands: [[String]], fallback: [[String]]? = nil, input: String? = nil) async -> Bool {
        guard let git = gitPath, let top else { return false }
        isBusy = true
        errorText = nil
        let failure: String? = await Task.detached(priority: .userInitiated) { () -> String? in
            func execute(_ list: [[String]]) -> String? {
                for args in list {
                    guard let result = Shell.runSync(git, args, cwd: top, input: input.map { Data($0.utf8) }) else { return "git" }
                    if !result.succeeded {
                        let detail = result.error.isEmpty ? result.output : result.error
                        return String(detail.trimmingCharacters(in: .whitespacesAndNewlines).prefix(400))
                    }
                }
                return nil
            }
            if let error = execute(commands) {
                if let fallback, execute(fallback) == nil { return nil }
                return error
            }
            return nil
        }.value
        isBusy = false
        errorText = failure
        GitState.shared.refresh(root: root)
        await refresh(root: root)
        return failure == nil
    }

    // MARK: - Lectura (en segundo plano)

    private struct Snapshot {
        let git: String, top: URL
        let staged: [Entry], changes: [Entry]
        let branches: [String], branch: String
        let history: [Commit]
        let stashes: [Stash]
        let ahead: Int, behind: Int
    }

    nonisolated private static func read(git: String, root: URL) -> Snapshot? {
        func out(_ args: [String]) -> String? {
            guard let r = Shell.runSync(git, args, cwd: root), r.succeeded else { return nil }
            return r.output
        }
        guard let topText = out(["rev-parse", "--show-toplevel"])?.trimmingCharacters(in: .whitespacesAndNewlines), !topText.isEmpty else { return nil }
        let top = URL(fileURLWithPath: topText, isDirectory: true)

        var staged: [Entry] = [], changes: [Entry] = []
        if let raw = out(["status", "--porcelain=v1", "-z", "--untracked-files=all"]) {
            let parts = raw.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)
            var i = 0
            while i < parts.count {
                let item = parts[i]; i += 1
                guard item.count > 3 else { continue }
                let x = item[item.startIndex], y = item[item.index(after: item.startIndex)]
                let path = String(item.dropFirst(3))
                if x == "R" || x == "C" { i += 1 }
                func status(_ c: Character) -> GitFileStatus {
                    switch c {
                    case "A": return .added
                    case "D": return .deleted
                    case "R", "C": return .renamed
                    case "U": return .conflicted
                    case "?": return .untracked
                    default: return .modified
                    }
                }
                if x == "?" { changes.append(Entry(path: path, status: .untracked)); continue }
                if x == "U" || y == "U" { changes.append(Entry(path: path, status: .conflicted)); continue }
                if x != " " { staged.append(Entry(path: path, status: status(x))) }
                if y != " " { changes.append(Entry(path: path, status: status(y))) }
            }
        }
        let sorter: (Entry, Entry) -> Bool = { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        staged.sort(by: sorter); changes.sort(by: sorter)

        let current = out(["rev-parse", "--abbrev-ref", "HEAD"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let names = (out(["for-each-ref", "--format=%(refname:short)", "refs/heads"]) ?? "")
            .split(separator: "\n").map(String.init)

        var history: [Commit] = []
        if let log = out(["log", "-40", "--pretty=format:%h%x1f%s%x1f%an%x1f%ar%x1e"]) {
            for record in log.split(separator: "\u{1e}", omittingEmptySubsequences: true) {
                let f = record.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\u{1f}")
                if f.count == 4 { history.append(Commit(hash: f[0], subject: f[1], author: f[2], when: f[3])) }
            }
        }

        var stashes: [Stash] = []
        if let list = out(["stash", "list", "--format=%gd%x1f%s%x1e"]) {
            for record in list.split(separator: "\u{1e}", omittingEmptySubsequences: true) {
                let f = record.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\u{1f}")
                if f.count == 2 { stashes.append(Stash(ref: f[0], subject: f[1])) }
            }
        }

        var behind = 0, ahead = 0
        if let counts = out(["rev-list", "--left-right", "--count", "@{u}...HEAD"]) {
            let n = counts.split(whereSeparator: { $0 == "\t" || $0 == " " || $0 == "\n" }).compactMap { Int($0) }
            if n.count == 2 { behind = n[0]; ahead = n[1] }
        }
        return Snapshot(git: git, top: top, staged: staged, changes: changes, branches: names,
                        branch: current == "HEAD" ? "(HEAD)" : current, history: history, stashes: stashes, ahead: ahead, behind: behind)
    }
}

/// Pestaña «Control de código» de la barra lateral: cambios, preparación, commit, ramas e historial.
struct GitPanelView: View {
    let workspace: Workspace
    @State private var model = GitPanelModel()
    @State private var showHistory = false
    @State private var blameEntry: GitPanelModel.Entry?
    @State private var blameText = ""

    var body: some View {
        VStack(spacing: 0) {
            if !model.isRepository {
                Text("This folder isn’t a git repository.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                header
                Divider()
                List {
                    if model.staged.isEmpty && model.changes.isEmpty {
                        Text("No changes to commit.").foregroundStyle(.secondary)
                    }
                    if !model.staged.isEmpty {
                        Section {
                            ForEach(model.staged) { row($0, staged: true) }
                        } header: {
                            sectionHeader(String(localized: "Staged Changes"), count: model.staged.count,
                                          action: String(localized: "Unstage All"), symbol: "minus") {
                                Task { await model.unstage(model.staged.map(\.path)) }
                            }
                        }
                    }
                    if !model.changes.isEmpty {
                        Section {
                            ForEach(model.changes) { row($0, staged: false) }
                        } header: {
                            sectionHeader(String(localized: "Changes"), count: model.changes.count,
                                          action: String(localized: "Stage All"), symbol: "plus") {
                                Task { await model.stage(model.changes.map(\.path)) }
                            }
                        }
                    }
                    if !model.stashes.isEmpty {
                        Section {
                            ForEach(model.stashes) { stash in
                                HStack(spacing: 6) {
                                    Image(systemName: "tray.full").foregroundStyle(.secondary)
                                    Text(stash.subject).lineLimit(1)
                                    Spacer(minLength: 2)
                                    Button { Task { await model.stashApply(stash.ref) } } label: { Image(systemName: "arrow.uturn.up") }
                                        .buttonStyle(.borderless).help("Apply and remove this stash")
                                    Button { Task { await model.stashDrop(stash.ref) } } label: { Image(systemName: "trash") }
                                        .buttonStyle(.borderless).help("Drop this stash")
                                }
                                .font(.system(size: 12))
                            }
                        } header: {
                            Text("Stashes")
                        }
                    }
                    Section {
                        if showHistory {
                            ForEach(model.history) { commit in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(commit.subject).lineLimit(1)
                                    Text("\(commit.hash) · \(commit.author) · \(commit.when)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .help(commit.subject)
                            }
                        }
                    } header: {
                        Button {
                            showHistory.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: showHistory ? "chevron.down" : "chevron.right").frame(width: 10)
                                Text("History")
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listStyle(.sidebar)
                commitBox
            }
        }
        .sheet(item: $blameEntry) { entry in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(entry.path).font(.headline).lineLimit(1).truncationMode(.head)
                    Spacer()
                    Button("Close") { blameEntry = nil }.keyboardShortcut(.cancelAction)
                }
                if blameText.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView([.vertical, .horizontal]) {
                        Text(blameText)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(14)
            .frame(minWidth: 760, minHeight: 460)
        }
        .task(id: workspace.rootURL) { await model.refresh(root: workspace.rootURL) }
        .onChange(of: GitState.shared.changeCount) { _, _ in Task { await model.refresh(root: workspace.rootURL) } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refresh(root: workspace.rootURL) }
        }
    }

    // MARK: - Piezas

    private var header: some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(model.branches, id: \.self) { name in
                    Button(name) { Task { await model.switchBranch(name) } }
                }
                Divider()
                Button("New Branch…") {
                    if let name = Self.promptName(), !name.isEmpty { Task { await model.createBranch(name) } }
                }
                let others = model.branches.filter { $0 != model.branch }
                if !others.isEmpty {
                    Menu("Merge into Current Branch") {
                        ForEach(others, id: \.self) { name in Button(name) { Task { await model.merge(name) } } }
                    }
                    Menu("Delete Branch") {
                        ForEach(others, id: \.self) { name in Button(name) { confirmDeleteBranch(name) } }
                    }
                }
                Divider()
                Button("Stash Changes…") {
                    if let text = Self.promptText(title: String(localized: "Stash Changes"), placeholder: String(localized: "Name (optional)"), action: String(localized: "Stash")) {
                        Task { await model.stashPush(text) }
                    }
                }
                .disabled(model.staged.isEmpty && model.changes.isEmpty)
            } label: {
                Label(model.branch.isEmpty ? "—" : model.branch, systemImage: "arrow.triangle.branch")
                    .lineLimit(1)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Spacer()
            if model.isBusy { ProgressView().controlSize(.small) }
            Button { Task { await model.pull() } } label: {
                HStack(spacing: 2) {
                    Image(systemName: "arrow.down")
                    if model.behind > 0 { Text(verbatim: "\(model.behind)") }
                }
            }
            .help("Pull")
            Button { Task { await model.push() } } label: {
                HStack(spacing: 2) {
                    Image(systemName: "arrow.up")
                    if model.ahead > 0 { Text(verbatim: "\(model.ahead)") }
                }
            }
            .help("Push")
            Button { Task { await model.refresh(root: workspace.rootURL) } } label: { Image(systemName: "arrow.clockwise") }
                .help("Refresh")
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private func sectionHeader(_ title: String, count: Int, action: String, symbol: String, perform: @escaping () -> Void) -> some View {
        HStack {
            Text("\(title) (\(count))")
            Spacer()
            Button(action: perform) { Image(systemName: symbol) }
                .buttonStyle(.borderless)
                .help(action)
        }
    }

    private func row(_ entry: GitPanelModel.Entry, staged: Bool) -> some View {
        HStack(spacing: 6) {
            Text(entry.status.letter)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(entry.status.color)
                .frame(width: 12)
            Text(entry.name).lineLimit(1)
            if !entry.folder.isEmpty {
                Text(entry.folder).font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
            }
            Spacer(minLength: 2)
            if entry.status == .conflicted {
                Button("Mine") { Task { await model.resolve(entry, keepMine: true) } }
                    .help("Resolve the conflict keeping your version")
                Button("Theirs") { Task { await model.resolve(entry, keepMine: false) } }
                    .help("Resolve the conflict keeping the incoming version")
            }
            if !staged, entry.status != .untracked, entry.status != .added {
                Button { confirmDiscard(entry) } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(.borderless)
                    .help("Discard Changes")
            }
            Button {
                Task { if staged { await model.unstage([entry.path]) } else { await model.stage([entry.path]) } }
            } label: { Image(systemName: staged ? "minus" : "plus") }
                .buttonStyle(.borderless)
                .help(staged ? "Unstage" : "Stage")
        }
        .font(.system(size: 12))
        .contentShape(Rectangle())
        .onTapGesture { open(entry) }
        .contextMenu {
            if entry.status != .untracked, entry.status != .added {
                Button("Blame (Who Changed What)") {
                    blameEntry = entry
                    blameText = ""
                    Task { blameText = await model.blame(entry) }
                }
            }
        }
    }

    private func confirmDeleteBranch(_ name: String) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Delete the branch “\(name)”?")
        alert.informativeText = String(localized: "Git only deletes it if it has already been merged.")
        alert.addButton(withTitle: String(localized: "Delete Branch"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn { Task { await model.deleteBranch(name) } }
    }

    private static func promptText(title: String, placeholder: String, action: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: String(localized: "Cancel"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = placeholder
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) : nil
    }

    private var commitBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let error = model.errorText {
                Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled).lineLimit(6)
            }
            TextField("Commit message", text: $model.message, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...5)
            Button {
                Task { await model.commit() }
            } label: {
                Text("Commit").frame(maxWidth: .infinity)
            }
            .disabled(model.staged.isEmpty || model.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isBusy)
        }
        .controlSize(.small)
        .padding(10)
    }

    // MARK: - Acciones

    /// Abre el archivo y, si tiene versión anterior, su comparación con el último commit.
    private func open(_ entry: GitPanelModel.Entry) {
        guard entry.status != .deleted, let url = model.url(for: entry) else { return }
        workspace.openFile(url)
        guard entry.status != .untracked, entry.status != .added else { return }
        Task { @MainActor in workspace.compareWithGitHead() }
    }

    private func confirmDiscard(_ entry: GitPanelModel.Entry) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Discard the changes in “\(entry.name)”?")
        alert.informativeText = String(localized: "The file goes back to its last committed version. This can’t be undone.")
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(localized: "Discard Changes"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            await model.discard(entry)
            // Si estaba abierto, se vuelve a leer del disco.
            if let url = model.url(for: entry) { workspace.reloadIfOpen(url) }
        }
    }

    private static func promptName() -> String? {
        let alert = NSAlert()
        alert.messageText = String(localized: "New Branch")
        alert.informativeText = String(localized: "Name of the new branch, created from the current one.")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Create"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "-")
    }
}
