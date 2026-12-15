import CryptoKit
import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// What is on the table and for how long, who may take it off and who may clear it (household step 3b), on one device and as a
/// housemate's device reads it.
@MainActor
@Suite struct HouseholdTableDishTests {
    private let hour = SimTable.hour

    // MARK: - Putting on

    @Test func aCookedDishIsOnTheTableForTheOthers() async throws {
        let house = try await SimTable.make()
        let meal = UUID(), dish = try await house.cook("mike", meal: meal)
        #expect(house.desk("mike").standing(of: meal) == .on && house.desk("mike").key(of: meal) == dish && house.wrote["mike"] == 1)
        let mine = try #require(house.table("mike").dishes.first)
        #expect(mine.isMine && mine.cook == dish.owner && mine.yield == 4 && mine.said == .nothing && mine.leavesAt == mine.cookedAt + 48 * hour)
        #expect(house.table("rae").dishes.isEmpty)
        await house.meet("mike", "rae")
        let hers = try #require(house.table("rae").dishes.first)
        #expect(!hers.isMine && hers.name == "Turkey chili" && hers.cookedAt == mine.cookedAt && hers.content.recipe.notes.isEmpty)
        #expect(house.asked("rae") == ["Turkey chili"] && house.asked("mike").isEmpty && house.cleared("rae").isEmpty)
        #expect(house.wrote["rae"] == nil, "reading writes nothing")
    }

    /// The card, the strip, a timer and the next opening may each ask for it.
    @Test func puttingOnTwiceIsOnceAlsoAfterTakeOff() async throws {
        let house = try await SimTable.make(), desk = house.desk("mike"), meal = UUID()
        let dish = try await house.cook("mike", meal: meal)
        async let one = house.cook("mike", "Something else", meal: meal, yield: 9)
        async let two = house.cook("mike", "Something else", meal: meal, yield: 9)
        #expect(try await [one, two] == [dish, dish])
        #expect(house.onTable("mike") == ["Turkey chili"] && house.wrote["mike"] == 1)
        #expect(await desk.takeOff(dish))
        #expect(try await house.cook("mike", meal: meal) == dish)
        #expect(desk.standing(of: meal) == .off && house.onTable("mike").isEmpty, "a timer that fires late doesn't undo Take off")
        #expect(await desk.putBack(dish))
        #expect(desk.standing(of: meal) == .on && house.table("mike").dishes.map(\.key) == [dish])
    }

    @Test func nothingGoesOnForOnePersonAlone() async throws {
        let house = try await SimTable.make(["mike", "mike/pad"])
        #expect(!house.table("mike").othersAreIn && house.table("mike").isIn)
        await #expect(throws: SimTable.Refused.self) { try await house.cook("mike") }
        #expect(await house.room.held("mike").isEmpty && house.wrote["mike"] == nil)
    }

    @Test func aRecipeNobodyCouldReadIsRefused() async throws {
        let house = try await SimTable.make(), desk = house.desk("mike")
        var large = DishFixtures.content(), long = DishFixtures.content()
        large.recipe.steps = (0 ..< 200).map { _ in RecipeStep(text: String(repeating: "Stir. ", count: 100)) }
        long.recipe.ingredients = (0 ... SharedRecipeLimits.maxIngredients).map { _ in RecipeIngredient(foodItemId: DishFixtures.turkey.id, quantity: 1, unit: "g") }
        for content in [large, long] {
            #expect(await desk.putOn(mealID: UUID(), content: content, cookedAt: house.now, yield: nil, now: house.now) == .refused)
        }
        #expect(await house.room.held("mike").isEmpty)
    }

    /// The board can't be written down (the phone is locked): it isn't said to be on, and asking again later is enough.
    @Test func whatCannotBeWrittenDownIsNotOnYet() async throws {
        let house = try await SimTable.make(), desk = house.desk("mike"), meal = UUID()
        await house.room.breakStore("mike", true)
        #expect(await desk.putOn(mealID: meal, content: DishFixtures.content(), cookedAt: house.now, yield: 4, now: house.now) == .notNow)
        #expect(await desk.putOn(mealID: meal, content: DishFixtures.content(), cookedAt: house.now, yield: 4, now: house.now) == .notNow)
        await house.room.breakStore("mike", false)
        let dish = try await house.cook("mike", meal: meal)
        try await house.restart("mike")
        #expect(house.table("mike").dishes.map(\.key) == [dish] && house.desk("mike").standing(of: meal) == .on)
        await house.room.breakStore("mike", true)
        #expect(await house.desk("mike").takeOff(dish) == false)
        await house.room.breakStore("mike", false)
        #expect(await house.desk("mike").takeOff(dish))
        try await house.restart("mike")
        #expect(house.desk("mike").standing(of: meal) == .off)
    }

    // MARK: - Two days

    @Test func aDishLeavesAfterTwoDaysToTheSecond() async throws {
        let house = try await SimTable.make(["mike", "rae"])
        try await house.cook("mike")
        await house.meetAll()
        await house.advance(48 * hour - 1)
        #expect(house.onTable("mike").count == 1 && house.onTable("rae").count == 1 && house.asked("rae").count == 1)
        await house.advance(1)
        #expect(house.onTable("mike").isEmpty && house.onTable("rae").isEmpty && house.asked("rae").isEmpty && house.cleared("rae").isEmpty)
    }

    @Test func whatWasCookedTooLongAgoOrTooFarAheadNeverGoesOn() async throws {
        let house = try await SimTable.make(["mike", "rae"])
        for ago in [48 * hour, 72 * hour, -24 * hour - 1] {
            await #expect(throws: SimTable.Refused.self) { try await house.cook("mike", ago: ago) }
        }
        #expect(await house.room.held("mike").isEmpty)
        // A finished cook opened a day and a half later counts from when it was finished.
        try await house.cook("mike", "Old", ago: 47 * hour)
        try await house.cook("mike", "Ahead", ago: -24 * hour)
        await house.meetAll()
        #expect(Set(house.onTable("rae")) == ["Old", "Ahead"])
        await house.advance(hour)
        #expect(house.onTable("rae") == ["Ahead"] && house.onTable("mike") == ["Ahead"])
    }

    /// Somebody's app says their dish was cooked next week, or is kept for a week: no table shows it for longer.
    @Test func theBodysDateDecidesWhateverTheRowSays() async throws {
        let house = try await SimTable.make(["mike", "rae"])
        for (name, ahead) in [("Next week", 7 * 24 * hour), ("Two days ago", -48 * hour), ("A second less", -48 * hour + 1)] {
            let item = HouseholdItemID.random(), cookedAt = house.now + ahead
            let body = try HouseholdDishBody(DishFixtures.content(name), item: item, cookedAt: cookedAt, yield: nil).encoded()
            #expect(try await house.room.desk("rae").put(.dish, item: item, body: body, keepUntil: house.now + 6 * 24 * hour, now: house.now))
        }
        await house.meetAll()
        #expect(await house.room.held("mike").count == 3, "kept and passed on")
        #expect(house.onTable("mike") == ["A second less"] && house.asked("mike") == ["A second less"])
        await house.advance(1)
        #expect(house.onTable("mike").isEmpty && house.asked("mike").isEmpty)
    }

    /// Rae's clock is an hour ahead: everybody reads the same two days out of the dish itself.
    @Test func aClockThatIsALittleWrongMovesNothingButItself() async throws {
        let house = try await SimTable.make(["mike", "rae"])
        await house.setClock("rae", hour)
        try await house.cook("rae", "Soup")
        try await house.cook("mike", "Chili")
        await house.meetAll()
        #expect(house.onTable("mike") == ["Chili", "Soup"] && house.onTable("rae") == ["Chili", "Soup"])
        await house.advance(47 * hour)
        #expect(house.onTable("mike") == ["Chili", "Soup"] && house.onTable("rae") == ["Soup"])
    }

    @Test func todaysAreFirstInTheOrderCooked() async throws {
        // 8:00 in the morning, by the calendar the desk is given.
        let house = try await SimTable.make(["mike", "rae"])
        try await house.cook("mike", "Yesterday's second", ago: 10 * hour)
        try await house.cook("mike", "Today's second", ago: hour)
        try await house.cook("mike", "Yesterday's first", ago: 12 * hour)
        try await house.cook("mike", "Today's first", ago: 2 * hour)
        #expect(house.onTable("mike") == ["Today's first", "Today's second", "Yesterday's first", "Yesterday's second"])
    }

    /// Two cooks of one recipe are two dishes: taking one off leaves the other.
    @Test func twoCooksOfOneRecipeAreTwoDishes() async throws {
        let house = try await SimTable.make(["mike", "rae"])
        let first = try await house.cook("mike"), second = try await house.cook("mike")
        #expect(first != second)
        #expect(await house.desk("mike").takeOff(first))
        await house.meetAll()
        #expect(house.table("rae").dishes.map(\.key) == [second] && house.keys(house.table("rae").toAsk) == [second])
    }

    /// The timer: whoever has the page open sees a dish go, with nobody telling the desk anything.
    @Test func aDishLeavesWhileItIsLookedAt() async throws {
        let house = try await SimTable.make(["mike", "rae"])
        let clock = Clock(house.now), session = await house.room.phone("mike").session
        let desk = HouseholdTableDesk(today: await house.room.desk("mike"), session: session, drawer: nil, now: { clock.now })
        _ = await desk.putOn(mealID: UUID(), content: DishFixtures.content(), cookedAt: clock.now - 48 * hour + 1, yield: nil, now: clock.now)
        #expect(desk.table.dishes.count == 1)
        clock.now += 1
        for _ in 0 ..< 600 where !desk.table.dishes.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(desk.table.dishes.isEmpty)
        desk.stop()
    }

    private final class Clock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    // MARK: - Off is the cook's, all eaten is anyone's

    @Test func takeOffIsTheCooksAlone() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        #expect(await house.desk("rae").takeOff(dish) == false)
        #expect(house.wrote["rae"] == nil)
        #expect(await house.desk("mike").takeOff(dish))
        await house.meetAll()
        for label in ["mike", "rae", "sam"] { #expect(house.table(label).dishes.isEmpty && house.table(label).toAsk.isEmpty && house.table(label).cleared.isEmpty) }
        // Nobody else can put it on again, nor say that it was eaten.
        #expect(await house.desk("rae").putBack(dish) == false)
        #expect(await house.desk("rae").allEaten(dish) == false)
    }

    /// Rae's changed app says "off" of Mike's dish, and "table" once Mike took it off: the rows travel, and count for nothing.
    @Test func aHousematesOffIsPassedOverAndSoIsTheirTable() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        #expect(try await house.room.say("rae", .off, "mike", dish.item))
        await house.meetAll()
        for label in ["mike", "rae", "sam"] { #expect(house.onTable(label) == ["Turkey chili"], "\(label)") }
        #expect(await house.room.state("sam", "mike", dish.item) == .off, "the word itself is there")
        #expect(await house.desk("mike").takeOff(dish))
        await house.advance(60)
        #expect(try await house.room.say("rae", .table, "mike", dish.item))
        #expect(try await house.room.say("sam", .gone, "mike", dish.item))
        await house.meetAll()
        for label in ["mike", "rae", "sam"] { #expect(house.onTable(label).isEmpty && house.asked(label).isEmpty && house.cleared(label).isEmpty, "\(label)") }
    }

    @Test func anybodyMaySayAllEatenAndTheLastWordCounts() async throws {
        let house = try await SimTable.make(), meal = UUID(), dish = try await house.cook("mike", meal: meal)
        await house.meetAll()
        #expect(await house.desk("sam").allEaten(dish))
        await house.advance(5)
        await house.meetAll()
        #expect(house.onTable("mike").isEmpty && house.desk("mike").standing(of: meal) == .gone)
        #expect(house.cleared("mike") == ["Turkey chili"] && house.asked("mike").isEmpty, "the cook said nothing of it yet, and isn't asked")
        #expect(house.cleared("rae") == ["Turkey chili"] && house.asked("rae") == ["Turkey chili"], "it still asks")
        #expect(await house.desk("rae").putBack(dish))
        await house.advance(5)
        await house.meetAll()
        for label in ["mike", "rae", "sam"] { #expect(house.onTable(label) == ["Turkey chili"], "\(label)") }
        #expect(await house.desk("mike").allEaten(dish))
        #expect(await house.desk("mike").takeOff(dish), "what is gone can still be taken off")
        #expect(house.desk("mike").standing(of: meal) == .off)
    }

    /// Saying again what is so already is nothing new to tell anyone.
    @Test func sayingItTwiceWritesOnce() async throws {
        let house = try await SimTable.make(["mike", "rae"]), dish = try await house.cook("mike")
        #expect(await house.desk("mike").allEaten(dish))
        #expect(await house.desk("mike").allEaten(dish))
        #expect(house.wrote["mike"] == 2, "the dish, and one word")
        #expect(await house.desk("mike").allEaten(HouseholdDishKey(owner: dish.owner, item: .random())) == false)
    }

    // MARK: - Blocked, leaving, stopped

    @Test func aBlockedCooksDishesAreGoneForWhoeverBlocked() async throws {
        let house = try await SimTable.make()
        try await house.cook("sam", "Garlic bread")
        try await house.cook("mike")
        await house.meetAll()
        try await house.room.block("sam", by: "mike")
        await house.look()
        #expect(house.onTable("mike") == ["Turkey chili"] && house.asked("mike").isEmpty)
        #expect(Set(house.onTable("rae")) == ["Garlic bread", "Turkey chili"])
        let later = try await house.cook("mike", "Just for Rae")
        await house.meetAll()
        #expect(house.keys(house.table("rae").dishes).contains(later) && !house.keys(house.table("sam").dishes).contains(later))
    }

    @Test func aDishFromANewerFernletIsKeptAndNotShown() async throws {
        let house = try await SimTable.make()
        let rae = await house.room.phone("rae"), household = await rae.session.replica.household, item = HouseholdItemID.random()
        let stamp = HouseholdStamp(milliseconds: UInt64(house.now.timeIntervalSince1970 * 1000), counter: 0, tieBreak: 7)
        let header = HouseholdTodayHeader(format: 2, minReader: 2, household: household, kind: HouseholdRowKind(.dish), owner: rae.member, item: item,
                                          stamp: stamp, keepUntil: stamp.milliseconds + 86_400_000)
        let draft = try HouseholdTodayDraft(header: header, author: rae.member, device: rae.identity.keys.signing, body: try DishFixtures.body())
        let row = try draft.signed(with: try rae.identity.signingKey.signature(for: draft.transcript))
        await house.plant([row.bytes], on: "mike", from: "rae")
        #expect(await house.room.held("mike") == [row.bytes] && house.onTable("mike").isEmpty && house.asked("mike").isEmpty)
        await house.meet("mike", "sam")
        #expect(await house.room.held("sam") == [row.bytes] && house.onTable("sam").isEmpty)
    }

    @Test func aStoppedDeskDoesNothingMore() async throws {
        let house = try await SimTable.make(["mike", "rae"]), dish = try await house.cook("mike"), desk = house.desk("mike")
        let held = await house.room.held("mike")
        desk.stop()
        #expect(await desk.putOn(mealID: UUID(), content: DishFixtures.content(), cookedAt: house.now, yield: nil, now: house.now) == .notNow)
        #expect(await desk.takeOff(dish) == false)
        desk.answer([dish], as: .later)
        await desk.readAnswersAgain()
        await desk.settled()
        #expect(await house.room.held("mike") == held && house.drawers["mike"]?.store.writeCount == 1)
    }

    /// The switch is off: a dish still goes on here, and what is here stays.
    @Test func withTheSwitchOffTheTableIsThisDevices() async throws {
        let house = try await SimTable.make(["mike", "rae"])
        #expect(house.table("mike").isOn)
        await house.room.desk("mike").setOn(false)
        try await house.cook("mike")
        #expect(!house.table("mike").isOn && house.onTable("mike") == ["Turkey chili"])
        await house.meetAll()
        #expect(house.onTable("rae").isEmpty)
        await house.room.desk("mike").setOn(true)
        await house.meetAll()
        #expect(house.onTable("rae") == ["Turkey chili"])
    }

    /// Only what changed is told, and a body is made into a recipe once.
    @Test func aReadingThatBringsNothingSaysNothing() async throws {
        let house = try await SimTable.make(["mike", "rae"])
        try await house.cook("mike")
        let before = house.changed["mike"]
        await house.look()
        await house.look()
        #expect(house.changed["mike"] == before)
    }
}
