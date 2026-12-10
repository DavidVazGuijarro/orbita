import AppKit

/// Paleta de colores del editor.
struct EditorPalette: Identifiable {
    let id: String
    let name: String
    /// nil = se adapta al modo claro/oscuro del sistema.
    let isDark: Bool?
    let foreground: NSColor
    let background: NSColor
    let currentLine: NSColor
    let gutterText: NSColor
    private let colors: [TokenKind: NSColor]

    init(id: String, name: String, isDark: Bool?, foreground: NSColor, background: NSColor,
         currentLine: NSColor, gutterText: NSColor, colors: [TokenKind: NSColor]) {
        self.id = id
        self.name = name
        self.isDark = isDark
        self.foreground = foreground
        self.background = background
        self.currentLine = currentLine
        self.gutterText = gutterText
        self.colors = colors
    }

    func color(for kind: TokenKind) -> NSColor {
        colors[kind] ?? foreground
    }

    /// Muestra de colores para los selectores de tema.
    var swatches: [NSColor] {
        [color(for: .keyword), color(for: .string), color(for: .type), color(for: .number), color(for: .comment)]
    }
}

extension EditorPalette {
    private static func hex(_ value: UInt32) -> NSColor { NSColor(hex: value) }

    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua]) != nil
            return NSColor(hex: isDark ? dark : light)
        }
    }

    static let xcode = EditorPalette(
        id: "xcode",
        name: String(localized: "Órbita (automatic)"),
        isDark: nil,
        foreground: .textColor,
        background: .textBackgroundColor,
        currentLine: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .vibrantDark]) != nil
            return isDark ? NSColor.white.withAlphaComponent(0.06) : NSColor.black.withAlphaComponent(0.045)
        },
        gutterText: .tertiaryLabelColor,
        colors: [
            .keyword: dynamic(0x9B2393, 0xFC5FA3),
            .heading: dynamic(0x9B2393, 0xFC5FA3),
            .type: dynamic(0x0B4F79, 0x5DD8FF),
            .string: dynamic(0xC41A16, 0xFC6A5D),
            .number: dynamic(0x1C00CF, 0xD0BF69),
            .comment: dynamic(0x5D6C79, 0x7F8C98),
            .property: dynamic(0x326D74, 0x67B7A4),
            .tag: dynamic(0x0F68A0, 0x41A1C0),
            .attribute: dynamic(0x994500, 0xFD8F3F),
            .variable: dynamic(0x3E8087, 0xA167E6),
            .function: dynamic(0x326D74, 0x67B7A4),
            .meta: dynamic(0x643820, 0xFD8F3F),
            .link: dynamic(0x0E0EFF, 0x6699FF)
        ]
    )

    static let monokai = EditorPalette(
        id: "monokai",
        name: "Monokai",
        isDark: true,
        foreground: hex(0xF8F8F2),
        background: hex(0x272822),
        currentLine: hex(0x3E3D32),
        gutterText: hex(0x90908A),
        colors: [
            .keyword: hex(0xF92672), .heading: hex(0xF92672),
            .type: hex(0x66D9EF), .string: hex(0xE6DB74), .number: hex(0xAE81FF),
            .comment: hex(0x88846F), .property: hex(0xA6E22E), .tag: hex(0xF92672),
            .attribute: hex(0xA6E22E), .variable: hex(0xFD971F), .function: hex(0xA6E22E),
            .meta: hex(0xFD971F), .link: hex(0x66D9EF)
        ]
    )

    static let solarizedLight = EditorPalette(
        id: "solarized-light",
        name: String(localized: "Solarized Light"),
        isDark: false,
        foreground: hex(0x586E75),
        background: hex(0xFDF6E3),
        currentLine: hex(0xEEE8D5),
        gutterText: hex(0x93A1A1),
        colors: [
            .keyword: hex(0x859900), .heading: hex(0xCB4B16),
            .type: hex(0xB58900), .string: hex(0x2AA198), .number: hex(0xD33682),
            .comment: hex(0x93A1A1), .property: hex(0x268BD2), .tag: hex(0x268BD2),
            .attribute: hex(0xB58900), .variable: hex(0xCB4B16), .function: hex(0x268BD2),
            .meta: hex(0x6C71C4), .link: hex(0x6C71C4)
        ]
    )

    static let solarizedDark = EditorPalette(
        id: "solarized-dark",
        name: String(localized: "Solarized Dark"),
        isDark: true,
        foreground: hex(0x93A1A1),
        background: hex(0x002B36),
        currentLine: hex(0x073642),
        gutterText: hex(0x586E75),
        colors: [
            .keyword: hex(0x859900), .heading: hex(0xCB4B16),
            .type: hex(0xB58900), .string: hex(0x2AA198), .number: hex(0xD33682),
            .comment: hex(0x586E75), .property: hex(0x268BD2), .tag: hex(0x268BD2),
            .attribute: hex(0xB58900), .variable: hex(0xCB4B16), .function: hex(0x268BD2),
            .meta: hex(0x6C71C4), .link: hex(0x6C71C4)
        ]
    )

    static let nocturno = EditorPalette(
        id: "nocturno",
        name: String(localized: "Nocturne"),
        isDark: true,
        foreground: hex(0xE6E6F0),
        background: hex(0x1B1D2B),
        currentLine: hex(0x262940),
        gutterText: hex(0x5A5F80),
        colors: [
            .keyword: hex(0xFF79C6), .heading: hex(0xBD93F9),
            .type: hex(0x8BE9FD), .string: hex(0xF1FA8C), .number: hex(0xBD93F9),
            .comment: hex(0x6E74A0), .property: hex(0x50FA7B), .tag: hex(0xFF79C6),
            .attribute: hex(0x50FA7B), .variable: hex(0xFFB86C), .function: hex(0x50FA7B),
            .meta: hex(0xFFB86C), .link: hex(0x8BE9FD)
        ]
    )

    static let nebula = EditorPalette(
        id: "nebula-supporter",
        name: String(localized: "Nebula · Pro"),
        isDark: true,
        foreground: hex(0xEDEBFF),
        background: hex(0x111225),
        currentLine: hex(0x20234A),
        gutterText: hex(0x686D9C),
        colors: [
            .keyword: hex(0xC792EA), .heading: hex(0xB388FF),
            .type: hex(0x82AAFF), .string: hex(0xC3E88D), .number: hex(0xF78C6C),
            .comment: hex(0x676E95), .property: hex(0x89DDFF), .tag: hex(0xF07178),
            .attribute: hex(0xFFCB6B), .variable: hex(0xF78C6C), .function: hex(0x82AAFF),
            .meta: hex(0xFFCB6B), .link: hex(0x80CBC4)
        ]
    )

    static let aurora = EditorPalette(
        id: "aurora-supporter", name: String(localized: "Aurora · Pro"), isDark: true,
        foreground: hex(0xE9FFF9), background: hex(0x0B1F25), currentLine: hex(0x14343B), gutterText: hex(0x5D8585),
        colors: [.keyword: hex(0xFF79B0), .heading: hex(0xB49CFF), .type: hex(0x65E6D1),
                 .string: hex(0xB9F27C), .number: hex(0xFFD166), .comment: hex(0x62888A),
                 .property: hex(0x75D5FF), .tag: hex(0xFF8F70), .attribute: hex(0xFFD166),
                 .variable: hex(0xB49CFF), .function: hex(0x65E6D1), .meta: hex(0xFF8F70), .link: hex(0x75D5FF)]
    )

    static let eclipse = EditorPalette(
        id: "eclipse-supporter", name: String(localized: "Eclipse · Pro"), isDark: true,
        foreground: hex(0xF1EAF8), background: hex(0x16131C), currentLine: hex(0x292331), gutterText: hex(0x746A80),
        colors: [.keyword: hex(0xFF6B9E), .heading: hex(0xD6A4FF), .type: hex(0x9CCBFF),
                 .string: hex(0xF6D186), .number: hex(0xFF9E80), .comment: hex(0x776E82),
                 .property: hex(0x8EE3D1), .tag: hex(0xFF7C7C), .attribute: hex(0xF6D186),
                 .variable: hex(0xD6A4FF), .function: hex(0x8EE3D1), .meta: hex(0xFF9E80), .link: hex(0x9CCBFF)]
    )

    static let horizonte = EditorPalette(
        id: "horizonte-supporter", name: String(localized: "Horizon · Pro"), isDark: false,
        foreground: hex(0x40364A), background: hex(0xFFF7EE), currentLine: hex(0xF4E7DA), gutterText: hex(0xA08D9C),
        colors: [.keyword: hex(0xA43B76), .heading: hex(0x8B4DB5), .type: hex(0x236A8D),
                 .string: hex(0x3D7B5B), .number: hex(0xB65435), .comment: hex(0x92838C),
                 .property: hex(0x267C78), .tag: hex(0xC24F5D), .attribute: hex(0xA56A16),
                 .variable: hex(0x8B4DB5), .function: hex(0x267C78), .meta: hex(0xB65435), .link: hex(0x236A8D)]
    )

    static let supporterIDs: Set<String> = [nebula.id, aurora.id, eclipse.id, horizonte.id]

    static let all: [EditorPalette] = [
        .xcode, .monokai, .solarizedLight, .solarizedDark, .nocturno,
        .nebula, .aurora, .eclipse, .horizonte
    ]

    static func named(_ id: String) -> EditorPalette {
        custom(id) ?? all.first { $0.id == id } ?? UserExtensions.themes.first { $0.id == id } ?? .xcode
    }
}
