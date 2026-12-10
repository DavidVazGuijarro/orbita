import SwiftUI

struct ContentView: View {
    @Bindable var workspace: Workspace
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        NavigationSplitView {
            SidebarView(workspace: workspace)
                .navigationSplitViewColumnWidth(min: 180, ideal: 240, max: 420)
        } detail: {
            EditorAreaView(workspace: workspace)
                .sheet(isPresented: Binding(
                    get: { AppSettings.shared.showOnboarding },
                    set: { AppSettings.shared.showOnboarding = $0 }
                )) {
                    OnboardingView(workspace: workspace, settings: AppSettings.shared)
                }
        }
        .onChange(of: Changelog.shared.autoShowRequest) { _, _ in openWindow(id: "whatsnew") }
        .navigationTitle(workspace.windowTitle)
        .navigationSubtitle(workspace.windowSubtitle)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    workspace.togglePreview()
                } label: {
                    Label("Preview", systemImage: workspace.showPreview ? "eye.fill" : "eye")
                }
                .help("Preview (⇧⌘V)")

                Button {
                    workspace.toggleSplit()
                } label: {
                    Label("Split Editor", systemImage: workspace.splitDocumentID != nil ? "rectangle.split.2x1.fill" : "rectangle.split.2x1")
                }
                .help("Split Editor (⌘\\)")
                .disabled(workspace.splitDocumentID == nil && (workspace.selectedDocument == nil || workspace.selectedDocument?.unsupportedReason != nil))

                Button {
                    workspace.toggleTerminal()
                } label: {
                    Label("Terminal", systemImage: "terminal")
                }
                .help("Terminal (⌃`)")

                Button {
                    workspace.showQuickOpen = true
                } label: {
                    Label("Quick Open", systemImage: "magnifyingglass")
                }
                .help("Quick Open (⌘P)")
                .disabled(workspace.rootURL == nil)

                Button {
                    workspace.newUntitled()
                } label: {
                    Label("New File", systemImage: "doc.badge.plus")
                }
                .help("New File (⌘N)")

                Button {
                    workspace.openFolderPanel()
                } label: {
                    Label("Open Folder", systemImage: "folder.badge.plus")
                }
                .help("Open Folder (⌘O)")
            }
        }
        .sheet(isPresented: $workspace.showQuickOpen) {
            QuickOpenView(workspace: workspace)
        }
        .sheet(isPresented: $workspace.showCommandPalette) {
            CommandPaletteView(workspace: workspace)
        }
        .sheet(isPresented: $workspace.showDeploySettings) {
            DeploySettingsView(workspace: workspace)
        }
        .sheet(isPresented: $workspace.showDeployChanges) {
            DeployChangesView(workspace: workspace)
        }
        .sheet(isPresented: $workspace.showSymbolSearch) {
            SymbolSearchView(workspace: workspace)
        }
        .sheet(isPresented: $workspace.showHTTPResponse) {
            if let response = workspace.httpResponse { HTTPResponseView(response: response) }
        }
        .sheet(isPresented: $workspace.showCommit) {
            GitCommitView(workspace: workspace)
        }
        .sheet(isPresented: $workspace.showRemoteFiles) {
            RemoteFilesView(workspace: workspace)
        }
        .onChange(of: workspace.compareRequest) { _, _ in
            openWindow(id: "compare")
        }
        .onChange(of: workspace.licenseRequest) { _, _ in
            openWindow(id: "license")
        }
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            workspace.handleOpen(files)
            return true
        }
    }
}

struct EditorAreaView: View {
    let workspace: Workspace

    var body: some View {
        VStack(spacing: 0) {
            VSplitView {
                HSplitView {
                    mainArea
                        .frame(minWidth: 320)
                    if let split = workspace.splitDocument, !workspace.documents.isEmpty {
                        SplitPane(workspace: workspace, document: split)
                            .frame(minWidth: 260)
                    }
                    if workspace.showPreview {
                        PreviewPanel(workspace: workspace)
                            .frame(minWidth: 260, idealWidth: 420)
                    }
                }
                .frame(minHeight: 200)
                if workspace.showTerminal {
                    TerminalPanel(workspace: workspace)
                        .frame(minHeight: 90, idealHeight: 220)
                }
            }
            if !workspace.documents.isEmpty || workspace.showTerminal {
                Divider()
                StatusBarView(workspace: workspace, document: workspace.selectedDocument)
            }
        }
    }

    @ViewBuilder
    private var mainArea: some View {
        if workspace.documents.isEmpty {
            WelcomeView(workspace: workspace)
        } else {
            VStack(spacing: 0) {
                TabBarView(workspace: workspace)
                Divider()
                if let document = workspace.selectedDocument {
                    if AppSettings.shared.showBreadcrumbs, let url = document.url {
                        BreadcrumbBar(workspace: workspace, url: url)
                        Divider()
                    }
                    documentContent(document)
                } else {
                    Color(nsColor: .textBackgroundColor)
                }
            }
        }
    }

    @ViewBuilder
    private func documentContent(_ document: EditorDocument) -> some View {
        if let url = document.url, SQLiteDatabase.isDatabase(url) {
            SQLiteBrowserView(url: url)
        } else if let url = document.url, ImageFileView.isImage(url) {
            ImageFileView(url: url)
        } else if let reason = document.unsupportedReason {
            UnsupportedFileView(document: document, reason: reason)
        } else {
            let options = AppSettings.shared.editorOptions
            HStack(spacing: 0) {
                CodeEditorView(document: document, options: options)
                if AppSettings.shared.showMinimap {
                    MinimapView(controller: document.editorController(options: options))
                        .frame(width: 96)
                }
            }
        }
    }
}

/// Panel derecho del editor dividido: cabecera para elegir el documento y el editor.
struct SplitPane: View {
    let workspace: Workspace
    let document: EditorDocument

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Menu {
                    ForEach(workspace.documents.filter { $0.unsupportedReason == nil }) { candidate in
                        Button {
                            workspace.splitDocumentID = candidate.id
                        } label: {
                            if candidate.id == document.id {
                                Label(candidate.displayName, systemImage: "checkmark")
                            } else {
                                Text(candidate.displayName)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: FileIcon.symbol(for: document.url))
                        Text(document.displayName)
                            .lineLimit(1)
                        if document.isDirty {
                            Circle()
                                .fill(Color.secondary)
                                .frame(width: 6, height: 6)
                        }
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Choose the file for the right pane")
                Spacer()
                Button {
                    workspace.splitDocumentID = nil
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .help("Close the split pane (⌘\\)")
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(.bar)
            Divider()
            SplitEditorView(document: document, options: AppSettings.shared.editorOptions)
        }
    }
}
