import SwiftUI
import AppKit

#if !ORBITA_STORE
/// Aviso destacado al abrir la app cuando hay una campaña de licencias Pro gratis con plazas libres.
/// Como mucho una vez al día y nunca a quien ya tiene Pro. Solo consulta las plazas libres; no envía datos personales.
@MainActor
enum GiftNotice {
    private static let lastKey = "orbita.gift.lastNotice"

    static func checkInBackground() {
        let last = UserDefaults.standard.double(forKey: lastKey)
        guard Date().timeIntervalSince1970 - last > 86_400 else { return }
        Task {
            try? await Task.sleep(for: .seconds(4))
            guard !OrbitaLicense.shared.isPro, let url = ProConfig.giftURL() else { return }
            let left = await ProConfig.giftCampaignLeft()
            guard left > 0, !OrbitaLicense.shared.isPro else { return }
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastKey)
            let alert = NSAlert()
            alert.messageText = String(localized: "Free Órbita Pro licences")
            alert.informativeText = String(localized: "\(left) lifetime Pro licences left. Redeem yours for free: no payment, no card, tied to your Mac.")
            alert.addButton(withTitle: String(localized: "Redeem my free licence"))
            alert.addButton(withTitle: String(localized: "Later"))
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(url) }
        }
    }
}

/// Tarjeta destacada de la ventana Licencia.
struct GiftCampaignCard: View {
    let left: Int
    let url: URL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(String(localized: "Free Órbita Pro licences"), systemImage: "gift.fill")
                .font(.headline)
                .foregroundStyle(Color.accentColor)
            Text(String(localized: "\(left) lifetime Pro licences left. Redeem yours for free: no payment, no card, tied to your Mac."))
                .fixedSize(horizontal: false, vertical: true)
            Link(destination: url) { Text(String(localized: "Redeem my free licence")).bold() }
        }
        .padding(.vertical, 4)
    }
}
#endif
