import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// Shared tubs (household step 4d): Put away from the table, how old a tub is and when it leaves, the order of the fridge, one pot
/// one tub, Gone, the Undos, who may say what, and a blocked cook.
@MainActor
@Suite struct HouseholdFridgeTubTests {
    private let hour = SimTable.hour, day = SimTable.day

    // MARK: - Put away

    @Test func putAwayMakesATubInEverybodysFridge() async throws {
        let house = try await SimTable.make(), meal = UUID(), dish = try await house.cook("mike", meal: meal)
        await house.meetAll()
        #expect(await house.putAway("rae", dish) == .inFridge(dish))
        #expect(house.wrote["rae"] == 1 && house.onTable("rae").isEmpty && house.tubs("rae") == ["Turkey chili"])
        await house.meetAll()
        for label in ["mike", "rae", "sam"] {
            #expect(house.onTable(label).isEmpty && house.tubs(label) == ["Turkey chili"], "\(label)")
            let tub = try #require(house.tub(label, dish))
            #expect(tub.age == 0 && tub.yield == 4 && !tub.isLastDay && !tub.isPrivate && !tub.fromMeal && tub.cook == dish.owner && tub.isMine == (label == "mike"))
            #expect(tub.canKeep == (label == "mike") && !tub.canShare && tub.leavesAt == house.now + house.toMidnight + 4 * day)
        }
        #expect(house.desk("mike").standing(of: meal) == .fridge)
        #expect(house.fridge("mike").isIn && house.fridge("mike").othersAreIn && house.fridge("mike").isOn)
    }

    /// Put away before Sam said what Sam had: Sam is still asked, once, as after All eaten. A tub is not "all eaten".
    @Test func whoHadNotSaidIsStillAskedAndATubIsNotAllEaten() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        _ = await house.putAway("rae", dish)
        await house.meetAll()
        #expect(house.asked("sam") == ["Turkey chili"] && house.cleared("sam").isEmpty && house.onTable("sam").isEmpty)
        await house.say("sam", .none, dish)
        #expect(house.asked("sam").isEmpty)
    }

    @Test func undoOfPutAwayPutsItOnTheTableAgain() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        _ = await house.putAway("rae", dish)
        #expect(await house.desk("rae").undoPutAway(dish))
        await house.meetAll()
        for label in ["mike", "rae", "sam"] { #expect(house.onTable(label) == ["Turkey chili"] && house.tubs(label).isEmpty, "\(label)") }
        #expect(await house.desk("rae").undoPutAway(dish), "it is on the table: nothing to do")
    }

    // MARK: - Days

    @Test func aTubCountsDaysAndLeavesAtTheStartOfDayFive() async throws {
        let house = try await SimTable.make(["mike", "rae"]), dish = try await house.cook("mike")
        _ = await house.putAway("mike", dish)
        await house.meet("mike", "rae")
        await house.advance(house.toMidnight - 1)
        #expect(house.tub("rae", dish)?.age == 0)
        await house.advance(1)
        #expect(house.tub("rae", dish)?.age == 1, "midnight")
        await house.advance(3 * day - 1)
        #expect(house.tub("rae", dish)?.age == 3)
        await house.advance(1)
        let last = try #require(house.tub("rae", dish))
        #expect(last.age == 4 && last.isLastDay)
        await house.advance(day - 1)
        #expect(house.tubs("rae") == ["Turkey chili"] && house.tubs("mike") == ["Turkey chili"])
        await house.advance(1)
        #expect(house.tubs("rae").isEmpty && house.tubs("mike").isEmpty, "the start of day 5")
        #expect(await house.rows("rae", .dish).isEmpty, "its row went at 2 days; the tub lived on its own copy")
    }

    /// The timer: whoever has the fridge open sees a tub go at midnight, with nobody telling the desk anything.
    @Test func aTubLeavesWhileItIsLookedAt() async throws {
        let house = try await SimTable.make(["mike", "rae"])
        let clock = Clock(house.now), session = await house.room.phone("mike").session
        let desk = HouseholdTableDesk(today: await house.room.desk("mike"), session: session, drawer: nil, now: { clock.now }, calendar: { SimTable.calendar })
        let put = await desk.putOn(mealID: UUID(), content: DishFixtures.content(), cookedAt: clock.now, yield: nil, now: clock.now)
        guard case .on(let dish) = put else { throw SimTable.Refused(put: put) }
        #expect(await desk.putAway(dish) == .inFridge(dish))
        clock.now += house.toMidnight + 4 * day - 1
        desk.householdChanged()
        await desk.settled()
        #expect(desk.fridge.tubs.count == 1)
        clock.now += 1
        for _ in 0 ..< 600 where !desk.fridge.tubs.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(desk.fridge.tubs.isEmpty)
        desk.stop()
    }

    private final class Clock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    /// Owner 2026-12-15: a dish's row is kept 2 days, also where it is in the fridge.
    @Test func aDishRowIsKeptTwoDaysAlsoInTheFridge() async throws {
        let house = try await SimTable.make(["mike", "rae"]), dish = try await house.cook("mike", ago: hour)
        let row = try #require(await house.rows("mike", .dish).first { $0.header.item == dish.item })
        let cookedAt = HouseholdDishBody.wholeSecond(house.now - hour)
        #expect(row.header.keepUntil == UInt64(cookedAt.addingTimeInterval(48 * hour).timeIntervalSince1970 * 1_000))
        await house.meetAll()
        #expect(await house.putAway("rae", dish) == .inFridge(dish))
        await house.meetAll()
        await house.advance(47 * hour)
        let (mikes, raes) = (await house.rows("mike", .dish), await house.rows("rae", .dish))
        #expect(mikes.isEmpty && raes.isEmpty)
        #expect(house.tubs("rae") == ["Turkey chili"])
    }

    @Test func theNewestIsFirst() async throws {
        let house = try await SimTable.make(["mike", "rae"])
        let old = try await house.cook("mike", "Old", ago: 30 * hour), new = try await house.cook("mike", "New", ago: hour)
        let between = try await house.cook("mike", "Between", ago: 5 * hour)
        let twin = try await house.cook("mike", "Twin", ago: 5 * hour)
        for dish in [old, new, between, twin] { _ = await house.putAway("mike", dish) }
        let twins = [between, twin].sorted().map { $0 == between ? "Between" : "Twin" }
        #expect(house.tubs("mike") == ["New"] + twins + ["Old"])
        #expect(house.fridge("mike").tubs.map(\.age) == [0, 0, 0, 1])
    }

    // MARK: - One pot, one tub

    @Test func onePotMakesOneTub() async throws {
        let house = try await SimTable.make(["mike", "mike/pad", "rae", "sam"]), meal = UUID(), dish = try await house.cook("mike", meal: meal)
        await house.meetAll()
        #expect(await house.putAway("rae", dish) == .inFridge(dish))
        await house.meetAll()
        let rae = await house.member("rae")
        #expect(await house.putAway("sam", dish) == .alreadyIn(by: rae))
        #expect(await house.leftovers("mike", meal: meal) == .alreadyIn(by: rae), "Put away, then Leftovers")
        #expect(house.wrote["sam"] == nil && house.wrote["mike"] == 1)
        let other = try await house.cook("mike", "Soup")
        await house.meetAll()
        #expect(await house.putAway("mike", other) == .inFridge(other))
        await house.meet("mike", "mike/pad")
        #expect(await house.putAway("mike/pad", other) == .alreadyIn(by: nil), "one's own other device")
        #expect(await house.putAway("mike", other) == .alreadyIn(by: nil))
        await house.meetAll()
        #expect(Set(house.tubs("sam")) == ["Turkey chili", "Soup"] && house.tubs("sam").count == 2)
    }

    /// Two phones that haven't met put the same dish away: one tub when they meet.
    @Test func twoPutAwaysApartAreStillOneTub() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        #expect(await house.putAway("rae", dish) == .inFridge(dish))
        #expect(await house.putAway("sam", dish) == .inFridge(dish))
        await house.meetAll()
        for label in ["mike", "rae", "sam"] { #expect(house.tubs(label) == ["Turkey chili"], "\(label)") }
    }

    // MARK: - Gone

    @Test func goneAndItsUndo() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        _ = await house.putAway("mike", dish)
        await house.meetAll()
        await house.advance(2 * day)
        #expect(await house.desk("sam").tubGone(dish))
        await house.meetAll()
        for label in ["mike", "rae", "sam"] { #expect(house.tubs(label).isEmpty && house.onTable(label).isEmpty, "\(label)") }
        #expect(await house.desk("sam").tubBack(dish))
        await house.meetAll()
        for label in ["mike", "rae", "sam"] { #expect(house.tubs(label) == ["Turkey chili"], "\(label)") }
    }

    // MARK: - Who may say what

    @Test func whatCanBeSaidFromWhere() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        let rae = house.desk("rae")
        #expect(await rae.tubGone(dish) == false, "on the table it is no tub")
        #expect(await rae.tubBack(dish) == false)
        #expect(await rae.undoPutAway(dish), "already on the table")
        #expect(await rae.allEaten(dish))
        #expect(await house.putAway("rae", dish) == .notNow, "all eaten is no pot")
        #expect(await rae.tubBack(dish), "Undo of Gone: anybody may put it in from gone")
        #expect(house.tubs("rae") == ["Turkey chili"])
        #expect(await rae.allEaten(dish) == false, "a tub isn't on the table")
        #expect(await rae.takeOff(dish) == false && rae.table.dishes.isEmpty)
        #expect(await rae.tubGone(dish))
        #expect(await rae.undoPutAway(dish) == false, "gone isn't the fridge")
    }

    /// Mike took his dish off before Rae, who hadn't heard, put it away: the cook's "off" still counts.
    @Test func theCooksOffBeatsALaterPutAway() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        #expect(await house.desk("mike").takeOff(dish))
        await house.advance(60)
        #expect(await house.putAway("rae", dish) == .inFridge(dish))
        await house.meetAll()
        for label in ["mike", "rae", "sam"] { #expect(house.tubs(label).isEmpty && house.onTable(label).isEmpty, "\(label)") }
        #expect(await house.putAway("sam", dish) == .notNow)
    }

    /// Sam blocked Mike: no tub of Mike's is in Sam's fridge, and the rows still pass through Sam's phone.
    @Test func aBlockedCooksTubsAreHidden() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        _ = await house.putAway("rae", dish)
        try await house.room.block("mike", by: "sam")
        await house.meetAll()
        #expect(house.tubs("sam").isEmpty && house.tubs("rae") == ["Turkey chili"])
        #expect(await house.putAway("sam", dish) == .notNow && house.wrote["sam"] == nil)
    }
}
