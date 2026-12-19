// RecipeRowFoodPickTests.swift
// FernletTests
//
// Picking a food for a recipe line keeps the amount the line states (2026-12-18). A line imported as
// "400 g" that nothing matched became "1 cup" when the person picked its food, because every pick put the
// food's own default in. Pinned here: the written amount stays, on rows built as each import builds them;
// an empty row still gets the default; and an amount the food cannot weigh stays for the person to settle.

import Foundation
import Testing
import FernletDomainModel
import FoodCatalog
@testable import AIProviders
@testable import Fernlet

/// Pins `ManualRecipeIngredientInput/pick(_:recipe:)`, what every pick in the recipe editor goes through.
@MainActor
struct RecipeRowFoodPickTests {
    /// A reference food weighed per 100 g, with the portions given.
    private static func food(_ name: String, _ portions: [FoodPortion] = [], source: FoodItemSource = .usda,
                             servingSize: Double = 100, servingUnit: String = "g") -> FoodItem {
        FoodItem(name: name, servingSize: servingSize, servingUnit: servingUnit,
                 macros: Macros(protein: 10, carbs: 20, fat: 5), micronutrients: Micronutrients(),
                 category: "Fixtures", source: source, dataType: .srLegacy, tags: [], portions: portions)
    }

    /// Taps to "1 cup".
    private static let lentils = food("Lentils, cooked", [FoodPortion(amount: 1, unit: "cup", gramWeight: 198)])
    /// Taps to "1 each".
    private static let banana = food("Bananas, raw", [FoodPortion(amount: 1, unit: "medium", gramWeight: 118)])
    /// Taps to "100 g", and states no cup and no count.
    private static let tofu = food("Tofu, firm")

    private static func row(_ quantity: Double, _ unit: String) -> ManualRecipeIngredientInput {
        ManualRecipeIngredientInput(name: "words from the recipe", quantity: quantity, unit: unit)
    }

    private static func picked(_ food: FoodItem, on row: ManualRecipeIngredientInput) -> ManualRecipeIngredientInput {
        var row = row
        row.pick(food)
        return row
    }

    // MARK: - A written amount

    @Test func aWrittenWeightStaysWhenItsFoodIsPicked() {
        let row = Self.picked(Self.lentils, on: Self.row(400, "g"))
        #expect(row.quantity == 400 && row.unit == "g")
        #expect(row.selectedFoodItemId == Self.lentils.id && row.name == Self.lentils.name)
        #expect(row.resolvedMacros(foodItems: [Self.lentils])?.protein == 40, "400 g of 10 g per 100 g")
    }

    @Test func everyAmountTheFoodWeighsStays() {
        for (quantity, unit) in [(2.0, "cup"), (0.5, "lb"), (3, "tbsp"), (12, "oz")] {
            let row = Self.picked(Self.lentils, on: Self.row(quantity, unit))
            #expect(row.quantity == quantity && row.unit == unit, "\(quantity) \(unit)")
            #expect(row.resolvedMacros(foodItems: [Self.lentils]) != nil, "\(quantity) \(unit)")
        }
    }

    /// The importer bound the line to one food and the person changes it for another.
    @Test func changingTheFoodOfABoundLineKeepsItsAmount() {
        var row = Self.row(400, "g")
        row.selectedFoodItemId = Self.lentils.id
        let changed = Self.picked(Self.tofu, on: row)
        #expect(changed.quantity == 400 && changed.unit == "g" && changed.selectedFoodItemId == Self.tofu.id)
        // "1 cup" is also what a tap on lentils gives, but here the recipe said it.
        var cup = Self.row(1, "cup")
        cup.selectedFoodItemId = Self.lentils.id
        let other = Self.food("Beans, cooked", [FoodPortion(amount: 1, unit: "each", gramWeight: 5), FoodPortion(amount: 1, unit: "cup", gramWeight: 180)])
        #expect(other.preferredRecipeUnit != .cup)
        let beans = Self.picked(other, on: cup)
        #expect(beans.quantity == 1 && beans.unit == "cup")
    }

    /// A count in a portion of the food before is carried as its grams, as renaming the row carries it.
    @Test func aCountInTheOldFoodsPortionIsCarriedAsItsGrams() {
        var row = Self.row(2, "g")
        row.selectedFoodItemId = Self.banana.id
        row.portion = RecipePortionOption(source: .usdaPortion, label: "medium", gramsPerOne: 118, dimension: .count)
        let changed = Self.picked(Self.lentils, on: row)
        #expect(changed.quantity == 236 && changed.unit == "g" && changed.portion == nil)
    }

    // MARK: - Every import source

    /// Pasted text, a web page, a post and a picture all bind their lines with `PastedRecipeReader.rows`.
    @Test func anImportedLineNothingMatchedKeepsItsAmountWhenItsFoodIsPicked() throws {
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([Self.lentils]))
        let text = "Stew\nIngredients:\n- 400 g zorblat\n- 2 cups quibnox\nSteps:\n1. Cook."
        let draft = try #require(PastedRecipeReader.readLineByLine(text, languages: InputLanguages([.english])))
        let rows = PastedRecipeReader.rows(for: draft, catalog: catalog).map(\.input)
        try #require(rows.count == 2 && rows.allSatisfy { $0.selectedFoodItemId == nil })
        let picks = rows.map { Self.picked(Self.lentils, on: $0) }
        #expect(picks.map(\.quantity) == [400, 2])
        #expect(picks.map(\.unit) == ["g", "cup"])
    }

    /// A line of a linked recipe that could not be bound to its part.
    @Test func aLineOfALinkedRecipeKeepsItsAmountWhenItsFoodIsPicked() {
        let line = PastedIngredientLine(original: "250 g filling", quantity: 250, unit: "g", food: "filling")
        let row = Self.picked(Self.lentils, on: PastedRecipeSeed.unmatchedInput(for: line, keeping: UUID()))
        #expect(row.quantity == 250 && row.unit == "g")
    }

    // MARK: - No written amount

    @Test func anEmptyRowGetsTheFoodsOwnDefault() {
        for food in [Self.lentils, Self.banana, Self.tofu] {
            let row = Self.picked(food, on: ManualRecipeIngredientInput())
            #expect(row.unit == food.preferredRecipeUnit.rawValue, "\(food.name)")
            #expect(row.quantity == food.defaultRecipeQuantity(for: food.preferredRecipeUnit), "\(food.name)")
        }
        let named = Self.picked(Self.lentils, on: ManualRecipeIngredientInput(name: "lentils"))
        #expect(named.quantity == 1 && named.unit == "cup", "a line with no amount is named, and no more")
    }

    /// A default the last pick put in is nobody's written amount; one the person then typed over is.
    @Test func aDefaultGivesWayToTheNextFoodsDefaultUntilItIsChanged() {
        let first = Self.picked(Self.tofu, on: ManualRecipeIngredientInput())
        #expect(first.quantity == 100 && first.unit == "g")
        let second = Self.picked(Self.banana, on: first)
        #expect(second.quantity == 1 && second.unit == "each")
        var typed = first
        typed.quantity = 250
        let third = Self.picked(Self.lentils, on: typed)
        #expect(third.quantity == 250 && third.unit == "g")
        let fourth = Self.picked(Self.banana, on: third)
        #expect(fourth.quantity == 250 && fourth.unit == "g", "kept once, it is still a written amount")
    }

    @Test func anAmountThatIsNoAmountGetsTheDefault() {
        for quantity in [0, -2, Double.nan, .infinity] {
            let row = Self.picked(Self.lentils, on: Self.row(quantity, "g"))
            #expect(row.quantity == 1 && row.unit == "cup", "\(quantity)")
        }
    }

    // MARK: - An amount the food cannot weigh

    /// It stays as written, unweighed, so the editor asks ("Fernlet can't weigh this amount") and
    /// nothing is counted for it; the draft may still be saved.
    @Test func anAmountTheFoodCannotWeighStaysAsWritten() {
        let row = Self.picked(Self.tofu, on: Self.row(2, "cup"))
        #expect(row.quantity == 2 && row.unit == "cup")
        #expect(row.selectedFoodItemId == Self.tofu.id)
        #expect(row.resolvedMacros(foodItems: [Self.tofu]) == nil)
        #expect(RecipePortionPicker.labelAskingGrams(heldUnit: row.unit, portion: row.portion) == "cup")
        #expect(RecipeSaveBlock.first(name: "Stew", rows: [row], foodItems: [Self.tofu]) == nil)
    }

    // MARK: - Counts

    /// "6 strawberries" reaches the row as 6 servings, which would weigh 100 g each: the count is kept,
    /// never the serving.
    @Test func aBareCountIsCountedNeverServed() {
        let bananas = Self.picked(Self.banana, on: Self.row(6, "serving"))
        #expect(bananas.quantity == 6 && bananas.unit == "each")
        let tofu = Self.picked(Self.tofu, on: Self.row(6, "serving"))
        #expect(tofu.quantity == 6 && tofu.unit == "each")
        #expect(tofu.resolvedMacros(foodItems: [Self.tofu]) == nil, "nothing says what one is: the editor asks")
    }

    /// A custom food saved from the row declares the row's amount as its serving, and one line is all of it.
    @Test func aCustomFoodSavedFromItsRowIsTheWholeLine() {
        for (quantity, unit) in [(400.0, "g"), (6, "serving"), (1, "serving"), (2, "stalk")] {
            let own = Self.food("My sauce", source: .manual, servingSize: quantity, servingUnit: unit)
            let row = Self.picked(own, on: Self.row(quantity, unit))
            #expect(row.resolvedMacros(foodItems: [own])?.protein == 10, "\(quantity) \(unit)")
        }
    }

    /// "2 stalks celery" of a food that says what a stalk weighs.
    @Test func aCountWordTheFoodStatesIsWeighedByIt() {
        let celery = Self.food("Celery, raw", [
            FoodPortion(amount: 1, unit: "cup chopped", gramWeight: 101), FoodPortion(amount: 1, unit: "stalk, medium", gramWeight: 40)
        ])
        let row = Self.picked(celery, on: Self.row(2, "stalk"))
        #expect(row.quantity == 2 && row.portion?.gramsPerOne == 40)
        #expect(row.recipeLine(for: celery).quantity == 80)
    }

    // MARK: - A saved recipe

    /// A recipe is used by the serving: a written amount counts by what the recipe makes.
    @Test func aSavedRecipeTakesTheWrittenShareOfWhatItMakes() {
        var sauce = RecipeDefinition(name: "Sauce", servings: 4, ingredients: [], source: "manual",
                                     createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0))
        sauce.makes = RecipeYield(quantity: 800, unit: "g")
        let food = Self.food("Sauce", source: .recipe, servingSize: 4, servingUnit: "serving")
        var row = Self.row(400, "g")
        let shown = row.pick(food, recipe: sauce)
        #expect(row.quantity == 2 && row.unit == "serving", "half of 4 servings")
        #expect(shown.amount(forServings: row.quantity, of: sauce) == 400)
        var cups = Self.row(2, "cup")
        #expect(cups.pick(food, recipe: sauce) == .servings)
        #expect(cups.quantity == 1 && cups.unit == "serving", "grams say nothing about cups: one serving, as before")
        var empty = ManualRecipeIngredientInput()
        empty.pick(food, recipe: sauce)
        #expect(empty.quantity == 1 && empty.unit == "serving")
    }
}
