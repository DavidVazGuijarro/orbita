import SwiftUI
import AppKit

/// Bienvenida que aparece la primera vez que se abre Órbita (y desde Ayuda › Bienvenida).
struct OnboardingView: View {
    let workspace: Workspace
    @Bindable var settings: AppSettings
    @State private var page = 0

    private let pageCount = 4

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if page < pageCount - 1 {
                    Button("Skip") { finish(openFolder: false) }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 22)
            .padding(.horizontal, 20)
            .padding(.top, 14)

            Group {
                switch page {
                case 0: heroPage
                case 1: essentialsPage
                case 2: editingPage
                default: personalizePage
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 44)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                    removal: .move(edge: .leading).combined(with: .opacity)))
            .id(page)

            footer
        }
        .frame(width: 640, height: 540)
        .interactiveDismissDisabled()
    }

    // MARK: - Páginas

    private var heroPage: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
            VStack(spacing: 6) {
                Text("Welcome to Órbita")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                Text("A native code editor for macOS: lightweight, fast and made for working with project folders.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }
            VStack(alignment: .leading, spacing: 12) {
                FeatureRow(icon: "bolt", title: String(localized: "Truly Fast"), detail: String(localized: "Native on Apple Silicon. No browser or Electron underneath."))
                FeatureRow(icon: "paintbrush.pointed", title: String(localized: "Highlighting for Your Languages"), detail: String(localized: "PHP, JavaScript, HTML, CSS, Swift, Kotlin, Python, SQL and more."))
                FeatureRow(icon: "circle.lefthalf.filled", title: String(localized: "Light or Dark"), detail: String(localized: "Follows the system, or the mode you prefer."))
            }
            .padding(.top, 6)
        }
    }

    private var essentialsPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(icon: "folder", title: String(localized: "The Essentials"), subtitle: String(localized: "Órbita works with folders. Open one once and the whole project is at hand."))
            VStack(alignment: .leading, spacing: 16) {
                FeatureRow(icon: "folder.badge.plus", title: String(localized: "Open a Folder"), detail: String(localized: "With ⌘O. The file tree appears in the sidebar."), keys: "⌘O")
                FeatureRow(icon: "magnifyingglass", title: String(localized: "Jump to Any File"), detail: String(localized: "Type part of the name: “wsp” finds “Workspace.swift”."), keys: "⌘P")
                FeatureRow(icon: "doc.text.magnifyingglass", title: String(localized: "Search Across the Project"), detail: String(localized: "Instant results, grouped by file, with the exact line."), keys: "⇧⌘F")
                FeatureRow(icon: "rectangle.stack", title: String(localized: "Tabs That Are Remembered"), detail: String(localized: "When you reopen, everything is where you left it."), keys: "⌃Tab")
                FeatureRow(icon: "hand.point.up.left", title: String(localized: "Right-Click in the Tree"), detail: String(localized: "To create, rename or move files to the Trash."))
            }
        }
    }

    private var editingPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(icon: "keyboard", title: String(localized: "Type Faster"), subtitle: String(localized: "Editor menu shortcuts that save you time every day."))
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                ForEach(ShortcutCatalog.groups.first { $0.icon == "pencil" }?.items ?? []) { item in
                    GridRow {
                        Image(systemName: item.icon)
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 22)
                        Text(item.title)
                        KeyCapView(keys: item.keys)
                            .gridColumnAlignment(.trailing)
                    }
                }
            }
            Text("Plus: auto-indent, bracket closing and current line highlighting. Everything can be adjusted in Settings (⌘,).")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var personalizePage: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(icon: "slider.horizontal.3", title: String(localized: "Make It Yours"), subtitle: String(localized: "Choose the basics now. You can change them anytime in Settings (⌘,)."))

            VStack(alignment: .leading, spacing: 8) {
                Text("Appearance").font(.headline)
                Picker("Appearance", selection: $settings.appearance) {
                    ForEach(AppSettings.Appearance.allCases) { appearance in
                        Label(appearance.title, systemImage: appearance.symbol).tag(appearance)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Mode").font(.headline)
                Picker("Mode", selection: $settings.expertMode) {
                    Text("Basic").tag(false)
                    Text("Expert").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text("Basic shows what you need to write code. Expert adds the terminal, git, deployment, multiple cursors, Emmet and more.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Text Size").font(.headline)
                HStack {
                    Image(systemName: "textformat.size.smaller")
                    Slider(value: $settings.fontSize, in: AppSettings.fontSizeRange, step: 1)
                    Image(systemName: "textformat.size.larger")
                    Text("\(Int(settings.fontSize)) pt")
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
                .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Default Indentation").font(.headline)
                Picker("Indentation", selection: $settings.indentWithTabs) {
                    Text("Spaces").tag(false)
                    Text("Tabs").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Toggle("Wrap long lines to the window", isOn: $settings.wrapsLines)

            Text("if (orbita.ready) {\n    start()\n}")
                .font(Font(settings.editorOptions.makeFont() as CTFont))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color.primary.opacity(0.1))
                )
        }
    }

    // MARK: - Pie

    private var footer: some View {
        HStack {
            HStack(spacing: 7) {
                ForEach(0..<pageCount, id: \.self) { index in
                    Circle()
                        .fill(index == page ? Color.accentColor : Color.primary.opacity(0.2))
                        .frame(width: 7, height: 7)
                        .onTapGesture { go(to: index) }
                }
            }

            Spacer()

            if page > 0 {
                Button("Back") { go(to: page - 1) }
                    .keyboardShortcut(.leftArrow, modifiers: [])
            }

            if page < pageCount - 1 {
                Button("Next") { go(to: page + 1) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            } else {
                if workspace.rootURL == nil {
                    Button("Get Started") { finish(openFolder: false) }
                    Button("Open a Folder…") { finish(openFolder: true) }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Get Started") { finish(openFolder: false) }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.6))
        .overlay(alignment: .top) { Divider() }
    }

    private func go(to newPage: Int) {
        withAnimation(.easeInOut(duration: 0.25)) {
            page = min(max(newPage, 0), pageCount - 1)
        }
    }

    private func finish(openFolder: Bool) {
        settings.finishOnboarding()
        if openFolder {
            // Esperar a que se cierre la hoja antes de mostrar el panel.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                workspace.openFolderPanel()
            }
        }
    }
}

// MARK: - Piezas

private struct PageHeader: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 24))
                .foregroundStyle(Color.accentColor)
                .frame(width: 46, height: 46)
                .background(
                    RoundedRectangle(cornerRadius: 11)
                        .fill(Color.accentColor.opacity(0.12))
                )
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                Text(subtitle)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct FeatureRow: View {
    let icon: String
    let title: String
    let detail: String
    var keys: String? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17))
                .foregroundStyle(Color.accentColor)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .fontWeight(.semibold)
                Text(detail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let keys {
                KeyCapView(keys: keys)
            }
        }
    }
}
