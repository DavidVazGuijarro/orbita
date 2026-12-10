import SwiftUI
import AppKit

/// Minimapa: vista en miniatura del documento a la derecha del editor.
struct MinimapView: NSViewRepresentable {
    let controller: EditorController

    func makeNSView(context: Context) -> MinimapNSView {
        MinimapNSView()
    }

    func updateNSView(_ view: MinimapNSView, context: Context) {
        view.attach(to: controller)
    }
}

final class MinimapNSView: NSView {
    private weak var controller: EditorController?
    private var lines: [(indent: Int, length: Int)] = []
    private var rebuildTask: Task<Void, Never>?
    private var isDragging = false

    private let lineHeight: CGFloat = 2.5
    private let charWidth: CGFloat = 1.1

    override var isFlipped: Bool { true }

    func attach(to controller: EditorController) {
        guard self.controller !== controller else {
            needsDisplay = true
            return
        }
        NotificationCenter.default.removeObserver(self)
        self.controller = controller

        NotificationCenter.default.addObserver(self, selector: #selector(textDidChange(_:)),
                                               name: NSText.didChangeNotification, object: controller.textView)
        controller.scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(didScroll(_:)),
                                               name: NSView.boundsDidChangeNotification, object: controller.scrollView.contentView)
        rebuildLines()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func textDidChange(_ notification: Notification) {
        rebuildTask?.cancel()
        rebuildTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.rebuildLines()
        }
    }

    @objc private func didScroll(_ notification: Notification) {
        needsDisplay = true
    }

    private func rebuildLines() {
        // En archivos enormes recorrer todo el texto bloquearía la interfaz: no se dibuja el minimapa.
        if (controller?.textView.textStorage?.length ?? 0) > 3_000_000 { lines = []; needsDisplay = true; return }
        guard let text = controller?.textView.string else { return }
        var result: [(indent: Int, length: Int)] = []
        result.reserveCapacity(1024)
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var indent = 0
            for character in line {
                if character == " " { indent += 1 }
                else if character == "\t" { indent += 4 }
                else { break }
            }
            let leading = line.prefix { $0 == " " || $0 == "\t" }.count
            result.append((indent: indent, length: line.count - leading))
            if result.count > 20_000 { break }
        }
        lines = result
        needsDisplay = true
    }

    /// Escala vertical para que el documento quepa si es muy largo.
    private var scale: CGFloat {
        let total = CGFloat(max(lines.count, 1)) * lineHeight
        return total > bounds.height && bounds.height > 0 ? bounds.height / total : 1
    }

    override func draw(_ dirtyRect: NSRect) {
        EditorTheme.background.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: 0, width: 1, height: bounds.height).fill()

        guard let controller else { return }
        let factor = scale
        let step = lineHeight * factor

        EditorTheme.foreground.withAlphaComponent(0.35).setFill()
        let maxWidth = bounds.width - 8
        for (index, line) in lines.enumerated() where line.length > 0 {
            let y = CGFloat(index) * step
            if y > dirtyRect.maxY { break }
            if y + step < dirtyRect.minY { continue }
            let x = 5 + CGFloat(line.indent) * charWidth
            let width = min(CGFloat(line.length) * charWidth, maxWidth - x)
            guard width > 0 else { continue }
            NSRect(x: x, y: y, width: width, height: max(step * 0.7, 0.5)).fill()
        }

        // Zona visible.
        let viewport = visibleViewportRect(controller: controller, step: step)
        NSColor.controlAccentColor.withAlphaComponent(0.12).setFill()
        viewport.fill()
        NSColor.controlAccentColor.withAlphaComponent(0.35).setStroke()
        let border = NSBezierPath(rect: viewport.insetBy(dx: 0.5, dy: 0.5))
        border.lineWidth = 1
        border.stroke()
    }

    private func visibleViewportRect(controller: EditorController, step: CGFloat) -> NSRect {
        let documentHeight = max(controller.textView.frame.height, 1)
        let visible = controller.scrollView.contentView.bounds
        let totalMini = CGFloat(max(lines.count, 1)) * step
        let y = visible.minY / documentHeight * totalMini
        let height = max(visible.height / documentHeight * totalMini, 8)
        return NSRect(x: 1, y: y, width: bounds.width - 1, height: height)
    }

    // MARK: - Ratón

    override func mouseDown(with event: NSEvent) {
        isDragging = true
        scroll(toMiniY: convert(event.locationInWindow, from: nil).y)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragging else { return }
        scroll(toMiniY: convert(event.locationInWindow, from: nil).y)
    }

    override func mouseUp(with event: NSEvent) {
        isDragging = false
    }

    private func scroll(toMiniY y: CGFloat) {
        guard let controller else { return }
        let step = lineHeight * scale
        let totalMini = CGFloat(max(lines.count, 1)) * step
        let fraction = min(max(y / max(totalMini, 1), 0), 1)
        let clip = controller.scrollView.contentView
        let documentHeight = controller.textView.frame.height
        let targetY = fraction * documentHeight - clip.bounds.height / 2
        let maxY = max(documentHeight - clip.bounds.height, 0)
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: min(max(targetY, 0), maxY)))
        controller.scrollView.reflectScrolledClipView(clip)
    }
}
