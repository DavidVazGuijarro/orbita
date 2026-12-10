import AppKit

/// Abre el correo del usuario con un mensaje listo para enviar comentarios o avisar de un fallo.
enum Feedback {
    static let address = "vazguijarro@gmail.com"

    @MainActor
    static func send() {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        #if ORBITA_STORE
        let channel = "Mac App Store"
        #else
        let channel = "Direct"
        #endif
        #if arch(arm64)
        let chip = "Apple Silicon"
        #else
        let chip = "Intel"
        #endif
        let body = """
        \(String(localized: "Tell us what happened or what you’d like to see:"))



        ---
        Órbita \(version) (\(build)) · \(channel)\(OrbitaLicense.shared.isPro ? " · Pro" : "")
        macOS \(ProcessInfo.processInfo.operatingSystemVersionString) · \(chip)
        """
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = address
        parts.queryItems = [
            URLQueryItem(name: "subject", value: "Órbita \(version) – feedback"),
            URLQueryItem(name: "body", value: body)
        ]
        if let url = parts.url { NSWorkspace.shared.open(url) }
    }
}
