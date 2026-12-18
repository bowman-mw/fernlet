// HouseholdTableCookingStoreTests.swift
// How what somebody cooks gets on the household's table (household step 3b, spec section 19): when, from what, after which end of
// Fernlet, and never out of a decoy. Fernlet itself on both devices, no radio.

import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

@MainActor
@Suite(.serialized)
struct HouseholdTableCookingStoreTests {
    private let me = "mike"

    // MARK: - At the answer

    @Test func loggingPutsTheDishOnAndTheOthersGetIt() async throws {
        let home = try await HouseholdTableHome.make(), chili = home.recipe(me)
        home.cook(me, chili)
        let dish = try #require(home.app(me).cookingRunState?.dishMealID)
        #expect(home.onTable(me).isEmpty, "not before the answer")
        let meal = try #require(await home.log(me, chili, servings: 1.5))
        #expect(meal.id == dish, "the meal has the very id the dish goes by")
        #expect(home.onTable(me) == ["Turkey chili"])
        #expect(home.line(me, meal) == HouseholdTableLine(mealID: dish, isOn: true, meal: .dinner))
        let mine = try #require(home.board(me).table.dishes.first)
        #expect(mine.said == .had && mine.isMine && mine.yield == 4)
        #expect(home.radios[me].map { $0.changes > 0 } == true, "the radio is told")
        try await home.meet(me, "rae")
        let theirs = try #require(home.board("rae").table.dishes.first)
        #expect(theirs.name == "Turkey chili" && theirs.said == .nothing && theirs.content.recipe.notes.isEmpty, "with no private notes")
        #expect(theirs.content.recipe.id != chili.id)
    }

    /// What the tests here wait by: however long putting a dish on takes, `settled` ends after it.
    @Test func settledEndsAfterEveryCookThatIsBeingSettled() async {
        let keeping = HouseholdTableKeeping()
        var ended = 0
        for turns in [1, 500] {
            keeping.settle {
                for _ in 0 ..< turns { await Task.yield() }
                ended += 1
            }
        }
        await keeping.settled()
        #expect(ended == 2)
    }

    @Test func notNowPutsItOnTooWithAStripOfItsOwn() async throws {
        let home = try await HouseholdTableHome.make(), chili = home.recipe(me)
        home.cook(me, chili)
        let screen = UUID()
        home.app(me).cookingScreenAppeared(screen)
        home.app(me).householdCookNotLogged(of: chili.id, showsStrip: true)
        home.app(me).endCookingRun(ifFor: chili.id)
        await home.settle(me)
        #expect(home.onTable(me) == ["Turkey chili"])
        #expect(home.app(me).household.tableNotNow == nil, "not while the cooking screen is still going")
        home.app(me).cookingScreenDisappeared(screen)
        let strip = try #require(home.app(me).household.tableNotNow)
        #expect(strip.dish == "Turkey chili")
        #expect(home.actions(me).line(strip.mealID, nil) == HouseholdTableLine(mealID: strip.mealID, isOn: true, meal: nil))
        #expect(home.board(me).table.dishes.first?.said == .nothing && home.app(me).day.meals.isEmpty)
    }

    /// Pick 1: at the answer, or after a minute.
    @Test func aMinuteOnAllDonePutsItOnWithoutAnAnswer() async throws {
        let home = try await HouseholdTableHome.make(), chili = home.recipe(me)
        home.cook(me, chili)
        home.app(me).cookingScreenAppeared(UUID())
        let allDone = Task { await home.app(me).householdAllDoneIsUp(recipe: chili.id) }
        await home.settle(me)
        home.toFront(me)
        await home.settle(me)
        #expect(home.onTable(me).isEmpty && home.actions(me).cookLine(chili.id) == nil, "not a moment before")
        home.aMinutePassed = true
        await allDone.value
        #expect(home.onTable(me) == ["Turkey chili"])
        let line = try #require(home.actions(me).cookLine(chili.id))
        #expect(line.isOn && line.meal == nil)
        #expect(home.actions(me).cookLine(UUID()) == nil, "only this recipe's")
        // Answered after it: the same dish, and what the cook had is said.
        let meal = await home.log(me, chili)
        #expect(home.onTable(me) == ["Turkey chili"] && meal?.id == line.mealID && home.board(me).table.dishes.first?.said == .had)
    }

    @Test func leavingAllDoneBeforeTheMinutePutsNothingOnByItself() async throws {
        let home = try await HouseholdTableHome.make(), chili = home.recipe(me)
        home.cook(me, chili)
        home.app(me).cookingScreenAppeared(UUID())
        let allDone = Task { await home.app(me).householdAllDoneIsUp(recipe: chili.id) }
        await home.settle(me)
        allDone.cancel()
        await allDone.value
        home.aMinutePassed = true
        await home.settle(me)
        #expect(home.onTable(me).isEmpty)
    }

    @Test func withTheBasicsItIsOnlyOffered() async throws {
        let home = try await HouseholdTableHome.make(sharing: .basics)
        let meal = try #require(await home.cooked(me))
        #expect(home.onTable(me).isEmpty)
        let line = try #require(home.line(me, meal))
        #expect(!line.isOn && line.meal == .dinner && !line.isTooLong)
        #expect(await home.actions(me).turn(line))
        #expect(home.onTable(me) == ["Turkey chili"] && home.line(me, meal)?.isOn == true)
        await home.settle(me)
        #expect(home.board(me).table.dishes.first?.said == .had, "and what was logged before is said of it")
    }

    @Test func aMealLoggedOnARecipesPageIsOfferedAndNothingMore() async throws {
        let home = try await HouseholdTableHome.make(), app = home.app(me), chili = home.recipe(me)
        let meal = try #require(app.logRecipe(chili, mealType: .lunch))
        #expect(home.line(me, meal) == nil, "a meal logged anywhere else has nothing to do with the table")
        app.mayGoOnHouseholdTable(meal, of: chili)
        await home.settle(me)
        #expect(home.onTable(me).isEmpty)
        let line = try #require(home.line(me, meal))
        #expect(!line.isOn && line.meal == .lunch)
        #expect(await home.actions(me).turn(line))
        #expect(home.onTable(me) == ["Turkey chili"])
    }

    @Test func takeOffAndPutOnAgainIsTheSameDish() async throws {
        let home = try await HouseholdTableHome.make()
        let meal = try #require(await home.cooked(me))
        let key = home.board(me).table.dishes.first?.key
        #expect(await home.actions(me).turn(try #require(home.line(me, meal))))
        #expect(home.onTable(me).isEmpty && home.line(me, meal)?.isOn == false)
        #expect(await home.actions(me).turn(try #require(home.line(me, meal))))
        #expect(home.board(me).table.dishes.map(\.key) == [key].compactMap { $0 })
    }

    @Test func undoOfTheMealLeavesTheDish() async throws {
        let home = try await HouseholdTableHome.make()
        let meal = try #require(await home.cooked(me))
        #expect(home.app(me).deleteMeal(meal, loggedTo: home.app(me).todayKey))
        await home.settle(me)
        #expect(home.onTable(me) == ["Turkey chili"] && home.board(me).table.dishes.first?.said != .had)
    }

    @Test func withNobodyElseInItNothingGoesOnAndNoLineShows() async throws {
        let home = try await HouseholdTableHome.make(["mike", "mike/pad"])
        let meal = try #require(await home.cooked(me))
        #expect(home.onTable(me).isEmpty && home.line(me, meal) == nil && home.board(me).isOn)
        let chili = home.recipe(me)
        home.cook(me, chili)
        await home.notNow(me, chili)
        #expect(home.app(me).household.tableNotNow == nil, "and no strip after Not now")
    }

    @Test func aRecipeWithoutStepsGoesOnTheSameWay() async throws {
        let home = try await HouseholdTableHome.make(), bread = home.recipe(me, "Garlic bread", steps: 0), app = home.app(me)
        #expect(app.startCookingRun(bread) == nil)
        app.householdCookedWithoutSteps(bread, cookedServings: 2)
        let meal = try #require(await home.log(me, bread))
        #expect(home.onTable(me) == ["Garlic bread"] && home.line(me, meal)?.isOn == true)
        #expect(home.board(me).table.dishes.first?.yield == 2)
    }

    @Test func whatIsTooLongSaysSo() async throws {
        let home = try await HouseholdTableHome.make(), app = home.app(me)
        let long = app.addRecipe(name: "Everything stew", servings: 4, notes: "", ingredients: [ManualRecipeIngredientInput(name: "Turkey", quantity: 1, unit: "each", protein: 1, carbs: 1, fat: 1)],
                                 steps: (0 ..< 100).map { _ in RecipeStep(text: String(repeating: "Stir and wait. ", count: 50)) })
        app.householdCookedWithoutSteps(long, cookedServings: 4)
        let meal = try #require(await home.log(me, long))
        // Just over the 64 KB a dish may have. Every step is read for its tags first, which takes a moment for so many.
        for _ in 0 ..< 5 where home.line(me, meal) == nil { await HouseholdAppRig.wait { home.line(me, meal) != nil } }
        #expect(home.line(me, meal)?.isTooLong == true)
        #expect(home.onTable(me).isEmpty)
    }

    // MARK: - The recipe is gone, or Fernlet was

    /// Pick 3: with the recipe as it was cooked.
    @Test func aRecipeDeletedWhileItIsCookedStillGoesOn() async throws {
        let home = try await HouseholdTableHome.make(), chili = home.recipe(me, steps: 2), app = home.app(me)
        home.cook(me, chili)
        app.deleteRecipe(chili)
        await CookingIntentRunner.advance(directory: home.folders[me])
        home.toFront(me)
        await home.settle(me)
        #expect(app.finishedCookingRunAwaitingLog == nil, "there is nothing left to log")
        #expect(home.onTable(me) == ["Turkey chili"])
        #expect(home.board(me).table.dishes.first?.content.recipe.steps?.count == 2)
    }

    @Test func goneFromTheBookAndFromMemoryNothingGoesOn() async throws {
        let home = try await HouseholdTableHome.make(), chili = home.recipe(me)
        home.cook(me, chili)
        await home.kill(me)
        try await home.open(me)
        #expect(home.app(me).cookingRunState?.dishMealID != nil, "precondition")
        await home.settle(me)
        #expect(home.onTable(me).isEmpty)
    }

    /// Pick 2: a Lock Screen finish goes on at the next opening, and counts from when the cook finished.
    @Test func finishedOnTheLockScreenItGoesOnAtTheNextOpening() async throws {
        let home = try await HouseholdTableHome.make(), chili = home.recipe(me, steps: 2)
        home.cook(me, chili)
        let dish = try #require(home.app(me).cookingRunState?.dishMealID)
        home.app(me).householdLeftFront()
        await home.kill(me)
        await CookingIntentRunner.advance(directory: home.folders[me])
        let finishedAt = try #require(home.runFile(me)?.finishedAt)
        try await home.open(me, recipes: [chili])
        #expect(await HouseholdAppRig.wait { home.onTable(me) == ["Turkey chili"] })
        await home.settle(me)
        #expect(home.board(me).table.dishes.first?.cookedAt == finishedAt)
        let line = try #require(home.actions(me).cookLine(chili.id), "the card on Food says so")
        #expect(line.isOn && line.mealID == dish && home.app(me).finishedCookingRunAwaitingLog != nil)
        let meal = try #require(await home.log(me, chili))
        #expect(meal.id == dish && home.board(me).table.dishes.count == 1)
    }

    @Test func withTheBasicsTheCardOffersIt() async throws {
        let home = try await HouseholdTableHome.make(sharing: .basics), chili = home.recipe(me, steps: 2)
        home.cook(me, chili)
        home.app(me).householdLeftFront()
        await CookingIntentRunner.advance(directory: home.folders[me])
        home.toFront(me)
        await home.settle(me)
        #expect(home.onTable(me).isEmpty)
        let line = try #require(home.actions(me).cookLine(chili.id))
        #expect(!line.isOn && line.meal == nil)
    }

    /// The card goes after 6 hours, the dish stays for its 2 days: opened in between, it goes on, and the file goes then.
    @Test(arguments: [(hours: 10.0, goesOn: true), (49.0, false)]) func opened(_ after: (hours: Double, goesOn: Bool)) async throws {
        let home = try await HouseholdTableHome.make(), chili = home.recipe(me)
        home.cook(me, chili)
        var run = try #require(home.runFile(me))
        await home.kill(me)
        let then = Date().addingTimeInterval(-after.hours * 3_600)
        (run.finishedAt, run.updatedAt) = (then, then)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(run).write(to: try #require(home.folders[me]).appendingPathComponent("CookingRunState.json"))
        try await home.open(me, recipes: [chili])
        #expect(await HouseholdAppRig.wait { home.fileBytes(me) == nil }, "no file is left either way")
        #expect(home.app(me).cookingRunState == nil && home.onTable(me) == (after.goesOn ? ["Turkey chili"] : []))
    }

    /// A finished cook of 10 hours ago, in the file as it would be.
    private func agedRun(_ run: CookingRunState, in folder: URL) throws {
        var run = run
        let then = Date().addingTimeInterval(-10 * 3_600)
        (run.finishedAt, run.updatedAt) = (then, then)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try encoder.encode(run).write(to: folder.appendingPathComponent("CookingRunState.json"))
    }

    /// With no household, or out of it, the file of an abandoned cook goes after its 6 hours; paused, it waits.
    @Test func noFileWaitsForATableThereIsNot() async throws {
        let home = try await HouseholdTableHome.make(), app = home.app(me), chili = home.recipe(me)
        home.cook(me, chili)
        let run = try #require(home.runFile(me)), folder = try #require(home.folders[me])
        app.endCookingRun()
        // Paused for age: there is a household, and it may go on.
        app.ageAssurance.applyDetermination(lowerBound: nil, upperBound: nil, provenance: nil, hasCommunicationLimits: true)
        app.applyHouseholdGate()
        try agedRun(run, in: folder)
        home.toFront(me)
        await home.settle(me)
        #expect(home.fileBytes(me) != nil)
        app.ageAssurance.applyDetermination(lowerBound: 18, upperBound: nil, provenance: nil, hasCommunicationLimits: false)
        app.applyHouseholdGate()
        #expect(await app.leaveHousehold())
        try agedRun(run, in: folder)
        home.toFront(me)
        #expect(await HouseholdAppRig.wait { home.fileBytes(me) == nil }, "out of it")

        let elsewhere = uniqueAppGroupDirectory(), alone = makeTestStore(appGroupDirectory: elsewhere)
        try agedRun(run, in: elsewhere)
        alone.reconcileCookingRunFromAppGroup()
        alone.householdCameToFront()
        #expect(CookingRunStateStore(directory: elsewhere).read() == nil, "none here")
    }

    @Test func killedAtEachPointTheDishIsThereOnceOrNotAtAll() async throws {
        let home = try await HouseholdTableHome.make(), chili = home.recipe(me, steps: 2)
        // While it is cooked: the run goes on, with its dish.
        home.cook(me, chili)
        let dish = home.app(me).cookingRunState?.dishMealID
        await home.kill(me)
        try await home.open(me, recipes: [chili])
        #expect(home.app(me).cookingRunState?.dishMealID == dish && dish != nil && home.onTable(me).isEmpty)
        // On All done, unanswered: on the table at the next opening.
        home.app(me).cookingAdvanceStep()
        await home.kill(me)
        try await home.open(me, recipes: [chili])
        #expect(await HouseholdAppRig.wait { home.onTable(me) == ["Turkey chili"] })
        // Once it is on: there once, whatever is opened and answered.
        await home.kill(me)
        try await home.open(me, recipes: [chili])
        await home.notNow(me, chili)
        #expect(home.board(me).table.dishes.count == 1)
        // Taken off: it stays off, though the run was there to be looked at again.
        await home.kill(me)
        try await home.open(me, recipes: [chili])
        #expect(home.onTable(me) == ["Turkey chili"], "and it outlasts the process")
    }

    @Test func takenOffOnTheCardItStaysOffAtTheNextOpening() async throws {
        let home = try await HouseholdTableHome.make(), chili = home.recipe(me, steps: 2)
        home.cook(me, chili)
        await CookingIntentRunner.advance(directory: home.folders[me])
        home.toFront(me)
        await home.settle(me)
        #expect(await home.actions(me).turn(try #require(home.actions(me).cookLine(chili.id))))
        home.app(me).householdLeftFront()
        home.toFront(me)
        await home.settle(me)
        #expect(home.onTable(me).isEmpty && home.actions(me).cookLine(chili.id)?.isOn == false)
    }

    @Test func aCookOverMidnightIsLoggedWhereItBeganAndIsCookedWhenItEnded() async throws {
        let home = try await HouseholdTableHome.make(), chili = home.recipe(me), app = home.app(me)
        let yesterday = FernletDate.dayKey(for: Date().addingTimeInterval(-86_400))
        app.startCookingRun(chili, startDayKey: yesterday, cookedServings: 4)
        app.cookingAdvanceStep()
        let meal = try #require(await home.log(me, chili))
        #expect(app.loadDay(for: yesterday).meals.map(\.id) == [meal.id] && app.day.meals.isEmpty)
        let dish = try #require(home.board(me).table.dishes.first)
        #expect(abs(dish.cookedAt.timeIntervalSinceNow) < 60 && dish.said == .had)
        #expect(app.deleteMeal(meal, loggedTo: yesterday))
        await home.settle(me)
        #expect(home.board(me).table.dishes.first.map { $0.said != .had } == true, "and taken back from there")
    }

    @Test func aRecipeInsideAnotherGoesAlong() async throws {
        let home = try await HouseholdTableHome.make(), app = home.app(me), sauce = home.recipe(me, "Tomato sauce")
        var pasta = home.recipe(me, "Pasta bake")
        (pasta.id, pasta.name) = (UUID(), "Pasta with sauce")
        pasta.ingredients.append(RecipeIngredient(foodItemId: sauce.id, quantity: 1, unit: "serving"))
        app.addForkedRecipe(pasta)
        let content = app.householdDishContent(of: pasta)
        #expect(content.blocks.map(\.name) == ["Tomato sauce"])
        #expect(content.foods.contains { $0.name == "Turkey" })
    }

    // MARK: - A decoy, and no household

    /// Every byte of the file, but for the times and ids that differ from cook to cook anyway.
    private func shape(_ bytes: Data?) throws -> [String] {
        let object = try JSONSerialization.jsonObject(with: try #require(bytes)) as? [String: Any]
        return try #require(object).keys.sorted()
    }

    @Test func aDecoysFileIsThatOfSomebodyWithNoHousehold() async throws {
        let alone = makeTestStore(appGroupDirectory: uniqueAppGroupDirectory()), home = try await HouseholdTableHome.make()
        let folder = alone.appGroupDirectory, soup = alone.addRecipe(name: "Soup", servings: 2, notes: "", ingredients: [ManualRecipeIngredientInput(name: "Onion", quantity: 1, unit: "each", protein: 1, carbs: 9, fat: 0)], steps: [RecipeStep(text: "Serve")])
        let chili = home.recipe(me), app = home.app(me)
        func aloneBytes() throws -> Data { try Data(contentsOf: try #require(folder).appendingPathComponent("CookingRunState.json")) }
        alone.startCookingRun(soup, cookedServings: 2)
        let underWay = try shape(aloneBytes())
        alone.cookingAdvanceStep()
        let finished = try shape(aloneBytes())
        #expect(!finished.contains("dishMealID") && !finished.contains("cookedServings") && !finished.contains("finishedAt"))

        // Begun and finished in a decoy.
        app.duressSessionActive = true
        home.cook(me, chili)
        #expect(try shape(home.fileBytes(me)) == finished)
        app.endCookingRun()
        // Begun before it, found by it, and finished in it, here or on the Lock Screen.
        app.duressSessionActive = false
        app.startCookingRun(chili, cookedServings: 4)
        #expect(home.runFile(me)?.dishMealID != nil, "precondition")
        app.duressSessionActive = true
        #expect(try shape(home.fileBytes(me)) == underWay)
        await CookingIntentRunner.advance(directory: home.folders[me])
        app.reconcileCookingRunFromAppGroup()
        #expect(try shape(home.fileBytes(me)) == finished)
    }

    @Test func aCookMadeOrFinishedInADecoyNeverGoesOnLater() async throws {
        let home = try await HouseholdTableHome.make(), app = home.app(me), chili = home.recipe(me)
        for startsBefore in [false, true] {
            if startsBefore { app.startCookingRun(chili, cookedServings: 4) }
            app.duressSessionActive = true
            #expect(!home.board(me).isOn && app.householdTable == nil)
            if !startsBefore { app.startCookingRun(chili, cookedServings: 4) }
            app.cookingAdvanceStep()
            let early = Task { await app.householdAllDoneIsUp(recipe: chili.id) }
            home.aMinutePassed = true
            await early.value
            #expect(home.actions(me).cookLine(chili.id) == nil)
            app.duressSessionActive = false
            home.toFront(me)
            await home.settle(me)
            #expect(home.board(me).isOn && home.onTable(me).isEmpty, "not afterwards either (began before it: \(startsBefore))")
            #expect(home.actions(me).cookLine(chili.id) == nil)
            let meal = await home.log(me, chili)
            #expect(home.onTable(me).isEmpty && home.line(me, meal) == nil)
        }
    }

    @Test func answeredInADecoyItStaysOff() async throws {
        let home = try await HouseholdTableHome.make(), app = home.app(me), chili = home.recipe(me)
        home.cook(me, chili)
        let dish = try #require(app.cookingRunState?.dishMealID)
        app.duressSessionActive = true
        let meal = try #require(await home.log(me, chili))
        #expect(meal.id != dish, "the meal says nothing of a dish")
        app.duressSessionActive = false
        home.toFront(me)
        await home.settle(me)
        #expect(home.onTable(me).isEmpty && home.line(me, meal) == nil)
    }

    @Test func aRunFileOfTodaysAppStillOpens() throws {
        let json = #"{"finished":true,"recipeID":"D15E0000-0000-4000-8000-000000000001","recipeName":"Chili","startedAt":"2026-12-14T18:00:00Z","startedDayKey":"2026-12-14","stepIndex":0,"steps":[{"text":"Serve"}],"updatedAt":"2026-12-14T18:30:00Z"}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let run = try decoder.decode(CookingRunState.self, from: Data(json.utf8))
        #expect(run.dishMealID == nil && run.cookedServings == nil && run.finishedAt == nil && run.isFinished)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        #expect(String(bytes: try encoder.encode(run), encoding: .utf8) == json, "and is written as it was")
    }

    @Test func withoutAHouseholdNothingChanges() async throws {
        let home = try await HouseholdTableHome.make(isOn: false), app = home.app(me), chili = home.recipe(me)
        #expect(app.householdTable == nil && !home.board(me).isOn, "in a build that doesn't catch up in person")
        app.startCookingRun(chili, cookedServings: 4)
        #expect(app.cookingRunState?.dishMealID == nil && app.cookingRunState?.cookedServings == nil)
        app.cookingAdvanceStep()
        #expect(home.runFile(me)?.finishedAt == nil)
        let meal = await home.log(me, chili)
        #expect(app.day.meals.map(\.id) == [meal?.id].compactMap { $0 } && home.line(me, meal) == nil && home.fileBytes(me) == nil)
        app.mayGoOnHouseholdTable(try #require(meal), of: chili)
        #expect(app.householdTableKeeping.cooks.isEmpty && !home.board(me).showsCard && !home.board(me).showsAsk)
    }
}
