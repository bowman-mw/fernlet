import Foundation
import SQLite3

/// How a food database stores its rows, read from its `PRAGMA user_version` when it is opened.
///
/// The generators write the plain layout. The two large files (the base catalog and the downloaded
/// branded one) are then rewritten in the compact layout by `Scripts/food-catalog/compact_catalog.py`,
/// which compares every row with its source. Both hold the same foods under the same ids and the same
/// full-text index, so a query answers the same from either (`CompactCatalogLayoutTests`).
///
/// The branded file goes one step further from `BrandedFoods-v2.sqlite` on (that script's `--slim`): its
/// rows hold nutrients as numbers and shared texts as numbers into small tables, and `food` is a view that
/// reads exactly as the compact table does. That is still the compact layout to this reader, which
/// never learns of it; the view must keep every column it selects.
public nonisolated enum FoodCatalogLayout: Sendable {
    /// Versions up to 2: ids, barcodes and normalized names are text, each with an index.
    case plain
    /// Version 3: an id is a number or 16 bytes, a barcode is a number, and a normalized name is stored
    /// only where `CompactCatalogRow/plainlyNormalizes(_:to:)` cannot give it back from the name.
    case compact

    /// The newest version this build reads.
    public static let newestVersion: Int32 = 3

    /// The layout of a file with this `user_version`, or nil for one a later build introduced: such a
    /// file is treated as absent rather than read by rules that may no longer hold.
    public init?(userVersion: Int32) {
        switch userVersion {
        case ...2: self = .plain
        case Self.newestVersion: self = .compact
        default: return nil
        }
    }
}

/// The compact layout's value rules, the Swift half of `Scripts/food-catalog/compact_catalog.py`.
/// Each rule has its twin there (`compact_id`, `compact_gtin`, `plain_rule`); they change together,
/// and only with a new `user_version`.
nonisolated enum CompactCatalogRow {
    /// The largest number a numbered id holds: its last twelve characters, all decimal digits.
    private static let largestNumberedID: Int64 = 999_999_999_999
    /// How many digits a stored barcode has once its leading zeros are back (`FoodBarcode.normalized`).
    private static let barcodeDigits = 14

    /// `00000000-0000-5000-8000-<number>`, the id of a food numbered by USDA. The digits are read as
    /// they are printed, so each byte holds two of them.
    static func id(number: Int64) -> UUID? {
        guard (0...largestNumberedID).contains(number) else { return nil }
        var tail = [UInt8](repeating: 0, count: 6)
        var rest = number
        for index in tail.indices.reversed() {
            let pair = UInt8(rest % 100)
            tail[index] = (pair / 10) << 4 | pair % 10
            rest /= 100
        }
        return UUID(uuid: (0, 0, 0, 0, 0, 0, 0x50, 0, 0x80, 0, tail[0], tail[1], tail[2], tail[3], tail[4], tail[5]))
    }

    /// The number ``id(number:)`` gives `id` back from, or nil when the id is not a numbered one.
    static func number(of id: UUID) -> Int64? {
        let bytes = Self.bytes(of: id)
        guard Array(bytes.prefix(10)) == [0, 0, 0, 0, 0, 0, 0x50, 0, 0x80, 0] else { return nil }
        var number: Int64 = 0
        for byte in bytes.suffix(6) {
            let (tens, ones) = (byte >> 4, byte & 0x0F)
            guard tens < 10, ones < 10 else { return nil }
            number = number * 100 + Int64(tens) * 10 + Int64(ones)
        }
        return number
    }

    /// The id's sixteen bytes in the order it is printed.
    private static func bytes(of id: UUID) -> [UInt8] {
        let b = id.uuid
        return [b.0, b.1, b.2, b.3, b.4, b.5, b.6, b.7, b.8, b.9, b.10, b.11, b.12, b.13, b.14, b.15]
    }

    /// `id` as it is stored, written into a query: a number, or `x'…'` with its thirty-two hex digits.
    /// A `UUID` prints nothing but hex digits and hyphens, so nothing in it can be read as SQL.
    static func sqlLiteral(of id: UUID) -> String {
        if let number = number(of: id) { return String(number) }
        return "x'" + id.uuidString.replacingOccurrences(of: "-", with: "") + "'"
    }

    /// The fourteen-digit barcode a stored number stands for.
    static func barcode(number: Int64) -> String {
        let digits = String(number)
        return String(repeating: "0", count: max(barcodeDigits - digits.count, 0)) + digits
    }

    /// The number a normalized barcode is stored as, or nil when it is not fourteen plain digits.
    static func number(ofBarcode barcode: String) -> Int64? {
        guard barcode.utf8.count == barcodeDigits, barcode.utf8.allSatisfy({ (0x30...0x39).contains($0) }) else { return nil }
        return Int64(barcode)
    }

    /// Whether `name`, lower-cased with every run of anything but `a`-`z` and `0`-`9` made one space,
    /// is `normalized`. Compared byte by byte without building the string: an exact-name lookup for a
    /// common word asks this of thousands of names.
    static func plainlyNormalizes(_ name: String, to normalized: String) -> Bool {
        var wanted = normalized.utf8.makeIterator()
        var owesSpace = false
        var started = false
        for byte in name.utf8 {
            guard let letter = plainLetter(byte) else {
                owesSpace = started
                continue
            }
            if owesSpace, wanted.next() != 0x20 { return false }
            owesSpace = false
            started = true
            if wanted.next() != letter { return false }
        }
        return wanted.next() == nil
    }

    /// `byte` as a lower-case letter or digit, or nil for anything else.
    private static func plainLetter(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x61...0x7A, 0x30...0x39: byte
        case 0x41...0x5A: byte + 0x20
        default: nil
        }
    }
}

/// Reads a food id column as either layout stores it: text, a number, or sixteen bytes. Nil for
/// anything else.
public nonisolated func sqliteColumnFoodID(_ stmt: OpaquePointer?, _ index: Int32) -> UUID? {
    switch sqlite3_column_type(stmt, index) {
    case SQLITE_INTEGER:
        return CompactCatalogRow.id(number: sqlite3_column_int64(stmt, index))
    case SQLITE_BLOB:
        guard sqlite3_column_bytes(stmt, index) == 16, let bytes = sqlite3_column_blob(stmt, index) else { return nil }
        return UUID(uuid: bytes.loadUnaligned(as: uuid_t.self))
    default:
        return sqliteColumnText(stmt, index).flatMap(UUID.init(uuidString:))
    }
}

/// Reads a barcode column as either layout stores it.
nonisolated func sqliteColumnBarcode(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
    guard sqlite3_column_type(stmt, index) == SQLITE_INTEGER else { return sqliteColumnText(stmt, index) }
    return CompactCatalogRow.barcode(number: sqlite3_column_int64(stmt, index))
}
