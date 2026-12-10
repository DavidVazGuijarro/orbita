import SwiftUI
import AppKit

struct SettingsView: View {
    @Bindable var settings: AppSettings

    var body: some View {
        TabView {
            GeneralSettingsView(settings: settings)
                .tabItem { Label("General", systemImage: "gearshape") }
            EditorSettingsView(settings: settings)
                .tabItem { Label("Editor", systemImage: "chevron.left.forwardslash.chevron.right") }
            AppearanceSettingsView(settings: settings)
                .tabItem { Label("Appearance", systemImage: "paintpalette") }
            IntegrationsSettingsView(settings: settings)
                .tabItem { Label("Integrations", systemImage: "puzzlepiece.extension") }
            LicenseView()
                .tabItem { Label(String(localized: "License"), systemImage: "checkmark.seal") }
            ScrollView {
                ShortcutTableView()
                    .padding(20)
            }
            .tabItem { Label("Shortcuts", systemImage: "command") }
        }
        .frame(width: 600, height: 560)
    }
}

// MARK: - General

struct GeneralSettingsView: View {
    @Bindable var settings: AppSettings
    @State private var language = AppLanguage.current

    var body: some View {
        Form {
            Section("Language") {
                Picker("Interface language", selection: $language) {
                    ForEach(AppLanguage.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .onChange(of: language) { _, newValue in
                    newValue.apply()
                    AppLanguage.offerRelaunch()
                }
            }

            Section("Mode") {
                Picker("Mode", selection: $settings.expertMode) {
                    Text("Basic").tag(false)
                    Text("Expert").tag(true)
                }
                .pickerStyle(.segmented)
                Text("Basic shows what you need to write code. Expert adds the terminal, git, deployment, multiple cursors, Emmet and more.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("At Launch") {
                Toggle("Reopen the last folder", isOn: $settings.reopenLastFolder)
                Toggle("Restore open tabs", isOn: $settings.restoreTabs)
                    .disabled(!settings.reopenLastFolder)
            }

            Section("Files") {
                Toggle("Reload files changed outside Órbita", isOn: $settings.reloadExternalChanges)
                Toggle("Show hidden files", isOn: $settings.showHiddenFiles)
                Text(".git, node_modules and .DS_Store are always hidden.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            PreferenceTransfer(settings: settings)
            Section("Recent Folders") {
                let recents = settings.existingRecentFolders
                if recents.isEmpty {
                    Text("You haven’t opened any folders yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(recents, id: \.self) { url in
                        HStack {
                            Image(systemName: "folder")
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(url.lastPathComponent)
                                Text(url.deletingLastPathComponent().path(percentEncoded: false))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                    }
                    Button("Clear Recent Folders", role: .destructive) {
                        settings.clearRecentFolders()
                    }
                }
            }

            Section("Welcome") {
                Button {
                    settings.showOnboarding = true
                    NSApp.keyWindow?.performClose(nil)
                } label: {
                    Label("Show the Welcome Again", systemImage: "sparkles")
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Editor

struct EditorSettingsView: View {
    @Bindable var settings: AppSettings
    @State private var fonts: [AppSettings.MonospacedFont] = []

    private let sample = """
    function saludar(nombre) {
        // Devuelve un saludo
        return `Hola, ${nombre}!`;
    }
    """

    var body: some View {
        Form {
            Section("Text") {
                Picker("Font", selection: $settings.fontName) {
                    Text("System monospaced").tag("")
                    if !fonts.isEmpty { Divider() }
                    ForEach(fonts) { font in
                        Text(font.familyName).tag(font.postScriptName)
                    }
                }

                LabeledContent("Size") {
                    HStack(spacing: 8) {
                        Slider(value: $settings.fontSize, in: AppSettings.fontSizeRange, step: 1)
                            .frame(width: 160)
                        Text("\(Int(settings.fontSize)) pt")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }

                Text(sample)
                    .font(Font(settings.editorOptions.makeFont() as CTFont))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .textBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Color.primary.opacity(0.1))
                    )
            }

            Section("Indentation") {
                Picker("Tab width", selection: $settings.tabWidth) {
                    Text("2").tag(2)
                    Text("3").tag(3)
                    Text("4").tag(4)
                    Text("8").tag(8)
                }
                .pickerStyle(.segmented)
                Toggle("Use tabs by default", isOn: $settings.indentWithTabs)
                Text("Applies to new or unindented files. For the rest, Órbita detects whether they use tabs or spaces.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Behavior") {
                Toggle("Wrap long lines", isOn: $settings.wrapsLines)
                Toggle("Show line numbers", isOn: $settings.showLineNumbers)
                Toggle("Highlight the current line", isOn: $settings.highlightCurrentLine)
                Toggle("Close parentheses, brackets and braces automatically", isOn: $settings.autoCloseBrackets)
                Toggle("Show Minimap", isOn: $settings.showMinimap)
                Toggle("Show the file path above the editor", isOn: $settings.showBreadcrumbs)
                Toggle("Check syntax on save (PHP, JavaScript, JSON)", isOn: $settings.lintOnSave)
            }

            Section {
                Button("Reset Editor Settings") {
                    settings.resetEditorSettings()
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            if fonts.isEmpty { fonts = AppSettings.installedMonospacedFonts() }
        }
    }
}

// MARK: - Apariencia

struct AppearanceSettingsView: View {
    @Bindable var settings: AppSettings
    @State private var extensionThemes = UserExtensions.themes

    var body: some View {
        Form {
            Section("Mode") {
                HStack(spacing: 14) {
                    ForEach(AppSettings.Appearance.allCases) { appearance in
                        AppearanceOptionView(
                            appearance: appearance,
                            isSelected: settings.appearance == appearance
                        ) {
                            settings.appearance = appearance
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }

            CustomThemeControls(settings: settings)
            Section("Editor Theme") {
                ForEach(EditorPalette.all + extensionThemes) { palette in
                    let supporterTheme = EditorPalette.supporterIDs.contains(palette.id)
                    HStack {
                        ThemeRow(palette: palette, isSelected: settings.themeID == palette.id) {
                            if !supporterTheme || OrbitaLicense.shared.supporterUnlocked {
                                settings.themeID = palette.id
                            } else {
                                Workspace.shared.licenseRequest += 1
                            }
                        }
                        if supporterTheme && !OrbitaLicense.shared.supporterUnlocked { ProBadge() }
                    }
                }
            }

            Section("Extensions") {
                Text("Drop theme and snippet files (.theme.json, .snippets.json) in the extensions folder to add your own.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("Open Extensions Folder") { UserExtensions.openFolder() }
                    Button("Reload Extensions") { extensionThemes = { UserExtensions.reload(); return UserExtensions.themes }() }
                }
            }

            Section {
                Text("“Órbita (automatic)” adapts to light and dark mode. The other themes always use their own colors. The accent color is the one chosen in System Settings.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct AppearanceOptionView: View {
    let appearance: AppSettings.Appearance
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                preview
                    .frame(width: 110, height: 70)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.15),
                                          lineWidth: isSelected ? 3 : 1)
                    )
                Label(appearance.title, systemImage: appearance.symbol)
                    .font(.callout)
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var preview: some View {
        switch appearance {
        case .light:
            MiniEditorPreview(dark: false)
        case .dark:
            MiniEditorPreview(dark: true)
        case .system:
            HStack(spacing: 0) {
                MiniEditorPreview(dark: false)
                MiniEditorPreview(dark: true)
            }
        }
    }
}

/// Dibujo esquemático de una ventana del editor para elegir el modo.
struct MiniEditorPreview: View {
    let dark: Bool

    var body: some View {
        let background = dark ? Color(white: 0.13) : Color(white: 0.98)
        let sidebar = dark ? Color(white: 0.19) : Color(white: 0.92)
        let line = dark ? Color.white.opacity(0.25) : Color.black.opacity(0.15)

        HStack(spacing: 0) {
            sidebar.frame(width: 22)
            VStack(alignment: .leading, spacing: 5) {
                Capsule().fill(Color.pink.opacity(0.8)).frame(width: 26, height: 4)
                Capsule().fill(line).frame(width: 40, height: 4)
                Capsule().fill(Color.blue.opacity(0.7)).frame(width: 32, height: 4)
                Capsule().fill(line).frame(width: 22, height: 4)
                Capsule().fill(Color.green.opacity(0.7)).frame(width: 36, height: 4)
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(background)
        }
    }
}

// MARK: - Temas

struct ThemeRow: View {
    let palette: EditorPalette
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color(nsColor: palette.background))
                    HStack(spacing: 3) {
                        ForEach(Array(palette.swatches.enumerated()), id: \.offset) { _, color in
                            Capsule()
                                .fill(Color(nsColor: color))
                                .frame(width: 12, height: 4)
                        }
                    }
                    .padding(.horizontal, 7)
                }
                .frame(width: 92, height: 26)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.3)))

                Text(palette.name)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Integraciones

struct IntegrationsSettingsView: View {
    @Bindable var settings: AppSettings
    @State private var tools: [ToolStatus] = []
    #if !ORBITA_STORE
    @State private var cliInstalled = false
    #endif

    struct ToolStatus: Identifiable {
        let id: String
        let name: String
        let purpose: String
        let path: String?
        let install: String
    }

    var body: some View {
        Form {
            Section("Detected Tools") {
                if tools.isEmpty {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Searching…").foregroundStyle(.secondary)
                    }
                }
                ForEach(tools) { tool in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: tool.path == nil ? "xmark.circle" : "checkmark.circle.fill")
                            .foregroundStyle(tool.path == nil ? Color.secondary : Color.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tool.name).font(.body.weight(.medium))
                            Text(tool.purpose).font(.caption).foregroundStyle(.secondary)
                            Text(tool.path ?? String(localized: "Not installed · \(tool.install)"))
                                .font(.caption.monospaced())
                                .foregroundStyle(.tertiary)
                                .textSelection(.enabled)
                        }
                    }
                }
                Button("Check Again") { detect() }
            }

            #if !ORBITA_STORE
            Section("Terminal Command") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("orbita")
                            .font(.body.monospaced())
                        Text("Open files or folders from Terminal: “orbita .” or “orbita index.php”.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(cliInstalled ? String(localized: "Reinstall…") : String(localized: "Install…")) {
                        Workspace.shared.installCLI()
                        cliInstalled = Workspace.shared.isCLIInstalled
                    }
                }
            }
            #endif
        }
        .formStyle(.grouped)
        .onAppear {
            #if !ORBITA_STORE
            cliInstalled = Workspace.shared.isCLIInstalled
            #endif
            detect()
        }
    }

    private func detect() {
        tools = []
        Task {
            let found = await Task.detached(priority: .userInitiated) { () -> [ToolStatus] in
                [
                    ToolStatus(id: "git", name: "Git", purpose: String(localized: "Branch, changes in the tree and gutter marks"), path: Shell.which("git"), install: "xcode-select --install"),
                    ToolStatus(id: "php", name: "PHP", purpose: String(localized: "Syntax checking and preview of PHP files"), path: Shell.which("php"), install: "brew install php"),
                    ToolStatus(id: "node", name: "Node.js", purpose: String(localized: "JavaScript syntax checking"), path: Shell.which("node"), install: "brew install node"),
                    ToolStatus(id: "prettier", name: "Prettier", purpose: String(localized: "Formatting HTML, CSS, JavaScript, Markdown…"), path: Shell.which("prettier"), install: "npm install -g prettier"),
                    ToolStatus(id: "curl", name: String(localized: "curl with SFTP"), purpose: String(localized: "Uploading files via SFTP (FTP works with the macOS one)"), path: Deploy.curlPath(for: .sftp), install: "brew install curl")
                ]
            }.value
            tools = found
        }
    }
}
