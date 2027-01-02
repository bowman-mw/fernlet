import Foundation
import SwiftUI
import Testing
import FernletDomainModel
@testable import FoodCatalog
@testable import Fernlet

/// Built-in foods drawn by their names in the app's language (owner, 2026-12-02), and the English
/// catalog name kept as the frozen identity everywhere else.
///
/// The test host ships English alone, so each translated case binds `FoodNames.$testOverride` to a small
/// file it builds (`FoodNamesTestFile`, the packed shape `Scripts/food-catalog/food_names.py` writes).
@MainActor
struct FoodNamesTests {
    private static let rice = "Rice, white, cooked"
    private static let egg = "Egg, whole, raw"
    private static let beans = "Beans, black, cooked"

    /// A names file in a temporary directory, opened for `region`.
    private static func names(region: String? = nil) throws -> FoodNames {
        let url = try FoodNamesTestFile.write([
            (rice, ["Arroz blanco, cocido"]),
            (egg, ["Huevo entero, crudo", ""]),
            (beans, ["Judías negras, cocidas", "Frijoles negros, cocidos"])
        ])
        return try #require(FoodNames(url: url, language: "es", region: region))
    }

    private static func food(_ name: String, source: FoodItemSource = .usda, id: UUID = UUID()) -> FoodItem {
        FoodItem(id: id, name: name, servingSize: 100, servingUnit: "g", macros: Macros(protein: 3, carbs: 28, fat: 0),
                 micronutrients: Micronutrients(), category: "Test", source: source, tags: [])
    }

    private static func meal(_ name: String, components: [String], source: MealSource = .manual) -> Meal {
        Meal(name: name, mealType: .lunch, macros: Macros(protein: 10, carbs: 30, fat: 5),
             componentSnapshots: components.map {
                 MealComponentSnapshot(name: $0, quantity: 100, unit: "g", macros: Macros(protein: 5, carbs: 15, fat: 2),
                                       micronutrients: Micronutrients())
             },
             mealSource: source, quality: .ok, confidence: "Food match", note: "", source: "test")
    }

    // MARK: - The lookup

    @Test func theBaseNameIsDrawnAndACountrysOwnWhereItDiffers() throws {
        let spain = try Self.names()
        #expect(spain.name(for: Self.rice) == "Arroz blanco, cocido")
        #expect(spain.name(for: Self.beans) == "Judías negras, cocidas")
        let mexico = try Self.names(region: "MX")
        #expect(mexico.name(for: Self.rice) == "Arroz blanco, cocido")
        #expect(mexico.name(for: Self.beans) == "Frijoles negros, cocidos")
        // A country the file has no column for reads the base.
        #expect(try Self.names(region: "AR").name(for: Self.beans) == "Judías negras, cocidas")
    }

    /// The sum a name is filed under is the one `food_names.py` writes (its `key`), for plain and accented text.
    @Test func aNamesKeyIsTheBuildScripts() {
        #expect(FoodNames.key(for: "Egg, whole, raw") == -4_839_704_332_887_958_111)
        #expect(FoodNames.key(for: "Phở bò") == 6_543_407_271_107_994_969)
        #expect(FoodNames.key(for: "") == -3_750_763_034_362_895_579)
    }

    /// A file in a layout this build does not read, and a language the file does not hold, open nothing.
    @Test func anotherLayoutOrLanguageOpensNothing() throws {
        let rows: [FoodNamesTestFile.Row] = [(Self.rice, ["Arroz blanco, cocido"])]
        #expect(FoodNames(url: try FoodNamesTestFile.write(rows, layout: FoodNames.layout + 1), language: "es", region: nil) == nil)
        #expect(FoodNames(url: try FoodNamesTestFile.write(rows), language: "vi", region: nil) == nil)
        #expect(try #require(FoodNames(url: try FoodNamesTestFile.write(rows), language: "es", region: nil)).name(for: Self.rice) == "Arroz blanco, cocido")
    }

    /// The shipped file holds every language's reviewed names, each read back as its source states it: the
    /// base name, and a country's own where the source gives one.
    @Test(arguments: ["de", "es", "fr", "pt", "vi", "zh"])
    func theShippedFileReadsBackEveryReviewedName(language: String) throws {
        struct Source: Decodable { let regions: [String]; let names: [String: [Entry]] }
        enum Entry: Decodable {
            case name(String), own([String: String])
            init(from decoder: Decoder) throws {
                let value = try decoder.singleValueContainer()
                if let name = try? value.decode(String.self) { self = .name(name) } else { self = .own(try value.decode([String: String].self)) }
            }
        }
        let url = RepoRoot.url.appendingPathComponent("FoodDataSource/FoodNames-\(language).json")
        let source = try JSONDecoder().decode(Source.self, from: Data(contentsOf: url))
        let base = try #require(FoodNames(localization: language))
        let regional = try source.regions.map { ($0, try #require(FoodNames(localization: "\(language)-\($0.uppercased())"))) }
        #expect(source.names.count > 16_000)
        var wrong: [String] = []
        for (english, entries) in source.names {
            guard case .name(let name)? = entries.first else { wrong.append(english); continue }
            if base.name(for: english) != name { wrong.append(english) }
            var own: [String: String] = [:]
            if entries.count > 1, case .own(let names) = entries[1] { own = names }
            for (region, names) in regional where names.name(for: english) != own[region] ?? name { wrong.append("\(region): \(english)") }
        }
        #expect(wrong.isEmpty, "\(wrong.count) names differ, first: \(wrong.prefix(3))")
    }

    @Test func aNameTheFileDoesNotHoldIsDrawnAsItIs() throws {
        let names = try Self.names()
        for unknown in ["Grandma's stew", "", "rice, white, cooked", "Chobani \u{201C}Flip\u{201D}"] {
            #expect(names.name(for: unknown) == unknown)
        }
    }

    @Test func aPersonsOwnFoodAProductAndARecipeKeepTheirNames() throws {
        FoodNames.$testOverride.withValue(try Self.names()) {
            #expect(FoodNames.shown(Self.food(Self.rice)) == "Arroz blanco, cocido")
            #expect(FoodNames.shown(Self.food(Self.rice, source: .canadianNutrientFile)) == "Arroz blanco, cocido")
            for own in [FoodItemSource.manual, .aiResolved, .openFoodFacts, .recipe] {
                #expect(FoodNames.shown(Self.food(Self.rice, source: own)) == Self.rice)
            }
        }
    }

    @Test func aMergedTitleIsDrawnFoodByFood() throws {
        FoodNames.$testOverride.withValue(try Self.names()) {
            let two = "\(Self.rice), \(Self.egg)"
            #expect(FoodNames.shownTitle(two, components: [Self.rice, Self.egg]) == "Arroz blanco, cocido, Huevo entero, crudo")
            // The title names the first three foods only.
            let three = "\(Self.rice), \(Self.egg), Ketchup"
            #expect(FoodNames.shownTitle(three, components: [Self.rice, Self.egg, "Ketchup", Self.beans])
                == "Arroz blanco, cocido, Huevo entero, crudo, Ketchup")
            #expect(FoodNames.shownTitle(Self.rice, components: [Self.rice]) == "Arroz blanco, cocido")
            #expect(FoodNames.shownTitle("Comida de mamá", components: [Self.rice, Self.egg]) == "Comida de mamá")
        }
    }

    @Test func aMealsTitleIsDrawnAndARecipesKeepsItsName() throws {
        FoodNames.$testOverride.withValue(try Self.names()) {
            #expect(Self.meal(Self.rice, components: [Self.rice]).shownName == "Arroz blanco, cocido")
            #expect(Self.meal(Self.rice, components: [Self.rice], source: .recipe).shownName == Self.rice)
        }
    }

    @Test func anEnglishAppDrawsTheNamesThemselves() {
        #expect(FoodNames(localization: "en") == nil)
        #expect(FoodNames.shown(Self.rice) == Self.rice)
        #expect(FoodNames.shown(Self.food(Self.beans)) == Self.beans)
        #expect(FoodNames.shownTitle("\(Self.rice), \(Self.egg)", components: [Self.rice, Self.egg]) == "\(Self.rice), \(Self.egg)")
        #expect(Self.meal(Self.rice, components: [Self.rice]).shownName == Self.rice)
        #expect(FoodNames.savedName(editing: Self.rice, drawn: Self.rice, stored: Self.rice) == Self.rice)
    }

    /// USDA's two plain burrito bowls hold no rice and no beans, and a screen says so in every language,
    /// while the food keeps its catalog name, so a saved meal and a search are as they were.
    @Test func aBurritoBowlSaysItHasNoRiceOrBeans() throws {
        let bowls: [(name: String, shown: String, spain: String, mexico: String)] = [
            ("Burrito bowl, chicken", "Burrito bowl, chicken, no rice or beans",
             "Bol de burrito, de pollo, sin arroz ni alubias", "Burrito bowl, de pollo, sin arroz ni frijoles"),
            ("Burrito bowl, beef or pork", "Burrito bowl, beef or pork, no rice or beans",
             "Bol de burrito, de vacuno o cerdo, sin arroz ni alubias", "Burrito bowl, de res o cerdo, sin arroz ni frijoles")
        ]
        let catalog = FoodCatalog.bundled()
        let rows = catalog.results(for: "burrito bowl", limit: 20, context: .userTyped)
        let spain = try #require(FoodNames(localization: "es"))
        let mexico = try #require(FoodNames(localization: "es-MX"))
        let latinAmerica = try #require(FoodNames(localization: "es-419"))
        #expect(Set(FoodNames.clearerEnglish.keys) == Set(bowls.map(\.name)))
        for bowl in bowls {
            let row = try #require(rows.first { $0.name == bowl.name }, "the catalog's name is unchanged")
            #expect(row.macros.carbs <= 1 && (row.micronutrients.fiber ?? 0) == 0, "USDA's figures hold no rice and no beans")
            #expect(FoodNames.shown(row) == bowl.shown)
            #expect(spain.name(for: bowl.name) == bowl.spain)
            #expect(mexico.name(for: bowl.name) == bowl.mexico)
            #expect(latinAmerica.name(for: bowl.name) == bowl.mexico)
            // A logged bowl reads the clearer name and still stores the catalog's.
            let logged = Self.meal(bowl.name, components: [bowl.name])
            #expect(logged.shownName == bowl.shown && logged.name == bowl.name)
            #expect(FoodNames.savedName(editing: bowl.shown, drawn: bowl.shown, stored: bowl.name) == bowl.name)
        }
        #expect(FoodNames.shown("Burrito bowl, chicken, with rice") == "Burrito bowl, chicken, with rice")
        #expect(FoodNames.shown("Burrito bowl, NFS") == "Burrito bowl, NFS", "USDA's unspecified bowl averages them all")
        // The words are drawn, never matched: a bowl without rice does not answer a search for one with it.
        let withRice = catalog.results(for: "burrito bowl with rice", limit: 20, context: .userTyped).map(\.name)
        #expect(!withRice.contains { FoodNames.clearerEnglish[$0] != nil }, "\(withRice)")
    }

    // MARK: - Fields

    @Test func aFieldLeftAsDrawnStoresTheEnglish() throws {
        FoodNames.$testOverride.withValue(try Self.names()) {
            let drawn = FoodNames.shown(Self.rice)
            #expect(FoodNames.savedName(editing: drawn, drawn: drawn, stored: Self.rice) == Self.rice)
            #expect(FoodNames.savedName(editing: " \(drawn) ", drawn: drawn, stored: Self.rice) == Self.rice)
            #expect(FoodNames.savedName(editing: "Arroz de mamá", drawn: drawn, stored: Self.rice) == "Arroz de mamá")
            #expect(FoodNames.savedName(editing: "", drawn: drawn, stored: Self.rice) == "")
        }
    }

    @Test func adjustingAMealWithoutTouchingItsNameKeepsTheEnglish() throws {
        let store = makeTestStore()
        let food = Self.food(Self.rice)
        let meal = store.logBarcodeScannedFoodItem(food, servings: 2)
        #expect(meal.name == Self.rice)
        FoodNames.$testOverride.withValue(try Self.names()) {
            #expect(meal.shownName == "Arroz blanco, cocido")
            let untouched = FoodNames.savedName(editing: meal.shownName, drawn: meal.shownName, stored: meal.name)
            store.updateMealCorrection(mealID: meal.id, name: untouched, mealType: .dinner, macros: meal.macros,
                                       componentSnapshots: meal.componentSnapshots, date: store.todayKey)
        }
        let saved = store.day.meals.first { $0.id == meal.id }
        #expect(saved?.name == Self.rice)
        #expect(saved?.mealType == .dinner)
        #expect(saved?.componentSnapshots.map(\.name) == [Self.rice])
    }

    /// The recipe editor's field: draws the bound food's name, stores the English until it is edited.
    @Test func theIngredientFieldDrawsTheNameAndStoresTheEnglish() throws {
        FoodNames.$testOverride.withValue(try Self.names()) {
            let food = Self.food(Self.rice)
            let row = NameBox(Self.rice)
            let name = Binding(get: { row.name }, set: { row.name = $0 })
            let field = FoodNames.field(name, boundTo: food)
            #expect(field.wrappedValue == "Arroz blanco, cocido")
            // SwiftUI writes a field's text back untouched when it takes or gives up focus.
            field.wrappedValue = "Arroz blanco, cocido"
            #expect(row.name == Self.rice)
            field.wrappedValue = "Arroz blanc"
            #expect(row.name == "Arroz blanc")
            #expect(field.wrappedValue == "Arroz blanc")
            // Unbound, and a person's own food: the stored text itself.
            row.name = Self.rice
            #expect(FoodNames.field(name, boundTo: nil).wrappedValue == Self.rice)
            #expect(FoodNames.field(name, boundTo: Self.food(Self.rice, source: .manual)).wrappedValue == Self.rice)
            #expect(FoodNames.shown(Self.rice, boundTo: food) == "Arroz blanco, cocido")
            #expect(FoodNames.shown(Self.rice, boundTo: nil) == Self.rice)
        }
    }

    private final class NameBox {
        var name: String
        init(_ name: String) { self.name = name }
    }

    // MARK: - Whole paths

    @Test func theShoppingListMergesInEnglishAndReadsInTheAppsLanguage() throws {
        let riceID = UUID()
        let store = makeTestStore(bundledFoodItems: [Self.food(Self.rice, id: riceID)])
        let recipe = RecipeDefinition(name: "Bowl", servings: 1,
                                      ingredients: [RecipeIngredient(foodItemId: riceID, quantity: 2, unit: "cup")],
                                      source: "test", createdAt: Date(), updatedAt: Date())
        FoodNames.$testOverride.withValue(try Self.names()) {
            #expect(store.groceryList(for: [.init(recipe: recipe)]).consolidated.map(\.name) == [Self.rice])
            let text = store.groceryListText(for: [.init(recipe: recipe)])
            #expect(text.contains("Arroz blanco, cocido (2 cup)"))
            #expect(!text.contains(Self.rice))
        }
    }

    @Test func theRecipeBookFindsAnIngredientByEitherName() throws {
        let rice = Self.food(Self.rice)
        let recipe = RecipeDefinition(name: "Bowl", servings: 1,
                                      ingredients: [RecipeIngredient(foodItemId: rice.id, quantity: 100, unit: "g")],
                                      source: "test", createdAt: Date(), updatedAt: Date())
        try FoodNames.$testOverride.withValue(try Self.names()) {
            let book = RecipeBookCatalog(recipes: [recipe], savedRecipes: [], products: [], foodItems: [rice])
            let entry = try #require(book.entries.first)
            #expect(RecipeBookFilter.matchRank(of: entry, query: "arroz") == 1)
            #expect(RecipeBookFilter.matchRank(of: entry, query: "rice") == 1)
            #expect(RecipeBookFilter.matchRank(of: entry, query: "huevo") == nil)
            #expect(RecipeTileModel.mainIngredient(of: recipe, foods: book.foods) == Self.rice)
        }
    }

    @Test func aSharedRecipesTextReadsTheDrawnNames() throws {
        let rice = Self.food(Self.rice)
        let recipe = RecipeDefinition(name: "Bowl", servings: 1,
                                      ingredients: [RecipeIngredient(foodItemId: rice.id, quantity: 100, unit: "g")],
                                      source: "test", createdAt: Date(), updatedAt: Date())
        FoodNames.$testOverride.withValue(try Self.names()) {
            let text = RecipeShareText.text(for: recipe, foodItems: [rice], showCalories: false, includesNotes: false)
            #expect(text.contains("Arroz blanco, cocido"))
        }
    }

    // MARK: - Source pins

    /// What is saved, synced, sent, exported, matched or handed to a model never reads a drawn name.
    @Test func theFrozenPathsNeverReadADrawnName() throws {
        let frozenFiles = [
            "App/Fernlet/DataExportBuilder.swift", "App/Fernlet/TrainerExportBuilder.swift",
            "App/Fernlet/RecipeShareCodec.swift", "App/Fernlet/FernletStore+RecipeShare.swift",
            "App/Fernlet/FernletMessagesCatalogPublisher.swift", "App/Fernlet/ExchangeIntentService.swift",
            "App/Fernlet/FernletStore.swift", "App/Fernlet/MealResolutionService.swift",
            "App/Fernlet/FoundationDishDecomposition.swift", "App/Fernlet/DishTemplateLexicon.swift",
            "App/Fernlet/WholeDescriptionFoodProbe.swift", "App/Fernlet/LaunchPreparationService.swift",
            "App/Fernlet/FoodSearchCorrectionMemory.swift", "App/Fernlet/RecipeSearchPick.swift",
            "App/Fernlet/SillyFoodCounter.swift", "App/Fernlet/FernletStore+MealPlaces.swift",
            "App/Fernlet/RecipePartsDraft.swift", "App/Fernlet/FoodPlanning.swift",
            "FernletKit/Sources/FernletLook/Artwork/DishArt.swift", "App/Fernlet/World/Recipes/RecipeTile.swift",
            "App/Fernlet/World/Food/MealUsuals.swift", "FernletKit/Sources/CloudKitSync/DayRecordRepository.swift",
        ]
        for path in frozenFiles { Self.expectFrozen(try RepoRoot.source(path), path) }
        // Every Kit module but the one that owns the names.
        let kit = RepoRoot.url("FernletKit/Sources")
        let walker = try #require(FileManager.default.enumerator(at: kit, includingPropertiesForKeys: nil))
        var scanned = 0
        while let url = walker.nextObject() as? URL {
            guard url.pathExtension == "swift", !url.path.contains("/Sources/FoodCatalog/") else { continue }
            Self.expectFrozen(try String(contentsOf: url, encoding: .utf8), url.lastPathComponent)
            scanned += 1
        }
        #expect(scanned > 100, "the walk found no Kit sources")
    }

    private static func expectFrozen(_ source: String, _ path: String) {
        for needle in ["FoodNames.", ".shownName", "FoodNames("] {
            #expect(!source.contains(needle), "\(path) reads `\(needle)`: it keeps the frozen English name")
        }
    }

    /// Every site that DRAWS a food's name reads the lookup. In English the drawn name is the frozen
    /// name, so pointing one back at `name` shows up only on a translated phone.
    @Test func theDrawnFoodNameSitesReadTheLookup() throws {
        let sites: [(path: String, needle: String, count: Int, what: String)] = [
            ("App/Fernlet/FoodView.swift", "Text(verbatim: FoodNames.shown(foodItem))", 2, "the suggestion row and its Voice Control name"),
            ("App/Fernlet/FoodView.swift", "FoodNames.shown(ingredient.name, boundTo:", 2, "the recipe editor's row and remove label"),
            ("App/Fernlet/FoodView.swift", "FoodNames.field($ingredient.name, boundTo: selectedFoodItem)", 1, "the recipe editor's field"),
            ("App/Fernlet/FoodView.swift", "\\($0.unit) \\(FoodNames.shown($0.name))", 1, "the meal card's breakdown"),
            ("App/Fernlet/FoodView.swift", "Text(verbatim: meal.shownName)", 3, "the meal card, its Voice Control name and the Recent row"),
            ("App/Fernlet/FoodView.swift", "State(initialValue: meal.shownName)", 1, "Adjust meal's name field"),
            ("App/Fernlet/FoodView.swift", "FoodNames.savedName(editing: name, drawn: meal.shownName, stored: meal.name)", 1, "Adjust meal's save"),
            ("App/Fernlet/FoodView.swift", "name = base.shownName", 1, "Check this meal's name field"),
            ("App/Fernlet/FoodView.swift", "FoodNames.savedName(editing: trimmed, drawn: base.shownName, stored: base.name)", 1, "Check this meal's save"),
            ("App/Fernlet/FoodView.swift", "initialText: FoodNames.shown(component.name)", 1, "the Replace search's seed"),
            ("App/Fernlet/FoodView.swift", "prefilledWith: component.name", 1, "the correction's prefill stays English"),
            ("App/Fernlet/FoodView.swift", "drawnPick = MealFieldPick(text: drawn, value: foodItem.name)", 1, "Log meal's field"),
            ("App/Fernlet/FoodView.swift", "RecipeIngredientLine.displayName(item.map { FoodNames.shown($0) })", 1, "the recipe page"),
            ("App/Fernlet/FoodView.swift", "artName: item?.name", 1, "the recipe page's art stays English"),
            ("App/Fernlet/CookingMode.swift", "RecipeIngredientLine.displayName(item.map { FoodNames.shown($0) })", 1, "cooking mode"),
            ("App/Fernlet/CookingMode.swift", "artName: item?.name", 1, "cooking mode's art stays English"),
            ("App/Fernlet/World/Food/FoodMealPieces.swift", "FoodNames.shown(foodItem)", 3, "Log meal's match row"),
            ("App/Fernlet/World/Food/FoodMealPieces.swift", "FoodNames.shown(component.name)", 4, "the matched item card"),
            ("App/Fernlet/World/Food/MealPhotoReviewSheet.swift", "FoodNames.shown(item.component.name)", 1, "an unticked food of a photo"),
            ("App/Fernlet/FernletStore.swift", "let ingredient = PlainFoodName.plain(food)", 1, "the swap's model reads the English"),
            ("App/Fernlet/IngredientSubstitutionSheet.swift", "FoodNames.shown(", 6, "the swap sheet"),
            ("App/Fernlet/BarcodeScanView.swift", "FoodNames.shown(item)", 3, "Remembered"),
            ("App/Fernlet/BarcodeServingStepView.swift", "FoodNames.shown(foodItem)", 1, "the serving step"),
            ("App/Fernlet/GroceryListComposer.swift", "FoodNames.shown(line.name)", 1, "the shopping list's lines"),
            ("App/Fernlet/MealBuilder.swift", "FoodNames.shown($0)", 1, "the review's unweighed line"),
            ("App/Fernlet/World/Food/FoodTray.swift", ".shownName", 4, "the tray's captions and spoken labels"),
            ("App/Fernlet/World/Food/FoodTraySlotSheet.swift", "\\(meal.shownName)", 1, "the remove confirmation"),
            ("App/Fernlet/World/Food/MealUsualsRow.swift", "usual.meal.shownName", 4, "the usuals and the hidden ones"),
            ("App/Fernlet/World/Theme/WorldSharedPieces.swift", "meal.shownName", 2, "the World's meal toast"),
            ("App/Fernlet/ContentView.swift", "\\(meal.shownName) logged", 1, "the meal toast"),
            ("App/Fernlet/JournalView.swift", "meal.shownName", 2, "Journal's meals"),
            ("App/Fernlet/RecentBites.swift", "name: meal.shownName", 1, "the polaroids"),
            ("App/Fernlet/AmbientCards.swift", "favorite.shownName", 1, "Haven't had these in a while"),
            ("App/Fernlet/FernletStore+WorldEatingOut.swift", "?.shownName", 2, "Log your usual"),
        ]
        for site in sites {
            let found = try RepoRoot.source(site.path).components(separatedBy: site.needle).count - 1
            #expect(found == site.count, "\(site.what): \(site.path) has `\(site.needle)` \(found) times, not \(site.count)")
        }
    }
}
