import Foundation
import Security

/// Perfil de despliegue por proyecto (FTP, FTPS o SFTP).
struct DeployProfile: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case ftp, ftps, sftp
        var id: String { rawValue }
        var title: String {
            switch self {
            case .ftp: return "FTP"
            case .ftps: return String(localized: "FTPS (FTP with TLS)")
            case .sftp: return "SFTP"
            }
        }
        var defaultPort: Int { self == .sftp ? 22 : 21 }
    }

    var kind: Kind = .ftp
    var host = ""
    var port = 21
    var user = ""
    /// Carpeta remota que corresponde a la raíz del proyecto (p. ej. /public_html).
    var remotePath = "/"
    /// Acepta certificados o claves de host no verificados.
    var allowInsecure = false

    var isComplete: Bool { !host.trimmingCharacters(in: .whitespaces).isEmpty && !user.isEmpty }
}

enum Deploy {
    // MARK: - Perfiles

    private static let profilesKey = "deployProfiles"

    static func profile(for root: URL?) -> DeployProfile? {
        guard let root,
              let all = UserDefaults.standard.dictionary(forKey: profilesKey) as? [String: Data],
              let data = all[key(root)] else { return nil }
        return try? JSONDecoder().decode(DeployProfile.self, from: data)
    }

    static func save(_ profile: DeployProfile?, for root: URL) {
        var all = (UserDefaults.standard.dictionary(forKey: profilesKey) as? [String: Data]) ?? [:]
        if let profile, let data = try? JSONEncoder().encode(profile) {
            all[key(root)] = data
        } else {
            all.removeValue(forKey: key(root))
        }
        UserDefaults.standard.set(all, forKey: profilesKey)
    }

    private static func key(_ root: URL) -> String {
        root.standardizedFileURL.path(percentEncoded: false)
    }

    // MARK: - Contraseña (Llavero)

    private static let service = "es.davidvazguijarro.orbita.deploy"

    private static func account(_ profile: DeployProfile) -> String {
        "\(profile.kind.rawValue)://\(profile.user)@\(profile.host):\(profile.port)"
    }

    static func password(for profile: DeployProfile) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(profile),
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func setPassword(_ password: String, for profile: DeployProfile) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(profile)
        ]
        SecItemDelete(base as CFDictionary)
        guard !password.isEmpty else { return }
        var attributes = base
        attributes[kSecValueData as String] = Data(password.utf8)
        attributes[kSecAttrLabel as String] = "Órbita – \(profile.host)"
        SecItemAdd(attributes as CFDictionary, nil)
    }

    // MARK: - Subida con curl

    /// curl con soporte del protocolo pedido (el de macOS no trae SFTP; se prefiere el de Homebrew).
    static func curlPath(for kind: DeployProfile.Kind) -> String? {
        var candidates = ["/opt/homebrew/opt/curl/bin/curl", "/usr/local/opt/curl/bin/curl"]
        if let fromPath = Shell.which("curl") { candidates.append(fromPath) }
        candidates.append("/usr/bin/curl")
        for candidate in candidates where FileManager.default.isExecutableFile(atPath: candidate) {
            guard kind == .sftp else { return candidate }
            if let version = Shell.runSync(candidate, ["-V"]), version.output.lowercased().contains("sftp") {
                return candidate
            }
        }
        return nil
    }

    private static func remoteURL(_ profile: DeployProfile, relativePath: String) -> String {
        let scheme = profile.kind == .sftp ? "sftp" : "ftp"
        var base = profile.remotePath.trimmingCharacters(in: .whitespaces)
        if !base.hasPrefix("/") { base = "/" + base }
        if !base.hasSuffix("/") { base += "/" }
        let path = base + relativePath
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        // FTP: relativa a la carpeta de inicio de la cuenta. SFTP: absoluta (usa /~/ para la carpeta de inicio).
        return "\(scheme)://\(profile.host):\(profile.port)\(encoded)"
    }

    /// Escapa un valor para el archivo de configuración de curl (-K).
    private static func configValue(_ value: String) -> String {
        "\"" + value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "") + "\""
    }

    private static func baseConfig(_ profile: DeployProfile, password: String, url: String) -> String {
        var lines = [
            "url = \(configValue(url))",
            "user = \(configValue(profile.user + ":" + password))",
            "silent",
            "show-error",
            "connect-timeout = 15"
        ]
        if profile.kind == .ftps { lines.append("ssl-reqd") }
        if profile.allowInsecure { lines.append("insecure") }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Archivos que se pueden subir en bloque: dentro del proyecto, sin carpetas ocultas (.git…), claves ni .env.
    /// Se permite `.htaccess`, que es habitual en un sitio web.
    static func isUploadable(_ file: URL, root: URL) -> Bool {
        let base = root.standardizedFileURL.path(percentEncoded: false) + "/"
        let path = file.standardizedFileURL.path(percentEncoded: false)
        guard path.hasPrefix(base) else { return false }
        let parts = path.dropFirst(base.count).split(separator: "/").map(String.init)
        for (index, part) in parts.enumerated() where part.hasPrefix(".") {
            if index == parts.count - 1, part == ".htaccess" { continue }
            return false
        }
        guard !["key", "pem", "p12", "env"].contains(file.pathExtension.lowercased()) else { return false }
        return file.resolvingSymlinksInPath().path(percentEncoded: false)
            .hasPrefix(root.resolvingSymlinksInPath().path(percentEncoded: false) + "/")
    }

    /// Sube un archivo. Devuelve nil si ha ido bien, o el mensaje de error.
    static func upload(file: URL, root: URL, profile: DeployProfile) async -> String? {
        guard profile.isComplete else { return String(localized: "Set up the server first (File › Deployment Settings…).") }
        guard let curl = curlPath(for: profile.kind) else {
            return profile.kind == .sftp
                ? String(localized: "The macOS curl doesn’t support SFTP. Install Homebrew’s with “brew install curl”.")
                : String(localized: "curl can’t be found.")
        }
        let rootPath = root.standardizedFileURL.path(percentEncoded: false)
        let filePath = file.standardizedFileURL.path(percentEncoded: false)
        guard filePath.hasPrefix(rootPath + "/") else { return String(localized: "The file is outside the project folder.") }
        let relative = String(filePath.dropFirst(rootPath.count + 1))

        let password = self.password(for: profile) ?? ""
        let config = baseConfig(profile, password: password, url: remoteURL(profile, relativePath: relative))
        guard let result = await Shell.run(curl, ["-K", "-", "--ftp-create-dirs", "-T", filePath], input: Data(config.utf8)) else {
            return String(localized: "Couldn’t run curl.")
        }
        return result.succeeded ? nil : cleanError(result.error)
    }

    // MARK: - Archivos remotos (abrir y guardar directamente en el servidor)

    struct RemoteEntry: Identifiable, Hashable {
        let name: String
        let isDirectory: Bool
        var id: String { name + (isDirectory ? "/" : "") }
    }

    private static func noCurl(_ kind: DeployProfile.Kind) -> String {
        kind == .sftp
            ? String(localized: "The macOS curl doesn’t support SFTP. Install Homebrew’s with “brew install curl”.")
            : String(localized: "curl can’t be found.")
    }

    /// Lista una carpeta del servidor (ruta relativa a la carpeta remota del perfil; "" es la raíz).
    static func listRemote(profile: DeployProfile, directory: String) async -> (entries: [RemoteEntry], error: String?) {
        guard let curl = curlPath(for: profile.kind) else { return ([], noCurl(profile.kind)) }
        var relative = directory
        if !relative.isEmpty, !relative.hasSuffix("/") { relative += "/" }
        let config = baseConfig(profile, password: password(for: profile) ?? "", url: remoteURL(profile, relativePath: relative))
        guard let result = await Shell.run(curl, ["-K", "-"], input: Data(config.utf8)) else {
            return ([], String(localized: "Couldn’t run curl."))
        }
        guard result.succeeded else { return ([], cleanError(result.error)) }
        var entries: [RemoteEntry] = []
        for rawLine in result.output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            var name = line
            var isDirectory = false
            let columns = line.split(separator: " ", maxSplits: 8, omittingEmptySubsequences: true)
            if columns.count == 9, let first = columns[0].first, "d-lcbps".contains(first) {
                // Formato «ls -l»: permisos, enlaces, propietario, grupo, tamaño, mes, día, hora o año, nombre.
                name = String(columns[8])
                isDirectory = first == "d"
                if first == "l", let arrow = name.range(of: " -> ") { name = String(name[..<arrow.lowerBound]) }
            } else if line.contains("<DIR>"), let range = line.range(of: "<DIR>") {
                // Servidores de Windows: «12-31-25 01:00PM <DIR> carpeta».
                name = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
                isDirectory = true
            } else if line.hasSuffix("/") {
                name.removeLast()
                isDirectory = true
            }
            guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else { continue }
            entries.append(RemoteEntry(name: name, isDirectory: isDirectory))
        }
        entries.sort { $0.isDirectory != $1.isDirectory ? $0.isDirectory : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return (entries, nil)
    }

    /// Descarga un archivo del servidor a un archivo local. Devuelve nil si va bien, o el error.
    static func downloadRemote(profile: DeployProfile, relativePath: String, to local: URL) async -> String? {
        guard let curl = curlPath(for: profile.kind) else { return noCurl(profile.kind) }
        let config = baseConfig(profile, password: password(for: profile) ?? "", url: remoteURL(profile, relativePath: relativePath))
        let target = local.path(percentEncoded: false)
        guard let result = await Shell.run(curl, ["-K", "-", "--max-filesize", "20971520", "-o", target], input: Data(config.utf8)) else {
            return String(localized: "Couldn’t run curl.")
        }
        return result.succeeded ? nil : cleanError(result.error)
    }

    /// Sube un archivo local a una ruta concreta del servidor (relativa a la carpeta remota del perfil).
    static func uploadRemote(profile: DeployProfile, local: URL, relativePath: String) async -> String? {
        guard profile.isComplete else { return String(localized: "Set up the server first (File › Deployment Settings…).") }
        guard let curl = curlPath(for: profile.kind) else { return noCurl(profile.kind) }
        let config = baseConfig(profile, password: password(for: profile) ?? "", url: remoteURL(profile, relativePath: relativePath))
        guard let result = await Shell.run(curl, ["-K", "-", "-T", local.path(percentEncoded: false)], input: Data(config.utf8)) else {
            return String(localized: "Couldn’t run curl.")
        }
        return result.succeeded ? nil : cleanError(result.error)
    }

    /// Comprueba la conexión listando la carpeta remota.
    static func testConnection(profile: DeployProfile, password: String) async -> String? {
        guard let curl = curlPath(for: profile.kind) else {
            return profile.kind == .sftp
                ? String(localized: "The macOS curl doesn’t support SFTP. Install Homebrew’s with “brew install curl”.")
                : String(localized: "curl can’t be found.")
        }
        let config = baseConfig(profile, password: password, url: remoteURL(profile, relativePath: ""))
        guard let result = await Shell.run(curl, ["-K", "-", "--list-only"], input: Data(config.utf8)) else {
            return String(localized: "Couldn’t run curl.")
        }
        return result.succeeded ? nil : cleanError(result.error)
    }

    private static func cleanError(_ error: String) -> String {
        let message = error
            .split(separator: "\n")
            .map { $0.replacingOccurrences(of: "curl: ", with: "") }
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? String(localized: "Unknown error.")
        return String(message.prefix(200))
    }
}

// MARK: - Copia de las versiones del servidor antes de sobrescribirlas (para poder deshacer una subida)

enum DeployBackup {
    struct Manifest: Codable {
        var host: String
        var remotePath: String
        var date: Date
        /// Archivos que ya existían en el servidor y se han guardado antes de sobrescribirlos.
        var restorable: [String]
        /// Archivos nuevos (no existían): deshacer no los borra.
        var created: [String]
        var folder: String
    }

    private static var base: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("Orbita/DeployBackups", isDirectory: true)
    }

    private static var manifestURL: URL { base.appendingPathComponent("last.json") }

    static func newFolder() -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let folder = base.appendingPathComponent(formatter.string(from: Date()), isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Guarda la versión actual del servidor de un archivo. Devuelve false si no existe allí (archivo nuevo).
    static func backupRemote(profile: DeployProfile, relative: String, into folder: URL) async -> Bool {
        let target = folder.appendingPathComponent(relative)
        try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let error = await Deploy.downloadRemote(profile: profile, relativePath: relative, to: target)
        if error == nil, FileManager.default.fileExists(atPath: target.path(percentEncoded: false)) { return true }
        try? FileManager.default.removeItem(at: target)
        return false
    }

    static func save(_ manifest: Manifest) {
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(manifest) { try? data.write(to: manifestURL, options: .atomic) }
        // Solo se conservan las 5 copias más recientes.
        let folders = ((try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.hasDirectoryPath }.sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in folders.dropFirst(5) { try? FileManager.default.removeItem(at: old) }
    }

    /// Última subida guardada para este servidor y carpeta (si todavía hay algo que restaurar).
    static func last(for profile: DeployProfile) -> Manifest? {
        guard let data = try? Data(contentsOf: manifestURL), let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              manifest.host == profile.host, manifest.remotePath == profile.remotePath, !manifest.restorable.isEmpty,
              FileManager.default.fileExists(atPath: manifest.folder) else { return nil }
        return manifest
    }

    /// Vuelve a subir las versiones guardadas. Devuelve los archivos que no se pudieron restaurar.
    static func restore(_ manifest: Manifest, profile: DeployProfile) async -> [String] {
        var failed: [String] = []
        let folder = URL(fileURLWithPath: manifest.folder, isDirectory: true)
        for relative in manifest.restorable {
            let error = await Deploy.uploadRemote(profile: profile, local: folder.appendingPathComponent(relative), relativePath: relative)
            if error != nil { failed.append(relative) }
        }
        if failed.isEmpty { try? FileManager.default.removeItem(at: manifestURL) }
        return failed
    }
}
