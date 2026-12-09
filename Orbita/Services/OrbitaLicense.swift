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

@MainActor @Observable
final class OrbitaLicense {
    static let shared = OrbitaLicense()
    private(set) var purchased = false
    private(set) var products: [Product] = []
    private(set) var busy = false
    var message = ""
    private let key = "orbita.direct.license.v1"
    /// Solo en compilaciones de prueba (Debug): bloquea Pro para ver la app como un usuario Free.
    var simulateFree = UserDefaults.standard.bool(forKey: "orbita.debug.simulateFree") {
        didSet { UserDefaults.standard.set(simulateFree, forKey: "orbita.debug.simulateFree") }
    }
    var unlocked: Bool {
        #if DEBUG
        if simulateFree { return false }
        #endif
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

    /// Hay un destino configurado para «Invítame a un café».
    var coffeeAvailable: Bool {
        #if ORBITA_STORE
        return true
        #else
        return ProConfig.link(ProConfig.coffeeLink) != nil
        #endif
    }

    func buyCoffee() {
        #if ORBITA_STORE
        Task {
            await load()
            if let tip = products.first(where: { $0.id == ProConfig.coffee }) { await buy(tip) }
        }
        #else
        if let url = ProConfig.link(ProConfig.coffeeLink) { NSWorkspace.shared.open(url) }
        #endif
    }

    #if ORBITA_DIRECT
    func activate(_ input: String) {
        let token = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ProConfig.valid(token) else {
            message = String(localized: "Check your license key.")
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
            message = String(localized: "Could not verify the purchase.")
            return
        }
        switch transaction.productID {
        case ProConfig.pro:
            purchased = transaction.revocationDate == nil
        case ProConfig.coffee:
            if transaction.revocationDate == nil { message = String(localized: "Thanks for the coffee!") }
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
            message = products.isEmpty ? String(localized: "Store unavailable.") : ""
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
            case .pending: message = String(localized: "Purchase pending approval.")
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
            message = purchased ? String(localized: "Purchase restored.") :
                String(localized: "No Pro purchase found.")
        } catch { message = error.localizedDescription }
    }
    #endif
}

@MainActor
struct LicenseView: View {
    private let license = OrbitaLicense.shared
    @State private var token = ""
    @AppStorage(CoffeeReminder.enabledKey) private var coffeeReminder = true
    var body: some View {
        Form {
            Section {
                Label(license.unlocked ? "Órbita Pro" : "Órbita Free", systemImage: "checkmark.seal")
                    .font(.title2.bold())
                Text(String(localized: "Editor, Git, terminal, SQLite and one server per project. No ads or file limits."))
            }
            Section("Órbita Pro") {
                Text(String(localized: "Custom themes, reusable server profiles, upload on save and shared preferences."))
                #if ORBITA_STORE
                if !license.purchased {
                    if let product = license.products.first(where: { $0.id == ProConfig.pro }) {
                        Button(String(localized: "One-time purchase · \(product.displayPrice)")) {
                            Task { await license.buy(product) }
                        }
                    }
                    Button(String(localized: "Restore purchases")) { Task { await license.restore() } }
                }
                if license.products.isEmpty {
                    Button(String(localized: "Load store")) { Task { await license.load() } }
                }
                if let tip = license.products.first(where: { $0.id == ProConfig.coffee }) {
                    Button(String(localized: "Buy me a coffee · \(tip.displayPrice)")) {
                        Task { await license.buy(tip) }
                    }
                    Text(String(localized: "Optional tip. Does not unlock Pro.")).font(.caption)
                }
                #elseif ORBITA_DIRECT
                if !license.purchased {
                    if let url = ProConfig.link(ProConfig.paymentLink),
                       let data = Data(base64Encoded: ProConfig.publicKey), data.count == 32 {
                        Link(String(localized: "Buy Pro · One-time payment"), destination: url)
                    }
                    SecureField(String(localized: "License key"), text: $token)
                    Button(String(localized: "Activate license")) { license.activate(token); token = "" }
                        .disabled(token.isEmpty)
                }
                if let url = ProConfig.link(ProConfig.coffeeLink) {
                    Link(String(localized: "Buy me a coffee · Optional"), destination: url)
                }
                #else
                if license.unlocked {
                    Text(String(localized: "All features are free during launch. You will never be charged automatically."))
                        .foregroundStyle(.secondary)
                }
                #endif
                if license.busy { ProgressView().controlSize(.small) }
                if !license.message.isEmpty { Text(license.message).textSelection(.enabled) }
            }
            .disabled(license.busy)
            if !license.purchased {
                Section {
                    Toggle(String(localized: "Show the coffee reminder"), isOn: $coffeeReminder)
                    Text(coffeeReminder
                         ? String(localized: "Now and then (every 10 launches or 8 hours of use) Órbita reminds you that you can buy me a coffee.")
                         : String(localized: "Okay, I won’t insist. If you change your mind, it’s right here."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(String(localized: "Buy me a coffee"))
                }
            }
            #if DEBUG
            Section {
                Toggle(String(localized: "Simulate Órbita Free"), isOn: Binding(
                    get: { license.simulateFree },
                    set: { license.simulateFree = $0 }))
                Text(String(localized: "Only in builds run from Xcode. Locks the Pro features so you can try the app as a Free user."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(String(localized: "Show the coffee reminder now")) { CoffeeReminder.show() }
            } header: {
                Text(String(localized: "Testing"))
            }
            #endif
        }
        .formStyle(.grouped)
        #if ORBITA_STORE
        .task { await license.load() }
        #endif
    }
}

/// Etiqueta «Pro» con candado (solo dibujo).
struct ProBadge: View {
    var body: some View {
        Label { Text(verbatim: "Pro") } icon: { Image(systemName: "lock.fill") }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(.quaternary))
            .help(String(localized: "Requires Órbita Pro"))
    }
}

/// Etiqueta «Pro» junto a una función bloqueada. Abre la ventana de licencia.
struct ProHint: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button { openWindow(id: "license") } label: { ProBadge() }
            .buttonStyle(.plain)
    }
}

/// Cabecera de sección con la etiqueta «Pro» si la función está bloqueada.
struct ProSectionHeader: View {
    let title: String
    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            if !OrbitaLicense.shared.unlocked { ProHint() }
        }
    }
}
