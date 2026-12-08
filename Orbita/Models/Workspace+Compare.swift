import SwiftUI
import AppKit

/// Comparar archivos: con otro archivo, con la versión guardada o con la de git.
extension Workspace {
    /// Lee un archivo de texto (UTF-8 o Windows-1252).
    static func readText(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url), data.count <= 20 * 1024 * 1024 else { return nil }
        if data.prefix(8000).contains(0) { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
    }

    private func openCompare(_ session: CompareSession) {
        compareSession = session
        compareRequest += 1
    }

    private func displayPath(_ url: URL) -> String {
        guard let rootURL else { return url.lastPathComponent }
        let root = rootURL.standardizedFileURL.path(percentEncoded: false)
        let path = url.standardizedFileURL.path(percentEncoded: false)
        return path.hasPrefix(root + "/") ? String(path.dropFirst(root.count + 1)) : url.lastPathComponent
    }

    /// Texto actual de un archivo: el del editor si está abierto (con cambios sin guardar), si no, el del disco.
    private func currentText(of url: URL) -> String? {
        let path = url.standardizedFileURL.path(percentEncoded: false)
        if let document = documents.first(where: { $0.url?.standardizedFileURL.path(percentEncoded: false) == path }),
           document.unsupportedReason == nil {
            return document.currentText()
        }
        return Self.readText(url)
    }

    // MARK: - Entradas

    /// Compara dos archivos (izquierda: el primero).
    func compare(_ left: URL, with right: URL) {
        guard let leftText = currentText(of: left), let rightText = currentText(of: right) else {
            showMessage(String(localized: "No se pueden comparar estos archivos."), detail: String(localized: "Solo se comparan archivos de texto de hasta 20 MB."))
            return
        }
        openCompare(CompareSession(
            leftTitle: displayPath(left),
            leftText: leftText,
            rightTitle: displayPath(right),
            rightText: rightText
        ))
    }

    /// Compara la pestaña actual con otro archivo elegido en un panel.
    func compareCurrentWithFile() {
        guard let document = selectedDocument, document.unsupportedReason == nil else { NSSound.beep(); return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Comparar")
        panel.message = String(localized: "Elige el archivo con el que comparar «\(document.displayName)»")
        if let rootURL { panel.directoryURL = rootURL }
        guard panel.runModal() == .OK, let other = panel.url else { return }
        guard let otherText = Self.readText(other) else {
            showMessage(String(localized: "No se puede comparar con ese archivo."), detail: String(localized: "Solo se comparan archivos de texto de hasta 20 MB."))
            return
        }
        openCompare(CompareSession(
            leftTitle: displayPath(other),
            leftText: otherText,
            rightTitle: document.url.map { displayPath($0) } ?? document.displayName,
            rightText: document.currentText()
        ))
    }

    /// Cambios sin guardar: versión del disco frente a la del editor.
    func compareWithSaved() {
        guard let document = selectedDocument, let url = document.url, document.unsupportedReason == nil else { NSSound.beep(); return }
        guard let saved = Self.readText(url) else {
            showMessage(String(localized: "No se puede leer la versión guardada de «\(document.displayName)»."))
            return
        }
        openCompare(CompareSession(
            leftTitle: String(localized: "\(displayPath(url)) (guardado)"),
            leftText: saved,
            rightTitle: String(localized: "\(displayPath(url)) (editor)"),
            rightText: document.currentText()
        ))
    }

    /// Versión del último commit (HEAD) frente a la del editor.
    func compareWithGitHead() {
        guard let document = selectedDocument, let url = document.url, document.unsupportedReason == nil else { NSSound.beep(); return }
        let current = document.currentText()
        let title = displayPath(url)
        showStatus(String(localized: "Leyendo la versión de git…"), seconds: 10)
        Task { @MainActor in
            let result = await Task.detached(priority: .userInitiated) { () -> Shell.Result? in
                guard let git = Shell.which("git") else { return nil }
                return Shell.runSync(git, ["show", "HEAD:./\(url.lastPathComponent)"], cwd: url.deletingLastPathComponent())
            }.value
            statusMessage = nil
            guard let result else {
                showMessage(String(localized: "No se encuentra git."), detail: String(localized: "Instálalo con «xcode-select --install»."))
                return
            }
            guard result.succeeded else {
                showMessage(String(localized: "No hay versión de git para «\(document.displayName)»."), detail: String(localized: "El archivo no está en un repositorio o todavía no se ha hecho commit de él."))
                return
            }
            openCompare(CompareSession(
                leftTitle: "\(title) (HEAD)",
                leftText: result.output,
                rightTitle: String(localized: "\(title) (editor)"),
                rightText: current
            ))
        }
    }

    /// Árbol: el primer clic marca, el segundo compara.
    func markOrCompare(_ url: URL) {
        if let mark = compareMark, mark != url {
            compareMark = nil
            compare(mark, with: url)
        } else {
            compareMark = url
            showStatus(String(localized: "«\(url.lastPathComponent)» marcado: elige otro archivo y pulsa «Comparar con…»"))
        }
    }
}
