// HouseholdDrawer+Clock.swift
// FernletHousehold
//
// The drawer's side of a clock that was set far ahead and is right again: the rule, and why it asks the carrier's
// date first, is in HouseholdClockReset.swift.

import Foundation

extension HouseholdDrawer {
    /// A stamp above everything the drawer has taken, unless that is only a clock that was far ahead. Everything in a drawer is its person's own, so only the carrier's
    /// date says that the clock is behind, and with no carrier date at all (blocks that passed only in person) nothing tells, so
    /// the clock is taken as behind and nothing is let go: a block dated back would lose to an older unblock.
    func mayBeBehind(now: Date) -> Bool {
        carrierDate == nil || HouseholdClock.isBehind(now, carrierDate: carrierDate)
    }

    /// A stamp for something this device writes now (see ``mayBeBehind(now:)``).
    mutating func nextStamp(now: Date) -> HouseholdStamp {
        if clock.latest.isHeld(at: now), !mayBeBehind(now: now) {
            clock = .beginningAgain(from: rows.values.lazy.map(\.stamp), now: now)
        }
        return clock.tick(now: now)
    }

    /// Notes the newest date the carrier put on a record. It only moves on.
    mutating func noteCarrierDate(_ date: Date?) {
        guard let date, carrierDate.map({ $0 < date }) ?? true else { return }
        carrierDate = date
    }

    /// Dates now what this device holds that is dated far ahead, once its clock is right again.
    mutating func redateWhatIsAhead(now: Date) {
        let ahead = rows.filter { $0.value.stamp.isHeld(at: now) && !$0.value.isFromANewerFernlet }
        guard !ahead.isEmpty, !mayBeBehind(now: now) else { return }
        // R2: bounded by maxRows.
        for (name, row) in ahead.sorted(by: { ($0.value.stamp, $0.key) < ($1.value.stamp, $1.key) }) {
            guard let again = try? HouseholdDrawerRow(household: sealer.household, member: sealer.member, zone: zone, kind: row.kind,
                                                      item: row.item, stamp: nextStamp(now: now), state: row.state, body: row.body) else {
                continue
            }
            replaceOwn(name, with: again)
        }
    }

    /// Puts a row this device wrote under its name, to go up. Where the zone holds the one it replaces and that was
    /// dated far ahead, the zone's date is forgotten: it is no reason to hold the new one back.
    mutating func replaceOwn(_ name: String, with row: HouseholdDrawerRow) {
        if let held = rows[name], held.stamp.isFarAhead(of: row.stamp), holdings[name]?.digest == held.digest {
            holdings[name]?.stamp = nil
        }
        rows[name] = row
        pending.insert(name)
    }
}
