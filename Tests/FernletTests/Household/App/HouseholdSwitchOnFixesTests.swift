import DiaryStore
import FernletDomainModel
import FoodCatalog
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold
@testable import CloudKitSync

/// What the switch-on review (2026-12-16) found, each on the app's real store: the silent wipe that owed iCloud nothing, a
/// dish's sauce lost from a version of it, the off switch, a household that can't be opened, and a leaving not sent yet.
@MainActor
@Suite(.serialized)
struct HouseholdSwitchOnFixesTests {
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


    // MARK: - A dish and its sauce

    /// `apart`: the sauce is an item of its own that Mike then takes out; else it travels inside the pasta. `swaps`: saved as
    /// a swap, else as My version.
    @Test(arguments: [false, true], [false, true]) func aVersionOfADishKeepsItsSauce(_ apart: Bool, _ swaps: Bool) async throws {
        let k = try await kitchen(), app = k.app
        let tomato = KitchenFixtures.food("Tomato", protein: 10), penne = KitchenFixtures.food("Penne", protein: 12)
        let sauce = KitchenFixtures.recipe("Sauce", [tomato])
        let stand = try #require(RecipeFood.make(for: sauce, foodItems: [tomato]))
        var pasta = KitchenFixtures.recipe("Pasta", [penne])
        pasta.servings = 1
        pasta.ingredients.append(RecipeIngredient(foodItemId: sauce.id, quantity: 1, unit: "serving"))
        if apart { try await k.mikePuts(sauce, [tomato]) }
        try await k.mikePuts(pasta, [penne, tomato, stand], blocks: apart ? [] : [sauce])
        let shown = try #require(app.recipeOnScreen(pasta.id, isSaved: false)), before = app.macroTotals(for: shown).protein
        #expect(before == 29, "200 g of penne and a serving of sauce")
        app.household.holdRecipe(pasta.id)
        app.publishHouseholdFoods()
        let madeID: UUID
        if swaps {
            var fork = shown
            fork.id = UUID()
            app.addForkedRecipe(fork)
            madeID = fork.id
        } else {
            let key = try #require(app.household.recipes.entry(pasta.id)?.key), draft = try #require(app.householdVersionDraft(of: key))
            let made = app.addRecipe(name: "My pasta", servings: 1, ingredients: draft.seed.ingredients, steps: draft.seed.steps,
                                     startsShared: false, isTheirWords: true)
            app.household.recipeActions.versionSaved(made, draft)
            madeID = made.id
        }
        app.household.letGoOfRecipe(pasta.id)
        if apart { try await k.mikeTakesOut(sauce.id) }
        app.publishHouseholdFoods()
        func check(_ when: String) throws {
            let saved = try #require(app.recipes.first { $0.id == madeID }), foods = app.foods(of: saved)
            #expect(Set(foods.map(\.name)) == ["Penne", "Sauce"] && app.macroTotals(for: saved).protein == before,
                    "\(when): \(foods.map(\.name)), \(app.macroTotals(for: saved).protein) g of \(before)")
            #expect(app.editorRows(for: saved, foods: foods).count == 2, "\(when): the editor keeps the line")
        }
        try check("after the page closed")
        // Saved again from the editor, as somebody does who fixes a typo.
        let saved = try #require(app.recipes.first { $0.id == madeID })
        app.updateRecipe(saved, name: "My pasta 2", servings: 1, ingredients: app.editorRows(for: saved, foods: app.foods(of: saved)), steps: [])
        try check("after an edit")
        // This device forgets the household: the person's own recipe still adds up.
        #expect(await app.forgetHouseholdHere())
        app.publishHouseholdFoods()
        try check("after the household went")
    }

    /// While the household has the sauce, a recipe that uses it follows it: the copy kept beside it is for later.
    @Test func aSharedSauceIsStillFollowed() async throws {
        let k = try await kitchen(), app = k.app
        var tomato = KitchenFixtures.food("Tomato", protein: 10)
        let sauce = KitchenFixtures.recipe("Sauce", [tomato])
        try await k.mikePuts(sauce, [tomato])
        let stand = try #require(app.foodCatalog.items(ids: [sauce.id]).first)
        let mine = app.addRecipe(name: "Mine", servings: 1, ingredients: [ManualRecipeIngredientInput(name: "Sauce", selectedFoodItemId: stand.id, quantity: 1, unit: "serving")])
        #expect(app.recipes.first { $0.id == mine.id }?.ingredients.first?.foodItemId == sauce.id, "the link stays")
        let before = app.macroTotals(for: try #require(app.recipes.first { $0.id == mine.id })).protein
        tomato.macros = Macros(protein: 20, carbs: 0, fat: 0)
        try await k.mikePuts(sauce, [tomato])
        #expect(app.macroTotals(for: try #require(app.recipes.first { $0.id == mine.id })).protein > before, "his correction arrives")
    }

    // MARK: - The silent wipe

    /// Closing the household deletes the file that says whose account it is, so what is owed is written down first.
    @Test func aSilentWipeOwesTheAccountItsHousehold() async throws {
        let file = try #require(HouseholdCloudStateFile.standard()), old = file.load()
        let owed = HouseholdWipeDefaults(suiteName: nil), oldOwed = owed.load()
        defer {
            if let old { _ = file.save(old) } else { _ = file.wipe() }
            _ = owed.update { _ in oldOwed }
        }
        _ = owed.update { _ in [] }
        _ = file.wipe()
        #expect(!HouseholdWipe.begin(silently: true).isOwed || HouseholdPlace.standard?.storeExists == true, "no household here: none looked for")
        _ = owed.update { _ in [] }
        var state = HouseholdCloudState(shelf: "probe")
        state.account = "_probe"
        _ = file.save(state)
        let note = HouseholdWipe.begin(silently: true)
        _ = await HouseholdCloud.transport(mayContinue: { false })?.wipe()
        #expect(HouseholdCloud.knownAccount == nil, "closed: the file is gone")
        #expect(note.isOwed && note.isWritten && note.knownAccount == "_probe")
        #expect(HouseholdCloud.wipeIsPending, "and the next opening tries again")
    }

    /// The store asks before it closes the household, and hands what it was told to the wipe.
    @Test func deleteEverythingAsksBeforeItClosesTheHousehold() async throws {
        let k = try await kitchen(), app = k.app
        let note = HouseholdWipeNote(tapped: Date(), knownAccount: "_a", isOwed: true, isWritten: true)
        var wasOpen: Bool?, handed: HouseholdWipeNote?
        app.householdWipeBeginsHook = { [weak app] in
            wasOpen = app?.householdRuntime != nil
            return note
        }
        app.householdWipeHook = { [weak app] in
            handed = app?.householdWipeNote
            return app?.householdRuntime == nil
        }
        _ = await app.deleteAllData(includingHealthKitSamples: false)
        #expect(wasOpen == true && handed == note)
        #expect(app.householdWipeNote == nil)
    }

    // MARK: - The off switch

    @Test func aBuildWithHouseholdsOffPausesTheOneHere() async throws {
        let k = try await kitchen(), app = k.app
        #expect(k.runtime.gate.isOpen)
        app.household.isPausedForTesting = true
        app.applyHouseholdGate()
        #expect(!k.runtime.gate.isOpen && !app.householdAccountSwitch.isOn, "nothing is read or sent")
        #expect(app.householdGateInputs.agePause == .switchedOff && !app.householdJoiningIsOn)
        app.refreshHouseholdSnapshot()
        #expect(await HouseholdAppRig.wait { app.household.model.standing == .pausedByAge(.switchedOff) })
        #expect(app.listsHouseholdInSettings && app.settingsSearchRequirementsMet.contains(.householdHere), "its page stays")
        #expect(app.householdRuntime != nil, "nothing is deleted")
        #expect(await app.leaveHousehold(), "and it can be left")
        app.household.isPausedForTesting = false
        app.applyHouseholdGate()
        #expect(k.runtime.gate.isOpen, "switched on again, it goes on")
    }

    @Test func anAgePauseIsSaidBeforeTheSwitch() {
        let source = try? RepoRoot.source("FernletKit/Sources/FernletDomainModel/HouseholdAccount.swift")
        #expect(source?.contains(/isPaused: Bool \{\s+#if DEBUG\s+false\s+#else\s+!isSwitchedOn\s+#endif/) == true, "one flag is the off switch")
    }

    // MARK: - A household that can't be opened

    @Test func oneThatCannotBeOpenedIsNeverNoHousehold() async throws {
        let app = HouseholdAppRig.store(identity: TestHouseholdIdentity(), cloud: HouseholdFakeCloud(), client: "a")
        app.householdCouldNotOpen(HouseholdLocalStoreError.secretsUnavailable)
        #expect(app.household.model.standing == .noHousehold && app.householdIsInAHousehold, "read again at the next opening; none over it meanwhile")
        app.householdCouldNotOpen(HouseholdLocalStoreError.damaged)
        #expect(app.household.model.standing == .needsKeys)
        #expect(app.householdIsInAHousehold && !app.householdAnswersNoAsk, "meeting somebody who lives there still helps")
        #expect(await app.startHousehold(name: "New", sharing: .basics, people: [], goOnAnyway: true) == .notNow)
        #expect(await app.leaveHousehold())
        #expect(app.household.model.standing == .noHousehold && !app.householdIsInAHousehold)
    }

    @Test func oneThatBeginsTakesTheOldOnesPlacesAwayFirst() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["mike", "rae"])
        let rae = await house.phone("rae")
        let app = HouseholdAppRig.store(identity: rae.identity, cloud: house.cloud, client: "rae-app", member: rae.member)
        var steps: [String] = []
        app.householdRuntimeMaker.wipePlaces = { steps.append("wiped"); return true }
        app.householdRuntimeMaker.store = { steps.append("store"); return try HouseholdLocalStore(inMemory: true) }
        app.householdCouldNotOpen(HouseholdLocalStoreError.damaged)
        _ = try await HouseholdAppRig.open("rae", of: house, in: app)
        #expect(steps == ["wiped", "store"])
        #expect(!app.household.couldNotOpen)
        _ = try await HouseholdAppRig.open("rae", of: house, in: app)
        #expect(steps == ["wiped", "store", "store"], "an open one is emptied through its own store")
    }

    // MARK: - A leaving not sent yet

    @Test func noOtherHouseholdBeginsBeforeTheLeavingIsSent() async throws {
        let k = try await kitchen(), app = k.app
        let rae = await k.house.phone("rae").member.bytes
        await k.house.cloud.setFullStorage(rae, true)
        #expect(await app.leaveHousehold())
        #expect(await HouseholdAppRig.wait { app.household.model.standing == .out(.leftHere) })
        #expect(app.household.model.leavingIsUnsent && app.householdIsInAHousehold)
        #expect(await app.startHousehold(name: "New", sharing: .basics, people: [], goOnAnyway: true) == .notNow)
        await k.house.cloud.setFullStorage(rae, false)
        await k.runtime.refresher.pulledDown()
        app.refreshHouseholdSnapshot()
        #expect(await HouseholdAppRig.wait { !app.household.model.leavingIsUnsent })
        #expect(!app.householdIsInAHousehold, "the others were told")
    }
}
