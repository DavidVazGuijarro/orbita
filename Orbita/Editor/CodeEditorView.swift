import SwiftUI
import AppKit

/// Muestra el editor (NSScrollView + NSTextView) del documento seleccionado.
/// El editor de cada documento se reutiliza al volver a su pestaña.
struct CodeEditorView: NSViewRepresentable {
    let document: EditorDocument
    let options: EditorOptions

    func makeNSView(context: Context) -> EditorHostView {
        EditorHostView()
    }

    func updateNSView(_ host: EditorHostView, context: Context) {
        let controller = document.editorController(options: options)
        controller.apply(options)
        host.show(controller.scrollView, focusing: controller.textView)
    }
}

final class EditorHostView: NSView {
    private weak var currentView: NSView?

    func show(_ view: NSView, focusing responder: NSView?) {
        guard view.superview !== self else { return }
        currentView?.removeFromSuperview()
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view)
        currentView = view

        guard let responder else { return }
        DispatchQueue.main.async { [weak self, weak responder] in
            guard let window = self?.window, let responder else { return }
            window.makeFirstResponder(responder)
        }
    }
}

/// Panel derecho del editor dividido: otra vista del documento elegido (comparte texto y deshacer).
struct SplitEditorView: NSViewRepresentable {
    let document: EditorDocument
    let options: EditorOptions

    final class Coordinator {
        weak var controller: EditorController?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> EditorHostView {
        EditorHostView()
    }

    func updateNSView(_ host: EditorHostView, context: Context) {
        let controller = document.editorController(options: options)
        controller.apply(options)
        if let previous = context.coordinator.controller, previous !== controller {
            previous.removeMirror()
        }
        context.coordinator.controller = controller
        let mirror = controller.makeMirror()
        host.show(mirror.scrollView, focusing: nil)
    }

    static func dismantleNSView(_ host: EditorHostView, coordinator: Coordinator) {
        coordinator.controller?.removeMirror()
        coordinator.controller = nil
    }
}
