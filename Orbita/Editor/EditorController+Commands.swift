import AppKit

/// Comandos de edición del menú «Editor».
extension EditorController {
    private var nsString: NSString { editingView.string as NSString }


    /// Rango de líneas completas que toca la selección. Si la selección acaba justo al
    /// principio de una línea, esa línea no se incluye.
    private func selectedLinesRange() -> NSRange {
        let selection = editingView.selectedRange()
        var effective = selection
        if selection.length > 0 {
            let lastIndex = NSMaxRange(selection) - 1
            if lastIndex >= 0, lastIndex < nsString.length,
               nsString.substring(with: NSRange(location: lastIndex, length: 1)) == "\n" {
                effective.length -= 1
            }
        }
        return nsString.lineRange(for: effective)
    }

    /// Sustituye texto registrando deshacer y avisando del cambio.
    private func replace(_ range: NSRange, with text: String, select newSelection: NSRange, actionName: String) {
        guard editingView.shouldChangeText(in: range, replacementString: text) else { return }
        editingView.textStorage?.replaceCharacters(in: range, with: NSAttributedString(string: text, attributes: editingView.typingAttributes))
        editingView.didChangeText()
        editingView.undoManager?.setActionName(actionName)
        let length = nsString.length
        let location = min(max(newSelection.location, 0), length)
        let selectionLength = min(max(newSelection.length, 0), length - location)
        editingView.setSelectedRange(NSRange(location: location, length: selectionLength))
        editingView.scrollRangeToVisible(editingView.selectedRange())
    }

    /// Sustituye todo el texto (formatear, reemplazar en el proyecto) dejando el cursor cerca de donde estaba.
    func replaceDocumentText(_ text: String, actionName: String) {
        let previous = editingView.selectedRange()
        let visible = editingScrollView.contentView.bounds.origin
        replace(NSRange(location: 0, length: nsString.length), with: text,
                select: NSRange(location: previous.location, length: 0), actionName: actionName)
        editingScrollView.contentView.scroll(to: visible)
        editingScrollView.reflectScrolledClipView(editingScrollView.contentView)
    }

    private func utf16Length(_ text: String) -> Int {
        (text as NSString).length
    }

    // MARK: - Comentar

    func toggleComment() {
        guard let markers = document?.language.commentMarkers else {
            NSSound.beep()
            return
        }
        let selection = editingView.selectedRange()
        let linesRange = selectedLinesRange()
        let original = nsString.substring(with: linesRange)
        let endsWithNewline = original.hasSuffix("\n")
        var lines = original.components(separatedBy: "\n")
        if endsWithNewline { lines.removeLast() }

        let prefix = markers.prefix
        let suffix = markers.suffix
        let contentLines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !contentLines.isEmpty else { return }

        let allCommented = contentLines.allSatisfy { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.hasPrefix(prefix) && (suffix.isEmpty || trimmed.hasSuffix(suffix))
        }

        let newLines: [String]
        if allCommented {
            newLines = lines.map { line in
                guard let prefixRange = line.range(of: prefix) else { return line }
                var result = line
                var afterPrefix = prefixRange.upperBound
                if afterPrefix < result.endIndex, result[afterPrefix] == " " {
                    afterPrefix = result.index(after: afterPrefix)
                }
                result.removeSubrange(prefixRange.lowerBound..<afterPrefix)
                if !suffix.isEmpty, let suffixRange = result.range(of: suffix, options: .backwards) {
                    var beforeSuffix = suffixRange.lowerBound
                    if beforeSuffix > result.startIndex {
                        let previous = result.index(before: beforeSuffix)
                        if result[previous] == " " { beforeSuffix = previous }
                    }
                    result.removeSubrange(beforeSuffix..<suffixRange.upperBound)
                }
                return result
            }
        } else {
            let minIndent = contentLines
                .map { $0.prefix { $0 == " " || $0 == "\t" }.count }
                .min() ?? 0
            newLines = lines.map { line in
                guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return line }
                let index = line.index(line.startIndex, offsetBy: minIndent)
                var result = line
                result.insert(contentsOf: prefix + " ", at: index)
                if !suffix.isEmpty { result += " " + suffix }
                return result
            }
        }

        var replacement = newLines.joined(separator: "\n")
        if endsWithNewline { replacement += "\n" }

        let newSelection: NSRange
        if selection.length == 0 {
            // Mantener el cursor a la misma distancia del final de la línea.
            let fromEnd = NSMaxRange(linesRange) - selection.location
            newSelection = NSRange(location: linesRange.location + utf16Length(replacement) - fromEnd, length: 0)
        } else {
            let trailing = endsWithNewline ? 1 : 0
            newSelection = NSRange(location: linesRange.location, length: utf16Length(replacement) - trailing)
        }
        replace(linesRange, with: replacement, select: newSelection, actionName: String(localized: "Comentar"))
    }

    // MARK: - Sangría

    func shiftIndent(right: Bool) {
        let selection = editingView.selectedRange()
        let linesRange = selectedLinesRange()
        let original = nsString.substring(with: linesRange)
        let endsWithNewline = original.hasSuffix("\n")
        var lines = original.components(separatedBy: "\n")
        if endsWithNewline { lines.removeLast() }

        let unit = indentString
        var firstLineDelta = 0
        let newLines = lines.enumerated().map { index, line -> String in
            if right {
                guard !line.isEmpty else { return line }
                if index == 0 { firstLineDelta = utf16Length(unit) }
                return unit + line
            }
            var result = line
            if result.hasPrefix("\t") {
                result.removeFirst()
                if index == 0 { firstLineDelta = -1 }
            } else {
                let spaces = min(tabWidth, result.prefix { $0 == " " }.count)
                result.removeFirst(spaces)
                if index == 0 { firstLineDelta = -spaces }
            }
            return result
        }

        var replacement = newLines.joined(separator: "\n")
        if endsWithNewline { replacement += "\n" }
        guard replacement != original else { return }

        let newSelection: NSRange
        if selection.length == 0 {
            let lineStart = linesRange.location
            let offset = max(selection.location - lineStart + firstLineDelta, 0)
            newSelection = NSRange(location: lineStart + offset, length: 0)
        } else {
            let trailing = endsWithNewline ? 1 : 0
            newSelection = NSRange(location: linesRange.location, length: utf16Length(replacement) - trailing)
        }
        replace(linesRange, with: replacement, select: newSelection, actionName: right ? String(localized: "Aumentar sangría") : String(localized: "Reducir sangría"))
    }

    // MARK: - Duplicar y mover líneas

    func duplicateLines() {
        let selection = editingView.selectedRange()
        let linesRange = selectedLinesRange()
        let block = nsString.substring(with: linesRange)

        if block.hasSuffix("\n") {
            let insertAt = NSRange(location: NSMaxRange(linesRange), length: 0)
            let shifted = NSRange(location: selection.location + utf16Length(block), length: selection.length)
            replace(insertAt, with: block, select: shifted, actionName: String(localized: "Duplicar línea"))
        } else {
            // Última línea del archivo, sin salto final.
            let insertAt = NSRange(location: NSMaxRange(linesRange), length: 0)
            let shifted = NSRange(location: selection.location + utf16Length(block) + 1, length: selection.length)
            replace(insertAt, with: "\n" + block, select: shifted, actionName: String(localized: "Duplicar línea"))
        }
    }

    func moveLines(up: Bool) {
        let selection = editingView.selectedRange()
        let block = selectedLinesRange()
        let blockText = nsString.substring(with: block)

        if up {
            guard block.location > 0 else { NSSound.beep(); return }
            let previous = nsString.lineRange(for: NSRange(location: block.location - 1, length: 0))
            let previousText = nsString.substring(with: previous)
            let combined = NSRange(location: previous.location, length: previous.length + block.length)
            let replacement: String
            if blockText.hasSuffix("\n") {
                replacement = blockText + previousText
            } else {
                replacement = blockText + "\n" + String(previousText.dropLast())
            }
            let moved = NSRange(location: selection.location - previous.length, length: selection.length)
            replace(combined, with: replacement, select: moved, actionName: String(localized: "Mover línea"))
        } else {
            guard NSMaxRange(block) < nsString.length else { NSSound.beep(); return }
            let next = nsString.lineRange(for: NSRange(location: NSMaxRange(block), length: 0))
            let nextText = nsString.substring(with: next)
            let combined = NSRange(location: block.location, length: block.length + next.length)
            let replacement: String
            let shift: Int
            if nextText.hasSuffix("\n") {
                replacement = nextText + blockText
                shift = next.length
            } else {
                replacement = nextText + "\n" + String(blockText.dropLast())
                shift = next.length + 1
            }
            let moved = NSRange(location: selection.location + shift, length: selection.length)
            replace(combined, with: replacement, select: moved, actionName: String(localized: "Mover línea"))
        }
    }

    // MARK: - Navegación

    var lineCount: Int {
        EditorController.lineNumber(at: nsString.length, in: nsString)
    }

    /// Selecciona y muestra la línea indicada (empezando en 1).
    func goToLine(_ line: Int) {
        let target = max(1, line)
        var location = 0
        var current = 1
        while current < target && location < nsString.length {
            let found = nsString.range(of: "\n", options: .literal, range: NSRange(location: location, length: nsString.length - location))
            if found.location == NSNotFound { break }
            location = found.location + 1
            current += 1
        }
        let lineRange = nsString.lineRange(for: NSRange(location: min(location, nsString.length), length: 0))
        reveal(NSRange(location: lineRange.location, length: 0), indicator: lineRange)
    }

    /// Coloca la selección en un rango y lo muestra con el indicador amarillo de macOS.
    func reveal(_ range: NSRange, indicator: NSRange? = nil) {
        let length = nsString.length
        let location = min(range.location, length)
        let safe = NSRange(location: location, length: min(range.length, length - location))
        textView.setSelectedRange(safe)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else { return }
            let total = self.nsString.length
            var flash = indicator ?? safe
            flash.location = min(flash.location, total)
            flash.length = min(flash.length, total - flash.location)
            // Quitar el salto de línea final del indicador.
            if flash.length > 0,
               self.nsString.substring(with: NSRange(location: NSMaxRange(flash) - 1, length: 1)) == "\n" {
                flash.length -= 1
            }
            self.textView.scrollRangeToVisible(flash)
            if flash.length > 0 { self.textView.showFindIndicator(for: flash) }
            self.textView.window?.makeFirstResponder(self.textView)
        }
    }
}
