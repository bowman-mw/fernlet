// HouseholdHeldAhead.swift
// FernletHousehold
//
// The count behind the household page's date-and-time line (household step 2c; spec section 15: "Check
// the date and time. Some things here are dated ahead of this device and are waiting."). A row stamped
// more than a day ahead of this device's clock waits for its time instead of winning a merge it has not
// earned. One person's wrong clock dates only their own shelf's rows ahead; when rows wait from two or
// more shelves, this device's own clock is the likely one, and the line shows (only while that is true).
//
// Counted from what the last reading left waiting, by the shelf it came from. Rows handed over in person
// ahead of their time are not counted: they come from no shelf, and are read again from their own.

import Foundation

/// How many rows wait for being dated more than a day ahead, and from how many shelves.
public nonisolated struct HouseholdHeldAhead: Equatable, Sendable {
    /// Rows waiting for their time.
    public var rows = 0
    /// The distinct shelves they were read from.
    public var shelves = 0

    /// Nothing waits.
    public init() {}

    /// Whether the household page shows its line asking to check the date and time: rows wait from two
    /// or more shelves (spec section 15).
    public var showsDateLine: Bool { shelves >= 2 }
}

extension HouseholdReplica {
    /// The rows that wait for being dated more than a day ahead of this device's clock, and from how
    /// many shelves, as the last reading left them.
    public var heldAhead: HouseholdHeldAhead {
        var out = HouseholdHeldAhead()
        for (shelf, names) in heldForTime {
            let waiting = names.filter { unopened[shelf]?[$0] != nil }.count
            guard waiting > 0 else { continue }
            out.rows += waiting
            out.shelves += 1
        }
        return out
    }
}
