import SwiftUI
import AppKit
import Observation

@MainActor
@Observable
final class Workspace {
    static let shared = Workspace()

    private(set) var rootURL: URL?
    private(set) var rootNode: FileNode?
    var documents: [EditorDocument] = []
    var selectedDocumentID: EditorDocument.ID?
    var sidebarSelection: URL?
    var showQuickOpen = false
    var sidebarMode: SidebarMode = .files
    /// Se incrementa para pedir el foco en el campo de búsqueda del proyecto.
    var searchFocusRequest = 0
    let search = ProjectSearch()
    var showTerminal = false
    var showPreview = false
    var showCommandPalette = false
    var showDeploySettings = false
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
    /// Archivo marcado en el árbol para compararlo con otro.
    var compareMark: URL?
    let terminal = TerminalSession()
    @ObservationIgnored var statusClearTask: Task<Void, Never>?
    @ObservationIgnored var gutterTasks: [EditorDocument.ID: Task<Void, Never>] = [:]
    var fontSize: CGFloat { AppSettings.shared.fontSize }
    var wrapsLines: Bool { AppSettings.shared.wrapsLines }

    enum SidebarMode: String, CaseIterable, Identifiable {
        case files, search
        var id: String { rawValue }
    }

    static let defaultFontSize: CGFloat = AppSettings.defaultFontSize
    private let lastFolderKey = "lastFolderPath"
    private let openFilesKey = "sessionOpenFiles"
    private let selectedFileKey = "sessionSelectedFile"
    @ObservationIgnored private var isRestoringSession = false

    init() {
        let settings = AppSettings.shared
        if settings.reopenLastFolder, let path = UserDefaults.standard.string(forKey: lastFolderKey) {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                setRoot(URL(fileURLWithPath: path, isDirectory: true))
                if settings.restoreTabs { restoreSession() }
            }
        }
    }

    // MARK: - Sesión (pestañas abiertas)

    private func restoreSession() {
        isRestoringSession = true
        defer { isRestoringSession = false }
        for path in UserDefaults.standard.stringArray(forKey: openFilesKey) ?? [] {
            openFile(URL(fileURLWithPath: path))
        }
        if let selectedPath = UserDefaults.standard.string(forKey: selectedFileKey),
           let document = documents.first(where: { $0.url?.path(percentEncoded: false) == selectedPath }) {
            select(document)
        }
    }

    private func persistSession() {
        guard !isRestoringSession else { return }
        let paths = documents.compactMap { $0.url?.path(percentEncoded: false) }
        UserDefaults.standard.set(paths, forKey: openFilesKey)
        UserDefaults.standard.set(selectedDocument?.url?.path(percentEncoded: false), forKey: selectedFileKey)
    }

    // MARK: - Estado derivado

    var selectedDocument: EditorDocument? {
        guard let selectedDocumentID else { return nil }
        return documents.first { $0.id == selectedDocumentID }
    }

    var windowTitle: String {
        selectedDocument?.displayName ?? rootURL?.lastPathComponent ?? "Órbita"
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
        panel.prompt = String(localized: "Abrir")
        panel.message = String(localized: "Elige la carpeta del proyecto")
        if panel.runModal() == .OK, let url = panel.url {
            openFolder(url)
        }
    }

    func openFolder(_ url: URL) {
        guard confirmCloseAll() else { return }
        splitDocumentID = nil
        documents.removeAll()
        selectedDocumentID = nil
        sidebarSelection = nil
        search.clear()
        setRoot(url)
        persistSession()
    }

    private func setRoot(_ url: URL) {
        rootURL = url
        rootNode = FileNode(url: url, isDirectory: true)
        UserDefaults.standard.set(url.path(percentEncoded: false), forKey: lastFolderKey)
        AppSettings.shared.noteRecentFolder(url)
        GitState.shared.refresh(root: url)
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
        panel.prompt = String(localized: "Abrir")
        if let rootURL { panel.directoryURL = rootURL }
        if panel.runModal() == .OK {
            for url in panel.urls { openFile(url) }
        }
    }

    func openFile(_ url: URL, reveal range: NSRange? = nil) {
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
            panel.nameFieldStringValue = String(localized: "Sin título.txt")
            panel.canCreateDirectories = true
            if let rootURL { panel.directoryURL = rootURL }
            guard panel.runModal() == .OK, let url = panel.url else { return false }
            target = url
        }
        guard let url = target else { return false }

        let path = url.path(percentEncoded: false)
        let previousPermissions = try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions]

        do {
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
            alert.messageText = String(localized: "No se ha podido guardar «\(document.displayName)»")
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return false
        }
    }

    // MARK: - Cerrar

    private enum SaveChoice { case save, discard, cancel }

    private func askToSave(_ document: EditorDocument) -> SaveChoice {
        let alert = NSAlert()
        alert.messageText = String(localized: "¿Quieres guardar los cambios de «\(document.displayName)»?")
        alert.informativeText = String(localized: "Si no los guardas, se perderán.")
        alert.addButton(withTitle: String(localized: "Guardar"))
        alert.addButton(withTitle: String(localized: "No guardar"))
        alert.addButton(withTitle: String(localized: "Cancelar"))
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
        for other in documents where other.id != document.id {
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
            title: String(localized: "Ir a la línea"),
            message: String(localized: "Escribe un número entre 1 y \(total)."),
            defaultValue: "",
            confirm: String(localized: "Ir")
        ), let line = Int(answer) else { return }
        editor.goToLine(min(max(line, 1), total))
    }

    // MARK: - Operaciones con archivos

    func directoryForNewItem(near node: FileNode?) -> URL? {
        guard let node else { return rootURL }
        return node.isDirectory ? node.url : node.url.deletingLastPathComponent()
    }

    func createFile(in directory: URL?) {
        guard let directory = directory ?? rootURL else { return }
        guard let name = promptForText(
            title: String(localized: "Nuevo archivo"),
            message: String(localized: "En «\(directory.lastPathComponent)»"),
            defaultValue: "nuevo.txt",
            confirm: String(localized: "Crear")
        ) else { return }
        let url = directory.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            showMessage(String(localized: "Ya existe un elemento llamado «\(name)»."))
            return
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: url)
            refreshTree()
            openFile(url)
        } catch {
            showMessage(String(localized: "No se ha podido crear el archivo."), detail: error.localizedDescription)
        }
    }

    func createFolder(in directory: URL?) {
        guard let directory = directory ?? rootURL else { return }
        guard let name = promptForText(
            title: String(localized: "Nueva carpeta"),
            message: String(localized: "En «\(directory.lastPathComponent)»"),
            defaultValue: String(localized: "nueva carpeta"),
            confirm: String(localized: "Crear")
        ) else { return }
        let url = directory.appendingPathComponent(name, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            showMessage(String(localized: "Ya existe un elemento llamado «\(name)»."))
            return
        }
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            refreshTree()
        } catch {
            showMessage(String(localized: "No se ha podido crear la carpeta."), detail: error.localizedDescription)
        }
    }

    func rename(_ url: URL) {
        let oldName = url.lastPathComponent
        guard let newName = promptForText(
            title: String(localized: "Renombrar"),
            message: String(localized: "Nuevo nombre para «\(oldName)»"),
            defaultValue: oldName,
            confirm: String(localized: "Renombrar")
        ), newName != oldName else { return }
        guard !newName.contains("/") else {
            showMessage(String(localized: "El nombre no puede contener «/»."))
            return
        }
        let destination = url.deletingLastPathComponent().appendingPathComponent(newName)
        guard !FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) else {
            showMessage(String(localized: "Ya existe un elemento llamado «\(newName)»."))
            return
        }
        do {
            try FileManager.default.moveItem(at: url, to: destination)
        } catch {
            showMessage(String(localized: "No se ha podido renombrar."), detail: error.localizedDescription)
            return
        }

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
        if sidebarSelection?.standardizedFileURL.path(percentEncoded: false) == oldPath {
            sidebarSelection = destination
        }
        refreshTree()
        persistSession()
    }

    func moveToTrash(_ url: URL) {
        let alert = NSAlert()
        alert.messageText = String(localized: "¿Mover «\(url.lastPathComponent)» a la papelera?")
        alert.informativeText = String(localized: "Podrás recuperarlo desde la papelera del Finder.")
        alert.addButton(withTitle: String(localized: "Mover a la papelera"))
        alert.addButton(withTitle: String(localized: "Cancelar"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        } catch {
            showMessage(String(localized: "No se ha podido mover a la papelera."), detail: error.localizedDescription)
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
        alert.addButton(withTitle: String(localized: "Cancelar"))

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
