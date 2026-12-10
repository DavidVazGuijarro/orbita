import AppKit

/// Extensiones sencillas: temas y fragmentos (snippets) que se dejan como archivos JSON en una carpeta.
/// Carpeta: Application Support/Orbita/Extensions. Se cargan al iniciar o con «Reload Extensions» en Ajustes.
///
///   Tema (`nombre.theme.json`):
///   { "name": "Mi tema", "dark": true, "foreground": "#d4d4d4", "background": "#1e1e1e",
///     "currentLine": "#2a2a2a", "gutter": "#858585",
///     "tokens": { "keyword": "#c586c0", "string": "#ce9178", "comment": "#6a9955" } }
///   Fragmentos (`nombre.snippets.json`):
///   { "language": "php", "snippets": { "fore": "foreach ($${1:items} as $${2:item}) {\n\t$0\n}" } }
///   («language» es opcional: sin él, valen para todos los lenguajes.)
enum UserExtensions {
    static var folder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("Orbita/Extensions", isDirectory: true)
    }

    /// Temas y fragmentos cargados (se leen la primera vez que se piden).
    static var themes: [EditorPalette] = scanThemes()
    static var snippets: [String: [String: String]] = scanSnippets()   // lenguaje ("*" = todos) -> atajo -> cuerpo

    static func reload() {
        themes = scanThemes()
        snippets = scanSnippets()
    }

    static func snippet(named name: String, language: Language) -> String? {
        snippets[language.rawValue]?[name] ?? snippets["*"]?[name]
    }

    /// Abre la carpeta en el Finder (la crea con un tema de ejemplo si aún no existe).
    static func openFolder() {
        let fm = FileManager.default
        if !fm.fileExists(atPath: folder.path(percentEncoded: false)) {
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let example = """
            {
              "name": "Ejemplo",
              "dark": true,
              "foreground": "#d4d4d4",
              "background": "#1e1e1e",
              "currentLine": "#2a2d2e",
              "gutter": "#858585",
              "tokens": { "keyword": "#c586c0", "type": "#4ec9b0", "string": "#ce9178", "number": "#b5cea8", "comment": "#6a9955", "function": "#dcdcaa" }
            }
            """
            try? example.write(to: folder.appendingPathComponent("ejemplo.theme.json"), atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(folder)
    }

    // MARK: - Lectura

    private static func files(ending suffix: String) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasSuffix(suffix) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func color(_ text: Any?) -> NSColor? {
        guard var hex = text as? String else { return nil }
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        return NSColor(hex: value)
    }

    private static func kind(_ name: String) -> TokenKind? {
        switch name {
        case "keyword": return .keyword
        case "type": return .type
        case "string": return .string
        case "number": return .number
        case "comment": return .comment
        case "property": return .property
        case "tag": return .tag
        case "attribute": return .attribute
        case "variable": return .variable
        case "function": return .function
        case "meta": return .meta
        case "heading": return .heading
        case "link": return .link
        default: return nil
        }
    }

    private static func scanThemes() -> [EditorPalette] {
        var result: [EditorPalette] = []
        for file in files(ending: ".theme.json") {
            guard let data = try? Data(contentsOf: file), data.count < 100_000,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let background = color(json["background"]), let foreground = color(json["foreground"]) else { continue }
            var tokens: [TokenKind: NSColor] = [:]
            for (key, value) in (json["tokens"] as? [String: Any]) ?? [:] {
                if let kind = kind(key), let c = color(value) { tokens[kind] = c }
            }
            if tokens[.comment] == nil { tokens[.comment] = foreground.withAlphaComponent(0.6) }
            let name = (json["name"] as? String).flatMap { $0.isEmpty ? nil : String($0.prefix(40)) }
                ?? file.deletingPathExtension().deletingPathExtension().lastPathComponent
            let id = "ext-" + file.lastPathComponent.replacingOccurrences(of: ".theme.json", with: "")
            result.append(EditorPalette(
                id: id, name: name, isDark: (json["dark"] as? Bool) ?? (background.greenComponent < 0.5),
                foreground: foreground, background: background,
                currentLine: color(json["currentLine"]) ?? foreground.withAlphaComponent(0.08),
                gutterText: color(json["gutter"]) ?? foreground.withAlphaComponent(0.6),
                colors: tokens))
        }
        return result
    }

    private static func scanSnippets() -> [String: [String: String]] {
        var result: [String: [String: String]] = [:]
        for file in files(ending: ".snippets.json") {
            guard let data = try? Data(contentsOf: file), data.count < 200_000,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let items = json["snippets"] as? [String: String] else { continue }
            let language = (json["language"] as? String)?.lowercased() ?? "*"
            for (name, body) in items where !name.isEmpty && !name.contains(" ") { result[language, default: [:]][name] = body }
        }
        return result
    }
}
