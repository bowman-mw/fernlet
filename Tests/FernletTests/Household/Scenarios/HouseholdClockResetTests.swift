import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// A clock that was set far ahead for a while and is right again (switch-on review, finding 9): what the phone writes
/// after is heard at once, what it wrote meanwhile is dated again, and a clock that is only behind changes nothing.
@Suite struct HouseholdClockResetTests {
    private static let people = ["a", "b"]

    /// a and b, and what a wrote while its clock was 300 days ahead: a line b had written before, and a recipe.
    private func houseWithAWasAhead() async throws -> (SimHouse, line: HouseholdItemID, recipe: HouseholdItemID) {
        let house = SimHouse()
        try await house.foundHousehold(Self.people)
        let line = HouseholdItemID.random(), recipe = HouseholdItemID.random()
        try await house.putJoint("b", .grocery, line, "before")
        await house.refresh(Self.people, rounds: 2)
        await house.setClockOffset("a", seconds: 300 * 86_400)
        await house.advance(60)
        try await house.putJoint("a", .grocery, line, "from ahead")
        try await house.put("a", .recipe, recipe, "a recipe from ahead")
        await house.refresh(Self.people, rounds: 2)
        #expect(await house.text("b", .grocery, line) == "before", "held: its time has not come")
        await house.setClockOffset("a", seconds: 0)
        await house.advance(60)
        return (house, line, recipe)
    }

    @Test func whatWasWrittenAheadIsDatedAgainOnceTheClockIsRight() async throws {
        let (house, line, recipe) = try await houseWithAWasAhead()
        let a = await house.phone("a")
        await house.refresh(Self.people, rounds: 3)
        #expect(await house.text("b", .grocery, line) == "from ahead")
        #expect(await house.text("b", .recipe, recipe, by: a.member) == "a recipe from ahead")
        let now = await house.now
        #expect(await a.session.replica.rows.values.allSatisfy { !$0.header.stamp.isHeld(at: now) })
        #expect(await a.session.replica.clock.latest.date <= now.addingTimeInterval(1))
    }

    @Test func anEditAfterTheClockIsRightIsHeardAtOnce() async throws {
        let (house, line, recipe) = try await houseWithAWasAhead()
        let a = await house.phone("a")
        let fresh = HouseholdItemID.random()
        try await house.putJoint("a", .grocery, line, "now")
        try await house.put("a", .recipe, recipe, "the recipe now")
        try await house.put("a", .recipe, fresh, "a new one")
        #expect(await house.text("a", .grocery, line) == "now", "not under its own row from ahead")
        #expect(await house.text("a", .recipe, recipe, by: a.member) == "the recipe now")
        await house.refresh(Self.people, rounds: 3)
        #expect(await house.text("b", .grocery, line) == "now")
        #expect(await house.text("b", .recipe, recipe, by: a.member) == "the recipe now")
        #expect(await house.text("b", .recipe, fresh, by: a.member) == "a new one")
        // And b can follow it.
        await house.advance(60)
        try await house.putJoint("b", .grocery, line, "after")
        await house.refresh(Self.people, rounds: 3)
        #expect(await house.text("a", .grocery, line) == "after")
    }

    /// a's clock is ten days behind and it holds b's recent rows: its stamps go on above what it has applied, and
    /// nothing it holds is dated back.
    @Test func aClockThatIsBehindLetsGoOfNothing() async throws {
        let house = SimHouse()
        try await house.foundHousehold(Self.people)
        await house.advance(days: 12)
        try await house.put("b", .recipe, .random(), "b's")
        try await house.put("a", .recipe, .random(), "a's")
        await house.refresh(Self.people, rounds: 2)
        let before = await house.phone("a").session.replica
        await house.setClockOffset("a", seconds: -10 * 86_400)
        let behind = await house.now(for: "a")
        var replica = before
        #expect(replica.clockIsBehind(now: behind))
        #expect(replica.redateWhatIsAhead(now: behind).isEmpty && replica.rows == before.rows)
        #expect(replica.nextStamp(now: behind) > before.clock.latest, "an edit still wins")
    }

    /// In a household just begun, other people's roster statements are all there is to tell it by.
    @Test func aClockThatIsBehindInANewHouseholdLetsGoOfNothing() async throws {
        let house = SimHouse()
        try await house.foundHousehold(Self.people)
        try await house.put("b", .recipe, .random(), "b's own")
        let behind = (await house.now).addingTimeInterval(-10 * 86_400)
        var replica = await house.phone("b").session.replica
        let before = replica
        #expect(replica.redateWhatIsAhead(now: behind).isEmpty && replica.rows == before.rows)
        #expect(replica.nextStamp(now: behind) > before.clock.latest)
    }

    /// Nobody else's row says so, but iCloud's own date does, and it is written down.
    @Test func theCarriersDateSaysThatTheClockIsBehind() async throws {
        let house = SimHouse()
        try await house.foundHousehold(Self.people)
        let start = await house.now
        await house.advance(days: 12)
        try await house.put("a", .recipe, .random(), "a's")
        var replica = await house.phone("a").session.replica
        let behind = start.addingTimeInterval(86_400)
        #expect(!replica.clockIsBehind(now: behind), "nothing tells yet")
        let outcome = HouseholdSaveOutcome(newestDate: await house.now)
        replica.apply(outcome, sent: replica.outbox(now: behind, sending: .editsOnly), now: behind)
        replica = try HouseholdReplica(restoring: replica.persistedState)
        let latest = replica.clock.latest
        #expect(replica.clockIsBehind(now: behind) && replica.nextStamp(now: behind) > latest)
        #expect(replica.redateWhatIsAhead(now: behind).isEmpty)
    }

    // MARK: - The drawer

    private func drawer() -> HouseholdDrawer {
        var drawer = HouseholdDrawer(sealer: HouseholdDrawerFixed.sealer(), isOn: true)
        _ = drawer.ingest(HouseholdDrawerChanges(state: .readable, isComplete: true), now: HouseholdDrawerFixed.start)
        return drawer
    }

    private func send(_ drawer: inout HouseholdDrawer, now: Date, carrierDate: Date? = nil) -> HouseholdDrawerOutbox {
        let outbox = drawer.outbox(now: now)
        let saved = outbox.records.map { HouseholdSealedDrawerRecord(name: $0.name, payload: $0.payload, changeTag: "tag") }
        _ = drawer.apply(HouseholdDrawerSaveOutcome(saved: saved, newestDate: carrierDate), sent: outbox, now: now)
        return outbox
    }

    @Test func aDrawerWrittenAheadIsDatedAgainAndGoesUp() throws {
        var drawer = drawer()
        let ahead = HouseholdDrawerFixed.day(300), now = HouseholdDrawerFixed.day(0, 60)
        try drawer.put(.justYou, item: HouseholdDrawerFixed.item(1), body: Data("one".utf8), now: ahead)
        try drawer.put(.justYou, item: HouseholdDrawerFixed.item(2), body: Data("two".utf8), now: ahead)
        _ = send(&drawer, now: ahead, carrierDate: now)
        try drawer.put(.justYou, item: HouseholdDrawerFixed.item(1), body: Data("one, now".utf8), now: now)
        drawer.redateWhatIsAhead(now: now)
        #expect(drawer.rows.values.allSatisfy { !$0.stamp.isHeld(at: now) })
        #expect(send(&drawer, now: now).records.count == 2, "the zone's own date from ahead holds neither back")
        #expect(drawer.visible(.justYou).map { String(decoding: $0.body, as: UTF8.self) }.sorted() == ["one, now", "two"])
    }

    @Test func aDrawerOnAClockThatIsBehindIsLeftAsItIs() throws {
        var drawer = drawer()
        let right = HouseholdDrawerFixed.day(12), behind = HouseholdDrawerFixed.day(2)
        try drawer.put(.justYou, item: HouseholdDrawerFixed.item(1), body: Data("one".utf8), now: right)
        _ = send(&drawer, now: right, carrierDate: right)
        drawer = try HouseholdDrawer(restoring: drawer.persisted, sealer: HouseholdDrawerFixed.sealer(), isOn: true)
        let before = drawer
        drawer.redateWhatIsAhead(now: behind)
        #expect(drawer.rows == before.rows)
        #expect(drawer.nextStamp(now: behind) > before.clock.latest)
    }

    /// Blocks that passed only in person carry no carrier date: a clock set back then cannot be told from one that was
    /// ahead, so nothing is let go, and a block written now still beats the removal it follows (review 2026-12-17).
    @Test func aDrawerWithNoCarrierDateLetsGoOfNothing() throws {
        var drawer = drawer()
        let right = HouseholdDrawerFixed.day(12), behind = HouseholdDrawerFixed.day(2)
        try drawer.put(.justYou, item: HouseholdDrawerFixed.item(1), body: Data("one".utf8), now: right)
        #expect(drawer.carrierDate == nil)
        let before = drawer
        drawer.redateWhatIsAhead(now: behind)
        #expect(drawer.rows == before.rows)
        try drawer.put(.justYou, item: HouseholdDrawerFixed.item(1), body: Data("one, again".utf8), now: behind)
        #expect(drawer.rows.values.allSatisfy { $0.stamp > before.clock.latest }, "the edit is dated above the old row")
        #expect(drawer.visible(.justYou).map { String(decoding: $0.body, as: UTF8.self) } == ["one, again"])
    }
}
