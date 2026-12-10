import AppKit

/// Segunda vista del mismo documento para el editor dividido.
/// Comparte el NSTextStorage (el texto, el resaltado y los pliegues) y el deshacer con el editor principal.
@MainActor
final class MirrorEditor {
    let scrollView: NSScrollView
    let textView: CodeTextView
    let ruler: LineNumberRulerView
    private let layoutManager: NSLayoutManager
    private weak var controller: EditorController?
    private var wrapsLines = false

    init(controller: EditorController) {
        self.controller = controller
        let primary = controller.textView
        let storage = primary.textStorage ?? NSTextStorage()

        let layoutManager = NSLayoutManager()
        layoutManager.delegate = FoldingLayoutDelegate.shared
        storage.addLayoutManager(layoutManager)
        let huge = CGFloat.greatestFiniteMagnitude
        let container = NSTextContainer(containerSize: NSSize(width: huge, height: huge))
        container.widthTracksTextView = false
        container.lineFragmentPadding = primary.textContainer?.lineFragmentPadding ?? 4
        layoutManager.addTextContainer(container)

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 600))
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true

        let textView = CodeTextView(frame: NSRect(origin: .zero, size: scrollView.contentSize), textContainer: container)
        textView.minSize = .zero
        textView.maxSize = NSSize(width: huge, height: huge)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.autoresizingMask = [.width, .height]
        textView.textContainerInset = primary.textContainerInset
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.drawsBackground = true
        textView.extraCompletions = primary.extraCompletions
        textView.projectCompletions = primary.projectCompletions
        textView.onTab = primary.onTab
        textView.indentUnit = primary.indentUnit
        scrollView.documentView = textView

        let ruler = LineNumberRulerView(textView: textView, scrollView: scrollView)
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true

        self.layoutManager = layoutManager
        self.scrollView = scrollView
        self.textView = textView
        self.ruler = ruler

        // El controlador hace de delegado: marca cambios, sangra al pulsar Enter y comparte el deshacer.
        textView.delegate = controller
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        syncAppearance()
    }

    /// Copia fuente, colores y opciones del editor principal.
    func syncAppearance() {
        guard let controller else { return }
        let primary = controller.textView
        scrollView.appearance = controller.scrollView.appearance
        scrollView.backgroundColor = controller.scrollView.backgroundColor
        textView.backgroundColor = primary.backgroundColor
        textView.insertionPointColor = primary.insertionPointColor
        textView.font = primary.font
        textView.defaultParagraphStyle = primary.defaultParagraphStyle
        textView.typingAttributes = primary.typingAttributes
        textView.currentLineColor = primary.currentLineColor
        textView.highlightsCurrentLine = primary.highlightsCurrentLine
        textView.autoClosesBrackets = primary.autoClosesBrackets
        ruler.backgroundColor = controller.ruler.backgroundColor
        ruler.numberColor = controller.ruler.numberColor
        ruler.numberFont = controller.ruler.numberFont
        scrollView.rulersVisible = controller.scrollView.rulersVisible
        setWrapsLines(controller.wrapsLines)
        ruler.updateThickness()
        ruler.needsDisplay = true
        textView.needsDisplay = true
    }

    private func setWrapsLines(_ wraps: Bool) {
        guard wraps != wrapsLines, let container = textView.textContainer else { return }
        wrapsLines = wraps
        let huge = CGFloat.greatestFiniteMagnitude
        if wraps {
            scrollView.hasHorizontalScroller = false
            textView.isHorizontallyResizable = false
            textView.autoresizingMask = [.width]
            let width = scrollView.contentSize.width
            textView.setFrameSize(NSSize(width: width, height: textView.frame.height))
            container.containerSize = NSSize(width: width, height: huge)
            container.widthTracksTextView = true
        } else {
            container.widthTracksTextView = false
            container.containerSize = NSSize(width: huge, height: huge)
            textView.isHorizontallyResizable = true
            textView.autoresizingMask = [.width, .height]
            scrollView.hasHorizontalScroller = true
            textView.sizeToFit()
        }
    }

    /// Suelta la vista del texto compartido.
    func detach() {
        textView.delegate = nil
        if let storage = layoutManager.textStorage {
            storage.removeLayoutManager(layoutManager)
        }
        scrollView.removeFromSuperview()
    }
}
