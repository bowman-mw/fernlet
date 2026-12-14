// HouseholdDrawer+Clearing.swift
// FernletHousehold
//
// What the Just you list asks of the drawer beside one row at a time (household step 3c): several rows at once, all of them or
// none, how much room there is, and emptying its basket.
//
// CLEARING. Emptying the basket of Just you (household step 3c). It means what clearing means on a shelf: the cleared row carries the
// stamp of the row that was seen, so whatever was written after that still wins, and two devices of one person clearing the
// same thing write the same row. It takes the live row's place by its state alone, goes up like any row, and is kept for 60 days
// from when the zone is known to hold it (`namesToTakeOut`), however old the stamp it carries.

import Foundation

extension HouseholdDrawer {
    /// How many more rows the zone takes at `now`, once the removals that may be forgotten are.
    func room(now: Date) -> Int {
        let mayGo = rows.filter { $0.value.state != .live && holdings[$0.key] == nil && isOld($0.value, now: now) }.count
        return max(0, Self.maxRows - rows.count + mayGo)
    }

    /// Puts several things in, or writes them anew: all of them, or none with the reason.
    mutating func put(_ kind: HouseholdKnownDrawerKind, all bodies: [(item: HouseholdItemID, body: Data)], now: Date) throws(HouseholdDrawerError) {
        var edited = self
        // R2: bounded by what one adding or one line brings.
        for (item, body) in bodies { try edited.put(kind, item: item, body: body, now: now) }
        self = edited
    }

    /// Takes several things out, those of them that are there.
    mutating func remove(_ kind: HouseholdKnownDrawerKind, all items: [HouseholdItemID], now: Date) throws(HouseholdDrawerError) {
        var edited = self
        // R2: bounded by the rows of one line.
        for item in items where edited.visible(kind, item: item) != nil { try edited.remove(kind, item: item, now: now) }
        self = edited
    }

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
    /// Puts several things in at once, all of them or none, and writes that down here once.
    func put(_ kind: HouseholdKnownDrawerKind, all bodies: [(item: HouseholdItemID, body: Data)], now: Date) throws {
        try edit { (drawer) throws(HouseholdDrawerError) in try drawer.put(kind, all: bodies, now: now) }
    }

    /// Takes several things out at once, those that are there, and writes that down here once.
    func remove(_ kind: HouseholdKnownDrawerKind, all items: [HouseholdItemID], now: Date) throws {
        try edit { (drawer) throws(HouseholdDrawerError) in try drawer.remove(kind, all: items, now: now) }
    }

    /// Clears the rows of the basket that were seen, and writes it down here. Returns how many went.
    func clear(_ kind: HouseholdKnownDrawerKind, seen: [HouseholdItemID: Data]) throws -> Int {
        try edit { (drawer) throws(HouseholdDrawerError) in try drawer.clear(kind, seen: seen) }
    }
}
