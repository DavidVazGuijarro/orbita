import SwiftUI
import AppKit
import SwiftTerm

/// Sesión de terminal que sobrevive a ocultar y mostrar el panel.
@MainActor @Observable
final class TerminalSession: NSObject, LocalProcessTerminalViewDelegate {
    @ObservationIgnored private(set) var view: LocalProcessTerminalView?
    @ObservationIgnored private(set) var directory: URL?
    @ObservationIgnored private(set) var isRunning = false
    /// Número de la pestaña y título que pone el programa en ejecución (vacío = «Terminal N»).
    let number: Int
    var title = ""

    init(number: Int = 1) {
        self.number = number
        super.init()
    }

    var tabTitle: String {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? "Terminal \(number)" : String(clean.suffix(26))
    }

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

    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        Task { @MainActor in self.title = title }
    }

    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        Task { @MainActor in
            self.isRunning = false
        }
    }
}

/// Varias terminales en pestañas dentro del mismo panel. Cada una conserva su proceso aunque se oculte el panel.
@MainActor @Observable
final class TerminalTabs {
    private(set) var sessions: [TerminalSession] = [TerminalSession(number: 1)]
    private var selected = 0
    @ObservationIgnored private var counter = 1

    var active: TerminalSession { sessions[min(selected, sessions.count - 1)] }
    var activeIndex: Int { min(selected, sessions.count - 1) }

    func select(_ session: TerminalSession) {
        if let index = sessions.firstIndex(where: { $0 === session }) { selected = index }
    }

    func add() {
        counter += 1
        sessions.append(TerminalSession(number: counter))
        selected = sessions.count - 1
    }

    /// Cierra una pestaña (termina su proceso). La última no se quita: se reinicia.
    func close(_ session: TerminalSession, in directory: URL?) {
        guard sessions.count > 1, let index = sessions.firstIndex(where: { $0 === session }) else {
            session.restart(in: directory)
            return
        }
        session.view?.terminate()
        sessions.remove(at: index)
        selected = min(selected > index ? selected - 1 : selected, sessions.count - 1)
    }

    func applyColors() { sessions.forEach { $0.applyColors() } }
}

struct TerminalPanel: View {
    @Bindable var workspace: Workspace

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "terminal")
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(workspace.terminals.sessions, id: \.number) { session in
                            let isActive = session === workspace.terminals.active
                            HStack(spacing: 4) {
                                Button {
                                    workspace.terminals.select(session)
                                } label: {
                                    Text(session.tabTitle).font(.caption.weight(isActive ? .semibold : .regular)).lineLimit(1)
                                }
                                .buttonStyle(.plain)
                                if workspace.terminals.sessions.count > 1 {
                                    Button {
                                        workspace.terminals.close(session, in: workspace.rootURL)
                                        workspace.terminalGeneration += 1
                                    } label: {
                                        Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                                    }
                                    .buttonStyle(.plain)
                                    .help("Close this terminal")
                                }
                            }
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6).fill(isActive ? Color.accentColor.opacity(0.18) : Color.clear))
                            .foregroundStyle(isActive ? Color.primary : Color.secondary)
                        }
                    }
                }
                .frame(maxWidth: 520)
                Button {
                    workspace.terminals.add()
                    workspace.terminalGeneration += 1
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .help("New terminal")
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
                .help("Restart the terminal")
                Button {
                    workspace.showTerminal = false
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .help("Hide the terminal (⌃`)")
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(.bar)
            Divider()
            TerminalHost(session: workspace.terminal, directory: workspace.rootURL, generation: workspace.terminalGeneration)
        }
        .onChange(of: AppSettings.shared.themeID) {
            workspace.terminals.applyColors()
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
