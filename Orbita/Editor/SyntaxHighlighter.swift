import AppKit

/// Colores del resaltado. Delegan en el tema activo (ver Themes.swift).
@MainActor
enum EditorTheme {
    static func dynamic(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua]) != nil
            return NSColor(hex: isDark ? dark : light)
        }
    }

    /// Tema activo; lo cambia AppSettings.
    static var current: EditorPalette = .xcode

    static var foreground: NSColor { current.foreground }
    static var background: NSColor { current.background }

    static func color(for kind: TokenKind) -> NSColor {
        current.color(for: kind)
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255
        let g = CGFloat((hex >> 8) & 0xFF) / 255
        let b = CGFloat(hex & 0xFF) / 255
        self.init(srgbRed: r, green: g, blue: b, alpha: 1)
    }
}

/// Lenguaje con las expresiones regulares ya compiladas (se cachean).
private struct CompiledLanguage {
    struct Rule {
        let regex: NSRegularExpression
        let kind: TokenKind
        let group: Int
    }

    let protectedRegex: NSRegularExpression?
    let protectedKinds: [TokenKind]
    let rules: [Rule]

    init(spec: LanguageSpec) {
        if spec.protected.isEmpty {
            protectedRegex = nil
            protectedKinds = []
        } else {
            let combined = spec.protected.map { "(" + $0.pattern + ")" }.joined(separator: "|")
            protectedRegex = try? NSRegularExpression(pattern: combined, options: [.anchorsMatchLines])
            protectedKinds = spec.protected.map(\.kind)
        }

        rules = spec.rules.compactMap { rule in
            var options: NSRegularExpression.Options = [.anchorsMatchLines]
            if rule.caseInsensitive { options.insert(.caseInsensitive) }
            guard let regex = try? NSRegularExpression(pattern: rule.pattern, options: options) else {
                #if DEBUG
                print("Órbita: invalid pattern \(rule.pattern)")
                #endif
                return nil
            }
            return Rule(regex: regex, kind: rule.kind, group: rule.group)
        }
    }
}

@MainActor
final class SyntaxHighlighter {
    /// Por encima de este tamaño (en UTF-16) no se resalta, para no bloquear la interfaz.
    static let maxLength = 400_000

    private static var cache: [Language: CompiledLanguage] = [:]

    private static func compiled(_ language: Language) -> CompiledLanguage {
        if let cached = cache[language] { return cached }
        let compiled = CompiledLanguage(spec: language.spec)
        cache[language] = compiled
        return compiled
    }

    func highlight(_ storage: NSTextStorage, language: Language, font: NSFont, paragraphStyle: NSParagraphStyle) {
        let length = storage.length
        let fullRange = NSRange(location: 0, length: length)

        storage.beginEditing()
        defer { storage.endEditing() }

        // Conservar los pliegues: setAttributes borraría la marca.
        var folds: [(NSRange, Any)] = []
        if length > 0 {
            storage.enumerateAttribute(.orbitaFold, in: fullRange, options: []) { value, range, _ in
                if let value { folds.append((range, value)) }
            }
        }

        storage.setAttributes([
            .font: font,
            .foregroundColor: EditorTheme.foreground,
            .paragraphStyle: paragraphStyle
        ], range: fullRange)

        for (range, value) in folds {
            storage.addAttribute(.orbitaFold, value: value, range: range)
        }

        guard length > 0, length <= Self.maxLength, language != .plain else { return }

        let compiled = Self.compiled(language)
        let string = storage.string
        var protectedRanges = IndexSet()

        if let regex = compiled.protectedRegex {
            regex.enumerateMatches(in: string, options: [], range: fullRange) { match, _, _ in
                guard let match else { return }
                for (index, kind) in compiled.protectedKinds.enumerated() {
                    let range = match.range(at: index + 1)
                    guard range.location != NSNotFound, range.length > 0 else { continue }
                    storage.addAttribute(.foregroundColor, value: EditorTheme.color(for: kind), range: range)
                    protectedRanges.insert(integersIn: range.location..<NSMaxRange(range))
                    break
                }
            }
        }

        let boldFont = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)

        for rule in compiled.rules {
            rule.regex.enumerateMatches(in: string, options: [], range: fullRange) { match, _, _ in
                guard let match else { return }
                let range = rule.group > 0 ? match.range(at: rule.group) : match.range
                guard range.location != NSNotFound, range.length > 0 else { return }
                if protectedRanges.intersects(integersIn: range.location..<NSMaxRange(range)) { return }
                storage.addAttribute(.foregroundColor, value: EditorTheme.color(for: rule.kind), range: range)
                if rule.kind == .heading {
                    storage.addAttribute(.font, value: boldFont, range: range)
                }
            }
        }
    }
}
