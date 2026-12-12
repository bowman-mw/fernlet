import DiaryStore
import FernletDomainModel
import FoodCatalog
import Foundation
import Testing
import UIKit
@testable import Fernlet
@testable import FernletHousehold

/// The third review's findings (household step 2d, 2026-12-12), each on the app's real store with another member's device beside it.
@MainActor
@Suite(.serialized)
struct HouseholdThirdReviewTests {
    private struct Kitchen {
        let house: SimHouse
        let app: FernletStore
        let runtime: HouseholdRuntime
        func turn(_ rounds: Int = 2) async {
            for _ in 0 ..< rounds {
                await runtime.refresher.pulledDown(); await runtime.recipes?.settled()
                _ = await runtime.session.send(now: Date())
                await house.refresh(["mike"])
            }
            await runtime.refresher.pulledDown(); await runtime.recipes?.settled()
        }
        func mikes(_ id: UUID) async -> HouseholdSharedRecipe? {
            HouseholdRecipeShelf(await house.phone("mike").session.replica, now: Date()).recipes.values.first { $0.recipeID == id }
        }
        func mikePuts(_ recipe: RecipeDefinition, _ foods: [FoodItem], blocks: [RecipeDefinition] = []) async throws {
            var body = HouseholdRecipeBody()
            try body.take(HouseholdRecipeContent(recipe: recipe, foods: foods, blocks: blocks), at: Date())
            let bytes = try body.encoded()
            try await house.phone("mike").session.put(.recipe, item: HouseholdItemID(uuid: recipe.id), body: bytes, photo: HouseholdPhotoEdit.none, now: Date())
            await house.refresh(["mike"]); await turn()
        }
        func mikeTakesOut(_ id: UUID) async throws {
            try await house.phone("mike").session.remove(.recipe, item: HouseholdItemID(uuid: id), now: Date())
            await house.refresh(["mike"]); await turn()
        }
    }

    private func kitchen() async throws -> Kitchen {
        let house = SimHouse()
        await house.advance(Date().timeIntervalSince(await house.now))
        try await house.foundHousehold(["mike", "rae"])
        try await house.phone("mike").session.edit {
            try $0.putJoint(.sharingSetting, item: HouseholdRowReading.sharingItem, body: HouseholdRowReading.body(for: .mostMeals), now: Date())
        }
        await house.refreshAll(rounds: 2)
        let rae = await house.phone("rae")
        let app = HouseholdAppRig.store(identity: rae.identity, cloud: house.cloud, client: "rae-app", member: rae.member)
        let runtime = try await HouseholdAppRig.open("rae", of: house, in: app)
        let kitchen = Kitchen(house: house, app: app, runtime: runtime)
        await kitchen.turn()
        return kitchen
    }

    private func row(_ name: String, _ grams: Double, _ protein: Double) -> ManualRecipeIngredientInput {
        ManualRecipeIngredientInput(name: name, quantity: grams, unit: "g", protein: protein, carbs: 0, fat: 0)
    }

    private func product(_ name: String, protein: Int) -> FoodItem {
        FoodItem(name: name, brandSource: "Brand", servingSize: 100, servingUnit: "g", macros: Macros(protein: protein, carbs: 0, fat: 0),
                 micronutrients: Micronutrients(), category: "scanned", source: .openFoodFacts, dataType: .branded, tags: [], barcode: "00000000000017")
    }

    // A. NO HOUSEHOLD, as shipped: a swap in a recipe a friend sent.
    @Test func switchedOffASwapInAFriendsRecipeIsAsOnMain() throws {
        let app = makeTestStore()
        let made = app.addRecipe(name: "Friend's soup", servings: 1, ingredients: [row("Leek", 100, 2)])
        var friends = made
        friends.source = "imported"
        app.diary.rewriteRecipes([friends])
        let fork = try #require(RecipeSubstitution.fork(source: friends, replacing: friends.ingredients[0].id,
                                                        with: RecipeIngredient(foodItemId: friends.ingredients[0].foodItemId, quantity: 90, unit: "g")))
        #expect(fork.source == "imported")
        app.addForkedRecipe(fork)
        let held = try #require(app.recipes.first { $0.id == fork.id })
        #expect(held.source == "imported", "on main the fork keeps its source; here it is '\(held.source)'")
        let food = try #require(app.foodItems.first { $0.name == "Leek" })
        #expect(FernletStore.substitutionNames(in: held, replacing: food) != nil, "and the next swap in it gets no AI suggestions")
    }

    // B. taken out, changed back to how it was, put in again: all on this phone.
    @Test func changedBackWhileOutAndPutInAgain() async throws {
        let k = try await kitchen(), app = k.app
        let bread = app.addRecipe(name: "Bread", servings: 2, ingredients: [row("Flour", 200, 20)], steps: [RecipeStep(text: "Bake.")])
        await k.turn()
        app.updateRecipe(try #require(app.recipes.first), name: "Bread", servings: 4, ingredients: [row("Flour", 200, 20), row("Butter", 50, 1)], steps: bread.steps)
        await k.turn()
        #expect(await k.mikes(bread.id)?.content.recipe.ingredients.count == 2)
        app.household.recipeActions.setShared(bread.id, false); await k.turn()
        app.updateRecipe(try #require(app.recipes.first), name: "Bread", servings: 2, ingredients: [row("Flour", 200, 20)], steps: bread.steps)
        await k.turn()
        #expect(app.recipeOnScreen(bread.id, isSaved: false)?.ingredients.count == 1)
        app.household.recipeActions.setShared(bread.id, true)
        #expect(app.recipeOnScreen(bread.id, isSaved: false)?.ingredients.count == 1, "PAGE: the butter she took out is back")
        #expect(app.recipeOnScreen(bread.id, isSaved: false)?.servings == 2, "PAGE: servings")
        await k.turn()
        #expect(await k.mikes(bread.id)?.content.recipe.ingredients.count == 1, "MIKE gets the butter")
        #expect(await k.mikes(bread.id)?.content.recipe.servings == 2, "MIKE servings")
        app.addRecipe(name: "Unrelated", servings: 1, ingredients: [row("Rice", 100, 2)])
        #expect(app.recipes.first { $0.id == bread.id }?.ingredients.count == 1, "HER BOOK is written over")
        #expect(app.recipes.first { $0.id == bread.id }?.servings == 2, "HER BOOK servings")
        #expect(app.householdRecipes?.questions.isEmpty == true)
    }

    // C. My version open while the original is taken out, then saved. `removed` false is the control.
    @Test(arguments: [false, true]) func myVersionSavedAfterTheOriginalWent(_ removed: Bool) async throws {
        let k = try await kitchen(), app = k.app
        let yogurt = product("Skyr", protein: 10)
        var bowl = KitchenFixtures.recipe("Bowl", [yogurt]); bowl.servings = 1; bowl.ingredients[0].quantity = 30
        try await k.mikePuts(bowl, [yogurt])
        let key = try #require(app.household.recipes.entry(bowl.id)?.key)
        #expect(app.macroTotals(for: try #require(app.recipeOnScreen(bowl.id, isSaved: false))).protein == 3)
        app.household.holdRecipe(bowl.id)
        let draft = try #require(app.householdVersionDraft(of: key))
        if removed { try await k.mikeTakesOut(bowl.id) }
        #expect(app.household.recipes.held?.id == bowl.id)
        let made = app.addRecipe(name: "My bowl", servings: 1, ingredients: draft.seed.ingredients, steps: draft.seed.steps, startsShared: true, isTheirWords: true)
        app.household.recipeActions.versionSaved(made, draft)
        let saved = try #require(app.recipes.first { $0.id == made.id })
        #expect(abs(Double(app.macroTotals(for: saved).protein) - 3) < 0.6, "removed \(removed): my version says \(app.macroTotals(for: saved).protein) g protein, the recipe had 3; food \(app.foods(of: saved).map { ($0.servingSize, $0.macros.protein, $0.source) })")
    }

    // D. A swap being looked at while the original is taken out, then saved.
    @Test(arguments: [false, true]) func aSwapSavedAfterTheOriginalWent(_ removed: Bool) async throws {
        let k = try await kitchen(), app = k.app
        let skyr = product("Skyr", protein: 10), oats = KitchenFixtures.food("Oats", protein: 12)
        var bowl = KitchenFixtures.recipe("Bowl", [skyr, oats]); bowl.servings = 1
        try await k.mikePuts(bowl, [skyr, oats])
        app.household.holdRecipe(bowl.id)
        let shown = try #require(app.recipeOnScreen(bowl.id, isSaved: false))
        let quark = try #require(app.saveCustomIngredient(row("Quark", 100, 8))).id
        let fork = try #require(RecipeSubstitution.fork(source: shown, replacing: shown.ingredients[0].id,
                                                        with: RecipeIngredient(foodItemId: quark, quantity: 200, unit: "g")))
        if removed { try await k.mikeTakesOut(bowl.id) }
        app.addForkedRecipe(fork)
        let saved = try #require(app.recipes.first { $0.id == fork.id })
        #expect(app.foods(of: saved).count == 2, "removed \(removed): the oats point at nothing: \(app.foods(of: saved).map(\.name))")
        #expect(app.macroTotals(for: saved).protein == 40, "\(app.macroTotals(for: saved).protein)")
        #expect(saved.isFromAHousehold, "source \(saved.source)")
    }

    // E. Cooking resumed from the Food page's card , taken out, then logged.
    @Test func aResumedCookLoggedAfterTheRecipeWent() async throws {
        let k = try await kitchen(), app = k.app
        let oats = KitchenFixtures.food("Oats", protein: 12)
        var bowl = KitchenFixtures.recipe("Bowl", [oats]); bowl.servings = 1
        try await k.mikePuts(bowl, [oats])
        let target = try #require(app.recipeShown(bowl.id)?.recipe)
        // As the Food page does when its cooking cover opens.
        app.household.holdRecipe(bowl.id)
        try await k.mikeTakesOut(bowl.id)
        let meal = app.logRecipe(target)
        #expect(meal?.macros.protein == 24, "logged \(String(describing: meal?.macros.protein)) g, the dish has 24")
    }

    // F. Her own shared recipe uses Mike's sauce; he corrects it.
    @Test func hisSauceChangesInsideHerRecipe() async throws {
        let k = try await kitchen(), app = k.app
        var tomato = KitchenFixtures.food("Tomato", protein: 5)
        var sauce = KitchenFixtures.recipe("Sauce", [tomato]); sauce.servings = 1
        try await k.mikePuts(sauce, [tomato])
        var line = ManualRecipeIngredientInput(name: "Sauce", selectedFoodItemId: sauce.id, quantity: 1, unit: "serving")
        line.protein = 10
        let pasta = app.addRecipe(name: "Pasta", servings: 1, ingredients: [line, row("Noodles", 100, 12)])
        await k.turn()
        func shown() -> Int { app.recipeOnScreen(pasta.id, isSaved: false).map { app.macroTotals(for: $0).protein } ?? -1 }
        #expect(shown() == 22)
        for protein in [30, 50] {
            tomato.macros = Macros(protein: protein, carbs: 20, fat: 1)
            try await k.mikePuts(sauce, [tomato])
            #expect(app.recipeOnScreen(sauce.id, isSaved: false).map { app.macroTotals(for: $0).protein } == 2 * protein)
            #expect(shown() == 12 + 2 * protein, "her pasta says \(shown()), should say \(12 + 2 * protein)")
            let logged = app.recipeOnScreen(pasta.id, isSaved: false).flatMap { app.logRecipe($0) }?.macros.protein
            #expect(logged == 12 + 2 * protein, "and logs \(String(describing: logged))")
        }
    }

    // G. A number corrected on a row of a larger amount than its food was saved for.
    @Test func aCorrectedNumberOnALargerRow() async throws {
        let k = try await kitchen(), app = k.app
        app.addRecipe(name: "Dressing", servings: 1, ingredients: [row("Oil mix", 50, 5)])
        let cake = app.addRecipe(name: "Cake", servings: 1, ingredients: [row("Oil mix", 1_000, 100)])
        await k.turn()
        let shown = try #require(app.recipeOnScreen(cake.id, isSaved: false))
        var rows = app.editorRows(for: shown, foods: app.foods(of: shown))
        #expect(rows.first?.protein == 100)
        rows[0].protein = 110
        app.updateRecipe(shown, name: "Cake", servings: 1, ingredients: rows, steps: nil)
        #expect(app.macroTotals(for: try #require(app.recipeOnScreen(cake.id, isSaved: false))).protein == 110, "what she typed is dropped without a word")
    }

    // H. What one refresh of the board costs by the size of the book: twice the recipes, about twice the time.
    @Test func theBoardsCostGrowsWithTheBookOnly() async throws {
        let k = try await kitchen(), app = k.app
        let food = KitchenFixtures.food("F")
        func cost(_ count: Int) -> Duration {
            app.setBookForTesting(recipes: (0 ..< count).map { KitchenFixtures.recipe("R\($0)", [food]) }, foodItems: [food])
            app.refreshHouseholdRecipeBoard()
            return (0 ..< 3).map { _ in ContinuousClock().measure { app.refreshHouseholdRecipeBoard() } }.min() ?? .zero
        }
        let small = cost(500), large = cost(2_000)
        #expect(large < small * 9, "500 recipes \(small), 2,000 \(large): it grew with the square of the book")
    }

    // I. Her own recipe that only the household has, open in the editor while her other device removes it for everyone.
    @Test func anEditOfAnOnlyHouseholdRecipeRemovedMeanwhile() async throws {
        let k = try await kitchen(), app = k.app
        let bread = app.addRecipe(name: "Bread", servings: 1, ingredients: [row("Flour", 200, 20)])
        await k.turn()
        app.setBookForTesting(recipes: [])
        await k.turn()
        let shown = try #require(app.recipeOnScreen(bread.id, isSaved: false))
        let rows = app.editorRows(for: shown, foods: app.foods(of: shown))
        app.householdRecipes?.stopSharing(bread.id)
        await k.turn()
        app.updateRecipe(shown, name: "Typed", servings: 1, ingredients: rows, steps: nil)
        #expect(app.recipes.contains { $0.name == "Typed" }, "what she typed is nowhere")
    }

    // J. A recipe in parts (a friend's multipart share, until the next launch), shared, then edited before that. Without a
    // household (false) the editor opens its parts.
    @Test(arguments: [false, true]) func aRecipeInPartsEditedBeforeTheNextLaunch(_ inHousehold: Bool) async throws {
        let k = inHousehold ? try await kitchen() : nil
        let app = k?.app ?? makeTestStore()
        let salad = app.addRecipe(name: "Salad", servings: 2, parts: [
            RecipeComponentInput(name: "Dressing", ingredients: [row("Oil mix", 50, 5), row("Mustard", 10, 1)], steps: [RecipeStep(text: "Whisk.")]),
            RecipeComponentInput(name: "Salad", ingredients: [row("Leaves", 100, 2)], steps: [RecipeStep(text: "Toss.")])])
        await k?.turn()
        let shown = try #require(app.recipeOnScreen(salad.id, isSaved: false)), foods = app.foods(of: shown)
        let parts = RecipePartsDraft.parts(for: shown, foodItems: foods)
        // As `RecipeSheet` saves it, only the name typed.
        if parts.isEmpty {
            app.updateRecipe(shown, name: "Big salad", servings: 2, ingredients: app.editorRows(for: shown, foods: foods), steps: shown.steps)
        } else {
            app.updateRecipe(shown, name: "Big salad", servings: 2, parts: parts)
        }
        app.migrateRecipePartsAndSync()
        await k?.turn()
        let words = app.recipes.flatMap { $0.steps ?? [] }.map(\.text)
        #expect(words.contains { $0.contains("Whisk.") }, "household \(inHousehold): THE DRESSING'S STEPS ARE GONE from her book: \(words)")
        let names = Set(app.recipes.flatMap { app.foods(of: $0).map(\.name) })
        #expect(names.contains("Mustard"), "household \(inHousehold): the mustard is gone: \(names)")
        #expect(app.recipeOnScreen(salad.id, isSaved: false).map { app.macroTotals(for: $0).protein } == 8)
        if let k { #expect(await k.mikes(salad.id)?.content.blocks.first?.steps?.map(\.text) == ["Whisk."], "and for Mike") }
    }

    // L. A name Fernlet hides, as an ingredient of another recipe of his, and in the copy kept on leaving.
    @Test func aHiddenNameAsAnIngredient() async throws {
        let bad = try #require(["fuck", "shit", "cunt", "nigger"].first { ItemNameModeration.containsBlockedTerm($0 + " sauce") }) + " sauce"
        let k = try await kitchen(), app = k.app
        let tomato = KitchenFixtures.food("Tomato", protein: 5)
        var sauce = KitchenFixtures.recipe(bad, [tomato]); sauce.servings = 1
        try await k.mikePuts(sauce, [tomato])
        var pasta = KitchenFixtures.recipe("Pasta", []); pasta.servings = 1
        pasta.ingredients = [RecipeIngredient(foodItemId: sauce.id, quantity: 1, unit: "serving")]
        try await k.mikePuts(pasta, [])
        #expect(app.recipeOnScreen(sauce.id, isSaved: false)?.name != bad, "the page hides it")
        let shown = try #require(app.recipeOnScreen(pasta.id, isSaved: false))
        #expect(!app.foods(of: shown).contains { $0.name == bad }, "the pasta's page names its ingredient by it")
        let copies = try #require(await app.householdRecipes?.othersCopies())
        #expect(!copies.copies.contains { $0.recipe.name == bad }, "the copy in her book is called it")
    }

    // MARK: - Beside the review's own

    /// Taken out and changed before the taking out went up; and what did not move since still follows the household.
    @Test func changedBackRightAfterTakingItOut() async throws {
        let k = try await kitchen(), app = k.app
        let bread = app.addRecipe(name: "Bread", servings: 2, ingredients: [row("Flour", 200, 20)])
        await k.turn()
        app.updateRecipe(try #require(app.recipes.first), name: "Bread", servings: 4, ingredients: [row("Flour", 200, 20), row("Butter", 50, 1)], steps: nil)
        app.household.recipeActions.setShared(bread.id, false)
        app.updateRecipe(try #require(app.recipes.first), name: "Bread", servings: 4, ingredients: [row("Flour", 200, 20)], steps: nil)
        app.household.recipeActions.setShared(bread.id, true)
        await k.turn()
        let shown = try #require(app.recipeOnScreen(bread.id, isSaved: false))
        #expect(shown.ingredients.count == 1)
        #expect(shown.servings == 4)
        #expect(await k.mikes(bread.id)?.content.recipe.ingredients.count == 1)
    }

    /// The author puts another product in the recipe while My version of it is open: what is saved has the numbers it opened with.
    @Test func myVersionSavedAfterTheOriginalsFoodChanged() async throws {
        let k = try await kitchen(), app = k.app
        let skyr = product("Skyr", protein: 10), quark = KitchenFixtures.food("Quark", protein: 40)
        var bowl = KitchenFixtures.recipe("Bowl", [skyr]); bowl.servings = 1; bowl.ingredients[0].quantity = 30
        try await k.mikePuts(bowl, [skyr])
        let key = try #require(app.household.recipes.entry(bowl.id)?.key)
        app.household.holdRecipe(bowl.id)
        let draft = try #require(app.householdVersionDraft(of: key))
        bowl.ingredients[0].foodItemId = quark.id
        try await k.mikePuts(bowl, [quark])
        let made = app.addRecipe(name: "My bowl", servings: 1, ingredients: draft.seed.ingredients, steps: draft.seed.steps, startsShared: true, isTheirWords: true)
        let saved = try #require(app.recipes.first { $0.id == made.id })
        #expect(app.macroTotals(for: saved).protein == 3)
        // Closed, the household's own foods are all there is again.
        app.household.letGoOfRecipe(bowl.id)
        app.publishHouseholdFoods()
        #expect(!app.foodCatalog.isOnlySupplied(skyr.id))
        #expect(app.foodCatalog.isOnlySupplied(quark.id))
    }

    /// The person took the photo off on another device of theirs: this one's own picture of it no longer shows.
    @Test func aPhotoTakenOffElsewhereIsGoneHereToo() async throws {
        let k = try await kitchen(), app = k.app
        let bread = app.addRecipe(name: "Bread", servings: 1, ingredients: [row("Flour", 100, 10)])
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { $0.fill(CGRect(x: 0, y: 0, width: 8, height: 8)) }
        #expect(app.saveRecipePhoto(data: try #require(picture.jpegData(compressionQuality: 0.8)), for: bread.id))
        await k.turn()
        #expect(await k.mikes(bread.id)?.photoDigest != nil)
        #expect(await app.recipePhotoOnScreen(bread.id) != nil)
        // What her other device's "no photo" leaves on the shelf.
        let session = k.runtime.session, item = HouseholdItemID(uuid: bread.id)
        var body = try #require(k.runtime.recipes?.shelf.ownLive.first { $0.bookID == bread.id }).body
        body.setPhotoAt(Date().addingTimeInterval(5))
        try await session.put(.recipe, item: item, body: try body.encoded(), photo: HouseholdPhotoEdit.none, now: Date().addingTimeInterval(5))
        await k.turn()
        #expect(app.household.recipes.resolved(bread.id)?.photo == HouseholdRecipePhoto.none)
        #expect(await app.recipePhotoOnScreen(bread.id) == nil)
    }

    /// Not held, or in a decoy: nothing of a recipe that went is supplied.
    @Test func nothingIsSuppliedForARecipeThatWent() async throws {
        let k = try await kitchen(), app = k.app
        let skyr = product("Skyr", protein: 10)
        let bowl = KitchenFixtures.recipe("Bowl", [skyr])
        try await k.mikePuts(bowl, [skyr])
        #expect(app.foodCatalog.isOnlySupplied(skyr.id))
        try await k.mikeTakesOut(bowl.id)
        #expect(!app.foodCatalog.isOnlySupplied(skyr.id))
    }

    /// A whole book asks for each recipe's place once.
    @Test func theBookFindsARecipeWhereverItMoved() throws {
        let app = makeTestStore(), book = HouseholdStoreBook(app), food = KitchenFixtures.food("F")
        var recipes = (0 ..< 5).map { KitchenFixtures.recipe("R\($0)", [food]) }
        app.setBookForTesting(recipes: recipes, foodItems: [food])
        #expect(recipes.allSatisfy { book.ownRecipe($0.id)?.name == $0.name })
        recipes.reverse()
        let gone = recipes.removeFirst()
        app.setBookForTesting(recipes: recipes)
        #expect(recipes.allSatisfy { book.ownRecipe($0.id)?.name == $0.name })
        #expect(book.ownRecipe(gone.id) == nil)
        #expect(!book.isSavedWebRecipe(recipes[0].id))
    }
}
