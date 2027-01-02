import Observation
import FernletFoundation
import PrivateHealthStore
import CoreData
import Foundation
import HealthKit
import Security
import SwiftUI
#if canImport(UIKit)
import UIKit
import FernletDomainModel
#endif

/// The full HealthKit surface Fernlet's stores and coordinators consume — authorization,
/// observation, reads, writes, and integration enable/disable.
///
/// ``HealthKitService`` is the production conformer; tests and previews inject fakes. Consumers
/// (the app's `FernletStore`, `HealthSyncCoordinator`, `StressService`, the Privacy settings
/// screens, and ``WorkoutHealthKitSync`` in this module) depend on this protocol rather than the
/// concrete service so HealthKit never has to be live under test. `@MainActor`: conformers manage
/// main-actor query/observation state, and handlers are invoked on the main actor.
@MainActor
public protocol HealthKitServicing {
    /// Whether this device has a Health store at all (`HKHealthStore.isHealthDataAvailable()`).
    func isHealthDataAvailable() -> Bool
    /// Presents the system authorization sheet for one ``HealthCapability`` and reports the
    /// resulting per-type write statuses.
    func requestAuthorization(for capability: HealthCapability) async throws -> AuthorizationOutcome
    /// Current availability + per-type write statuses across every capability, without prompting.
    func currentAuthorizationSnapshot() -> AuthorizationSnapshot
    /// Whether Fernlet has previously requested this capability and its device-local opt-in remains
    /// enabled. Long-lived observations must pass this gate before touching HealthKit.
    func isCapabilityRequestedAndEnabled(_ capability: HealthCapability) -> Bool
    /// Whether Fernlet may WRITE this kind of data into Apple Health right now: the device has a
    /// Health store, Fernlet's master Health switch is on, and this capability's own switch is on.
    ///
    /// The quiet pre-check for callers that would rather skip a write than catch
    /// ``HealthKitServiceError/sharingTurnedOff`` — the gate itself lives inside every write method,
    /// so skipping this check can never let a write through.
    func isWriteSharingEnabled(for capability: HealthCapability) -> Bool
    /// Whether presenting the system authorization sheet for `capability` would actually SHOW it
    /// (`.shouldRequest`), or HealthKit would answer at once because every type was already decided
    /// (`.unnecessary`) — `.unknown` when HealthKit cannot say. Never prompts, never reads data.
    ///
    /// The first-workout offer asks this before it turns anything on: "asking" when HealthKit would
    /// show nothing is not asking, and would silently re-enable sharing on the strength of an answer
    /// the user gave before (say, before a "delete everything").
    func authorizationRequestStatus(for capability: HealthCapability) async -> HKAuthorizationRequestStatus
    /// Starts a persistent anchored query for one sample type, delivering adds/deletes since the
    /// keychain-persisted anchor to the handler (on the main actor).
    func startObserving(_ type: HKSampleType, handler: @escaping (HKAnchoredObjectQuery, [HKSample], [HKDeletedObject]) -> Void) async throws
    /// Observes workout additions AND deletions. The handler receives the added/updated samples and the
    /// UUIDs of samples deleted since the last anchor (so a Health-app-side deletion can remove its local
    /// mirror row).
    func startObservingWorkouts(handler: @escaping ([HKWorkout], [UUID]) -> Void) async throws
    /// Tears down the long-lived workout observation query, if any.
    func stopObservingWorkouts()
    /// One-shot fetch of workouts ending at or after `anchorDate`, newest first.
    func recentWorkouts(since anchorDate: Date) async throws -> [HKWorkout]
    /// One-shot fetch of the trailing backfill window of workouts (30 days before `referenceDate`).
    func backfillWorkoutsFromHealth(referenceDate: Date) async throws -> [HKWorkout]
    /// The effort ratings Apple Health holds for the workouts of that same window, by workout sample
    /// UUID. Empty when there are none (or the person has not shared them); nil when they could not
    /// be read at all, which callers must not take for "no rating".
    func recentWorkoutEffortRatings(referenceDate: Date) async -> [UUID: WorkoutEffortRatings]?
    /// Saves samples to Health. Write-gated per sample: every sample's type must belong to a
    /// capability whose sharing is on (see ``isWriteSharingEnabled(for:)``), or nothing is saved.
    func save(_ samples: [HKObject]) async throws
    /// Deletes specific fetched samples — Fernlet's own, which callers pre-filter and HealthKit
    /// enforces — from Health. NOT gated on Fernlet's sharing switches: removing what Fernlet wrote,
    /// at the user's request, is allowed with sharing off (see `HealthKitService.delete(_:)`).
    func delete(_ samples: [HKSample]) async throws
    /// Deletes the Fernlet-authored workout sample(s) matching `fernletWorkoutID` (our `fernlet.workoutID`
    /// / sync-identifier metadata). Returns whether anything was found and deleted. Only ever deletes our
    /// own authored samples — the metadata keys are forgeable by any co-installed app with workout share
    /// access, so it is the implementation's `sourceRevision` filter, not the metadata, that guarantees it.
    /// Like ``delete(_:)``, not gated on Fernlet's sharing switches.
    func deleteWorkout(fernletWorkoutID: UUID) async throws -> Bool
    /// The Apple Health id of the workout Fernlet itself wrote for `fernletWorkoutID`, or nil when Apple
    /// Health holds none. Read before a failed save is tried again, so a save that landed after all is
    /// never written twice. Only our own samples count (the same source filter as
    /// ``deleteWorkout(fernletWorkoutID:)``); throws when Apple Health cannot be asked.
    func authoredWorkoutSampleUUID(fernletWorkoutID: UUID) async throws -> UUID?
    /// Interval-bucketed statistics for one quantity type from `anchor` to now.
    func statistics(for type: HKQuantityType, options: HKStatisticsOptions, interval: DateComponents, anchor: Date) async throws -> [HKStatistics]
    /// Prompts for body-profile read/write authorization, then loads the profile.
    func requestBodyProfileAuthorization() async throws -> HealthBodyProfile
    /// Loads age/sex/height/weight from Health without prompting.
    func loadBodyProfile() async throws -> HealthBodyProfile
    /// Writes the profile's height and weight to Health as fresh samples (write-gated on body profile).
    func saveBodyProfileMeasurements(_ profile: UserNutritionProfile) async throws
    /// Writes a completed workout to Health via `HKWorkoutBuilder`, returning the new sample's UUID
    /// (write-gated on workout logging).
    func saveWorkout(_ workout: Workout) async throws -> UUID
    /// Merged asleep hours for the sleep night containing `referenceDate` (18:00–11:00 window).
    func loadLastNightSleepHours(referenceDate: Date) async throws -> Double?
    /// Assembles the day's activity/body/cycle/mindfulness/intimate context for the requested
    /// capabilities (all of them when `capabilities` is nil).
    func loadDailyHealthContext(referenceDate: Date, capabilities: Set<HealthCapability>?) async throws -> HealthDailyContext
    /// Turns the integration off: stops queries, purges cached values and anchors, flips the master
    /// toggle. Fail-closed — throws rather than leaving cached clinical data behind.
    func disableIntegration() async throws
    /// Flips the master toggle on and restarts any registered observations.
    func enableIntegration() async throws
    /// Opens Fernlet's own page in Settings, the public route toward its Health access (best effort;
    /// no private settings URL).
    func openHealthPrivacySettings() async
}

public extension HealthKitServicing {
    /// Test-double compatibility: a conformer without Fernlet's request ledger falls back to the
    /// integration master state. The concrete service overrides this with the full persisted gate.
    func isCapabilityRequestedAndEnabled(_ capability: HealthCapability) -> Bool {
        currentAuthorizationSnapshot().isAvailable
    }

    /// Test-double compatibility: falls back to ``isCapabilityRequestedAndEnabled(_:)``. The concrete
    /// service overrides this with the live master + per-capability switch read.
    func isWriteSharingEnabled(for capability: HealthCapability) -> Bool {
        isCapabilityRequestedAndEnabled(capability)
    }

    /// Test-double compatibility: `.unknown`, which callers must read as "do not auto-prompt" — a
    /// conformer that cannot say whether a sheet would appear must never be the reason one does.
    func authorizationRequestStatus(for capability: HealthCapability) async -> HKAuthorizationRequestStatus {
        .unknown
    }

    /// Test-double compatibility: nil, "could not be read", so a conformer with no Health store
    /// behind it never reads as "nobody rated anything".
    func recentWorkoutEffortRatings(referenceDate: Date) async -> [UUID: WorkoutEffortRatings]? {
        nil
    }

    /// Test-double compatibility: a conformer that cannot look throws, so a failed save is never
    /// tried again on the strength of "nothing there" nobody checked (a second copy is the worse fault).
    func authoredWorkoutSampleUUID(fernletWorkoutID: UUID) async throws -> UUID? {
        throw HealthKitServiceError.healthDataUnavailable
    }
}

/// One calendar day of stress-relevant metrics from ``HealthKitService/stressMetricDays(daysBack:referenceDate:)``.
///
/// Raw HealthKit aggregates only — the app-side `StressService` joins these with diary
/// confounders (workouts, sick days) into `StressDaySample`s for the pure engine. This type
/// must never be persisted into any synced store (the stress sidecar is device-local).
public struct StressMetricDay: Equatable, Sendable {
    /// `yyyy-MM-dd` day key.
    public var dateKey: String
    /// Daily mean HRV (SDNN, milliseconds).
    public var hrvSDNN: Double?
    /// Daily mean resting heart rate (bpm).
    public var restingHR: Double?
    /// Daily mean respiratory rate (breaths/min).
    public var respiratoryRate: Double?
    /// Daily mean sleeping wrist temperature (°C, absolute — the caller derives deltas).
    public var wristTempC: Double?

    public init(dateKey: String, hrvSDNN: Double? = nil, restingHR: Double? = nil, respiratoryRate: Double? = nil, wristTempC: Double? = nil) {
        self.dateKey = dateKey
        self.hrvSDNN = hrvSDNN
        self.restingHR = restingHR
        self.respiratoryRate = respiratoryRate
        self.wristTempC = wristTempC
    }
}

/// The seven per-feature Health permission bundles Fernlet requests and gates on individually.
///
/// Each case maps to a concrete share/read type set (see `HealthKitService.types(for:)`) and to a
/// per-capability opt-in flag in `StoragePreferences.healthKitCapabilityEnabled`. The Settings
/// privacy screens iterate `allCases` to render one toggle-plus-summary row per capability, and the
/// raw value doubles as the stable preference key — do not rename cases.
public enum HealthCapability: String, CaseIterable, Identifiable {
    /// Age, biological sex, height, and weight (read; height/weight write-back).
    case bodyProfile
    /// Menstrual-cycle observations: flow, BBT, cervical mucus, spotting, ovulation tests (read + write).
    case cycleTracking
    /// Recovery signals: sleep, resting HR, HRV, respiratory rate, wrist temperature (read-only).
    case bodyContext
    /// Workouts plus their energy/distance samples (read + write).
    case workoutLogging
    /// Daily activity: steps, active energy, exercise minutes (read-only).
    case activityContext
    /// Mindful sessions completed in Fernlet (write; read for the day context).
    case mindfulness
    /// Sexual activity samples, only when the intimacy feature is explicitly enabled (read + write).
    case intimateLogging

    public var id: String { rawValue }

    /// Short display name for settings rows and status messages.
    ///
    /// Display only — persistence and the preference keys ride `rawValue` — so it localizes in place
    /// (Spanish round, 2026-10-20). A sentence that names a capability mid-sentence uses
    /// ``inSentenceName``, never `title.lowercased()`: lower-casing a translated word in code is
    /// wrong in most languages.
    public var title: String {
        switch self {
        case .bodyProfile:
            String(localized: "healthCapability.bodyProfile.title", defaultValue: "Body profile", bundle: .module,
                   comment: "Name of an Apple Health permission kind (age, sex, height and weight), as a heading or at the start of a sentence.")
        case .cycleTracking:
            String(localized: "healthCapability.cycleTracking.title", defaultValue: "Cycle tracking", bundle: .module,
                   comment: "Name of an Apple Health permission kind (menstrual-cycle observations), as a heading or at the start of a sentence.")
        case .bodyContext:
            String(localized: "healthCapability.bodyContext.title", defaultValue: "Body context", bundle: .module,
                   comment: "Name of an Apple Health permission kind (sleep, heart and temperature signals for recovery), as a heading or at the start of a sentence.")
        case .workoutLogging:
            String(localized: "healthCapability.workoutLogging.title", defaultValue: "Workout logging", bundle: .module,
                   comment: "Name of an Apple Health permission kind (workouts, read and written), as a heading or at the start of a sentence.")
        case .activityContext:
            String(localized: "healthCapability.activityContext.title", defaultValue: "Activity context", bundle: .module,
                   comment: "Name of an Apple Health permission kind (steps, active energy and exercise minutes), as a heading or at the start of a sentence.")
        case .mindfulness:
            String(localized: "healthCapability.mindfulness.title", defaultValue: "Mindfulness", bundle: .module,
                   comment: "Name of an Apple Health permission kind (mindful sessions written to Health), as a heading or at the start of a sentence.")
        case .intimateLogging:
            String(localized: "healthCapability.intimateLogging.title", defaultValue: "Intimate logging", bundle: .module,
                   comment: "Name of an Apple Health permission kind (sexual activity, only when the user turns it on), as a heading or at the start of a sentence.")
        }
    }

    /// The capability's name as it reads in the middle of a sentence ("Updated Health access for
    /// body profile."), its own catalog key rather than a lower-cased ``title``.
    public var inSentenceName: String {
        switch self {
        case .bodyProfile:
            String(localized: "healthCapability.bodyProfile.inSentence", defaultValue: "body profile", bundle: .module,
                   comment: "Name of an Apple Health permission kind (age, sex, height and weight) in the middle of a sentence, e.g. 'Updated Health access for body profile.'")
        case .cycleTracking:
            String(localized: "healthCapability.cycleTracking.inSentence", defaultValue: "cycle tracking", bundle: .module,
                   comment: "Name of an Apple Health permission kind (menstrual-cycle observations) in the middle of a sentence, e.g. 'Updated Health access for cycle tracking.'")
        case .bodyContext:
            String(localized: "healthCapability.bodyContext.inSentence", defaultValue: "body context", bundle: .module,
                   comment: "Name of an Apple Health permission kind (sleep, heart and temperature signals for recovery) in the middle of a sentence, e.g. 'Updated Health access for body context.'")
        case .workoutLogging:
            String(localized: "healthCapability.workoutLogging.inSentence", defaultValue: "workout logging", bundle: .module,
                   comment: "Name of an Apple Health permission kind (workouts, read and written) in the middle of a sentence, e.g. 'Updated Health access for workout logging.'")
        case .activityContext:
            String(localized: "healthCapability.activityContext.inSentence", defaultValue: "activity context", bundle: .module,
                   comment: "Name of an Apple Health permission kind (steps, active energy and exercise minutes) in the middle of a sentence, e.g. 'Updated Health access for activity context.'")
        case .mindfulness:
            String(localized: "healthCapability.mindfulness.inSentence", defaultValue: "mindfulness", bundle: .module,
                   comment: "Name of an Apple Health permission kind (mindful sessions written to Health) in the middle of a sentence, e.g. 'Updated Health access for mindfulness.'")
        case .intimateLogging:
            String(localized: "healthCapability.intimateLogging.inSentence", defaultValue: "intimate logging", bundle: .module,
                   comment: "Name of an Apple Health permission kind (sexual activity, only when the user turns it on) in the middle of a sentence, e.g. 'Updated Health access for intimate logging.'")
        }
    }

    /// User-facing sentence describing exactly what the capability reads and writes, shown beside
    /// its settings toggle.
    public var summary: String {
        switch self {
        case .bodyProfile:
            String(localized: "healthCapability.bodyProfile.summary",
                   defaultValue: "Read age, biological sex, height, and weight from Apple Health. Fernlet can write height and weight changes back when Health access allows it.",
                   bundle: .module, comment: "The sentence beside an Apple Health permission kind's switch, saying exactly what it reads and writes.")
        case .cycleTracking:
            String(localized: "healthCapability.cycleTracking.summary",
                   defaultValue: "Read and write cycle observations like menstrual flow, basal body temperature, cervical mucus, intermenstrual bleeding, and ovulation test results.",
                   bundle: .module, comment: "The sentence beside an Apple Health permission kind's switch, saying exactly what it reads and writes.")
        case .bodyContext:
            String(localized: "healthCapability.bodyContext.summary",
                   defaultValue: "Read sleep, resting heart rate, heart rate variability, respiratory rate, and sleeping wrist temperature for recovery-aware companion context.",
                   bundle: .module, comment: "The sentence beside an Apple Health permission kind's switch, saying exactly what it reads and writes.")
        case .workoutLogging:
            String(localized: "healthCapability.workoutLogging.summary",
                   defaultValue: "Read and write workouts in Apple Health so Fernlet and Apple Fitness stay in sync.",
                   bundle: .module, comment: "The sentence beside an Apple Health permission kind's switch, saying exactly what it reads and writes.")
        case .activityContext:
            String(localized: "healthCapability.activityContext.summary",
                   defaultValue: "Read steps, active energy, and exercise minutes for daily activity context.",
                   bundle: .module, comment: "The sentence beside an Apple Health permission kind's switch, saying exactly what it reads and writes.")
        case .mindfulness:
            String(localized: "healthCapability.mindfulness.summary",
                   defaultValue: "Write mindful sessions completed in Fernlet to Apple Health.",
                   bundle: .module, comment: "The sentence beside an Apple Health permission kind's switch, saying exactly what it reads and writes.")
        case .intimateLogging:
            String(localized: "healthCapability.intimateLogging.summary",
                   defaultValue: "Read and write sexual activity only when explicitly enabled.",
                   bundle: .module, comment: "The sentence beside an Apple Health permission kind's switch, saying exactly what it reads and writes.")
        }
    }
}

/// The per-type write statuses reported after a ``HealthKitServicing/requestAuthorization(for:)``
/// prompt.
///
/// Read statuses are deliberately absent: HealthKit never reveals read authorization, so write
/// status is the only signal Fernlet can surface. Keys are HealthKit type identifier strings.
public struct AuthorizationOutcome {
    /// Write (share) status per HealthKit type identifier for the capability just requested.
    public let writeStatuses: [String: HKAuthorizationStatus]

    public init(writeStatuses: [String: HKAuthorizationStatus]) {
        self.writeStatuses = writeStatuses
    }
}

/// The body-profile fields Fernlet can import from Apple Health (age, sex, height, weight), each
/// optional because Health may hold any subset.
///
/// Returned by ``HealthKitServicing/loadBodyProfile()`` (and, raw, by
/// ``HealthKitAuthorizationViewModel/importBodyProfile()``). Since 2026-09-23 the app keeps it
/// DEVICE-LOCAL and lays it over the profile the user typed — it is never written into the synced
/// settings; ``applying(to:)`` supplies the bounds; the field-count helpers drive the settings
/// messaging about what was imported versus what stays manual.
public struct HealthBodyProfile {
    public var age: Int?
    public var sex: BiologicalSex?
    public var heightInches: Double?
    public var weightPounds: Double?

    public init(age: Int? = nil, sex: BiologicalSex? = nil, heightInches: Double? = nil, weightPounds: Double? = nil) {
        self.age = age
        self.sex = sex
        self.heightInches = heightInches
        self.weightPounds = weightPounds
    }

    /// How many of the four fields Health actually supplied.
    public var appliedFieldCount: Int {
        [age != nil, sex != nil, heightInches != nil, weightPounds != nil].filter { $0 }.count
    }

    /// Names of the fields Health did not supply, as plain English tokens. Display goes through
    /// ``missingFieldDisplayNames``.
    public var missingFieldNames: [String] {
        var names: [String] = []
        if age == nil { names.append("age") }
        if sex == nil { names.append("sex") }
        if heightInches == nil { names.append("height") }
        if weightPounds == nil { names.append("weight") }
        return names
    }

    /// The localized names of the fields Health did not supply, for the "manual settings remain for
    /// …" message, in the same order as ``missingFieldNames``.
    public var missingFieldDisplayNames: [String] {
        var names: [String] = []
        if age == nil {
            names.append(String(localized: "health.bodyField.age", defaultValue: "age", bundle: .module,
                                comment: "A body-profile field Apple Health did not supply, listed mid-sentence."))
        }
        if sex == nil {
            names.append(String(localized: "health.bodyField.sex", defaultValue: "sex", bundle: .module,
                                comment: "A body-profile field Apple Health did not supply (biological sex), listed mid-sentence."))
        }
        if heightInches == nil {
            names.append(String(localized: "health.bodyField.height", defaultValue: "height", bundle: .module,
                                comment: "A body-profile field Apple Health did not supply, listed mid-sentence."))
        }
        if weightPounds == nil {
            names.append(String(localized: "health.bodyField.weight", defaultValue: "weight", bundle: .module,
                                comment: "A body-profile field Apple Health did not supply, listed mid-sentence."))
        }
        return names
    }

    /// Overlays the Health-supplied fields onto an existing nutrition profile, leaving absent
    /// fields untouched.
    ///
    /// - Important: Values are clamped to Fernlet's supported ranges (age 13–100, height 48–84 in,
    ///   weight 70–500 lb) so an outlier Health sample cannot push the profile out of bounds.
    public func applying(to profile: UserNutritionProfile) -> UserNutritionProfile {
        var updated = profile
        if let age { updated.age = min(max(age, 13), 100) }
        if let sex { updated.sex = sex }
        if let heightInches { updated.heightInches = min(max(heightInches, 48), 84) }
        if let weightPounds { updated.weightPounds = min(max(weightPounds, 70), 500) }
        return updated
    }
}

/// A point-in-time view of the integration's availability and every capability's per-type write
/// status, taken without prompting.
///
/// Produced by ``HealthKitServicing/currentAuthorizationSnapshot()``; consumed by the settings
/// screens (status labels via `HKAuthorizationStatus.fernletLabel`) and by
/// ``WorkoutHealthKitSync``'s authorization gate. `isAvailable` folds in the master toggle, not
/// just device capability — a snapshot from a disabled integration reports unavailable.
public struct AuthorizationSnapshot {
    /// True only when the device has a Health store AND the master integration toggle is on.
    public let isAvailable: Bool
    /// Write (share) status per HealthKit type identifier, across all capabilities' share types.
    public let writeStatuses: [String: HKAuthorizationStatus]

    public init(isAvailable: Bool, writeStatuses: [String: HKAuthorizationStatus]) {
        self.isAvailable = isAvailable
        self.writeStatuses = writeStatuses
    }

    /// Write status for one HealthKit type identifier, or nil when the type is not a share type.
    public func status(for identifier: String) -> HKAuthorizationStatus? {
        writeStatuses[identifier]
    }
}

/// Static lookup of which write-type identifiers each capability's settings row should display
/// status for.
///
/// Purely presentational: the Settings sheet uses it to resolve which ``AuthorizationSnapshot``
/// entries belong to a capability's row. Read-only capabilities (body/activity context) return an
/// empty list since HealthKit exposes no read status to show.
public struct HealthAuthorizationPresentation {
    /// The HealthKit type identifiers whose write status represents this capability in the UI.
    /// Note the workout-logging list shows the energy, distance and effort sample types, not the workout
    /// type itself.
    public static func writeTypeIdentifiers(for capability: HealthCapability) -> [String] {
        switch capability {
        case .bodyProfile:
            [
                HKQuantityTypeIdentifier.height.rawValue,
                HKQuantityTypeIdentifier.bodyMass.rawValue
            ]
        case .cycleTracking:
            [
                HKCategoryTypeIdentifier.menstrualFlow.rawValue,
                HKQuantityTypeIdentifier.basalBodyTemperature.rawValue,
                HKCategoryTypeIdentifier.cervicalMucusQuality.rawValue,
                HKCategoryTypeIdentifier.intermenstrualBleeding.rawValue,
                HKCategoryTypeIdentifier.ovulationTestResult.rawValue
            ]
        case .bodyContext, .activityContext:
            []
        case .workoutLogging:
            [
                HKQuantityTypeIdentifier.activeEnergyBurned.rawValue,
                HKQuantityTypeIdentifier.distanceWalkingRunning.rawValue,
                HKQuantityTypeIdentifier.distanceCycling.rawValue,
                HKQuantityTypeIdentifier.distanceSwimming.rawValue,
                HKQuantityTypeIdentifier.distanceRowing.rawValue,
                HKQuantityTypeIdentifier.workoutEffortScore.rawValue
            ]
        case .mindfulness:
            [HKCategoryTypeIdentifier.mindfulSession.rawValue]
        case .intimateLogging:
            [HKCategoryTypeIdentifier.sexualActivity.rawValue]
        }
    }
}

/// Errors thrown by ``HealthKitService`` and its conformance seams.
///
/// Every case carries a user-presentable `errorDescription`. On the READ side,
/// `healthDataUnavailable` doubles as the deliberate "gate closed" error for the master-toggle and
/// per-capability opt-in guards, not only for devices without a Health store; on the WRITE side a
/// closed Fernlet switch is ``sharingTurnedOff`` (2026-09-23), so the refusal can say what happened.
public enum HealthKitServiceError: LocalizedError {
    /// The device has no Health store, or an integration/capability gate is closed.
    case healthDataUnavailable
    /// HealthKit returned no type object for this identifier (should not happen on supported OS
    /// versions; carries the identifier for diagnostics).
    case missingHealthType(String)
    /// `disableIntegration()` was invoked on a `HealthKitService` with no concrete cache clearer
    /// installed. Disable fails closed rather than silently leaving opted-out clinical data behind.
    case cacheClearerUnavailable
    /// A body measurement offered for writing was zero, negative, or not finite. Refused at entry
    /// rather than stored as a nonsense clinical sample under Fernlet's name.
    case invalidMeasurement
    /// A write into Apple Health was refused because Fernlet's own sharing is off — the master
    /// Health switch, or the switch for this kind of data. Nothing reached Health. Distinct from
    /// ``healthDataUnavailable`` so a caller (and the user) can tell "you turned this off" from
    /// "this device has no Health".
    case sharingTurnedOff

    /// Package source, so every lookup passes `bundle: .module`: without it the resolution goes to
    /// `Bundle.main`, finds nothing, and silently renders the English `defaultValue` forever.
    public var errorDescription: String? {
        switch self {
        case .sharingTurnedOff:
            String(localized: "health.error.sharingTurnedOff",
                   defaultValue: "Sharing with Apple Health is turned off in Fernlet, so nothing was saved to Health. You can turn it on in Settings › Health.",
                   bundle: .module,
                   comment: "Shown when Fernlet refused to write to Apple Health because the user turned Fernlet's Health sharing off (the master switch or this kind of data). Nothing was written.")
        case .healthDataUnavailable:
            String(localized: "health.error.healthDataUnavailable",
                   defaultValue: "Health data is not available on this device.",
                   bundle: .module,
                   comment: "Shown when the device has no Health store, or when a Fernlet Health opt-in gate is closed.")
        case .missingHealthType(let identifier):
            String(localized: "health.error.missingHealthType",
                   defaultValue: "Fernlet could not create the HealthKit type for \(identifier).",
                   bundle: .module,
                   comment: "Diagnostic shown when HealthKit returns no type object for an identifier. The argument is Apple's untranslated type identifier and must stay verbatim.")
        case .cacheClearerUnavailable:
            String(localized: "health.error.cacheClearerUnavailable",
                   defaultValue: "Fernlet could not clear cached HealthKit values, so it did not disable HealthKit. Please try again.",
                   bundle: .module,
                   comment: "Shown when turning Health off failed. The causal 'so it did not disable' is load-bearing: disabling fails closed rather than leaving opted-out data behind, and the user needs to know it is still on.")
        case .invalidMeasurement:
            String(localized: "health.error.invalidMeasurement",
                   defaultValue: "Those height and weight values do not look right, so Fernlet did not save them to Health.",
                   bundle: .module,
                   comment: "Shown when an offered body measurement was zero, negative or not finite, so nothing was written to Apple Health.")
        }
    }
}

/// The thin `HKHealthStore` seam ``HealthKitService`` routes its store operations through.
///
/// Exists so tests can substitute a fake store: `SystemHealthKitStoreController` is the
/// production conformer (a pure pass-through to `HKHealthStore`), and the disable/delete-all test
/// suites inject recorders. All `HKQuery` execution passes through this seam so cancellation can
/// stop the concrete query and tests can verify that lifecycle.
///
/// `@MainActor` is spelled out even though it is this module's default isolation: the seam is
/// only ever driven by the `@MainActor` ``HealthKitService``, and every conformer (the production
/// pass-through and the test recorders, whose mutable call logs rely on it) is main-actor
/// isolated. Left implicit, the compiler treats the `async` requirements as nonisolated for
/// witness checking and flags the non-Sendable `NSPredicate` in `deleteObjects(of:predicate:)`
/// as crossing into a main-actor implementation.
@MainActor
public protocol HealthKitStoreControlling: AnyObject {
    /// Presents the system authorization sheet for the given share/read type sets.
    func requestAuthorization(toShare shareTypes: Set<HKSampleType>, read readTypes: Set<HKObjectType>) async throws
    /// Whether a sheet for these type sets would be shown (`HKHealthStore.statusForAuthorizationRequest`),
    /// without prompting. Conformers answer `.unknown` when the store cannot say.
    func authorizationRequestStatus(toShare shareTypes: Set<HKSampleType>, read readTypes: Set<HKObjectType>) async -> HKAuthorizationRequestStatus
    /// Write (share) status for a type; non-sample types report `.notDetermined`.
    func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus
    /// Starts a query on the underlying store.
    func execute(_ query: HKQuery)
    /// Stops a long-running query.
    func stop(_ query: HKQuery)
    /// Saves samples to the underlying store.
    func save(_ samples: [HKObject]) async throws
    /// Builds and saves one workout with `HKWorkoutBuilder` — collection over the record's span, its
    /// energy/distance samples, its pauses, then its metadata — and links its effort rating, returning the
    /// saved workout's UUID. A rating that cannot be linked never loses the workout.
    ///
    /// On the seam (2026-09-23) rather than built inline in the service, for two reasons: it is the
    /// ONLY write that did not pass through ``save(_:)``, so the service's write gate could not be
    /// shown to cover it, and a test could not observe it at all (the builder talked to the real
    /// store). Callers are gated; this is the raw write.
    func saveWorkout(_ record: HealthWorkoutRecord) async throws -> UUID
    /// Deletes specific fetched samples from the underlying store.
    func delete(_ samples: [HKSample]) async throws
    /// Bulk-deletes objects of one type matching a predicate. Needed for "delete everything": deleting
    /// by fetched sample requires read authorization, but a user may have granted write-only — so
    /// Fernlet could have written samples it cannot read back and therefore cannot delete one-by-one.
    /// `HKHealthStore.deleteObjects(of:predicate:)` deletes only the caller's OWN samples regardless.
    ///
    /// - Returns: How many objects were deleted (HealthKit's own count) — what tells a cycle edit
    ///   whether it really removed an older Apple Health copy (period-data design 2026-09-30, §6.3).
    @discardableResult
    func deleteObjects(of type: HKObjectType, predicate: NSPredicate) async throws -> Int
}

/// Production ``HealthKitStoreControlling`` conformer: a direct pass-through to `HKHealthStore`.
///
/// Internal by design — callers construct a ``HealthKitService`` and this wrapper is created for
/// them; only tests ever supply a different controller. Non-sample types silently degrade
/// (`.notDetermined` status, no-op bulk delete) to match the seam's contract.
final class SystemHealthKitStoreController: HealthKitStoreControlling {
    private let healthStore: HKHealthStore

    init(healthStore: HKHealthStore) {
        self.healthStore = healthStore
    }

    func requestAuthorization(toShare shareTypes: Set<HKSampleType>, read readTypes: Set<HKObjectType>) async throws {
        try await healthStore.requestAuthorization(toShare: shareTypes, read: readTypes)
    }

    func authorizationRequestStatus(toShare shareTypes: Set<HKSampleType>, read readTypes: Set<HKObjectType>) async -> HKAuthorizationRequestStatus {
        do {
            return try await healthStore.statusForAuthorizationRequest(toShare: shareTypes, read: readTypes)
        } catch {
            // R7: named, and answered with the value every caller treats as "do not auto-prompt".
            FernletAuditLog.log("healthkit.requestStatus.failed", context: ["error": String(describing: error)])
            return .unknown
        }
    }

    func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus {
        guard let sampleType = type as? HKSampleType else { return .notDetermined }
        return healthStore.authorizationStatus(for: sampleType)
    }

    func execute(_ query: HKQuery) {
        healthStore.execute(query)
    }

    func stop(_ query: HKQuery) {
        healthStore.stop(query)
    }

    func save(_ samples: [HKObject]) async throws {
        try await healthStore.save(samples)
    }

    func saveWorkout(_ record: HealthWorkoutRecord) async throws -> UUID {
        let builder = HKWorkoutBuilder(healthStore: healthStore, configuration: record.configuration, device: .local())
        try await Self.beginCollection(for: builder, at: record.span.start)
        if !record.samples.isEmpty {
            try await Self.add(record.samples, to: builder)
        }
        let events = record.span.events
        if !events.isEmpty {
            try await builder.addWorkoutEvents(events)
        }
        try await builder.addMetadata(record.metadata)
        try await Self.endCollection(for: builder, at: record.span.end)
        guard let saved = try await builder.finishWorkout() else {
            throw HealthKitServiceError.healthDataUnavailable
        }
        if let effort = record.effort { await relate(effort, to: saved) }
        return saved.uuid
    }

    /// Links an effort rating to the workout just saved. The workout is already in Apple Health, so a failure
    /// is named (R7) and left: throwing would leave the row unstamped and save it a second time.
    private func relate(_ effort: HKQuantitySample, to workout: HKWorkout) async {
        do {
            try await healthStore.relateWorkoutEffortSample(effort, with: workout, activity: nil)
        } catch {
            FernletAuditLog.log("healthkit.workout.effort.failed", context: ["error": String(describing: error)])
        }
    }

    func delete(_ samples: [HKSample]) async throws {
        try await healthStore.delete(samples)
    }

    /// Bridges `HKWorkoutBuilder.beginCollection` to `async`, treating a `false` without an error as
    /// unavailable.
    private static func beginCollection(for builder: HKWorkoutBuilder, at startDate: Date) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            builder.beginCollection(withStart: startDate) { success, error in
                Self.resume(continuation, success: success, error: error)
            }
        }
    }

    /// Bridges `HKWorkoutBuilder.add(_:)` to `async`.
    private static func add(_ samples: [HKSample], to builder: HKWorkoutBuilder) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            builder.add(samples) { success, error in
                Self.resume(continuation, success: success, error: error)
            }
        }
    }

    /// Bridges `HKWorkoutBuilder.endCollection` to `async`.
    private static func endCollection(for builder: HKWorkoutBuilder, at endDate: Date) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            builder.endCollection(withEnd: endDate) { success, error in
                Self.resume(continuation, success: success, error: error)
            }
        }
    }

    /// Resumes a builder continuation exactly once: the error if there is one, success, or
    /// ``HealthKitServiceError/healthDataUnavailable`` for a bare `false`.
    nonisolated private static func resume(
        _ continuation: CheckedContinuation<Void, Error>,
        success: Bool,
        error: Error?
    ) {
        if let error {
            continuation.resume(throwing: error)
        } else if success {
            continuation.resume()
        } else {
            continuation.resume(throwing: HealthKitServiceError.healthDataUnavailable)
        }
    }

    func deleteObjects(of type: HKObjectType, predicate: NSPredicate) async throws -> Int {
        guard let sampleType = type as? HKSampleType else { return 0 }
        return try await healthStore.deleteObjects(of: sampleType, predicate: predicate)
    }
}

/// Purges every HealthKit-derived value Fernlet has cached in its own stores.
///
/// The dependency-inversion seam that keeps this gateway off the CloudKitSync/LocalPersistence
/// edge: the real conformer, the app-side `CoreDataHealthKitCacheCleaner`, needs both of those
/// modules and is installed into ``HealthKitService/defaultCacheClearer`` at app launch.
/// ``HealthKitService/disableIntegration()`` fails closed without a conformer — see
/// `NoopHealthKitCacheClearer` for the explicit opt-out.
public protocol HealthKitCacheClearing {
    /// Removes cached HealthKit-derived clinical values from local/synced storage; throwing aborts
    /// the disable so the opt-out never half-applies.
    func clearHealthKitCachedValues() throws
}

/// Explicit "clearing is genuinely not needed" cleaner, for the rare injection where a caller
/// wants `disableIntegration()` to succeed without purging a cache (e.g. a test exercising the
/// non-cache teardown).
///
/// It is **no longer** the implicit default: a ``HealthKitService`` with no
/// clearer installed now fails closed (``HealthKitServiceError/cacheClearerUnavailable``) so an
/// opt-out can never silently leave cached clinical data behind. The real
/// `CoreDataHealthKitCacheCleaner` lives app-side (it needs CloudKitSync's PersistenceController +
/// LocalPersistence's LocalFernletDatabase) and is installed via
/// ``HealthKitService/defaultCacheClearer`` at app launch.
struct NoopHealthKitCacheClearer: HealthKitCacheClearing {
    func clearHealthKitCachedValues() throws {}
}

/// Keychain persistence for the `HKQueryAnchor`s that make Fernlet's anchored queries incremental
/// across launches.
///
/// One keychain item per observed sample type (account `healthKitAnchors.<identifier>`) plus a
/// dedicated item for the workout observation, all under the `com.fernlet.healthkit-anchors`
/// service with after-first-unlock, this-device-only accessibility (anchors are device-local state
/// and must never roam). Anchors are `NSKeyedArchiver`-encoded with secure coding; every operation
/// is best-effort — a corrupt or missing anchor simply restarts the query from scratch.
/// ``HealthKitService/disableIntegration()`` deletes all anchors so a re-enable replays history
/// rather than resuming from a stale position.
public struct HealthKitAnchorKeychain {
    /// Keychain service string shared by every anchor item.
    ///
    /// `nonisolated`: an immutable constant, and it is used as a DEFAULT ARGUMENT (the capability
    /// ledger's test seams) — under the module's MainActor default the strict standalone package
    /// build rejects an isolated static in default-argument position.
    public nonisolated static let service = "com.fernlet.healthkit-anchors"
    /// Account-name prefix for per-sample-type anchors.
    public static let accountPrefix = "healthKitAnchors."
    /// Dedicated account name for the workout observation anchor.
    public static let workoutAnchorKey = "fernlet.healthkit.workoutAnchor"

    /// Keychain account name for one sample type's anchor.
    public static func account(for identifier: String) -> String {
        accountPrefix + identifier
    }

    /// Deletes the stored anchors for every listed sample-type identifier.
    public static func deleteAll(for identifiers: [String]) {
        for identifier in identifiers {
            delete(identifier: identifier)
        }
    }

    public static func delete(identifier: String) {
        deleteRow(account: account(for: identifier))
    }

    public static func deleteWorkoutAnchor() {
        deleteRow(account: workoutAnchorKey)
    }

    /// Deletes one anchor row, auditing a delete that did not take.
    ///
    /// R7: `disableIntegration()`'s contract is that a re-enable REPLAYS history rather than
    /// resuming; a stale anchor left behind by a failed delete silently breaks that, so the failure
    /// is named. Recovery is the caller's: the disable path continues (the anchors it could delete
    /// are gone) and the audit line explains a later partial replay.
    private static func deleteRow(account: String) {
        let status = KeychainItem.deleteReportingStatus(account: account, service: service)
        guard status != errSecSuccess else { return }
        FernletAuditLog.log("healthkit.anchor.deleteFailed", context: ["account": account, "status": "\(status)"])
    }

    public static func loadWorkoutAnchor() -> HKQueryAnchor? {
        decodeAnchor(account: workoutAnchorKey)
    }

    public static func storeWorkoutAnchor(_ anchor: HKQueryAnchor) {
        storeAnchorRow(anchor, account: workoutAnchorKey)
    }

    public static func store(_ data: Data, identifier: String) {
        let account = account(for: identifier)
        let status = KeychainItem.store(data, account: account, service: service,
                                        accessibility: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly)
        guard status != errSecSuccess else { return }
        FernletAuditLog.log("healthkit.anchor.storeFailed", context: ["account": account, "status": "\(status)"])
    }

    public static func loadAnchor(for identifier: String) -> HKQueryAnchor? {
        decodeAnchor(account: account(for: identifier))
    }

    public static func storeAnchor(_ anchor: HKQueryAnchor, for identifier: String) {
        storeAnchorRow(anchor, account: account(for: identifier))
    }

    /// Reads and unarchives one anchor row.
    ///
    /// R7: the unarchive error is caught rather than swallowed. A corrupt row is DELETED as the
    /// recovery — otherwise the query restarts from scratch on every launch and re-decodes the same
    /// corrupt bytes forever, with nothing in the audit trail explaining the repeated replay.
    private static func decodeAnchor(account: String) -> HKQueryAnchor? {
        guard let data = KeychainItem.load(account: account, service: service) else { return nil }
        do {
            return try NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data)
        } catch {
            FernletAuditLog.log("healthkit.anchor.corrupt", context: [
                "account": account, "error": String(describing: error)
            ])
            deleteRow(account: account)
            return nil
        }
    }

    /// Archives and stores one anchor row, auditing an archive or keychain failure.
    ///
    /// R7: a persistently failing anchor write means every launch replays the full history through
    /// the observation handlers; without this line there is nothing to explain the churn.
    private static func storeAnchorRow(_ anchor: HKQueryAnchor, account: String) {
        do {
            let data = try NSKeyedArchiver.archivedData(withRootObject: anchor, requiringSecureCoding: true)
            let status = KeychainItem.store(data, account: account, service: service,
                                            accessibility: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly)
            guard status != errSecSuccess else { return }
            FernletAuditLog.log("healthkit.anchor.storeFailed", context: ["account": account, "status": "\(status)"])
        } catch {
            FernletAuditLog.log("healthkit.anchor.archiveFailed", context: [
                "account": account, "error": String(describing: error)
            ])
        }
    }
}

/// The device-local record of which ``HealthCapability`` system prompts Fernlet has ever shown.
///
/// HealthKit gives apps no way to ask "have I already presented this prompt?", so Fernlet has to
/// remember it — which is the only reason a record naming `intimateLogging` and `cycleTracking`
/// exists at all. Until 2026-08-20 that record was a plaintext `UserDefaults` string array: readable
/// with `defaults read`, carried into unencrypted device backups, and cleared by nothing — not the
/// "delete everything" wipe, not ``HealthKitService/disableIntegration()``. A wiped phone still said
/// the user had enabled intimate logging. It now lives in the keychain with after-first-unlock,
/// this-device-only accessibility (so it never rides a backup) and has a clear on both paths.
///
/// Invariants:
/// - **Nothing caches it.** Every accessor reads the persisted row fresh. Several
///   ``HealthKitAuthorizationViewModel``s and ``HealthKitService``s coexist (the app store's, the
///   Privacy screen's), so an in-memory `Set` held by one of them would survive a ``clear(keychainService:legacyDefaults:)``
///   performed by another, and the next ``record(_:keychainService:legacyDefaults:)`` would re-persist
///   the whole pre-wipe union: the ledger would resurrect itself after the wipe that removed it.
/// - **Frozen storage token.** ``storageKey`` is both the keychain account and the legacy defaults
///   key it drains; renaming it strands the row. The stored bytes are the ``HealthCapability`` raw
///   values sorted and joined by `\n` — frozen too, and unambiguous because a raw value is a Swift
///   identifier and can never contain a newline.
/// - **Failure errs toward forgetting.** An unreadable row reports "never requested", so the app
///   re-prompts (harmless — iOS answers an already-settled prompt immediately) rather than keeping a
///   claim about the user's body it can no longer prove.
///
/// The row is filed under ``HealthKitAnchorKeychain/service`` deliberately: that slot already IS this
/// gateway's device-local keychain state, and a second `com.fernlet.*` service would be one more row
/// for the wipe-coverage tables to carry for no privacy gain.
///
/// - Warning: the clear must stay ACCOUNT-scoped. The anchor rows sharing this service SURVIVE the
///   wipe by design (Docs/PrivacyWipeCoverage.md's deliberate-exceptions table): a reset anchor makes
///   the next anchored query replay Fernlet's whole Health history back into the just-emptied day
///   store, so a `KeychainItem.deleteAll(service:)` "simplification" here would un-stick the wipe it
///   is part of.
///
/// `@MainActor` by the module's default isolation, like ``HealthKitAnchorKeychain``; the underlying
/// keychain calls are `nonisolated` and the isolation is bookkeeping only.
public enum HealthCapabilityRequestLedger {
    /// Keychain account for the ledger row — and the legacy `UserDefaults` key the migration drains.
    /// A FROZEN persisted token: never localize it, never rename it.
    public static let storageKey = "fernlet.healthkit.requested-capabilities"

    /// The capabilities recorded so far, read fresh from the keychain (see the no-caching invariant).
    ///
    /// Drains any pre-keychain plaintext copy first, so the migration needs no launch hook and no
    /// install can keep the plaintext once the ledger has been read once.
    public static func requestedCapabilities(
        keychainService: String = HealthKitAnchorKeychain.service,
        legacyDefaults: UserDefaults = .standard
    ) -> Set<HealthCapability> {
        drainLegacyPlaintextLedger(keychainService: keychainService, legacyDefaults: legacyDefaults)
        guard let data = KeychainItem.load(account: storageKey, service: keychainService) else { return [] }
        return decode(data)
    }

    /// Records that `capability`'s system prompt has been shown.
    ///
    /// Read-modify-write against the PERSISTED row, never a cached set — that is what makes a clear
    /// performed elsewhere in the process stick instead of being undone by the next prompt.
    public static func record(
        _ capability: HealthCapability,
        keychainService: String = HealthKitAnchorKeychain.service,
        legacyDefaults: UserDefaults = .standard
    ) {
        var capabilities = requestedCapabilities(keychainService: keychainService, legacyDefaults: legacyDefaults)
        guard capabilities.insert(capability).inserted else { return }
        persist(capabilities, keychainService: keychainService)
    }

    /// Removes the ledger from both media — the "delete everything" funnel's leg and the second half
    /// of ``HealthKitService/disableIntegration()``.
    ///
    /// - Returns: `true` when the keychain row is gone (a legacy defaults key is removed
    ///   unconditionally and has no failure signal). `false` means a record naming the user's
    ///   intimate logging survived a wipe that promised otherwise, so the caller must report it
    ///   rather than claim a complete delete.
    @discardableResult
    public static func clear(
        keychainService: String = HealthKitAnchorKeychain.service,
        legacyDefaults: UserDefaults = .standard
    ) -> Bool {
        legacyDefaults.removeObject(forKey: storageKey)
        let status = KeychainItem.deleteReportingStatus(account: storageKey, service: keychainService)
        guard status != errSecSuccess else { return true }
        FernletAuditLog.log("healthkit.capabilityLedger.clearFailed", context: ["status": "\(status)"])
        return false
    }

    /// Whether Fernlet has ever prompted for a capability whose grant lets it WRITE samples into
    /// Apple Health.
    ///
    /// Answered from the PERSISTED ledger, so it is still correct with the master toggle off and with
    /// no service instance alive — which is the whole point: it decides whether "delete everything"
    /// offers to clear the samples Fernlet wrote, and the user who turned Health off is exactly the
    /// user who was never offered that before.
    public static func hasEverRequestedWritableCapability(
        keychainService: String = HealthKitAnchorKeychain.service,
        legacyDefaults: UserDefaults = .standard
    ) -> Bool {
        requestedCapabilities(keychainService: keychainService, legacyDefaults: legacyDefaults)
            .contains(where: HealthKitService.writesSamplesToHealth)
    }

    /// Moves any pre-keychain plaintext ledger into the keychain and REMOVES the defaults key.
    ///
    /// Idempotent, and free on every install past the first read: the key is absent, so this is one
    /// in-memory `CFPreferences` lookup. Reads the keychain row directly rather than going back
    /// through ``requestedCapabilities(keychainService:legacyDefaults:)`` — that call is this one's
    /// caller, and Power-of-10 R1 forbids the recursion.
    private static func drainLegacyPlaintextLedger(keychainService: String, legacyDefaults: UserDefaults) {
        guard let rawValues = legacyDefaults.stringArray(forKey: storageKey) else { return }
        legacyDefaults.removeObject(forKey: storageKey)
        var merged = Set(rawValues.compactMap(HealthCapability.init(rawValue:)))
        guard !merged.isEmpty else { return }
        if let existing = KeychainItem.load(account: storageKey, service: keychainService) {
            merged.formUnion(decode(existing))
        }
        persist(merged, keychainService: keychainService)
        FernletAuditLog.log("healthkit.capabilityLedger.migrated", context: ["count": "\(merged.count)"])
    }

    /// Writes the ledger row. An empty set is stored as no row at all — the keychain rejects empty
    /// payloads, and "nothing recorded" and "no row" are the same state by construction.
    private static func persist(_ capabilities: Set<HealthCapability>, keychainService: String) {
        let joined = capabilities.map(\.rawValue).sorted().joined(separator: "\n")
        guard !joined.isEmpty else {
            KeychainItem.delete(account: storageKey, service: keychainService)
            return
        }
        let status = KeychainItem.store(
            Data(joined.utf8),
            account: storageKey,
            service: keychainService,
            accessibility: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        )
        guard status != errSecSuccess else { return }
        // R7: a failed write means the prompt is not remembered, so the settings row keeps offering
        // to request a capability the user already answered. Named rather than dropped.
        FernletAuditLog.log("healthkit.capabilityLedger.storeFailed", context: ["status": "\(status)"])
    }

    /// Parses the frozen `\n`-joined raw-value encoding, discarding tokens no longer in the enum.
    private static func decode(_ data: Data) -> Set<HealthCapability> {
        let rawValues = String(decoding: data, as: UTF8.self).split(separator: "\n")
        return Set(rawValues.compactMap { HealthCapability(rawValue: String($0)) })
    }
}

/// Outcome of ``HealthKitService/deleteAllAuthoredSamples()``.
///
/// An enum rather than `Bool` because the
/// two failure modes need DIFFERENT messages from the "delete everything" funnel: `.failed` invites a
/// retry, while `.accessRevoked` cannot be fixed by retrying — once the user revokes Fernlet's share
/// access, only the Health app can remove the samples Fernlet wrote earlier.
public enum AuthoredSampleDeleteOutcome: Sendable {
    /// Every writable type cleared, or was an expected no-op skip (nothing of Fernlet's to delete).
    case complete
    /// At least one type hit an unexpected error — Fernlet-authored samples were left behind.
    case failed
    /// No unexpected errors, but at least one type refused with `.errorAuthorizationDenied`: the user
    /// revoked Fernlet's share access, so samples it wrote may remain in Health and Fernlet cannot
    /// remove them.
    case accessRevoked
}

/// Bridges one *one-shot* `HKQuery` to `async`/`await`, adding the cancellation HealthKit's
/// callback API does not provide. Used only by `HealthKitService.executeOneShot(_:)`.
///
/// Single-use by construction: `executeOneShot` builds a fresh instance per query, so `run` is
/// called at most once and the retained `query`/`continuation` describe that one operation.
///
/// - **Exactly-once resumption:** `isFinished` guards both `finish(with:)` and `cancel()`, so the
///   `CheckedContinuation` is resumed exactly once even when HealthKit delivers a result *after*
///   the task was cancelled (racing the two would otherwise trap on a double resume).
/// - **The query really stops:** cancellation calls `storeController.stop(_:)` before resuming with
///   `CancellationError`, so an abandoned read leaves nothing executing in the Health store; `run`
///   also re-checks cancellation on both sides of the continuation.
///
/// Concurrency: `@MainActor`, matching the query bookkeeping it owns. HealthKit invokes the
/// completion handler on an arbitrary queue, so both the result path and the `onCancel` handler hop
/// back via `Task { @MainActor in … }` — meaning `finish`/`cancel` can be enqueued in either order,
/// which is precisely what the `isFinished` guard exists to absorb.
@MainActor
private final class CancellableHealthQuery<Value> {
    private let storeController: any HealthKitStoreControlling
    private var query: HKQuery?
    private var continuation: CheckedContinuation<Value, Error>?
    private var isFinished = false

    init(storeController: any HealthKitStoreControlling) {
        self.storeController = storeController
    }

    func run(
        makeQuery: (@escaping (Result<Value, Error>) -> Void) -> HKQuery
    ) async throws -> Value {
        let value = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Value, Error>) in
                guard !Task.isCancelled else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                self.continuation = continuation
                let query = makeQuery { [weak self] result in
                    Task { @MainActor in self?.finish(with: result) }
                }
                self.query = query
                storeController.execute(query)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancel() }
        }
        try Task.checkCancellation()
        return value
    }

    private func finish(with result: Result<Value, Error>) {
        guard !isFinished, let continuation else { return }
        isFinished = true
        self.continuation = nil
        query = nil
        continuation.resume(with: result)
    }

    private func cancel() {
        guard !isFinished else { return }
        isFinished = true
        if let query { storeController.stop(query) }
        query = nil
        let continuation = continuation
        self.continuation = nil
        continuation?.resume(throwing: CancellationError())
    }
}

/// Fernlet's production HealthKit gateway: the single class that talks to `HKHealthStore` for
/// authorization, observation, daily-context reads, workout/cycle/intimacy/mindfulness writes, and
/// the fail-closed integration disable.
///
/// The concrete ``HealthKitServicing`` conformer, and (via the `PeriodHealthKitServicing`
/// extension below) the cycle-event seam `PeriodTrackerStore` in the sealed `PrivateHealthStore`
/// module consumes — the one dependency edge that puts this module on the protected side of the S3
/// wall's DAG. Several instances coexist at runtime (the app store's, the Privacy settings
/// screen's, previews'), so cross-instance state deliberately lives outside the instance:
///
/// - **Gating:** almost every read first checks `isIntegrationEnabled`, which re-reads the
///   `healthKitMasterEnabled` flag live from the keychain-backed `StoragePreferencesStore` (never a
///   cached copy) so a toggle flipped by a *different* instance takes effect immediately; the
///   stress path additionally enforces its per-capability opt-in itself. Every WRITE into Health
///   passes `requireWriteSharing(_:)` first — master switch AND that kind's own switch, read live
///   (2026-09-23, "with Fernlet's Health toggle off, Fernlet writes nothing to Apple Health") — and
///   reaches the store only through ``save(_:)`` or the workout seam
///   (`HealthKitWriteGateTests` pins both). Removing Fernlet's OWN samples at the user's request is
///   deliberately not switch-gated; see ``delete(_:)``.
/// - **Persistence:** query anchors go through ``HealthKitAnchorKeychain``; preferences through
///   `StoragePreferencesStore`; the one-time workout backfill marker through `UserDefaults`.
///   Clinical samples live only in HealthKit — this class caches nothing itself.
/// - **Provenance:** app-authored workout samples are stamped with `fernlet.workoutID` (plus the
///   sync identifier) via ``makeMetadata(for:)``, which is what lets ``WorkoutHealthKitSync`` and
///   ``deleteWorkout(fernletWorkoutID:)`` find only Fernlet's own samples later.
/// - **Fail-closed disable:** ``disableIntegration()`` refuses to run without a
///   ``HealthKitCacheClearing`` conformer (instance-injected or the app-installed
///   ``defaultCacheClearer``) so opting out can never leave cached clinical values behind; every
///   enable/disable step is logged to `FernletAuditLog`.
///
/// Concurrency: `@MainActor` (query bookkeeping and preferences are main-actor state); HealthKit's
/// `@Sendable` completion handlers hop back via `Task { @MainActor in … }`, and the pure
/// type-lookup/metadata statics are `nonisolated`. The target compiles in Swift 5 language mode
/// specifically to keep those handler captures legal (see `Package.swift`). Failure mode for
/// closed gates and missing types is ``HealthKitServiceError``; observation callbacks silently
/// drop query errors (best-effort delivery).
@MainActor
public final class HealthKitService: HealthKitServicing {
    /// App-installed default cache cleaner. The concrete `CoreDataHealthKitCacheCleaner`
    /// lives in the app target (it needs CloudKitSync + LocalPersistence), so the app
    /// sets this provider at launch before any HealthKitService is constructed, keeping this
    /// gateway off the CloudKitSync/LocalPersistence edge. It is `nil` until then: a service
    /// constructed before the app wires it (a `#Preview`, a test, the share extension, a future
    /// early-launch path) has **no** clearer, and `disableIntegration()` fails closed rather than
    /// silently skipping the purge of cached HealthKit-derived clinical values.
    public static var defaultCacheClearer: HealthKitCacheClearing?

    /// The underlying Health store, retained for synchronous characteristic reads, workout-builder
    /// construction, and HealthKit APIs that are not `HKQuery` operations.
    ///
    /// R6: `private`, not `public` — every consumer is an extension in THIS file, and
    /// same-file extensions can read a private member. Nothing outside the file referenced it, so
    /// exposing the raw store module-wide (and to every app target) bought nothing.
    private let healthStore: HKHealthStore
    /// The seam all authorization/observation/save/delete traffic routes through (testable).
    private let storeController: HealthKitStoreControlling
    /// Optional: `nil` means "no clearer installed" → `disableIntegration()` throws rather than
    /// flipping the master switch off while leaving cached clinical data behind (fail-closed).
    private let cacheCleaner: HealthKitCacheClearing?
    /// Keychain-backed preferences access; the master toggle and per-capability opt-ins are always
    /// re-read live from here, never cached (see `isIntegrationEnabled`).
    private let preferencesStore: StoragePreferencesStore
    /// Keychain slot holding the ``HealthCapabilityRequestLedger`` this service clears on disable.
    ///
    /// Injectable purely for test isolation: several suites share one process, and a fixture that
    /// wrote the production row would have every other suite's `disableIntegration()` delete it
    /// mid-test. Production always uses ``HealthKitAnchorKeychain/service``.
    private let capabilityLedgerKeychainService: String
    /// Defaults suite holding any pre-keychain plaintext ledger, cleared alongside the keychain row.
    /// Injectable for the same reason as ``capabilityLedgerKeychainService``.
    private let capabilityLedgerDefaults: UserDefaults
    /// The single long-lived workout anchored query, if observation is running.
    private var workoutObservationQuery: HKAnchoredObjectQuery?
    /// Every currently executing long-lived query, so disable can stop them all.
    private var activeQueries: [HKQuery] = []
    /// The live per-type anchored query, keyed by sample-type identifier.
    ///
    /// R3: `startObserving` dedupes its REGISTRATIONS by type, but the query it launches used to be
    /// appended unconditionally — so a second `startObserving` for a type (or an `enableIntegration()`
    /// that restarts every registration) left the previous query running: `activeQueries` grew and
    /// each sample arrived N times. Keying the live query by type makes the replacement explicit.
    private var activeQueriesByType: [String: HKQuery] = [:]
    /// Registered per-type observation handlers, kept so ``enableIntegration()`` can restart the
    /// anchored queries after a disable/enable cycle.
    private var observationRegistrations: [String: (type: HKSampleType, handler: (HKAnchoredObjectQuery, [HKSample], [HKDeletedObject]) -> Void)] = [:]
    /// Foreground-only change observers used by the app shell to refresh daily context when Health
    /// changes. They carry no sample payload, avoiding the retained/unbounded anchored-query replay
    /// that made tab switching grow memory on a physical device.
    private var changeQueriesByType: [String: HKObserverQuery] = [:]
    private var changeObservationRegistrations: [String: (type: HKSampleType, handler: (HKSampleType) -> Void)] = [:]

    /// Creates a service over the given (or a fresh) Health store.
    ///
    /// - Parameters:
    ///   - healthStore: The Health store to read and write through; defaults to a fresh
    ///     `HKHealthStore`.
    ///   - storeController: Test seam; defaults to the pass-through `SystemHealthKitStoreController`.
    ///   - cacheCleaner: Falls back to ``defaultCacheClearer`` *as of construction*; ``disableIntegration()``
    ///     re-checks the static at call time to close the construction-order window.
    ///   - preferencesStore: Keychain preferences access; defaults to a fresh store on the standard service.
    ///   - capabilityLedgerKeychainService: Slot for the ``HealthCapabilityRequestLedger`` that
    ///     ``disableIntegration()`` clears. Test-isolation seam only — see the property.
    ///   - capabilityLedgerDefaults: Defaults suite carrying the ledger's legacy plaintext copy.
    ///     Test-isolation seam only.
    public init(
        healthStore: HKHealthStore = HKHealthStore(),
        storeController: HealthKitStoreControlling? = nil,
        cacheCleaner: HealthKitCacheClearing? = nil,
        preferencesStore: StoragePreferencesStore? = nil,
        capabilityLedgerKeychainService: String = HealthKitAnchorKeychain.service,
        capabilityLedgerDefaults: UserDefaults = .standard
    ) {
        self.healthStore = healthStore
        self.storeController = storeController ?? SystemHealthKitStoreController(healthStore: healthStore)
        self.cacheCleaner = cacheCleaner ?? Self.defaultCacheClearer
        self.preferencesStore = preferencesStore ?? StoragePreferencesStore()
        self.capabilityLedgerKeychainService = capabilityLedgerKeychainService
        self.capabilityLedgerDefaults = capabilityLedgerDefaults
    }

    public func isHealthDataAvailable() -> Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    public func isCapabilityRequestedAndEnabled(_ capability: HealthCapability) -> Bool {
        requestedAndEnabledCapabilities(from: [capability]).contains(capability)
    }

    public func requestedAndEnabledCapabilities(
        from capabilities: Set<HealthCapability>
    ) -> Set<HealthCapability> {
        guard isIntegrationEnabled, !capabilities.isEmpty else { return [] }
        // Live, like the master switch (`isIntegrationEnabled`): this instance's store copy is loaded once at launch,
        // and "Stop sharing" on Settings › Health writes through the app's own store, a different instance. Reading
        // the frozen copy kept the app reading that kind until relaunch (state-map gap `health-access-card#0`).
        let preferences = StoragePreferencesStore.currentPreferences(service: preferencesStore.keychainService)
        let requested = HealthCapabilityRequestLedger.requestedCapabilities(
            keychainService: capabilityLedgerKeychainService,
            legacyDefaults: capabilityLedgerDefaults
        )
        return Set(capabilities.filter { capability in
            requested.contains(capability)
                && preferences.healthKitCapabilityEnabled[capability.rawValue] == true
        })
    }

    private func executeOneShot<Value>(
        _ makeQuery: (@escaping (Result<Value, Error>) -> Void) -> HKQuery
    ) async throws -> Value {
        let operation = CancellableHealthQuery<Value>(storeController: storeController)
        return try await operation.run(makeQuery: makeQuery)
    }

    /// Presents the system prompt for one capability's share/read types; integration-gated, and
    /// reports only write statuses (HealthKit hides read authorization).
    public func requestAuthorization(for capability: HealthCapability) async throws -> AuthorizationOutcome {
        guard isIntegrationEnabled else { throw HealthKitServiceError.healthDataUnavailable }
        let types = try Self.types(for: capability)
        try await storeController.requestAuthorization(toShare: types.share, read: types.read)
        return AuthorizationOutcome(writeStatuses: writeStatuses(for: types.share))
    }

    /// Whether ``requestAuthorization(for:)`` would actually show the system sheet for `capability`.
    ///
    /// Not integration-gated: like ``currentAuthorizationSnapshot()`` it reads only HealthKit's own
    /// bookkeeping about Fernlet's past answers — never a sample — and the one caller (the
    /// first-workout offer) asks it precisely while Fernlet's Health may still be off. `.unknown` on
    /// a device without Health or a capability whose types do not resolve.
    public func authorizationRequestStatus(for capability: HealthCapability) async -> HKAuthorizationRequestStatus {
        guard isHealthDataAvailable() else { return .unknown }
        let types: (share: Set<HKSampleType>, read: Set<HKObjectType>)
        do {
            types = try Self.types(for: capability)
        } catch {
            FernletAuditLog.log("healthkit.requestStatus.typesUnavailable", context: ["capability": capability.rawValue])
            return .unknown
        }
        return await storeController.authorizationRequestStatus(toShare: types.share, read: types.read)
    }

    /// Deletes every HealthKit sample Fernlet itself wrote, across every type it can write.
    ///
    /// Scoped by `HKSource.default()` — the current app — so it can only ever remove Fernlet's own
    /// samples. HealthKit does not permit deleting another app's data, and entries the user logged in
    /// Health or another app are untouched. That limit is the reason the delete dialog says the rest of
    /// Apple Health is theirs to clear.
    ///
    /// Best-effort per type: a type Fernlet was never authorized to share throws, and one unauthorized
    /// type must not abort the whole wipe.
    ///
    /// Returns HOW the wipe ended, not just whether — the two failure modes need different messages.
    /// The old `try?` swallowed every failure and returned Void, so the "delete everything" funnel —
    /// which promises these samples are gone — could report success while an unexpected error left
    /// Fernlet-authored samples behind. A never-granted / no-data / no-Health-store error is not a
    /// failure to report: nothing of Fernlet's was left behind. `.errorAuthorizationDenied` is neither
    /// a skip nor a plain failure: samples written BEFORE the user revoked share access remain in
    /// Health, and no retry from Fernlet can remove them — only the Health app can, so the caller must
    /// say that rather than report a false success (the old skip) or invite a doomed retry.
    ///
    /// Precedence when both occur: `.failed` wins — an unexpected error is retryable, and its generic
    /// label still tells the user Health entries remain.
    public func deleteAllAuthoredSamples() async -> AuthoredSampleDeleteOutcome {
        var sawUnexpectedFailure = false
        var shareTypes: Set<HKSampleType> = []
        // R7: a capability whose types fail to resolve must NOT be silently dropped from the wipe —
        // that is the "report success while data remains" mode this function exists to prevent. Its
        // recovery is to fail the whole sweep as retryable, and to say which capability was skipped.
        for capability in HealthCapability.allCases {
            do {
                shareTypes.formUnion(try Self.types(for: capability).share)
            } catch {
                FernletAuditLog.log("healthkit.deleteAll.typeUnavailable", context: [
                    "capability": capability.rawValue, "error": String(describing: error)
                ])
                sawUnexpectedFailure = true
            }
        }
        let ownSamples = HKQuery.predicateForObjects(from: HKSource.default())
        var sawRevokedAccess = false
        for type in shareTypes {
            do {
                try await storeController.deleteObjects(of: type, predicate: ownSamples)
            } catch let error as HKError where Self.isExpectedDeleteSkip(error) {
                // Never-granted type, nothing matching the predicate, or Health unavailable on this
                // device: nothing Fernlet wrote was left behind, not a failure. Keep clearing the rest.
                continue
            } catch let error as HKError where error.code == .errorAuthorizationDenied {
                // Revoked share access: samples Fernlet wrote before the revocation may remain, and
                // Fernlet can no longer reach them. Tracked separately so the funnel can point the
                // user at the Health app instead of reporting the wipe complete.
                sawRevokedAccess = true
            } catch {
                // An unexpected error genuinely left authored samples behind — the one leg that used to
                // hide this. Record it but keep going so one bad type can't abort the rest of the wipe.
                sawUnexpectedFailure = true
            }
        }
        if sawUnexpectedFailure { return .failed }
        if sawRevokedAccess { return .accessRevoked }
        return .complete
    }

    /// A per-type delete error that provably left nothing of Fernlet's behind is an EXPECTED skip, not
    /// a failure: `.errorNoData` means the authored-samples predicate matched nothing (the NORMAL case
    /// for a type Fernlet was authorized for but never wrote to — a no-match delete left nothing behind
    /// by definition), `.errorAuthorizationNotDetermined` means the type was never granted at all, and
    /// `.errorHealthDataUnavailable` means this device has no Health store. Reporting any of these would
    /// cry wolf on the delete dialog just as surely as swallowing a real failure would lie on it.
    ///
    /// `.errorAuthorizationDenied` is deliberately NOT here: a user who let Fernlet write samples and
    /// then revoked its share access still has those samples in Health, so treating denial as a skip
    /// reports a wipe complete while the data remains — the exact silent-failure mode this funnel
    /// exists to prevent. Denial surfaces as `.accessRevoked` instead.
    private static func isExpectedDeleteSkip(_ error: HKError) -> Bool {
        switch error.code {
        case .errorNoData, .errorAuthorizationNotDetermined, .errorHealthDataUnavailable:
            return true
        default:
            return false
        }
    }

    /// Snapshot of the master gate (`isAvailable` folds the keychain toggle in, not just device
    /// capability) plus every capability's per-type write status, without prompting.
    public func currentAuthorizationSnapshot() -> AuthorizationSnapshot {
        let shareTypes = HealthCapability.allCases.flatMap { capability in
            (try? Self.types(for: capability).share) ?? []
        }
        return AuthorizationSnapshot(
            isAvailable: isIntegrationEnabled,
            writeStatuses: writeStatuses(for: Set(shareTypes))
        )
    }

    public func startObserving(_ type: HKSampleType, handler: @escaping (HKAnchoredObjectQuery, [HKSample], [HKDeletedObject]) -> Void) async throws {
        guard isIntegrationEnabled else { throw HealthKitServiceError.healthDataUnavailable }
        observationRegistrations[type.identifier] = (type, handler)
        startAnchoredQuery(for: type, handler: handler)
    }

    /// Registers one bounded, payload-free foreground observer per sample type represented by the
    /// requested capabilities. Re-registering replaces the old query instead of accumulating one
    /// observer per view lifecycle. The callback means only "Health changed"; callers coalesce it
    /// and perform the one current-value read they need.
    public func startObservingChanges(
        for capabilities: Set<HealthCapability>,
        handler: @escaping (HKSampleType) -> Void
    ) throws {
        guard isIntegrationEnabled else { throw HealthKitServiceError.healthDataUnavailable }
        let eligible = requestedAndEnabledCapabilities(from: capabilities)
        let sampleTypes = try Self.sampleTypes(for: eligible)
        reconcileChangeObservers(with: sampleTypes)
        for type in sampleTypes {
            registerChangeObserverIfNeeded(for: type, handler: handler)
        }
    }

    /// Starts (replacing any prior) the anchored workout observation limited to the trailing
    /// 30-day backfill window, resuming from the keychain-persisted anchor. Adds/deletes are
    /// delivered to the handler on the main actor and the new anchor is persisted after each batch.
    public func startObservingWorkouts(handler: @escaping ([HKWorkout], [UUID]) -> Void) async throws {
        guard isIntegrationEnabled else { throw HealthKitServiceError.healthDataUnavailable }
        guard isCapabilityRequestedAndEnabled(.workoutLogging) else {
            stopObservingWorkouts()
            return
        }
        stopObservingWorkouts()

        let workoutType = HKObjectType.workoutType()
        let anchor = HealthKitAnchorKeychain.loadWorkoutAnchor()
        let startDate = Self.workoutBackfillStartDate(referenceDate: .now)
        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: nil, options: [])
        let query = HKAnchoredObjectQuery(
            type: workoutType,
            predicate: predicate,
            anchor: anchor,
            limit: HKObjectQueryNoLimit
        ) { [weak self] query, samples, deletedObjects, newAnchor, error in
            guard self?.isObservationDeliverable(
                error,
                type: workoutType.identifier,
                query: query
            ) == true else { return }
            Self.deliver(workoutSamples: samples, deletedObjects: deletedObjects, anchor: newAnchor, handler: handler)
        }
        query.updateHandler = { [weak self] query, samples, deletedObjects, newAnchor, error in
            guard self?.isObservationDeliverable(
                error,
                type: workoutType.identifier,
                query: query
            ) == true else { return }
            Self.deliver(workoutSamples: samples, deletedObjects: deletedObjects, anchor: newAnchor, handler: handler)
        }
        workoutObservationQuery = query
        activeQueries.append(query)
        storeController.execute(query)
    }

    public func stopObservingWorkouts() {
        guard let query = workoutObservationQuery else { return }
        storeController.stop(query)
        activeQueries.removeAll { $0 === query }
        workoutObservationQuery = nil
    }

    public func recentWorkouts(since anchorDate: Date) async throws -> [HKWorkout] {
        guard isIntegrationEnabled else { throw HealthKitServiceError.healthDataUnavailable }
        let workoutType = HKObjectType.workoutType()
        let predicate = HKQuery.predicateForSamples(withStart: anchorDate, end: nil, options: [])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        return try await executeOneShot { completion in
            HKSampleQuery(sampleType: workoutType, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, samples, error in
                if let error { completion(.failure(error)); return }
                completion(.success(samples?.compactMap { $0 as? HKWorkout } ?? []))
            }
        }
    }

    public func backfillWorkoutsFromHealth(referenceDate: Date = .now) async throws -> [HKWorkout] {
        try await recentWorkouts(since: Self.workoutBackfillStartDate(referenceDate: referenceDate))
    }

    /// The effort ratings (the person's own, and Apple Watch's estimate) related to the workouts of
    /// the trailing backfill window, read with one relationship query.
    ///
    /// `HKWorkoutEffortRelationshipQuery` is long-running by design: its handler is called once with
    /// what exists and again on every change. Only that first answer is wanted, so the query is
    /// stopped as soon as it arrives. Gated like every other workout read. nil on any failure
    /// (including "not asked yet"), which callers treat as "unknown", never as "unrated".
    public func recentWorkoutEffortRatings(referenceDate: Date = .now) async -> [UUID: WorkoutEffortRatings]? {
        guard isIntegrationEnabled, isCapabilityRequestedAndEnabled(.workoutLogging) else { return nil }
        let start = Self.workoutBackfillStartDate(referenceDate: referenceDate)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: nil, options: [])
        do {
            return try await executeOneShot { completion in
                HKWorkoutEffortRelationshipQuery(predicate: predicate, anchor: nil, options: .default) { [weak self] query, relationships, _, error in
                    Task { @MainActor [weak self] in self?.storeController.stop(query) }
                    if let error { completion(.failure(error)); return }
                    completion(.success(WorkoutEffortRatings.byWorkout(relationships ?? [])))
                }
            }
        } catch {
            FernletAuditLog.log("healthkit.workoutEffort.readFailed", context: ["errorType": "\(type(of: error))"])
            return nil
        }
    }

    /// THE sample-write choke point: every sample Fernlet puts into Apple Health outside a workout
    /// passes here, and nothing reaches the store unless sharing is on for the kind of data EACH
    /// sample is (``writeCapability(for:)``; a type Fernlet never shares is refused outright).
    ///
    /// Before 2026-09-23 this checked the master switch only, so a capability the user had stopped
    /// sharing (or never turned on) was still written — and `saveBodyProfileMeasurements` and
    /// `saveWorkout` did not come through here at all. Owner rule: with Fernlet's Health switch off,
    /// or this kind's switch off, Fernlet writes NOTHING to Apple Health.
    public func save(_ samples: [HKObject]) async throws {
        // R5: an empty batch writes nothing, so it touches nothing — not even the gate's audit line.
        guard !samples.isEmpty else { return }
        for capability in try Self.writeCapabilities(for: samples) {
            try requireWriteSharing(capability)
        }
        try await storeController.save(samples)
    }

    /// Deletes specific fetched samples from Health.
    ///
    /// Deliberately NOT gated on Fernlet's sharing switches (decision 2026-09-23): the only callers
    /// remove samples Fernlet itself wrote, at the user's request, HealthKit refuses to delete another
    /// app's data, and a delete puts nothing INTO Health — so "sharing is off" must not strand
    /// Fernlet's own samples, the same stance as ``deleteAllAuthoredSamples()``. (The cycle surfaces
    /// delete through the period seam's own `deleteMirror(recordID:)` and `deleteFernletAuthored(_:)`
    /// since the cutover; a cycle edit no longer deletes anything before its sealed record is saved.)
    public func delete(_ samples: [HKSample]) async throws {
        guard isHealthDataAvailable() else { throw HealthKitServiceError.healthDataUnavailable }
        try await storeController.delete(samples)
    }

    /// The subset of fetched workout samples this app itself wrote, decided by `sourceRevision` — the one
    /// piece of provenance HealthKit stamps and no other app can forge. HealthKit refuses to delete
    /// another app's objects, so an unfiltered delete on a foreign sample carrying our metadata throws
    /// `errorAuthorizationDenied` and takes our own sample down with it. Fails closed on an empty
    /// `ownBundleID` (an unresolvable `Bundle.main`): delete nothing rather than delete blind.
    ///
    /// Generic over ``HealthWorkoutSample`` purely for testability — `HKWorkout` is the production
    /// conformer and constructing one in a unit test is impractical.
    public static func ownAuthoredSamples<Sample: HealthWorkoutSample>(_ samples: [Sample], ownBundleID: String) -> [Sample] {
        guard !ownBundleID.isEmpty else { return [] }
        return samples.filter { $0.sourceBundleID == ownBundleID }
    }

    /// Deletes the Fernlet-authored workout sample(s) carrying this workout id in their metadata.
    ///
    /// - Returns: Whether any matching sample was found and deleted. Only ever deletes our own authored
    ///   samples, and it is the SOURCE FILTER below — not the metadata — that makes that true: the
    ///   `fernlet.workoutID` / sync-identifier keys the fetch predicate matches are writable by any
    ///   co-installed app with workout share access, so a planted sample would otherwise be swept into
    ///   the delete and fail the whole batch with `errorAuthorizationDenied`.
    ///
    /// Not gated on Fernlet's sharing switches, for the reasons ``delete(_:)`` gives: removing a
    /// workout the user removed keeps the row's "This also removes the copy saved to your Health
    /// app" promise with sharing off. The edit re-sync (delete-then-save) checks the write half
    /// before calling this (`WorkoutHealthKitSync.resyncAuthoredWorkoutInHealth`).
    public func deleteWorkout(fernletWorkoutID id: UUID) async throws -> Bool {
        guard isHealthDataAvailable() else { throw HealthKitServiceError.healthDataUnavailable }
        // We stamp both `fernlet.workoutID` and the sync identifier with the workout id on save; match
        // either so a sample is found regardless of which key survived.
        let idString = id.uuidString
        let byWorkoutID = HKQuery.predicateForObjects(withMetadataKey: "fernlet.workoutID", allowedValues: [idString])
        let bySyncID = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: [idString])
        let predicate = NSCompoundPredicate(orPredicateWithSubpredicates: [byWorkoutID, bySyncID])
        let samples = try await fetchWorkouts(matching: predicate)
        // Filtered in Swift rather than AND-ed into the predicate: an all-or-nothing predicate would let a
        // planted impostor hide OUR sample from the fetch, whereas the filter still deletes ours.
        let ownSamples = Self.ownAuthoredSamples(samples, ownBundleID: Bundle.main.bundleIdentifier ?? "")
        guard !ownSamples.isEmpty else {
            // Nothing silent: samples matched our metadata but none were written by us.
            if !samples.isEmpty {
                FernletAuditLog.log("healthkit.workout.delete.foreignOnly", context: ["workoutID": idString])
            }
            return false
        }
        try await storeController.delete(ownSamples)
        await deleteEffort(matching: byWorkoutID)
        return true
    }

    /// Finds our own workout for `id` by the same two metadata keys ``deleteWorkout(fernletWorkoutID:)``
    /// matches, kept only when this app wrote it. Not gated on the sharing switches: it reads, and only to
    /// decide whether a write is still owed.
    public func authoredWorkoutSampleUUID(fernletWorkoutID id: UUID) async throws -> UUID? {
        guard isHealthDataAvailable() else { throw HealthKitServiceError.healthDataUnavailable }
        let idString = id.uuidString
        let predicate = NSCompoundPredicate(orPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(withMetadataKey: "fernlet.workoutID", allowedValues: [idString]),
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: [idString])
        ])
        let samples = try await fetchWorkouts(matching: predicate)
        return Self.ownAuthoredSamples(samples, ownBundleID: Bundle.main.bundleIdentifier ?? "").first?.uuid
    }

    /// Deletes the effort rating Fernlet linked to a workout just deleted: a sample of its own, which would
    /// otherwise stay behind. Best effort, and named (R7): the workout itself is gone either way.
    private func deleteEffort(matching byWorkoutID: NSPredicate) async {
        guard canShareEffort else { return }
        let own = NSCompoundPredicate(andPredicateWithSubpredicates: [
            byWorkoutID, HKQuery.predicateForObjects(from: HKSource.default())
        ])
        do {
            try await storeController.deleteObjects(of: HKQuantityType(.workoutEffortScore), predicate: own)
        } catch let error as HKError where Self.isExpectedDeleteSkip(error) {
            return
        } catch {
            FernletAuditLog.log("healthkit.workout.effort.deleteFailed", context: ["error": String(describing: error)])
        }
    }

    /// One-shot unsorted workout fetch for a predicate (used by the authored-sample delete).
    private func fetchWorkouts(matching predicate: NSPredicate) async throws -> [HKWorkout] {
        try await executeOneShot { completion in
            HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error { completion(.failure(error)); return }
                completion(.success(samples?.compactMap { $0 as? HKWorkout } ?? []))
            }
        }
    }

    public func statistics(for type: HKQuantityType, options: HKStatisticsOptions, interval: DateComponents, anchor: Date) async throws -> [HKStatistics] {
        guard isIntegrationEnabled else { throw HealthKitServiceError.healthDataUnavailable }
        return try await executeOneShot { completion in
            let query = HKStatisticsCollectionQuery(
                quantityType: type,
                quantitySamplePredicate: nil,
                options: options,
                anchorDate: anchor,
                intervalComponents: interval
            )
            query.initialResultsHandler = { _, collection, error in
                if let error { completion(.failure(error)); return }
                guard let collection else {
                    completion(.success([]))
                    return
                }
                var statisticsResults: [HKStatistics] = []
                collection.enumerateStatistics(from: anchor, to: Date()) { statistics, _ in
                    statisticsResults.append(statistics)
                }
                completion(.success(statisticsResults))
            }
            return query
        }
    }

    /// Day-bucketed history of the stress-relevant metrics (HRV SDNN, resting HR, respiratory
    /// rate, sleeping wrist temperature) over the trailing window, one entry per calendar day
    /// (fields nil on days without samples), oldest first.
    ///
    /// Deliberate scope (Batch A): foreground reads only — observer notifications carry no samples,
    /// and there is no `enableBackgroundDelivery` or new entitlement. The caller reads on launch
    /// and after an observed Health change; a day-grain baseline does not need background wakes.
    ///
    /// Gating: on top of the master toggle this ALSO enforces the per-capability
    /// `healthKitCapabilityEnabled["bodyContext"]` opt-in (read live from the keychain).
    /// `loadDailyHealthContext` historically leaves capability filtering to its callers; a
    /// stress baseline reads a 60-day clinical series, so this path fails closed itself.
    /// Individual metric queries are best-effort (a type the user never authorized simply
    /// contributes empty days) but the gates throw so the caller can scrub cached derivatives.
    ///
    /// `daysBack` is clamped to `1...maxStressMetricDays` (R5) — the window bounds four
    /// statistics queries and the returned array.
    public func stressMetricDays(daysBack: Int = 60, referenceDate: Date = .now) async throws -> [StressMetricDay] {
        guard isIntegrationEnabled else { throw HealthKitServiceError.healthDataUnavailable }
        guard isCapabilityRequestedAndEnabled(.bodyContext) else {
            throw HealthKitServiceError.healthDataUnavailable
        }

        // R3/R5: `daysBack` was only floored, never capped — four statistics queries and the `days`
        // array scaled with whatever the caller passed. Clamp to a named window.
        let window = min(max(daysBack, 1), Self.maxStressMetricDays)
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: referenceDate)
        let anchor = calendar.date(byAdding: .day, value: -(window - 1), to: todayStart) ?? todayStart

        async let hrv = dailyAverages(.heartRateVariabilitySDNN, unit: HKUnit.secondUnit(with: .milli), anchor: anchor)
        async let restingHR = dailyAverages(.restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), anchor: anchor)
        async let respiratory = dailyAverages(.respiratoryRate, unit: HKUnit.count().unitDivided(by: .minute()), anchor: anchor)
        async let wristTemp = dailyAverages(.appleSleepingWristTemperature, unit: .degreeCelsius(), anchor: anchor)
        let (hrvByDay, restingHRByDay, respiratoryByDay, wristTempByDay) = await (hrv, restingHR, respiratory, wristTemp)

        var days: [StressMetricDay] = []
        for offset in 0..<window {
            guard let dayStart = calendar.date(byAdding: .day, value: offset, to: anchor) else { continue }
            let key = FernletDate.dayKey(for: dayStart)
            days.append(StressMetricDay(
                dateKey: key,
                hrvSDNN: hrvByDay[key],
                restingHR: restingHRByDay[key],
                respiratoryRate: respiratoryByDay[key],
                wristTempC: wristTempByDay[key]
            ))
        }
        return days
    }

    /// Per-day `.discreteAverage` statistics for one quantity type, keyed by day key.
    /// Best-effort: an unauthorized/unavailable type returns an empty map rather than
    /// failing the whole stress fetch.
    private func dailyAverages(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, anchor: Date) async -> [String: Double] {
        guard let type = try? Self.quantityType(identifier) else { return [:] }
        let stats = (try? await statistics(for: type, options: .discreteAverage, interval: DateComponents(day: 1), anchor: anchor)) ?? []
        var byDay: [String: Double] = [:]
        for entry in stats {
            guard let value = entry.averageQuantity()?.doubleValue(for: unit) else { continue }
            byDay[FernletDate.dayKey(for: entry.startDate)] = Self.roundedTenth(value)
        }
        return byDay
    }

    public func requestBodyProfileAuthorization() async throws -> HealthBodyProfile {
        guard isIntegrationEnabled else { throw HealthKitServiceError.healthDataUnavailable }
        try await storeController.requestAuthorization(toShare: try Self.bodyProfileWriteTypes(), read: try Self.bodyProfileReadTypes())
        return try await loadBodyProfile()
    }

    public func loadBodyProfile() async throws -> HealthBodyProfile {
        guard isIntegrationEnabled else { throw HealthKitServiceError.healthDataUnavailable }
        async let heightInches = latestQuantityValue(for: try Self.quantityType(.height), unit: .inch())
        async let weightPounds = latestQuantityValue(for: try Self.quantityType(.bodyMass), unit: .pound())
        return HealthBodyProfile(
            age: Self.age(from: try? healthStore.dateOfBirthComponents()),
            sex: Self.biologicalSex(from: try? healthStore.biologicalSex().biologicalSex),
            heightInches: try await heightInches,
            weightPounds: try await weightPounds
        )
    }

    /// Writes the profile's height and weight to Health as two fresh samples.
    ///
    /// Write-gated on body profile, and routed through ``save(_:)`` — until 2026-09-23 this called
    /// the Health store directly, past both the per-capability switch and the test seam, so a user
    /// who had stopped sharing body measurements still had every Settings edit written to Health.
    public func saveBodyProfileMeasurements(_ profile: UserNutritionProfile) async throws {
        try requireWriteSharing(.bodyProfile)
        // R5: a zero/negative/non-finite measurement would otherwise reach HealthKit and either
        // throw opaquely or store a nonsense clinical sample under Fernlet's name.
        guard profile.heightInches.isFinite, profile.heightInches > 0,
              profile.weightPounds.isFinite, profile.weightPounds > 0 else {
            throw HealthKitServiceError.invalidMeasurement
        }
        // A height or weight the person never gave is only the target math's stand-in: never written.
        let now = Date()
        var samples: [HKQuantitySample] = []
        if let inches = profile.givenHeightInches {
            samples.append(HKQuantitySample(type: try Self.quantityType(.height),
                                            quantity: HKQuantity(unit: .inch(), doubleValue: inches),
                                            start: now, end: now))
        }
        if let pounds = profile.givenWeightPounds {
            samples.append(HKQuantitySample(type: try Self.quantityType(.bodyMass),
                                            quantity: HKQuantity(unit: .pound(), doubleValue: pounds),
                                            start: now, end: now))
        }
        guard !samples.isEmpty else { return }
        try await save(samples)
    }

    /// Writes a completed workout to Health via `HKWorkoutBuilder` (behind the store seam),
    /// attaching energy/distance samples when present, the pauses (``HealthWorkoutSpan``), the climb, the
    /// effort rating where granted, and the full `fernlet.*` provenance metadata.
    ///
    /// - Returns: The saved `HKWorkout`'s UUID, which the caller stamps onto the local row.
    /// - Important: Write-gated on workout logging BEFORE anything is built (2026-09-23, DPA-118). It
    ///   used to be gated on device availability alone — "callers gate on share authorization" —
    ///   and HealthKit's share grant outlives Fernlet's own switches, so turning Fernlet's Health
    ///   off in Settings kept writing every logged workout to Apple Health. ``WorkoutHealthKitSync``
    ///   still checks the share grant too; this gate is the one that cannot be skipped.
    public func saveWorkout(_ workout: Workout) async throws -> UUID {
        try requireWriteSharing(.workoutLogging)
        let durationSeconds = TimeInterval((workout.duration ?? Self.defaultDuration(for: workout)) * 60)
        let span = HealthWorkoutSpan(end: workout.completedAt, seconds: durationSeconds, pauses: workout.pauses ?? [])
        return try await storeController.saveWorkout(HealthWorkoutRecord(
            configuration: Self.makeConfiguration(for: workout),
            span: span,
            samples: withoutUngrantedRowingDistance(Self.workoutSamples(for: workout, start: span.start, end: span.end)),
            metadata: Self.makeMetadata(for: workout),
            effort: canShareEffort ? Self.effortSample(for: workout, span: span) : nil
        ))
    }

    /// Whether Apple Health lets Fernlet write effort ratings (owner's yes 2026-12-19). False until the
    /// person has answered for it, and when they turned it down: the workout is then saved without one.
    private var canShareEffort: Bool {
        storeController.authorizationStatus(for: HKQuantityType(.workoutEffortScore)) == .sharingAuthorized
    }

    /// `samples` without a rowing distance Apple Health has not granted Fernlet (owner's yes 2026-12-11
    /// to Health's own rowing type, which people who shared workouts before then were never asked about).
    ///
    /// HealthKit refuses the WHOLE workout over one ungranted sample, and an edit deletes the old copy
    /// before saving the new one, so passing it through would take the row out of Health. The workout is
    /// saved without its meters instead; they never fall back to walking and running distance.
    private func withoutUngrantedRowingDistance(_ samples: [HKSample]) -> [HKSample] {
        let rowing = HKQuantityType(.distanceRowing)
        guard samples.contains(where: { $0.sampleType == rowing }),
              storeController.authorizationStatus(for: rowing) != .sharingAuthorized else { return samples }
        FernletAuditLog.log("healthkit.workout.rowingDistanceNotShared")
        return samples.filter { $0.sampleType != rowing }
    }

    /// The energy and distance samples a workout save attaches — one each when the workout carries a
    /// positive value, none otherwise.
    private static func workoutSamples(for workout: Workout, start: Date, end: Date) -> [HKSample] {
        var samples: [HKSample] = []
        if let kcal = workout.activeEnergyKcal, kcal > 0 {
            samples.append(HKQuantitySample(
                type: HKQuantityType(.activeEnergyBurned),
                quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal),
                start: start,
                end: end
            ))
        }
        if let miles = workout.distanceMiles, miles > 0 {
            samples.append(HKQuantitySample(
                type: HKQuantityType(distanceTypeIdentifier(for: workout.activityType)),
                quantity: HKQuantity(unit: .mile(), doubleValue: miles),
                start: start,
                end: end
            ))
        }
        return samples
    }

    public func loadLastNightSleepHours(referenceDate: Date = Date()) async throws -> Double? {
        guard isIntegrationEnabled else { throw HealthKitServiceError.healthDataUnavailable }
        return try await sleepHours(referenceDate: referenceDate)
    }

    /// Assembles one day's `HealthDailyContext` (activity, body/sleep, cycle-event counts,
    /// mindfulness minutes, intimate-event counts) for the requested capabilities — all of them
    /// when `capabilities` is nil. Per-capability opt-in filtering is the CALLER's job here; only
    /// the master toggle is enforced.
    public func loadDailyHealthContext(referenceDate: Date = Date(), capabilities: Set<HealthCapability>? = nil) async throws -> HealthDailyContext {
        guard isIntegrationEnabled else { throw HealthKitServiceError.healthDataUnavailable }
        let requested = capabilities ?? Set(HealthCapability.allCases)
        let dayInterval = Self.dayInterval(containing: referenceDate)
        var context = HealthDailyContext(syncedAt: Date())

        if requested.contains(.activityContext) {
            context.activity = HealthActivitySummary(
                steps: try await sumQuantity(.stepCount, unit: .count(), in: dayInterval).map { Int($0.rounded()) },
                activeEnergyKilocalories: try await sumQuantity(.activeEnergyBurned, unit: .kilocalorie(), in: dayInterval).map(Self.roundedTenth),
                exerciseMinutes: try await sumQuantity(.appleExerciseTime, unit: .minute(), in: dayInterval).map(Self.roundedTenth)
            )
        }

        if requested.contains(.bodyContext) {
            context.body = HealthBodyContext(
                sleepHours: try await sleepHours(referenceDate: referenceDate),
                restingHeartRateBPM: try await latestQuantityValue(for: try Self.quantityType(.restingHeartRate), unit: HKUnit.count().unitDivided(by: .minute())).map(Self.roundedTenth),
                heartRateVariabilityMS: try await latestQuantityValue(for: try Self.quantityType(.heartRateVariabilitySDNN), unit: HKUnit.secondUnit(with: .milli)).map(Self.roundedTenth),
                sleepStages: try await sleepStages(referenceDate: referenceDate)
            )
        }

        if requested.contains(.cycleTracking) {
            let samples = try await categorySamples(for: try Self.categoryType(.menstrualFlow), predicate: HKQuery.predicateForSamples(withStart: dayInterval.start, end: dayInterval.end, options: .strictStartDate))
            context.cycle = HealthCycleContext(
                menstrualFlowEventCount: samples.isEmpty ? nil : samples.count,
                latestCycleEventAt: samples.map(\.endDate).max()
            )
        }

        if requested.contains(.mindfulness) {
            let samples = try await categorySamples(for: try Self.categoryType(.mindfulSession), predicate: HKQuery.predicateForSamples(withStart: dayInterval.start, end: dayInterval.end, options: .strictStartDate))
            let minutes = samples.reduce(0) { $0 + $1.endDate.timeIntervalSince($1.startDate) / 60 }
            context.mindfulness = HealthMindfulnessContext(mindfulSessionMinutes: minutes > 0 ? Self.roundedTenth(minutes) : nil)
        }

        if requested.contains(.intimateLogging) {
            let samples = try await categorySamples(for: try Self.categoryType(.sexualActivity), predicate: HKQuery.predicateForSamples(withStart: dayInterval.start, end: dayInterval.end, options: .strictStartDate))
            context.intimate = HealthIntimateContext(eventCount: samples.isEmpty ? nil : samples.count)
        }

        return context
    }

    /// Counts sexual-activity samples per day key across the month containing `month`, for the
    /// intimacy calendar overlay. Integration-gated; returns an empty map for an undecodable month.
    public func loadIntimacyEventsByDay(for month: Date) async throws -> [String: Int] {
        guard isIntegrationEnabled else { throw HealthKitServiceError.healthDataUnavailable }
        let cal = Calendar.current
        guard let interval = cal.dateInterval(of: .month, for: month) else { return [:] }
        let sexualActivity = try Self.categoryType(.sexualActivity)
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: .strictStartDate)
        let samples = try await categorySamples(for: sexualActivity, predicate: predicate)
        var result: [String: Int] = [:]
        for sample in samples {
            let key = FernletDate.dayKey(for: sample.startDate)
            result[key, default: 0] += 1
        }
        return result
    }

    /// Writes one sexual-activity sample (1-minute span) stamped with the sealed store's external
    /// UUID so the Health sample and the encrypted local note stay correlated. The clinical sample
    /// lives in HealthKit; any narrative stays in the sealed store — never here. Audited on success.
    ///
    /// Write-gated on intimate logging (2026-09-23; it used to check the master switch only).
    /// `LogIntimacySheet` also checks both switches before calling — this is the gate it relies on.
    public func saveIntimacyEvent(date: Date, protectionUsed: Bool?, externalUUID: UUID) async throws {
        try requireWriteSharing(.intimateLogging)
        var metadata: [String: Any] = [
            HKMetadataKeyExternalUUID: externalUUID.uuidString
        ]
        if let protectionUsed {
            metadata[HKMetadataKeySexualActivityProtectionUsed] = protectionUsed
        }
        let sample = HKCategorySample(
            type: try Self.categoryType(.sexualActivity),
            value: HKCategoryValue.notApplicable.rawValue,
            start: date,
            end: date.addingTimeInterval(60),
            metadata: metadata
        )
        try await save([sample])
        FernletAuditLog.log("hk.write.saved", context: ["type": "intimacy", "externalUUID": externalUUID.uuidString])
    }

    /// Writes a completed in-app breathing session to Apple Health as an `HKCategorySample`
    /// `.mindfulSession` (the write authorization has been declared since the HealthKit integration
    /// shipped; this is its first writer).
    ///
    /// Gating: the shared write gate (the master toggle AND the per-capability
    /// `healthKitCapabilityEnabled["mindfulness"]` opt-in, fail closed —
    /// ``HealthKitServiceError/sharingTurnedOff``), and the write additionally requires granted
    /// mindful-session share authorization — it never triggers an authorization prompt of its own.
    /// Throws on any closed gate so tests can observe it; the First Aid caller keeps every refusal
    /// silent toward the user (a missed Health write must not dampen a finished breathing exercise).
    public func saveMindfulSession(start: Date, end: Date) async throws {
        try requireWriteSharing(.mindfulness)
        let type = try Self.categoryType(.mindfulSession)
        guard storeController.authorizationStatus(for: type) == .sharingAuthorized else {
            throw HealthKitServiceError.healthDataUnavailable
        }
        guard end > start else { return }
        let sample = HKCategorySample(
            type: type,
            value: HKCategoryValue.notApplicable.rawValue,
            start: start,
            end: end
        )
        try await save([sample])
        FernletAuditLog.log("hk.write.saved", context: ["type": "mindfulSession"])
    }

    /// Merged asleep hours inside the sleep-night window (18:00–11:00) containing `referenceDate`,
    /// clipping samples to the window and de-duplicating overlaps across sources; nil when nothing
    /// was asleep.
    private func sleepHours(referenceDate: Date) async throws -> Double? {
        let sleepType = try Self.categoryType(.sleepAnalysis)
        let interval = Self.sleepNightInterval(containing: referenceDate)
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: .strictStartDate)
        let samples = try await categorySamples(for: sleepType, predicate: predicate)
        let asleepIntervals = samples.compactMap { sample -> DateInterval? in
            guard let sleepValue = HKCategoryValueSleepAnalysis(rawValue: sample.value),
                  HKCategoryValueSleepAnalysis.allAsleepValues.contains(sleepValue) else { return nil }
            let start = max(sample.startDate, interval.start)
            let end = min(sample.endDate, interval.end)
            guard end > start else { return nil }
            return DateInterval(start: start, end: end)
        }
        let totalSeconds = Self.mergedDuration(for: asleepIntervals)
        guard totalSeconds > 0 else { return nil }
        return Self.roundedTenth(totalSeconds / 3600)
    }

    /// Buckets last night's sleep-analysis samples into deep/core/REM/awake durations. Returns nil
    /// when there are no asleep samples; the per-stage fields stay nil when a device only reports an
    /// undifferentiated asleep total (e.g. third-party trackers without staging). Minutes are merged
    /// per stage so overlapping samples from multiple sources don't double-count.
    private func sleepStages(referenceDate: Date) async throws -> SleepStagesData? {
        let sleepType = try Self.categoryType(.sleepAnalysis)
        let interval = Self.sleepNightInterval(containing: referenceDate)
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: .strictStartDate)
        let samples = try await categorySamples(for: sleepType, predicate: predicate)

        var deep: [DateInterval] = []
        var core: [DateInterval] = []
        var rem: [DateInterval] = []
        var awake: [DateInterval] = []
        var asleep: [DateInterval] = []
        for sample in samples {
            guard let value = HKCategoryValueSleepAnalysis(rawValue: sample.value) else { continue }
            let start = max(sample.startDate, interval.start)
            let end = min(sample.endDate, interval.end)
            guard end > start else { continue }
            let span = DateInterval(start: start, end: end)
            switch value {
            case .asleepDeep: deep.append(span); asleep.append(span)
            case .asleepCore: core.append(span); asleep.append(span)
            case .asleepREM: rem.append(span); asleep.append(span)
            case .awake: awake.append(span)
            default:
                if HKCategoryValueSleepAnalysis.allAsleepValues.contains(value) { asleep.append(span) }
            }
        }

        let totalAsleepSeconds = Self.mergedDuration(for: asleep)
        guard totalAsleepSeconds > 0 else { return nil }

        func minutes(_ intervals: [DateInterval]) -> Double? {
            let seconds = Self.mergedDuration(for: intervals)
            return seconds > 0 ? Self.roundedTenth(seconds / 60) : nil
        }
        return SleepStagesData(
            deepMinutes: minutes(deep),
            coreMinutes: minutes(core),
            remMinutes: minutes(rem),
            awakeMinutes: minutes(awake),
            totalAsleepMinutes: Self.roundedTenth(totalAsleepSeconds / 60)
        )
    }

    /// Cumulative sum of one quantity type over an interval, in the given unit; nil when Health
    /// has no samples.
    private func sumQuantity(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, in interval: DateInterval) async throws -> Double? {
        let type = try Self.quantityType(identifier)
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: .strictStartDate)
        return try await executeOneShot { completion in
            HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, statistics, error in
                if let error { completion(.failure(error)); return }
                completion(.success(statistics?.sumQuantity()?.doubleValue(for: unit)))
            }
        }
    }

    /// One-shot fetch of category samples matching a predicate (sleep, cycle, mindfulness,
    /// intimacy paths).
    private func categorySamples(for type: HKCategoryType, predicate: NSPredicate?) async throws -> [HKCategorySample] {
        try await executeOneShot { completion in
            HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, error in
                if let error { completion(.failure(error)); return }
                completion(.success(samples?.compactMap { $0 as? HKCategorySample } ?? []))
            }
        }
    }

    /// Most recent sample's value for one quantity type (any date), in the given unit; nil when
    /// Health has none.
    private func latestQuantityValue(for type: HKQuantityType, unit: HKUnit) async throws -> Double? {
        try await executeOneShot { completion in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
            return HKSampleQuery(sampleType: type, predicate: nil, limit: 1, sortDescriptors: [sort]) { _, samples, error in
                if let error { completion(.failure(error)); return }
                let value = (samples?.first as? HKQuantitySample)?.quantity.doubleValue(for: unit)
                completion(.success(value))
            }
        }
    }

    /// Turns the HealthKit integration off, fail-closed: stops every query (there is no background
    /// delivery to disable — Fernlet never enables it and holds no entitlement for it), purges the
    /// cached HealthKit-derived values via the cache clearer, deletes all
    /// stored anchors and the ``HealthCapabilityRequestLedger``, and only then flips the master
    /// toggle off and resets the per-capability opt-ins. Throws (before any teardown) when no cache
    /// clearer is available, and rethrows any step's failure so the opt-out never half-applies;
    /// every attempt/outcome is audited.
    ///
    /// The ledger clear is the one step that does NOT throw on failure. "Turn Health off" must not
    /// leave behind the record that intimate logging was once enabled, but that record is not
    /// clinical data: aborting here would half-apply the opt-out (anchors already gone, master toggle
    /// still on) over a residue the "delete everything" funnel clears again anyway. The failure is
    /// named in the audit log instead of being silent.
    public func disableIntegration() async throws {
        FernletAuditLog.log("healthkit.disable.attempt")
        // Fail-closed: disabling HealthKit MUST purge the cached HealthKit-derived clinical values.
        // Resolve the clearer at CALL time — the instance value captured at init, else the current
        // static. This closes the construction-order window: a HealthKitService built before FernletApp
        // wired `defaultCacheClearer` (a #Preview, a test, a future early-launch path) still disables
        // correctly as long as the static is set by the time the user opts out. If NO clearer is
        // available even now, do NOT proceed — silently "succeeding" would flip the master switch off
        // while leaving opted-out clinical data in the local/synced store. Throw before any teardown so
        // the opt-out does not half-apply and the failure is audited and retryable.
        guard let cacheCleaner = cacheCleaner ?? Self.defaultCacheClearer else {
            FernletAuditLog.log("healthkit.disable.failed", context: ["error": "cache clearer not installed"])
            throw HealthKitServiceError.cacheClearerUnavailable
        }
        do {
            for query in activeQueries {
                storeController.stop(query)
            }
            activeQueries.removeAll()
            activeQueriesByType.removeAll()
            changeQueriesByType.removeAll()
            changeObservationRegistrations.removeAll()
            // No background-delivery teardown: Fernlet never enables HealthKit background delivery
            // (no `enableBackgroundDelivery` call in any build), and since 2026-10-15 it holds no
            // background-delivery entitlement — without which HealthKit refuses even
            // `disableBackgroundDelivery` ("Missing com.apple.developer.healthkit.background-delivery
            // entitlement", measured on the simulator), so the call would fail this opt-out for everyone.

            try cacheCleaner.clearHealthKitCachedValues()
            HealthKitAnchorKeychain.deleteAll(for: observedObjectTypes().map(\.identifier))
            HealthKitAnchorKeychain.deleteWorkoutAnchor()
            HealthCapabilityRequestLedger.clear(
                keychainService: capabilityLedgerKeychainService,
                legacyDefaults: capabilityLedgerDefaults
            )
            // Over the live record: this service's store copy is loaded once and never refreshed.
            preferencesStore.updateOverPersisted { preferences in
                preferences.healthKitMasterEnabled = false
                preferences.healthKitCapabilityEnabled = StoragePreferences.defaultHealthKitCapabilityEnabled
            }
            FernletAuditLog.log("healthkit.disable.completed")
        } catch {
            FernletAuditLog.log("healthkit.disable.failed", context: ["error": error.localizedDescription])
            throw error
        }
    }

    /// Flips the master toggle on and restarts every registered per-type observation (anchors were
    /// wiped on disable, so queries replay from scratch). Throws only when the device has no Health
    /// store; audited.
    public func enableIntegration() async throws {
        FernletAuditLog.log("healthkit.enable.attempt")
        guard isHealthDataAvailable() else {
            FernletAuditLog.log("healthkit.enable.failed", context: ["error": "healthDataUnavailable"])
            throw HealthKitServiceError.healthDataUnavailable
        }
        // Over the live record: this service's store copy is loaded once and never refreshed, so a
        // plain `update` wrote it back over every choice made since launch (state-map risk
        // `storage-preferences-blob#0`).
        preferencesStore.updateOverPersisted { preferences in
            preferences.healthKitMasterEnabled = true
        }
        for registration in observationRegistrations.values {
            startAnchoredQuery(for: registration.type, handler: registration.handler)
        }
        for registration in changeObservationRegistrations.values {
            startChangeObserver(for: registration.type, handler: registration.handler)
        }
        FernletAuditLog.log("healthkit.enable.completed")
    }

    /// Opens the app's own page in Settings (`UIApplication.openSettingsURLString`), the one public
    /// route toward its Health access; full revocation lives in the Health app. No private
    /// `App-Prefs:` URL is tried (App Review guideline 2.5.1). A refused open is audited. No-op on
    /// platforms without UIKit.
    public func openHealthPrivacySettings() async {
        #if canImport(UIKit)
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        guard await UIApplication.shared.open(url) else {
            FernletAuditLog.log("healthkit.settings.open.failed")
            return
        }
        #endif
    }

    /// The master gate consulted by nearly every read/write: device has a Health store AND the
    /// keychain `healthKitMasterEnabled` flag is on.
    private var isIntegrationEnabled: Bool {
        // Read the live keychain value rather than this instance's cached `preferences`.
        // Multiple HealthKitService instances exist (FernletStore, Privacy settings, etc.),
        // each with its own StoragePreferencesStore; the master toggle is flipped on a
        // different instance, so a cached read would keep reporting the old state until
        // relaunch — gating reads/writes/observation incorrectly.
        isHealthDataAvailable()
            && StoragePreferencesStore.currentPreferences(service: preferencesStore.keychainService).healthKitMasterEnabled
    }

    /// Whether Fernlet may write `capability`'s kind of data into Apple Health right now — the
    /// device has a Health store, the master switch is on, AND this capability's own switch is on,
    /// all read live from the keychain (the reason `isIntegrationEnabled` reads live applies: a
    /// switch flipped on another instance must bind this one at once).
    ///
    /// Deliberately does NOT consult the request ledger: the user's switches are the rule ("with
    /// Fernlet's Health switch off, or this kind's switch off, Fernlet writes nothing"), and
    /// HealthKit's own share grant is the other half the callers already check.
    public func isWriteSharingEnabled(for capability: HealthCapability) -> Bool {
        Self.isWriteSharingEnabled(
            for: capability,
            in: StoragePreferencesStore.currentPreferences(service: preferencesStore.keychainService),
            healthDataAvailable: isHealthDataAvailable()
        )
    }

    /// The write-sharing RULE itself, pure: Health exists on this device, the master switch is on,
    /// and `capability`'s own switch is on. The gate above evaluates it over the live keychain copy;
    /// a sheet evaluates it over the observable `StoragePreferencesStore.preferences` so what it
    /// TELLS the user ("cycle sharing with Health is off") re-renders with the switch and can never
    /// disagree with what the gate will DO. One expression, so the two cannot drift.
    nonisolated public static func isWriteSharingEnabled(
        for capability: HealthCapability,
        in preferences: StoragePreferences,
        healthDataAvailable: Bool
    ) -> Bool {
        healthDataAvailable
            && preferences.healthKitMasterEnabled
            && preferences.healthKitCapabilityEnabled[capability.rawValue] == true
    }

    /// ``isWriteSharingEnabled(for:in:healthDataAvailable:)`` on this device — for a caller outside
    /// the gateway, which may not ask `HKHealthStore` itself (`HealthKitWriteGateTests` scans for it).
    nonisolated public static func isWriteSharingEnabled(
        for capability: HealthCapability,
        in preferences: StoragePreferences
    ) -> Bool {
        isWriteSharingEnabled(for: capability, in: preferences, healthDataAvailable: HKHealthStore.isHealthDataAvailable())
    }

    /// The write gate every write INTO Apple Health passes before anything is built or sent:
    /// ``HealthKitServiceError/healthDataUnavailable`` on a device without Health,
    /// ``HealthKitServiceError/sharingTurnedOff`` when Fernlet's sharing for `capability` is off.
    /// The refusal is audited (capability only, never a value) so a write the user's switch stopped
    /// is not indistinguishable from one that failed.
    private func requireWriteSharing(_ capability: HealthCapability) throws {
        guard isHealthDataAvailable() else { throw HealthKitServiceError.healthDataUnavailable }
        guard isWriteSharingEnabled(for: capability) else {
            FernletAuditLog.log("healthkit.write.refused", context: ["capability": capability.rawValue])
            throw HealthKitServiceError.sharingTurnedOff
        }
    }

    /// The capability a write of `type` belongs to: the one whose SHARE set holds it, or nil for a
    /// type Fernlet never writes.
    ///
    /// Derived from `types(for:)` rather than listed, so the write gate can never drift from the
    /// types Fernlet actually asks to share. Each share type belongs to exactly one capability today
    /// (`HealthKitWriteGateTests` pins that); if two ever claimed one, the first in `allCases` order
    /// would win — and the gate would still require THAT capability's switch, never none.
    nonisolated public static func writeCapability(for type: HKObjectType) -> HealthCapability? {
        HealthCapability.allCases.first { capability in
            // A capability whose types do not resolve owns no share type here, so its samples map
            // to nil and ``save(_:)`` refuses them — the fallback fails CLOSED, never open.
            let share = (try? types(for: capability).share) ?? []
            return share.contains { $0.identifier == type.identifier }
        }
    }

    /// The distinct capabilities a batch of samples writes, for ``save(_:)``'s gate. Throws
    /// ``HealthKitServiceError/sharingTurnedOff`` for any object that is not a sample of a type
    /// Fernlet shares — no switch can have allowed a write nobody asked the user about.
    private static func writeCapabilities(for objects: [HKObject]) throws -> Set<HealthCapability> {
        var capabilities: Set<HealthCapability> = []
        for object in objects {
            guard let sampleType = (object as? HKSample)?.sampleType,
                  let capability = writeCapability(for: sampleType) else {
                FernletAuditLog.log("healthkit.write.unknownType")
                throw HealthKitServiceError.sharingTurnedOff
            }
            capabilities.insert(capability)
        }
        return capabilities
    }

    /// Shared delivery path for both workout-query result handlers: extracts workouts + deleted
    /// UUIDs off the query's callback queue, then hops to the main actor to invoke the handler and
    /// persist the new anchor.
    nonisolated private static func deliver(workoutSamples samples: [HKSample]?, deletedObjects: [HKDeletedObject]?, anchor: HKQueryAnchor?, handler: @escaping ([HKWorkout], [UUID]) -> Void) {
        let workouts = samples?.compactMap { $0 as? HKWorkout } ?? []
        let deletedUUIDs = (deletedObjects ?? []).map(\.uuid)
        Task { @MainActor in
            // A pure-deletion update carries no added samples — still deliver so the local mirror row can
            // be removed. Only skip the handler when there is genuinely nothing to report.
            if !workouts.isEmpty || !deletedUUIDs.isEmpty {
                handler(workouts, deletedUUIDs)
            }
            if let anchor { HealthKitAnchorKeychain.storeWorkoutAnchor(anchor) }
        }
    }

    /// Whether an anchored-query callback carries results worth delivering.
    ///
    /// R7: a failed persistent query cannot recover by remaining registered. HealthKit can redeliver
    /// the same authorization error indefinitely, so the first failure is logged and schedules an
    /// immediate stop on the main actor. A later permission/settings change can register a fresh one.
    nonisolated private func isObservationDeliverable(
        _ error: Error?,
        type: String,
        query: HKQuery
    ) -> Bool {
        guard let error else { return true }
        FernletAuditLog.log("healthkit.observe.failed", context: [
            "type": type, "error": String(describing: error)
        ])
        Task { @MainActor [weak self] in
            self?.stopObservationAfterFailure(query, typeIdentifier: type)
        }
        return false
    }

    private func stopObservationAfterFailure(_ query: HKQuery, typeIdentifier: String) {
        storeController.stop(query)
        activeQueries.removeAll { $0 === query }
        if workoutObservationQuery === query { workoutObservationQuery = nil }
        if activeQueriesByType[typeIdentifier] === query {
            activeQueriesByType[typeIdentifier] = nil
        }
        if changeQueriesByType[typeIdentifier] === query {
            changeQueriesByType[typeIdentifier] = nil
        }
    }

    /// Launches one persistent anchored query for a sample type, resuming from (and persisting) its
    /// keychain anchor; both the initial and update handlers hop to the main actor before touching
    /// the caller's handler.
    ///
    /// R3: the query is bounded by the ``observationBackfillStartDate(referenceDate:)`` window
    /// predicate (the workout observation already had it). It deliberately does NOT carry a row
    /// limit: HealthKit throws `NSInvalidArgumentException` ("setUpdateHandler: not callable when
    /// query has a limit") for a long-running anchored query with a limit — verified 2026-08-17 when
    /// a ``maxSamplesPerAnchoredBatch`` limit here crashed the test runner seven times. Bounding the
    /// first-run backfill therefore needs a different shape: paginate the initial results with
    /// limited one-shot anchored queries (no update handler) until a page comes back short, then
    /// attach the unlimited update query from the final anchor. That is tracked as a Power-of-10
    /// follow-up (e6a3b48:Docs/CODE_REVIEW_Power-of-10-2026-08-16.md, "Residuals"); until then the peak is
    /// one type's windowed history, and the anchor still advances per delivery.
    ///
    private func startAnchoredQuery(for type: HKSampleType, handler: @escaping (HKAnchoredObjectQuery, [HKSample], [HKDeletedObject]) -> Void) {
        if let previous = activeQueriesByType[type.identifier] {
            storeController.stop(previous)
            activeQueries.removeAll { $0 === previous }
            activeQueriesByType[type.identifier] = nil
        }
        let savedAnchor = HealthKitAnchorKeychain.loadAnchor(for: type.identifier)
        let windowStart = Self.observationBackfillStartDate(referenceDate: .now)
        let query = HKAnchoredObjectQuery(
            type: type,
            predicate: HKQuery.predicateForSamples(withStart: windowStart, end: nil, options: []),
            anchor: savedAnchor,
            limit: HKObjectQueryNoLimit  // see the R3 note above: a limit here is illegal with updateHandler
        ) { [weak self] query, samples, deletedObjects, newAnchor, error in
            guard self?.isObservationDeliverable(
                error,
                type: type.identifier,
                query: query
            ) == true else { return }
            let samplesCopy = samples ?? []
            let deletedCopy = deletedObjects ?? []
            Task { @MainActor in
                if let newAnchor { HealthKitAnchorKeychain.storeAnchor(newAnchor, for: type.identifier) }
                handler(query, samplesCopy, deletedCopy)
            }
        }
        query.updateHandler = { [weak self] query, samples, deletedObjects, newAnchor, error in
            guard self?.isObservationDeliverable(
                error,
                type: type.identifier,
                query: query
            ) == true else { return }
            let samplesCopy = samples ?? []
            let deletedCopy = deletedObjects ?? []
            Task { @MainActor in
                if let newAnchor { HealthKitAnchorKeychain.storeAnchor(newAnchor, for: type.identifier) }
                handler(query, samplesCopy, deletedCopy)
            }
        }
        activeQueries.append(query)
        activeQueriesByType[type.identifier] = query
        storeController.execute(query)
    }

    private func registerChangeObserverIfNeeded(
        for type: HKSampleType,
        handler: @escaping (HKSampleType) -> Void
    ) {
        changeObservationRegistrations[type.identifier] = (type, handler)
        guard changeQueriesByType[type.identifier] == nil else { return }
        startChangeObserver(for: type, handler: handler)
    }

    private func reconcileChangeObservers(with sampleTypes: [HKSampleType]) {
        let retainedIdentifiers = Set(sampleTypes.map(\.identifier))
        let staleIdentifiers = Set(changeObservationRegistrations.keys)
            .subtracting(retainedIdentifiers)
        for identifier in staleIdentifiers {
            if let query = changeQueriesByType.removeValue(forKey: identifier) {
                storeController.stop(query)
                activeQueries.removeAll { $0 === query }
            }
            changeObservationRegistrations[identifier] = nil
        }
    }

    private func startChangeObserver(
        for type: HKSampleType,
        handler: @escaping (HKSampleType) -> Void
    ) {
        if let previous = changeQueriesByType[type.identifier] {
            storeController.stop(previous)
            activeQueries.removeAll { $0 === previous }
        }
        let query = HKObserverQuery(sampleType: type, predicate: nil) {
            [weak self] query, completion, error in
            completion()
            guard self?.isObservationDeliverable(
                error,
                type: type.identifier,
                query: query
            ) == true else { return }
            Task { @MainActor in handler(type) }
        }
        changeQueriesByType[type.identifier] = query
        activeQueries.append(query)
        storeController.execute(query)
    }

    /// Deduplicated union of every registered observation type and every capability's share+read
    /// types — the full set whose anchors the disable path must clear.
    private func observedObjectTypes() -> [HKObjectType] {
        var types: [HKObjectType] = observationRegistrations.values.map(\.type)
        types.append(contentsOf: changeObservationRegistrations.values.map(\.type))
        for capability in HealthCapability.allCases {
            if let capabilityTypes = try? Self.types(for: capability) {
                types.append(contentsOf: capabilityTypes.share)
                types.append(contentsOf: capabilityTypes.read)
            }
        }
        var seen = Set<String>()
        return types.filter { type in
            seen.insert(type.identifier).inserted
        }
    }

    private func writeStatuses(for types: Set<HKSampleType>) -> [String: HKAuthorizationStatus] {
        Dictionary(uniqueKeysWithValues: types.map { type in
            (type.identifier, storeController.authorizationStatus(for: type))
        })
    }

    /// Whether granting `capability` lets Fernlet WRITE samples into Apple Health — i.e. whether its
    /// authorization bundle has a non-empty SHARE set.
    ///
    /// Derived from `types(for:)` rather than an enumerated list, so the classification can never
    /// drift from the types actually requested. Today that is body profile (height/weight write-back),
    /// cycle tracking, workout logging, mindfulness and intimate logging; body context and activity
    /// context are read-only.
    ///
    /// Consumed by ``HealthCapabilityRequestLedger/hasEverRequestedWritableCapability(keychainService:legacyDefaults:)``,
    /// which decides whether "delete everything" offers to clear Apple Health. A capability whose
    /// types will not resolve is reported as write-capable on purpose: over-offering costs one no-op
    /// delete pass, while under-offering leaves Fernlet-authored samples in Health with no in-app
    /// route to remove them.
    nonisolated public static func writesSamplesToHealth(_ capability: HealthCapability) -> Bool {
        do {
            let share = try types(for: capability).share
            return !share.isEmpty
        } catch {
            FernletAuditLog.log("healthkit.capability.typesUnavailable", context: ["capability": capability.rawValue])
            return true
        }
    }

    /// The authoritative share/read type sets for each capability — the single mapping every
    /// authorization request, status snapshot, and delete-all sweep is built from.
    nonisolated private static func types(for capability: HealthCapability) throws -> (share: Set<HKSampleType>, read: Set<HKObjectType>) {
        switch capability {
        case .bodyProfile:
            return (try bodyProfileWriteTypes(), try bodyProfileReadTypes())
        case .cycleTracking:
            let menstrualFlow = try categoryType(.menstrualFlow)
            let basalBodyTemperature = try quantityType(.basalBodyTemperature)
            let cervicalMucusQuality = try categoryType(.cervicalMucusQuality)
            let intermenstrualBleeding = try categoryType(.intermenstrualBleeding)
            let ovulationTestResult = try categoryType(.ovulationTestResult)
            let types: Set<HKSampleType> = [menstrualFlow, basalBodyTemperature, cervicalMucusQuality, intermenstrualBleeding, ovulationTestResult]
            return (types, Set(types))
        case .bodyContext:
            // Respiratory rate + sleeping wrist temperature feed the opt-in "body signals"
            // stress baseline (illness confounders) — read-only, foreground-pull only.
            let types: Set<HKObjectType> = [
                try quantityType(.heartRateVariabilitySDNN),
                try quantityType(.restingHeartRate),
                try quantityType(.respiratoryRate),
                try quantityType(.appleSleepingWristTemperature),
                try categoryType(.sleepAnalysis)
            ]
            return ([], types)
        case .activityContext:
            let types: Set<HKObjectType> = [
                try quantityType(.stepCount),
                try quantityType(.activeEnergyBurned),
                try quantityType(.appleExerciseTime)
            ]
            return ([], types)
        case .workoutLogging:
            // Read-only additions never join the share set: the write gate and "delete everything
            // Fernlet wrote" both walk the share types.
            let types = workoutWriteTypes()
            return (types, Set(types).union(workoutEffortReadTypes()))
        case .mindfulness:
            let mindfulSession = try categoryType(.mindfulSession)
            return ([mindfulSession], [mindfulSession])
        case .intimateLogging:
            let sexualActivity = try categoryType(.sexualActivity)
            return ([sexualActivity], [sexualActivity])
        }
    }

    /// Deduplicated sample types for the bounded capability set. Characteristic-only reads (age,
    /// biological sex) cannot be observed and are intentionally omitted; height/weight samples are
    /// included through the body-profile bundle.
    nonisolated private static func sampleTypes(
        for capabilities: Set<HealthCapability>
    ) throws -> [HKSampleType] {
        var resultByIdentifier: [String: HKSampleType] = [:]
        for capability in capabilities {
            let capabilityTypes = try types(for: capability)
            for type in capabilityTypes.share {
                resultByIdentifier[type.identifier] = type
            }
            for objectType in capabilityTypes.read {
                guard let sampleType = objectType as? HKSampleType else { continue }
                resultByIdentifier[sampleType.identifier] = sampleType
            }
        }
        return resultByIdentifier.values.sorted { $0.identifier < $1.identifier }
    }

    /// Builds the `HKWorkoutConfiguration` for a workout save: activity type via
    /// ``ActivityTypeCatalog``, plus indoor/outdoor and swimming-location hints for the variants
    /// HealthKit's activity type alone cannot express.
    public static func makeConfiguration(for workout: Workout) -> HKWorkoutConfiguration {
        let config = HKWorkoutConfiguration()
        switch workout.mode {
        case .strengthTraining:
            config.activityType = .traditionalStrengthTraining
        case .activity:
            config.activityType = workout.activityType.map(ActivityTypeCatalog.hkActivityType(for:)) ?? .other
            switch workout.activityType {
            case .indoorCycling:
                config.locationType = .indoor
            case .swimmingPool:
                config.locationType = .indoor
                config.swimmingLocationType = .pool
            case .swimmingOpenWater:
                config.locationType = .outdoor
                config.swimmingLocationType = .openWater
            default:
                config.locationType = .unknown
            }
        }
        return config
    }

    /// Builds the provenance metadata written onto every app-authored workout sample: the
    /// `fernlet.*` keys (id, name, mode, intensity, muscle groups, exercises, notes, effort,
    /// planned-workout link, activity type) plus the climb and the HealthKit sync identifier/version. This is the
    /// contract ``WorkoutHealthKitSync/parseFernletMetadata(_:)`` and the authored-sample delete
    /// predicates read back.
    public static func makeMetadata(for workout: Workout) -> [String: Any] {
        var metadata: [String: Any] = [
            "fernlet.workoutID": workout.id.uuidString,
            "fernlet.activityName": workout.name,
            "fernlet.mode": workout.mode.rawValue,
            "fernlet.intensity": workout.intensity.rawValue,
            HKMetadataKeySyncIdentifier: workout.id.uuidString,
            HKMetadataKeySyncVersion: NSNumber(value: 1)
        ]
        if !workout.muscleGroups.isEmpty {
            metadata["fernlet.muscleGroups"] = workout.muscleGroups.map(\.rawValue).sorted().joined(separator: ",")
        }
        if !workout.exercises.isEmpty {
            metadata["fernlet.exercises"] = workout.exercises
        }
        if !workout.notes.isEmpty {
            metadata["fernlet.notes"] = workout.notes
        }
        if let effort = workout.effort {
            metadata["fernlet.effort"] = NSNumber(value: effort)
        }
        if let plannedID = workout.plannedWorkoutID {
            metadata["fernlet.plannedWorkoutID"] = plannedID.uuidString
        }
        if let activityType = workout.activityType {
            metadata["fernlet.activityType"] = activityType.rawValue
            if activityType == .indoorCycling {
                metadata[HKMetadataKeyIndoorWorkout] = NSNumber(value: true)
            }
        }
        metadata.merge(elevationMetadata(for: workout)) { current, _ in current }
        return metadata
    }

    /// Fallback duration in minutes when a workout was logged without one (30 for strength, the
    /// activity type's default otherwise).
    public static func defaultDuration(for workout: Workout) -> Int {
        switch workout.mode {
        case .strengthTraining:
            30
        case .activity:
            workout.activityType?.defaultDurationMinutes ?? 45
        }
    }

    /// The longest stress-baseline window ``stressMetricDays(daysBack:referenceDate:)`` will read.
    ///
    /// R3/R5: one year. The caller's `daysBack` is clamped to it, bounding both the statistics
    /// queries and the returned array against an unvalidated caller value.
    public static let maxStressMetricDays = 366

    /// The page size the planned paginated first-run backfill will use (Power-of-10 R3 follow-up;
    /// see `startAnchoredQuery(for:handler:)`). Not yet applied: HealthKit rejects a limit on a
    /// long-running anchored query, so it can only bound one-shot backfill pages.
    public static let maxSamplesPerAnchoredBatch = 5_000

    /// Start of the generic per-type observation window: 30 days before the reference date, mirroring
    /// ``workoutBackfillStartDate(referenceDate:calendar:)``.
    ///
    /// R3: the other half of the anchored query's bound. Observation exists to notice NEW samples;
    /// nothing needs a decade of step counts replayed through the handlers.
    public static func observationBackfillStartDate(referenceDate: Date, calendar: Calendar = .current) -> Date {
        workoutBackfillStartDate(referenceDate: referenceDate, calendar: calendar)
    }

    /// Start of the workout import window: 30 days before the reference date. Shared by the
    /// one-time backfill and the observation predicate so both cover the same history.
    public static func workoutBackfillStartDate(referenceDate: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: -30, to: referenceDate) ?? referenceDate
    }

    /// Whether the one-time workout backfill has not yet completed on this install.
    public static func shouldRunWorkoutBackfill(defaults: UserDefaults = .standard) -> Bool {
        !defaults.bool(forKey: workoutBackfillCompletedKey)
    }

    /// Records the one-time workout backfill as done so it never reruns on this install.
    public static func markWorkoutBackfillCompleted(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: workoutBackfillCompletedKey)
    }

    private static let workoutBackfillCompletedKey = "fernlet.healthkit.workoutBackfillCompleted"

    private static func distanceTypeIdentifier(for activityType: WorkoutActivityType?) -> HKQuantityTypeIdentifier {
        switch activityType {
        case .cycling, .indoorCycling:
            .distanceCycling
        case .swimmingPool, .swimmingOpenWater:
            .distanceSwimming
        case .rowing:
            .distanceRowing
        default:
            .distanceWalkingRunning
        }
    }

    private static func dayInterval(containing date: Date) -> DateInterval {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(24 * 3600)
        return DateInterval(start: start, end: end)
    }

    private static func roundedTenth(_ value: Double) -> Double {
        (value * 10).rounded() / 10
    }

    /// The 18:00–11:00 "sleep night" window a reference date belongs to: before 18:00 the date
    /// reads as "this morning's wake-up", so last night's window is used; from 18:00 the window
    /// rolls forward to tonight.
    private static func sleepNightInterval(containing date: Date) -> DateInterval {
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: date)
        // Use the previous day's window unless the current time is at or after evening (18:00),
        // which indicates we want tonight's window rather than last night's.
        let eveningBoundary = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: dayStart) ?? dayStart.addingTimeInterval(18 * 3600)
        let sleepDayStart = date < eveningBoundary
            ? calendar.date(byAdding: .day, value: -1, to: dayStart) ?? dayStart
            : dayStart
        let start = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: sleepDayStart) ?? sleepDayStart.addingTimeInterval(18 * 3600)
        let endDay = calendar.date(byAdding: .day, value: 1, to: sleepDayStart) ?? sleepDayStart.addingTimeInterval(24 * 3600)
        let end = calendar.date(bySettingHour: 11, minute: 0, second: 0, of: endDay) ?? endDay.addingTimeInterval(11 * 3600)
        return DateInterval(start: start, end: end)
    }

    /// Total seconds covered by the union of the intervals — overlaps merge, so simultaneous
    /// samples from multiple sources (watch + phone) never double-count.
    private static func mergedDuration(for intervals: [DateInterval]) -> TimeInterval {
        let sorted = intervals.sorted { $0.start < $1.start }
        var merged: [DateInterval] = []
        for interval in sorted {
            guard let last = merged.last else {
                merged.append(interval)
                continue
            }
            if interval.start <= last.end {
                merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                merged.append(interval)
            }
        }
        return merged.reduce(0) { $0 + $1.duration }
    }

    /// What a logged workout can write. The effort score is the person's own 1 to 10 rating (owner's yes
    /// 2026-12-19); Apple Watch's estimate stays read only.
    nonisolated private static func workoutWriteTypes() -> Set<HKSampleType> {
        [
            HKObjectType.workoutType(),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.distanceCycling),
            HKQuantityType(.distanceSwimming),
            HKQuantityType(.distanceRowing),
            HKQuantityType(.workoutEffortScore)
        ]
    }

    /// The effort a workout was rated at, by the person or estimated by Apple Watch (owner's yes
    /// 2026-12-01). Read to give a workout imported from Apple Health its level; that rating itself is
    /// never stored and never shown.
    nonisolated private static func workoutEffortReadTypes() -> Set<HKObjectType> {
        [
            HKQuantityType(.workoutEffortScore),
            HKQuantityType(.estimatedWorkoutEffortScore)
        ]
    }

    nonisolated private static func bodyProfileReadTypes() throws -> Set<HKObjectType> {
        [
            try characteristicType(.dateOfBirth),
            try characteristicType(.biologicalSex),
            try quantityType(.height),
            try quantityType(.bodyMass)
        ]
    }

    nonisolated private static func bodyProfileWriteTypes() throws -> Set<HKSampleType> {
        [
            try quantityType(.height),
            try quantityType(.bodyMass)
        ]
    }

    private static func age(from components: DateComponents?) -> Int? {
        guard let components,
              let birthDate = Calendar.current.date(from: components) else { return nil }
        let age = Calendar.current.dateComponents([.year], from: birthDate, to: Date()).year
        return age.map { min(max($0, 0), 130) }
    }

    private static func biologicalSex(from healthSex: HKBiologicalSex?) -> BiologicalSex? {
        switch healthSex {
        case .female: .female
        case .male: .male
        default: nil
        }
    }

    nonisolated private static func characteristicType(_ identifier: HKCharacteristicTypeIdentifier) throws -> HKCharacteristicType {
        guard let type = HKCharacteristicType.characteristicType(forIdentifier: identifier) else {
            throw HealthKitServiceError.missingHealthType(identifier.rawValue)
        }
        return type
    }

    /// Resolves a quantity-type identifier, throwing ``HealthKitServiceError/missingHealthType(_:)``
    /// instead of returning an optional.
    nonisolated public static func quantityType(_ identifier: HKQuantityTypeIdentifier) throws -> HKQuantityType {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else {
            throw HealthKitServiceError.missingHealthType(identifier.rawValue)
        }
        return type
    }

    /// Resolves a category-type identifier, throwing ``HealthKitServiceError/missingHealthType(_:)``
    /// instead of returning an optional.
    nonisolated public static func categoryType(_ identifier: HKCategoryTypeIdentifier) throws -> HKCategoryType {
        guard let type = HKCategoryType.categoryType(forIdentifier: identifier) else {
            throw HealthKitServiceError.missingHealthType(identifier.rawValue)
        }
        return type
    }
}

/// The three-way availability triage the Health settings surfaces present, separating the two
/// causes ``AuthorizationSnapshot/isAvailable`` folds into one `false`.
///
/// The master toggle defaults to OFF, so on every fresh install the folded Bool is `false` for a
/// reason the user can fix — rendering the device-incapable message for that state told every new
/// user their hardware can't do Health, with no way out. Derived by
/// ``HealthKitAuthorizationViewModel/availabilityState``.
public enum HealthAvailabilityState: Equatable {
    /// This hardware has no Health store (`HKHealthStore.isHealthDataAvailable()` is false).
    /// Nothing in Fernlet can change that, so the UI states the fact and offers no action.
    case deviceUnavailable
    /// The device has a Health store, but the master integration toggle (Privacy & Data) is off —
    /// the state every fresh install starts in. The UI must name that cause and route to the toggle.
    case integrationOff
    /// The integration is live: present the per-capability rows.
    case available
}

/// Observable view model behind the Health authorization UI (Settings sheet, period-tracker and
/// log-period sheets): drives per-capability permission requests, body-profile import/sync, and
/// per-capability context refreshes, publishing progress and user-facing status text.
///
/// A thin, stateless-by-intent layer over ``HealthKitServicing`` — it holds no health data, only
/// the latest ``AuthorizationSnapshot``, an `isRequesting` flag, and a `statusMessage` the views
/// render verbatim. Which capabilities the user has EVER requested is remembered by
/// ``HealthCapabilityRequestLedger`` (HealthKit itself never reveals whether a prompt was shown), so
/// the UI can distinguish "never asked" from "asked and denied". Errors are absorbed into
/// `statusMessage` rather than thrown — every flow degrades to "manual entries remain available"
/// messaging. `@MainActor` `@Observable`; the injected service is `@ObservationIgnored`.
///
/// - Important: the ledger is read through on every access and never cached here, because several of
///   these view models coexist (Settings, the period sheets) and a wipe or a "turn Health off" on one
///   must not be undone by another's stale copy. The consequence is that `requestedCapabilities` is
///   NOT observation-tracked: a view re-reads it because the same flows publish ``statusMessage`` and
///   ``isRequesting``, not because the ledger changed. A future surface that needs to react to a
///   ledger change made elsewhere in the process must observe something else — do not reintroduce a
///   cached `Set` to get invalidation.
@MainActor
@Observable
public final class HealthKitAuthorizationViewModel {
    /// Latest availability + write-status snapshot; refreshed after every request/flow.
    public private(set) var snapshot: AuthorizationSnapshot
    /// User-facing outcome text for the last action, rendered verbatim by the settings UI.
    public private(set) var statusMessage: String = ""
    /// True while an authorization or Health fetch is in flight (drives progress UI).
    public private(set) var isRequesting = false
    /// Which ``HealthAvailabilityState`` the Health settings surfaces should present.
    ///
    /// The device fact is read live from the service (hardware capability never changes mid-run);
    /// the master toggle arrives through the observation-tracked ``snapshot``, so ``refresh()``
    /// and every request flow keep this current.
    public var availabilityState: HealthAvailabilityState {
        guard service.isHealthDataAvailable() else { return .deviceUnavailable }
        return snapshot.isAvailable ? .available : .integrationOff
    }
    /// Capabilities the user has ever been prompted for — read through to
    /// ``HealthCapabilityRequestLedger`` on every access, never cached (see the type's Important note).
    var requestedCapabilities: Set<HealthCapability> {
        HealthCapabilityRequestLedger.requestedCapabilities(
            keychainService: ledgerKeychainService,
            legacyDefaults: ledgerDefaults
        )
    }

    @ObservationIgnored
    private let service: HealthKitServicing
    /// Keychain slot for the request ledger. Test-isolation seam only — production uses
    /// ``HealthKitAnchorKeychain/service``.
    @ObservationIgnored
    private let ledgerKeychainService: String
    /// Defaults suite carrying the ledger's legacy plaintext copy. Test-isolation seam only.
    @ObservationIgnored
    private let ledgerDefaults: UserDefaults

    /// - Parameters:
    ///   - service: The gateway to drive; defaults to a fresh ``HealthKitService``.
    ///   - ledgerKeychainService: Slot for the ``HealthCapabilityRequestLedger``. Test seam.
    ///   - ledgerDefaults: Defaults suite holding the ledger's legacy plaintext copy. Test seam.
    public init(
        service: HealthKitServicing? = nil,
        ledgerKeychainService: String = HealthKitAnchorKeychain.service,
        ledgerDefaults: UserDefaults = .standard
    ) {
        let resolvedService = service ?? HealthKitService()
        self.service = resolvedService
        self.snapshot = resolvedService.currentAuthorizationSnapshot()
        self.ledgerKeychainService = ledgerKeychainService
        self.ledgerDefaults = ledgerDefaults
        // The DEVICE fact, not the folded `snapshot.isAvailable`: the folded flag is also false
        // when merely the master toggle is off — every fresh install — and claiming device
        // incapability there stated the wrong cause. The settings screen presents its own routed
        // integration-off card for that state, so no status text is set for it here.
        if !resolvedService.isHealthDataAvailable() {
            statusMessage = String(localized: "health.status.deviceUnavailable",
                                   defaultValue: "Health data is not available on this device.", bundle: .module,
                                   comment: "Settings › Health status line on a device with no Apple Health (for example an iPad).")
        }
    }

    /// Re-reads the authorization snapshot without prompting (e.g. on scene re-activation).
    public func refresh() {
        snapshot = service.currentAuthorizationSnapshot()
    }

    /// Whether this capability's system prompt has ever been triggered from Fernlet.
    public func hasRequested(_ capability: HealthCapability) -> Bool {
        requestedCapabilities.contains(capability)
    }

    /// Runs the system authorization prompt for one capability, then refreshes the snapshot and
    /// reports the outcome in `statusMessage`.
    public func request(_ capability: HealthCapability) async {
        isRequesting = true
        statusMessage = ""
        defer { isRequesting = false }

        do {
            _ = try await service.requestAuthorization(for: capability)
            markRequested(capability)
            snapshot = service.currentAuthorizationSnapshot()
            statusMessage = String(localized: "health.status.accessUpdated",
                                   defaultValue: "Updated Health access for \(capability.inSentenceName).", bundle: .module,
                                   comment: "Settings › Health status line after the Health permission sheet closed. The placeholder is a permission kind read mid-sentence, e.g. 'body profile'.")
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    /// Sets `statusMessage` to the manual-revocation walkthrough — iOS gives apps no API to revoke
    /// Health permissions themselves.
    public func showRevocationInstructions(for capability: HealthCapability) {
        statusMessage = String(localized: "health.status.revokeInstructions",
                               defaultValue: "To revoke \(capability.inSentenceName) access, open Settings > Privacy & Security > Health > Fernlet. iOS does not allow apps to revoke Health permissions directly.",
                               bundle: .module,
                               comment: "Settings › Health: how to take back a Health permission. The placeholder is a permission kind read mid-sentence. 'Settings > Privacy & Security > Health > Fernlet' is the iOS Settings path: use the names iOS shows in this language.")
    }

    /// Sets `statusMessage` to the 16+ age-gate explanation shown instead of the intimate-logging
    /// authorization flow when the user is below the gate.
    public func showIntimateLoggingAgeWallMessage() {
        statusMessage = String(localized: "health.status.intimateAgeWall",
                               defaultValue: "Intimate logging is available at 16 and older. Fernlet checks your age range with Apple — see Settings › Intimacy.",
                               bundle: .module,
                               comment: "Settings › Health: shown instead of the intimate-logging Health permission for someone under 16.")
    }

    /// First-time body-profile import: prompts for authorization, then returns the fields Health
    /// supplied — raw, for the caller to keep DEVICE-LOCAL (2026-09-23: it used to return them already
    /// merged into the user's profile, which the caller then wrote into the synced settings). Nil when
    /// Health supplied nothing (the message explains the fallback).
    public func importBodyProfile() async -> HealthBodyProfile? {
        await loadBodyProfile(requestsAuthorization: true)
    }

    /// Re-pulls the body profile without prompting (for already-authorized refreshes); same contract
    /// as ``importBodyProfile()``.
    public func updateBodyProfile() async -> HealthBodyProfile? {
        await loadBodyProfile(requestsAuthorization: false)
    }

    /// Writes the profile's height/weight back to Health, but only when Fernlet's sharing for body
    /// measurements is on AND both types show write authorization — otherwise silently no-ops
    /// rather than prompting (a user who stopped sharing is not told on every Stepper tick that
    /// nothing was sent; the service's own write gate would refuse it anyway).
    public func syncBodyProfileMeasurements(_ profile: UserNutritionProfile) async {
        guard service.isWriteSharingEnabled(for: .bodyProfile),
              snapshot.status(for: HKQuantityTypeIdentifier.height.rawValue) == .sharingAuthorized,
              snapshot.status(for: HKQuantityTypeIdentifier.bodyMass.rawValue) == .sharingAuthorized else { return }
        do {
            try await service.saveBodyProfileMeasurements(profile)
            snapshot = service.currentAuthorizationSnapshot()
        } catch {
            statusMessage = String(localized: "health.status.measurementsFailed",
                                   defaultValue: "Could not update height or weight in Health. \(error.localizedDescription)",
                                   bundle: .module,
                                   comment: "Settings › Health: writing height or weight to Apple Health failed. The placeholder is the system's own error sentence.")
        }
    }

    /// Fetches today's `HealthDailyContext` restricted to one capability, for the settings "update
    /// now" affordance. Returns nil (with a fallback message) on any failure.
    public func updateHealthContext(for capability: HealthCapability) async -> HealthDailyContext? {
        isRequesting = true
        statusMessage = ""
        defer { isRequesting = false }

        do {
            let context = try await service.loadDailyHealthContext(referenceDate: .now, capabilities: [capability])
            markRequested(capability)
            statusMessage = String(localized: "health.status.contextUpdated",
                                   defaultValue: "Updated \(capability.inSentenceName) data from Health.", bundle: .module,
                                   comment: "Settings › Health: a permission kind's data was refreshed from Apple Health. The placeholder is the kind read mid-sentence, e.g. 'activity context'.")
            return context
        } catch {
            statusMessage = String(localized: "health.status.contextUnavailable",
                                   defaultValue: "\(capability.title) update was unavailable. Manual app entries remain available. \(error.localizedDescription)",
                                   bundle: .module,
                                   comment: "Settings › Health: refreshing a permission kind from Apple Health failed. The first placeholder is the kind's name as a heading, the second the system's own error sentence.")
            return nil
        }
    }

    private func loadBodyProfile(requestsAuthorization: Bool) async -> HealthBodyProfile? {
        isRequesting = true
        statusMessage = ""
        defer { isRequesting = false }

        do {
            let healthProfile = requestsAuthorization
                ? try await service.requestBodyProfileAuthorization()
                : try await service.loadBodyProfile()
            markRequested(.bodyProfile)
            snapshot = service.currentAuthorizationSnapshot()
            guard healthProfile.appliedFieldCount > 0 else {
                statusMessage = String(localized: "health.status.bodyProfileEmpty",
                                       defaultValue: "No body profile data was available from Health. Manual settings will be used.",
                                       bundle: .module,
                                       comment: "Settings › Health: Apple Health supplied no age, sex, height or weight.")
                return nil
            }
            statusMessage = Self.bodyProfileMessage(for: healthProfile, imported: requestsAuthorization)
            return healthProfile
        } catch {
            statusMessage = String(localized: "health.status.bodyProfileFailed",
                                   defaultValue: "Health profile update was unavailable. Manual settings will be used. \(error.localizedDescription)",
                                   bundle: .module,
                                   comment: "Settings › Health: reading the body profile from Apple Health failed. The placeholder is the system's own error sentence.")
            return nil
        }
    }

    /// The status line after a body-profile read that supplied at least one field.
    ///
    /// The partial case agrees its count by grammar agreement in `AttributedString(localized:)` (a
    /// fixed "fields" read "Updated 1 fields") and lists the missing fields with the locale's own
    /// narrow list format, which in English is the ", " join this line always used.
    private static func bodyProfileMessage(for profile: HealthBodyProfile, imported: Bool) -> String {
        guard !profile.missingFieldDisplayNames.isEmpty else {
            if imported {
                return String(localized: "health.status.bodyProfileImported", defaultValue: "Imported body profile from Health.",
                              bundle: .module, comment: "Settings › Health: the first body-profile import from Apple Health supplied every field.")
            }
            return String(localized: "health.status.bodyProfileUpdated", defaultValue: "Updated body profile from Health.",
                          bundle: .module, comment: "Settings › Health: a body-profile refresh from Apple Health supplied every field.")
        }
        let missing = profile.missingFieldDisplayNames.formatted(.list(type: .and, width: .narrow))
        let line = AttributedString(
            localized: "health.status.bodyProfilePartial",
            defaultValue: "Updated ^[\(profile.appliedFieldCount) field](inflect: true) from Health. Manual settings remain for \(missing).",
            bundle: .module,
            comment: "Settings › Health: Apple Health supplied only some body-profile fields. The count agrees with 'field' automatically; the second placeholder lists the fields it did not supply, e.g. 'age, sex'.")
        return String(line.characters)
    }

    /// Records the prompt in the persisted ledger.
    ///
    /// Straight through to ``HealthCapabilityRequestLedger/record(_:keychainService:legacyDefaults:)``,
    /// which read-modify-writes the stored row. It deliberately does NOT union a set held here: this
    /// instance may have been alive across a wipe or a "turn Health off" performed by another
    /// instance, and writing a remembered union would resurrect the whole pre-clear ledger.
    private func markRequested(_ capability: HealthCapability) {
        HealthCapabilityRequestLedger.record(
            capability,
            keychainService: ledgerKeychainService,
            legacyDefaults: ledgerDefaults
        )
    }
}

extension HKAuthorizationStatus {
    /// Short user-facing label for a write status ("Not requested" / "Write denied" /
    /// "Write allowed"), shown on the settings capability rows.
    public var fernletLabel: String {
        switch self {
        case .notDetermined: "Not requested"
        case .sharingDenied: "Write denied"
        case .sharingAuthorized: "Write allowed"
        @unknown default: "Unknown"
        }
    }
}

/// What each gateway error means for a cycle entry's Apple Health copy, so `PeriodTrackerStore` can
/// report it without naming this module (period-data design 2026-09-30, §6.3): a closed sharing
/// switch is no failure (nothing was meant to be copied), no Health store is "unavailable", and the
/// rest are failures.
extension HealthKitServiceError: PeriodHealthCopyErrorClassifying {
    public var periodHealthCopyFailure: PeriodLogOutcome.HealthCopyFailure? {
        switch self {
        case .sharingTurnedOff: nil
        case .healthDataUnavailable: .healthUnavailable
        case .missingHealthType, .cacheClearerUnavailable, .invalidMeasurement: .other
        }
    }
}

/// The Apple Health MIRROR of Fernlet's sealed cycle records, for the narrow `PeriodHealthKitServicing`
/// seam owned by `PeriodTrackerStore` (in the PrivateHealthStore module; period-data design
/// 2026-09-30, §7). The conformance lives here — beside ``HealthKitService`` — because it reaches into
/// the service's internals (`save`, the store seam, the gate); it is the reason this gateway target
/// depends on PrivateHealthStore, a wall-legal edge (only AIProviders/CloudKitSync are barred from the
/// sealed stores).
///
/// Since the cutover the sealed record is the source of truth: a copy of its clinical block is written
/// only while cycle sharing is on, every sample stamped with the record id twice
/// (`HKMetadataKeyExternalUUID` and the frozen `FernletCycleRecordMirror.recordIDKey` that tells a
/// mirror from a pre-cutover sample). Deletes of Fernlet's own copies are ungated; the legacy read
/// throws rather than answering an empty "not asked".
extension HealthKitService: PeriodHealthKitServicing {
    /// The write-sharing rule for cycle tracking (``isWriteSharingEnabled(for:)``).
    public func isCycleMirrorEnabled() -> Bool {
        isWriteSharingEnabled(for: .cycleTracking)
    }

    /// Whether the cycle capability was requested and is switched on — the only state in which the
    /// Cycle page reads Apple Health at all.
    public func isCycleHealthReadEnabled() -> Bool {
        isCapabilityRequestedAndEnabled(.cycleTracking)
    }

    /// Whether every cycle type has been asked about (no prompt would show), so an empty legacy read
    /// is an honest "none" (§8.3 step 1). Never prompts.
    public func cycleReadAuthorizationDetermined() async -> Bool {
        await authorizationRequestStatus(for: .cycleTracking) == .unnecessary
    }

    /// Writes the record's clinical block as Apple Health samples (flow, temperature, mucus,
    /// ovulation test, spotting — whichever are set). Gated twice before anything is built into the
    /// store: Fernlet's cycle sharing (``HealthKitServiceError/sharingTurnedOff``) and Apple Health's
    /// OWN share grant for every type (the `HKError` HealthKit's save would throw), then through the
    /// one sample door, ``save(_:)``, which gates again by type. A record with no clinical field
    /// writes nothing. Audited by type only.
    public func writeMirror(of record: CycleRecord) async throws {
        let samples = try Self.periodSamples(for: record)
        guard !samples.isEmpty else { return }
        try requireWriteSharing(.cycleTracking)
        try requireHealthShareGrant(for: samples)
        try await save(samples)
        FernletAuditLog.log("hk.write.saved", context: ["type": "cycle"])
    }

    /// Throws the `HKError` HealthKit's own save would, before anything is written, when Apple Health
    /// has not granted Fernlet share access to every type in `samples`: `.errorAuthorizationDenied`
    /// for a type the user turned down, `.errorAuthorizationNotDetermined` for one never asked. Audited
    /// by type identifier only, never a value.
    private func requireHealthShareGrant(for samples: [HKSample]) throws {
        for sample in samples {
            let status = storeController.authorizationStatus(for: sample.sampleType)
            guard status != .sharingAuthorized else { continue }
            FernletAuditLog.log("healthkit.write.refusedByHealth", context: ["type": sample.sampleType.identifier])
            throw HKError(status == .sharingDenied ? .errorAuthorizationDenied : .errorAuthorizationNotDetermined)
        }
    }

    /// Deletes Fernlet's own samples of the five cycle kinds whose external UUID is the record id —
    /// a post-cutover mirror and a pre-cutover sample the import gave that id alike. UNGATED (a delete
    /// puts nothing into Health, and "sharing off" must not strand Fernlet's copies) and own-source
    /// only (`HKSource.default()`, which HealthKit enforces anyway). Every kind is attempted, so one
    /// refused kind never strands the rest (the "delete everything" sweep's stance):
    /// - a kind Fernlet was never granted, or with nothing matching, counts 0
    ///   (`isExpectedDeleteSkip(_:)`);
    /// - a kind whose share access the user DENIED is reported in
    ///   `CycleMirrorDeletion.refusedKinds`, not thrown — HealthKit cannot say whether it was never
    ///   granted (nothing of Fernlet's there) or taken away after a copy was written, so the store
    ///   weighs it against the record (review round 1, R2);
    /// - any other failure is rethrown once every kind was attempted.
    ///
    /// Audited by counts only.
    ///
    /// - Returns: How many samples were deleted (0 on a device without Health) and the refused kinds.
    public func deleteMirror(recordID: UUID) async throws -> CycleMirrorDeletion {
        guard isHealthDataAvailable() else { return CycleMirrorDeletion() }
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [recordID.uuidString])
        ])
        var deletion = CycleMirrorDeletion()
        var firstFailure: Error?
        for kind in CycleMirrorSampleKind.allCases {  // R2: five kinds.
            do {
                deletion.deletedCount += try await storeController.deleteObjects(of: try Self.periodSampleType(for: kind), predicate: predicate)
            } catch let error as HKError where Self.isExpectedDeleteSkip(error) {
                continue
            } catch let error as HKError where error.code == .errorAuthorizationDenied {
                deletion.refusedKinds.insert(kind)
            } catch {
                firstFailure = firstFailure ?? error
            }
        }
        FernletAuditLog.log("hk.cycleMirror.deleted", context: [
            "count": "\(deletion.deletedCount)",
            "refused": "\(deletion.refusedKinds.count)",
            "failed": firstFailure == nil ? "false" : "true"
        ])
        if let firstFailure { throw firstFailure }
        return deletion
    }

    /// Deletes Fernlet-authored samples a Health-only Fernlet day shows (an earlier install's or the
    /// other iPhone's copies). Filtered again to Fernlet's own source (HealthKit refuses another app's
    /// objects, and one foreign sample would fail the batch); ungated, like every delete of Fernlet's
    /// own data.
    ///
    /// - Returns: How many samples were deleted; 0 on a device without Health.
    public func deleteFernletAuthored(_ samples: [HKSample]) async throws -> Int {
        guard isHealthDataAvailable() else { return 0 }
        let ownBundleID = Bundle.main.bundleIdentifier ?? ""
        let own = samples.filter { !ownBundleID.isEmpty && $0.sourceRevision.source.bundleIdentifier == ownBundleID }
        guard !own.isEmpty else { return 0 }
        try await storeController.delete(own)
        FernletAuditLog.log("hk.cycleCopies.deleted", context: ["count": "\(own.count)"])
        return own.count
    }

    /// The Cycle page's Health half: every cycle sample in the range (``loadPeriodEvents(in:)``,
    /// empty where nothing is readable).
    public func loadHealthCycleSamples(in range: DateInterval) async throws -> [HKSample] {
        try await loadPeriodEvents(in: range)
    }

    /// Fernlet's OWN cycle samples with no `FernletCycleRecordMirror/recordIDKey` — the pre-cutover
    /// ones the legacy import adopts (§8.3) — all time, at most `limit`. Deliberately WITHOUT the
    /// unrequested-type-reads-empty rule of ``loadPeriodEvents(in:)``: every error throws, so an empty
    /// answer can only mean "none" and the import never finishes without its data (R2-F8).
    public func loadLegacyFernletCycleSamples(limit: Int) async throws -> [HKSample] {
        guard isHealthDataAvailable() else { throw HealthKitServiceError.healthDataUnavailable }
        guard limit > 0 else { return [] }
        let ownSamples = HKQuery.predicateForObjects(from: HKSource.default())
        var legacy: [HKSample] = []
        for type in try Self.periodSampleTypes() {  // R2: five types.
            try Task.checkCancellation()
            let page = try await samples(for: type, predicate: ownSamples, limit: max(0, limit - legacy.count))
            legacy += page.filter { $0.metadata?[FernletCycleRecordMirror.recordIDKey] == nil }
            guard legacy.count < limit else { break }
        }
        return Array(legacy.prefix(limit))
    }

    /// Fetches every cycle-related sample (all five period sample types, whatever their source
    /// app) in the range, sorted by start date — the Cycle page's Health half, and Home's recent-flow
    /// highlight.
    ///
    /// Empty, not an error, where nothing is READABLE: on a device without Health, and for a type
    /// Fernlet was never asked to read (``isUnrequestedReadError(_:)``). A type the user DENIED
    /// already reads as empty (HealthKit hides read denial), so an unrequested one reads the same
    /// way. Every other failure still throws.
    public func loadPeriodEvents(in dateRange: DateInterval) async throws -> [HKSample] {
        guard isHealthDataAvailable() else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: dateRange.start, end: dateRange.end, options: .strictStartDate)
        var allSamples: [HKSample] = []
        for sampleType in try Self.periodSampleTypes() {
            try Task.checkCancellation()
            allSamples += try await readablePeriodSamples(for: sampleType, predicate: predicate)
        }
        try Task.checkCancellation()
        return allSamples.sorted { $0.startDate < $1.startDate }
    }

    /// Whether `error` is HealthKit refusing a query because Fernlet never asked to read that type
    /// (`HKError.Code.errorAuthorizationNotDetermined`) — nothing readable, rather than a failure.
    nonisolated public static func isUnrequestedReadError(_ error: any Error) -> Bool {
        (error as? HKError)?.code == .errorAuthorizationNotDetermined
    }

    /// One period type's samples, or none when Fernlet was never asked to read it (see
    /// ``loadPeriodEvents(in:)``). Audited by type identifier, so an empty page is traceable.
    private func readablePeriodSamples(for type: HKSampleType, predicate: NSPredicate) async throws -> [HKSample] {
        do {
            return try await samples(for: type, predicate: predicate)
        } catch let error where Self.isUnrequestedReadError(error) {
            FernletAuditLog.log("healthkit.read.notRequested", context: ["type": type.identifier])
            return []
        }
    }

    /// THE cycle sample builder: one sample per clinical field the record sets, all from the record's
    /// time, each stamped with the record id as `HKMetadataKeyExternalUUID` AND
    /// `FernletCycleRecordMirror/recordIDKey` (so the id alone identifies Fernlet's copy, §5.1), and
    /// the `HKMetadataKeyMenstrualCycleStart` flag (forced false on the intermenstrual-bleeding sample —
    /// spotting never starts a cycle). The temperature goes in the unit it was entered in. A record
    /// whose clinical block is unknown or empty builds nothing.
    nonisolated public static func periodSamples(for record: CycleRecord) throws -> [HKSample] {
        guard let clinical = record.clinical else { return [] }
        let start = record.loggedAt
        let end = start.addingTimeInterval(60)
        var metadata: [String: Any] = [
            HKMetadataKeyExternalUUID: record.id.uuidString,
            FernletCycleRecordMirror.recordIDKey: record.id.uuidString,
            HKMetadataKeyMenstrualCycleStart: clinical.isCycleStart
        ]
        var samples: [HKSample] = []
        if let flowLevel = clinical.flowLevel {
            samples.append(HKCategorySample(type: try categoryType(.menstrualFlow), value: flowLevel.hkValue, start: start, end: end, metadata: metadata))
        }
        if let temperature = clinical.basalBodyTemperature {
            let unit: HKUnit = clinical.temperatureUnit == .fahrenheit ? .degreeFahrenheit() : .degreeCelsius()
            samples.append(HKQuantitySample(type: try quantityType(.basalBodyTemperature), quantity: HKQuantity(unit: unit, doubleValue: temperature), start: start, end: end, metadata: metadata))
        }
        if let mucus = clinical.cervicalMucusQuality {
            samples.append(HKCategorySample(type: try categoryType(.cervicalMucusQuality), value: mucus.hkValue, start: start, end: end, metadata: metadata))
        }
        if let ovulation = clinical.ovulationTestResult {
            samples.append(HKCategorySample(type: try categoryType(.ovulationTestResult), value: ovulation.hkValue, start: start, end: end, metadata: metadata))
        }
        if clinical.hasIntermenstrualBleeding {
            metadata[HKMetadataKeyMenstrualCycleStart] = false
            samples.append(HKCategorySample(type: try categoryType(.intermenstrualBleeding), value: HKCategoryValue.notApplicable.rawValue, start: start, end: end, metadata: metadata))
        }
        return samples
    }

    /// The five cycle-tracking sample types the period seam reads and writes, in
    /// `CycleMirrorSampleKind` order.
    nonisolated static func periodSampleTypes() throws -> [HKSampleType] {
        try CycleMirrorSampleKind.allCases.map(periodSampleType(for:))
    }

    /// The Apple Health sample type one mirror kind is — the one mapping between the store's
    /// `CycleMirrorSampleKind` and HealthKit, which ``periodSamples(for:)`` writes by
    /// (`HealthKitWriteGateTests` pins the two against each other).
    nonisolated public static func periodSampleType(for kind: CycleMirrorSampleKind) throws -> HKSampleType {
        switch kind {
        case .menstrualFlow: return try categoryType(.menstrualFlow)
        case .basalBodyTemperature: return try quantityType(.basalBodyTemperature)
        case .cervicalMucusQuality: return try categoryType(.cervicalMucusQuality)
        case .ovulationTestResult: return try categoryType(.ovulationTestResult)
        case .intermenstrualBleeding: return try categoryType(.intermenstrualBleeding)
        }
    }

    /// One-shot unsorted sample fetch for any sample type (period seam helper). `limit` is HealthKit's
    /// own: `HKObjectQueryNoLimit` (0) reads everything.
    private func samples(for type: HKSampleType, predicate: NSPredicate?, limit: Int = HKObjectQueryNoLimit) async throws -> [HKSample] {
        try await executeOneShot { completion in
            HKSampleQuery(sampleType: type, predicate: predicate, limit: limit, sortDescriptors: nil) { _, samples, error in
                if let error { completion(.failure(error)) } else { completion(.success(samples ?? [])) }
            }
        }
    }
}

// MARK: - Live heart rate in guided workouts (comparison report idea 9, roadmap step 4b, 2026-10-20)

/// The iPhone's one workout session (new in iOS 26) for a guided workout — the gateway's one door that runs a
/// session, kept in this file beside the others because no shipping file outside it may touch the Health
/// store (`HealthKitWriteGateTests`).
///
/// **Two claims, one session.** The *heart-rate claim* (``start(activity:onReading:onEnded:)`` /
/// ``stop()``) reads heart rate for guided cardio's zone cue and, since 2026-12-19, quietly while lifting.
/// The *keep-awake claim* (``keepAwake(activity:onEnded:)`` / ``stopKeepingAwake()``, roadmap N118,
/// 2027-01-01) collects nothing: a running session is what keeps a locked iPhone running Fernlet (owner's
/// phone trial, 2027-01-01; Apple documents this only for the watch), so the app's timer can make the
/// workout card alert when a rest ends. The session runs while either claim is held and ends when neither
/// is; heart rate is collected exactly while the heart-rate claim is held, so the keep-awake claim never
/// widens what is read. The app makes one source and hands it to both claimants.
///
/// **Where a live reading comes from** (researched 2026-10-20; device checks owed): a Bluetooth LE strap
/// on the standard Heart Rate GATT profile paired with the iPhone, Powerbeats Pro 2 (WWDC25 session 322,
/// "Track workouts with HealthKit on iOS and iPadOS"), and AirPods Pro 3 (Apple's support article on
/// heart rate during workouts with third-party apps). Not an Apple Watch in real time: nothing documents
/// a watch feeding an iPhone-only session — Apple's path is a watch app mirroring its session — so a
/// watch wearer sees the talk test. The iPhone alone has no sensor.
///
/// **Gated like a write.** A running session lets HealthKit record the sensor's samples, so both claims
/// check Fernlet's workout sharing (master and workout switch, read live) themselves, as every write door
/// does — the app's own check cannot be the only one. **Never a second workout:** the builder's workout is
/// DISCARDED whenever the session ends; the guided run's log, through
/// ``HealthKitService/saveWorkout(_:)``, stays the one workout Fernlet writes, with its provenance
/// metadata, tombstones and edit re-sync. HealthKit keeps the samples the sensor delivered, as for any
/// workout app. The data source collects heart rate and nothing else, and that only under its claim.
///
/// Concurrency: main-actor (this module's default); HealthKit calls the delegates on a background queue,
/// so they are `nonisolated` and hop to the main actor before touching any state. The Health store is
/// made on first use, so a process that never starts a session never touches HealthKit.
public final class HealthKitLiveHeartRateSource: NSObject {
    /// What the heart-rate claim is owed while it is held.
    private struct HeartRateClaim {
        /// Where readings go.
        let onReading: @MainActor (Int) -> Void
        /// Called when the session stops by itself (a failure), not when ``stop()`` lets go.
        let onEnded: @MainActor () -> Void
    }

    /// The Health store the session, its builder and its data source share.
    private lazy var healthStore = HKHealthStore()
    /// The running session, if any.
    private var session: HKWorkoutSession?
    /// The running session's live builder, if any.
    private var builder: HKLiveWorkoutBuilder?
    /// The running session's data source: everything off, heart rate on only while ``heartRate`` is held.
    private var dataSource: HKLiveWorkoutDataSource?
    /// Whether the data source is collecting heart rate right now.
    private var collectsHeartRate = false
    /// The heart-rate claim, while the zone cue or the lifting watch holds it.
    private var heartRate: HeartRateClaim?
    /// The keep-awake claim's "the session stopped by itself", while the rest alert holds it.
    private var awakeEnded: (@MainActor () -> Void)?
    /// A session start in flight, so two claims made in the same moment share one session.
    private var beginning: Task<Bool, Never>?

    /// Creates an idle source; nothing touches HealthKit until a session starts.
    public override init() {
        super.init()
    }

    /// A start in flight ends with the source (the memory wall's ML1).
    isolated deinit {
        beginning?.cancel()
    }

    /// Whether this device has a Health store at all.
    public var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Whether the session is collecting heart rate right now. Read by tests of the two claims.
    public var isCollectingHeartRate: Bool { collectsHeartRate }

    /// Asks Apple Health to let Fernlet read heart rate — the system sheet, shown only when the person has
    /// not answered before. Called only from the person turning "Heart rate during workouts" on. Returns
    /// whether the request completed; HealthKit never reveals a read grant.
    public func requestReadAccess() async -> Bool {
        guard isAvailable else { return false }
        let read: Set<HKObjectType> = [HKQuantityType(.heartRate)]
        do {
            try await healthStore.requestAuthorization(toShare: Set<HKSampleType>(), read: read)
            return true
        } catch {
            FernletAuditLog.log("workout.zones.readRequestFailed", context: ["errorType": "\(type(of: error))"])
            return false
        }
    }

    /// Takes the heart-rate claim: the session (started now unless the keep-awake claim already runs it)
    /// collects heart rate, delivering each new reading in whole beats per minute to `onReading`, and calling
    /// `onEnded` if the session stops by itself. Refused (false) when Fernlet's workout sharing is off, Health
    /// is missing, or HealthKit declines.
    public func start(
        activity: WorkoutActivityType,
        onReading: @escaping @MainActor (Int) -> Void,
        onEnded: @escaping @MainActor () -> Void
    ) async -> Bool {
        guard heartRate == nil else { return true }
        guard Self.workoutSharingAllowed() else {
            FernletAuditLog.log("workout.zones.sessionRefusedBySharing")
            return false
        }
        heartRate = HeartRateClaim(onReading: onReading, onEnded: onEnded)
        guard await sessionRunning(activity: activity) else {
            heartRate = nil
            return false
        }
        settleClaims()
        return true
    }

    /// Lets go of the heart-rate claim: heart rate is no longer collected, and the session ends (its workout
    /// discarded) unless the keep-awake claim still holds it. Safe to call with nothing running.
    public func stop() {
        heartRate = nil
        settleClaims()
    }

    /// Takes the keep-awake claim (roadmap N118, 2027-01-01): a session runs (started now unless the
    /// heart-rate claim already runs it) only so iOS keeps Fernlet running while the phone is locked, and
    /// the app's own timer can make the workout card alert at a rest's end. This claim collects NOTHING:
    /// heart rate is read only while the heart-rate claim is held too. `onEnded` is called if the session
    /// stops by itself. Refused (false) when Fernlet's workout sharing is off, Health is missing, or
    /// HealthKit declines. Gated like a write for the same reason as ``start(activity:onReading:onEnded:)``.
    public func keepAwake(activity: WorkoutActivityType, onEnded: @escaping @MainActor () -> Void) async -> Bool {
        guard awakeEnded == nil else { return true }
        guard Self.workoutSharingAllowed() else {
            FernletAuditLog.log("workout.restAlert.sessionRefusedBySharing")
            return false
        }
        awakeEnded = onEnded
        guard await sessionRunning(activity: activity) else {
            awakeEnded = nil
            return false
        }
        settleClaims()
        return true
    }

    /// Lets go of the keep-awake claim: the session ends (its workout discarded) unless the heart-rate claim
    /// still holds it. Safe to call with nothing running.
    public func stopKeepingAwake() {
        awakeEnded = nil
        settleClaims()
    }

    /// Ends and discards a session HealthKit kept alive across a crash, if there is one. Nothing while a
    /// session of this process runs or is starting: that one is not left over.
    public func retireRecoveredSession() async {
        guard session == nil, beginning == nil else { return }
        await retireLeftOverSession()
    }

    /// Whole beats per minute from a heart-rate quantity, or nil for a value no heart makes.
    nonisolated public static func beatsPerMinute(_ quantity: HKQuantity) -> Int? {
        let value = quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        guard value.isFinite, abs(value) < 1_000 else { return nil }
        let bpm = Int(value.rounded())
        return HeartRateZones.plausibleBPM.contains(bpm) ? bpm : nil
    }

    /// Whether a session runs, starting one of `activity` when none does. Two callers in the same moment
    /// wait on the same start, so there is never a second session.
    private func sessionRunning(activity: WorkoutActivityType) async -> Bool {
        if let beginning { return await beginning.value }
        guard session == nil else { return true }
        let start = Task { [weak self] in
            guard let self else { return false }
            return await self.begin(activity: activity)
        }
        beginning = start
        let began = await start.value
        beginning = nil
        return began
    }

    /// Starts the session and its collection. Heart rate is collected from the first moment only when the
    /// heart-rate claim is already held.
    private func begin(activity: WorkoutActivityType) async -> Bool {
        await retireLeftOverSession()
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = ActivityTypeCatalog.hkActivityType(for: activity)
        configuration.locationType = .unknown
        guard let newSession = makeSession(configuration) else { return false }
        let liveBuilder = newSession.associatedWorkoutBuilder()
        let source = Self.quietSource(healthStore: healthStore, configuration: configuration)
        liveBuilder.dataSource = source
        newSession.delegate = self
        liveBuilder.delegate = self
        session = newSession
        builder = liveBuilder
        dataSource = source
        collectsHeartRate = false
        applyCollection()
        let now = Date()
        newSession.startActivity(with: now)
        guard await Self.beginCollection(liveBuilder, at: now) else {
            FernletAuditLog.log("workout.zones.collectionRefused")
            endSession()
            return false
        }
        return true
    }

    /// Brings the session in line with the claims held now: ended when neither is, and collecting heart
    /// rate exactly while the heart-rate claim is. Waits for a start in flight to land; its claimant calls
    /// this again then.
    private func settleClaims() {
        guard beginning == nil else { return }
        guard heartRate != nil || awakeEnded != nil else {
            endSession()
            return
        }
        applyCollection()
    }

    /// Turns heart-rate collection on or off to match the heart-rate claim.
    private func applyCollection() {
        guard let dataSource else { return }
        let wanted = heartRate != nil
        guard wanted != collectsHeartRate else { return }
        collectsHeartRate = wanted
        let type = HKQuantityType(.heartRate)
        if wanted {
            dataSource.enableCollection(for: type, predicate: nil)
        } else {
            dataSource.disableCollection(for: type)
        }
    }

    /// Ends the session and discards its workout. Safe to call with nothing running.
    private func endSession() {
        guard let session else { return }
        let ending = builder
        self.session = nil
        builder = nil
        dataSource = nil
        collectsHeartRate = false
        session.end()
        // Never a second workout in Health: the guided run's own log is the one writer.
        ending?.discardWorkout()
    }

    /// Ends and discards the session HealthKit kept alive across a crash, if there is one.
    private func retireLeftOverSession() async {
        guard isAvailable, session == nil else { return }
        guard let recovered = await Self.recoverSession(from: healthStore), recovered !== session else { return }
        FernletAuditLog.log("workout.zones.recoveredSessionRetired")
        recovered.end()
        recovered.associatedWorkoutBuilder().discardWorkout()
    }

    /// A new session for `configuration`, or nil (audited) when HealthKit refuses one.
    private func makeSession(_ configuration: HKWorkoutConfiguration) -> HKWorkoutSession? {
        do {
            return try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
        } catch {
            FernletAuditLog.log("workout.zones.sessionRefused", context: ["errorType": "\(type(of: error))"])
            return nil
        }
    }

    /// A reading arrived (on the main actor): pass it on while the heart-rate claim is held.
    private func deliver(_ bpm: Int) {
        guard session != nil, let heartRate else { return }
        heartRate.onReading(bpm)
    }

    /// The session stopped by itself: both claims are let go and the session tidied up, then each is told.
    private func sessionFailed() {
        guard session != nil else { return }
        let heartEnded = heartRate?.onEnded
        let keepAwakeEnded = awakeEnded
        heartRate = nil
        awakeEnded = nil
        endSession()
        heartEnded?()
        keepAwakeEnded?()
    }

    /// Fernlet's workout sharing with Apple Health, read live — the same rule every write door applies.
    private static func workoutSharingAllowed() -> Bool {
        HealthKitService.isWriteSharingEnabled(
            for: .workoutLogging,
            in: StoragePreferencesStore.currentPreferences(),
            healthDataAvailable: HKHealthStore.isHealthDataAvailable()
        )
    }

    /// A live data source for `configuration` that collects nothing — no heart rate, no energy, no
    /// distance — so a session adds nothing to Health by itself. Heart rate is turned on only while the
    /// heart-rate claim is held (``applyCollection()``).
    private static func quietSource(
        healthStore: HKHealthStore,
        configuration: HKWorkoutConfiguration
    ) -> HKLiveWorkoutDataSource {
        let source = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
        // R2: bounded by the data source's own default type set.
        for type in source.typesToCollect {
            source.disableCollection(for: type)
        }
        return source
    }

    /// Bridges `beginCollection` to `async`: whether collection began.
    private static func beginCollection(_ builder: HKLiveWorkoutBuilder, at date: Date) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            builder.beginCollection(withStart: date) { success, _ in
                continuation.resume(returning: success)
            }
        }
    }

    /// Bridges `recoverActiveWorkoutSession` to `async`: the session HealthKit kept across a crash, or nil.
    private static func recoverSession(from healthStore: HKHealthStore) async -> HKWorkoutSession? {
        await withCheckedContinuation { (continuation: CheckedContinuation<HKWorkoutSession?, Never>) in
            healthStore.recoverActiveWorkoutSession { session, _ in
                continuation.resume(returning: session)
            }
        }
    }
}

extension HealthKitLiveHeartRateSource: HKWorkoutSessionDelegate {
    nonisolated public func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        // Nothing to do: Fernlet starts and ends the session itself, and readings carry the news.
    }

    nonisolated public func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        let errorType = "\(type(of: error))"
        Task { @MainActor [weak self] in
            FernletAuditLog.log("workout.zones.sessionFailed", context: ["errorType": errorType])
            self?.sessionFailed()
        }
    }
}

extension HealthKitLiveHeartRateSource: HKLiveWorkoutBuilderDelegate {
    nonisolated public func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let heartRate = HKQuantityType(.heartRate)
        guard collectedTypes.contains(heartRate),
              let quantity = workoutBuilder.statistics(for: heartRate)?.mostRecentQuantity(),
              let bpm = Self.beatsPerMinute(quantity) else { return }
        Task { @MainActor [weak self] in
            self?.deliver(bpm)
        }
    }

    nonisolated public func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {
        // Events (pause, resume, laps) carry nothing the zone cue reads.
    }
}

// MARK: - The Apple Watch's workout session, mirrored to this iPhone (watch plan step 8, 2026-12-20)

/// One heart-rate reading from the Apple Watch's workout session, in memory only.
public struct MirroredHeartRateReading: Equatable, Sendable {
    /// How long a reading counts, as for the iPhone's own (`GuidedZonePlan.freshSeconds`).
    public static let freshSeconds: TimeInterval = 20
    /// Whole beats per minute.
    public let bpm: Int
    /// When it arrived on this iPhone.
    public let at: Date

    /// A reading of `bpm` that arrived at `at`.
    public init(bpm: Int, at: Date) {
        self.bpm = bpm
        self.at = at
    }

    /// Whether it is recent enough to show at `now`.
    public func isFresh(at now: Date) -> Bool {
        let age = now.timeIntervalSince(at)
        return age >= -1 && age <= Self.freshSeconds
    }
}

/// The Apple Watch's workout session as this iPhone sees it: Apple Health mirrors a session the watch runs for a
/// workout it carries, and this source holds it and its latest heart-rate reading.
///
/// **The mirroring handler is set at launch** (``listen()``), because Apple Health hands a mirrored session over only
/// to a handler already in place, and may launch Fernlet in the background to do so.
///
/// **Only read, never ended.** The watch runs the session, ends it and discards its workout
/// (`App/FernletWatch/WatchWorkoutSession.swift`); this iPhone never ends, discards or finishes it, so the guided
/// run's log stays the one workout Fernlet writes (`HealthKitWriteGateTests`). It makes no session of its own.
///
/// **Only by the person's leave.** A reading is kept only while ``allowed`` says so (the same rule as the iPhone's own
/// lifts and kept results, a run carried by the watch, and no decoy), in memory only, and dropped when the session
/// ends or the rule says no. Nothing is worked out from it here: what is worked out from heart rate stays on the
/// device that read it. No iPhone screen shows it yet; the "Running on Apple Watch" card (watch plan step 9) will.
///
/// Concurrency: main-actor (this module's default); HealthKit calls the handler and the delegates on its own queue,
/// so they hop to the main actor before touching any state.
@Observable
public final class MirroredLiveHeartRateSource: NSObject {
    /// The latest reading from the watch, or nil. In memory only.
    public private(set) var reading: MirroredHeartRateReading?
    /// Whether a reading may be kept right now. Read at every reading.
    @ObservationIgnored private let allowed: @MainActor () -> Bool
    /// The Health store the handler is set on, made at ``listen()``.
    @ObservationIgnored private var healthStore: HKHealthStore?
    /// The watch's session, while it runs.
    @ObservationIgnored private var session: HKWorkoutSession?

    /// Creates a source that keeps a reading only while `allowed` says so. Nothing touches HealthKit until ``listen()``.
    public init(allowed: @escaping @MainActor () -> Bool) {
        self.allowed = allowed
        super.init()
    }

    /// Whether a session from the watch is being followed.
    public var isFollowing: Bool { session != nil }

    /// Sets the mirroring handler. Called once at launch; a device without Apple Health is left alone.
    public func listen() {
        guard healthStore == nil, HKHealthStore.isHealthDataAvailable() else { return }
        let store = HKHealthStore()
        healthStore = store
        store.workoutSessionMirroringStartHandler = { [weak self] mirrored in
            Task { @MainActor [weak self] in self?.follow(mirrored) }
        }
    }

    /// The latest reading if it is fresh and still allowed, else nil.
    public func freshReading(at now: Date) -> MirroredHeartRateReading? {
        guard let reading, reading.isFresh(at: now), allowed() else { return nil }
        return reading
    }

    /// A reading from the watch arrived (the builder's delegate calls this): kept only while allowed, dropped otherwise.
    public func receive(bpm: Int, at now: Date) {
        guard allowed(), HeartRateZones.plausibleBPM.contains(bpm) else {
            reading = nil
            return
        }
        reading = MirroredHeartRateReading(bpm: bpm, at: now)
    }

    /// The watch's session ended or the line to it broke: forget it and its reading.
    public func sessionEnded() {
        session = nil
        reading = nil
    }

    /// Follows the session the watch mirrored here, in place of any before it.
    private func follow(_ mirrored: HKWorkoutSession) {
        session = mirrored
        reading = nil
        mirrored.delegate = self
        mirrored.associatedWorkoutBuilder().delegate = self
    }

    /// Whether `workoutSession` is the one followed now.
    private func isFollowing(_ workoutSession: HKWorkoutSession) -> Bool {
        workoutSession === session
    }
}

extension MirroredLiveHeartRateSource: HKWorkoutSessionDelegate {
    nonisolated public func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        guard toState == .ended || toState == .stopped else { return }
        Task { @MainActor [weak self] in
            guard let self, self.isFollowing(workoutSession) else { return }
            self.sessionEnded()
        }
    }

    nonisolated public func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.isFollowing(workoutSession) else { return }
            self.sessionEnded()
        }
    }

    nonisolated public func workoutSession(_ workoutSession: HKWorkoutSession, didDisconnectFromRemoteDeviceWithError error: Error?) {
        Task { @MainActor [weak self] in
            guard let self, self.isFollowing(workoutSession) else { return }
            self.sessionEnded()
        }
    }
}

extension MirroredLiveHeartRateSource: HKLiveWorkoutBuilderDelegate {
    nonisolated public func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let heartRate = HKQuantityType(.heartRate)
        guard collectedTypes.contains(heartRate),
              let quantity = workoutBuilder.statistics(for: heartRate)?.mostRecentQuantity(),
              let bpm = HealthKitLiveHeartRateSource.beatsPerMinute(quantity) else { return }
        Task { @MainActor [weak self] in self?.receive(bpm: bpm, at: Date()) }
    }

    nonisolated public func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {
        // Pauses and laps carry nothing read here.
    }
}
