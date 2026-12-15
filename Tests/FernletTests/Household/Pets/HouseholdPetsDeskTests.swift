import Foundation
import Testing
@testable import FernletHousehold

/// The plants-and-pets desk (household step 4b): an act is in the shelf once settled and said once, its id given at once, and
/// nothing after it stops.
@MainActor
@Suite struct HouseholdPetsDeskTests {
    private typealias Rig = HouseholdPetsRig

    @Test func anAddIsInTheShelfOnceSettledAndSaidOnce() async throws {
        let rig = try await Rig(["rae", "mike"])
        let desk = rig.desk("rae")
        var changed = 0, sent = 0
        desk.onChanged = { changed += 1 }
        desk.onCarriedOut = { sent += 1 }
        let item = try #require(desk.addPet(.fresh(.rabbit, name: "Clover")))
        #expect(desk.hasActsWaiting)
        await desk.settled()
        #expect(!desk.hasActsWaiting && desk.shelf.pets.map(\.id) == [item] && desk.shelf.today == rig.today)
        #expect(sent == 1 && changed >= 1)
        let before = changed
        desk.householdChanged()
        await desk.settled()
        #expect(changed == before && sent == 1)
    }

    @Test func aStoppedDeskWritesNothing() async throws {
        let rig = try await Rig(["rae", "mike"])
        let desk = rig.desk("rae")
        desk.stop()
        #expect(desk.addPet(.fresh(.dog, name: "Rex")) == nil)
        desk.walked([.random()])
        await desk.settled()
        #expect(!desk.hasActsWaiting && desk.onChanged == nil)
        let pets = await rig.rows("rae", .pet), lines = await rig.rows("rae", .walkLine)
        #expect(pets.isEmpty && lines.isEmpty)
    }

    /// Somebody who left writes nothing: the act is refused and the desk goes on.
    @Test func whatIsRefusedWritesNothing() async throws {
        let rig = try await Rig(["rae", "mike", "ana"])
        let biscuit = try #require(await rig.addPet("mike", "Biscuit"))
        await rig.refresh()
        try await rig.house.leave("rae")
        await rig.refresh()
        #expect(rig.shelf("rae").ending == .left && !rig.shelf("rae").isOn)
        rig.desk("rae").walked([biscuit])
        rig.desk("rae").removePet(biscuit)
        await rig.desk("rae").settled()
        await rig.refresh()
        #expect(rig.shelf("mike").pets.map(\.id) == [biscuit] && rig.shelf("mike").pets.first?.walkedToday == false)
        #expect(!rig.desk("rae").hasActsWaiting)
    }
}
