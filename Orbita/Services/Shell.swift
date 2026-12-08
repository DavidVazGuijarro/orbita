import Foundation

/// Ejecuta herramientas de línea de comandos (git, php, node, prettier, curl…).
enum Shell {
    struct Result {
        let status: Int32
        let output: String
        let error: String
        var succeeded: Bool { status == 0 }
    }

    private static let fallbackPath = "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

    /// PATH del shell de login del usuario, para encontrar herramientas de Homebrew, nvm, etc.
    static let userPath: String = {
        let result = runSync("/bin/zsh", ["-l", "-c", "printf %s \"$PATH\""], environment: ProcessInfo.processInfo.environment)
        let path = result?.output.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return path.isEmpty ? fallbackPath : path + ":" + fallbackPath
    }()

    static var toolEnvironment: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = userPath
        environment["LANG"] = environment["LANG"] ?? "es_ES.UTF-8"
        environment["GIT_TERMINAL_PROMPT"] = "0"
        return environment
    }

    /// Ruta completa de una herramienta, o nil si no está instalada.
    static func which(_ tool: String) -> String? {
        for directory in userPath.split(separator: ":") {
            let candidate = "\(directory)/\(tool)"
            if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }

    /// Ejecuta un programa y espera a que termine. No llamar desde el hilo principal con procesos largos.
    static func runSync(
        _ executable: String,
        _ arguments: [String],
        cwd: URL? = nil,
        input: Data? = nil,
        environment: [String: String]? = nil
    ) -> Result? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let cwd { process.currentDirectoryURL = cwd }
        process.environment = environment ?? toolEnvironment

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        let inputPipe = input == nil ? nil : Pipe()
        if let inputPipe { process.standardInput = inputPipe } else { process.standardInput = FileHandle.nullDevice }

        do {
            try process.run()
        } catch {
            return nil
        }

        if let inputPipe, let input {
            DispatchQueue.global(qos: .userInitiated).async {
                // write(contentsOf:) lanza un error en vez de una excepción si el proceso ya ha terminado.
                try? inputPipe.fileHandleForWriting.write(contentsOf: input)
                try? inputPipe.fileHandleForWriting.close()
            }
        }

        // Leer stderr en paralelo para que ninguna tubería se llene y bloquee el proceso.
        let errorBox = DataBox()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errorBox.data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()

        return Result(
            status: process.terminationStatus,
            output: String(decoding: outputData, as: UTF8.self),
            error: String(decoding: errorBox.data, as: UTF8.self)
        )
    }

    /// Versión asíncrona: se ejecuta fuera del hilo principal.
    static func run(
        _ executable: String,
        _ arguments: [String],
        cwd: URL? = nil,
        input: Data? = nil
    ) async -> Result? {
        await Task.detached(priority: .userInitiated) {
            runSync(executable, arguments, cwd: cwd, input: input)
        }.value
    }

    private final class DataBox: @unchecked Sendable {
        var data = Data()
    }
}
