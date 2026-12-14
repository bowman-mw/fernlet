// HouseholdTableHavingStoreTests.swift
// Being asked, having some, and everything that ends either (household step 3b, spec section 19). Fernlet itself on every device,
// no radio.

import DiaryStore
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

@MainActor
@Suite(.serialized)
struct HouseholdTableHavingStoreTests {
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

    /// Mike cooked a chili, and Rae's phone has it and asks.
    private func chiliAtRaes(_ labels: [String] = ["mike", "rae"]) async throws -> HouseholdTableHome {
        let home = try await HouseholdTableHome.make(labels)
        await home.cooked("mike")
        try await home.meet("mike", rae)
        try #require(await HouseholdAppRig.wait { home.board(rae).showsAsk }, "precondition: the card is up")
        return home
    }

    // MARK: - Who is here

    /// Pick 4: an iPhone says who is here, an iPad only what's on the table.
    @Test func onlyAnIPhoneSaysWhoIsHere() async throws {
        let home = try await HouseholdTableHome.make(["mike", "mike/pad", "rae", "sam"])
        await home.sync("mike", "mike/pad", "sam", rae)
        await home.cooked("mike")
        try await home.meet("mike", "mike/pad")
        try await home.meet("mike/pad", rae)
        #expect(await HouseholdAppRig.wait { home.board(rae).showsAsk })
        #expect(home.board(rae).hereNames.isEmpty && home.board(rae).table.toAsk.count == 1, "only the iPad is here")
        #expect(!home.board("mike").showsAsk && !home.board("mike/pad").showsAsk, "never about one's own")
        // Names only come while the card is up.
        try await home.meet("sam", rae)
        try await home.meet("mike", rae)
        let here = ["Sam", "Mike"]
        #expect(home.board(rae).hereNames == here, "in the order they came")
        home.radios[rae]?.iPhonesHere = []
        home.app(rae).refreshHouseholdTableBoard()
        #expect(home.board(rae).hereNames == here)
        // Asked afresh, only those who are here then.
        home.app(rae).householdLeftFront()
        home.toFront(rae)
        #expect(await HouseholdAppRig.wait { home.board(rae).showsAsk })
        #expect(home.board(rae).hereNames.isEmpty)
    }

    /// Two people of one name are two, and whoever is blocked while the card is up is named no more.
    @Test func theCardNamesPeopleAndNotNames() async throws {
        let home = try await HouseholdTableHome.make(["mike", "rae", "sam"], names: ["mike": "Alex", "sam": "Alex"])
        await home.cooked("mike")
        try await home.meet("mike", rae)
        try await home.meet("sam", rae)
        #expect(await HouseholdAppRig.wait { home.board(rae).showsAsk })
        #expect(home.board(rae).hereNames == ["Alex", "Alex"])
        #expect(await home.app(rae).blockHouseholdMember(home.member("sam")))
        #expect(await HouseholdAppRig.wait { home.board(rae).hereNames == ["Alex"] })
        #expect(home.board(rae).showsAsk, "Mike's dish is still asked about")
    }

    @Test func aMealKeepsItsCreditsOnceTheDishIsAllEaten() async throws {
        let home = try await HouseholdTableHome.make(), app = home.app(rae)
        var content = DishFixtures.content()
        content.foods = content.foods.map { food in
            var food = food
            food.source = .openFoodFacts
            return food
        }
        let dish = HouseholdTableDish(key: HouseholdDishKey(cook: home.member("mike"), meal: UUID()), isMine: false, content: content, cookedAt: Date())
        let meal = try #require(MealBuilder.mealFromRecipe(content.recipe, mealType: .dinner, foodItems: content.foods))
        #expect(app.householdDataAttribution(for: meal) == nil, "precondition: no dish, no credit")
        for isGone in [false, true] {
            var board = home.board(rae)
            (board.table.dishes, board.table.cleared) = isGone ? ([], [dish]) : ([dish], [])
            app.household.showTable(board)
            #expect(app.householdDataAttribution(for: meal) != nil)
        }
    }

    @Test func notNowAsksNoMoreAndKeepsTheDish() async throws {
        let home = try await chiliAtRaes()
        home.actions(rae).notNow()
        #expect(!home.board(rae).showsAsk, "it goes at once")
        await home.settle(rae)
        home.app(rae).householdLeftFront()
        home.toFront(rae)
        await home.settle(rae)
        try await home.meet("mike", rae)
        #expect(!home.board(rae).showsAsk && home.onTable(rae) == ["Turkey chili"])
        #expect(home.board(rae).table.dishes.first?.said == .later)
        // Another dish is another question.
        await home.cooked("mike", "Garlic bread")
        try await home.meet("mike", rae)
        #expect(await HouseholdAppRig.wait { home.board(rae).showsAsk })
        #expect(home.board(rae).table.toAsk.map(\.name) == ["Garlic bread"])
    }

    @Test func itWaitsWhileSomebodyCooksAndWhileFernletIsAway() async throws {
        let home = try await chiliAtRaes(), screen = UUID()
        home.app(rae).cookingScreenAppeared(screen)
        #expect(!home.board(rae).showsAsk)
        home.app(rae).cookingScreenDisappeared(screen)
        #expect(await HouseholdAppRig.wait { home.board(rae).showsAsk })
        home.app(rae).householdLeftFront()
        #expect(!home.board(rae).showsAsk)
        await home.settle(rae)
        #expect(!home.board(rae).showsAsk)
        home.toFront(rae)
        #expect(await HouseholdAppRig.wait { home.board(rae).showsAsk })
    }

    @Test func moreDishesRaiseTheNumberWhileTheCardIsUp() async throws {
        let home = try await chiliAtRaes()
        await home.cooked("mike", "Garlic bread")
        try await home.meet("mike", rae)
        #expect(home.board(rae).showsAsk && home.board(rae).table.toAsk.count == 2)
    }

    /// A person is asked once, not once a device, and the other device's answer is read just before the card.
    @Test func theOtherDeviceDoesNotAskAgain() async throws {
        let home = try await chiliAtRaes(["mike", "rae", "rae/pad"])
        home.actions(rae).notNow()
        await home.settle(rae)
        try await home.meet("mike", "rae/pad")
        await home.settle("rae/pad")
        #expect(!home.board("rae/pad").showsAsk)
        #expect(home.board("rae/pad").table.dishes.first?.said == .later)
    }

    @Test func takenOffNobodyIsAskedAndAllEatenStillAsks() async throws {
        let home = try await HouseholdTableHome.make(["mike", "rae", "sam"])
        await home.cooked("mike")
        await home.cooked("mike", "Garlic bread")
        let chili = try #require(home.board("mike").table.dishes.first { $0.name == "Turkey chili" }), bread = try #require(home.board("mike").table.dishes.first { $0.name == "Garlic bread" })
        try await home.meet("mike", "sam")
        #expect(await home.actions("sam").allEaten(bread.key))
        #expect(await home.actions("mike").takeOff(chili.key))
        #expect(await home.actions("sam").takeOff(bread.key) == false, "the cook's alone")
        try await home.meet("mike", "sam")
        try await home.meet("sam", rae)
        #expect(await HouseholdAppRig.wait { home.board(rae).showsAsk })
        let board = home.board(rae)
        #expect(board.table.toAsk.map(\.name) == ["Garlic bread"] && board.table.dishes.isEmpty && board.table.cleared.map(\.name) == ["Garlic bread"])
        // Undo of it is the last word.
        #expect(await home.actions(rae).putBack(bread.key))
        #expect(home.onTable(rae) == ["Garlic bread"])
    }

    // MARK: - Having some

    @Test func somethingHadGoesInAtTheTimeItWasCooked() async throws {
        let home = try await chiliAtRaes(), told = Told(), dish = try #require(home.board(rae).table.toAsk.first)
        home.actions(rae).add([home.helping(dish, servings: 1.5)], told.reporter)
        let day = FernletDate.dayKey(for: dish.cookedAt), meal = try #require(home.app(rae).loadDay(for: day).meals.first)
        #expect(told.logs == 1 && told.days.flatMap(\.meals).map(\.id) == [meal.id] && told.days.first?.dayKey == day)
        #expect(meal.loggedAt == dish.cookedAt && meal.mealType == HouseholdTableDraft.meal(at: dish.cookedAt) && meal.name == "Turkey chili")
        let once = dish.macros(servings: 1.5)
        #expect(once.protein > 0 && meal.macros == once && meal.loggedAmount?.servings == 1.5, "from the foods that came with the dish")
        #expect(!String(describing: meal).contains("mike"), "it names no cook")
        await home.settle(rae)
        #expect(!home.board(rae).showsAsk && home.board(rae).table.dishes.first?.said == .had)
        #expect(home.app(rae).recipes.isEmpty, "and nothing comes into the book")
        // Nothing of it reaches the cook.
        let changes = home.radios[rae]?.changes
        try await home.meet("mike", rae)
        #expect(home.board("mike").table.dishes.first.map { $0.said == .had } == true, "that is what Mike had himself")
        #expect(changes == home.radios[rae]?.changes && home.app("mike").day.meals.count == 1)
    }

    @Test func severalDishesAreOneLogOverTwoDays() async throws {
        let home = try await chiliAtRaes(), told = Told()
        await home.cooked("mike", "Garlic bread")
        try await home.meet("mike", rae)
        let dishes = home.board(rae).table.toAsk
        try #require(dishes.count == 2)
        let yesterday = Date().addingTimeInterval(-86_400)
        home.actions(rae).add([home.helping(dishes[0], time: yesterday), home.helping(dishes[1])], told.reporter)
        #expect(told.logs == 1 && told.days.count == 2)
        let notice = MealLogNotification(days: told.days, todayKey: home.app(rae).todayKey)
        #expect(notice.meals.count == 2)
        for day in notice.days { for meal in day.meals { #expect(home.app(rae).deleteMeal(meal, loggedTo: day.dayKey)) } }
        await home.settle(rae)
        #expect(home.app(rae).day.meals.isEmpty && home.app(rae).loadDay(for: FernletDate.dayKey(for: yesterday)).meals.isEmpty)
        #expect(home.board(rae).table.dishes.allSatisfy { $0.said == .none } && !home.board(rae).showsAsk, "taken back, and not asked again")
    }

    @Test func doneOnNoneAsksNoMore() async throws {
        let home = try await chiliAtRaes()
        home.actions(rae).hadNone(home.board(rae).table.toAsk.map(\.key))
        await home.settle(rae)
        #expect(!home.board(rae).showsAsk && home.board(rae).table.toAsk.isEmpty && home.app(rae).day.meals.isEmpty)
    }

    @Test func allEatenWhileTheSheetIsOpenItCanStillBeAdded() async throws {
        let home = try await chiliAtRaes(), told = Told(), dish = try #require(home.board(rae).table.toAsk.first)
        #expect(await home.actions("mike").allEaten(dish.key))
        try await home.meet("mike", rae)
        #expect(home.board(rae).table.cleared.map(\.key) == [dish.key])
        home.actions(rae).add([home.helping(dish)], told.reporter)
        await home.settle(rae)
        #expect(told.days.count == 1 && home.board(rae).table.cleared.isEmpty)
    }

    /// All eaten, added by mistake, and taken back: it waits under All eaten to be added again, and nobody asks.
    @Test func takenBackAfterAllEatenItCanBeAddedAgain() async throws {
        let home = try await chiliAtRaes(), told = Told(), chili = try #require(home.board(rae).table.toAsk.first)
        await home.cooked("mike", "Garlic bread")
        try await home.meet("mike", rae)
        let bread = try #require(home.board(rae).table.toAsk.first { $0.name == "Garlic bread" })
        home.actions(rae).hadNone([bread.key])
        for key in [chili.key, bread.key] { #expect(await home.actions("mike").allEaten(key)) }
        try await home.meet("mike", rae)
        #expect(home.board(rae).table.cleared.map(\.key) == [chili.key], "of the bread Rae said none, and that stands")
        home.actions(rae).add([home.helping(chili, servings: 2)], told.reporter)
        await home.settle(rae)
        #expect(home.board(rae).table.cleared.isEmpty)
        let day = try #require(told.days.first)
        for meal in day.meals { #expect(home.app(rae).deleteMeal(meal, loggedTo: day.dayKey)) }
        await home.settle(rae)
        #expect(home.board(rae).table.cleared.map(\.key) == [chili.key])
        #expect(home.board(rae).table.toAsk.isEmpty && !home.board(rae).showsAsk)
        // And then None is said after all: now it goes.
        home.actions(rae).hadNone([chili.key])
        await home.settle(rae)
        #expect(home.board(rae).table.cleared.isEmpty && home.board(rae).table.toAsk.isEmpty)
    }

    /// The sheet is open on the iPad while the same person adds the dish on the iPhone.
    @Test func anOpenSheetSaysWhatTheOtherDeviceAdded() async throws {
        let home = try await HouseholdTableHome.make(["mike", "rae", "rae/pad"])
        await home.cooked("mike")
        for device in [rae, "rae/pad"] { try await home.meet("mike", device) }
        let opened = home.board("rae/pad").table.toAsk
        func now() -> [HouseholdTableDish] { HouseholdTableAmountsSheet.standing(opened, in: home.board("rae/pad").table) }
        #expect(now().count == 1 && !HouseholdTableAmountsSheet.wasHadMeanwhile(now()[0], openedWith: opened))
        home.actions(rae).add([home.helping(opened[0])], .none)
        await home.sync(rae, "rae/pad")
        #expect(now().count == 1 && HouseholdTableAmountsSheet.wasHadMeanwhile(now()[0], openedWith: opened))
        #expect(!HouseholdTableAmountsSheet.wasHadMeanwhile(now()[0], openedWith: now()), "opened for more, it says nothing new")
    }

    @Test func aMealThatGoesInADecoyIsToldAfterIt() async throws {
        let home = try await chiliAtRaes(), told = Told(), app = home.app(rae)
        home.actions(rae).add([home.helping(try #require(home.board(rae).table.toAsk.first))], told.reporter)
        await home.settle(rae)
        let day = try #require(told.days.first), meal = try #require(day.meals.first)
        app.duressSessionActive = true
        #expect(!home.board(rae).isOn && app.deleteMeal(meal, loggedTo: day.dayKey))
        app.duressSessionActive = false
        home.toFront(rae)
        await home.settle(rae)
        #expect(home.board(rae).table.dishes.first?.said == HouseholdTableSaid.none)
    }

    // MARK: - Twice

    /// Rae's phone and iPad both asked before they had heard from each other, and both are in her day on this phone.
    private func twice() async throws -> (home: HouseholdTableHome, meals: [HouseholdTableMeal], dish: HouseholdDishKey) {
        let home = try await HouseholdTableHome.make(["mike", "rae", "rae/pad"]), told = Told()
        await home.cooked("mike")
        for device in [rae, "rae/pad"] { try await home.meet("mike", device) }
        for device in [rae, "rae/pad"] {
            try #require(await HouseholdAppRig.wait { home.board(device).showsAsk }, "precondition: \(device) asks")
        }
        let dish = try #require(home.board(rae).table.toAsk.first)
        // Both answer in the same moment: neither has read the other's.
        home.actions(rae).add([home.helping(dish)], told.reporter)
        home.actions("rae/pad").add([home.helping(dish, servings: 2)], told.reporter)
        await home.settleAll()
        await home.sync(rae, "rae/pad", rae, "rae/pad")
        let other = try #require(told.days.last?.meals.first)
        return (home, [HouseholdTableMeal(other, dayKey: try #require(told.days.last?.dayKey))], dish.key)
    }

    @Test func twiceIsAskedOnlyWhereBothAreInTheDay() async throws {
        let (home, _, key) = try await twice(), desk = try home.desk(rae)
        #expect(desk.table.dish(key)?.twice?.meals.count == 2, "precondition: the drawer holds both")
        #expect(home.board(rae).table.dish(key)?.twice == nil, "the iPad's meal hasn't come to this phone's day yet")
        #expect(home.board(rae).table.dish(key)?.said == .had)
        // It comes, as the day's own sync brings it.
        let padMeal = try #require(home.app("rae/pad").loadDay(for: FernletDate.dayKey(for: Date())).meals.first ?? home.app("rae/pad").loadDay(for: home.app("rae/pad").todayKey).meals.first)
        let day = try #require(desk.table.dish(key)?.twice?.meals.first { $0.id == padMeal.id }?.dayKey)
        #expect(home.app(rae).diary.mutateDay(date: day) { $0.meals.append(padMeal) })
        home.app(rae).refreshHouseholdTableBoard()
        let twice = try #require(home.board(rae).table.dish(key)?.twice)
        #expect(Set(twice.meals.compactMap(\.servings)) == [1, 2])
        // Remove takes that one out and leaves the other.
        home.actions(rae).removeMeal(try #require(twice.meals.first { $0.id == padMeal.id }))
        await home.settle(rae)
        #expect(home.app(rae).loadDay(for: day).meals.count == 1 && home.board(rae).table.dish(key)?.twice == nil)
        #expect(home.board(rae).table.dish(key)?.said == .had)
    }

    @Test func anAdjustedAmountIsSaidOfTheDishToo() async throws {
        let (home, _, key) = try await twice(), app = home.app(rae), desk = try home.desk(rae)
        let mine = try #require(desk.table.dish(key)?.twice?.meals.first { $0.servings == 1 })
        var meal = try #require(app.loadDay(for: mine.dayKey).meals.first { $0.id == mine.id })
        meal.loggedAmount?.quantity = 3
        app.updateMealCorrection(mealID: meal.id, name: meal.name, mealType: meal.mealType, macros: meal.macros,
                                 amount: MealAmountCorrection(logged: meal.loggedAmount, micronutrients: Micronutrients(), isOnlyChange: true), date: mine.dayKey)
        await home.settle(rae)
        #expect(Set(desk.table.dish(key)?.twice?.meals.compactMap(\.servings) ?? []) == [2, 3])
    }

    // MARK: - What ends it

    @Test func reportingADishBlocksItsCook() async throws {
        let home = try await chiliAtRaes(), dish = try #require(home.board(rae).table.toAsk.first)
        #expect(await home.actions(rae).report(dish.key))
        await home.settle(rae)
        #expect(home.onTable(rae).isEmpty && !home.board(rae).showsAsk)
        #expect(home.app(rae).isBlockedProximitySigningKey(home.key("mike")))
        #expect(await HouseholdAppRig.wait { !home.board(rae).people.contains { $0.member == home.member("mike") } }, "nor is the cook at the table")
        #expect(home.board(rae).isOn)
    }

    /// Sam cooked, the dish is at Rae's, and Sam is out: what Rae blocks or reports of Sam's stays gone, though iCloud is read again.
    @Test(arguments: [true, false]) func aBlockHoldsAfterItsPersonHasLeft(_ blocksFirst: Bool) async throws {
        let home = try await HouseholdTableHome.make(["mike", "rae", "sam"]), app = home.app(rae), sam = home.member("sam")
        await home.cooked("sam", "Garlic bread")
        try await home.meet("sam", rae)
        let dish = try #require(home.board(rae).table.toAsk.first)
        if blocksFirst { #expect(await app.blockHouseholdMember(sam)) }
        #expect(await home.app("sam").leaveHousehold())
        await home.sync("sam", rae)
        #expect(await HouseholdAppRig.wait { !app.household.model.people.contains { $0.member == sam } }, "precondition: Sam is out here")
        if !blocksFirst {
            #expect(home.onTable(rae) == ["Garlic bread"], "precondition: what Sam cooked is here for its 2 days")
            #expect(await home.actions(rae).report(dish.key))
        }
        // The blocks zone is read to the end, more than once.
        await home.sync(rae, rae)
        let runtime = try #require(app.householdRuntime)
        #expect(await HouseholdAppRig.wait { await runtime.blocks?.hasRead == true }, "precondition")
        await home.sync(rae)
        #expect(await runtime.session.replica.blocked == [sam])
        #expect(await runtime.session.replica.readersAreOwed == false, "and this person's own things go on going up")
        #expect(home.onTable(rae).isEmpty && home.board(rae).table.toAsk.isEmpty && !home.board(rae).showsAsk)
        let zone = HouseholdBlocks.members(in: await runtime.blocks?.visible(.block) ?? [])
        #expect(zone == [sam], "kept for Rae's other devices")
        // It ends where every block ends.
        app.unblockProximityPeer(signingPublicKey: home.key("sam"))
        #expect(await HouseholdAppRig.wait { home.onTable(rae) == ["Garlic bread"] })
    }

    @Test func leavingTakesTheTableAway() async throws {
        let home = try await chiliAtRaes()
        #expect(await home.app(rae).leaveHousehold())
        #expect(await HouseholdAppRig.wait { !home.board(rae).isOn })
        #expect(home.onTable(rae).isEmpty && !home.board(rae).showsAsk && home.onTable("mike") == ["Turkey chili"])
    }

    @Test func aDecoyAPauseAndAnotherAccountHaveNoTable() async throws {
        let home = try await chiliAtRaes(), app = home.app(rae)
        func isGone() -> Bool { app.householdTable == nil && home.board(rae) == HouseholdTableBoard() }
        app.duressSessionActive = true
        #expect(isGone())
        home.actions(rae).notNow()
        app.duressSessionActive = false
        home.toFront(rae)
        #expect(await HouseholdAppRig.wait { home.board(rae).showsAsk }, "and afterwards it asks: nothing was answered in there")
        app.ageAssurance.applyDetermination(lowerBound: nil, upperBound: nil, provenance: nil, hasCommunicationLimits: true)
        app.applyHouseholdGate()
        #expect(isGone())
        app.ageAssurance.applyDetermination(lowerBound: 18, upperBound: nil, provenance: nil, hasCommunicationLimits: false)
        app.applyHouseholdGate()
        #expect(await HouseholdAppRig.wait { home.board(rae).isOn })
        home.account.isAnother = true
        app.refreshHouseholdSnapshot()
        #expect(await HouseholdAppRig.wait { isGone() }, "another Apple Account is signed in")
        home.account.isAnother = false
        app.refreshHouseholdSnapshot()
        #expect(await HouseholdAppRig.wait { home.board(rae).isOn })
    }

    @Test func deleteEverythingLeavesNothingOfIt() async throws {
        let home = try await chiliAtRaes(), app = home.app(rae)
        weak let desk = app.householdRuntime?.table
        app.startCookingRun(home.recipe(rae, "Soup"), cookedServings: 2)
        #expect(await app.closeHouseholdForWipe())
        #expect(home.board(rae) == HouseholdTableBoard() && app.householdTableKeeping.cooks.isEmpty && app.householdTable == nil)
        #expect(await HouseholdAppRig.wait { desk == nil }, "the desk is let go of")
    }

    // MARK: - Notices

    @Test func theSwitchOffIsSaidOnTheLineAndOnThePage() async throws {
        let home = try await HouseholdTableHome.make(["mike", "rae"])
        #expect(await home.app("mike").setHouseholdCatchUp(isOn: false))
        await home.settle("mike")
        let meal = await home.cooked("mike")
        #expect(home.onTable("mike") == ["Turkey chili"] && home.line("mike", meal)?.isOn == true, "it waits here")
        #expect(home.board("mike").lineNotice == .switchIsOff && home.board("mike").notice == .switchIsOff)
        #expect(await home.actions("mike").turnOnCatchUp())
        await home.settle("mike")
        #expect(home.board("mike").lineNotice == nil && home.board("mike").notice == nil)
        try await home.meet("mike", rae)
        #expect(home.onTable(rae) == ["Turkey chili"], "and goes to the others once it is on again")
    }

    @Test func threeFailedCatchUpsInARowAreSaidOnThePageAlone() async throws {
        let home = try await HouseholdTableHome.make(["mike", "rae"]), radio = try #require(home.radios["mike"])
        radio.failedTalks = [home.key(rae): 2]
        #expect(home.board("mike").notice == nil)
        radio.failedTalks = [home.key(rae): 3]
        #expect(home.board("mike").notice == .cantCatchUp("Rae"))
        #expect(home.board("mike").lineNotice == nil)
        radio.failedTalks = [:]
        #expect(home.board("mike").notice == nil, "and goes by itself")
    }
}
