import Foundation
import Testing
@testable import FernletHousehold

/// Plan section 2: the same edits end the same way on every phone whatever order they travel in,
/// and whatever is lost, late or unreachable on the way. Absence removes nothing.
@Suite struct HouseholdOrderAndLossTests {
    /// Refresh orders: forwards, backwards, inside out, rotated, and interleaved.
    static let orders: [[String]] = [
        eightPhones,
        eightPhones.reversed(),
        ["d", "e", "c", "f", "b", "g", "a", "h"],
        ["e", "f", "g", "h", "a", "b", "c", "d"],
        ["a", "h", "b", "g", "c", "f", "d", "e"],
    ]

    @Test(arguments: orders)
    func theSameEditsEndTheSameInAnyOrder(order: [String]) async throws {
        let house = SimHouse()
        let outcome = try await runBusyDay(house) { await $0.refresh(order, rounds: 3) }
        #expect(outcome == busyDayOutcome)
        #expect(await house.members("a").count == 8)
    }

    @Test(arguments: [UInt64(1), 7, 2026, 0xFEED])
    func aSeededShuffleOfEveryRoundEndsTheSame(seed: UInt64) async throws {
        let house = SimHouse()
        let generator = SeededBox(seed: seed)
        let outcome = try await runBusyDay(house) { house in
            for _ in 0 ..< 3 {
                await house.refresh(generator.shuffled(eightPhones))
            }
        }
        #expect(outcome == busyDayOutcome)
    }

    @Test func onePhoneAtATimeManyTimesEndsTheSame() async throws {
        // Each phone refreshes twice before the next one starts at all: nobody answers anybody
        // until a second pass.
        let house = SimHouse()
        let outcome = try await runBusyDay(house) { house in
            for _ in 0 ..< 2 {
                for label in eightPhones.reversed() {
                    await house.refresh([label], rounds: 2)
                }
            }
        }
        #expect(outcome == busyDayOutcome)
    }

    @Test func recordsDroppedFromDeliveriesArriveLaterAndNothingIsLost() async throws {
        let house = SimHouse()
        let outcome = try await runBusyDay(house) { house in
            await house.cloud.setDropEveryNth(2)
            await house.refresh(eightPhones, rounds: 2)
            await house.cloud.setDropEveryNth(3)
            await house.refresh(eightPhones.reversed(), rounds: 2)
            await house.cloud.setDropEveryNth(0)
            await house.refresh(eightPhones, rounds: 3)
        }
        #expect(outcome == busyDayOutcome)
    }

    @Test func shelvesUnreachableForAWhileRemoveNothing() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        var item = ItemBook()
        try await house.put("b", .recipe, item("soup"), "soup")
        try await house.put("c", .recipe, item("stew"), "stew")
        try await house.putJoint("d", .grocery, item("leeks"), "leeks")
        await house.refresh(eightPhones, rounds: 3)
        let before = await house.shown("a")
        #expect(before.count >= 3)

        // b's, c's and d's shelves cannot be reached by anyone for a week. Nothing they hold goes.
        let down = Set([await house.phone("b").member.bytes, await house.phone("c").member.bytes,
                        await house.phone("d").member.bytes])
        await house.cloud.setUnreachable(down)
        await house.advance(1)
        try await house.put("b", .recipe, item("soup"), "soup, more salt")
        try await house.putJoint("e", .grocery, item("leeks"), "leeks x3")
        try await house.put("f", .recipe, item("flan"), "flan")
        for _ in 0 ..< 7 {
            await house.advance(days: 1)
            await house.refresh(eightPhones)
        }
        for label in ["a", "e", "f", "g", "h"] {
            let shown = await house.shown(label)
            #expect(Set(before.keys).isSubset(of: Set(shown.keys)), "\(label) lost a row while shelves were unreachable")
            #expect(await house.phone(label).replica.status == .active)
        }
        #expect(await house.members("a").count == 8)
        // b could not write: its edit waits on the phone.
        let bMember = await house.phone("b").member
        #expect(await house.text("a", .recipe, item("soup"), by: bMember) == "soup")
        #expect(await house.text("b", .recipe, item("soup"), by: bMember) == "soup, more salt")

        await house.cloud.setUnreachable([])
        await house.refresh(eightPhones, rounds: 3)
        await expectSame(house, eightPhones)
        #expect(await house.text("h", .recipe, item("soup"), by: bMember) == "soup, more salt")
        #expect(await house.text("b", .grocery, item("leeks")) == "leeks x3")
        #expect(await house.texts("c", .recipe) == ["flan", "soup, more salt", "stew"])
    }

    @Test func aPhoneOfflineForAWhileCatchesUpAndItsEditsArrive() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        var item = ItemBook()
        try await house.put("h", .recipe, item("bread"), "bread")
        try await house.putJoint("h", .grocery, item("flour"), "flour")
        await house.refresh(eightPhones, rounds: 3)

        await house.cloud.setOffline("h", true)
        await house.advance(60)
        try await house.put("h", .recipe, item("bread"), "bread, seeded")
        try await house.putJoint("h", .basic, item("salt"), "salt")
        try await house.putJoint("a", .grocery, item("flour"), "flour, strong")
        try await house.put("b", .recipe, item("jam"), "jam")
        for _ in 0 ..< 5 {
            await house.advance(days: 1)
            await house.refresh(eightPhones)
        }
        // The others still show what h put in before it went offline, and h is still in.
        let hMember = await house.phone("h").member
        #expect(await house.text("a", .recipe, item("bread"), by: hMember) == "bread")
        #expect(await house.members("a").count == 8)
        #expect(await house.phone("h").replica.status == .active)
        #expect(await house.text("h", .grocery, item("flour")) == "flour")

        await house.cloud.setOffline("h", false)
        await house.refresh(eightPhones, rounds: 3)
        await expectSame(house, eightPhones)
        #expect(await house.text("c", .recipe, item("bread"), by: hMember) == "bread, seeded")
        #expect(await house.text("h", .grocery, item("flour")) == "flour, strong")
        #expect(await house.texts("d", .basic) == ["salt"])
        #expect(await house.texts("h", .recipe) == ["bread, seeded", "jam"])
    }

    @Test func aLossyWeekWithEverythingAtOnceStillConverges() async throws {
        let house = SimHouse()
        let generator = SeededBox(seed: 42)
        let outcome = try await runBusyDay(house) { house in
            let c = await house.phone("c").member.bytes
            let f = await house.phone("f").member.bytes
            await house.cloud.setDropEveryNth(3)
            await house.cloud.setUnreachable([c])
            await house.cloud.setOffline("g", true)
            await house.refresh(generator.shuffled(eightPhones), rounds: 2)
            await house.cloud.setUnreachable([f])
            await house.cloud.setOffline("g", false)
            await house.cloud.setOffline("b", true)
            await house.refresh(generator.shuffled(eightPhones), rounds: 2)
            await house.cloud.setUnreachable([])
            await house.cloud.setOffline("b", false)
            await house.cloud.setDropEveryNth(0)
            await house.refresh(generator.shuffled(eightPhones), rounds: 3)
        }
        #expect(outcome == busyDayOutcome)
    }

    @Test func aRecordThatIsLateOnALeaversShelfStillArrives() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        var item = ItemBook()
        let cMember = await house.phone("c").member
        try await house.put("c", .recipe, item("last"), "the last thing c added")
        await house.refresh(["c"])
        try await house.leave("c")

        // The recipe is late for everyone at the reading in which they learn that c left.
        let late = await house.name(.recipe, item("last"), by: cMember, asSeenBy: "a")
        await house.cloud.setDelayed([late])
        await house.refresh(["a", "b"], rounds: 2)
        #expect(await house.members("a").count == 2)
        await house.cloud.setDelayed([])
        await house.advance(60)
        await house.refresh(["a", "b"], rounds: 3)

        #expect(await house.cloud.record(named: late, on: cMember.bytes) != nil, "c's shelf still holds it")
        let onA = await house.text("a", .recipe, item("last"), by: cMember)
        let onB = await house.text("b", .recipe, item("last"), by: cMember)
        do {
            #expect(onA == "the last thing c added")
            #expect(onB == "the last thing c added")
        }
    }
}

/// A seeded generator behind a reference, so a closure can keep drawing from it.
final class SeededBox: @unchecked Sendable {
    private var generator: HouseholdSimSeededGenerator

    init(seed: UInt64) { generator = HouseholdSimSeededGenerator(seed: seed) }

    func shuffled(_ labels: [String]) -> [String] { labels.shuffled(using: &generator) }
}
