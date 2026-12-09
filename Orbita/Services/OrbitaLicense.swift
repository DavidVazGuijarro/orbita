import SwiftUI
import AppKit
import CryptoKit
import StoreKit

#if ORBITA_STORE && ORBITA_DIRECT
#error("Choose one distribution channel")
#endif

/// Free remains useful forever. Pro is a single lifetime purchase; coffees are optional tips.
enum ProConfig {
    static let coffees = ["es.davidvazguijarro.orbita.coffee2"]
    static let supporters = ["es.davidvazguijarro.orbita.supporter3"]
    static let lifetime = "es.davidvazguijarro.orbita.pro"
    static let lifetimePrice = 10
    // Only the PUBLIC Ed25519 key belongs in the app.
    static let publicKey = ""
    static let testPublicKey = "FmZq5muSV5t9eUbGde2xRoEg7PeIVx7LrGNbM9Bzd8A="

    #if DEBUG && !ORBITA_STORE && !ORBITA_DIRECT
    private static let localTestPublicKey: String? = {
        guard let url = Bundle.main.url(forResource: "OrbitaTestPublicKey", withExtension: "txt") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }()
    #endif

    #if ORBITA_DIRECT
    static let coffeeLink = "https://orbita.davidvazguijarro.es/cafe.php"
    static let testMode = false
    #else
    static let coffeeLink = "https://orbita.davidvazguijarro.es/cafe.php?prueba=1"
    static let testMode = true
    #endif
    static var lifetimeLink: String { coffeeLink + "#vida" }

    static func link(_ value: String) -> URL? {
        guard let url = URL(string: value), url.scheme == "https",
              url.host == "orbita.davidvazguijarro.es", !url.path.isEmpty else { return nil }
        return url
    }

    static func acceptedPro(_ token: String) -> Bool {
        accepted(token, prefix: "ORB1")
    }

    static func acceptedSupporter(_ token: String) -> Bool {
        accepted(token, prefix: "ORBS")
    }

    private static func accepted(_ token: String, prefix: String) -> Bool {
        if valid(token, prefix: prefix) { return true }
        guard testMode else { return false }
        #if DEBUG && !ORBITA_STORE && !ORBITA_DIRECT
        if let localTestPublicKey, valid(token, prefix: prefix, key: localTestPublicKey) { return true }
        #endif
        return valid(token, prefix: prefix, key: testPublicKey)
    }

    /// Validates ORB1/ORBS.<payment hash>.<Ed25519 signature>. Expiring keys are deliberately unsupported.
    static func valid(_ token: String, prefix: String, key: String = publicKey) -> Bool {
        let fields = token.components(separatedBy: ".")
        guard fields.count == 3, fields[0] == prefix, fields[1].count == 64,
              fields[1].allSatisfy({ $0.isHexDigit }),
              let bytes = Data(base64Encoded: key), bytes.count == 32,
              let verifier = try? Curve25519.Signing.PublicKey(rawRepresentation: bytes),
              let signature = Data(base64Encoded: fields[2]) else { return false }
        return verifier.isValidSignature(signature, for: Data("\(prefix).\(fields[1])".utf8))
    }
}

@MainActor @Observable
final class OrbitaLicense {
    enum Tier: Equatable { case free, supporter, pro }
    static let shared = OrbitaLicense()
    private(set) var purchased = false
    private(set) var supporter = false
    var lifetime: Bool { purchased }
    private(set) var products: [Product] = []
    private(set) var busy = false
    var message = ""
    private let key = "orbita.direct.license.v1"
    private let supporterKey = "orbita.direct.supporter.v1"

    var simulateFree = UserDefaults.standard.bool(forKey: "orbita.debug.simulateFree") {
        didSet { UserDefaults.standard.set(simulateFree, forKey: "orbita.debug.simulateFree"); if simulateFree { simulatePro = false } }
    }
    var simulatePro = UserDefaults.standard.bool(forKey: "orbita.debug.simulatePro") {
        didSet { UserDefaults.standard.set(simulatePro, forKey: "orbita.debug.simulatePro"); if simulatePro { simulateFree = false } }
    }

    var isPro: Bool {
        #if DEBUG
        if simulatePro { return true }
        if simulateFree { return false }
        #endif
        return purchased
    }

    var isSupporter: Bool { supporter && !isPro }

    var tier: Tier {
        if isPro { return .pro }
        if supporter { return .supporter }
        return .free
    }

    /// The supporter theme is included with Pro and in development builds.
    var supporterUnlocked: Bool {
        if isPro || supporter { return true }
        #if DEBUG
        if simulateFree { return false }
        #endif
        #if ORBITA_STORE || ORBITA_DIRECT
        return false
        #else
        return true
        #endif
    }

    var projectLimit: Int {
        #if DEBUG
        if simulateFree { return 1 }
        #endif
        switch tier {
        case .free:
            #if ORBITA_STORE || ORBITA_DIRECT
            return 1
            #else
            return .max
            #endif
        case .supporter: return 3
        case .pro: return .max
        }
    }

    var serverProfileLimit: Int {
        #if DEBUG
        if simulateFree { return 1 }
        #endif
        #if !ORBITA_STORE && !ORBITA_DIRECT
        return .max
        #else
        switch tier {
        case .free: return 1
        case .supporter: return 3
        case .pro: return .max
        }
        #endif
    }

    var localHistoryLimit: Int {
        switch tier {
        case .free: return 0
        case .supporter: return 10
        case .pro: return .max
        }
    }

    var savedWorkspaceLimit: Int {
        switch tier {
        case .free: return 0
        case .supporter: return 1
        case .pro: return .max
        }
    }

    var canAddProject: Bool {
        Workspace.shared.openProjects.count < projectLimit
    }

    func requestUpgrade(for requiredTier: Tier) {
        message = requiredTier == .pro
            ? String(localized: "This feature requires Órbita Pro.")
            : String(localized: "This feature requires Collaborator or Pro.")
        Workspace.shared.licenseRequest += 1
    }

    /// Unbranded development builds keep all features available for testing.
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
        #if ORBITA_STORE
        Task { for await result in StoreKit.Transaction.updates { await accept(result) } }
        Task { await refresh() }
        #else
        purchased = ProConfig.acceptedPro(UserDefaults.standard.string(forKey: key) ?? "")
        supporter = ProConfig.acceptedSupporter(UserDefaults.standard.string(forKey: supporterKey) ?? "")
        #endif
    }

    var coffeeAvailable: Bool {
        #if ORBITA_STORE
        true
        #else
        ProConfig.link(ProConfig.coffeeLink) != nil
        #endif
    }

    func buyCoffee(lifetime: Bool = false) {
        #if !ORBITA_STORE
        if let url = ProConfig.link(lifetime ? ProConfig.lifetimeLink : ProConfig.coffeeLink) { NSWorkspace.shared.open(url) }
        #endif
        Workspace.shared.licenseRequest += 1
    }

    #if !ORBITA_STORE
    func activate(_ input: String) {
        let token = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if ProConfig.acceptedPro(token) {
            UserDefaults.standard.set(token, forKey: key)
            purchased = true
            message = String(localized: "Órbita Pro is yours forever.")
        } else if ProConfig.acceptedSupporter(token) {
            UserDefaults.standard.set(token, forKey: supporterKey)
            supporter = true
            message = String(localized: "Supporter unlocked forever. Thank you!")
        } else {
            message = String(localized: "Check your license key.")
        }
    }
    #endif

    #if ORBITA_STORE
    private func refresh() async {
        var ownsPro = false
        var supports = false
        for await entry in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = entry, transaction.revocationDate == nil else { continue }
            if transaction.productID == ProConfig.lifetime { ownsPro = true }
            if ProConfig.supporters.contains(transaction.productID) { supports = true }
        }
        purchased = ownsPro
        supporter = supports
    }

    private func accept(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let transaction) = result else { message = String(localized: "Could not verify the purchase."); return }
        guard ProConfig.coffees.contains(transaction.productID) || ProConfig.supporters.contains(transaction.productID)
                || transaction.productID == ProConfig.lifetime else { return }
        if transaction.productID == ProConfig.lifetime {
            await refresh()
            message = String(localized: "Órbita Pro is yours forever.")
        } else if ProConfig.supporters.contains(transaction.productID) {
            await refresh()
            message = String(localized: "Supporter unlocked forever. Thank you!")
        } else {
            message = String(localized: "Thank you for supporting Órbita!")
        }
        await transaction.finish()
    }

    func load() async {
        guard products.isEmpty, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            products = try await Product.products(for: ProConfig.coffees + ProConfig.supporters + [ProConfig.lifetime])
                .filter { $0.id == ProConfig.lifetime || $0.priceFormatStyle.currencyCode != "EUR" || $0.price >= 2 }
                .sorted { $0.price < $1.price }
            message = products.isEmpty ? String(localized: "Store unavailable.") : ""
        } catch { message = error.localizedDescription }
    }

    func buy(_ product: Product) async {
        guard !busy, !(product.id == ProConfig.lifetime && purchased) else { return }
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
            message = (purchased || supporter) ? String(localized: "Purchase restored.") : String(localized: "No previous Pro or Supporter purchase found.")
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
                Label {
                    Text(verbatim: OrbitaLicense.appName)
                } icon: {
                    Image(systemName: license.isPro ? "checkmark.seal.fill" : "checkmark.seal")
                }
                .font(.title2.bold())
                NoAdsBanner()
                Text(String(localized: "Free forever: editor, split editor, Git, terminal, SQLite and one project with one server."))
            }

            Section {
                Text(String(localized: "Pro includes Collaborator and adds unlimited simultaneous projects and server profiles, plus all future professional tools."))
                if license.purchased {
                    Label(String(localized: "Órbita Pro is yours forever."), systemImage: "infinity").foregroundStyle(.secondary)
                } else {
                    #if ORBITA_STORE
                    ForEach(license.products.filter { $0.id == ProConfig.lifetime }, id: \.id) { product in
                        Button { Task { await license.buy(product) } } label: { Label("\(product.displayName) · \(product.displayPrice)", systemImage: "infinity") }
                    }
                    if license.products.isEmpty { Button(String(localized: "Load store")) { Task { await license.load() } } }
                    Button(String(localized: "Restore purchases")) { Task { await license.restore() } }
                    #else
                    if let url = ProConfig.link(ProConfig.lifetimeLink) {
                        Link(destination: url) { Label(String(localized: "Buy the Lifetime License (€10)"), systemImage: "infinity") }
                    }
                    if ProConfig.testMode {
                        Label(String(localized: "Test mode: payments are simulated and nothing is charged."), systemImage: "testtube.2").font(.caption).foregroundStyle(.orange)
                    }
                    SecureField(String(localized: "Pro or Supporter key"), text: $token)
                    Button(String(localized: "Activate license")) { license.activate(token); token = "" }.disabled(token.isEmpty)
                    Text(String(localized: "After buying Pro or unlocking Supporter you’ll get a key. Paste it here to activate it forever.")).font(.caption).foregroundStyle(.secondary)
                    #if !ORBITA_DIRECT
                    if license.unlocked { Text(String(localized: "All features are free during launch. You will never be charged automatically.")).foregroundStyle(.secondary) }
                    #endif
                    #endif
                }
                if license.busy { ProgressView().controlSize(.small) }
                if !license.message.isEmpty { Text(license.message).textSelection(.enabled) }
            } header: { Text(verbatim: "Órbita Pro") }.disabled(license.busy)

            Section {
                Text(String(localized: "Collaborator unlocks up to 3 simultaneous projects, 3 server profiles, 4 exclusive themes, the theme creator, preference transfer and upload on save forever.")).foregroundStyle(.secondary)
                Text(String(localized: "From €3. A €2 coffee remains a simple optional tip and does not unlock a level."))
                    .font(.caption).foregroundStyle(.secondary)
                if license.isSupporter { SupporterBadge() }
                #if ORBITA_STORE
                ForEach(license.products.filter { ProConfig.coffees.contains($0.id) || ProConfig.supporters.contains($0.id) }, id: \.id) { product in
                    Button { Task { await license.buy(product) } } label: { Label("\(product.displayName) · \(product.displayPrice)", systemImage: "cup.and.saucer") }
                }
                #else
                if let url = ProConfig.link(ProConfig.coffeeLink) {
                    Link(destination: url) { Label(String(localized: "Become a Collaborator (from €3)"), systemImage: "heart") }
                }
                #endif
            } header: { Text(String(localized: "Collaborator")) }

            #if DEBUG
            Section {
                Toggle(String(localized: "Simulate Órbita Free"), isOn: Binding(get: { license.simulateFree }, set: { license.simulateFree = $0 }))
                Toggle(String(localized: "Simulate Órbita Pro"), isOn: Binding(get: { license.simulatePro }, set: { license.simulatePro = $0 }))
                Text(String(localized: "Only in builds run from Xcode. Lets you test the Free and Pro experiences.")).font(.caption).foregroundStyle(.secondary)
            } header: { Text(String(localized: "Testing")) }
            #endif
        }
        .formStyle(.grouped)
        #if ORBITA_STORE
        .task { await license.load() }
        #endif
    }
}

struct NoAdsBanner: View {
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "hand.raised.fill").font(.title3).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "No ads. Ever.")).font(.headline)
                Text(String(localized: "Neither in the free version nor in Pro. Órbita will never show ads or sell your data.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(.tint.opacity(0.08)))
    }
}

struct ProBadge: View {
    var body: some View {
        Label { Text(verbatim: "Pro") } icon: { Image(systemName: "lock.fill") }
            .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 7).padding(.vertical, 2)
            .background(Capsule().fill(.quaternary)).help(String(localized: "Requires Órbita Pro"))
    }
}

struct SupporterBadge: View {
    var body: some View {
        Label(String(localized: "Supporter"), systemImage: "heart.fill")
            .font(.caption.weight(.semibold)).foregroundStyle(.purple)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(.purple.opacity(0.12)))
    }
}

struct UpgradeBadge: View {
    let tier: OrbitaLicense.Tier
    var body: some View {
        Label {
            Text(verbatim: tier == .pro ? "Pro" : String(localized: "Collaborator"))
        } icon: {
            Image(systemName: tier == .pro ? "lock.fill" : "heart.fill")
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(tier == .pro ? Color.secondary : Color.purple)
        .padding(.horizontal, 7).padding(.vertical, 2)
        .background(Capsule().fill(tier == .pro ? Color.secondary.opacity(0.12) : Color.purple.opacity(0.12)))
    }
}

struct UpgradeHint: View {
    let tier: OrbitaLicense.Tier
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button { openWindow(id: "license") } label: { UpgradeBadge(tier: tier) }.buttonStyle(.plain)
    }
}

struct ProHint: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View { Button { openWindow(id: "license") } label: { ProBadge() }.buttonStyle(.plain) }
}

struct ProSectionHeader: View {
    let title: String
    var body: some View { HStack(spacing: 6) { Text(title); if !OrbitaLicense.shared.unlocked { ProHint() } } }
}
