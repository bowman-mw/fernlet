import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// What the independent review of step 4d found (4d-review.md), each with the test that fails without its fix: the screens hear of a
/// fridge-only change, a cook's Mine closes the pot, a word that didn't count throws no tub away, a half-written leftover is asked
/// about by nobody, a Mine never hides somebody's Put away, the time edges, and the Undos.
@MainActor
@Suite struct HouseholdFridgeReviewTests {
    private let hour = SimTable.hour, day = SimTable.day

    /// Finding 1: leftovers of a logged meal change nothing on Rae's table, and still her screen is told.
    @Test func aChangeOfTheFridgeAloneRedraws() async throws {
        let house = try await SimTable.make(["mike", "rae"])
        _ = await house.leftovers("mike", meal: UUID())
        let before = house.changed["rae"] ?? 0
        await house.meet("mike", "rae")
        #expect(house.tubs("rae") == ["Lunch"] && house.onTable("rae").isEmpty)
        #expect((house.changed["rae"] ?? 0) > before)
    }

    /// Finding 2: Mike keeps his own pot as Mine: his "off" stands, and Rae's Leftovers can't make it a shared tub as well.
    @Test func aCooksMineClosesThePot() async throws {
        let house = try await SimTable.make(["mike", "rae"]), meal = UUID(), dish = try await house.cook("mike", meal: meal)
        await house.meetAll()
        let helping = await house.have("rae", dish)
        #expect(await house.leftovers("mike", meal: meal, mine: true) == .inFridge(dish))
        #expect(await house.room.state("mike", "mike", dish.item) == .off && house.tub("mike", dish)?.isPrivate == true)
        await house.meetAll()
        #expect(await house.leftovers("rae", meal: helping) == .notNow)
        await house.meetAll()
        #expect(house.tubs("rae").isEmpty && house.tub("mike", dish)?.isPrivate == true)
        #expect(await house.desk("mike").undoLeftovers(dish))
        await house.meetAll()
        #expect(house.onTable("rae") == ["Turkey chili"] && house.tubs("mike").isEmpty, "Undo puts the dish back on the table")
    }

    /// Finding 2, the store can't be written: the cook's "off" stands on the board all the same, so the Mine row stays with it.
    @Test func aCooksMineWhoseOffIsNotWrittenDownKeepsThePot() async throws {
        let house = try await SimTable.make(["mike", "rae"]), meal = UUID(), dish = try await house.cook("mike", meal: meal)
        await house.room.breakStore("mike", true)
        #expect(await house.leftovers("mike", meal: meal, mine: true) == .notNow)
        await house.room.breakStore("mike", false)
        let mine = await house.mineRows("mike")
        #expect(mine.count == 1 && house.tubs("mike") == ["Turkey chili"], "the pot is somewhere")
        #expect(await house.leftovers("mike", meal: meal, mine: true) == .alreadyIn(by: nil))
    }

    /// Findings 3 and 5: Mike took his dish off, and Rae's phone hasn't read that yet when she taps Make it anyone's. Her "fridge"
    /// would count for nothing: it isn't written, and her Mine tub stays.
    @Test func makeItAnyonesOverAnOffItHadNotReadKeepsTheTub() async throws {
        let house = try await SimTable.make(["mike", "rae"]), dish = try await house.cook("mike")
        await house.meetAll()
        _ = await house.leftovers("rae", meal: await house.have("rae", dish), mine: true)
        #expect(await house.desk("mike").takeOff(dish))
        _ = await house.room.swap("mike", "rae")
        #expect(house.tub("rae", dish)?.canShare == true, "as last read")
        #expect(await house.desk("rae").makeAnyones(dish) == false)
        let mine = await house.mineRows("rae")
        #expect(mine.count == 1 && house.tub("rae", dish)?.isPrivate == true)
    }

    /// Finding 4: Leftovers wrote the dish of a logged meal and could not write "fridge": nobody gets it on their table or is asked.
    @Test func aHalfWrittenLeftoverIsOnNobodysTable() async throws {
        let house = try await SimTable.make(["mike", "rae"]), meal = UUID()
        await house.room.breakStore("mike", true)
        #expect(await house.leftovers("mike", meal: meal) == .notNow)
        await house.room.breakStore("mike", false)
        await house.meetAll()
        for label in ["mike", "rae"] { #expect(house.onTable(label).isEmpty && house.asked(label).isEmpty && house.cleared(label).isEmpty, "\(label)") }
        #expect(await house.leftovers("mike", meal: meal) != .notNow, "tapping again finishes it")
        await house.meetAll()
        #expect(house.tubs("rae") == ["Lunch"])
    }

    /// Finding 3: Sam put the chili away; Rae, who hadn't heard, kept her helping's leftovers as Mine later. The shared tub stays.
    @Test func aMineNeverHidesAPutAwayItHadNotHeardOf() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        let helping = await house.have("rae", dish)
        #expect(await house.putAway("sam", dish) == .inFridge(dish))
        await house.advance(60)
        #expect(await house.leftovers("rae", meal: helping, mine: true) == .inFridge(dish))
        await house.meetAll()
        for label in ["mike", "sam", "rae"] { #expect(house.tubs(label) == ["Turkey chili"] && house.tub(label, dish)?.isPrivate == false, "\(label)") }
    }

    /// Finding 11: in a week the clocks go back, a dish cooked just after midnight keeps its row past the start of day 5.
    @Test func aDishRowOutlivesItsTubInAWeekTheClocksGoBack() throws {
        var york = Calendar(identifier: .gregorian)
        york.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let cooked = try #require(york.date(from: DateComponents(year: 2027, month: 11, day: 6, hour: 0, minute: 30)))
        let leaves = HouseholdFridgeDays.leavesAt(cooked, calendar: york), until = HouseholdTableDesk.keepUntil(cooked, calendar: york)
        #expect(cooked.addingTimeInterval(HouseholdTub.rowKeeps) < leaves, "the old 5 days ended before the tub left")
        #expect(until >= leaves.addingTimeInterval(HouseholdTableDesk.rowMargin))
        #expect(until <= cooked.addingTimeInterval(Double(HouseholdTodayBounds.maxDishKeepMilliseconds) / 1_000))
        let utc = SimTable.calendar, now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(HouseholdTableDesk.keepUntil(now, calendar: utc) == now.addingTimeInterval(HouseholdTub.rowKeeps), "an ordinary week: 5 days")
    }

    /// Finding 11, on the desk: put on in New York in that week, the row is kept to past the start of day 5.
    @Test func theDeskKeepsTheRowPastDayFiveThere() async throws {
        let house = try await SimTable.make(["mike", "rae"])
        var york = Calendar(identifier: .gregorian)
        york.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let cooked = try #require(york.date(from: DateComponents(year: 2027, month: 11, day: 6, hour: 0, minute: 30)))
        let session = await house.room.phone("mike").session
        let desk = HouseholdTableDesk(today: await house.room.desk("mike"), session: session, drawer: nil, now: { cooked }, calendar: { york })
        let put = await desk.putOn(mealID: UUID(), content: DishFixtures.content(), cookedAt: cooked, yield: nil, now: cooked)
        guard case .on(let dish) = put else { throw SimTable.Refused(put: put) }
        let row = try #require(await house.room.desk("mike").board.shown(.dish, blocked: [], now: cooked).first { $0.header.item == dish.item })
        let leaves = HouseholdFridgeDays.leavesAt(cooked, calendar: york)
        #expect(row.header.keepUntil > UInt64(leaves.timeIntervalSince1970 * 1_000))
        desk.stop()
    }

    /// Finding 12: an Undo that couldn't be written down can be tapped again.
    @Test func anUndoThatFailedCanBeTriedAgain() async throws {
        let house = try await SimTable.make(["mike", "rae"]), meal = UUID(), dish = house.desk("mike").key(of: meal)
        _ = await house.leftovers("mike", meal: meal)
        await house.room.breakStore("mike", true)
        #expect(await house.desk("mike").undoLeftovers(dish) == false)
        await house.room.breakStore("mike", false)
        #expect(await house.desk("mike").undoLeftovers(dish))
        #expect(house.tubs("mike").isEmpty)
    }

    /// Finding 12: Gone on Rae's Mine tub, later Gone on the shared tub of the same pot: Undo puts back the shared tub.
    @Test func undoAfterTwoGonesPutsBackTheLastOne() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        _ = await house.leftovers("rae", meal: await house.have("rae", dish), mine: true)
        #expect(await house.desk("rae").tubGone(dish))
        _ = await house.putAway("sam", dish)
        await house.meetAll()
        #expect(house.tub("rae", dish)?.isPrivate == false)
        #expect(await house.desk("rae").tubGone(dish))
        #expect(await house.desk("rae").tubBack(dish))
        let mine = await house.mineRows("rae")
        #expect(house.tub("rae", dish)?.isPrivate == false && mine.isEmpty)
    }
}
