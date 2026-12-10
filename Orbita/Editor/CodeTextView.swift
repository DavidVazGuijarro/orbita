import AppKit

/// NSTextView con resaltado de la línea actual y cierre automático de paréntesis.
final class CodeTextView: NSTextView {
    var highlightsCurrentLine = true
    var autoClosesBrackets = true
    var currentLineColor: NSColor = EditorPalette.xcode.currentLine
    /// Palabras extra para autocompletar (palabras clave y funciones del lenguaje).
    var extraCompletions: () -> [String] = { [] }
    /// Nombres de funciones, clases y constantes del proyecto abierto.
    var projectCompletions: () -> [String] = { [] }
    /// Tab: expande snippets y abreviaturas Emmet. Devuelve true si lo ha tratado.
    var onTab: ((CodeTextView) -> Bool)?
    private var matchedBracketRanges: [NSRange] = []
    /// Unidad de sangría del documento (la pone el controlador).
    var indentUnit: () -> String = { "    " }

    // Multicursor: con dos o más rangos, la escritura se aplica en todos.
    var multiSelections: [NSRange] = []
    var isApplyingMultiSelection = false
    var isMultiCursor: Bool { multiSelections.count > 1 }

    static let bracketMatchColor = NSColor.systemYellow.withAlphaComponent(0.35)
    private static let openers: [String: String] = ["(": ")", "[": "]", "{": "}"]
    private static let closersToOpeners: [String: String] = [")": "(", "]": "[", "}": "{"]

    private static let pairs: [String: String] = ["(": ")", "[": "]", "{": "}"]
    private static let closers: Set<String> = [")", "]", "}"]

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard highlightsCurrentLine, !isMultiCursor,
              selectedRange().length == 0,
              let layoutManager else { return }

        let string = self.string as NSString
        let location = selectedRange().location
        var lineRect: NSRect

        if string.length == 0 || (location >= string.length && layoutManager.extraLineFragmentTextContainer != nil) {
            lineRect = layoutManager.extraLineFragmentRect
            if lineRect.height == 0 {
                lineRect.size.height = font?.boundingRectForFont.height ?? 16
            }
        } else {
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: min(location, max(string.length - 1, 0)))
            lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
        }

        let origin = textContainerOrigin
        let highlight = NSRect(x: 0, y: lineRect.minY + origin.y, width: bounds.width, height: lineRect.height)
        if highlight.intersects(rect) {
            currentLineColor.setFill()
            highlight.fill()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawFoldBadges(in: dirtyRect)
        if isMultiCursor { drawExtraSelections(in: dirtyRect) }
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        if !isApplyingMultiSelection, !stillSelecting {
            if ranges.count > 1 {
                // Selección en columna nativa (⌥ + arrastrar): pasa a multicursor.
                multiSelections = ranges.map(\.rangeValue).sorted { $0.location < $1.location }
            } else {
                multiSelections = []
            }
        }
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        needsDisplay = true
        if !stillSelecting {
            updateBracketMatch()
            if !isApplyingMultiSelection, ranges.count == 1 {
                unfoldIfHidden(ranges[0].rangeValue.location)
            }
        }
    }

    func matchingBracket(at index: Int, in text: NSString) -> Int? {
        guard index < text.length else { return nil }
        return findMatch(for: text.substring(with: NSRange(location: index, length: 1)), at: index, in: text)
    }

    // MARK: - Ratón (⌥⌘clic añade cursor; clic en «⋯» despliega)

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let badge = foldBadgeRects().first(where: { $0.rect.insetBy(dx: -2, dy: -2).contains(point) }) {
            unfold(badge.range)
            return
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command), flags.contains(.option), !flags.contains(.shift), !flags.contains(.control) {
            addCursor(at: characterIndexForInsertion(at: point))
            return
        }
        super.mouseDown(with: event)
    }

    // MARK: - Multicursor: edición

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        // Con varios cursores no se muestra la composición (tildes con tecla muerta):
        // el carácter final llega igualmente por insertText.
        if isMultiCursor { return }
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    }

    override func deleteForward(_ sender: Any?) {
        if isMultiCursor {
            multiDelete(forward: true)
            return
        }
        // Borrar hacia delante sobre un pliegue: primero se despliega.
        let selection = selectedRange()
        if selection.length == 0, let fold = folds.first(where: { $0.range.location == selection.location }) {
            unfold(fold.range)
            return
        }
        super.deleteForward(sender)
    }

    /// El texto escrito nunca hereda la marca de plegado.
    override var typingAttributes: [NSAttributedString.Key: Any] {
        get { super.typingAttributes }
        set {
            var attributes = newValue
            attributes.removeValue(forKey: .orbitaFold)
            super.typingAttributes = attributes
        }
    }

    override func insertNewline(_ sender: Any?) {
        if isMultiCursor {
            multiInsertNewline()
            return
        }
        super.insertNewline(sender)
    }

    override func insertTab(_ sender: Any?) {
        if isMultiCursor {
            multiInsert(indentUnit())
            return
        }
        if let onTab, selectedRanges.count == 1, onTab(self) { return }
        super.insertTab(sender)
    }

    override func moveLeft(_ sender: Any?) {
        if isMultiCursor { multiMove { range, _ in range.length > 0 ? range.location : max(range.location - 1, 0) }; return }
        super.moveLeft(sender)
    }

    override func moveRight(_ sender: Any?) {
        if isMultiCursor { multiMove { range, length in range.length > 0 ? NSMaxRange(range) : min(range.location + 1, length) }; return }
        super.moveRight(sender)
    }

    override func moveToBeginningOfLine(_ sender: Any?) {
        if isMultiCursor { multiMoveToLineEdge(end: false); return }
        super.moveToBeginningOfLine(sender)
    }

    override func moveToLeftEndOfLine(_ sender: Any?) {
        if isMultiCursor { multiMoveToLineEdge(end: false); return }
        super.moveToLeftEndOfLine(sender)
    }

    override func moveToEndOfLine(_ sender: Any?) {
        if isMultiCursor { multiMoveToLineEdge(end: true); return }
        super.moveToEndOfLine(sender)
    }

    override func moveToRightEndOfLine(_ sender: Any?) {
        if isMultiCursor { multiMoveToLineEdge(end: true); return }
        super.moveToRightEndOfLine(sender)
    }

    override func cancelOperation(_ sender: Any?) {
        // Esc con varios cursores: vuelve a uno solo. Si no, autocompletar (comportamiento normal).
        if isMultiCursor {
            collapseToPrimaryCursor()
            return
        }
        super.cancelOperation(sender)
    }

    // MARK: - Pareja de paréntesis

    private func updateBracketMatch() {
        guard let layoutManager else { return }
        for range in matchedBracketRanges where NSMaxRange(range) <= (string as NSString).length {
            layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: range)
        }
        matchedBracketRanges = []

        let selection = selectedRange()
        guard selection.length == 0 else { return }
        let text = string as NSString
        let length = text.length
        guard length > 0 else { return }

        // Mirar el carácter anterior al cursor y, si no es un paréntesis, el siguiente.
        var candidates: [Int] = []
        if selection.location > 0 { candidates.append(selection.location - 1) }
        if selection.location < length { candidates.append(selection.location) }

        for index in candidates {
            let character = text.substring(with: NSRange(location: index, length: 1))
            if let match = findMatch(for: character, at: index, in: text) {
                matchedBracketRanges = [NSRange(location: index, length: 1), NSRange(location: match, length: 1)]
                for range in matchedBracketRanges {
                    layoutManager.addTemporaryAttribute(.backgroundColor, value: Self.bracketMatchColor, forCharacterRange: range)
                }
                return
            }
        }
    }

    private func findMatch(for character: String, at index: Int, in text: NSString) -> Int? {
        // Comparación por unidades UTF-16: mucho más rápida que crear subcadenas.
        guard let own = character.utf16.first else { return nil }
        let limit = 200_000
        if let closerString = Self.openers[character], let closer = closerString.utf16.first {
            var depth = 0
            var position = index
            let end = min(text.length, index + limit)
            while position < end {
                let current = text.character(at: position)
                if current == own { depth += 1 }
                else if current == closer {
                    depth -= 1
                    if depth == 0 { return position }
                }
                position += 1
            }
        } else if let openerString = Self.closersToOpeners[character], let opener = openerString.utf16.first {
            var depth = 0
            var position = index
            let start = max(0, index - limit)
            while position >= start {
                let current = text.character(at: position)
                if current == own { depth += 1 }
                else if current == opener {
                    depth -= 1
                    if depth == 0 { return position }
                }
                position -= 1
            }
        }
        return nil
    }

    // MARK: - Autocompletar (Esc o ⌥Esc)

    override func completions(forPartialWordRange charRange: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>) -> [String]? {
        let text = string as NSString
        guard charRange.length > 0, NSMaxRange(charRange) <= text.length else { return nil }
        let partial = text.substring(with: charRange)
        let lowerPartial = partial.lowercased()

        var words = Set(extraCompletions())
        words.formUnion(projectCompletions())
        let scanLength = min(text.length, 300_000)
        if let regex = try? NSRegularExpression(pattern: #"[A-Za-z_$][A-Za-z0-9_$]{2,}"#) {
            regex.enumerateMatches(in: string, range: NSRange(location: 0, length: scanLength)) { match, _, stop in
                guard let match else { return }
                words.insert(text.substring(with: match.range))
                if words.count > 5_000 { stop.pointee = true }
            }
        }

        let results = words
            .filter { $0 != partial && $0.lowercased().hasPrefix(lowerPartial) }
            .sorted { lhs, rhs in
                let lhsExact = lhs.hasPrefix(partial)
                let rhsExact = rhs.hasPrefix(partial)
                if lhsExact != rhsExact { return lhsExact }
                if lhs.count != rhs.count { return lhs.count < rhs.count }
                return lhs < rhs
            }
        index.pointee = results.isEmpty ? -1 : 0
        return Array(results.prefix(60))
    }

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        if isMultiCursor, !hasMarkedText() {
            let text = (insertString as? String) ?? (insertString as? NSAttributedString)?.string ?? ""
            multiInsert(text)
            return
        }
        guard autoClosesBrackets, !hasMarkedText(), let typed = insertString as? String, typed.count == 1 else {
            super.insertText(insertString, replacementRange: replacementRange)
            return
        }

        let string = self.string as NSString
        let selection = replacementRange.location == NSNotFound ? selectedRange() : replacementRange

        // Saltar el cierre si ya está justo delante del cursor.
        if Self.closers.contains(typed), selection.length == 0, selection.location < string.length,
           string.substring(with: NSRange(location: selection.location, length: 1)) == typed {
            setSelectedRange(NSRange(location: selection.location + 1, length: 0))
            return
        }

        if let closer = Self.pairs[typed] {
            if selection.length > 0 {
                // Envolver la selección.
                let selected = string.substring(with: selection)
                super.insertText(typed + selected + closer, replacementRange: selection)
                setSelectedRange(NSRange(location: selection.location + 1, length: (selected as NSString).length))
                return
            }
            // Solo autocerrar si lo siguiente es fin de línea, espacio o un cierre.
            let nextIsFree: Bool = {
                guard selection.location < string.length else { return true }
                let next = string.substring(with: NSRange(location: selection.location, length: 1))
                return next == "\n" || next == " " || next == "\t" || Self.closers.contains(next)
            }()
            if nextIsFree {
                super.insertText(typed + closer, replacementRange: selection)
                setSelectedRange(NSRange(location: selection.location + 1, length: 0))
                return
            }
        }

        super.insertText(insertString, replacementRange: replacementRange)
    }

    override func deleteBackward(_ sender: Any?) {
        if isMultiCursor {
            multiDelete(forward: false)
            return
        }
        // Borrar justo detrás de un pliegue: primero se despliega.
        if selectedRange().length == 0, let fold = folds.first(where: { NSMaxRange($0.range) == selectedRange().location }) {
            unfold(fold.range)
            return
        }
        // Borrar el par vacío "()" de una vez.
        let selection = selectedRange()
        let string = self.string as NSString
        if autoClosesBrackets, selection.length == 0, selection.location > 0, selection.location < string.length {
            let previous = string.substring(with: NSRange(location: selection.location - 1, length: 1))
            let next = string.substring(with: NSRange(location: selection.location, length: 1))
            if Self.pairs[previous] == next {
                insertText("", replacementRange: NSRange(location: selection.location - 1, length: 2))
                return
            }
        }
        super.deleteBackward(sender)
    }
}
