// HouseholdCoreStubs.swift
// Fernlet
//
// What the household page needs and nothing offers yet, each answered here as plainly as it can be until
// the piece that owns it lands. Every answer errs on the quiet side: a line not shown, a button not offered.
// Replace each with the real source and delete it from this file; the screen model's builder reads them
// through ``HouseholdSnapshotInputs`` and needs no change.
//
// Replaced since (household step 2c, integration): held rows by shelf (`HouseholdReplica.heldAhead`), a
// device's own row (`devices(of:)`, `anotherDeviceHasOpened`), how a device ended (`deviceStanding`).
//
// - The body formats of a member's name and look, the household's name and the sharing setting: no format
//   is frozen yet (the step that first writes them freezes it). ``HouseholdRowReading`` reads them as plain
//   text until then.
// - When this device last met each person in person: kept by the catch-ups (step 3a) and the joining wire.
// - A reported household name: kept by the report flow (2c, part 9).
// - Whether this device can meet someone new: ultra-wideband. The joining screens read it; iPad answers no.

import FernletHousehold
import Foundation

/// The stand-ins listed at the head of this file.
nonisolated enum HouseholdCoreStubs {
    /// STUB (joining wire and step 3a): this device has met nobody in person that it remembers.
    static func lastCaughtUp(in replica: HouseholdReplica) -> [HouseholdMemberID: Date] { [:] }

    /// STUB (2c, part 9): no household name is reported on this device.
    static func nameIsReported(in replica: HouseholdReplica) -> Bool { false }

    /// STUB (the joining screens): an iPhone is taken to have ultra-wideband; an iPad never meets people.
    static func canMeetPeople(_ kind: HouseholdDeviceKind) -> Bool { kind != .iPad }
}
