import SwiftUI
import Observation

struct ChangelogRelease: Identifiable {
    let version: String
    let date: String
    /// Categoría (added, improved, fixed, removed) → líneas.
    let changes: [String: [String]]
    var id: String { version }
}

/// Historial de versiones (añadido, mejorado, corregido, eliminado) que publica la web de Órbita en el idioma de la app.
/// Se muestra solo tras actualizar y desde Ayuda > Novedades. Solo se envía el idioma y la versión anterior; nunca datos personales.
@MainActor
@Observable
final class Changelog {
    static let shared = Changelog()

    private static let lastRunKey = "orbita.changelog.lastRunVersion"
    static let kinds = ["added", "improved", "fixed", "removed"]

    var releases: [ChangelogRelease] = []
    var isLoading = false
    var failed = false
    /// Se incrementa para pedir a la ventana principal que abra «Novedades» automáticamente.
    var autoShowRequest = 0

    private init() {}

    /// Al iniciar: si la versión instalada es distinta de la última ejecutada, descarga lo nuevo y lo muestra.
    func checkAfterUpdate() {
        let current = UpdateChecker.currentVersion
        let last = UserDefaults.standard.string(forKey: Self.lastRunKey)
        UserDefaults.standard.set(current, forKey: Self.lastRunKey)
        guard let last, last != current else { return }   // instalación nueva: nada que contar
        Task {
            try? await Task.sleep(for: .seconds(3))
            await load(since: last)
            if !releases.isEmpty { autoShowRequest += 1 }
        }
    }

    /// Carga las versiones posteriores a `since`, o todas si es nil.
    func load(since: String? = nil) async {
        isLoading = true
        failed = false
        defer { isLoading = false }
        var parts = URLComponents(string: "https://davidvazguijarro.es/proyectos/orbita/cambios.php")
        var items = [URLQueryItem(name: "lang", value: AppLanguage.webCode)]
        if let since { items.append(URLQueryItem(name: "since", value: since)) }
        parts?.queryItems = items
        guard let url = parts?.url else { failed = true; return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["releases"] as? [[String: Any]] else { failed = true; return }
        releases = list.compactMap { item in
            guard let version = item["version"] as? String, let raw = item["changes"] as? [String: [String]] else { return nil }
            return ChangelogRelease(version: version, date: item["date"] as? String ?? "", changes: raw)
        }
    }

    static func title(for kind: String) -> String {
        switch kind {
        case "added": return String(localized: "Added")
        case "improved": return String(localized: "Improved")
        case "fixed": return String(localized: "Fixed")
        default: return String(localized: "Removed")
        }
    }

    static func symbol(for kind: String) -> String {
        switch kind {
        case "added": return "plus.circle"
        case "improved": return "arrow.up.circle"
        case "fixed": return "wrench.and.screwdriver"
        default: return "minus.circle"
        }
    }
}

struct ChangelogView: View {
    var changelog = Changelog.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "sparkles").font(.title2).foregroundStyle(Color.accentColor)
                Text("What’s New in Órbita").font(.title2.weight(.semibold))
                Spacer()
            }
            .padding(20)
            Divider()
            if changelog.isLoading && changelog.releases.isEmpty {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if changelog.releases.isEmpty {
                Text(changelog.failed ? "Could not load the release notes. Check your internet connection and try again." : "No release notes yet.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(30)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(changelog.releases) { release in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text("Version \(release.version)").font(.headline)
                                    Text(release.date).font(.caption).foregroundStyle(.secondary)
                                }
                                ForEach(Changelog.kinds, id: \.self) { kind in
                                    if let lines = release.changes[kind], !lines.isEmpty {
                                        Label(Changelog.title(for: kind), systemImage: Changelog.symbol(for: kind))
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                            .padding(.top, 2)
                                        ForEach(lines, id: \.self) { line in
                                            Text("•  \(line)").fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                            }
                            Divider()
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(minWidth: 460, minHeight: 420)
        .task { if changelog.releases.isEmpty { await changelog.load() } }
    }
}
