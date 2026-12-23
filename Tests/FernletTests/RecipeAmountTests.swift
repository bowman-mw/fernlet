import Foundation
import Testing
import AIProviders
import AppServices
import FernletDomainModel
import FernletScoring
import FernletUI
import StoreCore
import SwiftUI
@testable import Fernlet

/// How much of a recipe or a saved product was had (owner-approved 2026-12-03, review page
/// F7y3NznvgrXdvhHGwowksR): the amount chosen at logging, the amount a meal remembers, and what Adjust does
/// with it. One serving is what every log records when nobody chose.
@MainActor
struct RecipeAmountTests {
    // MARK: The amount's arithmetic

    @Test func theLadderIsQuartersToOneHalvesToThreeThenWholes() {
        var walked: [Double] = []
        var quantity = 0.25
        for _ in 0..<40 {
            walked.append(quantity)
            guard let next = AmountLadder.next(above: quantity, unit: .servings) else { break }
            quantity = next
        }
        #expect(Array(walked.prefix(10)) == [0.25, 0.5, 0.75, 1, 1.5, 2, 2.5, 3, 4, 5])
        #expect(walked.last == 20)
        #expect(AmountLadder.next(below: 0.25, unit: .servings) == nil)
        #expect(AmountLadder.next(above: 20, unit: .servings) == nil)
        // Off the ladder, a step lands on the nearest stop in its direction.
        #expect(AmountLadder.next(above: 1.3, unit: .servings) == 1.5)
        #expect(AmountLadder.next(below: 1.3, unit: .servings) == 1)
        // A third is a stop for a share of the dish, and grams go by ten.
        let aboveQuarter = AmountLadder.next(above: 0.25, unit: .wholeDish) ?? 0
        #expect(AmountLadder.isAt(1.0 / 3, aboveQuarter))
        #expect(AmountLadder.next(above: 310, unit: .measure(.gram)) == 320)
        #expect(AmountLadder.next(below: 315, unit: .measure(.gram)) == 310)
        #expect(AmountLadder.next(below: 10, unit: .measure(.gram)) == nil)
    }

    @Test func everyUnitConvertsToServings() {
        let subject = Self.weighed
        #expect(subject.units == [.servings, .wholeDish, .measure(.gram)])
        #expect(ChosenAmount(quantity: 1.5, unit: .servings).servings(of: subject) == 1.5)
        #expect(ChosenAmount(quantity: 0.25, unit: .wholeDish).servings(of: subject) == 1)
        #expect(ChosenAmount(quantity: 620, unit: .measure(.gram)).servings(of: subject) == 2)
        // The same food counted another way.
        let grams = ChosenAmount(quantity: 1.5, unit: .servings).converted(to: .measure(.gram), of: subject)
        #expect(grams == ChosenAmount(quantity: 465, unit: .measure(.gram)))
        #expect(grams.converted(to: .servings, of: subject) == ChosenAmount(quantity: 1.5, unit: .servings))
    }

    /// A blank, zero, unoffered or absurd amount never reaches the arithmetic: it reads as one serving, and
    /// the sheet's Log is off for it.
    @Test func anUnusableAmountIsOneServingAndNotLoggable() {
        let product = AmountSubject(dishServings: nil, measure: nil)
        for amount in [ChosenAmount(quantity: 0, unit: .servings), ChosenAmount(quantity: -2, unit: .servings),
                       ChosenAmount(quantity: .nan, unit: .servings), ChosenAmount(quantity: 1, unit: .wholeDish),
                       ChosenAmount(quantity: 100, unit: .measure(.gram))] {
            #expect(amount.servings(of: product) == 1)
            #expect(!amount.isLoggable(for: product))
            #expect(LoggedAmount(amount, of: product).choice == .oneServing)
        }
        // Past the range the words say the servings it is held to, never one serving.
        let tooMany = ChosenAmount(quantity: 500, unit: .servings)
        #expect(tooMany.servings(of: product) == 99)
        #expect(!tooMany.isLoggable(for: product))
        #expect(LoggedAmount(tooMany, of: product).choice == ChosenAmount(quantity: 99, unit: .servings))
    }

    /// − and + never step to an amount a log can't record, and a small weight of a big serving is one it can.
    @Test func stepsStayInsideWhatALogCanRecord() {
        let cookies = AmountSubject(dishServings: 48, measure: nil)
        #expect(ChosenAmount(quantity: 2, unit: .wholeDish).stepped(up: true, of: cookies) == nil)
        #expect(ChosenAmount(quantity: 1, unit: .wholeDish).stepped(up: true, of: cookies)?.quantity == 1.5)
        let jam = AmountSubject(dishServings: 1, measure: ServingMeasure(unit: .gram, perServing: 1500))
        let spoon = ChosenAmount(quantity: 10, unit: .measure(.gram))
        #expect(spoon.isLoggable(for: jam))
        #expect(AmountText.text(LoggedAmount(spoon, of: jam).choice) == "10 g")
    }

    /// Changing the unit to look, and back, is the same amount.
    @Test func unitsRoundTrip() {
        let subject = AmountSubject(dishServings: 3, measure: ServingMeasure(unit: .gram, perServing: 920.0 / 3))
        for quantity in AmountLadder.servings where quantity <= 6 {
            let start = ChosenAmount(quantity: quantity, unit: .servings)
            for unit in [AmountUnit.measure(.gram), .wholeDish] {
                let back = start.converted(to: unit, of: subject).converted(to: .servings, of: subject)
                #expect(back == start, "\(quantity) through \(unit)")
            }
        }
        #expect(AmountText.servings(1.001) == "1 serving")
        #expect(AmountText.servings(0.5) == "½ serving")
        #expect(AmountText.servings(1.5) == "1½ servings")
    }

    /// A weight comes only from what the person says the recipe makes, and the whole dish follows the yield
    /// it was cooked at.
    @Test func aRecipesSubjectReadsMakesAndTheCookedYield() {
        var recipe = Self.recipe(servings: 2)
        #expect(AmountSubject(recipe: recipe).units == [.servings, .wholeDish])
        recipe.makes = RecipeYield(quantity: 620, unit: "g")
        let subject = AmountSubject(recipe: recipe, cookedServings: 6)
        #expect(subject.measure == ServingMeasure(unit: .gram, perServing: 310))
        #expect(subject.dishServings == 6)
        #expect(ChosenAmount(quantity: 0.5, unit: .wholeDish).servings(of: subject) == 3)
        recipe.makes = RecipeYield(quantity: 4, unit: "cup")
        #expect(AmountSubject(recipe: recipe).units == [.servings, .wholeDish, .measure(.cup)])
    }

    // MARK: Writing and reading the number

    @Test func amountsAreWrittenAsFractionsAndReadBack() {
        let english = Locale(identifier: "en_US")
        #expect(AmountNumber.display(0.5, locale: english) == "½")
        #expect(AmountNumber.display(1.5, locale: english) == "1½")
        #expect(AmountNumber.display(1.0 / 3, locale: english) == "⅓")
        #expect(AmountNumber.display(0.33, locale: english) == "⅓")
        #expect(AmountNumber.display(3, locale: english) == "3")
        #expect(AmountNumber.display(1.3, locale: english) == "1.3")
        #expect(AmountNumber.display(1.3, locale: Locale(identifier: "es_ES")) == "1,3")
        #expect(AmountNumber.display(.infinity) == "0")
        for (text, value) in [("½", 0.5), ("1½", 1.5), ("1/2", 0.5), ("1 1/2", 1.5), ("0.5", 0.5), ("0,5", 0.5), (" 2 ", 2)] {
            #expect(AmountNumber.parse(text, locale: english) == value, "\(text)")
        }
        // The ambiguous one reads by the locale's own punctuation.
        #expect(AmountNumber.parse("1,240", locale: english) == 1240)
        #expect(AmountNumber.parse("1.240", locale: Locale(identifier: "es_ES")) == 1240)
        for text in ["", "abc", "1/0", "1 2", "-1", "½½", "1.2.3", "999999999999999"] {
            #expect(AmountNumber.parse(text) == nil, "\(text)")
        }
    }

    /// A drawn serving reads back as the same amount, so leaving the field alone changes nothing.
    @Test func everyStopReadsBackAsItself() {
        for quantity in AmountLadder.servings + AmountLadder.quick {
            let read = AmountNumber.parse(AmountNumber.display(quantity, locale: Locale(identifier: "en_US"))) ?? -1
            #expect(AmountLadder.isAt(quantity, read), "\(quantity)")
        }
    }

    // MARK: Products

    @Test func aProductsGramsComeFromItsOwnServing() {
        #expect(ServingLineGrams.read("1 bar (40 g)") == 40)
        #expect(ServingLineGrams.read("2 cookies (30g)") == 30)
        #expect(ServingLineGrams.read("40,5 gramos") == 40.5)
        #expect(ServingLineGrams.read("1 can (355 ml)") == nil)
        #expect(ServingLineGrams.read("1,000 g") == 1000)
        #expect(ServingLineGrams.read("1.000 g") == 1000)
        #expect(ServingLineGrams.read("1 packet (.8 g)") == 0.8)
        #expect(ServingLineGrams.read("0.125 g") == 0.125)
        #expect(ServingLineGrams.read("1 bar (1.4 oz/40 g)") == 40)
        #expect(ServingLineGrams.read("1 glass") == nil)
        #expect(ServingLineGrams.read("") == nil)
        #expect(Self.product(line: "1 bar (40 g)").servingMeasure == ServingMeasure(unit: .gram, perServing: 40))
        #expect(Self.product(line: "1 bar").servingMeasure == nil)
        #expect(Self.product(line: nil).amountSubject.units == [.servings])
        var byGrams = Self.product(line: nil)
        byGrams.servingSize = 68
        byGrams.servingUnit = "g"
        #expect(byGrams.servingMeasure == ServingMeasure(unit: .gram, perServing: 68))
        var bar = Self.product(line: "1 bar (40g)")
        bar.servingUnit = "bar"
        #expect(bar.servingMeasure?.perServing == 40)
        var can = Self.product(line: "1 can (330 g)")
        can.servingUnit = "ml"
        #expect(can.servingMeasure == nil)
        // Two servings declared together are not one serving's weight.
        var two = Self.product(line: "2 bars (80 g)")
        two.servingSize = 2
        #expect(two.servingMeasure == nil)
    }

    /// A scanned label's serving line is kept on the food it is saved as (it was shown and dropped), and a
    /// later save of the same food without one keeps it.
    @Test func aScannedLabelsServingLineIsKept() throws {
        let store = makeTestStore()
        let scan = NutritionLabelResult(servingSize: "1 bar (40 g)", protein: 4, carbs: 24, fat: 9)
        let saved = try #require(store.saveCustomIngredient(BarcodeNotFoundView.manualInput(
            named: "Oat bar", scan: scan, barcode: "", confirmedAlcoholGrams: nil)))
        #expect(saved.servingDescription == "1 bar (40 g)")
        #expect(saved.servingMeasure?.perServing == 40)
        let again = try #require(store.saveCustomIngredient(ManualRecipeIngredientInput(name: "Oat bar", protein: 4, carbs: 24, fat: 9)))
        #expect(again.id == saved.id)
        #expect(again.servingDescription == "1 bar (40 g)")
    }

    // MARK: Logging

    /// Nothing chosen logs exactly what a log always did, and says it was one serving.
    @Test func aLogWithNoAmountIsOneServing() throws {
        let store = makeTestStore()
        let recipe = try Self.bookRecipe(in: store)
        let meal = try #require(store.logRecipe(recipe, mealType: .dinner))
        #expect(meal.macros == store.macroTotals(for: recipe).dividedPerServing(by: 4).macros)
        #expect(meal.loggedAmount?.choice == .oneServing)
        #expect(meal.loggedAmount?.dishServings == 4)
        #expect(AmountText.text(for: meal) == "1 serving")
    }

    @Test func aBookRecipeLogsTheAmountChosen() throws {
        let store = makeTestStore()
        let recipe = try Self.bookRecipe(in: store)
        let one = try #require(store.logRecipe(recipe, mealType: .dinner))
        let half = LoggedAmount(ChosenAmount(quantity: 0.5, unit: .servings), of: AmountSubject(recipe: recipe))
        let meal = try #require(store.logRecipe(recipe, mealType: .dinner, amount: half))
        #expect(meal.loggedAmount == half)
        #expect(meal.componentSnapshots.map(\.quantity) == one.componentSnapshots.map { $0.quantity / 2 })
        #expect(meal.macros.protein == 12)   // 96 g over 4 servings, halved
        let dish = LoggedAmount(ChosenAmount(quantity: 1, unit: .wholeDish), of: AmountSubject(recipe: recipe))
        let whole = try #require(store.logRecipe(recipe, mealType: .dinner, amount: dish))
        #expect(whole.macros.protein == 96)
        #expect(AmountText.text(for: whole) == "the whole dish")
    }

    /// Editing or deleting the recipe changes no meal already logged from it.
    @Test func aLoggedAmountStaysFrozen() throws {
        let store = makeTestStore()
        let recipe = try Self.bookRecipe(in: store)
        let amount = LoggedAmount(ChosenAmount(quantity: 2, unit: .servings), of: AmountSubject(recipe: recipe))
        let logged = try #require(store.logRecipe(recipe, mealType: .dinner, amount: amount))
        store.updateRecipe(recipe, name: "Changed", servings: 1, notes: "", ingredients: [
            ManualRecipeIngredientInput(name: "Tofu", quantity: 1, unit: "serving", protein: 1, carbs: 1, fat: 1)
        ], steps: nil)
        let after = try #require(store.day.meals.first { $0.id == logged.id })
        #expect(after == logged)
    }

    /// A web recipe, and alcohol in it, follow the amount.
    @Test func aWebRecipeLogsTheAmountChosenWithItsAlcohol() {
        let store = makeTestStore()
        let recipe = Self.webRecipe()
        let amount = LoggedAmount(ChosenAmount(quantity: 1.5, unit: .servings), of: AmountSubject(recipe: recipe))
        let meal = store.logSavedRecipe(recipe, mealType: .dinner, amount: amount)
        #expect(meal.macros == Macros(protein: 30, carbs: 60, fat: 15, alcohol: 6))
        #expect(meal.micronutrientSnapshot.fiber == 9)
        #expect(meal.componentSnapshots.isEmpty)
        #expect(meal.loggedAmount == amount)
        #expect(store.logSavedRecipe(recipe, mealType: .dinner).loggedAmount?.choice == .oneServing)
    }

    /// A saved product scales with its amount and still carries no component.
    @Test func aSavedProductLogsTheAmountChosen() {
        let store = makeTestStore()
        let product = Self.product(line: "1 bar (40 g)")
        let grams = LoggedAmount(ChosenAmount(quantity: 60, unit: .measure(.gram)), of: product.amountSubject)
        let meal = store.logWebImportedFoodProduct(product, mealType: .snack, amount: grams)
        #expect(meal.componentSnapshots.isEmpty)
        #expect(meal.macros == Macros(protein: 6, carbs: 36, fat: 14, alcohol: 2, fiber: 5))
        #expect(AmountText.text(for: meal) == "60 g")
        let one = store.logWebImportedFoodProduct(product, mealType: .snack)
        #expect(one.macros == product.macros)
        #expect(one.loggedAmount?.choice == .oneServing)
    }

    @Test func aPickedFoodAndAScanLogTheAmountChosen() throws {
        let store = makeTestStore()
        let product = Self.product(line: "1 bar (40 g)")
        let amount = LoggedAmount(ChosenAmount(quantity: 80, unit: .measure(.gram)), of: product.amountSubject)
        for meal in [store.logCatalogFoodItem(product, mealType: .snack, amount: amount),
                     store.logBarcodeScannedFoodItem(product, mealType: .snack, amount: amount),
                     store.logLabelScannedFoodItem(product, mealType: .snack, amount: amount)] {
            #expect(meal.componentSnapshots.map(\.quantity) == [2])
            #expect(meal.macros.protein == 8)
            #expect(meal.loggedAmount == amount)
        }
        // The count the older callers pass is remembered too.
        #expect(store.logBarcodeScannedFoodItem(product, mealType: .snack, servings: 1.5).loggedAmount?.servings == 1.5)
    }

    /// Log meal's "Your recipe" row logs the amount under it, not the typed count.
    @Test func thePickedRecipeRowLogsItsAmount() throws {
        let store = makeTestStore()
        let recipe = try Self.bookRecipe(in: store)
        let pick = try #require(store.namedRecipePick(for: "2 \(recipe.name)"))
        #expect(pick.servings == 2)
        let typed = try #require(store.recipeResolution(for: pick, type: .dinner)?.meals.first)
        #expect(typed.loggedAmount?.servings == 2)
        let amount = LoggedAmount(ChosenAmount(quantity: 0.5, unit: .wholeDish), of: AmountSubject(recipe: recipe))
        let chosen = try #require(store.recipeResolution(for: pick, type: .dinner, amount: amount)?.meals.first)
        #expect(chosen.loggedAmount == amount)
        #expect(chosen.macros.protein == 48)
    }

    /// Recent, the usuals and the map log the same amount again.
    @Test func loggingAgainRepeatsTheAmount() throws {
        let store = makeTestStore()
        let recipe = try Self.bookRecipe(in: store)
        let amount = LoggedAmount(ChosenAmount(quantity: 1.5, unit: .servings), of: AmountSubject(recipe: recipe))
        let meal = try #require(store.logRecipe(recipe, mealType: .dinner, amount: amount))
        let copy = store.copyMeal(meal, mealType: .lunch)
        #expect(copy.loggedAmount == amount)
        #expect(copy.macros == meal.macros)
    }

    /// A typed meal of several foods has no one amount.
    @Test func aTypedMealHasNoAmount() {
        let store = makeTestStore()
        let meal = store.logHandEnteredMacroMeal(description: "Eggs and toast", mealType: .breakfast,
                                                 macros: Macros(protein: 20, carbs: 20, fat: 10))
        #expect(meal.loggedAmount == nil)
        #expect(AmountText.text(for: meal) == nil)
        #expect(MealAmountBasis.of(meal) == nil)
        // Its retyped macros leave no vitamins behind them, as before; a rename keeps what it has.
        store.updateMealCorrection(mealID: meal.id, name: "Eggs", mealType: .breakfast, macros: Macros(protein: 5, carbs: 5, fat: 5))
        #expect(store.day.meals.first { $0.id == meal.id }?.micronutrientSnapshot == Micronutrients())
    }

    /// Two recipes typed in one meal are one meal of several things, with no one amount.
    @Test func aRecipeInAMixedMealHasNoAmount() async throws {
        let store = makeTestStore()
        let recipe = try Self.bookRecipe(in: store)
        _ = store.addRecipe(name: "Corn bread", servings: 2, notes: "", ingredients: [
            ManualRecipeIngredientInput(name: "Corn meal", quantity: 2, unit: "serving", protein: 4, carbs: 60, fat: 6)
        ])
        let resolution = await store.resolveMeals(from: "\(recipe.name) and corn bread", type: .dinner)
        let meal = try #require(resolution.meals.first)
        #expect(resolution.meals.count == 1)
        #expect(meal.componentSnapshots.count > 1)
        #expect(meal.loggedAmount == nil)
    }

    // MARK: Storage

    /// The amount rides in the meal; a meal without one writes the same bytes as before, and an older or
    /// newer row always reads.
    @Test func theAmountSurvivesStorageAndIsTolerant() throws {
        var meal = Meal(name: "Chili", mealType: .dinner, macros: Macros(protein: 20, carbs: 20, fat: 10),
                        quality: .ok, confidence: "recipe", note: "", source: "manual")
        let without = try JSONEncoder().encode(meal)
        #expect(!String(decoding: without, as: UTF8.self).contains("loggedAmount"))
        #expect(try JSONDecoder().decode(Meal.self, from: without).loggedAmount == nil)

        meal.loggedAmount = LoggedAmount(ChosenAmount(quantity: 310, unit: .measure(.gram)), of: Self.weighed)
        let data = try JSONEncoder().encode(meal)
        let read = try JSONDecoder().decode(Meal.self, from: data)
        #expect(read.loggedAmount == meal.loggedAmount)
        #expect(read.loggedAmount?.choice == ChosenAmount(quantity: 310, unit: .measure(.gram)))
        #expect(read.loggedAmount?.subject == Self.weighed)

        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for broken: Any in ["nonsense", ["quantity": 1], ["quantity": 1, "unit": "serving", "servings": 0],
                            ["quantity": 1, "unit": "serving", "servings": 4000]] {
            json["loggedAmount"] = broken
            let decoded = try JSONDecoder().decode(Meal.self, from: JSONSerialization.data(withJSONObject: json))
            #expect(decoded.loggedAmount == nil)
        }
        // A unit only a newer build knows reads as the same amount in servings, and keeps its token.
        json["loggedAmount"] = ["quantity": 3, "unit": "ladle", "servings": 1.5]
        let newer = try JSONDecoder().decode(Meal.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(newer.loggedAmount?.choice == ChosenAmount(quantity: 1.5, unit: .servings))
        #expect(newer.loggedAmount?.unit == "ladle")
    }

    /// FROZEN: the stored unit tokens.
    @Test func theStoredTokensAreFrozen() {
        #expect(LoggedAmount.servingToken == "serving")
        #expect(LoggedAmount.dishToken == "dish")
        #expect(LoggedAmount(ChosenAmount(quantity: 1, unit: .wholeDish), of: Self.weighed).unit == "dish")
        #expect(LoggedAmount(ChosenAmount(quantity: 10, unit: .measure(.gram)), of: Self.weighed).unit == "g")
    }

    // MARK: The recipe's weight

    /// A dish weighed on the sheet is kept as the recipe's "Makes", in either half of the book, and a
    /// re-import from the page keeps it.
    @Test func aWeighedDishIsKeptWithItsRecipe() throws {
        let store = makeTestStore()
        let book = try Self.bookRecipe(in: store)
        store.keepServingMeasure(try #require(ServingMeasure(unit: .gram, perServing: 310)), of: book)
        #expect(store.recipes.first { $0.id == book.id }?.makes == RecipeYield(quantity: 1240, unit: "g"))

        let web = Self.webRecipe()
        store.addSavedRecipe(web)
        store.keepServingMeasure(try #require(ServingMeasure(unit: .ounce, perServing: 6)), of: web)
        let kept = try #require(store.savedRecipes.first { $0.id == web.id })
        #expect(kept.makes == RecipeYield(quantity: 12, unit: "oz"))
        #expect(kept.webImport == web.webImport)
        let refreshed = RecipeDefinition(
            reimported: ImportedRecipe(sourceURL: try #require(URL(string: "https://example.com/stew")), name: "Stew",
                                       ingredients: ["stew"], summary: "", servings: 2, protein: 20, carbs: 40, fat: 10),
            preserving: kept)
        #expect(refreshed.makes == kept.makes)

        // A copy of the recipe from before it was weighed reads the book's own weight.
        #expect(store.amountSubject(of: web).measure?.unit == .ounce)
        #expect(!store.howMuchQuestion(for: web).asksWeight)
        // A dish of more grams than a Makes holds is kept in kilograms.
        store.keepServingMeasure(try #require(ServingMeasure(unit: .gram, perServing: 1500)), of: book)
        #expect(store.recipes.first { $0.id == book.id }?.makes == RecipeYield(quantity: 6, unit: "kg"))
    }

    // MARK: Adjust

    @Test func adjustScalesAWebRecipeWithEverythingInIt() throws {
        let store = makeTestStore()
        let recipe = Self.webRecipe()
        let meal = store.logSavedRecipe(recipe, mealType: .dinner)
        let basis = try #require(MealAmountBasis.of(meal))
        let half = ChosenAmount(quantity: 0.5, unit: .servings)
        #expect(basis.scale(to: half) == 0.5)
        store.updateMealCorrection(
            mealID: meal.id, name: meal.name, mealType: .dinner, macros: meal.macros.scaled(by: 0.5),
            amount: basis.correction(of: meal, to: half, editedContents: false))
        // Saving the same correction again changes nothing more.
        store.updateMealCorrection(
            mealID: meal.id, name: meal.name, mealType: .dinner, macros: meal.macros.scaled(by: 0.5),
            amount: basis.correction(of: meal, to: half, editedContents: false))
        let after = try #require(store.day.meals.first { $0.id == meal.id })
        #expect(after.macros == Macros(protein: 10, carbs: 20, fat: 5, alcohol: 2))
        #expect(after.calorieSnapshot == after.macros.calories)
        #expect(after.micronutrientSnapshot.fiber == 3)
        #expect(after.loggedAmount?.choice == half)
        // The amount alone rewrites nothing about what the meal was, in the day and in Recent alike.
        #expect(after.confidence == meal.confidence)
        #expect(after.note == meal.note)
        #expect(store.recentMeals.first { $0.id == meal.id } == after)
    }

    /// Saving Adjust on a meal with no components cleared its vitamins and minerals, a rename included.
    @Test func aRenameKeepsAMealsVitaminsAndMinerals() throws {
        let store = makeTestStore()
        let meal = store.logSavedRecipe(Self.webRecipe(), mealType: .dinner)
        store.updateMealCorrection(mealID: meal.id, name: "Stew at Mum's", mealType: .dinner, macros: meal.macros)
        let after = try #require(store.day.meals.first { $0.id == meal.id })
        #expect(after.name == "Stew at Mum's")
        #expect(after.micronutrientSnapshot == meal.micronutrientSnapshot)
        #expect(after.loggedAmount == meal.loggedAmount)
    }

    /// What Adjust offers: the amount of a recipe or product logged whole, multiples for one logged before
    /// amounts were kept, and nothing for a typed meal or a product's single "serving" item.
    @Test func adjustOffersAnAmountForAMealLoggedWhole() throws {
        let store = makeTestStore()
        let recipe = try Self.bookRecipe(in: store)
        var meal = try #require(store.logRecipe(recipe, mealType: .dinner))
        let basis = try #require(MealAmountBasis.of(meal))
        #expect(basis.isRemembered)
        #expect(basis.text(basis.opened) == "1 serving")

        meal.loggedAmount = nil
        let older = try #require(MealAmountBasis.of(meal))
        #expect(!older.isRemembered)
        #expect(older.text(.oneServing) == "As logged")
        #expect(older.text(ChosenAmount(quantity: 1.5, unit: .servings)) == "1½×")
        #expect(older.subject.units == [.servings])

        let product = Self.product(line: nil)
        #expect(MealAmountBasis.of(store.logCatalogFoodItem(product, mealType: .snack)) == nil)
        #expect(MealAmountBasis.of(store.logWebImportedFoodProduct(product, mealType: .snack)) != nil)
    }

    /// The amount moves every item by the same share, keeping an item's own change, and only the amount
    /// having moved is told apart from a change to what the meal was.
    @Test func adjustMovesEveryItemTogether() throws {
        let store = makeTestStore()
        let recipe = try Self.bookRecipe(in: store)
        let meal = try #require(store.logRecipe(recipe, mealType: .dinner))
        let basis = try #require(MealAmountBasis.of(meal))
        let opened = meal.componentSnapshots.map(MealComponentCorrectionInput.init(snapshot:))
        let double = ChosenAmount(quantity: 2, unit: .servings)
        let doubled = basis.items(opened, from: basis.opened, to: double)
        #expect(doubled.map(\.quantity) == opened.map { $0.quantity * 2 })
        #expect(doubled[0].snapshot.macros == meal.componentSnapshots[0].macros.scaled(by: 2))
        #expect(basis.itemsFollow(doubled, of: meal, at: double))
        #expect(!basis.itemsFollow(doubled, of: meal, at: basis.opened))
        #expect(!basis.itemsFollow(Array(doubled.dropLast()), of: meal, at: double))

        var edited = doubled
        edited[1].quantity += 1
        #expect(!basis.itemsFollow(edited, of: meal, at: double))
        // Back to one serving, the item keeps its own change at the same share.
        let back = basis.items(edited, from: double, to: basis.opened)
        #expect(back[0].quantity == opened[0].quantity)
        #expect(abs(back[1].quantity - (opened[1].quantity + 0.5)) < 0.0001)

        #expect(basis.correction(of: meal, to: double, editedContents: false).isOnlyChange)
        #expect(!basis.correction(of: meal, to: double, editedContents: true).isOnlyChange)
        // A unit changed for the same food is still only the amount, and an amount left alone is kept as stored.
        let dish = ChosenAmount(quantity: 0.25, unit: .wholeDish)
        #expect(basis.scale(to: dish) == 1)
        #expect(basis.correction(of: meal, to: dish, editedContents: false).isOnlyChange)
        #expect(basis.correction(of: meal, to: basis.opened, editedContents: false).logged == meal.loggedAmount)
    }

    /// A meal from before amounts were kept scales too, and gains no amount it never had.
    @Test func anOlderMealScalesWithoutGainingAnAmount() throws {
        let store = makeTestStore()
        var meal = store.logSavedRecipe(Self.webRecipe(), mealType: .dinner)
        meal.loggedAmount = nil
        let basis = try #require(MealAmountBasis.of(meal))
        let correction = basis.correction(of: meal, to: ChosenAmount(quantity: 2, unit: .servings), editedContents: false)
        #expect(correction.logged == nil)
        #expect(correction.micronutrients.fiber == 12)
        #expect(correction.isOnlyChange)
    }

    /// A product's one "serving" item is its whole amount, so the amount follows the item.
    @Test func aOneItemProductsAmountFollowsItsItem() throws {
        let store = makeTestStore()
        let meal = store.logCatalogFoodItem(Self.product(line: "1 bar (40 g)"), mealType: .snack)
        var items = meal.componentSnapshots.map(MealComponentCorrectionInput.init(snapshot:))
        #expect(MealAmountBasis.oneItemCorrection(of: meal, items: items)?.logged == meal.loggedAmount)
        items[0].quantity = 2.5
        #expect(MealAmountBasis.oneItemCorrection(of: meal, items: items)?.logged?.servings == 2.5)
        #expect(MealAmountBasis.oneItemCorrection(of: meal, items: [])?.logged == nil)
        #expect(MealAmountBasis.oneItemCorrection(of: meal, items: items + items)?.logged == nil)
    }

    // MARK: The menu

    /// The amount sits above the meals and is never a choice itself, so a menu that is only choices (the
    /// system menu) still lists every meal.
    @Test func aMenuControlIsNotAChoice() {
        @FernletMenuRows func rows() -> [FernletMenuRow] {
            FernletMenuControl { _ in EmptyMenuContent() }
            for mealType in MealType.allCases {
                FernletMenuButton(.init(verbatim: mealType.rawValue)) {}
            }
        }
        // The control, its rule, and one row a meal.
        #expect(rows().count == MealType.allCases.count + 2)
    }

    // MARK: Fixtures

    /// Four servings that make 1,240 g.
    private static var weighed: AmountSubject {
        AmountSubject(dishServings: 4, measure: ServingMeasure(unit: .gram, perServing: 310))
    }

    private static func recipe(servings: Int) -> RecipeDefinition {
        RecipeDefinition(name: "Stew", servings: servings, ingredients: [], notes: "", source: "manual",
                         createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0))
    }

    /// A book recipe of four servings and 96 g of protein.
    private static func bookRecipe(in store: FernletStore) throws -> RecipeDefinition {
        let recipe = store.addRecipe(name: "Sheet pan chicken", servings: 4, notes: "", ingredients: [
            ManualRecipeIngredientInput(name: "Chicken thigh", quantity: 4, unit: "piece", protein: 96, carbs: 0, fat: 40),
            ManualRecipeIngredientInput(name: "Broccoli", quantity: 2, unit: "cup", protein: 0, carbs: 12, fat: 0)
        ])
        return try #require(store.recipes.first { $0.id == recipe.id })
    }

    /// Two servings of 20 / 40 / 10 with 4 g of alcohol and 6 g of fibre each.
    private static func webRecipe() -> RecipeDefinition {
        var recipe = Self.recipe(servings: 2)
        recipe.webImport = RecipeWebImport(
            sourceURLString: "https://example.com/stew", ingredientLines: ["stew"],
            macros: Macros(protein: 20, carbs: 40, fat: 10, alcohol: 4), micronutrients: Micronutrients(fiber: 6))
        return recipe
    }

    /// One bar: 4 / 24 / 9 and 1 g of alcohol.
    private static func product(line: String?) -> FoodItem {
        FoodItem(name: "Oat bar", servingSize: 1, servingUnit: "serving", macros: Macros(protein: 4, carbs: 24, fat: 9, alcohol: 1),
                 micronutrients: Micronutrients(fiber: 3), category: "Snacks", source: .manual, servingDescription: line, tags: [])
    }
}

/// Content for a menu control in a test.
private struct EmptyMenuContent: View {
    var body: some View { EmptyView() }
}
