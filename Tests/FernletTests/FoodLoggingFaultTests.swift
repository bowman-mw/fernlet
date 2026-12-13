// FoodLoggingFaultTests.swift
// FernletTests
//
// Four food-logging faults found by code reading on 2026-12-03, each reproduced on 5da617fd before it was
// fixed:
//  1. Undo (and a removed meal) left the meal in Recent and among the usuals.
//  2. The editor "Make a recipe for it" opens showed "Log & save": a meal logged with no strip, no Undo.
//     The owner's pick: Save recipe alone.
//  3. Home's "Haven't had these in a while" guessed a meal's numbers from its name. The owner's pick:
//     "Recipe first, else last time".
//  4. A remembered web product logged one label serving whatever count was typed.
//
// And the leftovers of that round (2026-12-03, the owner's "Yes, fix them"), each reproduced on 9eefafea:
//  5. A weight or volume typed for a remembered product ("200 g trail mix from costco") logged one serving.
//  6. A product's first import dropped the typed amount: its name alone went into Log meal's field.
//  7. "Log & save" inside an import of several recipes raised its toast behind the next editor
//     (`MealLogToastRoutingTests` holds the held logs' own tests).

import Foundation
import Testing
import FernletDomainModel
import FernletScoring
@testable import Fernlet

@MainActor
@Suite struct FoodLoggingFaultTests {
    private let now = Date(timeIntervalSince1970: 1_779_664_800)
    private let pastDay = "2020-01-01"

    /// A recipe of one 100 g line, with exactly the macros given.
    private func recipe(_ name: String, protein: Int, carbs: Int, fat: Int, in store: FernletStore) -> RecipeDefinition {
        store.addRecipe(name: name, servings: 1, notes: "", ingredients: [line(protein: protein, carbs: carbs, fat: fat)], steps: [])
    }

    private func line(protein: Int, carbs: Int, fat: Int) -> ManualRecipeIngredientInput {
        ManualRecipeIngredientInput(name: "Filling \(protein)-\(carbs)-\(fat)", quantity: 100, unit: "g",
                                    protein: Double(protein), carbs: Double(carbs), fat: Double(fat))
    }

    private func meal(_ name: String, at seconds: TimeInterval = 0, macros: Macros = Macros(protein: 10, carbs: 20, fat: 5)) -> Meal {
        Meal(name: name, mealType: .dinner, macros: macros, quality: .ok, confidence: "test", note: "Kept note",
             source: MealLogSource.manual, loggedAt: now.addingTimeInterval(seconds))
    }

    private func region(_ path: String, from start: String, to end: String) throws -> Substring {
        let source = try RepoRoot.source(path)
        let lower = try #require(source.range(of: start), "\(path): \(start)")
        let upper = try #require(source.range(of: end, range: lower.upperBound..<source.endIndex), "\(path): \(end)")
        return source[lower.lowerBound..<upper.upperBound]
    }

    // MARK: 1. Undo

    /// Undo of a log to today takes that log out of Recent, and leaves an earlier log of the same meal.
    @Test func undoTakesTodaysMealOutOfRecent() throws {
        let store = makeTestStore(date: now)
        let lasagna = recipe("Grandma's Lasagna", protein: 26, carbs: 7, fat: 15, in: store)
        let kept = try #require(store.logRecipe(lasagna, mealType: .dinner))
        let undone = try #require(store.logRecipe(lasagna, mealType: .dinner))
        #expect(store.deleteMeal(undone, loggedTo: store.todayKey))
        #expect(store.recentMeals.map(\.id) == [kept.id])
        #expect(store.day.meals.map(\.id) == [kept.id])
    }

    /// The same for a cook that began before midnight, undone from the day it went to.
    @Test func undoTakesAPastDaysMealOutOfRecent() throws {
        let store = makeTestStore(date: now)
        let lasagna = recipe("Grandma's Lasagna", protein: 26, carbs: 7, fat: 15, in: store)
        let kept = try #require(store.logRecipe(lasagna, mealType: .lunch))
        let undone = try #require(store.logRecipe(lasagna, mealType: .dinner, date: pastDay))
        #expect(store.deleteMeal(undone, loggedTo: pastDay))
        #expect(store.recentMeals.map(\.id) == [kept.id])
    }

    /// One log and one undone log are one log: not a usual, nor a food the search ranks by.
    @Test func anUndoneLogIsNotAUsual() throws {
        let store = makeTestStore(date: now)
        let lasagna = recipe("Grandma's Lasagna", protein: 26, carbs: 7, fat: 15, in: store)
        _ = try #require(store.logRecipe(lasagna, mealType: .dinner))
        let undone = try #require(store.logRecipe(lasagna, mealType: .dinner))
        let suite = "test.foodLoggingFaults.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(store.mealUsualsBoard(defaults: defaults).usuals(for: .dinner).count == 1, "precondition: two logs are a usual")
        #expect(store.deleteMeal(undone, loggedTo: store.todayKey))
        #expect(store.mealUsualsBoard(defaults: defaults).usuals(for: .dinner).isEmpty)
        let foodID = try #require(undone.componentSnapshots.first?.foodItemId)
        let once = FoodSearchHistory.from(recentMeals: store.recentMeals).weight(for: foodID, now: now)
        #expect(once < FoodSearchHistory.from(recentMeals: store.recentMeals + [undone]).weight(for: foodID, now: now))
    }

    /// A removed meal that Recent no longer holds changes nothing there.
    @Test func removingAMealRecentNoLongerHoldsIsFine() {
        let store = makeTestStore(date: now)
        let eaten = store.addMeal(from: "oatmeal")
        let other = meal("Toast")
        store.recentMeals = [other]
        store.deleteMeal(eaten)
        #expect(store.recentMeals.map(\.id) == [other.id])
        #expect(store.day.meals.isEmpty)
    }

    // MARK: 2. "Make a recipe for it"

    /// The editor "Make a recipe for it" opens is the `newRecipe` one, and that one has no "Log & save".
    @Test func makeARecipeForItOnlySaves() throws {
        let food = try RepoRoot.source("App/Fernlet/FoodView.swift")
        #expect(food.contains("RecipeSheet(store: store, newRecipe: NewRecipeSeed(row: row),"))
        #expect(food.contains("self.offersLogAndSave = newRecipe == nil"))
        let buttons = try region("App/Fernlet/FoodView.swift", from: "private func createButtons(canSave: Bool)", to: "\n    }\n")
        let gate = try #require(buttons.range(of: "if offersLogAndSave {"))
        let logging = try #require(buttons.range(of: "store.logRecipe(recipe)"))
        #expect(gate.upperBound < logging.lowerBound, "\"Log & save\" logs outside its gate")
        #expect(buttons.contains("ActionPillButtonStyle(offersLogAndSave ? .secondary : .primary)"),
                "Save recipe alone is the editor's main action")
    }

    // MARK: 3. "Haven't had these in a while"

    /// A saved recipe's name logs a serving of the recipe as it is now: an edit since the last log counts.
    @Test func aChipLogsTheSavedRecipeAsItIsNow() throws {
        let store = makeTestStore(date: now)
        let lasagna = recipe("Grandma's Lasagna", protein: 26, carbs: 7, fat: 15, in: store)
        let last = try #require(store.logRecipe(lasagna, mealType: .lunch))
        store.updateRecipe(lasagna, name: lasagna.name, servings: 1, ingredients: [line(protein: 30, carbs: 40, fat: 12)], steps: [])
        let again = store.logForgottenFavorite(last)
        #expect(again.macros == Macros(protein: 30, carbs: 40, fat: 12))
        #expect(again.mealSource == .recipe && again.confidence == MealConfidence.recipe.token)
        #expect(again.loggedAmount?.choice == .oneServing)
        #expect(again.mealType == MealParser.classifyMealType(lasagna.name), "filed by the time now, as before")
        #expect(store.day.meals.map(\.id) == [last.id, again.id])
        #expect(store.day.meals.first?.macros == Macros(protein: 26, carbs: 7, fat: 15), "the earlier log keeps its numbers")
    }

    /// A recipe saved from the web logs as the recipe book logs it.
    @Test func aChipLogsAWebRecipe() {
        let store = makeTestStore(date: now)
        var web = RecipeDefinition(name: "Beef Ragu", servings: 2, ingredients: [], source: "example.com", createdAt: now, updatedAt: now)
        web.webImport = RecipeWebImport(sourceURLString: "https://example.com/ragu", ingredientLines: ["1 lb beef"],
                                        macros: Macros(protein: 41, carbs: 12, fat: 9))
        store.addSavedRecipe(web)
        let again = store.logForgottenFavorite(meal("Beef Ragu"))
        #expect(again.macros == Macros(protein: 41, carbs: 12, fat: 9))
        #expect(again.source == MealLogSource.webImport && again.mealSource == .recipe)
    }

    /// Any other meal is copied as last logged: its numbers (alcohol among them) and its foods, with a new
    /// identity, today's time and no note.
    @Test func aChipCopiesAnyOtherMealAsLastLogged() {
        let store = makeTestStore(date: now)
        var last = meal("Steak and red wine", macros: Macros(protein: 50, carbs: 4, fat: 30, alcohol: 15))
        last.componentSnapshots = [MealComponentSnapshot(
            name: "Steak", quantity: 2, unit: "serving", macros: Macros(protein: 50, carbs: 0, fat: 30),
            micronutrients: Micronutrients(iron: 5))]
        last.micronutrientSnapshot = Micronutrients(iron: 5)
        last.loggedAmount = LoggedAmount(ChosenAmount(quantity: 1.5, unit: .servings), of: AmountSubject(dishServings: 4, measure: nil))
        let again = store.logForgottenFavorite(last)
        #expect(again.macros == last.macros && again.macroSnapshot == last.macroSnapshot)
        #expect(again.macros.alcohol == 15)
        #expect(again.componentSnapshots == last.componentSnapshots)
        #expect(again.micronutrientSnapshot == last.micronutrientSnapshot && again.loggedAmount == last.loggedAmount)
        #expect(again.id != last.id && again.note.isEmpty && again.confidence == MealConfidence.repeated.token)
        #expect(store.day.meals.map(\.id) == [again.id])
    }

    /// Part of a recipe's name, a name with an amount, two recipes of one name, and a recipe with nothing
    /// in it are not "the recipe": the meal is copied as last logged.
    @Test func aChipCopiesWhenNoOneRecipeIsNamedInFull() {
        let store = makeTestStore(date: now)
        _ = recipe("Chicken Tikka Masala", protein: 33, carbs: 11, fat: 9, in: store)
        _ = recipe("Chili", protein: 22, carbs: 18, fat: 8, in: store)
        _ = recipe("Soup", protein: 5, carbs: 6, fat: 7, in: store)
        _ = recipe("Soup", protein: 8, carbs: 9, fat: 10, in: store)
        _ = store.addRecipe(name: "Empty Pie", servings: 1, notes: "", ingredients: [], steps: [])
        for name in ["Chicken Tikka", "2 chili", "Soup", "Empty Pie"] {
            let last = meal(name)
            let again = store.logForgottenFavorite(last)
            #expect(again.macros == last.macros, "\(name)")
            #expect(again.confidence == MealConfidence.repeated.token, "\(name)")
        }
    }

    /// The chips: two logs or more, not among the latest seven, most-logged first, three at most, and the
    /// newest log of each.
    @Test func theChipsAreTheNewestLogsOfTheForgottenFavorites() {
        let lately = (0..<7).map { meal("Lately \($0)", at: Double(1_000 - $0)) }
        let older = [
            meal("Ramen", at: 90), meal("Stew", at: 80), meal("Ramen", at: 70), meal("Stew", at: 60), meal("Stew", at: 50),
            meal("Curry", at: 40), meal("Curry", at: 30), meal("Tacos", at: 20), meal("Tacos", at: 10), meal("Once", at: 5),
            meal("lately 3", at: 4), meal("lately 3", at: 3)
        ]
        let chips = ForgottenFavorites.meals(from: lately + older)
        #expect(chips.map(\.name) == ["Stew", "Ramen", "Curry"])
        #expect(chips.map(\.loggedAt) == [80, 90, 40].map { now.addingTimeInterval($0) })
        #expect(ForgottenFavorites.meals(from: [meal("Ramen"), meal("Ramen")]).isEmpty, "too few meals to have forgotten any")
    }

    /// The card logs through the store's rule and never from the name's words.
    @Test func theCardNeverGuessesFromTheName() throws {
        let cards = try RepoRoot.source("App/Fernlet/AmbientCards.swift")
        #expect(cards.contains("store.logForgottenFavorite(favorite)"))
        #expect(!cards.contains("addMeal("))
    }

    // MARK: 4. A remembered web product

    private func product(_ name: String, label: String?, query: String? = nil,
                         macros: Macros = Macros(protein: 6, carbs: 16, fat: 15)) -> ImportedFoodProduct {
        ImportedFoodProduct(sourceURL: URL(fileURLWithPath: "/product"), name: name, brand: nil, servingSize: label ?? "",
                            macros: macros, micronutrients: Micronutrients(fiber: 7), lookupQuery: query)
    }

    /// A saved web product with the label serving `label`.
    private func labelled(_ name: String, _ label: String?) -> FoodItem {
        FoodItem(name: name, brandSource: nil, servingSize: 1, servingUnit: RecipeUnit.serving.rawValue,
                 macros: Macros(protein: 1, carbs: 1, fat: 1), micronutrients: Micronutrients(),
                 category: "web product", source: .aiResolved, servingDescription: label, tags: [])
    }

    /// The servings the typed text asks for, or nil for one.
    private func servings(_ text: String, of name: String = "Dark Chocolate Nuts", label: String?) -> Double? {
        WebProductServings.typed(in: text, of: labelled(name, label))?.servings
    }

    /// The path is reachable: a brand text whose remembered product shares fewer than two words with it
    /// passes the gate, and the typed count is logged as the product's amount, with the alcohol scaled too.
    /// The meal remembers the amount and, like every saved product, has no component.
    @Test func aRememberedProductLogsTheTypedCount() throws {
        let store = makeTestStore(date: now)
        let typed = "2 kind bars from costco"
        _ = store.saveWebImportedFoodProduct(product("KIND Dark Chocolate Nuts & Sea Salt", label: "1 bar (40 g)", query: typed,
                                                     macros: Macros(protein: 6, carbs: 16, fat: 15, alcohol: 3)))
        #expect(FoodProductWebSearch.shouldSearch(for: typed, foodItems: store.foodItems))
        let cached = try #require(store.cachedWebImportedFoodProduct(for: typed))
        let amount = try #require(WebProductServings.typed(in: typed, of: cached))
        #expect(amount.choice == ChosenAmount(quantity: 2, unit: .servings))
        let logged = store.logWebImportedFoodProduct(cached, mealType: .snack, amount: amount)
        #expect(logged.macros == Macros(protein: 12, carbs: 32, fat: 30, alcohol: 6))
        #expect(logged.micronutrientSnapshot.fiber == 14)
        #expect(logged.loggedAmount == amount && logged.componentSnapshots.isEmpty)
        #expect(logged.source == MealLogSource.webImport && logged.confidence == MealConfidence.savedProduct.token)
        #expect(store.day.meals.last?.id == logged.id)
    }

    /// Where the gate stops the text, it never reached this path: no brand word, or a product whose own
    /// name shares two words with the text (the resolver reads both, count included).
    @Test func theGateKeepsOrdinaryTextsOffThisPath() {
        let store = makeTestStore(date: now)
        _ = store.saveWebImportedFoodProduct(product("Oat Bars", label: "1 bar (40 g)", query: "2 oat bars from costco"))
        #expect(!FoodProductWebSearch.shouldSearch(for: "2 oat bars", foodItems: store.foodItems))
        #expect(!FoodProductWebSearch.shouldSearch(for: "2 oat bars from costco", foodItems: store.foodItems))
    }

    /// With no count the log is as it was: one label serving and no component.
    @Test func withNoCountARememberedProductLogsOneServing() throws {
        let store = makeTestStore(date: now)
        let saved = store.saveWebImportedFoodProduct(product("KIND Dark Chocolate Nuts", label: "1 bar (40 g)"))
        let amount = WebProductServings.typed(in: "kind bar from costco", of: saved)
        #expect(amount == nil)
        let logged = store.logWebImportedFoodProduct(saved, mealType: .snack, amount: amount)
        #expect(logged.macros == saved.macros)
        #expect(logged.loggedAmount?.choice == .oneServing && logged.componentSnapshots.isEmpty)
    }

    @Test(arguments: [
        ("2 kind bars from costco", "1 bar (40 g)", 2.0), ("two kind bars from costco", "1 bar (40 g)", 2),
        ("half a kind bar from costco", "1 bar (40 g)", 0.5), ("1.5 kind bars from costco", "1 bar", 1.5),
        ("3 chicken melts from costco", "1 sandwich (142 g)", 3), ("2 lattes from starbucks", "12 fl oz (355 ml)", 2),
        ("2 granolas from costco", "2/3 cup (60 g)", 2), ("2 kind bars from costco", "40 g", 2),
        ("6 cookies from target", "2 cookies (30 g)", 3), ("30 chips from target", "about 15 chips (28 g)", 2),
        ("6 nuggets from aldi", "4 pieces (85 g)", 1.5), ("2 slices of pizza from costco", "1 slice (120 g)", 2),
        ("2 servings of cookies from target", "2 cookies (30 g)", 2), ("2 kind bars from costco", "1 serving", 2)
    ])
    func aCountIsReadAsLabelServings(text: String, label: String, expected: Double) {
        #expect(servings(text, label: label) == expected, "\(text) / \(label)")
    }

    /// Nothing typed, an amount the label does not measure, a number in a name, and a label that counts
    /// something else are one serving, as before.
    @Test(arguments: [
        ("kind bars from costco", "1 bar (40 g)"), ("a kind bar from costco", "1 bar (40 g)"), ("1 kind bar from costco", "1 bar"),
        ("200 g trail mix from costco", "1 bag"), ("2 cups granola from costco", "40 g"), ("200 g", "30 g"),
        ("12 fl oz latte from starbucks", "12 fl oz"), ("7 layer dip from costco", "2 tbsp (30 g)"),
        ("2 cups coffee from starbucks", "16 fl oz (473 ml)"), ("2 glasses wine from costco", "5 fl oz (147 ml)"),
        ("20g protein bar from costco", "1 bar (60 g)"), ("200 mg caffeine drink from target", "1 can (8 g)"),
        ("10 calorie jello from target", "1 cup (98 g)"), ("2 lb bag of trail mix from costco", "30 g"),
        ("2 cookies from target", "2 cookies (30 g)"), ("6 nuggets from aldi", "4 strips (85 g)"),
        ("2 slices of pizza from costco", "1/4 pizza (120 g)"), ("2 bars from costco", "28 GRM"),
        ("400 kind bars from costco", "1 bar"), ("", "1 bar"), ("2", "1 bar")
    ])
    func anythingElseIsOneServing(text: String, label: String) {
        #expect(servings(text, label: label) == nil, "\(text) / \(label)")
    }

    /// A weight is kept in grams when the label says what a serving weighs.
    @Test(arguments: [
        ("200 g trail mix from costco", "30 g", 200.0), ("200g trail mix from costco", "1/4 cup (30 g)", 200),
        ("200 grams of trail mix from costco", "30g", 200), ("0.2 kg trail mix from costco", "30 g", 200),
        ("7 oz trail mix from costco", "1 oz (28 g)", 198), ("half a pound of turkey from costco", "2 oz (56 g)", 227),
        ("30 g trail mix from costco", "30 g", 30), ("15 g trail mix from costco", "30 g", 15)
    ])
    func aWeightIsKeptInGrams(text: String, label: String, grams: Double) throws {
        let food = labelled("Dark Chocolate Nuts", label)
        let amount = try #require(WebProductServings.typed(in: text, of: food), "\(text) / \(label)")
        #expect(amount.choice == ChosenAmount(quantity: grams, unit: .measure(.gram)), "\(text) / \(label)")
        let perServing = try #require(food.servingMeasure?.perServing)
        #expect(abs(amount.servings - grams / perServing) < 0.0001)
    }

    /// A volume is the label's own volume divided out, its fractions read whole.
    @Test(arguments: [
        ("2 cups granola from costco", "2/3 cup (60 g)", 3.0), ("1 cup granola from costco", "1/3 cup (30 g)", 3),
        ("1/3 cup granola from costco", "2/3 cup", 0.5), ("2 cups granola from costco", "\u{2154} cup (60 g)", 3),
        ("3 cups soup from aldi", "1 1/2 cups (360 g)", 2), ("24 fl oz latte from starbucks", "12 fl oz (355 ml)", 2),
        ("1 liter cola from target", "1 bottle (500 ml)", 2), ("6 tbsp hummus from aldi", "2 tbsp (28g)", 3)
    ])
    func aVolumeIsReadAsLabelServings(text: String, label: String, expected: Double) {
        #expect(servings(text, label: label) == expected, "\(text) / \(label)")
    }

    /// The whole path: 200 g of a product whose serving is 40 g logs five of it, and the meal says 200 g.
    @Test func aRememberedProductLogsTheTypedWeight() throws {
        let store = makeTestStore(date: now)
        let typed = "200 g kind clusters from costco"
        _ = store.saveWebImportedFoodProduct(product("Dark Chocolate Nuts", label: "1 pouch (40 g)", query: typed,
                                                     macros: Macros(protein: 6, carbs: 16, fat: 15, alcohol: 1)))
        #expect(FoodProductWebSearch.shouldSearch(for: typed, foodItems: store.foodItems))
        let cached = try #require(store.cachedWebImportedFoodProduct(for: typed))
        let logged = store.logWebImportedFoodProduct(cached, mealType: .snack, amount: WebProductServings.typed(in: typed, of: cached))
        #expect(logged.macros == Macros(protein: 30, carbs: 80, fat: 75, alcohol: 5))
        #expect(logged.loggedAmount?.quantity == 200 && logged.loggedAmount?.unit == RecipeUnit.gram.rawValue)
    }

    @Test func aNumberInTheProductsOwnNameIsNotACount() {
        #expect(servings("3 musketeers from target", of: "3 Musketeers Fun Size", label: "2 bars (30 g)") == nil)
        #expect(servings("6 piece nuggets from wendys", of: "Chicken Nuggets, 6 Piece", label: "1 order") == nil)
        #expect(servings("5 hour energy from target", of: "5-hour ENERGY Shot", label: "1 bottle") == nil)
        #expect(servings("2 musketeers from target", of: "3 Musketeers Fun Size", label: "1 bar") == 2)
        #expect(servings("2 kind bars from costco", label: nil) == 2)
    }

    /// Log meal hands the typed count to the log.
    @Test func logMealPassesTheTypedCount() throws {
        let save = try region("App/Fernlet/FoodView.swift", from: "private func saveTapped() {", to: "\n    }\n")
        #expect(save.contains("WebProductServings.typed(in: mealDescription, of: cachedProduct)"))
        #expect(save.contains("date: dateKey, amount: amount)"))
    }

    // MARK: 6. A product's first import

    /// Both ways back from the Import screen pick the saved product in the amount typed for it, so Save logs
    /// that product and that amount; the name alone used to go into the field, to be resolved again.
    @Test func theFirstImportKeepsTheTypedAmount() throws {
        let flow = try region("App/Fernlet/FoodView.swift", from: "@ViewBuilder private func flowDestination(", to: "@ViewBuilder private func captureDestination(")
        #expect(flow.contains("pickSavedProduct(product, typed: lookup)"), "Import")
        #expect(flow.contains("pickSavedProduct(product, typed: query)"), "a typed product's own search")
        #expect(!flow.contains("description = product.name"))
        #expect(flow.contains("selectCatalogFood(product, amount: WebProductServings.typed(in: typed, of: product)?.choice ?? .oneServing)"))
        let pick = try region("App/Fernlet/FoodView.swift", from: "private func selectCatalogFood(", to: "\n    }\n")
        #expect(pick.contains("pickChoice = amount"))
        let page = try region("App/Fernlet/FoodView.swift", from: "private struct FoodProductPageImportView: View {", to: "\n}\n")
        #expect(page.contains("onSaved(cachedProduct, lookupText)"), "a product already saved comes back as its own food")
        #expect(page.contains("onSaved(store.saveWebImportedFoodProduct(product, start: start), "))
    }

    /// What Save then logs: the picked product in that amount, whether its serving is counted or weighed.
    @Test(arguments: [("2 kind bars from costco", 2.0), ("100 g kind bars from costco", 2.5), ("kind bars from costco", 1)])
    func theFirstImportsPickLogsTheAmount(typed: String, servings: Double) throws {
        let store = makeTestStore(date: now)
        let saved = store.saveWebImportedFoodProduct(product("KIND Dark Chocolate Nuts & Sea Salt", label: "1 bar (40 g)", query: typed,
                                                             macros: Macros(protein: 6, carbs: 16, fat: 14, alcohol: 2)))
        let choice = WebProductServings.typed(in: typed, of: saved)?.choice ?? .oneServing
        let logged = store.logCatalogFoodItem(saved, mealType: .snack, amount: LoggedAmount(choice, of: saved.amountSubject))
        #expect(logged.macros == saved.scaledMacros(by: servings))
        #expect(logged.macros.alcohol == Int((2 * servings).rounded()))
        #expect(logged.loggedAmount?.servings == servings)
        #expect(logged.componentSnapshots.map(\.foodItemId) == [saved.id], "the product itself, not its name read again")
    }

    /// Log meal's recipe editor destination was never pushed, and had no toast route.
    @Test func logMealHasNoUnreachableRecipeEditor() throws {
        #expect(!(try RepoRoot.source("App/Fernlet/FoodView.swift")).contains("case recipeSearch"))
    }
}
