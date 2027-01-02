import Foundation
import SQLite3
@testable import FoodCatalog

/// A small names file in the packed layout `Scripts/food-catalog/food_names.py` writes, for the tests that
/// bind their own names: `name_index`, `language` and compressed `block` rows.
enum FoodNamesTestFile {
    /// One food: its English name and its line's fields (the base name, then each region's own or "").
    typealias Row = (english: String, fields: [String])

    enum Failure: Error { case sqlite(String) }

    /// Writes `rows` as one language's names and returns the file, in a temporary directory.
    ///
    /// - Parameters:
    ///   - rows: The foods, in the order the file keeps them.
    ///   - language: The language's code.
    ///   - regions: The countries the lines hold a field for, in order.
    ///   - blockSize: Names in a block; small, so a few rows span more than one.
    ///   - layout: The `user_version` stamped on the file.
    static func write(_ rows: [Row], language: String = "es", regions: [String] = ["mx"], blockSize: Int = 2,
                      layout: Int64 = FoodNames.layout) throws -> URL {
        let slot: Int64 = 3
        var sql = """
        CREATE TABLE name_index (k INTEGER PRIMARY KEY, ord INTEGER NOT NULL) WITHOUT ROWID;
        CREATE TABLE language (code TEXT PRIMARY KEY, slot INTEGER NOT NULL, block_size INTEGER NOT NULL, regions TEXT NOT NULL) WITHOUT ROWID;
        CREATE TABLE block (id INTEGER PRIMARY KEY, data BLOB NOT NULL);
        INSERT INTO language VALUES ('\(language)', \(slot), \(blockSize), '\(regions.joined(separator: ","))');
        PRAGMA user_version = \(layout);

        """
        for (place, row) in rows.enumerated() {
            sql += "INSERT INTO name_index VALUES (\(FoodNames.key(for: row.english)), \(place));\n"
        }
        for first in stride(from: 0, to: rows.count, by: blockSize) {
            let lines = rows[first..<min(first + blockSize, rows.count)].map { $0.fields.joined(separator: String(FoodNames.fieldSeparator)) }
            let packed = try (Data(lines.joined(separator: String(FoodNames.lineSeparator)).utf8) as NSData).compressed(using: .zlib) as Data
            let hex = packed.map { String(format: "%02X", $0) }.joined()
            sql += "INSERT INTO block VALUES (\(slot * FoodNames.blockSpan + Int64(first)), X'\(hex)');\n"
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("FoodNames-\(UUID().uuidString).sqlite")
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        guard sqlite3_open(url.path, &handle) == SQLITE_OK, sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else {
            throw Failure.sqlite(String(cString: sqlite3_errmsg(handle)))
        }
        return url
    }
}
