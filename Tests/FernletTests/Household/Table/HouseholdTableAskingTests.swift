import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// "Have some?" (household step 3b): who is asked about what, that nobody is asked twice, and what is kept of the answers, in
/// the person's own drawer and nowhere else.
@MainActor
@Suite struct HouseholdTableAskingTests {
    private let hour = SimTable.hour

    /// Mike has cooked, and everybody has the dish.
    private func dinner(_ labels: [String] = ["mike", "rae", "rae/pad"]) async throws -> (house: SimTable, dish: HouseholdDishKey) {
        let house = try await SimTable.make(labels), dish = try await house.cook("mike")
        await house.meetAll()
        return (house, dish)
    }

    // MARK: - Answering

    @Test func eachAnswerEndsTheAskingAndSaysWhatItSays() async throws {
        let (house, dish) = try await dinner()
        #expect(house.asked("rae") == ["Turkey chili"])
        await house.say("rae", .later, dish)
        #expect(house.asked("rae").isEmpty && house.said("rae", dish) == .later && house.onTable("rae") == ["Turkey chili"], "still on the page")
        await house.say("rae", .none, dish)
        #expect(house.said("rae", dish) == HouseholdTableSaid.none)
        await house.say("rae", .later, dish)
        #expect(house.said("rae", dish) == HouseholdTableSaid.none, "the later word is the weaker")
        await house.have("rae", dish)
        #expect(house.said("rae", dish) == .had)
        await house.say("rae", .none, dish)
        #expect(house.said("rae", dish) == .had, "what somebody had stays had")
        #expect(house.asked("mike").isEmpty, "nobody is asked about their own")
        #expect(house.wrote["rae"] == nil, "and none of it is told to anyone")
    }

    @Test func anAnswerOnOneDeviceIsTheOthersToo() async throws {
        for answer in HouseholdTableAnswer.allCases {
            let (house, dish) = try await dinner()
            await house.say("rae", answer, dish)
            #expect(house.asked("rae/pad") == ["Turkey chili"], "they haven't heard from each other")
            await house.sync("rae", "rae/pad")
            #expect(house.asked("rae/pad").isEmpty && house.said("rae/pad", dish) == (answer == .later ? .later : HouseholdTableSaid.none))
        }
        let (house, dish) = try await dinner()
        await house.have("rae", dish)
        await house.sync("rae")
        // Just before the card shows on the iPad.
        await house.desk("rae/pad").readAnswersAgain()
        #expect(house.asked("rae/pad").isEmpty && house.said("rae/pad", dish) == .had)
        #expect(await house.drawers["rae/pad"]?.session.visible(.dishAnswer).count == 1)
    }

    /// One dish is answered, another arrives: only that one is asked about. Several may be answered at once.
    @Test func onlyWhatIsNewIsAskedAbout() async throws {
        let (house, chili) = try await dinner(["mike", "rae", "sam"])
        await house.say("rae", .later, chili)
        let bread = try await house.cook("sam", "Garlic bread"), soup = try await house.cook("sam", "Soup", ago: 60)
        await house.meetAll()
        #expect(house.asked("rae") == ["Soup", "Garlic bread"])
        await house.say("rae", .later, bread, soup)
        #expect(house.asked("rae").isEmpty && house.onTable("rae").count == 3)
        try await house.restart("rae")
        #expect(house.asked("rae").isEmpty && house.said("rae", bread) == .later)
    }

    // MARK: - Meals

    @Test func anUndoneMealIsNoLongerHadAndIsNotAskedAboutAgain() async throws {
        let (house, dish) = try await dinner()
        let first = await house.have("rae", dish), second = await house.have("rae", dish, wasAsked: false)
        house.desk("rae").mealUndone(first)
        await house.desk("rae").settled()
        #expect(house.said("rae", dish) == .had, "the second helping is still there")
        await house.sync("rae", "rae/pad")
        // Deleted on the other device than it was added on.
        house.desk("rae/pad").mealUndone(second)
        await house.desk("rae/pad").settled()
        await house.sync("rae/pad", "rae")
        for label in ["rae", "rae/pad"] { #expect(house.said(label, dish) == HouseholdTableSaid.none && house.asked(label).isEmpty) }
        let writes = house.drawers["rae"]?.store.writeCount
        house.desk("rae").mealUndone(UUID())
        await house.desk("rae").settled()
        #expect(house.drawers["rae"]?.store.writeCount == writes, "a meal from no dish is nothing here")
    }

    @Test func theCookSeesWhatTheyHadAndIsNotAsked() async throws {
        let (house, dish) = try await dinner()
        await house.have("mike", dish, wasAsked: false)
        #expect(house.said("mike", dish) == .had && house.table("mike").dishes.first?.twice == nil)
        let row = try #require(await house.drawers["mike"]?.session.visible(.dishAnswer).first)
        #expect(row.item == HouseholdItemID(answerTo: dish, device: await house.room.key("mike")))
        // Undo of the meal leaves the dish.
        house.desk("mike").mealUndone(try #require(HouseholdDishAnswer(decoding: row.body, item: row.item)?.meals.first?.id))
        await house.desk("mike").settled()
        #expect(house.said("mike", dish) == HouseholdTableSaid.none && house.onTable("mike") == ["Turkey chili"])
        #expect(house.onTable("rae") == ["Turkey chili"])
    }

    // MARK: - All eaten before I said

    @Test func whatIsGoneBeforeIAnsweredWaitsForMe() async throws {
        let (house, dish) = try await dinner()
        #expect(await house.desk("mike").allEaten(dish))
        await house.meetAll()
        #expect(house.onTable("rae").isEmpty && house.cleared("rae") == ["Turkey chili"] && house.asked("rae") == ["Turkey chili"])
        await house.say("rae", .later, dish)
        #expect(house.cleared("rae") == ["Turkey chili"] && house.asked("rae").isEmpty, "Not now: it waits, and asks no more")
        await house.have("rae", dish, wasAsked: false)
        #expect(house.cleared("rae").isEmpty)
        await house.sync("rae", "rae/pad")
        #expect(house.cleared("rae/pad").isEmpty && house.asked("rae/pad").isEmpty)
        let soup = try await house.cook("mike", "Soup")
        await house.meetAll()
        #expect(await house.desk("mike").allEaten(soup))
        await house.meetAll()
        await house.advance(48 * hour)
        #expect(house.cleared("rae").isEmpty && house.asked("rae").isEmpty, "or until its two days are up")
    }

    /// A cook who said Not now when it was done can still add their own once it is all eaten. Nobody asks them, and having had some,
    /// or none, ends it; so does Take off (owner, 2026-12-14).
    @Test func aCooksOwnWaitsUnderAllEatenToo() async throws {
        let (house, dish) = try await dinner()
        #expect(house.cleared("mike").isEmpty)
        #expect(await house.desk("rae").allEaten(dish))
        await house.meetAll()
        #expect(house.onTable("mike").isEmpty && house.cleared("mike") == ["Turkey chili"] && house.asked("mike").isEmpty)
        await house.have("mike", dish, wasAsked: false)
        #expect(house.cleared("mike").isEmpty && house.said("mike", dish) != HouseholdTableSaid.none)
        let soup = try await house.cook("mike", "Soup"), bread = try await house.cook("mike", "Garlic bread")
        await house.have("mike", bread, wasAsked: false)
        for key in [soup, bread] { #expect(await house.desk("mike").allEaten(key)) }
        #expect(house.cleared("mike") == ["Soup"], "of the bread the cook had some at once")
        await house.say("mike", .none, soup)
        #expect(house.cleared("mike").isEmpty)
        let stew = try await house.cook("mike", "Stew")
        #expect(await house.desk("mike").allEaten(stew))
        #expect(house.cleared("mike") == ["Stew"])
        #expect(await house.desk("mike").takeOff(stew))
        #expect(house.cleared("mike").isEmpty)
    }

    /// Whoever was away while it was cooked and cleared is asked all the same; whoever was away for both days never is.
    @Test func somebodyWhoWasAwayIsAskedWhileThereIsADish() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meet("mike", "sam")
        #expect(await house.desk("sam").allEaten(dish))
        await house.advance(40 * hour)
        await house.meet("sam", "rae")
        #expect(house.asked("rae") == ["Turkey chili"] && house.cleared("rae") == ["Turkey chili"])
        let other = try await SimTable.make()
        try await other.cook("mike")
        await other.advance(48 * hour)
        await other.meet("mike", "rae")
        #expect(other.asked("rae").isEmpty && other.onTable("rae").isEmpty)
    }

    @Test func aDishTakenOffAsksNobody() async throws {
        let (house, dish) = try await dinner()
        #expect(await house.desk("mike").takeOff(dish))
        await house.meetAll()
        #expect(house.asked("rae").isEmpty && house.cleared("rae").isEmpty)
    }

    // MARK: - Twice

    /// Both devices asked before they had heard from each other.
    private func twice(_ other: Double = 2) async throws -> (house: SimTable, dish: HouseholdDishKey, phone: UUID, pad: UUID) {
        let (house, dish) = try await dinner()
        let phone = await house.have("rae", dish), pad = await house.have("rae/pad", dish, servings: other)
        await house.sync("rae", "rae/pad", "rae")
        return (house, dish, phone, pad)
    }

    @Test func aDishThatIsInADayTwiceAsksOnce() async throws {
        let (house, dish, phone, pad) = try await twice()
        #expect(house.table("rae").dish(dish)?.twice?.meals.map(\.id) == [phone, pad] && house.table("rae/pad").dish(dish)?.twice?.meals.map(\.id) == [pad, phone])
        #expect(house.table("rae").dish(dish)?.twice?.meals.map(\.servings) == [1, 2] && house.said("rae", dish) == .had)
        // A second helping now knows of the other device, and the question stays.
        await house.have("rae", dish, wasAsked: false)
        #expect(house.table("rae").dish(dish)?.twice?.meals.map(\.id) == [phone, pad])
        house.desk("rae/pad").keepBoth(dish)
        await house.desk("rae/pad").settled()
        await house.sync("rae/pad", "rae")
        for label in ["rae", "rae/pad"] { #expect(house.table(label).dish(dish)?.twice == nil && house.said(label, dish) == .had) }
        await house.have("rae", dish)
        #expect(house.table("rae").dish(dish)?.twice == nil)
    }

    @Test func takingOneBackAnswersIt() async throws {
        let (house, dish, phone, pad) = try await twice(1)
        house.desk("rae").mealUndone(pad)
        await house.desk("rae").settled()
        #expect(house.table("rae").dish(dish)?.twice == nil && house.said("rae", dish) == .had)
        await house.sync("rae", "rae/pad")
        #expect(house.table("rae/pad").dish(dish)?.twice == nil && house.said("rae/pad", dish) == .had)
        house.desk("rae/pad").mealUndone(phone)
        await house.desk("rae/pad").settled()
        #expect(house.said("rae/pad", dish) == HouseholdTableSaid.none)
    }

    /// One after the other is two helpings, as is one from the dish's own page: nobody is asked.
    @Test func whoeverKnewIsNotAsked() async throws {
        let (house, dish) = try await dinner()
        await house.have("rae", dish)
        await house.sync("rae", "rae/pad")
        await house.have("rae/pad", dish)
        await house.sync("rae/pad", "rae")
        #expect(house.table("rae").dish(dish)?.twice == nil && house.table("rae/pad").dish(dish)?.twice == nil)
        let (second, soup) = try await dinner()
        await second.have("rae", soup)
        await second.have("rae/pad", soup, wasAsked: false)
        await second.sync("rae", "rae/pad", "rae")
        #expect(second.table("rae").dish(soup)?.twice == nil)
        await second.say("rae/pad", .none, soup)
        #expect(second.said("rae", soup) == .had)
    }

    /// When both were asked the dish is often all eaten by then: the question is under All eaten.
    @Test func itAsksOnceMoreUnderAllEaten() async throws {
        let (house, dish, _, pad) = try await twice()
        #expect(await house.desk("mike").allEaten(dish))
        await house.meetAll()
        #expect(house.cleared("rae") == ["Turkey chili"] && house.table("rae").cleared.first?.twice != nil && house.asked("rae").isEmpty)
        house.desk("rae").mealUndone(pad)
        await house.desk("rae").settled()
        #expect(house.cleared("rae").isEmpty)
    }

    // MARK: - Kept, and not kept

    @Test func answersGoAfterSevenDays() async throws {
        let (house, dish) = try await dinner()
        await house.have("rae", dish)
        await house.sync("rae", "rae/pad")
        await house.advance(7 * 24 * hour - 1)
        #expect(await house.drawers["rae"]?.session.visible(.dishAnswer).count == 1)
        await house.advance(1)
        await house.sync("rae", "rae/pad")
        for label in ["rae", "rae/pad"] { #expect(await house.drawers[label]?.session.visible(.dishAnswer).isEmpty == true, "\(label)") }
    }

    /// Fernlet is shut between the answer and the sending, and again before the other device reads.
    @Test func anAnswerOutlivesARestart() async throws {
        let (house, dish) = try await dinner()
        await house.drawers["rae"]?.carrier.setUnreachable(true)
        await house.have("rae", dish)
        try await house.restart("rae")
        #expect(house.said("rae", dish) == .had && house.asked("rae").isEmpty)
        await house.drawers["rae"]?.carrier.setUnreachable(false)
        await house.sync("rae")
        try await house.restart("rae/pad")
        #expect(house.asked("rae/pad") == ["Turkey chili"], "not read yet")
        await house.sync("rae/pad")
        #expect(house.asked("rae/pad").isEmpty)
    }

    /// iCloud sync is off on the iPad: it asks too, its answer stays there, and nothing is waited for.
    @Test func withSyncOffEachDeviceAsks() async throws {
        let (house, dish) = try await dinner()
        await house.drawers["rae/pad"]?.session.setOn(false)
        await house.say("rae", .later, dish)
        await house.sync("rae", "rae/pad")
        await house.drawers["rae/pad"]?.carrier.forgetCalls()
        await house.desk("rae/pad").readAnswersAgain()
        #expect(await house.drawers["rae/pad"]?.carrier.calls == [], "nothing is asked, so nothing is waited for")
        #expect(house.asked("rae/pad") == ["Turkey chili"])
        await house.say("rae/pad", .none, dish)
        try await house.restart("rae/pad")
        #expect(house.asked("rae/pad").isEmpty && house.said("rae/pad", dish) == HouseholdTableSaid.none)
        #expect(house.said("rae", dish) == .later)
    }

    /// iCloud doesn't answer in time: the card doesn't wait for it, and what comes later is taken in.
    @Test func aSlowDrawerIsWaitedForNoLongerThanSaid() async throws {
        let (house, dish) = try await dinner(), answered = HouseholdDrawerGate(allowing: 0)
        await house.say("rae", .later, dish)
        await house.sync("rae")
        await house.drawers["rae/pad"]?.carrier.setDuringFetch {
            for _ in 0 ..< 6_000 where !answered.mayRun { try? await Task.sleep(for: .milliseconds(10)) }
        }
        let began = ContinuousClock.now
        await house.desk("rae/pad").readAnswersAgain(upTo: 0.2)
        #expect(ContinuousClock.now - began >= .milliseconds(150), "it did wait")
        #expect(house.asked("rae/pad") == ["Turkey chili"], "and went on while iCloud still hadn't answered")
        answered.open()
        for _ in 0 ..< 3_000 where !house.asked("rae/pad").isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(house.asked("rae/pad").isEmpty && house.said("rae/pad", dish) == .later)
    }

    @Test func aDrawerThatCannotBeReachedAsksAtOnce() async throws {
        let (house, _) = try await dinner()
        await house.drawers["rae"]?.carrier.setUnreachable(true)
        await house.desk("rae").readAnswersAgain()
        #expect(house.asked("rae") == ["Turkey chili"])
    }

    /// The drawer takes no more rows: the answer stands while Fernlet runs, with a second one beside it, and is written as soon as
    /// there is room.
    @Test func aFullDrawerAsksNobodyAgain() async throws {
        let (house, dish) = try await dinner(), drawer = try #require(house.drawers["rae"]).session
        let full = (0 ..< HouseholdDrawer.maxRows).map { (item: HouseholdDrawerFixed.item($0), body: Data()) }
        try await drawer.put(.answer, all: full, now: house.now)
        await house.say("rae", .later, dish)
        #expect(house.asked("rae").isEmpty && house.said("rae", dish) == .later)
        await house.have("rae", dish)
        #expect(house.said("rae", dish) == .had)
        #expect(await drawer.visible(.dishAnswer).isEmpty)
        try await drawer.forgetOneRow(HouseholdDrawerFixed.item(0))
        await house.look()
        #expect(await drawer.visible(.dishAnswer).count == 1)
        try await house.restart("rae")
        #expect(house.said("rae", dish) == .had && house.asked("rae").isEmpty)
    }

    /// With no drawer at all no answer could be kept, so nobody is asked.
    @Test func withoutADrawerNobodyIsAsked() async throws {
        let (house, dish) = try await dinner()
        await house.open("rae", withDrawer: false)
        #expect(house.onTable("rae") == ["Turkey chili"] && house.asked("rae").isEmpty)
        await house.say("rae", .later, dish)
        await house.desk("rae").readAnswersAgain()
        #expect(house.asked("rae").isEmpty)
    }

    /// The other device has a newer Fernlet and wrote its answer in a form this one can't read: an answer it is.
    @Test func aNewerFernletsAnswerIsAnAnswer() async throws {
        let (house, dish) = try await dinner(), pad = await house.room.key("rae/pad")
        let row = HouseholdDrawerFixed.row(.dishAnswer, HouseholdItemID(answerTo: dish, device: pad), at: house.now, body: "{}", format: 2)
        let cloud = HouseholdDrawerFakeCloud()
        house.setDrawer("rae", try HouseholdDrawerDevice(cloud))
        await cloud.make(.drawer)
        await cloud.force(HouseholdDrawerFixed.sealed(row), zone: .drawer)
        await house.open("rae")
        #expect(house.asked("rae") == ["Turkey chili"])
        await house.sync("rae")
        #expect(house.asked("rae").isEmpty && house.said("rae", dish) == HouseholdTableSaid.none)
    }

    // MARK: - Nowhere else

    /// After everything a person can say, the boards of all and the household's shelves hold nothing of it.
    @Test func noAnswerIsEverOnTheBoardOrAShelf() async throws {
        let (house, dish) = try await dinner()
        let before = await house.room.held("rae"), shelf = await house.room.phone("rae").session.replica.rows.count
        await house.say("rae", .later, dish)
        let meal = await house.have("rae", dish)
        await house.have("rae/pad", dish)
        await house.sync("rae", "rae/pad", "rae")
        house.desk("rae").keepBoth(dish)
        await house.desk("rae").settled()
        await house.desk("rae").readAnswersAgain()
        await house.meetAll()
        #expect(await house.room.held("rae") == before && house.wrote["rae"] == nil && house.wrote["rae/pad"] == nil)
        #expect(await house.room.phone("rae").session.replica.rows.count == shelf)
        for label in ["mike", "rae", "rae/pad"] {
            let all = await house.room.held(label).map { String(decoding: $0, as: UTF8.self) }.joined()
            #expect(!all.contains(meal.uuidString) && !all.contains("servings\":1"), "\(label)")
        }
    }
}

extension HouseholdDrawerSession {
    /// Room for one row, as when an old removal is forgotten.
    func forgetOneRow(_ item: HouseholdItemID) throws {
        try edit { (drawer) throws(HouseholdDrawerError) in drawer.forget(drawer.sealer.name(kind: HouseholdDrawerKind(.answer), item: item)) }
    }
}
