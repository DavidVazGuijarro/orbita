import Foundation

/// Comprueba la sintaxis al guardar (php -l, node --check, JSON).
enum Linter {
    struct Issue: Equatable {
        let line: Int?
        let message: String
    }

    /// nil = sin errores o lenguaje no soportado.
    static func check(text: String, url: URL?, language: Language) async -> Issue? {
        switch language {
        case .json:
            return checkJSON(text)
        case .php:
            guard let php = Shell.which("php") else { return nil }
            guard let result = await Shell.run(php, ["-l", "-d", "display_errors=1"], input: Data(text.utf8)) else { return nil }
            if result.succeeded { return nil }
            return parse(output: result.output + "\n" + result.error,
                         pattern: #"(?:Parse error|Fatal error|syntax error)[^\n]*?on line (\d+)"#,
                         fallback: String(localized: "Error de sintaxis PHP"))
        case .javascript:
            guard let node = Shell.which("node") else { return nil }
            // node --check necesita un archivo: se usa uno temporal con el contenido actual.
            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent("orbita-lint-\(UUID().uuidString)")
                .appendingPathExtension(url?.pathExtension == "mjs" ? "mjs" : "js")
            do { try text.write(to: temp, atomically: true, encoding: .utf8) } catch { return nil }
            defer { try? FileManager.default.removeItem(at: temp) }
            guard let result = await Shell.run(node, ["--check", temp.path(percentEncoded: false)]) else { return nil }
            if result.succeeded { return nil }
            return parse(output: result.error,
                         pattern: #":(\d+)\n"#,
                         fallback: String(localized: "Error de sintaxis JavaScript"),
                         messagePattern: #"(SyntaxError:[^\n]*)"#)
        default:
            return nil
        }
    }

    private static func checkJSON(_ text: String) -> Issue? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        do {
            _ = try JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])
            return nil
        } catch {
            let nsError = error as NSError
            let description = (nsError.userInfo[NSDebugDescriptionErrorKey] as? String) ?? nsError.localizedDescription
            var line: Int?
            if let regex = try? NSRegularExpression(pattern: #"line (\d+)"#),
               let match = regex.firstMatch(in: description, range: NSRange(description.startIndex..., in: description)),
               let range = Range(match.range(at: 1), in: description) {
                line = Int(description[range])
            } else if let index = nsError.userInfo["NSJSONSerializationErrorIndex"] as? Int {
                let prefix = text.utf8.prefix(index)
                line = prefix.reduce(1) { $1 == UInt8(ascii: "\n") ? $0 + 1 : $0 }
            }
            return Issue(line: line, message: String(localized: "JSON no válido"))
        }
    }

    private static func parse(output: String, pattern: String, fallback: String, messagePattern: String? = nil) -> Issue {
        let nsOutput = output as NSString
        var line: Int?
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: output, range: NSRange(location: 0, length: nsOutput.length)) {
            line = Int(nsOutput.substring(with: match.range(at: 1)))
        }
        var message = fallback
        let firstLine = output
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && !$0.hasPrefix("Errors parsing") && !$0.hasPrefix("No syntax errors") }
        if let messagePattern,
           let regex = try? NSRegularExpression(pattern: messagePattern),
           let match = regex.firstMatch(in: output, range: NSRange(location: 0, length: nsOutput.length)) {
            message = nsOutput.substring(with: match.range(at: 1))
        } else if let firstLine {
            message = firstLine
                .replacingOccurrences(of: "PHP Parse error:  ", with: "")
                .replacingOccurrences(of: "Parse error: ", with: "")
                .replacingOccurrences(of: " in Standard input code", with: "")
                .replacingOccurrences(of: " in - ", with: " ")
        }
        if message.count > 160 { message = String(message.prefix(160)) + "…" }
        return Issue(line: line, message: message)
    }
}
