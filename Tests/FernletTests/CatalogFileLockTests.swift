import Foundation
import SQLite3
import Testing
import FernletDomainModel
@testable import FoodCatalog
@testable import Fernlet

/// The food databases are read without a lock on their file.
///
/// iOS ends an app that is suspended holding a file lock outside its own container (`0xdead10cc`), and
/// the branded catalog, an On-Demand Resource, is outside it. The owner's phone did this on 2026-12-03,
/// suspended in the middle of a recipe import's catalog search.
struct CatalogFileLockTests {
    /// A catalog of one food, in a folder whose name a URI would misread unencoded.
    private static func catalogFile() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lock ?#% \(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("foods.sqlite")
        let food = FoodItem(
            name: "Chicken breast, roasted", brandSource: nil, servingSize: 100, servingUnit: "g",
            macros: Macros(protein: 31, carbs: 0, fat: 4), micronutrients: Micronutrients(), category: "Poultry",
            source: .usda, dataType: .foundation, tags: ["chicken"], portions: [])
        try FoodCatalogDatabaseBuilder.build(items: [food], to: url)
        return url
    }

    /// Runs `body` while another connection holds the file's exclusive lock: a reader that asks for a
    /// lock is refused here, and one that asks for none reads as ever.
    private static func whileLocked(_ url: URL, _ body: () throws -> Void) throws {
        var holder: OpaquePointer?
        defer { sqlite3_close(holder) }
        try #require(sqlite3_open_v2(url.path, &holder, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK)
        try #require(sqlite3_exec(holder, "BEGIN EXCLUSIVE;", nil, nil, nil) == SQLITE_OK)
        try body()
        try #require(sqlite3_exec(holder, "ROLLBACK;", nil, nil, nil) == SQLITE_OK)
    }

    @Test func aLockingReaderIsRefusedSoTheTestMeansSomething() throws {
        let url = try Self.catalogFile()
        try Self.whileLocked(url) {
            var reader: OpaquePointer?
            defer { sqlite3_close(reader) }
            try #require(sqlite3_open_v2(url.path, &reader, SQLITE_OPEN_READONLY, nil) == SQLITE_OK)
            #expect(sqlite3_exec(reader, "SELECT count(*) FROM food;", nil, nil, nil) == SQLITE_BUSY)
        }
    }

    @Test func aFoodSearchTakesNoLock() throws {
        let url = try Self.catalogFile()
        let opened = try #require(SQLiteBundledFoodSource(url: url))
        try Self.whileLocked(url) {
            #expect(opened.candidates(forQuery: "chicken", stripsStopwords: true).map(\.name) == ["Chicken breast, roasted"])
            let another = try #require(SQLiteBundledFoodSource(url: url))
            #expect(another.count == 1)
        }
    }

    @Test func theFoodNamesTakeNoLock() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("FoodNames-\(UUID().uuidString).sqlite")
        var handle: OpaquePointer?
        try #require(sqlite3_open(url.path, &handle) == SQLITE_OK)
        let sql = """
        CREATE TABLE food_name (en TEXT PRIMARY KEY, base TEXT NOT NULL) WITHOUT ROWID;
        INSERT INTO food_name VALUES ('Egg, whole, raw', 'Huevo entero, crudo');
        """
        let written = sqlite3_exec(handle, sql, nil, nil, nil)
        sqlite3_close(handle)
        try #require(written == SQLITE_OK)
        try Self.whileLocked(url) {
            let names = try #require(FoodNames(url: url, region: nil))
            #expect(names.name(for: "Egg, whole, raw") == "Huevo entero, crudo")
        }
    }

    @Test func aFileThatIsNotThereOpensNothing() throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sqlite")
        #expect(SQLiteBundledFoodSource(url: missing) == nil)
        #expect(CatalogDatabaseFile.open(try #require(URL(string: "https://example.com/foods.sqlite"))) == nil)
    }

    /// Any other way of opening a database in shipping code takes a lock, so there is one way.
    /// `FoodCatalogDatabaseBuilder` writes the bundled file at build time and is never run in the app.
    @Test func shippingCodeOpensADatabaseInOnePlace() throws {
        let allowed: Set<String> = ["CatalogDatabaseFile.swift", "FoodCatalogDatabaseBuilder.swift"]
        var opening: Set<String> = []
        for root in ["FernletKit/Sources", "App"] {
            let files = try #require(FileManager.default.enumerator(at: RepoRoot.url(root), includingPropertiesForKeys: nil))
            for case let file as URL in files where file.pathExtension == "swift" {
                guard try String(contentsOf: file, encoding: .utf8).contains("sqlite3_open") else { continue }
                opening.insert(file.lastPathComponent)
            }
        }
        #expect(opening == allowed)
    }
}
