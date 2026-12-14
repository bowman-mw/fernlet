import CloudKitSync
import DiaryStore
import FernletDomainModel
import FernletFoundation
import FoodCatalog
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// The store's planner and recipe book and an open household's groceries (household step 3c): what a dinner puts on the lists and
/// what it never says, and that today's List and planner are what they were with no household, with the part off and in a decoy.
/// Rae's phone is a real `FernletStore`; Mike is simulated.
@MainActor
@Suite(.serialized)
struct HouseholdStoreGroceriesTests {
    @MainActor
    private struct Kitchen {
        let house: SimHouse
        let app: FernletStore
        let runtime: HouseholdRuntime

        func settle() async { await runtime.desksSettled() }

        func turn() async {
            await runtime.refresher.pulledDown()
            await runtime.desksSettled()
            _ = await runtime.session.send(now: Date())
            await house.refresh(["mike"])
            await runtime.refresher.pulledDown()
            await runtime.desksSettled()
        }

        var shelf: HouseholdGroceryShelf { app.household.groceries.shelf }

        func said(_ lines: [HouseholdGroceryLine]) -> [String] {
            lines.map { line in
                let amount = HouseholdGroceryWording.amount(line.amount).map { " " + $0 } ?? ""
                return line.name + amount + (line.dinnerNames.isEmpty ? "" : " (\(line.dinnerNames.joined(separator: ", ")))")
            }
        }

        /// Every grocery row Mike's phone holds, as text.
        func mikesRows() async -> String {
            await house.phone("mike").session.replica.rows.values.filter { $0.header.kind.known == .grocery }
                .map { String(decoding: $0.bytes, as: UTF8.self) }.joined(separator: "\n")
        }
    }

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
        let runtime = try await HouseholdAppRig.open("rae", of: house, in: app, drawers: HouseholdDrawerFakeCloud())
        let kitchen = Kitchen(house: house, app: app, runtime: runtime)
        await kitchen.turn()
        #expect(await HouseholdAppRig.wait { app.household.groceries.isOn && app.household.model.sharing == sharing })
        return kitchen
    }

    private func input(_ name: String, _ quantity: Double, _ unit: String) -> ManualRecipeIngredientInput {
        ManualRecipeIngredientInput(name: name, quantity: quantity, unit: unit, protein: 2, carbs: 10, fat: 1)
    }

    /// A recipe of Rae's: 4 servings of three things.
    @discardableResult
    private func chili(in app: FernletStore, shared: Bool = false) -> RecipeDefinition {
        app.addRecipe(name: "Turkey chili", servings: 4, ingredients: [input("Onions", 200, "g"), input("Ground turkey", 1, "lb"), input("Olive oil, extra virgin", 2, "tbsp")],
                      startsShared: shared)
    }

    private func add(_ kitchen: Kitchen, _ recipe: UUID, cookFor: Int? = nil) async {
        #expect(kitchen.app.household.groceryActions.add([HouseholdGroceryPick(recipe: recipe, cookFor: cookFor)]) == .done)
        await kitchen.settle()
    }

    // MARK: - Dinners

    @Test func aSharedDinnerIsScaledAndNamed() async throws {
        let kitchen = try await kitchen(), app = kitchen.app, recipe = chili(in: app, shared: true)
        await kitchen.turn()
        await add(kitchen, recipe.id, cookFor: 8)
        #expect(kitchen.said(kitchen.shelf.everyones) == ["Onions 400 g (Turkey chili)", "Ground turkey 2 lb (Turkey chili)", "Olive oil, extra virgin 4 tbsp (Turkey chili)"])
        let choice = try #require(app.household.groceryActions.recipes().first { $0.recipe == recipe.id })
        #expect(choice.things == 3 && choice.cookFor == 4 && choice.alreadyOn?.times == 1 && choice.alreadyOn?.cookFor == 8)
        await kitchen.turn()
        #expect(await kitchen.mikesRows().contains("Turkey chili"))
    }

    /// The owner's pick of 2026-12-13: nothing on everyone's list says what she is cooking, not the recipe, not its id and not a
    /// recipe it uses.
    @Test func aDinnerThatIsHersIsNotNamedToAnybody() async throws {
        let kitchen = try await kitchen(), app = kitchen.app
        let pesto = app.addRecipe(name: "Mom's pesto", servings: 2, ingredients: [input("Basil", 40, "g"), input("Pine nuts", 30, "g")], startsShared: false)
        let food = try #require(app.prepareRecipeFood(for: pesto))
        var line = input("Mom's pesto", 1, RecipeUnit.serving.rawValue)
        line.selectedFoodItemId = food.id
        let pasta = app.addRecipe(name: "Friday pasta", servings: 4, ingredients: [input("Spaghetti", 400, "g"), line], startsShared: false)
        await add(kitchen, pasta.id, cookFor: 8)
        #expect(kitchen.said(kitchen.shelf.everyones) == ["Spaghetti 800 g", "Basil 40 g", "Pine nuts 30 g"], "what the pesto needs, not its name")
        await kitchen.turn()
        let rows = await kitchen.mikesRows()
        for secret in ["pesto", "pasta", pasta.id.uuidString.lowercased(), HouseholdItemID(uuid: pasta.id).hex, HouseholdItemID(uuid: pesto.id).hex] {
            #expect(!rows.contains(secret), "\(secret)")
        }
        #expect(rows.contains("Spaghetti"))
        #expect(app.household.groceryActions.recipes().first { $0.recipe == pasta.id }?.alreadyOn?.times == 1, "she is told it's on the list")
    }

    /// She takes the chili out of the household with no signal: the act waits, the row is live still, and nothing written from then
    /// on names it. Nor does a line that named it, once it is touched.
    @Test func aRecipeTakenOutOfflineIsNotNamedAnyMore() async throws {
        let kitchen = try await kitchen(), app = kitchen.app, recipe = chili(in: app, shared: true)
        await kitchen.turn()
        await add(kitchen, recipe.id)
        #expect(kitchen.said(kitchen.shelf.everyones).allSatisfy { $0.hasSuffix("(Turkey chili)") })
        // Fernlet comes to the front: what is done waits for a refresh.
        kitchen.runtime.desksCameToFront()
        let desk = try #require(app.householdRecipes), item = desk.shelf.item(ofBook: recipe.id)
        desk.stopSharing(recipe.id)
        await kitchen.settle()
        let replica = await kitchen.runtime.session.replica
        #expect(replica.visibleRows(of: .recipe).contains { $0.row.header.item == item }, "the household still has it")
        #expect(!desk.isShared(recipe.id) && desk.stoppedItems == [item])
        for line in kitchen.shelf.everyones { app.household.groceryActions.remove(line) }
        await kitchen.settle()
        await add(kitchen, recipe.id)
        #expect(kitchen.said(kitchen.shelf.everyones).allSatisfy { !$0.contains("chili") } && kitchen.shelf.everyones.count == 3)
        let rows = await kitchen.runtime.session.replica.rows.values.filter { $0.header.kind.known == .grocery }.map { String(decoding: $0.bytes, as: UTF8.self) }
        #expect(rows.allSatisfy { !$0.contains("Turkey chili") && !$0.contains(item.hex) })
    }

    @Test func withTheBasicsTheRestIsHersWithItsName() async throws {
        let kitchen = try await kitchen(.basics), app = kitchen.app, recipe = chili(in: app), actions = app.household.groceryActions
        actions.addBasic("Olive oil")
        await kitchen.settle()
        await add(kitchen, recipe.id)
        #expect(kitchen.said(kitchen.shelf.everyones) == ["Olive oil, extra virgin 2 tbsp"])
        #expect(kitchen.said(kitchen.shelf.mine) == ["Onions 200 g (Turkey chili)", "Ground turkey 1 lb (Turkey chili)"])
        #expect(actions.isBasic(["extra virgin olive oil"]) && !actions.isBasic(["Coconut oil"]))
        await kitchen.turn()
        let rows = await kitchen.mikesRows()
        #expect(!rows.contains("turkey") && !rows.contains("Onions") && !rows.contains("chili"))
    }

    @Test func aWebRecipeGoesOnAsThePageWroteIt() async throws {
        let kitchen = try await kitchen()
        let page = RecipeWebImport(sourceURLString: "https://example.com/oats", ingredientLines: ["1/2 cup rolled oats", "1 pinch salt"])
        let recipe = RecipeDefinition(name: "Overnight oats", servings: 2, ingredients: [], source: "web", createdAt: Date(), updatedAt: Date(), webImport: page)
        kitchen.app.addSavedRecipe(recipe)
        let saved = try #require(kitchen.app.savedRecipes.first { $0.name == "Overnight oats" })
        #expect(kitchen.app.household.groceryActions.recipes().first { $0.recipe == saved.id }?.cookFor == nil)
        await add(kitchen, saved.id)
        #expect(kitchen.said(kitchen.shelf.everyones).map { $0.replacingOccurrences(of: " (Overnight oats)", with: "") } == ["1/2 cup rolled oats", "1 pinch salt"])
    }

    /// From today to the end of the planner's week, each meal on its day; a day that has passed isn't offered, and one whose
    /// recipe isn't here is counted.
    @Test func theWeekIsHerOwnPlannerFromToday() async throws {
        let kitchen = try await kitchen(), app = kitchen.app, recipe = chili(in: app), calendar = Calendar.current
        let week = try #require(calendar.dateInterval(of: .weekOfYear, for: Date()))
        let second = try #require(calendar.date(byAdding: .day, value: 1, to: week.start)), now = try #require(calendar.date(byAdding: .hour, value: 9, to: second))
        func key(_ offset: Int) throws -> String { FernletDate.dayKey(for: try #require(calendar.date(byAdding: .day, value: offset, to: week.start))) }
        for offset in [0, 1, 6, 7] { app.planRecipe(recipe.id, mealType: offset == 6 ? .breakfast : nil, date: try key(offset)) }
        app.diary.planRecipe(UUID(), date: try key(2), householdRecipeName: "Somebody's soup")
        app.diary.planRecipe(UUID(), date: try key(0), householdRecipeName: "Yesterday's soup")
        let offered = app.householdGroceryWeek(now: now), days = offered.dinners.compactMap(\.day).map { FernletDate.dayKey(for: $0) }
        let expected = [try key(1), try key(6)]
        #expect(days == expected)
        #expect(offered.dinners.map(\.meal) == [nil, .breakfast] && offered.dinners.map(\.name) == ["Turkey chili", "Turkey chili"])
        #expect(Set(offered.dinners.map(\.id)).count == 2 && offered.missing == 1)
    }

    /// A recipe that is hers and uses one that isn't on this device can't go on whole: it is counted as one whose own recipe is
    /// missing is.
    @Test func aDinnerThatCanNotGoOnWholeIsCounted() async throws {
        let kitchen = try await kitchen(), app = kitchen.app
        let line = RecipeIngredient(foodItemId: UUID(), quantity: 1, unit: RecipeUnit.serving.rawValue, householdRecipeName: "Somebody's pesto")
        app.addSavedRecipe(RecipeDefinition(name: "Friday pasta", servings: 4, ingredients: [line], source: "manual", createdAt: Date(), updatedAt: Date()))
        let pasta = try #require(app.savedRecipes.first { $0.name == "Friday pasta" }), recipe = chili(in: app), actions = app.household.groceryActions
        // A new one starts in the household where most meals are shared: this one is hers.
        app.householdRecipes?.stopSharing(pasta.id)
        await kitchen.settle()
        for id in [pasta.id, recipe.id] { app.planRecipe(id, date: app.todayKey) }
        let week = app.householdGroceryWeek()
        #expect(week.dinners.map(\.recipe) == [recipe.id] && week.missing == 1)
        #expect(!actions.isWhole(pasta.id) && actions.isWhole(recipe.id))
        let needs = HouseholdGroceryThings(foods: { _ in [] }, recipe: { _ in nil }).needs(of: pasta, yield: nil, isShared: true)
        #expect(needs.isWhole && needs.things.map(\.name) == ["Somebody's pesto"], "one the household has goes on as its page says it")
    }

    /// A recipe that uses itself, or nests deeper than it may, ends, and says that it isn't whole.
    @Test func aRecipeThatLiesTooDeepIsNotWhole() {
        let id = UUID(), line = RecipeIngredient(foodItemId: id, quantity: 1, unit: RecipeUnit.serving.rawValue, householdRecipeName: "Itself")
        let recipe = RecipeDefinition(id: id, name: "Itself", servings: 1, ingredients: [line], source: "manual", createdAt: Date(), updatedAt: Date())
        let needs = HouseholdGroceryThings(foods: { _ in [] }, recipe: { _ in recipe }).needs(of: recipe, yield: nil, isShared: false)
        #expect(!needs.isWhole && needs.things.isEmpty)
    }

    // MARK: - What a refresh brought

    /// What somebody did to Everyone's shows as soon as the refresh brought it, and doesn't wait for the person's drawer, which the
    /// recipes read over the network first.
    @Test func everyonesListDoesNotWaitForTheDrawer() async throws {
        let kitchen = try await kitchen(), app = kitchen.app, held = HouseholdHeldDoor()
        _ = app.household.groceryActions.addTyped(HouseholdGroceryNew(name: "Milk"), .everyones)
        await kitchen.settle()
        await kitchen.turn()
        let milk = try #require(kitchen.shelf.everyones.first?.parts.first?.item)
        try await kitchen.house.removeJoint("mike", .grocery, milk)
        await kitchen.house.refresh(["mike"])
        let carrier = try #require(kitchen.runtime.carrier.drawer as? HouseholdDrawerFakeCarrier)
        await carrier.setDuringFetch { await held.wait() }
        await kitchen.runtime.refresher.pulledDown()
        #expect(await HouseholdAppRig.wait { kitchen.shelf.everyones.isEmpty }, "the drawer is still being read")
        #expect(await held.isWaitedAt)
        await held.open()
        await kitchen.settle()
    }

    // MARK: - The page's actions

    /// Just you takes nothing more: a dinner goes on neither list, and what was typed is refused.
    @Test func whatJustYouCanNotTakeIsRefused() async throws {
        let kitchen = try await kitchen(.basics), app = kitchen.app, recipe = chili(in: app), actions = app.household.groceryActions
        actions.addBasic("Olive oil")
        await kitchen.settle()
        let drawer = try #require(app.householdGroceries?.drawer), room = kitchen.shelf.justYouRoom - 1
        try await drawer.put(.answer, all: (0 ..< room).map { (item: HouseholdDrawerFixed.item($0), body: Data()) }, now: Date())
        app.householdGroceries?.householdChanged()
        await kitchen.settle()
        #expect(kitchen.shelf.justYouRoom == 1)
        #expect(actions.add([HouseholdGroceryPick(recipe: recipe.id, cookFor: nil)]) == .refused)
        #expect(actions.addTyped(HouseholdGroceryNew(name: "Tea"), .mine) == .done && actions.addTyped(HouseholdGroceryNew(name: "Coffee"), .mine) == .refused)
        await kitchen.settle()
        #expect(kitchen.shelf.everyones.isEmpty && kitchen.said(kitchen.shelf.mine) == ["Tea"])
    }

    /// The whole of Just you goes when a person leaves, also while groceries are off here: the copy is offered then too.
    @Test func theCopyBeforeLeavingIsThereWithGroceriesOff() async throws {
        let kitchen = try await kitchen(), app = kitchen.app
        _ = app.household.groceryActions.addTyped(HouseholdGroceryNew(name: "Cookies", amount: .text("1 box")), .mine)
        await kitchen.settle()
        let text = HouseholdGroceryWording.justYouList(app.household.groceries)
        #expect(text?.contains("- Cookies (1 box)") == true)
        #expect(await app.household.actions.setPart(.groceries, false))
        await kitchen.settle()
        #expect(!app.household.groceries.isOn && HouseholdGroceryWording.justYouList(app.household.groceries) == text)
        app.duressSessionActive = true
        app.applyHouseholdGate()
        #expect(HouseholdGroceryWording.justYouList(app.household.groceries) == nil)
    }

    @Test func theActionsReachTheLists() async throws {
        let kitchen = try await kitchen(), app = kitchen.app, actions = app.household.groceryActions
        actions.pageOpened()
        _ = actions.addTyped(HouseholdGroceryNew(name: "Milk", amount: .measure(1, unit: "each")), .everyones)
        _ = actions.addTyped(HouseholdGroceryNew(name: "Cookies", amount: .text("1 box")), .mine)
        await kitchen.settle()
        #expect(kitchen.said(kitchen.shelf.everyones) == ["Milk 1"] && kitchen.said(kitchen.shelf.mine) == ["Cookies 1 box"])
        let milk = kitchen.shelf.everyones[0]
        var edit = HouseholdGroceryEdit(milk)
        edit.name = "Oat milk"
        #expect(actions.save(milk, edit) == .done)
        await kitchen.settle()
        _ = actions.move(kitchen.shelf.mine[0])
        await kitchen.settle()
        #expect(kitchen.said(kitchen.shelf.everyones) == ["Oat milk 1", "Cookies 1 box"])
        actions.tick(kitchen.shelf.everyones[0])
        await kitchen.settle()
        actions.carryIn(.everyones, kitchen.shelf.everyonesBasket)
        await kitchen.settle()
        let board = app.household.groceries
        #expect(board.lastCarried == .everyones && board.carried[.everyones]?.wasEverything == false && kitchen.shelf.everyones.count == 1)
        actions.putBack(try #require(board.carried[.everyones]?.lines.first))
        await kitchen.settle()
        #expect(kitchen.said(kitchen.shelf.everyones) == ["Oat milk 1", "Cookies 1 box"])
        actions.remove(kitchen.shelf.everyones[0])
        await kitchen.settle()
        actions.pageClosed()
        #expect(app.household.groceries.carried.isEmpty && kitchen.shelf.everyones.count == 1)
        #expect(!app.household.groceries.syncNoteWasRead)
        actions.readSyncNote()
        #expect(app.household.groceries.syncNoteWasRead)
    }

    // MARK: - Today's List and planner

    /// With no household, with groceries off here and in a decoy there is no board, the planner and the shopping list say what they
    /// said, and no action does anything.
    @Test func withoutGroceriesTodaysPagesAreAsTheyWere() async throws {
        let alone = makeTestStore(), recipe = chili(in: alone)
        alone.planRecipe(recipe.id, date: alone.todayKey)
        alone.diary.planRecipe(UUID(), date: alone.todayKey, householdRecipeName: "Rae's soup")
        #expect(alone.household.groceries == HouseholdGroceryBoard() && !alone.household.groceries.isOn)
        let text = alone.groceryListText(for: alone.grocerySelections(forPlannedRecipeIDs: [recipe.id]))
        #expect(text.contains("- Ground turkey (1 lb)") && alone.missingDinnerCount(on: [alone.todayKey]) == 1)
        let actions = alone.household.groceryActions
        _ = actions.add([HouseholdGroceryPick(recipe: recipe.id, cookFor: nil)])
        actions.addBasic("Milk")
        #expect(actions.week() == HouseholdGroceryWeek() && actions.recipes().isEmpty && !actions.isBasic(["Milk"]))

        let kitchen = try await kitchen(), app = kitchen.app, hers = chili(in: app)
        app.planRecipe(hers.id, date: app.todayKey)
        let before = app.groceryListText(for: app.grocerySelections(forPlannedRecipeIDs: [hers.id]))
        #expect(before == alone.groceryListText(for: alone.grocerySelections(forPlannedRecipeIDs: [recipe.id])), "an open household changes nothing of it")
        _ = app.household.groceryActions.addTyped(HouseholdGroceryNew(name: "Milk"), .everyones)
        await kitchen.settle()
        #expect(await app.household.actions.setPart(.groceries, false))
        await kitchen.settle()
        #expect(!app.household.groceries.isOn && kitchen.shelf.everyones.isEmpty)
        #expect(app.groceryListText(for: app.grocerySelections(forPlannedRecipeIDs: [hers.id])) == before)
        #expect(await app.household.actions.setPart(.groceries, true))
        await kitchen.turn()
        #expect(kitchen.said(kitchen.shelf.everyones) == ["Milk"])
    }

    /// After the duress code there is no Groceries, nothing is written, and nothing says that a dinner was a household's.
    @Test func aDecoyHasNoneOfIt() async throws {
        let kitchen = try await kitchen(), app = kitchen.app, actions = app.household.groceryActions
        _ = actions.addTyped(HouseholdGroceryNew(name: "Milk"), .everyones)
        await kitchen.settle()
        app.diary.planRecipe(UUID(), date: app.todayKey, householdRecipeName: "Mike's soup")
        #expect(app.missingDinnerCount(on: [app.todayKey]) == 1 && app.household.groceries.isOn)
        let milk = kitchen.shelf.everyones[0], rows = await kitchen.runtime.session.replica.rows
        app.duressSessionActive = true
        app.applyHouseholdGate()
        #expect(app.householdGroceries == nil && app.household.groceries == HouseholdGroceryBoard())
        #expect(app.missingDinnerCount(on: [app.todayKey]) == 0, "the list would say that there is a household")
        actions.tick(milk)
        _ = actions.addTyped(HouseholdGroceryNew(name: "Eggs"), .everyones)
        _ = actions.addTyped(HouseholdGroceryNew(name: "Eggs"), .mine)
        actions.addBasic("Milk")
        actions.readSyncNote()
        #expect(actions.save(milk, HouseholdGroceryEdit(milk)) == .done && actions.week() == HouseholdGroceryWeek())
        await kitchen.settle()
        app.refreshHouseholdGroceryBoard()
        app.refreshHouseholdRecipeBoard()
        #expect(app.household.groceries == HouseholdGroceryBoard())
        #expect(await kitchen.runtime.session.replica.rows == rows)
    }

    /// Delete Everything stops the desk, and what it noted on this device goes with the household's folder.
    @Test func nothingIsLeftOfIt() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("groceries-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let place = HouseholdPlace(folder: folder), files = HouseholdGroceryFiles(place: place)
        #expect(!files.saveGroceryNotes(HouseholdGroceryNotes()), "nothing is made where no household is")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var notes = HouseholdGroceryNotes()
        notes.note(HouseholdGroceryFor(recipe: .random(), name: "Turkey chili", cookFor: 4), batch: .random(), minute: 1)
        #expect(files.saveGroceryNotes(notes) && files.loadGroceryNotes() == notes)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("GroceryNotes.json").path))
        #expect(place.removeGroceryNotes() && files.loadGroceryNotes() == nil && place.removeGroceryNotes())

        let kitchen = try await kitchen(), app = kitchen.app, desk = try #require(app.householdGroceries)
        _ = app.household.groceryActions.addTyped(HouseholdGroceryNew(name: "Milk"), .mine)
        #expect(await app.closeHouseholdForWipe())
        #expect(app.householdGroceries == nil && kitchen.runtime.groceries == nil && app.household.groceries == HouseholdGroceryBoard())
        desk.addTyped("Eggs", to: .mine)
        await desk.settled()
        #expect(desk.onChanged == nil)
    }
}

/// Keeps whoever comes to it waiting until it is opened.
private actor HouseholdHeldDoor {
    private(set) var isWaitedAt = false
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        isWaitedAt = true
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        for one in waiting { one.resume() }
        waiting = []
    }
}
