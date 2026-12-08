import SwiftUI
import AppKit
import SwiftTerm

/// Sesión de terminal que sobrevive a ocultar y mostrar el panel.
@MainActor
final class TerminalSession: NSObject, LocalProcessTerminalViewDelegate {
    private(set) var view: LocalProcessTerminalView?
    private(set) var directory: URL?
    private(set) var isRunning = false

    func terminalView(for directory: URL?) -> LocalProcessTerminalView {
        if let view, isRunning { return view }
        let terminal = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 600, height: 240))
        terminal.processDelegate = self
        terminal.optionAsMetaKey = false
        terminal.font = NSFont.monospacedSystemFont(ofSize: max(AppSettings.shared.fontSize - 1, 10), weight: .regular)
        applyColors(to: terminal)

        let start = directory ?? FileManager.default.homeDirectoryForCurrentUser
        self.directory = start
        var environment = Terminal.getEnvironmentVariables(termName: "xterm-256color")
        environment.append("PATH=\(Shell.userPath)")
        environment.append("LANG=es_ES.UTF-8")
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        terminal.startProcess(
            executable: shell,
            args: ["-l"],
            environment: environment,
            execName: "-" + (shell as NSString).lastPathComponent,
            currentDirectory: start.path(percentEncoded: false)
        )
        isRunning = true
        view = terminal
        return terminal
    }

    func applyColors(to terminal: LocalProcessTerminalView? = nil) {
        guard let terminal = terminal ?? view else { return }
        let palette = EditorTheme.current
        terminal.nativeBackgroundColor = palette.background
        terminal.nativeForegroundColor = palette.foreground
    }

    /// Envía un comando (p. ej. `cd` a la carpeta del proyecto).
    func send(_ command: String) {
        view?.send(txt: command + "\n")
    }

    /// Si la terminal está abierta, entra en la nueva carpeta del proyecto.
    func changeDirectory(to url: URL) {
        guard isRunning, view != nil else { return }
        let path = url.path(percentEncoded: false).replacingOccurrences(of: "'", with: "'\\''")
        send("cd '\(path)'")
        directory = url
    }

    func restart(in directory: URL?) {
        if let view, isRunning {
            view.terminate()
        }
        isRunning = false
        view = nil
        _ = terminalView(for: directory)
    }

    // MARK: - LocalProcessTerminalViewDelegate

    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}

    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        Task { @MainActor in
            self.isRunning = false
        }
    }
}

struct TerminalPanel: View {
    @Bindable var workspace: Workspace

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "terminal")
                    .foregroundStyle(.secondary)
                Text("Terminal")
                    .font(.caption.weight(.semibold))
                if let root = workspace.rootURL {
                    Text(root.lastPathComponent)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    workspace.terminal.restart(in: workspace.rootURL)
                    workspace.terminalGeneration += 1
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .help("Reiniciar la terminal")
                Button {
                    workspace.showTerminal = false
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .help("Ocultar la terminal (⌃`)")
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(.bar)
            Divider()
            TerminalHost(session: workspace.terminal, directory: workspace.rootURL, generation: workspace.terminalGeneration)
        }
        .onChange(of: AppSettings.shared.themeID) {
            workspace.terminal.applyColors()
        }
    }
}

private struct TerminalHost: NSViewRepresentable {
    let session: TerminalSession
    let directory: URL?
    let generation: Int

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        attach(to: container)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        attach(to: container)
    }

    private func attach(to container: NSView) {
        let terminal = session.terminalView(for: directory)
        guard terminal.superview !== container else { return }
        terminal.removeFromSuperview()
        container.subviews.forEach { $0.removeFromSuperview() }
        terminal.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(terminal)
        NSLayoutConstraint.activate([
            terminal.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 4),
            terminal.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            terminal.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
            terminal.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        DispatchQueue.main.async {
            terminal.window?.makeFirstResponder(terminal)
        }
    }
}
