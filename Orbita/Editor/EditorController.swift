import AppKit

/// Gestiona el NSTextView de un documento. Cada pestaña tiene el suyo, así se conservan
/// el deshacer, la selección y el scroll al cambiar de pestaña.
@MainActor
final class EditorController: NSObject, NSTextViewDelegate {
    let scrollView: NSScrollView
    let textView: CodeTextView
    let ruler: LineNumberRulerView
    private(set) weak var document: EditorDocument?
    private let highlighter = SyntaxHighlighter()
    private let textUndoManager = UndoManager()
    private var highlightTask: Task<Void, Never>?
    private(set) var fontSize: CGFloat
    private(set) var fontName: String
    private(set) var tabWidth: Int
    private(set) var wrapsLines = false
    private(set) var themeID = ""
    /// Segunda vista del mismo texto (editor dividido).
    private(set) var mirror: MirrorEditor?

    private var font: NSFont {
        EditorOptions(fontName: fontName, fontSize: fontSize, tabWidth: tabWidth, wrapsLines: false,
                      showLineNumbers: true, highlightCurrentLine: true, autoCloseBrackets: true).makeFont()
    }

    /// Unidad de sangría según el documento (tabulador o N espacios).
    var indentString: String {
        (document?.usesTabs ?? false) ? "\t" : String(repeating: " ", count: tabWidth)
    }

    private var paragraphStyle = NSParagraphStyle.default

    init(document: EditorDocument, text: String, options: EditorOptions) {
        self.document = document
        self.fontSize = options.fontSize
        self.fontName = options.fontName
        self.tabWidth = options.tabWidth

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        // TextKit 1: necesario para la regla de números de línea con NSLayoutManager.
        let textView = CodeTextView(usingTextLayoutManager: false)
        textView.frame = NSRect(origin: .zero, size: scrollView.contentSize)
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.autoresizingMask = [.width, .height]
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.lineFragmentPadding = 4
        textView.textContainerInset = NSSize(width: 4, height: 6)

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
        textView.backgroundColor = .textBackgroundColor
        textView.insertionPointColor = .controlAccentColor
        textView.textColor = .textColor

        scrollView.documentView = textView

        let ruler = LineNumberRulerView(textView: textView, scrollView: scrollView)

        self.scrollView = scrollView
        self.textView = textView
        self.ruler = ruler
        super.init()

        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true

        textView.delegate = self
        textView.string = text
        textView.extraCompletions = { [weak self] in
            Completions.words(for: self?.document?.language ?? .plain)
        }
        textView.projectCompletions = { ProjectIndex.shared.names }
        textView.onTab = { [weak self] view in
            SnippetEngine.handleTab(view, language: self?.document?.language ?? .plain, unit: self?.indentString ?? "    ")
        }
        textView.indentUnit = { [weak self] in self?.indentString ?? "    " }
        textView.layoutManager?.delegate = FoldingLayoutDelegate.shared
        applyFont()
        ruler.updateThickness()
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        apply(options)
    }

    // MARK: - Ajustes

    func apply(_ options: EditorOptions) {
        if options.fontSize != fontSize || options.fontName != fontName || options.tabWidth != tabWidth {
            fontSize = options.fontSize
            fontName = options.fontName
            tabWidth = options.tabWidth
            applyFont()
        }
        if options.themeID != themeID {
            themeID = options.themeID
            applyTheme()
        }
        setWrapsLines(options.wrapsLines)
        if scrollView.rulersVisible != options.showLineNumbers {
            scrollView.rulersVisible = options.showLineNumbers
        }
        do {
            let codeView = textView
            codeView.autoClosesBrackets = options.autoCloseBrackets
            if codeView.highlightsCurrentLine != options.highlightCurrentLine {
                codeView.highlightsCurrentLine = options.highlightCurrentLine
                codeView.needsDisplay = true
            }
        }
        mirror?.syncAppearance()
    }

    // MARK: - Editor dividido

    func makeMirror() -> MirrorEditor {
        if let mirror { return mirror }
        let created = MirrorEditor(controller: self)
        mirror = created
        return created
    }

    func removeMirror() {
        mirror?.detach()
        mirror = nil
    }

    var isMirrorFocused: Bool {
        guard let mirror else { return false }
        return mirror.textView.window?.firstResponder === mirror.textView
    }

    /// Vista donde se aplican los comandos: la del panel derecho si tiene el foco.
    var editingView: CodeTextView {
        isMirrorFocused ? (mirror?.textView ?? textView) : textView
    }

    var editingScrollView: NSScrollView {
        isMirrorFocused ? (mirror?.scrollView ?? scrollView) : scrollView
    }

    // MARK: - Tema

    private func applyTheme() {
        let palette = EditorTheme.current
        if let isDark = palette.isDark {
            scrollView.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            textView.insertionPointColor = palette.foreground
        } else {
            scrollView.appearance = nil
            textView.insertionPointColor = .controlAccentColor
        }
        scrollView.backgroundColor = palette.background
        textView.backgroundColor = palette.background
        textView.typingAttributes[.foregroundColor] = palette.foreground
        textView.currentLineColor = palette.currentLine
        ruler.backgroundColor = palette.background
        ruler.numberColor = palette.gutterText
        ruler.needsDisplay = true
        textView.needsDisplay = true
        mirror?.syncAppearance()
        rehighlightNow()
    }

    // MARK: - Marcas del margen (git y errores)

    func setGitChanges(_ changes: [GitLineChange]) {
        ruler.gitChanges = changes
        ruler.needsDisplay = true
    }

    func setLintError(line: Int?) {
        ruler.lintLine = line
        ruler.needsDisplay = true
    }

    // MARK: - Ajuste de líneas

    func setWrapsLines(_ wraps: Bool) {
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
        ruler.needsDisplay = true
    }

    // MARK: - Recargar desde disco

    /// Sustituye todo el texto (p. ej. el archivo cambió fuera de Órbita). Vacía el historial de deshacer.
    func replaceAllText(_ text: String) {
        let selection = textView.selectedRange()
        textView.string = text
        textUndoManager.removeAllActions()
        let length = (text as NSString).length
        let location = min(selection.location, length)
        textView.setSelectedRange(NSRange(location: location, length: 0))
        ruler.updateThickness()
        ruler.needsDisplay = true
        rehighlightNow()
    }

    // MARK: - Fuente

    func setFontSize(_ size: CGFloat) {
        guard size != fontSize else { return }
        fontSize = size
        applyFont()
    }

    private func applyFont() {
        let font = self.font
        let style = NSMutableParagraphStyle()
        let spaceWidth = (" " as NSString).size(withAttributes: [.font: font]).width
        style.defaultTabInterval = spaceWidth * CGFloat(tabWidth)
        style.tabStops = []
        paragraphStyle = style

        textView.font = font
        textView.defaultParagraphStyle = style
        textView.typingAttributes = [
            .font: font,
            .foregroundColor: EditorTheme.foreground,
            .paragraphStyle: style
        ]
        ruler.numberFont = NSFont.monospacedDigitSystemFont(ofSize: max(9, fontSize - 2), weight: .regular)
        mirror?.syncAppearance()
        rehighlightNow()
    }

    // MARK: - Resaltado

    func rehighlightNow() {
        highlightTask?.cancel()
        guard let storage = textView.textStorage, let document else { return }
        // No tocar los atributos mientras se compone un carácter (tildes, ñ con teclas muertas…).
        if textView.hasMarkedText() {
            scheduleHighlight()
            return
        }
        highlighter.highlight(storage, language: document.language, font: font, paragraphStyle: paragraphStyle)
    }

    private func scheduleHighlight() {
        highlightTask?.cancel()
        highlightTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            self?.rehighlightNow()
        }
    }

    // MARK: - NSTextViewDelegate

    func undoManager(for view: NSTextView) -> UndoManager? {
        textUndoManager
    }

    func textDidChange(_ notification: Notification) {
        if let document {
            if !document.isDirty { document.isDirty = true }
            document.editVersion &+= 1
        }
        ruler.updateThickness()
        ruler.needsDisplay = true
        mirror?.ruler.updateThickness()
        mirror?.ruler.needsDisplay = true
        scheduleHighlight()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        updateCursorPosition(in: (notification.object as? NSTextView) ?? textView)
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        // Con varios cursores, el propio CodeTextView se encarga.
        if (textView as? CodeTextView)?.isMultiCursor == true { return false }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            insertNewlineKeepingIndent(in: textView)
            return true
        }
        if commandSelector == #selector(NSResponder.insertTab(_:)) {
            let unit = indentString
            textView.insertText(unit, replacementRange: textView.selectedRange())
            return true
        }
        return false
    }

    private func insertNewlineKeepingIndent(in textView: NSTextView) {
        let string = textView.string as NSString
        let selection = textView.selectedRange()
        let lineRange = string.lineRange(for: NSRange(location: selection.location, length: 0))
        let beforeCursor = string.substring(with: NSRange(location: lineRange.location, length: selection.location - lineRange.location))
        var indent = String(beforeCursor.prefix { $0 == " " || $0 == "\t" })

        // Si la línea acaba en { [ ( o :, añade un nivel más de sangría.
        let baseIndent = indent
        let trimmed = beforeCursor.trimmingCharacters(in: .whitespaces)
        if let last = trimmed.last, "{[(".contains(last) || (last == ":" && document?.language == .python) {
            indent += indentString

            // Entre un par recién abierto, p. ej. {|}: el cierre baja a su propia línea.
            let pairs: [Character: String] = ["{": "}", "[": "]", "(": ")"]
            let afterLocation = NSMaxRange(selection)
            if let closer = pairs[last], afterLocation < string.length,
               string.substring(with: NSRange(location: afterLocation, length: 1)) == closer {
                let inserted = "\n" + indent + "\n" + baseIndent
                textView.insertText(inserted, replacementRange: selection)
                let cursor = selection.location + (("\n" + indent) as NSString).length
                textView.setSelectedRange(NSRange(location: cursor, length: 0))
                return
            }
        }
        textView.insertText("\n" + indent, replacementRange: selection)
    }

    // MARK: - Cursor

    private func updateCursorPosition(in view: NSTextView? = nil) {
        guard let document else { return }
        let textView = view ?? self.textView
        let ruler = (mirror != nil && textView === mirror?.textView) ? (mirror?.ruler ?? self.ruler) : self.ruler
        let string = textView.string as NSString
        let location = min(textView.selectedRange().location, string.length)
        let line = Self.lineNumber(at: location, in: string)
        let lineStart = string.lineRange(for: NSRange(location: location, length: 0)).location
        let column = location - lineStart + 1

        if document.cursorLine != line { document.cursorLine = line }
        if document.cursorColumn != column { document.cursorColumn = column }
        if ruler.currentLine != line {
            ruler.currentLine = line
            ruler.needsDisplay = true
        }
    }

    /// Número de línea (empezando en 1) de una posición UTF-16.
    static func lineNumber(at location: Int, in string: NSString) -> Int {
        var line = 1
        var position = 0
        let end = min(location, string.length)
        while position < end {
            let found = string.range(of: "\n", options: .literal, range: NSRange(location: position, length: end - position))
            if found.location == NSNotFound { break }
            line += 1
            position = found.location + 1
        }
        return line
    }
}
