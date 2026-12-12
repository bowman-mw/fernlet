// TwoDeviceLossTests.swift
// FernletTests
//
// What one person loses by using a phone and an iPad on one Apple Account with iCloud sync on
// (2026-12-03). Every test says what SHOULD be true; the ones that do not hold yet name the loss.

import CoreData
import Foundation
import Testing
import CloudKitSync
import DiaryStore
import FernletDomainModel
import FernletFoundation
import FernletPersistence
import LocalPersistence
@testable import Fernlet

@MainActor
@Suite(.serialized)
struct TwoDeviceLossTests {
    private let today = FernletDate.dayKey(for: .now)

    // MARK: - 1. The recipe book, foods, goals, settings and friends travel as one record

    /// A recipe is added on each device before either has the other's.
    @Test(arguments: TwoDeviceCloud.Conflict.allCases)
    func aRecipeAddedOnEachDeviceStaysOnBoth(_ conflict: TwoDeviceCloud.Conflict) throws {
        let pair = try Pair(conflict, today: today)
        pair.edit(pair.phone) { $0.recipes.append(recipe("Chili")) }
        pair.edit(pair.ipad) { $0.recipes.append(recipe("Ramen")) }
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            #expect(Set(device.relaunch(todayKey: today).recipes.map(\.name)) == ["Toast", "Chili", "Ramen"])
        }
    }

    /// The iPad adds a recipe; the phone, which has not heard, only logs a meal.
    @Test(arguments: TwoDeviceCloud.Conflict.allCases)
    func aRecipeSurvivesTheOtherDeviceLoggingAMeal(_ conflict: TwoDeviceCloud.Conflict) throws {
        let pair = try Pair(conflict, today: today)
        pair.edit(pair.ipad) { $0.recipes.append(recipe("Ramen")) }
        pair.edit(pair.phone) { $0.day.meals.append(meal("Eggs")) }
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            let seen = device.relaunch(todayKey: today)
            #expect(seen.recipes.map(\.name).contains("Ramen"))
            #expect(seen.day.meals.map(\.name) == ["Eggs"])
        }
    }

    /// The iPad corrects a recipe; the phone, which has not heard, only logs a meal.
    @Test(arguments: TwoDeviceCloud.Conflict.allCases)
    func aRecipeEditSurvivesTheOtherDeviceLoggingAMeal(_ conflict: TwoDeviceCloud.Conflict) throws {
        let pair = try Pair(conflict, today: today)
        pair.edit(pair.ipad) {
            $0.recipes[0].notes = "Use rye"
            $0.recipes[0].updatedAt = Date()
        }
        pair.edit(pair.phone) { $0.day.meals.append(meal("Eggs")) }
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            #expect(device.relaunch(todayKey: today).recipes.map(\.notes) == ["Use rye"])
        }
    }

    /// The iPad deletes a recipe; the phone, which has not heard, only logs a meal.
    @Test(arguments: TwoDeviceCloud.Conflict.allCases)
    func aDeletedRecipeStaysDeleted(_ conflict: TwoDeviceCloud.Conflict) throws {
        let pair = try Pair(conflict, today: today)
        pair.edit(pair.ipad) { $0.recipes = [] }
        pair.edit(pair.phone) { $0.day.meals.append(meal("Eggs")) }
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            #expect(device.relaunch(todayKey: today).recipes.isEmpty)
        }
    }

    /// A food is made on each device (a scanned product, a typed food) before either has the other's.
    @Test(arguments: TwoDeviceCloud.Conflict.allCases)
    func aFoodMadeOnEachDeviceStaysOnBoth(_ conflict: TwoDeviceCloud.Conflict) throws {
        let pair = try Pair(conflict, today: today)
        pair.edit(pair.phone) { $0.foodItems.append(food("Oat bar")) }
        pair.edit(pair.ipad) { $0.foodItems.append(food("Rye loaf")) }
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            #expect(Set(device.relaunch(todayKey: today).foodItems.map(\.name)) == ["Oat bar", "Rye loaf"])
        }
    }

    /// Two different settings are changed, one on each device.
    @Test(arguments: TwoDeviceCloud.Conflict.allCases)
    func aSettingChangedOnEachDeviceKeepsBoth(_ conflict: TwoDeviceCloud.Conflict) throws {
        let pair = try Pair(conflict, today: today)
        pair.edit(pair.phone) { $0.settings.calorieTargetOverride = 2_100 }
        pair.edit(pair.ipad) { $0.settings.proteinTargetOverride = 140 }
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            let seen = device.relaunch(todayKey: today).settings
            #expect(seen.calorieTargetOverride == 2_100)
            #expect(seen.proteinTargetOverride == 140)
        }
    }

    /// A goal is set on the iPad; the phone, which has not heard, only logs a meal.
    @Test(arguments: TwoDeviceCloud.Conflict.allCases)
    func aGoalSurvivesTheOtherDeviceLoggingAMeal(_ conflict: TwoDeviceCloud.Conflict) throws {
        let pair = try Pair(conflict, today: today)
        pair.edit(pair.ipad) { $0.goals = [FitnessGoal(type: .strength, goal: "Squat 100", timeframe: "", metric: "")] }
        pair.edit(pair.phone) { $0.day.meals.append(meal("Eggs")) }
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            #expect(device.relaunch(todayKey: today).goals.map(\.goal) == ["Squat 100"])
        }
    }

    /// A person is blocked on the iPad; the phone, which has not heard, only logs a meal.
    @Test(arguments: TwoDeviceCloud.Conflict.allCases)
    func aBlockSurvivesTheOtherDeviceLoggingAMeal(_ conflict: TwoDeviceCloud.Conflict) throws {
        let pair = try Pair(conflict, today: today)
        pair.edit(pair.ipad) { $0.trustedProximityPeers[0].blockedAt = Date() }
        pair.edit(pair.phone) { $0.day.meals.append(meal("Eggs")) }
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            let peer = try #require(device.relaunch(todayKey: today).trustedProximityPeers.first)
            #expect(peer.blockedAt != nil)
        }
    }

    /// A meal logged on each device: both stay in the day, and both are offered as recent meals. The recent
    /// list stays in the one record (owner pick 2026-12-03), so the second half is a known limit.
    @Test(arguments: TwoDeviceCloud.Conflict.allCases)
    func recentMealsOfBothDevicesStay(_ conflict: TwoDeviceCloud.Conflict) throws {
        let pair = try Pair(conflict, today: today)
        let eggs = meal("Eggs"), soup = meal("Soup")
        pair.edit(pair.phone) { $0.day.meals.append(eggs); $0.recentMeals.insert(eggs, at: 0) }
        pair.edit(pair.ipad) { $0.day.meals.append(soup); $0.recentMeals.insert(soup, at: 0) }
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            let seen = device.relaunch(todayKey: today)
            #expect(Set(seen.day.meals.map(\.name)) == ["Eggs", "Soup"], "the day itself (G9)")
            withKnownIssue("recent meals stay in the one record: two writes before a sync keep one list", isIntermittent: true) {
                #expect(Set(seen.recentMeals.map(\.name)) == ["Eggs", "Soup"])
            }
        }
    }

    // MARK: - 1c. Rows of their own (Steps 2 and 3)

    /// An iPad still on an older build adds a recipe; the phone, on this build, takes it in.
    @Test func aRecipeAddedByAnOlderBuildIsTakenIn() throws {
        let pair = try Pair(.theLastToSyncWins, today: today)
        try writeAsOlderBuild(pair.ipad) { $0.recipes.insert(recipe("Ramen"), at: 0) }
        try pair.meet()
        #expect(pair.phone.relaunch(todayKey: today).recipes.map(\.name).contains("Ramen"))
    }

    /// An older build's stale copy, without a recipe deleted here, deletes nothing, and one with a recipe
    /// deleted here brings nothing back.
    @Test func anOlderBuildsStaleCopyNeitherDeletesNorBringsBack() throws {
        let pair = try Pair(.theLastToSyncWins, today: today)
        pair.edit(pair.phone) { $0.recipes.append(recipe("Chili")) }
        try pair.cloud.sync(pair.phone)
        pair.edit(pair.phone) { $0.recipes.removeAll { $0.name == "Toast" } }
        try pair.cloud.sync(pair.phone)
        // The older build never heard of either: its copy holds Toast and not Chili.
        try writeAsOlderBuild(pair.ipad) { $0.settings.hydrationTarget = 9 }
        try pair.meet()
        #expect(pair.phone.relaunch(todayKey: today).recipes.map(\.name) == ["Chili"])
    }

    /// A new iPad whose settings are all defaults never sets the phone's settings back.
    @Test func aNewDevicesDefaultsDoNotBeatTheOtherDevicesSettings() throws {
        let cloud = TwoDeviceCloud(conflict: .theLastToSyncWins)
        let phone = TwoDeviceCloud.Device(), ipad = TwoDeviceCloud.Device()
        var start = snapshot(recipes: [recipe("Chili")])
        start.settings.hydrationTarget = 8
        start.settings.calorieTargetOverride = 2_200
        #expect(phone.repository.saveSnapshot(start))
        try cloud.sync(phone)
        // The iPad is opened before anything arrives, and saves its defaults.
        var fresh = ipad.relaunch(todayKey: today)
        fresh.day.bottleCount = 1
        #expect(ipad.repository.saveSnapshot(fresh))
        try cloud.settle(ipad, phone)
        for device in [phone, ipad] {
            let seen = device.relaunch(todayKey: today)
            #expect(seen.settings.hydrationTarget == 8)
            #expect(seen.settings.calorieTargetOverride == 2_200)
            #expect(seen.recipes.map(\.name) == ["Chili"])
        }
    }

    /// A recipe deleted on one device and edited on the other before they meet stays deleted.
    @Test func aDeletionBeatsAnEditMadeBeforeItArrived() throws {
        let pair = try Pair(.theLastToSyncWins, today: today)
        pair.edit(pair.ipad) { $0.recipes = [] }
        pair.edit(pair.phone) {
            $0.recipes[0].notes = "More salt"
            $0.recipes[0].updatedAt = Date()
        }
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            #expect(device.relaunch(todayKey: today).recipes.isEmpty)
        }
    }

    /// The phone corrects a food and writes a recipe with a private note. The iPad, which has not heard, takes both from the
    /// person's household afterwards, as they were or without the note: nobody typed that, so it goes over neither.
    @Test func whatAHouseholdBringsGoesOverNoEdit() throws {
        let pair = try Pair(.theLastToSyncWins, today: today)
        var flour = food("Flour"), sauce = recipe("Sauce")
        pair.edit(pair.phone) { $0.foodItems.append(flour) }
        try pair.meet()
        sauce.notes = "Only hers"
        flour.macros.protein = 9
        pair.edit(pair.phone) {
            $0.foodItems = $0.foodItems.map { $0.id == flour.id ? flour : $0 }
            $0.recipes.append(sauce)
        }
        sauce.notes = ""
        sauce.updatedAt = Date()
        flour.macros.protein = 7
        pair.ipad.repository.itemsAreBrought(recipes: [sauce], foods: [flour])
        pair.edit(pair.ipad) {
            $0.foodItems = $0.foodItems.map { $0.id == flour.id ? flour : $0 }
            $0.recipes.append(sauce)
        }
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            let seen = device.relaunch(todayKey: today)
            #expect(seen.foodItems.first { $0.id == flour.id }?.macros.protein == 9)
            #expect(seen.recipes.first { $0.id == sauce.id }?.notes == "Only hers")
        }
        // Changed by the person before the save that writes it: an edit like any other.
        pair.ipad.repository.itemsAreBrought(recipes: [], foods: [flour])
        pair.edit(pair.ipad) {
            for index in $0.foodItems.indices where $0.foodItems[index].id == flour.id { $0.foodItems[index].macros.protein = 5 }
        }
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            #expect(device.relaunch(todayKey: today).foodItems.first { $0.id == flour.id }?.macros.protein == 5)
        }
    }

    /// One recipe edited on both before they meet: the later edit, whole, on both.
    @Test func theLaterEditOfOneRecipeWinsWhole() throws {
        let pair = try Pair(.theFirstToSyncWins, today: today)
        pair.edit(pair.phone) {
            $0.recipes[0].notes = "Earlier"
            $0.recipes[0].servings = 6
            $0.recipes[0].updatedAt = Date(timeIntervalSince1970: 1_790_000_000)
        }
        pair.edit(pair.ipad) {
            $0.recipes[0].notes = "Later"
            $0.recipes[0].updatedAt = Date(timeIntervalSince1970: 1_790_000_100)
        }
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            let seen = device.relaunch(todayKey: today).recipes
            #expect(seen.map(\.notes) == ["Later"])
            #expect(seen.map(\.servings) == [2], "two halves are never mixed")
        }
    }

    /// Delete Everything on the phone; the iPad's next save, made before it heard, brings no recipe back.
    @Test func afterDeleteEverythingTheOtherDevicesSaveBringsNoRecipeBack() throws {
        let pair = try Pair(.theLastToSyncWins, today: today)
        #expect(pair.phone.repository.purgeAllPersistedData())
        try pair.cloud.sync(pair.phone)
        pair.edit(pair.ipad) { $0.day.meals.append(meal("Eggs")) }
        try pair.meet()
        // The iPad's record copy may come back with its save, but it is only a copy: the rows are gone.
        #expect(pair.phone.relaunch(todayKey: today).recipes.isEmpty)
    }

    // MARK: - 1b. The same on one device, with nothing at stake between two records

    /// The iPad's recipe has ARRIVED on the phone; a save already waiting on the phone must not write
    /// over it. Nothing conflicts here: the phone's own reload saves first.
    @Test func aChangeThatArrivedSurvivesASaveThatWasWaiting() async throws {
        let pair = try Pair(.theFirstToSyncWins, today: today)
        let store = try await opened(pair.phone, in: pair)
        pair.edit(pair.ipad) { $0.recipes.append(recipe("Ramen")) }
        try pair.cloud.sync(pair.ipad)
        store.addMeal(from: "two eggs", type: .breakfast)
        try pair.cloud.pull(pair.phone)
        await settle { store.recipes.contains { $0.name == "Ramen" } }
        #expect(store.recipes.map(\.name).contains("Ramen"))
        #expect(!store.day.meals.isEmpty)
        #expect(pair.phone.relaunch(todayKey: today).recipes.map(\.name).contains("Ramen"))
    }

    /// The control: with nothing waiting on the phone, the iPad's recipe arrives and shows.
    @Test func aChangeThatArrivesWithNothingWaitingShows() async throws {
        let pair = try Pair(.theFirstToSyncWins, today: today)
        let store = try await opened(pair.phone, in: pair)
        pair.edit(pair.ipad) { $0.recipes.append(recipe("Ramen")) }
        try pair.cloud.sync(pair.ipad)
        try pair.cloud.pull(pair.phone)
        await settle { store.recipes.contains { $0.name == "Ramen" } }
        #expect(store.recipes.map(\.name).contains("Ramen"))
    }

    /// The same, the meal logged just AFTER the recipe arrived and before the phone has reloaded.
    @Test func aChangeThatArrivedSurvivesALogBeforeTheReload() async throws {
        let pair = try Pair(.theFirstToSyncWins, today: today)
        let store = try await opened(pair.phone, in: pair)
        pair.edit(pair.ipad) { $0.recipes.append(recipe("Ramen")) }
        try pair.cloud.sync(pair.ipad)
        try pair.cloud.pull(pair.phone)
        store.addMeal(from: "two eggs", type: .breakfast)
        await settle { store.recipes.contains { $0.name == "Ramen" } }
        #expect(store.recipes.map(\.name).contains("Ramen"))
        #expect(pair.phone.relaunch(todayKey: today).recipes.map(\.name).contains("Ramen"))
    }

    /// Opening the phone, where only Apple Health's steps moved (they are never stored in the synced
    /// record), must not write the synced record at all.
    @Test func aHealthReadingDoesNotRewriteTheSyncedRecord() async throws {
        let pair = try Pair(.theLastToSyncWins, today: today)
        let store = try await opened(pair.phone, in: pair)
        let before = try #require(blobStamp(pair.phone))
        store.updateHealthContext(HealthDailyContext(activity: HealthActivitySummary(steps: 4_200)))
        store.flushPendingSnapshotSave()
        #expect(try #require(blobStamp(pair.phone)) == before)
    }

    /// Opening the app a second time, with nothing new at all, must not write the synced record.
    @Test func openingTheAppAgainDoesNotRewriteTheSyncedRecord() async throws {
        let pair = try Pair(.theLastToSyncWins, today: today)
        _ = try await opened(pair.phone, in: pair)
        let before = try #require(blobStamp(pair.phone))
        let again = pair.phone.makeStore()
        try await Task.sleep(for: .seconds(2))
        again.flushPendingSnapshotSave()
        #expect(try #require(blobStamp(pair.phone)) == before)
    }

    /// The loss that follows: the iPad's recipe is in iCloud, and the phone is only opened.
    @Test func openingThePhoneDoesNotDropTheIPadsRecipe() async throws {
        let pair = try Pair(.theLastToSyncWins, today: today)
        _ = try await opened(pair.phone, in: pair)
        pair.edit(pair.ipad) { $0.recipes.append(recipe("Ramen")) }
        try pair.cloud.sync(pair.ipad)
        let store = pair.phone.makeStore()
        store.updateHealthContext(HealthDailyContext(activity: HealthActivitySummary(steps: 4_200)))
        store.flushPendingSnapshotSave()
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            #expect(device.relaunch(todayKey: today).recipes.map(\.name).contains("Ramen"))
        }
    }

    // MARK: - 2. Two first launches

    /// Both devices were used before sync was turned on, so each has a record of its own.
    @Test(arguments: TwoDeviceCloud.Conflict.allCases)
    func twoFirstLaunchesKeepBothBooks(_ conflict: TwoDeviceCloud.Conflict) throws {
        let cloud = TwoDeviceCloud(conflict: conflict)
        let phone = TwoDeviceCloud.Device(), ipad = TwoDeviceCloud.Device()
        #expect(phone.repository.saveSnapshot(snapshot(recipes: [recipe("Chili")])))
        #expect(ipad.repository.saveSnapshot(snapshot(recipes: [recipe("Ramen")])))
        try cloud.settle(phone, ipad)
        // Each opens, which is when the second record is found.
        for device in [phone, ipad] {
            var snapshot = device.relaunch(todayKey: today)
            snapshot.day.bottleCount += 1
            #expect(device.repository.saveSnapshot(snapshot))
        }
        try cloud.settle(phone, ipad)
        for device in [phone, ipad] {
            #expect(Set(device.relaunch(todayKey: today).recipes.map(\.name)) == ["Chili", "Ramen"])
        }
    }

    // MARK: - 3. An Undo or Adjust undone by an unrelated log

    /// The phone undoes a meal the iPad has loaded but not saved over; the iPad then logs something else.
    @Test func anUndoIsNotUndoneByAnUnrelatedLog() throws {
        let days = sharedDays()
        let toast = meal("Toast"), soup = meal("Soup")
        #expect(days.phone.upsert([write(FernletDay(date: today, meals: [toast]), at: 0)]))
        var onIPad = try #require(days.ipad.loadAll()[today])
        var onPhone = try #require(days.phone.loadAll()[today])
        onPhone.meals = []
        #expect(days.phone.upsert([write(onPhone, at: 10)]))
        onIPad.meals.append(soup)
        #expect(days.ipad.upsert([write(onIPad, at: 20)]))
        #expect(days.phone.loadAll()[today]?.meals.map(\.name) == ["Soup"])
    }

    /// The phone adjusts a meal the iPad has loaded but not saved over; the iPad then logs something else.
    @Test func anAdjustIsNotRevertedByAnUnrelatedLog() throws {
        let days = sharedDays()
        let toast = meal("Toast"), soup = meal("Soup")
        #expect(days.phone.upsert([write(FernletDay(date: today, meals: [toast]), at: 0)]))
        var onIPad = try #require(days.ipad.loadAll()[today])
        var onPhone = try #require(days.phone.loadAll()[today])
        onPhone.meals[0].name = "Toast with jam"
        #expect(days.phone.upsert([write(onPhone, at: 10)]))
        onIPad.meals.append(soup)
        #expect(days.ipad.upsert([write(onIPad, at: 20)]))
        #expect(Set(days.phone.loadAll()[today]?.meals.map(\.name) ?? []) == ["Toast with jam", "Soup"])
    }

    // MARK: - 4. What arrived is not shown

    /// Both devices log at once, so the phone's record wins and only the iPad's day row arrives.
    @Test func aMealThatArrivesWithoutTheRecordShows() async throws {
        let pair = try Pair(.theLastToSyncWins, today: today)
        let store = try await opened(pair.phone, in: pair)
        store.addMeal(from: "two eggs", type: .breakfast)
        store.flushPendingSnapshotSave()
        pair.edit(pair.ipad) { $0.day.meals.append(meal("Soup")) }
        try pair.cloud.sync(pair.ipad)
        try pair.cloud.sync(pair.phone)
        await settle { store.day.meals.contains { $0.name == "Soup" } }
        #expect(store.day.meals.contains { $0.name == "Soup" })
    }

    /// The control: an iPad meal arriving with the record does show.
    @Test func aMealThatArrivesWithTheRecordShows() async throws {
        let pair = try Pair(.theFirstToSyncWins, today: today)
        let store = try await opened(pair.phone, in: pair)
        pair.edit(pair.ipad) { $0.day.meals.append(meal("Soup")) }
        try pair.cloud.sync(pair.ipad)
        try pair.cloud.pull(pair.phone)
        await settle { store.day.meals.contains { $0.name == "Soup" } }
        #expect(store.day.meals.contains { $0.name == "Soup" })
    }

    /// A web recipe saved on the iPad is a row of its own and can arrive alone.
    @Test func aSavedRecipeThatArrivesAloneShows() async throws {
        let pair = try Pair(.theFirstToSyncWins, today: today)
        let store = try await opened(pair.phone, in: pair)
        let saved = SavedRecipeRepository(
            controller: pair.ipad.controller, legacyRepository: LegacySavedRecipeJSONRepository(fileURL: Self.scratchURL())
        )
        #expect(saved.upsert([webRecipe("Dumplings")]))
        try pair.cloud.sync(pair.ipad)
        try pair.cloud.pull(pair.phone)
        await settle { store.savedRecipes.contains { $0.name == "Dumplings" } }
        #expect(store.savedRecipes.contains { $0.name == "Dumplings" })
    }

    // MARK: - 5. A meal logged while a change is being loaded

    /// The iPad's change arrives and is being loaded (nothing is waiting to be saved on the phone); a
    /// meal is logged in that moment. Each round logs a little later into the load.
    @Test func noMealIsLostWhileAChangeIsBeingLoaded() async throws {
        let pair = try Pair(.theFirstToSyncWins, today: today)
        // A book big enough that loading it takes a moment.
        pair.edit(pair.phone) { $0.recipes += (0..<40_000).map { recipe("Recipe \($0)") } }
        try pair.meet()
        let store = try await opened(pair.phone, in: pair)
        for delay in [790, 850, 900] {
            pair.edit(pair.ipad) { $0.recipes.append(recipe("Ramen \(delay)")) }
            try pair.cloud.sync(pair.ipad)
            try pair.cloud.pull(pair.phone)
            try await Task.sleep(for: .milliseconds(delay))
            store.day.meals.append(meal("Bite \(delay)"))
            store.scheduleSnapshotSave()
            // A book this big takes seconds to read back from its rows.
            try await Task.sleep(for: .seconds(12))
            #expect(store.recipes.contains { $0.name == "Ramen \(delay)" }, "never arrived \(delay)")
            #expect(store.day.meals.contains { $0.name == "Bite \(delay)" }, "lost when logged \(delay) ms after it arrived")
            try pair.meet()
            try await Task.sleep(for: .seconds(2))
        }
    }

    // MARK: - 6. Cooking and water

    /// Cooked on the iPad, logged on the phone: the iPad's "Log this meal" says so, and stays.
    @Test func aFinishedCookAlreadyLoggedOnTheOtherDeviceSaysSo() throws {
        let pair = try Pair(.theFirstToSyncWins, today: today)
        let store = pair.ipad.makeStore()
        let chili = store.addRecipe(
            name: "Chili", servings: 2,
            ingredients: [ManualRecipeIngredientInput(name: "Onion", quantity: 1, unit: "each", protein: 1, carbs: 9, fat: 0)],
            steps: [RecipeStep(text: "Simmer")]
        )
        #expect(store.startCookingRun(chili, startDayKey: today) != nil)
        store.cookingAdvanceStep()
        let run = try #require(store.finishedCookingRunAwaitingLog)
        #expect(store.mealAlreadyLogged(sinceCooking: run) == nil)
        // The phone's meal, as the day's merge brings it in.
        store.day.meals.append(meal("Chili"))
        #expect(store.mealAlreadyLogged(sinceCooking: run)?.name == "Chili")
        #expect(store.finishedCookingRunAwaitingLog != nil, "a second helping can still be logged")
    }

    /// Water tapped on both devices adds up.
    @Test func waterTappedOnBothDevicesAddsUp() throws {
        let days = sharedDays()
        #expect(days.phone.upsert([write(FernletDay(date: today, bottleCount: 2), at: 0)]))
        var onPhone = try #require(days.phone.loadAll()[today])
        var onIPad = try #require(days.ipad.loadAll()[today])
        onPhone.bottleCount += 3
        onIPad.bottleCount += 1
        #expect(days.phone.upsert([write(onPhone, at: 10)]))
        #expect(days.ipad.upsert([write(onIPad, at: 20)]))
        #expect(days.phone.loadAll()[today]?.bottleCount == 6)
    }

    /// A care counter ("meditate 5×") tapped once on each device counts two (2026-12-11). Each tap is a mark
    /// of its own (`"<task id>#<token>"`), so the day merge, which keeps every distinct member, adds them up.
    @Test(arguments: TwoDeviceCloud.Conflict.allCases)
    func aCareCounterTappedOnBothDevicesAddsUp(_ conflict: TwoDeviceCloud.Conflict) throws {
        let pair = try Pair(conflict, today: today)
        let meditate = try careCounter(in: pair, target: 5)
        pair.edit(pair.phone) { $0.day.addCareTap(meditate) }
        pair.edit(pair.ipad) { $0.day.addCareTap(meditate) }
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            #expect(device.relaunch(todayKey: today).day.careTapCount(of: meditate) == 2)
        }
    }

    /// Three taps on each device of a counter of five: together they reach it, and the day reads five.
    @Test(arguments: TwoDeviceCloud.Conflict.allCases)
    func aCareCounterReachedTogetherReadsFull(_ conflict: TwoDeviceCloud.Conflict) throws {
        let pair = try Pair(conflict, today: today)
        let meditate = try careCounter(in: pair, target: 5)
        pair.edit(pair.phone) { snapshot in (0..<3).forEach { _ in snapshot.day.addCareTap(meditate) } }
        pair.edit(pair.ipad) { snapshot in (0..<3).forEach { _ in snapshot.day.addCareTap(meditate) } }
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            #expect(device.relaunch(todayKey: today).day.careTapCount(of: meditate) == 5)
        }
    }

    /// Starting a counter over on the phone takes the iPad's taps out too, once the phone has them.
    @Test(arguments: TwoDeviceCloud.Conflict.allCases)
    func aCareCounterStartedOverOnOneDeviceStartsOverOnBoth(_ conflict: TwoDeviceCloud.Conflict) throws {
        let pair = try Pair(conflict, today: today)
        let meditate = try careCounter(in: pair, target: 3)
        pair.edit(pair.phone) { $0.day.addCareTap(meditate) }
        pair.edit(pair.ipad) { $0.day.addCareTap(meditate) }
        try pair.meet()
        pair.edit(pair.phone) { $0.day.setCareTapCount(meditate, to: 0) }
        try pair.meet()
        for device in [pair.phone, pair.ipad] {
            let day = device.relaunch(todayKey: today).day
            #expect(day.careTapCount(of: meditate) == 0)
            #expect(!day.completedPersonalCareTaskIDs.contains(meditate.id))
        }
    }

    /// The marks an older build wrote (`#1`, `#2`) still count, and the new ones count by the prefix an
    /// older build reads them by; reaching the target still writes the plain done id.
    @Test func careCounterMarksStayReadableByOlderBuilds() {
        let meditate = PersonalCareTask.custom(label: "Meditate", group: "Anytime", dailyTarget: 3)
        var day = FernletDay(date: today)
        day.completedPersonalCareTaskIDs = [meditate.id + "#1", meditate.id + "#2"]
        #expect(day.careTapCount(of: meditate) == 2)
        day.addCareTap(meditate)
        #expect(day.completedPersonalCareTaskIDs.filter { $0.hasPrefix(meditate.id + "#") }.count == 3)
        #expect(day.completedPersonalCareTaskIDs.contains(meditate.id))
    }

    // MARK: - Fixtures

    /// A care counter of `target` taps added on the phone and synced to both.
    private func careCounter(in pair: Pair, target: Int) throws -> PersonalCareTask {
        let task = PersonalCareTask.custom(label: "Meditate", group: "Anytime", dailyTarget: target)
        pair.edit(pair.phone) { $0.settings.personalCareTasks.append(task) }
        try pair.meet()
        return task
    }

    /// A phone and an iPad that start in step: one recipe ("Toast") and one friend.
    @MainActor
    private final class Pair {
        let cloud: TwoDeviceCloud
        let phone = TwoDeviceCloud.Device()
        let ipad = TwoDeviceCloud.Device()
        private let today: String
        /// What each device's app holds in memory.
        private var memory: [ObjectIdentifier: FernletSnapshot] = [:]

        init(_ conflict: TwoDeviceCloud.Conflict, today: String) throws {
            cloud = TwoDeviceCloud(conflict: conflict)
            self.today = today
            var start = FernletSnapshot(
                todayKey: today, day: FernletDay(date: today), settings: FernletSettings(), recentMeals: [],
                previousJournals: [], memories: [], goals: [], workshop: WorkshopData()
            )
            start.recipes = [Self.recipe("Toast")]
            start.trustedProximityPeers = [ProximityTrustedPeerRecord(
                displayName: "Rae", fingerprint: "0A1B2C3D", signingPublicKey: Data([1, 2, 3]),
                keyAgreementPublicKey: Data([4, 5, 6]), mode: .friend
            )]
            #expect(phone.repository.saveSnapshot(start))
            try cloud.settle(phone, ipad)
            // Each opens once (taking the record's book into rows) and both sync again: the steady state.
            for device in [phone, ipad] { _ = device.relaunch(todayKey: today) }
            try cloud.settle(phone, ipad)
            for device in [phone, ipad] { memory[ObjectIdentifier(device)] = device.relaunch(todayKey: today) }
        }

        /// The person's change on `device`, over what its app holds, saved as the app saves it.
        func edit(_ device: TwoDeviceCloud.Device, _ change: (inout FernletSnapshot) -> Void) {
            guard var snapshot = memory[ObjectIdentifier(device)] else { return }
            change(&snapshot)
            #expect(device.repository.saveSnapshot(snapshot))
            memory[ObjectIdentifier(device)] = snapshot
        }

        /// The iPad syncs first, then the phone, then both again.
        func meet() throws {
            try cloud.settle(ipad, phone)
            for device in [phone, ipad] { memory[ObjectIdentifier(device)] = device.relaunch(todayKey: today) }
        }

        static func recipe(_ name: String) -> RecipeDefinition {
            RecipeDefinition(name: name, servings: 2, ingredients: [], source: MealLogSource.manual,
                             createdAt: Date(timeIntervalSince1970: 1_780_000_000),
                             updatedAt: Date(timeIntervalSince1970: 1_780_000_000))
        }
    }

    private func sharedDays() -> (phone: DayRecordRepository, ipad: DayRecordRepository) {
        let controller = PersistenceController(inMemory: true)
        return (DayRecordRepository(controller: controller, deviceKey: "phone"),
                DayRecordRepository(controller: controller, deviceKey: "ipad"))
    }

    private func write(_ day: FernletDay, at seconds: TimeInterval) -> DayRecordUpsert {
        DayRecordUpsert(day: day, updatedAt: Date(timeIntervalSince1970: 1_800_000_000 + seconds))
    }

    private func recipe(_ name: String) -> RecipeDefinition { Pair.recipe(name) }

    private func webRecipe(_ name: String) -> RecipeDefinition {
        var recipe = Pair.recipe(name)
        recipe.webImport = RecipeWebImport(
            sourceURLString: "https://example.com/dumplings", ingredientLines: ["flour"],
            macros: Macros(protein: 5, carbs: 30, fat: 4), micronutrients: Micronutrients()
        )
        return recipe
    }

    private func meal(_ name: String) -> Meal {
        Meal(name: name, mealType: .lunch, macros: Macros(protein: 10, carbs: 20, fat: 5), quality: .good,
             confidence: "high", note: "", source: "manual")
    }

    private func food(_ name: String) -> FoodItem {
        FoodItem(name: name, servingSize: 1, servingUnit: "each", macros: Macros(protein: 3, carbs: 20, fat: 4),
                 micronutrients: Micronutrients(), category: "Custom", source: .manual, tags: [])
    }

    private func snapshot(recipes: [RecipeDefinition]) -> FernletSnapshot {
        var snapshot = FernletSnapshot(
            todayKey: today, day: FernletDay(date: today), settings: FernletSettings(), recentMeals: [],
            previousJournals: [], memories: [], goals: [], workshop: WorkshopData()
        )
        snapshot.recipes = recipes
        return snapshot
    }

    private static func scratchURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("json")
    }

    /// `device`'s app, opened and left until its own first save is done and both devices are in step.
    private func opened(_ device: TwoDeviceCloud.Device, in pair: Pair) async throws -> FernletStore {
        let store = device.makeStore()
        try await Task.sleep(for: .milliseconds(1_500))
        store.flushPendingSnapshotSave()
        try pair.meet()
        // The reload that meeting may have started: 750 ms and the load.
        try await Task.sleep(for: .seconds(2))
        store.flushPendingSnapshotSave()
        try pair.meet()
        // `meet` relaunches each repository, which starts one more reload here: let it finish, or it
        // would show what a test means to arrive later.
        try await Task.sleep(for: .seconds(2))
        return store
    }

    /// Writes `device`'s record as a build from before the rows would: the whole record, without the marker
    /// that says its book slices are only a copy.
    private func writeAsOlderBuild(_ device: TwoDeviceCloud.Device, _ change: (inout LocalFernletDatabase) -> Void) throws {
        let context = device.controller.container.viewContext
        let request = NSFetchRequest<NSManagedObject>(entityName: "FernletDatabaseRecord")
        let record = try #require(try context.fetch(request).first)
        let payload = try #require(record.value(forKey: "payloadData") as? Data)
        var database = try RowPayloadCoders.makeDecoder().decode(LocalFernletDatabase.self, from: payload)
        change(&database)
        database.bookItemsInRows = 0
        record.setValue(try RowPayloadCoders.makeEncoder().encode(database), forKey: "payloadData")
        record.setValue(Date(), forKey: "updatedAt")
        try context.save()
    }

    /// The synced record's stamp in `device`'s store.
    private func blobStamp(_ device: TwoDeviceCloud.Device) -> Date? {
        let request = NSFetchRequest<NSManagedObject>(entityName: "FernletDatabaseRecord")
        let records = try? device.controller.container.viewContext.fetch(request)
        return records?.first?.value(forKey: "updatedAt") as? Date
    }

    /// Waits until `done`, at most five seconds: the reload waits 750 ms and the save a second.
    private func settle(_ done: () -> Bool) async {
        // R2: 50 tries, 100 ms apart.
        for _ in 0..<50 where !done() { try? await Task.sleep(for: .milliseconds(100)) }
        // One more save and reload round, so a late write that undoes it is seen too.
        try? await Task.sleep(for: .seconds(2))
    }
}
