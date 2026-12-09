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
            guard !OrbitaLicense.shared.isPro else { return }
            let left = await ProConfig.giftCampaignLeft()
            guard left > 0, !OrbitaLicense.shared.isPro else { return }
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastKey)
            let alert = NSAlert()
            alert.messageText = String(localized: "Free Órbita Pro licences")
            alert.informativeText = String(localized: "\(left) lifetime Pro licences left. Redeem yours for free: no payment, no card, tied to your Mac.")
            alert.addButton(withTitle: String(localized: "Redeem my free licence"))
            alert.addButton(withTitle: String(localized: "Later"))
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn { Workspace.shared.licenseRequest += 1 }
        }
    }
}

/// Canje de la licencia gratuita desde la propia app: envía el correo y el código de dispositivo a la web de Órbita,
/// que genera la clave (la misma lógica que la página de canje) y se la manda también por correo.
enum GiftRedeemer {
    static func redeem(email: String) async -> (license: String?, error: String) {
        let generic = String(localized: "Could not reach the server. Try again later.")
        guard let url = URL(string: "https://davidvazguijarro.es/proyectos/orbita/canjear.php?lang=" + AppLanguage.webCode) else { return (nil, generic) }
        var body = URLComponents()
        body.queryItems = [URLQueryItem(name: "json", value: "1"), URLQueryItem(name: "email", value: email),
                           URLQueryItem(name: "device", value: ProConfig.deviceCode)]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = body.percentEncodedQuery?.data(using: .utf8)
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return (nil, generic) }
        if json["ok"] as? Bool == true, let key = json["license"] as? String { return (key, "") }
        return (nil, (json["message"] as? String) ?? generic)
    }
}

/// Tarjeta destacada de la ventana Licencia, con el canje dentro de la app.
struct GiftCampaignCard: View {
    let left: Int
    let url: URL
    @State private var email = ""
    @State private var busy = false
    @State private var error = ""

    private var emailOK: Bool {
        let e = email.trimmingCharacters(in: .whitespaces)
        return e.count > 4 && e.contains("@") && e.contains(".")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(String(localized: "Free Órbita Pro licences"), systemImage: "gift.fill")
                .font(.headline)
                .foregroundStyle(Color.accentColor)
            Text(String(localized: "\(left) lifetime Pro licences left. Redeem yours for free: no payment, no card, tied to your Mac."))
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("", text: $email, prompt: Text(String(localized: "Your email address")))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .disabled(busy)
                    .onSubmit(redeem)
                Button(String(localized: "Get my free licence"), action: redeem)
                    .buttonStyle(.borderedProminent)
                    .disabled(!emailOK || busy)
                if busy { ProgressView().controlSize(.small) }
            }
            if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            Text(String(localized: "We keep your email and this Mac's device code to generate your licence, help you recover it and ask you once for a review by email, 7 days after you redeem it. We never publish your email."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Link(String(localized: "Redeem my free licence"), destination: url).font(.caption)
        }
        .padding(.vertical, 4)
    }

    private func redeem() {
        guard emailOK, !busy else { return }
        busy = true; error = ""
        let address = email.trimmingCharacters(in: .whitespaces).lowercased()
        Task {
            let result = await GiftRedeemer.redeem(email: address)
            busy = false
            if let key = result.license { OrbitaLicense.shared.activate(key) } else { error = result.error }
        }
    }
}
#endif
