import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Explorador de bases de datos SQLite: tablas, datos editables, estructura, consulta SQL y CSV.
struct SQLiteBrowserView: View {
    let url: URL

    enum Mode: String, CaseIterable, Identifiable {
        case data = "Data"
        case structure = "Structure"
        var id: String { rawValue }
    }

    @State private var database: SQLiteDatabase?
    @State private var tables: [String] = []
    @State private var selectedTable: String?
    @State private var sql = ""
    @State private var result = SQLiteDatabase.QueryResult()
    @State private var structure: SQLiteDatabase.Structure?
    @State private var mode: Mode = .data
    @State private var errorMessage: String?
    @State private var statusText = ""
    @State private var selectedRows = IndexSet()
    /// true si los resultados son las filas de la tabla seleccionada (editables), false si vienen de una consulta.
    @State private var isBrowsingTable = false
    @State private var filterText = ""

    var body: some View {
        HSplitView {
            List(selection: $selectedTable) {
                Section("Tables") {
                    ForEach(tables, id: \.self) { table in
                        Label(table, systemImage: "tablecells")
                            .tag(table)
                    }
                }
            }
            .listStyle(.sidebar)
            .frame(minWidth: 160, idealWidth: 200, maxWidth: 320)

            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 8) {
                    TextEditor(text: $sql)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 60, maxHeight: 120)
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.25)))
                    VStack(spacing: 6) {
                        Button {
                            mode = .data
                            run(sql)
                        } label: {
                            Label("Run", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .keyboardShortcut(.return, modifiers: .command)
                        .help("Run the query (⌘↩)")
                        Button {
                            reload()
                        } label: {
                            Label("Reload", systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(width: 110)
                }
                .padding(10)

                Divider()

                toolbar

                Divider()

                if let errorMessage {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(errorMessage)
                            .textSelection(.enabled)
                        Spacer()
                        Button {
                            self.errorMessage = nil
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .buttonStyle(.borderless)
                    }
                    .font(.callout)
                    .padding(10)
                    .background(Color.orange.opacity(0.08))
                }

                if mode == .structure, let structure {
                    StructureView(structure: structure)
                } else {
                    ResultsTable(
                        result: result,
                        isEditable: isBrowsingTable && result.isEditable,
                        onEdit: { row, column, value in edit(row: row, column: column, value: value) },
                        onSelectionChange: { selectedRows = $0 }
                    )
                }

                Divider()
                HStack {
                    Image(systemName: "cylinder.split.1x2")
                        .foregroundStyle(.secondary)
                    Text(url.lastPathComponent)
                    Spacer()
                    Text(statusText)
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                .padding(.horizontal, 10)
                .frame(height: 24)
            }
        }
        .task(id: url) { open() }
        .onChange(of: filterText) { _, _ in
            if isBrowsingTable, let table = selectedTable { browse(table) }
        }
        .onChange(of: selectedTable) { _, table in
            guard let table else { return }
            filterText = ""
            sql = "SELECT * FROM \(SQLiteDatabase.quoteIdentifier(table)) LIMIT 200;"
            browse(table)
        }
        .onChange(of: mode) { _, newMode in
            if newMode == .structure { loadStructure() }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Picker("", selection: $mode) {
                ForEach(Mode.allCases) { mode in
                    Text(LocalizedStringKey(mode.rawValue)).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .disabled(selectedTable == nil)

            if mode == .data, isBrowsingTable {
                HStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal.decrease").foregroundStyle(.secondary)
                    TextField("Filter rows", text: $filterText)
                        .textFieldStyle(.plain)
                        .frame(width: 130)
                    if !filterText.isEmpty {
                        Button { filterText = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
                .help("Shows only rows where any column contains this text")
            }
            if mode == .data, isBrowsingTable, result.isEditable {
                Button {
                    addRow()
                } label: {
                    Label("Add Row", systemImage: "plus")
                }
                .help("Adds a row with the default values")
                Button {
                    deleteRows()
                } label: {
                    Label(String(localized: "Delete"), systemImage: "trash")
                }
                .disabled(selectedRows.isEmpty)
                .help("Deletes the selected rows")
                Text("Double-click a cell to edit it · “NULL” stores a null")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            } else if mode == .data, !result.columns.isEmpty, !isBrowsingTable {
                Text("Query result (read-only)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            Button {
                exportCSV()
            } label: {
                Label("Export CSV", systemImage: "square.and.arrow.up")
            }
            .disabled(result.columns.isEmpty && selectedTable == nil)
            .help(isBrowsingTable ? String(localized: "Exports the whole table to CSV") : String(localized: "Exports the query result to CSV"))
        }
        .controlSize(.small)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    // MARK: - Acciones

    private func open() {
        do {
            let opened = try SQLiteDatabase(url: url)
            database = opened
            tables = try opened.tables()
            errorMessage = nil
            if selectedTable == nil { selectedTable = tables.first }
            statusText = String(localized: "\(tables.count) tables")
        } catch {
            database = nil
            tables = []
            errorMessage = error.localizedDescription
        }
    }

    private func reload() {
        let previous = selectedTable
        open()
        if let previous, tables.contains(previous) {
            if isBrowsingTable { browse(previous) } else { run(sql) }
            if mode == .structure { loadStructure() }
        }
    }

    private func browse(_ table: String) {
        guard let database else { return }
        do {
            let output = try database.browse(table: table, filter: filterText)
            result = output
            isBrowsingTable = true
            selectedRows = []
            errorMessage = nil
            statusText = String(localized: "\(output.rows.count) rows") + (output.isTruncated ? String(localized: " (showing the first 1000)") : "")
            if mode == .structure { loadStructure() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func run(_ query: String) {
        guard let database else { return }
        do {
            let output = try database.query(query)
            errorMessage = nil
            if output.columns.isEmpty {
                statusText = String(localized: "\(output.changes) rows affected")
                // Puede haber cambiado la estructura o los datos.
                tables = (try? database.tables()) ?? tables
                if let selectedTable, tables.contains(selectedTable) {
                    browse(selectedTable)
                    statusText = String(localized: "\(output.changes) rows affected")
                } else {
                    result = output
                    isBrowsingTable = false
                }
            } else {
                result = output
                isBrowsingTable = false
                selectedRows = []
                statusText = String(localized: "\(output.rows.count) rows") + (output.isTruncated ? String(localized: " (showing the first 1000)") : "")
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadStructure() {
        guard let database, let selectedTable else { return }
        do {
            structure = try database.structure(of: selectedTable)
            errorMessage = nil
        } catch {
            structure = nil
            errorMessage = error.localizedDescription
        }
    }

    private func edit(row: Int, column: Int, value: String) {
        guard let database, let table = result.table,
              result.rowIDs.indices.contains(row), result.columns.indices.contains(column),
              result.rows[row].indices.contains(column) else { return }
        let old = result.rows[row][column]
        guard value != old.display else { return }
        do {
            try database.update(table: table, column: result.columns[column], rowID: result.rowIDs[row], newValue: value)
            // Relee la fila para mostrar el valor tal como lo ha guardado SQLite.
            let fresh = try database.query(
                "SELECT * FROM \(SQLiteDatabase.quoteIdentifier(table)) WHERE rowid = ?",
                limit: 1,
                bindings: [.integer(result.rowIDs[row])]
            )
            if let freshRow = fresh.rows.first, freshRow.count == result.rows[row].count {
                result.rows[row] = freshRow
            }
            errorMessage = nil
            statusText = String(localized: "Cell updated")
        } catch {
            errorMessage = error.localizedDescription
            // Fuerza a la tabla a mostrar de nuevo el valor anterior.
            result.rows[row][column] = old
        }
    }

    private func addRow() {
        guard let database, let table = result.table else { return }
        do {
            try database.insertEmptyRow(table: table)
            browse(table)
            statusText = String(localized: "Row added at the end")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteRows() {
        guard let database, let table = result.table, !selectedRows.isEmpty else { return }
        let ids = selectedRows.compactMap { result.rowIDs.indices.contains($0) ? result.rowIDs[$0] : nil }
        let alert = NSAlert()
        alert.messageText = ids.count == 1 ? String(localized: "Delete the selected row?") : String(localized: "Delete the \(ids.count) selected rows?")
        alert.informativeText = String(localized: "They’re deleted from the database and this can’t be undone.")
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(localized: "Delete"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try database.delete(table: table, rowIDs: ids)
            browse(table)
            statusText = ids.count == 1 ? String(localized: "1 row deleted") : String(localized: "\(ids.count) rows deleted")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func exportCSV() {
        guard let database else { return }
        let export: SQLiteDatabase.QueryResult
        let baseName: String
        do {
            if isBrowsingTable, let table = selectedTable {
                export = try database.browse(table: table, limit: .max, filter: filterText)
                baseName = table
            } else {
                // Solo se repite la consulta si es de lectura; si no, se exporta lo que hay en pantalla.
                let lowered = sql.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let isReadOnly = ["select", "with", "pragma", "explain"].contains { lowered.hasPrefix($0) }
                if isReadOnly, result.isTruncated {
                    export = try database.query(sql, limit: .max)
                } else {
                    export = result
                }
                baseName = "consulta"
            }
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        guard !export.columns.isEmpty else { NSSound.beep(); return }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = baseName + ".csv"
        panel.directoryURL = url.deletingLastPathComponent()
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            let csv = SQLiteDatabase.csv(columns: export.columns, rows: export.rows)
            try Data(csv.utf8).write(to: destination, options: .atomic)
            statusText = String(localized: "Exported \(export.rows.count) rows to \(destination.lastPathComponent)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Estructura

private struct StructureView: View {
    let structure: SQLiteDatabase.Structure

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Table(structure.columns) {
                TableColumn("Column") { column in
                    HStack(spacing: 4) {
                        if column.primaryKey {
                            Image(systemName: "key.fill")
                                .foregroundStyle(.yellow)
                                .help("Primary key")
                        }
                        Text(column.name)
                    }
                }
                TableColumn("Type") { column in
                    Text(column.type)
                        .foregroundStyle(.secondary)
                }
                TableColumn("NOT NULL") { column in
                    if column.notNull {
                        Image(systemName: "checkmark")
                    }
                }
                .width(70)
                TableColumn("Default") { column in
                    Text(column.defaultValue ?? "")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.system(.body, design: .monospaced))
            .frame(minHeight: 120)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(structure.isView ? String(localized: "View · \(structure.rowCount) rows") : String(localized: "Table · \(structure.rowCount) rows"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(structure.createSQL.isEmpty ? "—" : structure.createSQL)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                    if !structure.indexes.isEmpty {
                        Text("Indexes")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                        ForEach(structure.indexes, id: \.self) { index in
                            Text(index)
                                .font(.system(size: 12, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
            }
            .frame(minHeight: 100, idealHeight: 160)
        }
    }
}

// MARK: - Resultados

/// Tabla de resultados con columnas dinámicas (NSTableView), editable si viene de una tabla.
private struct ResultsTable: NSViewRepresentable {
    let result: SQLiteDatabase.QueryResult
    let isEditable: Bool
    let onEdit: (Int, Int, String) -> Void
    let onSelectionChange: (IndexSet) -> Void

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var result = SQLiteDatabase.QueryResult()
        var isEditable = false
        var onEdit: (Int, Int, String) -> Void = { _, _, _ in }
        var onSelectionChange: (IndexSet) -> Void = { _ in }
        weak var tableView: NSTableView?

        func numberOfRows(in tableView: NSTableView) -> Int {
            result.rows.count
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn,
                  let columnIndex = Int(tableColumn.identifier.rawValue),
                  row < result.rows.count,
                  columnIndex < result.rows[row].count else { return nil }
            let identifier = NSUserInterfaceItemIdentifier("cell")
            let field: NSTextField
            if let reused = tableView.makeView(withIdentifier: identifier, owner: nil) as? NSTextField {
                field = reused
            } else {
                field = NSTextField(labelWithString: "")
                field.identifier = identifier
                field.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
                field.lineBreakMode = .byTruncatingTail
                field.cell?.usesSingleLineMode = true
                field.target = self
                field.action = #selector(cellEdited(_:))
            }
            let value = result.rows[row][columnIndex]
            let text = value.display
            field.isEditable = isEditable && value.isEditable
            field.isSelectable = true
            field.stringValue = field.isEditable ? text : text.replacingOccurrences(of: "\n", with: " ")
            field.textColor = value.isNull || !value.isEditable ? .tertiaryLabelColor : .labelColor
            field.toolTip = text.count > 40 ? String(text.prefix(2000)) : nil
            return field
        }

        @objc func cellEdited(_ sender: NSTextField) {
            guard let tableView else { return }
            let row = tableView.row(for: sender)
            let column = tableView.column(for: sender)
            guard row >= 0, column >= 0,
                  let columnIndex = Int(tableView.tableColumns[column].identifier.rawValue) else { return }
            let value = sender.stringValue
            // Al terminar el ciclo actual, para no recargar la tabla mientras el campo sigue editando.
            DispatchQueue.main.async { [weak self, weak tableView] in
                guard let self else { return }
                self.onEdit(row, columnIndex, value)
                // Si la edición falla o no cambia nada, el campo vuelve a mostrar el valor real.
                if let tableView, row < tableView.numberOfRows, column < tableView.numberOfColumns {
                    tableView.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: column))
                }
            }
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard let tableView else { return }
            onSelectionChange(tableView.selectedRowIndexes)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let tableView = NSTableView()
        tableView.dataSource = context.coordinator
        tableView.delegate = context.coordinator
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        tableView.allowsColumnReordering = true
        tableView.allowsMultipleSelection = true
        tableView.style = .plain
        tableView.gridStyleMask = [.solidVerticalGridLineMask]
        context.coordinator.tableView = tableView

        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let tableView = scrollView.documentView as? NSTableView else { return }
        let coordinator = context.coordinator
        coordinator.onEdit = onEdit
        coordinator.onSelectionChange = onSelectionChange

        let wanted = result.columns
        let current = tableView.tableColumns.map(\.title)
        let sameShape = wanted == current && coordinator.result.rows.count == result.rows.count
            && coordinator.isEditable == isEditable && coordinator.result.table == result.table
        let changedRows: [Int] = sameShape
            ? result.rows.indices.filter { result.rows[$0] != coordinator.result.rows[$0] }
            : []

        coordinator.result = result
        coordinator.isEditable = isEditable

        if wanted != current {
            for column in tableView.tableColumns { tableView.removeTableColumn(column) }
            for (index, name) in wanted.enumerated() {
                let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("\(index)"))
                column.title = name
                column.minWidth = 40
                column.width = max(80, min(260, CGFloat(name.count) * 9 + 30))
                tableView.addTableColumn(column)
            }
        }

        if sameShape {
            // Tras editar una celda: solo se refrescan las filas que han cambiado (conserva la selección).
            if !changedRows.isEmpty {
                tableView.reloadData(forRowIndexes: IndexSet(changedRows), columnIndexes: IndexSet(integersIn: 0..<tableView.numberOfColumns))
            }
        } else {
            tableView.reloadData()
        }
    }
}
