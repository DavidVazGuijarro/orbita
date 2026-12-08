import SwiftUI

/// Configuración del servidor de despliegue para la carpeta abierta.
struct DeploySettingsView: View {
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss

    @State private var profile = DeployProfile()
    @State private var password = ""
    @State private var isTesting = false
    @State private var testResult: (ok: Bool, message: String)?
    @State private var hasExistingProfile = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "server.rack")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Despliegue")
                        .font(.headline)
                    Text(workspace.rootURL.map { String(localized: "Servidor para «\($0.lastPathComponent)»") } ?? String(localized: "Abre una carpeta primero"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)

            Form {
                Picker("Protocolo", selection: $profile.kind) {
                    ForEach(DeployProfile.Kind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .onChange(of: profile.kind) { oldValue, newValue in
                    if profile.port == oldValue.defaultPort { profile.port = newValue.defaultPort }
                }
                TextField("Servidor", text: $profile.host, prompt: Text("ftp.midominio.com"))
                TextField("Puerto", value: $profile.port, format: .number.grouping(.never))
                TextField("Usuario", text: $profile.user)
                SecureField("Contraseña", text: $password)
                TextField("Carpeta remota", text: $profile.remotePath, prompt: Text("/public_html"))
                Toggle("Aceptar certificados o claves no verificados", isOn: $profile.allowInsecure)
            }
            .formStyle(.grouped)
            .disabled(workspace.rootURL == nil)

            VStack(alignment: .leading, spacing: 6) {
                Text("La carpeta del proyecto se corresponde con la carpeta remota: «css/estilo.css» se sube a «\(remoteExample)». La contraseña se guarda en el Llavero de macOS.")
                if profile.kind == .sftp {
                    Text("SFTP necesita el curl de Homebrew («brew install curl»); el de macOS no lo incluye.")
                }
                if let testResult {
                    Label(testResult.message, systemImage: testResult.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .foregroundStyle(testResult.ok ? Color.green : Color.red)
                        .textSelection(.enabled)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)

            HStack {
                Button {
                    test()
                } label: {
                    if isTesting {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Probar conexión")
                    }
                }
                .disabled(!profile.isComplete || isTesting)

                if hasExistingProfile {
                    Button("Eliminar", role: .destructive) {
                        if let root = workspace.rootURL {
                            Deploy.setPassword("", for: profile)
                            Deploy.save(nil, for: root)
                        }
                        dismiss()
                    }
                }

                Spacer()
                Button("Cancelar") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Guardar") {
                    save()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!profile.isComplete || workspace.rootURL == nil)
            }
            .padding(20)
        }
        .frame(width: 480)
        .onAppear(perform: load)
    }

    private var remoteExample: String {
        var base = profile.remotePath.isEmpty ? "/" : profile.remotePath
        if !base.hasSuffix("/") { base += "/" }
        return base + "css/estilo.css"
    }

    private func load() {
        if let existing = workspace.deployProfile {
            profile = existing
            password = Deploy.password(for: existing) ?? ""
            hasExistingProfile = true
        }
    }

    private func save() {
        guard let root = workspace.rootURL else { return }
        profile.host = profile.host.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.user = profile.user.trimmingCharacters(in: .whitespacesAndNewlines)
        // Si cambia el servidor o el usuario, se borra la contraseña antigua del Llavero.
        if let old = workspace.deployProfile, old != profile {
            Deploy.setPassword("", for: old)
        }
        Deploy.save(profile, for: root)
        Deploy.setPassword(password, for: profile)
    }

    private func test() {
        isTesting = true
        testResult = nil
        let current = profile
        let secret = password
        Task {
            let error = await Deploy.testConnection(profile: current, password: secret)
            isTesting = false
            testResult = error == nil ? (true, String(localized: "Conexión correcta")) : (false, error ?? "")
        }
    }
}
