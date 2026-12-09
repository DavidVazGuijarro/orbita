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

    var body: some View {
        if let root = workspace.rootNode {
            List(selection: $workspace.sidebarSelection) {
                Section {
                    OutlineGroup(root.children ?? [], children: \.children) { node in
                        FileRowView(node: node, workspace: workspace)
                    }
                } header: {
                    HStack(spacing: 8) {
                        ProjectSwitcher(workspace: workspace, current: root)
                        Spacer()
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
                        Button {
                            workspace.closeProject(root.url)
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .help("Close Project")
                    }
                    .buttonStyle(.borderless)
                }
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

/// Nombre del proyecto activo con un menú para cambiar a otro, añadir uno o cerrarlo.
struct ProjectSwitcher: View {
    let workspace: Workspace
    let current: FileNode

    var body: some View {
        Menu {
            ForEach(workspace.openProjects, id: \.self) { url in
                let isCurrent = Workspace.projectKey(url) == Workspace.projectKey(current.url)
                let unsaved = workspace.projectHasUnsavedChanges(url)
                Button {
                    workspace.openFolder(url)
                } label: {
                    if isCurrent {
                        Label(url.lastPathComponent, systemImage: "checkmark")
                    } else if unsaved {
                        Label(url.lastPathComponent, systemImage: "circle.fill")
                    } else {
                        Text(verbatim: url.lastPathComponent)
                    }
                }
                .help(url.path(percentEncoded: false))
            }
            Divider()
            Button("Add Project…") { workspace.openFolderPanel() }
            Button("Close “\(current.name)”") { workspace.closeProject(current.url) }
        } label: {
            Text(verbatim: current.name)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .fixedSize()
        .help("Switch Project")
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
