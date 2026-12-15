import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// Leftovers on a logged meal, and Mine tubs (household step 4d): which dish a meal is, the row a logged meal makes and how little
/// it counts, Mine in one's own fridge alone and never on the board, Make it anyone's or mine, the Undos, and day 5.
@MainActor
@Suite struct HouseholdFridgeLeftoversTests {
    private let hour = SimTable.hour, day = SimTable.day

    // MARK: - Anyone's

    /// Mike logged lunch, with no recipe: Leftovers writes the dish, says "fridge", and nobody is asked about it or sees it on the table.
    @Test func leftoversOfALoggedMealGoInForEveryone() async throws {
        let house = try await SimTable.make(), meal = UUID()
        let dish = house.desk("mike").key(of: meal)
        #expect(await house.leftovers("mike", meal: meal, ago: hour) == .inFridge(dish))
        let row = try #require(await house.rows("mike", .dish).first)
        #expect(row.header.rank == HouseholdTodayRank.loggedMeal && row.header.item == dish.item)
        await house.meetAll()
        for label in ["mike", "rae", "sam"] {
            #expect(house.tubs(label) == ["Lunch"] && house.onTable(label).isEmpty && house.asked(label).isEmpty, "\(label)")
            #expect(house.tub(label, dish)?.fromMeal == true && house.tub(label, dish)?.cookedAt == HouseholdDishBody.wholeSecond(house.now - hour))
        }
        _ = await house.desk("rae").tubGone(dish)
        await house.meetAll()
        #expect(house.cleared("sam").isEmpty && house.asked("sam").isEmpty, "nor under All eaten")
    }

    /// Living alone it goes straight in.
    @Test func aloneItGoesIn() async throws {
        let house = try await SimTable.make(["mike", "mike/pad"]), meal = UUID()
        #expect(await house.leftovers("mike", meal: meal) == .inFridge(house.desk("mike").key(of: meal)))
        #expect(house.tubs("mike") == ["Lunch"] && !house.fridge("mike").othersAreIn)
        await house.meet("mike", "mike/pad")
        #expect(house.tubs("mike/pad") == ["Lunch"])
    }

    /// A recipe the cook logged has its page: the tub says so.
    @Test func aLoggedRecipeIsNoMealOnly() async throws {
        let house = try await SimTable.make(["mike", "rae"]), meal = UUID()
        _ = await house.leftovers("mike", meal: meal, "Turkey chili", fromMeal: false)
        await house.meet("mike", "rae")
        #expect(house.fridge("rae").tubs.first?.fromMeal == false && house.tubs("rae") == ["Turkey chili"])
    }

    @Test func pastDayFourThereAreNoLeftovers() async throws {
        let house = try await SimTable.make(["mike", "rae"]), meal = UUID()
        let fiveDays = 4 * day + house.now.timeIntervalSince(SimTable.calendar.startOfDay(for: house.now)) + 1
        #expect(await house.leftovers("mike", meal: meal, ago: fiveDays) == .notNow)
        #expect(await house.leftovers("mike", meal: meal, mine: true) != .notNow, "today is fine")
        #expect(await house.leftovers("rae", meal: UUID(), ago: -day - 1) == .notNow, "more than a day ahead")
        let (mikes, raes) = (await house.rows("mike", .dish), await house.rows("rae", .dish))
        #expect(mikes.isEmpty && raes.isEmpty)
    }

    /// Mike's iPad put his dinner on at All done; his iPhone, not having heard, made leftovers of the same meal. All done's body stands.
    @Test func aLoggedMealsBodyCountsLessThanAllDone() async throws {
        let house = try await SimTable.make(["mike", "mike/pad", "rae"]), meal = UUID()
        let dish = try await house.cook("mike/pad", "Turkey chili", meal: meal)
        await house.advance(60)
        #expect(await house.leftovers("mike", meal: meal, "Lunch") == .inFridge(dish))
        await house.meetAll()
        for label in ["mike", "mike/pad", "rae"] { #expect(house.tubs(label) == ["Turkey chili"], "\(label)") }
        #expect(house.tub("rae", dish)?.fromMeal == false)
    }

    // MARK: - Which dish

    /// Rae had some of Mike's dish, on her iPad: Leftovers on that meal, on her iPhone, puts Mike's dish away and writes no dish.
    @Test func leftoversFindTheDishThroughTheDrawer() async throws {
        let house = try await SimTable.make(["mike", "rae", "rae/pad"]), dish = try await house.cook("mike")
        await house.meetAll()
        let meal = await house.have("rae/pad", dish)
        await house.sync("rae/pad", "rae")
        #expect(await house.leftovers("rae", meal: meal) == .inFridge(dish))
        #expect(await house.rows("rae", .dish).map(\.header.owner) == [dish.owner])
        await house.meetAll()
        #expect(house.tubs("mike") == ["Turkey chili"] && house.tub("rae", dish)?.said == .had)
        #expect(await house.leftovers("rae", meal: UUID()) != .inFridge(dish), "another meal of hers is her own")
    }

    /// The cook's own meal logged at All done is the dish on the table, found through the drawer or the meal alike.
    @Test func theCooksOwnLogIsTheDish() async throws {
        let house = try await SimTable.make(["mike", "rae"]), meal = UUID(), dish = try await house.cook("mike", meal: meal)
        await house.have("mike", dish, wasAsked: false, meal: meal)
        #expect(await house.leftovers("mike", meal: meal) == .inFridge(dish))
        #expect(await house.rows("mike", .dish).count == 1 && house.onTable("mike").isEmpty)
    }

    // MARK: - Mine

    /// Rae's helping of Mike's dish becomes a Mine tub: in her fridge alone, off her own table, and nothing on the board: the dish is
    /// still on the others' table, and they are still asked (review finding 3: a "gone" of hers could hide somebody's Put away).
    @Test func aHousematesMineWritesNothingOnTheBoard() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        let meal = await house.have("rae", dish)
        let before = await house.room.held("rae")
        #expect(await house.leftovers("rae", meal: meal, mine: true) == .inFridge(dish))
        let added = await house.room.held("rae").subtracting(before)
        #expect(added.isEmpty && house.wrote["rae"] == nil, "no word")
        #expect(await house.room.state("rae", "mike", dish.item) == nil && house.onTable("rae").isEmpty)
        let tub = try #require(house.tub("rae", dish))
        #expect(tub.isPrivate && !tub.isMine && tub.canShare && !tub.canKeep && tub.said == .had)
        await house.meetAll()
        #expect(house.tubs("mike").isEmpty && house.tubs("sam").isEmpty && house.onTable("sam") == ["Turkey chili"])
        #expect(house.asked("sam") == ["Turkey chili"], "Sam is still asked")
        #expect(house.tubs("rae") == ["Turkey chili"])
    }

    /// Mine of one's own logged meal: nothing at all on the board, and on one's other device through one's own drawer.
    @Test func mineOfOnesOwnMealIsNeverOnTheBoard() async throws {
        let house = try await SimTable.make(["mike", "mike/pad", "rae"]), meal = UUID(), dish = house.desk("mike").key(of: meal)
        #expect(await house.leftovers("mike", meal: meal, mine: true) == .inFridge(dish))
        #expect(await house.room.held("mike").isEmpty && house.wrote["mike"] == nil)
        let tub = try #require(house.tub("mike", dish))
        #expect(tub.isPrivate && tub.isMine && tub.canShare && !tub.canKeep && tub.fromMeal)
        await house.sync("mike", "mike/pad")
        await house.meetAll()
        let raesBoard = await house.room.held("rae")
        #expect(house.tubs("mike/pad") == ["Lunch"] && house.tubs("rae").isEmpty && raesBoard.isEmpty)
        #expect(await house.leftovers("mike", meal: meal) == .alreadyIn(by: nil), "one pot, one tub: Mine is in already")
    }

    /// One pot, one tub, also for Mine.
    @Test func noMineOfWhatIsInTheFridge() async throws {
        let house = try await SimTable.make(["mike", "rae"]), dish = try await house.cook("mike")
        await house.meetAll()
        let meal = await house.have("rae", dish)
        _ = await house.putAway("mike", dish)
        await house.meetAll()
        #expect(await house.leftovers("rae", meal: meal, mine: true) == .alreadyIn(by: await house.member("mike")))
        #expect(await house.mineRows("rae").isEmpty)
    }

    @Test func makeItAnyonesAndMakeItMine() async throws {
        let house = try await SimTable.make(), meal = UUID(), dish = house.desk("mike").key(of: meal)
        _ = await house.leftovers("mike", meal: meal)
        await house.meetAll()
        #expect(house.tub("mike", dish)?.canKeep == true && house.tub("rae", dish)?.canKeep == false)
        #expect(await house.desk("rae").makeMine(dish) == false, "only one's own")
        #expect(await house.desk("mike").makeMine(dish))
        await house.meetAll()
        #expect(house.tub("mike", dish)?.isPrivate == true && house.tubs("rae").isEmpty && house.tubs("sam").isEmpty)
        #expect(await house.desk("mike").makeAnyones(dish))
        #expect(await house.mineRows("mike").isEmpty)
        await house.meetAll()
        for label in ["mike", "rae", "sam"] { #expect(house.tub(label, dish)?.isPrivate == false, "\(label)") }
    }

    /// Rae's Mine tub of Mike's dish, made anyone's: it goes into everybody's fridge, from "gone".
    @Test func aHelpingMadeAnyones() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        _ = await house.leftovers("rae", meal: await house.have("rae", dish), mine: true)
        #expect(await house.desk("rae").makeAnyones(dish))
        await house.meetAll()
        for label in ["mike", "rae", "sam"] { #expect(house.tubs(label) == ["Turkey chili"] && house.tub(label, dish)?.isPrivate == false, "\(label)") }
    }

    /// Mike took his dish off: Rae's Mine tub of it can't be made anyone's, since her "fridge" would count for nothing.
    @Test func aMineTubOfADishItsCookTookOffStaysMine() async throws {
        let house = try await SimTable.make(["mike", "rae"]), dish = try await house.cook("mike")
        await house.meetAll()
        _ = await house.leftovers("rae", meal: await house.have("rae", dish), mine: true)
        #expect(house.tub("rae", dish)?.canShare == true)
        await house.meetAll()
        #expect(await house.desk("mike").takeOff(dish))
        await house.meetAll()
        let tub = try #require(house.tub("rae", dish))
        #expect(tub.isPrivate && !tub.canShare)
        #expect(await house.desk("rae").makeAnyones(dish) == false)
        let mine = await house.mineRows("rae")
        #expect(mine.count == 1 && house.tubs("mike").isEmpty)
    }

    /// A Mine tub of one's own meal whose row is not on the board: Make it anyone's writes the dish from the tub first.
    @Test func makeItAnyonesWritesTheDishFromTheTub() async throws {
        let house = try await SimTable.make(["mike", "rae"]), meal = UUID(), dish = house.desk("mike").key(of: meal)
        _ = await house.leftovers("mike", meal: meal, ago: day, mine: true)
        #expect(await house.desk("mike").makeAnyones(dish))
        let row = try #require(await house.rows("mike", .dish).first)
        #expect(row.header.rank == HouseholdTodayRank.loggedMeal)
        await house.meet("mike", "rae")
        let tub = try #require(house.tub("rae", dish))
        #expect(tub.age == 1 && tub.fromMeal && !tub.isPrivate)
    }

    @Test func goneOfAMineTubAndItsUndo() async throws {
        let house = try await SimTable.make(["mike", "rae"]), meal = UUID(), dish = house.desk("mike").key(of: meal)
        _ = await house.leftovers("mike", meal: meal, mine: true)
        #expect(await house.desk("mike").tubGone(dish))
        let (mine, board) = (await house.mineRows("mike"), await house.room.held("mike"))
        #expect(house.tubs("mike").isEmpty && mine.isEmpty && board.isEmpty)
        #expect(await house.desk("mike").tubBack(dish))
        #expect(house.tubs("mike") == ["Lunch"] && house.tub("mike", dish)?.isPrivate == true)
    }

    /// A Mine tub of a cook who is blocked is hidden, and kept.
    @Test func aBlockedCooksMineTubIsHidden() async throws {
        let house = try await SimTable.make(["mike", "rae"]), dish = try await house.cook("mike")
        await house.meetAll()
        _ = await house.leftovers("rae", meal: await house.have("rae", dish), mine: true)
        try await house.room.block("mike", by: "rae")
        await house.look()
        let mine = await house.mineRows("rae")
        #expect(house.tubs("rae").isEmpty && mine.count == 1)
    }

    /// Hidden from the start of day 5, and removed from the drawer a day later, so that a device whose clock is ahead takes nothing
    /// from the person's other devices early (review finding 11).
    @Test func mineTubsLeaveTheDrawerAfterDayFour() async throws {
        let house = try await SimTable.make(["mike", "rae"]), meal = UUID()
        _ = await house.leftovers("mike", meal: meal, mine: true)
        await house.advance(house.toMidnight + 4 * day - 1)
        let kept = await house.mineRows("mike")
        #expect(house.fridge("mike").tubs.first?.isLastDay == true && kept.count == 1)
        await house.advance(1)
        let hidden = await house.mineRows("mike")
        #expect(house.tubs("mike").isEmpty && hidden.count == 1, "hidden, not yet removed")
        await house.advance(day - 1)
        let still = await house.mineRows("mike")
        #expect(still.count == 1)
        await house.advance(1)
        let left = await house.mineRows("mike")
        #expect(house.tubs("mike").isEmpty && left.isEmpty)
    }

    // MARK: - Undo of Leftovers

    @Test func undoOfLeftoversPutsBackWhatWasThere() async throws {
        let house = try await SimTable.make(), meal = UUID(), own = house.desk("mike").key(of: meal)
        _ = await house.leftovers("mike", meal: meal)
        #expect(await house.desk("mike").undoLeftovers(own))
        #expect(await house.room.state("mike", "mike", own.item) == .off && house.tubs("mike").isEmpty, "the row it wrote is the cook's off")
        #expect(await house.desk("mike").undoLeftovers(own) == false, "once")
        let dish = try await house.cook("mike", "Soup")
        await house.meetAll()
        _ = await house.leftovers("rae", meal: await house.have("rae", dish))
        #expect(await house.desk("rae").undoLeftovers(dish))
        #expect(house.onTable("rae") == ["Soup"] && house.tubs("rae").isEmpty, "back on the table")
        let helping = await house.have("sam", dish)
        _ = await house.leftovers("sam", meal: helping, mine: true)
        #expect(house.onTable("sam").isEmpty)
        #expect(await house.desk("sam").undoLeftovers(dish))
        let mine = await house.mineRows("sam")
        #expect(house.onTable("sam") == ["Soup"] && house.tubs("sam").isEmpty && mine.isEmpty)
    }
}
