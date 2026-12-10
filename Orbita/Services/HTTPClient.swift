import SwiftUI
import AppKit

/// Petición HTTP escrita en un archivo `.http` / `.rest`:
///
///     @host = https://api.example.com
///     ### Listar
///     GET {{host}}/users
///     Authorization: Bearer abc
///
///     ### Crear
///     POST {{host}}/users
///     Content-Type: application/json
///
///     {"name": "Ana"}
struct HTTPRequestSpec {
    var method: String
    var url: URL
    var headers: [(String, String)]
    var body: String?
}

struct HTTPResponseInfo {
    let title: String
    let status: Int
    let statusText: String
    let milliseconds: Int
    let size: Int
    let headers: [(String, String)]
    let body: String
    let errorText: String?
}

enum HTTPClient {
    private static let methods: Set<String> = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"]

    /// Texto del bloque (entre líneas «###») que contiene el cursor.
    static func block(in text: String, cursor: Int) -> String {
        let lines = text.components(separatedBy: "\n")
        var offset = 0
        var cursorLine = 0
        for (index, line) in lines.enumerated() {
            let length = (line as NSString).length
            if cursor <= offset + length { cursorLine = index; break }
            offset += length + 1
            cursorLine = index
        }
        var start = cursorLine
        while start > 0, !lines[start - 1].hasPrefix("###") { start -= 1 }
        // Si el cursor está sobre la propia línea «###», la petición es la que sigue.
        if lines[cursorLine].hasPrefix("###") { start = cursorLine + 1 }
        var end = max(start, cursorLine)
        if lines[cursorLine].hasPrefix("###") { end = start }
        while end < lines.count, !(end > start && lines[end].hasPrefix("###")) { end += 1 }
        guard start < lines.count else { return "" }
        return lines[start..<min(end, lines.count)].joined(separator: "\n")
    }

    /// Variables `@nombre = valor` del archivo.
    static func variables(in text: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("@"), let equals = trimmed.firstIndex(of: "=") else { continue }
            let name = trimmed[trimmed.index(after: trimmed.startIndex)..<equals].trimmingCharacters(in: .whitespaces)
            let value = trimmed[trimmed.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { result[name] = value }
        }
        return result
    }

    private static func substitute(_ text: String, _ vars: [String: String]) -> String {
        var out = text
        out = out.replacingOccurrences(of: "{{$guid}}", with: UUID().uuidString.lowercased())
        out = out.replacingOccurrences(of: "{{$timestamp}}", with: String(Int(Date().timeIntervalSince1970)))
        for (name, value) in vars { out = out.replacingOccurrences(of: "{{\(name)}}", with: value) }
        return out
    }

    enum ParseError: LocalizedError {
        case empty, badURL(String)
        var errorDescription: String? {
            switch self {
            case .empty: return String(localized: "There’s no request here. Write a line like “GET https://example.com”.")
            case .badURL(let value): return String(localized: "The address isn’t valid: \(value)")
            }
        }
    }

    static func parse(block: String, variables: [String: String]) throws -> HTTPRequestSpec {
        var lines = substitute(block, variables).components(separatedBy: "\n")
        // Saltar comentarios, variables y líneas vacías iniciales.
        while let first = lines.first {
            let t = first.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("#") || t.hasPrefix("//") || t.hasPrefix("@") { lines.removeFirst() } else { break }
        }
        guard let requestLine = lines.first else { throw ParseError.empty }
        lines.removeFirst()
        var parts = requestLine.trimmingCharacters(in: .whitespaces).split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var method = "GET"
        if let first = parts.first, methods.contains(first.uppercased()) { method = first.uppercased(); parts.removeFirst() }
        if let last = parts.last, last.uppercased().hasPrefix("HTTP/") { parts.removeLast() }
        let address = parts.joined(separator: "%20")
        guard !address.isEmpty, let url = URL(string: address), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil else { throw ParseError.badURL(address) }

        var headers: [(String, String)] = []
        while let line = lines.first {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { break }
            lines.removeFirst()
            if t.hasPrefix("#") || t.hasPrefix("//") { continue }
            if let colon = t.firstIndex(of: ":") {
                headers.append((String(t[..<colon]).trimmingCharacters(in: .whitespaces),
                                String(t[t.index(after: colon)...]).trimmingCharacters(in: .whitespaces)))
            }
        }
        var body = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        // Comentarios al final del bloque.
        if body.hasPrefix("#") { body = "" }
        return HTTPRequestSpec(method: method, url: url, headers: headers, body: body.isEmpty ? nil : body)
    }

    static func send(_ spec: HTTPRequestSpec) async -> HTTPResponseInfo {
        let title = "\(spec.method) \(spec.url.absoluteString)"
        var request = URLRequest(url: spec.url)
        request.httpMethod = spec.method
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        for (name, value) in spec.headers { request.setValue(value, forHTTPHeaderField: name) }
        if let body = spec.body, spec.method != "GET", spec.method != "HEAD" {
            request.httpBody = Data(body.utf8)
            if request.value(forHTTPHeaderField: "Content-Type") == nil {
                request.setValue(body.hasPrefix("{") || body.hasPrefix("[") ? "application/json" : "text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
            }
        }
        let started = Date()
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            guard let http = response as? HTTPURLResponse else {
                return HTTPResponseInfo(title: title, status: 0, statusText: "", milliseconds: ms, size: data.count, headers: [], body: "", errorText: nil)
            }
            let headers = http.allHeaderFields.compactMap { key, value -> (String, String)? in
                guard let k = key as? String else { return nil }
                return (k, "\(value)")
            }.sorted { $0.0.lowercased() < $1.0.lowercased() }
            var text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            if data.prefix(4000).contains(0) { text = String(localized: "(binary response, \(data.count) bytes)") }
            // JSON legible.
            if let object = try? JSONSerialization.jsonObject(with: data),
               let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
               let prettyText = String(data: pretty, encoding: .utf8) { text = prettyText }
            return HTTPResponseInfo(title: title, status: http.statusCode,
                                    statusText: HTTPURLResponse.localizedString(forStatusCode: http.statusCode),
                                    milliseconds: ms, size: data.count, headers: headers, body: text, errorText: nil)
        } catch {
            return HTTPResponseInfo(title: title, status: 0, statusText: "", milliseconds: Int(Date().timeIntervalSince(started) * 1000),
                                    size: 0, headers: [], body: "", errorText: error.localizedDescription)
        }
    }
}

extension Workspace {
    /// Envía la petición `.http` donde está el cursor y enseña la respuesta.
    func sendHTTPRequest() {
        guard let editor = activeEditor else { NSSound.beep(); return }
        let view = editor.editingView
        let text = view.string
        let block = HTTPClient.block(in: text, cursor: view.selectedRange().location)
        do {
            let spec = try HTTPClient.parse(block: block, variables: HTTPClient.variables(in: text))
            showStatus(String(localized: "Sending request…"), seconds: 30)
            Task { @MainActor in
                let response = await HTTPClient.send(spec)
                statusMessage = nil
                httpResponse = response
                showHTTPResponse = true
            }
        } catch {
            showMessage(String(localized: "Can’t send the request"), detail: error.localizedDescription)
        }
    }
}

struct HTTPResponseView: View {
    let response: HTTPResponseInfo
    @Environment(\.dismiss) private var dismiss
    @State private var showHeaders = false

    private var statusColor: Color {
        switch response.status {
        case 200..<300: return .green
        case 300..<400: return .orange
        case 0: return .secondary
        default: return .red
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: response.title)
                .font(.system(size: 12, design: .monospaced))
                .lineLimit(2)
                .truncationMode(.middle)
            if let error = response.errorText {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                if error.localizedCaseInsensitiveContains("App Transport Security") || error.localizedCaseInsensitiveContains("secure connection") {
                    Text("Plain http:// addresses only work for local servers (localhost). Use https:// for the rest.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 12) {
                    Text(verbatim: "\(response.status) \(response.statusText)")
                        .font(.headline)
                        .foregroundStyle(statusColor)
                    Text(verbatim: "\(response.milliseconds) ms")
                    Text(verbatim: ByteCountFormatter.string(fromByteCount: Int64(response.size), countStyle: .file))
                    Spacer()
                    Picker("", selection: $showHeaders) {
                        Text("Body").tag(false)
                        Text("Headers").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                .font(.callout)
                ScrollView {
                    Text(verbatim: showHeaders ? response.headers.map { "\($0.0): \($0.1)" }.joined(separator: "\n") : response.body)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
            }
            HStack {
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(showHeaders ? response.headers.map { "\($0.0): \($0.1)" }.joined(separator: "\n") : response.body, forType: .string)
                }
                .disabled(response.errorText != nil)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 640, height: 480)
    }
}
