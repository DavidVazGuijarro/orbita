import SwiftUI
import AppKit

/// «Invítame a un café» cada pocas aperturas. Nunca a quien ha comprado Pro y se puede desactivar en Ajustes › Licencia.
@MainActor
enum CoffeeReminder {
    static let enabledKey = "orbita.coffeeReminder"
    private static let launchesKey = "orbita.launchCount"
    private static let every = 10
    private static var window: NSWindow?

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    static func noteLaunch() {
        let count = UserDefaults.standard.integer(forKey: launchesKey) + 1
        UserDefaults.standard.set(count, forKey: launchesKey)
        guard count % every == 0, isEnabled else { return }
        #if !DEBUG
        // Sin enlace o producto de café configurado no tiene sentido mostrarlo.
        guard OrbitaLicense.shared.coffeeAvailable else { return }
        #endif
        Task { @MainActor in
            // Deja que la ventana principal (y la compra de la tienda) se carguen antes.
            try? await Task.sleep(for: .seconds(4))
            guard isEnabled, !OrbitaLicense.shared.purchased, !AppSettings.shared.showOnboarding else { return }
            show()
        }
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
            Text("Órbita is free and I build it in my spare time. If it saves you time, you can buy me a coffee.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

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
