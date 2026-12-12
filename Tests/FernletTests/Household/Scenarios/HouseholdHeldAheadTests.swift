import Foundation
import Testing
@testable import FernletHousehold

/// The household page's date-and-time line (spec section 15): the count of rows held for being dated
/// more than a day ahead of this device's clock, and from how many shelves. The line shows only while
/// they come from two or more.
@Suite struct HouseholdHeldAheadTests {
    static let people = ["sam", "rae", "mia"]

    private func house() async throws -> SimHouse {
        let house = SimHouse()
        try await house.foundHousehold(Self.people)
        return house
    }

    @Test func oneShelfAheadIsOnePersonsClockAndShowsNoLine() async throws {
        let house = try await house()
        await house.setClockOffset("rae", seconds: 3 * 86_400)
        try await house.put("rae", .recipe, .random(), "bread")
        try await house.put("rae", .recipe, .random(), "buns")
        await house.refresh(["rae", "sam"])
        let report = await house.phone("sam").session.refresh(now: await house.now)
        #expect(report.heldAhead.rows == 2)
        #expect(report.heldAhead.shelves == 1)
        #expect(report.heldAhead.showsDateLine == false)
        #expect(await house.phone("sam").replica.heldAhead == report.heldAhead)
        #expect(await house.texts("sam", .recipe).isEmpty, "they wait, unshown")
    }

    @Test func twoShelvesAheadIsThisDevicesClockAndShowTheLineWhileItIsTrue() async throws {
        let house = try await house()
        // Sam's own clock is four days slow: everybody else's rows are ahead of it.
        await house.setClockOffset("sam", seconds: -4 * 86_400)
        try await house.put("rae", .recipe, .random(), "bread")
        try await house.putJoint("mia", .grocery, .random(), "milk")
        await house.refresh(["rae", "mia"])
        let report = await house.phone("sam").session.refresh(now: await house.now(for: "sam"))
        #expect(report.heldAhead == expected(rows: 2, shelves: 2))
        #expect(report.heldAhead.showsDateLine)

        // Read again: still waiting, counted once each, not twice.
        let again = await house.phone("sam").session.refresh(now: await house.now(for: "sam"))
        #expect(again.heldAhead == expected(rows: 2, shelves: 2))

        // The date and time are set right: the rows are taken and the line goes.
        await house.setClockOffset("sam", seconds: 0)
        let fixed = await house.phone("sam").session.refresh(now: await house.now)
        #expect(fixed.heldAhead == HouseholdHeldAhead())
        #expect(fixed.heldAhead.showsDateLine == false)
        #expect(await house.texts("sam", .recipe) == ["bread"])
        #expect(await house.texts("sam", .grocery) == ["milk"])
    }

    @Test func rowsHandedOverInPersonAheadAreNotCounted() async throws {
        let house = try await house()
        await house.setClockOffset("sam", seconds: -4 * 86_400)
        try await house.put("rae", .recipe, .random(), "bread")
        await house.refresh(["rae"])
        await house.refresh(["sam"])
        // A row handed over in person, ahead of its time, waits too, but comes from no shelf.
        let mia = await house.phone("mia")
        let draft = try await mia.session.edit { replica in
            try replica.draftAuthored(.recipe, item: .random(), body: Data("soup".utf8), now: Date(timeIntervalSince1970: 1_800_900_000))
        }
        let row = try await mia.identity.sign(draft)
        let at = await house.now(for: "sam")
        _ = try await house.phone("sam").session.edit { $0.take(handedOver: [row.bytes], now: at) }
        #expect(await house.phone("sam").replica.heldAhead == expected(rows: 1, shelves: 1))
    }

    @Test func nothingIsWrittenDownAndARestartCountsAfreshAtTheNextReading() async throws {
        let house = try await house()
        await house.setClockOffset("sam", seconds: -4 * 86_400)
        try await house.put("rae", .recipe, .random(), "bread")
        try await house.put("mia", .recipe, .random(), "soup")
        await house.refresh(["rae", "mia", "sam"])
        let replica = await house.phone("sam").replica
        #expect(replica.heldAhead.showsDateLine)
        let restored = try HouseholdReplica(restoring: replica.persistedState)
        #expect(restored.heldAhead == HouseholdHeldAhead(), "held records are not written down")
        #expect(restored.needsEverything, "so the next reading asks every shelf for everything, and counts again")
    }

    private func expected(rows: Int, shelves: Int) -> HouseholdHeldAhead {
        var held = HouseholdHeldAhead()
        held.rows = rows
        held.shelves = shelves
        return held
    }
}
