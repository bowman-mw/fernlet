// HouseholdGymRows.swift
// FernletHousehold
//
// The home gym's rows in a replica (household step 3d): reading them into one list, and writing what a person changed. The one
// place that writes them. An edit goes straight into the replica, offline too, and up with the person's other edits.

import Foundation

/// The home gym, as this device reads it. READ ONLY: whatever changes goes through `HouseholdGymDesk`.
public nonisolated struct HouseholdGymShelf: Equatable, Sendable {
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
    /// Whether the home gym is on for this device. Off: no list, and nothing is written from here.
    public internal(set) var isOn = false
    /// Whether this device has read what the household's list is. Before that an empty list is not known to be empty.
    public internal(set) var isReady = false
    /// Whether nothing waits to be read from the start: after the part was switched on again, what changed meanwhile is here.
    public internal(set) var isWhole = false
    /// Whether anything may be written now.
    public internal(set) var mayWrite = false
    /// The list.
    public internal(set) var list = HouseholdGymList()
    /// Whether a newer Fernlet wrote something on it: kept, not shown here, and never written over.
    public internal(set) var hasNewerRows = false
    /// How many changes made on this device are not in iCloud yet.
    public internal(set) var waiting = 0

    /// Nothing read.
    public init() {}

    /// Reads the list out of `replica`. What is in a joint row is anybody's choice: call it off the main actor.
    init(_ replica: HouseholdReplica, mayEdit: Bool) {
        isRead = true
        isIn = replica.status.isIn
        ending = Self.ending(replica.status)
        isOn = isIn && replica.isOn(HouseholdRowKind(.gymItem))
        let shelf = replica.shelves[replica.me]
        // A device back after a while knew the list before. One whose store began again with its old keys holds its own row after the
        // first part of a reading, and knows the list only after the whole of it.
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
        var entries: [HouseholdGymThing: HouseholdGymEntry] = [:]
        let kind = HouseholdRowKind(.gymItem)
        // R2: bounded by the rows one phone holds.
        for (name, row) in replica.rows where row.header.kind == kind {
            if replica.pendingOwn.contains(name) { waiting += 1 }
            guard row.header.state == .live else { continue }
            guard row.header.isReadable, !HouseholdReplica.isFromANewerFernlet(row) else {
                hasNewerRows = true
                continue
            }
            guard let body = HouseholdGymBody(decoding: row.body, item: row.header.item) else { continue }
            entries[body.thing] = body.entry
        }
        list = HouseholdGymList(entries: entries).bounded()
    }
}

extension HouseholdReplica {
    /// Writes what differs between two lists, and only that: a thing somebody else changed meanwhile and this person didn't is not
    /// touched, and neither is one whose row says it already. Returns how many rows were written.
    mutating func changeGym(from: HouseholdGymList, to: HouseholdGymList, now: Date) throws(HouseholdEditError) -> Int {
        let changes = HouseholdGymList.changes(from: from, to: to), entries = to.entries
        var written = 0
        // R2: both bounded by the things of one list.
        for thing in changes.added + changes.changed {
            if let entry = entries[thing], try putGym(thing, entry, now: now) { written += 1 }
        }
        for thing in changes.removed where gymRow(thing)?.header.state == .live {
            try removeJoint(.gymItem, item: thing.item, now: now)
            written += 1
        }
        return written
    }

    private func gymRow(_ thing: HouseholdGymThing) -> HouseholdLastingRow? {
        rows[namer.name(kind: HouseholdRowKind(.gymItem), author: nil, item: thing.item)]
    }

    private mutating func putGym(_ thing: HouseholdGymThing, _ entry: HouseholdGymEntry, now: Date) throws(HouseholdEditError) -> Bool {
        var body = HouseholdGymBody(thing, entry)
        if let row = gymRow(thing), row.header.state == .live {
            // Somebody's newer Fernlet wrote it: it stays as it is, and the page says why.
            guard !Self.isFromANewerFernlet(row) else { return false }
            if let held = HouseholdGymBody(decoding: row.body, item: thing.item) {
                guard held.entry != entry else { return false }
                body = held
                body.entry = entry
            }
        }
        guard let bytes = body.encoded() else { throw .tooLarge }
        try putJoint(.gymItem, item: thing.item, body: bytes, now: now)
        return true
    }
}
