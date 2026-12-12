import DiaryStore
import FernletDomainModel
import FoodCatalog
import Foundation
import Testing
import UIKit
@testable import Fernlet
@testable import FernletHousehold

/// Household step 2d: what the second review found in the app's own store and editor (12 December 2026). Here the store is
/// Rae's iPad, and her phone and Mike are simulated.
@MainActor
@Suite(.serialized)
struct HouseholdStoreSecondReviewTests {
    private struct Kitchen {
        let house: SimHouse
        let app: FernletStore
        let runtime: HouseholdRuntime
        func turn() async {
            for _ in 0 ..< 2 {
                await runtime.refresher.pulledDown(); await runtime.recipes?.settled()
                _ = await runtime.session.send(now: Date())
                await house.refresh(["rae", "mike"])
            }
            await runtime.refresher.pulledDown(); await runtime.recipes?.settled()
        }
        func mikes(_ id: UUID) async -> HouseholdSharedRecipe? {
            HouseholdRecipeShelf(await house.phone("mike").session.replica, now: Date()).recipes.values.first { $0.recipeID == id }
        }
    }

    private func kitchen() async throws -> Kitchen {
        let house = SimHouse()
        await house.advance(Date().timeIntervalSince(await house.now))
        try await house.foundHousehold(["mike", "rae"])
        try await house.join("pad", host: "rae", as: await house.phone("rae").member)
        try await house.phone("mike").session.edit {
            try $0.putJoint(.sharingSetting, item: HouseholdRowReading.sharingItem, body: HouseholdRowReading.body(for: .mostMeals), now: Date())
        }
        await house.refreshAll(rounds: 3)
        let pad = await house.phone("pad")
        let app = HouseholdAppRig.store(identity: pad.identity, cloud: house.cloud, client: "pad-app", member: pad.member)
        let runtime = try await HouseholdAppRig.open("pad", of: house, in: app)
        let kitchen = Kitchen(house: house, app: app, runtime: runtime)
        await kitchen.turn()
        return kitchen
    }

    private let flour = ManualRecipeIngredientInput(name: "Flour", quantity: 200, unit: "g", protein: 20, carbs: 140, fat: 2)

    /// Her phone corrects the flour and adds butter; the iPad's own book has heard of neither. She opens the iPad's editor, changes the
    /// name, and saves.
    private func phoneEdits(_ kitchen: Kitchen, _ id: UUID) async throws {
        let item = HouseholdItemID(uuid: id), phone = await kitchen.house.phone("rae")
        let held = try #require(await phone.session.replica.ownRow(.recipe, item: item))
        var body = try HouseholdRecipeBody(decoding: held.body)
        var content = try body.content(item: item, isOwn: true)
        let butter = KitchenFixtures.food("Butter", fat: 80)
        content.foods[0].macros = Macros(protein: 33, carbs: 140, fat: 2)
        content.foods.append(butter)
        content.recipe.ingredients.append(RecipeIngredient(foodItemId: butter.id, quantity: 50, unit: "g"))
        try body.take(content, at: Date())
        let bytes = try body.encoded()
        try await phone.session.put(.recipe, item: item, body: bytes, photo: HouseholdPhotoEdit.keep, now: Date())
        await kitchen.turn(); await kitchen.turn()
    }

    @Test func theEditorOverAnOldBook() async throws {
        let kitchen = try await kitchen(), app = kitchen.app
        let bread = app.addRecipe(name: "Bread", servings: 1, ingredients: [flour], steps: [RecipeStep(text: "Bake.")])
        let rolls = app.addRecipe(name: "Rolls", servings: 1, ingredients: [flour])
        await kitchen.turn()
        try await phoneEdits(kitchen, bread.id)
        #expect(await kitchen.mikes(bread.id)?.content.recipe.ingredients.count == 2)
        let shown = try #require(app.recipeOnScreen(bread.id, isSaved: false))
        #expect(shown.ingredients.count == 2, "the page shows the newer recipe")
        #expect(app.macroTotals(for: shown).protein > 33, "the page's and a log's numbers leave the new line out: \(app.macroTotals(for: shown))")
        // As `RecipeSheet.init(store:recipe:)`.
        let rows = app.editorRows(for: shown, foods: app.foods(of: shown))
        #expect(rows.map(\.name) == ["Flour", "Butter"], "the editor opens without it: \(rows.map(\.name)) protein \(rows.map(\.protein))")
        app.updateRecipe(shown, name: "Nice bread", servings: 1, notes: shown.notes, ingredients: rows, steps: shown.steps)
        await kitchen.turn()
        let mikes = try #require(await kitchen.mikes(bread.id))
        #expect(mikes.content.recipe.name == "Nice bread")
        #expect(mikes.content.recipe.ingredients.count == 2, "THE BUTTER IS GONE FOR EVERYONE")
        #expect(mikes.content.foods.first { $0.name == "Flour" }?.macros.protein == 33, "THE OLD FLOUR IS BACK FOR EVERYONE")
        #expect(await kitchen.mikes(rolls.id)?.content.foods.first?.macros.protein == 20, "and a recipe the save was not about is left alone")
    }

    /// A recipe of hers that uses a household recipe, opened for an edit on a device that can't read it.
    @Test func theEditorOutsideTheHouseholdKeepsTheLine() {
        let app = makeTestStore()
        let bread = app.addRecipe(name: "Bread", servings: 1, ingredients: [flour])
        var pasta = bread
        pasta.id = UUID(); pasta.name = "Pasta"
        pasta.ingredients.append(RecipeIngredient(foodItemId: UUID(), quantity: 2, unit: "serving", householdRecipeName: "Mike's sauce"))
        app.diary.insertRecipe(pasta)
        let rows = app.editorRows(for: pasta, foods: app.foods(of: pasta))
        app.updateRecipe(pasta, name: "Pasta bake", servings: 1, ingredients: rows, steps: nil)
        #expect(app.recipes.first { $0.id == pasta.id }?.ingredients.count == 2, "MIKE'S SAUCE IS GONE FROM HER RECIPE, with no word")
    }

    /// Today's shipping build keeps a shared post's picture through `saveRecipePhoto`, on a recipe with no `webImport`.
    @Test func aPictureAnEarlierBuildFetchedFromAPost() throws {
        let app = makeTestStore()
        let url = try #require(URL(string: "https://www.tiktok.com/@cook/video/1"))
        let recipe = app.addRecipe(name: "Post soup", servings: 1, notes: PastedRecipeSeed.notes("", keeping: url), ingredients: [flour])
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { UIColor.red.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 40, height: 40)) }
        #expect(app.saveRecipePhoto(data: try #require(picture.jpegData(compressionQuality: 0.8)), for: recipe.id))
        // As that build left it: a photo, and nothing noted.
        RecipeWebImageAttemptMemory.notePhoto(recipe.id, isPicked: nil, defaults: app.webImageAttemptDefaults)
        #expect(app.pickedRecipePhoto(for: recipe) == nil, "A POST'S PICTURE WOULD GO UP; notes: \(recipe.notes)")
    }

    /// "Other numbers under a shared food's name make a food of your own", by the custom-ingredient form.
    @Test func aCustomIngredientUnderASharedFoodsName() async throws {
        let kitchen = try await kitchen(), app = kitchen.app
        let bread = app.addRecipe(name: "Bread", servings: 1, ingredients: [flour])
        await kitchen.turn()
        var other = flour; other.id = UUID(); other.carbs = 10
        _ = app.saveCustomIngredient(other)
        await kitchen.turn()
        #expect(await kitchen.mikes(bread.id)?.content.foods.first?.macros.carbs == 140, "the bread changed for everyone")
        #expect(app.foodItems.filter { $0.name == "Flour" }.count == 2)
    }

    /// Hostile numbers through the app's own sums.
    @Test func hostileNumbersInTheAppsSums() async throws {
        let kitchen = try await kitchen(), app = kitchen.app
        var bomb = KitchenFixtures.food("Bomb")
        bomb.servingSize = 1e-300; bomb.portions = [FoodPortion(amount: 1e-300, unit: "cup", gramWeight: 1e300)]
        bomb.micronutrients = Micronutrients(sodium: 1e300)
        var recipe = KitchenFixtures.recipe("Bomb soup", [bomb]); recipe.servings = 1; recipe.ingredients[0].quantity = 99_999
        recipe.steps = [RecipeStep(text: "x", durationSeconds: 10, durationUpToSeconds: Int.max, method: .boil)]
        var body = HouseholdRecipeBody()
        try body.take(HouseholdRecipeContent(recipe: recipe, foods: [bomb]), at: Date())
        let bytes = try body.encoded()
        try await kitchen.house.phone("mike").session.put(.recipe, item: HouseholdItemID(uuid: recipe.id), body: bytes, photo: HouseholdPhotoEdit.none, now: Date())
        await kitchen.house.refresh(["mike"]); await kitchen.turn()
        let shown = try #require(app.recipeShown(recipe.id))
        _ = app.logHouseholdRecipe(shown)
        _ = app.groceryList(for: app.grocerySelections(forPlannedRecipeIDs: [recipe.id]))
        _ = app.cookingSteps(for: shown)
        #expect(app.flushPendingSnapshotSave(), "the day with that meal still saves")
    }

    // MARK: - Found while the rule was written

    /// The editor is open on the iPad while her phone changes the recipe: what she left as it opened is saved as it is now.
    @Test func whatTheEditorLeftAloneIsSavedAsItIsNow() async throws {
        let kitchen = try await kitchen(), app = kitchen.app
        let bread = app.addRecipe(name: "Bread", servings: 1, ingredients: [flour], steps: [RecipeStep(text: "Bake.")])
        await kitchen.turn()
        let opened = try #require(app.recipeOnScreen(bread.id, isSaved: false))
        let before = RecipeEditorValues(name: opened.name, servings: opened.servings, ingredients: app.editorRows(for: opened, foods: app.foods(of: opened)),
                                        steps: opened.steps ?? [], makes: opened.makes)
        try await phoneEdits(kitchen, bread.id)
        var typed = before
        typed.name = "Nice bread"
        let now = try #require(app.editorValuesNow(of: opened, opened: before))
        let saved = typed.leaving(before, as: now)
        #expect(saved.ingredients.map(\.name) == ["Flour", "Butter"] && saved.name == "Nice bread")
        app.updateRecipe(opened, name: saved.name, servings: saved.servings, ingredients: saved.ingredients, steps: saved.steps)
        await kitchen.turn()
        let mikes = try #require(await kitchen.mikes(bread.id))
        #expect(mikes.content.recipe.name == "Nice bread" && mikes.content.recipe.ingredients.count == 2)
        #expect(mikes.content.foods.first { $0.name == "Flour" }?.macros.protein == 33)
        #expect(mikes.content.foods.first { $0.name == "Butter" }?.macros.fat == 80, "and saving a food's row changes nothing of it")
    }

    /// A recipe of hers that only the household has: what she types in its editor is saved, over it put back in her book.
    @Test func anEditOfARecipeTheBookHasNotIsKept() async throws {
        let kitchen = try await kitchen(), app = kitchen.app
        let bread = app.addRecipe(name: "Bread", servings: 1, ingredients: [flour], steps: [RecipeStep(text: "Bake.")])
        await kitchen.turn()
        app.setBookForTesting(recipes: [])
        await kitchen.turn()
        let shown = try #require(app.recipeOnScreen(bread.id, isSaved: false))
        let id = app.updateRecipe(shown, name: "Typed", servings: 1, ingredients: app.editorRows(for: shown, foods: app.foods(of: shown)), steps: shown.steps)
        await kitchen.turn()
        #expect(app.recipes.map(\.id) == [id] && app.recipes.first?.name == "Typed")
        #expect(await kitchen.mikes(bread.id)?.content.recipe.name == "Typed")
    }

    /// L8: the household's photo of a recipe is kept once it was read, unless the recipe is gone by then.
    @Test func aHouseholdPhotoIsNotKeptForARecipeThatIsGone() async throws {
        let kitchen = try await kitchen(), app = kitchen.app
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { UIColor.green.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 40, height: 40)) }
        let bytes = try #require(picture.jpegData(compressionQuality: 0.8)), item = HouseholdItemID.random()
        var body = HouseholdRecipeBody()
        try body.take(HouseholdRecipeContent(recipe: KitchenFixtures.recipe("Soup", []), foods: []), at: Date())
        let soup = try body.encoded()
        try await kitchen.house.phone("mike").session.put(.recipe, item: item, body: soup, photo: HouseholdPhotoEdit.set(bytes), now: Date())
        await kitchen.house.refresh(["mike"]); await kitchen.turn()
        let digest = try #require(await kitchen.mikes(item.uuid)?.photoDigest)
        #expect(await kitchen.runtime.session.photo(digest: digest) != nil, "it has arrived")
        let kept = app.addRecipe(name: "Kept", servings: 1, ingredients: [flour]), gone = app.addRecipe(name: "Gone", servings: 1, ingredients: [flour])
        let keeping = app.keepHouseholdPhoto(digest, for: kept.id), losing = app.keepHouseholdPhoto(digest, for: gone.id)
        #expect(keeping != nil && losing != nil)
        // Before either was read.
        app.deleteRecipe(gone)
        await keeping?.value; await losing?.value
        #expect(app.recipePhotoData(for: kept.id) != nil)
        #expect(app.recipePhotoData(for: gone.id) == nil, "a photo of a recipe that is gone")
    }

    /// A recipe that is deleted leaves nothing noted of its photo, in either half of the book.
    @Test func aDeletedRecipeLeavesNoNoteOfItsPhoto() throws {
        let app = makeTestStore()
        let recipe = app.addRecipe(name: "Bread", servings: 1, ingredients: [flour])
        RecipeWebImageAttemptMemory.notePhoto(recipe.id, isPicked: true, defaults: app.webImageAttemptDefaults)
        app.deleteRecipe(recipe)
        #expect(!RecipeWebImageAttemptMemory.photoIsPicked(recipe.id, defaults: app.webImageAttemptDefaults))
    }
}
