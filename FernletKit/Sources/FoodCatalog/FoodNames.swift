import Foundation
import FernletFoundation
import FernletDomainModel
import SQLite3

/// The catalog's food names in the app's language, for DRAWING only (owner, 2026-12-02: every built-in
/// food's name is translated ahead of time, ships inside the app and is looked up, never translated on the
/// phone).
///
/// A food's identity is its frozen English catalog name and id. Those are what is saved, synced, shared,
/// exported, matched and handed to the on-device model, in every language; a screen draws
/// ``shown(_:)-(String)`` of the name and nothing else changes. English draws the name itself and opens no file,
/// but for the few names USDA leaves unclear (`clearerEnglish`).
///
/// One SQLite file, `FoodNames.sqlite`, holds every language (owner, 2027-01-01: six files of 12.1 MB became
/// one of about 1.6 MB, so every language still reads offline from the first launch). It keeps no English
/// name: `name_index` gives a name's place among the English names in order, by a 64-bit sum of the name
/// (``key(for:)``), and each language's names lie in that order in `block` rows of `block_size` names, each
/// row compressed. A line is the language's base name (Spain's Spanish for `es`) and, only where it
/// differs, another country's ("MX"). Sorted by English name, neighbours are alike, which is what makes a
/// block small. Built by `Scripts/food-catalog/food_names.py` from every `FoodDataSource/FoodNames-<code>.json`,
/// which states the layout in full and reads every name back. A new language is one more JSON.
///
/// A name the table does not hold (a person's own food, a branded product, a recipe) is drawn as it is, and
/// so is a built-in food the language has no name for yet. The file holds no English to compare with, so a
/// name that is not a built-in food's is told apart by its sum alone: two names sharing one of 2^64 sums is
/// not a case that is handled, and the build refuses a file in which two built-in names do.
///
/// **Concurrency:** immutable but for lock-guarded caches and statements; safe from any actor. A lookup is
/// two primary-key reads and, the first time a block is needed, one decompress of about 10 KB; names are
/// cached up to `cacheLimit`, blocks up to `blockCacheLimit`.
public nonisolated final class FoodNames: @unchecked Sendable {
    /// The most drawn names kept in memory.
    static let cacheLimit = 2_000
    /// The most opened blocks kept in memory (about 10 KB each).
    static let blockCacheLimit = 32
    /// The file's name in the module's resources.
    static let resourceName = "FoodNames"
    /// The layout this build reads (`PRAGMA user_version`); a file in another is not opened.
    static let layout: Int64 = 1
    /// A block's id is its language's slot times this, plus the place of its first name.
    static let blockSpan: Int64 = 1_000_000
    /// The largest block a file may state; anything else is refused at open.
    static let blockSizeLimit: Int64 = 4_096
    /// Separates a line's fields (U+001F).
    static let fieldSeparator: Character = "\u{1F}"
    /// Separates a block's lines.
    static let lineSeparator: Character = "\n"

    private let database: OpaquePointer?
    private let placeStatement: OpaquePointer?
    private let blockStatement: OpaquePointer?
    /// The language's slot and block size in the file.
    private let slot: Int64, blockSize: Int64
    /// The field of a line that holds the region's own name, when the language has a column for it.
    private let regionField: Int?
    private let lock = NSLock()
    private var cache: [String: String] = [:]
    private var blocks: [Int64: [Substring]] = [:]

    /// The names for an app localization ("es", "es-MX", "es-419"), or nil for English and for a language
    /// the file does not hold.
    public convenience init?(localization: String, bundle: Bundle? = nil) {
        guard let language = FernletLanguage(identifier: localization), language != .english,
              let url = (bundle ?? .module).url(forResource: Self.resourceName, withExtension: "sqlite") else { return nil }
        let region = LanguagePack.pack(for: language)?.foodWords.region(forLocalization: localization)
        self.init(url: url, language: language.rawValue, region: region)
    }

    /// One language's names in a file, a region's own where the language has them.
    ///
    /// - Parameters:
    ///   - url: The names file.
    ///   - language: The language's code as the file states it ("es").
    ///   - region: A country code ("MX"); one the language has no column for reads the base.
    init?(url: URL, language: String, region: String?) {
        guard let handle = CatalogDatabaseFile.open(url, flags: SQLITE_OPEN_FULLMUTEX) else {
            FernletAuditLog.log("foodNames.open.failed", context: ["resource": url.lastPathComponent])
            return nil
        }
        guard Self.integers(handle, "PRAGMA user_version;", binding: nil)?.first == Self.layout,
              let row = Self.languageRow(handle, language),
              let place = Self.prepared(handle, "SELECT ord FROM name_index WHERE k = ?;"),
              let block = Self.prepared(handle, "SELECT data FROM block WHERE id = ?;") else {
            sqlite3_close(handle)
            FernletAuditLog.log("foodNames.prepare.failed", context: ["resource": url.lastPathComponent, "language": language])
            return nil
        }
        database = handle
        placeStatement = place
        blockStatement = block
        slot = row.slot
        blockSize = row.blockSize
        // A country's own names are the field after the base, in the order the file lists its countries.
        regionField = region.flatMap { row.regions.firstIndex(of: $0.lowercased()) }.map { $0 + 1 }
    }

    /// A statement over `handle`, or nil when the file's tables are not this layout's. Finalized by the caller.
    private static func prepared(_ handle: OpaquePointer?, _ sql: String) -> OpaquePointer? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
            sqlite3_finalize(statement)
            return nil
        }
        return statement
    }

    /// The integer columns of the first row `sql` answers, with `binding` as its one text parameter.
    private static func integers(_ handle: OpaquePointer?, _ sql: String, binding: String?) -> [Int64]? {
        guard let statement = prepared(handle, sql) else { return nil }
        defer { sqlite3_finalize(statement) }
        if let binding { sqliteBindText(statement, 1, binding) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return (0..<min(sqlite3_column_count(statement), 8)).map { sqlite3_column_int64(statement, $0) }
    }

    /// A language's row: its slot, its block size (within bounds) and its countries in field order.
    private static func languageRow(_ handle: OpaquePointer?, _ code: String) -> (slot: Int64, blockSize: Int64, regions: [String])? {
        guard let numbers = integers(handle, "SELECT slot, block_size FROM language WHERE code = ?;", binding: code),
              numbers.count == 2, numbers[0] >= 0, numbers[1] > 0, numbers[1] <= blockSizeLimit,
              let statement = prepared(handle, "SELECT regions FROM language WHERE code = ?;") else { return nil }
        defer { sqlite3_finalize(statement) }
        sqliteBindText(statement, 1, code)
        guard sqlite3_step(statement) == SQLITE_ROW, let regions = sqliteColumnText(statement, 0) else { return nil }
        return (numbers[0], numbers[1], regions.split(separator: ",").map(String.init))
    }

    deinit {
        sqlite3_finalize(placeStatement)
        sqlite3_finalize(blockStatement)
        sqlite3_close(database)
    }

    /// The sum a name is filed under: FNV-1a 64 of its UTF-8 bytes, as SQLite's signed integer.
    /// `food_names.py`'s `key` is the same sum.
    static func key(for name: String) -> Int64 {
        var sum: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in name.utf8 {
            sum = (sum ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
        }
        return Int64(bitPattern: sum)
    }

    /// `name` in this language, or `name` itself when the table does not hold it.
    public func name(for name: String) -> String {
        lock.lock(); defer { lock.unlock() }
        if let known = cache[name] { return known }
        let found = read(name) ?? name
        if cache.count >= Self.cacheLimit { cache.removeAll(keepingCapacity: true) }
        cache[name] = found
        return found
    }

    /// The language's name for `name`: the region's own where the line has one, else the base.
    private func read(_ name: String) -> String? {
        sqlite3_reset(placeStatement)
        sqlite3_clear_bindings(placeStatement)
        sqlite3_bind_int64(placeStatement, 1, Self.key(for: name))
        guard sqlite3_step(placeStatement) == SQLITE_ROW else { return nil }
        let place = sqlite3_column_int64(placeStatement, 0)
        guard place >= 0, place < Self.blockSpan else { return nil }
        let first = place - place % blockSize
        guard let lines = block(startingAt: first), Int(place - first) < lines.count else { return nil }
        let fields = lines[Int(place - first)].split(separator: Self.fieldSeparator, omittingEmptySubsequences: false)
        if let regionField, regionField < fields.count, !fields[regionField].isEmpty { return String(fields[regionField]) }
        guard let base = fields.first, !base.isEmpty else { return nil }
        return String(base)
    }

    /// The lines of the block whose first name is at `first`, opened once and kept.
    private func block(startingAt first: Int64) -> [Substring]? {
        if let known = blocks[first] { return known }
        sqlite3_reset(blockStatement)
        sqlite3_clear_bindings(blockStatement)
        sqlite3_bind_int64(blockStatement, 1, slot * Self.blockSpan + first)
        guard sqlite3_step(blockStatement) == SQLITE_ROW, let bytes = sqlite3_column_blob(blockStatement, 0) else { return nil }
        let packed = Data(bytes: bytes, count: Int(sqlite3_column_bytes(blockStatement, 0)))
        let text: String
        do {
            // `.zlib` is the raw DEFLATE stream the build script writes, with no header.
            text = String(decoding: try (packed as NSData).decompressed(using: .zlib) as Data, as: UTF8.self)
        } catch {
            FernletAuditLog.log("foodNames.block.unreadable", context: ["block": "\(first)"])
            return nil
        }
        let lines = text.split(separator: Self.lineSeparator, omittingEmptySubsequences: false)
        if blocks.count >= Self.blockCacheLimit { blocks.removeAll(keepingCapacity: true) }
        blocks[first] = lines
        return lines
    }

    // MARK: - The app's names

    /// The test override, bound with `FoodNames.$testOverride.withValue(…)`; always nil in production.
    @TaskLocal public static var testOverride: FoodNames?

    /// The names of the language the app runs in, opened once; nil in English.
    private static let app: FoodNames? = Bundle.main.preferredLocalizations.first.flatMap { FoodNames(localization: $0) }

    /// The English a screen draws where the catalog's own name leaves something out (the owner,
    /// 2026-12-14). USDA's two plain burrito bowls hold no rice and no beans (0.6 g of carbohydrate and
    /// no fiber in a 225 g bowl) and only their siblings say what they hold ("with beans and rice").
    ///
    /// Drawn, like a translation, and never a name of its own: a search still matches the catalog's
    /// name, so "burrito bowl with rice" does not find a bowl for the rice it lacks, and a logged meal
    /// keeps its food. `FoodNames-es.json` says the same in Spanish. The keys are frozen catalog names.
    static let clearerEnglish: [String: String] = [
        "Burrito bowl, beef or pork": "Burrito bowl, beef or pork, no rice or beans",
        "Burrito bowl, chicken": "Burrito bowl, chicken, no rice or beans"
    ]

    /// `name` as a screen draws it: the app language's name for a built-in food, else `name`.
    public static func shown(_ name: String) -> String {
        guard let names = testOverride ?? app else { return clearerEnglish[name] ?? name }
        return names.name(for: name)
    }

    /// A food as a screen draws it: a person's own food, a product and a recipe keep their own names.
    public static func shown(_ item: FoodItem) -> String {
        item.source.isBundledReference ? shown(item.name) : item.name
    }

    /// A meal's title as a screen draws it: a title that is its foods' names ("Rice, white, cooked, Egg,
    /// whole") is drawn food by food; a title the person wrote is drawn as written.
    ///
    /// - Parameters:
    ///   - title: The meal's title as stored.
    ///   - components: The meal's food names, in order.
    public static func shownTitle(_ title: String, components: [String]) -> String {
        guard !components.isEmpty else { return shown(title) }
        // The merged meal is named by its first three foods (`MealResolutionService.mergedIntoSingleMeal`).
        let named = Array(components.prefix(3))
        if title == named.joined(separator: ", ") { return named.map(shown).joined(separator: ", ") }
        return shown(title)
    }
}
