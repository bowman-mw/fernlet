import Foundation
@testable import FernletHousehold

/// A household with a house desk on each phone (household step 4a), and the plain values the house tests share.
@MainActor
final class HouseholdHouseRig {
    let house = SimHouse()
    private(set) var desks: [String: HouseholdHouseDesk] = [:]
    private(set) var now = Date(timeIntervalSince1970: 1_800_000_000)
    let labels: [String]

    init(_ labels: [String]) async throws {
        self.labels = labels
        try await house.foundHousehold(labels)
        for label in labels { await open(label) }
    }

    func open(_ label: String) async {
        let desk = HouseholdHouseDesk(session: await house.phone(label).session, now: { [weak self] in self?.now ?? .distantPast })
        desks[label] = desk
        await desk.settled()
    }

    func desk(_ label: String) -> HouseholdHouseDesk {
        guard let desk = desks[label] else { preconditionFailure("no desk \(label)") }
        return desk
    }

    func room(_ label: String) -> HouseholdHouseRoom { desk(label).shelf.room }

    /// One person's visit to Decorate: from the room they see to what `change` makes of it.
    func save(_ label: String, _ change: (inout HouseholdHouseRoom) -> Void) async {
        let from = room(label)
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

    /// Every house row a phone holds, removed ones too, by name.
    func rows(_ label: String) async -> [String: HouseholdLastingRow] {
        await house.phone(label).replica.rows.filter { $0.value.header.kind == HouseholdRowKind(.houseItem) }
    }
}

/// The plain values the house tests share: spots, pieces and rooms.
nonisolated enum HouseholdHouseSample {
    static func spot(_ col: Int, _ row: Int) -> HouseholdHouseSpot {
        guard let spot = HouseholdHouseSpot(col: col, row: row) else { preconditionFailure("no spot \(col), \(row)") }
        return spot
    }

    static func piece(_ thing: HouseholdHouseThing, _ col: Int, _ row: Int, id: HouseholdItemID = .random()) -> HouseholdHousePiece {
        HouseholdHousePiece(id: id, thing: thing, spot: spot(col, row))
    }

    /// An item whose first byte is `first` and whose second is `second`: items sort by their bytes, so tests can say which comes first.
    static func item(_ first: UInt8, _ second: Int = 0) -> HouseholdItemID {
        HouseholdItemID(unchecked: Data([first, UInt8(second / 256), UInt8(second % 256)] + [UInt8](repeating: 0, count: 13)))
    }

    /// The item that sorts after every other.
    static let last = HouseholdItemID(unchecked: Data(repeating: 0xFF, count: 16))

    /// `room` with a new `thing` on a spot, or the room as it was.
    static func adding(_ thing: HouseholdHouseThing, _ col: Int, _ row: Int, to room: HouseholdHouseRoom) -> HouseholdHouseRoom {
        room.adding(thing, at: spot(col, row), id: .random()) ?? room
    }

    /// Every floor spot, the back first.
    static let floor = HouseholdHouseSpot.all.filter { !$0.isWall }

    /// A room of `count` benches on the floor, from the back.
    static func benches(_ count: Int) -> HouseholdHouseRoom {
        HouseholdHouseRoom(arranging: floor.prefix(count).map { HouseholdHousePiece(id: .random(), thing: .bench, spot: $0) })
    }
}
