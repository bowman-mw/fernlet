// HouseholdCoreStubs.swift
// Fernlet
//
// What the household page needs and nothing offers yet, each answered here as plainly as it can be until
// the piece that owns it lands. Every answer errs on the quiet side: a line not shown, a button not offered.
// Replace each with the real source and delete it from this file; the screen model's builder reads them
// through ``HouseholdSnapshotInputs`` and needs no change.
//
// - Held rows and their shelves (the date line): the core counts held rows (`HouseholdRefreshReport.rowsHeld`)
//   but not how many shelves they came from. Another builder adds it to the core.
// - A device's own row (what it is, and that it has opened the shelf): a new row kind another builder adds
//   to the core. Until then another device's kind is unknown, and whether it opened is not known, so
//   Remove this device is never offered.
// - The body formats of a member's name and look, the household's name and the sharing setting: no format
//   is frozen yet (the step that first writes them freezes it). ``HouseholdRowReading`` reads them as plain
//   text until then.
// - When this device last met each person in person: kept by the catch-ups (step 3a) and the joining wire.
// - A reported household name: kept by the report flow (2c, part 9).
// - Whether this device can meet someone new: ultra-wideband. The joining screens read it; iPad answers no.

import FernletHousehold
import Foundation

/// How many rows are held for being stamped ahead of this device's clock, and from how many shelves.
nonisolated struct HouseholdHeldRows: Equatable, Sendable {
    /// Rows held.
    var rows: Int
    /// The shelves they came from. The date line shows only from two.
    var shelves: Int
}

/// What a device's own row says of it.
nonisolated struct HouseholdDeviceRowFacts: Equatable, Sendable {
    /// What the device is.
    var kind: HouseholdDeviceKind
    /// Whether it has opened the household (its own row is the sign).
    var hasOpened: Bool
}

/// The stand-ins listed at the head of this file.
nonisolated enum HouseholdCoreStubs {
    /// STUB (core addition, "held rows by shelf"): always `nil`, so the date line never shows.
    static func heldRows(in replica: HouseholdReplica) -> HouseholdHeldRows? { nil }

    /// STUB (core addition, "a device's own row"): no device has told what it is yet.
    static func deviceRows(in replica: HouseholdReplica) -> [Data: HouseholdDeviceRowFacts] { [:] }

    /// STUB (joining wire and step 3a): this device has met nobody in person that it remembers.
    static func lastCaughtUp(in replica: HouseholdReplica) -> [HouseholdMemberID: Date] { [:] }

    /// STUB (2c, part 9): no household name is reported on this device.
    static func nameIsReported(in replica: HouseholdReplica) -> Bool { false }

    /// STUB (the joining screens): an iPhone is taken to have ultra-wideband; an iPad never meets people.
    static func canMeetPeople(_ kind: HouseholdDeviceKind) -> Bool { kind != .iPad }
}
