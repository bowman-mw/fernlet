// EditDayLogMealTests.swift
// FernletTests
//
// Pins Journal's Edit day opening the full Log meal sheet for the day it edits (owner, 2026-11-30:
// "you don't get the approval screen and you only get the bar to type something in"). The owner's
// picks: Edit day opens Log meal for that day; a typed meal on another day always opens Check this
// meal; a meal is filed at its slot's time there (breakfast 8:00, lunch 12:30, snack 15:00, dinner
// 18:30); Auto with no slot word asks for a pick instead of guessing from today's clock.
//
// The value halves are tested directly (the slot rules, the reporter naming the day, the store's dated
// writes). The view wiring is source-pinned, as `MealLogToastRoutingTests` pins the meal sheet: SwiftUI
// bodies are not inspectable here, and a log call that drops its day compiles clean.

import Foundation
import Testing
import FernletDomainModel
import FernletFoundation
@testable import Fernlet

@MainActor
@Suite struct EditDayLogMealTests {
    /// A Monday in May 2026, so the past day below is never today.
    private let now = Date(timeIntervalSince1970: 1_779_664_800)
    private let pastDay = "2020-01-01"

    private func stewRecipe(in store: FernletStore) -> RecipeDefinition {
        store.addRecipe(
            name: "Overnight Stew",
            servings: 1,
            notes: "",
            ingredients: [ManualRecipeIngredientInput(name: "Beef", quantity: 100, unit: "g", protein: 26, carbs: 0, fat: 15)],
            steps: [RecipeStep(text: "Simmer", durationSeconds: 3600)]
        )
    }

    private func clock(_ date: Date) -> (Int, Int) {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? -1, parts.minute ?? -1)
    }

    // MARK: The slot rules

    /// The owner's four times, and the two workout slots either side of an afternoon session.
    @Test func eachSlotHasItsClockTime() {
        #expect(PastDayMealFiling.clockTime(for: .breakfast) == (8, 0))
        #expect(PastDayMealFiling.clockTime(for: .lunch) == (12, 30))
        #expect(PastDayMealFiling.clockTime(for: .snack) == (15, 0))
        #expect(PastDayMealFiling.clockTime(for: .dinner) == (18, 30))
        #expect(PastDayMealFiling.clockTime(for: .preWorkout) == (16, 0))
        #expect(PastDayMealFiling.clockTime(for: .postWorkout) == (17, 30))
    }

    /// The moment lands on the named day, at the slot's time; a key that is not a day gives nothing.
    @Test func theMomentLandsOnTheNamedDay() throws {
        let stamp = try #require(PastDayMealFiling.loggedAt(for: .dinner, onDayKey: pastDay))
        #expect(FernletDate.dayKey(for: stamp) == pastDay)
        #expect(clock(stamp) == (18, 30))
        #expect(PastDayMealFiling.loggedAt(for: .dinner, onDayKey: "not a day") == nil)
    }

    /// A slot word decides the slot at any hour; without one Auto has nothing but the clock.
    @Test func onlyASlotWordNamesTheSlot() {
        #expect(PastDayMealFiling.slotWordMealType(in: "pasta for dinner") == .dinner)
        #expect(PastDayMealFiling.slotWordMealType(in: "a lunch salad") == .lunch)
        #expect(PastDayMealFiling.slotWordMealType(in: "snack: an apple") == .snack)
        #expect(PastDayMealFiling.slotWordMealType(in: "2 eggs and rice") == nil)
        #expect(PastDayMealFiling.slotWordMealType(in: "") == nil)
    }

    // MARK: The reporter names the day

    /// A report for "today" goes on as a report for the sheet's day; a report that named a day keeps
    /// it; no day leaves the reporter as it was.
    @Test func loggedToNamesTheSheetsDay() {
        var days: [String?] = []
        let host = MealLogReporter { _, dayKey, _ in days.append(dayKey) }
        let meal = Meal(name: "Oats", mealType: .breakfast, macros: Macros(protein: 5, carbs: 30, fat: 3),
                        quality: .ok, confidence: "high", note: "", source: "manual")

        host.loggedTo(pastDay)([meal])
        host.loggedTo(pastDay)([meal], loggedTo: "2020-02-02")
        host.loggedTo(nil)([meal])

        #expect(days == [pastDay, "2020-02-02", nil])
    }

    /// Outermost, so a `first` beneath it (the Free meal tag, the filing pass) hears the real day.
    @Test func aFirstBeneathLoggedToHearsTheDay() {
        var seen: String?
        let reporter = MealLogReporter.none.first { _, dayKey in seen = dayKey }.loggedTo(pastDay)
        reporter([])
        #expect(seen == pastDay)
    }

    // MARK: The store's dated writes

    /// Filing moves a past day's meal to its slot's time there and leaves today's meals as logged.
    @Test func filingMovesAPastDaysMealToItsSlotsTime() throws {
        let store = makeTestStore(date: now)
        let recipe = stewRecipe(in: store)
        let past = try #require(store.logRecipe(recipe, mealType: .lunch, date: pastDay))
        let todays = try #require(store.logRecipe(recipe, mealType: .lunch))

        #expect(store.fileAtMealTimes([past], on: pastDay))
        #expect(store.fileAtMealTimes([todays], on: store.todayKey))

        let filed = try #require(store.loadDay(for: pastDay).meals.first { $0.id == past.id })
        #expect(FernletDate.dayKey(for: filed.loggedAt) == pastDay)
        #expect(clock(filed.loggedAt) == (12, 30))
        #expect(store.day.meals.first { $0.id == todays.id }?.loggedAt == todays.loggedAt)
    }

    /// Recent's repeat, a by-hand meal and a photo link all reach the named day, not today.
    @Test func recentByHandAndPhotoReachTheNamedDay() throws {
        let store = makeTestStore(date: now)
        let source = try #require(store.logRecipe(stewRecipe(in: store), mealType: .dinner))

        let repeated = store.copyMeal(source, mealType: nil, date: pastDay)
        let byHand = store.logHandEnteredMacroMeal(description: "protein shake", mealType: .snack,
                                                   macros: Macros(protein: 30, carbs: 5, fat: 2), date: pastDay)
        let photoID = UUID()
        #expect(store.attachMealPhoto(mealID: repeated.id, photoID: photoID, date: pastDay))

        let pastMeals = store.loadDay(for: pastDay).meals
        #expect(pastMeals.map(\.id) == [repeated.id, byHand.id])
        #expect(pastMeals.first?.photoID == photoID)
        #expect(repeated.mealType == .dinner, "nil keeps the repeated meal's slot")
        #expect(store.day.meals.map(\.id) == [source.id])
    }

    /// Adjust saves to the meal's own day; a meal moved to another slot there takes that slot's
    /// time. Today is left alone.
    @Test func adjustSavesToTheMealsDay() throws {
        let store = makeTestStore(date: now)
        let recipe = stewRecipe(in: store)
        let past = try #require(store.logRecipe(recipe, mealType: .lunch, date: pastDay))
        let todays = try #require(store.logRecipe(recipe, mealType: .lunch))

        store.updateMealCorrection(mealID: past.id, name: "Beef stew", mealType: .dinner,
                                   macros: Macros(protein: 30, carbs: 10, fat: 12), date: pastDay)

        let adjusted = try #require(store.loadDay(for: pastDay).meals.first { $0.id == past.id })
        #expect(adjusted.name == "Beef stew")
        #expect(adjusted.mealType == .dinner)
        #expect(clock(adjusted.loggedAt) == (18, 30))
        #expect(FernletDate.dayKey(for: adjusted.loggedAt) == pastDay)
        let today = try #require(store.day.meals.first { $0.id == todays.id })
        #expect(today.name == todays.name && today.mealType == .lunch)
    }

    /// Today's photo link is the path it always was.
    @Test func todaysPhotoLinkIsUnchanged() throws {
        let store = makeTestStore(date: now)
        let meal = try #require(store.logRecipe(stewRecipe(in: store), mealType: .lunch))
        let photoID = UUID()
        #expect(store.attachMealPhoto(mealID: meal.id, photoID: photoID))
        #expect(store.day.meals.first?.photoID == photoID)
    }

    // MARK: Wiring (source pins)

    private func region(_ source: String, from start: String, to end: String) -> Substring? {
        guard let lower = source.range(of: start),
              let upper = source.range(of: end, range: lower.upperBound..<source.endIndex) else { return nil }
        return source[lower.lowerBound..<upper.upperBound]
    }

    /// Edit day opens Log meal for its day and no longer saves a typed meal line of its own.
    @Test func editDayOpensLogMealForItsDay() throws {
        let journal = try RepoRoot.source("App/Fernlet/JournalView.swift")
        let sheet = try #require(region(journal, from: "struct DayEditSheet: View {", to: "\nprivate enum DayEditFlow"))
        #expect(sheet.contains("MealSheet(store: store, onLogged: mealReporter,"))
        #expect(sheet.contains("seed: MealSheetSeed(description: \"\", mealType: slot), dateKey: dateKey)"),
                "a slot button no longer opens Log meal for this day with its slot picked")
        #expect(!sheet.contains("store.addMeal("), "Edit day saves a bare meal line again")
        #expect(sheet.contains("store.deleteMeal(meal, loggedTo: dateKey)"), "the ✕ no longer removes from the edited day")
    }

    /// Every log call in Log meal carries the sheet's day, and a typed meal on another day always
    /// pauses at Check this meal.
    @Test func everyLogMealWriteCarriesTheSheetsDay() throws {
        let food = try RepoRoot.source("App/Fernlet/FoodView.swift")
        let sheet = try #require(region(food, from: "struct MealSheet: View {", to: "\nstruct RecentMealsSheet"))
        let lines = sheet.components(separatedBy: "\n")
        let call = #/\bstore\.(resolveMeals|commitResolution|copyMeal|logCatalogFoodItem|logWebImportedFoodProduct|logBarcodeScannedFoodItem|logLabelScannedFoodItem|logHandEnteredMacroMeal|attachMealPhoto)\(/#
        var checked = 0
        for (index, line) in lines.enumerated() where line.contains(call) {
            checked += 1
            let call = lines[index..<min(index + 8, lines.count)].joined(separator: "\n")
            #expect(call.contains("date: dateKey"), "MealSheet line \(index + 1) logs to today whatever the day: \(line)")
        }
        #expect(checked >= 10, "found only \(checked) of Log meal's writes")
        #expect(sheet.contains("if resolution.needsReview || otherDayKey != nil {"),
                "a typed meal on another day no longer always opens Check this meal")
    }
}
