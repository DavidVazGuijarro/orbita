import CryptoKit
import Darwin
import Foundation

// Run on the developer's Mac, before Xcode signs the application.
umask(0o077)
let files = FileManager.default
let directory = files.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/Orbita/Licencias de prueba", isDirectory: true)
let secret = directory.appendingPathComponent("secret_test.txt")
try files.createDirectory(at: directory, withIntermediateDirectories: true,
                          attributes: [.posixPermissions: 0o700])

if !files.fileExists(atPath: secret.path) {
    let key = Curve25519.Signing.PrivateKey()
    let encoded = (key.rawRepresentation + key.publicKey.rawRepresentation).base64EncodedString()
    let stage = directory.appendingPathComponent(UUID().uuidString)
    try Data((encoded + "\n").utf8).write(to: stage, options: .withoutOverwriting)
    defer { try? files.removeItem(at: stage) }
    // Publish a complete key just once, even when two builds start together.
    if link(stage.path, secret.path) != 0 && errno != EEXIST {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
}

let encoded = try String(contentsOf: secret, encoding: .utf8)
    .trimmingCharacters(in: .whitespacesAndNewlines)
guard let bytes = Data(base64Encoded: encoded), bytes.count == 64 else {
    fatalError("Formato incorrecto en secret_test.txt. Revisa tu copia de la clave de pruebas.")
}
let key = try Curve25519.Signing.PrivateKey(rawRepresentation: bytes.prefix(32))
let publicBytes = key.publicKey.rawRepresentation
guard bytes.suffix(32) == publicBytes else {
    fatalError("La clave de firma de pruebas está dañada. Restaura tu copia.")
}
let output = URL(fileURLWithPath: CommandLine.arguments[1])
try Data(publicBytes.base64EncodedString().utf8).write(to: output, options: .atomic)
try files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: output.path)
print("note: Clave de firma para secret_test: " + secret.path)
