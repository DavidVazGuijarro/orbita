import SwiftUI
import AppKit
import Observation

@MainActor
@Observable
final class Workspace {
    static let shared = Workspace()

    private(set) var rootURL: URL?
    private(set) var rootNode: FileNode?
    /// Proyectos abiertos en el selector de la barra lateral. El activo es rootURL.
    var openProjects: [URL] = []
    /// Pestañas de los proyectos no activos, en memoria (con sus cambios sin guardar y su deshacer).
    @ObservationIgnored var parkedProjects: [String: ParkedProject] = [:]
    var documents: [EditorDocument] = []
    var selectedDocumentID: EditorDocument.ID?
    var sidebarSelection: URL?
    /// Carpetas desplegadas en el árbol (se conservan al refrescar).
    var expandedFolders: Set<String> = []
    var showQuickOpen = false
    var sidebarMode: SidebarMode = .files
    /// Se incrementa para pedir el foco en el campo de búsqueda del proyecto.
    var searchFocusRequest = 0
    let search = ProjectSearch()
    var showTerminal = false
    var showPreview = false
    var showCommandPalette = false
    var showDeploySettings = false
    var showDeployChanges = false
    var showSymbolSearch = false
    var showCommit = false
    var showHTTPResponse = false
    var httpResponse: HTTPResponseInfo?
    var showRemoteFiles = false
    /// Archivos fijados (por ruta): se muestran primero, compactos y sin botón de cerrar.
    var pinnedPaths: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "orbita.pinnedTabs") ?? [])
    /// Últimas pestañas cerradas, para reabrirlas con ⇧⌘T.
    @ObservationIgnored var closedTabs: [URL] = []
    /// Documentos abiertos desde el servidor: al guardar se suben de nuevo a su ruta.
    var remoteDocuments: [EditorDocument.ID: RemoteInfo] = [:]
    /// Mensaje temporal en la barra de estado (despliegue, formateo…).
    var statusMessage: String?
    /// Se incrementa al guardar para recargar la vista previa.
    var previewReloadToken = 0
    var terminalGeneration = 0
    /// Documento del panel derecho (editor dividido); nil = sin dividir.
    var splitDocumentID: EditorDocument.ID?
    /// Comparación en curso (ventana «Comparar»).
    var compareSession: CompareSession?
    /// Se incrementa para pedir que se abra la ventana de comparación.
    var compareRequest = 0
    /// Se incrementa para abrir la ventana de licencia al tocar una función Pro bloqueada.
    var licenseRequest = 0
    /// Archivo marcado en el árbol para compararlo con otro.
    var compareMark: URL?
    /// Contenido original de los archivos tocados por el último «Replace All» del proyecto (para deshacerlo entero).
    var lastProjectReplace: [URL: Data]?
    let terminals = TerminalTabs()
    /// Terminal de la pestaña activa.
    var terminal: TerminalSession { terminals.active }
    @ObservationIgnored var statusClearTask: Task<Void, Never>?
    @ObservationIgnored var gutterTasks: [EditorDocument.ID: Task<Void, Never>] = [:]
    var fontSize: CGFloat { AppSettings.shared.fontSize }
    var wrapsLines: Bool { AppSettings.shared.wrapsLines }

    enum SidebarMode: String, CaseIterable, Identifiable {
        case files, search, git
        var id: String { rawValue }
    }

    static let defaultFontSize: CGFloat = AppSettings.defaultFontSize
    private let lastFolderKey = "lastFolderPath"
    private let openFilesKey = "sessionOpenFiles"
    private let selectedFileKey = "sessionSelectedFile"
    private let openProjectsKey = "openProjects"
    private let projectTabsKey = "projectTabs"
    private let projectSelectedTabKey = "projectSelectedTab"
    private let cursorsKey = "sessionCursors"
    @ObservationIgnored private var isRestoringSession = false

    struct ParkedProject {
        let documents: [EditorDocument]
        let selectedID: EditorDocument.ID?
        let splitID: EditorDocument.ID?
        let sidebarSelection: URL?
    }

    init() {
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveCursorPositions() }
        }
        let settings = AppSettings.shared
        if settings.reopenLastFolder, let path = UserDefaults.standard.string(forKey: lastFolderKey) {
            #if ORBITA_STORE
            ProjectAccess.resume(path)
            #endif
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                openProjects = (UserDefaults.standard.stringArray(forKey: openProjectsKey) ?? []).compactMap { saved in
                    #if ORBITA_STORE
                    ProjectAccess.resume(saved)
                    #endif
                    var savedIsDir: ObjCBool = false
                    guard FileManager.default.fileExists(atPath: saved, isDirectory: &savedIsDir), savedIsDir.boolValue else { return nil }
                    return URL(fileURLWithPath: saved, isDirectory: true)
                }
                setRoot(URL(fileURLWithPath: path, isDirectory: true))
                if settings.restoreTabs { restoreSession() }
            }
        }
    }

    // MARK: - Sesión (pestañas abiertas)

    /// Guarda dónde estaba el cursor en cada pestaña abierta (se vuelve a esa posición al restaurar la sesión).
    func saveCursorPositions() {
        var saved = UserDefaults.standard.dictionary(forKey: cursorsKey) as? [String: Int] ?? [:]
        for document in documents {
            guard document.unsupportedReason == nil, let path = document.url?.path(percentEncoded: false),
                  let controller = document.existingController else { continue }
            saved[path] = controller.textView.selectedRange().location
        }
        if saved.count > 400 { for key in saved.keys.prefix(saved.count - 400) { saved.removeValue(forKey: key) } }
        UserDefaults.standard.set(saved, forKey: cursorsKey)
    }

    private func restoreCursor(for document: EditorDocument) {
        guard document.unsupportedReason == nil, let path = document.url?.path(percentEncoded: false),
              let saved = (UserDefaults.standard.dictionary(forKey: cursorsKey) as? [String: Int])?[path], saved > 0 else { return }
        let controller = document.editorController(options: AppSettings.shared.editorOptions)
        let length = (controller.textView.string as NSString).length
        controller.reveal(NSRange(location: min(saved, length), length: 0))
    }

    private func restoreSession() {
        isRestoringSession = true
        defer { isRestoringSession = false }
        for path in UserDefaults.standard.stringArray(forKey: openFilesKey) ?? [] {
            openFile(URL(fileURLWithPath: path))
            if let document = documents.last(where: { $0.url?.path(percentEncoded: false) == path }) { restoreCursor(for: document) }
        }
        if let selectedPath = UserDefaults.standard.string(forKey: selectedFileKey),
           let document = documents.first(where: { $0.url?.path(percentEncoded: false) == selectedPath }) {
            select(document)
        }
    }

    private func persistSession() {
        guard !isRestoringSession else { return }
        saveCursorPositions()
        let paths = documents.compactMap { $0.url?.path(percentEncoded: false) }
        UserDefaults.standard.set(paths, forKey: openFilesKey)
        UserDefaults.standard.set(selectedDocument?.url?.path(percentEncoded: false), forKey: selectedFileKey)
        if let rootURL {
            let key = Workspace.projectKey(rootURL)
            var tabs = UserDefaults.standard.dictionary(forKey: projectTabsKey) as? [String: [String]] ?? [:]
            var selected = UserDefaults.standard.dictionary(forKey: projectSelectedTabKey) as? [String: String] ?? [:]
            tabs[key] = paths
            selected[key] = selectedDocument?.url?.path(percentEncoded: false)
            UserDefaults.standard.set(tabs, forKey: projectTabsKey)
            UserDefaults.standard.set(selected, forKey: projectSelectedTabKey)
        }
    }

    // MARK: - Estado derivado

    var selectedDocument: EditorDocument? {
        guard let selectedDocumentID else { return nil }
        return documents.first { $0.id == selectedDocumentID }
    }

    var windowTitle: String {
        selectedDocument?.displayName ?? rootURL?.lastPathComponent ?? OrbitaLicense.appName
    }

    /// Editor activo: el del panel derecho si tiene el foco; si no, el de la pestaña activa.
    var activeEditor: EditorController? {
        if let split = splitDocument?.existingController, split.isMirrorFocused {
            return split
        }
        return selectedDocument?.existingController
    }

    var splitDocument: EditorDocument? {
        guard let splitDocumentID else { return nil }
        return documents.first { $0.id == splitDocumentID }
    }

    func toggleSplit() {
        if splitDocumentID != nil {
            splitDocumentID = nil
        } else if let selectedDocument, selectedDocument.unsupportedReason == nil {
            splitDocumentID = selectedDocument.id
        } else {
            NSSound.beep()
        }
    }

    var windowSubtitle: String {
        guard selectedDocument != nil, let rootURL else { return "" }
        return rootURL.lastPathComponent
    }

    // MARK: - Carpetas

    func openFolderPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Open")
        panel.message = String(localized: "Choose the project folder")
        if panel.runModal() == .OK, let url = panel.url {
            #if ORBITA_STORE
            ProjectAccess.remember(url)
            #endif
            openFolder(url)
        }
    }

    /// Abre una carpeta como proyecto o cambia a ella si ya está abierta.
    /// Las pestañas del proyecto anterior se guardan, sin cerrarlas, para cuando se vuelva a él.
    func openFolder(_ url: URL) {
        if let rootURL, Workspace.projectKey(rootURL) == Workspace.projectKey(url) { return }
        let alreadyOpen = openProjects.contains { Workspace.projectKey($0) == Workspace.projectKey(url) }
        let license = OrbitaLicense.shared
        if !alreadyOpen, openProjects.count >= license.projectLimit, let rootURL {
            if license.projectLimit > 1 {
                license.requestUpgrade(for: license.tier == .free ? .supporter : .pro)
                return
            }
            // Free: un proyecto a la vez. La carpeta nueva sustituye a la actual.
            guard confirmCloseAll() else { return }
            let key = Workspace.projectKey(rootURL)
            openProjects.removeAll { Workspace.projectKey($0) == key }
            saveOpenProjects()
            splitDocumentID = nil
            documents.removeAll()
            selectedDocumentID = nil
            sidebarSelection = nil
            compareMark = nil
            search.clear()
        } else {
            parkCurrentProject()
        }
        setRoot(url)
        restoreProjectTabs(url)
        persistSession()
    }

    static func projectKey(_ url: URL) -> String {
        var path = url.standardizedFileURL.path(percentEncoded: false)
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }

    private func parkCurrentProject() {
        guard let rootURL else { return }
        parkedProjects[Workspace.projectKey(rootURL)] = ParkedProject(
            documents: documents, selectedID: selectedDocumentID,
            splitID: splitDocumentID, sidebarSelection: sidebarSelection)
        splitDocumentID = nil
        documents.removeAll()
        selectedDocumentID = nil
        sidebarSelection = nil
        compareMark = nil
        search.clear()
    }

    private func restoreProjectTabs(_ url: URL) {
        let key = Workspace.projectKey(url)
        if let parked = parkedProjects.removeValue(forKey: key) {
            documents = parked.documents
            splitDocumentID = parked.splitID
            reloadExternalChanges()
            if let document = documents.first(where: { $0.id == parked.selectedID }) ?? documents.first {
                select(document)
            }
            sidebarSelection = parked.sidebarSelection
            return
        }
        guard AppSettings.shared.restoreTabs,
              let paths = (UserDefaults.standard.dictionary(forKey: projectTabsKey) as? [String: [String]])?[key]
        else { return }
        isRestoringSession = true
        for path in paths {
            openFile(URL(fileURLWithPath: path))
            if let document = documents.last(where: { $0.url?.path(percentEncoded: false) == path }) { restoreCursor(for: document) }
        }
        isRestoringSession = false
        if let selectedPath = (UserDefaults.standard.dictionary(forKey: projectSelectedTabKey) as? [String: String])?[key],
           let document = documents.first(where: { $0.url?.path(percentEncoded: false) == selectedPath }) {
            select(document)
        }
    }

    /// Cierra un proyecto del selector. Si tiene cambios sin guardar, se pasa a él para preguntar.
    func closeProject(_ url: URL) {
        let key = Workspace.projectKey(url)
        if let rootURL, Workspace.projectKey(rootURL) != key {
            if parkedProjects[key]?.documents.contains(where: \.isDirty) == true {
                openFolder(url)
            } else {
                parkedProjects[key] = nil
                openProjects.removeAll { Workspace.projectKey($0) == key }
                saveOpenProjects()
                return
            }
        }
        guard confirmCloseAll() else { return }
        let index = openProjects.firstIndex { Workspace.projectKey($0) == key } ?? 0
        openProjects.removeAll { Workspace.projectKey($0) == key }
        saveOpenProjects()
        splitDocumentID = nil
        documents.removeAll()
        selectedDocumentID = nil
        sidebarSelection = nil
        compareMark = nil
        search.clear()
        UploadOnSave.shared.stop()
        PHPServer.shared.stop()
        rootURL = nil
        rootNode = nil
        UserDefaults.standard.removeObject(forKey: lastFolderKey)
        GitState.shared.refresh(root: nil)
        if !openProjects.isEmpty {
            openFolder(openProjects[min(index, openProjects.count - 1)])
        } else {
            persistSession()
        }
    }

    /// true si Pro está desbloqueado; si no, abre la ventana de licencia.
    func requirePro() -> Bool {
        if OrbitaLicense.shared.unlocked { return true }
        licenseRequest += 1
        return false
    }

    /// Permite añadir otro proyecto según el límite del nivel actual.
    func requireProjectSlot() -> Bool {
        let license = OrbitaLicense.shared
        if license.canAddProject { return true }
        license.requestUpgrade(for: license.tier == .free ? .supporter : .pro)
        return false
    }

    func closeCurrentProject() {
        guard let rootURL else { NSSound.beep(); return }
        closeProject(rootURL)
    }

    func projectHasUnsavedChanges(_ url: URL) -> Bool {
        if let rootURL, Workspace.projectKey(rootURL) == Workspace.projectKey(url) {
            return documents.contains(where: \.isDirty)
        }
        return parkedProjects[Workspace.projectKey(url)]?.documents.contains(where: \.isDirty) ?? false
    }

    /// Al salir: pregunta por los cambios sin guardar de todos los proyectos, no solo del activo.
    func confirmQuit() -> Bool {
        guard confirmCloseAll() else { return false }
        let original = rootURL
        // Materialize the keys because openFolder mutates parkedProjects while we iterate.
        let pending = Array(parkedProjects.filter { $0.value.documents.contains(where: \.isDirty) }.keys)
        for key in pending {
            openFolder(URL(fileURLWithPath: key, isDirectory: true))
            guard confirmCloseAll() else { return false }
        }
        if let original { openFolder(original) }
        return true
    }

    private func saveOpenProjects() {
        UserDefaults.standard.set(openProjects.map { Workspace.projectKey($0) }, forKey: openProjectsKey)
    }

    private func setRoot(_ url: URL) {
        UploadOnSave.shared.stop()
        rootURL = url
        rootNode = FileNode(url: url, isDirectory: true)
        if !openProjects.contains(where: { Workspace.projectKey($0) == Workspace.projectKey(url) }) {
            openProjects.append(url)
            saveOpenProjects()
        }
        UserDefaults.standard.set(url.path(percentEncoded: false), forKey: lastFolderKey)
        AppSettings.shared.noteRecentFolder(url)
        GitState.shared.refresh(root: url)
        ProjectIndex.shared.rebuild(root: url)
        PHPServer.shared.stop()
        terminal.changeDirectory(to: url)
    }

    func refreshTree() {
        guard let rootURL else { return }
        rootNode = FileNode(url: rootURL, isDirectory: true)
        GitState.shared.refresh(root: rootURL)
    }

    // MARK: - Archivos

    func openFilePanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Open")
        if let rootURL { panel.directoryURL = rootURL }
        if panel.runModal() == .OK {
            for url in panel.urls {
                #if ORBITA_STORE
                ProjectAccess.remember(url)
                #endif
                openFile(url)
            }
        }
    }

    func openFile(_ url: URL, reveal range: NSRange? = nil) {
        #if ORBITA_STORE
        ProjectAccess.resume(url.standardizedFileURL.path)
        #endif
        let target = url.standardizedFileURL
        if let existing = documents.first(where: { $0.url?.standardizedFileURL == target }) {
            select(existing)
            if let range { revealRange(range, in: existing) }
            return
        }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: target.path(percentEncoded: false), isDirectory: &isDir),
              !isDir.boolValue else { return }

        let document = EditorDocument.load(from: url)
        if let current = selectedDocument,
           let index = documents.firstIndex(where: { $0.id == current.id }) {
            documents.insert(document, at: index + 1)
        } else {
            documents.append(document)
        }
        select(document)
        if let range { revealRange(range, in: document) }
    }

    private func revealRange(_ range: NSRange, in document: EditorDocument) {
        guard document.unsupportedReason == nil else { return }
        let controller = document.editorController(options: AppSettings.shared.editorOptions)
        controller.reveal(range)
    }

    func newUntitled() {
        let document = EditorDocument.untitled()
        documents.append(document)
        select(document)
    }

    func select(_ document: EditorDocument) {
        if selectedDocumentID != document.id {
            selectedDocumentID = document.id
        }
        if let url = document.url, sidebarSelection != url {
            sidebarSelection = url
        }
        persistSession()
        refreshGutter(for: document)
    }

    func selectAdjacentTab(_ offset: Int) {
        guard !documents.isEmpty else { return }
        let current = documents.firstIndex { $0.id == selectedDocumentID } ?? 0
        let count = documents.count
        let next = ((current + offset) % count + count) % count
        select(documents[next])
    }

    // MARK: - Guardar

    func saveCurrent() {
        guard let selectedDocument else { return }
        save(selectedDocument)
    }

    func saveAll() {
        for document in documents where document.isDirty {
            if !save(document) { return }
        }
    }

    @discardableResult
    func save(_ document: EditorDocument) -> Bool {
        guard document.unsupportedReason == nil else { return true }

        var target = document.url
        if target == nil {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = String(localized: "Untitled.txt")
            panel.canCreateDirectories = true
            if let rootURL { panel.directoryURL = rootURL }
            guard panel.runModal() == .OK, let url = panel.url else { return false }
            #if ORBITA_STORE
            ProjectAccess.remember(url)
            #endif
            target = url
        }
        guard let url = target else { return false }

        let path = url.path(percentEncoded: false)
        let previousPermissions = try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions]

        do {
            if OrbitaLicense.shared.unlocked, document.isDirty {
                ProjectTools.capturePreviousVersion(url)
            }
            try document.currentText().write(to: url, atomically: true, encoding: document.encoding)
            if let previousPermissions {
                try? FileManager.default.setAttributes([.posixPermissions: previousPermissions], ofItemAtPath: path)
            }
            let wasUntitled = document.url == nil
            document.url = url
            document.isDirty = false
            document.diskModificationDate = EditorDocument.modificationDate(of: url)
            if wasUntitled {
                document.setLanguage(Language.detect(for: url))
                refreshTree()
                sidebarSelection = url
            }
            didSave(document)
            return true
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = String(localized: "Couldn’t save “\(document.displayName)”")
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return false
        }
    }

    // MARK: - Cerrar

    private enum SaveChoice { case save, discard, cancel }

    private func askToSave(_ document: EditorDocument) -> SaveChoice {
        let alert = NSAlert()
        alert.messageText = String(localized: "Do you want to save the changes to “\(document.displayName)”?")
        alert.informativeText = String(localized: "Your changes will be lost if you don’t save them.")
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Don’t Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .save
        case .alertSecondButtonReturn: return .discard
        default: return .cancel
        }
    }

    /// Pregunta por cada documento con cambios. Devuelve false si el usuario cancela.
    func confirmCloseAll() -> Bool {
        for document in documents where document.isDirty {
            select(document)
            switch askToSave(document) {
            case .save:
                if !save(document) { return false }
            case .discard:
                continue
            case .cancel:
                return false
            }
        }
        return true
    }

    func closeCurrent() {
        if let selectedDocument {
            close(selectedDocument)
        } else {
            NSApp.keyWindow?.performClose(nil)
        }
    }

    func close(_ document: EditorDocument) {
        if document.isDirty {
            switch askToSave(document) {
            case .save:
                guard save(document) else { return }
            case .discard:
                break
            case .cancel:
                return
            }
        }
        guard let index = documents.firstIndex(where: { $0.id == document.id }) else { return }
        if splitDocumentID == document.id { splitDocumentID = nil }
        documents.remove(at: index)
        if let closedURL = document.url {
            closedTabs.removeAll { $0 == closedURL }
            closedTabs.append(closedURL)
            if closedTabs.count > 20 { closedTabs.removeFirst() }
        }
        remoteDocuments.removeValue(forKey: document.id)

        if selectedDocumentID == document.id {
            if documents.isEmpty {
                selectedDocumentID = nil
                sidebarSelection = nil
            } else {
                select(documents[min(index, documents.count - 1)])
            }
        }
        persistSession()
    }

    func closeOthers(than document: EditorDocument) {
        for other in documents where other.id != document.id && !isPinned(other) {
            close(other)
        }
        select(document)
    }

    // MARK: - Tamaño de texto

    func changeFontSize(by delta: CGFloat) {
        setFontSize(fontSize + delta)
    }

    func resetFontSize() {
        setFontSize(Workspace.defaultFontSize)
    }

    private func setFontSize(_ size: CGFloat) {
        let range = AppSettings.fontSizeRange
        let clamped = min(max(size, range.lowerBound), range.upperBound)
        guard clamped != fontSize else { return }
        AppSettings.shared.fontSize = clamped
    }

    // MARK: - Abrir rápido

    func quickOpenItems(limit: Int = 30_000) -> [QuickOpenItem] {
        guard let rootURL else { return [] }
        return Workspace.enumerateFiles(root: rootURL, limit: limit)
    }

    /// Lista los archivos de la carpeta (sin carpetas ignoradas). Se puede llamar desde cualquier hilo.
    nonisolated static func enumerateFiles(root rootURL: URL, limit: Int) -> [QuickOpenItem] {
        let rootPath = rootURL.standardizedFileURL.path(percentEncoded: false)
        let prefixLength = rootPath.hasSuffix("/") ? rootPath.count : rootPath.count + 1

        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
            options: [.skipsPackageDescendants]
        ) else { return [] }

        var items: [QuickOpenItem] = []
        while let url = enumerator.nextObject() as? URL {
            let name = url.lastPathComponent
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            let isDir = values?.isDirectory ?? false

            if FileNode.isHiddenFromTree(name) {
                if isDir { enumerator.skipDescendants() }
                continue
            }
            if isDir && !(values?.isPackage ?? false) { continue }

            let fullPath = url.standardizedFileURL.path(percentEncoded: false)
            let relative = fullPath.count > prefixLength ? String(fullPath.dropFirst(prefixLength)) : name
            items.append(QuickOpenItem(url: url, name: name, relativePath: relative))
            if items.count >= limit { break }
        }
        return items
    }

    // MARK: - Ajuste de líneas

    func toggleWrapsLines() {
        AppSettings.shared.wrapsLines.toggle()
    }

    // MARK: - Buscar en el proyecto

    func showProjectSearch() {
        guard rootURL != nil else { NSSound.beep(); return }
        if let editor = activeEditor {
            let selection = editor.textView.selectedRange()
            if selection.length > 0, selection.length < 200 {
                let selected = (editor.textView.string as NSString).substring(with: selection)
                if !selected.contains("\n") { search.query = selected }
            }
        }
        sidebarMode = .search
        searchFocusRequest += 1
    }

    func runProjectSearch() {
        search.run(in: rootURL)
    }

    // MARK: - Cambios externos

    /// Recarga los archivos abiertos que han cambiado fuera de Órbita (si no tienen cambios sin guardar).
    func reloadExternalChanges() {
        guard AppSettings.shared.reloadExternalChanges else { return }
        for document in documents {
            document.reloadFromDiskIfChanged()
        }
    }

    /// Al volver a la app: estado de git y marcas del margen.
    func refreshAfterActivation() {
        reloadExternalChanges()
        GitState.shared.refresh(root: rootURL)
        if let selectedDocument { refreshGutter(for: selectedDocument) }
    }

    // MARK: - Ir a línea

    func goToLinePrompt() {
        guard let editor = activeEditor else { NSSound.beep(); return }
        let total = editor.lineCount
        guard let answer = promptForText(
            title: String(localized: "Go to Line"),
            message: String(localized: "Enter a number between 1 and \(total)."),
            defaultValue: "",
            confirm: String(localized: "Go")
        ), let line = Int(answer) else { return }
        editor.goToLine(min(max(line, 1), total))
    }

    // MARK: - Operaciones con archivos

    func directoryForNewItem(near node: FileNode?) -> URL? {
        guard let node else { return rootURL }
        return node.isDirectory ? node.url : node.url.deletingLastPathComponent()
    }

    /// Only accepts a single macOS file-name component, never a path.
    private func destination(named rawName: String, in directory: URL, isDirectory: Bool = false) -> URL? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let forbidden = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:\\"))
        guard !name.isEmpty, name == rawName, name != ".", name != "..",
              name.rangeOfCharacter(from: forbidden) == nil else {
            showMessage(String(localized: "Use a single valid name without /, :, \\ or control characters."))
            return nil
        }
        let parent = directory.standardizedFileURL
        let result = parent.appendingPathComponent(name, isDirectory: isDirectory).standardizedFileURL
        guard result.deletingLastPathComponent() == parent else {
            showMessage(String(localized: "Use a single valid name without /, :, \\ or control characters."))
            return nil
        }
        return result
    }

    func createFile(in directory: URL?) {
        guard let directory = directory ?? rootURL else { return }
        guard let name = promptForText(
            title: String(localized: "New File"),
            message: String(localized: "In “\(directory.lastPathComponent)”"),
            defaultValue: "nuevo.txt",
            confirm: String(localized: "Create")
        ) else { return }
        guard let url = destination(named: name, in: directory) else { return }
        guard !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            showMessage(String(localized: "An item named “\(name)” already exists."))
            return
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: url)
            refreshTree()
            openFile(url)
        } catch {
            showMessage(String(localized: "Couldn’t create the file."), detail: error.localizedDescription)
        }
    }

    func createFolder(in directory: URL?) {
        guard let directory = directory ?? rootURL else { return }
        guard let name = promptForText(
            title: String(localized: "New Folder"),
            message: String(localized: "In “\(directory.lastPathComponent)”"),
            defaultValue: String(localized: "new folder"),
            confirm: String(localized: "Create")
        ) else { return }
        guard let url = destination(named: name, in: directory, isDirectory: true) else { return }
        guard !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            showMessage(String(localized: "An item named “\(name)” already exists."))
            return
        }
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            refreshTree()
        } catch {
            showMessage(String(localized: "Couldn’t create the folder."), detail: error.localizedDescription)
        }
    }

    func rename(_ url: URL) {
        let oldName = url.lastPathComponent
        guard let newName = promptForText(
            title: String(localized: "Rename"),
            message: String(localized: "New name for “\(oldName)”"),
            defaultValue: oldName,
            confirm: String(localized: "Rename")
        ), newName != oldName else { return }
        guard let destination = destination(named: newName, in: url.deletingLastPathComponent()) else { return }
        guard !FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) else {
            showMessage(String(localized: "An item named “\(newName)” already exists."))
            return
        }
        do {
            try FileManager.default.moveItem(at: url, to: destination)
        } catch {
            showMessage(String(localized: "Couldn’t rename."), detail: error.localizedDescription)
            return
        }

        relocate(url, to: destination)
        refreshTree()
        persistSession()
    }

    /// Las pestañas abiertas siguen al archivo (o a lo que hay dentro de la carpeta) tras renombrarlo o moverlo.
    private func relocate(_ url: URL, to destination: URL) {
        let oldPath = url.standardizedFileURL.path(percentEncoded: false)
        let newPath = destination.standardizedFileURL.path(percentEncoded: false)
        for document in documents {
            guard let documentURL = document.url else { continue }
            let path = documentURL.standardizedFileURL.path(percentEncoded: false)
            if path == oldPath {
                document.url = destination
                document.setLanguage(Language.detect(for: destination))
            } else if path.hasPrefix(oldPath + "/") {
                document.url = URL(fileURLWithPath: newPath + path.dropFirst(oldPath.count))
            }
        }
        if let selection = sidebarSelection?.standardizedFileURL.path(percentEncoded: false) {
            if selection == oldPath {
                sidebarSelection = destination
            } else if selection.hasPrefix(oldPath + "/") {
                sidebarSelection = URL(fileURLWithPath: newPath + selection.dropFirst(oldPath.count))
            }
        }
    }

    /// Arrastrar a una carpeta del árbol: lo del proyecto se mueve; lo que viene de fuera (Finder) se copia.
    func drop(_ urls: [URL], into folder: URL) {
        guard let rootURL else { return }
        let rootPath = Workspace.projectKey(rootURL)
        let folderPath = Workspace.projectKey(folder)
        var problems: [String] = []
        var changed = false
        for source in urls {
            let sourcePath = Workspace.projectKey(source)
            let name = source.lastPathComponent
            let destination = URL(fileURLWithPath: folderPath).appendingPathComponent(name)
            // Ya está en esa carpeta: no se hace nada.
            if Workspace.projectKey(source.deletingLastPathComponent()) == folderPath { continue }
            if folderPath == sourcePath || folderPath.hasPrefix(sourcePath + "/") {
                problems.append(String(localized: "“\(name)” can’t be moved inside itself."))
                continue
            }
            if FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
                problems.append(String(localized: "An item named “\(name)” already exists."))
                continue
            }
            let inProject = sourcePath.hasPrefix(rootPath + "/")
            do {
                if inProject {
                    try FileManager.default.moveItem(at: source, to: destination)
                    relocate(source, to: destination)
                } else {
                    try FileManager.default.copyItem(at: source, to: destination)
                }
                changed = true
            } catch {
                problems.append(error.localizedDescription)
            }
        }
        if changed {
            if folderPath != rootPath { expandedFolders.insert(folderPath) }
            refreshTree()
            persistSession()
        }
        if !problems.isEmpty {
            showMessage(String(localized: "Some items couldn’t be moved."), detail: problems.joined(separator: "\n"))
        }
    }

    func moveToTrash(_ url: URL) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Move “\(url.lastPathComponent)” to the Trash?")
        alert.informativeText = String(localized: "You can recover it from the Trash in the Finder.")
        alert.addButton(withTitle: String(localized: "Move to Trash"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        } catch {
            showMessage(String(localized: "Couldn’t move to the Trash."), detail: error.localizedDescription)
            return
        }

        let trashedPath = url.standardizedFileURL.path(percentEncoded: false)
        let affected = documents.filter { document in
            guard let path = document.url?.standardizedFileURL.path(percentEncoded: false) else { return false }
            return path == trashedPath || path.hasPrefix(trashedPath + "/")
        }
        for document in affected {
            // Ya no existe en disco: se cierra sin preguntar.
            document.isDirty = false
            close(document)
        }
        sidebarSelection = selectedDocument?.url
        refreshTree()
    }

    // MARK: - Diálogos

    func promptForText(title: String, message: String, defaultValue: String, confirm: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: String(localized: "Cancel"))

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = defaultValue
        field.placeholderString = defaultValue
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    func showMessage(_ message: String, detail: String = "") {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = detail
        alert.runModal()
    }
}

struct QuickOpenItem: Identifiable, Hashable {
    let url: URL
    let name: String
    let relativePath: String
    let lowerName: String
    let lowerPath: String

    var id: URL { url }

    init(url: URL, name: String, relativePath: String) {
        self.url = url
        self.name = name
        self.relativePath = relativePath
        self.lowerName = name.lowercased()
        self.lowerPath = relativePath.lowercased()
    }

    /// Puntuación de coincidencia; nil si no coincide.
    func score(for query: String) -> Int? {
        if query.isEmpty { return 0 }
        if lowerName == query { return 10_000 }
        if lowerName.hasPrefix(query) { return 5_000 - lowerName.count }
        if lowerName.contains(query) { return 3_000 - lowerName.count }
        if lowerPath.contains(query) { return 1_500 - lowerPath.count }

        // Coincidencia por subsecuencia (p. ej. "wsp" → "Workspace.swift").
        var queryIndex = query.startIndex
        var consecutive = 0
        var bonus = 0
        for character in lowerPath {
            guard queryIndex < query.endIndex else { break }
            if character == query[queryIndex] {
                consecutive += 1
                bonus += consecutive
                queryIndex = query.index(after: queryIndex)
            } else {
                consecutive = 0
            }
        }
        guard queryIndex == query.endIndex else { return nil }
        return 500 + bonus - lowerPath.count
    }
}
