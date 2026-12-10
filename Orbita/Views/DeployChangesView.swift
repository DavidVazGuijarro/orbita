import SwiftUI

/// Sube de una vez los archivos cambiados desde el último commit (git), con lista y confirmación.
struct DeployChangesView: View {
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    private let git = GitState.shared

    @State private var unchecked: Set<String> = []
    @State private var results: [String: String?] = [:]
    @State private var isUploading = false
    @State private var finished = false
    @State private var lastBackup: DeployBackup.Manifest?
    @State private var restoreMessage: String?

    private struct Item: Identifiable {
        let url: URL
        let relative: String
        let status: GitFileStatus
        var id: String { relative }
    }

    private var profile: DeployProfile? { workspace.deployProfile }

    private var items: [Item] {
        guard let root = workspace.rootURL else { return [] }
        let base = root.standardizedFileURL.path(percentEncoded: false) + "/"
        return git.statuses.compactMap { path, status -> Item? in
            guard status != .deleted, status != .conflicted, path.hasPrefix(base) else { return nil }
            let url = URL(fileURLWithPath: path)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue,
                  Deploy.isUploadable(url, root: root) else { return nil }
            return Item(url: url, relative: String(path.dropFirst(base.count)), status: status)
        }
        .sorted { $0.relative.localizedStandardCompare($1.relative) == .orderedAscending }
    }

    private var selected: [Item] { items.filter { !unchecked.contains($0.id) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.up.doc")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Upload Changed Files")
                        .font(.headline)
                    if let profile, profile.isComplete {
                        Text(verbatim: "\(profile.host):\(profile.port)\(profile.remotePath)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(20)

            if !git.isRepository {
                message(String(localized: "This folder isn’t a git repository."))
            } else if profile?.isComplete != true {
                VStack(spacing: 12) {
                    message(String(localized: "Set up the server first (File › Deployment Settings…)."))
                    Button("Deployment Settings…") {
                        dismiss()
                        workspace.showDeploySettings = true
                    }
                }
            } else if items.isEmpty {
                message(String(localized: "No changed files to upload."))
            } else {
                List(items) { item in
                    HStack(spacing: 8) {
                        Toggle("", isOn: Binding(
                            get: { !unchecked.contains(item.id) },
                            set: { on in if on { unchecked.remove(item.id) } else { unchecked.insert(item.id) } }
                        ))
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                        .disabled(isUploading)
                        Text(item.status.letter)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(item.status.color)
                            .frame(width: 14)
                        Text(item.relative)
                            .lineLimit(1)
                            .truncationMode(.head)
                        Spacer(minLength: 6)
                        if item.status != .untracked, item.status != .added, !isUploading, !finished {
                            Button {
                                compareWithServer(item)
                            } label: { Image(systemName: "arrow.left.arrow.right") }
                                .buttonStyle(.borderless)
                                .help("Compare with the server version")
                        }
                        if let result = results[item.id] {
                            if let error = result {
                                Image(systemName: "xmark.octagon.fill").foregroundStyle(.red).help(error)
                            } else {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            }
                        }
                    }
                    .font(.system(size: 12))
                }
                .frame(minHeight: 200, maxHeight: 340)

                Text("Remote files with the same name will be overwritten (the server versions are saved first, so you can undo). Files with unsaved changes are saved first.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
            }

            if let restoreMessage {
                Text(restoreMessage).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 20)
            }
            HStack {
                if let backup = lastBackup, !isUploading {
                    Button("Undo Last Upload") { undoLastUpload(backup) }
                        .help("Put back the server versions saved before the last upload")
                }
                if isUploading {
                    ProgressView().controlSize(.small)
                } else if finished {
                    let failed = results.values.filter { $0 != nil }.count
                    Text("Uploaded: \(results.count - failed). Failed: \(failed).")
                        .font(.caption)
                        .foregroundStyle(failed > 0 ? Color.red : Color.secondary)
                }
                Spacer()
                Button(finished ? LocalizedStringKey("Done") : LocalizedStringKey("Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(isUploading)
                if !finished {
                    Button(String(localized: "Upload \(selected.count) files")) { upload() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(selected.isEmpty || isUploading || profile?.isComplete != true)
                }
            }
            .padding(20)
        }
        .frame(width: 520)
        .onAppear {
            git.refresh(root: workspace.rootURL)
            if let profile { lastBackup = DeployBackup.last(for: profile) }
        }
    }

    /// Baja la versión del servidor y abre la comparación con la local.
    private func compareWithServer(_ item: Item) {
        guard let profile, profile.isComplete else { return }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("orbita-server-\(UUID().uuidString.prefix(6))-\(item.url.lastPathComponent)")
        Task { @MainActor in
            if let error = await Deploy.downloadRemote(profile: profile, relativePath: item.relative, to: temp) {
                workspace.showMessage(String(localized: "Couldn’t get the server version."), detail: error)
                return
            }
            dismiss()
            workspace.compare(item.url, with: temp)
        }
    }

    private func undoLastUpload(_ backup: DeployBackup.Manifest) {
        guard let profile, profile.isComplete else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Undo the last upload?")
        alert.informativeText = String(localized: "The previous server versions of \(backup.restorable.count) files will be uploaded again. New files that were created are not deleted.")
        alert.addButton(withTitle: String(localized: "Undo Upload"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        isUploading = true
        Task { @MainActor in
            let failed = await DeployBackup.restore(backup, profile: profile)
            isUploading = false
            lastBackup = failed.isEmpty ? nil : backup
            restoreMessage = failed.isEmpty
                ? String(localized: "Restored \(backup.restorable.count) files on the server.")
                : String(localized: "Couldn’t restore: \(failed.joined(separator: ", ")).")
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 30)
    }

    private func upload() {
        guard let root = workspace.rootURL, let profile, profile.isComplete else { return }
        let chosen = selected
        // Lo que está abierto con cambios se guarda antes de subirlo.
        for item in chosen {
            if let document = workspace.documents.first(where: { $0.url?.standardizedFileURL == item.url.standardizedFileURL }),
               document.isDirty, !workspace.save(document) { return }
        }
        isUploading = true
        results = [:]
        Task { @MainActor in
            // Antes de sobrescribir, se guarda la versión que hay en el servidor (si existe).
            let folder = DeployBackup.newFolder()
            var restorable: [String] = [], created: [String] = []
            for item in chosen {
                if await DeployBackup.backupRemote(profile: profile, relative: item.relative, into: folder) { restorable.append(item.relative) }
                else { created.append(item.relative) }
            }
            for item in chosen {
                results[item.id] = .some(await Deploy.upload(file: item.url, root: root, profile: profile))
            }
            let manifest = DeployBackup.Manifest(host: profile.host, remotePath: profile.remotePath, date: Date(),
                                                 restorable: restorable, created: created, folder: folder.path(percentEncoded: false))
            DeployBackup.save(manifest)
            lastBackup = DeployBackup.last(for: profile)
            isUploading = false
            finished = true
            let failed = results.values.filter { $0 != nil }.count
            workspace.showStatus(failed == 0
                ? String(localized: "Uploaded to \(profile.host)")
                : String(localized: "Uploaded: \(chosen.count - failed). Failed: \(failed)."))
        }
    }
}
