import SwiftUI

#if !ORBITA_STORE
/// Reseña de quien ha recibido una licencia gratuita. Va ligada al canje (clave de licencia y, por tanto, correo y Mac).
/// Los textos del formulario llegan del servidor en el idioma de la app, los mismos que en la web.
@MainActor
enum GiftReviewAPI {
    private static let endpoint = "https://davidvazguijarro.es/proyectos/orbita/resena.php"

    struct Loaded {
        var rating = 0, title = "", body = "", name = ""
        var labels: [String: String] = [:]
    }

    private static func url() -> URL? { URL(string: endpoint + "?lang=" + AppLanguage.webCode) }

    static func load(license: String) async -> (Loaded?, String) {
        let offline = String(localized: "Could not reach the server. Try again later.")
        guard var parts = URLComponents(string: endpoint) else { return (nil, offline) }
        parts.queryItems = [URLQueryItem(name: "json", value: "1"), URLQueryItem(name: "lang", value: AppLanguage.webCode),
                            URLQueryItem(name: "license", value: license)]
        guard let url = parts.url, let json = await fetch(URLRequest(url: url)) else { return (nil, offline) }
        guard json["ok"] as? Bool == true else { return (nil, (json["message"] as? String) ?? offline) }
        var loaded = Loaded()
        if let r = json["review"] as? [String: Any] {
            loaded.rating = r["rating"] as? Int ?? 0
            loaded.title = r["title"] as? String ?? ""
            loaded.body = r["body"] as? String ?? ""
            loaded.name = r["name"] as? String ?? ""
        }
        loaded.labels = (json["labels"] as? [String: String]) ?? [:]
        return (loaded, "")
    }

    /// Devuelve (guardada, mensaje del servidor).
    static func send(license: String, rating: Int, title: String, body: String, name: String) async -> (Bool, String) {
        let offline = String(localized: "Could not reach the server. Try again later.")
        guard let url = url() else { return (false, offline) }
        var form = URLComponents()
        form.queryItems = [URLQueryItem(name: "json", value: "1"), URLQueryItem(name: "license", value: license),
                           URLQueryItem(name: "rating", value: String(rating)), URLQueryItem(name: "title", value: title),
                           URLQueryItem(name: "body", value: body), URLQueryItem(name: "name", value: name)]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = form.percentEncodedQuery?.data(using: .utf8)
        guard let json = await fetch(request) else { return (false, offline) }
        return (json["ok"] as? Bool == true, (json["message"] as? String) ?? offline)
    }

    private static func fetch(_ request: URLRequest) async -> [String: Any]? {
        var request = request
        request.timeoutInterval = 20
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}

struct GiftReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var loading = true
    @State private var labels: [String: String] = [:]
    @State private var rating = 0
    @State private var title = ""
    @State private var text = ""
    @State private var name = ""
    @State private var busy = false
    @State private var message = ""
    @State private var saved = false

    private func label(_ key: String) -> String { labels[key] ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if loading {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            } else if labels.isEmpty {
                Text(message).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 120)
            } else {
                Text(label("v_h1")).font(.title2.bold())
                Text(label("v_intro")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 4) {
                    Text(label("v_rating")).padding(.trailing, 6)
                    ForEach(1...5, id: \.self) { n in
                        Button { rating = n } label: { Image(systemName: n <= rating ? "star.fill" : "star").font(.title2).foregroundStyle(n <= rating ? Color.yellow : Color.secondary) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(n)")
                    }
                }
                TextField(label("v_title"), text: $title).textFieldStyle(.roundedBorder)
                VStack(alignment: .leading, spacing: 4) {
                    Text(label("v_text")).font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $text)
                        .font(.body)
                        .frame(minHeight: 120)
                        .padding(4)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.4)))
                }
                VStack(alignment: .leading, spacing: 4) {
                    TextField(label("v_name"), text: $name).textFieldStyle(.roundedBorder)
                    Text(label("v_name_hint")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if !message.isEmpty {
                    Text(message).font(.callout).foregroundStyle(saved ? Color.green : Color.red).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Spacer()
                Button(String(localized: saved ? "Close" : "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                if !labels.isEmpty && !saved {
                    Button(label("v_send")) { send() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(busy || rating == 0 || title.trimmingCharacters(in: .whitespaces).isEmpty || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(20)
        .frame(width: 460)
        .task { await load() }
    }

    private func load() async {
        guard let token = OrbitaLicense.shared.giftToken else { loading = false; message = String(localized: "Could not reach the server. Try again later."); return }
        let (loaded, error) = await GiftReviewAPI.load(license: token)
        loading = false
        guard let loaded else { message = error; return }
        labels = loaded.labels; rating = loaded.rating; title = loaded.title; text = loaded.body; name = loaded.name
    }

    private func send() {
        guard let token = OrbitaLicense.shared.giftToken else { return }
        busy = true; message = ""
        Task {
            let (ok, reply) = await GiftReviewAPI.send(license: token, rating: rating, title: title, body: text, name: name)
            busy = false; saved = ok; message = reply
        }
    }
}
#endif
