import Foundation
import SQLite3
import Testing
import FernletDomainModel
@testable import FoodCatalog
@testable import Fernlet

/// The compact catalog layout (``FoodCatalogLayout``): its value rules, a small file in both layouts and
/// as slim rows behind a view, which must all answer alike, and a gated comparison of two whole databases.
struct CompactCatalogLayoutTests {
    /// Runs `sql` against the database at `url`.
    static func execute(_ sql: String, at url: URL) throws {
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        try #require(sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK)
        try #require(sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK, "\(String(cString: sqlite3_errmsg(handle)))")
    }

    // MARK: Rules

    @Test func aNumberedIDReadsBackFromItsNumber() throws {
        let hummus = try #require(UUID(uuidString: "00000000-0000-5000-8000-000000321358"))
        #expect(CompactCatalogRow.number(of: hummus) == 321_358)
        #expect(CompactCatalogRow.id(number: 321_358) == hummus)
        let largest = try #require(UUID(uuidString: "00000000-0000-5000-8000-999999999999"))
        #expect(CompactCatalogRow.number(of: largest) == 999_999_999_999)
        #expect(CompactCatalogRow.id(number: 999_999_999_999) == largest)
        #expect(CompactCatalogRow.id(number: 1_000_000_000_000) == nil)
        #expect(CompactCatalogRow.id(number: -1) == nil)
        // A hex digit, and another layer's prefix, are not numbers: they are stored as bytes.
        for other in ["00000000-0000-5000-8000-00000032135A", "00000000-0000-5000-8002-000000000002"] {
            #expect(CompactCatalogRow.number(of: try #require(UUID(uuidString: other))) == nil)
        }
    }

    @Test func aBarcodeKeepsItsLeadingZeros() {
        #expect(CompactCatalogRow.number(ofBarcode: "00010700858535") == 10_700_858_535)
        #expect(CompactCatalogRow.barcode(number: 10_700_858_535) == "00010700858535")
        for other in ["", "10700858535", "0001070085853X", "+0010700858535"] {
            #expect(CompactCatalogRow.number(ofBarcode: other) == nil, "\(other)")
        }
    }

    @Test func aNameIsComparedByThePlainRule() {
        #expect(CompactCatalogRow.plainlyNormalizes("Granola, Cinnamon,  Raisin!", to: "granola cinnamon raisin"))
        #expect(CompactCatalogRow.plainlyNormalizes("  2% Milk", to: "2 milk"))
        #expect(!CompactCatalogRow.plainlyNormalizes("Granola bar", to: "granola"))
        #expect(!CompactCatalogRow.plainlyNormalizes("Granola", to: "granola bar"))
        #expect(!CompactCatalogRow.plainlyNormalizes("Granolabar", to: "granola bar"))
        #expect(!CompactCatalogRow.plainlyNormalizes("Granola bar", to: "granolabar"))
    }

    @Test func aLaterLayoutIsNotRead() {
        #expect(FoodCatalogLayout(userVersion: 0) == .plain)
        #expect(FoodCatalogLayout(userVersion: FoodCatalogSchema.userVersion) == .plain)
        #expect(FoodCatalogLayout(userVersion: 3) == .compact)
        #expect(FoodCatalogLayout(userVersion: 4) == nil)
    }

    // MARK: One small file, both layouts

    private static func food(
        _ id: String, _ name: String, barcode: String? = nil, tags: [String] = ["branded"], nutrients: Micronutrients = Micronutrients()
    ) throws -> FoodItem {
        FoodItem(
            id: try #require(UUID(uuidString: id)), name: name, brandSource: "Coca-Cola", servingSize: 30, servingUnit: "g",
            macros: Macros(protein: 3, carbs: 20, fat: 2), micronutrients: nutrients, category: "Cereal",
            source: .usda, dataType: .branded, tags: tags, portions: [], barcode: barcode)
    }

    /// The plain file the generator writes, and the same rows rewritten as `compact_catalog.py` does.
    private static func bothLayouts() throws -> (plain: SQLiteBundledFoodSource, compact: SQLiteBundledFoodSource) {
        let files = try bothFiles()
        return (try #require(SQLiteBundledFoodSource(url: files.plain)), try #require(SQLiteBundledFoodSource(url: files.compact)))
    }

    /// Nutrients the slim rows hold as numbers: some given, some zero, the rest absent.
    private static var someNutrients: Micronutrients {
        var nutrients = Micronutrients()
        nutrients.fiber = 1.99
        nutrients.sugar = 0
        nutrients.sodium = 1_460_000
        nutrients.iron = 0.07
        return nutrients
    }

    private static func bothFiles() throws -> (plain: URL, compact: URL) {
        let folder = FileManager.default.temporaryDirectory
        let plain = folder.appendingPathComponent("plain-\(UUID().uuidString).sqlite")
        let compact = folder.appendingPathComponent("compact-\(UUID().uuidString).sqlite")
        try FoodCatalogDatabaseBuilder.build(items: [
            try food("00000000-0000-5000-8000-000000000042", "Oat squares, crisp", barcode: "00010700858535", nutrients: someNutrients),
            try food("27d6c4f3-302e-586c-9a25-b10cb60f1ec7", "Jalapeño chips", barcode: "01633636543505"),
            try food("00000000-0000-5000-8000-000000000043", "Oat squares (crisp)", tags: []),
            try food("00000000-0000-5000-8000-000000000044", "Oat squares")
        ], to: plain)
        try FileManager.default.copyItem(at: plain, to: compact)
        try execute("""
        CREATE TABLE f (food_id INTEGER PRIMARY KEY, id NOT NULL, name TEXT NOT NULL, normalized_name TEXT, brand_source TEXT,
            serving_size REAL NOT NULL, serving_unit TEXT NOT NULL, protein INTEGER NOT NULL, carbs INTEGER NOT NULL,
            fat INTEGER NOT NULL, category TEXT NOT NULL, source TEXT NOT NULL, data_type TEXT NOT NULL,
            serving_description TEXT, verification_policy_days INTEGER NOT NULL, is_flagged INTEGER NOT NULL,
            micronutrients TEXT, tags TEXT, portions TEXT, gtin_upc);
        INSERT INTO f SELECT food_id, 41 + food_id, name, CASE food_id WHEN 2 THEN normalized_name END, brand_source, serving_size,
            serving_unit, protein, carbs, fat, category, source, data_type, serving_description, verification_policy_days, is_flagged,
            nullif(micronutrients, '{}'), nullif(tags, '[]'), nullif(portions, '[]'), gtin_upc + 0 FROM food;
        UPDATE f SET id = x'27D6C4F3302E586C9A25B10CB60F1EC7' WHERE food_id = 2;
        UPDATE f SET id = food_id + 40 WHERE food_id > 2;
        DROP TABLE food; ALTER TABLE f RENAME TO food;
        CREATE INDEX idx_food_id ON food(id);
        CREATE INDEX idx_food_gtin_upc ON food(gtin_upc) WHERE gtin_upc IS NOT NULL;
        PRAGMA user_version = 3;
        """, at: compact)
        return (plain, compact)
    }

    /// The compact file's rows as `compact_catalog.py --slim` stores them: numbers for the nutrients and
    /// for the texts many foods share, and a view named `food` that reads as the table did. The view is
    /// that script's `slim_view`.
    private static func slimRows(of compact: URL) throws -> URL {
        let slim = compact.deletingLastPathComponent().appendingPathComponent("slim-\(UUID().uuidString).sqlite")
        try FileManager.default.copyItem(at: compact, to: slim)
        let shape = "serving_unit, source, data_type, verification_policy_days, is_flagged, tags"
        func hundredths(_ key: String) -> String { "CAST(round(json_extract(micronutrients, '$.\(key)') * 100) AS INTEGER)" }
        try execute("""
        CREATE TABLE brand (brand_id INTEGER PRIMARY KEY, name TEXT NOT NULL);
        CREATE TABLE category (category_id INTEGER PRIMARY KEY, name TEXT NOT NULL);
        CREATE TABLE shape (shape_id INTEGER PRIMARY KEY, serving_unit TEXT NOT NULL, source TEXT NOT NULL,
            data_type TEXT NOT NULL, verification_policy_days INTEGER NOT NULL, is_flagged INTEGER NOT NULL, tags TEXT);
        CREATE TABLE food_extra (food_id INTEGER PRIMARY KEY, normalized_name TEXT, serving_description TEXT,
            micronutrients TEXT, portions TEXT);
        CREATE TABLE food_row (food_id INTEGER PRIMARY KEY, id NOT NULL, name TEXT NOT NULL, brand_id INTEGER,
            serving_size REAL NOT NULL, protein INTEGER NOT NULL, carbs INTEGER NOT NULL, fat INTEGER NOT NULL,
            category_id INTEGER NOT NULL, shape_id INTEGER NOT NULL, fiber INTEGER, sugar INTEGER, saturated_fat INTEGER,
            cholesterol INTEGER, sodium INTEGER, calcium INTEGER, iron INTEGER, gtin_upc);
        INSERT INTO brand (name) SELECT DISTINCT brand_source FROM food WHERE brand_source IS NOT NULL;
        INSERT INTO category (name) SELECT DISTINCT category FROM food;
        INSERT INTO shape (\(shape)) SELECT DISTINCT \(shape) FROM food;
        INSERT INTO food_row SELECT food_id, id, name, (SELECT brand_id FROM brand WHERE name = brand_source), serving_size,
            protein, carbs, fat, (SELECT category_id FROM category WHERE name = category),
            (SELECT shape_id FROM shape s WHERE (s.serving_unit, s.source, s.data_type) = (food.serving_unit, food.source, food.data_type)
                AND s.tags IS food.tags),
            \(["fiber", "sugar", "saturatedFat", "cholesterol", "sodium", "calcium", "iron"].map(hundredths).joined(separator: ", ")),
            gtin_upc FROM food;
        INSERT INTO food_extra SELECT food_id, normalized_name, serving_description, NULL, portions FROM food
            WHERE normalized_name IS NOT NULL OR serving_description IS NOT NULL OR portions IS NOT NULL;
        DROP TABLE food;
        CREATE INDEX idx_food_id ON food_row(id);
        CREATE INDEX idx_food_gtin_upc ON food_row(gtin_upc) WHERE gtin_upc IS NOT NULL;
        CREATE VIEW food AS SELECT r.food_id AS food_id, r.id AS id, r.name AS name,
            (SELECT normalized_name FROM food_extra WHERE food_id = r.food_id) AS normalized_name,
            (SELECT name FROM brand WHERE brand_id = r.brand_id) AS brand_source, r.serving_size AS serving_size,
            (SELECT serving_unit FROM shape WHERE shape_id = r.shape_id) AS serving_unit,
            r.protein AS protein, r.carbs AS carbs, r.fat AS fat,
            (SELECT name FROM category WHERE category_id = r.category_id) AS category,
            (SELECT source FROM shape WHERE shape_id = r.shape_id) AS source,
            (SELECT data_type FROM shape WHERE shape_id = r.shape_id) AS data_type,
            (SELECT serving_description FROM food_extra WHERE food_id = r.food_id) AS serving_description,
            (SELECT verification_policy_days FROM shape WHERE shape_id = r.shape_id) AS verification_policy_days,
            (SELECT is_flagged FROM shape WHERE shape_id = r.shape_id) AS is_flagged,
            coalesce((SELECT micronutrients FROM food_extra WHERE food_id = r.food_id), nullif(json_patch('{}', json_object(
                'fiber', r.fiber / 100.0, 'sugar', r.sugar / 100.0, 'saturatedFat', r.saturated_fat / 100.0,
                'cholesterol', r.cholesterol / 100.0, 'sodium', r.sodium / 100.0, 'calcium', r.calcium / 100.0,
                'iron', r.iron / 100.0)), '{}')) AS micronutrients,
            (SELECT tags FROM shape WHERE shape_id = r.shape_id) AS tags,
            (SELECT portions FROM food_extra WHERE food_id = r.food_id) AS portions, r.gtin_upc AS gtin_upc
        FROM food_row r;
        """, at: slim)
        return slim
    }

    @Test func bothLayoutsAnswerAlike() throws {
        let (plain, compact) = try Self.bothLayouts()
        try Self.expectAlike(plain, compact)
    }

    /// The branded pack's file from `BrandedFoods-v2.sqlite` on: the same reader, through the view.
    @Test func slimRowsBehindAViewAnswerAlike() throws {
        let files = try Self.bothFiles()
        let slim = try #require(SQLiteBundledFoodSource(url: try Self.slimRows(of: files.compact)))
        let plain = try #require(SQLiteBundledFoodSource(url: files.plain))
        try Self.expectAlike(plain, slim)
        let oats = try #require(slim.item(barcode: "00010700858535"))
        #expect(oats.micronutrients == Self.someNutrients)
        #expect(oats.micronutrients.calcium == nil, "a nutrient the food lacks stays absent")
    }

    private static func expectAlike(_ plain: SQLiteBundledFoodSource, _ compact: SQLiteBundledFoodSource) throws {
        #expect(compact.count == 4)
        let all = plain.candidates(forQuery: "oat") + plain.candidates(forQuery: "jalapeno")
        #expect(all.count == 4)
        #expect(compact.candidates(forQuery: "oat") + compact.candidates(forQuery: "jalapeno") == all)
        let ids = all.map(\.id) + [UUID()]
        #expect(Set(compact.items(ids: ids).map(\.id)) == Set(all.map(\.id)))
        for food in all { #expect(compact.item(id: food.id) == food) }
        for code in ["00010700858535", "01633636543505", "00000000000000", "junk"] {
            #expect(compact.item(barcode: code) == plain.item(barcode: code), "\(code)")
        }
        #expect(compact.item(barcode: "00010700858535")?.barcode == "00010700858535")
        for name in ["oat squares crisp", "oat squares", "oat", "jalapeno chips", "squares", "", "\""] {
            #expect(compact.exactMatch(normalizedName: name) == plain.exactMatch(normalizedName: name), "\(name)")
        }
        #expect(compact.exactMatch(normalizedName: "oat squares crisp")?.name == "Oat squares (crisp)", "first by name")
        #expect(compact.brandFieldCandidates(brandWord: "cola", productQuery: "oat", stripsStopwords: true, limit: 9)
            == plain.brandFieldCandidates(brandWord: "cola", productQuery: "oat", stripsStopwords: true, limit: 9))
    }

    // MARK: Two whole databases (gated)

    /// Every query route of two files, old against new: run after rewriting a catalog.
    ///
    ///     TEST_RUNNER_FERNLET_LAYOUT_OLD=/abs/old.sqlite TEST_RUNNER_FERNLET_LAYOUT_NEW=/abs/new.sqlite \
    ///     xcodebuild test … -only-testing:FernletTests/CompactCatalogLayoutTests
    ///
    /// Add `TEST_RUNNER_FERNLET_LAYOUT_PACK=1` for the branded pair.
    @Test func twoDatabasesAnswerAlike() throws {
        let env = ProcessInfo.processInfo.environment
        func file(_ name: String) -> URL? { (env[name] ?? env["TEST_RUNNER_" + name]).map { URL(fileURLWithPath: $0) } }
        guard let oldURL = file("FERNLET_LAYOUT_OLD"), let newURL = file("FERNLET_LAYOUT_NEW") else { return }
        // The branded file is opened the way the loader opens it, the base the way the app does.
        let isPack = file("FERNLET_LAYOUT_PACK") != nil
        let cap = isPack ? 600 : FoodCatalogSchema.candidateFetchLimit
        let old = try #require(SQLiteBundledFoodSource(url: oldURL, skipPriorityOrder: isPack, candidateCap: cap))
        let new = try #require(SQLiteBundledFoodSource(url: newURL, skipPriorityOrder: isPack, candidateCap: cap))
        #expect(old.count == new.count)

        var queries = FoodSearchCorpusTests.corpus.map(\.query) + FoodSearchCorpusTests.resolverBank.map(\.query)
        queries += old.searchVocabulary(limit: 400).map(\.term)
        #expect(old.searchVocabulary(limit: 400) == new.searchVocabulary(limit: 400))
        var seen: [UUID: FoodItem] = [:]
        for query in queries {
            let before = old.candidates(forQuery: query, stripsStopwords: true, limit: 600)
            #expect(new.candidates(forQuery: query, stripsStopwords: true, limit: 600) == before, "\(query)")
            #expect(new.packagedCandidates(forQuery: query, maxNameCharacters: 24, limit: 50)
                == old.packagedCandidates(forQuery: query, maxNameCharacters: 24, limit: 50), "\(query)")
            #expect(new.brandFieldCandidates(brandWord: "general", productQuery: query, stripsStopwords: true, limit: 50)
                == old.brandFieldCandidates(brandWord: "general", productQuery: query, stripsStopwords: true, limit: 50), "\(query)")
            let name = FoodItemSearch.normalized(query)
            #expect(new.exactMatch(normalizedName: name) == old.exactMatch(normalizedName: name), "\(name)")
            for food in before.prefix(40) { seen[food.id] = food }
        }
        #expect(new.referenceNames(limit: 20_000).map(\.id) == old.referenceNames(limit: 20_000).map(\.id))
        // In lists small enough for one query in either layout, so the rows' order is compared too.
        // (The plain layout asks for each id in two spellings, so its queries hold half as many.)
        let ids = Array(seen.keys)
        for start in stride(from: 0, to: ids.count, by: 200) {
            let some = Array(ids[start..<min(start + 200, ids.count)])
            let before = old.items(ids: some)
            #expect(before.count == some.count)
            #expect(new.items(ids: some) == before, "ids from \(start)")
        }
        for food in seen.values {
            let name = FoodItemSearch.normalized(food.name)
            #expect(new.exactMatch(normalizedName: name) == old.exactMatch(normalizedName: name), "\(name)")
            guard let code = food.barcode else { continue }
            #expect(new.item(barcode: code) == old.item(barcode: code), "\(code)")
        }
        print("CompactCatalogLayout: \(queries.count) queries, \(seen.count) foods compared")
    }
}
