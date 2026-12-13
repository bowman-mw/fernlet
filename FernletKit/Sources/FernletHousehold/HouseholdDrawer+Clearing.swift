// HouseholdDrawer+Clearing.swift
// FernletHousehold
//
// Emptying the basket of Just you (household step 3c). It means what clearing means on a shelf: the cleared row carries the
// stamp of the row that was seen, so whatever was written after that still wins, and two devices of one person clearing the
// same thing write the same row. It takes the live row's place by its state alone, goes up like any row, and is kept for 60 days
// from when the zone is known to hold it (`namesToTakeOut`), however old the stamp it carries.

import Foundation

extension HouseholdDrawer {
    /// Clears rows of one kind: those that are still exactly what was seen, named by the digest they were read with. Returns how
    /// many went.
    mutating func clear(_ kind: HouseholdKnownDrawerKind, seen: [HouseholdItemID: Data]) throws(HouseholdDrawerError) -> Int {
        guard kind.zone == zone else { throw .wrongZone }
        var cleared = 0
        // R2: bounded by the rows one zone holds.
        for (item, digest) in seen.prefix(Self.maxRows) {
            let name = sealer.name(kind: HouseholdDrawerKind(kind), item: item)
            guard holdings[name]?.isNewer != true, let held = rows[name], held.isShown, held.digest == digest,
                  let row = try? HouseholdDrawerRow(household: sealer.household, member: sealer.member, zone: zone, kind: held.kind,
                                                    item: item, stamp: held.stamp, state: .cleared, body: Data()) else { continue }
            rows[name] = row
            pending.insert(name)
            cleared += 1
        }
        return cleared
    }
}

extension HouseholdDrawerSession {
    /// Clears the rows of the basket that were seen, and writes it down here. Returns how many went.
    func clear(_ kind: HouseholdKnownDrawerKind, seen: [HouseholdItemID: Data]) throws -> Int {
        try edit { (drawer) throws(HouseholdDrawerError) in try drawer.clear(kind, seen: seen) }
    }
}
