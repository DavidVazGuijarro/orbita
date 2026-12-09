import Foundation

/// Consulta a la web de Órbita datos que cambian sin publicar una versión nueva de la app.
enum WebStatus {
    /// Enlace a ZarpaFTP (en el idioma de la app) solo cuando ya está a la venta; si no, nil.
    static func zarpaURL() async -> URL? {
        guard var parts = URLComponents(string: "https://davidvazguijarro.es/proyectos/orbita/campana.php") else { return nil }
        parts.queryItems = [URLQueryItem(name: "lang", value: AppLanguage.webCode)]
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["zarpa"] as? Bool == true,
              let text = json["zarpa_url"] as? String, let link = URL(string: text),
              link.scheme == "https", link.host == "davidvazguijarro.es",
              link.path.hasPrefix("/proyectos/zarpaftp/") else { return nil }
        return link
    }
}
