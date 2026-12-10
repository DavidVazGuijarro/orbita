import SwiftUI
import AppKit

/// Versión nueva detectada (la muestra la barra de estado hasta que se instale).
@MainActor @Observable
final class UpdateStatus {
    static let shared = UpdateStatus()
    var availableVersion: String?
}

/// Avisa de versiones nuevas. Instalador directo: consulta la web de Órbita. Mac App Store: consulta a Apple (iTunes Lookup).
/// Solo se envía el idioma de la app (o el identificador del paquete a Apple); nunca datos personales.
@MainActor
enum UpdateChecker {
    private static let lastCheckKey = "orbita.update.lastCheck"
    private static let skippedKey = "orbita.update.skipped"
    private static let appName = "Órbita"

    private struct Release { let version: String; let build: Int; let url: URL }
    private enum Outcome { case newer(Release), upToDate, failed }

    static var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0" }
    private static var currentBuild: Int { Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0 }

    /// Al iniciar: como mucho una vez al día y sin repetir una versión que el usuario ha omitido.
    static func checkInBackground() {
        #if !ORBITA_STORE
        // Con Sparkle activo, él se ocupa de comprobar y de instalar.
        if AppUpdater.isConfigured { _ = AppUpdater.shared; return }
        #endif
        let last = UserDefaults.standard.double(forKey: lastCheckKey)
        guard Date().timeIntervalSince1970 - last > 86_400 else { return }
        Task {
            try? await Task.sleep(for: .seconds(6))
            await run(manual: false)
        }
    }

    /// Menú «Buscar actualizaciones…».
    static func checkManually() {
        #if !ORBITA_STORE
        if AppUpdater.shared.checkNow() { return }
        #endif
        Task { await run(manual: true) }
    }

    private static func run(manual: Bool) async {
        let outcome = await fetch()
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastCheckKey)
        switch outcome {
        case .newer(let release):
            if !manual, UserDefaults.standard.string(forKey: skippedKey) == release.version { return }
            UpdateStatus.shared.availableVersion = release.version
            offer(release)
        case .upToDate:
            UpdateStatus.shared.availableVersion = nil
            if manual { inform(String(localized: "\(appName) is up to date"), String(localized: "You have the latest version (\(currentVersion)).")) }
        case .failed:
            if manual { inform(String(localized: "Could not check for updates"), String(localized: "Check your internet connection and try again.")) }
        }
    }

    // MARK: - Consulta

    private static func fetch() async -> Outcome {
        #if ORBITA_STORE
        var parts = URLComponents(string: "https://itunes.apple.com/lookup")
        parts?.queryItems = [URLQueryItem(name: "bundleId", value: Bundle.main.bundleIdentifier ?? ""),
                             URLQueryItem(name: "country", value: (Locale.current.region?.identifier ?? "US").lowercased())]
        guard let url = parts?.url, let json = await loadJSON(url) else { return .failed }
        // Sin resultados: la app todavía no está publicada en esa tienda.
        guard let first = (json["results"] as? [[String: Any]])?.first,
              let version = first["version"] as? String,
              let text = first["trackViewUrl"] as? String, let link = URL(string: text),
              link.scheme == "https", let host = link.host, host.hasSuffix("apple.com") else { return .upToDate }
        return isNewer(version, build: nil) ? .newer(Release(version: version, build: 0, url: link)) : .upToDate
        #else
        var parts = URLComponents(string: "https://davidvazguijarro.es/proyectos/orbita/actualizacion.php")
        parts?.queryItems = [URLQueryItem(name: "lang", value: AppLanguage.webCode)]
        guard let url = parts?.url, let json = await loadJSON(url) else { return .failed }
        guard json["available"] as? Bool == true, let version = json["version"] as? String else { return .upToDate }
        let build = json["build"] as? Int ?? 0
        guard let text = json["page"] as? String, let link = URL(string: text),
              link.scheme == "https", link.host == "davidvazguijarro.es", link.path.hasPrefix("/proyectos/orbita/") else { return .upToDate }
        return isNewer(version, build: build) ? .newer(Release(version: version, build: build, url: link)) : .upToDate
        #endif
    }

    private static func loadJSON(_ url: URL) async -> [String: Any]? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func numbers(_ version: String) -> [Int] {
        var parts = version.split(separator: ".").map { Int($0) ?? 0 }
        while parts.count < 3 { parts.append(0) }
        return parts
    }

    /// Una versión es más nueva si su número es mayor; con el mismo número, si su compilación es mayor (solo instalador directo).
    private static func isNewer(_ remote: String, build: Int?) -> Bool {
        let r = numbers(remote), l = numbers(currentVersion)
        if r != l { return r.lexicographicallyPrecedes(l) == false }
        guard let build else { return false }
        return build > currentBuild
    }

    // MARK: - Avisos

    private static func offer(_ release: Release) {
        let alert = NSAlert()
        alert.messageText = String(localized: "\(appName) \(release.version) is available")
        alert.informativeText = String(localized: "You are using version \(currentVersion).")
        #if ORBITA_STORE
        alert.addButton(withTitle: String(localized: "View in App Store"))
        #else
        alert.addButton(withTitle: String(localized: "Download"))
        #endif
        alert.addButton(withTitle: String(localized: "Later"))
        alert.addButton(withTitle: String(localized: "Skip This Version"))
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn: NSWorkspace.shared.open(release.url)
        case .alertThirdButtonReturn: UserDefaults.standard.set(release.version, forKey: skippedKey)
        default: break
        }
    }

    private static func inform(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
