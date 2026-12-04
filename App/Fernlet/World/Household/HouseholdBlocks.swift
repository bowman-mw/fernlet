// HouseholdBlocks.swift
// Fernlet
//
// Who this person blocked, as the household keeps it (household step 2c; 2b's hand-over, "Blocking"): by
// person, never by device, so a block holds on every device of the blocked person and is carried to every
// device of the person who blocked, through their own `hb-` zone (`HouseholdDrawerSession` over `.blocks`,
// made again while their shelf exists). Nothing of it goes to the household; the blocked person is not told.
//
// Three sources say who is blocked: the blocks zone (what any of the person's devices blocked), this device's
// Friends & Blocks (a friend's or a housemate's key blocked or reported here), and the replica (what the
// household's session holds back from). ``changes(zone:zoneHasRead:here:replica:)`` brings the replica in line
// with the first two, and says which of this device's own blocks the zone does not hold yet.
//
// A block's row: item = the blocked person's member id, empty body (the first step that writes it, 2c).

import FernletHousehold
import Foundation

/// The household's blocks by person.
nonisolated enum HouseholdBlocks {
    /// The item a block of `member` is written under in the blocks zone: their member id.
    static func item(_ member: HouseholdMemberID) -> HouseholdItemID {
        HouseholdItemID(unchecked: member.bytes)
    }

    /// The people the blocks zone's live rows name.
    static func members(in rows: [HouseholdDrawerRow]) -> Set<HouseholdMemberID> {
        Set(rows.compactMap { row in row.state == .live ? HouseholdMemberID(row.item.bytes) : nil })
    }

    /// What to change so the replica says what the zone and this device say.
    ///
    /// - Parameters:
    ///   - zone: Whom the blocks zone names.
    ///   - zoneHasRead: Whether the zone was read to the end this time. Until it has, nobody is unblocked
    ///     for being missing from it.
    ///   - here: Whom this device's Friends & Blocks blocks.
    ///   - replica: Whom the replica holds back from now.
    /// - Returns: Whom to block and unblock in the replica, and which of this device's own blocks to put in the
    ///   zone.
    static func changes(zone: Set<HouseholdMemberID>, zoneHasRead: Bool, here: Set<HouseholdMemberID>,
                        replica: Set<HouseholdMemberID>) -> HouseholdBlockChanges {
        let wanted = zone.union(here)
        return HouseholdBlockChanges(block: wanted.subtracting(replica),
                                     unblock: zoneHasRead ? replica.subtracting(wanted) : [],
                                     keep: here.subtracting(zone))
    }
}

/// What ``HouseholdBlocks/changes(zone:zoneHasRead:here:replica:)`` asks for.
nonisolated struct HouseholdBlockChanges: Equatable, Sendable {
    /// People to block in the replica.
    var block: Set<HouseholdMemberID> = []
    /// People to unblock in the replica.
    var unblock: Set<HouseholdMemberID> = []
    /// People this device blocked that the blocks zone does not hold yet: put there.
    var keep: Set<HouseholdMemberID> = []

    /// Whether nothing is to change.
    var isEmpty: Bool { block.isEmpty && unblock.isEmpty && keep.isEmpty }
}
