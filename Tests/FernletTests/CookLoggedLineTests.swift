// CookLoggedLineTests.swift
// FernletTests
//
// "You logged Chili at 6:40 PM." near a finished cook's "Log this meal" (owner, 2026-12-03): which meal the
// line speaks of, when there is none, and how its time is written.

import Foundation
import Testing
import FernletDomainModel
import FernletFoundation
@testable import Fernlet

@MainActor
@Suite(.serialized)
struct CookLoggedLineTests {
    /// This test's own run file, so a suite running at the same time can't race it.
    private let cookingDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("CookLoggedLineTests-\(UUID().uuidString)", isDirectory: true)

    // MARK: - Which meal

    /// Cooked on the iPad, logged on the phone: the meal the day's merge brings in is found, and the offer
    /// to log stays.
    @Test func aMealOfTheRecipesNameLoggedAfterTheCookBeganIsFound() throws {
        let store = try cooked("Chili")
        let run = try #require(store.finishedCookingRunAwaitingLog)
        #expect(store.mealAlreadyLogged(sinceCooking: run) == nil)

        let logged = meal("Chili", at: run.startedAt.addingTimeInterval(600))
        store.day.meals.append(logged)
        #expect(store.mealAlreadyLogged(sinceCooking: run)?.id == logged.id)
        #expect(store.finishedCookingRunAwaitingLog != nil)
    }

    /// "Log this meal" as the app does it: the meal it writes is the meal the line would name.
    @Test func theRecipesOwnLogIsFound() throws {
        let store = try cooked("Chili")
        let run = try #require(store.finishedCookingRunAwaitingLog)
        let recipe = try #require(store.recipeForActiveCookingRun())
        let logged = try #require(store.logRecipe(recipe, mealType: .dinner, date: run.startedDayKey))
        #expect(store.mealAlreadyLogged(sinceCooking: run)?.id == logged.id)
    }

    /// Spaces at the ends, capitals and accents don't tell two names apart; a longer name does.
    @Test(arguments: [("Ragù", "  ragu ", true), ("Ragù", "RAGÙ", true), ("Ragù", "Ragù with penne", false), ("Ragù", "", false)])
    func namesAreComparedTrimmedAndFolded(recipe: String, logged: String, isSame: Bool) throws {
        let store = try cooked(recipe)
        let run = try #require(store.finishedCookingRunAwaitingLog)
        store.day.meals.append(meal(logged, at: run.startedAt))
        #expect((store.mealAlreadyLogged(sinceCooking: run) != nil) == isSame)
    }

    /// The same dish eaten earlier in the day is not this cook's; one logged as the cook began is.
    @Test func aMealFromBeforeTheCookIsNotIt() throws {
        let store = try cooked("Chili")
        let run = try #require(store.finishedCookingRunAwaitingLog)
        store.day.meals.append(meal("Chili", at: run.startedAt.addingTimeInterval(-1)))
        #expect(store.mealAlreadyLogged(sinceCooking: run) == nil)
        store.day.meals.append(meal("Chili", at: run.startedAt))
        #expect(store.mealAlreadyLogged(sinceCooking: run)?.loggedAt == run.startedAt)
    }

    /// A day read back from its row keeps whole seconds: a meal logged in the second the cook began counts.
    @Test func aMealStoredToTheWholeSecondStillCounts() throws {
        let store = try cooked("Chili")
        var run = try #require(store.finishedCookingRunAwaitingLog)
        let second = Date(timeIntervalSinceReferenceDate: 800_000_000)
        run.startedAt = second.addingTimeInterval(0.6)
        store.day.meals.append(meal("Chili", at: second))
        #expect(store.mealAlreadyLogged(sinceCooking: run)?.loggedAt == second)
    }

    /// Logged twice: the newest, whatever order the day holds them in.
    @Test func theNewestMealIsTheOne() throws {
        let store = try cooked("Chili")
        let run = try #require(store.finishedCookingRunAwaitingLog)
        let newest = meal("Chili", at: run.startedAt.addingTimeInterval(1_200))
        store.day.meals.append(newest)
        store.day.meals.append(meal("Chili", at: run.startedAt.addingTimeInterval(60)))
        #expect(store.mealAlreadyLogged(sinceCooking: run)?.id == newest.id)
    }

    /// A cook that crossed midnight logs to the day it began: that day is read, and today's is not.
    @Test func theDayTheCookBeganIsTheOneRead() throws {
        let yesterday = FernletDate.dayKey(for: Date().addingTimeInterval(-86_400))
        let store = try cooked("Chili", startDayKey: yesterday)
        let run = try #require(store.finishedCookingRunAwaitingLog)
        store.day.meals.append(meal("Chili", at: run.startedAt))
        #expect(store.mealAlreadyLogged(sinceCooking: run) == nil)

        let recipe = try #require(store.recipeForActiveCookingRun())
        let logged = try #require(store.logRecipe(recipe, mealType: .dinner, date: yesterday))
        #expect(store.mealAlreadyLogged(sinceCooking: run)?.id == logged.id)
    }

    /// A decoy session shows the same meals on Food (they need no code), so the line is the same there.
    @Test func aDecoyShowsTheSameLine() throws {
        let store = try cooked("Chili")
        let run = try #require(store.finishedCookingRunAwaitingLog)
        store.day.meals.append(meal("Chili", at: run.startedAt))
        store.duressSessionActive = true
        #expect(store.mealAlreadyLogged(sinceCooking: run) != nil)
    }

    // MARK: - The words

    /// One period ends the line: a time Mexico writes "6:40 p.m." gives its own up to the sentence.
    @Test(arguments: ["en_US", "es_ES", "es_MX", "es_419", "es_AR"])
    func theTimeLeavesTheSentenceItsPeriod(_ identifier: String) {
        let evening = Date(timeIntervalSince1970: 1_790_000_000)
        let locale = Locale(identifier: identifier)
        let written = evening.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale))
        let time = CookLoggedLine.time(of: evening, locale: locale)
        #expect(!time.hasSuffix("."))
        #expect(written.hasPrefix(time))
        #expect(written == time || written == time + ".")
    }

    // MARK: - Fixtures

    /// A store whose one recipe was just cooked to its end, with its log still on offer.
    private func cooked(_ name: String, startDayKey: String? = nil) throws -> FernletStore {
        let store = makeTestStore(appGroupDirectory: cookingDir)
        let recipe = store.addRecipe(
            name: name, servings: 2, notes: "",
            ingredients: [ManualRecipeIngredientInput(name: "Onion", quantity: 1, unit: "each", protein: 1, carbs: 9, fat: 0)],
            steps: [RecipeStep(text: "Simmer")]
        )
        _ = try #require(store.startCookingRun(recipe, startDayKey: startDayKey ?? store.todayKey))
        store.cookingAdvanceStep()
        return store
    }

    private func meal(_ name: String, at loggedAt: Date) -> Meal {
        Meal(name: name, mealType: .dinner, macros: Macros(protein: 10, carbs: 20, fat: 5), quality: .good,
             confidence: "high", note: "", source: "manual", loggedAt: loggedAt)
    }
}
