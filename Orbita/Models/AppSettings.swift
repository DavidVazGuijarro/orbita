import SwiftUI
import AppKit
import Observation

/// Ajustes de la app, guardados en UserDefaults.
@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()

    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }

        var title: String {
            switch self {
            case .system: return String(localized: "Automatic")
            case .light: return String(localized: "Light")
            case .dark: return String(localized: "Dark")
            }
        }

        var symbol: String {
            switch self {
            case .system: return "circle.lefthalf.filled"
            case .light: return "sun.max"
            case .dark: return "moon"
            }
        }
    }

    private enum Keys {
        static let fontSize = "editorFontSize"
        static let fontName = "editorFontName"
        static let tabWidth = "editorTabWidth"
        static let indentWithTabs = "editorIndentWithTabs"
        static let wrapsLines = "editorWrapsLines"
        static let showLineNumbers = "editorShowLineNumbers"
        static let highlightCurrentLine = "editorHighlightCurrentLine"
        static let autoCloseBrackets = "editorAutoCloseBrackets"
        static let showHiddenFiles = "showHiddenFiles"
        static let reopenLastFolder = "reopenLastFolder"
        static let restoreTabs = "restoreTabs"
        static let reloadExternalChanges = "reloadExternalChanges"
        static let appearance = "appearance"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let expertMode = "orbita.expertMode"
        static let recentFolders = "recentFolders"
        static let themeID = "editorThemeID"
        static let showMinimap = "editorShowMinimap"
        static let showBreadcrumbs = "editorShowBreadcrumbs"
        static let lintOnSave = "lintOnSave"
    }

    static let defaultFontSize: CGFloat = 13
    static let fontSizeRange: ClosedRange<CGFloat> = 9...32

    // MARK: Editor
    var fontSize: CGFloat { didSet { defaults.set(Double(fontSize), forKey: Keys.fontSize) } }
    /// Nombre PostScript de la fuente. Vacío = monoespaciada del sistema (SF Mono).
    var fontName: String { didSet { defaults.set(fontName, forKey: Keys.fontName) } }
    var tabWidth: Int { didSet { defaults.set(tabWidth, forKey: Keys.tabWidth) } }
    var indentWithTabs: Bool { didSet { defaults.set(indentWithTabs, forKey: Keys.indentWithTabs) } }
    var wrapsLines: Bool { didSet { defaults.set(wrapsLines, forKey: Keys.wrapsLines) } }
    var showLineNumbers: Bool { didSet { defaults.set(showLineNumbers, forKey: Keys.showLineNumbers) } }
    var highlightCurrentLine: Bool { didSet { defaults.set(highlightCurrentLine, forKey: Keys.highlightCurrentLine) } }
    var autoCloseBrackets: Bool { didSet { defaults.set(autoCloseBrackets, forKey: Keys.autoCloseBrackets) } }
    var themeID: String {
        didSet {
            defaults.set(themeID, forKey: Keys.themeID)
            EditorTheme.current = EditorPalette.named(themeID)
        }
    }
    var showMinimap: Bool { didSet { defaults.set(showMinimap, forKey: Keys.showMinimap) } }
    var showBreadcrumbs: Bool { didSet { defaults.set(showBreadcrumbs, forKey: Keys.showBreadcrumbs) } }
    var lintOnSave: Bool { didSet { defaults.set(lintOnSave, forKey: Keys.lintOnSave) } }

    // MARK: General
    var showHiddenFiles: Bool {
        didSet {
            defaults.set(showHiddenFiles, forKey: Keys.showHiddenFiles)
            Workspace.shared.refreshTree()
        }
    }
    var reopenLastFolder: Bool { didSet { defaults.set(reopenLastFolder, forKey: Keys.reopenLastFolder) } }
    var restoreTabs: Bool { didSet { defaults.set(restoreTabs, forKey: Keys.restoreTabs) } }
    var reloadExternalChanges: Bool { didSet { defaults.set(reloadExternalChanges, forKey: Keys.reloadExternalChanges) } }

    // MARK: Apariencia
    var appearance: Appearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: Keys.appearance)
            applyAppearance()
        }
    }

    // MARK: Modo
    /// Básico: lo esencial para escribir código. Experto: además terminal, git, despliegue, varios cursores, Emmet…
    var expertMode: Bool { didSet { defaults.set(expertMode, forKey: Keys.expertMode) } }

    // MARK: Bienvenida y recientes
    var hasCompletedOnboarding: Bool { didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding) } }
    /// Muestra la bienvenida (no se guarda).
    var showOnboarding = false
    private(set) var recentFolders: [String]

    private let defaults = UserDefaults.standard

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            Keys.fontSize: Double(AppSettings.defaultFontSize),
            Keys.fontName: "",
            Keys.tabWidth: 4,
            Keys.indentWithTabs: false,
            Keys.wrapsLines: false,
            Keys.showLineNumbers: true,
            Keys.highlightCurrentLine: true,
            Keys.autoCloseBrackets: true,
            Keys.showHiddenFiles: false,
            Keys.reopenLastFolder: true,
            Keys.restoreTabs: true,
            Keys.reloadExternalChanges: true,
            Keys.appearance: Appearance.system.rawValue,
            Keys.hasCompletedOnboarding: false,
            Keys.themeID: "xcode",
            Keys.showMinimap: true,
            Keys.showBreadcrumbs: true,
            Keys.lintOnSave: true
        ])

        let storedSize = CGFloat(defaults.double(forKey: Keys.fontSize))
        fontSize = AppSettings.fontSizeRange.contains(storedSize) ? storedSize : AppSettings.defaultFontSize
        fontName = defaults.string(forKey: Keys.fontName) ?? ""
        let storedTab = defaults.integer(forKey: Keys.tabWidth)
        tabWidth = [2, 3, 4, 8].contains(storedTab) ? storedTab : 4
        indentWithTabs = defaults.bool(forKey: Keys.indentWithTabs)
        wrapsLines = defaults.bool(forKey: Keys.wrapsLines)
        showLineNumbers = defaults.bool(forKey: Keys.showLineNumbers)
        highlightCurrentLine = defaults.bool(forKey: Keys.highlightCurrentLine)
        autoCloseBrackets = defaults.bool(forKey: Keys.autoCloseBrackets)
        let storedTheme = defaults.string(forKey: Keys.themeID) ?? "xcode"
        themeID = storedTheme
        EditorTheme.current = EditorPalette.named(storedTheme)
        showMinimap = defaults.bool(forKey: Keys.showMinimap)
        showBreadcrumbs = defaults.bool(forKey: Keys.showBreadcrumbs)
        lintOnSave = defaults.bool(forKey: Keys.lintOnSave)
        showHiddenFiles = defaults.bool(forKey: Keys.showHiddenFiles)
        reopenLastFolder = defaults.bool(forKey: Keys.reopenLastFolder)
        restoreTabs = defaults.bool(forKey: Keys.restoreTabs)
        reloadExternalChanges = defaults.bool(forKey: Keys.reloadExternalChanges)
        appearance = Appearance(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        let completed = defaults.bool(forKey: Keys.hasCompletedOnboarding)
        hasCompletedOnboarding = completed
        // Quien ya usaba Órbita sigue con todo; quien la instala ahora empieza en Básico.
        if defaults.object(forKey: Keys.expertMode) == nil { defaults.set(completed, forKey: Keys.expertMode) }
        expertMode = defaults.bool(forKey: Keys.expertMode)
        recentFolders = defaults.stringArray(forKey: Keys.recentFolders) ?? []
        showOnboarding = !completed
    }

    // MARK: - Acciones

    func applyAppearance() {
        switch appearance {
        case .system: NSApp?.appearance = nil
        case .light: NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }

    func noteRecentFolder(_ url: URL) {
        let path = url.path(percentEncoded: false)
        var list = recentFolders.filter { $0 != path }
        list.insert(path, at: 0)
        recentFolders = Array(list.prefix(10))
        defaults.set(recentFolders, forKey: Keys.recentFolders)
    }

    func clearRecentFolders() {
        recentFolders = []
        defaults.set(recentFolders, forKey: Keys.recentFolders)
    }

    /// Carpetas recientes que siguen existiendo.
    var existingRecentFolders: [URL] {
        recentFolders.compactMap { path in
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return nil }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
    }

    func resetEditorSettings() {
        fontSize = AppSettings.defaultFontSize
        fontName = ""
        tabWidth = 4
        indentWithTabs = false
        wrapsLines = false
        showLineNumbers = true
        highlightCurrentLine = true
        autoCloseBrackets = true
        themeID = "xcode"
        showMinimap = true
        showBreadcrumbs = true
        lintOnSave = true
    }

    func finishOnboarding() {
        hasCompletedOnboarding = true
        showOnboarding = false
    }

    var editorOptions: EditorOptions {
        EditorOptions(
            fontName: fontName,
            fontSize: fontSize,
            tabWidth: tabWidth,
            wrapsLines: wrapsLines,
            showLineNumbers: showLineNumbers,
            highlightCurrentLine: highlightCurrentLine,
            autoCloseBrackets: autoCloseBrackets,
            themeID: themeID
        )
    }

    // MARK: - Fuentes monoespaciadas instaladas

    struct MonospacedFont: Identifiable, Hashable {
        let postScriptName: String
        let familyName: String
        var id: String { postScriptName }
    }

    static func installedMonospacedFonts() -> [MonospacedFont] {
        let manager = NSFontManager.shared
        var fonts: [MonospacedFont] = []
        for family in manager.availableFontFamilies {
            guard let members = manager.availableMembers(ofFontFamily: family), !members.isEmpty else { continue }
            let regular = members.first { member in
                (member.count > 1 ? member[1] as? String : nil) == "Regular"
            } ?? members[0]
            guard let postScript = regular.first as? String,
                  let font = NSFont(name: postScript, size: 12),
                  font.isFixedPitch else { continue }
            fonts.append(MonospacedFont(postScriptName: postScript, familyName: family))
        }
        return fonts.sorted { $0.familyName.localizedStandardCompare($1.familyName) == .orderedAscending }
    }
}

/// Opciones que se aplican a cada editor.
struct EditorOptions: Equatable {
    var fontName: String
    var fontSize: CGFloat
    var tabWidth: Int
    var wrapsLines: Bool
    var showLineNumbers: Bool
    var highlightCurrentLine: Bool
    var autoCloseBrackets: Bool
    var themeID: String = "xcode"

    func makeFont() -> NSFont {
        if !fontName.isEmpty, let font = NSFont(name: fontName, size: fontSize) {
            return font
        }
        return NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
    }
}
