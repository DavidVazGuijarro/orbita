import Foundation

/// Conversor de Markdown (estilo GitHub) a HTML para la vista previa.
/// Cubre lo habitual: títulos, párrafos, listas (anidadas y de tareas), citas, código, tablas,
/// líneas horizontales, enlaces, imágenes, negrita, cursiva, tachado y código en línea.
enum MarkdownRenderer {
    /// Documento HTML completo con estilos. Las imágenes locales se incrustan como data: URI.
    static func page(markdown: String, baseURL: URL?, title: String) -> String {
        let body = render(markdown, baseURL: baseURL)
        return """
        <!DOCTYPE html>
        <html lang="es"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(MarkdownRenderer.escape(title))</title>
        <style>\(css)</style>
        </head><body><article class="markdown">\(body)</article></body></html>
        """
    }

    static func render(_ markdown: String, baseURL: URL?) -> String {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var parser = BlockParser(lines: lines, baseURL: baseURL)
        return parser.parseBlocks(until: lines.count)
    }

    // MARK: - Bloques

    private struct BlockParser {
        let lines: [String]
        let baseURL: URL?
        var index = 0

        init(lines: [String], baseURL: URL?) {
            self.lines = lines
            self.baseURL = baseURL
        }

        mutating func parseBlocks(until end: Int) -> String {
            var html = ""
            while index < end {
                let line = lines[index]
                let trimmed = line.trimmingCharacters(in: .whitespaces)

                if trimmed.isEmpty {
                    index += 1
                    continue
                }

                // Código con vallas ``` o ~~~
                if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                    let fence = String(trimmed.prefix(3))
                    let language = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
                    index += 1
                    var code: [String] = []
                    while index < end, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                        code.append(lines[index])
                        index += 1
                    }
                    index += 1
                    let className = language.isEmpty ? "" : " class=\"language-\(MarkdownRenderer.escape(language))\""
                    html += "<pre><code\(className)>\(MarkdownRenderer.escape(code.joined(separator: "\n")))</code></pre>\n"
                    continue
                }

                // Títulos #
                if let heading = Self.heading(trimmed) {
                    let id = Self.slug(heading.text)
                    html += "<h\(heading.level) id=\"\(id)\">\(inline(heading.text))</h\(heading.level)>\n"
                    index += 1
                    continue
                }

                // Línea horizontal
                if Self.isRule(trimmed) {
                    html += "<hr>\n"
                    index += 1
                    continue
                }

                // Cita
                if trimmed.hasPrefix(">") {
                    var quoted: [String] = []
                    while index < end {
                        let current = lines[index].trimmingCharacters(in: .whitespaces)
                        if current.hasPrefix(">") {
                            var content = String(current.dropFirst())
                            if content.hasPrefix(" ") { content.removeFirst() }
                            quoted.append(content)
                        } else if !current.isEmpty, !quoted.isEmpty, quoted.last?.isEmpty == false {
                            quoted.append(current) // continuación perezosa
                        } else {
                            break
                        }
                        index += 1
                    }
                    var inner = BlockParser(lines: quoted, baseURL: baseURL)
                    html += "<blockquote>\n\(inner.parseBlocks(until: quoted.count))</blockquote>\n"
                    continue
                }

                // Tabla
                if index + 1 < end, line.contains("|"), Self.isTableSeparator(lines[index + 1]) {
                    html += parseTable(until: end)
                    continue
                }

                // Listas
                if Self.listMarker(line) != nil {
                    html += parseList(until: end)
                    continue
                }

                // Código sangrado (4 espacios)
                if line.hasPrefix("    ") || line.hasPrefix("\t") {
                    var code: [String] = []
                    while index < end, lines[index].hasPrefix("    ") || lines[index].hasPrefix("\t") || lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
                        let current = lines[index]
                        code.append(current.hasPrefix("\t") ? String(current.dropFirst()) : String(current.dropFirst(min(4, current.count))))
                        index += 1
                    }
                    while code.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { code.removeLast() }
                    html += "<pre><code>\(MarkdownRenderer.escape(code.joined(separator: "\n")))</code></pre>\n"
                    continue
                }

                // HTML en bruto en su propia línea
                if trimmed.hasPrefix("<"), let first = trimmed.dropFirst().first, first.isLetter || first == "/" || first == "!" {
                    var raw: [String] = []
                    while index < end, !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
                        raw.append(lines[index])
                        index += 1
                    }
                    html += raw.joined(separator: "\n") + "\n"
                    continue
                }

                // Párrafo (con título subrayado === / ---)
                var paragraph: [String] = []
                while index < end {
                    let current = lines[index]
                    let currentTrimmed = current.trimmingCharacters(in: .whitespaces)
                    if currentTrimmed.isEmpty { break }
                    if !paragraph.isEmpty {
                        if currentTrimmed.allSatisfy({ $0 == "=" }) {
                            html += "<h1 id=\"\(Self.slug(paragraph.joined(separator: " ")))\">\(inline(paragraph.joined(separator: "\n")))</h1>\n"
                            paragraph = []
                            index += 1
                            break
                        }
                        if currentTrimmed.count >= 2, currentTrimmed.allSatisfy({ $0 == "-" }) {
                            html += "<h2 id=\"\(Self.slug(paragraph.joined(separator: " ")))\">\(inline(paragraph.joined(separator: "\n")))</h2>\n"
                            paragraph = []
                            index += 1
                            break
                        }
                        if currentTrimmed.hasPrefix("```") || currentTrimmed.hasPrefix("~~~") || currentTrimmed.hasPrefix(">")
                            || Self.heading(currentTrimmed) != nil || Self.isRule(currentTrimmed) || Self.listMarker(current) != nil {
                            break
                        }
                    }
                    paragraph.append(current)
                    index += 1
                }
                if !paragraph.isEmpty {
                    html += "<p>\(inline(paragraph.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")))</p>\n"
                }
            }
            return html
        }

        private mutating func parseList(until end: Int) -> String {
            guard let first = Self.listMarker(lines[index]) else { return "" }
            let ordered = first.ordered
            let baseIndent = first.indent
            var items: [[String]] = []
            var isLoose = false
            var sawBlank = false

            while index < end {
                let line = lines[index]
                if line.trimmingCharacters(in: .whitespaces).isEmpty {
                    sawBlank = true
                    index += 1
                    continue
                }
                if let marker = Self.listMarker(line), marker.indent <= baseIndent + 1, marker.ordered == ordered {
                    if sawBlank, !items.isEmpty { isLoose = true }
                    sawBlank = false
                    items.append([String(line.dropFirst(marker.contentOffset))])
                    index += 1
                    continue
                }
                let indent = line.prefix(while: { $0 == " " || $0 == "\t" }).count
                if indent > baseIndent, !items.isEmpty {
                    if sawBlank { items[items.count - 1].append("") }
                    sawBlank = false
                    // Quita la sangría de la línea relativa al contenido del elemento.
                    let strip = min(indent, first.contentOffset)
                    items[items.count - 1].append(String(line.dropFirst(strip)))
                    index += 1
                    continue
                }
                if !sawBlank, !items.isEmpty, Self.listMarker(line) == nil {
                    // Continuación perezosa del párrafo del elemento.
                    items[items.count - 1].append(line.trimmingCharacters(in: .whitespaces))
                    index += 1
                    continue
                }
                break
            }

            let tag = ordered ? "ol" : "ul"
            var startAttribute = ""
            if ordered, first.number != 1 { startAttribute = " start=\"\(first.number)\"" }
            var html = "<\(tag)\(startAttribute)>\n"
            for item in items {
                var content = item
                var checkbox = ""
                if let head = content.first {
                    let lowered = head.lowercased()
                    if lowered.hasPrefix("[ ] ") || lowered.hasPrefix("[x] ") {
                        let checked = lowered.hasPrefix("[x]")
                        checkbox = "<input type=\"checkbox\" disabled\(checked ? " checked" : "")> "
                        content[0] = String(head.dropFirst(4))
                    }
                }
                var inner = BlockParser(lines: content, baseURL: baseURL)
                var rendered = inner.parseBlocks(until: content.count)
                if !isLoose {
                    // Listas compactas: sin <p> alrededor del texto.
                    rendered = rendered.replacingOccurrences(of: "<p>", with: "").replacingOccurrences(of: "</p>", with: "")
                }
                let itemClass = checkbox.isEmpty ? "" : " class=\"task\""
                html += "<li\(itemClass)>\(checkbox)\(rendered.trimmingCharacters(in: .whitespacesAndNewlines))</li>\n"
            }
            return html + "</\(tag)>\n"
        }

        private mutating func parseTable(until end: Int) -> String {
            let header = Self.cells(lines[index])
            let alignments = Self.cells(lines[index + 1]).map { cell -> String in
                let left = cell.hasPrefix(":")
                let right = cell.hasSuffix(":")
                if left && right { return " style=\"text-align:center\"" }
                if right { return " style=\"text-align:right\"" }
                return ""
            }
            index += 2
            var html = "<table>\n<thead><tr>"
            for (column, cell) in header.enumerated() {
                html += "<th\(column < alignments.count ? alignments[column] : "")>\(inline(cell))</th>"
            }
            html += "</tr></thead>\n<tbody>\n"
            while index < end {
                let line = lines[index]
                guard line.contains("|"), !line.trimmingCharacters(in: .whitespaces).isEmpty else { break }
                let row = Self.cells(line)
                html += "<tr>"
                for column in 0..<header.count {
                    let cell = column < row.count ? row[column] : ""
                    html += "<td\(column < alignments.count ? alignments[column] : "")>\(inline(cell))</td>"
                }
                html += "</tr>\n"
                index += 1
            }
            return html + "</tbody></table>\n"
        }

        func inline(_ text: String) -> String {
            InlineParser(baseURL: baseURL).render(text)
        }

        // MARK: Utilidades de bloque

        static func heading(_ trimmed: String) -> (level: Int, text: String)? {
            let hashes = trimmed.prefix(while: { $0 == "#" }).count
            guard (1...6).contains(hashes) else { return nil }
            let rest = trimmed.dropFirst(hashes)
            guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
            var text = rest.trimmingCharacters(in: .whitespaces)
            // Quita los # de cierre opcionales.
            while text.hasSuffix("#") { text.removeLast() }
            return (hashes, text.trimmingCharacters(in: .whitespaces))
        }

        static func isRule(_ trimmed: String) -> Bool {
            let compact = trimmed.replacingOccurrences(of: " ", with: "")
            guard compact.count >= 3, let first = compact.first, "-*_".contains(first) else { return false }
            return compact.allSatisfy { $0 == first }
        }

        static func isTableSeparator(_ line: String) -> Bool {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.contains("-") else { return false }
            return trimmed.allSatisfy { "|:- \t".contains($0) } && trimmed.contains("|")
        }

        static func cells(_ line: String) -> [String] {
            var trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("|") { trimmed.removeFirst() }
            if trimmed.hasSuffix("|") && !trimmed.hasSuffix("\\|") { trimmed.removeLast() }
            var cells: [String] = []
            var current = ""
            var previous: Character = " "
            for character in trimmed {
                if character == "|" && previous != "\\" {
                    cells.append(current.trimmingCharacters(in: .whitespaces))
                    current = ""
                } else {
                    current.append(character)
                }
                previous = character
            }
            cells.append(current.trimmingCharacters(in: .whitespaces))
            return cells.map { $0.replacingOccurrences(of: "\\|", with: "|") }
        }

        struct ListMarker {
            let indent: Int
            let ordered: Bool
            let number: Int
            let contentOffset: Int
        }

        static func listMarker(_ line: String) -> ListMarker? {
            let characters = Array(line)
            var position = 0
            var indent = 0
            while position < characters.count, characters[position] == " " || characters[position] == "\t" {
                indent += characters[position] == "\t" ? 4 : 1
                position += 1
            }
            guard position < characters.count else { return nil }
            let marker = characters[position]
            if marker == "-" || marker == "*" || marker == "+" {
                guard position + 1 < characters.count, characters[position + 1] == " " else { return nil }
                // «* * *» es una línea horizontal, no una lista.
                if isRule(line.trimmingCharacters(in: .whitespaces)) { return nil }
                return ListMarker(indent: indent, ordered: false, number: 0, contentOffset: position + 2)
            }
            var digits = ""
            var cursor = position
            while cursor < characters.count, characters[cursor].isASCII, characters[cursor].isNumber, digits.count < 9 {
                digits.append(characters[cursor])
                cursor += 1
            }
            guard !digits.isEmpty, cursor + 1 < characters.count,
                  characters[cursor] == "." || characters[cursor] == ")",
                  characters[cursor + 1] == " " else { return nil }
            return ListMarker(indent: indent, ordered: true, number: Int(digits) ?? 1, contentOffset: cursor + 2)
        }

        static func slug(_ text: String) -> String {
            let lowered = text.lowercased()
            var result = ""
            for character in lowered {
                if character.isLetter || character.isNumber { result.append(character) }
                else if character == " " || character == "-" { result.append("-") }
            }
            return MarkdownRenderer.escape(result)
        }
    }

    // MARK: - En línea

    private struct InlineParser {
        let baseURL: URL?

        func render(_ text: String) -> String {
            let characters = Array(text)
            var html = ""
            var position = 0
            var buffer = ""

            func flush() {
                html += emphasis(buffer)
                buffer = ""
            }

            while position < characters.count {
                let character = characters[position]

                // Escape con barra invertida
                if character == "\\", position + 1 < characters.count, "\\`*_{}[]()#+-.!|~<>".contains(characters[position + 1]) {
                    let scalar = characters[position + 1].unicodeScalars.first?.value ?? 0
                    buffer += "\u{E000}\(scalar)\u{E001}"
                    position += 2
                    continue
                }

                // Salto de línea forzado (dos espacios o barra al final)
                if character == "\n" {
                    if buffer.hasSuffix("  ") {
                        buffer = String(buffer.dropLast(2))
                        flush()
                        html += "<br>\n"
                    } else {
                        buffer.append("\n")
                    }
                    position += 1
                    continue
                }

                // Código en línea
                if character == "`" {
                    var ticks = 0
                    while position + ticks < characters.count, characters[position + ticks] == "`" { ticks += 1 }
                    if let close = find(characters, from: position + ticks, run: ticks) {
                        flush()
                        let code = String(characters[(position + ticks)..<close]).trimmingCharacters(in: .whitespaces)
                        html += "<code>\(MarkdownRenderer.escape(code))</code>"
                        position = close + ticks
                        continue
                    }
                    buffer += String(repeating: "`", count: ticks)
                    position += ticks
                    continue
                }

                // Imagen ![alt](src) y enlace [texto](href)
                if character == "!" || character == "[" {
                    let isImage = character == "!"
                    let open = isImage ? position + 1 : position
                    if open < characters.count, characters[open] == "[",
                       let closeBracket = matching(characters, from: open, open: "[", close: "]"),
                       closeBracket + 1 < characters.count, characters[closeBracket + 1] == "(",
                       let closeParen = matching(characters, from: closeBracket + 1, open: "(", close: ")") {
                        flush()
                        let label = String(characters[(open + 1)..<closeBracket])
                        var target = String(characters[(closeBracket + 2)..<closeParen]).trimmingCharacters(in: .whitespaces)
                        var title = ""
                        if let quote = target.firstIndex(of: "\""), target.hasSuffix("\"") {
                            title = String(target[target.index(after: quote)..<target.index(before: target.endIndex)])
                            target = String(target[..<quote]).trimmingCharacters(in: .whitespaces)
                        }
                        if target.hasPrefix("<") && target.hasSuffix(">") { target = String(target.dropFirst().dropLast()) }
                        let titleAttribute = title.isEmpty ? "" : " title=\"\(MarkdownRenderer.escape(title))\""
                        if isImage {
                            html += "<img src=\"\(MarkdownRenderer.escape(imageSource(target)))\" alt=\"\(MarkdownRenderer.escape(label))\"\(titleAttribute)>"
                        } else {
                            html += "<a href=\"\(MarkdownRenderer.escape(target))\"\(titleAttribute)>\(render(label))</a>"
                        }
                        position = closeParen + 1
                        continue
                    }
                }

                // Enlace automático <https://…>
                if character == "<", let close = characters[position...].firstIndex(of: ">") {
                    let inside = String(characters[(position + 1)..<close])
                    if inside.hasPrefix("http://") || inside.hasPrefix("https://") || inside.hasPrefix("mailto:") {
                        flush()
                        html += "<a href=\"\(MarkdownRenderer.escape(inside))\">\(MarkdownRenderer.escape(inside))</a>"
                        position = close + 1
                        continue
                    }
                    // Etiqueta HTML en línea: se deja pasar.
                    if let next = inside.first, next.isLetter || next == "/" {
                        flush()
                        html += "<\(inside)>"
                        position = close + 1
                        continue
                    }
                }

                buffer.append(character)
                position += 1
            }
            flush()
            return restoreEscapes(html)
        }

        /// Devuelve los caracteres escapados con «\\» (guardados como marcadores para que no cuenten como formato).
        private func restoreEscapes(_ html: String) -> String {
            guard html.contains("\u{E000}") else { return html }
            var result = ""
            var remaining = Substring(html)
            while let start = remaining.firstIndex(of: "\u{E000}") {
                result += remaining[..<start]
                let afterStart = remaining.index(after: start)
                guard let end = remaining[afterStart...].firstIndex(of: "\u{E001}") else {
                    remaining = remaining[afterStart...]
                    continue
                }
                if let value = UInt32(remaining[afterStart..<end]), let scalar = Unicode.Scalar(value) {
                    result += MarkdownRenderer.escape(String(Character(scalar)))
                }
                remaining = remaining[remaining.index(after: end)...]
            }
            result += remaining
            return result
        }

        /// Imagen local → data: URI (la vista previa no tiene acceso a los archivos).
        private func imageSource(_ target: String) -> String {
            if target.hasPrefix("http://") || target.hasPrefix("https://") || target.hasPrefix("data:") { return target }
            let path = target.removingPercentEncoding ?? target
            let fileURL: URL
            if path.hasPrefix("/") {
                fileURL = URL(fileURLWithPath: path)
            } else if let baseURL {
                fileURL = baseURL.appendingPathComponent(path)
            } else {
                return target
            }
            guard let data = try? Data(contentsOf: fileURL), data.count < 15 * 1024 * 1024 else { return target }
            let mime: String
            switch fileURL.pathExtension.lowercased() {
            case "png": mime = "image/png"
            case "jpg", "jpeg": mime = "image/jpeg"
            case "gif": mime = "image/gif"
            case "svg": mime = "image/svg+xml"
            case "webp": mime = "image/webp"
            case "bmp": mime = "image/bmp"
            case "ico": mime = "image/x-icon"
            default: mime = "application/octet-stream"
            }
            return "data:\(mime);base64,\(data.base64EncodedString())"
        }

        private func find(_ characters: [Character], from start: Int, run: Int) -> Int? {
            var position = start
            while position < characters.count {
                if characters[position] == "`" {
                    var count = 0
                    while position + count < characters.count, characters[position + count] == "`" { count += 1 }
                    if count == run { return position }
                    position += count
                } else {
                    position += 1
                }
            }
            return nil
        }

        private func matching(_ characters: [Character], from start: Int, open: Character, close: Character) -> Int? {
            var depth = 0
            var position = start
            while position < characters.count {
                let character = characters[position]
                if character == "\\" { position += 2; continue }
                if character == open { depth += 1 }
                if character == close {
                    depth -= 1
                    if depth == 0 { return position }
                }
                position += 1
            }
            return nil
        }

        /// Negrita, cursiva, tachado y URLs sueltas sobre texto ya sin código ni enlaces.
        private func emphasis(_ text: String) -> String {
            guard !text.isEmpty else { return "" }
            var result = MarkdownRenderer.escape(text)
            result = replace(result, pattern: #"(\*\*\*|___)(?=\S)(.+?)(?<=\S)\1"#, template: "<strong><em>$2</em></strong>")
            result = replace(result, pattern: #"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#, template: "<strong>$2</strong>")
            result = replace(result, pattern: #"\*(?=\S)(.+?)(?<=\S)\*"#, template: "<em>$1</em>")
            result = replace(result, pattern: #"(?<![\w])_(?=\S)(.+?)(?<=\S)_(?![\w])"#, template: "<em>$1</em>")
            result = replace(result, pattern: #"~~(?=\S)(.+?)(?<=\S)~~"#, template: "<del>$1</del>")
            result = replace(result, pattern: #"(?<!["'=])\b(https?://[^\s<]+[^\s<.,;:!?)\]'"])"#, template: "<a href=\"$1\">$1</a>")
            return result
        }

        private func replace(_ text: String, pattern: String, template: String) -> String {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return text }
            return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
        }
    }

    static func escape(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            default: result.append(character)
            }
        }
        return result
    }

    private static let css = """
    :root { color-scheme: light dark; }
    body { margin: 0; background: #ffffff; color: #1f2328;
      font: 15px/1.6 -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif; }
    .markdown { max-width: 860px; margin: 0 auto; padding: 28px 32px 60px; word-wrap: break-word; }
    h1, h2, h3, h4, h5, h6 { margin: 1.4em 0 0.6em; line-height: 1.25; font-weight: 600; }
    h1 { font-size: 2em; padding-bottom: .3em; border-bottom: 1px solid #d1d9e0; }
    h2 { font-size: 1.5em; padding-bottom: .3em; border-bottom: 1px solid #d1d9e0; }
    h3 { font-size: 1.25em; } h4 { font-size: 1em; } h5 { font-size: .875em; } h6 { font-size: .85em; color: #59636e; }
    .markdown > :first-child { margin-top: 0; }
    p, ul, ol, blockquote, pre, table { margin: 0 0 16px; }
    a { color: #0969da; text-decoration: none; } a:hover { text-decoration: underline; }
    code { font: 85% ui-monospace, "SF Mono", Menlo, monospace; background: rgba(129,139,152,.15);
      padding: .2em .4em; border-radius: 6px; }
    pre { background: #f6f8fa; padding: 14px 16px; border-radius: 8px; overflow: auto; line-height: 1.45; }
    pre code { background: none; padding: 0; font-size: 85%; }
    blockquote { margin-left: 0; padding: 0 1em; color: #59636e; border-left: .25em solid #d1d9e0; }
    ul, ol { padding-left: 2em; } li + li { margin-top: .25em; }
    li.task { list-style: none; margin-left: -1.4em; } li.task input { margin-right: .4em; }
    hr { height: 3px; border: 0; background: #d1d9e0; margin: 24px 0; }
    table { border-collapse: collapse; display: block; overflow: auto; }
    th, td { border: 1px solid #d1d9e0; padding: 6px 13px; }
    th { font-weight: 600; } tr:nth-child(2n) td { background: #f6f8fa; }
    img { max-width: 100%; border-radius: 4px; }
    del { color: #59636e; }
    @media (prefers-color-scheme: dark) {
      body { background: #0d1117; color: #e6edf3; }
      h1, h2, th, td, hr { border-color: #3d444d; } hr { background: #3d444d; }
      h6, blockquote, del { color: #9198a1; } blockquote { border-color: #3d444d; }
      a { color: #4493f8; } pre, tr:nth-child(2n) td { background: #151b23; }
    }
    """
}
