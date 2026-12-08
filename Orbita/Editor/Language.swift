import Foundation

enum TokenKind {
    case keyword, type, string, number, comment, property, tag, attribute, variable, function, meta, heading, link
}

struct HighlightRule {
    let pattern: String
    let kind: TokenKind
    var caseInsensitive = false
    /// Grupo de captura a colorear (0 = coincidencia completa).
    var group = 0
}

/// Definición de resaltado de un lenguaje.
/// - `protected`: comentarios y cadenas, en orden de prioridad. Se procesan juntos, de izquierda
///   a derecha, y lo que cubren ya no se colorea con las demás reglas.
/// - `rules`: el resto de reglas, aplicadas en orden (las posteriores sobrescriben a las anteriores).
/// Los patrones de `protected` solo pueden usar grupos no capturantes `(?:…)`.
struct LanguageSpec {
    var protected: [(pattern: String, kind: TokenKind)] = []
    var rules: [HighlightRule] = []
}

enum Language: String, CaseIterable, Identifiable {
    case plain, swift, php, javascript, typescript, html, css, json, python, kotlin, shell, sql, markdown, yaml, config

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .plain: return String(localized: "Texto plano")
        case .swift: return "Swift"
        case .php: return "PHP"
        case .javascript: return "JavaScript"
        case .typescript: return "TypeScript"
        case .html: return "HTML / XML"
        case .css: return "CSS / SCSS"
        case .json: return "JSON"
        case .python: return "Python"
        case .kotlin: return "Kotlin"
        case .shell: return "Shell"
        case .sql: return "SQL"
        case .markdown: return "Markdown"
        case .yaml: return "YAML"
        case .config: return String(localized: "Configuración (.env / .ini)")
        }
    }

    /// Marcadores para comentar una línea (prefijo, sufijo). nil si el lenguaje no tiene comentarios.
    var commentMarkers: (prefix: String, suffix: String)? {
        switch self {
        case .swift, .php, .javascript, .typescript, .kotlin: return ("//", "")
        case .python, .shell, .yaml, .config: return ("#", "")
        case .sql: return ("--", "")
        case .html, .markdown: return ("<!--", "-->")
        case .css: return ("/*", "*/")
        case .json, .plain: return nil
        }
    }

    static func detect(for url: URL) -> Language {
        let name = url.lastPathComponent.lowercased()
        if name.hasPrefix(".env") || name == ".htaccess" || name == ".editorconfig" || name == ".gitignore" { return .config }
        if name == "dockerfile" || name == "makefile" { return .shell }

        switch url.pathExtension.lowercased() {
        case "swift": return .swift
        case "php", "phtml", "inc": return .php
        case "js", "mjs", "cjs", "jsx": return .javascript
        case "ts", "tsx", "mts", "cts": return .typescript
        case "html", "htm", "xml", "svg", "plist", "vue", "xhtml": return .html
        case "css", "scss", "sass", "less": return .css
        case "json", "webmanifest", "geojson": return .json
        case "py", "pyw": return .python
        case "kt", "kts", "gradle": return .kotlin
        case "sh", "bash", "zsh", "command": return .shell
        case "sql": return .sql
        case "md", "markdown": return .markdown
        case "yml", "yaml": return .yaml
        case "ini", "env", "conf", "toml", "cfg", "properties": return .config
        default: return .plain
        }
    }

    var spec: LanguageSpec {
        switch self {
        case .plain: return LanguageSpec()
        case .swift: return Specs.swift
        case .php: return Specs.php
        case .javascript, .typescript: return Specs.javascript
        case .html: return Specs.html
        case .css: return Specs.css
        case .json: return Specs.json
        case .python: return Specs.python
        case .kotlin: return Specs.kotlin
        case .shell: return Specs.shell
        case .sql: return Specs.sql
        case .markdown: return Specs.markdown
        case .yaml: return Specs.yaml
        case .config: return Specs.config
        }
    }
}

// MARK: - Patrones comunes

private enum P {
    static let doubleQuoted = #""(?:\\.|[^"\\\n])*""#
    static let singleQuoted = #"'(?:\\.|[^'\\\n])*'"#
    static let backtick = #"`(?:\\.|[^`\\])*`"#
    static let tripleDouble = "\"\"\"" + #"[\s\S]*?"# + "\"\"\""
    static let tripleSingle = "'''" + #"[\s\S]*?"# + "'''"
    static let slashComment = #"//.*"#
    static let blockComment = #"/\*[\s\S]*?\*/"#
    static let hashComment = #"(?:^|(?<=\s))#.*"#
    static let htmlComment = #"<!--[\s\S]*?-->"#

    static let number = #"\b(?:0[xX][0-9a-fA-F_]+|0[bB][01_]+|\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d+)?)\b"#
    static let function = #"\b[A-Za-z_][A-Za-z0-9_]*(?=\s*\()"#
    static let capitalizedType = #"\b[A-Z][A-Za-z0-9_]*\b"#

    static func words(_ list: String) -> String {
        let items = list.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
        return #"\b(?:"# + items.joined(separator: "|") + #")\b"#
    }
}

// MARK: - Lenguajes

private enum Specs {
    static let swift = LanguageSpec(
        protected: [
            (P.slashComment, .comment),
            (P.blockComment, .comment),
            (P.tripleDouble, .string),
            (P.doubleQuoted, .string)
        ],
        rules: [
            HighlightRule(pattern: P.function, kind: .function),
            HighlightRule(pattern: P.capitalizedType, kind: .type),
            HighlightRule(pattern: P.words("""
                let var func class struct enum protocol extension import return if else guard switch case default
                for in while repeat break continue fallthrough do try catch throw throws rethrows async await defer
                where is as nil true false self Self super init deinit subscript typealias associatedtype static
                private fileprivate internal public open final override mutating nonmutating lazy weak unowned inout
                some any get set willSet didSet operator precedencegroup indirect convenience required dynamic
                optional actor nonisolated isolated consume borrowing consuming sending macro package
                """), kind: .keyword),
            HighlightRule(pattern: #"[@#][A-Za-z_]\w*"#, kind: .meta),
            HighlightRule(pattern: P.number, kind: .number)
        ]
    )

    static let php = LanguageSpec(
        protected: [
            (P.htmlComment, .comment),
            (P.slashComment, .comment),
            (P.blockComment, .comment),
            (P.doubleQuoted, .string),
            (P.singleQuoted, .string)
        ],
        rules: [
            HighlightRule(pattern: #"[\w:-]+(?=\s*=\s*["'])"#, kind: .attribute),
            HighlightRule(pattern: P.function, kind: .function),
            HighlightRule(pattern: P.capitalizedType, kind: .type),
            HighlightRule(pattern: P.words("""
                abstract and array as break callable case catch class clone const continue declare default do echo
                else elseif empty enddeclare endfor endforeach endif endswitch endwhile enum extends final finally fn
                for foreach function global goto if implements include include_once instanceof insteadof interface
                isset list match namespace new or print private protected public readonly require require_once return
                static switch throw trait try unset use var while xor yield true false null self parent
                """), kind: .keyword, caseInsensitive: true),
            HighlightRule(pattern: #"\$[A-Za-z_]\w*"#, kind: .variable),
            HighlightRule(pattern: #"</?[A-Za-z][\w:-]*|/>"#, kind: .tag),
            HighlightRule(pattern: #"<\?php|<\?=|\?>"#, kind: .meta),
            HighlightRule(pattern: P.number, kind: .number)
        ]
    )

    static let javascript = LanguageSpec(
        protected: [
            (P.slashComment, .comment),
            (P.blockComment, .comment),
            (P.doubleQuoted, .string),
            (P.singleQuoted, .string),
            (P.backtick, .string)
        ],
        rules: [
            HighlightRule(pattern: P.function, kind: .function),
            HighlightRule(pattern: P.capitalizedType, kind: .type),
            HighlightRule(pattern: P.words("""
                break case catch class const continue debugger default delete do else export extends finally for
                function if import in instanceof let new return super switch this throw try typeof var void while
                with yield async await of static get set true false null undefined from as interface type enum
                implements private protected public readonly abstract declare namespace keyof any unknown never
                number string boolean satisfies
                """), kind: .keyword),
            HighlightRule(pattern: #"@[A-Za-z_]\w*"#, kind: .meta),
            HighlightRule(pattern: P.number, kind: .number)
        ]
    )

    static let html = LanguageSpec(
        protected: [
            (P.htmlComment, .comment),
            (P.doubleQuoted, .string),
            (P.singleQuoted, .string)
        ],
        rules: [
            HighlightRule(pattern: #"[\w:@.-]+(?=\s*=)"#, kind: .attribute),
            HighlightRule(pattern: #"</?[A-Za-z][\w:.-]*|/?>"#, kind: .tag),
            HighlightRule(pattern: #"<![A-Za-z][^>]*>|<\?xml[^>]*\?>"#, kind: .meta, caseInsensitive: true),
            HighlightRule(pattern: #"&#?\w+;"#, kind: .number)
        ]
    )

    static let css = LanguageSpec(
        protected: [
            (P.blockComment, .comment),
            (#"(?<![:\w])//.*"#, .comment),
            (P.doubleQuoted, .string),
            (P.singleQuoted, .string)
        ],
        rules: [
            HighlightRule(pattern: #"[\w-]+(?=\()"#, kind: .function),
            HighlightRule(pattern: #"(?:^[ \t]+|[{;][ \t]*)([\w-]+)(?=\s*:)"#, kind: .property, group: 1),
            HighlightRule(pattern: #"@[\w-]+|!important"#, kind: .keyword),
            HighlightRule(pattern: #"\$[\w-]+|--[\w-]+"#, kind: .variable),
            HighlightRule(pattern: #"-?\b\d+(?:\.\d+)?(?:px|em|rem|%|vh|vw|vmin|vmax|s|ms|deg|fr|ch|pt)?\b"#, kind: .number),
            HighlightRule(pattern: #"#[0-9a-fA-F]{3,8}\b"#, kind: .number)
        ]
    )

    static let json = LanguageSpec(
        protected: [
            (#""(?:\\.|[^"\\\n])*"(?=\s*:)"#, .property),
            (P.doubleQuoted, .string)
        ],
        rules: [
            HighlightRule(pattern: P.words("true false null"), kind: .keyword),
            HighlightRule(pattern: #"-?\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b"#, kind: .number)
        ]
    )

    static let python = LanguageSpec(
        protected: [
            (P.hashComment, .comment),
            (P.tripleDouble, .string),
            (P.tripleSingle, .string),
            (P.doubleQuoted, .string),
            (P.singleQuoted, .string)
        ],
        rules: [
            HighlightRule(pattern: P.function, kind: .function),
            HighlightRule(pattern: P.capitalizedType, kind: .type),
            HighlightRule(pattern: P.words("""
                False None True and as assert async await break class continue def del elif else except finally for
                from global if import in is lambda nonlocal not or pass raise return try while with yield self match case
                """), kind: .keyword),
            HighlightRule(pattern: #"@[\w.]+"#, kind: .meta),
            HighlightRule(pattern: P.number, kind: .number)
        ]
    )

    static let kotlin = LanguageSpec(
        protected: [
            (P.slashComment, .comment),
            (P.blockComment, .comment),
            (P.tripleDouble, .string),
            (P.doubleQuoted, .string),
            (P.singleQuoted, .string)
        ],
        rules: [
            HighlightRule(pattern: P.function, kind: .function),
            HighlightRule(pattern: P.capitalizedType, kind: .type),
            HighlightRule(pattern: P.words("""
                package import class interface fun val var object companion data sealed enum annotation open abstract
                final override private protected public internal inline suspend return if else when for while do break
                continue try catch finally throw is as in out null true false this super typealias constructor init by
                lateinit vararg reified crossinline noinline operator infix tailrec const external expect actual value
                """), kind: .keyword),
            HighlightRule(pattern: #"@[A-Za-z_]\w*"#, kind: .meta),
            HighlightRule(pattern: P.number, kind: .number)
        ]
    )

    static let shell = LanguageSpec(
        protected: [
            (P.hashComment, .comment),
            (P.doubleQuoted, .string),
            (P.singleQuoted, .string)
        ],
        rules: [
            HighlightRule(pattern: P.words("""
                if then else elif fi for while until do done case esac in function return local export readonly
                declare set unset shift exit echo source alias break continue sudo cd
                """), kind: .keyword),
            HighlightRule(pattern: #"\$\{[^}\n]*\}|\$[\w@#?*!]+"#, kind: .variable),
            HighlightRule(pattern: #"(?<=\s)--?[A-Za-z][\w-]*"#, kind: .attribute),
            HighlightRule(pattern: P.number, kind: .number)
        ]
    )

    static let sql = LanguageSpec(
        protected: [
            (#"--.*"#, .comment),
            (P.blockComment, .comment),
            (P.singleQuoted, .string),
            (P.doubleQuoted, .string)
        ],
        rules: [
            HighlightRule(pattern: P.function, kind: .function),
            HighlightRule(pattern: P.words("""
                select from where insert into values update set delete create table drop alter add index primary key
                foreign references not null default unique and or in is like between join left right inner outer on as
                order by group having limit offset distinct union all exists case when then else end integer int text
                real blob varchar boolean autoincrement if begin commit rollback transaction view trigger asc desc
                pragma replace returning
                """), kind: .keyword, caseInsensitive: true),
            HighlightRule(pattern: P.number, kind: .number)
        ]
    )

    static let markdown = LanguageSpec(
        protected: [
            ("```" + #"[\s\S]*?"# + "```", .string),
            (#"`[^`\n]+`"#, .string)
        ],
        rules: [
            HighlightRule(pattern: #"^>.*$"#, kind: .comment),
            HighlightRule(pattern: #"^\s*(?:[-*+]|\d+\.)\s"#, kind: .meta),
            HighlightRule(pattern: #"\*\*[^*\n]+\*\*|__[^_\n]+__"#, kind: .keyword),
            HighlightRule(pattern: #"!?\[[^\]\n]*\]\([^)\n]*\)"#, kind: .link),
            HighlightRule(pattern: #"^#{1,6}\s.*$"#, kind: .heading)
        ]
    )

    static let yaml = LanguageSpec(
        protected: [
            (P.hashComment, .comment),
            (P.doubleQuoted, .string),
            (P.singleQuoted, .string)
        ],
        rules: [
            HighlightRule(pattern: #"^[ \t-]*([\w.-]+)(?=\s*:)"#, kind: .property, group: 1),
            HighlightRule(pattern: P.words("true false null yes no on off"), kind: .keyword, caseInsensitive: true),
            HighlightRule(pattern: P.number, kind: .number)
        ]
    )

    static let config = LanguageSpec(
        protected: [
            (#"^\s*[#;].*"#, .comment),
            (P.doubleQuoted, .string),
            (P.singleQuoted, .string)
        ],
        rules: [
            HighlightRule(pattern: #"^\s*\[[^\]\n]+\]"#, kind: .keyword),
            HighlightRule(pattern: #"^\s*(?:export\s+)?([\w.-]+)(?=\s*[=:])"#, kind: .property, group: 1),
            HighlightRule(pattern: P.words("true false null yes no on off"), kind: .keyword, caseInsensitive: true),
            HighlightRule(pattern: P.number, kind: .number)
        ]
    )
}
