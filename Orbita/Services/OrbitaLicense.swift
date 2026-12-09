import SwiftUI
import AppKit
import CryptoKit
import StoreKit

// Sin condición de venta: lanzamiento gratuito con todo desbloqueado. Nunca mezclar canales.
#if ORBITA_STORE && ORBITA_DIRECT
#error("Choose one distribution channel")
#endif

/// Órbita Pro se consigue invitando a un café (la voluntad, desde 2 €). Órbita nunca tendrá anuncios.
/// Fuera de la App Store se paga con Stripe en la web (cafe.php), que entrega una clave firmada.
/// Las versiones de prueba (sin ORBITA_DIRECT ni ORBITA_STORE) usan el modo de prueba de Stripe: pagos ficticios
/// y claves firmadas con la clave de prueba, que la versión definitiva (ORBITA_DIRECT) no acepta.
enum ProConfig {
    /// Cafés de la Mac App Store, no consumibles: cualquiera de ellos desbloquea Pro para siempre.
    static let coffees = [
        "es.davidvazguijarro.orbita.coffee2",
        "es.davidvazguijarro.orbita.coffee3",
        "es.davidvazguijarro.orbita.coffee5"
    ]
    // Only the PUBLIC Ed25519 key belongs in this file.
    static let publicKey = ""
    /// Clave pública de PRUEBA: solo vale para cafés ficticios del modo de prueba de Stripe.
    static let testPublicKey = "FmZq5muSV5t9eUbGde2xRoEg7PeIVx7LrGNbM9Bzd8A="
    /// Página de la web para invitar a un café con Stripe (importe libre, mínimo 2 €).
    #if ORBITA_DIRECT
    static let coffeeLink = "https://orbita.davidvazguijarro.es/cafe.php"
    static let testMode = false
    #else
    static let coffeeLink = "https://orbita.davidvazguijarro.es/cafe.php?prueba=1"
    static let testMode = true
    #endif
    static func link(_ value: String) -> URL? {
        guard let url = URL(string: value), url.scheme == "https",
              url.host == "orbita.davidvazguijarro.es", !url.path.isEmpty else { return nil }
        return url
    }
    static var hasPublicKey: Bool { Data(base64Encoded: publicKey)?.count == 32 }
    /// Clave válida para esta versión: la definitiva solo acepta claves reales; las de prueba, ambas.
    static func accepted(_ token: String) -> Bool {
        valid(token) || (testMode && valid(token, key: testPublicKey))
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
    /// Ha invitado a un café (compra o clave válida).
    private(set) var purchased = false
    private(set) var products: [Product] = []
    private(set) var busy = false
    var message = ""
    private let key = "orbita.direct.license.v1"

    /// Solo en compilaciones de prueba (Debug): ver la app como un usuario Free.
    var simulateFree = UserDefaults.standard.bool(forKey: "orbita.debug.simulateFree") {
        didSet {
            UserDefaults.standard.set(simulateFree, forKey: "orbita.debug.simulateFree")
            if simulateFree { simulatePro = false }
        }
    }
    /// Solo en compilaciones de prueba (Debug): ver la app como alguien que ya ha invitado a un café.
    var simulatePro = UserDefaults.standard.bool(forKey: "orbita.debug.simulatePro") {
        didSet {
            UserDefaults.standard.set(simulatePro, forKey: "orbita.debug.simulatePro")
            if simulatePro { simulateFree = false }
        }
    }

    /// Órbita Pro: ha invitado a un café. Cambia el nombre de la app y oculta todo lo del café.
    var isPro: Bool {
        #if DEBUG
        if simulatePro { return true }
        if simulateFree { return false }
        #endif
        return purchased
    }

    /// Funciones Pro disponibles: con Pro, o para todos durante el lanzamiento gratuito.
    var unlocked: Bool {
        if isPro { return true }
        #if DEBUG
        if simulateFree { return false }
        #endif
        #if ORBITA_STORE || ORBITA_DIRECT
        return false
        #else
        return true
        #endif
    }

    static var appName: String { shared.isPro ? "Órbita Pro" : "Órbita" }

    private init() {
        #if !ORBITA_STORE
        purchased = ProConfig.accepted(UserDefaults.standard.string(forKey: key) ?? "")
        #else
        Task {
            for await result in StoreKit.Transaction.updates {
                await accept(result)
            }
        }
        Task { await refresh() }
        #endif
    }

    /// Hay una forma configurada de invitar a un café.
    var coffeeAvailable: Bool {
        #if ORBITA_STORE
        return true
        #else
        return ProConfig.link(ProConfig.coffeeLink) != nil
        #endif
    }

    func buyCoffee() {
        #if !ORBITA_STORE
        if let url = ProConfig.link(ProConfig.coffeeLink) {
            NSWorkspace.shared.open(url)
        }
        #endif
        // En la App Store los cafés se eligen en la ventana de licencia (y ahí se pega la clave en la venta directa).
        Workspace.shared.licenseRequest += 1
    }

    #if !ORBITA_STORE
    func activate(_ input: String) {
        let token = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ProConfig.accepted(token) else {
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
            if case .verified(let transaction) = entry, ProConfig.coffees.contains(transaction.productID),
               transaction.revocationDate == nil { active = true }
        }
        purchased = active
    }

    private func accept(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let transaction) = result else {
            message = String(localized: "Could not verify the purchase.")
            return
        }
        guard ProConfig.coffees.contains(transaction.productID) else { return }
        if transaction.revocationDate == nil {
            purchased = true
        } else {
            // Reembolsado: solo sigue siendo Pro si le queda otro café válido.
            await refresh()
        }
        await transaction.finish()
    }

    func load() async {
        guard products.isEmpty, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            // Nunca un café por debajo de 2 € (si un precio en euros se configura mal en App Store Connect, no se ofrece).
            products = try await Product.products(for: ProConfig.coffees)
                .filter { $0.priceFormatStyle.currencyCode != "EUR" || $0.price >= 2 }
                .sorted { $0.price < $1.price }
            message = products.isEmpty ? String(localized: "Store unavailable.") : ""
        } catch { message = error.localizedDescription }
    }

    func buy(_ product: Product) async {
        guard !busy, !purchased else { return }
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
                String(localized: "No previous coffee found.")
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
                Label {
                    Text(verbatim: OrbitaLicense.appName)
                } icon: {
                    Image(systemName: license.isPro ? "checkmark.seal.fill" : "checkmark.seal")
                }
                .font(.title2.bold())
                NoAdsBanner()
                Text(String(localized: "Editor, Git, terminal, SQLite and one server per project, free and without file limits."))
            }

            Section {
                Text(String(localized: "Several projects at once, split editor, custom themes, reusable server profiles, upload on save and shared preferences."))
                if license.isPro {
                    Label(String(localized: "Thanks for the coffee! Órbita Pro is yours forever."), systemImage: "heart.fill")
                        .foregroundStyle(.secondary)
                } else {
                    Text(String(localized: "Buy me a coffee, whatever you like from €2, and Pro is yours forever."))
                        .foregroundStyle(.secondary)
                    #if ORBITA_STORE
                    ForEach(license.products, id: \.id) { product in
                        Button {
                            Task { await license.buy(product) }
                        } label: {
                            Label {
                                Text(verbatim: "\(product.displayName) · \(product.displayPrice)")
                            } icon: {
                                Image(systemName: "cup.and.saucer")
                            }
                        }
                    }
                    if license.products.isEmpty {
                        Button(String(localized: "Load store")) { Task { await license.load() } }
                    }
                    Button(String(localized: "Restore purchases")) { Task { await license.restore() } }
                    #else
                    if let url = ProConfig.link(ProConfig.coffeeLink) {
                        Link(destination: url) {
                            Label(String(localized: "Buy Me a Coffee (from €2)"), systemImage: "cup.and.saucer")
                        }
                    }
                    if ProConfig.testMode {
                        Label(String(localized: "Test mode: payments are simulated and nothing is charged."), systemImage: "testtube.2")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    SecureField(String(localized: "License key"), text: $token)
                    Button(String(localized: "Activate license")) { license.activate(token); token = "" }
                        .disabled(token.isEmpty)
                    Text(String(localized: "After paying you’ll get a key. Paste it here to unlock Pro."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    #if !ORBITA_DIRECT
                    if license.unlocked {
                        Text(String(localized: "All features are free during launch. You will never be charged automatically."))
                            .foregroundStyle(.secondary)
                    }
                    #endif
                    #endif
                }
                if license.busy { ProgressView().controlSize(.small) }
                if !license.message.isEmpty { Text(license.message).textSelection(.enabled) }
            } header: {
                Text(verbatim: "Órbita Pro")
            }
            .disabled(license.busy)

            if !license.isPro {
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
                Toggle(String(localized: "Simulate Órbita Pro"), isOn: Binding(
                    get: { license.simulatePro },
                    set: { license.simulatePro = $0 }))
                Text(String(localized: "Only in builds run from Xcode. Lets you try the app as a Free user or as someone who already bought you a coffee."))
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

/// «Sin anuncios. Nunca.» destacado en la licencia y en el recordatorio del café.
struct NoAdsBanner: View {
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "hand.raised.fill")
                .font(.title3)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "No ads. Ever."))
                    .font(.headline)
                Text(String(localized: "Neither in the free version nor in Pro. Órbita will never show ads or sell your data."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(.tint.opacity(0.08)))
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
