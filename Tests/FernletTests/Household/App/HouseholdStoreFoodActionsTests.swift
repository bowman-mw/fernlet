import AppServices
import CloudKitSync
import DiaryStore
import FernletDomainModel
import FernletFoundation
import FernletPersistence
import FoodCatalog
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// What the products and foods screens can do (household step 2e): edit, share, take out, delete, versions of somebody else's,
/// and the answers, through the actions the store hands them; what waits on disk; and a deletion on two of the person's devices.
@MainActor
@Suite(.serialized)
struct HouseholdStoreFoodActionsTests {
    private static let code = PantryFixtures.cerealCode

    private func pantry() async throws -> HouseholdStoreFoodsTests.Pantry { try await HouseholdStoreFoodsTests.pantry() }

    private func stew(_ protein: Double = 10) -> ManualRecipeIngredientInput {
        ManualRecipeIngredientInput(name: "Chili base", quantity: 100, unit: "g", protein: protein, carbs: 12, fat: 4)
    }

    // MARK: - Share, take out, put in

    @Test func theSwitchAndThePutInScreenDoWhatTheySay() async throws {
        let pantry = try await pantry(), app = pantry.app, actions = app.household.foodActions
        var board: HouseholdFoodBoard { app.household.foods }
        app.setBookForTesting(foodItems: [PantryFixtures.scanned("Cereal"), PantryFixtures.scanned("Milk", barcode: "96385074"),
                                          PantryFixtures.byHand("Stew"), PantryFixtures.byHand("Salsa")])
        #expect(board.listing.justMine(.scanned).count == 2 && board.listing.justMine(.byHand).count == 2)
        #expect(board.entries(.all, kind: .byHand).map(\.food.name) == ["Salsa", "Stew"])
        #expect(board.entries(.all, matching: "northfield cer").map(\.food.name) == ["Cereal"])
        actions.putInAll([.scanned])
        #expect(board.entries(.household).map(\.food.name) == ["Cereal", "Milk"], "at once, before anything went up")
        let salsa = try #require(app.foodItems.first { $0.name == "Salsa" })
        actions.putIn([salsa.id])
        await pantry.turn()
        #expect(await pantry.mikesNames() == ["Cereal", "Milk", "Salsa"])
        let milk = try #require(app.foodItems.first { $0.name == "Milk" })
        actions.setShared(milk.id, false)
        #expect(board.entry(milk.id)?.isShared == false && board.entry(milk.id)?.isStillOutThere == true)
        await pantry.turn()
        #expect(await pantry.mikesNames() == ["Cereal", "Salsa"])
        #expect(app.foodItems.count == 4, "hers keep all of them")
        actions.setShared(milk.id, true)
        await pantry.turn()
        #expect(await pantry.mikesNames() == ["Cereal", "Milk", "Salsa"])
        #expect(board.entry(milk.id)?.key != nil && board.household == app.household.model.householdWord)
    }

    // MARK: - Editing

    /// Edit changes the product for everyone and in her recipes, not in meals she logged; numbers she corrected are hers, so
    /// the Open Food Facts credit goes.
    @Test func anEditReachesEveryoneAndHerRecipesAndNoMeal() async throws {
        let pantry = try await pantry(), app = pantry.app, actions = app.household.foodActions
        app.setBookForTesting(foodItems: [PantryFixtures.scanned("Cereal")])
        let cereal = try #require(app.foodItems.first)
        actions.setShared(cereal.id, true)
        let granola = app.addRecipe(name: "Granola", servings: 1,
                                    ingredients: [ManualRecipeIngredientInput(name: "Cereal", selectedFoodItemId: cereal.id, quantity: 40, unit: "g")])
        let meal = app.logBarcodeScannedFoodItem(cereal)
        var draft = try #require(actions.editDraft(cereal.id))
        #expect(draft.serving == "1 bowl" && draft.food?.source == .openFoodFacts, "left as it was, it keeps its credit")
        draft.name = "Oat cereal"
        draft.protein = 6.5
        let saved = try #require(actions.save(draft, nil))
        #expect(saved.id == cereal.id && saved.source == .manual && saved.exactMacros.protein == 6.5 && saved.barcode == cereal.barcode)
        #expect(app.macroTotals(for: granola).protein > 4, "her recipe follows her own product")
        #expect(app.day.meals.first { $0.id == meal.id }?.macros.protein == 4)
        await pantry.turn()
        #expect(await pantry.mikes().map(\.food.exactMacros.protein) == [6.5])
        #expect(await pantry.mikesNames() == ["Oat cereal"])
        // The switch moved in the editor takes it out with the save.
        draft = try #require(actions.editDraft(cereal.id))
        draft.fat = 9
        _ = actions.save(draft, false)
        #expect(app.household.foods.entry(cereal.id)?.isShared == false)
        await pantry.turn()
        #expect(await pantry.mikes().isEmpty && app.foodItems.first?.macros.fat == 9)
    }

    /// One of hers that only the household holds (her foods here lost it): it scans, and an edit puts it back among them.
    @Test func oneThatOnlyTheHouseholdHasIsPutBackByAnEditAndCanBeDeleted() async throws {
        let pantry = try await pantry(), app = pantry.app, actions = app.household.foodActions
        app.setBookForTesting(foodItems: [PantryFixtures.scanned("Cereal"), PantryFixtures.byHand("Stew")])
        let cereal = try #require(app.foodItems.first), stew = try #require(app.foodItems.last)
        actions.putInAll([.scanned, .byHand])
        await pantry.turn()
        app.setBookForTesting(foodItems: [])
        app.householdBookWasSynced()
        await pantry.turn()
        #expect(app.foodCatalog.scan(Self.code)?.food.id == cereal.id && app.foodItems.isEmpty, "shown, and rebuilt by nothing")
        var draft = try #require(actions.editDraft(cereal.id))
        draft.protein = 7
        let saved = try #require(actions.save(draft, nil))
        #expect(app.foodItems.map(\.id) == [saved.id])
        #expect(actions.delete(stew.id), "and one can be deleted without being put back")
        await pantry.turn()
        #expect(await pantry.mikes().map(\.food.macros.protein) == [7])
    }

    // MARK: - Deleting

    /// Deleted, it goes for everyone. Recipes that use it, hers and the one Mike reads, keep its numbers; meals stay.
    @Test func aDeletedFoodGoesForEveryoneAndRecipesKeepItsNumbers() async throws {
        let pantry = try await pantry(), app = pantry.app, actions = app.household.foodActions
        let base = try #require(app.saveCustomIngredient(stew(), start: .shared()))
        let row = ManualRecipeIngredientInput(name: "Chili base", selectedFoodItemId: base.id, quantity: 200, unit: "g")
        let chili = app.addRecipe(name: "Chili", servings: 1, ingredients: [row], startsShared: true)
        let tacos = app.addRecipe(name: "Tacos", servings: 1, ingredients: [row], startsShared: false)
        let meal = app.logCatalogFoodItem(base)
        await pantry.turn()
        #expect(await pantry.mikesNames() == ["Chili base"])
        let edited = try #require(app.recipes.first { $0.id == chili.id }).updatedAt

        #expect(actions.delete(base.id))
        #expect(!app.foodItems.contains { $0.id == base.id } && app.household.foods.entry(base.id) == nil, "at once, also before it went up")
        for recipe in app.recipes { #expect(app.macroTotals(for: recipe).protein == 20, "\(recipe.name)") }
        #expect(app.recipes.first { $0.id == chili.id }?.updatedAt == edited, "nobody edited the recipe")
        let kept = try #require(app.foodItems.first)
        #expect(app.foodItems.count == 1 && kept.isHouseholdCopy && app.household.foods.entries(.all).isEmpty, "one copy, and nothing on the page")
        #expect(app.day.meals.first { $0.id == meal.id }?.macros.protein == 10)
        await pantry.turn()
        #expect(await pantry.mikes().isEmpty)
        let read = HouseholdRecipeShelf(await pantry.house.phone("mike").session.replica, now: Date()).recipes.values.first { $0.content.recipe.id == chili.id }
        let line = try #require(read?.content.recipe.ingredients.first)
        #expect(read?.content.foods.first { $0.id == line.foodItemId }?.macros.protein == 10, "the shared recipe too")
        #expect(line.foodItemId == kept.id, "told of it as an act of hers: nothing asks her later about a change she didn't make")
        #expect(app.householdRecipes?.questions.isEmpty == true)
        _ = tacos
        #expect(!actions.delete(base.id), "there is none any more")
        // One no recipe uses leaves nothing.
        let lone = try #require(app.saveCustomIngredient(ManualRecipeIngredientInput(name: "Salsa", quantity: 1, unit: "serving"), start: .shared()))
        #expect(actions.delete(lone.id) && app.foodItems.count == 1)
    }

    /// The deletion goes to her other device by the mark a recipe's has: a stale copy there brings nothing back, and a recipe
    /// changed there before it heard, still pointing at the food, finds the copy.
    @Test func aDeletionSurvivesTheOtherDevicesStaleCopy() async throws {
        let cloud = TwoDeviceCloud(conflict: .theLastToSyncWins), phone = TwoDeviceCloud.Device(), ipad = TwoDeviceCloud.Device()
        let today = FernletDate.dayKey(for: .now)
        let cereal = PantryFixtures.scanned("Cereal"), line = RecipeIngredient(foodItemId: cereal.id, quantity: 40, unit: "g")
        var start = FernletSnapshot(todayKey: today, day: FernletDay(date: today), settings: FernletSettings(), recentMeals: [],
                                    previousJournals: [], memories: [], goals: [], workshop: WorkshopData())
        start.foodItems = [cereal]
        let made = Date(timeIntervalSince1970: 1_780_000_000)
        start.recipes = [RecipeDefinition(name: "Granola", servings: 1, ingredients: [line], source: "manual", createdAt: made, updatedAt: made)]
        #expect(phone.repository.saveSnapshot(start))
        try cloud.settle(phone, ipad)
        for device in [phone, ipad] { _ = device.relaunch(todayKey: today) }
        try cloud.settle(phone, ipad)
        var stale = ipad.relaunch(todayKey: today)

        let store = phone.makeStore()
        #expect(store.foodItems.map(\.id) == [cereal.id])
        #expect(store.deleteFood(cereal.id))
        #expect(store.flushPendingSnapshotSave())
        // The iPad, which has not heard, changes the recipe and saves everything it holds.
        stale.recipes[0].notes = "With milk"
        stale.recipes[0].updatedAt = Date()
        #expect(ipad.repository.saveSnapshot(stale))
        try cloud.settle(ipad, phone)
        for device in [phone, ipad] {
            let seen = device.relaunch(todayKey: today)
            #expect(!seen.foodItems.contains { $0.id == cereal.id })
            #expect(seen.recipes.map(\.notes) == ["With milk"])
        }
        // The app that reads it next points the line at the copy that was kept.
        let opened = ipad.makeStore()
        #expect(opened.diary.repository.deletedRecipeAndFoodIDs?.contains(cereal.id) == true)
        opened.followDeletedFoods()
        #expect(opened.macroTotals(for: try #require(opened.recipes.first)).protein == 4)
    }

    // MARK: - Versions

    @Test func aVersionOfSomebodyElsesIsAFoodOfHerOwnLinkedToTheFirst() async throws {
        let pantry = try await pantry(), app = pantry.app, actions = app.household.foodActions
        var cereal = PantryFixtures.scanned("Oat crunch cereal")
        let key = try await pantry.mikePuts(cereal)
        var version = try #require(actions.versionDraft(key))
        #expect(version.draft.name == "Oat crunch cereal" && version.source?.addedBy?.isMe == false)
        #expect(app.foodItems.isEmpty, "opening the editor makes nothing")
        var label = NutritionLabelResult()
        (label.protein, label.carbs, label.fat, label.servingSize) = (6, 33, 4, "50 g")
        version.draft.take(label)
        let mine = try #require(actions.saveVersion(version, nil))
        #expect(mine.id != cereal.id && mine.macros.protein == 6 && mine.servingSize == 50 && mine.servingUnit == "g" && mine.barcode == cereal.barcode)
        #expect(app.foodCatalog.scan(Self.code)?.food.id == mine.id && app.foodCatalog.scan(Self.code)?.others.map(\.id) == [cereal.id])
        await pantry.turn()
        #expect(await pantry.mikes().first?.body.original == key)
        #expect(app.household.foods.entry(mine.id)?.versionOf?.key == key)

        // Mike changes the original: keep hers, then take it.
        cereal.name = "Oat crunch"
        try await pantry.mikePuts(cereal, minutesAgo: 5)
        #expect(app.household.foods.entry(mine.id)?.originalChanged?.changes.map(\.field) == [.name])
        #expect(app.foodItems.first?.name == "Oat crunch cereal")
        actions.keepMine(mine.id)
        #expect(app.household.foods.entry(mine.id)?.originalChanged == nil)
        (cereal.brandSource, cereal.macros.fat) = ("Northfield", 5)
        try await pantry.mikePuts(cereal, minutesAgo: 3)
        #expect(app.household.foods.entry(mine.id)?.originalChanged != nil)
        #expect(actions.useItHereToo(mine.id))
        let taken = try #require(app.foodItems.first { $0.id == mine.id })
        #expect(taken.brandSource == "Northfield" && taken.name == "Oat crunch cereal", "what he changed, beside the name she kept")
        #expect(taken.macros.protein == 6 && taken.macros.fat == 4, "her numbers are another serving's: they stay")
        #expect(app.household.foods.entry(mine.id)?.originalChanged == nil)
        await pantry.turn()
        #expect(await pantry.mikes().map(\.food.brandSource) == ["Northfield"])
        #expect(actions.versionDraft(HouseholdFoodKey(author: await pantry.house.phone("rae").member, item: HouseholdItemID(uuid: mine.id))) == nil)
    }

    // MARK: - Answers, reports and people who left

    @Test func aChangeMadeOnAnotherDeviceIsSharedOrLeft() async throws {
        let pantry = try await pantry(), app = pantry.app, actions = app.household.foodActions
        let base = try #require(app.saveCustomIngredient(stew(), start: .shared()))
        await pantry.turn()
        var typedThere = base
        typedThere.macros.protein = 14
        app.setBookForTesting(foodItems: [typedThere])
        app.householdBookWasSynced()
        // Asked after a day, which the core's tests wait for; here the question is made by hand.
        let digest = try #require(HouseholdTextDigest(hex: HouseholdRecipeParts.food(typedThere).full))
        let question = HouseholdFoodQuestion(item: HouseholdItemID(uuid: base.id), bookID: base.id, theirs: base, mine: typedThere, text: digest)
        await actions.leaveChange(question)
        await pantry.turn()
        #expect(await pantry.mikes().map(\.food.macros.protein) == [10])
        actions.shareChange(question)
        await pantry.turn()
        #expect(await pantry.mikes().map(\.food.macros.protein) == [14])
    }

    @Test func aFoodOfSomeoneWhoLeftCanBeRemovedAndNobodyElsesCan() async throws {
        let pantry = try await pantry(), app = pantry.app, actions = app.household.foodActions
        let key = try await pantry.mikePuts(PantryFixtures.byHand("Mike's stew"))
        #expect(await !actions.removeDeparted(key), "not while he lives there")
        #expect(await app.household.actions.takeOut(key.author))
        await pantry.turn()
        #expect(app.household.foods.entry(key)?.departedRecordName != nil)
        #expect(await actions.removeDeparted(key))
        await pantry.turn()
        #expect(app.household.foods.entry(key) == nil)
    }

    /// Reported for one of his foods, Mike is blocked: none of them shows, scans or is found, and a version she made stays.
    @Test func afterAReportNothingOfTheirsScans() async throws {
        let pantry = try await pantry(), app = pantry.app, actions = app.household.foodActions
        let key = try await pantry.mikePuts(PantryFixtures.scanned("Oat crunch cereal"))
        #expect(app.foodCatalog.scan(Self.code) != nil)
        actions.report(key, .spam)
        await HouseholdAppRig.wait { app.foodCatalog.scan(Self.code) == nil }
        #expect(app.foodCatalog.scan(Self.code) == nil && app.household.foods.entry(key) == nil)
        #expect(app.foodCatalog.results(for: "oat crunch", context: .userTyped).isEmpty)
    }

    // MARK: - The editor's contents

    @Test func theEditorReadsAndWritesAServing() throws {
        var draft = HouseholdFoodDraft(PantryFixtures.byHand("Stew"))
        #expect(draft.serving == AmountText.measure(130, unit: .gram))
        #expect(draft.food == draft.start, "opened and saved, nothing is different")
        draft.serving = "2 tbsp"
        #expect(draft.food?.servingSize == 2 && draft.food?.servingUnit == "tbsp" && draft.food?.servingDescription == nil)
        draft.serving = "a ladle"
        #expect(draft.food == nil, "a recipe adds up by it, so it has to be an amount")
        draft.serving = "½ cup"
        #expect(draft.food?.servingSize == 0.5 && draft.food?.servingUnit == "cup")
        draft.name = "  "
        #expect(draft.food == nil)
        // One serving in the label's own words takes any words.
        var labelled = HouseholdFoodDraft(FoodItem(name: "Cookies", servingSize: 1, servingUnit: "serving", macros: Macros(protein: 1, carbs: 20, fat: 5),
                                                   micronutrients: Micronutrients(), category: "", source: .manual, servingDescription: "2 cookies", tags: []))
        labelled.serving = "3 cookies (45 g)"
        #expect(labelled.food?.servingSize == 1 && labelled.food?.servingDescription == "3 cookies (45 g)")
        labelled.protein = .nan
        #expect(labelled.food == nil)
    }

    // MARK: - On disk

    @Test func whatWaitsIsKeptInTheHouseholdsFolderAndGoesWithIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hh-\(UUID().uuidString)", isDirectory: true)
        let place = HouseholdPlace(folder: folder), files = HouseholdFoodFiles(place: place)
        #expect(!files.saveFoodLedger(HouseholdFoodLedger()), "nothing is made where no household is")
        #expect(place.removeFoodActs(), "and nothing is there to remove")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var ledger = HouseholdFoodLedger()
        ledger.note(.random()) { $0.noteSharing(true, at: Date(timeIntervalSince1970: 1_800_000_000), startedFrom: Data([2])) }
        #expect(files.saveFoodLedger(ledger) && files.loadFoodLedger() == ledger)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("FoodLedger.json").path), "beside the recipes' one")
        #expect(place.removeFoodActs() && files.loadFoodLedger() == nil)
    }
}
