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
                .tabItem { Label("Apariencia", systemImage: "paintpalette") }
            IntegrationsSettingsView(settings: settings)
                .tabItem { Label("Integraciones", systemImage: "puzzlepiece.extension") }
            ScrollView {
                ShortcutTableView()
                    .padding(20)
            }
            .tabItem { Label("Atajos", systemImage: "command") }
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
            Section("Idioma") {
                Picker("Idioma de la interfaz", selection: $language) {
                    ForEach(AppLanguage.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .onChange(of: language) { _, newValue in
                    newValue.apply()
                    AppLanguage.offerRelaunch()
                }
            }

            Section("Al iniciar") {
                Toggle("Reabrir la última carpeta", isOn: $settings.reopenLastFolder)
                Toggle("Restaurar las pestañas abiertas", isOn: $settings.restoreTabs)
                    .disabled(!settings.reopenLastFolder)
            }

            Section("Archivos") {
                Toggle("Recargar archivos modificados fuera de Órbita", isOn: $settings.reloadExternalChanges)
                Toggle("Mostrar archivos ocultos", isOn: $settings.showHiddenFiles)
                Text(".git, node_modules y .DS_Store se ocultan siempre.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Carpetas recientes") {
                let recents = settings.existingRecentFolders
                if recents.isEmpty {
                    Text("Todavía no has abierto ninguna carpeta.")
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
                    Button("Borrar la lista de recientes", role: .destructive) {
                        settings.clearRecentFolders()
                    }
                }
            }

            Section("Bienvenida") {
                Button {
                    settings.showOnboarding = true
                    NSApp.keyWindow?.performClose(nil)
                } label: {
                    Label("Volver a mostrar la bienvenida", systemImage: "sparkles")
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
            Section("Texto") {
                Picker("Fuente", selection: $settings.fontName) {
                    Text("Monoespaciada del sistema").tag("")
                    if !fonts.isEmpty { Divider() }
                    ForEach(fonts) { font in
                        Text(font.familyName).tag(font.postScriptName)
                    }
                }

                LabeledContent("Tamaño") {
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

            Section("Sangría") {
                Picker("Ancho de tabulación", selection: $settings.tabWidth) {
                    Text("2").tag(2)
                    Text("3").tag(3)
                    Text("4").tag(4)
                    Text("8").tag(8)
                }
                .pickerStyle(.segmented)
                Toggle("Usar tabuladores por defecto", isOn: $settings.indentWithTabs)
                Text("Se aplica a archivos nuevos o sin sangría. En el resto, Órbita detecta si usan tabuladores o espacios.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Comportamiento") {
                Toggle("Ajustar líneas largas", isOn: $settings.wrapsLines)
                Toggle("Mostrar números de línea", isOn: $settings.showLineNumbers)
                Toggle("Resaltar la línea actual", isOn: $settings.highlightCurrentLine)
                Toggle("Cerrar paréntesis, corchetes y llaves automáticamente", isOn: $settings.autoCloseBrackets)
                Toggle("Mostrar minimapa", isOn: $settings.showMinimap)
                Toggle("Mostrar la ruta del archivo encima del editor", isOn: $settings.showBreadcrumbs)
                Toggle("Comprobar la sintaxis al guardar (PHP, JavaScript, JSON)", isOn: $settings.lintOnSave)
            }

            Section {
                Button("Restablecer los valores del editor") {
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

    var body: some View {
        Form {
            Section("Modo") {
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

            Section("Tema del editor") {
                ForEach(EditorPalette.all) { palette in
                    ThemeRow(palette: palette, isSelected: settings.themeID == palette.id) {
                        settings.themeID = palette.id
                    }
                }
            }

            Section {
                Text("«Órbita (automático)» se adapta al modo claro y al oscuro. Los demás temas usan siempre sus propios colores. El color de acento es el que tengas elegido en los Ajustes del Sistema.")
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
    @State private var cliInstalled = false

    struct ToolStatus: Identifiable {
        let id: String
        let name: String
        let purpose: String
        let path: String?
        let install: String
    }

    var body: some View {
        Form {
            Section("Herramientas detectadas") {
                if tools.isEmpty {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Buscando…").foregroundStyle(.secondary)
                    }
                }
                ForEach(tools) { tool in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: tool.path == nil ? "xmark.circle" : "checkmark.circle.fill")
                            .foregroundStyle(tool.path == nil ? Color.secondary : Color.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tool.name).font(.body.weight(.medium))
                            Text(tool.purpose).font(.caption).foregroundStyle(.secondary)
                            Text(tool.path ?? String(localized: "No instalado · \(tool.install)"))
                                .font(.caption.monospaced())
                                .foregroundStyle(.tertiary)
                                .textSelection(.enabled)
                        }
                    }
                }
                Button("Volver a comprobar") { detect() }
            }

            Section("Comando de terminal") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("orbita")
                            .font(.body.monospaced())
                        Text("Abre archivos o carpetas desde la Terminal: «orbita .» o «orbita index.php».")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(cliInstalled ? String(localized: "Reinstalar…") : String(localized: "Instalar…")) {
                        Workspace.shared.installCLI()
                        cliInstalled = Workspace.shared.isCLIInstalled
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            cliInstalled = Workspace.shared.isCLIInstalled
            detect()
        }
    }

    private func detect() {
        tools = []
        Task {
            let found = await Task.detached(priority: .userInitiated) { () -> [ToolStatus] in
                [
                    ToolStatus(id: "git", name: "Git", purpose: String(localized: "Rama, cambios en el árbol y marcas del margen"), path: Shell.which("git"), install: "xcode-select --install"),
                    ToolStatus(id: "php", name: "PHP", purpose: String(localized: "Comprobar sintaxis y vista previa de archivos PHP"), path: Shell.which("php"), install: "brew install php"),
                    ToolStatus(id: "node", name: "Node.js", purpose: String(localized: "Comprobar sintaxis de JavaScript"), path: Shell.which("node"), install: "brew install node"),
                    ToolStatus(id: "prettier", name: "Prettier", purpose: String(localized: "Formatear HTML, CSS, JavaScript, Markdown…"), path: Shell.which("prettier"), install: "npm install -g prettier"),
                    ToolStatus(id: "curl", name: String(localized: "curl con SFTP"), purpose: String(localized: "Subir archivos por SFTP (FTP funciona con el de macOS)"), path: Deploy.curlPath(for: .sftp), install: "brew install curl")
                ]
            }.value
            tools = found
        }
    }
}
