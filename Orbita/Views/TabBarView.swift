import SwiftUI
import AppKit

struct TabBarView: View {
    let workspace: Workspace

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(workspace.tabs) { document in
                        TabItemView(
                            document: document,
                            isSelected: document.id == workspace.selectedDocumentID,
                            workspace: workspace
                        )
                        .id(document.id)
                        Divider()
                    }
                }
            }
            .onChange(of: workspace.selectedDocumentID) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
            }
        }
        .frame(height: 32)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct TabItemView: View {
    let document: EditorDocument
    let isSelected: Bool
    let workspace: Workspace
    @State private var isHovering = false

    private var pinned: Bool { workspace.isPinned(document) }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: workspace.isRemote(document) ? "server.rack" : FileIcon.symbol(for: document.url))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            if !pinned {
                Text(document.displayName)
                    .lineLimit(1)
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            }

            if pinned {
                Image(systemName: document.isDirty ? "circle.fill" : "pin.fill")
                    .font(.system(size: document.isDirty ? 7 : 9))
                    .foregroundStyle(.secondary)
                    .frame(width: 12, height: 16)
            } else {
            ZStack {
                if document.isDirty && !isHovering {
                    Image(systemName: "circle.fill")
                        .font(.system(size: 7))
                        .foregroundStyle(.secondary)
                } else {
                    Button {
                        workspace.close(document)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .semibold))
                            .frame(width: 16, height: 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .opacity(isHovering || isSelected ? 1 : 0)
                    .help("Close (⌘W)")
                }
            }
            .frame(width: 16, height: 16)
            }
        }
        .font(.system(size: 12))
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(height: 32)
        .background(isSelected ? Color(nsColor: .textBackgroundColor) : Color.clear)
        .overlay(alignment: .top) {
            if isSelected {
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(height: 2)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { workspace.select(document) }
        .draggable(document.id.uuidString)
        .dropDestination(for: String.self) { items, _ in
            guard let dragged = items.first else { return false }
            workspace.moveTab(dragged, onto: document)
            return true
        }
        .onHover { isHovering = $0 }
        .help(document.url?.path(percentEncoded: false) ?? document.displayName)
        .contextMenu {
            if document.url != nil {
                Button {
                    workspace.togglePin(document)
                } label: {
                    Label(pinned ? String(localized: "Unpin Tab") : String(localized: "Pin Tab"), systemImage: pinned ? "pin.slash" : "pin")
                }
                Divider()
            }
            Button {
                workspace.close(document)
            } label: {
                Label("Close", systemImage: "xmark")
            }
            Button {
                workspace.closeOthers(than: document)
            } label: {
                Label("Close Others", systemImage: "xmark.square")
            }
            if let url = document.url {
                Divider()
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } label: {
                    Label("Show in Finder", systemImage: "folder")
                }
            }
        }
    }
}
