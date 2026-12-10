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
                    if AppSettings.shared.expertMode {
                        Image(systemName: "arrow.triangle.branch")
                            .help("Source Control")
                            .tag(Workspace.SidebarMode.git)
                    }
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
            case .git:
                if AppSettings.shared.expertMode { GitPanelView(workspace: workspace) } else { FileTreeView(workspace: workspace) }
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
            // Free muestra uno; Pro, todos.
            let projects = workspace.openProjects.isEmpty || OrbitaLicense.shared.projectLimit == 1
                ? [root.url] : workspace.openProjects
            let activeKey = Workspace.projectKey(root.url)
            List(selection: $workspace.sidebarSelection) {
                ForEach(projects, id: \.self) { url in
                    let key = Workspace.projectKey(url)
                    let isActive = key == activeKey
                    let expanded = isActive && !collapsed.contains(key)
                    Section {
                        if expanded {
                            ForEach(root.children ?? []) { node in
                                FileTreeRow(node: node, workspace: workspace)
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
                    if workspace.requireProjectSlot() { workspace.openFolderPanel() }
                } label: {
                    HStack(spacing: 6) {
                        Label("Add Project…", systemImage: "plus")
                            .foregroundStyle(.secondary)
                        if !OrbitaLicense.shared.canAddProject {
                            UpgradeBadge(tier: OrbitaLicense.shared.tier == .free ? .supporter : .pro)
                        }
                    }
                }
                .buttonStyle(.borderless)
                .selectionDisabled()
            }
            .listStyle(.sidebar)
            .onChange(of: workspace.sidebarSelection) { _, url in
                if let url { workspace.openFile(url) }
            }
            // Al volver a Órbita (por ejemplo, tras mover archivos en el Finder) el árbol se pone al día.
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                workspace.refreshTree()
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

/// Fila del árbol. Las carpetas guardan si están desplegadas en el Workspace, así que refrescar no las pliega,
/// y sus hijos solo se leen del disco al desplegarlas.
struct FileTreeRow: View {
    let node: FileNode
    let workspace: Workspace

    var body: some View {
        if node.isDirectory {
            let key = Workspace.projectKey(node.url)
            let isExpanded = workspace.expandedFolders.contains(key)
            DisclosureGroup(isExpanded: Binding(
                get: { isExpanded },
                set: { open in
                    if open { workspace.expandedFolders.insert(key) } else { workspace.expandedFolders.remove(key) }
                }
            )) {
                if isExpanded {
                    ForEach(node.children ?? []) { child in
                        FileTreeRow(node: child, workspace: workspace)
                    }
                }
            } label: {
                FileRowView(node: node, workspace: workspace)
            }
        } else {
            FileRowView(node: node, workspace: workspace)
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
    @State private var dropTargeted = false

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
        .background(RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(dropTargeted ? 0.22 : 0)))
        // Soltar sobre el nombre del proyecto activo lo deja en la raíz.
        .dropDestination(for: URL.self) { urls, _ in
            guard let root else { return false }
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            workspace.drop(files, into: root.url)
            return true
        } isTargeted: { dropTargeted = root != nil && $0 }
    }
}

struct FileRowView: View {
    let node: FileNode
    let workspace: Workspace
    @State private var dropTargeted = false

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
        .tag(node.url)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(dropTargeted ? 0.22 : 0)))
        // Arrastrar para mover dentro del proyecto. Soltar en una carpeta lo mete dentro; en un archivo, junto a él.
        .draggable(node.url)
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            workspace.drop(files, into: node.isDirectory ? node.url : node.url.deletingLastPathComponent())
            return true
        } isTargeted: { dropTargeted = $0 }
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
            if ZarpaFTPLink.isInstalled {
                Button {
                    ZarpaFTPLink.show(node.url)
                } label: {
                    Label("Show in ZarpaFTP", systemImage: "externaldrive.connected.to.line.below")
                }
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

/// Enlace con ZarpaFTP (mi cliente SFTP/FTP): si está instalado, abre una carpeta del proyecto en su panel local.
enum ZarpaFTPLink {
    static let bundleID = "es.davidvazguijarro.zarpaftp"

    static var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil }

    static func show(_ url: URL) {
        var components = URLComponents()
        components.scheme = "zarpaftp"
        components.host = "local"
        components.queryItems = [URLQueryItem(name: "path", value: url.path(percentEncoded: false))]
        guard let link = components.url else { return }
        NSWorkspace.shared.open(link)
    }
}
