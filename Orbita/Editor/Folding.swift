import AppKit

extension NSAttributedString.Key {
    /// Marca los caracteres plegados. El valor es un identificador (Int) distinto por cada pliegue.
    static let orbitaFold = NSAttributedString.Key("OrbitaFold")
}

extension Notification.Name {
    /// Se publica (con el NSTextStorage como objeto) al plegar o desplegar.
    static let orbitaFoldsChanged = Notification.Name("OrbitaFoldsChanged")
}

/// Oculta el texto plegado al generar los glifos (TextKit 1).
/// El primer carácter de cada pliegue (un salto de línea) se dibuja como un hueco donde va la insignia «⋯».
final class FoldingLayoutDelegate: NSObject, NSLayoutManagerDelegate {
    static let shared = FoldingLayoutDelegate()
    static let badgeWidth: CGFloat = 30

    static func foldID(in storage: NSTextStorage, at index: Int) -> Int? {
        guard index >= 0, index < storage.length else { return nil }
        return storage.attribute(.orbitaFold, at: index, effectiveRange: nil) as? Int
    }

    static func isFoldStart(in storage: NSTextStorage, at index: Int) -> Bool {
        guard let id = foldID(in: storage, at: index) else { return false }
        return index == 0 || foldID(in: storage, at: index - 1) != id
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
        characterIndexes charIndexes: UnsafePointer<Int>,
        font aFont: NSFont,
        forGlyphRange glyphRange: NSRange
    ) -> Int {
        guard let storage = layoutManager.textStorage, glyphRange.length > 0 else { return 0 }
        let count = glyphRange.length
        let first = charIndexes[0]
        let last = charIndexes[count - 1]
        guard first < storage.length else { return 0 }
        let checkRange = NSRange(location: first, length: min(last, storage.length - 1) - first + 1)
        guard checkRange.length > 0 else { return 0 }

        var hasFold = false
        storage.enumerateAttribute(.orbitaFold, in: checkRange, options: []) { value, _, stop in
            if value != nil {
                hasFold = true
                stop.pointee = true
            }
        }
        guard hasFold else { return 0 }

        var newProperties = Array(UnsafeBufferPointer(start: props, count: count))
        for index in 0..<count {
            let characterIndex = charIndexes[index]
            guard Self.foldID(in: storage, at: characterIndex) != nil else { continue }
            if !Self.isFoldStart(in: storage, at: characterIndex) {
                newProperties[index] = .null
            }
        }
        newProperties.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            layoutManager.setGlyphs(glyphs, properties: base, characterIndexes: charIndexes, font: aFont, forGlyphRange: glyphRange)
        }
        return count
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldUse action: NSLayoutManager.ControlCharacterAction,
        forControlCharacterAt charIndex: Int
    ) -> NSLayoutManager.ControlCharacterAction {
        guard let storage = layoutManager.textStorage, Self.foldID(in: storage, at: charIndex) != nil else { return action }
        return Self.isFoldStart(in: storage, at: charIndex) ? .whitespace : .zeroAdvancement
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        boundingBoxForControlGlyphAt glyphIndex: Int,
        for textContainer: NSTextContainer,
        proposedLineFragment proposedRect: NSRect,
        glyphPosition: NSPoint,
        characterIndex charIndex: Int
    ) -> NSRect {
        NSRect(x: 0, y: 0, width: Self.badgeWidth, height: proposedRect.height)
    }
}

// MARK: - Plegar y desplegar

extension CodeTextView {
    private static var nextFoldID = 1

    private var nsText: NSString { string as NSString }

    /// Pliegues actuales: (rango plegado, identificador).
    var folds: [(range: NSRange, id: Int)] {
        guard let storage = textStorage, storage.length > 0 else { return [] }
        var result: [(NSRange, Int)] = []
        storage.enumerateAttribute(.orbitaFold, in: NSRange(location: 0, length: storage.length), options: []) { value, range, _ in
            if let id = value as? Int { result.append((range, id)) }
        }
        return result.map { (range: $0.0, id: $0.1) }
    }

    var hasFolds: Bool { !folds.isEmpty }

    /// Rango que se ocultaría al plegar el bloque que abre `opener` ({ o [), o nil si no se puede.
    func foldRange(forOpenerAt opener: Int) -> NSRange? {
        let text = nsText
        guard opener < text.length, let closer = matchingBracket(at: opener, in: text) else { return nil }
        let openerLine = text.lineRange(for: NSRange(location: opener, length: 0))
        let newline = NSMaxRange(openerLine) - 1
        guard newline > opener || newline == opener,
              newline < text.length,
              text.character(at: newline) == 10, // "\n"
              closer > newline else { return nil }
        return NSRange(location: newline, length: closer - newline)
    }

    /// Si la línea acaba en { o [ y el bloque ocupa varias líneas, el rango plegable.
    func foldRange(forLineAt location: Int) -> NSRange? {
        let text = nsText
        guard location <= text.length else { return nil }
        let lineRange = text.lineRange(for: NSRange(location: min(location, text.length), length: 0))
        var index = NSMaxRange(lineRange) - 1
        while index >= lineRange.location {
            let character = text.character(at: index)
            if character == 10 || character == 13 || character == 32 || character == 9 {
                index -= 1
                continue
            }
            if character == 123 || character == 91 { // { [
                return foldRange(forOpenerAt: index)
            }
            return nil
        }
        return nil
    }

    /// Comprobación rápida para el margen: la línea acaba en { o [ (sin buscar el cierre).
    func lineEndsWithOpener(_ lineRange: NSRange) -> Bool {
        let text = nsText
        var index = min(NSMaxRange(lineRange), text.length) - 1
        while index >= lineRange.location {
            let character = text.character(at: index)
            if character == 10 || character == 13 || character == 32 || character == 9 {
                index -= 1
                continue
            }
            return character == 123 || character == 91
        }
        return false
    }

    /// Pliegue que empieza en la línea de `location`, si lo hay.
    func fold(startingInLineAt location: Int) -> (range: NSRange, id: Int)? {
        let text = nsText
        guard text.length > 0 else { return nil }
        let lineRange = text.lineRange(for: NSRange(location: min(location, text.length), length: 0))
        return folds.first { NSLocationInRange($0.range.location, lineRange) }
    }

    func fold(_ range: NSRange) {
        guard let storage = textStorage, range.length > 0, NSMaxRange(range) <= storage.length else { return }
        let id = Self.nextFoldID
        Self.nextFoldID += 1
        // Un pliegue exterior sustituye a los interiores.
        storage.removeAttribute(.orbitaFold, range: range)
        storage.addAttribute(.orbitaFold, value: id, range: range)
        foldsDidChange(range)
        // Si el cursor queda dentro, se lleva al inicio del pliegue.
        let selection = selectedRange()
        if selection.location > range.location, selection.location < NSMaxRange(range) {
            setSelectedRange(NSRange(location: range.location, length: 0))
        }
    }

    func unfold(_ range: NSRange) {
        guard let storage = textStorage, NSMaxRange(range) <= storage.length else { return }
        storage.removeAttribute(.orbitaFold, range: range)
        foldsDidChange(range)
    }

    func unfoldAll() {
        guard let storage = textStorage, storage.length > 0 else { return }
        let all = NSRange(location: 0, length: storage.length)
        storage.removeAttribute(.orbitaFold, range: all)
        foldsDidChange(all)
    }

    /// Despliega el pliegue que contiene la posición (si el cursor entra en texto oculto).
    func unfoldIfHidden(_ location: Int) {
        for fold in folds where location > fold.range.location && location < NSMaxRange(fold.range) {
            unfold(fold.range)
        }
    }

    /// Plegar el bloque { } o [ ] que contiene el cursor (o el que abre en la línea actual).
    func foldAtCursor() {
        let location = selectedRange().location
        if let range = foldRange(forLineAt: location), fold(startingInLineAt: location) == nil {
            fold(range)
            return
        }
        if let opener = enclosingOpener(before: location), let range = foldRange(forOpenerAt: opener) {
            fold(range)
            return
        }
        NSSound.beep()
    }

    func unfoldAtCursor() {
        let location = selectedRange().location
        if let existing = fold(startingInLineAt: location) {
            unfold(existing.range)
            return
        }
        if let inside = folds.first(where: { location >= $0.range.location && location <= NSMaxRange($0.range) }) {
            unfold(inside.range)
            return
        }
        NSSound.beep()
    }

    func toggleFold(lineAt location: Int) {
        if let existing = fold(startingInLineAt: location) {
            unfold(existing.range)
        } else if let range = foldRange(forLineAt: location) {
            fold(range)
        }
    }

    /// Plegar todos los bloques del primer nivel (o del segundo si solo hay uno, p. ej. una clase).
    func foldAll() {
        let text = nsText
        guard text.length > 0, text.length < 3_000_000 else { return }
        var stack: [Int] = []
        var blocks: [(opener: Int, depth: Int)] = []
        for index in 0..<text.length {
            let character = text.character(at: index)
            if character == 123 || character == 91 {
                stack.append(index)
            } else if character == 125 || character == 93, let opener = stack.popLast() {
                blocks.append((opener, stack.count + 1))
            }
        }
        func foldable(depth: Int) -> [NSRange] {
            blocks.filter { $0.depth == depth }.compactMap { foldRange(forOpenerAt: $0.opener) }
        }
        var ranges = foldable(depth: 1)
        if ranges.count == 1 {
            let inner = foldable(depth: 2)
            if !inner.isEmpty { ranges = inner }
        }
        guard !ranges.isEmpty else {
            NSSound.beep()
            return
        }
        for range in ranges { fold(range) }
    }

    /// Busca hacia atrás el { o [ sin cerrar que contiene la posición.
    private func enclosingOpener(before location: Int) -> Int? {
        let text = nsText
        var depth = 0
        var index = min(location, text.length) - 1
        let limit = max(0, location - 200_000)
        while index >= limit {
            let character = text.character(at: index)
            if character == 125 || character == 93 {
                depth += 1
            } else if character == 123 || character == 91 {
                if depth == 0 { return index }
                depth -= 1
            }
            index -= 1
        }
        return nil
    }

    private func foldsDidChange(_ range: NSRange) {
        guard let storage = textStorage else { return }
        for layoutManager in storage.layoutManagers {
            layoutManager.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
            layoutManager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
        }
        NotificationCenter.default.post(name: .orbitaFoldsChanged, object: storage)
        needsDisplay = true
    }

    /// Insignias «⋯» de los pliegues visibles (en coordenadas de la vista).
    func foldBadgeRects() -> [(rect: NSRect, range: NSRange)] {
        guard let layoutManager, let textContainer else { return [] }
        let origin = textContainerOrigin
        return folds.map { fold in
            let glyphRange = layoutManager.glyphRange(forCharacterRange: NSRange(location: fold.range.location, length: 1), actualCharacterRange: nil)
            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            rect.origin.x += origin.x + 2
            rect.origin.y += origin.y + 2
            rect.size.width = FoldingLayoutDelegate.badgeWidth - 4
            rect.size.height = max(rect.height - 4, 8)
            return (rect, fold.range)
        }
    }

    func drawFoldBadges(in dirtyRect: NSRect) {
        for badge in foldBadgeRects() where badge.rect.intersects(dirtyRect) {
            let path = NSBezierPath(roundedRect: badge.rect, xRadius: 4, yRadius: 4)
            NSColor.controlAccentColor.withAlphaComponent(0.22).setFill()
            path.fill()
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: max(9, (font?.pointSize ?? 13) - 2), weight: .bold),
                .foregroundColor: NSColor.controlAccentColor
            ]
            let dots = "⋯" as NSString
            let size = dots.size(withAttributes: attributes)
            dots.draw(at: NSPoint(x: badge.rect.midX - size.width / 2, y: badge.rect.midY - size.height / 2), withAttributes: attributes)
        }
    }
}
