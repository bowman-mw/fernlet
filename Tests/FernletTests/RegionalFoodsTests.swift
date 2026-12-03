import Foundation
import Testing
import FernletDomainModel
@testable import FoodCatalog
@testable import Fernlet

/// Spain's everyday foods and the regional dishes (owner, 2026-12-02): the layer is what the reviewed
/// definitions say, carries its own credit, is found by its own names in either language, leads a typed
/// search only in Spain, and never changes a search that does not ask for it.
struct RegionalFoodsTests {
    private static let spain = InputLanguages([.spanish], localization: "es")
    private static let mexico = InputLanguages([.spanish], localization: "es-MX")

    /// `FoodDataSource/RegionalFoods.json`, the owner-reviewed definitions.
    private struct Definitions: Decodable {
        struct Spanish: Decodable { let id: Int; let name: String; let spanish: String; let n: Int }
        struct Dish: Decodable {
            struct Per: Decodable { let protein, carbs, fat, alcohol: Double }
            let id: Int
            let name: String
            let spanish: String
            let region: String
            let per100g: Per
        }
        let spain: [Spanish]
        let dishes: [Dish]
    }

    private static func definitions() throws -> Definitions {
        let url = RepoRoot.url.appendingPathComponent("FoodDataSource/RegionalFoods.json")
        return try JSONDecoder().decode(Definitions.self, from: Data(contentsOf: url))
    }

    private static func id(_ prefix: String, _ number: Int) -> UUID? {
        UUID(uuidString: prefix + String(format: "%012d", number))
    }

    @Test func theLayerIsTheReviewedDefinitions() throws {
        let definitions = try Self.definitions()
        #expect(definitions.spain.count + definitions.dishes.count == BundledFoodLayersTests.regionalRowCount)
        #expect(definitions.spain.allSatisfy { $0.n >= 10 }, "a median of fewer labels is not a food's")
        let catalog = FoodCatalog.bundled()
        for food in definitions.spain {
            let row = try #require(Self.id(RegionalFoods.aesanIDPrefix, food.id).flatMap { catalog.item(id: $0) }, "\(food.name)")
            #expect(row.name == food.name && row.source == .aesan && row.source.isBundledReference)
            #expect(row.source.attributionLine == FoodItemSource.aesanAttribution)
        }
        for dish in definitions.dishes {
            let row = try #require(Self.id(RegionalFoods.dishIDPrefix, dish.id).flatMap { catalog.item(id: $0) }, "\(dish.name)")
            #expect(row.name == dish.name && row.source == .fernletEstimate)
            #expect(row.source.attributionLine == nil && row.dataSourceLabel == FoodItemSource.fernletEstimateLabel)
            #expect(abs(Double(row.macros.protein) - dish.per100g.protein) <= 0.5 + 1e-9, "\(dish.name)")
            #expect(row.macros.alcohol == Int(dish.per100g.alcohol.rounded()), "\(dish.name)")
        }
    }

    @Test func theTokensAreFrozen() {
        #expect(FoodItemSource.aesan.rawValue == "aesan")
        #expect(FoodItemSource.fernletEstimate.rawValue == "fernletEstimate")
        #expect(RegionalFoods.aesanIDPrefix == "00000000-0000-5000-8003-")
        #expect(RegionalFoods.dishIDPrefix == "00000000-0000-5000-8004-")
    }

    @Test func noIdOrNameIsAnotherFoods() throws {
        let regional = try BundledFoodLayersTests.ids(inResource: BundledFoodLayers.regionalResourceName)
        #expect(Set(regional).count == regional.count)
        #expect(regional.allSatisfy { $0.hasPrefix(RegionalFoods.aesanIDPrefix) || $0.hasPrefix(RegionalFoods.dishIDPrefix) })
        let base = try #require(SQLiteBundledFoodSource())
        #expect(base.items(ids: regional.compactMap(UUID.init(uuidString:))).isEmpty)
        let names = try Self.definitions().spain.map(\.name) + Self.definitions().dishes.map(\.name)
        for name in names {
            #expect(base.exactMatch(normalizedName: FoodItemSearch.normalized(name)) == nil, "\(name)")
        }
    }

    // MARK: - Found by its own name

    @Test func aWholeNameIsNamedAndAPartOfOneIsNot() throws {
        let catalog = FoodCatalog.bundled()
        let ham = try #require(Self.id(RegionalFoods.aesanIDPrefix, 1).flatMap { catalog.item(id: $0) })
        #expect(RegionalFoods.isNamed(ham, by: "jamón serrano") && RegionalFoods.isNamed(ham, by: "Serrano ham"))
        #expect(!RegionalFoods.isNamed(ham, by: "ham") && !RegionalFoods.isNamed(ham, by: "serrano"))
        #expect(!RegionalFoods.isNamed(ham, by: ""))
        let egg = try #require(catalog.results(for: "egg", limit: 1, context: .machineGenerated).first)
        #expect(!RegionalFoods.isNamed(egg, by: "egg"), "only a regional food is asked for this way")
    }

    @MainActor
    @Test func logMealBindsARegionalDishByName() async throws {
        let store = makeTestStore(foodCatalog: FoodCatalog.bundled())
        for (languages, typed, word) in [
            (Self.spain, "salmorejo", "salmorejo"), (Self.spain, "fabada", "fabada"),
            (Self.mexico, "tinga de pollo", "tinga"), (Self.mexico, "cochinita pibil", "cochinita")
        ] {
            await InputLanguages.$testOverride.withValue(languages) {
                let resolution = await store.resolveMeals(from: typed)
                let bound = resolution.meals.first?.componentSnapshots.map { $0.name.lowercased() } ?? []
                #expect(bound.contains { $0.contains(word) }, "\(typed): \(bound) \(resolution.unmatchedItems)")
            }
        }
    }

    // MARK: - Spain's foods lead in Spain

    @Test func spainsFoodLeadsOnlyForADeviceInSpain() throws {
        for (region, leads) in [("ES", true), ("US", false), ("MX", false)] {
            let catalog = FoodCatalog.bundled(homeRegion: region)
            InputLanguages.$testOverride.withValue(Self.spain) {
                let rows = catalog.results(for: "chorizo", context: .userTyped)
                #expect((rows.first?.source == .aesan) == leads, "\(region): \(rows.map(\.name))")
                // One word out of a longer regional name does not lead: bread stays bread.
                #expect(catalog.results(for: "pan", context: .userTyped).first?.source != .aesan)
                #expect(catalog.results(for: "tomate", context: .userTyped).first?.source != .aesan)
            }
        }
    }

    @Test func anEnglishSearchIsUnchangedOutsideSpain() {
        let with = FoodCatalog.bundled(homeRegion: "US")
        InputLanguages.$testOverride.withValue(.englishOnly) {
            for query in ["chicken breast", "rice", "bread", "taco", "ham", "cheese"] {
                let rows = with.results(for: query, context: .userTyped)
                #expect(!rows.isEmpty && !rows.contains { RegionalFoods.isRegional($0) }, "\(query): \(rows.map(\.name))")
            }
        }
    }

    // MARK: - Credits

    @Test func theSourceIsCreditedInTheAppAndInNotice() throws {
        #expect(AcknowledgmentsView.aesanNotice.contains("AESAN") && AcknowledgmentsView.aesanNotice.contains("2026"))
        let notice = try String(contentsOf: RepoRoot.url.appendingPathComponent("NOTICE"), encoding: .utf8)
        #expect(notice.contains("AESAN") && notice.contains("FoodCatalogRegional.sqlite"))
        // The bundled names cover every built-in food, the regional ones included.
        let names = try #require(FoodNames(localization: "es"))
        for food in try Self.definitions().spain { #expect(names.name(for: food.name) == food.spanish) }
        let mexico = try #require(FoodNames(localization: "es-MX"))
        #expect(names.name(for: "Potatoes, raw, skin") != mexico.name(for: "Potatoes, raw, skin")
                || names.name(for: "Orange juice, raw") != mexico.name(for: "Orange juice, raw"))
        #expect(FoodNames(localization: "en") == nil && FoodNames(localization: "fr") == nil)
    }
}
