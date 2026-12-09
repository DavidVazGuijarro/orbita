import SwiftUI
import AppKit
import CryptoKit
import StoreKit

#if ORBITA_STORE && ORBITA_DIRECT
#error("Choose one distribution channel")
#endif

/// Free remains useful forever. Collaborator is a one-time donation (from €3). Pro is a one-time purchase (€12.99)
/// or stays active while a monthly contribution is active (direct channel only).
enum ProConfig {
    static let legacyCoffees = ["es.davidvazguijarro.orbita.coffee2"]
    static let supporters = ["es.davidvazguijarro.orbita.supporter3"]
    static let lifetime = "es.davidvazguijarro.orbita.pro"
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
    static let testMode = false
    #else
    static let testMode = true
    #endif
    static var coffeeLink: String {
        let language = Bundle.main.preferredLocalizations.first?.hasPrefix("es") == true ? "es" : "en"
        return "https://davidvazguijarro.es/proyectos/orbita/cafe.php?lang=" + language + (testMode ? "&prueba=1" : "")
    }
    static func monthlySupportURL() -> URL? {
        link(coffeeLink + "&monthly=1#monthly")
    }
    static var lifetimeLink: String { coffeeLink + "#vida" }
    /// Endpoint where the app renews a monthly Pro lease.
    static let leaseURL = URL(string: "https://davidvazguijarro.es/proyectos/orbita/cafe.php")!

    static func link(_ value: String) -> URL? {
        guard let url = URL(string: value), url.scheme == "https", !url.path.isEmpty else { return nil }
        // Host anterior (versiones ya instaladas) y ubicación actual dentro de davidvazguijarro.es.
        if url.host == "orbita.davidvazguijarro.es" { return url }
        if url.host == "davidvazguijarro.es", url.path.hasPrefix("/proyectos/orbita/") { return url }
        return nil
    }

    static func acceptedPro(_ token: String) -> Bool {
        accepted(token, prefix: "ORB1")
    }

    static func acceptedSupporter(_ token: String) -> Bool {
        accepted(token, prefix: "ORBS")
    }

    static func accepted(_ token: String, prefix: String) -> Bool {
        if valid(token, prefix: prefix) { return true }
        guard testMode else { return false }
        #if DEBUG && !ORBITA_STORE && !ORBITA_DIRECT
        if let localTestPublicKey, valid(token, prefix: prefix, key: localTestPublicKey) { return true }
        #endif
        return valid(token, prefix: prefix, key: testPublicKey)
    }

    /// Public keys that may have signed a message for the given mode (live keys, or test keys in test builds).
    private static func verifiers(live: Bool) -> [String] {
        if live { return [publicKey] }
        guard testMode else { return [] }
        var keys = [testPublicKey]
        #if DEBUG && !ORBITA_STORE && !ORBITA_DIRECT
        if let localTestPublicKey { keys.insert(localTestPublicKey, at: 0) }
        #endif
        return keys
    }

    private static func verify(_ signature: String, for message: String, live: Bool) -> Bool {
        guard let signature = Data(base64Encoded: signature) else { return false }
        return verifiers(live: live).contains { key in
            guard let bytes = Data(base64Encoded: key), bytes.count == 32,
                  let verifier = try? Curve25519.Signing.PublicKey(rawRepresentation: bytes) else { return false }
            return verifier.isValidSignature(signature, for: Data(message.utf8))
        }
    }

    /// Splits `<l|t>_<subscription id>` and returns whether it is a live subscription, plus its id.
    private static func subscriptionField(_ field: String) -> (live: Bool, id: String)? {
        let parts = field.components(separatedBy: "_")
        guard parts.count >= 3, parts[0] == "l" || parts[0] == "t", parts[1] == "sub",
              (6...100).contains(parts[2...].joined().count),
              field.dropFirst(2).allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else { return nil }
        return (parts[0] == "l", String(field.dropFirst(2)))
    }

    /// Validates ORBM.<l|t>_<subscription id>.<Ed25519 signature>; returns the subscription id.
    static func subscriptionID(_ token: String) -> String? {
        let fields = token.components(separatedBy: ".")
        guard fields.count == 3, fields[0] == "ORBM", let sub = subscriptionField(fields[1]),
              verify(fields[2], for: "ORBM.\(fields[1])", live: sub.live) else { return nil }
        return sub.id
    }

    /// Validates a lease `ORBL.<l|t>_<subscription id>.<until>` signed by the server and still in force.
    static func leaseValid(token: String, until: Int, signature: String, now: Date = Date()) -> Bool {
        let fields = token.components(separatedBy: ".")
        guard fields.count == 3, fields[0] == "ORBM", let sub = subscriptionField(fields[1]),
              Double(until) > now.timeIntervalSince1970 else { return false }
        return verify(signature, for: "ORBL.\(fields[1]).\(until)", live: sub.live)
    }

    /// Validates ORB1/ORBS.<payment hash>.<Ed25519 signature>. These keys do not expire.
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
    /// Pro granted by an active monthly contribution (valid until the lease expires).
    private(set) var leased = false
    var lifetime: Bool { purchased }
    private(set) var products: [Product] = []
    private(set) var busy = false
    var message = ""
    private let key = "orbita.direct.license.v1"
    private let supporterKey = "orbita.direct.supporter.v1"
    private let subscriptionKey = "orbita.direct.subscription.v1"
    private let leaseKey = "orbita.direct.lease.v1"
    private var lastLeaseCheck = Date.distantPast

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
        return purchased || leased
    }

    var isSupporter: Bool { supporter && !isPro }

    var tier: Tier {
        #if DEBUG
        if simulateFree { return .free }
        #endif
        if isPro { return .pro }
        if supporter { return .supporter }
        return .free
    }

    /// The supporter theme is included with Pro and in development builds.
    var supporterUnlocked: Bool {
        #if DEBUG
        if simulateFree { return false }
        #endif
        if tier != .free { return true }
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
        applyStoredLease()
        Task { await refreshLease(force: true) }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in await OrbitaLicense.shared.refreshLease() }
        }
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
        } else if ProConfig.subscriptionID(token) != nil {
            UserDefaults.standard.set(token, forKey: subscriptionKey)
            UserDefaults.standard.removeObject(forKey: leaseKey)
            message = String(localized: "Checking your subscription…")
            Task {
                await refreshLease(force: true)
                if leased { message = String(localized: "Órbita Pro is active with your monthly contribution.") }
                else if message == String(localized: "Checking your subscription…") { message = String(localized: "This subscription is no longer active.") }
            }
        } else if ProConfig.acceptedSupporter(token) {
            UserDefaults.standard.set(token, forKey: supporterKey)
            supporter = true
            message = String(localized: "Supporter unlocked forever. Thank you!")
        } else {
            message = String(localized: "Check your license key.")
        }
    }

    var hasSubscription: Bool { ProConfig.subscriptionID(UserDefaults.standard.string(forKey: subscriptionKey) ?? "") != nil }

    /// Reads the stored lease; it is valid only while its signed end date has not passed.
    private func applyStoredLease() {
        guard let token = UserDefaults.standard.string(forKey: subscriptionKey),
              let lease = UserDefaults.standard.dictionary(forKey: leaseKey),
              let until = lease["until"] as? Int, let signature = lease["sig"] as? String else { leased = false; return }
        leased = ProConfig.leaseValid(token: token, until: until, signature: signature)
    }

    /// Renews the monthly lease. Only an explicit "inactive" answer from the server removes it;
    /// without a connection the current lease keeps working until its end date.
    func refreshLease(force: Bool = false) async {
        guard let token = UserDefaults.standard.string(forKey: subscriptionKey), ProConfig.subscriptionID(token) != nil else { return }
        guard force || Date().timeIntervalSince(lastLeaseCheck) > 6 * 3600 else { return }
        lastLeaseCheck = Date()
        var form = CharacterSet.alphanumerics; form.insert(charactersIn: "-._~")
        var request = URLRequest(url: ProConfig.leaseURL, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(("check=1&key=" + (token.addingPercentEncoding(withAllowedCharacters: form) ?? "")).utf8)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { applyStoredLease(); return }
        if json["active"] as? Bool == true, let until = json["until"] as? Int, let sig = json["sig"] as? String,
           ProConfig.leaseValid(token: token, until: until, signature: sig) {
            UserDefaults.standard.set(["until": until, "sig": sig], forKey: leaseKey)
        } else if json["active"] as? Bool == false {
            UserDefaults.standard.removeObject(forKey: leaseKey)
        }
        applyStoredLease()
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
        guard ProConfig.legacyCoffees.contains(transaction.productID) || ProConfig.supporters.contains(transaction.productID)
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
            products = try await Product.products(for: ProConfig.supporters + [ProConfig.lifetime])
                .filter { $0.id == ProConfig.lifetime || $0.priceFormatStyle.currencyCode != "EUR" || $0.price >= 3 }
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
            message = (purchased || supporter) ? String(localized: "Purchase restored.") : String(localized: "No previous license purchase found.")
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
                if license.tier == .free {
                    Text(String(localized: "Free forever: editor, split editor, Git, terminal, SQLite and one project with one server."))
                }
            }

            Section {
                Text(String(localized: "Local history, project tasks, unlimited projects and profiles, snippets and project templates."))
                if license.isPro {
                    if license.purchased || license.simulatePro {
                        Label(String(localized: "Órbita Pro is yours forever."), systemImage: "infinity").foregroundStyle(.secondary)
                    } else {
                        Label(String(localized: "Órbita Pro is active with your monthly contribution."), systemImage: "heart").foregroundStyle(.secondary)
                    }
                } else {
                    #if ORBITA_STORE
                    ForEach(license.products.filter { $0.id == ProConfig.lifetime }, id: \.id) { product in
                        Button { Task { await license.buy(product) } } label: { Label("\(product.displayName) · \(product.displayPrice)", systemImage: "infinity") }
                    }
                    if license.products.isEmpty { Button(String(localized: "Load store")) { Task { await license.load() } } }
                    Button(String(localized: "Restore purchases")) { Task { await license.restore() } }
                    #else
                    if let url = ProConfig.link(ProConfig.lifetimeLink) {
                        Link(destination: url) { Label(String(localized: "Buy Órbita Pro (€12.99)"), systemImage: "infinity") }
                    }
                    if let url = ProConfig.monthlySupportURL() {
                        Link(destination: url) { Label(String(localized: "Pro with monthly support (from €3/month)"), systemImage: "heart") }
                    }
                    if ProConfig.testMode {
                        Label(String(localized: "Test mode: payments are simulated and nothing is charged."), systemImage: "testtube.2").font(.caption).foregroundStyle(.orange)
                    }
                    SecureField(String(localized: "Pro, monthly or Collaborator key"), text: $token)
                    Button(String(localized: "Activate license")) { license.activate(token); token = "" }.disabled(token.isEmpty)
                    Text(String(localized: "Paste your web license to activate it. Monthly keys are checked online from time to time.")).font(.caption).foregroundStyle(.secondary)
                    if license.hasSubscription {
                        Text(String(localized: "Your monthly contribution is not active. If you cancelled it, Órbita is back to your other license.")).font(.caption).foregroundStyle(.secondary)
                    }
                    #if !ORBITA_DIRECT
                    if license.unlocked { Text(String(localized: "All features are free during launch. You will never be charged automatically.")).foregroundStyle(.secondary) }
                    #endif
                    #endif
                }
                if license.busy { ProgressView().controlSize(.small) }
                if !license.message.isEmpty { Text(license.message).textSelection(.enabled) }
            } header: { Text(verbatim: "Órbita Pro") }.disabled(license.busy)

            if license.tier == .free {
                Section {
                    Text(String(localized: "Collaborator unlocks up to 3 simultaneous projects, 3 server profiles, 4 exclusive themes, the theme creator, preference transfer and upload on save forever.")).foregroundStyle(.secondary)
                    Text(String(localized: "From €3, paid once."))
                        .font(.caption).foregroundStyle(.secondary)
                    #if ORBITA_STORE
                    ForEach(license.products.filter { ProConfig.supporters.contains($0.id) }, id: \.id) { product in
                        Button { Task { await license.buy(product) } } label: { Label("\(product.displayName) · \(product.displayPrice)", systemImage: "cup.and.saucer") }
                    }
                    #else
                    if let url = ProConfig.link(ProConfig.coffeeLink + "#colaborador") {
                        Link(destination: url) { Label(String(localized: "Become a Collaborator (from €3)"), systemImage: "heart") }
                    }
                    #endif
                } header: { Text(String(localized: "Collaborator")) }
            }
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
