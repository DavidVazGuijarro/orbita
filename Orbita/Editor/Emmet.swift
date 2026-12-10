import Foundation

/// Abreviaturas tipo Emmet: `ul>li.item*3` + Tab se convierte en HTML; `m10-20` + Tab, en CSS.
enum Emmet {
    /// Marca interna de dónde debe quedar el cursor.
    static let marker = "\u{1}"

    // MARK: - HTML

    private static let voidTags: Set<String> = ["br", "hr", "img", "input", "meta", "link", "area", "base", "col", "embed", "source", "track", "wbr"]

    /// Palabras sueltas que se expanden como etiqueta (otras palabras no, para no molestar al sangrar con Tab).
    private static let knownTags: Set<String> = [
        "a", "abbr", "article", "aside", "audio", "b", "blockquote", "body", "br", "button", "canvas", "code", "div", "em", "footer", "form",
        "h1", "h2", "h3", "h4", "h5", "h6", "head", "header", "hr", "html", "i", "iframe", "img", "input", "label", "li", "link", "main",
        "meta", "nav", "ol", "option", "p", "pre", "script", "section", "select", "small", "span", "strong", "style", "svg", "table",
        "tbody", "td", "textarea", "th", "thead", "title", "tr", "ul", "video"
    ]

    private static let defaultAttributes: [String: [(String, String)]] = [
        "a": [("href", "")],
        "img": [("src", ""), ("alt", "")],
        "input": [("type", "text")],
        "link": [("rel", "stylesheet"), ("href", "")],
        "form": [("action", "")],
        "label": [("for", "")]
    ]

    private final class Node {
        var name: String?
        var id: String?
        var classes: [String] = []
        var attributes: [(String, String)] = []
        var text: String?
        var count = 1
        var children: [Node] = []
        var isGroup = false
    }

    private struct Parser {
        let chars: [Character]
        var pos = 0

        init(_ text: String) { chars = Array(text) }

        var peek: Character? { pos < chars.count ? chars[pos] : nil }

        mutating func readWord() -> String {
            var word = ""
            while let c = peek, c.isLetter || c.isNumber || c == "-" || c == "_" || c == "$" {
                word.append(c)
                pos += 1
            }
            return word
        }

        mutating func readUntil(_ end: Character) -> String? {
            var value = ""
            while let c = peek {
                pos += 1
                if c == end { return value }
                value.append(c)
            }
            return nil
        }

        static func parseAttributes(_ source: String) -> [(String, String)] {
            var result: [(String, String)] = []
            var chars = Array(source)[...]
            while !chars.isEmpty {
                while chars.first == " " { chars = chars.dropFirst() }
                var key = ""
                while let c = chars.first, c != "=", c != " " { key.append(c); chars = chars.dropFirst() }
                var value = ""
                if chars.first == "=" {
                    chars = chars.dropFirst()
                    if let quote = chars.first, quote == "\"" || quote == "'" {
                        chars = chars.dropFirst()
                        while let c = chars.first, c != quote { value.append(c); chars = chars.dropFirst() }
                        chars = chars.dropFirst()
                    } else {
                        while let c = chars.first, c != " " { value.append(c); chars = chars.dropFirst() }
                    }
                }
                if !key.isEmpty { result.append((key, value)) }
            }
            return result
        }

        mutating func parseTerm() -> Node? {
            let node = Node()
            if peek == "(" {
                pos += 1
                guard let inner = parseSequence(inGroup: true), peek == ")" else { return nil }
                pos += 1
                node.isGroup = true
                node.children = inner
            } else {
                var name = ""
                while let c = peek, c.isLetter || c.isNumber || c == "-" || c == ":" || c == "_" {
                    name.append(c)
                    pos += 1
                }
                if !name.isEmpty { node.name = name }
            }
            var modifiers = 0
            loop: while let c = peek {
                switch c {
                case "#":
                    pos += 1
                    node.id = readWord()
                case ".":
                    pos += 1
                    node.classes.append(readWord())
                case "[":
                    pos += 1
                    guard let inside = readUntil("]") else { return nil }
                    node.attributes += Parser.parseAttributes(inside)
                case "{":
                    pos += 1
                    guard let inside = readUntil("}") else { return nil }
                    node.text = inside
                case "*":
                    pos += 1
                    let digits = readWord()
                    guard let value = Int(digits), value >= 1, value <= 100 else { return nil }
                    node.count = value
                default:
                    break loop
                }
                modifiers += 1
            }
            if node.name == nil, !node.isGroup, modifiers == 0 { return nil }
            return node
        }

        mutating func parseSequence(inGroup: Bool) -> [Node]? {
            var roots: [Node] = []
            var stack: [Node] = []
            while peek != nil {
                if peek == ")" {
                    if inGroup { break }
                    return nil
                }
                guard let node = parseTerm() else { return nil }
                if let parent = stack.last { parent.children.append(node) } else { roots.append(node) }
                guard let op = peek else { break }
                switch op {
                case ">":
                    pos += 1
                    stack.append(node)
                case "+":
                    pos += 1
                case "^":
                    while peek == "^" {
                        pos += 1
                        if !stack.isEmpty { stack.removeLast() }
                    }
                    if peek == "+" { pos += 1 }
                case ")":
                    break
                default:
                    return nil
                }
                if op == ")" { break }
                if peek == nil { return nil }   // operador sin nada detrás
            }
            return roots
        }
    }

    private final class RenderState { var placed = false }

    private static func substitute(_ text: String, index: Int) -> String {
        guard text.contains("$") else { return text }
        var result = ""
        var chars = Array(text)[...]
        while !chars.isEmpty {
            if chars.first == "$" {
                var width = 0
                while chars.first == "$" { width += 1; chars = chars.dropFirst() }
                result += String(format: "%0\(width)d", index)
            } else {
                result.append(chars.removeFirst())
            }
        }
        return result
    }

    private static func implicitName(inside parent: String?) -> String {
        switch parent {
        case "ul", "ol": return "li"
        case "table", "tbody", "thead": return "tr"
        case "tr": return "td"
        case "select": return "option"
        default: return "div"
        }
    }

    private static func render(_ nodes: [Node], parent: String?, state: RenderState) -> [String] {
        var lines: [String] = []
        for node in nodes {
            for index in 1...node.count {
                if node.isGroup {
                    lines += render(node.children, parent: parent, state: state)
                    continue
                }
                let name = node.name ?? implicitName(inside: parent)
                var open = "<" + name
                if let id = node.id { open += " id=\"\(substitute(id, index: index))\"" }
                if !node.classes.isEmpty {
                    open += " class=\"\(node.classes.map { substitute($0, index: index) }.joined(separator: " "))\""
                }
                let given = Set(node.attributes.map { $0.0 })
                let attributes = node.attributes + (defaultAttributes[name] ?? []).filter { !given.contains($0.0) }
                for (key, rawValue) in attributes {
                    var value = substitute(rawValue, index: index)
                    if value.isEmpty, !state.placed {
                        value = marker
                        state.placed = true
                    }
                    open += " \(key)=\"\(value)\""
                }
                open += ">"
                if voidTags.contains(name) {
                    lines.append(open)
                    continue
                }
                let close = "</\(name)>"
                let text = node.text.map { substitute($0, index: index) }
                if node.children.isEmpty {
                    var inner = text ?? ""
                    if inner.isEmpty, !state.placed {
                        inner = marker
                        state.placed = true
                    }
                    lines.append(open + inner + close)
                } else {
                    lines.append(open)
                    if let text, !text.isEmpty { lines.append("\t" + text) }
                    lines += render(node.children, parent: name, state: state).map { "\t" + $0 }
                    lines.append(close)
                }
            }
        }
        return lines
    }

    /// Expande una abreviatura de HTML. Devuelve nil si no lo es. El texto usa \t para sangrar y `marker` para el cursor.
    static func expandHTML(_ abbreviation: String) -> String? {
        if abbreviation == "!" || abbreviation == "html:5" {
            return "<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n\t<meta charset=\"UTF-8\">\n\t<meta name=\"viewport\" content=\"width=device-width, initial-scale=1.0\">\n\t<title>\(marker)</title>\n</head>\n<body>\n\t\n</body>\n</html>"
        }
        let special = abbreviation.contains { ">+^*.#[{(".contains($0) }
        if !special, !knownTags.contains(abbreviation.lowercased()) { return nil }
        var parser = Parser(abbreviation)
        guard let nodes = parser.parseSequence(inGroup: false), parser.peek == nil, !nodes.isEmpty else { return nil }
        let state = RenderState()
        var text = render(nodes, parent: nil, state: state).joined(separator: "\n")
        if !state.placed { text += marker }
        return text
    }

    // MARK: - CSS

    private static let cssKeywords: [String: String] = [
        "db": "display: block;", "dn": "display: none;", "df": "display: flex;", "dg": "display: grid;", "dib": "display: inline-block;",
        "pa": "position: absolute;", "pr": "position: relative;", "pf": "position: fixed;", "ps": "position: sticky;",
        "aic": "align-items: center;", "ais": "align-items: flex-start;", "aie": "align-items: flex-end;",
        "jcc": "justify-content: center;", "jcsb": "justify-content: space-between;", "jcsa": "justify-content: space-around;",
        "jcfe": "justify-content: flex-end;", "fdc": "flex-direction: column;", "fdr": "flex-direction: row;", "fww": "flex-wrap: wrap;",
        "tac": "text-align: center;", "tal": "text-align: left;", "tar": "text-align: right;",
        "fwb": "font-weight: bold;", "tdn": "text-decoration: none;", "cp": "cursor: pointer;", "bxz": "box-sizing: border-box;",
        "ofh": "overflow: hidden;", "ofa": "overflow: auto;", "wsn": "white-space: nowrap;", "bd0": "border: 0;", "m0a": "margin: 0 auto;"
    ]

    private static let cssProperties: [String: String] = [
        "m": "margin", "mt": "margin-top", "mr": "margin-right", "mb": "margin-bottom", "ml": "margin-left",
        "p": "padding", "pt": "padding-top", "pr": "padding-right", "pb": "padding-bottom", "pl": "padding-left",
        "w": "width", "h": "height", "mw": "max-width", "mh": "max-height", "miw": "min-width", "mih": "min-height",
        "t": "top", "r": "right", "b": "bottom", "l": "left", "z": "z-index", "fz": "font-size", "lh": "line-height",
        "br": "border-radius", "g": "gap", "op": "opacity", "c": "color", "bg": "background", "bgc": "background-color", "bd": "border"
    ]

    /// Expande una abreviatura de CSS (propiedad y valores). Devuelve nil si no la reconoce.
    static func expandCSS(_ abbreviation: String) -> String? {
        if let fixed = cssKeywords[abbreviation] { return fixed }
        var prefix = ""
        var rest = Substring(abbreviation)
        while let c = rest.first, c.isLetter {
            prefix.append(c)
            rest = rest.dropFirst()
        }
        guard let property = cssProperties[prefix], !rest.isEmpty else { return nil }
        var values: [String] = []
        for token in rest.split(separator: "-", omittingEmptySubsequences: true) {
            let t = String(token)
            if t == "auto" || t.hasPrefix("#") {
                values.append(t)
            } else if let number = t.range(of: #"^\d+(\.\d+)?[pe]?$"#, options: .regularExpression) {
                var body = String(t[number])
                var unit = "px"
                if body.hasSuffix("p") { body.removeLast(); unit = "%" }
                else if body.hasSuffix("e") { body.removeLast(); unit = "em" }
                if property == "z-index" || property == "opacity" || property == "line-height" { unit = "" }
                values.append(body == "0" ? "0" : body + unit)
            } else {
                return nil
            }
        }
        guard !values.isEmpty else { return nil }
        return "\(property): \(values.joined(separator: " "));"
    }
}
