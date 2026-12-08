import AppKit

/// Regla vertical con los números de línea (TextKit 1).
final class LineNumberRulerView: NSRulerView {
    private weak var textView: NSTextView?

    var numberFont: NSFont = .monospacedDigitSystemFont(ofSize: 11, weight: .regular) {
        didSet {
            updateThickness()
            needsDisplay = true
        }
    }

    var currentLine = 1
    var backgroundColor: NSColor = .textBackgroundColor
    var numberColor: NSColor = .tertiaryLabelColor
    /// Cambios respecto a git (se pintan como barras de color a la izquierda).
    var gitChanges: [GitLineChange] = [] {
        didSet { rebuildGitIndex() }
    }
    /// Línea con un error de sintaxis (punto rojo).
    var lintLine: Int?

    private var gitKinds: [Int: GitLineChange.Kind] = [:]

    private func rebuildGitIndex() {
        var index: [Int: GitLineChange.Kind] = [:]
        for change in gitChanges {
            for line in change.lines where index.count < 100_000 {
                index[line] = change.kind
            }
        }
        gitKinds = index
    }

    private static let addedColor = NSColor.systemGreen
    private static let modifiedColor = NSColor.systemBlue
    private static let deletedColor = NSColor.systemRed

    init(textView: NSTextView, scrollView: NSScrollView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 40
        // Desde macOS 14 las vistas no recortan por defecto: sin esto los números se salen por arriba.
        clipsToBounds = true

        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(contentDidScroll(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(foldsDidChange(_:)),
            name: .orbitaFoldsChanged,
            object: nil
        )
    }

    @objc private func foldsDidChange(_ notification: Notification) {
        guard let storage = textView?.textStorage, notification.object as AnyObject? === storage else { return }
        needsDisplay = true
    }

    // MARK: - Clic en el margen: plegar o desplegar

    override func mouseDown(with event: NSEvent) {
        guard let codeView = textView as? CodeTextView,
              let layoutManager = codeView.layoutManager,
              let textContainer = codeView.textContainer else {
            super.mouseDown(with: event)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        guard point.x >= ruleThickness - 16 else {
            super.mouseDown(with: event)
            return
        }
        let pointInText = codeView.convert(point, from: self)
        let origin = codeView.textContainerOrigin
        let containerPoint = NSPoint(x: 1, y: pointInText.y - origin.y)
        let length = (codeView.string as NSString).length
        guard length > 0 else { return }
        let glyphIndex = layoutManager.glyphIndex(for: containerPoint, in: textContainer)
        let characterIndex = min(layoutManager.characterIndexForGlyph(at: glyphIndex), length - 1)
        codeView.toggleFold(lineAt: characterIndex)
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func contentDidScroll(_ notification: Notification) {
        needsDisplay = true
    }

    override var isOpaque: Bool { true }

    func updateThickness() {
        guard let textView else { return }
        let lines = EditorController.lineNumber(at: (textView.string as NSString).length, in: textView.string as NSString)
        let digits = max(3, String(lines).count)
        let digitWidth = ("8" as NSString).size(withAttributes: [.font: numberFont]).width
        let width = ceil(CGFloat(digits) * digitWidth + 34)
        if abs(ruleThickness - width) > 0.5 {
            ruleThickness = width
            // Recoloca el texto junto a la regla; si no, el margen más ancho tapa los primeros caracteres.
            scrollView?.tile()
        }
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        backgroundColor.setFill()
        bounds.fill()

        NSColor.separatorColor.setFill()
        NSRect(x: bounds.maxX - 1, y: bounds.minY, width: 1, height: bounds.height).fill()

        guard let textView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return }

        let string = textView.string as NSString
        let origin = textView.textContainerOrigin

        let normalAttributes: [NSAttributedString.Key: Any] = [
            .font: numberFont,
            .foregroundColor: numberColor
        ]
        let currentAttributes: [NSAttributedString.Key: Any] = [
            .font: numberFont,
            .foregroundColor: numberColor.blended(withFraction: 0.6, of: .labelColor) ?? NSColor.labelColor
        ]

        let codeView = textView as? CodeTextView
        let foldStarts: Set<Int> = Set(codeView?.folds.map { $0.range.location } ?? [])

        func drawNumber(_ number: Int, fragmentRect: NSRect, lineRange: NSRange? = nil) {
            let rectInTextView = NSRect(x: 0, y: fragmentRect.minY + origin.y, width: 1, height: fragmentRect.height)
            let rectInRuler = convert(rectInTextView, from: textView)
            guard rectInRuler.maxY >= rect.minY - 50, rectInRuler.minY <= rect.maxY + 50 else { return }

            let label = "\(number)" as NSString
            let attributes = number == currentLine ? currentAttributes : normalAttributes
            let size = label.size(withAttributes: attributes)
            let point = NSPoint(
                x: ruleThickness - size.width - 16,
                y: rectInRuler.minY + (rectInRuler.height - size.height) / 2
            )
            label.draw(at: point, withAttributes: attributes)

            // Triángulo de plegado: ▸ plegado, ▾ plegable.
            if let lineRange, let codeView {
                let newline = NSMaxRange(lineRange) - 1
                let isFolded = foldStarts.contains(newline)
                if isFolded || (NSMaxRange(lineRange) < string.length && codeView.lineEndsWithOpener(lineRange)) {
                    let size: CGFloat = 7
                    let x = ruleThickness - 12
                    let midY = rectInRuler.midY
                    let triangle = NSBezierPath()
                    if isFolded {
                        triangle.move(to: NSPoint(x: x, y: midY - size / 2))
                        triangle.line(to: NSPoint(x: x + size * 0.8, y: midY))
                        triangle.line(to: NSPoint(x: x, y: midY + size / 2))
                    } else {
                        triangle.move(to: NSPoint(x: x, y: midY - size * 0.35))
                        triangle.line(to: NSPoint(x: x + size, y: midY - size * 0.35))
                        triangle.line(to: NSPoint(x: x + size / 2, y: midY + size * 0.45))
                    }
                    triangle.close()
                    (isFolded ? NSColor.controlAccentColor : numberColor).setFill()
                    triangle.fill()
                }
            }

            // Marca de git.
            if let kind = gitKinds[number] {
                let color: NSColor
                switch kind {
                case .added: color = Self.addedColor
                case .modified: color = Self.modifiedColor
                case .deleted: color = Self.deletedColor
                }
                color.setFill()
                if kind == .deleted {
                    let triangle = NSBezierPath()
                    let y = rectInRuler.maxY
                    triangle.move(to: NSPoint(x: 2, y: y - 4))
                    triangle.line(to: NSPoint(x: 7, y: y))
                    triangle.line(to: NSPoint(x: 2, y: y + 4))
                    triangle.close()
                    triangle.fill()
                } else {
                    NSRect(x: 2, y: rectInRuler.minY, width: 3, height: rectInRuler.height).fill()
                }
            }

            // Error de sintaxis.
            if lintLine == number {
                NSColor.systemRed.setFill()
                let diameter: CGFloat = 7
                NSBezierPath(ovalIn: NSRect(
                    x: 8,
                    y: rectInRuler.minY + (rectInRuler.height - diameter) / 2,
                    width: diameter,
                    height: diameter
                )).fill()
            }
        }

        if string.length == 0 {
            drawNumber(1, fragmentRect: layoutManager.extraLineFragmentRect)
            return
        }

        let visibleRect = textView.visibleRect
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let characterRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)

        var lineNumber = EditorController.lineNumber(at: characterRange.location, in: string)
        var index = string.lineRange(for: NSRange(location: characterRange.location, length: 0)).location
        let end = NSMaxRange(characterRange)

        while index < end && index < string.length {
            let lineRange = string.lineRange(for: NSRange(location: index, length: 0))
            // Las líneas ocultas por un pliegue no se numeran.
            if let storage = textView.textStorage,
               FoldingLayoutDelegate.foldID(in: storage, at: index) != nil,
               !FoldingLayoutDelegate.isFoldStart(in: storage, at: index) {
                lineNumber += 1
                index = NSMaxRange(lineRange)
                continue
            }
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: index)
            let fragmentRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
            drawNumber(lineNumber, fragmentRect: fragmentRect, lineRange: lineRange)
            lineNumber += 1
            index = NSMaxRange(lineRange)
        }

        // Última línea vacía tras un salto de línea final.
        if layoutManager.extraLineFragmentTextContainer != nil, end >= string.length {
            drawNumber(lineNumber, fragmentRect: layoutManager.extraLineFragmentRect)
        }
    }
}
