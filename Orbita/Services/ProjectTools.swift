import AppKit
import CryptoKit

@MainActor
enum ProjectTools {
    private static let fm = FileManager.default
    private static var library: URL {
        fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Orbita/History")
    }

    private static func digest(_ url: URL) -> String {
        SHA256.hash(data: Data(url.standardizedFileURL.path.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func prompt(_ title: String, _ control: NSControl) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.accessoryView = control
        alert.addButton(withTitle: String(localized: "Continue"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.window.initialFirstResponder = control
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func saveSnippet(_ workspace: Workspace) {
        guard let editor = workspace.activeEditor?.textView else { return }
        let text = (editor.string as NSString).substring(with: editor.selectedRange())
        guard !text.isEmpty else { NSSound.beep(); return }
        let name = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        guard prompt(String(localized: "Name this snippet"), name), !name.stringValue.isEmpty else { return }
        var entries = UserDefaults.standard.dictionary(forKey: "orbita.snippets") as? [String:String] ?? [:]
        entries[name.stringValue] = text
        UserDefaults.standard.set(entries, forKey: "orbita.snippets")
    }

    static func insertSnippet(_ workspace: Workspace) {
        let entries = UserDefaults.standard.dictionary(forKey: "orbita.snippets") as? [String:String] ?? [:]
        let menu = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 300, height: 26))
        menu.addItems(withTitles: entries.keys.sorted())
        guard !entries.isEmpty else { let alert = NSAlert(); alert.messageText = String(localized: "Select some code and save a snippet first."); alert.runModal(); return }
        guard prompt(String(localized: "Insert snippet…"), menu), let name = menu.titleOfSelectedItem,
              let text = entries[name], let editor = workspace.activeEditor?.textView else { return }
        editor.insertText(text, replacementRange: editor.selectedRange())
    }

    static func template(_ workspace: Workspace) {
        let menu = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 300, height: 26))
        menu.addItems(withTitles: ["HTML + CSS", "Markdown"])
        guard prompt(String(localized: "New project from template…"), menu) else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        let name = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        name.stringValue = "Project"
        guard prompt(String(localized: "Project name"), name) else { return }
        let title = name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != ".", title != "..", !title.contains("/"), !title.contains(":") else { NSSound.beep(); return }
        #if ORBITA_STORE
        ProjectAccess.remember(parent)
        #endif
        let url = parent.appendingPathComponent(title, isDirectory: true)
        let files = menu.indexOfSelectedItem == 0
            ? ["index.html": "<!doctype html>\n<meta charset=\"utf-8\">\n<title>Project</title>\n<link rel=\"stylesheet\" href=\"style.css\">\n<h1>Project</h1>\n", "style.css":"body { font-family: system-ui; }\n"]
            : ["README.md":"# Project\n"]
        let stage = url.deletingLastPathComponent().appendingPathComponent(".orbita-" + UUID().uuidString)
        do {
            try fm.createDirectory(at: stage, withIntermediateDirectories: false)
            defer { try? fm.removeItem(at: stage) }
            for (file, text) in files { try text.write(to: stage.appendingPathComponent(file), atomically: true, encoding: .utf8) }
            try fm.moveItem(at: stage, to: url)
            workspace.openFolder(url)
        } catch { NSApp.presentError(error) }
    }

    static func capturePreviousVersion(_ url: URL) {
        let directory = library.appendingPathComponent(digest(url))
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= EditorDocument.maxFileSize else { return }
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let version = directory.appendingPathComponent(String(Date().timeIntervalSince1970) + "-" + UUID().uuidString)
            try Data(contentsOf: url).write(to: version, options: .atomic)
            let versions = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).sorted { $0.lastPathComponent > $1.lastPathComponent }
            for old in versions.dropFirst(30) { try fm.removeItem(at: old) }
        } catch { NSLog("Órbita: could not archive a local revision") }
    }

    static func history(_ workspace: Workspace) {
        guard let doc = workspace.selectedDocument, let url = doc.url else { return }
        let versions = (try? fm.contentsOfDirectory(at: library.appendingPathComponent(digest(url)), includingPropertiesForKeys: nil)) ?? []
        let ordered = versions.sorted { $0.lastPathComponent > $1.lastPathComponent }
        guard !ordered.isEmpty else { let alert = NSAlert(); alert.messageText = String(localized: "No saved revisions yet."); alert.runModal(); return }
        let menu = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 320, height: 26))
        for file in ordered {
            let time = Double(file.lastPathComponent.components(separatedBy: "-")[0]) ?? 0
            menu.menu?.addItem(withTitle: Date(timeIntervalSince1970: time).formatted(date: .abbreviated, time: .standard), action: nil, keyEquivalent: "")
        }
        menu.selectItem(at: 0)
        guard prompt(String(localized: "Restore revision in editor"), menu), ordered.indices.contains(menu.indexOfSelectedItem), let editor = doc.existingController?.textView else { return }
        do {
            let text = try String(contentsOf: ordered[menu.indexOfSelectedItem], encoding: doc.encoding)
            editor.insertText(text, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
        } catch { NSApp.presentError(error) }
    }

    static func task(_ workspace: Workspace) {
        guard let root = workspace.rootURL else { return }
        let key = "orbita.task." + digest(root)
        let commands = UserDefaults.standard.stringArray(forKey: key) ?? []
        let field = NSComboBox(frame: NSRect(x: 0, y: 0, width: 380, height: 26))
        field.addItems(withObjectValues: commands)
        field.stringValue = commands.first ?? ""
        guard prompt(String(localized: "Run project task…"), field), !field.stringValue.isEmpty else { return }
        UserDefaults.standard.set(Array(([field.stringValue] + commands.filter { $0 != field.stringValue }).prefix(30)), forKey: key)
        workspace.showTerminal = true
        _ = workspace.terminal.terminalView(for: root)
        let path = root.path.replacingOccurrences(of: "'", with: "'\\''")
        workspace.terminal.send("(cd '\(path)' && \(field.stringValue))")
    }
}
