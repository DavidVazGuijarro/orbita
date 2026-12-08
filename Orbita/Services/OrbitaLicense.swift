import SwiftUI
import AppKit
import CryptoKit
import StoreKit

// Build without a sales flag for the free launch. Never mix sales channels.
#if ORBITA_STORE && ORBITA_DIRECT
#error("Choose one distribution channel")
#endif

enum ProConfig {
    static let pro = "es.davidvazguijarro.orbita.pro"
    static let coffee = "es.davidvazguijarro.orbita.coffee"
    // Only the PUBLIC Ed25519 key belongs in this file.
    static let publicKey = ""
    static let paymentLink = ""
    static let coffeeLink = ""
    static func link(_ value: String) -> URL? {
        guard let url = URL(string: value), url.scheme == "https",
              url.host == "buy.stripe.com", !url.path.isEmpty else { return nil }
        return url
    }
    static func valid(_ token: String, key: String = publicKey) -> Bool {
        let fields = token.components(separatedBy: ".")
        guard fields.count == 3, fields[0] == "ORB1", fields[1].count == 64,
              fields[1].allSatisfy({ $0.isHexDigit }),
              let bytes = Data(base64Encoded: key),
              let verifier = try? Curve25519.Signing.PublicKey(rawRepresentation: bytes),
              let signature = Data(base64Encoded: fields[2]) else { return false }
        return verifier.isValidSignature(signature, for: Data("ORB1.\(fields[1])".utf8))
    }
}

func proText(_ es: String, _ en: String) -> String {
    Bundle.main.preferredLocalizations.first?.hasPrefix("es") == true ? es : en
}

@MainActor @Observable
final class OrbitaLicense {
    static let shared = OrbitaLicense()
    private(set) var purchased = false
    private(set) var products: [Product] = []
    private(set) var busy = false
    var message = ""
    private let key = "orbita.direct.license.v1"
    var unlocked: Bool {
        #if ORBITA_STORE || ORBITA_DIRECT
        return purchased
        #else
        return true
        #endif
    }

    private init() {
        #if ORBITA_DIRECT
        purchased = ProConfig.valid(UserDefaults.standard.string(forKey: key) ?? "")
        #elseif ORBITA_STORE
        Task {
            for await result in StoreKit.Transaction.updates {
                await accept(result)
            }
        }
        Task { await refresh() }
        #endif
    }

    #if ORBITA_DIRECT
    func activate(_ input: String) {
        let token = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ProConfig.valid(token) else {
            message = proText("Comprueba la clave de licencia.", "Check your license key.")
            return
        }
        UserDefaults.standard.set(token, forKey: key)
        purchased = true
        message = ""
    }
    #endif

    #if ORBITA_STORE
    private func refresh() async {
        var active = false
        for await entry in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = entry, transaction.productID == ProConfig.pro,
               transaction.revocationDate == nil { active = true }
        }
        purchased = active
    }

    private func accept(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let transaction) = result else {
            message = proText("No se pudo verificar la compra.", "Could not verify the purchase.")
            return
        }
        switch transaction.productID {
        case ProConfig.pro:
            purchased = transaction.revocationDate == nil
        case ProConfig.coffee:
            if transaction.revocationDate == nil { message = proText("¡Gracias por el café!", "Thanks for the coffee!") }
        default: return
        }
        await transaction.finish()
    }

    func load() async {
        guard products.isEmpty, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            products = try await Product.products(for: [ProConfig.pro, ProConfig.coffee])
            message = products.isEmpty ? proText("Tienda no disponible.", "Store unavailable.") : ""
        } catch { message = error.localizedDescription }
    }

    func buy(_ product: Product) async {
        guard !busy, !(purchased && product.id == ProConfig.pro) else { return }
        busy = true
        defer { busy = false }
        message = ""
        do {
            switch try await product.purchase() {
            case .success(let result): await accept(result)
            case .pending: message = proText("Compra pendiente de aprobación.", "Purchase pending approval.")
            case .userCancelled: break
            @unknown default: break
            }
        } catch { message = error.localizedDescription }
    }

    func restore() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refresh()
            message = purchased ? proText("Compra restaurada.", "Purchase restored.") :
                proText("No se encontró una compra de Pro.", "No Pro purchase found.")
        } catch { message = error.localizedDescription }
    }
    #endif
}

@MainActor
struct LicenseView: View {
    private let license = OrbitaLicense.shared
    @State private var token = ""
    var body: some View {
        Form {
            Section {
                Label(license.purchased ? "Órbita Pro" : "Órbita Free", systemImage: "checkmark.seal")
                    .font(.title2.bold())
                Text(proText("Editor, Git, terminal, SQLite y un servidor por proyecto. Sin anuncios ni límites de archivos.",
                             "Editor, Git, terminal, SQLite and one server per project. No ads or file limits."))
            }
            Section("Órbita Pro") {
                Text(proText("Temas propios, perfiles de servidor reutilizables, subida al guardar y preferencias compartidas.",
                             "Custom themes, reusable server profiles, upload on save and shared preferences."))
                #if ORBITA_STORE
                if !license.purchased {
                    if let product = license.products.first(where: { $0.id == ProConfig.pro }) {
                        Button(proText("Pago único · ", "One-time purchase · ") + product.displayPrice) {
                            Task { await license.buy(product) }
                        }
                    }
                    Button(proText("Restaurar compras", "Restore purchases")) { Task { await license.restore() } }
                }
                if license.products.isEmpty {
                    Button(proText("Cargar tienda", "Load store")) { Task { await license.load() } }
                }
                if let tip = license.products.first(where: { $0.id == ProConfig.coffee }) {
                    Button(proText("Invítame a un café · ", "Buy me a coffee · ") + tip.displayPrice) {
                        Task { await license.buy(tip) }
                    }
                    Text(proText("Aportación opcional. No desbloquea Pro.", "Optional tip. Does not unlock Pro.")).font(.caption)
                }
                #elseif ORBITA_DIRECT
                if !license.purchased {
                    if let url = ProConfig.link(ProConfig.paymentLink),
                       let data = Data(base64Encoded: ProConfig.publicKey), data.count == 32 {
                        Link(proText("Comprar Pro · Pago único", "Buy Pro · One-time payment"), destination: url)
                    }
                    SecureField(proText("Clave de licencia", "License key"), text: $token)
                    Button(proText("Activar licencia", "Activate license")) { license.activate(token); token = "" }
                        .disabled(token.isEmpty)
                }
                if let url = ProConfig.link(ProConfig.coffeeLink) {
                    Link(proText("Invítame a un café · Opcional", "Buy me a coffee · Optional"), destination: url)
                }
                #else
                Text(proText("Durante el lanzamiento puedes usar todas las funciones sin pagar. No se te cobrará automáticamente.",
                             "All features are free during launch. You will never be charged automatically."))
                    .foregroundStyle(.secondary)
                #endif
                if license.busy { ProgressView().controlSize(.small) }
                if !license.message.isEmpty { Text(license.message).textSelection(.enabled) }
            }
            .disabled(license.busy)
        }
        .formStyle(.grouped)
        #if ORBITA_STORE
        .task { await license.load() }
        #endif
    }
}

struct ProHint: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Pro") { openWindow(id: "license") }
            .font(.caption).buttonStyle(.borderless).foregroundStyle(.secondary)
    }
}
