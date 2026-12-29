import FernletDomainModel
import FernletLook
import Foundation
import Testing
@testable import Fernlet

/// The recipe book's Show / Sort / search / grouping rules and the tiles' model (game-feel item 5,
/// review page `Rg2AnDCS4BJo8h9ULevfxu`, draft 3, approved by the owner 2026-12-02): All by type draws
/// a group per kind, each A–Z; any other choice draws one flat grid; search reaches names, brands and
/// ingredients with name matches first; the tile reads as one sentence.
struct RecipeBookFilterTests {
    private static let day = Date(timeIntervalSince1970: 1_800_000_000)

    private static func entry(_ name: String, _ kind: RecipeBookKind, terms: [String] = [], daysAgo: Double = 0) -> RecipeBookEntry {
        RecipeBookEntry(itemID: UUID(), kind: kind, name: name, otherTerms: terms,
                        addedAt: day.addingTimeInterval(-daysAgo * 86_400))
    }

    /// A small book: three recipes of your own, two saved from the web, one product.
    private static let book: [RecipeBookEntry] = [
        entry("Overnight oats", .yours, terms: ["Rolled oats", "Greek yogurt"], daysAgo: 5),
        entry("Cobb salad", .yours, terms: ["Chicken breast", "Lettuce"], daysAgo: 1),
        entry("Banana bread", .yours, terms: ["Banana", "Flour"], daysAgo: 9),
        entry("Thai green curry", .web, terms: ["1 lb chicken thighs"], daysAgo: 2),
        entry("Lemon chicken orzo", .web, terms: ["2 chicken breasts"], daysAgo: 7),
        entry("Greek yogurt 0%", .products, terms: ["Fage"], daysAgo: 3),
    ]

    @Test func allByTypeGroupsEachKindAToZ() {
        let groups = RecipeBookFilter.standard.groups(of: Self.book, query: "")
        #expect(groups.map(\.kind) == [.yours, .web, .products])
        #expect(groups[0].entries.map(\.name) == ["Banana bread", "Cobb salad", "Overnight oats"])
        #expect(groups[1].entries.map(\.name) == ["Lemon chicken orzo", "Thai green curry"])
        #expect(groups[2].entries.map(\.name) == ["Greek yogurt 0%"])
        #expect(!RecipeBookFilter.standard.isFiltered)
    }

    @Test func aKindWithNothingHasNoGroup() {
        let groups = RecipeBookFilter.standard.groups(of: Self.book.filter { $0.kind != .web }, query: "")
        #expect(groups.map(\.kind) == [.yours, .products])
        #expect(RecipeBookFilter.standard.groups(of: [], query: "").isEmpty)
    }

    @Test func oneKindIsOneFlatGridAndByTypeReadsAsAToZ() {
        let filter = RecipeBookFilter(show: .web, sort: .byType)
        #expect(filter.effectiveSort == .alphabetical)
        #expect(filter.isFiltered)
        #expect(!filter.isGrouped)
        let groups = filter.groups(of: Self.book, query: "")
        #expect(groups.count == 1 && groups[0].kind == nil)
        #expect(groups[0].entries.map(\.name) == ["Lemon chicken orzo", "Thai green curry"])
    }

    @Test func newestFirstIsOneGridAcrossKinds() {
        let filter = RecipeBookFilter(show: .all, sort: .newest)
        let groups = filter.groups(of: Self.book, query: "")
        #expect(groups.count == 1 && groups[0].kind == nil)
        #expect(groups[0].entries.map(\.name) == [
            "Cobb salad", "Thai green curry", "Greek yogurt 0%", "Overnight oats", "Lemon chicken orzo", "Banana bread",
        ])
    }

    @Test func aToZOnAllIsOneGridAcrossKinds() {
        let groups = RecipeBookFilter(show: .all, sort: .alphabetical).groups(of: Self.book, query: "")
        #expect(groups.count == 1)
        #expect(groups[0].entries.first?.name == "Banana bread")
        #expect(groups[0].entries.last?.name == "Thai green curry")
    }

    /// "chick" finds names first, then recipes that only use chicken (Cobb salad, the page's example).
    @Test func searchReachesIngredientsWithNameMatchesFirst() {
        let groups = RecipeBookFilter.standard.groups(of: Self.book, query: "chick ")
        #expect(groups.map(\.kind) == [.yours, .web])
        #expect(groups[0].entries.map(\.name) == ["Cobb salad"])
        #expect(groups[1].entries.map(\.name) == ["Lemon chicken orzo", "Thai green curry"])

        let flat = RecipeBookFilter(show: .all, sort: .alphabetical).groups(of: Self.book, query: "greek")
        #expect(flat[0].entries.map(\.name) == ["Greek yogurt 0%", "Overnight oats"], "the name match leads")
    }

    @Test func searchReachesABrandAndCanFindNothing() {
        let groups = RecipeBookFilter.standard.groups(of: Self.book, query: "FAGE")
        #expect(groups.map(\.kind) == [.products])
        #expect(RecipeBookFilter.standard.groups(of: Self.book, query: "moussaka").isEmpty)
        #expect(RecipeBookFilter.matchRank(of: Self.book[0], query: "") == 0)
        #expect(RecipeBookFilter.matchRank(of: Self.book[0], query: "yogurt") == 1)
        #expect(RecipeBookFilter.matchRank(of: Self.book[0], query: "oats") == 0)
    }

    @Test func countsFollowTheSearch() {
        #expect(RecipeBookFilter.counts(of: Self.book, query: "") == [.yours: 3, .web: 2, .products: 1])
        #expect(RecipeBookFilter.counts(of: Self.book, query: "chicken") == [.yours: 1, .web: 2])
    }

    @Test func sortChoicesOfferByTypeOnlyOnAll() {
        #expect(RecipeBookSort.choices(for: .all) == [.byType, .alphabetical, .newest])
        for show in [RecipeBookShow.yours, .web, .products] {
            #expect(RecipeBookSort.choices(for: show) == [.alphabetical, .newest])
        }
        #expect(RecipeBookFilter(show: .all, sort: .newest).isFiltered)
        #expect(RecipeBookFilter(show: .all, sort: .newest).effectiveSort == .newest)
    }

    /// The stored values are frozen: they live in UserDefaults across updates.
    @Test func storedRawValuesAreFrozen() {
        #expect(RecipeBookShow.allCases.map(\.rawValue) == ["all", "yours", "web", "products"])
        #expect(RecipeBookSort.allCases.map(\.rawValue) == ["byType", "alphabetical", "newest"])
        #expect(RecipeBookKind.allCases.map(\.rawValue) == ["yours", "web", "products"])
    }

    @Test func foldedGroupsRoundTripInKindOrder() {
        #expect(RecipeBookFilter.storedFoldedKinds([.products, .yours]) == "yours,products")
        #expect(RecipeBookFilter.foldedKinds(from: "yours,products") == [.yours, .products])
        #expect(RecipeBookFilter.foldedKinds(from: "web,nonsense,,") == [.web])
        #expect(RecipeBookFilter.foldedKinds(from: "").isEmpty)
        #expect(RecipeBookFilter.storedFoldedKinds([]) == "")
    }

    // MARK: - The catalog and the tile

    private static func food(_ name: String, protein: Int, carbs: Int, fat: Int, brand: String? = nil) -> FoodItem {
        FoodItem(name: name, brandSource: brand, servingSize: 100, servingUnit: "g",
                 macros: Macros(protein: protein, carbs: carbs, fat: fat), micronutrients: Micronutrients(),
                 category: "Test", source: .manual, tags: ["web-import"])
    }

    private static func recipe(_ name: String, lines: [(FoodItem, Double)], webLines: [String]? = nil) -> RecipeDefinition {
        RecipeDefinition(name: name, servings: 2,
                         ingredients: lines.map { RecipeIngredient(foodItemId: $0.0.id, quantity: $0.1, unit: "g") },
                         source: "manual", createdAt: day, updatedAt: day,
                         webImport: webLines.map { RecipeWebImport(sourceURLString: "https://example.com/r", ingredientLines: $0) })
    }

    @Test func theCatalogSearchesIngredientNamesAndWebLines() {
        let chicken = Self.food("Chicken breast", protein: 31, carbs: 0, fat: 4)
        let lettuce = Self.food("Romaine lettuce", protein: 1, carbs: 3, fat: 0)
        let cobb = Self.recipe("Cobb salad", lines: [(chicken, 150), (lettuce, 100)])
        let curry = Self.recipe("Thai green curry", lines: [], webLines: ["1 lb chicken thighs", "1 can coconut milk"])
        let yogurt = Self.food("Greek yogurt 0%", protein: 10, carbs: 4, fat: 0, brand: "Fage")
        let catalog = RecipeBookCatalog(recipes: [cobb], savedRecipes: [curry], products: [yogurt],
                                        foodItems: [chicken, lettuce, yogurt])
        #expect(catalog.entries.map(\.kind) == [.yours, .web, .products])
        #expect(catalog.entries[0].otherTerms == ["Chicken breast", "Romaine lettuce"])
        #expect(catalog.entries[1].otherTerms == ["1 lb chicken thighs", "1 can coconut milk"])
        #expect(catalog.entries[2].otherTerms == ["Fage"])
        #expect(catalog.recipe(for: catalog.entries[0])?.id == cobb.id)
        #expect(catalog.recipe(for: catalog.entries[2]) == nil)
        #expect(!catalog.isEmpty)
        #expect(RecipeBookCatalog(recipes: [], savedRecipes: [], products: [], foodItems: []).isEmpty)
    }

    /// A manual recipe's icon comes from its line with the most energy; a web recipe's from the first
    /// ingredient line a rule matches.
    @Test func theTileIconReadsTheMainIngredient() {
        let chicken = Self.food("Chicken thigh", protein: 24, carbs: 0, fat: 10)
        let broccoli = Self.food("Broccoli", protein: 3, carbs: 7, fat: 0)
        let foods = RecipeTileModel.foodIndex([chicken, broccoli])
        let sheetPan = Self.recipe("Sheet pan dinner", lines: [(broccoli, 200), (chicken, 400)])
        #expect(RecipeTileModel.mainIngredient(of: sheetPan, foods: foods) == "Chicken thigh")
        #expect(RecipeTileModel.icon(for: sheetPan, foods: foods) == .meat)

        let web = Self.recipe("Weeknight bowl", lines: [], webLines: ["2 cloves garlic", "1 cup rice", "2 eggs"])
        #expect(RecipeTileModel.icon(for: web, foods: foods) == .grain)
        let named = Self.recipe("Margherita pizza", lines: [], webLines: ["2 eggs"])
        #expect(RecipeTileModel.icon(for: named, foods: foods) == .pizza, "a dish word in the name wins")
        let plain = Self.recipe("Something new", lines: [], webLines: ["salt", "water"])
        #expect(RecipeTileModel.icon(for: plain, foods: foods) == .dish)
    }

    @Test func theTileLightsSquaresAndSaysOneSentence() {
        let oats = Self.recipe("Overnight oats", lines: [])
        let model = RecipeTileModel.recipe(oats, kind: .yours, perServing: Macros(protein: 10, carbs: 60, fat: 5), foods: [:])
        #expect(model.lead == DishMacroLead(protein: false, carbs: true, fat: false))
        #expect(model.spokenLabel.hasPrefix("Overnight oats"))
        #expect(RecipeTileModel.leadPhrase(DishMacroLead(protein: false, carbs: false, fat: false)) == nil)

        let none = RecipeTileModel.recipe(oats, kind: .web, perServing: Macros(protein: 0, carbs: 0, fat: 0), foods: [:])
        #expect(none.lead == nil, "a web recipe with no macros shows three empty squares")
        #expect(none.photoRecipeID == oats.id)

        let product = RecipeTileModel.product(Self.food("Greek yogurt 0%", protein: 10, carbs: 4, fat: 0))
        #expect(product.kind == .products && product.photoRecipeID == nil && product.icon == .yogurt)
    }
}
