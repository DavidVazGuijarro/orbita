import SwiftUI

/// Ir a una función, clase, constante o tabla de cualquier archivo del proyecto.
struct SymbolSearchView: View {
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    private let index = ProjectIndex.shared
    @State private var query = ""
    @State private var selectedIndex = 0
    @FocusState private var isSearchFocused: Bool

    private var results: [ProjectSymbol] {
        let normalized = query.trimmingCharacters(in: .whitespaces).lowercased()
        let all = index.symbols
        if normalized.isEmpty { return Array(all.prefix(80)) }
        return all
            .filter { $0.name.lowercased().contains(normalized) }
            .sorted { lhs, rhs in
                let l = lhs.name.lowercased().hasPrefix(normalized)
                let r = rhs.name.lowercased().hasPrefix(normalized)
                if l != r { return l }
                if lhs.name.count != rhs.name.count { return lhs.name.count < rhs.name.count }
                return lhs.name < rhs.name
            }
            .prefix(80)
            .map { $0 }
    }

    private func symbol(for kind: String) -> String {
        switch kind {
        case "function": return "function"
        case "class": return "cube"
        case "const": return "number"
        case "table": return "tablecells"
        case "variable": return "paintpalette"
        default: return "number.square"
        }
    }

    var body: some View {
        let current = results
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "function")
                    .foregroundStyle(.secondary)
                TextField("Go to function, class or table…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($isSearchFocused)
                    .onSubmit { open(current) }
                    .onKeyPress(.downArrow) { move(1, count: current.count); return .handled }
                    .onKeyPress(.upArrow) { move(-1, count: current.count); return .handled }
                if index.isBuilding { ProgressView().controlSize(.small) }
            }
            .padding(12)

            Divider()

            if current.isEmpty {
                Text(index.isBuilding ? String(localized: "Searching…") : (query.isEmpty ? String(localized: "No symbols found in this project") : String(localized: "No Results")))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    List {
                        ForEach(Array(current.enumerated()), id: \.element.id) { position, item in
                            row(item, selected: position == selectedIndex)
                                .id(position)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectedIndex = position
                                    open(current)
                                }
                        }
                    }
                    .listStyle(.plain)
                    .onChange(of: selectedIndex) { _, value in proxy.scrollTo(value) }
                }
            }

            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
        }
        .onExitCommand { dismiss() }
        .frame(width: 620, height: 420)
        .onAppear {
            index.ensureFresh(root: workspace.rootURL)
            isSearchFocused = true
        }
        .onChange(of: query) { selectedIndex = 0 }
    }

    private func row(_ item: ProjectSymbol, selected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol(for: item.kind))
                .foregroundStyle(selected ? Color.white : Color.secondary)
                .frame(width: 18)
            Text(item.name)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(selected ? Color.white : Color.primary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(verbatim: "\(item.relativePath):\(item.line)")
                .font(.caption)
                .foregroundStyle(selected ? Color.white.opacity(0.8) : Color.secondary)
                .lineLimit(1)
                .truncationMode(.head)
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.accentColor : Color.clear))
        .listRowSeparator(.hidden)
    }

    private func move(_ delta: Int, count: Int) {
        guard count > 0 else { return }
        selectedIndex = min(max(selectedIndex + delta, 0), count - 1)
    }

    private func open(_ current: [ProjectSymbol]) {
        guard current.indices.contains(selectedIndex) else { return }
        let item = current[selectedIndex]
        dismiss()
        workspace.openFile(item.url, reveal: item.range)
    }
}
