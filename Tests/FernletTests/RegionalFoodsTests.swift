import Foundation
import Testing
import FernletDomainModel
@testable import FoodCatalog
@testable import Fernlet

/// Spain's everyday foods and the regional dishes (owner, 2026-12-02; Vietnam's, 2026-12-30): the layer is what the reviewed
/// definitions say, carries its own credit, is found by its own names in either language, leads a typed
/// search only in its own region (Spain, Vietnam), and never changes a search that does not ask for it.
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
            let vietnamese: String?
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
        for region in ["US", "VN"] {
            let with = FoodCatalog.bundled(homeRegion: region)
            InputLanguages.$testOverride.withValue(.englishOnly) {
                for query in ["chicken breast", "rice", "bread", "taco", "ham", "cheese"] {
                    let rows = with.results(for: query, context: .userTyped)
                    #expect(!rows.isEmpty && !rows.contains { RegionalFoods.isRegional($0) }, "\(region) \(query): \(rows.map(\.name))")
                }
            }
        }
    }

    // MARK: - Vietnam's dishes

    /// Every Vietnamese dish carries its own name inside its English one, has an id the app reads as Vietnam's,
    /// and is the first row for that name on a device in Vietnam, typed with its marks or without them.
    @Test func everyVietnameseDishLeadsByItsNameInVietnam() throws {
        let dishes = try Self.definitions().dishes.filter { $0.region == "VN" }
        #expect(dishes.count == 109)
        let catalog = FoodCatalog.bundled(homeRegion: "VN")
        try InputLanguages.$testOverride.withValue(.englishOnly) {
            for dish in dishes {
                let name = try #require(dish.vietnamese, "\(dish.name)")
                let row = try #require(Self.id(RegionalFoods.dishIDPrefix, dish.id).flatMap { catalog.item(id: $0) }, "\(dish.name)")
                #expect(RegionalFoods.isVietnameseDish(row) && row.category.hasPrefix("Vietnam - "), "\(dish.name)")
                let plain = FoodItemSearch.normalized(name)
                #expect(plain.allSatisfy { $0.isASCII }, "\(name) folds to \(plain)")
                for typed in [name, plain] {
                    let rows = catalog.results(for: typed, context: .userTyped)
                    #expect(rows.first.map { RegionalFoods.isVietnameseDish($0) && RegionalFoods.isNamed($0, by: typed) } == true,
                            "\(typed): \(rows.map(\.name))")
                }
            }
        }
    }

    @Test func aVietnameseDishLeadsOnlyInVietnamAndOnlyWhenNamedWhole() throws {
        let pho = try #require(Self.id(RegionalFoods.dishIDPrefix, 2_001).flatMap { FoodCatalog.bundled().item(id: $0) })
        for (query, region, leads) in [
            ("phở bò", "VN", true), ("pho bo", "VN", true), ("beef pho", "VN", true),
            ("phở", "VN", false), ("beef", "VN", false), ("phở bò", "US", false), ("phở bò", "ES", false)
        ] {
            #expect(RegionalFoods.leads(pho, query: query, inRegion: region) == leads, "\(query) in \(region)")
        }
        // The words of a dish's English name are common foods: they still find the food itself first.
        let catalog = FoodCatalog.bundled(homeRegion: "VN")
        InputLanguages.$testOverride.withValue(.englishOnly) {
            for query in ["rice noodles", "beef stew", "fried tofu"] {
                let first = catalog.results(for: query, context: .userTyped).first
                #expect(first.map(RegionalFoods.isVietnameseDish) == false, "\(query): \(first?.name ?? "nothing")")
            }
        }
    }

    /// The dishes that were there before Vietnam's keep their ids and are never taken for Vietnam's.
    @Test func mexicosAndSpainsDishesAreNotVietnams() throws {
        let catalog = FoodCatalog.bundled()
        for dish in try Self.definitions().dishes where dish.region != "VN" {
            let row = try #require(Self.id(RegionalFoods.dishIDPrefix, dish.id).flatMap { catalog.item(id: $0) }, "\(dish.name)")
            #expect(dish.id <= 2_000 && !RegionalFoods.isVietnameseDish(row), "\(dish.name)")
        }
    }

    /// "đ" is a letter of its own to Unicode, not a marked "d" (owner, 2026-12-30).
    @Test func theVietnameseDFoldsToAPlainD() {
        #expect(FoodItemSearch.normalized("Bún đậu mắm tôm") == "bun dau mam tom")
        #expect(FoodItemSearch.normalized("ĐỒ CHUA") == "do chua")
        #expect(FoodItemSearch.normalized("Phở bò, cơm tấm sườn") == "pho bo com tam suon")
    }

    // MARK: - Credits

    @Test func theSourceIsCreditedInTheAppAndInNotice() throws {
        #expect(AcknowledgmentsView.aesanNotice.contains("AESAN") && AcknowledgmentsView.aesanNotice.contains("2026"))
        let notice = try String(contentsOf: RepoRoot.url.appendingPathComponent("NOTICE"), encoding: .utf8)
        #expect(notice.contains("AESAN") && notice.contains("FoodCatalogRegional.sqlite"))
        // The bundled names cover every built-in food, the regional ones included.
        let names = try #require(FoodNames(localization: "es"))
        for food in try Self.definitions().spain { #expect(names.name(for: food.name) == food.spanish) }
        for dish in try Self.definitions().dishes { #expect(names.name(for: dish.name) == dish.spanish) }
        let mexico = try #require(FoodNames(localization: "es-MX"))
        #expect(names.name(for: "Potatoes, raw, skin") != mexico.name(for: "Potatoes, raw, skin")
                || names.name(for: "Orange juice, raw") != mexico.name(for: "Orange juice, raw"))
        #expect(FoodNames(localization: "en") == nil && FoodNames(localization: "fr") == nil)
    }
}
