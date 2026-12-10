import SwiftUI
import AppKit

enum OrbitaLinks {
    static let website = URL(string: "https://davidvazguijarro.es/proyectos/orbita/")!
    static let profile = URL(string: "https://x.com/davidvaz1999")!
    static let websiteTitle = "davidvazguijarro.es/proyectos/orbita"
    static let profileTitle = "X · @davidvaz1999"
}

struct OrbitaCommands: Commands {
    let workspace: Workspace
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(String(localized: "About \(OrbitaLicense.appName)")) { AboutPanel.show() }
            Button(String(localized: "Check for Updates…")) { UpdateChecker.checkManually() }
            Button(OrbitaLicense.shared.isPro ? String(localized: "License…") :
                    String(localized: "Get Órbita Pro…")) { openWindow(id: "license") }
        }

        #if !ORBITA_STORE
        CommandGroup(after: .appSettings) {
            Button(workspace.isCLIInstalled ? String(localized: "Reinstall the “orbita” Command…") : String(localized: "Install the “orbita” Command…")) {
                workspace.installCLI()
            }
        }

        #endif

        CommandGroup(replacing: .help) {
            Button("Órbita Help") { openHelp(.gettingStarted) }
            Button("What’s New…") {
                Task { await Changelog.shared.load() }
                openWindow(id: "whatsnew")
            }
                .keyboardShortcut("?", modifiers: .command)
            Button("Keyboard Shortcuts") { openHelp(.shortcuts) }
            Divider()
            Button("Welcome to Órbita…") {
                AppSettings.shared.showOnboarding = true
                openWindow(id: "main")
            }
            Divider()
            Button("Send Feedback…") { Feedback.send() }
            Button(OrbitaLinks.websiteTitle) { NSWorkspace.shared.open(OrbitaLinks.website) }
            Button(OrbitaLinks.profileTitle) { NSWorkspace.shared.open(OrbitaLinks.profile) }
        }

        CommandGroup(replacing: .newItem) {
            Button("New File") { workspace.newUntitled() }
                .keyboardShortcut("n")
            Divider()
            Button("Open Folder…") { workspace.openFolderPanel() }
                .keyboardShortcut("o")
            Button("Open File…") { workspace.openFilePanel() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            Menu("Open Recent") {
                let recents = AppSettings.shared.existingRecentFolders
                ForEach(recents, id: \.self) { url in
                    Button(url.lastPathComponent) { workspace.openFolder(url) }
                }
                if !recents.isEmpty { Divider() }
                Button("Clear Menu") { AppSettings.shared.clearRecentFolders() }
                    .disabled(recents.isEmpty)
            }
            Button("Close Project") { workspace.closeCurrentProject() }
                .disabled(workspace.rootURL == nil)
            Button("Quick Open…") { workspace.showQuickOpen = true }
                .keyboardShortcut("p")
            if AppSettings.shared.expertMode {
                Button("Go to Symbol…") { workspace.showSymbolSearch = true }
                    .keyboardShortcut("t")
                    .disabled(workspace.rootURL == nil)
            }
            Button("Command Palette…") { workspace.showCommandPalette = true }
                .keyboardShortcut("p", modifiers: [.command, .shift])
        }

        CommandGroup(replacing: .saveItem) {
            Button("Save") { workspace.saveCurrent() }
                .keyboardShortcut("s")
            Button("Save All") { workspace.saveAll() }
                .keyboardShortcut("s", modifiers: [.command, .option])
            if AppSettings.shared.expertMode {
                Divider()
                Button("Upload to Server") { workspace.deployCurrentFile() }
                    .keyboardShortcut("u", modifiers: [.command, .control])
                    .disabled(workspace.rootURL == nil)
                if OrbitaLicense.shared.supporterUnlocked {
                    Button(UploadOnSave.shared.active ? String(localized: "Stop upload on save") : String(localized: "Upload this file on save…")) {
                        UploadOnSave.shared.toggle(workspace)
                    }
                } else {
                    Button(String(localized: "Upload on save · Pro")) { openWindow(id: "license") }
                }
                if OrbitaLicense.shared.supporterUnlocked {
                    Button("Upload Changed Files…") { workspace.showDeployChanges = true }
                        .disabled(workspace.rootURL == nil)
                } else {
                    Button(String(localized: "Upload changed files · Pro")) { openWindow(id: "license") }
                }
                if OrbitaLicense.shared.supporterUnlocked {
                    Button("Open Remote File…") { workspace.showRemoteFiles = true }
                        .disabled(workspace.rootURL == nil)
                } else {
                    Button(String(localized: "Open remote file · Pro")) { openWindow(id: "license") }
                }
                Button("Commit…") { workspace.showCommit = true }
                    .disabled(workspace.rootURL == nil)
                Button("Deployment Settings…") { workspace.showDeploySettings = true }
                    .disabled(workspace.rootURL == nil)
            }
            Divider()
            Button("Close Tab") { workspace.closeCurrent() }
                .keyboardShortcut("w")
            Button("Reopen Closed Tab") { workspace.reopenClosedTab() }
                .keyboardShortcut("t", modifiers: [.command, .shift])
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Find…") { TextFinderAction.send(.showFindInterface) }
                .keyboardShortcut("f")
            Button("Find and Replace…") { TextFinderAction.send(.showReplaceInterface) }
                .keyboardShortcut("f", modifiers: [.command, .option])
            Button("Find Next") { TextFinderAction.send(.nextMatch) }
                .keyboardShortcut("g")
            Button("Find Previous") { TextFinderAction.send(.previousMatch) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
            Button("Use Selection for Find") { TextFinderAction.send(.setSearchString) }
                .keyboardShortcut("e")
            Button("Search in Project…") { workspace.showProjectSearch() }
                .keyboardShortcut("f", modifiers: [.command, .shift])
        }

        CommandMenu("Project tools") {
            if !AppSettings.shared.expertMode {
                Text("Available in Expert mode")
            } else {
            Button("Save selected snippet…") { ProjectTools.saveSnippet(workspace) }
                .disabled(!OrbitaLicense.shared.unlocked || workspace.activeEditor == nil)
            Button("Insert snippet…") { ProjectTools.insertSnippet(workspace) }
                .disabled(!OrbitaLicense.shared.unlocked || workspace.activeEditor == nil)
            Button("New project from template…") { ProjectTools.template(workspace) }
                .disabled(!OrbitaLicense.shared.unlocked)
            Divider()
            Button("Send HTTP Request") { workspace.sendHTTPRequest() }
                .keyboardShortcut(.return, modifiers: [.command, .option])
                .disabled(workspace.activeEditor == nil)
            Divider()
            Button("Open local history…") { ProjectTools.history(workspace) }
                .disabled(!OrbitaLicense.shared.unlocked || workspace.selectedDocument?.url == nil)
            Button("Run project task…") { ProjectTools.task(workspace) }
                .disabled(!OrbitaLicense.shared.unlocked || workspace.rootURL == nil)
            }
        }

        CommandMenu("Editor") {
            Button("Comment / Uncomment") { workspace.activeEditor?.toggleComment() }
                .keyboardShortcut("/")
            Divider()
            Button("Increase Indent") { workspace.activeEditor?.shiftIndent(right: true) }
                .keyboardShortcut("]")
            Button("Decrease Indent") { workspace.activeEditor?.shiftIndent(right: false) }
                .keyboardShortcut("[")
            Divider()
            Button("Duplicate Line") { workspace.activeEditor?.duplicateLines() }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            Button("Move Line Up") { workspace.activeEditor?.moveLines(up: true) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            Button("Move Line Down") { workspace.activeEditor?.moveLines(up: false) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            if AppSettings.shared.expertMode {
            Divider()
            Button("Select Next Occurrence") { workspace.activeEditor?.editingView.selectNextOccurrence() }
                .keyboardShortcut("d")
            Button("Select All Occurrences") { workspace.activeEditor?.editingView.selectAllOccurrences() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            Button("Add Cursor Above") { workspace.activeEditor?.editingView.addCursorVertically(up: true) }
                .keyboardShortcut(.upArrow, modifiers: [.control, .shift])
            Button("Add Cursor Below") { workspace.activeEditor?.editingView.addCursorVertically(up: false) }
                .keyboardShortcut(.downArrow, modifiers: [.control, .shift])
            Divider()
            Button("Fold Block") { workspace.activeEditor?.editingView.foldAtCursor() }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            Button("Unfold Block") { workspace.activeEditor?.editingView.unfoldAtCursor() }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            Button("Fold All") { workspace.activeEditor?.editingView.foldAll() }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option, .shift])
            Button("Unfold All") { workspace.activeEditor?.editingView.unfoldAll() }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option, .shift])
            }
            Divider()
            Button("Go to Line…") { workspace.goToLinePrompt() }
                .keyboardShortcut("l")
            Divider()
            Button("Autocomplete") { EditorActions.complete() }
                .keyboardShortcut(.escape, modifiers: .option)
            Button("Format Document") { workspace.formatCurrentDocument() }
                .keyboardShortcut("f", modifiers: [.option, .shift])
            Divider()
            Menu("Compare") {
                Button("With Saved Version") { workspace.compareWithSaved() }
                Button("With Last Commit (git)") { workspace.compareWithGitHead() }
                Button("With Another File…") { workspace.compareCurrentWithFile() }
            }
            .disabled(workspace.selectedDocument == nil)
            Divider()
            Toggle("Wrap Lines", isOn: Binding(
                get: { workspace.wrapsLines },
                set: { _ in workspace.toggleWrapsLines() }
            ))
            .keyboardShortcut("z", modifiers: .option)
        }

        CommandGroup(after: .sidebar) {
            Divider()
            Button("Bigger Text") { workspace.changeFontSize(by: 1) }
                .keyboardShortcut("+")
            Button("Smaller Text") { workspace.changeFontSize(by: -1) }
                .keyboardShortcut("-")
            Button("Default Text Size") { workspace.resetFontSize() }
                .keyboardShortcut("0")
            Divider()
            if AppSettings.shared.expertMode {
                Toggle("Terminal", isOn: Binding(
                    get: { workspace.showTerminal },
                    set: { workspace.showTerminal = $0 }
                ))
                .keyboardShortcut("`", modifiers: .control)
                Button("New Terminal") {
                    if !workspace.showTerminal { workspace.showTerminal = true }
                    workspace.terminals.add()
                    workspace.terminalGeneration += 1
                }
                .keyboardShortcut("`", modifiers: [.control, .shift])
            }
            Toggle("Preview", isOn: Binding(
                get: { workspace.showPreview },
                set: { workspace.showPreview = $0 }
            ))
            .keyboardShortcut("v", modifiers: [.command, .shift])
            Toggle("Split Editor", isOn: Binding(
                get: { workspace.splitDocumentID != nil },
                set: { _ in workspace.toggleSplit() }
            ))
            .keyboardShortcut("\\", modifiers: .command)
            Toggle("Minimap", isOn: Binding(
                get: { AppSettings.shared.showMinimap },
                set: { AppSettings.shared.showMinimap = $0 }
            ))
            Toggle("File Path", isOn: Binding(
                get: { AppSettings.shared.showBreadcrumbs },
                set: { AppSettings.shared.showBreadcrumbs = $0 }
            ))
            Divider()
            Button("Next Tab") { workspace.selectAdjacentTab(1) }
                .keyboardShortcut(.tab, modifiers: .control)
            Button("Previous Tab") { workspace.selectAdjacentTab(-1) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
            Divider()
            Button("Refresh File Tree") { workspace.refreshTree() }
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

/// Envía acciones de la barra de búsqueda nativa al NSTextView activo.
@MainActor
enum TextFinderAction {
    static func send(_ action: NSTextFinder.Action) {
        let sender = NSMenuItem()
        sender.tag = action.rawValue
        NSApp.sendAction(#selector(NSResponder.performTextFinderAction(_:)), to: nil, from: sender)
    }
}
