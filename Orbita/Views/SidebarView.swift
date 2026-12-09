import SwiftUI
import AppKit

struct SidebarView: View {
    @Bindable var workspace: Workspace

    var body: some View {
        VStack(spacing: 0) {
            if workspace.rootNode != nil {
                Picker("Sidebar Content", selection: $workspace.sidebarMode) {
                    Image(systemName: "folder")
                        .help("Files")
                        .tag(Workspace.SidebarMode.files)
                    Image(systemName: "magnifyingglass")
                        .help("Search in Project (⇧⌘F)")
                        .tag(Workspace.SidebarMode.search)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }

            switch workspace.sidebarMode {
            case .files:
                FileTreeView(workspace: workspace)
            case .search:
                ProjectSearchView(workspace: workspace, search: workspace.search)
            }
        }
    }
}

struct FileTreeView: View {
    @Bindable var workspace: Workspace
    /// Proyectos plegados en la barra lateral (solo se despliega el activo).
    @State private var collapsed: Set<String> = []

    var body: some View {
        if let root = workspace.rootNode {
            // En Free solo se ve el proyecto activo (varios proyectos es Pro).
            let projects = workspace.openProjects.isEmpty || !OrbitaLicense.shared.unlocked
                ? [root.url] : workspace.openProjects
            let activeKey = Workspace.projectKey(root.url)
            List(selection: $workspace.sidebarSelection) {
                ForEach(projects, id: \.self) { url in
                    let key = Workspace.projectKey(url)
                    let isActive = key == activeKey
                    let expanded = isActive && !collapsed.contains(key)
                    Section {
                        if expanded {
                            OutlineGroup(root.children ?? [], children: \.children) { node in
                                FileRowView(node: node, workspace: workspace)
                            }
                        }
                    } header: {
                        ProjectHeader(workspace: workspace, url: url, root: isActive ? root : nil,
                                      expanded: expanded) {
                            if isActive {
                                if collapsed.contains(key) { collapsed.remove(key) } else { collapsed.insert(key) }
                            } else {
                                collapsed.remove(key)
                                workspace.openFolder(url)
                            }
                        }
                    }
                }
                Button {
                    if workspace.requirePro() { workspace.openFolderPanel() }
                } label: {
                    HStack(spacing: 6) {
                        Label("Add Project…", systemImage: "plus")
                            .foregroundStyle(.secondary)
                        if !OrbitaLicense.shared.unlocked { ProBadge() }
                    }
                }
                .buttonStyle(.borderless)
                .selectionDisabled()
            }
            .listStyle(.sidebar)
            .onChange(of: workspace.sidebarSelection) { _, url in
                if let url { workspace.openFile(url) }
            }
        } else {
            VStack(spacing: 12) {
                Image(systemName: "folder")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.tertiary)
                Text("No Folder Open")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Button("Open Folder…") {
                    workspace.openFolderPanel()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Cabecera de un proyecto en la barra lateral: flecha para plegarlo, nombre y acciones.
struct ProjectHeader: View {
    let workspace: Workspace
    let url: URL
    /// Nodo raíz si es el proyecto activo; nil si está en segundo plano.
    let root: FileNode?
    let expanded: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 10)
                Text(verbatim: url.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(root == nil ? .secondary : .primary)
                if workspace.projectHasUnsavedChanges(url) {
                    Image(systemName: "circle.fill")
                        .font(.system(size: 5))
                        .foregroundStyle(.secondary)
                        .help("Unsaved changes")
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: toggle)
            .help(root == nil ? Text("Switch to This Project") : Text(verbatim: url.path(percentEncoded: false)))
            Spacer()
            if let root, expanded {
                Button {
                    workspace.createFile(in: root.url)
                } label: {
                    Image(systemName: "doc.badge.plus")
                }
                .help("New File at Root")
                Button {
                    workspace.createFolder(in: root.url)
                } label: {
                    Image(systemName: "folder.badge.plus")
                }
                .help("New Folder at Root")
                Button {
                    workspace.refreshTree()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh (⇧⌘R)")
            }
            Button {
                workspace.closeProject(url)
            } label: {
                Image(systemName: "xmark")
            }
            .help("Close Project")
        }
        .buttonStyle(.borderless)
    }
}

struct FileRowView: View {
    let node: FileNode
    let workspace: Workspace

    var body: some View {
        let git = GitState.shared
        let status = node.isDirectory ? nil : git.status(for: node.url)
        let folderChanged = node.isDirectory && git.folderHasChanges(node.url)

        Label {
            HStack(spacing: 4) {
                Text(node.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(status?.color ?? Color.primary)
                Spacer(minLength: 2)
                if let status {
                    Text(status.letter)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(status.color)
                        .help(status.title)
                } else if folderChanged {
                    Circle()
                        .fill(Color.orange.opacity(0.8))
                        .frame(width: 5, height: 5)
                        .help("Contains changes")
                }
            }
        } icon: {
            Image(systemName: FileIcon.symbol(for: node.url, isDirectory: node.isDirectory))
                .foregroundStyle(node.isDirectory ? Color.accentColor : Color.secondary)
        }
        .contextMenu {
            Button {
                workspace.createFile(in: workspace.directoryForNewItem(near: node))
            } label: {
                Label("New File…", systemImage: "doc.badge.plus")
            }
            Button {
                workspace.createFolder(in: workspace.directoryForNewItem(near: node))
            } label: {
                Label("New Folder…", systemImage: "folder.badge.plus")
            }

            Divider()

            Button {
                workspace.rename(node.url)
            } label: {
                Label("Rename…", systemImage: "pencil")
            }
            Button(role: .destructive) {
                workspace.moveToTrash(node.url)
            } label: {
                Label("Move to Trash", systemImage: "trash")
            }

            Divider()

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([node.url])
            } label: {
                Label("Show in Finder", systemImage: "folder")
            }
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(node.url.path(percentEncoded: false), forType: .string)
            } label: {
                Label("Copy Path", systemImage: "doc.on.doc")
            }
            if !node.isDirectory {
                Button {
                    NSWorkspace.shared.open(node.url)
                } label: {
                    Label("Open with Default App", systemImage: "arrow.up.forward.app")
                }
                Divider()
                if let current = workspace.selectedDocument?.url, current != node.url {
                    Button {
                        workspace.compare(current, with: node.url)
                    } label: {
                        Label("Compare with “\(current.lastPathComponent)”", systemImage: "arrow.left.arrow.right")
                    }
                }
                if let mark = workspace.compareMark, mark != node.url {
                    Button {
                        workspace.markOrCompare(node.url)
                    } label: {
                        Label("Compare with Marked “\(mark.lastPathComponent)”", systemImage: "arrow.left.arrow.right.square")
                    }
                } else {
                    Button {
                        workspace.markOrCompare(node.url)
                    } label: {
                        Label("Mark for Comparison", systemImage: "bookmark")
                    }
                }
                Divider()
                Button {
                    workspace.deploy(node.url)
                } label: {
                    Label("Upload to Server", systemImage: "icloud.and.arrow.up")
                }
            }
        }
    }
}
