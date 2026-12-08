import Foundation
import AppKit

/// Traduce un texto ya escrito en español (la clave del catálogo es el propio texto).
/// Para textos con valores variables se usa String(localized:) en el sitio donde se escriben.
func tr(_ spanish: String) -> String {
    Bundle.main.localizedString(forKey: spanish, value: spanish, table: nil)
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
        case .system: return String(localized: "Igual que el sistema")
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
        alert.messageText = String(localized: "El idioma cambiará al volver a abrir Órbita")
        alert.informativeText = String(localized: "¿Quieres reiniciar Órbita ahora? Se te pedirá guardar los cambios pendientes.")
        alert.addButton(withTitle: String(localized: "Reiniciar"))
        alert.addButton(withTitle: String(localized: "Más tarde"))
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
