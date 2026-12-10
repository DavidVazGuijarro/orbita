import AppKit

/// Tab en el editor: expande snippets con atajo (`fore` + Tab), abreviaturas Emmet y salta entre los huecos de un snippet.
/// En un snippet, `$1`, `$2`… son huecos, `${1:texto}` un hueco con texto por defecto y `$0` dónde acaba el cursor.
@MainActor
enum SnippetEngine {
    private struct Stop { var location: Int; var length: Int }

    private final class Session {
        weak var view: NSTextView?
        var stops: [Stop]
        var currentStart: Int
        var length: Int
        init(view: NSTextView, stops: [Stop], currentStart: Int, length: Int) {
            self.view = view
            self.stops = stops
            self.currentStart = currentStart
            self.length = length
        }
    }

    private static var session: Session?

    static let defaultsKey = "orbita.snippets"

    /// Snippets propios (el nombre es el atajo).
    static var userSnippets: [String: String] {
        UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: String] ?? [:]
    }

    private static let builtIn: [Language: [String: String]] = [
        .php: [
            "fore": "foreach ($${1:items} as $${2:item}) {\n\t$0\n}",
            "fn": "function ${1:name}(${2}) {\n\t$0\n}",
            "pdo": "$stmt = $${1:pdo}->prepare('${2:SELECT * FROM table WHERE id = ?}');\n$stmt->execute([$${3:id}]);\n$0",
            "ife": "if (${1:condition}) {\n\t$2\n} else {\n\t$0\n}"
        ],
        .javascript: [
            "cl": "console.log($0);",
            "fn": "function ${1:name}(${2}) {\n\t$0\n}",
            "afn": "const ${1:name} = (${2}) => {\n\t$0\n};",
            "fore": "for (const ${1:item} of ${2:items}) {\n\t$0\n}",
            "fetch": "const response = await fetch(${1:url});\nconst ${2:data} = await response.json();\n$0"
        ],
        .typescript: [
            "cl": "console.log($0);",
            "fn": "function ${1:name}(${2}): ${3:void} {\n\t$0\n}",
            "afn": "const ${1:name} = (${2}) => {\n\t$0\n};"
        ],
        .swift: [
            "fn": "func ${1:name}(${2}) {\n\t$0\n}",
            "guard": "guard ${1:condition} else {\n\t$0\n}",
            "fore": "for ${1:item} in ${2:items} {\n\t$0\n}"
        ],
        .python: [
            "def": "def ${1:name}(${2}):\n\t$0",
            "ifmain": "if __name__ == \"__main__\":\n\t$0",
            "fore": "for ${1:item} in ${2:items}:\n\t$0"
        ]
    ]

    static func snippet(named name: String, language: Language) -> String? {
        userSnippets[name] ?? UserExtensions.snippet(named: name, language: language) ?? builtIn[language]?[name]
    }

    // MARK: - Tab

    /// Devuelve true si Tab ya se ha tratado aquí; si no, el editor sangra como siempre.
    static func handleTab(_ view: CodeTextView, language: Language, unit: String) -> Bool {
        guard AppSettings.shared.expertMode, !view.hasMarkedText(), view.selectedRanges.count == 1 else { return false }

        if let active = session, active.view === view {
            if advance(view, active) { return true }
        } else {
            session = nil
        }

        let selection = view.selectedRange()
        guard selection.length == 0 else { return false }
        let text = view.string as NSString
        guard selection.location > 0, selection.location <= text.length else { return false }

        let lineRange = text.lineRange(for: NSRange(location: selection.location, length: 0))
        let beforeCursor = text.substring(with: NSRange(location: lineRange.location, length: selection.location - lineRange.location))
        let baseIndent = String(beforeCursor.prefix { $0 == " " || $0 == "\t" })

        // 1) Snippet por su nombre.
        var word = ""
        for character in beforeCursor.reversed() {
            if character.isLetter || character.isNumber || character == "_" || character == "-" { word.insert(character, at: word.startIndex) } else { break }
        }
        if !word.isEmpty, let template = snippet(named: word, language: language) {
            let range = NSRange(location: selection.location - (word as NSString).length, length: (word as NSString).length)
            return expand(template: template, in: view, replacing: range, baseIndent: baseIndent, unit: unit)
        }

        // 2) Emmet.
        var abbreviation = ""
        for character in beforeCursor.reversed() {
            if character == " " || character == "\t" || character == "<" { break }
            abbreviation.insert(character, at: abbreviation.startIndex)
            if abbreviation.count > 200 { return false }
        }
        guard !abbreviation.isEmpty else { return false }
        let range = NSRange(location: selection.location - (abbreviation as NSString).length, length: (abbreviation as NSString).length)

        var expanded: String?
        switch language {
        case .html:
            expanded = Emmet.expandHTML(abbreviation)
        case .php:
            // Solo en la parte HTML: una línea con código PHP no se toca.
            if !beforeCursor.contains("$"), !beforeCursor.contains(";"), !beforeCursor.contains("->") {
                expanded = Emmet.expandHTML(abbreviation)
            }
        case .css:
            expanded = Emmet.expandCSS(abbreviation)
        default:
            break
        }
        guard let expanded else { return false }
        return expandEmmet(expanded, in: view, replacing: range, baseIndent: baseIndent, unit: unit)
    }

    // MARK: - Expansión

    private static func expandEmmet(_ text: String, in view: CodeTextView, replacing range: NSRange, baseIndent: String, unit: String) -> Bool {
        var output = ""
        var cursor: Int?
        for character in text {
            if character == "\n" {
                output += "\n" + baseIndent
            } else if character == "\t" {
                output += unit
            } else if String(character) == Emmet.marker {
                if cursor == nil { cursor = (output as NSString).length }
            } else {
                output.append(character)
            }
        }
        let end = (output as NSString).length
        return insert(output, stops: [Stop(location: cursor ?? end, length: 0)], in: view, replacing: range)
    }

    private static func expand(template: String, in view: CodeTextView, replacing range: NSRange, baseIndent: String, unit: String) -> Bool {
        var output = ""
        var firstStops: [Int: Stop] = [:]
        var finalStop: Stop?
        var chars = Array(template)[...]

        func length() -> Int { (output as NSString).length }
        func literal(_ character: Character) {
            if character == "\n" { output += "\n" + baseIndent }
            else if character == "\t" { output += unit }
            else { output.append(character) }
        }

        while let c = chars.first {
            chars = chars.dropFirst()
            if c == "\\", let next = chars.first {
                literal(next)
                chars = chars.dropFirst()
                continue
            }
            guard c == "$", let next = chars.first else { literal(c); continue }
            var index: Int?
            var placeholder = ""
            if next.isNumber {
                var digits = ""
                while let d = chars.first, d.isNumber { digits.append(d); chars = chars.dropFirst() }
                index = Int(digits)
            } else if next == "{" {
                var probe = chars.dropFirst()
                var digits = ""
                while let d = probe.first, d.isNumber { digits.append(d); probe = probe.dropFirst() }
                if !digits.isEmpty, let close = probe.firstIndex(of: "}"), probe.first == "}" || probe.first == ":" {
                    index = Int(digits)
                    if probe.first == ":" {
                        placeholder = String(probe[probe.index(after: probe.startIndex)..<close])
                    }
                    chars = probe[probe.index(after: close)...]
                }
            }
            guard let number = index else { literal(c); continue }
            let start = length()
            for character in placeholder { literal(character) }
            let stop = Stop(location: start, length: length() - start)
            if number == 0 { finalStop = stop }
            else if firstStops[number] == nil { firstStops[number] = stop }
        }

        var stops = firstStops.keys.sorted().compactMap { firstStops[$0] }
        stops.append(finalStop ?? Stop(location: length(), length: 0))
        return insert(output, stops: stops, in: view, replacing: range)
    }

    /// Inserta el texto, deja el cursor en el primer hueco y recuerda los demás para los siguientes Tab.
    private static func insert(_ text: String, stops: [Stop], in view: CodeTextView, replacing range: NSRange) -> Bool {
        guard let first = stops.first else { return false }
        view.insertText(text, replacementRange: range)
        let base = range.location
        view.setSelectedRange(NSRange(location: base + first.location, length: first.length))
        view.scrollRangeToVisible(view.selectedRange())
        let remaining = stops.dropFirst().map { Stop(location: base + $0.location, length: $0.length) }
        session = remaining.isEmpty ? nil : Session(
            view: view, stops: Array(remaining), currentStart: base + first.location,
            length: (view.string as NSString).length)
        return true
    }

    /// Salta al siguiente hueco del snippet activo. false si ya no hay (o el cursor se fue a otro sitio).
    private static func advance(_ view: CodeTextView, _ active: Session) -> Bool {
        let selection = view.selectedRange()
        guard selection.location >= active.currentStart, !active.stops.isEmpty else {
            session = nil
            return false
        }
        let length = (view.string as NSString).length
        let delta = length - active.length
        for index in active.stops.indices where active.stops[index].location >= active.currentStart {
            active.stops[index].location += delta
        }
        let next = active.stops.removeFirst()
        guard next.location >= 0, next.location + next.length <= length else {
            session = nil
            return false
        }
        view.setSelectedRange(NSRange(location: next.location, length: next.length))
        view.scrollRangeToVisible(view.selectedRange())
        active.currentStart = next.location
        active.length = length
        if active.stops.isEmpty { session = nil }
        return true
    }
}
