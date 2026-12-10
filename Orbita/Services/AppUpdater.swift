import Foundation
#if !ORBITA_STORE
import Sparkle

/// Actualización automática (solo instalador directo) con Sparkle: descarga el DMG, comprueba su firma, reemplaza la app y la reabre.
/// Hasta que `SUPublicEDKey` (Info.plist) tenga la clave pública, no se activa y sigue funcionando el aviso de siempre.
@MainActor
final class AppUpdater {
    static let shared = AppUpdater()

    static var isConfigured: Bool {
        let key = (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String) ?? ""
        return !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var controller: SPUStandardUpdaterController?

    private init() {
        guard Self.isConfigured else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        // Sparkle por sí solo comprueba una vez al día; además se mira en cada arranque (en segundo plano: solo avisa si hay una versión nueva).
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            self?.controller?.updater.checkForUpdatesInBackground()
        }
    }

    /// Comprobación manual. Devuelve false si Sparkle no está activo.
    func checkNow() -> Bool {
        guard let controller else { return false }
        controller.checkForUpdates(nil)
        return true
    }
}
#endif
