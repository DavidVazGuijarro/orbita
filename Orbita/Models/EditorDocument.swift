import Foundation
import Observation

@MainActor
@Observable
final class EditorDocument: Identifiable {
    let id = UUID()
    var url: URL?
    var language: Language
    var isDirty = false
    var cursorLine = 1
    var cursorColumn = 1
    var encoding: String.Encoding
    var usesTabs: Bool
    /// Error de sintaxis encontrado al guardar.
    var lintIssue: Linter.Issue?
    /// Aumenta con cada cambio del texto (para la vista previa de Markdown en vivo).
    var editVersion = 0
    /// Si no es nil, el archivo no se puede editar (binario, demasiado grande, ilegible…).
    let unsupportedReason: String?
    /// Fecha de modificación en disco la última vez que se leyó o guardó.
    @ObservationIgnored var diskModificationDate: Date?

    @ObservationIgnored private var initialText: String
    @ObservationIgnored private var controller: EditorController?

    var displayName: String { url?.lastPathComponent ?? String(localized: "Sin título") }

    var encodingName: String {
        switch encoding {
        case .utf8: return "UTF-8"
        case .isoLatin1: return "ISO-8859-1"
        case .windowsCP1252: return "Windows-1252"
        case .utf16: return "UTF-16"
        default: return String.localizedName(of: encoding)
        }
    }

    init(url: URL?, text: String, encoding: String.Encoding = .utf8, unsupportedReason: String? = nil) {
        self.url = url
        self.initialText = text
        self.encoding = encoding
        self.unsupportedReason = unsupportedReason
        self.language = url.map(Language.detect(for:)) ?? .plain
        self.usesTabs = EditorDocument.detectTabs(in: text) ?? AppSettings.shared.indentWithTabs
        self.diskModificationDate = url.flatMap(EditorDocument.modificationDate(of:))
    }

    static func modificationDate(of url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    static func untitled() -> EditorDocument {
        EditorDocument(url: nil, text: "")
    }

    static let maxFileSize = 20 * 1024 * 1024

    static func load(from url: URL) -> EditorDocument {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return EditorDocument(url: url, text: "", unsupportedReason: String(localized: "No se ha podido leer el archivo: \(error.localizedDescription)"))
        }

        if data.count > maxFileSize {
            return EditorDocument(url: url, text: "", unsupportedReason: String(localized: "El archivo es demasiado grande para abrirlo en el editor (más de 20 MB)."))
        }
        if data.prefix(8000).contains(0) {
            return EditorDocument(url: url, text: "", unsupportedReason: String(localized: "Parece un archivo binario y no se puede editar como texto."))
        }

        if let text = String(data: data, encoding: .utf8) {
            return EditorDocument(url: url, text: text, encoding: .utf8)
        }
        if let text = String(data: data, encoding: .windowsCP1252) {
            return EditorDocument(url: url, text: text, encoding: .windowsCP1252)
        }
        let text = String(decoding: data, as: UTF8.self)
        return EditorDocument(url: url, text: text, encoding: .utf8)
    }

    // MARK: - Editor

    /// Editor ya creado (nil si la pestaña aún no se ha mostrado nunca).
    var existingController: EditorController? { controller }

    func editorController(options: EditorOptions) -> EditorController {
        if let controller { return controller }
        let created = EditorController(document: self, text: initialText, options: options)
        controller = created
        initialText = ""
        return created
    }

    func currentText() -> String {
        controller?.textView.string ?? initialText
    }

    /// Vuelve a leer el archivo si ha cambiado en disco y no hay cambios sin guardar.
    /// Devuelve true si se ha recargado.
    @discardableResult
    func reloadFromDiskIfChanged() -> Bool {
        guard let url, unsupportedReason == nil, !isDirty else { return false }
        guard let current = EditorDocument.modificationDate(of: url) else { return false }
        if let known = diskModificationDate, current <= known { return false }
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: encoding) else { return false }

        diskModificationDate = current
        if let controller {
            guard controller.textView.string != text else { return false }
            controller.replaceAllText(text)
        } else {
            initialText = text
        }
        isDirty = false
        return true
    }

    func setLanguage(_ newLanguage: Language) {
        language = newLanguage
        controller?.rehighlightNow()
    }

    // MARK: - Utilidades

    /// true = tabuladores, false = espacios, nil = no se puede saber (se usa el ajuste por defecto).
    private static func detectTabs(in text: String) -> Bool? {
        var tabLines = 0
        var spaceLines = 0
        var checked = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            if line.hasPrefix("\t") { tabLines += 1 }
            else if line.hasPrefix("  ") { spaceLines += 1 }
            checked += 1
            if checked > 2000 { break }
        }
        if tabLines == 0 && spaceLines == 0 { return nil }
        return tabLines > spaceLines
    }
}
