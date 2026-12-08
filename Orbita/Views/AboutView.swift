import SwiftUI
import AppKit

/// Ventana «Acerca de Órbita» propia, en lugar del panel estándar de macOS.
@MainActor
enum AboutPanel {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let hosting = NSHostingView(rootView: AboutView())
            let panel = NSWindow(contentRect: .zero,
                                 styleMask: [.titled, .closable, .fullSizeContentView],
                                 backing: .buffered, defer: false)
            panel.title = String(localized: "About Órbita")
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isMovableByWindowBackground = true
            panel.isReleasedWhenClosed = false
            panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
            panel.standardWindowButton(.zoomButton)?.isHidden = true
            panel.contentView = hosting
            panel.setContentSize(hosting.fittingSize)
            panel.center()
            window = panel
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct AboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return String(localized: "Version \(short) (\(build))")
    }

    private var copyright: String {
        Bundle.main.infoDictionary?["NSHumanReadableCopyright"] as? String ?? "© 2026 David Vaz Guijarro"
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 96, height: 96)
                .shadow(color: .black.opacity(0.2), radius: 10, y: 5)
                .padding(.top, 40)

            Text(verbatim: "Órbita")
                .font(.system(size: 26, weight: .bold))
                .padding(.top, 16)
            Text(version)
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            Text("Native code editor for macOS.")
                .font(.body)
                .padding(.top, 18)
            Text("Made with SwiftUI and AppKit by David Vaz Guijarro.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)

            HStack(spacing: 10) {
                AboutLink(url: OrbitaLinks.website, symbol: "globe") { Text("Website") }
                AboutLink(url: OrbitaLinks.profile, symbol: "at") { Text(verbatim: "davidvaz1999") }
            }
            .padding(.top, 22)

            Text(copyright)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.top, 24)
                .padding(.bottom, 22)
        }
        .padding(.horizontal, 36)
        .frame(width: 340)
    }
}

private struct AboutLink<Title: View>: View {
    let url: URL
    let symbol: String
    @ViewBuilder let title: Title
    @State private var hovering = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(url)
        } label: {
            Label { title } icon: { Image(systemName: symbol) }
                .font(.callout.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Capsule().fill(hovering ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.quaternary)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(url.absoluteString)
        .onHover { hovering = $0 }
    }
}
