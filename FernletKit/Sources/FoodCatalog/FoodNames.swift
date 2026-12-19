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
/// One small SQLite file per language, `FoodNames-<code>.sqlite`: the English name, the language's base
/// name (Spain's Spanish for `es`) and, only where it differs, another country's ("MX"). Built by
/// `Scripts/food-catalog/food_names.py` from `FoodDataSource/FoodNames-<code>.json`. A new language is one
/// more file and its resource line.
///
/// A name the table does not hold (a person's own food, a branded product, a recipe) is drawn as it is.
///
/// **Concurrency:** immutable but for a lock-guarded cache and statement; safe from any actor. A lookup is a
/// primary-key read, cached up to `cacheLimit` names.
public nonisolated final class FoodNames: @unchecked Sendable {
    /// The most drawn names kept in memory.
    static let cacheLimit = 2_000

    private let database: OpaquePointer?
    private let statement: OpaquePointer?
    private let lock = NSLock()
    private var cache: [String: String] = [:]

    /// The names for an app localization ("es", "es-MX", "es-419"), or nil for English and for a language
    /// that ships no file.
    public convenience init?(localization: String, bundle: Bundle? = nil) {
        guard let language = FernletLanguage(identifier: localization), language != .english,
              let url = (bundle ?? .module).url(forResource: "FoodNames-\(language.rawValue)", withExtension: "sqlite") else { return nil }
        let region = LanguagePack.pack(for: language)?.foodWords.region(forLocalization: localization)
        self.init(url: url, region: region)
    }

    /// The names in one file, a region's own where it has one.
    init?(url: URL, region: String?) {
        guard let handle = CatalogDatabaseFile.open(url, flags: SQLITE_OPEN_FULLMUTEX) else {
            FernletAuditLog.log("foodNames.open.failed", context: ["resource": url.lastPathComponent])
            return nil
        }
        // A country's own names stand in a column named by its code; a region the file lacks reads the base.
        let own = region.map { $0.lowercased() }.flatMap { Self.hasColumn($0, in: handle) ? $0 : nil }
        let column = own.map { "COALESCE(\($0), base)" } ?? "base"
        var prepared: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT \(column) FROM food_name WHERE en = ?;", -1, &prepared, nil) == SQLITE_OK else {
            sqlite3_close(handle)
            FernletAuditLog.log("foodNames.prepare.failed", context: ["resource": url.lastPathComponent])
            return nil
        }
        database = handle
        statement = prepared
    }

    /// Whether the file has a country's column: two letters, and present in the table.
    private static func hasColumn(_ name: String, in handle: OpaquePointer?) -> Bool {
        guard name.count == 2, name.allSatisfy({ $0.isASCII && $0.isLetter }) else { return false }
        var probe: OpaquePointer?
        defer { sqlite3_finalize(probe) }
        return sqlite3_prepare_v2(handle, "SELECT \(name) FROM food_name LIMIT 1;", -1, &probe, nil) == SQLITE_OK
    }

    deinit {
        sqlite3_finalize(statement)
        sqlite3_close(database)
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

    private func read(_ name: String) -> String? {
        sqlite3_reset(statement)
        sqlite3_clear_bindings(statement)
        sqliteBindText(statement, 1, name)
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return sqliteColumnText(statement, 0)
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
