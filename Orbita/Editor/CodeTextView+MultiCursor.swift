import AppKit

/// Multicursor: varios puntos de inserción o selecciones que se editan a la vez.
extension CodeTextView {
    /// Rangos activos (uno solo si no hay multicursor).
    var activeRanges: [NSRange] {
        isMultiCursor ? multiSelections : [selectedRange()]
    }

    /// Fija los cursores. `primary` es el que sigue la vista (por defecto, el último).
    func setCursors(_ ranges: [NSRange], primary: NSRange? = nil) {
        let length = (string as NSString).length
        var cleaned: [NSRange] = []
        for range in ranges.sorted(by: { $0.location < $1.location }) {
            let location = min(max(range.location, 0), length)
            let clamped = NSRange(location: location, length: min(max(range.length, 0), length - location))
            if let last = cleaned.last, clamped.location <= NSMaxRange(last), !(last.length == 0 && clamped.length == 0 && clamped.location != last.location) {
                // Se solapan o coinciden: se unen.
                let end = max(NSMaxRange(last), NSMaxRange(clamped))
                cleaned[cleaned.count - 1] = NSRange(location: last.location, length: end - last.location)
            } else {
                cleaned.append(clamped)
            }
        }
        if cleaned.isEmpty { cleaned = [NSRange(location: 0, length: 0)] }

        isApplyingMultiSelection = true
        defer { isApplyingMultiSelection = false }
        if cleaned.count == 1 {
            multiSelections = []
            setSelectedRange(cleaned[0])
        } else {
            multiSelections = cleaned
            let main = primary.flatMap { wanted in cleaned.first { NSLocationInRange(wanted.location, $0) || $0.location == wanted.location } } ?? cleaned[cleaned.count - 1]
            setSelectedRange(main)
            scrollRangeToVisible(main)
        }
        needsDisplay = true
    }

    func collapseToPrimaryCursor() {
        setCursors([selectedRange()])
    }

    // MARK: - Añadir cursores

    func addCursor(at location: Int) {
        var ranges = activeRanges
        let caret = NSRange(location: location, length: 0)
        if let existing = ranges.firstIndex(where: { $0.length == 0 && $0.location == location }), ranges.count > 1 {
            ranges.remove(at: existing)
            setCursors(ranges)
        } else {
            ranges.append(caret)
            setCursors(ranges, primary: caret)
        }
    }

    /// Añade un cursor en la línea de arriba o de abajo, en la misma columna.
    func addCursorVertically(up: Bool) {
        let text = string as NSString
        let ranges = activeRanges
        guard let reference = up ? ranges.first : ranges.last else { return }
        let lineRange = text.lineRange(for: NSRange(location: reference.location, length: 0))
        let column = reference.location - lineRange.location

        let targetLine: NSRange
        if up {
            guard lineRange.location > 0 else { NSSound.beep(); return }
            targetLine = text.lineRange(for: NSRange(location: lineRange.location - 1, length: 0))
        } else {
            guard NSMaxRange(lineRange) < text.length || (NSMaxRange(lineRange) == text.length && text.length > 0 && text.character(at: text.length - 1) == 10) else {
                NSSound.beep()
                return
            }
            targetLine = text.lineRange(for: NSRange(location: NSMaxRange(lineRange), length: 0))
        }
        var contentLength = targetLine.length
        if contentLength > 0, NSMaxRange(targetLine) <= text.length, text.character(at: NSMaxRange(targetLine) - 1) == 10 {
            contentLength -= 1
        }
        let caret = NSRange(location: targetLine.location + min(column, contentLength), length: 0)
        setCursors(ranges + [caret], primary: caret)
    }

    /// ⌘D: selecciona la palabra o la siguiente aparición del texto seleccionado.
    func selectNextOccurrence() {
        let text = string as NSString
        let ranges = activeRanges
        let primary = selectedRange()

        if primary.length == 0 {
            let word = selectionRange(forProposedRange: primary, granularity: .selectByWord)
            guard word.length > 0 else { NSSound.beep(); return }
            let trimmed = text.substring(with: word).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { NSSound.beep(); return }
            var others = ranges
            others.removeAll { $0.location == primary.location && $0.length == 0 }
            setCursors(others + [word], primary: word)
            return
        }

        let needle = text.substring(with: primary)
        let start = ranges.map(NSMaxRange).max() ?? NSMaxRange(primary)
        var found = text.range(of: needle, options: .literal, range: NSRange(location: start, length: text.length - start))
        if found.location == NSNotFound {
            found = text.range(of: needle, options: .literal, range: NSRange(location: 0, length: min(start, text.length)))
        }
        guard found.location != NSNotFound, !ranges.contains(where: { $0 == found }) else {
            NSSound.beep()
            return
        }
        setCursors(ranges + [found], primary: found)
    }

    /// Selecciona todas las apariciones del texto seleccionado.
    func selectAllOccurrences() {
        let text = string as NSString
        var primary = selectedRange()
        if primary.length == 0 {
            primary = selectionRange(forProposedRange: primary, granularity: .selectByWord)
        }
        guard primary.length > 0 else { NSSound.beep(); return }
        let needle = text.substring(with: primary)
        var ranges: [NSRange] = []
        var searchRange = NSRange(location: 0, length: text.length)
        while ranges.count < 2_000 {
            let found = text.range(of: needle, options: .literal, range: searchRange)
            if found.location == NSNotFound { break }
            ranges.append(found)
            let next = NSMaxRange(found)
            searchRange = NSRange(location: next, length: text.length - next)
        }
        setCursors(ranges, primary: primary)
    }

    // MARK: - Editar en todos los cursores

    /// Aplica una sustitución por cada cursor, con un solo paso de deshacer.
    func multiEdit(actionName: String, _ makeEdit: (NSRange, NSString) -> (range: NSRange, text: String)) {
        let text = string as NSString
        var edits: [(range: NSRange, text: String)] = []
        for range in activeRanges.sorted(by: { $0.location < $1.location }) {
            let edit = makeEdit(range, text)
            if let previous = edits.last, edit.range.location < NSMaxRange(previous.range) { continue }
            edits.append(edit)
        }
        guard !edits.isEmpty, let storage = textStorage else { return }

        let ranges = edits.map { NSValue(range: $0.range) }
        let strings = edits.map { $0.text }
        guard shouldChangeText(inRanges: ranges, replacementStrings: strings) else { return }

        var attributes = typingAttributes
        attributes.removeValue(forKey: .orbitaFold)
        storage.beginEditing()
        for edit in edits.reversed() {
            storage.replaceCharacters(in: edit.range, with: NSAttributedString(string: edit.text, attributes: attributes))
        }
        storage.endEditing()
        didChangeText()
        undoManager?.setActionName(actionName)

        var carets: [NSRange] = []
        var delta = 0
        for edit in edits {
            let inserted = (edit.text as NSString).length
            carets.append(NSRange(location: edit.range.location + delta + inserted, length: 0))
            delta += inserted - edit.range.length
        }
        setCursors(carets)
    }

    func multiInsert(_ insertion: String) {
        multiEdit(actionName: String(localized: "Escribir")) { range, _ in (range, insertion) }
    }

    func multiDelete(forward: Bool) {
        multiEdit(actionName: String(localized: "Borrado")) { range, text in
            if range.length > 0 { return (range, "") }
            if forward {
                guard range.location < text.length else { return (range, "") }
                return (text.rangeOfComposedCharacterSequence(at: range.location), "")
            }
            guard range.location > 0 else { return (range, "") }
            return (text.rangeOfComposedCharacterSequence(at: range.location - 1), "")
        }
    }

    func multiInsertNewline() {
        multiEdit(actionName: String(localized: "Escribir")) { range, text in
            let lineRange = text.lineRange(for: NSRange(location: range.location, length: 0))
            let line = text.substring(with: NSRange(location: lineRange.location, length: range.location - lineRange.location))
            let indent = String(line.prefix { $0 == " " || $0 == "\t" })
            return (range, "\n" + indent)
        }
    }

    // MARK: - Mover todos los cursores

    func multiMove(_ transform: (NSRange, Int) -> Int) {
        let length = (string as NSString).length
        setCursors(activeRanges.map { NSRange(location: transform($0, length), length: 0) })
    }

    func multiMoveToLineEdge(end: Bool) {
        let text = string as NSString
        setCursors(activeRanges.map { range in
            let lineRange = text.lineRange(for: NSRange(location: range.location, length: 0))
            if !end {
                // Primero al primer carácter no blanco; si ya está ahí, al principio de la línea.
                var firstText = lineRange.location
                while firstText < NSMaxRange(lineRange), [32, 9].contains(text.character(at: firstText)) { firstText += 1 }
                return NSRange(location: range.location == firstText ? lineRange.location : firstText, length: 0)
            }
            var lineEnd = NSMaxRange(lineRange)
            if lineEnd > lineRange.location, lineEnd <= text.length, text.character(at: lineEnd - 1) == 10 { lineEnd -= 1 }
            return NSRange(location: lineEnd, length: 0)
        })
    }

    // MARK: - Dibujo de los cursores extra

    func drawExtraSelections(in dirtyRect: NSRect) {
        guard let layoutManager, let textContainer else { return }
        let text = string as NSString
        let origin = textContainerOrigin
        let primary = selectedRanges.count == 1 ? selectedRange() : nil

        for range in multiSelections {
            if range.length > 0 {
                // La principal ya la dibuja NSTextView.
                if let primary, range == primary { continue }
                let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                NSColor.selectedTextBackgroundColor.withAlphaComponent(0.5).setFill()
                layoutManager.enumerateEnclosingRects(
                    forGlyphRange: glyphRange,
                    withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                    in: textContainer
                ) { rect, _ in
                    rect.offsetBy(dx: origin.x, dy: origin.y).fill()
                }
                continue
            }
            if let primary, primary == range { continue }
            var caret = caretRect(at: range.location, text: text, layoutManager: layoutManager, textContainer: textContainer)
            caret.origin.x += origin.x
            caret.origin.y += origin.y
            guard caret.intersects(dirtyRect.insetBy(dx: -2, dy: -2)) else { continue }
            insertionPointColor.setFill()
            NSRect(x: caret.minX, y: caret.minY, width: 2, height: caret.height).fill()
        }
    }

    private func caretRect(at location: Int, text: NSString, layoutManager: NSLayoutManager, textContainer: NSTextContainer) -> NSRect {
        let lineHeight = layoutManager.defaultLineHeight(for: font ?? .monospacedSystemFont(ofSize: 13, weight: .regular))
        if text.length == 0 {
            let extra = layoutManager.extraLineFragmentRect
            return NSRect(x: extra.minX, y: extra.minY, width: 2, height: extra.height > 0 ? extra.height : lineHeight)
        }
        if location >= text.length {
            if text.character(at: text.length - 1) == 10, layoutManager.extraLineFragmentTextContainer != nil {
                let extra = layoutManager.extraLineFragmentRect
                return NSRect(x: extra.minX + textContainer.lineFragmentPadding, y: extra.minY, width: 2, height: extra.height)
            }
            let glyphRange = layoutManager.glyphRange(forCharacterRange: NSRange(location: text.length - 1, length: 1), actualCharacterRange: nil)
            let rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            return NSRect(x: rect.maxX, y: rect.minY, width: 2, height: rect.height)
        }
        let glyphRange = layoutManager.glyphRange(forCharacterRange: NSRange(location: location, length: 1), actualCharacterRange: nil)
        let rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
        return NSRect(x: rect.minX, y: fragment.minY, width: 2, height: fragment.height)
    }
}
