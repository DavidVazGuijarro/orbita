import SwiftUI

/// Ruta del archivo actual; cada carpeta es un menú con su contenido.
struct BreadcrumbBar: View {
    let workspace: Workspace
    let url: URL

    private var components: [URL] {
        var result: [URL] = []
        let rootPath = workspace.rootURL?.standardizedFileURL.path(percentEncoded: false)
        var current = url.standardizedFileURL
        while true {
            result.insert(current, at: 0)
            let path = current.path(percentEncoded: false)
            if let rootPath, path == rootPath { break }
            let parent = current.deletingLastPathComponent()
            if parent.path(percentEncoded: false) == path || result.count > 12 { break }
            if rootPath == nil, result.count >= 3 { break }
            current = parent
        }
        return result
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                let items = components
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    if index > 0 {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    if index == items.count - 1 {
                        Label(item.lastPathComponent, systemImage: FileIcon.symbol(for: item))
                            .foregroundStyle(.primary)
                    } else {
                        Menu {
                            BreadcrumbMenu(workspace: workspace, directory: item)
                        } label: {
                            Label(item.lastPathComponent, systemImage: "folder")
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                    }
                }
            }
            .labelStyle(.titleAndIcon)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
        }
        .frame(height: 22)
        .background(Color(nsColor: .textBackgroundColor))
    }
}

private struct BreadcrumbMenu: View {
    let workspace: Workspace
    let directory: URL
    var depth = 0

    private struct Entry: Hashable {
        let url: URL
        let isDirectory: Bool
    }

    private var entries: [Entry] {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        )) ?? []
        return contents
            .filter { !FileNode.isHiddenFromTree($0.lastPathComponent) }
            .map { url in
                Entry(url: url, isDirectory: (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false)
            }
            .sorted { lhs, rhs in
                if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
                return lhs.url.lastPathComponent.localizedStandardCompare(rhs.url.lastPathComponent) == .orderedAscending
            }
            .prefix(200)
            .map { $0 }
    }

    var body: some View {
        ForEach(entries, id: \.url) { entry in
            if entry.isDirectory {
                if depth < 1 {
                    Menu {
                        BreadcrumbMenu(workspace: workspace, directory: entry.url, depth: depth + 1)
                    } label: {
                        Label(entry.url.lastPathComponent, systemImage: "folder")
                    }
                } else {
                    // Más profundo no se despliega (los menús se construyen enteros): se muestra en la barra lateral.
                    Button {
                        workspace.sidebarMode = .files
                        workspace.sidebarSelection = entry.url
                    } label: {
                        Label(entry.url.lastPathComponent, systemImage: "folder")
                    }
                }
            } else {
                Button {
                    workspace.openFile(entry.url)
                } label: {
                    Label(entry.url.lastPathComponent, systemImage: FileIcon.symbol(for: entry.url))
                }
            }
        }
    }
}
