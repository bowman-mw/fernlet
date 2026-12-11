// LowerCaseCatalogIDTests.swift
// FernletTests
//
// The branded catalog file stores its ids in lower case and the bundled files in upper case; a recipe row is found
// again by its id in either. A tiny temporary file stands in for the branded one, so this runs where the real file is
// absent (2026-12-03: the only other test of it returned early there).

import Foundation
import SQLite3
import Testing
import FernletDomainModel
import FoodCatalog

/// Id lookups in a catalog file, whatever case its ids are written in.
struct LowerCaseCatalogIDTests {
    private static let lower = UUID()
    private static let upper = UUID()

    /// A catalog file of two rows in a temporary directory.
    private static func source() throws -> SQLiteBundledFoodSource {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("LowerCaseIDs-\(UUID().uuidString).sqlite")
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        try #require(sqlite3_open(url.path, &handle) == SQLITE_OK)
        let rows = [(1, lower.uuidString.lowercased(), "Crisp oat squares"), (2, upper.uuidString, "Plain oat squares")].map { row, id, name in
            """
            INSERT INTO food (food_id, id, name, normalized_name, serving_size, serving_unit, protein, carbs, fat, category, source, data_type,
                verification_policy_days, is_flagged) VALUES (\(row), '\(id)', '\(name)', '\(name.lowercased())', 30, 'g', 3, 20, 2, 'Cereal', 'usda',
                'branded', 365, 0);
            """
        }
        let sql = [FoodCatalogSchema.createFoodTableSQL, FoodCatalogSchema.createIndexesSQL, FoodCatalogSchema.createFTSSQL].joined() + rows.joined()
        try #require(sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK)
        return try #require(SQLiteBundledFoodSource(url: url))
    }

    @Test func aRowIsFoundByItsIDInEitherCase() throws {
        let source = try Self.source()
        #expect(source.count == 2)
        #expect(source.item(id: Self.lower)?.name == "Crisp oat squares", "the branded file's lower case")
        #expect(source.item(id: Self.upper)?.name == "Plain oat squares")
        #expect(Set(source.items(ids: [Self.lower, Self.upper, UUID()]).map(\.id)) == [Self.lower, Self.upper])
    }

    @Test func anAttachedFilesRowIsFoundByTheCatalog() throws {
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([]))
        catalog.attachBrandedSource(try Self.source())
        #expect(catalog.item(id: Self.lower)?.name == "Crisp oat squares")
        #expect(catalog.items(ids: [Self.lower]).map(\.id) == [Self.lower], "a recipe row keeps its food when it is read back")
    }
}
