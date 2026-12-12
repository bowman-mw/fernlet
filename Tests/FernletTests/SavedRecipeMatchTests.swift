// SavedRecipeMatchTests.swift
// FernletTests
//
// Food search review 2026-11-29, F15: a saved recipe is read out of a typed meal by its FULL name.
// The matcher's rules without a store (`SavedRecipeMatch`), then what Save logs with a recipe in the
// book, the person's own or one saved from a web page (`FernletStore.resolveMeals`, bundled catalog,
// on-device model off).

import Foundation
import Testing
@testable import FernletDomainModel
import FoodCatalog
@testable import Fernlet

@MainActor
struct SavedRecipeMatchTests {
    private static func recipe(
        _ name: String, edited: TimeInterval = 0, ingredients: [RecipeIngredient] = [], servings: Int = 1
    ) -> RecipeDefinition {
        RecipeDefinition(
            name: name, servings: servings, ingredients: ingredients, source: "manual",
            createdAt: Date(timeIntervalSince1970: edited), updatedAt: Date(timeIntervalSince1970: edited)
        )
    }

    private static let book: [RecipeDefinition] = [
        recipe("Chicken and waffles", edited: 10), recipe("Spicy chicken and waffles", edited: 20),
        recipe("Waffles with chicken", edited: 40), recipe("Chili", edited: 5), recipe("Chili", edited: 30),
        recipe("7 layer dip"), recipe("Grandma's Goulash"), recipe("Cup noodles")
    ]

    /// "name ×servings", " TIED" when another recipe fit equally, " | rest: …" for what is left.
    private static func reading(_ typed: String) -> String {
        guard let reading = SavedRecipeMatch.reading(of: typed, in: book) else { return "none" }
        let picks = reading.picks.map {
            "\($0.recipe.name) ×\(String(format: "%g", $0.servings))\($0.isTied ? " TIED" : "")"
        }.joined(separator: " + ")
        return reading.remainder.map { "\(picks) | rest: \($0)" } ?? picks
    }

    /// Rule 1: all of the text names the recipe, in the same words, with a count in front or none.
    @Test(arguments: [
        ("chicken and waffles", "Chicken and waffles ×1"),
        ("Chicken & Waffles", "Chicken and waffles ×1"),
        ("chicken waffles", "Chicken and waffles ×1"),
        ("chicken and waffle", "Chicken and waffles ×1"),
        ("waffles with chicken", "Waffles with chicken ×1"),
        ("spicy chicken and waffles", "Spicy chicken and waffles ×1"),
        ("2 chicken and waffles", "Chicken and waffles ×2"),
        ("0.5 chicken and waffles", "Chicken and waffles ×0.5"),
        ("grandmas goulash", "Grandma's Goulash ×1"),
        ("7 layer dip", "7 layer dip ×1"),
        ("2 7 layer dip", "7 layer dip ×2"),
        ("cup noodles", "Cup noodles ×1"),
        ("chicken n waffles", "Chicken and waffles ×1"),
        ("chicken 'n' waffles", "Chicken and waffles ×1"),
        ("chicken n' waffles", "Chicken and waffles ×1"),
        ("Chicken \u{2019}n\u{2019} Waffles", "Chicken and waffles ×1"),
        ("2 chicken n waffles", "Chicken and waffles ×2")
    ])
    func theWholeTextNamesTheRecipe(typed: String, read: String) {
        #expect(Self.reading(typed) == read, "\(typed) => \(Self.reading(typed))")
    }

    /// Rule 2: one word out of a longer name reads no recipe; a part or a run of parts that is the
    /// full name does, and the rest of the text is handed on.
    @Test(arguments: [
        ("chicken", "none"),
        ("waffles", "none"),
        ("chicken and rice", "none"),
        ("eggs and toast", "none"),
        ("chili con carne", "none"),
        ("chicken and waffles and a coffee", "Chicken and waffles ×1 | rest: a coffee"),
        ("a coffee and chicken and waffles", "Chicken and waffles ×1 | rest: a coffee"),
        ("2 chicken and waffles and a coffee", "Chicken and waffles ×2 | rest: a coffee"),
        ("7 layer dip and chicken and waffles", "7 layer dip ×1 + Chicken and waffles ×1")
    ])
    func aPartNeedsTheFullName(typed: String, read: String) {
        #expect(Self.reading(typed) == read, "\(typed) => \(Self.reading(typed))")
    }

    /// Rule 3: two recipes that fit equally give the most recently edited one, marked tied.
    @Test func aTieTakesTheMostRecentlyEditedAndSaysSo() throws {
        let pick = try #require(SavedRecipeMatch.pick(for: "chili", in: Self.book))
        #expect(pick.isTied)
        #expect(pick.recipe.updatedAt == Date(timeIntervalSince1970: 30))
        #expect(Self.reading("chili and a salad") == "Chili ×1 TIED | rest: a salad")
        // A name typed as saved wins outright over one that only holds the same words.
        #expect(SavedRecipeMatch.pick(for: "waffles with chicken", in: Self.book)?.isTied == false)
    }

    /// A measured amount is not a serving of a recipe; a serving word is.
    @Test(arguments: [
        ("1 cup chili", "none"),
        ("200 g chili", "none"),
        ("a cup of chili", "none"),
        ("50 chili", "none"),
        ("a bowl of chili", "Chili ×1 TIED"),
        ("2 servings of chili", "Chili ×2 TIED"),
        ("the chili", "Chili ×1 TIED")
    ])
    func amountsInFrontOfAName(typed: String, read: String) {
        #expect(Self.reading(typed) == read, "\(typed) => \(Self.reading(typed))")
    }

    // MARK: - What Save logs with a recipe in the book

    @MainActor private struct Kitchen {
        let store: FernletStore
        let chicken: FoodItem
        let waffles: FoodItem
        func chickenAndWaffles(_ name: String = "Chicken and waffles", chickenGrams: Double = 150, edited: TimeInterval = 10) -> RecipeDefinition {
            SavedRecipeMatchTests.recipe(name, edited: edited, ingredients: [
                RecipeIngredient(foodItemId: chicken.id, quantity: chickenGrams, unit: RecipeUnit.gram.rawValue),
                RecipeIngredient(foodItemId: waffles.id, quantity: 100, unit: RecipeUnit.gram.rawValue)
            ])
        }
    }

    private static func kitchen() throws -> Kitchen {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount == FoodSearchCorpusTests.loadedRowCount)
        let store = makeTestStore(foodCatalog: catalog)
        store.settings.aiStatus = .off
        return Kitchen(
            store: store,
            chicken: try #require(catalog.results(for: "chicken", limit: 1, context: .userTyped).first),
            waffles: try #require(catalog.results(for: "waffles", limit: 1, context: .userTyped).first)
        )
    }

    /// "logged" / "review", then each food as "name × grams or amount".
    private static func answer(_ typed: String, store: FernletStore) async -> String {
        let resolution = await store.resolveMeals(from: typed)
        let foods = resolution.meals.flatMap(\.componentSnapshots).map {
            "\($0.name) × \(String(format: "%g", $0.quantity)) \($0.unit)"
        }
        return "\(resolution.needsReview ? "review" : "logged"): \(foods.joined(separator: " + "))"
    }

    /// The review's reproduction, fixed: the recipe's name logs ONE serving (it logged two, one for
    /// "chicken" and one for "waffles"), a count in front multiplies it, and the recipe plus another
    /// food logs both.
    @Test func theRecipeNameLogsOneServing() async throws {
        let kitchen = try Self.kitchen()
        kitchen.store.setBookForTesting(recipes: [kitchen.chickenAndWaffles()])
        let serving = "\(kitchen.chicken.name) × 150 g + \(kitchen.waffles.name) × 100 g"

        let one = await kitchen.store.resolveMeals(from: "chicken and waffles")
        #expect(one.needsReview == false)
        #expect(one.meals.count == 1)
        #expect(one.meals.first?.name == "Chicken and waffles")
        #expect(one.meals.first?.mealSource == .recipe)
        #expect(await Self.answer("chicken and waffles", store: kitchen.store) == "logged: \(serving)")
        #expect(await Self.answer("chicken waffles", store: kitchen.store) == "logged: \(serving)")
        #expect(await Self.answer("chicken n waffles", store: kitchen.store) == "logged: \(serving)")
        #expect(await Self.answer("chicken 'n' waffles", store: kitchen.store) == "logged: \(serving)")
        #expect(await Self.answer("2 chicken and waffles", store: kitchen.store)
                == "logged: \(kitchen.chicken.name) × 300 g + \(kitchen.waffles.name) × 200 g")
        #expect(await Self.answer("chicken and waffles and 1 cup rice", store: kitchen.store)
                == "logged: \(serving) + Rice, white, long-grain, regular, enriched, cooked × 1 cup")
    }

    /// The name is read as typed before Save rewrites everyday wording: a recipe called "Toast" is
    /// the person's toast, where a plain "toast" is otherwise rewritten to toasted white bread.
    @Test func aRecipeNameIsReadBeforeTheTextIsRewritten() async throws {
        let kitchen = try Self.kitchen()
        kitchen.store.setBookForTesting(recipes: [kitchen.chickenAndWaffles("Toast")])
        let toast = await kitchen.store.resolveMeals(from: "toast")
        #expect(toast.meals.first?.mealSource == .recipe)
        #expect(toast.meals.first?.name == "Toast")
        let two = await kitchen.store.resolveMeals(from: "two toast")
        #expect(two.meals.first?.componentSnapshots.first?.quantity == 300)
    }

    /// One word of the recipe's name logs the catalog's food, never the recipe: "chicken and rice"
    /// logged a serving of Chicken and waffles plus rice, and "chicken" alone the whole recipe.
    @Test(arguments: ["chicken and rice", "chicken", "waffles", "spicy chicken and waffles"])
    func oneWordOfTheNameLogsNoRecipe(typed: String) async throws {
        let kitchen = try Self.kitchen()
        kitchen.store.setBookForTesting(recipes: [kitchen.chickenAndWaffles()])
        let withRecipe = await Self.answer(typed, store: kitchen.store)
        kitchen.store.setBookForTesting(recipes: [])
        let without = await Self.answer(typed, store: kitchen.store)
        #expect(withRecipe == without, "\(typed) => \(withRecipe), and with no recipe saved => \(without)")
    }

    /// A recipe saved from a web page is read by its full name too (the owner, 2026-11-30), and logs
    /// the way the recipe book's Log does: the page's nutrition for a serving, times a typed count.
    /// Beside another food it is one row of the meal, so the rows add up to the total. One with no
    /// nutrition is not read: the text resolves as if it were not saved.
    @Test func aWebImportedRecipeIsReadByNameToo() async throws {
        let kitchen = try Self.kitchen()
        func webRecipe(_ name: String, macros: Macros) -> RecipeDefinition {
            var recipe = Self.recipe(name, edited: 10)
            recipe.webImport = RecipeWebImport(
                sourceURLString: "https://example.com/\(name.count)", ingredientLines: ["1 lb noodles"], macros: macros
            )
            return recipe
        }
        let lasagna = Macros(protein: 30, carbs: 40, fat: 20)
        kitchen.store.addSavedRecipe(webRecipe("Grandma's Lasagna", macros: lasagna))

        let one = await kitchen.store.resolveMeals(from: "grandmas lasagna")
        #expect(one.needsReview == false)
        #expect(one.meals.first?.name == "Grandma's Lasagna")
        #expect(one.meals.first?.mealSource == .recipe)
        #expect(one.meals.first?.source == MealLogSource.webImport)
        #expect(one.meals.first?.macros == lasagna)
        #expect(one.meals.first?.note == "Logged from URL recipe.")
        #expect(one.meals.first?.componentSnapshots.isEmpty == true, "alone, it logs exactly as the recipe book logs it")

        let two = await kitchen.store.resolveMeals(from: "2 grandmas lasagna")
        #expect(two.meals.first?.macros == Macros(protein: 60, carbs: 80, fat: 40))

        let withRice = await kitchen.store.resolveMeals(from: "grandmas lasagna and 1 cup rice")
        let rows = try #require(withRice.meals.first).componentSnapshots
        #expect(withRice.meals.count == 1)
        #expect(rows.map(\.name) == ["Grandma's Lasagna", "Rice, white, long-grain, regular, enriched, cooked"])
        #expect(rows.first?.quantity == 1)
        #expect(rows.first?.unit == RecipeUnit.serving.rawValue)
        #expect(rows.first?.macros == lasagna)
        let total = try #require(withRice.meals.first).macros
        #expect(total.protein == rows.reduce(0) { $0 + $1.macros.protein })
        #expect(total.calories == rows.reduce(0) { $0 + $1.macros.calories })

        // A web recipe with no nutrition would log zero calories by name, so it is not read.
        let typed = "chicken and waffles"
        let before = await Self.answer(typed, store: kitchen.store)
        kitchen.store.addSavedRecipe(webRecipe("Chicken and waffles", macros: Macros(protein: 0, carbs: 0, fat: 0)))
        #expect(await Self.answer(typed, store: kitchen.store) == before)
    }

    /// Two recipes of one name: the most recently edited is used, and the review opens naming it. A
    /// recipe with one more word in its name is another recipe and makes no tie.
    @Test func aTieOpensTheReviewNamingTheRecipe() async throws {
        let kitchen = try Self.kitchen()
        kitchen.store.setBookForTesting(recipes: [
            kitchen.chickenAndWaffles(edited: 10), kitchen.chickenAndWaffles(chickenGrams: 200, edited: 20)
        ])
        let tied = await kitchen.store.resolveMeals(from: "chicken and waffles")
        #expect(tied.needsReview)
        #expect(tied.confidence == .high, "the recipe is the person's own; only the choice between two is open")
        #expect(tied.tiedRecipeNames == ["Chicken and waffles"])
        #expect(tied.meals.first?.componentSnapshots.first?.quantity == 200)

        kitchen.store.setBookForTesting(recipes: [
            kitchen.chickenAndWaffles(edited: 10), kitchen.chickenAndWaffles("Spicy chicken and waffles", chickenGrams: 200, edited: 20)
        ])
        let plain = await kitchen.store.resolveMeals(from: "chicken and waffles")
        #expect(plain.needsReview == false)
        #expect(plain.tiedRecipeNames.isEmpty)
        #expect(plain.meals.first?.componentSnapshots.first?.quantity == 150)
    }
}
