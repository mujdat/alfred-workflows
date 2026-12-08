import Foundation
import SQLite3

enum SQLValue {
    case text(String)
    case real(Double)
    case integer(Int64)
    case null

    var string: String? {
        switch self {
        case .text(let value): value
        case .real(let value): String(value)
        case .integer(let value): String(value)
        case .null: nil
        }
    }

    var double: Double? {
        switch self {
        case .real(let value): value
        case .integer(let value): Double(value)
        case .text(let value): Double(value)
        case .null: nil
        }
    }

    var integer: Int64? {
        switch self {
        case .integer(let value): value
        case .real(let value): Int64(value)
        case .text(let value): Int64(value)
        case .null: nil
        }
    }
}

struct DatabaseError: Error, CustomStringConvertible {
    let description: String
}

private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

final class Database {
    private var handle: OpaquePointer?

    init(path: String, readOnly: Bool) throws {
        let flags = readOnly
            ? SQLITE_OPEN_READONLY | SQLITE_OPEN_URI
            : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        let encodedPath = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        let target = readOnly ? "file:\(encodedPath)?mode=ro" : path

        guard sqlite3_open_v2(target, &handle, flags, nil) == SQLITE_OK else {
            throw DatabaseError(description: "Cannot open \(path): \(String(cString: sqlite3_errmsg(handle)))")
        }

        sqlite3_busy_timeout(handle, 1000)
    }

    deinit {
        sqlite3_close(handle)
    }

    func execute(_ sql: String, _ parameters: [SQLValue] = []) throws {
        _ = try query(sql, parameters)
    }

    func query(_ sql: String, _ parameters: [SQLValue] = []) throws -> [[SQLValue]] {
        var statement: OpaquePointer?

        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
            throw DatabaseError(description: String(cString: sqlite3_errmsg(handle)))
        }

        defer { sqlite3_finalize(statement) }

        for (offset, parameter) in parameters.enumerated() {
            let index = Int32(offset + 1)

            switch parameter {
            case .text(let value): sqlite3_bind_text(statement, index, value, -1, transient)
            case .real(let value): sqlite3_bind_double(statement, index, value)
            case .integer(let value): sqlite3_bind_int64(statement, index, value)
            case .null: sqlite3_bind_null(statement, index)
            }
        }

        var rows: [[SQLValue]] = []

        while true {
            let status = sqlite3_step(statement)

            if status == SQLITE_DONE {
                break
            }

            guard status == SQLITE_ROW else {
                throw DatabaseError(description: String(cString: sqlite3_errmsg(handle)))
            }

            var row: [SQLValue] = []

            for column in 0..<sqlite3_column_count(statement) {
                switch sqlite3_column_type(statement, column) {
                case SQLITE_INTEGER: row.append(.integer(sqlite3_column_int64(statement, column)))
                case SQLITE_FLOAT: row.append(.real(sqlite3_column_double(statement, column)))
                case SQLITE_NULL: row.append(.null)
                default: row.append(.text(String(cString: sqlite3_column_text(statement, column))))
                }
            }

            rows.append(row)
        }

        return rows
    }
}
