import Foundation

/// Formatear documento: JSON con un formateador propio (conserva el orden de las claves)
/// y el resto con Prettier si está instalado.
enum CodeFormatter {
    enum Outcome {
        case formatted(String)
        case unchanged
        case failed(String)
    }

    static func format(text: String, url: URL?, language: Language, tabWidth: Int, useTabs: Bool) async -> Outcome {
        if language == .json {
            do {
                let result = try JSONPrettyPrinter(text: text, indent: useTabs ? "\t" : String(repeating: " ", count: tabWidth)).format()
                return result == text ? .unchanged : .formatted(result)
            } catch {
                return .failed(String(localized: "El JSON no es válido: no se puede formatear."))
            }
        }

        guard let parser = prettierParser(for: language, url: url) else {
            return .failed(String(localized: "No hay formateador para \(language.displayName)."))
        }
        guard let prettier = Shell.which("prettier") else {
            return .failed(String(localized: "Para formatear \(language.displayName) hace falta Prettier. Instálalo con «npm install -g prettier» (o «brew install prettier») y vuelve a probar."))
        }

        var arguments = ["--parser", parser, "--tab-width", "\(tabWidth)"]
        if useTabs { arguments.append("--use-tabs") }
        if let url { arguments += ["--stdin-filepath", url.path(percentEncoded: false)] }
        let cwd = url?.deletingLastPathComponent()
        guard let result = await Shell.run(prettier, arguments, cwd: cwd, input: Data(text.utf8)) else {
            return .failed(String(localized: "No se ha podido ejecutar Prettier."))
        }
        guard result.succeeded else {
            let message = result.error.split(separator: "\n").first.map(String.init) ?? String(localized: "Prettier ha fallado.")
            return .failed(message)
        }
        return result.output == text ? .unchanged : .formatted(result.output)
    }

    private static func prettierParser(for language: Language, url: URL?) -> String? {
        let ext = url?.pathExtension.lowercased() ?? ""
        switch language {
        case .javascript: return "babel"
        case .typescript: return "typescript"
        case .css: return ext == "scss" ? "scss" : (ext == "less" ? "less" : "css")
        case .html: return ext == "vue" ? "vue" : (["xml", "svg", "plist"].contains(ext) ? nil : "html")
        case .markdown: return "markdown"
        case .yaml: return "yaml"
        case .php: return Shell.which("prettier").flatMap { _ in hasPHPPlugin ? "php" : nil }
        default: return nil
        }
    }

    /// Prettier solo formatea PHP con el plugin @prettier/plugin-php.
    private static var hasPHPPlugin: Bool {
        guard let npm = Shell.which("npm"),
              let result = Shell.runSync(npm, ["root", "-g"]),
              result.succeeded else { return false }
        let root = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return FileManager.default.fileExists(atPath: root + "/@prettier/plugin-php")
    }
}

/// Formateador de JSON que conserva el orden original de las claves.
struct JSONPrettyPrinter {
    struct InvalidJSON: Error {}

    private let scalars: [Unicode.Scalar]
    private let indent: String
    private var position = 0

    init(text: String, indent: String) {
        self.scalars = Array(text.unicodeScalars)
        self.indent = indent
    }

    func format() throws -> String {
        var copy = self
        var output = ""
        copy.skipWhitespace()
        try copy.value(into: &output, depth: 0)
        copy.skipWhitespace()
        guard copy.position == copy.scalars.count else { throw InvalidJSON() }
        // Validación extra con el analizador del sistema.
        _ = try JSONSerialization.jsonObject(with: Data(output.utf8), options: [.fragmentsAllowed])
        return output + "\n"
    }

    private mutating func skipWhitespace() {
        while position < scalars.count, [" ", "\n", "\r", "\t"].contains(scalars[position]) {
            position += 1
        }
    }

    private func pad(_ depth: Int) -> String {
        String(repeating: indent, count: depth)
    }

    private mutating func value(into output: inout String, depth: Int) throws {
        guard position < scalars.count else { throw InvalidJSON() }
        switch scalars[position] {
        case "{":
            position += 1
            skipWhitespace()
            if position < scalars.count, scalars[position] == "}" {
                position += 1
                output += "{}"
                return
            }
            output += "{\n"
            while true {
                skipWhitespace()
                output += pad(depth + 1)
                try string(into: &output)
                skipWhitespace()
                guard position < scalars.count, scalars[position] == ":" else { throw InvalidJSON() }
                position += 1
                output += ": "
                skipWhitespace()
                try value(into: &output, depth: depth + 1)
                skipWhitespace()
                guard position < scalars.count else { throw InvalidJSON() }
                if scalars[position] == "," {
                    position += 1
                    output += ",\n"
                } else if scalars[position] == "}" {
                    position += 1
                    output += "\n" + pad(depth) + "}"
                    return
                } else {
                    throw InvalidJSON()
                }
            }
        case "[":
            position += 1
            skipWhitespace()
            if position < scalars.count, scalars[position] == "]" {
                position += 1
                output += "[]"
                return
            }
            output += "[\n"
            while true {
                skipWhitespace()
                output += pad(depth + 1)
                try value(into: &output, depth: depth + 1)
                skipWhitespace()
                guard position < scalars.count else { throw InvalidJSON() }
                if scalars[position] == "," {
                    position += 1
                    output += ",\n"
                } else if scalars[position] == "]" {
                    position += 1
                    output += "\n" + pad(depth) + "]"
                    return
                } else {
                    throw InvalidJSON()
                }
            }
        case "\"":
            try string(into: &output)
        default:
            // Números, true, false, null: se copian tal cual.
            let start = position
            while position < scalars.count {
                let scalar = scalars[position]
                if [",", "}", "]", " ", "\n", "\r", "\t"].contains(scalar) { break }
                position += 1
            }
            guard position > start else { throw InvalidJSON() }
            var token = ""
            token.unicodeScalars.append(contentsOf: scalars[start..<position])
            output += token
        }
    }

    private mutating func string(into output: inout String) throws {
        guard position < scalars.count, scalars[position] == "\"" else { throw InvalidJSON() }
        let start = position
        position += 1
        while position < scalars.count {
            let scalar = scalars[position]
            if scalar == "\\" {
                position += 2
                continue
            }
            position += 1
            if scalar == "\"" {
                var token = ""
                token.unicodeScalars.append(contentsOf: scalars[start..<position])
                output += token
                return
            }
        }
        throw InvalidJSON()
    }
}
