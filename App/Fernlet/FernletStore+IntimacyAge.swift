import FernletDomainModel
import Foundation
import HealthKitGateway

/// The age half of intimacy tracking (16+, spec §5.1–§5.2) for the places that are not the feature
/// itself: what may name it, what a layout editor may draw, and what Apple Health may be watched for.
///
/// Every reading here derives from the one record (`AgeAssuranceStore.record`), in two strengths:
///
/// - `isIntimateLoggingAllowed` (and `isIntimacyTrackingVisible`, which adds the person's own switch and
///   the decoy): the gate is OPEN. Anything that shows, asks about, reads or writes intimacy needs it.
/// - ``mayNameIntimacyTracking``: Apple has not placed the person BELOW the line. Only the Settings
///   notice, and the search row that leads to it, need no more than this: they are how someone whose
///   age Apple has never given gets a check at all.
///
/// Someone Apple placed under 16 therefore meets neither: nothing asks, offers or names it.
extension FernletStore {
    /// Whether a row may name intimacy tracking to this person though it is not open to them: false
    /// once Apple has placed them under 16, which a decline does not undo
    /// (`AgeAssuranceRecord.placedBelowAge`).
    var mayNameIntimacyTracking: Bool { ageAssurance.record.verdict(for: .intimacy) != .below }

    /// Whether Apple itself has just placed this person at 16 or older. Onboarding asks only on this:
    /// a confirmation made by hand earlier on this phone is nobody's answer to the question now.
    var appleAnswerMeetsIntimacyAge: Bool {
        isIntimateLoggingAllowed && ageAssurance.record.verdict(for: .intimacy) == .meets
    }

    /// The six tiles Settings › Quick-log shortcuts edits: the stored layout with the Bathroom rule, and
    /// without the Intimacy tile while the age gate is shut (a layout saved earlier, or synced from
    /// another device, can still hold one). Someone who merely hid the feature keeps their slot here.
    /// Display only, like the gates on the Log panel: an edit made there is what writes it back.
    var editableQuickLogItems: [FernletShortcut] {
        let stored = settings.quickLogItems
        let shown = isBathroomTileAvailable ? stored : FernletShortcut.hidingBathroom(stored)
        return FernletShortcut.normalizedQuickLog(
            isIntimateLoggingAllowed ? shown : shown.filter { $0 != .intimacyTracking }
        )
    }

    /// The Health kinds whose changes Fernlet may watch while it is open: all of the daily-context ones,
    /// and sexual activity only while the age gate is open. The switch for it is a stored preference
    /// that outlives a verdict (and a reinstall), so the switch alone never decides.
    var observableHealthCapabilities: Set<HealthCapability> {
        var capabilities: Set<HealthCapability> = [
            .bodyProfile, .cycleTracking, .bodyContext, .activityContext, .mindfulness
        ]
        if isIntimateLoggingAllowed { capabilities.insert(.intimateLogging) }
        return capabilities
    }

    /// What Settings search may list (``SettingsSearchRequirement``), from the same two readings, and from whether the
    /// household's page shows "Catch up in person".
    var settingsSearchRequirementsMet: Set<SettingsSearchRequirement> {
        var met: Set<SettingsSearchRequirement> = []
        if mayNameIntimacyTracking { met.insert(.mayNameIntimacy) }
        if isIntimateLoggingAllowed { met.insert(.intimacyAge) }
        if householdCatchUp != nil, !duressSessionActive { met.insert(.householdCatchUp) }
        return met
    }
}
