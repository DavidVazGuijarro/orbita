import SwiftUI
import AppKit

@main
struct OrbitaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var workspace = Workspace.shared

    var body: some Scene {
        Window("Órbita", id: "main") {
            ContentView(workspace: workspace)
                .frame(minWidth: 760, minHeight: 480)
        }
        .defaultSize(width: 1200, height: 780)
        .commands {
            OrbitaCommands(workspace: workspace)
        }

        Window("Órbita Help", id: "help") {
            HelpView(help: HelpCenter.shared)
        }
        .defaultSize(width: 900, height: 620)

        Window(String(localized: "What’s New"), id: "whatsnew") {
            ChangelogView()
        }
        .defaultSize(width: 520, height: 560)

        Window("Compare", id: "compare") {
            CompareView(workspace: workspace)
        }
        .defaultSize(width: 1100, height: 700)

        Window(String(localized: "License"), id: "license") {
            LicenseView().frame(minWidth: 470, minHeight: 420)
        }
        .defaultSize(width: 520, height: 480)

        Settings {
            SettingsView(settings: AppSettings.shared)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppSettings.shared.applyAppearance()
        // Sin pestañas de ventana de macOS: así ⇧⌘T queda libre para «Reabrir pestaña cerrada».
        NSWindow.allowsAutomaticWindowTabbing = false
        _ = OrbitaLicense.shared
        UpdateChecker.checkInBackground()
        Changelog.shared.checkAfterUpdate()
        #if !ORBITA_STORE
        GiftNotice.checkInBackground()
        ReviewReminder.checkInBackground()
        #endif
        // Tras abrir la ventana: ofrece recuperar lo que no se guardó si la sesión anterior se cortó y empieza a guardar copias.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            DocumentRecovery.shared.start(workspace: Workspace.shared)
        }
        // Si una herramienta (prettier, php…) termina antes de leer lo que le enviamos, que no cierre Órbita.
        signal(SIGPIPE, SIG_IGN)
        // Lee el PATH del usuario en segundo plano (git, php, node… de Homebrew).
        Task.detached(priority: .utility) {
            _ = Shell.userPath
        }
    }

    /// Archivos o carpetas abiertos desde el Finder, el Dock o el comando `orbita`.
    func application(_ application: NSApplication, open urls: [URL]) {
        Workspace.shared.handleOpen(urls.filter(\.isFileURL))
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Workspace.shared.refreshAfterActivation()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard Workspace.shared.confirmQuit() else { return .terminateCancel }
        DocumentRecovery.shared.clearAll()
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        PHPServer.shared.stop()
        MainActor.assumeIsolated { LSPClient.stopAll() }
    }
}
