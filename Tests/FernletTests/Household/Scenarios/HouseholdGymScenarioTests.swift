import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// The home gym between people (step 3d): one row for each thing, the last change to a thing stands, and a save writes only what
/// its person changed.
@MainActor
@Suite struct HouseholdGymScenarioTests {
    private typealias Gym = HouseholdUnitGymTests

    /// A household with a desk on each phone.
    @MainActor
    private final class House {
        let house = SimHouse()
        private(set) var desks: [String: HouseholdGymDesk] = [:]
        private(set) var now = Date(timeIntervalSince1970: 1_800_000_000)
        let labels: [String]

        init(_ labels: [String]) async throws {
            self.labels = labels
            try await house.foundHousehold(labels)
            for label in labels { await open(label) }
        }

        func open(_ label: String) async {
            let desk = HouseholdGymDesk(session: await house.phone(label).session, now: { [weak self] in self?.now ?? .distantPast })
            desks[label] = desk
            await desk.settled()
        }

        func desk(_ label: String) -> HouseholdGymDesk {
            guard let desk = desks[label] else { preconditionFailure("no desk \(label)") }
            return desk
        }

        func list(_ label: String) -> HouseholdGymList { desk(label).shelf.list }

        /// One person's save: from what they see to what `change` makes of it.
        func save(_ label: String, _ change: (inout HouseholdGymList) -> Void) async {
            let from = list(label)
            var to = from
            change(&to)
            desk(label).apply(from: from, to: to)
            await desk(label).settled()
        }

        func advance(_ seconds: TimeInterval) async {
            now += seconds
            await house.advance(seconds)
        }

        func refresh(_ only: [String]? = nil, rounds: Int = 2) async {
            for _ in 0 ..< rounds {
                for label in only ?? labels {
                    await house.refresh([label])
                    desks[label]?.householdChanged()
                    await desks[label]?.settled()
                }
            }
        }

        /// How many gym rows a phone holds, removed ones too.
        func rows(_ label: String) async -> Int {
            await house.phone(label).replica.rows.values.filter { $0.header.kind == HouseholdRowKind(.gymItem) }.count
        }
    }

    @Test func eachThingIsItsOwnAndTheSameThingTwiceIsOnce() async throws {
        let house = try await House(["rae", "mike"])
        #expect(house.desk("rae").shelf.isOn && house.desk("rae").shelf.isReady && house.desk("rae").shelf.mayWrite)
        // At once, neither having seen the other's: a bench, a mat, and the same 25s.
        await house.save("rae") { $0.gear.insert("weightBench"); $0.dumbbells.insert(Gym.lb(25)) }
        await house.save("mike") { $0.gear.insert("yogaMat"); $0.dumbbells.insert(Gym.lb(25)) }
        #expect(house.desk("rae").shelf.waiting == 2)
        await house.refresh()
        let both = Gym.list([.weightBench, .yogaMat], dumbbells: [Gym.lb(25)])
        #expect(house.list("rae") == both && house.list("mike") == both)
        #expect(await house.rows("rae") == 3)
        #expect(house.desk("rae").shelf.waiting == 0)
        await expectSame(house.house, ["rae", "mike"])
    }

    @Test func theLastChangeToAThingStandsForEveryone() async throws {
        let house = try await House(["rae", "mike"])
        await house.save("rae") { $0.gear.insert("weightBench"); $0.bar = Gym.lb(45); $0.plates = [Gym.lb(5): 1] }
        await house.refresh()
        // Mike ticks it off; a minute later Rae, who hasn't heard, changes the bar only. Her save says nothing about the bench.
        await house.save("mike") { $0.gear.remove("weightBench"); $0.plates[Gym.lb(5)] = 2 }
        await house.advance(60)
        await house.save("rae") { $0.bar = Gym.kg(20) }
        await house.refresh()
        let now = Gym.list(bar: Gym.kg(20), plates: [Gym.lb(5): 2])
        #expect(house.list("rae") == now && house.list("mike") == now)
        // Put back on later, it is there again, and it is the same row.
        await house.advance(60)
        await house.save("mike") { $0.gear.insert("weightBench") }
        await house.refresh()
        #expect(house.list("rae").equipment == [.weightBench])
        #expect(await house.rows("rae") == 3)
    }

    /// A save that changes nothing, and one that says what the rows say already, write nothing.
    @Test func nothingIsWrittenWhereTheRowSaysItAlready() async throws {
        let house = try await House(["rae", "mike"])
        await house.save("rae") { $0.gear.insert("sled"); $0.plates = [Gym.lb(10): 2]; $0.bar = Gym.lb(45) }
        await house.refresh()
        let before = await house.house.phone("mike").replica.rows
        var sent = 0
        house.desk("mike").onCarriedOut = { sent += 1 }
        house.desk("mike").apply(from: HouseholdGymList(), to: house.list("mike"))
        house.desk("mike").apply(from: house.list("mike"), to: house.list("mike"))
        house.desk("mike").add(Gym.list([.sled], bar: Gym.kg(20)))
        await house.desk("mike").settled()
        #expect(sent == 0)
        let after = await house.house.phone("mike").replica.rows
        #expect(after == before)
        house.desk("mike").add(Gym.list([.sled, .yogaMat], bar: Gym.kg(20)))
        await house.desk("mike").settled()
        #expect(sent == 1 && house.list("mike") == Gym.list([.sled, .yogaMat], bar: Gym.lb(45), plates: [Gym.lb(10): 2]))
    }

    /// Rows anybody could write: another thing's, out of bounds, or no body at all. None of them is a thing.
    @Test func foreignRowsAreLeftOut() async throws {
        let house = try await House(["rae", "mike"])
        await house.save("mike") { $0.gear.insert("sled") }
        let bench = HouseholdGymThing.gear("weightBench")
        try await house.house.putJoint("mike", .gymItem, .random(), #"{"thing":"gear:weightBench"}"#)
        try await house.house.putJoint("mike", .gymItem, bench.item, #"{"thing":"gear:yogaMat"}"#)
        try await house.house.putJoint("mike", .gymItem, HouseholdGymThing.bar.item, #"{"thing":"bar","unit":"lb","hundredths":900000}"#)
        try await house.house.putJoint("mike", .gymItem, .random(), "not a body")
        await house.refresh()
        #expect(house.list("rae") == Gym.list([.sled]) && !house.desk("rae").shelf.hasNewerRows)
        // Rae's own bench takes the broken row's place.
        await house.advance(60)
        await house.save("rae") { $0.gear.insert("weightBench") }
        await house.refresh()
        #expect(house.list("mike").equipment == [.sled, .weightBench])
    }

    /// A newer Fernlet's row is kept and said, not shown, and never written over.
    @Test func aNewerFernletsRowIsKept() async throws {
        let house = try await House(["rae", "mike"])
        let mike = await house.house.phone("mike"), bench = HouseholdGymThing.gear("weightBench")
        let replica = await mike.replica, at = await house.house.now
        var clock = HouseholdClock()
        let header = HouseholdRowHeader(format: HouseholdFormat.body + 1, minReader: HouseholdFormat.reader, household: replica.household,
                                        kind: HouseholdRowKind(.gymItem), item: bench.item, stamp: clock.tick(now: at), state: .live)
        let row = try HouseholdJointRow(header: header, body: Data(#"{"thing":"gear:weightBench","stand":true}"#.utf8))
        let name = replica.namer.name(for: .joint(row))
        try await house.house.plant(HouseholdLastingRow.joint(row).bytes, named: name, on: mike.member, key: try #require(replica.writeKey),
                                    household: replica.household)
        await house.refresh()
        #expect(house.desk("rae").shelf.hasNewerRows && house.list("rae").isEmpty)
        await house.advance(60)
        await house.save("rae") { $0.gear.formUnion(["weightBench", "yogaMat"]) }
        #expect(house.list("rae") == Gym.list([.yogaMat]), "what could be written was")
        #expect(await house.house.phone("rae").replica.rows[name]?.bytes == HouseholdLastingRow.joint(row).bytes)
    }

    /// Switched off on one phone, nothing is read or written there; on again, it isn't believed whole until a refresh finished.
    @Test func aPhoneWithThePartOffReadsAndWritesNothing() async throws {
        let house = try await House(["rae", "mike"])
        await house.save("mike") { $0.gear.insert("sled") }
        await house.refresh()
        try await house.house.phone("rae").session.edit { $0.setPart(.homeGym, on: false) }
        await house.refresh(["rae"])
        let off = house.desk("rae").shelf
        #expect(off.isIn && !off.isOn && !off.mayWrite && off.list.isEmpty)
        await house.save("mike") { $0.gear.insert("yogaMat") }
        await house.refresh()
        try await house.house.phone("rae").session.edit { $0.setPart(.homeGym, on: true) }
        house.desk("rae").householdChanged()
        await house.desk("rae").settled()
        #expect(house.desk("rae").shelf.isOn && !house.desk("rae").shelf.isWhole)
        #expect(house.list("rae") == Gym.list([.sled]), "what was here before it was switched off")
        await house.refresh()
        #expect(house.desk("rae").shelf.isWhole && house.list("rae").equipment == [.sled, .yogaMat])
    }

    /// A device whose store began again with its old keys holds its own row after the first part of a reading: the list isn't
    /// believed before the whole of it. One that is only back after a while knew the list before.
    @Test func aListReadInPartIsNotBelieved() async throws {
        let house = try await House(["rae", "mike"])
        await house.save("mike") { $0.gear.insert("sled") }
        await house.refresh()
        var replica = await house.house.phone("rae").replica
        try #require(replica.hasOwnDeviceRow && HouseholdGymShelf(replica, mayEdit: true).isReady)
        replica.ownShelfIsStale = true
        replica.needsEverything = true
        #expect(!HouseholdGymShelf(replica, mayEdit: true).isReady)
        replica.needsEverything = false
        #expect(HouseholdGymShelf(replica, mayEdit: true).isReady)
    }

    /// A new device of Rae's that was handed the roster alone has the list once it has read her shelf.
    @Test func aDeviceHandedTheRosterAloneReadsTheList() async throws {
        let house = try await House(["rae", "mike"])
        await house.save("rae") { $0.gear.insert("sled") }
        await house.refresh()
        try await house.house.join("pad", host: "rae", as: await house.house.phone("rae").member, handingOver: .rosterOnly)
        let kept = await house.house.phone("pad").replica
        #expect(HouseholdGymShelf(kept, mayEdit: true).list.isEmpty)
        await house.open("pad")
        await house.refresh(["rae", "mike", "pad"])
        #expect(house.desk("pad").shelf.isReady && house.desk("pad").shelf.isWhole && house.list("pad").equipment == [.sled])
    }

    @Test func leavingIsSaidAndHowItHappened() async throws {
        let house = try await House(["rae", "mike", "ana"])
        await house.save("rae") { $0.gear.insert("sled") }
        await house.refresh()
        try await house.house.leave("rae")
        try await house.house.phone("mike").session.takeOut(await house.house.phone("ana").member, now: await house.house.now)
        await house.refresh()
        #expect(house.desk("rae").shelf.ending == .left && !house.desk("rae").shelf.isOn && house.list("rae").isEmpty)
        #expect(house.desk("ana").shelf.ending == .takenOut && house.list("ana").isEmpty)
        #expect(house.desk("mike").shelf.ending == nil && house.list("mike") == Gym.list([.sled]), "it stays with the household")
        // Nothing is written from outside.
        house.desk("rae").apply(from: HouseholdGymList(), to: Gym.list([.yogaMat]))
        await house.desk("rae").settled()
        await house.refresh()
        #expect(house.list("mike") == Gym.list([.sled]))
    }
}
