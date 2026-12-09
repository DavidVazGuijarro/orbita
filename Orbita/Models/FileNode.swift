import Foundation

/// Nodo del árbol de archivos. Los hijos se cargan de forma perezosa, nivel a nivel.
final class FileNode: Identifiable, Hashable {
    let url: URL
    let name: String
    let isDirectory: Bool
    private var cachedChildren: [FileNode]?

    var id: URL { url }

    init(url: URL, isDirectory: Bool? = nil) {
        self.url = url
        self.name = url.lastPathComponent
        if let isDirectory {
            self.isDirectory = isDirectory
        } else {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
            self.isDirectory = values?.isDirectory ?? false
        }
    }

    /// `nil` para archivos (el árbol lo usa para saber si es desplegable).
    var children: [FileNode]? {
        guard isDirectory else { return nil }
        if let cachedChildren { return cachedChildren }
        let loaded = FileNode.loadChildren(of: url)
        cachedChildren = loaded
        return loaded
    }

    // Igualdad por instancia, no por ruta: al refrescar se crean nodos nuevos con la misma ruta y SwiftUI
    // debe ver que han cambiado; si los comparase por ruta, se quedaría con los hijos de antes.
    static func == (lhs: FileNode, rhs: FileNode) -> Bool { lhs === rhs }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

    // MARK: - Filtros

    static let ignoredNames: Set<String> = [
        ".git", ".svn", ".hg", ".DS_Store", "node_modules", ".build",
        "DerivedData", "xcuserdata", ".idea", ".vscode", "__pycache__", ".gradle"
    ]

    static let visibleDotFiles: Set<String> = [
        ".htaccess", ".env", ".gitignore", ".gitattributes", ".editorconfig",
        ".nvmrc", ".prettierrc", ".eslintrc", ".eslintrc.js", ".eslintrc.json", ".babelrc"
    ]

    static func isHiddenFromTree(_ name: String) -> Bool {
        if ignoredNames.contains(name) { return true }
        // Se lee directamente de UserDefaults porque también se usa desde hilos en segundo plano.
        if UserDefaults.standard.bool(forKey: "showHiddenFiles") { return false }
        if name.hasPrefix(".") {
            if visibleDotFiles.contains(name) || name.hasPrefix(".env") { return false }
            return true
        }
        return false
    }

    private static func loadChildren(of url: URL) -> [FileNode] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: keys,
            options: []
        ) else { return [] }

        return urls
            .filter { !isHiddenFromTree($0.lastPathComponent) }
            .map { child -> FileNode in
                let values = try? child.resourceValues(forKeys: Set(keys))
                let isDir = (values?.isDirectory ?? false) && !(values?.isPackage ?? false)
                return FileNode(url: child, isDirectory: isDir)
            }
            .sorted { a, b in
                if a.isDirectory != b.isDirectory { return a.isDirectory }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
    }
}

/// Iconos SF Symbols según el tipo de archivo.
enum FileIcon {
    static func symbol(for url: URL?, isDirectory: Bool = false) -> String {
        if isDirectory { return "folder" }
        guard let url else { return "doc" }
        let name = url.lastPathComponent.lowercased()
        if name.hasPrefix(".env") || name == ".htaccess" || name == ".gitignore" { return "gearshape" }
        switch url.pathExtension.lowercased() {
        case "swift": return "swift"
        case "php", "js", "mjs", "cjs", "jsx", "ts", "tsx", "html", "htm", "xml", "vue", "kt", "kts", "py":
            return "chevron.left.forwardslash.chevron.right"
        case "css", "scss", "sass", "less": return "paintbrush"
        case "json", "webmanifest": return "curlybraces"
        case "md", "markdown": return "doc.richtext"
        case "txt", "log": return "doc.plaintext"
        case "sh", "bash", "zsh", "command": return "terminal"
        case "sql", "sqlite", "db": return "cylinder"
        case "yml", "yaml", "ini", "conf", "toml", "cfg", "plist", "env": return "gearshape"
        case "png", "jpg", "jpeg", "gif", "webp", "heic", "svg", "ico", "icns": return "photo"
        case "mp4", "mov", "m4v", "webm": return "film"
        case "mp3", "wav", "m4a", "aac": return "waveform"
        case "pdf": return "doc.richtext"
        case "zip", "gz", "tar", "rar", "7z": return "archivebox"
        default: return "doc.text"
        }
    }
}
