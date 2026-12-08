import SwiftUI

struct QuickOpenView: View {
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var items: [QuickOpenItem] = []
    @State private var selectedIndex = 0
    @FocusState private var isSearchFocused: Bool

    private var results: [QuickOpenItem] {
        let normalized = query.trimmingCharacters(in: .whitespaces).lowercased()
        if normalized.isEmpty { return Array(items.prefix(60)) }
        return items
            .compactMap { item in item.score(for: normalized).map { (item, $0) } }
            .sorted { $0.1 > $1.1 }
            .prefix(60)
            .map { $0.0 }
    }

    var body: some View {
        let currentResults = results

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Buscar archivo por nombre…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($isSearchFocused)
                    .onSubmit { openSelected(currentResults) }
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
                Text(query.isEmpty ? String(localized: "No hay archivos en la carpeta") : String(localized: "Sin resultados"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    List {
                        ForEach(Array(currentResults.enumerated()), id: \.element.id) { index, item in
                            row(for: item, selected: index == selectedIndex)
                                .id(index)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectedIndex = index
                                    openSelected(currentResults)
                                }
                        }
                    }
                    .listStyle(.plain)
                    .onChange(of: selectedIndex) { _, newValue in
                        proxy.scrollTo(newValue)
                    }
                }
            }

            Button("Cancelar") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
        }
        .onExitCommand { dismiss() }
        .frame(width: 580, height: 400)
        .onAppear {
            items = workspace.quickOpenItems()
            isSearchFocused = true
        }
        .onChange(of: query) {
            selectedIndex = 0
        }
    }

    private func row(for item: QuickOpenItem, selected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: FileIcon.symbol(for: item.url))
                .foregroundStyle(selected ? Color.white : Color.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .foregroundStyle(selected ? Color.white : Color.primary)
                Text(item.relativePath)
                    .font(.caption)
                    .foregroundStyle(selected ? Color.white.opacity(0.8) : Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            Spacer()
        }
        .padding(.vertical, 3)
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

    private func openSelected(_ currentResults: [QuickOpenItem]) {
        guard currentResults.indices.contains(selectedIndex) else { return }
        let url = currentResults[selectedIndex].url
        dismiss()
        workspace.openFile(url)
    }
}
