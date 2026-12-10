import Foundation

/// Cliente LSP mínimo (stdio + JSON-RPC): diagnósticos e «Ir a la definición».
/// Solo se activa si el servidor del lenguaje está instalado (sourcekit-lsp, typescript-language-server,
/// intelephense, pyright-langserver). Si no hay servidor, no hace nada.
@MainActor
final class LSPClient {
    static var clients: [String: LSPClient] = [:]

    static func serverCommand(for language: Language) -> (name: String, args: [String], id: String)? {
        switch language {
        case .swift: return ("sourcekit-lsp", [], "swift")
        case .javascript: return ("typescript-language-server", ["--stdio"], "javascript")
        case .typescript: return ("typescript-language-server", ["--stdio"], "typescript")
        case .php: return ("intelephense", ["--stdio"], "php")
        case .python: return ("pyright-langserver", ["--stdio"], "python")
        default: return nil
        }
    }

    /// Cliente para el lenguaje (arranca el servidor la primera vez); nil si no está instalado.
    static func client(for language: Language, root: URL?) -> LSPClient? {
        guard let spec = serverCommand(for: language) else { return nil }
        let key = spec.name + "|" + (root?.path ?? "")
        if let existing = clients[key] { return existing.isRunning ? existing : nil }
        guard let path = Shell.which(spec.name) else { return nil }
        let client = LSPClient(executable: path, args: spec.args, root: root)
        clients[key] = client
        return client
    }

    static func stopAll() {
        for client in clients.values { client.process.terminate() }
        clients = [:]
    }

    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var buffer = Data()
    private var nextID = 1
    private var pending: [Int: CheckedContinuation<Any?, Never>] = [:]
    private var versions: [String: Int] = [:]
    private var ready = false
    private var queued: [[String: Any]] = []
    var isRunning: Bool { process.isRunning }

    /// Se llama con (ruta del archivo, primer error) cada vez que el servidor envía diagnósticos.
    static var onDiagnostics: ((URL, Linter.Issue?) -> Void)?

    private init(executable: String, args: [String], root: URL?) {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        process.environment = Shell.toolEnvironment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            Task { @MainActor in self?.receive(data) }
        }
        do { try process.run() } catch { return }
        let params: [String: Any] = [
            "processId": Int(ProcessInfo.processInfo.processIdentifier),
            "rootUri": (root?.absoluteString).map { $0 as Any } ?? NSNull(),
            "capabilities": [
                "textDocument": [
                    "publishDiagnostics": [:] as [String: Any],
                    "definition": ["linkSupport": false]
                ]
            ] as [String: Any]
        ]
        Task { @MainActor in
            _ = await self.request("initialize", params)
            self.notify("initialized", [:])
            self.ready = true
            for message in self.queued { self.write(message) }
            self.queued = []
        }
    }

    // MARK: - Transporte

    private func write(_ message: [String: Any]) {
        guard let body = try? JSONSerialization.data(withJSONObject: message) else { return }
        var frame = Data("Content-Length: \(body.count)\r\n\r\n".utf8)
        frame.append(body)
        try? input.fileHandleForWriting.write(contentsOf: frame)
    }

    private func send(_ message: [String: Any]) {
        if ready { write(message) } else { queued.append(message) }
    }

    private func notify(_ method: String, _ params: [String: Any]) {
        let message: [String: Any] = ["jsonrpc": "2.0", "method": method, "params": params]
        if method == "initialized" { write(message) } else { send(message) }
    }

    private func request(_ method: String, _ params: [String: Any]) async -> Any? {
        let id = nextID
        nextID += 1
        return await withCheckedContinuation { continuation in
            pending[id] = continuation
            let message: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": method, "params": params]
            if method == "initialize" || ready { write(message) } else { queued.append(message) }
            // Tiempo máximo de espera.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(8))
                if let continuation = self?.pending.removeValue(forKey: id) { continuation.resume(returning: nil) }
            }
        }
    }

    private func receive(_ data: Data) {
        buffer.append(data)
        while let separator = buffer.range(of: Data("\r\n\r\n".utf8)) {
            let header = String(decoding: buffer[buffer.startIndex..<separator.lowerBound], as: UTF8.self)
            guard let lengthLine = header.split(separator: "\r\n").first(where: { $0.lowercased().hasPrefix("content-length:") }),
                  let length = Int(lengthLine.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) else {
                buffer.removeAll(); return
            }
            let bodyStart = separator.upperBound
            guard buffer.count - (bodyStart - buffer.startIndex) >= length else { return }
            let body = buffer[bodyStart..<(bodyStart + length)]
            buffer = Data(buffer[(bodyStart + length)...])
            if let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] { handle(json) }
        }
    }

    private func handle(_ json: [String: Any]) {
        if let id = json["id"] as? Int, json["method"] == nil {
            pending.removeValue(forKey: id)?.resume(returning: json["result"])
            return
        }
        if let id = json["id"], json["method"] != nil {
            // Peticiones del servidor (registro de capacidades, etc.): se responden vacías.
            write(["jsonrpc": "2.0", "id": id, "result": NSNull()])
            return
        }
        guard json["method"] as? String == "textDocument/publishDiagnostics",
              let params = json["params"] as? [String: Any],
              let uri = params["uri"] as? String, let url = URL(string: uri) else { return }
        let items = (params["diagnostics"] as? [[String: Any]]) ?? []
        // severity 1 = error
        let first = items.first { ($0["severity"] as? Int ?? 1) == 1 }
        var issue: Linter.Issue?
        if let first {
            let line = ((first["range"] as? [String: Any])?["start"] as? [String: Any])?["line"] as? Int
            issue = Linter.Issue(line: line.map { $0 + 1 }, message: String((first["message"] as? String ?? "").prefix(200)))
        }
        LSPClient.onDiagnostics?(url, issue)
    }

    // MARK: - API

    /// Abre o actualiza el documento en el servidor (texto completo).
    func sync(url: URL, text: String, languageID: String) {
        let uri = url.absoluteString
        if let version = versions[uri] {
            versions[uri] = version + 1
            notify("textDocument/didChange", [
                "textDocument": ["uri": uri, "version": version + 1],
                "contentChanges": [["text": text]]
            ])
        } else {
            versions[uri] = 1
            notify("textDocument/didOpen", [
                "textDocument": ["uri": uri, "languageId": languageID, "version": 1, "text": text]
            ])
        }
    }

    /// Posición de la definición del símbolo (línea y columna base 0).
    func definition(url: URL, line: Int, character: Int) async -> (url: URL, line: Int, character: Int)? {
        let result = await request("textDocument/definition", [
            "textDocument": ["uri": url.absoluteString],
            "position": ["line": line, "character": character]
        ])
        let location: [String: Any]?
        if let array = result as? [[String: Any]] { location = array.first } else { location = result as? [String: Any] }
        guard let location else { return nil }
        let uriText = (location["uri"] ?? location["targetUri"]) as? String
        let range = (location["range"] ?? location["targetSelectionRange"]) as? [String: Any]
        let start = range?["start"] as? [String: Any]
        guard let uriText, let target = URL(string: uriText), target.isFileURL,
              let line = start?["line"] as? Int, let character = start?["character"] as? Int else { return nil }
        return (target, line, character)
    }
}

extension Workspace {
    /// Envía el documento al servidor LSP (si lo hay) para recibir diagnósticos.
    func syncLSP(_ document: EditorDocument) {
        guard let url = document.url, document.unsupportedReason == nil,
              let spec = LSPClient.serverCommand(for: document.language),
              let client = LSPClient.client(for: document.language, root: rootURL) else { return }
        if LSPClient.onDiagnostics == nil {
            LSPClient.onDiagnostics = { [weak self] fileURL, issue in
                guard let self,
                      let doc = self.documents.first(where: { $0.url?.standardizedFileURL == fileURL.standardizedFileURL }),
                      doc.lintIssue == nil || issue != nil else { return }
                doc.lintIssue = issue
                doc.existingController?.setLintError(line: issue?.line)
            }
        }
        client.sync(url: url, text: document.currentText(), languageID: spec.id)
    }

    /// Salta a la definición del símbolo bajo el cursor usando el servidor LSP.
    func goToDefinition() {
        guard let document = selectedDocument, let url = document.url,
              let controller = document.existingController,
              let client = LSPClient.client(for: document.language, root: rootURL) else {
            NSSound.beep(); return
        }
        let text = document.currentText() as NSString
        let offset = min(controller.textView.selectedRange().location, text.length)
        let before = text.substring(to: offset) as NSString
        let line = before.components(separatedBy: "\n").count - 1
        let lineStart = before.range(of: "\n", options: .backwards).upperBound
        let character = offset - (before.range(of: "\n", options: .backwards).location == NSNotFound ? 0 : lineStart)
        client.sync(url: url, text: text as String, languageID: LSPClient.serverCommand(for: document.language)?.id ?? "plain")
        Task { @MainActor in
            guard let target = await client.definition(url: url, line: line, character: character) else { NSSound.beep(); return }
            let content = (try? String(contentsOf: target.url, encoding: .utf8)) ?? ""
            let ns = content as NSString
            var location = 0
            var current = 0
            while current < target.line, location < ns.length {
                let range = ns.lineRange(for: NSRange(location: location, length: 0))
                location = NSMaxRange(range)
                current += 1
            }
            openFile(target.url, reveal: NSRange(location: min(location + target.character, ns.length), length: 0))
        }
    }
}
