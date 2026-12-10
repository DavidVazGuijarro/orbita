import SwiftUI
import AppKit

/// Archivo abierto desde el servidor: de dónde viene, para guardarlo de vuelta.
struct RemoteInfo {
    let profile: DeployProfile
    let relativePath: String
}

/// Pestañas fijadas, reordenables y reabrir cerradas; archivos remotos.
extension Workspace {
    /// Vuelve a leer del disco un archivo abierto (por ejemplo, tras descartar sus cambios con git).
    func reloadIfOpen(_ url: URL) {
        let path = url.standardizedFileURL.path(percentEncoded: false)
        documents.first { $0.url?.standardizedFileURL.path(percentEncoded: false) == path }?.reloadFromDiskIfChanged()
    }

    // MARK: - Pestañas

    func isPinned(_ document: EditorDocument) -> Bool {
        guard let path = document.url?.path(percentEncoded: false) else { return false }
        return pinnedPaths.contains(path)
    }

    /// Orden en que se dibujan las pestañas: primero las fijadas.
    var tabs: [EditorDocument] {
        documents.filter(isPinned) + documents.filter { !isPinned($0) }
    }

    func togglePin(_ document: EditorDocument) {
        guard let path = document.url?.path(percentEncoded: false) else { return }
        if pinnedPaths.contains(path) { pinnedPaths.remove(path) } else { pinnedPaths.insert(path) }
        UserDefaults.standard.set(Array(pinnedPaths), forKey: "orbita.pinnedTabs")
    }

    /// Arrastrar una pestaña sobre otra del mismo tipo (fijada con fijada) la coloca en su sitio.
    func moveTab(_ draggedID: String, onto target: EditorDocument) {
        guard let id = UUID(uuidString: draggedID),
              let from = documents.firstIndex(where: { $0.id == id }),
              let to = documents.firstIndex(where: { $0.id == target.id }), from != to,
              isPinned(documents[from]) == isPinned(target) else { return }
        let moved = documents.remove(at: from)
        guard let destination = documents.firstIndex(where: { $0.id == target.id }) else { documents.insert(moved, at: from); return }
        documents.insert(moved, at: from < to ? destination + 1 : destination)
    }

    func reopenClosedTab() {
        while let url = closedTabs.popLast() {
            if documents.contains(where: { $0.url?.standardizedFileURL == url.standardizedFileURL }) { continue }
            guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { continue }
            openFile(url)
            return
        }
        NSSound.beep()
    }

    // MARK: - Archivos remotos

    private var remoteCacheFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("Orbita/Remote", isDirectory: true)
    }

    func isRemote(_ document: EditorDocument) -> Bool { remoteDocuments[document.id] != nil }

    /// Descarga un archivo del servidor y lo abre; al guardarlo se sube de nuevo.
    func openRemoteFile(relativePath: String) {
        guard let profile = deployProfile, profile.isComplete else {
            showDeploySettings = true
            return
        }
        let name = (relativePath as NSString).lastPathComponent
        guard !name.isEmpty, name != ".", name != ".." else { return }
        // Cada archivo remoto tiene su propia carpeta local (por servidor y ruta), así que no se mezclan ni se salen de ella.
        let key = "\(profile.kind.rawValue)://\(profile.user)@\(profile.host):\(profile.port)\(profile.remotePath)/\(relativePath)"
        let folderName = key.utf8.reduce(UInt64(5381)) { ($0 &* 33) &+ UInt64($1) }
        let folder = remoteCacheFolder.appendingPathComponent(String(folderName, radix: 16), isDirectory: true)
        let local = folder.appendingPathComponent(name)

        if let open = documents.first(where: { $0.url?.standardizedFileURL == local.standardizedFileURL }) {
            select(open)
            return
        }
        showStatus(String(localized: "Downloading “\(name)” from \(profile.host)…"), seconds: 120)
        Task { @MainActor in
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if let error = await Deploy.downloadRemote(profile: profile, relativePath: relativePath, to: local) {
                statusMessage = nil
                showMessage(String(localized: "Couldn’t open “\(name)”"), detail: error)
                return
            }
            statusMessage = nil
            openFile(local)
            if let document = documents.first(where: { $0.url?.standardizedFileURL == local.standardizedFileURL }) {
                remoteDocuments[document.id] = RemoteInfo(profile: profile, relativePath: relativePath)
            }
        }
    }

    /// Al guardar un documento remoto, lo sube a su sitio en el servidor.
    func uploadIfRemote(_ document: EditorDocument) {
        guard let remote = remoteDocuments[document.id], let local = document.url else { return }
        showStatus(String(localized: "Uploading “\(local.lastPathComponent)” to \(remote.profile.host)…"), seconds: 120)
        Task { @MainActor in
            if let error = await Deploy.uploadRemote(profile: remote.profile, local: local, relativePath: remote.relativePath) {
                statusMessage = nil
                showMessage(String(localized: "Couldn’t upload “\(local.lastPathComponent)”"), detail: error)
            } else {
                showStatus(String(localized: "Uploaded to \(remote.profile.host)"))
            }
        }
    }
}
