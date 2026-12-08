import SwiftUI

struct ProjectSearchView: View {
    let workspace: Workspace
    @Bindable var search: ProjectSearch
    @FocusState private var isFieldFocused: Bool
    @State private var showReplace = false

    /// Clave que cambia con cualquier parámetro de búsqueda (para relanzarla con retardo).
    private var searchKey: String {
        "\(search.query)|\(search.caseSensitive)|\(search.useRegex)"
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
                .help(showReplace ? String(localized: "Ocultar reemplazar") : String(localized: "Mostrar reemplazar"))
                TextField("Buscar en el proyecto", text: $search.query)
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
                    .help("Borrar")
                }
                Toggle(isOn: $search.caseSensitive) {
                    Image(systemName: "textformat")
                }
                .toggleStyle(.button)
                .help("Distinguir mayúsculas y minúsculas")
                Toggle(isOn: $search.useRegex) {
                    Image(systemName: "asterisk")
                }
                .toggleStyle(.button)
                .help("Expresión regular")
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

            if showReplace {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.left.arrow.right")
                        .foregroundStyle(.secondary)
                    TextField(search.useRegex ? String(localized: "Reemplazar por ($1, $2…)") : String(localized: "Reemplazar por"), text: $search.replacement)
                        .textFieldStyle(.plain)
                    Button("Reemplazar todo") {
                        workspace.replaceInProject()
                    }
                    .disabled(search.results.isEmpty || search.isSearching)
                    .help("Reemplazar en todos los archivos encontrados")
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
                            SearchMatchRow(match: match)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    workspace.openFile(file.url, reveal: match.range)
                                }
                        }
                    } header: {
                        HStack(spacing: 5) {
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
        guard total > 0 else { return String(localized: "Sin resultados") }
        let files = search.results.count
        var summary = total == 1 ? String(localized: "1 resultado") : String(localized: "\(total) resultados")
        summary += files == 1 ? String(localized: " en 1 archivo") : String(localized: " en \(files) archivos")
        if search.isTruncated { summary += String(localized: " (limitado)") }
        return summary
    }

    @ViewBuilder
    private var statusLine: some View {
        HStack(spacing: 6) {
            if search.isSearching {
                ProgressView()
                    .controlSize(.mini)
                Text("Buscando…")
            } else if let error = search.errorMessage {
                Image(systemName: "exclamationmark.triangle")
                Text(error)
            } else if search.hasSearched {
                Text(resultSummary)
            } else {
                Text("Escribe para buscar en todos los archivos")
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

    private var highlighted: AttributedString {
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
