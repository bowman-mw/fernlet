// HouseholdHouseRows.swift
// FernletHousehold
//
// The house's rows in a replica (household step 4a): reading them into one room, and writing what a person moved. The one place
// that writes them. A move goes straight into the replica, offline too, and up with the person's other edits.

import Foundation

/// The household's house, as this device reads it. READ ONLY: whatever changes goes through `HouseholdHouseDesk`.
public nonisolated struct HouseholdHouseShelf: Equatable, Sendable {
    /// How this device stopped taking part.
    public enum Ending: Equatable, Sendable {
        /// The person left, here or on another device of theirs.
        case left
        /// This device was taken out, or the household is gone.
        case takenOut
    }

    /// Whether the rows were read: before that, nothing here says anything.
    public internal(set) var isRead = false
    /// Whether this device takes part in the household now.
    public internal(set) var isIn = false
    /// How it stopped, where it did.
    public internal(set) var ending: Ending?
    /// Whether the house is on for this device. Off: no room, and nothing is written from here.
    public internal(set) var isOn = false
    /// Whether this device has read what the household's room holds. Before that an empty room is not known to be empty.
    public internal(set) var isReady = false
    /// Whether nothing waits to be read from the start: after the part was switched on again, what changed meanwhile is here.
    public internal(set) var isWhole = false
    /// Whether anything may be written now.
    public internal(set) var mayWrite = false
    /// The room, laid out the same on every device.
    public internal(set) var room = HouseholdHouseRoom()
    /// Whether a newer Fernlet wrote something in it: kept, not drawn here, and never written over.
    public internal(set) var hasNewerRows = false
    /// How many changes made on this device are not in iCloud yet.
    public internal(set) var waiting = 0

    /// Nothing read.
    public init() {}

    /// Reads the room out of `replica`. What is in a joint row is anybody's choice: call it off the main actor.
    init(_ replica: HouseholdReplica, mayEdit: Bool) {
        isRead = true
        isIn = replica.status.isIn
        ending = Self.ending(replica.status)
        isOn = isIn && replica.isOn(HouseholdRowKind(.houseItem))
        let shelf = replica.shelves[replica.me]
        // As the home gym's: a device whose store began again with its old keys knows the room only after the whole of a reading.
        isReady = replica.roster.view.isCurrent(device: replica.device.signing, of: replica.me)
            && (shelf == nil || !replica.ownShelfIsStale || (replica.hasOwnDeviceRow && !replica.needsEverything))
        isWhole = shelf == nil || !replica.needsEverything
        guard isOn else { return }
        mayWrite = mayEdit
        read(replica)
    }

    private static func ending(_ status: HouseholdStatus) -> Ending? {
        switch status {
        case .active, .ownShelfGone, .suspended, .askingToLeave: nil
        case .leaving, .left: .left
        case .takenOut: .takenOut
        }
    }

    private mutating func read(_ replica: HouseholdReplica) {
        var wanted: [HouseholdHousePiece] = []
        let rows = replica.liveHouseRows(counting: &waiting)
        // R2: bounded by maxHouseRowsRead.
        for row in rows.prefix(HouseholdBounds.maxHouseRowsRead) {
            switch Self.reading(row) {
            case .piece(let thing, let spot): wanted.append(HouseholdHousePiece(id: row.header.item, thing: thing, spot: spot))
            case .newer: hasNewerRows = true
            case .none: continue
            }
        }
        room = HouseholdHouseRoom(arranging: wanted)
    }

    /// What a live row says: a newer Fernlet's row whatever its body.
    static func reading(_ row: HouseholdLastingRow) -> HouseholdHouseItemBody.Reading {
        guard row.header.isReadable, !HouseholdReplica.isFromANewerFernlet(row) else { return .newer }
        return HouseholdHouseItemBody(decoding: row.body)?.reading ?? .none
    }
}

extension HouseholdReplica {
    /// The live house rows, ordered by stamp, then item, so that every device lays them out alike. `waiting` grows by every house
    /// row of this device's not in iCloud yet, removed ones too.
    func liveHouseRows(counting waiting: inout Int) -> [HouseholdLastingRow] {
        let kind = HouseholdRowKind(.houseItem)
        var live: [HouseholdLastingRow] = []
        // R2: bounded by the rows one phone holds.
        for (name, row) in rows where row.header.kind == kind {
            if pendingOwn.contains(name) { waiting += 1 }
            if row.header.state == .live { live.append(row) }
        }
        // By item alone: a move gives a row a new stamp, and it must not change which thing keeps a spot or which are drawn.
        return live.sorted { $0.header.item < $1.header.item }
    }

    /// Writes what differs between two rooms, and only that: a thing somebody else moved meanwhile and this person didn't is not
    /// touched, and neither is one whose row says it already, or a newer Fernlet's. A thing new to the room is not put in while the
    /// room's rows already hold ``HouseholdBounds/maxHouseThings`` things. A plant taken out takes its drink rows (step 4b) with it.
    /// With the house off on this device nothing is written.
    /// Returns how many rows were written.
    mutating func changeHouse(from: HouseholdHouseRoom, to: HouseholdHouseRoom, now: Date) throws(HouseholdEditError) -> Int {
        guard isOn(HouseholdRowKind(.houseItem)) else { return 0 }
        let changes = HouseholdHouseRoom.changes(from: from, to: to)
        var written = 0, gone = Set<HouseholdItemID>()
        // R2: bounded by the things of one room.
        for item in changes.removed where houseRow(item)?.header.state == .live {
            try removeJoint(.houseItem, item: item, now: now)
            gone.insert(item)
            written += 1
        }
        // A plant taken out of the room takes its drinks with it (step 4b), in the same save.
        written += try removeDrinks(ofPlants: gone, now: now)
        var ignored = 0
        var things = liveHouseRows(counting: &ignored).filter { HouseholdHouseShelf.reading($0) != .none }.count
        // R2: bounded by the things of one room.
        for piece in changes.put {
            let isNew = houseRow(piece.id)?.header.state != .live
            guard !isNew || things < HouseholdBounds.maxHouseThings else { continue }
            if try putHouse(piece, now: now) {
                written += 1
                if isNew { things += 1 }
            }
        }
        return written
    }

    private func houseRow(_ item: HouseholdItemID) -> HouseholdLastingRow? {
        rows[namer.name(kind: HouseholdRowKind(.houseItem), author: nil, item: item)]
    }

    private mutating func putHouse(_ piece: HouseholdHousePiece, now: Date) throws(HouseholdEditError) -> Bool {
        var body = HouseholdHouseItemBody(piece.thing, at: piece.spot)
        if let row = houseRow(piece.id), row.header.state == .live {
            switch HouseholdHouseShelf.reading(row) {
            // Somebody's newer Fernlet wrote it: it stays as it is, and the page says why.
            case .newer: return false
            case .piece(let thing, let spot):
                guard thing == piece.thing, let held = HouseholdHouseItemBody(decoding: row.body) else { break }
                guard spot != piece.spot else { return false }
                body = held
                body.place(at: piece.spot)
            case .none: break
            }
        }
        guard let bytes = body.encoded() else { throw .tooLarge }
        try putJoint(.houseItem, item: piece.id, body: bytes, now: now)
        return true
    }
}
