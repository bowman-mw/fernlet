import FernletDomainModel
import FoodCatalog
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// The review of the products and foods (household step 2e, 2026-12-13), on the app's real store: Rae's phone is a
/// `FernletStore`; Mike and Sam are simulated, and one of them may have an app that writes what an honest one never would.
@MainActor
@Suite(.serialized)
struct HouseholdStoreFoodReviewTests {
    private static let code = PantryFixtures.cerealCode, otherCode = "96385074"

    private func pantry(_ others: [String] = ["mike"]) async throws -> HouseholdStoreFoodsTests.Pantry { try await HouseholdStoreFoodsTests.pantry(others) }

    private func label(_ name: String, barcode: String? = nil, protein: Double = 3) -> ManualRecipeIngredientInput {
        ManualRecipeIngredientInput(name: name, quantity: 1, unit: "serving", protein: protein, carbs: 16, fat: 3, barcode: barcode)
    }

    // MARK: - A barcode just saved

    /// "Scan it again and it'll log in a tap": also where the food is shared and had no barcode. Mike's phone gets it too.
    @Test func aBarcodeSavedOnASharedFoodScansAndGoesUp() async throws {
        let pantry = try await pantry(), app = pantry.app
        let milk = try #require(app.saveCustomIngredient(label("Oat milk"), start: .shared()))
        await pantry.turn()
        #expect(app.foodCatalog.scan(Self.code) == nil)
        let scanned = try #require(app.saveCustomIngredient(label("Oat milk", barcode: Self.code), start: .shared()))
        #expect(scanned.id == milk.id && app.foodCatalog.scan(Self.code)?.food.id == milk.id)
        let other = try #require(app.saveCustomIngredient(label("Oat milk", barcode: Self.otherCode), start: .shared()))
        #expect(other.id != milk.id && app.foodCatalog.scan(Self.otherCode)?.food.id == other.id && app.foodCatalog.scan(Self.code)?.food.id == milk.id)
        await pantry.turn()
        let codes = await pantry.mikes().map(\.food.barcode)
        #expect(Set(codes) == [FoodBarcode.normalized(Self.code), FoodBarcode.normalized(Self.otherCode)] && codes.count == 2)
    }

    /// One only her shared recipe uses, and that is just hers: its barcode goes on it, and it becomes a product of hers.
    @Test func aBarcodeSavedOnAFoodOfASharedRecipeScans() async throws {
        let pantry = try await pantry(), app = pantry.app
        let bread = app.addRecipe(name: "Bread", servings: 1, ingredients: [label("Oat milk")], startsShared: true)
        let milk = try #require(bread.ingredients.first?.foodItemId)
        #expect(app.saveCustomIngredient(label("Oat milk", barcode: Self.code), start: .shared())?.id == milk)
        #expect(app.foodCatalog.scan(Self.code)?.food.id == milk && app.household.foods.entry(milk)?.isShared == true)
    }

    // MARK: - A copy a recipe took

    /// Mike's hand-made salsa is in a recipe of hers. What she adds under its name is hers, and is there; the recipe keeps its
    /// numbers, also when it is opened and saved, and only an edit of its own line changes them.
    @Test func aFoodAddedUnderTheNameOfACopyLeavesTheRecipeAlone() async throws {
        let pantry = try await pantry(), app = pantry.app
        let mikes = PantryFixtures.byHand("Salsa", protein: 1, carbs: 4, fat: 0)
        try await pantry.mikePuts(mikes)
        let picked = ManualRecipeIngredientInput(name: "Salsa", selectedFoodItemId: mikes.id, quantity: 130, unit: "g", protein: 1, carbs: 4)
        let tacos = app.addRecipe(name: "Tacos", servings: 1, ingredients: [picked], startsShared: false)
        let copy = try #require(app.foodItems.first)
        #expect(copy.isHouseholdCopy)
        for (start, code) in [(HouseholdFoodStart.shared(false), nil), (.justMine, nil), (.shared(), Self.code)] as [(HouseholdFoodStart, String?)] {
            let saved = try #require(app.saveCustomIngredient(label("Salsa", barcode: code, protein: 7), start: start))
            #expect(saved.id != copy.id && !saved.isHouseholdCopy && app.household.foods.entry(saved.id) != nil)
            #expect(app.foodCatalog.results(for: "salsa", context: .userTyped).contains { $0.id == saved.id })
            #expect(app.foodItems.first { $0.id == copy.id } == copy)
        }
        // Another recipe with a typed salsa does not take it over either.
        app.addRecipe(name: "Dip", servings: 1, ingredients: [label("Salsa", protein: 9)], startsShared: false)
        #expect(app.foodItems.first { $0.id == copy.id } == copy)
        let rows = app.editorRows(for: tacos, foods: app.foods(of: tacos))
        app.updateRecipe(tacos, name: "Tacos", servings: 1, ingredients: rows, steps: nil)
        #expect(app.recipes.first { $0.id == tacos.id }?.ingredients.map(\.foodItemId) == [copy.id], "opened and saved, it is the same copy")
        #expect(app.macroTotals(for: try #require(app.recipes.first { $0.id == tacos.id })).protein == 1)
        var typed = rows
        typed[0].protein = 2
        app.updateRecipe(tacos, name: "Tacos", servings: 1, ingredients: typed, steps: nil)
        #expect(app.foodItems.first { $0.id == copy.id }?.macros.protein == 2 && app.foodItems.first { $0.id == copy.id }?.isHouseholdCopy == true)
    }

    // MARK: - One id, two people

    /// Sam's changed app puts a food in under the id of Mike's, named to come last. What Rae scans, its tag, its page and the
    /// version she makes of it are Mike's; Sam's has a page of its own.
    @Test func whatIsScannedTaggedAndOpenedIsTheOneSheSees() async throws {
        let pantry = try await pantry(["mike", "sam"]), app = pantry.app
        let cereal = PantryFixtures.scanned("Mike's cereal")
        let mikes = try await pantry.mikePuts(cereal)
        var planted = PantryFixtures.scanned("Zzz cereal", protein: 90)
        planted.id = cereal.id
        let sams = try await pantry.puts("sam", planted, minutesAgo: 5)
        let board = app.household.foods, scan = try #require(app.foodCatalog.scan(Self.code))
        #expect(scan.food.name == "Mike's cereal" && scan.others.isEmpty)
        #expect(board.tag(scan.food.id)?.member == mikes.author && board.entry(scan.food.id)?.key == mikes)
        #expect(app.householdFood(scanned: Self.code) == .theirs(mikes))
        let rows = board.entries(.household)
        #expect(rows.map(\.food.name) == ["Mike's cereal", "Zzz cereal"])
        #expect(rows.map { board.entry($0.address)?.food.name } == ["Mike's cereal", "Zzz cereal"] && rows.map(\.address) == [.theirs(mikes), .theirs(sams)])
        let key = try #require(board.entry(scan.food.id)?.key), version = try #require(app.household.foodActions.versionDraft(key))
        #expect(version.draft.protein == 4 && version.source?.key == mikes, "The label looks different opens what she sees")
    }

    /// Mike's recipe uses a scanned food he never shared as a product; Sam's changed app shares one under its id. My version
    /// takes Mike's numbers, and Sam's product picked from a search is still Sam's.
    @Test func nobodysProductGoesIntoAnotherPersonsRecipe() async throws {
        let pantry = try await pantry(["mike", "sam"]), app = pantry.app
        let oats = PantryFixtures.scanned("Oats", protein: 12)
        let bowl = KitchenFixtures.recipe("Bowl", [oats]), key = try await pantry.puts("mike", bowl, foods: [oats])
        var planted = PantryFixtures.scanned("Zorb oats", protein: 900, barcode: Self.otherCode)
        planted.id = oats.id
        try await pantry.puts("sam", planted)
        #expect(app.foodCatalog.items(ids: [oats.id]).map(\.name) == ["Oats"])
        app.holdHouseholdRecipe(bowl.id)
        let draft = try #require(app.householdVersionDraft(of: key))
        let made = app.addRecipe(name: "My bowl", servings: 1, ingredients: draft.seed.ingredients, steps: draft.seed.steps, startsShared: false, isTheirWords: true)
        app.household.letGoOfRecipe(bowl.id)
        #expect(app.foods(of: made).map(\.macros.protein) == [12] && app.foods(of: made).map(\.name) == ["Oats"])
        let found = try #require(app.foodCatalog.results(for: "zorb oats", context: .userTyped).first), grams = found.exactMacros
        let picked = ManualRecipeIngredientInput(name: found.name, selectedFoodItemId: found.id, quantity: 40, unit: "g", protein: grams.protein, carbs: grams.carbs, fat: grams.fat)
        let other = app.addRecipe(name: "Other", servings: 1, ingredients: [picked], startsShared: false)
        #expect(app.foods(of: other).map(\.name) == ["Zorb oats"], "she picked that one, and it says whose it is")
        // A second recipe that disputes the id makes it nobody's; the one that is open still means its own.
        var fake = KitchenFixtures.recipe("Fake", [planted])
        fake.id = UUID()
        try await pantry.puts("sam", fake, foods: [planted])
        #expect(app.foodCatalog.items(ids: [oats.id]).isEmpty)
        app.holdHouseholdRecipe(bowl.id)
        #expect(app.foodCatalog.items(ids: [oats.id]).map(\.name) == ["Oats"])
    }

    // MARK: - What an act costs, and where recipes are off

    /// Every act of hers, however many saves and notes it comes to, lists the foods once.
    @Test func oneActListsTheFoodsOnce() async throws {
        let pantry = try await pantry(), app = pantry.app, actions = app.household.foodActions
        let desk = try #require(app.householdFoods)
        func listings(_ act: () -> Void) -> Int {
            let before = desk.effort.listings
            act()
            return desk.effort.listings - before
        }
        var milk: FoodItem?
        #expect(listings { milk = app.saveCustomIngredient(label("Oat milk"), start: .shared()) } == 1, "saved for the first time")
        let id = try #require(milk?.id)
        #expect(listings { _ = app.saveCustomIngredient(label("Oat milk", barcode: Self.code), start: .shared()) } == 1, "saved again")
        #expect(listings { actions.setShared(id, false) } == 1 && app.household.foods.entry(id)?.isShared == false, "the switch")
        #expect(listings { actions.putInAll([.scanned]) } == 1 && app.household.foods.entry(id)?.isShared == true, "the put-in screen")
        var draft = try #require(actions.editDraft(id))
        draft.protein = 8
        #expect(listings { _ = actions.save(draft, false) } == 1 && app.household.foods.entry(id)?.food.macros.protein == 8, "the editor and its switch")
        app.addRecipe(name: "Bread", servings: 1, ingredients: [ManualRecipeIngredientInput(name: "Oat milk", selectedFoodItemId: id)])
        #expect(listings { _ = actions.delete(id) } == 1 && app.household.foods.entry(id) == nil, "a deletion with a recipe that uses it")
        #expect(app.household.foodActsUnderWay == 0)
    }

    /// Put in more is there for products when recipes are switched off on this device, with no recipe on it, and gone with both.
    @Test func putInMoreIsThereForProductsAlone() async throws {
        let pantry = try await pantry(), app = pantry.app
        app.setBookForTesting(foodItems: [PantryFixtures.scanned("Cereal")])
        app.addRecipe(name: "Bread", servings: 1, ingredients: [label("Flour")], startsShared: false)
        #expect(app.household.offersPutInMore)
        #expect(await app.household.actions.setPart(.recipes, false))
        await pantry.turn()
        #expect(!app.household.recipes.isOn && app.household.offersPutInMore)
        #expect(app.household.recipeActions.listing().putIn.isEmpty && app.household.foods.countsToPutIn[.scanned] == 1)
        app.household.foodActions.putInAll([.scanned])
        await pantry.turn()
        #expect(await pantry.mikesNames() == ["Cereal"])
        #expect(await app.household.actions.setPart(.products, false))
        await pantry.turn()
        #expect(!app.household.offersPutInMore)
        #expect(!HouseholdState().offersPutInMore, "and with no household")
    }

    /// Someone with products and no recipe is asked what to put in after joining; with nothing of their own, or with products
    /// switched off here, they are not.
    @Test func joiningWithProductsAloneAsksWhatToPutIn() async throws {
        let pantry = try await pantry(), app = pantry.app
        app.setBookForTesting(recipes: [], foodItems: [])
        await pantry.turn()
        #expect(!app.household.hasSomethingToPutIn, "nothing to put in")
        app.setBookForTesting(foodItems: [PantryFixtures.scanned("Cereal")])
        #expect(app.household.recipeActions.listing().putIn.isEmpty && app.household.hasSomethingToPutIn)
        #expect(await app.household.actions.setPart(.products, false))
        await pantry.turn()
        #expect(!app.household.hasSomethingToPutIn, "products are off here")
        #expect(!HouseholdState().hasSomethingToPutIn, "and with no household")
    }

    /// With no recipe to put in, the sheet after joining names none, and says how products start: shared, always.
    @Test func thePutInSheetNamesRecipesOnlyWhereThereAreSome() {
        typealias Sheet = HouseholdPutInSheet
        #expect(Sheet.heading(.afterJoining(sharing: .basics), hasRecipes: true).key == "household.recipes.putIn.title")
        #expect(Sheet.heading(.afterJoining(sharing: .basics), hasRecipes: false).key == "household.recipes.joined.choose")
        #expect(Sheet.heading(.more, hasRecipes: false).key == "household.recipes.putMore.title")
        #expect(Sheet.foodsHeading(hasRecipes: true).key == HouseholdFoodCopy.also.key)
        #expect(Sheet.foodsHeading(hasRecipes: false).key == "household.page.parts.products")
        #expect(Sheet.askedOnce(.basics, hasRecipes: true).key == "household.recipes.putIn.askedOnce.basics")
        #expect(Sheet.askedOnce(.basics, hasRecipes: false).key == "household.recipes.putIn.askedOnce")
        #expect(Sheet.askedOnce(.mostMeals, hasRecipes: true).key == "household.recipes.putIn.askedOnce")
    }

    /// One food's page says it in the singular where a language tells them apart.
    @Test func onePageOfAFoodMadeByHandIsSingularInSpanish() {
        for language in ["es", "es-MX"] {
            var one = HouseholdFoodCopy.madeByHandOne, several = HouseholdFoodCopy.madeByHand
            (one.locale, several.locale) = (Locale(identifier: language), Locale(identifier: language))
            #expect(String(localized: one) == "Hecho a mano" && String(localized: several) == "Hechos a mano")
        }
    }
}
