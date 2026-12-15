import Foundation
import Testing
@testable import FernletHousehold

/// A household with a house desk and a pets desk on each phone (household step 4b), its days counted in UTC.
@MainActor
final class HouseholdPetsRig {
    let house = SimHouse()
    private(set) var houses: [String: HouseholdHouseDesk] = [:]
    private(set) var desks: [String: HouseholdPetsDesk] = [:]
    private(set) var now = Date(timeIntervalSince1970: 1_800_000_000)
    let labels: [String]

    init(_ labels: [String]) async throws {
        self.labels = labels
        try await house.foundHousehold(labels)
        for label in labels { await open(label) }
    }

    func open(_ label: String) async {
        let session = await house.phone(label).session
        let clock: @MainActor () -> Date = { [weak self] in self?.now ?? .distantPast }
        houses[label] = HouseholdHouseDesk(session: session, now: clock)
        desks[label] = HouseholdPetsDesk(session: session, now: clock, calendar: HouseholdPetsSample.calendar)
        await houses[label]?.settled()
        await desks[label]?.settled()
    }

    func desk(_ label: String) -> HouseholdPetsDesk {
        guard let desk = desks[label] else { preconditionFailure("no desk \(label)") }
        return desk
    }

    func shelf(_ label: String) -> HouseholdPetsShelf { desk(label).shelf }

    /// Today's day number on the rig's clock.
    var today: UInt32 { HouseholdDay.number(of: now, calendar: HouseholdPetsSample.calendar) }

    /// Puts a plant into the room from one phone, and returns its item.
    func plant(_ label: String, _ thing: HouseholdHouseThing = .basil, col: Int = 1) async throws -> HouseholdItemID {
        let id = HouseholdItemID.random()
        let room = try #require(houses[label]).shelf.room
        let to = try #require(room.adding(thing, at: HouseholdHouseSample.spot(col, 1), id: id))
        houses[label]?.apply(from: room, to: to)
        await houses[label]?.settled()
        await settle(label)
        return id
    }

    /// Takes a thing out of the room from one phone.
    func takeOut(_ label: String, _ id: HouseholdItemID) async throws {
        let room = try #require(houses[label]).shelf.room
        houses[label]?.apply(from: room, to: room.removing(id))
        await houses[label]?.settled()
        await settle(label)
    }

    func water(_ label: String, _ plant: HouseholdItemID) async {
        desk(label).water(plant)
        await desk(label).settled()
    }

    func addPet(_ label: String, _ name: String, _ kind: HouseholdPetKind = .dog) async -> HouseholdItemID? {
        let item = desk(label).addPet(.fresh(kind, name: name))
        await desk(label).settled()
        return item
    }

    func settle(_ label: String) async {
        desk(label).householdChanged()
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
                houses[label]?.householdChanged()
                await houses[label]?.settled()
                await settle(label)
            }
        }
    }

    /// Every row of a kind a phone holds, removed ones too, by name.
    func rows(_ label: String, _ kind: HouseholdKnownKind) async -> [String: HouseholdLastingRow] {
        await house.phone(label).replica.rows.filter { $0.value.header.kind == HouseholdRowKind(kind) }
    }

    /// A phone's walk-line row of a pet.
    func walkLine(_ label: String, _ pet: HouseholdItemID) async -> HouseholdStamp? {
        await rows(label, .walkLine).values.first { $0.header.item == pet }?.header.stamp
    }

    func setHouse(_ label: String, on: Bool) async throws {
        try await house.phone(label).session.edit { $0.setPart(.house, on: on) }
        await settle(label)
    }
}

/// The plain values the plants-and-pets tests share.
nonisolated enum HouseholdPetsSample {
    /// A Gregorian calendar in UTC, so a day is the same on every machine that runs the tests.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()

    /// The item of every byte `byte`.
    static func item(_ byte: UInt8) -> HouseholdItemID { HouseholdItemID(unchecked: Data(repeating: byte, count: 16)) }
}
