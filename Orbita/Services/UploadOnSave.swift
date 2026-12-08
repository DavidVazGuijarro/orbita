import AppKit
import Observation

/// Explicit consent for one document, host and session. Never restored at launch.
@MainActor @Observable
final class UploadOnSave {
    static let shared = UploadOnSave()
    private weak var document: EditorDocument?
    private var target: DeployProfile?
    private var file: URL?
    private var folder: URL?
    private var running = false
    private var again = false
    var active: Bool { document != nil && file != nil }
    func handles(_ doc: EditorDocument) -> Bool { doc === document }

    func stop() {
        document = nil; target = nil; file = nil; folder = nil; again = false
    }

    func toggle(_ workspace: Workspace) {
        if active { stop(); return }
        guard OrbitaLicense.shared.unlocked, let doc = workspace.selectedDocument,
              let url = doc.url, let root = workspace.rootURL,
              let profile = workspace.deployProfile, profile.isComplete,
              profile.kind != .ftp, !profile.allowInsecure, safe(url, root) else {
            workspace.showMessage(proText("Subida al guardar", "Upload on save"),
                detail: proText("Selecciona un archivo del proyecto y configura SFTP o FTPS con verificación.",
                                "Select a project file and configure verified SFTP or FTPS."))
            return
        }
        let dialog = NSAlert()
        dialog.messageText = proText("¿Subir este archivo cada vez que lo guardes?", "Upload this file whenever you save it?")
        dialog.informativeText = url.path + "\n→ " + profile.host + ":" + String(profile.port) + " " + profile.remotePath
            + "\n" + proText("Se sobrescribirá el archivo remoto. Solo durante esta sesión.", "Overwrites the remote file. This session only.")
        dialog.addButton(withTitle: proText("Cancelar", "Cancel"))
        dialog.addButton(withTitle: proText("Activar", "Enable"))
        guard dialog.runModal() == .alertSecondButtonReturn else { return }
        document = doc; target = profile; file = url; folder = root
    }

    private func safe(_ url: URL, _ root: URL) -> Bool {
        let base = root.standardizedFileURL.path + "/"
        let path = url.standardizedFileURL.path
        return path.hasPrefix(base) && !path.dropFirst(base.count).split(separator: "/").contains { $0.hasPrefix(".") }
            && url.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/")
            && !["key", "pem", "p12", "env"].contains(url.pathExtension.lowercased())
    }

    func saved(_ doc: EditorDocument, in workspace: Workspace) {
        guard doc === document else { return }
        guard let url = doc.url, let root = folder, let profile = target,
              url == file, root == workspace.rootURL, profile == workspace.deployProfile,
              OrbitaLicense.shared.unlocked, safe(url, root) else { stop(); return }
        if running { again = true; return }
        running = true
        Task {
            let error = await Deploy.upload(file: url, root: root, profile: profile)
            running = false
            workspace.showStatus(error ?? proText("Subido a ", "Uploaded to ") + profile.host)
            if again, let current = document {
                again = false
                saved(current, in: workspace)
            }
        }
    }
}
