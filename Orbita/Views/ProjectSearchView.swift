import SwiftUI

struct ProjectSearchView: View {
    let workspace: Workspace
    @Bindable var search: ProjectSearch
    @FocusState private var isFieldFocused: Bool
    @State private var showReplace = false
    @State private var showFilters = false

    /// Clave que cambia con cualquier parámetro de búsqueda (para relanzarla con retardo).
    private var searchKey: String {
        "\(search.query)|\(search.caseSensitive)|\(search.useRegex)|\(search.include)|\(search.exclude)"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button {
                    showReplace.toggle()
                } label: {
                    Image(systemName: showReplace ? "chevron.down" : "chevron.right")
                        .frame(width: 10)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help(showReplace ? String(localized: "Hide Replace") : String(localized: "Show Replace"))
                TextField("Search in Project", text: $search.query)
                    .textFieldStyle(.plain)
                    .focused($isFieldFocused)
                    .onSubmit { workspace.runProjectSearch() }
                if !search.query.isEmpty {
                    Button {
                        search.query = ""
                        search.clear()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.tertiary)
                    .help("Clear")
                }
                Toggle(isOn: $search.caseSensitive) {
                    Image(systemName: "textformat")
                }
                .toggleStyle(.button)
                .help("Match case")
                Toggle(isOn: $search.useRegex) {
                    Image(systemName: "asterisk")
                }
                .toggleStyle(.button)
                .help("Regular expression")
                Toggle(isOn: $showFilters) {
                    Image(systemName: "line.3.horizontal.decrease")
                }
                .toggleStyle(.button)
                .help("File filters")
            }
            .controlSize(.small)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
            .padding(.horizontal, 10)
            .padding(.bottom, 6)

            if showFilters {
                VStack(spacing: 4) {
                    TextField("Files to include (*.php, src/)", text: $search.include)
                        .textFieldStyle(.roundedBorder)
                    TextField("Files to exclude (vendor/, *.min.js)", text: $search.exclude)
                        .textFieldStyle(.roundedBorder)
                }
                .controlSize(.small)
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
            }

            if showReplace {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.left.arrow.right")
                        .foregroundStyle(.secondary)
                    TextField(search.useRegex ? String(localized: "Replace with ($1, $2…)") : String(localized: "Replace with"), text: $search.replacement)
                        .textFieldStyle(.plain)
                    Button("Replace All") {
                        workspace.replaceInProject()
                    }
                    .disabled(search.includedResults.isEmpty || search.isSearching)
                    .help("Replace in all files found")
                    if workspace.lastProjectReplace != nil {
                        Button("Undo Replace") {
                            workspace.undoProjectReplace()
                        }
                        .help("Undo the last Replace All in every file it changed")
                    }
                }
                .controlSize(.small)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
            }

            statusLine
                .padding(.horizontal, 12)
                .padding(.bottom, 4)

            Divider()

            List {
                ForEach(search.results) { file in
                    Section {
                        ForEach(file.matches) { match in
                            SearchMatchRow(match: match, preview: showReplace && !search.excluded.contains(file.url) ? search.replacementPreview(for: match) : nil)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    workspace.openFile(file.url, reveal: match.range)
                                }
                        }
                    } header: {
                        HStack(spacing: 5) {
                            if showReplace {
                                Toggle("", isOn: Binding(
                                    get: { !search.excluded.contains(file.url) },
                                    set: { _ in search.toggle(file.url) }
                                ))
                                .toggleStyle(.checkbox)
                                .labelsHidden()
                                .controlSize(.small)
                                .help("Include this file in the replacement")
                            }
                            Image(systemName: FileIcon.symbol(for: file.url))
                            Text(file.name)
                                .fontWeight(.semibold)
                            Text(file.relativePath)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .truncationMode(.head)
                            Spacer(minLength: 4)
                            Text("\(file.matches.count)")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .font(.system(size: 11))
                        .help(file.relativePath)
                    }
                }
            }
            .listStyle(.sidebar)
        }
        .onAppear { isFieldFocused = true }
        .onChange(of: workspace.searchFocusRequest) {
            isFieldFocused = true
        }
        .task(id: searchKey) {
            // Búsqueda automática mientras se escribe (a partir de 2 caracteres).
            guard search.query.count >= 2 else {
                if search.query.isEmpty { search.clear() }
                return
            }
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            workspace.runProjectSearch()
        }
    }

    private var resultSummary: String {
        let total = search.totalMatches
        guard total > 0 else { return String(localized: "No Results") }
        let files = search.results.count
        var summary = total == 1 ? String(localized: "1 result") : String(localized: "\(total) results")
        summary += files == 1 ? String(localized: " in 1 file") : String(localized: " in \(files) files")
        if search.isTruncated { summary += String(localized: " (limited)") }
        return summary
    }

    @ViewBuilder
    private var statusLine: some View {
        HStack(spacing: 6) {
            if search.isSearching {
                ProgressView()
                    .controlSize(.mini)
                Text("Searching…")
            } else if let error = search.errorMessage {
                Image(systemName: "exclamationmark.triangle")
                Text(error)
            } else if search.hasSearched {
                Text(resultSummary)
            } else {
                Text("Type to search all files")
            }
            Spacer()
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .frame(height: 16)
    }
}

struct SearchMatchRow: View {
    let match: SearchMatch
    /// Con el reemplazo abierto: cómo quedaría la línea (lo que se quita tachado en rojo, lo nuevo en verde).
    var preview: (before: String, old: String, new: String, after: String)?

    private var highlighted: AttributedString {
        if let preview {
            var before = AttributedString(preview.before)
            var old = AttributedString(preview.old)
            old.strikethroughStyle = .single
            old.foregroundColor = .red
            old.backgroundColor = Color.red.opacity(0.12)
            var new = AttributedString(preview.new)
            new.foregroundColor = Color(nsColor: .systemGreen)
            new.backgroundColor = Color.green.opacity(0.14)
            new.font = .system(size: 12, design: .monospaced).weight(.bold)
            before.append(old)
            before.append(new)
            before.append(AttributedString(preview.after))
            return before
        }
        var attributed = AttributedString(match.preview)
        if let stringRange = Range(match.previewMatch, in: match.preview),
           let attributedRange = Range(stringRange, in: attributed) {
            attributed[attributedRange].font = .system(size: 12, design: .monospaced).weight(.bold)
            attributed[attributedRange].backgroundColor = Color.accentColor.opacity(0.25)
        }
        return attributed
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(match.line)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(minWidth: 26, alignment: .trailing)
            Text(highlighted)
                .font(.system(size: 12, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.vertical, 1)
    }
}
