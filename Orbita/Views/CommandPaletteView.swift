import SwiftUI
import AppKit

struct PaletteCommand: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let shortcut: String
    var isEnabled = true
    let action: @MainActor () -> Void
}

/// Paleta de comandos (⇧⌘P): busca y ejecuta cualquier acción de Órbita.
struct CommandPaletteView: View {
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var query = ""
    @State private var selectedIndex = 0
    @FocusState private var isSearchFocused: Bool

    /// Comandos que solo aparecen en modo Experto.
    private static let expertOnly: Set<String> = [
        "terminal", "http", "deploy", "deploySettings", "nextOccurrence", "allOccurrences", "foldAll", "unfoldAll", "compareGit", "cli"
    ]

    private var commands: [PaletteCommand] {
        let hasEditor = workspace.activeEditor != nil
        let hasFolder = workspace.rootURL != nil
        let settings = AppSettings.shared

        var list: [PaletteCommand] = [
            PaletteCommand(id: "quickOpen", title: String(localized: "Quick Open"), symbol: "magnifyingglass", shortcut: "⌘P", isEnabled: hasFolder) { workspace.showQuickOpen = true },
            PaletteCommand(id: "newFile", title: String(localized: "New File"), symbol: "doc.badge.plus", shortcut: "⌘N") { workspace.newUntitled() },
            PaletteCommand(id: "openFolder", title: String(localized: "Open Folder…"), symbol: "folder.badge.plus", shortcut: "⌘O") { workspace.openFolderPanel() },
            PaletteCommand(id: "openFile", title: String(localized: "Open File…"), symbol: "doc", shortcut: "⇧⌘O") { workspace.openFilePanel() },
            PaletteCommand(id: "save", title: String(localized: "Save"), symbol: "square.and.arrow.down", shortcut: "⌘S", isEnabled: workspace.selectedDocument != nil) { workspace.saveCurrent() },
            PaletteCommand(id: "saveAll", title: String(localized: "Save All"), symbol: "square.and.arrow.down.on.square", shortcut: "⌥⌘S") { workspace.saveAll() },
            PaletteCommand(id: "close", title: String(localized: "Close Tab"), symbol: "xmark.square", shortcut: "⌘W", isEnabled: workspace.selectedDocument != nil) { workspace.closeCurrent() },
            PaletteCommand(id: "projectSearch", title: String(localized: "Search in Project"), symbol: "text.magnifyingglass", shortcut: "⇧⌘F", isEnabled: hasFolder) { workspace.showProjectSearch() },
            PaletteCommand(id: "find", title: String(localized: "Find in File"), symbol: "magnifyingglass", shortcut: "⌘F", isEnabled: hasEditor) { TextFinderAction.send(.showFindInterface) },
            PaletteCommand(id: "replace", title: String(localized: "Find and Replace in File"), symbol: "arrow.left.arrow.right", shortcut: "⌥⌘F", isEnabled: hasEditor) { TextFinderAction.send(.showReplaceInterface) },
            PaletteCommand(id: "goToLine", title: String(localized: "Go to Line…"), symbol: "arrow.down.to.line", shortcut: "⌘L", isEnabled: hasEditor) { workspace.goToLinePrompt() },
            PaletteCommand(id: "comment", title: String(localized: "Comment / Uncomment"), symbol: "text.bubble", shortcut: "⌘/", isEnabled: hasEditor) { workspace.activeEditor?.toggleComment() },
            PaletteCommand(id: "duplicate", title: String(localized: "Duplicate Line"), symbol: "plus.square.on.square", shortcut: "⇧⌘D", isEnabled: hasEditor) { workspace.activeEditor?.duplicateLines() },
            PaletteCommand(id: "complete", title: String(localized: "Complete Word"), symbol: "text.append", shortcut: "Esc", isEnabled: hasEditor) { EditorActions.complete() },
            PaletteCommand(id: "format", title: String(localized: "Format Document"), symbol: "wand.and.stars", shortcut: "⌥⇧F", isEnabled: hasEditor) { workspace.formatCurrentDocument() },
            PaletteCommand(id: "wrap", title: settings.wrapsLines ? String(localized: "Turn Off Line Wrapping") : String(localized: "Turn On Line Wrapping"), symbol: "text.word.spacing", shortcut: "⌥Z") { workspace.toggleWrapsLines() },
            PaletteCommand(id: "minimap", title: settings.showMinimap ? String(localized: "Hide Minimap") : String(localized: "Show Minimap"), symbol: "sidebar.right", shortcut: "") { settings.showMinimap.toggle() },
            PaletteCommand(id: "breadcrumbs", title: settings.showBreadcrumbs ? String(localized: "Hide File Path") : String(localized: "Show File Path"), symbol: "chevron.right.2", shortcut: "") { settings.showBreadcrumbs.toggle() },
            PaletteCommand(id: "terminal", title: workspace.showTerminal ? String(localized: "Hide Terminal") : String(localized: "Show Terminal"), symbol: "terminal", shortcut: "⌃`") { workspace.toggleTerminal() },
            PaletteCommand(id: "preview", title: workspace.showPreview ? String(localized: "Hide Preview") : String(localized: "Show Preview"), symbol: "eye", shortcut: "⇧⌘V") { workspace.togglePreview() },
            PaletteCommand(id: "deploy", title: String(localized: "Upload Current File to Server"), symbol: "icloud.and.arrow.up", shortcut: "⌃⌘U", isEnabled: workspace.selectedDocument?.url != nil && hasFolder) { workspace.deployCurrentFile() },
            PaletteCommand(id: "deploySettings", title: String(localized: "Deployment Settings (FTP / SFTP)…"), symbol: "server.rack", shortcut: "", isEnabled: hasFolder) { workspace.showDeploySettings = true },
            PaletteCommand(id: "refreshTree", title: String(localized: "Refresh File Tree"), symbol: "arrow.clockwise", shortcut: "⇧⌘R", isEnabled: hasFolder) { workspace.refreshTree() },
            PaletteCommand(id: "fontUp", title: String(localized: "Bigger Text"), symbol: "textformat.size.larger", shortcut: "⌘+") { workspace.changeFontSize(by: 1) },
            PaletteCommand(id: "fontDown", title: String(localized: "Smaller Text"), symbol: "textformat.size.smaller", shortcut: "⌘-") { workspace.changeFontSize(by: -1) },
            PaletteCommand(id: "nextOccurrence", title: String(localized: "Select Next Occurrence (Multiple Cursors)"), symbol: "character.cursor.ibeam", shortcut: "⌘D", isEnabled: hasEditor) { workspace.activeEditor?.editingView.selectNextOccurrence() },
            PaletteCommand(id: "allOccurrences", title: String(localized: "Select All Occurrences"), symbol: "text.cursor", shortcut: "⇧⌘L", isEnabled: hasEditor) { workspace.activeEditor?.editingView.selectAllOccurrences() },
            PaletteCommand(id: "foldAll", title: String(localized: "Fold All"), symbol: "chevron.right.square", shortcut: "⌥⇧⌘←", isEnabled: hasEditor) { workspace.activeEditor?.editingView.foldAll() },
            PaletteCommand(id: "unfoldAll", title: String(localized: "Unfold All"), symbol: "chevron.down.square", shortcut: "⌥⇧⌘→", isEnabled: hasEditor) { workspace.activeEditor?.editingView.unfoldAll() },
            PaletteCommand(id: "split", title: String(localized: "Split Editor"), symbol: "rectangle.split.2x1", shortcut: "⌘\\", isEnabled: hasEditor || workspace.splitDocumentID != nil) { workspace.toggleSplit() },
            PaletteCommand(id: "compareSaved", title: String(localized: "Compare with Saved Version"), symbol: "arrow.left.arrow.right", shortcut: "", isEnabled: hasEditor) { workspace.compareWithSaved() },
            PaletteCommand(id: "compareGit", title: String(localized: "Compare with Last Commit (git)"), symbol: "arrow.triangle.branch", shortcut: "", isEnabled: hasEditor) { workspace.compareWithGitHead() },
            PaletteCommand(id: "compareFile", title: String(localized: "Compare with Another File…"), symbol: "doc.on.doc", shortcut: "", isEnabled: hasEditor) { workspace.compareCurrentWithFile() },
            PaletteCommand(id: "http", title: String(localized: "Send HTTP Request"), symbol: "paperplane", shortcut: "⌥⌘↩", isEnabled: hasEditor) { workspace.sendHTTPRequest() },
            PaletteCommand(id: "settings", title: String(localized: "Settings…"), symbol: "gearshape", shortcut: "⌘,") { openSettings() },
            PaletteCommand(id: "help", title: String(localized: "Órbita Help"), symbol: "questionmark.circle", shortcut: "⌘?") {
                HelpCenter.shared.selectedTopic = .gettingStarted
                openWindow(id: "help")
            },
            PaletteCommand(id: "definition", title: String(localized: "Go to Definition (Language Server)"), symbol: "arrow.turn.down.right", shortcut: "", isEnabled: hasEditor) { workspace.goToDefinition() },
        ]
        #if !ORBITA_STORE
        list.append(PaletteCommand(id: "cli", title: String(localized: "Install the “orbita” Command in Terminal"), symbol: "apple.terminal", shortcut: "") { workspace.installCLI() })
        #endif
        for palette in EditorPalette.all + UserExtensions.themes {
            list.append(PaletteCommand(id: "theme-\(palette.id)", title: String(localized: "Theme: \(palette.name)"), symbol: "paintpalette", shortcut: "") {
                settings.themeID = palette.id
            })
        }
        for language in Language.allCases {
            list.append(PaletteCommand(id: "lang-\(language.rawValue)", title: String(localized: "Language: \(language.displayName)"), symbol: "chevron.left.forwardslash.chevron.right", shortcut: "", isEnabled: hasEditor) {
                workspace.selectedDocument?.setLanguage(language)
            })
        }
        return list
    }

    private var results: [PaletteCommand] {
        let expert = AppSettings.shared.expertMode
        let available = commands.filter { $0.isEnabled && (expert || !Self.expertOnly.contains($0.id)) }
        let normalized = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !normalized.isEmpty else { return available }
        let words = normalized.split(separator: " ").map(String.init)
        return available
            .compactMap { command -> (PaletteCommand, Int)? in
                let title = command.title.lowercased().folding(options: .diacriticInsensitive, locale: nil)
                let foldedWords = words.map { $0.folding(options: .diacriticInsensitive, locale: nil) }
                guard foldedWords.allSatisfy({ title.contains($0) }) else { return nil }
                let score = title.hasPrefix(foldedWords[0]) ? 100 - title.count : 50 - title.count
                return (command, score)
            }
            .sorted { $0.1 > $1.1 }
            .map { $0.0 }
    }

    var body: some View {
        let currentResults = results

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "command")
                    .foregroundStyle(.secondary)
                TextField("Type a command…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($isSearchFocused)
                    .onSubmit { run(currentResults) }
                    .onKeyPress(.downArrow) {
                        move(1, count: currentResults.count)
                        return .handled
                    }
                    .onKeyPress(.upArrow) {
                        move(-1, count: currentResults.count)
                        return .handled
                    }
            }
            .padding(12)

            Divider()

            if currentResults.isEmpty {
                Text("No matching commands")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    List {
                        ForEach(Array(currentResults.enumerated()), id: \.element.id) { index, command in
                            row(command, selected: index == selectedIndex)
                                .id(index)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectedIndex = index
                                    run(currentResults)
                                }
                        }
                    }
                    .listStyle(.plain)
                    .onChange(of: selectedIndex) { _, newValue in
                        proxy.scrollTo(newValue)
                    }
                }
            }

            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
        }
        .onExitCommand { dismiss() }
        .frame(width: 580, height: 400)
        .onAppear { isSearchFocused = true }
        .onChange(of: query) { selectedIndex = 0 }
    }

    private func row(_ command: PaletteCommand, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: command.symbol)
                .foregroundStyle(selected ? Color.white : Color.secondary)
                .frame(width: 18)
            Text(command.title)
                .foregroundStyle(selected ? Color.white : Color.primary)
            Spacer()
            if !command.shortcut.isEmpty {
                Text(command.shortcut)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(selected ? Color.accentColor : Color.clear)
        )
        .listRowSeparator(.hidden)
    }

    private func move(_ delta: Int, count: Int) {
        guard count > 0 else { return }
        selectedIndex = min(max(selectedIndex + delta, 0), count - 1)
    }

    private func run(_ currentResults: [PaletteCommand]) {
        guard currentResults.indices.contains(selectedIndex) else { return }
        let action = currentResults[selectedIndex].action
        dismiss()
        // Esperar a que se cierre la hoja para que el editor recupere el foco.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 200_000_000)
            action()
        }
    }
}

/// Acciones que van al NSTextView activo a través de la cadena de respuesta.
@MainActor
enum EditorActions {
    static func complete() {
        NSApp.sendAction(#selector(NSTextView.complete(_:)), to: nil, from: nil)
    }
}
