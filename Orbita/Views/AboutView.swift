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
            panel.title = String(localized: "About \(OrbitaLicense.appName)")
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
    @State private var giftOpen = false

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
                .padding(.top, 32)

            Text(verbatim: OrbitaLicense.appName)
                .font(.system(size: 26, weight: .bold))
                .padding(.top, 16)
            Text(version)
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            if OrbitaLicense.shared.isSupporter {
                SupporterBadge().padding(.top, 10)
            }

            HStack(spacing: 10) {
                AboutLink(url: OrbitaLinks.website, symbol: "globe") { Text("Website") }
                AboutLink(url: OrbitaLinks.profile, symbol: "at") { Text(verbatim: "davidvaz1999") }
            }
            .padding(.top, 22)

            #if !ORBITA_STORE
            if !OrbitaLicense.shared.isPro {
                if giftOpen, let url = ProConfig.giftURL() {
                    Link("Free Pro licences available: redeem yours", destination: url).font(.caption).padding(.top, 8)
                } else if let url = ProConfig.pricingURL() {
                    Link("Get Órbita Pro", destination: url).font(.caption).padding(.top, 8)
                }
            }
            #endif
            Text(copyright)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.top, 24)
                .padding(.bottom, 22)
        }
        .padding(.horizontal, 36)
        .frame(width: 340)
        #if !ORBITA_STORE
        .task { giftOpen = await ProConfig.giftCampaignOpen() }
        #endif
    }
}

#if !ORBITA_STORE
extension ProConfig {
    private static let projectBase = "https://davidvazguijarro.es/proyectos/orbita/"

    /// Página de canje de licencias de campaña.
    /// El código de dispositivo va en el fragmento (#d=…): el navegador no lo envía al servidor y la página lo rellena sola.
    static func giftURL() -> URL? { link(projectBase + "canjear?lang=" + AppLanguage.webCode + "#d=" + deviceCode) }

    /// Tabla de planes de la web, en el idioma de la app.
    static func pricingURL() -> URL? {
        let code = AppLanguage.webCode
        return link(projectBase + (code == "es" ? "" : code + "/") + "#niveles")
    }

    /// Consulta si hay una campaña de licencias gratis con plazas libres. Sin conexión: false.
    static func giftCampaignOpen() async -> Bool { await giftCampaignLeft() > 0 }

    /// Plazas libres de las campañas abiertas (0 = ninguna o sin conexión).
    static func giftCampaignLeft() async -> Int {
        guard let url = URL(string: projectBase + "campana.php") else { return 0 }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let left = json["left"] as? Int else { return 0 }
        return max(left, 0)
    }
}
#endif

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
