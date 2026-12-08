import SwiftUI

struct StatusBarView: View {
    let workspace: Workspace
    let document: EditorDocument?

    private var git: GitState { GitState.shared }

    var body: some View {
        HStack(spacing: 14) {
            if git.isRepository, let branch = git.branch {
                Label(branch, systemImage: "arrow.triangle.branch")
                    .help(git.changeCount == 0 ? String(localized: "Rama actual, sin cambios") : String(localized: "Rama actual · \(git.changeCount) archivos con cambios"))
                if git.changeCount > 0 {
                    Text("\(git.changeCount)")
                        .monospacedDigit()
                        .padding(.horizontal, 5)
                        .background(Capsule().fill(Color.orange.opacity(0.2)))
                        .foregroundStyle(.orange)
                }
            }

            if let document, document.unsupportedReason == nil {
                Label("Lín \(document.cursorLine), Col \(document.cursorColumn)", systemImage: "text.cursor")
                Label(document.usesTabs ? String(localized: "Tabuladores") : String(localized: "Espacios: \(AppSettings.shared.tabWidth)"), systemImage: "increase.indent")
                Text(document.encodingName)
                if let issue = document.lintIssue {
                    Button {
                        if let line = issue.line { document.existingController?.goToLine(line) }
                    } label: {
                        Label(issue.line.map { String(localized: "Línea \($0): \(issue.message)") } ?? issue.message,
                              systemImage: "exclamationmark.octagon.fill")
                            .lineLimit(1)
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .help(issue.message)
                }
            }

            Spacer(minLength: 8)

            if let message = workspace.statusMessage {
                Text(message)
                    .lineLimit(1)
                    .transition(.opacity)
            }

            if let document, document.unsupportedReason == nil {
                Menu {
                    ForEach(Language.allCases) { language in
                        Button {
                            document.setLanguage(language)
                        } label: {
                            if language == document.language {
                                Label(language.displayName, systemImage: "checkmark")
                            } else {
                                Text(language.displayName)
                            }
                        }
                    }
                } label: {
                    Label(document.language.displayName, systemImage: "chevron.left.forwardslash.chevron.right")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }

            Button {
                workspace.toggleTerminal()
            } label: {
                Image(systemName: "terminal")
                    .foregroundStyle(workspace.showTerminal ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help("Terminal (⌃`)")
        }
        .labelStyle(.titleAndIcon)
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(Color(nsColor: .windowBackgroundColor))
        .animation(.easeInOut(duration: 0.2), value: workspace.statusMessage)
    }
}

struct UnsupportedFileView: View {
    let document: EditorDocument
    let reason: String

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: FileIcon.symbol(for: document.url))
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.tertiary)
            Text(document.displayName)
                .font(.title3.weight(.semibold))
            Text(reason)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            if let url = document.url {
                HStack {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("Abrir con la app predeterminada", systemImage: "arrow.up.forward.app")
                    }
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } label: {
                        Label("Mostrar en Finder", systemImage: "folder")
                    }
                }
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }
}
