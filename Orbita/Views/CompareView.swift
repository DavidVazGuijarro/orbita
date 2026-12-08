import SwiftUI

/// Ventana «Comparar»: dos versiones lado a lado, línea a línea.
struct CompareView: View {
    @Bindable var workspace: Workspace
    @State private var result = DiffResult()
    @State private var isComputing = false
    @State private var onlyChanges = false
    @State private var currentChange = 0
    @State private var swapped = false

    private var session: CompareSession? { workspace.compareSession }

    var body: some View {
        Group {
            if let session {
                content(session)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "arrow.left.arrow.right.square")
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("Nada que comparar")
                        .font(.headline)
                    Text("Usa Editor › Comparar, o «Comparar con…» en el menú contextual del árbol.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 700, minHeight: 400)
        .navigationTitle("Comparar")
    }

    private func content(_ session: CompareSession) -> some View {
        let leftTitle = swapped ? session.rightTitle : session.leftTitle
        let rightTitle = swapped ? session.leftTitle : session.rightTitle

        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                summary
                Spacer()
                Toggle("Solo cambios", isOn: $onlyChanges)
                    .toggleStyle(.checkbox)
                Button {
                    swapped.toggle()
                } label: {
                    Label("Intercambiar", systemImage: "arrow.left.arrow.right")
                }
                .help("Intercambiar izquierda y derecha")
                ControlGroup {
                    Button {
                        jump(-1)
                    } label: {
                        Image(systemName: "chevron.up")
                    }
                    .help("Cambio anterior")
                    Button {
                        jump(1)
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                    .help("Cambio siguiente")
                }
                .disabled(result.changeStarts.isEmpty)
                .fixedSize()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            HStack(spacing: 0) {
                titleCell(leftTitle, symbol: "doc.text")
                Divider()
                titleCell(rightTitle, symbol: "doc.text.fill")
            }
            .frame(height: 26)
            .background(.bar)

            Divider()

            if isComputing {
                ProgressView("Comparando…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if result.isIdentical {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(.green)
                    Text("Los dos textos son idénticos")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                rowsView
            }
        }
        .task(id: session.id) {
            await compute(session)
        }
    }

    private var summary: some View {
        HStack(spacing: 10) {
            // Al intercambiar los lados, lo añadido pasa a ser lo quitado y al revés.
            Label("\(swapped ? result.removed : result.added)", systemImage: "plus")
                .foregroundStyle(.green)
            Label("\(swapped ? result.added : result.removed)", systemImage: "minus")
                .foregroundStyle(.red)
            Label("\(result.changed)", systemImage: "pencil")
                .foregroundStyle(.orange)
            if !result.changeStarts.isEmpty {
                Text("Cambio \(min(currentChange + 1, result.changeStarts.count)) de \(result.changeStarts.count)")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout.monospacedDigit())
        .help("Líneas añadidas, eliminadas y modificadas")
    }

    private func titleCell(_ title: String, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
            Text(title)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
        }
        .font(.callout.weight(.medium))
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
    }

    /// Filas visibles: todas, o solo los cambios con 3 líneas de contexto.
    private var visibleRows: [DiffRow] {
        guard onlyChanges else { return result.rows }
        var keep = IndexSet()
        for (index, row) in result.rows.enumerated() where row.kind != .same {
            keep.insert(integersIn: max(0, index - 3)...min(result.rows.count - 1, index + 3))
        }
        return keep.map { result.rows[$0] }
    }

    private var rowsView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(visibleRows) { row in
                        DiffRowView(row: row, swapped: swapped)
                            .id(row.id)
                    }
                }
            }
            .onChange(of: currentChange) { _, index in
                guard result.changeStarts.indices.contains(index) else { return }
                let rowID = result.rows[result.changeStarts[index]].id
                withAnimation(.easeInOut(duration: 0.2)) {
                    proxy.scrollTo(rowID, anchor: .center)
                }
            }
        }
        .font(.system(size: 12, design: .monospaced))
    }

    private func jump(_ delta: Int) {
        let count = result.changeStarts.count
        guard count > 0 else { return }
        currentChange = ((currentChange + delta) % count + count) % count
    }

    private func compute(_ session: CompareSession) async {
        isComputing = true
        currentChange = 0
        let left = session.leftText
        let right = session.rightText
        let computed = await Task.detached(priority: .userInitiated) {
            DiffEngine.diff(left: left, right: right)
        }.value
        result = computed
        isComputing = false
    }
}

private struct DiffRowView: View {
    let row: DiffRow
    let swapped: Bool

    var body: some View {
        let leftSide = swapped ? (row.rightNumber, row.right) : (row.leftNumber, row.left)
        let rightSide = swapped ? (row.leftNumber, row.left) : (row.rightNumber, row.right)
        HStack(spacing: 0) {
            cell(number: leftSide.0, text: leftSide.1, other: rightSide.1, isLeft: true)
            Rectangle()
                .fill(Color.secondary.opacity(0.25))
                .frame(width: 1)
            cell(number: rightSide.0, text: rightSide.1, other: leftSide.1, isLeft: false)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func background(isLeft: Bool, hasText: Bool) -> Color {
        guard hasText else { return Color.secondary.opacity(0.07) }
        switch row.kind {
        case .same: return .clear
        case .changed: return Color.orange.opacity(0.14)
        case .added, .removed:
            // En la columna izquierda lo que hay se ha quitado; en la derecha, añadido.
            return isLeft ? Color.red.opacity(0.14) : Color.green.opacity(0.14)
        }
    }

    private func cell(number: Int?, text: String?, other: String?, isLeft: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(number.map(String.init) ?? "")
                .foregroundStyle(.tertiary)
                .frame(width: 44, alignment: .trailing)
            if let text {
                Text(attributed(text, other: other, isLeft: isLeft))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Spacer()
            }
        }
        .padding(.vertical, 1)
        .padding(.trailing, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(background(isLeft: isLeft, hasText: text != nil))
    }

    /// En las líneas modificadas, se resalta la parte que cambia.
    private func attributed(_ text: String, other: String?, isLeft: Bool) -> AttributedString {
        var value = AttributedString(text.isEmpty ? " " : text)
        guard row.kind == .changed, let other, !text.isEmpty else { return value }
        let span = DiffEngine.changedSpan(text, other).a
        guard !span.isEmpty else { return value }
        let characters = value.characters
        guard span.upperBound <= characters.count else { return value }
        let start = characters.index(characters.startIndex, offsetBy: span.lowerBound)
        let end = characters.index(characters.startIndex, offsetBy: span.upperBound)
        value[start..<end].backgroundColor = (isLeft ? Color.red : Color.green).opacity(0.3)
        return value
    }
}
