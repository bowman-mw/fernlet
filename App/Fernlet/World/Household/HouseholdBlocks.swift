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
// household's session holds back from). ``changes(zone:zoneHasRead:unblocked:here:replica:)`` brings the replica in
// line with the first two, and says which of this device's own blocks the zone does not hold yet.
//
// The zone as this device holds it is filled from iCloud, and, between two devices of the same person that meet, in
// person (spec section 20: `HouseholdTodayMessage.blocks`). Where the two disagree, a block wins: somebody stays
// blocked while any of the person's devices blocks them in Friends & Blocks. Without iCloud the zone is never read
// to the end, so an unblock is taken from its own row: one that says "removed", newer than the block.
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

    /// The people the blocks zone's removals name: whom the person unblocked, on this device or another.
    static func unblocked(in rows: [HouseholdDrawerRow]) -> Set<HouseholdMemberID> {
        Set(rows.compactMap { row in row.state == .removed ? HouseholdMemberID(row.item.bytes) : nil })
    }

    /// What to change so the replica says what the zone and this device say.
    ///
    /// - Parameters:
    ///   - zone: Whom the blocks zone names.
    ///   - zoneHasRead: Whether the zone was read to the end this time. Until it has, nobody is unblocked
    ///     for being missing from it.
    ///   - unblocked: Whom the zone, as held here, holds a removal of: they are unblocked whether or not it was read
    ///     to the end, for that row is newer than the block it took the place of.
    ///   - here: Whom this device's Friends & Blocks blocks.
    ///   - replica: Whom the replica holds back from now.
    /// - Returns: Whom to block and unblock in the replica, and which of this device's own blocks to put in the
    ///   zone.
    static func changes(zone: Set<HouseholdMemberID>, zoneHasRead: Bool, unblocked: Set<HouseholdMemberID> = [],
                        here: Set<HouseholdMemberID>, replica: Set<HouseholdMemberID>) -> HouseholdBlockChanges {
        let wanted = zone.union(here)
        let letGo = zoneHasRead ? replica : replica.intersection(unblocked)
        return HouseholdBlockChanges(block: wanted.subtracting(replica), unblock: letGo.subtracting(wanted),
                                     keep: here.subtracting(zone))
    }
}

/// Whom the blocks zone, as one device holds it, says the person blocked and unblocked.
nonisolated struct HouseholdHeldBlocks: Equatable, Sendable {
    /// Whom its live rows name.
    var blocked: Set<HouseholdMemberID> = []
    /// Whom its removals name.
    var unblocked: Set<HouseholdMemberID> = []
}

/// What ``HouseholdBlocks/changes(zone:zoneHasRead:unblocked:here:replica:)`` asks for.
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
