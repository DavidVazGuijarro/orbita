import SwiftUI
import AppKit

/// «Invítame a un café» de vez en cuando: cada 10 aperturas o cada 8 horas de uso, lo que llegue antes.
/// Nunca recién instalada, nunca más de una vez al día y nunca a quien ha comprado Pro.
/// Se puede desactivar desde la propia ventana o en Ajustes › Licencia.
@MainActor
enum CoffeeReminder {
    static let enabledKey = "orbita.coffeeReminder"
    private static let launchesKey = "orbita.launchCount"
    private static let usageKey = "orbita.usageSeconds"
    private static let firstLaunchKey = "orbita.firstLaunch"
    private static let lastLaunchKey = "orbita.coffee.lastLaunch"
    private static let lastUsageKey = "orbita.coffee.lastUsage"
    private static let lastDateKey = "orbita.coffee.lastDate"

    private static let launchesBetween = 10
    private static let usageBetween: TimeInterval = 8 * 3600
    private static let minimumLaunches = 3
    private static let minimumAge: TimeInterval = 24 * 3600
    private static let minimumGap: TimeInterval = 24 * 3600

    private static var window: NSWindow?
    private static var activeSince: Date?
    private static var pending = false

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    // MARK: - Uso

    static func noteLaunch() {
        let defaults = UserDefaults.standard
        defaults.set(defaults.integer(forKey: launchesKey) + 1, forKey: launchesKey)
        if defaults.object(forKey: firstLaunchKey) == nil {
            defaults.set(Date(), forKey: firstLaunchKey)
        }
    }

    /// Al activar la app (también al arrancar): empieza a contar tiempo y mira si toca el café.
    static func appBecameActive() {
        if activeSince == nil { activeSince = Date() }
        scheduleIfDue()
    }

    static func appResignedActive() {
        guard let since = activeSince else { return }
        activeSince = nil
        let defaults = UserDefaults.standard
        defaults.set(defaults.double(forKey: usageKey) + Date().timeIntervalSince(since), forKey: usageKey)
    }

    private static var usage: TimeInterval {
        UserDefaults.standard.double(forKey: usageKey) + (activeSince.map { Date().timeIntervalSince($0) } ?? 0)
    }

    private static var isDue: Bool {
        let defaults = UserDefaults.standard
        let launches = defaults.integer(forKey: launchesKey)
        let now = Date()
        guard isEnabled, !OrbitaLicense.shared.isPro,
              launches >= minimumLaunches,
              let first = defaults.object(forKey: firstLaunchKey) as? Date,
              now.timeIntervalSince(first) >= minimumAge else { return false }
        if let last = defaults.object(forKey: lastDateKey) as? Date,
           now.timeIntervalSince(last) < minimumGap { return false }
        return launches - defaults.integer(forKey: lastLaunchKey) >= launchesBetween
            || usage - defaults.double(forKey: lastUsageKey) >= usageBetween
    }

    private static func scheduleIfDue() {
        guard !pending, window?.isVisible != true, isDue else { return }
        #if !DEBUG
        // Sin enlace o producto de café configurado no tiene sentido mostrarlo.
        guard OrbitaLicense.shared.coffeeAvailable else { return }
        #endif
        pending = true
        Task { @MainActor in
            // Deja que la ventana principal (y la compra de la tienda) se carguen antes.
            try? await Task.sleep(for: .seconds(4))
            pending = false
            guard isDue, NSApp.isActive, !AppSettings.shared.showOnboarding else { return }
            markShown()
            show()
        }
    }

    private static func markShown() {
        let defaults = UserDefaults.standard
        defaults.set(defaults.integer(forKey: launchesKey), forKey: lastLaunchKey)
        defaults.set(usage, forKey: lastUsageKey)
        defaults.set(Date(), forKey: lastDateKey)
    }

    static func show() {
        if window == nil {
            let hosting = NSHostingView(rootView: CoffeeView { window?.close() })
            let panel = NSWindow(contentRect: .zero,
                                 styleMask: [.titled, .closable, .fullSizeContentView],
                                 backing: .buffered, defer: false)
            panel.title = String(localized: "Buy me a coffee")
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

private struct CoffeeView: View {
    let close: () -> Void
    private let license = OrbitaLicense.shared

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 40))
                .foregroundStyle(.brown)
                .padding(.top, 36)

            Text("Enjoying Órbita?")
                .font(.title2.bold())
                .padding(.top, 14)
            Text("Órbita is free and I build it in my spare time. A coffee, whatever you like from €2, gives you Órbita Pro for a month. The €10 license, forever.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

            NoAdsBanner()
                .padding(.top, 16)

            Button {
                license.buyCoffee()
                close()
            } label: {
                Label("Buy Me a Coffee", systemImage: "heart.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!license.coffeeAvailable)
            .padding(.top, 22)

            Button("Not Now", action: close)
                .buttonStyle(.borderless)
                .padding(.top, 10)

            Button("Don’t Show This Again") {
                UserDefaults.standard.set(false, forKey: CoffeeReminder.enabledKey)
                close()
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.tertiary)
            .padding(.top, 6)
            .padding(.bottom, 22)
        }
        .padding(.horizontal, 32)
        .frame(width: 340)
    }
}
