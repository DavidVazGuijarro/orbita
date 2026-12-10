import SwiftUI

/// Confirmar (y subir) los cambios de git sin salir del editor.
struct GitCommitView: View {
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    private let git = GitState.shared

    @State private var message = ""
    @State private var unchecked: Set<String> = []
    @State private var isRunning = false
    @State private var errorText: String?

    private struct Item: Identifiable {
        let path: String
        let label: String
        let status: GitFileStatus
        var id: String { path }
    }

    private var items: [Item] {
        let base = (workspace.rootURL?.standardizedFileURL.path(percentEncoded: false) ?? "") + "/"
        return git.statuses.compactMap { path, status -> Item? in
            guard status != .conflicted else { return nil }
            let label = path.hasPrefix(base) ? String(path.dropFirst(base.count)) : path
            return Item(path: path, label: label, status: status)
        }
        .sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    private var selected: [Item] { items.filter { !unchecked.contains($0.id) } }
    private var canCommit: Bool {
        !selected.isEmpty && !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isRunning
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Commit")
                        .font(.headline)
                    if let branch = git.branch {
                        Text(verbatim: branch)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(20)

            if !git.isRepository {
                Text("This folder isn’t a git repository.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
            } else if items.isEmpty {
                Text("No changes to commit.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
            } else {
                List(items) { item in
                    HStack(spacing: 8) {
                        Toggle("", isOn: Binding(
                            get: { !unchecked.contains(item.id) },
                            set: { on in if on { unchecked.remove(item.id) } else { unchecked.insert(item.id) } }
                        ))
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                        .disabled(isRunning)
                        Text(item.status.letter)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(item.status.color)
                            .frame(width: 14)
                        Text(item.label)
                            .lineLimit(1)
                            .truncationMode(.head)
                    }
                    .font(.system(size: 12))
                }
                .frame(minHeight: 160, maxHeight: 260)

                TextEditor(text: $message)
                    .font(.system(size: 13))
                    .frame(height: 72)
                    .overlay(alignment: .topLeading) {
                        if message.isEmpty {
                            Text("Commit message")
                                .foregroundStyle(.tertiary)
                                .padding(.leading, 5)
                                .padding(.top, 8)
                                .allowsHitTesting(false)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .disabled(isRunning)
            }

            if let errorText {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
            }

            HStack {
                if isRunning { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(isRunning)
                Button("Commit") { run(push: false) }
                    .disabled(!canCommit)
                Button("Commit and Push") { run(push: true) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canCommit)
            }
            .padding(20)
        }
        .frame(width: 540)
        .onAppear { git.refresh(root: workspace.rootURL) }
    }

    private func run(push: Bool) {
        guard let root = workspace.rootURL, let gitPath = Shell.which("git") else {
            errorText = String(localized: "git can’t be found.")
            return
        }
        let chosen = selected.map(\.path)
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        // Lo que está abierto con cambios se guarda antes de confirmar.
        for item in selected {
            if let document = workspace.documents.first(where: { $0.url?.standardizedFileURL.path(percentEncoded: false) == item.path }),
               document.isDirty, !workspace.save(document) { return }
        }
        isRunning = true
        errorText = nil
        Task { @MainActor in
            let outcome: String? = await Task.detached(priority: .userInitiated) { () -> String? in
                guard let add = Shell.runSync(gitPath, ["add", "-A", "--"] + chosen, cwd: root) else { return "git add" }
                guard add.succeeded else {
                    return String(add.error.trimmingCharacters(in: .whitespacesAndNewlines).prefix(400))
                }
                guard let commit = Shell.runSync(gitPath, ["commit", "-F", "-", "--"] + chosen, cwd: root, input: Data(text.utf8)) else {
                    return "git commit"
                }
                guard commit.succeeded else {
                    let detail = commit.error.isEmpty ? commit.output : commit.error
                    return String(detail.trimmingCharacters(in: .whitespacesAndNewlines).prefix(400))
                }
                if push {
                    guard let pushed = Shell.runSync(gitPath, ["push"], cwd: root) else { return "git push" }
                    guard pushed.succeeded else {
                        return String(pushed.error.trimmingCharacters(in: .whitespacesAndNewlines).prefix(400))
                    }
                }
                return nil
            }.value
            isRunning = false
            GitState.shared.refresh(root: root)
            if let outcome {
                errorText = outcome
            } else {
                workspace.showStatus(push ? String(localized: "Committed and pushed") : String(localized: "Committed"))
                dismiss()
            }
        }
    }
}
