import Foundation

/// Servidor PHP integrado (`php -S 127.0.0.1:puerto -t carpeta`) para la vista previa.
@MainActor
final class PHPServer {
    static let shared = PHPServer()

    private var process: Process?
    private(set) var port: Int?
    private(set) var root: URL?

    var isRunning: Bool { process?.isRunning ?? false }

    /// Arranca el servidor para la carpeta (o reutiliza el que ya está en marcha).
    func start(root: URL) async -> URL? {
        if isRunning, let port, self.root == root {
            return URL(string: "http://127.0.0.1:\(port)/")
        }
        stop()
        guard let php = Shell.which("php") else { return nil }
        let freePort = Self.findFreePort()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: php)
        process.arguments = ["-S", "127.0.0.1:\(freePort)", "-t", root.path(percentEncoded: false)]
        process.currentDirectoryURL = root
        process.environment = Shell.toolEnvironment
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        self.process = process
        self.port = freePort
        self.root = root

        // Esperar a que acepte conexiones (máx. ~2 s).
        for _ in 0..<20 {
            if await Self.isListening(port: freePort) { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return URL(string: "http://127.0.0.1:\(freePort)/")
    }

    func stop() {
        if let process, process.isRunning { process.terminate() }
        process = nil
        port = nil
        root = nil
    }

    func url(for file: URL) -> URL? {
        guard let port, let root else { return nil }
        let rootPath = root.standardizedFileURL.path(percentEncoded: false)
        let filePath = file.standardizedFileURL.path(percentEncoded: false)
        guard filePath.hasPrefix(rootPath) else { return nil }
        var relative = String(filePath.dropFirst(rootPath.count))
        if relative.hasPrefix("/") { relative.removeFirst() }
        let encoded = relative.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? relative
        return URL(string: "http://127.0.0.1:\(port)/\(encoded)")
    }

    private static func findFreePort() -> Int {
        for _ in 0..<30 {
            let candidate = Int.random(in: 8100...8999)
            let socketFD = socket(AF_INET, SOCK_STREAM, 0)
            guard socketFD >= 0 else { continue }
            defer { close(socketFD) }
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = in_port_t(UInt16(candidate).bigEndian)
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            let result = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(socketFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            if result == 0 { return candidate }
        }
        return 8765
    }

    private static func isListening(port: Int) async -> Bool {
        await Task.detached {
            let socketFD = socket(AF_INET, SOCK_STREAM, 0)
            guard socketFD >= 0 else { return false }
            defer { close(socketFD) }
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = in_port_t(UInt16(port).bigEndian)
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            let result = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    connect(socketFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            return result == 0
        }.value
    }
}
