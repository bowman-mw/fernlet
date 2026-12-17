// HouseholdGateInputs.swift
// Fernlet
//
// What stops the household on this device (household plan, section 9): Delete Everything while it runs, the
// duress decoy, and the radios' own age rule (`ProximityRunPolicy.belowMinimumAge`: a ruling below 13, or a
// guardian's communication limits). Pure: the store reads its three facts and the household's one gate
// follows (`FernletStore+Household.swift`). Another Apple Account is not here: the carrier itself refuses
// to read or write under one, and the account's switch is turned off when its health says so.

import FernletDomainModel
import FernletHousehold
import Foundation

/// Why the household is paused for age, which the page says differently (`age1`, `age2`).
nonisolated enum HouseholdAgePause: Equatable, Sendable {
    /// A guardian set communication limits for this Apple Account (`age1`).
    case communicationLimits
    /// Apple's age ruling is below 13 (`age2`).
    case belowMinimumAge
    /// Not age at all: this version of Fernlet has households switched off (`HouseholdBuild.isPaused`). It stops exactly
    /// what the age pauses stop, and leaves what they leave: the page and Leave.
    case switchedOff

    /// The pause an age record asks for, or `nil` when it asks for none. The radios' rule exactly: an
    /// undetermined verdict keeps the household, as it keeps the radios.
    init?(_ record: AgeAssuranceRecord) {
        guard ProximityRunPolicy.belowMinimumAge(record) else { return nil }
        self = record.hasCommunicationLimits ? .communicationLimits : .belowMinimumAge
    }
}

/// The three facts that stop the household, and the stop they ask for.
nonisolated struct HouseholdGateInputs: Equatable, Sendable {
    /// Delete Everything (or the silent wipe) is running.
    var deletingEverything = false
    /// A decoy session is on.
    var decoy = false
    /// The age pause, if any.
    var agePause: HouseholdAgePause?

    /// The stop to make, most final first: a wipe, then a decoy, then the age pause. `nil` lets it run.
    var stopReason: HouseholdStopReason? {
        if deletingEverything { return .wipe }
        if decoy { return .decoy }
        if agePause != nil { return .agePause }
        return nil
    }

    /// Whether the household may run.
    var mayRun: Bool { stopReason == nil }

    /// Whether the account's switch (`HouseholdCloud.accountSwitch`) may be on: nothing stops the household
    /// and the carrier did not last find another Apple Account signed in.
    func accountSwitchIsOn(anotherAccount: Bool) -> Bool {
        mayRun && !anotherAccount
    }
}
