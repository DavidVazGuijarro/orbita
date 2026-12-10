import AppKit
import Foundation

/// Copia de seguridad de los documentos con cambios sin guardar (también los «Sin título»).
/// Si Órbita se cierra de golpe (fallo, apagón), al abrirla de nuevo ofrece recuperarlos.
/// Las copias viven solo en este Mac y se borran al guardar, al cerrar el documento o al salir con normalidad.
@MainActor
final class DocumentRecovery {
    static let shared = DocumentRecovery()

    private struct Draft: Codable {
        var id: String
        var path: String?
        var text: String
        var encoding: UInt
        var saved: Date
    }

    private var timer: Timer?
    private var written: [UUID: Int] = [:]
    private static let maxBytes = 5 * 1024 * 1024

    private var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("Orbita", isDirectory: true).appendingPathComponent("Recovery", isDirectory: true)
    }

    /// Pregunta por los documentos de una sesión que no terminó bien y empieza a guardar copias.
    func start(workspace: Workspace) {
        offerRestore(workspace: workspace)
        timer?.invalidate()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(workspace) }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Salida normal: ya se ha preguntado por todo lo pendiente, no queda nada que recuperar.
    func clearAll() {
        timer?.invalidate()
        try? FileManager.default.removeItem(at: folder)
    }

    private func allDocuments(_ workspace: Workspace) -> [EditorDocument] {
        workspace.documents + workspace.parkedProjects.values.flatMap(\.documents)
    }

    private func tick(_ workspace: Workspace) {
        let dirty = allDocuments(workspace).filter { $0.isDirty && $0.unsupportedReason == nil }
        let keep = Set(dirty.map { $0.id.uuidString })
        let manager = FileManager.default
        for url in (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where url.pathExtension == "json" && !keep.contains(url.deletingPathExtension().lastPathComponent) {
            try? manager.removeItem(at: url)
        }
        written = written.filter { keep.contains($0.key.uuidString) }
        guard !dirty.isEmpty else { return }
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        for document in dirty where written[document.id] != document.editVersion {
            let text = document.currentText()
            guard text.utf8.count <= Self.maxBytes else { continue }
            let draft = Draft(id: document.id.uuidString, path: document.url?.path(percentEncoded: false),
                              text: text, encoding: document.encoding.rawValue, saved: Date())
            guard let data = try? JSONEncoder().encode(draft) else { continue }
            let target = folder.appendingPathComponent(document.id.uuidString + ".json")
            if (try? data.write(to: target, options: .atomic)) != nil {
                try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path(percentEncoded: false))
                written[document.id] = document.editVersion
            }
        }
    }

    private func pendingDrafts() -> [Draft] {
        let manager = FileManager.default
        var drafts: [Draft] = []
        for url in (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url), let draft = try? JSONDecoder().decode(Draft.self, from: data),
                  !draft.text.isEmpty else {
                try? manager.removeItem(at: url)
                continue
            }
            // Si el archivo se guardó después de la copia, o ya es igual que ella, no hay nada que recuperar.
            if let path = draft.path {
                let disk = URL(fileURLWithPath: path)
                let modified = EditorDocument.modificationDate(of: disk)
                if let modified, modified > draft.saved { try? manager.removeItem(at: url); continue }
                if let current = try? String(contentsOf: disk, encoding: String.Encoding(rawValue: draft.encoding)), current == draft.text {
                    try? manager.removeItem(at: url)
                    continue
                }
            }
            drafts.append(draft)
        }
        return drafts.sorted { $0.saved < $1.saved }
    }

    private func offerRestore(workspace: Workspace) {
        let drafts = pendingDrafts()
        guard !drafts.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Recover unsaved changes?")
        alert.informativeText = String(localized: "Órbita didn’t close normally. These documents had unsaved changes: \(drafts.count). Do you want to recover them?")
        alert.addButton(withTitle: String(localized: "Recover"))
        alert.addButton(withTitle: String(localized: "Discard"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            for draft in drafts {
                workspace.adoptRecovered(path: draft.path, text: draft.text, encoding: String.Encoding(rawValue: draft.encoding))
            }
        }
        // Lo recuperado vuelve a quedar como documento con cambios y se copiará de nuevo en el siguiente ciclo.
        try? FileManager.default.removeItem(at: folder)
    }
}
