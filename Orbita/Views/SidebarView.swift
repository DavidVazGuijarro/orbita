import SwiftUI
import AppKit

struct SidebarView: View {
    @Bindable var workspace: Workspace

    var body: some View {
        VStack(spacing: 0) {
            if workspace.rootNode != nil {
                Picker("Vista", selection: $workspace.sidebarMode) {
                    Image(systemName: "folder")
                        .help("Archivos")
                        .tag(Workspace.SidebarMode.files)
                    Image(systemName: "magnifyingglass")
                        .help("Buscar en el proyecto (⇧⌘F)")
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
                        Text(root.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button {
                            workspace.createFile(in: root.url)
                        } label: {
                            Image(systemName: "doc.badge.plus")
                        }
                        .help("Nuevo archivo en la raíz")
                        Button {
                            workspace.createFolder(in: root.url)
                        } label: {
                            Image(systemName: "folder.badge.plus")
                        }
                        .help("Nueva carpeta en la raíz")
                        Button {
                            workspace.refreshTree()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .help("Actualizar (⇧⌘R)")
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
                Text("Ninguna carpeta abierta")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Button("Abrir carpeta…") {
                    workspace.openFolderPanel()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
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
                        .help("Contiene cambios")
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
                Label("Nuevo archivo…", systemImage: "doc.badge.plus")
            }
            Button {
                workspace.createFolder(in: workspace.directoryForNewItem(near: node))
            } label: {
                Label("Nueva carpeta…", systemImage: "folder.badge.plus")
            }

            Divider()

            Button {
                workspace.rename(node.url)
            } label: {
                Label("Renombrar…", systemImage: "pencil")
            }
            Button(role: .destructive) {
                workspace.moveToTrash(node.url)
            } label: {
                Label("Mover a la papelera", systemImage: "trash")
            }

            Divider()

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([node.url])
            } label: {
                Label("Mostrar en Finder", systemImage: "folder")
            }
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(node.url.path(percentEncoded: false), forType: .string)
            } label: {
                Label("Copiar ruta", systemImage: "doc.on.doc")
            }
            if !node.isDirectory {
                Button {
                    NSWorkspace.shared.open(node.url)
                } label: {
                    Label("Abrir con la app predeterminada", systemImage: "arrow.up.forward.app")
                }
                Divider()
                if let current = workspace.selectedDocument?.url, current != node.url {
                    Button {
                        workspace.compare(current, with: node.url)
                    } label: {
                        Label("Comparar con «\(current.lastPathComponent)»", systemImage: "arrow.left.arrow.right")
                    }
                }
                if let mark = workspace.compareMark, mark != node.url {
                    Button {
                        workspace.markOrCompare(node.url)
                    } label: {
                        Label("Comparar con el marcado «\(mark.lastPathComponent)»", systemImage: "arrow.left.arrow.right.square")
                    }
                } else {
                    Button {
                        workspace.markOrCompare(node.url)
                    } label: {
                        Label("Marcar para comparar", systemImage: "bookmark")
                    }
                }
                Divider()
                Button {
                    workspace.deploy(node.url)
                } label: {
                    Label("Subir al servidor", systemImage: "icloud.and.arrow.up")
                }
            }
        }
    }
}
