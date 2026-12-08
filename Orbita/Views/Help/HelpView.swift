import SwiftUI

struct HelpView: View {
    @Bindable var help: HelpCenter

    private var filteredTopics: [HelpTopic] {
        let query = help.searchText.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return HelpTopic.allCases }
        return HelpTopic.allCases.filter { $0.searchableText.contains(query) }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $help.selectedTopic) {
                ForEach(filteredTopics) { topic in
                    Label(topic.title, systemImage: topic.icon)
                        .tag(topic)
                }
            }
            .listStyle(.sidebar)
            .searchable(text: $help.searchText, placement: .sidebar, prompt: "Buscar en la ayuda")
            .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
            .overlay {
                if filteredTopics.isEmpty {
                    Text("Sin resultados")
                        .foregroundStyle(.secondary)
                }
            }
        } detail: {
            if let topic = help.selectedTopic {
                HelpTopicView(topic: topic)
                    .id(topic)
            } else {
                Text("Elige un tema")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("Ayuda de Órbita")
        .frame(minWidth: 720, minHeight: 460)
    }
}

struct HelpTopicView: View {
    let topic: HelpTopic

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 14) {
                    Image(systemName: topic.icon)
                        .font(.system(size: 26, weight: .regular))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 48, height: 48)
                        .background(
                            RoundedRectangle(cornerRadius: 11)
                                .fill(Color.accentColor.opacity(0.12))
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(topic.title)
                            .font(.title.weight(.semibold))
                        Text(topic.summary)
                            .foregroundStyle(.secondary)
                    }
                }

                ForEach(topic.sections) { section in
                    VStack(alignment: .leading, spacing: 8) {
                        if let heading = section.heading {
                            Text(heading)
                                .font(.title3.weight(.semibold))
                        }
                        ForEach(section.paragraphs, id: \.self) { paragraph in
                            Text(LocalizedStringKey(paragraph))
                                .fixedSize(horizontal: false, vertical: true)
                                .lineSpacing(2)
                        }
                        if !section.bullets.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(section.bullets, id: \.self) { bullet in
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Circle()
                                            .fill(Color.accentColor)
                                            .frame(width: 5, height: 5)
                                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                                        Text(LocalizedStringKey(bullet))
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            .padding(.leading, 4)
                        }
                    }
                }

                if topic == .shortcuts {
                    ShortcutTableView()
                }
            }
            .textSelection(.enabled)
            .padding(32)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}

/// Tabla de atajos agrupados (se usa en la ayuda y en los ajustes).
struct ShortcutTableView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(ShortcutCatalog.groups) { group in
                VStack(alignment: .leading, spacing: 6) {
                    Label(group.title, systemImage: group.icon)
                        .font(.headline)
                    VStack(spacing: 0) {
                        ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                            HStack(spacing: 10) {
                                Image(systemName: item.icon)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 20)
                                Text(item.title)
                                Spacer()
                                KeyCapView(keys: item.keys)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(index.isMultiple(of: 2) ? Color.primary.opacity(0.035) : Color.clear)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Color.primary.opacity(0.08))
                    )
                }
            }
        }
    }
}

struct KeyCapView: View {
    let keys: String

    var body: some View {
        Text(keys)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(Color.primary.opacity(0.12))
            )
    }
}
