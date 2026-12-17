// HouseholdDrawer+InPerson.swift
// FernletHousehold
//
// The one thing of a drawer that passes in person (spec section 20): whom the person blocked, between two devices of
// their own that meet, so that a block holds on both without iCloud. Only rows of the blocks zone, only of the kind
// `block`, only of this person in this household; every other row stays where it is. A row taken this way is merged
// by the zone's own rule (the newest stamp wins, removals included) and goes up to the zone with the next write, unless
// the zone holds it already.

import FernletDomainModel
import Foundation

extension HouseholdDrawer {
    /// Whether a row is one this drawer hands to, and takes from, another device of the person's own.
    private func passesInPerson(_ row: HouseholdDrawerRow, now: Date) -> Bool {
        zone == .blocks && row.zone == .blocks && row.kind.known == .block && row.household == sealer.household
            && row.member == sealer.member && !row.isFromANewerFernlet && row.body.isEmpty && !row.stamp.isHeld(at: now)
    }

    /// The rows of whom the person blocked and unblocked, newest first, for another device of theirs. Empty for the drawer.
    public func inPersonBlockRows(now: Date) -> [Data] {
        guard zone == .blocks else { return [] }
        let passing = rows.values.filter { passesInPerson($0, now: now) }.sorted { $1.stamp < $0.stamp }
        return passing.prefix(HouseholdBounds.maxRosterStatements).map(\.bytes)
    }

    /// Takes in what another device of the person's own handed over in person. Returns how many rows were taken as the best
    /// copy of their item. A row that is not a block of this person here, that does not read, or that is dated more than a
    /// day ahead is left out.
    public mutating func takeInPerson(_ handed: [Data], now: Date) -> Int {
        guard zone == .blocks else { return 0 }
        dropOldRemovals(now: now)
        var taken = 0
        // R2: bounded by the people one roster can name (HouseholdBounds.maxRosterStatements).
        for bytes in handed.prefix(HouseholdBounds.maxRosterStatements) {
            guard let row = try? HouseholdDrawerRow.decode(bytes), passesInPerson(row, now: now) else { continue }
            let name = sealer.name(kind: row.kind, item: row.item)
            let held = rows[name]
            if let held, !row.beats(held) { continue }
            guard held != nil || rows.count < Self.maxRows else { break }
            clock.observe(row.stamp)
            rows[name] = row
            if holdings[name]?.digest == row.digest { pending.remove(name) } else { pending.insert(name) }
            taken += 1
        }
        return taken
    }

    /// The rows of one kind that say the thing was taken out, in item order: for a block, whom the person unblocked.
    public func removed(_ kind: HouseholdKnownDrawerKind) -> [HouseholdDrawerRow] {
        rows.values.filter { $0.state == .removed && $0.kind.known == kind }.sorted { $0.item < $1.item }
    }
}
