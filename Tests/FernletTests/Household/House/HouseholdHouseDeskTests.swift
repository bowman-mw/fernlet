import Foundation
import Testing
@testable import FernletHousehold

/// The house's desk (household step 4a): one save after another, said when written, and nothing after it stops.
@MainActor
@Suite struct HouseholdHouseDeskTests {
    private typealias Rig = HouseholdHouseRig
    private typealias Sample = HouseholdHouseSample

    @Test func aSaveIsInTheShelfOnceSettledAndSaidOnce() async throws {
        let rig = try await Rig(["rae", "mike"])
        let desk = rig.desk("rae")
        var changed = 0, sent = 0
        desk.onChanged = { changed += 1 }
        desk.onCarriedOut = { sent += 1 }
        let to = Sample.adding(.monstera, 6, 3, to: HouseholdHouseRoom())
        desk.apply(from: HouseholdHouseRoom(), to: to)
        #expect(desk.hasActsWaiting)
        await desk.settled()
        #expect(!desk.hasActsWaiting && desk.shelf.room == to && desk.shelf.waiting == 1)
        #expect(sent == 1 && changed >= 1)
        // Read again with nothing new: nothing said.
        let before = changed
        desk.householdChanged()
        await desk.settled()
        #expect(changed == before && sent == 1)
    }

    @Test func aStoppedDeskWritesNothing() async throws {
        let rig = try await Rig(["rae", "mike"])
        let desk = rig.desk("rae")
        desk.stop()
        desk.apply(from: HouseholdHouseRoom(), to: Sample.adding(.lamp, 0, 1, to: HouseholdHouseRoom()))
        await desk.settled()
        let rows = await rig.rows("rae")
        #expect(!desk.hasActsWaiting && desk.onChanged == nil && rows.isEmpty)
    }

    /// Somebody outside the household writes nothing: the act is refused and the desk goes on.
    @Test func whatIsRefusedWritesNothing() async throws {
        let rig = try await Rig(["rae", "mike", "ana"])
        try await rig.house.leave("rae")
        await rig.refresh()
        #expect(rig.desk("rae").shelf.ending == .left && !rig.desk("rae").shelf.isOn)
        rig.desk("rae").apply(from: HouseholdHouseRoom(), to: Sample.adding(.lamp, 0, 1, to: HouseholdHouseRoom()))
        await rig.desk("rae").settled()
        await rig.refresh()
        #expect(rig.room("mike").pieces.isEmpty && !rig.desk("rae").hasActsWaiting)
    }
}
