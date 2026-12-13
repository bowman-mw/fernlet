import Foundation
import SQLite3
import FernletFoundation
import FernletDomainModel

// MARK: - Shared C helpers

/// SQLite asks, via this sentinel destructor, that it copy bound text immediately so the Swift
/// String backing the bind can be transient. Used by both the generator and the read path.
///
/// R7: the bind status is checked rather than implicitly discarded. A failed bind leaves the
/// parameter unset and the query then matches nothing — indistinguishable, without this line, from
/// "no such food".
public nonisolated func sqliteBindText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String?) {
    let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    let status: Int32
    if let value {
        status = sqlite3_bind_text(stmt, index, value, -1, transient)
    } else {
        status = sqlite3_bind_null(stmt, index)
    }
    guard status != SQLITE_OK else { return }
    FernletAuditLog.log("foodCatalog.bind.failed", context: ["index": "\(index)", "status": "\(status)"])
}

/// Reads a TEXT column as a Swift `String`, or nil for SQL NULL. The companion read helper to
/// ``sqliteBindText(_:_:_:)``, likewise shared by the generator and the read path.
public nonisolated func sqliteColumnText(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
    guard let cString = sqlite3_column_text(stmt, index) else { return nil }
    return String(cString: cString)
}

// MARK: - Schema

/// Single source of truth for the `FoodCatalog.sqlite` shape — table/index/FTS DDL, the SELECT
/// column lists, the schema version, and the candidate fetch cap.
///
/// Shared by the generator (`FoodCatalogDatabaseBuilder`, app target — build/test time only) and the
/// read path (``SQLiteBundledFoodSource``). The generator's INSERT column list and the reader's
/// SELECT column list must both agree with these names; ``selectColumns``, the reader's `hydrate`,
/// and the generator's insert routine change in lockstep.
public nonisolated enum FoodCatalogSchema {
    /// The plain layout the generators write: v2 added the nullable `gtin_upc` barcode column (+ index),
    /// which the read path feature-detects at open (`SQLiteBundledFoodSource.hasBarcodeColumn`), so a v1
    /// file still reads. The shipped base catalog and the branded one are then rewritten as v3, the
    /// compact layout (``FoodCatalogLayout``).
    public static let userVersion: Int32 = 2
    public static let resourceName = "FoodCatalog"
    public static let resourceExtension = "sqlite"

    /// Caps how many FTS candidates are hydrated for a single query before the in-memory scorer ranks
    /// them. Broad single 3-char prefixes actually match ~7k–8.2k rows (not "a few hundred"), so this
    /// sits just above the broadest realistic single-token set — realistic queries truncate nothing.
    /// Beyond that (e.g. a 2-char token), the `ORDER BY` in `candidates` guarantees the truncation
    /// still keeps the highest-priority (`survey`/`foundation`, then `srLegacy`) rows the scorer wants,
    /// so ranking parity with the old all-items scorer is preserved for the rows that matter.
    public static let candidateFetchLimit = 10000

    /// Columns selected (in this order) when hydrating a `FoodItem` from a v1 file. Index positions
    /// are mirrored in `SQLiteBundledFoodSource.hydrate` — this list, `hydrate`, and
    /// `FoodCatalogDatabaseBuilder.insertRows` must change in lockstep.
    public static let selectColumns = """
    id, name, brand_source, serving_size, serving_unit, protein, carbs, fat, category, source, \
    data_type, serving_description, verification_policy_days, is_flagged, micronutrients, tags, portions
    """

    /// v2 select list: v1 columns + trailing `gtin_upc` (index 17 in `hydrate`). Used only when the
    /// opened file actually has the column, so v1 files keep preparing statements successfully.
    public static let selectColumnsWithBarcode = selectColumns + ", gtin_upc"

    public static let createFoodTableSQL = """
    CREATE TABLE food (
        food_id INTEGER PRIMARY KEY,
        id TEXT NOT NULL,
        name TEXT NOT NULL,
        normalized_name TEXT NOT NULL,
        brand_source TEXT,
        serving_size REAL NOT NULL,
        serving_unit TEXT NOT NULL,
        protein INTEGER NOT NULL,
        carbs INTEGER NOT NULL,
        fat INTEGER NOT NULL,
        category TEXT NOT NULL,
        source TEXT NOT NULL,
        data_type TEXT NOT NULL,
        serving_description TEXT,
        verification_policy_days INTEGER NOT NULL,
        is_flagged INTEGER NOT NULL,
        micronutrients TEXT,
        tags TEXT,
        portions TEXT,
        gtin_upc TEXT
    );
    """

    public static let createIndexesSQL = """
    CREATE INDEX idx_food_id ON food(id);
    CREATE INDEX idx_food_normalized_name ON food(normalized_name);
    CREATE INDEX idx_food_gtin_upc ON food(gtin_upc);
    """

    // Mirrors the normalization the scorer applies, so the FTS gate matches the scorer gate.
    // Contentless (`content=''`, `columnsize=0`): candidates() only reads matching rowids back
    // (= food_id) and never the indexed text, so storing a copy of it would just bloat the file.
    public static let createFTSSQL = """
    CREATE VIRTUAL TABLE food_fts USING fts5(name, category, tags, content='', columnsize=0, tokenize='unicode61');
    """
}

// MARK: - Source abstraction

/// The read-only bundled food set (the ~13k USDA/curated foods) behind ``FoodCatalog``.
///
/// Backed by ``SQLiteBundledFoodSource`` in production (both the base catalog and the attachable
/// branded catalog) and by ``InMemoryBundledFoodSource`` in tests. Conformers return candidate
/// rows for a query plus point lookups; ranking is left to `FoodItemSearch` via ``FoodCatalog``.
/// Conformers must be `Sendable` and safe to query from any actor — ``FoodCatalog`` calls them off
/// the main actor on the AI meal-resolution path.
public nonisolated protocol BundledFoodSource: Sendable {
    /// All rows whose name/category/tags satisfy the search gate for `query` (every query token must
    /// match an indexed token by equality or prefix). May return more than the caller needs — the
    /// scorer trims and ranks, and since research §26 fix 1.8 it also applies a NAME-only floor on
    /// top, so a row retrieved on a category/tag hit alone is fetched here and then not presented.
    /// Retrieval is deliberately the wider of the two on THAT axis: narrowing the FTS side would give
    /// the scorer no way to reconsider.
    ///
    /// - Parameter query: The search text whose tokens every returned row must match.
    /// - Parameter stripsStopwords: Must be the SAME value the scorer will use for this query (see
    ///   `FoodItemSearch.results(for:in:limit:stripsStopwords:)`). It is a parameter rather than an
    ///   assumption because the two sides silently disagreeing is a measured hazard, not a
    ///   hypothetical — see ``SQLiteBundledFoodSource/candidates(forQuery:stripsStopwords:)``.
    func candidates(forQuery query: String, stripsStopwords: Bool) -> [FoodItem]
    /// The bounded form used only by partial matching. SQLite overrides it so a fallback variant
    /// cannot hydrate the normal 10,000-row cap before the scorer trims it.
    func candidates(forQuery query: String, stripsStopwords: Bool, limit: Int) -> [FoodItem]
    func item(id: UUID) -> FoodItem?
    func items(ids: [UUID]) -> [FoodItem]
    func exactMatch(normalizedName: String) -> FoodItem?
    /// Point lookup by NORMALIZED GTIN (see `FoodBarcode.normalized`). Returns nil when the backing
    /// file predates the v2 `gtin_upc` column (the shipped v1 database) or carries no barcode data.
    func item(barcode: String) -> FoodItem?
    /// Rows whose BRAND FIELD has a word starting with `brandWord` and whose name, category or tags pass
    /// the gate for `productQuery` — the typed surface's zero-result brand route (2026-10-29 brand
    /// fixes), for products like Quest bars whose brand is stored only in `brandSource`. A candidate
    /// pool, not an answer: ``FoodCatalog`` checks the whole brand run and the scorer gates the product
    /// words on the NAME. Bounded by `limit`.
    func brandFieldCandidates(brandWord: String, productQuery: String, stripsStopwords: Bool, limit: Int) -> [FoodItem]
    /// The words this source's search index knows, with their food counts, for the offered spelling
    /// suggestion (`FoodSearchVocabulary`). At most `limit` words; empty when the index cannot say.
    func searchVocabulary(limit: Int) -> [FoodSearchTerm]
    /// Rows whose index states `letters` as an exact, adjacent run of single-character words and passes
    /// the gate for `productQuery` (which may be empty) — the typed surface's single-letter-brand route
    /// (`FoodBrandInitialism`; "m&m's" is stored as the words "m m s"). A candidate pool: ``FoodCatalog``
    /// checks that the NAME states the letters. Bounded by `limit`.
    func initialismCandidates(letters: [String], productQuery: String, limit: Int) -> [FoodItem]
    /// The names of this source's reference rows (``FoodReferenceName``, never a branded or restaurant
    /// product), at most `limit`: what ``FoodReferenceIndex`` is built from (2026-12-02).
    func referenceNames(limit: Int) -> [FoodReferenceName]
    /// How many of this source's foods the index says carry `word` whole; 0 when it cannot say.
    func documentCount(of word: String) -> Int
    /// The packaged products that pass the search gate for `query` and whose names are at most
    /// `maxNameCharacters` long (a name that says little more than the query), at most `limit`.
    func packagedCandidates(forQuery query: String, maxNameCharacters: Int, limit: Int) -> [FoodItem]
    var count: Int { get }
}

public extension BundledFoodSource {
    /// The typed-query form: stopwords stripped, matching `FoodItemSearch`'s own default.
    /// Protocol requirements cannot carry default arguments, so the default lives here.
    func candidates(forQuery query: String) -> [FoodItem] {
        candidates(forQuery: query, stripsStopwords: true)
    }

    func candidates(forQuery query: String, stripsStopwords: Bool, limit: Int) -> [FoodItem] {
        guard limit > 0 else { return [] }
        return Array(candidates(forQuery: query, stripsStopwords: stripsStopwords).prefix(limit))
    }

    /// The array-backed form: the product candidates filtered to a brand field with a word starting
    /// with `brandWord`.
    func brandFieldCandidates(brandWord: String, productQuery: String, stripsStopwords: Bool, limit: Int) -> [FoodItem] {
        guard limit > 0, !brandWord.isEmpty else { return [] }
        let matching = candidates(forQuery: productQuery, stripsStopwords: stripsStopwords).filter { item in
            FoodItemSearch.normalized(item.brandSource ?? "").split(separator: " ").contains { $0.hasPrefix(brandWord) }
        }
        return Array(matching.prefix(limit))
    }

    /// No index to read: no vocabulary, so no suggestion.
    func searchVocabulary(limit: Int) -> [FoodSearchTerm] { [] }

    /// A source with no reference rows of its own.
    func referenceNames(limit: Int) -> [FoodReferenceName] { [] }

    /// No index to read.
    func documentCount(of word: String) -> Int { 0 }

    /// The array-backed form: the search candidates that are short-named products.
    func packagedCandidates(forQuery query: String, maxNameCharacters: Int, limit: Int) -> [FoodItem] {
        guard limit > 0 else { return [] }
        return Array(candidates(forQuery: query, stripsStopwords: false).filter {
            ($0.dataType == .branded || $0.dataType == .restaurant) && $0.name.count <= maxNameCharacters
        }.prefix(limit))
    }

    /// The array-backed form: the product candidates whose names state the letters as whole words.
    func initialismCandidates(letters: [String], productQuery: String, limit: Int) -> [FoodItem] {
        guard limit > 0, letters.count >= 2 else { return [] }
        let matching = candidates(forQuery: productQuery, stripsStopwords: false).filter { item in
            FoodBrandAgreement.states(letters, in: FoodItemSearch.normalized(item.name))
        }
        return Array(matching.prefix(limit))
    }
}

// MARK: - SQLite-backed source

/// Opens the bundled `FoodCatalog.sqlite` read-only and answers candidate/point queries.
///
/// The production ``BundledFoodSource``. One instance serves the base catalog (the `Bundle.module`
/// resource); a second, tuned via `skipPriorityOrder`/`candidateCap`, serves the attachable branded
/// catalog. Candidate retrieval runs an FTS5 prefix-AND match that mirrors
/// `FoodItemSearch`'s hard gate, de-biased by a data-type priority `ORDER BY` so the fetch cap never
/// silently drops the top-priority rows; hydration decodes the JSON-blob columns
/// (micronutrients/tags/portions) back into `FoodItem`s. The file's layout (``FoodCatalogLayout``) and
/// the v2 `gtin_upc` barcode column are read once at open, so the same read path serves the compact
/// files the app ships and the plain ones the generators write. All access is serialized on a private queue so the single connection is
/// safe to share across actors (`@unchecked Sendable`); open failures return nil from init, and any
/// query failure degrades to an empty result rather than throwing.
public nonisolated final class SQLiteBundledFoodSource: BundledFoodSource, @unchecked Sendable {
    private let db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.fernlet.foodcatalog.sqlite")
    public let count: Int
    /// Whether the opened file carries the v2 `gtin_upc` column. Feature-detected once at open
    /// (PRAGMA table_info) so the same read path serves a v1 file — its statements never reference the
    /// missing column.
    let hasBarcodeColumn: Bool
    /// How the opened file stores ids, barcodes and normalized names.
    private let layout: FoodCatalogLayout
    /// When true, `candidates(forQuery:)` omits the data-type priority `ORDER BY`. Set for the
    /// attachable branded database, which is 100% one `data_type` — the sort would be a wasted
    /// O(matchset) pass over an identical key. The base catalog keeps it (see `candidates`).
    private let skipPriorityOrder: Bool
    /// Row cap applied to `candidates(forQuery:)`. Defaults to `candidateFetchLimit` (the base
    /// catalog's tuned cap); the branded source can pass a smaller cap.
    private let candidateCap: Int

    /// Locates `<resourceName>.sqlite` in `bundle` (defaults to this module's resource bundle; the
    /// name defaults to the base `FoodCatalog`, and a generic layer passes its own, see
    /// ``BundledFoodLayers``). Returns nil when the resource is absent so callers can fall back to a
    /// user-items-only catalog rather than crashing. `nil` resolves to `.module`; `.module` is
    /// synthesized as internal, so it cannot appear as a default-argument value in this public initializer.
    public convenience init?(
        bundle: Bundle? = nil,
        resourceName: String = FoodCatalogSchema.resourceName,
        skipPriorityOrder: Bool = false,
        candidateCap: Int = FoodCatalogSchema.candidateFetchLimit
    ) {
        let bundle = bundle ?? .module
        guard let url = bundle.url(forResource: resourceName, withExtension: FoodCatalogSchema.resourceExtension) else {
            return nil
        }
        self.init(url: url, skipPriorityOrder: skipPriorityOrder, candidateCap: candidateCap)
    }

    /// Opens the database file at `url` read-only; returns nil when it cannot be opened, or when a later
    /// build wrote it in a layout this one does not know (``FoodCatalogLayout``).
    ///
    /// The connection holds no lock on the file (``CatalogDatabaseFile``), so a query still running
    /// when the app is suspended never gets the app killed.
    ///
    /// - Parameters:
    ///   - url: The SQLite catalog file to open read-only.
    ///   - skipPriorityOrder: Pass true for a single-`data_type` file (the branded catalog) to
    ///     skip the wasted priority sort in `candidates(forQuery:)`.
    ///   - candidateCap: Row cap for `candidates(forQuery:)`; defaults to the base catalog's tuned
    ///     `FoodCatalogSchema.candidateFetchLimit`.
    public init?(
        url: URL,
        skipPriorityOrder: Bool = false,
        candidateCap: Int = FoodCatalogSchema.candidateFetchLimit
    ) {
        // R5: a non-positive cap is not a cap — SQLite reads `LIMIT -1` as NO limit, the exact
        // opposite of what the parameter means.
        guard candidateCap > 0 else { return nil }
        guard let handle = CatalogDatabaseFile.open(url) else { return nil }
        guard let layout = FoodCatalogLayout(userVersion: Self.userVersion(handle)) else {
            sqlite3_close(handle)
            return nil
        }
        self.db = handle
        self.layout = layout
        self.count = Self.scalarCount(handle)
        self.hasBarcodeColumn = Self.columnExists(handle, table: "food", column: "gtin_upc")
        self.skipPriorityOrder = skipPriorityOrder
        self.candidateCap = candidateCap
    }

    /// The select list matching this file's schema — v1 files must never see `gtin_upc`.
    private var selectColumns: String {
        hasBarcodeColumn ? FoodCatalogSchema.selectColumnsWithBarcode : FoodCatalogSchema.selectColumns
    }

    deinit { sqlite3_close(db) }

    /// All rows whose indexed name/category/tags pass the FTS5 prefix-AND gate for `query`, hydrated
    /// up to the candidate cap in data-type-priority order (see the in-body comments for the
    /// de-bias rationale).
    /// - Parameter query: The search text, tokenized into the FTS5 MATCH expression.
    /// - Parameter stripsStopwords: Passed straight to `FoodItemSearch.searchTokens`, so the MATCH
    ///   expression is built from the SAME token set the scorer will gate on.
    ///
    ///   **This was a defect and the numbers are why it is now a parameter.** `searchTokens` used to
    ///   be called here unconditionally, so on the resolver path — every `stripsStopwords: false`
    ///   caller — retrieval STRIPPED quantity words while the scorer KEPT them. Retrieval for the
    ///   sub-phrase "piece chicken" fetched the 5,270 rows matching `chicken*` alone, where the
    ///   scorer wanted the 12 matching `piece* AND chicken*`; "slice cheese" fetched 8,982 against a
    ///   wanted 182.
    ///
    ///   Over-fetching is normally harmless because the scorer trims — but not against a CAP. The
    ///   branded pack attaches ~364k rows with `candidateCap = 600` and
    ///   `skipPriorityOrder: true`, which means no `ORDER BY` at all and truncation in rowid order:
    ///   an 8,982-row fetch capped at 600 keeps whichever rows happen to have low `food_id`, and the
    ///   rows carrying BOTH typed words survive only by accident, while the 182-row AND set would
    ///   have fitted with room to spare. Fix 2.3 (indexing `brand_source`) pushes thousands more
    ///   branded rows through the same gate and makes the arithmetic worse.
    public func candidates(forQuery query: String, stripsStopwords: Bool) -> [FoodItem] {
        candidates(forQuery: query, stripsStopwords: stripsStopwords, limit: candidateCap)
    }

    public func candidates(forQuery query: String, stripsStopwords: Bool, limit: Int) -> [FoodItem] {
        guard limit > 0 else { return [] }
        guard let match = Self.matchExpression(for: query, stripsStopwords: stripsStopwords) else { return [] }
        // Prefix-AND across all FTS columns mirrors the scorer's hard gate exactly — including the
        // stopword rules, which live inside `searchTokens` so both sides inherit them from one place
        // AND take the same `stripsStopwords` (sharing the function was necessary and, as the
        // parameter's doc records, not sufficient). FTS5 has no built-in stopword support, so a
        // stripped term simply is never emitted. Each token expands
        // to its singular/plural match variants (`FoodItemSearch.matchVariants`) so the FTS surfaces
        // the same rows the scorer will accept — a plural query reaches the singular canonical food,
        // and a consonant-"y" singular its "-ies" plural (`strawberry*` OR `strawberries*`), the one
        // plural its own prefix term misses.
        // The variants are OR'd (a token passes on any form) and the tokens AND'd, matching the gate's
        // "every query token must match" semantics. FTS5 requires an explicit `AND` between grouped
        // terms. Tokens/variants are normalized to letters/digits, so none collide with FTS syntax.
        // Canonical FTS5 form: match against the virtual table directly (its rowid is the food_id),
        // then resolve the rows. More portable than a JOIN+MATCH across SQLite versions.
        // ORDER BY de-biases the LIMIT truncation: without it SQLite returns the lowest food_ids, and
        // the top-priority `survey`/`foundation` foods carry the HIGHEST ids, so 100% of them were
        // silently dropped for broad prefixes ("chi"/"che"/"cho") that overflow the cap. The CASE
        // mirrors `FoodItemSearch.dataTypePriority(_, brandQuery: false)` — truncation only bites broad
        // *generic* prefixes (brand queries match too few rows to overflow), so the non-brand ordering
        // is the correct de-bias; the scorer still applies the final, brand-aware ranking.
        //
        // `skipPriorityOrder` OMITS that ORDER BY: the branded database is 100% one `data_type`,
        // so the CASE key is identical for every matched row and the sort is a wasted O(matchset)
        // pass — dropping it takes a broad-prefix branded query from ~29ms to ~5ms. The scorer still
        // applies the final, brand-aware ranking over the hydrated candidates.
        let priorityOrder = skipPriorityOrder ? "" :
            "ORDER BY CASE data_type WHEN 'foundation' THEN 5 WHEN 'survey' THEN 4 WHEN 'srLegacy' THEN 3 WHEN 'branded' THEN 2 WHEN 'restaurant' THEN 1 ELSE 0 END DESC, food_id ASC "
        let boundedLimit = min(limit, candidateCap)
        let sql = """
        SELECT \(selectColumns) FROM food \
        WHERE food_id IN (SELECT rowid FROM food_fts WHERE food_fts MATCH ?) \
        \(priorityOrder)LIMIT \(boundedLimit);
        """
        return fetchRows(sql) { stmt in sqliteBindText(stmt, 1, match) }
    }

    /// Point lookup by the food's stable UUID (stored as its string form in the indexed `id` column).
    /// The FTS5 prefix-AND expression `candidates` matches with (see its in-body comments), or nil when
    /// `query` has no search token.
    private static func matchExpression(for query: String, stripsStopwords: Bool) -> String? {
        let tokens = FoodItemSearch.searchTokens(in: query, stripsStopwords: stripsStopwords)
        guard !tokens.isEmpty else { return nil }
        return tokens
            .map { token -> String in
                let terms = FoodItemSearch.matchVariants(for: token).map { "\($0)*" }
                return terms.count == 1 ? terms[0] : "(" + terms.joined(separator: " OR ") + ")"
            }
            .joined(separator: " AND ")
    }

    /// The most gate rows one brand-field query may read through its `LIKE`. A broad product word
    /// ("cheese" passes 35,000 branded rows) is filtered row by row, so the scan is bounded rather
    /// than left to the size of the catalog; a brand's rows past it are not offered for that word.
    static let brandFieldScanLimit = 20_000

    /// The product words' FTS gate, narrowed to rows whose `brand_source` has a word starting with
    /// `brandWord` (a `LIKE` over the rows the gate already chose, so no full-table scan, and at most
    /// `brandFieldScanLimit` of them). `brandWord` is a normalized search token — letters and digits
    /// only — so it carries no `LIKE` wildcard. A hyphen in the brand field reads as a space, as it
    /// does in a normalized query, so "cola" reaches "Coca-Cola".
    public func brandFieldCandidates(brandWord: String, productQuery: String, stripsStopwords: Bool, limit: Int) -> [FoodItem] {
        guard limit > 0, !brandWord.isEmpty,
              let match = Self.matchExpression(for: productQuery, stripsStopwords: stripsStopwords) else { return [] }
        let brand = "replace(lower(brand_source), '-', ' ')"
        let sql = """
        SELECT \(selectColumns) FROM food \
        WHERE food_id IN (SELECT rowid FROM food_fts WHERE food_fts MATCH ? LIMIT \(Self.brandFieldScanLimit)) \
        AND (\(brand) LIKE ? OR \(brand) LIKE ?) \
        LIMIT \(min(limit, candidateCap));
        """
        return fetchRows(sql) { stmt in
            sqliteBindText(stmt, 1, match)
            sqliteBindText(stmt, 2, brandWord + "%")
            sqliteBindText(stmt, 3, "% " + brandWord + "%")
        }
    }

    /// The FTS5 PHRASE for `letters` ("m m"), AND-ed with the product words' gate when there are any.
    /// A one-character word can never be a prefix term (`m*` is half the catalog) but is an exact
    /// token of the index, so the phrase is precise. `letters` are normalized single characters —
    /// letters and digits — so nothing inside the quotes is FTS syntax; anything else is refused.
    public func initialismCandidates(letters: [String], productQuery: String, limit: Int) -> [FoodItem] {
        guard limit > 0, letters.count >= 2,
              letters.allSatisfy({ $0.count == 1 && $0.allSatisfy { $0.isLetter || $0.isNumber } }) else { return [] }
        var match = "\"" + letters.joined(separator: " ") + "\""
        if let product = Self.matchExpression(for: productQuery, stripsStopwords: false) { match += " AND " + product }
        let sql = """
        SELECT \(selectColumns) FROM food \
        WHERE food_id IN (SELECT rowid FROM food_fts WHERE food_fts MATCH ?) \
        LIMIT \(min(limit, candidateCap));
        """
        return fetchRows(sql) { stmt in sqliteBindText(stmt, 1, match) }
    }

    /// The index's own word list through an `fts5vocab` table in the connection's TEMP schema (writable
    /// even on this read-only file), most common words first. Empty on any SQLite failure.
    public func searchVocabulary(limit: Int) -> [FoodSearchTerm] {
        guard limit > 0 else { return [] }
        return queue.sync {
            guard let db, sqlite3_exec(db, Self.vocabularyTableSQL, nil, nil, nil) == SQLITE_OK else { return [] }
            var stmt: OpaquePointer?
            let sql = "SELECT term, doc FROM temp.food_vocab ORDER BY doc DESC LIMIT \(limit);"
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            var terms: [FoodSearchTerm] = []
            while terms.count < limit, sqlite3_step(stmt) == SQLITE_ROW {
                guard let term = sqliteColumnText(stmt, 0) else { continue }
                terms.append(FoodSearchTerm(term: term, documents: Int(sqlite3_column_int64(stmt, 1))))
            }
            return terms
        }
    }

    /// The reference rows' names without their nutrition, so an index of all of them is cheap to build.
    public func referenceNames(limit: Int) -> [FoodReferenceName] {
        guard limit > 0 else { return [] }
        return queue.sync {
            guard let db else { return [] }
            var stmt: OpaquePointer?
            let sql = """
            SELECT id, name, category, source, data_type FROM food \
            WHERE data_type NOT IN ('branded', 'restaurant') ORDER BY food_id LIMIT \(limit);
            """
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            var names: [FoodReferenceName] = []
            while names.count < limit, sqlite3_step(stmt) == SQLITE_ROW {
                guard let id = sqliteColumnFoodID(stmt, 0), let name = sqliteColumnText(stmt, 1) else { continue }
                let category = sqliteColumnText(stmt, 2) ?? ""
                let dataType = sqliteColumnText(stmt, 4).flatMap(FoodDataType.init(rawValue:)) ?? .srLegacy
                guard !BundledRowCorrection.isMisfiledBrandedProduct(id: id, category: category, dataType: dataType) else { continue }
                names.append(FoodReferenceName(
                    id: id, name: name, category: category,
                    source: sqliteColumnText(stmt, 3).flatMap(FoodItemSource.init(rawValue:)) ?? .usda, dataType: dataType))
            }
            return names
        }
    }

    /// The gate's rows narrowed to short-named products before they are hydrated, so a common word costs
    /// the few rows that could be the plain product and not the whole match set.
    public func packagedCandidates(forQuery query: String, maxNameCharacters: Int, limit: Int) -> [FoodItem] {
        guard limit > 0, let match = Self.matchExpression(for: query, stripsStopwords: false) else { return [] }
        let sql = """
        SELECT \(selectColumns) FROM food \
        WHERE food_id IN (SELECT rowid FROM food_fts WHERE food_fts MATCH ?) \
        AND data_type IN ('branded', 'restaurant') AND length(name) <= \(maxNameCharacters) LIMIT \(limit);
        """
        return fetchRows(sql) { stmt in sqliteBindText(stmt, 1, match) }
    }

    /// One word's row of the index vocabulary (an indexed lookup, not a scan).
    public func documentCount(of word: String) -> Int {
        queue.sync {
            guard let db, !word.isEmpty, sqlite3_exec(db, Self.vocabularyTableSQL, nil, nil, nil) == SQLITE_OK else { return 0 }
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT doc FROM temp.food_vocab WHERE term = ?;", -1, &stmt, nil) == SQLITE_OK else { return 0 }
            defer { sqlite3_finalize(stmt) }
            sqliteBindText(stmt, 1, word)
            return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int64(stmt, 0)) : 0
        }
    }

    private static let vocabularyTableSQL =
        "CREATE VIRTUAL TABLE IF NOT EXISTS temp.food_vocab USING fts5vocab(main, 'food_fts', 'row');"

    public func item(id: UUID) -> FoodItem? {
        items(ids: [id]).first
    }

    /// The spellings `id` may be stored under. The bundled files store upper case, as `UUID.uuidString`
    /// writes it; the branded file (built by a Python script) stores lower case, and SQLite compares text
    /// exactly, so a lookup by the upper-case spelling alone found none of its 364,457 rows: a recipe row
    /// bound to one lost its food the moment it was read back (found 2026-12-02).
    static func storedSpellings(of id: UUID) -> [String] {
        let upper = id.uuidString
        let lower = upper.lowercased()
        return lower == upper ? [upper] : [upper, lower]
    }

    /// The largest number of ids one `IN (...)` query may carry.
    ///
    /// R5: SQLite's `SQLITE_MAX_VARIABLE_NUMBER` caps bound parameters; past it the prepare fails
    /// and `fetchRows` returns `[]`, so every ingredient of a large recipe set would resolve to
    /// nothing. 500 is comfortably inside SQLite's default (999) on every platform Fernlet ships to.
    static let maxIDsPerQuery = 500

    /// Batch point lookup — a single `IN` query per `maxIDsPerQuery` chunk; rows come back in
    /// SQLite's own order, not the caller's `ids` order.
    public func items(ids: [UUID]) -> [FoodItem] {
        guard !ids.isEmpty else { return [] }
        if layout == .compact { return compactItems(ids: ids) }
        var results: [FoodItem] = []
        var remaining = ids.flatMap(Self.storedSpellings(of:))[...]
        while !remaining.isEmpty {
            let chunk = Array(remaining.prefix(Self.maxIDsPerQuery))
            remaining = remaining.dropFirst(chunk.count)
            let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ", ")
            let sql = "SELECT \(selectColumns) FROM food WHERE id IN (\(placeholders));"
            results += fetchRows(sql) { stmt in
                for (offset, spelling) in chunk.enumerated() {
                    sqliteBindText(stmt, Int32(offset + 1), spelling)
                }
            }
        }
        return results
    }

    /// The compact layout's id lookup: the ids are written into the statement as they are stored.
    private func compactItems(ids: [UUID]) -> [FoodItem] {
        var results: [FoodItem] = []
        var remaining = ids[...]
        while !remaining.isEmpty {
            let chunk = remaining.prefix(Self.maxIDsPerQuery)
            remaining = remaining.dropFirst(chunk.count)
            let listed = chunk.map(CompactCatalogRow.sqlLiteral(of:)).joined(separator: ", ")
            results += fetchRows("SELECT \(selectColumns) FROM food WHERE id IN (\(listed));") { _ in }
        }
        return results
    }

    /// The compact layout's exact-name lookup. No index holds the normalized names, but the full-text
    /// index holds their words: a name that opens with exactly these words, in order, is a candidate,
    /// and the row's own name then decides. Same answer as the plain layout's query: the first by name,
    /// in SQLite's byte order, and by row among equal names.
    private func compactExactMatch(_ normalizedName: String) -> FoodItem? {
        guard !normalizedName.isEmpty, !normalizedName.contains("\"") else { return nil }
        let found: Int64? = queue.sync {
            guard let db else { return nil }
            var stmt: OpaquePointer?
            let sql = """
            SELECT food_id, name, normalized_name FROM food \
            WHERE food_id IN (SELECT rowid FROM food_fts WHERE food_fts MATCH ?);
            """
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
            defer { sqlite3_finalize(stmt) }
            sqliteBindText(stmt, 1, "name : ^ \"\(normalizedName)\"")
            var first: (row: Int64, name: String)?
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let name = sqliteColumnText(stmt, 1) else { continue }
                let matches = sqliteColumnText(stmt, 2).map { $0 == normalizedName }
                    ?? CompactCatalogRow.plainlyNormalizes(name, to: normalizedName)
                guard matches else { continue }
                if let first, !name.utf8.lexicographicallyPrecedes(first.name.utf8) { continue }
                first = (sqlite3_column_int64(stmt, 0), name)
            }
            return first?.row
        }
        guard let found else { return nil }
        return fetchRows("SELECT \(selectColumns) FROM food WHERE food_id = \(found);") { _ in }.first
    }

    /// The alphabetically first row whose `normalized_name` equals `normalizedName` (deterministic
    /// tie-break), or nil.
    public func exactMatch(normalizedName: String) -> FoodItem? {
        if layout == .compact { return compactExactMatch(normalizedName) }
        let sql = "SELECT \(selectColumns) FROM food WHERE normalized_name = ? ORDER BY name LIMIT 1;"
        return fetchRows(sql) { stmt in sqliteBindText(stmt, 1, normalizedName) }.first
    }

    /// Point lookup by normalized GTIN; always nil on a v1 file, which has no `gtin_upc` column.
    public func item(barcode: String) -> FoodItem? {
        // v1 files have no gtin_upc column — never reference it there.
        guard hasBarcodeColumn else { return nil }
        if layout == .compact {
            guard let number = CompactCatalogRow.number(ofBarcode: barcode) else { return nil }
            return fetchRows("SELECT \(selectColumns) FROM food WHERE gtin_upc = \(number) ORDER BY name LIMIT 1;") { _ in }.first
        }
        let sql = "SELECT \(selectColumns) FROM food WHERE gtin_upc = ? ORDER BY name LIMIT 1;"
        return fetchRows(sql) { stmt in sqliteBindText(stmt, 1, barcode) }.first
    }

    // MARK: Query execution

    /// Prepares, binds, steps, and hydrates `sql` on the serial queue. Any SQLite failure
    /// (prepare error, missing db) yields an empty array — the read path never throws.
    private func fetchRows(_ sql: String, bind: (OpaquePointer?) -> Void) -> [FoodItem] {
        queue.sync {
            guard let db else { return [] }
            var stmt: OpaquePointer?
            // R7: a prepare failure (schema mismatch, too many bound variables) turns every lookup
            // into "no results"; the recovery is unchanged — an empty array — but it is now named.
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                let message = sqlite3_errmsg(db).map { String(cString: $0) } ?? "unknown"
                FernletAuditLog.log("foodCatalog.prepare.failed", context: ["error": message])
                return []
            }
            defer { sqlite3_finalize(stmt) }
            bind(stmt)
            // One decoder per fetch, not per row (roadmap G1, F8: up to 10,000 rows per keystroke).
            let decoder = JSONDecoder()
            var results: [FoodItem] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                // A superseded typed search stops here; its answer is dropped anyway (F8).
                if results.count % Self.cancellationCheckInterval == 0, TypedSearchScope.isSuperseded { return [] }
                if let item = Self.hydrate(stmt, includesBarcode: hasBarcodeColumn, decoder: decoder) {
                    results.append(item)
                }
            }
            return results
        }
    }

    /// How many rows a fetch hydrates between checks for a superseded typed search.
    static let cancellationCheckInterval = 128

    /// The `food` table's total row count, read once at open to seed `count`.
    private static func scalarCount(_ db: OpaquePointer?) -> Int {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM food;", -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int64(stmt, 0)) : 0
    }

    /// Whether the file can still be read: one row picked at random, so it is seldom one SQLite holds in
    /// memory. A downloaded file the system deletes while it is open fails every later read, and a failed
    /// read is an empty answer (measured 2026-12-13), so without asking it looks like "no such food".
    /// The generators number `food_id` from 1 without gaps.
    public func stillAnswers() -> Bool {
        queue.sync {
            guard let db, count > 0 else { return false }
            var stmt: OpaquePointer?
            let sql = "SELECT name FROM food WHERE food_id = \(Int.random(in: 1...count));"
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
            defer { sqlite3_finalize(stmt) }
            return sqlite3_step(stmt) == SQLITE_ROW
        }
    }

    /// The file's `PRAGMA user_version`; 0 when it cannot be read (the row count is 0 then too).
    private static func userVersion(_ db: OpaquePointer?) -> Int32 {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA user_version;", -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? sqlite3_column_int(stmt, 0) : 0
    }

    /// One-time open-time feature detection so v1 files never see queries against v2-only columns.
    private static func columnExists(_ db: OpaquePointer?, table: String, column: String) -> Bool {
        var stmt: OpaquePointer?
        // PRAGMA statements cannot bind parameters; `table` is a compile-time constant here.
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(\(table));", -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if sqliteColumnText(stmt, 1) == column { return true }
        }
        return false
    }

    /// Builds a `FoodItem` from a result row. Column order must match `FoodCatalogSchema.selectColumns`
    /// (+ trailing `gtin_upc` at index 17 when `includesBarcode`). The row then passes through
    /// ``BundledRowCorrection`` — the load-time fixes for defects in the committed file.
    private static func hydrate(_ stmt: OpaquePointer?, includesBarcode: Bool, decoder: JSONDecoder) -> FoodItem? {
        guard let id = sqliteColumnFoodID(stmt, 0) else { return nil }
        func decodeJSON<T: Decodable>(_ type: T.Type, _ index: Int32) -> T? {
            guard let text = sqliteColumnText(stmt, index), let data = text.data(using: .utf8) else { return nil }
            return try? decoder.decode(type, from: data)
        }

        let source = sqliteColumnText(stmt, 9).flatMap(FoodItemSource.init(rawValue:)) ?? .usda
        let dataType = sqliteColumnText(stmt, 10).flatMap(FoodDataType.init(rawValue:)) ?? .srLegacy
        let item = FoodItem(
            id: id,
            name: sqliteColumnText(stmt, 1) ?? "",
            brandSource: sqliteColumnText(stmt, 2),
            servingSize: max(sqlite3_column_double(stmt, 3), 0.01),
            servingUnit: sqliteColumnText(stmt, 4) ?? RecipeUnit.gram.rawValue,
            macros: Macros(
                protein: Int(sqlite3_column_int(stmt, 5)),
                carbs: Int(sqlite3_column_int(stmt, 6)),
                fat: Int(sqlite3_column_int(stmt, 7))
            ),
            micronutrients: decodeJSON(Micronutrients.self, 14) ?? Micronutrients(),
            category: sqliteColumnText(stmt, 8) ?? "USDA",
            source: source,
            dataType: dataType,
            servingDescription: sqliteColumnText(stmt, 11),
            verificationPolicyDays: Int(sqlite3_column_int(stmt, 12)),
            tags: decodeJSON([String].self, 15) ?? [],
            portions: decodeJSON([FoodPortion].self, 16) ?? [],
            barcode: includesBarcode ? sqliteColumnBarcode(stmt, 17) : nil
        )
        return BundledRowCorrection.corrected(item)
    }
}

// MARK: - In-memory source (tests)

/// A trivial bundled source backed by an in-memory array — the test double for
/// ``SQLiteBundledFoodSource``.
///
/// Used by tests (and as `bundled(bundle:)`'s empty fallback when the SQLite resource
/// is missing) so they don't need the generated database. `candidates(forQuery:)` returns
/// everything; ``FoodCatalog``'s scorer applies the real gate and ranking, so results match the
/// SQLite path for the same item set.
public nonisolated struct InMemoryBundledFoodSource: BundledFoodSource, @unchecked Sendable {
    public let items: [FoodItem]

    public init(_ items: [FoodItem] = []) { self.items = items }

    /// Everything, at any `stripsStopwords` — the scorer applies the real gate over the same set,
    /// so the in-memory path cannot drift from the SQLite one the way an FTS expression can.
    public func candidates(forQuery query: String, stripsStopwords: Bool) -> [FoodItem] { items }

    public func candidates(forQuery query: String, stripsStopwords: Bool, limit: Int) -> [FoodItem] {
        guard limit > 0 else { return [] }
        return Array(items.prefix(limit))
    }

    public func item(id: UUID) -> FoodItem? { items.first { $0.id == id } }

    public func items(ids: [UUID]) -> [FoodItem] {
        let wanted = Set(ids)
        return items.filter { wanted.contains($0.id) }
    }

    public func exactMatch(normalizedName: String) -> FoodItem? {
        items
            .filter { FoodItemSearch.normalized($0.name) == normalizedName }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .first
    }

    public func item(barcode: String) -> FoodItem? {
        items.first { FoodBarcode.normalized($0.barcode) == barcode }
    }

    public func referenceNames(limit: Int) -> [FoodReferenceName] {
        items.filter { $0.dataType != .branded && $0.dataType != .restaurant }.prefix(max(limit, 0)).map {
            FoodReferenceName(id: $0.id, name: $0.name, category: $0.category, source: $0.source, dataType: $0.dataType)
        }
    }

    public func documentCount(of word: String) -> Int {
        items.filter { FoodItemSearch.normalized($0.name).split(separator: " ").contains(Substring(word)) }.count
    }

    public var count: Int { items.count }
}
