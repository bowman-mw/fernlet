import CoreGraphics
import FernletDomainModel
import FernletLook
import Foundation
import SwiftUI
import Testing
@testable import Fernlet

/// Log meal's meal cells and usuals row (owner, 2026-12-02): the ranking (`MealUsuals`), the names taken
/// off the row (`MealUsualsHiddenMemory`), the store's reads, the cells' arrangement, and two source pins
/// on the sheet: the usuals are never worked out from the typed text, and a usual logs to the sheet's day.
@MainActor
struct MealUsualsTests {

    /// A meal named `name`, filed under `type`, logged `seconds` after the epoch.
    private func meal(_ name: String, _ type: MealType, at seconds: TimeInterval, id: UUID = UUID()) -> Meal {
        Meal(id: id, name: name, mealType: type, macros: Macros(protein: 10, carbs: 20, fat: 5), quality: .ok,
             confidence: "test", note: "", source: MealLogSource.manual, loggedAt: Date(timeIntervalSince1970: seconds))
    }

    /// A defaults suite of this test's own, removed when the test ends.
    private func scratchDefaults() throws -> (defaults: UserDefaults, suite: String) {
        let suite = "test.mealUsuals.\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suite)), suite)
    }

    // MARK: - Ranking

    @Test func aMealLoggedTwiceInACellIsAUsualThere() {
        let meals = [meal("Ramen", .dinner, at: 100), meal("Ramen", .dinner, at: 200), meal("Toast", .dinner, at: 300)]
        let dinner = MealUsuals.rank(meals: meals, for: .dinner, hidden: [])
        #expect(dinner.map(\.meal.name) == ["Ramen"])
        #expect(dinner.first?.count == 2)
        #expect(dinner.first?.meal.loggedAt == Date(timeIntervalSince1970: 200), "the newest copy is the one logged again")
        #expect(MealUsuals.rank(meals: meals, for: .lunch, hidden: []).isEmpty)
    }

    @Test func logsInTwoCellsDoNotAddUp() {
        let meals = [meal("Yogurt", .breakfast, at: 100), meal("Yogurt", .snack, at: 200)]
        #expect(MealUsuals.rank(meals: meals, for: .breakfast, hidden: []).isEmpty)
        #expect(MealUsuals.rank(meals: meals, for: .snack, hidden: []).isEmpty)
    }

    @Test func namesFoldCaseDiacriticsAndOuterSpace() {
        let meals = [meal("Café Latte", .breakfast, at: 100), meal("  cafe latte ", .breakfast, at: 200)]
        let usuals = MealUsuals.rank(meals: meals, for: .breakfast, hidden: [])
        #expect(usuals.count == 1)
        #expect(usuals.first?.key == "cafe latte")
        #expect(usuals.first?.count == 2)
    }

    /// Recent's rows and the usuals group names the same way: two names are one usual exactly when
    /// Recent shows them as one row.
    @Test func theFoldIsRecentsFold() {
        let pairs = [("Café Latte", " cafe latte"), ("Ramen", "ramen "), ("Ramen", "Ramen bowl"), ("Über", "uber")]
        for (first, second) in pairs {
            let oneRow = FernletStore.dedupedRecentMeals(from: [meal(first, .lunch, at: 1), meal(second, .lunch, at: 2)]).count == 1
            #expect((MealUsuals.foldedName(first) == MealUsuals.foldedName(second)) == oneRow, "\(first) / \(second)")
        }
    }

    /// Today's meals are among the store's recent ones too: a meal handed in twice is one log.
    @Test func theSameMealHandedInTwiceCountsOnce() {
        let once = meal("Ramen", .dinner, at: 100)
        #expect(MealUsuals.rank(meals: [once, once], for: .dinner, hidden: []).isEmpty)
        let again = meal("Ramen", .dinner, at: 200)
        #expect(MealUsuals.rank(meals: [once, again, once, again], for: .dinner, hidden: []).first?.count == 2)
    }

    @Test func theRowIsMostLoggedFirstThenNewest() {
        let meals = [
            meal("Pasta", .lunch, at: 10), meal("Pasta", .lunch, at: 20),
            meal("Wrap", .lunch, at: 30), meal("Wrap", .lunch, at: 40), meal("Wrap", .lunch, at: 50),
            meal("Soup", .lunch, at: 60), meal("Soup", .lunch, at: 70),
        ]
        let usuals = MealUsuals.rank(meals: meals.reversed(), for: .lunch, hidden: [])
        #expect(usuals.map(\.meal.name) == ["Wrap", "Soup", "Pasta"])
        #expect(usuals.map(\.count) == [3, 2, 2])
    }

    @Test func aHiddenNameLeavesTheRow() {
        let meals = [meal("Ramen", .dinner, at: 1), meal("Ramen", .dinner, at: 2), meal("Curry", .dinner, at: 3), meal("Curry", .dinner, at: 4)]
        let usuals = MealUsuals.rank(meals: meals, for: .dinner, hidden: [MealUsuals.foldedName("RAMEN")])
        #expect(usuals.map(\.meal.name) == ["Curry"])
    }

    @Test func theRowHoldsTenAtMost() {
        var meals: [Meal] = []
        for index in 0..<12 {
            meals.append(meal("Meal \(index)", .lunch, at: TimeInterval(index * 10)))
            meals.append(meal("Meal \(index)", .lunch, at: TimeInterval(index * 10 + 1)))
        }
        #expect(MealUsuals.rank(meals: meals, for: .lunch, hidden: []).count == MealUsuals.limit)
        #expect(MealUsuals.limit == 10)
        #expect(MealUsuals.rank(meals: meals, for: .lunch, hidden: [], limit: 0).isEmpty)
    }

    /// The seam for a later "logged here" order: preferred names come first, each half in ranked order,
    /// and nothing is added or dropped.
    @Test func preferredNamesComeFirstInRankedOrder() {
        let meals = [
            meal("Wrap", .lunch, at: 1), meal("Wrap", .lunch, at: 2), meal("Wrap", .lunch, at: 3),
            meal("Soup", .lunch, at: 4), meal("Soup", .lunch, at: 5),
            meal("Pasta", .lunch, at: 6), meal("Pasta", .lunch, at: 7),
        ]
        let plain = MealUsuals.rank(meals: meals, for: .lunch, hidden: [])
        #expect(plain.map(\.meal.name) == ["Wrap", "Pasta", "Soup"])
        let here = MealUsuals.rank(meals: meals, for: .lunch, hidden: [], preferred: ["soup", "not a usual"])
        #expect(here.map(\.meal.name) == ["Soup", "Wrap", "Pasta"])
    }

    /// A slot from a newer build is parked under a stand-in type: it is no cell's meal.
    @Test func aParkedSlotCountsNowhere() {
        var parked = meal("Brunch plate", .snack, at: 1)
        parked.unknownMealTypeToken = "Brunch"
        var parkedAgain = meal("Brunch plate", .snack, at: 2)
        parkedAgain.unknownMealTypeToken = "Brunch"
        #expect(MealUsuals.rank(meals: [parked, parkedAgain], for: .snack, hidden: []).isEmpty)
    }

    @Test func theBoardHoldsEachCellsRow() {
        let meals = [meal("Ramen", .dinner, at: 1), meal("Ramen", .dinner, at: 2), meal("Oats", .breakfast, at: 3), meal("Oats", .breakfast, at: 4)]
        let board = MealUsuals.board(meals: meals, hidden: [])
        #expect(board.usuals(for: .dinner).map(\.meal.name) == ["Ramen"])
        #expect(board.usuals(for: .breakfast).map(\.meal.name) == ["Oats"])
        #expect(board.usuals(for: .lunch).isEmpty)
        #expect(!board.isEmpty)
        #expect(MealUsuals.board(meals: [], hidden: []).isEmpty)
        #expect(MealUsuals.board(meals: meals, hidden: ["ramen", "oats"]).isEmpty)
    }

    // MARK: - "Don't show here" and "Show again"

    /// The list under "Hidden meals": the newest spelling, by name, whichever cell the meal was logged in, and
    /// only names with a meal behind them.
    @Test func theHiddenListNamesWhatStillHasAMeal() {
        let meals = [meal("cafe latte", .breakfast, at: 1), meal("Café Latte", .snack, at: 9), meal("Café latte", .lunch, at: 5),
                     meal("Banana pancakes", .breakfast, at: 2), meal("Ramen", .dinner, at: 3)]
        let hidden: Set<String> = ["cafe latte", "banana pancakes", "an old favourite"]
        let board = MealUsuals.board(meals: meals, hidden: hidden)
        #expect(board.hidden.map(\.meal.name) == ["Banana pancakes", "Café Latte"])
        #expect(board.hidden.map(\.key) == ["banana pancakes", "cafe latte"])
        #expect(MealUsuals.board(meals: meals, hidden: ["an old favourite"]).hidden.isEmpty, "no meal, no line")
        #expect(MealUsuals.board(meals: [], hidden: hidden).hidden.isEmpty)
        #expect(MealUsuals.board(meals: meals, hidden: []).hidden.isEmpty)
    }

    /// With every usual hidden the rows are empty and the hidden list is not.
    @Test func allHiddenStillListsThem() {
        let meals = [meal("Ramen", .dinner, at: 1), meal("Ramen", .dinner, at: 2), meal("Oats", .breakfast, at: 3), meal("Oats", .breakfast, at: 4)]
        let board = MealUsuals.board(meals: meals, hidden: ["ramen", "oats"])
        #expect(board.isEmpty)
        #expect(board.hidden.map(\.meal.name) == ["Oats", "Ramen"])
    }

    @Test func aHiddenNameShowsAgain() throws {
        let (defaults, suite) = try scratchDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        MealUsualsHiddenMemory.hide("ramen", defaults: defaults)
        MealUsualsHiddenMemory.hide("oats", defaults: defaults)
        MealUsualsHiddenMemory.show("curry", defaults: defaults)
        #expect(MealUsualsHiddenMemory.hiddenNames(defaults: defaults) == ["ramen", "oats"])
        MealUsualsHiddenMemory.show("ramen", defaults: defaults)
        #expect(MealUsualsHiddenMemory.hiddenNames(defaults: defaults) == ["oats"])
    }

    /// The section is drawn again when the hidden meals change, though its row did not.
    @Test func theSectionTellsApartItsHiddenMeals() {
        let hidden = HiddenMealUsual(meal: meal("Ramen", .dinner, at: 1), key: "ramen")
        func section(_ hidden: [HiddenMealUsual]) -> MealUsualsSection {
            MealUsualsSection(type: .lunch, usuals: [], hidden: hidden, onLog: { _ in }, onHide: { _ in }, onShow: { _ in })
        }
        #expect(section([hidden]) == section([hidden]))
        #expect(section([hidden]) != section([]))
    }

    @Test func hiddenNamesRoundTripAndClear() throws {
        let (defaults, suite) = try scratchDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(MealUsualsHiddenMemory.hiddenNames(defaults: defaults).isEmpty)

        MealUsualsHiddenMemory.hide("ramen", defaults: defaults)
        MealUsualsHiddenMemory.hide("ramen", defaults: defaults)
        MealUsualsHiddenMemory.hide("", defaults: defaults)
        #expect(MealUsualsHiddenMemory.hiddenNames(defaults: defaults) == ["ramen"])
        #expect(defaults.stringArray(forKey: MealUsualsHiddenMemory.defaultsKey) == ["ramen"])

        MealUsualsHiddenMemory.clearAll(defaults: defaults)
        #expect(MealUsualsHiddenMemory.hiddenNames(defaults: defaults).isEmpty)
        #expect(defaults.object(forKey: MealUsualsHiddenMemory.defaultsKey) == nil)
    }

    /// At the cap the oldest hidden name is let go.
    @Test func hiddenNamesAreCapped() throws {
        let (defaults, suite) = try scratchDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        for index in 0...MealUsualsHiddenMemory.maxHiddenNames {
            MealUsualsHiddenMemory.hide("meal \(index)", defaults: defaults)
        }
        let hidden = MealUsualsHiddenMemory.hiddenNames(defaults: defaults)
        #expect(hidden.count == MealUsualsHiddenMemory.maxHiddenNames)
        #expect(!hidden.contains("meal 0"))
        #expect(hidden.contains("meal \(MealUsualsHiddenMemory.maxHiddenNames)"))
    }

    /// The key is a frozen persisted token, and the one the delete funnel's table names.
    @Test func theHiddenNamesKeyStaysFrozen() {
        #expect(MealUsualsHiddenMemory.defaultsKey == "fernlet.mealUsuals.hidden")
    }

    // MARK: - The store

    @Test func theStoreCountsTodaysMealsOnceAndHidesByName() throws {
        let (defaults, suite) = try scratchDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = makeTestStore()
        let ramen = meal("Ramen", .dinner, at: 1)
        store.copyMeal(ramen, mealType: .dinner)
        #expect(store.mealUsualsBoard(defaults: defaults).isEmpty, "one log (in today's meals and in Recent) is not a usual")

        store.copyMeal(ramen, mealType: .dinner)
        let usual = try #require(store.mealUsualsBoard(defaults: defaults).usuals(for: .dinner).first)
        #expect(usual.count == 2)
        #expect(usual.meal.name == "Ramen")

        store.hideMealUsual(usual, defaults: defaults)
        #expect(store.mealUsualsBoard(defaults: defaults).isEmpty)
        #expect(store.day.meals.count == 2, "hiding a usual removes nothing from the log")

        let hidden = try #require(store.mealUsualsBoard(defaults: defaults).hidden.first)
        #expect(hidden.meal.name == "Ramen")
        store.showMealUsual(hidden, defaults: defaults)
        let back = store.mealUsualsBoard(defaults: defaults)
        #expect(back.hidden.isEmpty)
        #expect(back.usuals(for: .dinner).map(\.key) == ["ramen"], "back at once, with its logs")
    }

    @Test func aDecoySessionHasNoUsualsAndHidesNothing() throws {
        let (defaults, suite) = try scratchDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = makeTestStore()
        let ramen = meal("Ramen", .dinner, at: 1)
        store.copyMeal(ramen, mealType: .dinner)
        store.copyMeal(ramen, mealType: .dinner)
        let usual = try #require(store.mealUsualsBoard(defaults: defaults).usuals(for: .dinner).first)

        store.duressSessionActive = true
        #expect(store.mealUsualsBoard(defaults: defaults).isEmpty)
        store.hideMealUsual(usual, defaults: defaults)
        #expect(MealUsualsHiddenMemory.hiddenNames(defaults: defaults).isEmpty)

        // A meal hidden outside the decoy is neither listed nor brought back inside it.
        store.duressSessionActive = false
        store.hideMealUsual(usual, defaults: defaults)
        let hidden = try #require(store.mealUsualsBoard(defaults: defaults).hidden.first)
        store.duressSessionActive = true
        #expect(store.mealUsualsBoard(defaults: defaults).hidden.isEmpty)
        store.showMealUsual(hidden, defaults: defaults)
        #expect(MealUsualsHiddenMemory.hiddenNames(defaults: defaults) == ["ramen"])
    }

    // MARK: - The cells

    @Test func theCellsAreTheFourMealsAndMore() {
        #expect(MealTypeCells.mainTypes == [.breakfast, .lunch, .dinner, .snack])
        #expect(MealTypeCells.moreTypes == [.preWorkout, .postWorkout])
        #expect(Set(MealTypeCells.mainTypes + MealTypeCells.moreTypes) == Set(MealType.allCases), "a meal type has no cell")
        #expect(MealTypeCells.sprite(for: .breakfast) == LogSheetSprites.sunrise)
        #expect(MealTypeCells.sprite(for: .snack) == WorldSprites.cookie)
        // The shared shapes, in colours that show on raised paper.
        #expect(MealCellSprites.sun.rows == WorldSprites.sun.rows)
        #expect(MealCellSprites.moon.rows == WorldSprites.moon.rows)
        #expect(MealCellSprites.sun.palette.count == 1 && MealCellSprites.moon.palette.count == 1)
    }

    @Test func oneRowIsFourEqualCellsAndANarrowerMore() {
        #expect(MealTypeCellsLayout.columns(for: .large) == nil)
        #expect(MealTypeCellsLayout.columns(for: .xxxLarge) == nil)
        #expect(MealTypeCellsLayout.rows(count: 5, columns: nil) == [0..<5])
        let widths = MealTypeCellsLayout.widths(cells: 5, in: 356, wraps: false, moreWidth: 56)
        #expect(widths == [75, 75, 75, 75, 56])
        #expect((0..<5).map { MealTypeCellsLayout.rules(at: $0, columns: nil).leading } == [false, true, true, true, true])
        #expect((0..<5).allSatisfy { !MealTypeCellsLayout.rules(at: $0, columns: nil).top })
        // A strip too narrow for More's width: it never takes more than an equal share.
        #expect(MealTypeCellsLayout.widths(cells: 5, in: 100, wraps: false, moreWidth: 56) == [20, 20, 20, 20, 20])
        #expect(MealTypeCellsLayout.widths(cells: 0, in: 100, wraps: false, moreWidth: 56).isEmpty)
    }

    @Test func atLargeTextTheCellsWrapThreeThenTwo() {
        #expect(MealTypeCellsLayout.columns(for: .accessibility1) == 3)
        #expect(MealTypeCellsLayout.columns(for: .accessibility3) == 3)
        #expect(MealTypeCellsLayout.rows(count: 5, columns: 3) == [0..<3, 3..<5])
        #expect(MealTypeCellsLayout.rows(count: 0, columns: 3).isEmpty)
        #expect(MealTypeCellsLayout.widths(cells: 3, in: 300, wraps: true, moreWidth: 56) == [100, 100, 100])
        #expect(MealTypeCellsLayout.widths(cells: 2, in: 300, wraps: true, moreWidth: 56) == [150, 150])
        #expect((0..<5).map { MealTypeCellsLayout.rules(at: $0, columns: 3).leading } == [false, true, true, false, true])
        #expect((0..<5).map { MealTypeCellsLayout.rules(at: $0, columns: 3).top } == [false, false, false, true, true])
    }

    /// At the two largest sizes a third of the strip no longer holds "Breakfast": rows of two.
    @Test func atTheLargestTextTheCellsWrapInTwos() {
        #expect(MealTypeCellsLayout.columns(for: .accessibility4) == 2)
        #expect(MealTypeCellsLayout.columns(for: .accessibility5) == 2)
        #expect(MealTypeCellsLayout.rows(count: 5, columns: 2) == [0..<2, 2..<4, 4..<5])
        #expect(MealTypeCellsLayout.widths(cells: 1, in: 300, wraps: true, moreWidth: 56) == [300])
        #expect((0..<5).map { MealTypeCellsLayout.rules(at: $0, columns: 2).leading } == [false, true, false, true, false])
        #expect((0..<5).map { MealTypeCellsLayout.rules(at: $0, columns: 2).top } == [false, false, true, true, true])
    }

    // MARK: - The sheet (source pins)

    /// The Log meal sheet's source, `struct MealSheet` to the next type.
    private func mealSheetSource() throws -> Substring {
        let food = try RepoRoot.source("App/Fernlet/FoodView.swift")
        let start = try #require(food.range(of: "struct MealSheet: View {"))
        let end = try #require(food.range(of: "\nstruct RecentMealsSheet", range: start.upperBound..<food.endIndex))
        return food[start.lowerBound..<end.lowerBound]
    }

    /// The usuals are worked out when the sheet opens and after "Don't show here" or "Show again", never from the
    /// typed text: a state write on the field's keystroke path drops keystrokes (`MealFieldPick`).
    @Test func theUsualsAreNeverWorkedOutFromTheTypedText() throws {
        let sheet = try mealSheetSource()
        let fill = "usuals = store.mealUsualsBoard(preferred: usualsLean?.preferredNames ?? [])"
        #expect(sheet.components(separatedBy: fill).count == 4,
                "the board is filled on appear, after Don't show here and after Show again, and nowhere else")
        #expect(sheet.components(separatedBy: "store.mealUsualsBoard(").count == 4, "a fourth fill of the board")
        #expect(sheet.components(separatedBy: "usualsLean = ").count == 2, "where the person is gets read once, on appear")
        #expect(!sheet.contains(".onChange(of: description"), "an onChange of the typed text is back on Log meal")
        #expect(!sheet.contains(".task(id: chosenMealCell"), "the usuals are keyed on a value the typed words change")
        #expect(sheet.components(separatedBy: ".task(id:").count == 2, "Log meal gained a second task keyed on a value")
        #expect(sheet.contains("usuals: usuals.usuals(for: cell)"), "the row is no longer read from the board")
        #expect(sheet.contains("hidden: usuals.hidden"), "the hidden meals are no longer read from the board")
    }

    /// A tap on a usual is Recent's Log: the copy is filed under the chosen cell on the sheet's day,
    /// goes to the toast, and the sheet closes.
    @Test func aUsualLogsToTheSheetsDayUnderTheChosenCell() throws {
        let sheet = try mealSheetSource()
        #expect(sheet.contains("let copiedMeal = store.copyMeal(usual.meal, mealType: cell, date: dateKey)"))
        #expect(sheet.contains("mealType ?? inferredMealType"), "the chosen cell no longer follows Auto")
        // The dropdown stays for the look-less path; the cells take its place under the World look.
        #expect(sheet.contains("MealTypeSection(selection: $mealType, inferred: inferredMealType)"))
        #expect(sheet.contains("FoodMealTypeDropdown(selection: $mealType, inferred: inferredMealType)"))
    }
}
