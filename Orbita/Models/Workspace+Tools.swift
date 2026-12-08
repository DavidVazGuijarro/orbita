import SwiftUI
import AppKit

/// Herramientas: lint al guardar, git, formateo, despliegue, paneles, abrir desde fuera…
extension Workspace {
    // MARK: - Mensajes en la barra de estado

    func showStatus(_ message: String, seconds: Double = 4) {
        statusMessage = message
        statusClearTask?.cancel()
        statusClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.statusMessage = nil
        }
    }

    // MARK: - Después de guardar

    func didSave(_ document: EditorDocument) {
        previewReloadToken += 1
        GitState.shared.refresh(root: rootURL)
        refreshGutter(for: document)
        lint(document)
    }

    /// Marcas de git del margen para el documento.
    func refreshGutter(for document: EditorDocument) {
        guard document.unsupportedReason == nil, let url = document.url else { return }
        let id = document.id
        gutterTasks[id]?.cancel()
        gutterTasks[id] = Task { @MainActor [weak self, weak document] in
            let changes = await Task.detached(priority: .utility) {
                GitState.lineChanges(for: url)
            }.value
            guard !Task.isCancelled, let document else { return }
            let controller = document.editorController(options: AppSettings.shared.editorOptions)
            controller.setGitChanges(changes)
            self?.gutterTasks[id] = nil
        }
    }

    func lint(_ document: EditorDocument) {
        guard AppSettings.shared.lintOnSave, document.unsupportedReason == nil else {
            clearLint(document)
            return
        }
        let text = document.currentText()
        let url = document.url
        let language = document.language
        Task { @MainActor [weak document] in
            let issue = await Linter.check(text: text, url: url, language: language)
            guard let document else { return }
            document.lintIssue = issue
            document.existingController?.setLintError(line: issue?.line)
        }
    }

    private func clearLint(_ document: EditorDocument) {
        document.lintIssue = nil
        document.existingController?.setLintError(line: nil)
    }

    // MARK: - Paneles

    func toggleTerminal() {
        showTerminal.toggle()
    }

    func togglePreview() {
        showPreview.toggle()
    }

    // MARK: - Formatear

    func formatCurrentDocument() {
        guard let document = selectedDocument, document.unsupportedReason == nil, let editor = activeEditor else {
            NSSound.beep()
            return
        }
        let text = editor.textView.string
        let settings = AppSettings.shared
        showStatus(String(localized: "Formateando…"), seconds: 30)
        Task { @MainActor in
            let outcome = await CodeFormatter.format(
                text: text,
                url: document.url,
                language: document.language,
                tabWidth: settings.tabWidth,
                useTabs: document.usesTabs
            )
            switch outcome {
            case .formatted(let formatted):
                // Solo si el texto no ha cambiado mientras se formateaba.
                guard editor.textView.string == text else {
                    showStatus(String(localized: "El texto ha cambiado mientras se formateaba; vuelve a intentarlo."))
                    return
                }
                editor.replaceDocumentText(formatted, actionName: String(localized: "Formatear documento"))
                showStatus(String(localized: "Documento formateado"))
            case .unchanged:
                showStatus(String(localized: "El documento ya estaba formateado"))
            case .failed(let message):
                statusMessage = nil
                showMessage(String(localized: "No se ha podido formatear"), detail: message)
            }
        }
    }

    // MARK: - Despliegue

    var deployProfile: DeployProfile? {
        Deploy.profile(for: rootURL)
    }

    func deployCurrentFile() {
        guard let document = selectedDocument, let url = document.url else {
            NSSound.beep()
            return
        }
        if document.isDirty, !save(document) { return }
        deploy(url)
    }

    func deploy(_ url: URL) {
        guard let rootURL else { return }
        guard let profile = deployProfile, profile.isComplete else {
            showDeploySettings = true
            return
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isDir), !isDir.boolValue else {
            showMessage(String(localized: "Solo se pueden subir archivos sueltos."), detail: String(localized: "Selecciona un archivo, no una carpeta."))
            return
        }
        showStatus(String(localized: "Subiendo «\(url.lastPathComponent)» a \(profile.host)…"), seconds: 120)
        Task { @MainActor in
            if let error = await Deploy.upload(file: url, root: rootURL, profile: profile) {
                statusMessage = nil
                showMessage(String(localized: "No se ha podido subir «\(url.lastPathComponent)»"), detail: error)
            } else {
                showStatus(String(localized: "«\(url.lastPathComponent)» subido a \(profile.host)"))
            }
        }
    }

    // MARK: - Abrir desde fuera (Dock, Finder, arrastrar, línea de comandos)

    func handleOpen(_ urls: [URL]) {
        for url in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                openFolder(url)
            } else {
                openFile(url)
            }
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Reemplazar en el proyecto

    func replaceInProject() {
        let search = self.search
        guard let rootURL, !search.results.isEmpty, !search.query.isEmpty else {
            NSSound.beep()
            return
        }

        let files = search.results.map(\.url)
        let alert = NSAlert()
        alert.messageText = String(localized: "¿Reemplazar \(search.totalMatches) coincidencias en \(files.count) archivos?")
        alert.informativeText = String(localized: "Se cambiará «\(search.query)» por «\(search.replacement)». Los archivos abiertos con cambios sin guardar se saltarán. Puedes deshacerlo en cada archivo abierto con ⌘Z.") + (search.isTruncated ? String(localized: "\n\nLa búsqueda se cortó por tener demasiados resultados: solo se tocarán los archivos de la lista.") : "")
        alert.addButton(withTitle: String(localized: "Reemplazar todo"))
        alert.addButton(withTitle: String(localized: "Cancelar"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let skippedDirty = Set(documents.filter(\.isDirty).compactMap { $0.url?.standardizedFileURL.path(percentEncoded: false) })
        let pattern = search.useRegex ? search.query : NSRegularExpression.escapedPattern(for: search.query)
        let template = search.useRegex ? search.replacement : NSRegularExpression.escapedTemplate(for: search.replacement)
        guard let regex = try? NSRegularExpression(
            pattern: pattern,
            options: search.caseSensitive ? [] : [.caseInsensitive]
        ) else {
            showMessage(String(localized: "La expresión regular no es válida."))
            return
        }

        var changedFiles = 0
        var replacedCount = 0
        var failures: [String] = []
        var skipped: [String] = []

        for url in files {
            let path = url.standardizedFileURL.path(percentEncoded: false)
            if skippedDirty.contains(path) {
                skipped.append(url.lastPathComponent)
                continue
            }
            // Si está abierto (y sin cambios), se reemplaza en el editor para poder deshacer.
            if let document = documents.first(where: { $0.url?.standardizedFileURL.path(percentEncoded: false) == path }),
               document.unsupportedReason == nil {
                let editor = document.editorController(options: AppSettings.shared.editorOptions)
                let text = editor.textView.string
                let range = NSRange(location: 0, length: (text as NSString).length)
                let count = regex.numberOfMatches(in: text, range: range)
                guard count > 0 else { continue }
                let newText = regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
                editor.replaceDocumentText(newText, actionName: String(localized: "Reemplazar en el proyecto"))
                if save(document) {
                    changedFiles += 1
                    replacedCount += count
                } else {
                    failures.append(url.lastPathComponent)
                }
                continue
            }

            // Archivo cerrado: se lee y escribe respetando su codificación.
            var encoding = String.Encoding.utf8
            guard let data = try? Data(contentsOf: url) else {
                failures.append(url.lastPathComponent)
                continue
            }
            let text: String
            if let utf8 = String(data: data, encoding: .utf8) {
                text = utf8
            } else if let latin = String(data: data, encoding: .windowsCP1252) {
                text = latin
                encoding = .windowsCP1252
            } else {
                failures.append(url.lastPathComponent)
                continue
            }
            let range = NSRange(location: 0, length: (text as NSString).length)
            let count = regex.numberOfMatches(in: text, range: range)
            guard count > 0 else { continue }
            let newText = regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
            let permissions = try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions]
            do {
                try newText.write(to: url, atomically: true, encoding: encoding)
                if let permissions {
                    try? FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
                }
                changedFiles += 1
                replacedCount += count
            } catch {
                failures.append(url.lastPathComponent)
            }
        }

        GitState.shared.refresh(root: rootURL)
        runProjectSearch()

        var detail = ""
        if !skipped.isEmpty { detail += String(localized: "Saltados por tener cambios sin guardar: \(skipped.joined(separator: ", ")).\n") }
        if !failures.isEmpty { detail += String(localized: "No se han podido modificar: \(failures.joined(separator: ", ")).") }
        if detail.isEmpty {
            showStatus(String(localized: "\(replacedCount) reemplazos en \(changedFiles) archivos"))
        } else {
            showMessage(String(localized: "\(replacedCount) reemplazos en \(changedFiles) archivos"), detail: detail)
        }
    }

    // MARK: - Comando `orbita` para la terminal

    static let cliPath = "/usr/local/bin/orbita"

    var isCLIInstalled: Bool {
        FileManager.default.fileExists(atPath: Workspace.cliPath)
    }

    func installCLI() {
        let script = """
        #!/bin/sh
        # Abre archivos o carpetas en Órbita: orbita .  |  orbita index.php
        if [ "$#" -eq 0 ]; then
          exec open -b es.davidvazguijarro.orbita
        fi
        exec open -b es.davidvazguijarro.orbita "$@"
        """
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("orbita-cli")
        do {
            try script.write(to: temp, atomically: true, encoding: .utf8)
        } catch {
            showMessage(String(localized: "No se ha podido preparar el comando."), detail: error.localizedDescription)
            return
        }
        let source = temp.path(percentEncoded: false)
        let shellCommand = "mkdir -p /usr/local/bin && cp '\(source)' '\(Workspace.cliPath)' && chmod 755 '\(Workspace.cliPath)'"
        let appleScript = "do shell script \"\(shellCommand)\" with administrator privileges"
        var errorInfo: NSDictionary?
        NSAppleScript(source: appleScript)?.executeAndReturnError(&errorInfo)
        if let errorInfo, (errorInfo[NSAppleScript.errorNumber] as? Int) != -128 {
            showMessage(String(localized: "No se ha podido instalar el comando «orbita»."), detail: (errorInfo[NSAppleScript.errorMessage] as? String) ?? "")
        } else if isCLIInstalled {
            showMessage(String(localized: "Comando «orbita» instalado"), detail: String(localized: "Ahora puedes escribir «orbita .» en la Terminal para abrir la carpeta actual, o «orbita archivo.php» para abrir un archivo."))
        }
    }
}
