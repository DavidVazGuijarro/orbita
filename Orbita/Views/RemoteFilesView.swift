import SwiftUI

/// Explorador del servidor: abre un archivo remoto para editarlo; al guardar se sube solo.
struct RemoteFilesView: View {
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss

    @State private var directory = ""
    @State private var entries: [Deploy.RemoteEntry] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var selection: String?

    private var profile: DeployProfile? { workspace.deployProfile }

    private var titlePath: String {
        guard let profile else { return "" }
        var base = profile.remotePath.isEmpty ? "/" : profile.remotePath
        if !base.hasSuffix("/") { base += "/" }
        return "\(profile.host)\(base)\(directory)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "server.rack")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Open Remote File")
                        .font(.headline)
                    Text(verbatim: titlePath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
                Spacer()
                if isLoading { ProgressView().controlSize(.small) }
            }
            .padding(20)

            if profile?.isComplete != true {
                VStack(spacing: 12) {
                    Text("Set up the server first (File › Deployment Settings…).")
                        .foregroundStyle(.secondary)
                    Button("Deployment Settings…") {
                        dismiss()
                        workspace.showDeploySettings = true
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            } else {
                List(selection: $selection) {
                    if !directory.isEmpty {
                        Label("..", systemImage: "arrow.turn.left.up")
                            .tag("..")
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { goUp() }
                    }
                    ForEach(entries) { entry in
                        Label(entry.name, systemImage: entry.isDirectory ? "folder.fill" : FileIcon.symbol(for: URL(fileURLWithPath: entry.name)))
                            .tag(entry.id)
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { activate(entry) }
                    }
                }
                .frame(height: 320)

                if let errorText {
                    Text(errorText)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                }
            }

            HStack {
                Text("Files you open here are uploaded again each time you save.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Open") {
                    if selection == ".." { goUp() }
                    else if let entry = entries.first(where: { $0.id == selection }) { activate(entry) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selection == nil)
            }
            .padding(20)
        }
        .frame(width: 520)
        .task { await load() }
    }

    private func goUp() {
        var parts = directory.split(separator: "/").map(String.init)
        if !parts.isEmpty { parts.removeLast() }
        directory = parts.isEmpty ? "" : parts.joined(separator: "/") + "/"
        Task { await load() }
    }

    private func activate(_ entry: Deploy.RemoteEntry) {
        if entry.isDirectory {
            directory += entry.name + "/"
            Task { await load() }
        } else {
            let path = directory + entry.name
            dismiss()
            workspace.openRemoteFile(relativePath: path)
        }
    }

    private func load() async {
        guard let profile, profile.isComplete else { return }
        isLoading = true
        errorText = nil
        selection = nil
        let result = await Deploy.listRemote(profile: profile, directory: directory)
        entries = result.entries
        errorText = result.error
        isLoading = false
    }
}
