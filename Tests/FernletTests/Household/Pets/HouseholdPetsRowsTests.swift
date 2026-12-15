import Foundation
import Testing
@testable import FernletHousehold

/// The pets between people (household step 4b): six at most, a change keeping a later Fernlet's keys, a newer Fernlet's pet kept
/// and not shown, and the walk line: cover rows once a day, `true` only from `walked`, shown only on its own day.
@MainActor
@Suite struct HouseholdPetsRowsTests {
    private typealias Rig = HouseholdPetsRig
    private typealias Sample = HouseholdPetsSample

    @Test func aPetIsAddedForEveryoneAndChangedByAnyone() async throws {
        let rig = try await Rig(["rae", "mike"])
        let biscuit = try #require(await rig.addPet("rae", "Biscuit"))
        #expect(rig.shelf("rae").pets.map(\.id) == [biscuit] && rig.shelf("rae").pets.first?.look.name == "Biscuit")
        await rig.refresh()
        var look = try #require(rig.shelf("mike").pets.first).look
        look.collar = 2
        look.name = "Biscuit II"
        rig.desk("mike").change(biscuit, to: look)
        await rig.desk("mike").settled()
        await rig.refresh()
        #expect(rig.shelf("rae").pets.first?.look == look)
        rig.desk("rae").removePet(biscuit)
        await rig.desk("rae").settled()
        await rig.refresh()
        #expect(rig.shelf("mike").pets.isEmpty && rig.shelf("rae").pets.isEmpty)
        #expect(rig.desk("rae").addPet(.fresh(.cat, name: "   ")) == nil)
    }

    /// Six pets at most: a 7th is refused by the desk and by the replica; two phones adding a 6th at once keep both rows, and the
    /// first six by item are shown.
    @Test func aSeventhPetIsRefused() async throws {
        let rig = try await Rig(["rae", "mike"])
        // R2: bounded by five.
        for index in 0 ..< 5 { _ = await rig.addPet("rae", "Pet \(index)") }
        await rig.refresh()
        _ = await rig.addPet("rae", "Rae's sixth", .bird)
        _ = await rig.addPet("mike", "Mike's sixth", .rabbit)
        #expect(rig.shelf("rae").isFull && rig.desk("rae").addPet(.fresh(.cat, name: "Seventh")) == nil)
        let at = rig.now
        let written = try await rig.house.phone("rae").session.edit { try $0.addPet(.fresh(.cat, name: "Seventh"), item: .random(), now: at) }
        #expect(written == 0)
        await rig.refresh()
        #expect(await rig.rows("rae", .pet).count == 7)
        #expect(rig.shelf("rae").pets.count == HouseholdBounds.maxPets && rig.shelf("rae").pets == rig.shelf("mike").pets)
        #expect(rig.shelf("rae").pets.map(\.id) == rig.shelf("rae").pets.map(\.id).sorted())
    }

    @Test func aKeyOfALaterFernletSurvivesAChangeMadeHere() async throws {
        let rig = try await Rig(["rae", "mike"])
        let rex = HouseholdItemID.random()
        let text = #"{"coat":"plain","collar":0,"ears":"floppy","eyes":0,"kind":"dog","main":0,"name":"Rex","second":1,"size":"medium","tail":"long","v":1}"#
        try await rig.house.putJoint("mike", .pet, rex, text)
        await rig.refresh()
        var look = try #require(rig.shelf("rae").pets.first).look
        look.size = .large
        rig.desk("rae").change(rex, to: look)
        await rig.desk("rae").settled()
        let row = try #require(await rig.rows("rae", .pet).values.first)
        #expect(String(decoding: row.body, as: UTF8.self)
            == #"{"coat":"plain","collar":0,"ears":"floppy","eyes":0,"kind":"dog","main":0,"name":"Rex","second":1,"size":"large","tail":"long","v":1}"#)
    }

    /// A later version, a kind this build doesn't know: kept, said, not shown, counted against the six, never written over.
    @Test func aNewerPetIsKeptNotShownAndNeverWrittenOver() async throws {
        let rig = try await Rig(["rae", "mike"])
        let later = HouseholdItemID.random(), ferret = HouseholdItemID.random()
        let base = #""coat":"plain","collar":0,"eyes":0,"main":0,"name":"Zip","second":1,"size":"small""#
        try await rig.house.putJoint("mike", .pet, later, #"{\#(base),"kind":"dog","v":2}"#)
        try await rig.house.putJoint("mike", .pet, ferret, #"{\#(base),"kind":"ferret","v":1}"#)
        await rig.refresh()
        #expect(rig.shelf("rae").hasNewerRows && rig.shelf("rae").pets.isEmpty)
        let before = await rig.rows("rae", .pet)
        rig.desk("rae").change(later, to: .fresh(.dog, name: "Zip"))
        rig.desk("rae").change(ferret, to: .fresh(.cat, name: "Zip"))
        await rig.desk("rae").settled()
        #expect(await rig.rows("rae", .pet) == before)
        // R2: bounded by four.
        for index in 0 ..< 4 { _ = await rig.addPet("rae", "Pet \(index)") }
        #expect(rig.shelf("rae").isFull && rig.shelf("rae").pets.count == 4)
        // Removing one is always possible.
        rig.desk("rae").removePet(ferret)
        await rig.desk("rae").settled()
        #expect(!rig.shelf("rae").isFull)
    }

    /// Every device that reads the pets writes `(today, false)` once a day for each; never over a row of today.
    @Test func aCoverRowOnceADayAndNeverOverTodaysTrue() async throws {
        let rig = try await Rig(["rae", "mike"])
        var sent = 0
        rig.desk("rae").onCarriedOut = { sent += 1 }
        let biscuit = try #require(await rig.addPet("rae", "Biscuit"))
        #expect(await rig.walkLine("rae", biscuit) == .dayFlag(day: rig.today, flag: false) && sent == 1)
        await rig.settle("rae")
        await rig.settle("rae")
        #expect(sent == 1 && rig.shelf("rae").waiting == 1, "the cover row once, and not counted as a change waiting")
        // Mike says Biscuit had a walk; Rae's cover row of the same day doesn't go over it, before or after.
        await rig.refresh()
        rig.desk("mike").walked([biscuit])
        await rig.desk("mike").settled()
        await rig.refresh()
        let today = HouseholdStamp.dayFlag(day: rig.today, flag: true)
        let raeLine = await rig.walkLine("rae", biscuit), mikeLine = await rig.walkLine("mike", biscuit)
        #expect(raeLine == today && mikeLine == today)
        let day = rig.today
        let held = try await rig.house.phone("rae").session.edit { try $0.coverWalkLines(day: day) }
        #expect(held == 0 && rig.shelf("rae").pets.first?.walkedToday == true)
        // The next day each device covers it again.
        await rig.advance(86_400)
        await rig.settle("rae")
        #expect(await rig.walkLine("rae", biscuit) == .dayFlag(day: rig.today, flag: false) && sent == 2)
    }

    /// Only `walked` writes `true`; the line is shown on its own day only, and gone the next.
    @Test func aWalkIsSaidOnlyByWalkedAndShownOnlyOnItsDay() async throws {
        let rig = try await Rig(["rae", "mike"])
        let biscuit = try #require(await rig.addPet("rae", "Biscuit")), tom = try #require(await rig.addPet("rae", "Tom", .cat))
        await rig.refresh(rounds: 3)
        #expect(rig.shelf("mike").pets.allSatisfy { !$0.walkedToday } && rig.shelf("rae").pets.allSatisfy { !$0.walkedToday })
        rig.desk("rae").walked([biscuit, biscuit, .random()])
        await rig.desk("rae").settled()
        await rig.refresh()
        #expect(rig.shelf("mike").pets.first { $0.id == biscuit }?.walkedToday == true)
        #expect(rig.shelf("mike").pets.first { $0.id == tom }?.walkedToday == false)
        await rig.advance(86_400)
        await rig.refresh()
        #expect(rig.shelf("mike").pets.allSatisfy { !$0.walkedToday } && rig.shelf("rae").pets.allSatisfy { !$0.walkedToday })
        // A removed pet's walk isn't said.
        rig.desk("rae").removePet(tom)
        rig.desk("rae").walked([tom])
        await rig.desk("rae").settled()
        #expect(await rig.walkLine("rae", tom) == .dayFlag(day: rig.today, flag: false))
    }

    /// With the house off on a device: no plants, no pets, no cover rows, nothing written.
    @Test func aPhoneWithThePartOffShowsAndWritesNothing() async throws {
        let rig = try await Rig(["rae", "mike"])
        let biscuit = try #require(await rig.addPet("mike", "Biscuit"))
        _ = try await rig.plant("mike")
        // Rae holds the pet and the plant before switching the house off: they stay held, and aren't shown.
        await rig.refresh()
        #expect(rig.shelf("rae").pets.count == 1 && rig.shelf("rae").plants.count == 1)
        try await rig.setHouse("rae", on: false)
        await rig.refresh()
        let off = rig.shelf("rae")
        #expect(off.isIn && !off.isOn && !off.mayWrite && off.pets.isEmpty && off.plants.isEmpty)
        #expect(rig.desk("rae").addPet(.fresh(.dog, name: "Rex")) == nil)
        let before = await rig.rows("rae", .walkLine)
        rig.desk("rae").walked([biscuit])
        rig.desk("rae").removePet(biscuit)
        await rig.desk("rae").settled()
        let at = rig.now
        let written = try await rig.house.phone("rae").session.edit { replica in
            try replica.addPet(.fresh(.dog, name: "Rex"), item: .random(), now: at) + replica.coverWalkLines(day: 1)
        }
        let lines = await rig.rows("rae", .walkLine), pets = await rig.rows("rae", .pet)
        #expect(written == 0 && lines == before && pets.values.allSatisfy { $0.header.state == .live })
    }

    /// At most 64 pet rows are read, by item: a pet past them is kept and not shown.
    @Test func atMostSixtyFourPetRowsAreRead() async throws {
        let rig = try await Rig(["rae", "mike"])
        let at = rig.now, shown = Sample.item(0xFE), past = Sample.item(0xFF)
        let pet = try #require(HouseholdPetBody(.fresh(.dog, name: "Rex")).encoded())
        try await rig.house.phone("rae").session.edit { replica in
            for index in 0 ..< HouseholdBounds.maxPetRowsRead - 1 {
                try replica.putJoint(.pet, item: Sample.item(UInt8(index + 1)), body: Data(#"{"v":1}"#.utf8), now: at)
            }
            try replica.putJoint(.pet, item: shown, body: pet, now: at)
            try replica.putJoint(.pet, item: past, body: pet, now: at)
        }
        await rig.settle("rae")
        #expect(rig.shelf("rae").pets.map(\.id) == [shown], "the 64th row is read, the 65th isn't")
    }
}
