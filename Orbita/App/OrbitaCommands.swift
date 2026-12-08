import SwiftUI
import AppKit

struct OrbitaCommands: Commands {
    let workspace: Workspace
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("Acerca de Órbita") { AboutPanel.show() }
        }

        CommandGroup(after: .appSettings) {
            Button(workspace.isCLIInstalled ? String(localized: "Reinstalar el comando «orbita»…") : String(localized: "Instalar el comando «orbita»…")) {
                workspace.installCLI()
            }
        }

        CommandGroup(replacing: .help) {
            Button("Ayuda de Órbita") { openHelp(.gettingStarted) }
                .keyboardShortcut("?", modifiers: .command)
            Button("Atajos de teclado") { openHelp(.shortcuts) }
            Divider()
            Button("Bienvenida a Órbita…") {
                AppSettings.shared.showOnboarding = true
                openWindow(id: "main")
            }
        }

        CommandGroup(replacing: .newItem) {
            Button("Nuevo archivo") { workspace.newUntitled() }
                .keyboardShortcut("n")
            Divider()
            Button("Abrir carpeta…") { workspace.openFolderPanel() }
                .keyboardShortcut("o")
            Button("Abrir archivo…") { workspace.openFilePanel() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            Menu("Abrir reciente") {
                let recents = AppSettings.shared.existingRecentFolders
                ForEach(recents, id: \.self) { url in
                    Button(url.lastPathComponent) { workspace.openFolder(url) }
                }
                if !recents.isEmpty { Divider() }
                Button("Borrar menú") { AppSettings.shared.clearRecentFolders() }
                    .disabled(recents.isEmpty)
            }
            Button("Abrir rápido…") { workspace.showQuickOpen = true }
                .keyboardShortcut("p")
            Button("Paleta de comandos…") { workspace.showCommandPalette = true }
                .keyboardShortcut("p", modifiers: [.command, .shift])
        }

        CommandGroup(replacing: .saveItem) {
            Button("Guardar") { workspace.saveCurrent() }
                .keyboardShortcut("s")
            Button("Guardar todo") { workspace.saveAll() }
                .keyboardShortcut("s", modifiers: [.command, .option])
            Divider()
            Button("Subir al servidor") { workspace.deployCurrentFile() }
                .keyboardShortcut("u", modifiers: [.command, .control])
                .disabled(workspace.rootURL == nil)
            Button("Configurar despliegue…") { workspace.showDeploySettings = true }
                .disabled(workspace.rootURL == nil)
            Divider()
            Button("Cerrar pestaña") { workspace.closeCurrent() }
                .keyboardShortcut("w")
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Buscar…") { TextFinderAction.send(.showFindInterface) }
                .keyboardShortcut("f")
            Button("Buscar y reemplazar…") { TextFinderAction.send(.showReplaceInterface) }
                .keyboardShortcut("f", modifiers: [.command, .option])
            Button("Buscar siguiente") { TextFinderAction.send(.nextMatch) }
                .keyboardShortcut("g")
            Button("Buscar anterior") { TextFinderAction.send(.previousMatch) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
            Button("Usar selección para buscar") { TextFinderAction.send(.setSearchString) }
                .keyboardShortcut("e")
            Button("Buscar en el proyecto…") { workspace.showProjectSearch() }
                .keyboardShortcut("f", modifiers: [.command, .shift])
        }

        CommandMenu("Editor") {
            Button("Comentar / descomentar") { workspace.activeEditor?.toggleComment() }
                .keyboardShortcut("/")
            Divider()
            Button("Aumentar sangría") { workspace.activeEditor?.shiftIndent(right: true) }
                .keyboardShortcut("]")
            Button("Reducir sangría") { workspace.activeEditor?.shiftIndent(right: false) }
                .keyboardShortcut("[")
            Divider()
            Button("Duplicar línea") { workspace.activeEditor?.duplicateLines() }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            Button("Mover línea arriba") { workspace.activeEditor?.moveLines(up: true) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            Button("Mover línea abajo") { workspace.activeEditor?.moveLines(up: false) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            Divider()
            Button("Seleccionar siguiente coincidencia") { workspace.activeEditor?.editingView.selectNextOccurrence() }
                .keyboardShortcut("d")
            Button("Seleccionar todas las coincidencias") { workspace.activeEditor?.editingView.selectAllOccurrences() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            Button("Añadir cursor arriba") { workspace.activeEditor?.editingView.addCursorVertically(up: true) }
                .keyboardShortcut(.upArrow, modifiers: [.control, .shift])
            Button("Añadir cursor abajo") { workspace.activeEditor?.editingView.addCursorVertically(up: false) }
                .keyboardShortcut(.downArrow, modifiers: [.control, .shift])
            Divider()
            Button("Plegar bloque") { workspace.activeEditor?.editingView.foldAtCursor() }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            Button("Desplegar bloque") { workspace.activeEditor?.editingView.unfoldAtCursor() }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            Button("Plegar todo") { workspace.activeEditor?.editingView.foldAll() }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option, .shift])
            Button("Desplegar todo") { workspace.activeEditor?.editingView.unfoldAll() }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option, .shift])
            Divider()
            Button("Ir a la línea…") { workspace.goToLinePrompt() }
                .keyboardShortcut("l")
            Divider()
            Button("Autocompletar") { EditorActions.complete() }
                .keyboardShortcut(.escape, modifiers: .option)
            Button("Formatear documento") { workspace.formatCurrentDocument() }
                .keyboardShortcut("f", modifiers: [.option, .shift])
            Divider()
            Menu("Comparar") {
                Button("Con la versión guardada") { workspace.compareWithSaved() }
                Button("Con el último commit (git)") { workspace.compareWithGitHead() }
                Button("Con otro archivo…") { workspace.compareCurrentWithFile() }
            }
            .disabled(workspace.selectedDocument == nil)
            Divider()
            Toggle("Ajustar líneas", isOn: Binding(
                get: { workspace.wrapsLines },
                set: { _ in workspace.toggleWrapsLines() }
            ))
            .keyboardShortcut("z", modifiers: .option)
        }

        CommandGroup(after: .sidebar) {
            Divider()
            Button("Aumentar texto") { workspace.changeFontSize(by: 1) }
                .keyboardShortcut("+")
            Button("Reducir texto") { workspace.changeFontSize(by: -1) }
                .keyboardShortcut("-")
            Button("Tamaño de texto por defecto") { workspace.resetFontSize() }
                .keyboardShortcut("0")
            Divider()
            Toggle("Terminal", isOn: Binding(
                get: { workspace.showTerminal },
                set: { workspace.showTerminal = $0 }
            ))
            .keyboardShortcut("`", modifiers: .control)
            Toggle("Vista previa", isOn: Binding(
                get: { workspace.showPreview },
                set: { workspace.showPreview = $0 }
            ))
            .keyboardShortcut("v", modifiers: [.command, .shift])
            Toggle("Editor dividido", isOn: Binding(
                get: { workspace.splitDocumentID != nil },
                set: { _ in workspace.toggleSplit() }
            ))
            .keyboardShortcut("\\", modifiers: .command)
            Toggle("Minimapa", isOn: Binding(
                get: { AppSettings.shared.showMinimap },
                set: { AppSettings.shared.showMinimap = $0 }
            ))
            Toggle("Ruta del archivo", isOn: Binding(
                get: { AppSettings.shared.showBreadcrumbs },
                set: { AppSettings.shared.showBreadcrumbs = $0 }
            ))
            Divider()
            Button("Pestaña siguiente") { workspace.selectAdjacentTab(1) }
                .keyboardShortcut(.tab, modifiers: .control)
            Button("Pestaña anterior") { workspace.selectAdjacentTab(-1) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
            Divider()
            Button("Actualizar árbol de archivos") { workspace.refreshTree() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
        }
    }
}

extension OrbitaCommands {
    @MainActor
    private func openHelp(_ topic: HelpTopic) {
        HelpCenter.shared.searchText = ""
        HelpCenter.shared.selectedTopic = topic
        openWindow(id: "help")
    }
}

@MainActor
enum AboutPanel {
    static func show() {
        let credits = NSAttributedString(
            string: String(localized: "Editor de código nativo para macOS.\nHecho con SwiftUI y AppKit por David Vaz Guijarro."),
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
        )
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Órbita",
            .credits: credits
        ])
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// Envía acciones de la barra de búsqueda nativa al NSTextView activo.
@MainActor
enum TextFinderAction {
    static func send(_ action: NSTextFinder.Action) {
        let sender = NSMenuItem()
        sender.tag = action.rawValue
        NSApp.sendAction(#selector(NSResponder.performTextFinderAction(_:)), to: nil, from: sender)
    }
}
