import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension EditorPalette {
    static func custom(_ id: String) -> EditorPalette? {
        let parts = id.split(separator: "-")
        guard parts.count == 5, parts.first == "custom" else { return nil }
        let colors = parts.dropFirst().compactMap { part -> NSColor? in
            guard part.count == 6, let rgb = UInt32(part, radix: 16) else { return nil }
            return NSColor(hex: rgb)
        }
        guard colors.count == 4 else { return nil }
        let bg = colors[0], fg = colors[1]
        return EditorPalette(id: id, name: String(localized: "Custom"),
            isDark: bg.greenComponent < 0.5, foreground: fg, background: bg,
            currentLine: fg.withAlphaComponent(0.08), gutterText: fg.withAlphaComponent(0.65),
            colors: [.keyword: colors[2], .type: colors[2], .tag: colors[2], .number: colors[2],
                     .string: colors[3], .comment: fg.withAlphaComponent(0.66)])
    }
}

@MainActor
struct CustomThemeControls: View {
    let settings: AppSettings
    @State private var colors: [Color] = [Color(nsColor: NSColor(hex: 0x171929)), .white, .purple, .mint]
    @AppStorage("orbita.themes") private var saved = ""
    var body: some View {
        Section {
            Group {
                ForEach(saved.split(separator: ",").map(String.init), id: \.self) { id in
                    if let palette = EditorPalette.custom(id) {
                        HStack {
                            Button {
                                settings.themeID = id
                            } label: {
                                Text("Aa  { … }").foregroundStyle(Color(nsColor: palette.foreground))
                                    .padding(6).background(Color(nsColor: palette.background), in: RoundedRectangle(cornerRadius: 5))
                            }.buttonStyle(.plain)
                            ForEach(palette.swatches.indices, id: \.self) { index in
                                Circle().fill(Color(nsColor: palette.swatches[index])).frame(width: 11, height: 11)
                            }
                            if settings.themeID == id { Image(systemName: "checkmark") }
                            Spacer()
                            Button(role: .destructive) {
                                saved = saved.split(separator: ",").filter { String($0) != id }.joined(separator: ",")
                                if settings.themeID == id { settings.themeID = "xcode" }
                            } label: { Image(systemName: "trash") }
                        }
                    }
                }
                ForEach(0..<4, id: \.self) { i in
                    ColorPicker([String(localized: "Background"), String(localized: "Text"),
                                 String(localized: "Keywords"), String(localized: "Strings")][i],
                                selection: $colors[i], supportsOpacity: false)
                }
                Button(String(localized: "Save and apply")) {
                    let hex = colors.map { color -> String in
                        let c = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(hex: 0)
                        return [c.redComponent, c.greenComponent, c.blueComponent].map {
                            String(format: "%02X", Int((max(0, min(1, $0)) * 255).rounded()))
                        }.joined()
                    }
                    let id = "custom-" + hex.joined(separator: "-")
                    var list = saved.components(separatedBy: ",").filter { !$0.isEmpty && $0 != id }
                    list.append(id)
                    saved = list.joined(separator: ",")
                    settings.themeID = id
                }
            }
            .disabled(!OrbitaLicense.shared.supporterUnlocked)
        } header: {
            HStack {
                Text(String(localized: "Custom themes"))
                if !OrbitaLicense.shared.supporterUnlocked { UpgradeHint(tier: .supporter) }
            }
        }
    }
}

// Explicit, user-directed sync through a shared JSON file. No accounts or secrets.
private struct EditorSnapshot: Codable {
    let version: Int
    let size: Double
    let font, theme: String
    let tabs: Int
    let indent, wrap, numbers, highlight, brackets, minimap, breadcrumbs: Bool

    @MainActor init(_ s: AppSettings) {
        version = 1; size = Double(s.fontSize); font = s.fontName; theme = s.themeID
        tabs = s.tabWidth; indent = s.indentWithTabs; wrap = s.wrapsLines
        numbers = s.showLineNumbers; highlight = s.highlightCurrentLine
        brackets = s.autoCloseBrackets; minimap = s.showMinimap; breadcrumbs = s.showBreadcrumbs
    }

    @MainActor func apply(_ s: AppSettings) throws {
        guard version == 1, (9...32).contains(size), [2,3,4,8].contains(tabs), font.count < 256,
              EditorPalette.all.contains(where: { $0.id == theme }) || EditorPalette.custom(theme) != nil
              else { throw CocoaError(.fileReadCorruptFile) }
        s.fontSize = CGFloat(size); s.fontName = font; s.themeID = theme
        s.tabWidth = tabs; s.indentWithTabs = indent; s.wrapsLines = wrap
        s.showLineNumbers = numbers; s.highlightCurrentLine = highlight
        s.autoCloseBrackets = brackets; s.showMinimap = minimap; s.showBreadcrumbs = breadcrumbs
    }
}

@MainActor
struct PreferenceTransfer: View {
    let settings: AppSettings
    @State private var status = ""
    var body: some View {
        Section {
            Group {
                Text(String(localized: "Save the JSON in iCloud Drive and open it on another Mac. Only editor settings and the active theme are included."))
                HStack {
                    Button(String(localized: "Export…")) { transfer(false) }
                    Button(String(localized: "Import…")) { transfer(true) }
                }
                if !status.isEmpty { Text(status).font(.caption) }
            }
            .disabled(!OrbitaLicense.shared.supporterUnlocked)
        } header: {
            HStack {
                Text(String(localized: "Share preferences"))
                if !OrbitaLicense.shared.supporterUnlocked { UpgradeHint(tier: .supporter) }
            }
        }
    }
    private func transfer(_ reading: Bool) {
        guard OrbitaLicense.shared.supporterUnlocked else { return }
        do {
            if reading {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.json]
                panel.prompt = String(localized: "Apply preferences")
                guard panel.runModal() == .OK, let url = panel.url else { return }
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                let data = try handle.read(upToCount: 65537) ?? Data()
                guard data.count <= 65536 else { throw CocoaError(.fileReadCorruptFile) }
                try JSONDecoder().decode(EditorSnapshot.self, from: data).apply(settings)
            } else {
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.json]
                panel.nameFieldStringValue = "Orbita.json"
                guard panel.runModal() == .OK, let url = panel.url else { return }
                try JSONEncoder().encode(EditorSnapshot(settings)).write(to: url, options: .atomic)
            }
            status = String(localized: "Done.")
        } catch { status = error.localizedDescription }
    }
}

@MainActor
struct ServerPresets: View {
    @Binding var profile: DeployProfile
    @Binding var password: String
    @AppStorage("orbita.server.presets") private var data = Data()
    private var profiles: [DeployProfile] { (try? JSONDecoder().decode([DeployProfile].self, from: data)) ?? [] }
    var body: some View {
        HStack {
            Menu(String(localized: "Saved profiles")) {
                Button(String(localized: "Add current profile")) {
                    write(profiles + [profile])
                }.disabled(!profile.isComplete || profiles.contains(profile)
                           || profiles.count >= OrbitaLicense.shared.serverProfileLimit)
                ForEach(profiles.indices, id: \.self) { i in
                    let item = profiles[i]
                    Menu("\(item.kind.rawValue)://\(item.user)@\(item.host):\(item.port)\(item.remotePath)") {
                        Button(String(localized: "Use")) {
                            profile = item
                            password = Deploy.password(for: item) ?? ""
                        }
                        Button("Delete", role: .destructive) { write(profiles.filter { $0 != item }) }
                    }
                }
            }
            if profiles.count >= OrbitaLicense.shared.serverProfileLimit {
                UpgradeHint(tier: OrbitaLicense.shared.serverProfileLimit == 1 ? .supporter : (OrbitaLicense.shared.serverProfileLimit == 3 ? .plus : .pro))
            }
        }
    }
    private func write(_ items: [DeployProfile]) {
        if let encoded = try? JSONEncoder().encode(items) { data = encoded }
    }
}
