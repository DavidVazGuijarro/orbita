import SwiftUI
import WebKit

/// Vista previa en vivo: HTML directo desde el disco, PHP a través del servidor integrado.
struct PreviewPanel: View {
    @Bindable var workspace: Workspace
    @State private var currentURL: URL?
    @State private var message: String?
    @State private var reloadToken = 0
    /// HTML de la vista previa de Markdown (si el documento es Markdown).
    @State private var markdownBody: String?
    @State private var markdownBaseURL: URL?

    private var document: EditorDocument? { workspace.selectedDocument }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: markdownBody != nil ? "doc.richtext" : "globe")
                    .foregroundStyle(.secondary)
                Text(markdownBody != nil ? "Markdown · \(document?.displayName ?? "")" : (currentURL?.absoluteString ?? String(localized: "Vista previa")))
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Spacer()
                Button {
                    reloadToken += 1
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Recargar")
                Button {
                    if let currentURL { NSWorkspace.shared.open(currentURL) }
                } label: {
                    Image(systemName: "safari")
                }
                .buttonStyle(.borderless)
                .disabled(currentURL == nil)
                .help("Abrir en el navegador")
                Button {
                    workspace.showPreview = false
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .help("Cerrar vista previa")
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(.bar)
            Divider()

            ZStack {
                WebPreview(
                    url: currentURL,
                    reloadToken: reloadToken + workspace.previewReloadToken,
                    markdownBody: markdownBody,
                    markdownBaseURL: markdownBaseURL
                )
                if let message {
                    VStack(spacing: 10) {
                        Image(systemName: "eye.slash")
                            .font(.system(size: 28))
                            .foregroundStyle(.tertiary)
                        Text(message)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .windowBackgroundColor))
                }
            }
        }
        .task(id: document?.url) {
            await resolveURL()
        }
        .task(id: MarkdownKey(id: document?.id, version: document?.editVersion ?? 0, language: document?.language)) {
            await renderMarkdown()
        }
    }

    private struct MarkdownKey: Equatable {
        let id: EditorDocument.ID?
        let version: Int
        let language: Language?
    }

    private var isMarkdown: Bool {
        guard let document else { return false }
        if let ext = document.url?.pathExtension.lowercased(), ["md", "markdown", "mdown", "mkd"].contains(ext) { return true }
        return document.language == .markdown
    }

    /// Markdown en vivo: se vuelve a generar al escribir (con una pequeña pausa).
    private func renderMarkdown() async {
        guard let document, isMarkdown, document.unsupportedReason == nil else {
            if markdownBody != nil { markdownBody = nil }
            return
        }
        if markdownBody != nil {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
        }
        let text = document.currentText()
        let base = document.url?.deletingLastPathComponent()
        let html = await Task.detached(priority: .userInitiated) {
            MarkdownRenderer.render(text, baseURL: base)
        }.value
        guard !Task.isCancelled else { return }
        markdownBaseURL = base
        markdownBody = html
        message = nil
    }

    private func resolveURL() async {
        if isMarkdown {
            currentURL = nil
            message = nil
            return
        }
        guard let url = document?.url else {
            currentURL = nil
            message = String(localized: "Guarda el archivo para verlo aquí.")
            return
        }
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "html", "htm", "svg", "xhtml":
            message = nil
            currentURL = url
        case "php", "phtml":
            let root = workspace.rootURL ?? url.deletingLastPathComponent()
            guard Shell.which("php") != nil else {
                currentURL = nil
                message = String(localized: "Para ver archivos PHP hace falta tener PHP instalado (por ejemplo, «brew install php»).")
                return
            }
            message = nil
            if await PHPServer.shared.start(root: root) != nil {
                currentURL = PHPServer.shared.url(for: url)
                if currentURL == nil {
                    message = String(localized: "El archivo está fuera de la carpeta del proyecto.")
                }
            } else {
                message = String(localized: "No se ha podido arrancar el servidor PHP.")
            }
        default:
            currentURL = nil
            message = ImageFileView.isImage(url) ? nil : String(localized: "La vista previa funciona con archivos HTML, PHP, Markdown e imágenes.")
            if ImageFileView.isImage(url) { currentURL = url }
        }
    }
}

private struct WebPreview: NSViewRepresentable {
    let url: URL?
    let reloadToken: Int
    var markdownBody: String?
    var markdownBaseURL: URL?

    final class Coordinator {
        var loadedURL: URL?
        var loadedToken = 0
        var loadedMarkdown: String?
        var showsMarkdownPage = false
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.preferences.setValue(true, forKey: "developerExtrasEnabled")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        if let markdownBody {
            let forceReload = coordinator.loadedToken != reloadToken
            coordinator.loadedToken = reloadToken
            coordinator.loadedURL = nil
            guard markdownBody != coordinator.loadedMarkdown || forceReload else { return }
            coordinator.loadedMarkdown = markdownBody
            if coordinator.showsMarkdownPage && !forceReload {
                // Cambia solo el contenido para conservar la posición de desplazamiento.
                if let data = try? JSONEncoder().encode(markdownBody), let json = String(data: data, encoding: .utf8) {
                    webView.evaluateJavaScript("document.querySelector('article').innerHTML = \(json);", completionHandler: nil)
                }
            } else {
                coordinator.showsMarkdownPage = true
                let page = MarkdownRenderer.page(markdown: "", baseURL: nil, title: "Markdown")
                    .replacingOccurrences(of: "<article class=\"markdown\"></article>", with: "<article class=\"markdown\">\(markdownBody)</article>")
                webView.loadHTMLString(page, baseURL: markdownBaseURL)
            }
            return
        }
        coordinator.showsMarkdownPage = false
        coordinator.loadedMarkdown = nil
        guard let url else { return }
        if coordinator.loadedURL != url {
            coordinator.loadedURL = url
            coordinator.loadedToken = reloadToken
            load(url, in: webView)
        } else if coordinator.loadedToken != reloadToken {
            coordinator.loadedToken = reloadToken
            if url.isFileURL { load(url, in: webView) } else { webView.reloadFromOrigin() }
        }
    }

    private func load(_ url: URL, in webView: WKWebView) {
        if url.isFileURL {
            let directory = url.deletingLastPathComponent()
            webView.loadFileURL(url, allowingReadAccessTo: Workspace.shared.rootURL ?? directory)
        } else {
            webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        }
    }
}
