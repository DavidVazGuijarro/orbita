import SwiftUI
import AppKit

/// Pantalla de inicio cuando no hay pestañas abiertas.
struct WelcomeView: View {
    let workspace: Workspace
    @Environment(\.openWindow) private var openWindow

    private var recents: [URL] {
        AppSettings.shared.existingRecentFolders
            .filter { $0.standardizedFileURL != workspace.rootURL?.standardizedFileURL }
            .prefix(5)
            .map { $0 }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 30) {
                VStack(spacing: 10) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 84, height: 84)
                    Text(verbatim: OrbitaLicense.appName)
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                    Text(workspace.rootURL == nil
                         ? String(localized: "Open a folder to get started")
                         : String(localized: "Choose a file in the sidebar or find it with ⌘P"))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    Button {
                        workspace.openFolderPanel()
                    } label: {
                        Label("Open Folder", systemImage: "folder")
                            .frame(minWidth: 120)
                    }
                    Button {
                        workspace.newUntitled()
                    } label: {
                        Label("New File", systemImage: "doc.badge.plus")
                            .frame(minWidth: 120)
                    }
                    Button {
                        HelpCenter.shared.selectedTopic = .gettingStarted
                        openWindow(id: "help")
                    } label: {
                        Label("Help", systemImage: "questionmark.circle")
                            .frame(minWidth: 90)
                    }
                }
                .controlSize(.large)

                HStack(alignment: .top, spacing: 36) {
                    if !recents.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Recent")
                                .font(.headline)
                            ForEach(recents, id: \.self) { url in
                                RecentFolderRow(url: url) {
                                    workspace.openFolder(url)
                                }
                            }
                        }
                        .frame(width: 260, alignment: .leading)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Handy Shortcuts")
                            .font(.headline)
                        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                            ForEach(ShortcutCatalog.essentials) { item in
                                GridRow {
                                    Image(systemName: item.icon)
                                        .foregroundStyle(.secondary)
                                        .frame(width: 18)
                                    Text(item.title)
                                    KeyCapView(keys: item.keys)
                                        .gridColumnAlignment(.trailing)
                                }
                            }
                        }
                        .font(.callout)
                    }
                }
            }
            .padding(40)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }
}

private struct RecentFolderRow: View {
    let url: URL
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "folder.fill")
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(url.lastPathComponent)
                        .foregroundStyle(.primary)
                    Text(url.deletingLastPathComponent().path(percentEncoded: false).replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(isHovering ? Color.primary.opacity(0.06) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(url.path(percentEncoded: false))
    }
}
