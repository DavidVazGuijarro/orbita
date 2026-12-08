import Foundation
import AppKit

/// Traduce un texto ya construido (la clave del catálogo es el propio texto en inglés).
/// Para textos con valores variables se usa String(localized:) en el sitio donde se escriben.
func tr(_ english: String) -> String {
    Bundle.main.localizedString(forKey: english, value: english, table: nil)
}

/// Idioma de la interfaz. «Sistema» sigue el idioma del Mac.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case spanish = "es"
    case english = "en"

    var id: String { rawValue }

    private static let key = "AppleLanguages"

    var title: String {
        switch self {
        case .system: return String(localized: "Same as system")
        case .spanish: return "Español"
        case .english: return "English"
        }
    }

    /// Idioma elegido en Órbita (no el del sistema).
    static var current: AppLanguage {
        guard let languages = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?[key] as? [String],
              let first = languages.first else { return .system }
        if first.hasPrefix("en") { return .english }
        if first.hasPrefix("es") { return .spanish }
        return .system
    }

    /// Guarda el idioma; se aplica al volver a abrir Órbita.
    func apply() {
        if self == .system {
            UserDefaults.standard.removeObject(forKey: Self.key)
        } else {
            UserDefaults.standard.set([rawValue], forKey: Self.key)
        }
    }

    /// Pregunta si se reinicia Órbita para aplicar el idioma.
    @MainActor
    static func offerRelaunch() {
        let alert = NSAlert()
        alert.messageText = String(localized: "The language will change when you reopen Órbita")
        alert.informativeText = String(localized: "Do you want to restart Órbita now? You’ll be asked to save any pending changes.")
        alert.addButton(withTitle: String(localized: "Restart"))
        alert.addButton(withTitle: String(localized: "Later"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let path = Bundle.main.bundleURL.path(percentEncoded: false)
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Espera a que Órbita se cierre y la vuelve a abrir (al cerrar se piden los cambios pendientes;
        // si se cancela, «open» solo trae al frente la Órbita que sigue abierta).
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }
}
