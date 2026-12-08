import Foundation

/// Lo que se compara: dos textos con su título.
struct CompareSession: Equatable {
    let leftTitle: String
    let leftText: String
    let rightTitle: String
    let rightText: String
    let id = UUID()
}

struct DiffRow: Identifiable, Equatable {
    enum Kind { case same, added, removed, changed }

    let id: Int
    let kind: Kind
    let leftNumber: Int?
    let left: String?
    let rightNumber: Int?
    let right: String?
}

struct DiffResult {
    var rows: [DiffRow] = []
    var added = 0
    var removed = 0
    var changed = 0
    /// Índices de las filas donde empieza cada bloque de cambios.
    var changeStarts: [Int] = []
    var isIdentical: Bool { added == 0 && removed == 0 && changed == 0 }
}

/// Comparación línea a línea (algoritmo de Myers de la biblioteca estándar).
enum DiffEngine {
    static let maxLines = 60_000

    static func lines(_ text: String) -> [String] {
        var result = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if result.last == "" { result.removeLast() }
        return result
    }

    static func diff(left: String, right: String) -> DiffResult {
        let leftLines = Array(lines(left).prefix(maxLines))
        let rightLines = Array(lines(right).prefix(maxLines))
        let difference = rightLines.difference(from: leftLines)

        var removedOffsets = Set<Int>()
        var insertedOffsets = Set<Int>()
        for change in difference {
            switch change {
            case .remove(let offset, _, _): removedOffsets.insert(offset)
            case .insert(let offset, _, _): insertedOffsets.insert(offset)
            }
        }

        var result = DiffResult()
        var i = 0
        var j = 0
        var nextID = 0
        while i < leftLines.count || j < rightLines.count {
            let leftRemoved = i < leftLines.count && removedOffsets.contains(i)
            let rightInserted = j < rightLines.count && insertedOffsets.contains(j)

            if leftRemoved || rightInserted {
                var removedRun: [Int] = []
                while i < leftLines.count, removedOffsets.contains(i) {
                    removedRun.append(i)
                    i += 1
                }
                var insertedRun: [Int] = []
                while j < rightLines.count, insertedOffsets.contains(j) {
                    insertedRun.append(j)
                    j += 1
                }
                result.changeStarts.append(result.rows.count)
                for k in 0..<max(removedRun.count, insertedRun.count) {
                    let l = k < removedRun.count ? removedRun[k] : nil
                    let r = k < insertedRun.count ? insertedRun[k] : nil
                    let kind: DiffRow.Kind
                    if l != nil && r != nil {
                        kind = .changed
                        result.changed += 1
                    } else if l != nil {
                        kind = .removed
                        result.removed += 1
                    } else {
                        kind = .added
                        result.added += 1
                    }
                    result.rows.append(DiffRow(
                        id: nextID,
                        kind: kind,
                        leftNumber: l.map { $0 + 1 },
                        left: l.map { leftLines[$0] },
                        rightNumber: r.map { $0 + 1 },
                        right: r.map { rightLines[$0] }
                    ))
                    nextID += 1
                }
            } else if i < leftLines.count, j < rightLines.count {
                result.rows.append(DiffRow(id: nextID, kind: .same, leftNumber: i + 1, left: leftLines[i], rightNumber: j + 1, right: rightLines[j]))
                nextID += 1
                i += 1
                j += 1
            } else {
                // No debería ocurrir; evita un bucle infinito si las listas no cuadran.
                break
            }
        }
        return result
    }

    /// Parte distinta de dos líneas (sin el prefijo ni el sufijo comunes), en offsets de Character.
    static func changedSpan(_ a: String, _ b: String) -> (a: Range<Int>, b: Range<Int>) {
        let left = Array(a)
        let right = Array(b)
        var prefix = 0
        while prefix < left.count, prefix < right.count, left[prefix] == right[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < left.count - prefix, suffix < right.count - prefix,
              left[left.count - 1 - suffix] == right[right.count - 1 - suffix] { suffix += 1 }
        return (prefix..<(left.count - suffix), prefix..<(right.count - suffix))
    }
}
