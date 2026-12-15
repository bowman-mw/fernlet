// HouseholdFridgeStoreTests.swift
// The fridge inside the app (household step 4d): the board the screens read, Leftovers on a meal of the Food tray, Eat, and the
// Undo of each, with Fernlet itself on every device and no radio (`HouseholdTableHome`).

import DiaryStore
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

@MainActor
@Suite(.serialized)
struct HouseholdFridgeStoreTests {
    private let rae = "rae"

    /// What one log told the strip.
    @MainActor private final class Told {
        var days: [MealLogDay] = []
        var logs = 0
        lazy var reporter = MealLogReporter(report: { [weak self] meals, day, _ in
            self?.logs += 1
            self?.days.append(MealLogDay(dayKey: day ?? "", meals: meals))
        }, days: { [weak self] days in
            self?.logs += 1
            self?.days += days
        })
    }

    private func fridge(_ home: HouseholdTableHome, _ label: String) -> HouseholdFridgeBoard { home.app(label).household.fridge }
    private func actions(_ home: HouseholdTableHome, _ label: String) -> HouseholdFridgeActions { home.app(label).household.fridgeActions }

    /// Mike cooked a chili and put it away; Rae's phone has heard of it.
    private func chiliInTheFridge() async throws -> (home: HouseholdTableHome, key: HouseholdDishKey) {
        let home = try await HouseholdTableHome.make()
        await home.cooked("mike")
        let dish = try #require(home.board("mike").table.dishes.first)
        #expect(await actions(home, "mike").putAway(dish.key) == .into(dish.key))
        try await home.meet("mike", rae)
        try #require(await HouseholdAppRig.wait { fridge(home, rae).tubs.count == 1 }, "precondition: the tub is at Rae's")
        return (home, dish.key)
    }

    /// A meal logged today by hand: no recipe of the book's.
    @discardableResult
    private func logSalad(_ home: HouseholdTableHome, _ label: String) -> Meal {
        var meal = Meal(name: "Big salad", mealType: .lunch, macros: Macros(protein: 21, carbs: 30, fat: 12), quality: .good, confidence: "test", note: "",
                        source: MealLogSource.manual)
        meal.loggedAt = Date().addingTimeInterval(-600)
        home.app(label).diary.appendMeal(meal, date: home.app(label).todayKey)
        return meal
    }

    // MARK: - The board

    @Test func aTubIsDrawnWithItsCook() async throws {
        let (home, key) = try await chiliInTheFridge()
        let mine = try #require(fridge(home, "mike").tubs.first), theirs = try #require(fridge(home, rae).tubs.first)
        #expect(fridge(home, "mike").isOn && fridge(home, rae).isOn && !fridge(home, rae).catchUpIsOff)
        #expect(mine.key == key && mine.cook.isMe && !mine.isPrivate && !mine.fromMeal && mine.name == "Turkey chili")
        #expect(theirs.key == key && !theirs.cook.isMe && theirs.cook.name == "Mike" && theirs.canKeep == false)
        #expect(fridge(home, rae).device == "iPhone")
        #expect(HouseholdFoodRowsShown(table: home.board(rae), fridge: fridge(home, rae)).fridge == 1)
    }

    /// A tub keeps the servings its cook said, so "Whole dish" from it is what the same choice is at the table.
    @Test func aTubKeepsTheCooksYield() async throws {
        let home = try await HouseholdTableHome.make()
        let recipe = home.recipe("mike")
        home.cook("mike", recipe, servings: 6)
        await home.log("mike", recipe)
        let dish = try #require(home.board("mike").table.dishes.first)
        #expect(dish.yield == 6, "precondition: a recipe for four, cooked for six")
        #expect(await actions(home, "mike").putAway(dish.key) == .into(dish.key))
        let tub = try #require(fridge(home, "mike").tub(dish.key))
        #expect(tub.yield == 6 && tub.asDish.amountSubject == dish.amountSubject)
        let whole = ChosenAmount(quantity: 1, unit: .wholeDish)
        #expect(LoggedAmount(whole, of: tub.asDish.amountSubject).servings == LoggedAmount(whole, of: dish.amountSubject).servings)
    }

    /// A shared tub read from its own copy (its dish's row gone after 2 days) has no recipe page: no Open the recipe, no Add its
    /// ingredients, as for a meal without one. A Mine tub with its recipe keeps both. Eat from the copy logs the right amount.
    @Test func aTubOnItsOwnCopyHasNoRecipeLinks() async throws {
        let (home, key) = try await chiliInTheFridge(), app = home.app(rae), table = home.board(rae)
        let real = try #require(fridge(home, rae).tub(key))
        #expect(real.hasRecipe && real.showsRecipeLinks, "precondition: with its dish, the recipe is there")
        var copy = real.content
        copy.recipe.steps = nil
        func tub(_ key: HouseholdDishKey, hasRecipe: Bool, isPrivate: Bool) -> HouseholdTub {
            HouseholdTub(key: key, isMine: false, isPrivate: isPrivate, content: copy, cookedAt: real.cookedAt, yield: real.yield, age: 2,
                         leavesAt: real.cookedAt.addingTimeInterval(4 * 86_400), fromMeal: false, hasRecipe: hasRecipe, said: .nothing,
                         canShare: isPrivate, canKeep: false)
        }
        let mine = HouseholdDishKey(owner: key.owner, item: HouseholdItemID(uuid: UUID()))
        let board = app.householdFridgeBoard(HouseholdFridge(isIn: true, othersAreIn: true, isOn: true,
                                                             tubs: [tub(key, hasRecipe: false, isPrivate: false), tub(mine, hasRecipe: true, isPrivate: true)]),
                                             people: table)
        let onCopy = try #require(board.tub(key)), kept = try #require(board.tub(mine))
        #expect(!onCopy.hasRecipe && !onCopy.showsRecipeLinks && onCopy.yield == real.yield)
        #expect(kept.hasRecipe && kept.showsRecipeLinks, "Mine keeps both while it has its recipe")
        // Eat from it, once its tub is only the copy this device last showed.
        #expect(await actions(home, "mike").gone(key))
        try await home.meet("mike", rae)
        #expect(await HouseholdAppRig.wait { fridge(home, rae).tub(key) == nil })
        app.householdFridgeKeeping.saw([onCopy])
        let told = Told()
        actions(home, rae).eat(home.helping(onCopy.asDish, servings: 1.5, time: Date()), told.reporter)
        let meal = try #require(told.days.first?.meals.first)
        #expect(meal.macros == onCopy.asDish.macros(servings: 1.5) && meal.loggedAmount?.servings == 1.5 && meal.name == "Turkey chili")
    }

    /// A tub's page stays while its Eat sheet is open, though the tub goes (e5): it closes once the sheet has.
    @Test func aTubsPageWaitsForItsEatSheet() {
        #expect(!HouseholdFridgeTubPage.closes(hasGone: true, isEating: true))
        #expect(HouseholdFridgeTubPage.closes(hasGone: true, isEating: false))
        #expect(!HouseholdFridgeTubPage.closes(hasGone: false, isEating: false))
    }

    // MARK: - Log meal: Fridge in Recent's place (owner change 2026-12-15)

    /// In a household Fridge stands where Recent stood, also with an empty fridge and with recent meals.
    @Test func inAHouseholdFridgeTakesRecentsPlace() async throws {
        let home = try await HouseholdTableHome.make()
        logSalad(home, "mike")
        #expect(fridge(home, "mike").tubs.isEmpty, "precondition: an empty fridge")
        #expect(LogMealPastButton.pick(fridge: fridge(home, "mike"), hasRecentMeals: true) == .fridge)
        #expect(LogMealPastButton.pick(fridge: fridge(home, "mike"), hasRecentMeals: false) == .fridge)
    }

    /// With no household, after the duress code, or with Catch up in person off here, Recent is today's.
    @Test func withoutAFridgeRecentIsTodays() async throws {
        let alone = makeTestStore(appGroupDirectory: uniqueAppGroupDirectory())
        #expect(LogMealPastButton.pick(fridge: alone.household.fridge, hasRecentMeals: true) == .recent)
        #expect(LogMealPastButton.pick(fridge: alone.household.fridge, hasRecentMeals: false) == .none)
        let home = try await HouseholdTableHome.make(), app = home.app(rae)
        app.duressSessionActive = true
        #expect(LogMealPastButton.pick(fridge: fridge(home, rae), hasRecentMeals: true) == .recent)
        app.duressSessionActive = false
        let off = HouseholdFridgeBoard(isOn: true, device: "iPhone", catchUpIsOff: true)
        #expect(LogMealPastButton.pick(fridge: off, hasRecentMeals: true) == .recent)
    }

    /// One pot makes one tub: whoever puts it away again hears who did.
    @Test func whoPutItAwayIsNamed() async throws {
        let (home, key) = try await chiliInTheFridge()
        #expect(await actions(home, rae).putAway(key) == .alreadyIn(by: "Mike"))
        #expect(await actions(home, "mike").putAway(key) == .alreadyIn(by: nil))
    }

    @Test func aBlockedCooksTubLeaves() async throws {
        let (home, _) = try await chiliInTheFridge()
        #expect(await home.app(rae).blockHouseholdMember(home.member("mike")))
        #expect(await HouseholdAppRig.wait { fridge(home, rae).tubs.isEmpty })
        #expect(fridge(home, rae).isOn, "the fridge is there, empty")
    }

    /// After the duress code there is nothing of the fridge, and Leftovers offers nothing.
    @Test func nothingInADecoy() async throws {
        let (home, _) = try await chiliInTheFridge(), app = home.app(rae), meal = logSalad(home, rae)
        #expect(actions(home, rae).leftoversOffer(meal) != nil, "precondition")
        app.duressSessionActive = true
        #expect(!fridge(home, rae).isOn && fridge(home, rae).tubs.isEmpty && !fridge(home, rae).hasTubs)
        #expect(actions(home, rae).leftoversOffer(meal) == nil)
        #expect(HouseholdFoodRowsShown(table: home.board(rae), fridge: fridge(home, rae)).isEmpty)
        #expect(await actions(home, rae).leftovers(meal.id, false) == .notNow)
        app.duressSessionActive = false
        home.toFront(rae)
        #expect(await HouseholdAppRig.wait { fridge(home, rae).tubs.count == 1 })
    }

    // MARK: - Leftovers

    /// Alone in the household there is no question: the sharing's default goes in. A meal with no recipe makes a tub with no
    /// recipe page, and one serving of it is the meal as it was logged.
    @Test func aloneItDoesNotAsk() async throws {
        let home = try await HouseholdTableHome.make(["mike"]), meal = logSalad(home, "mike")
        let offer = try #require(actions(home, "mike").leftoversOffer(meal))
        #expect(!offer.asks && !offer.mineFirst && offer.dish == "Big salad" && offer.mealID == meal.id && offer.mineStaysOn == nil)
        let put = await actions(home, "mike").leftovers(meal.id, false)
        let tub = try #require(fridge(home, "mike").tubs.first)
        #expect(put == .into(tub.key) && tub.fromMeal && tub.cook.isMe && tub.name == "Big salad")
        #expect(abs(tub.cookedAt.timeIntervalSince(meal.loggedAt)) < 1, "cooked when the meal was had")
        let told = Told()
        actions(home, "mike").eat(home.helping(tub.asDish, servings: 1, time: Date()), told.reporter)
        let eaten = try #require(told.days.first?.meals.first)
        #expect(eaten.macros == meal.macros, "one serving is the meal")
    }

    @Test func aloneSharingTheBasicsItIsMine() async throws {
        let home = try await HouseholdTableHome.make(["mike"], sharing: .basics), meal = logSalad(home, "mike")
        let offer = try #require(actions(home, "mike").leftoversOffer(meal))
        #expect(!offer.asks && offer.mineFirst)
    }

    @Test func withOthersItAsks() async throws {
        let home = try await HouseholdTableHome.make(), meal = logSalad(home, "mike")
        let offer = try #require(actions(home, "mike").leftoversOffer(meal))
        #expect(offer.asks && !offer.mineFirst)
        let basics = try await HouseholdTableHome.make(sharing: .basics), other = logSalad(basics, "mike")
        #expect(try #require(actions(basics, "mike").leftoversOffer(other)).mineFirst)
    }

    /// A meal that isn't in today's day (or never was) can't go in.
    @Test func onlyTodaysMealsGoIn() async throws {
        let home = try await HouseholdTableHome.make()
        #expect(await actions(home, "mike").leftovers(UUID(), false) == .notNow)
        #expect(fridge(home, "mike").tubs.isEmpty)
    }

    // MARK: - Eat

    @Test func eatLogsTheAmountAndSaysYouHadSome() async throws {
        let (home, key) = try await chiliInTheFridge(), told = Told()
        let tub = try #require(fridge(home, rae).tub(key))
        actions(home, rae).eat(home.helping(tub.asDish, servings: 1.5, time: Date()), told.reporter)
        let meal = try #require(home.app(rae).day.meals.first)
        #expect(told.logs == 1 && told.days.flatMap(\.meals).map(\.id) == [meal.id] && told.days.first?.dayKey == home.app(rae).todayKey)
        #expect(meal.name == "Turkey chili" && meal.macros == tub.asDish.macros(servings: 1.5) && meal.loggedAmount?.servings == 1.5)
        #expect(!String(describing: meal).contains("mike"), "it names no cook")
        await home.settle(rae)
        #expect(await HouseholdAppRig.wait { fridge(home, rae).tub(key)?.hadSome == true })
        // Leftovers of what was had: the dish it was had of, cooked when it was, and it is in already.
        let offer = try #require(actions(home, rae).leftoversOffer(meal))
        #expect(offer.dish == "Turkey chili" && offer.cookedAt == tub.cookedAt)
        #expect(await actions(home, rae).leftovers(meal.id, false) == .alreadyIn(by: "Mike"))
    }

    /// A tub that went while its Eat sheet was open is added all the same.
    @Test func aTubThatWentCanStillBeEaten() async throws {
        let (home, key) = try await chiliInTheFridge(), told = Told()
        let tub = try #require(fridge(home, rae).tub(key))
        #expect(await actions(home, "mike").gone(key))
        try await home.meet("mike", rae)
        #expect(await HouseholdAppRig.wait { fridge(home, rae).tubs.isEmpty })
        actions(home, rae).eat(home.helping(tub.asDish, time: Date()), told.reporter)
        #expect(told.logs == 1 && home.app(rae).day.meals.map(\.name) == ["Turkey chili"])
    }

    // MARK: - Undo

    @Test func undoOfPutAwayAndOfGone() async throws {
        let (home, key) = try await chiliInTheFridge(), mike = actions(home, "mike")
        #expect(await mike.undo(.putAway(key)))
        #expect(fridge(home, "mike").tubs.isEmpty && home.onTable("mike") == ["Turkey chili"])
        #expect(await mike.putAway(key) == .into(key))
        #expect(await mike.gone(key))
        #expect(fridge(home, "mike").tubs.isEmpty && home.onTable("mike").isEmpty)
        #expect(await mike.undo(.gone(key)))
        #expect(fridge(home, "mike").tubs.map(\.key) == [key])
    }

    @Test func undoOfLeftovers() async throws {
        let home = try await HouseholdTableHome.make(), meal = logSalad(home, "mike"), mike = actions(home, "mike")
        guard case .into(let key) = await mike.leftovers(meal.id, true) else {
            Issue.record("not in")
            return
        }
        let tub = try #require(fridge(home, "mike").tub(key))
        #expect(tub.isPrivate && tub.canShare, "Mine, in this person's own fridge")
        try await home.meet("mike", rae)
        #expect(fridge(home, rae).tubs.isEmpty, "Mine reaches nobody else")
        #expect(await mike.undo(.leftovers(key)))
        #expect(fridge(home, "mike").tubs.isEmpty)
    }
}
