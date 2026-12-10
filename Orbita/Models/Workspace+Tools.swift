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
        UploadOnSave.shared.saved(document, in: self)
        uploadIfRemote(document)
        ProjectIndex.shared.noteSaved(root: rootURL)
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
        syncLSP(document)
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
        showStatus(String(localized: "Formatting…"), seconds: 30)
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
                    showStatus(String(localized: "The text changed while formatting; please try again."))
                    return
                }
                editor.replaceDocumentText(formatted, actionName: String(localized: "Format Document"))
                showStatus(String(localized: "Document formatted"))
            case .unchanged:
                showStatus(String(localized: "The document was already formatted"))
            case .failed(let message):
                statusMessage = nil
                showMessage(String(localized: "Couldn’t format"), detail: message)
            }
        }
    }

    // MARK: - Recuperación

    /// Abre un documento recuperado tras un cierre inesperado, con sus cambios aún sin guardar.
    func adoptRecovered(path: String?, text: String, encoding: String.Encoding) {
        let url = path.map { URL(fileURLWithPath: $0) }
        let document = EditorDocument(url: url, text: text, encoding: encoding)
        document.isDirty = true
        if let url, let index = documents.firstIndex(where: { $0.url?.standardizedFileURL == url.standardizedFileURL }) {
            if splitDocumentID == documents[index].id { splitDocumentID = nil }
            documents[index] = document
        } else {
            documents.append(document)
        }
        select(document)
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
        if document.isDirty {
            guard save(document) else { return }
            if UploadOnSave.shared.handles(document) { return }
        }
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
            showMessage(String(localized: "Only individual files can be uploaded."), detail: String(localized: "Select a file, not a folder."))
            return
        }
        showStatus(String(localized: "Uploading “\(url.lastPathComponent)” to \(profile.host)…"), seconds: 120)
        Task { @MainActor in
            if let error = await Deploy.upload(file: url, root: rootURL, profile: profile) {
                statusMessage = nil
                showMessage(String(localized: "Couldn’t upload “\(url.lastPathComponent)”"), detail: error)
            } else {
                showStatus(String(localized: "“\(url.lastPathComponent)” uploaded to \(profile.host)"))
            }
        }
    }

    // MARK: - Abrir desde fuera (Dock, Finder, arrastrar, línea de comandos)

    func handleOpen(_ urls: [URL]) {
        for url in urls {
            #if ORBITA_STORE
            ProjectAccess.remember(url)
            #endif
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
        guard let rootURL, !search.includedResults.isEmpty, !search.query.isEmpty else {
            NSSound.beep()
            return
        }

        let files = search.includedResults.map(\.url)
        let alert = NSAlert()
        alert.messageText = String(localized: "Replace \(search.includedMatches) matches in \(files.count) files?")
        alert.informativeText = String(localized: "“\(search.query)” will be replaced with “\(search.replacement)”. Open files with unsaved changes will be skipped. You can undo it in each open file with ⌘Z.") + (search.isTruncated ? String(localized: "\n\nThe search was cut short because there were too many results: only the files in the list will be changed.") : "")
        alert.addButton(withTitle: String(localized: "Replace All"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let skippedDirty = Set(documents.filter(\.isDirty).compactMap { $0.url?.standardizedFileURL.path(percentEncoded: false) })
        let pattern = search.useRegex ? search.query : NSRegularExpression.escapedPattern(for: search.query)
        let template = search.useRegex ? search.replacement : NSRegularExpression.escapedTemplate(for: search.replacement)
        guard let regex = try? NSRegularExpression(
            pattern: pattern,
            options: search.caseSensitive ? [] : [.caseInsensitive]
        ) else {
            showMessage(String(localized: "The regular expression isn’t valid."))
            return
        }

        var changedFiles = 0
        var replacedCount = 0
        var failures: [String] = []
        var skipped: [String] = []
        var originals: [URL: Data] = [:]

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
                originals[url] = Data(text.utf8)
                let newText = regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
                editor.replaceDocumentText(newText, actionName: String(localized: "Replace in Project"))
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
            originals[url] = data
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

        lastProjectReplace = originals.isEmpty ? nil : originals
        GitState.shared.refresh(root: rootURL)
        runProjectSearch()

        var detail = ""
        if !skipped.isEmpty { detail += String(localized: "Skipped because of unsaved changes: \(skipped.joined(separator: ", ")).\n") }
        if !failures.isEmpty { detail += String(localized: "Couldn’t modify: \(failures.joined(separator: ", ")).") }
        if detail.isEmpty {
            showStatus(String(localized: "\(replacedCount) replacements in \(changedFiles) files"))
        } else {
            showMessage(String(localized: "\(replacedCount) replacements in \(changedFiles) files"), detail: detail)
        }
    }

    /// Devuelve los archivos al estado anterior al último «Replace All» (los abiertos con sus cambios sin guardar se saltan).
    func undoProjectReplace() {
        guard let originals = lastProjectReplace, !originals.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Undo the last Replace All?")
        alert.informativeText = String(localized: "\(originals.count) files will go back to how they were before the replacement.")
        alert.addButton(withTitle: String(localized: "Undo Replace"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        var restored = 0
        var failures: [String] = []
        for (url, data) in originals {
            let path = url.standardizedFileURL.path(percentEncoded: false)
            if let document = documents.first(where: { $0.url?.standardizedFileURL.path(percentEncoded: false) == path }),
               document.unsupportedReason == nil {
                if document.isDirty { failures.append(url.lastPathComponent); continue }
                let editor = document.editorController(options: AppSettings.shared.editorOptions)
                editor.replaceDocumentText(String(decoding: data, as: UTF8.self), actionName: String(localized: "Undo Replace"))
                if save(document) { restored += 1 } else { failures.append(url.lastPathComponent) }
            } else if (try? data.write(to: url, options: .atomic)) != nil {
                restored += 1
            } else {
                failures.append(url.lastPathComponent)
            }
        }
        lastProjectReplace = nil
        if let rootURL { GitState.shared.refresh(root: rootURL) }
        runProjectSearch()
        if failures.isEmpty {
            showStatus(String(localized: "\(restored) files restored"))
        } else {
            showMessage(String(localized: "\(restored) files restored"), detail: String(localized: "Couldn’t restore: \(failures.joined(separator: ", ")).") )
        }
    }

    // MARK: - Comando `orbita` para la terminal

    #if !ORBITA_STORE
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
            showMessage(String(localized: "Couldn’t prepare the command."), detail: error.localizedDescription)
            return
        }
        let source = temp.path(percentEncoded: false)
        let shellCommand = "mkdir -p /usr/local/bin && cp '\(source)' '\(Workspace.cliPath)' && chmod 755 '\(Workspace.cliPath)'"
        let appleScript = "do shell script \"\(shellCommand)\" with administrator privileges"
        var errorInfo: NSDictionary?
        NSAppleScript(source: appleScript)?.executeAndReturnError(&errorInfo)
        if let errorInfo, (errorInfo[NSAppleScript.errorNumber] as? Int) != -128 {
            showMessage(String(localized: "Couldn’t install the “orbita” command."), detail: (errorInfo[NSAppleScript.errorMessage] as? String) ?? "")
        } else if isCLIInstalled {
            showMessage(String(localized: "“orbita” command installed"), detail: String(localized: "You can now type “orbita .” in Terminal to open the current folder, or “orbita file.php” to open a file."))
        }
    }
    #endif
}
