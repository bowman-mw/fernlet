import CloudKitSync
import DiaryStore
import FernletDomainModel
import FernletPersistence
import Foundation
import StoreCore
import Testing
import UIKit
@testable import Fernlet
@testable import FernletHousehold

/// The store's recipes and an open household (household step 2d): the save paths note what the person did and nothing
/// else publishes, the household's recipes stay out of everything that syncs, versions and copies are the person's own,
/// and what waits is kept in the household's folder. Rae's phone is a real `FernletStore`; Mike is simulated.
@MainActor
@Suite(.serialized)
struct HouseholdStoreRecipesTests {
    private struct Kitchen {
        let house: SimHouse
        let app: FernletStore
        let runtime: HouseholdRuntime

        /// One turn: Rae's phone refreshes, carries out what waits, and sends; Mike reads and sends.
        func turn(_ rounds: Int = 2) async {
            for _ in 0 ..< rounds {
                await runtime.refresher.pulledDown()
                await runtime.recipes?.settled()
                _ = await runtime.session.send(now: Date())
                await house.refresh(["mike"])
            }
            await runtime.refresher.pulledDown()
            await runtime.recipes?.settled()
        }

        /// The recipes Mike reads, by name.
        func mikesNames() async -> [String] { await mikes().map(\.content.recipe.name).sorted() }

        func mikes() async -> [HouseholdSharedRecipe] {
            Array(HouseholdRecipeShelf(await house.phone("mike").session.replica, now: Date()).recipes.values)
        }
    }

    /// Mike and Rae, sharing most meals or the basics, Rae's phone as a store.
    private func kitchen(_ sharing: HouseholdSharing = .mostMeals) async throws -> Kitchen {
        let house = SimHouse()
        // The store asks the real clock.
        await house.advance(Date().timeIntervalSince(await house.now))
        try await house.foundHousehold(["mike", "rae"])
        try await house.phone("mike").session.edit {
            try $0.putJoint(.sharingSetting, item: HouseholdRowReading.sharingItem, body: HouseholdRowReading.body(for: sharing), now: Date())
        }
        await house.refreshAll(rounds: 2)
        let rae = await house.phone("rae")
        let app = HouseholdAppRig.store(identity: rae.identity, cloud: house.cloud, client: "rae-app", member: rae.member)
        let runtime = try await HouseholdAppRig.open("rae", of: house, in: app)
        let kitchen = Kitchen(house: house, app: app, runtime: runtime)
        await kitchen.turn()
        return kitchen
    }

    private let flour = ManualRecipeIngredientInput(name: "Flour", quantity: 200, unit: "g", protein: 20, carbs: 140, fat: 2)

    private func picture(_ color: UIColor) throws -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1_400, height: 900))
        return try #require(renderer.image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1_400, height: 900))
        }.jpegData(compressionQuality: 0.9))
    }

    // MARK: - Acts

    @Test func whatThePersonDoesInTheStoreGoesUpAndNothingElseDoes() async throws {
        let kitchen = try await kitchen()
        let app = kitchen.app
        let bread = app.addRecipe(name: "Bread", servings: 4, notes: "for Dad", ingredients: [flour], steps: [RecipeStep(text: "Bake.")])
        await kitchen.turn()
        #expect(await kitchen.mikesNames() == ["Bread"], "most meals: it starts shared")
        #expect(await kitchen.mikes().first?.content.recipe.notes == "")
        #expect(await kitchen.mikes().first?.content.foods.map(\.name) == ["Flour"])

        let held = try #require(app.recipes.first { $0.id == bread.id })
        app.updateRecipe(held, name: "Rye bread", servings: 4, notes: "for Dad", ingredients: [flour], steps: held.steps)
        app.setRecipeMakes(RecipeYield(quantity: 800, unit: "g"), forRecipeID: bread.id)
        await kitchen.turn()
        #expect(await kitchen.mikesNames() == ["Rye bread"])
        #expect(await kitchen.mikes().first?.content.recipe.makes?.quantity == 800)

        // Notes, the background writers and a sync that brings an old book over it: not one write.
        let before = await kitchen.mikes().first?.rowDigest
        app.updateRecipeNotes("not for Dad", forRecipeID: bread.id)
        app.syncRecipeFoods()
        app.migrateRecipePartsAndSync()
        app.readRecipeStepTagsOnce()
        app.setBookForTesting(recipes: [held])
        await kitchen.turn(3)
        #expect(await kitchen.mikes().first?.rowDigest == before)
        #expect(app.recipes.first?.name == "Bread", "the book was not touched by any refresh")
        #expect(app.recipeShown(bread.id)?.recipe.name == "Rye bread", "and the household's words are what Rae sees")

        // Makes again, over the old text: what goes up is what she saw.
        app.setRecipeMakes(RecipeYield(quantity: 1, unit: "kg"), forRecipeID: bread.id)
        #expect(app.recipes.first?.name == "Rye bread")
        await kitchen.turn()
        #expect(await kitchen.mikesNames() == ["Rye bread"])

        app.deleteRecipe(try #require(app.recipes.first))
        await kitchen.turn()
        #expect(await kitchen.mikesNames().isEmpty, "deleted here, it goes for everyone")
    }

    @Test func withTheBasicsARecipeStartsJustYoursAndTheSwitchDecides() async throws {
        let kitchen = try await kitchen(.basics)
        let app = kitchen.app
        let bread = app.addRecipe(name: "Bread", servings: 4, ingredients: [flour])
        app.addRecipe(name: "Switched on", servings: 4, ingredients: [flour], startsShared: true)
        await kitchen.turn()
        #expect(await kitchen.mikesNames() == ["Switched on"])
        #expect(app.householdRecipeListing().putIn.map(\.name) == ["Bread"])
        app.household.recipeActions.putIn([bread.id])
        await kitchen.turn()
        #expect(await kitchen.mikesNames() == ["Bread", "Switched on"])
        app.household.recipeActions.setShared(bread.id, false)
        await kitchen.turn()
        #expect(await kitchen.mikesNames() == ["Switched on"])
        #expect(app.recipes.contains { $0.id == bread.id }, "the book keeps it")
    }

    @Test func correctingAFoodReachesEveryRecipeThatUsesIt() async throws {
        let kitchen = try await kitchen()
        let app = kitchen.app
        app.addRecipe(name: "Bread", servings: 4, ingredients: [flour])
        app.addRecipe(name: "Cake", servings: 4, ingredients: [flour])
        await kitchen.turn()
        var corrected = flour
        corrected.carbs = 150
        _ = app.saveCustomIngredient(corrected)
        await kitchen.turn()
        #expect(await kitchen.mikes().allSatisfy { $0.content.foods.first?.macros.carbs == 150 })
        #expect(await kitchen.mikes().count == 2)
    }

    @Test func onlyAPhotoThePersonPickedGoesUpSmallAndWithoutItsMetadata() async throws {
        let kitchen = try await kitchen()
        let app = kitchen.app
        let bread = app.addRecipe(name: "Bread", servings: 4, ingredients: [flour])
        await kitchen.turn()
        #expect(app.keepFetchedRecipePhoto(data: try picture(.red), for: bread.id), "a picture from a page")
        await kitchen.turn()
        #expect(await kitchen.mikes().first?.photoDigest == nil)
        #expect(app.saveRecipePhoto(data: try picture(.blue), for: bread.id))
        await kitchen.turn()
        let digest = try #require(await kitchen.mikes().first?.photoDigest)
        let photo = try #require(await kitchen.house.phone("mike").session.photo(digest: digest))
        #expect(photo.count <= HouseholdBounds.maxPhotoBytes)
        #expect(max(try #require(UIImage(data: photo)).size.width, 0) <= 1_000)
        app.deleteRecipePhoto(for: bread.id)
        await kitchen.turn()
        #expect(await kitchen.mikes().first?.photoDigest == nil)
    }

    // MARK: - What never syncs (rule 11)

    @Test func theHouseholdsRecipesNeverEnterWhatSyncs() async throws {
        let kitchen = try await kitchen()
        let app = kitchen.app
        let oats = KitchenFixtures.food("Mike's oats")
        let porridge = KitchenFixtures.recipe("Mike's porridge", [oats])
        var body = HouseholdRecipeBody()
        try body.take(HouseholdRecipeContent(recipe: porridge, foods: [oats]), at: Date())
        try await kitchen.house.phone("mike").session.put(.recipe, item: HouseholdItemID(uuid: porridge.id), body: try body.encoded(), now: Date())
        await kitchen.house.refresh(["mike"])
        await kitchen.turn()
        #expect(app.householdRecipeListing().entries.map(\.name) == ["Mike's porridge"])
        app.syncRecipeFoods()
        #expect(app.recipes.isEmpty && app.savedRecipes.isEmpty && app.allRecipesForNesting.isEmpty)
        #expect(!app.foodItems.contains { $0.id == oats.id || $0.id == porridge.id })
        // It is read, cooked from, planned and logged all the same.
        let shown = try #require(app.recipeShown(porridge.id))
        #expect(!shown.mayEdit && shown.isPeerSupplied)
        #expect(app.cookingSteps(for: shown).count == 2)
        let today = app.todayKey
        app.planRecipe(porridge.id, date: today)
        #expect(app.plannedDinners(on: today).map(\.isOnThisDevice) == [true])
        #expect(app.groceryListText(for: app.grocerySelections(forPlannedRecipeIDs: [porridge.id])).contains("Mike's oats"))
        let meal = try #require(app.logHouseholdRecipe(shown))
        #expect(meal.macros.carbs > 0)
        #expect(app.recipes.isEmpty && !app.foodItems.contains { $0.id == oats.id })

        // In a decoy there is no household: nothing of it is shown, and nothing done is noted.
        app.duressSessionActive = true
        #expect(app.householdRecipeListing() == HouseholdRecipeListing())
        #expect(app.recipeShown(porridge.id) == nil)
        app.addRecipe(name: "Made in a decoy", servings: 1, ingredients: [flour])
        app.duressSessionActive = false
        await kitchen.turn()
        #expect(await kitchen.mikesNames() == ["Mike's porridge"])
    }

    @Test func withNoHouseholdNothingIsNotedAndTheBookIsTheBook() async throws {
        let app = makeTestStore()
        let bread = app.addRecipe(name: "Bread", servings: 4, ingredients: [flour])
        app.setRecipeMakes(RecipeYield(quantity: 1, unit: "kg"), forRecipeID: bread.id)
        #expect(app.householdRecipes == nil)
        #expect(app.recipeShown(bread.id)?.recipe.name == "Bread")
        #expect(app.recipeShown(bread.id)?.addedBy == nil)
        #expect(app.recipeShown(UUID()) == nil)
        #expect(app.householdRecipeListing() == HouseholdRecipeListing())
        #expect(await app.makeHouseholdCopiesIfOut() == false)
        #expect(HouseholdBuild.isSwitchedOn == false, "nothing of it can be reached")
    }

    // MARK: - Versions and copies

    @Test func myVersionIsHersAndLeavingKeepsACopyOfEverythingOnce() async throws {
        let kitchen = try await kitchen()
        let app = kitchen.app
        let oats = KitchenFixtures.food("Mike's oats")
        let porridge = KitchenFixtures.recipe("Porridge", [oats])
        let web = KitchenFixtures.webRecipe("Leek soup")
        // Rae saved the same page herself: his copy must not replace hers.
        var hers = KitchenFixtures.webRecipe("My leek soup")
        hers.id = UUID()
        app.savedRecipeService.add(hers)
        for (recipe, foods) in [(porridge, [oats]), (web, [])] {
            var body = HouseholdRecipeBody()
            try body.take(HouseholdRecipeContent(recipe: recipe, foods: foods), at: Date())
            try await kitchen.house.phone("mike").session.put(.recipe, item: HouseholdItemID(uuid: recipe.id), body: try body.encoded(), now: Date())
        }
        await kitchen.house.refresh(["mike"])
        await kitchen.turn()
        let key = HouseholdRecipeKey(author: await kitchen.house.phone("mike").member, item: HouseholdItemID(uuid: porridge.id))
        let version = try #require(app.household.recipeActions.makeVersion(key, nil))
        #expect(app.recipes.contains { $0.id == version && $0.parentRecipeID == nil })
        await kitchen.turn()
        #expect(await kitchen.mikes().first { $0.recipeID == version }?.body.original == key)

        #expect(await app.makeHouseholdCopiesIfOut() == false, "not while she is in")
        #expect(app.recipes.count == 1)
        #expect(await app.leaveHousehold())
        #expect(app.recipes.map(\.name).sorted() == ["Porridge", "Porridge"], "her version and the copy")
        #expect(app.savedRecipes.map(\.name).sorted() == ["Leek soup", "My leek soup"])
        #expect(app.savedRecipes.first { $0.name == "Leek soup" }?.webImport?.sourceIsPeerSupplied == true)
        #expect(app.savedRecipes.first { $0.name == "Leek soup" }?.webImport?.imageURLString == nil)
        #expect(await app.makeHouseholdCopiesIfOut() == false, "once")
        await kitchen.turn()
        #expect(app.recipes.count == 2 && app.savedRecipes.count == 2)
    }

    // MARK: - Planned dinners (rule 13)

    @Test func aDinnerPlannedElsewhereIsCountedOnlyWhereDeletionsAreKnown() {
        let app = makeTestStore()
        let bread = app.addRecipe(name: "Bread", servings: 4, ingredients: [flour])
        let elsewhere = UUID()
        app.planRecipe(bread.id, date: app.todayKey)
        app.planRecipe(elsewhere, date: app.todayKey)
        let marks = app.diary.repository.deletedRecipeAndFoodIDs
        let dinners = app.plannedDinners(on: app.todayKey)
        #expect(dinners.contains { $0.id == bread.id && $0.isOnThisDevice })
        #expect(dinners.contains { $0.id == elsewhere } == (marks != nil))
        #expect(app.missingDinnerCount([bread.id, elsewhere, elsewhere]) == (marks == nil ? 0 : 1))
    }

    // MARK: - On disk

    @Test func whatWaitsIsKeptInTheHouseholdsFolderAndGoesWithIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hh-\(UUID().uuidString)", isDirectory: true)
        let place = HouseholdPlace(folder: folder)
        let files = HouseholdRecipeFiles(place: place)
        #expect(!files.saveLedger(HouseholdRecipeLedger()), "nothing is made where no household is")
        #expect(!files.savePart(Data([1]), named: "words-1"))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var ledger = HouseholdRecipeLedger()
        ledger.note(.random()) { $0.noteSharing(true, at: Date(timeIntervalSince1970: 1_800_000_000), startedFrom: Data([2])) }
        #expect(files.saveLedger(ledger))
        #expect(files.loadLedger() == ledger)
        #expect(files.savePart(Data([1]), named: "words-1"))
        #expect(files.savePart(Data([2]), named: "photo-2"))
        #expect(!files.savePart(Data([3]), named: "../escape"))
        files.removeParts(except: ["photo-2"])
        #expect(files.part(named: "words-1") == nil)
        #expect(files.part(named: "photo-2") == Data([2]))
        #expect(place.removeRecipeActs())
        #expect(files.loadLedger() == nil)
        #expect(!FileManager.default.fileExists(atPath: place.recipeActsFolder.path))
    }
}
