import Foundation
import SQLite3

/// SQLITE_TRANSIENT: SQLite copia el texto enlazado.
private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Valor de una celda.
enum SQLValue: Equatable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)
    case blob(Int)

    var display: String {
        switch self {
        case .null: return "NULL"
        case .integer(let value): return String(value)
        case .real(let value): return String(value)
        case .text(let value): return value
        case .blob(let bytes): return String(localized: "BLOB (\(bytes) bytes)")
        }
    }

    /// Valor para exportar a CSV (NULL como vacío).
    var csv: String {
        switch self {
        case .null: return ""
        case .blob: return display
        default: return display
        }
    }

    var isEditable: Bool {
        if case .blob = self { return false }
        return true
    }

    var isNull: Bool { self == .null }
}

/// Acceso sencillo a bases de datos SQLite para el explorador.
final class SQLiteDatabase {
    struct QueryResult {
        var columns: [String] = []
        var rows: [[SQLValue]] = []
        var changes: Int = 0
        var isTruncated = false
        /// Si las filas vienen de una tabla (con su rowid oculto), se pueden editar.
        var table: String?
        var rowIDs: [Int64] = []

        var isEditable: Bool { table != nil && rowIDs.count == rows.count }
    }

    struct DatabaseError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    struct ColumnInfo: Identifiable {
        let id: Int
        let name: String
        let type: String
        let notNull: Bool
        let defaultValue: String?
        let primaryKey: Bool
    }

    struct Structure {
        var columns: [ColumnInfo] = []
        var createSQL = ""
        var indexes: [String] = []
        var rowCount: Int64 = 0
        var isView = false
    }

    private var handle: OpaquePointer?
    let url: URL

    static let extensions: Set<String> = ["sqlite", "sqlite3", "db", "db3", "s3db"]
    static let rowIDColumn = "__orbita_rowid__"

    static func isDatabase(_ url: URL) -> Bool {
        guard extensions.contains(url.pathExtension.lowercased()) else { return false }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let header = (try? handle.read(upToCount: 16)) ?? Data()
        return header.starts(with: Data("SQLite format 3".utf8))
    }

    init(url: URL, readOnly: Bool = false) throws {
        self.url = url
        let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE
        if sqlite3_open_v2(url.path(percentEncoded: false), &handle, flags, nil) != SQLITE_OK {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? String(localized: "The database can’t be opened.")
            sqlite3_close(handle)
            handle = nil
            throw DatabaseError(message: message)
        }
        sqlite3_busy_timeout(handle, 2000)
    }

    deinit {
        sqlite3_close(handle)
    }

    private var lastError: DatabaseError {
        DatabaseError(message: String(cString: sqlite3_errmsg(handle)))
    }

    func tables() throws -> [String] {
        try query("SELECT name FROM sqlite_master WHERE type IN ('table','view') AND name NOT LIKE 'sqlite_%' ORDER BY name")
            .rows.compactMap { $0.first?.display }
    }

    // MARK: - Consultas

    func query(_ sql: String, limit: Int = 1000, bindings: [SQLValue] = []) throws -> QueryResult {
        var result = QueryResult()
        var remaining = sql.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !remaining.isEmpty else { return result }
        var isFirstStatement = true

        // Ejecuta todas las sentencias; se muestran los resultados de la última que devuelva filas.
        while !remaining.isEmpty {
            var statement: OpaquePointer?
            var tail: UnsafePointer<CChar>?
            var next = ""
            let current = remaining
            let prepared: Int32 = current.withCString { pointer in
                let code = sqlite3_prepare_v2(handle, pointer, -1, &statement, &tail)
                if let tail {
                    next = String(cString: tail).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                return code
            }
            remaining = next
            guard prepared == SQLITE_OK else {
                sqlite3_finalize(statement)
                throw lastError
            }
            guard let statement else { continue }
            defer { sqlite3_finalize(statement) }

            if isFirstStatement {
                try bind(bindings, to: statement)
                isFirstStatement = false
            }

            let columnCount = Int(sqlite3_column_count(statement))
            var columns: [String] = []
            for index in 0..<columnCount {
                columns.append(String(cString: sqlite3_column_name(statement, Int32(index))))
            }
            var rows: [[SQLValue]] = []
            var truncated = false

            while true {
                let step = sqlite3_step(statement)
                if step == SQLITE_ROW {
                    if rows.count >= limit {
                        truncated = true
                        break
                    }
                    var row: [SQLValue] = []
                    row.reserveCapacity(columnCount)
                    for index in 0..<columnCount {
                        row.append(Self.value(statement: statement, column: Int32(index)))
                    }
                    rows.append(row)
                } else if step == SQLITE_DONE {
                    break
                } else {
                    throw lastError
                }
            }

            if columnCount > 0 {
                result.columns = columns
                result.rows = rows
                result.isTruncated = truncated
            }
            result.changes += Int(sqlite3_changes(handle))
        }
        return result
    }

    /// Filas de una tabla con su rowid (para poder editarlas).
    func browse(table: String, limit: Int = 1000, filter: String = "") throws -> QueryResult {
        let quoted = Self.quoteIdentifier(table)
        // Filtro: filas donde cualquier columna contiene el texto (sin distinguir mayúsculas).
        var condition = ""
        var bindings: [SQLValue] = []
        let text = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, let columns = try? query("SELECT * FROM \(quoted) LIMIT 0", limit: 1).columns, !columns.isEmpty {
            condition = " WHERE " + columns.map { "CAST(\(Self.quoteIdentifier($0)) AS TEXT) LIKE ? ESCAPE '\\'" }.joined(separator: " OR ")
            let escaped = text.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_")
            bindings = columns.map { _ in .text("%\(escaped)%") }
        }
        do {
            var result = try query("SELECT rowid AS \(Self.rowIDColumn), * FROM \(quoted)\(condition)", limit: limit, bindings: bindings)
            guard result.columns.first == Self.rowIDColumn else { return result }
            result.rowIDs = result.rows.map { row in
                if case .integer(let id) = row.first { return id }
                return -1
            }
            result.rows = result.rows.map { Array($0.dropFirst()) }
            result.columns.removeFirst()
            if !result.rowIDs.contains(-1) { result.table = table }
            return result
        } catch {
            // Vistas o tablas WITHOUT ROWID: solo lectura.
            return try query("SELECT * FROM \(quoted)\(condition)", limit: limit, bindings: bindings)
        }
    }

    private func bind(_ values: [SQLValue], to statement: OpaquePointer) throws {
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            let code: Int32
            switch value {
            case .null: code = sqlite3_bind_null(statement, index)
            case .integer(let number): code = sqlite3_bind_int64(statement, index, number)
            case .real(let number): code = sqlite3_bind_double(statement, index, number)
            case .text(let text): code = sqlite3_bind_text(statement, index, text, -1, sqliteTransient)
            case .blob: code = sqlite3_bind_null(statement, index)
            }
            if code != SQLITE_OK { throw lastError }
        }
    }

    // MARK: - Edición

    /// Cambia una celda. «NULL» (en mayúsculas) guarda un nulo; lo demás, como texto
    /// (SQLite lo convierte según el tipo de la columna).
    func update(table: String, column: String, rowID: Int64, newValue: String) throws {
        let value: SQLValue = newValue == "NULL" ? .null : .text(newValue)
        let sql = "UPDATE \(Self.quoteIdentifier(table)) SET \(Self.quoteIdentifier(column)) = ? WHERE rowid = ?"
        _ = try query(sql, bindings: [value, .integer(rowID)])
    }

    func insertEmptyRow(table: String) throws {
        _ = try query("INSERT INTO \(Self.quoteIdentifier(table)) DEFAULT VALUES")
    }

    func delete(table: String, rowIDs: [Int64]) throws {
        guard !rowIDs.isEmpty else { return }
        _ = try query("BEGIN")
        do {
            for id in rowIDs {
                _ = try query("DELETE FROM \(Self.quoteIdentifier(table)) WHERE rowid = ?", bindings: [.integer(id)])
            }
            _ = try query("COMMIT")
        } catch {
            _ = try? query("ROLLBACK")
            throw error
        }
    }

    // MARK: - Estructura

    func structure(of table: String) throws -> Structure {
        var structure = Structure()
        let info = try query("PRAGMA table_info(\(Self.quoteIdentifier(table)))")
        structure.columns = info.rows.enumerated().map { (index, row) -> ColumnInfo in
            func text(_ i: Int) -> String { i < row.count ? row[i].display : "" }
            return ColumnInfo(
                id: index,
                name: text(1),
                type: text(2).isEmpty ? "—" : text(2),
                notNull: text(3) == "1",
                defaultValue: row.count > 4 && !row[4].isNull ? row[4].display : nil,
                primaryKey: text(5) != "0" && !text(5).isEmpty
            )
        }
        let master = try query("SELECT type, sql FROM sqlite_master WHERE name = ?", bindings: [.text(table)])
        if let row = master.rows.first {
            structure.isView = row.first?.display == "view"
            structure.createSQL = row.count > 1 && !row[1].isNull ? row[1].display : ""
        }
        let indexes = try query("SELECT sql FROM sqlite_master WHERE type = 'index' AND tbl_name = ? AND sql IS NOT NULL", bindings: [.text(table)])
        structure.indexes = indexes.rows.compactMap { $0.first?.display }
        if let count = try? query("SELECT COUNT(*) FROM \(Self.quoteIdentifier(table))").rows.first?.first,
           case .integer(let number) = count {
            structure.rowCount = number
        }
        return structure
    }

    // MARK: - Exportar

    static func csv(columns: [String], rows: [[SQLValue]]) -> String {
        func escape(_ field: String) -> String {
            if field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") {
                return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }
            return field
        }
        var lines = [columns.map(escape).joined(separator: ",")]
        for row in rows {
            lines.append(row.map { escape($0.csv) }.joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    private static func value(statement: OpaquePointer, column: Int32) -> SQLValue {
        switch sqlite3_column_type(statement, column) {
        case SQLITE_NULL:
            return .null
        case SQLITE_INTEGER:
            return .integer(sqlite3_column_int64(statement, column))
        case SQLITE_FLOAT:
            return .real(sqlite3_column_double(statement, column))
        case SQLITE_BLOB:
            return .blob(Int(sqlite3_column_bytes(statement, column)))
        default:
            guard let text = sqlite3_column_text(statement, column) else { return .text("") }
            return .text(String(cString: text))
        }
    }

    static func quoteIdentifier(_ name: String) -> String {
        "\"" + name.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
