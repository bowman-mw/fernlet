// FernletStore+HouseholdMeeting.swift
// Fernlet
//
// Meeting people in person, as the household reads it (household step 2c):
//
// - CAN THIS DEVICE MEET SOMEONE NEW? Only with ultra-wideband (`nouwb`, `ipadadd`): read from the hardware through
//   the app's own ranging provider (`makeProximityRangingProvider().isHardwareSupported`, Nearby Interaction's
//   precise distance), never assumed. An iPad never meets people, and it is named an iPad by its hardware model
//   even when an iPhone-only app runs on it (`HouseholdDeviceKind.current`).
// - LAST CAUGHT UP. Every committed, verified hangout link with a device of someone who lives here is a meeting
//   in person: its date is kept per person on this device (`HouseholdCaughtUp`), wiped with the household. Never a
//   CloudKit date or a push, and nothing another device says.

import FernletHousehold
import Foundation
import ProximityKit

/// Whether this device's hardware can range precisely, asked once: the hardware does not change.
@MainActor
enum HouseholdMeetingHardware {
    /// Whether Nearby Interaction's precise distance works here, as the app's ranging provider reads it.
    static let rangesPrecisely: Bool = NIRangingSession().isHardwareSupported
}

extension FernletStore {
    /// Whether this device can meet someone new: an iPhone with ultra-wideband. In DEBUG, the `join` test scene on a
    /// simulator (which has no radio to ask) counts as one, so the flows can be walked there.
    var householdCanMeetPeople: Bool {
        guard HouseholdDeviceKind.current != .iPad else { return false }
        #if DEBUG
        if HouseholdTestScenes.joiningIsOn, ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] != nil { return true }
        #endif
        return HouseholdMeetingHardware.rangesPrecisely
    }

    /// A hangout link committed with `fingerprint`, verified: when the device is one of someone who lives here, this
    /// device met them in person now, and their "Last caught up" moves on. Nothing in a decoy, over a test scene, or
    /// with no household open.
    func noteHouseholdMeeting(fingerprint: String, at date: Date = Date()) {
        guard householdRuntime != nil, !duressSessionActive, !household.isStaged else { return }
        let me = household.model.people.first(where: \.isMe)?.member
        guard let member = household.deviceOwners.first(where: { key, _ in
            IdentityService.fingerprintsMatch(IdentityService.fingerprint(of: key), fingerprint)
        })?.value, member != me else { return }
        if household.noteCaughtUp(member, at: date) { refreshHouseholdSnapshot() }
    }
}
