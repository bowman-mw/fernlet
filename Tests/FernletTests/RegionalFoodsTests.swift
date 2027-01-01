import Foundation
import Testing
import FernletDomainModel
@testable import AIProviders
@testable import FoodCatalog
@testable import Fernlet

/// Spain's everyday foods and the regional dishes (owner, 2026-12-02): the layer is what the reviewed
/// definitions say, carries its own credit, is found by its own names in either language, leads a typed
/// search only in Spain (China's dishes only in mainland China), and never changes a search that does not ask for it.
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
            /// The dish's name in its own language: Mexico's and Spain's dishes hold `spanish`, China's `chinese`.
            let spanish: String?
            let chinese: String?
            let region: String
            let per100g: Per
        }
        let spain: [Spanish]
        struct Measured: Decodable {
            struct Per: Decodable { let protein, carbs, fat: Double }
            let id: Int
            let name: String
            let chinese: String
            let taiwanCodes: [String]
            let per100g: Per
        }
        let dishes: [Dish]
        let measured: [Measured]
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
        #expect(definitions.spain.count + definitions.dishes.count + definitions.measured.count == BundledFoodLayersTests.regionalRowCount)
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
        #expect(FoodItemSource.taiwanFDA.rawValue == "taiwanFDA")
        #expect(RegionalFoods.taiwanFDAIDPrefix == "00000000-0000-5000-8005-")
    }

    @Test func noIdOrNameIsAnotherFoods() throws {
        let regional = try BundledFoodLayersTests.ids(inResource: BundledFoodLayers.regionalResourceName)
        #expect(Set(regional).count == regional.count)
        let prefixes = [RegionalFoods.aesanIDPrefix, RegionalFoods.dishIDPrefix, RegionalFoods.taiwanFDAIDPrefix]
        #expect(regional.allSatisfy { id in prefixes.contains { id.hasPrefix($0) } })
        let base = try #require(SQLiteBundledFoodSource())
        #expect(base.items(ids: regional.compactMap(UUID.init(uuidString:))).isEmpty)
        let names = try Self.definitions().spain.map(\.name) + Self.definitions().dishes.map(\.name)
            + Self.definitions().measured.map(\.name)
        for name in names {
            #expect(base.exactMatch(normalizedName: FoodItemSearch.normalized(name)) == nil, "\(name)")
        }
    }

    /// A recipe import takes a regional food only where nothing else fits, a rule it reads from the category's
    /// first word: every row of the layer must start with a place on that list.
    @Test func everyRegionalCategoryIsOnTheRecipeImportersList() throws {
        let ids = try BundledFoodLayersTests.ids(inResource: BundledFoodLayers.regionalResourceName)
        let rows = FoodCatalog.bundled().items(ids: ids.compactMap(UUID.init(uuidString:)))
        #expect(rows.count == ids.count)
        for row in rows {
            let category = FoodItemSearch.normalized(row.category)
            #expect(RecipeFoodWords.regionalCategories.contains(where: category.hasPrefix), "\(row.name): \(row.category)")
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
            for query in ["chicken breast", "rice", "bread", "taco", "ham", "cheese", "tofu", "noodles", "dumplings", "egg"] {
                let rows = with.results(for: query, context: .userTyped)
                #expect(!rows.isEmpty && !rows.contains { RegionalFoods.isRegional($0) }, "\(query): \(rows.map(\.name))")
            }
        }
    }

    // MARK: - China's dishes

    /// Every Chinese dish is numbered from 1001, keeps its Simplified Chinese name in the definitions, is
    /// tagged with its place, and has a Spanish name like every other built-in food.
    @Test func chinasDishesAreNumberedNamedAndTagged() throws {
        let dishes = try Self.definitions().dishes
        let chinese = dishes.filter { $0.region == "CN" }
        #expect(chinese.count == 121 && dishes.count - chinese.count == 70)
        #expect(chinese.map(\.id) == (1001...1122).filter { $0 != 1012 }, "1012 was youtiao, now a measured food")
        #expect(dishes.allSatisfy { ($0.region == "CN") == ($0.chinese != nil) && ($0.region == "CN") == ($0.spanish == nil) })
        #expect(Set(chinese.compactMap(\.chinese)).count == chinese.count)
        let catalog = FoodCatalog.bundled()
        let names = try #require(FoodNames(localization: "es"))
        for dish in chinese {
            let isHan = dish.chinese?.unicodeScalars.allSatisfy { (0x4E00...0x9FFF).contains($0.value) } ?? false
            #expect(isHan && dish.name.unicodeScalars.allSatisfy(\.isASCII), "\(dish.name)")
            let row = try #require(Self.id(RegionalFoods.dishIDPrefix, dish.id).flatMap { catalog.item(id: $0) }, "\(dish.name)")
            #expect(row.tags.contains("china") && row.category.hasPrefix("China - "), "\(dish.name)")
            #expect(names.name(for: dish.name) != dish.name, "\(dish.name) has no Spanish name")
        }
    }

    /// The 13 foods measured by Taiwan's Food and Drug Administration carry its credit and its figures.
    @Test func taiwansMeasuredFoodsAreCreditedAndAsPublished() throws {
        let measured = try Self.definitions().measured
        #expect(measured.map(\.id) == Array(1...13) && measured.allSatisfy { !$0.taiwanCodes.isEmpty && !$0.chinese.isEmpty })
        let catalog = FoodCatalog.bundled()
        let names = try #require(FoodNames(localization: "es"))
        for food in measured {
            let row = try #require(Self.id(RegionalFoods.taiwanFDAIDPrefix, food.id).flatMap { catalog.item(id: $0) }, "\(food.name)")
            #expect(row.name == food.name && row.source == .taiwanFDA && row.source.isBundledReference)
            #expect(row.source.attributionLine == FoodItemSource.taiwanFDAAttribution)
            #expect(row.dataSourceLabel == FoodItemSource.taiwanFDALabel && row.tags.contains("china"))
            #expect(abs(Double(row.macros.protein) - food.per100g.protein) <= 0.5 + 1e-9, "\(food.name)")
            #expect(abs(Double(row.macros.carbs) - food.per100g.carbs) <= 0.5 + 1e-9, "\(food.name)")
            #expect(abs(Double(row.macros.fat) - food.per100g.fat) <= 0.5 + 1e-9, "\(food.name)")
            #expect(names.name(for: food.name) != food.name, "\(food.name) has no Spanish name")
            #expect(!BundledRowCorrection.isMissingCarbohydrate(row), "\(food.name) would be hidden from a typed search")
        }
    }

    @Test func chinasDishLeadsOnlyForADeviceInMainlandChina() {
        InputLanguages.$testOverride.withValue(.englishOnly) {
            for query in ["egg fried rice", "wonton soup, pork", "mapo tofu", "hongshao rou", "pidan", "pork floss"] {
                let rows = FoodCatalog.bundled(homeRegion: "CN").results(for: query, context: .userTyped)
                #expect(rows.first?.tags.contains("china") == true, "\(query): \(rows.map(\.name))")
            }
            // Elsewhere the order is the one a device with no region of its own gets.
            for region in ["US", "ES", "MX", "TW", "HK", "SG"] {
                let rows = FoodCatalog.bundled(homeRegion: region).results(for: "egg fried rice", context: .userTyped)
                let plain = FoodCatalog.bundled(homeRegion: nil).results(for: "egg fried rice", context: .userTyped)
                #expect(rows.map(\.id) == plain.map(\.id), "\(region): \(rows.map(\.name))")
            }
        }
    }

    /// Part of a dish's name leads nothing, in China too: "noodles" and "tofu" stay the plain foods.
    @Test func partOfAChineseDishesNameLeadsNothing() {
        InputLanguages.$testOverride.withValue(.englishOnly) {
            let china = FoodCatalog.bundled(homeRegion: "CN"), plain = FoodCatalog.bundled(homeRegion: nil)
            for query in ["tofu", "noodles", "rice", "pork", "fried rice"] {
                let rows = china.results(for: query, context: .userTyped)
                #expect(!rows.isEmpty && rows.map(\.id) == plain.results(for: query, context: .userTyped).map(\.id), "\(query)")
            }
        }
    }

    @MainActor
    @Test func logMealBindsAChineseDishByName() async {
        let store = makeTestStore(foodCatalog: FoodCatalog.bundled())
        for (typed, word) in [("mapo tofu", "mapo"), ("youtiao", "youtiao"), ("roujiamo", "roujiamo")] {
            await InputLanguages.$testOverride.withValue(.englishOnly) {
                let resolution = await store.resolveMeals(from: typed)
                let bound = resolution.meals.first?.componentSnapshots.map { $0.name.lowercased() } ?? []
                #expect(bound.contains { $0.contains(word) }, "\(typed): \(bound) \(resolution.unmatchedItems)")
            }
        }
    }

    // MARK: - Credits

    @Test func theSourceIsCreditedInTheAppAndInNotice() throws {
        #expect(AcknowledgmentsView.aesanNotice.contains("AESAN") && AcknowledgmentsView.aesanNotice.contains("2026"))
        let notice = try String(contentsOf: RepoRoot.url.appendingPathComponent("NOTICE"), encoding: .utf8)
        #expect(notice.contains("AESAN") && notice.contains("FoodCatalogRegional.sqlite"))
        #expect(AcknowledgmentsView.taiwanFDANotice.contains("Open Government Data License"))
        #expect(notice.contains("Taiwan Food and Drug Administration") && notice.contains("data.gov.tw/license"))
        // The bundled names cover every built-in food, the regional ones included.
        let names = try #require(FoodNames(localization: "es"))
        for food in try Self.definitions().spain { #expect(names.name(for: food.name) == food.spanish) }
        let mexico = try #require(FoodNames(localization: "es-MX"))
        #expect(names.name(for: "Potatoes, raw, skin") != mexico.name(for: "Potatoes, raw, skin")
                || names.name(for: "Orange juice, raw") != mexico.name(for: "Orange juice, raw"))
        #expect(FoodNames(localization: "en") == nil && FoodNames(localization: "it") == nil)
    }
}
