import SwiftUI
import AppKit

/// Visor de imágenes (en lugar de «archivo binario»).
struct ImageFileView: View {
    let url: URL

    static let extensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tif", "tiff", "bmp", "ico", "icns"]

    static func isImage(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
    }

    @State private var image: NSImage?
    @State private var pixelSize: CGSize = .zero
    @State private var fileSize: Int64 = 0
    @State private var zoom: CGFloat = 1
    @State private var fitToWindow = true
    @State private var checkerboard = true

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                ScrollView([.horizontal, .vertical]) {
                    if let image {
                        let size = displaySize(for: geometry.size)
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(zoom > 2 && !fitToWindow ? .none : .high)
                            .frame(width: size.width, height: size.height)
                            .background(checkerboard ? AnyView(Checkerboard()) : AnyView(Color.clear))
                            .shadow(color: .black.opacity(0.15), radius: 3)
                            .padding(20)
                            .frame(minWidth: geometry.size.width, minHeight: geometry.size.height)
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "photo")
                                .font(.system(size: 40, weight: .light))
                                .foregroundStyle(.tertiary)
                            Text("No se puede mostrar esta imagen")
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: geometry.size.width, height: geometry.size.height)
                    }
                }
            }
            .background(Color(nsColor: .underPageBackgroundColor))

            Divider()

            HStack(spacing: 12) {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
                Text(info)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Toggle(isOn: $checkerboard) {
                    Image(systemName: "checkerboard.rectangle")
                }
                .toggleStyle(.button)
                .help("Fondo de cuadros para ver la transparencia")
                Button {
                    fitToWindow = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .help("Ajustar a la ventana")
                Button {
                    fitToWindow = false
                    zoom = 1
                } label: {
                    Text("1:1")
                }
                .help("Tamaño real")
                Button {
                    setZoom(zoom / 1.5)
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                }
                Button {
                    setZoom(zoom * 1.5)
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                }
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Image(systemName: "arrow.up.forward.app")
                }
                .help("Abrir con la app predeterminada")
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .padding(.horizontal, 10)
            .frame(height: 26)
        }
        .task(id: url) { load() }
    }

    private var info: String {
        guard image != nil else { return url.lastPathComponent }
        let bytes = ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
        let scale = fitToWindow ? String(localized: "ajustada") : "\(Int((zoom * 100).rounded())) %"
        return "\(Int(pixelSize.width)) × \(Int(pixelSize.height)) px · \(bytes) · \(scale)"
    }

    private func setZoom(_ value: CGFloat) {
        if fitToWindow { zoom = 1 }
        fitToWindow = false
        zoom = min(32, max(0.05, value))
    }

    private func displaySize(for available: CGSize) -> CGSize {
        guard pixelSize.width > 0, pixelSize.height > 0 else { return .zero }
        // Los píxeles se muestran en puntos (una imagen @2x se ve a su tamaño en pantalla Retina).
        let scaleFactor = NSScreen.main?.backingScaleFactor ?? 2
        let natural = CGSize(width: pixelSize.width / scaleFactor, height: pixelSize.height / scaleFactor)
        if fitToWindow {
            let maxWidth = max(1, available.width - 40)
            let maxHeight = max(1, available.height - 40)
            let ratio = min(1, min(maxWidth / natural.width, maxHeight / natural.height))
            return CGSize(width: natural.width * ratio, height: natural.height * ratio)
        }
        return CGSize(width: natural.width * zoom, height: natural.height * zoom)
    }

    private func load() {
        let loaded = NSImage(contentsOf: url)
        image = loaded
        let bytes: Int? = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        fileSize = Int64(bytes ?? 0)
        if let rep = loaded?.representations.max(by: { $0.pixelsWide < $1.pixelsWide }), rep.pixelsWide > 0 {
            pixelSize = CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        } else {
            pixelSize = loaded?.size ?? .zero
        }
        fitToWindow = true
        zoom = 1
    }
}

/// Fondo de cuadros grises para imágenes con transparencia.
private struct Checkerboard: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 8
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            var y: CGFloat = 0
            var row = 0
            while y < size.height {
                var x: CGFloat = row % 2 == 0 ? 0 : cell
                while x < size.width {
                    context.fill(Path(CGRect(x: x, y: y, width: cell, height: cell)), with: .color(Color(white: 0.88)))
                    x += cell * 2
                }
                y += cell
                row += 1
            }
        }
    }
}
