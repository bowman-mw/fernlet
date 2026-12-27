import DiaryStore
import FernletDomainModel
import Foundation
import HealthKitGateway

/// The age half of intimacy tracking (16+, spec §5.1–§5.2): the gate itself, and the places that are
/// not the feature: what may name it, what a layout editor may draw, what Apple Health may be watched for.
///
/// Two sources, and the gate needs both. Apple's answer (`AgeAssuranceStore.record`) must open it; the
/// age the person gave Fernlet (``typedAgeIsUnderIntimacyAge``) can only close it. Apple answers from the
/// Apple Account's birth date, and the account on a phone is not always the person's own.
///
/// - ``intimacyAgeGateIsOpen`` (read as `isIntimateLoggingAllowed`, and with the person's own switch and
///   the decoy as `isIntimacyTrackingVisible`): the gate is OPEN. Anything that shows, asks about,
///   reads or writes intimacy needs it.
/// - ``mayNameIntimacyTracking``: neither source says under 16. Only the Settings notice, and the search
///   row that leads to it, need no more than this: they are how someone whose age Apple has never given
///   gets a check at all.
///
/// Someone either source puts under 16 therefore meets neither: nothing asks, offers or names it.
extension FernletStore {
    /// Whether an age is under the intimacy line (16). The body-profile age is always set (5–120).
    static func isUnderIntimacyAge(_ age: Int) -> Bool { age < AgeGate.intimacy.minimumAge }

    /// Whether the age the person gave Fernlet is under 16: the one they typed (onboarding or Settings,
    /// synced with their settings) or the one this device read from Apple Health. Either closes the gate.
    var typedAgeIsUnderIntimacyAge: Bool {
        Self.isUnderIntimacyAge(settings.userProfile.age) || Self.isUnderIntimacyAge(diary.effectiveUserProfile.age)
    }

    /// **The 16+ gate.** Apple's answer allows it, and the person's own age does not say otherwise.
    /// `DiaryStore`'s adult-verification closure reads this, so `isIntimateLoggingAllowed`, every
    /// surface and the sealed store's decrypt seam follow it.
    var intimacyAgeGateIsOpen: Bool { ageAssurance.allows(.intimacy) && !typedAgeIsUnderIntimacyAge }

    /// Whether a row may name intimacy tracking to this person though it is not open to them: false
    /// once Apple has placed them under 16, which a decline does not undo
    /// (`AgeAssuranceRecord.placedBelowAge`), and while their own age is under 16.
    var mayNameIntimacyTracking: Bool {
        !typedAgeIsUnderIntimacyAge && ageAssurance.record.verdict(for: .intimacy) != .below
    }

    /// Whether Settings › Period & sensitive content draws its intimacy card at all. Not while the
    /// person's own age is under 16: Apple's re-check cannot open the gate then, so the card would be a
    /// button that does nothing.
    var showsIntimacySettingsCard: Bool { !typedAgeIsUnderIntimacyAge }

    /// Whether Apple itself has placed this person at 16 or older. Onboarding asks only on this and the
    /// age typed on its own screen: a confirmation made by hand earlier on this phone is nobody's answer
    /// to the question now.
    var appleAnswerMeetsIntimacyAge: Bool { ageAssurance.record.verdict(for: .intimacy) == .meets }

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
    /// and sexual activity only while intimacy is visible (the age gate, the person's switch, no decoy).
    /// The Health switch for it is a stored preference that outlives a verdict (and a reinstall), so the
    /// switch alone never decides. `ContentView` registers the set again when the visibility moves.
    var observableHealthCapabilities: Set<HealthCapability> {
        var capabilities: Set<HealthCapability> = [
            .bodyProfile, .cycleTracking, .bodyContext, .activityContext, .mindfulness
        ]
        if isIntimacyTrackingVisible { capabilities.insert(.intimateLogging) }
        return capabilities
    }

    /// What Settings search may list (``SettingsSearchRequirement``), from the same two readings, and from whether the
    /// household's page shows "Catch up in person".
    var settingsSearchRequirementsMet: Set<SettingsSearchRequirement> {
        var met: Set<SettingsSearchRequirement> = []
        if mayNameIntimacyTracking { met.insert(.mayNameIntimacy) }
        if isIntimateLoggingAllowed { met.insert(.intimacyAge) }
        if householdCatchUp != nil, !duressSessionActive { met.insert(.householdCatchUp) }
        if listsHouseholdInSettings { met.insert(.householdHere) }
        if mayShowCoaches { met.insert(.coachMeeting) }
        if !coachesInSettings.isEmpty { met.insert(.hasCoach) }
        return met
    }
}
