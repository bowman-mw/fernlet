// WorkoutCalibration.swift
// FernletDomainModel
//
// The monthly strength calibration, the owner's spec of 2026-10-19. For people without a coach
// plan, about every four weeks the next regular session's main lift becomes a test, so the estimate
// the load engine prescribes from stays honest. The default test is submaximal — a short ramp, then
// one set at the five-rep weight, stopped with a rep or two left — because repeat-set performance
// predicts training loads better than a single max. When the existing data is already reliable the
// test shrinks to one "strength check" set. A true one-rep max is opt-in, for intermediate and
// advanced lifters only, and is never treated as more authoritative than the submaximal estimate.
//
// A check can be put off (w4, 2026-11-10): "Not now" in the runner, a run finished with its test set
// skipped, or the due lift logged by hand each write a moment two weeks ahead (the app's
// `WorkoutCalibrationDeferral`), which arrives here as ``CalibrationSettings/askAgainFrom``. No check
// is planned before it, and none ever within ``WorkoutCalibration/minimumGapDays`` of the last one.
//
// A check that a short session has no room for waits for a roomier day (N3, 2026-10-20), but only
// for ``WorkoutCalibration/roomWaitDays``: after that a short session takes it anyway, and the time
// budget trims the rest of the session around it (owner, 2026-12-01).
//
// Deterministic: the same estimate, profile and day always build the same sets.

import Foundation

/// Whether calibration applies to this person, and when they last did one.
public nonisolated struct CalibrationSettings: Equatable, Sendable {
    /// Coach plans own their own testing: no automatic calibration while coach exchange is on.
    public var hasCoach: Bool
    public var lastCalibration: Date?
    /// The day from which a check may be offered again after a "Not now" (w4); nil when none was put
    /// off. Device-local in the app, and read as a day: on that day the check is back.
    public var askAgainFrom: Date?

    public init(hasCoach: Bool = false, lastCalibration: Date? = nil, askAgainFrom: Date? = nil) {
        self.hasCoach = hasCoach
        self.lastCalibration = lastCalibration
        self.askAgainFrom = askAgainFrom
    }
}

/// The three calibration protocols.
public nonisolated enum CalibrationKind: Equatable, Sendable {
    /// Ramp, then one set at the five-rep weight, stopped with one or two reps left.
    case submaximal
    /// The data is reliable already: one test set at today's suggested weight.
    case strengthCheck
    /// The opt-in true max: a longer ramp, then up to three singles.
    case oneRepMax
}

/// One set of a calibration protocol.
public nonisolated struct CalibrationSet: Equatable, Sendable {
    public var step: CalibrationStep
    public var reps: Int
    public var weight: Double
    public var restSeconds: Int

    public init(step: CalibrationStep, reps: Int, weight: Double, restSeconds: Int) {
        self.step = step
        self.reps = reps
        self.weight = weight
        self.restSeconds = restSeconds
    }
}

/// When calibration is due and what it prescribes.
public nonisolated enum WorkoutCalibration {

    // MARK: Approved numbers (owner, 2026-10-19)

    /// Days between calibrations.
    public static let intervalDays = 28
    /// Never more than one check a week (owner, 2026-11-10): no check is planned within this many
    /// days of the last one, whatever else says it is due.
    public static let minimumGapDays = 7
    /// Regular weighted sessions a lift needs before its first calibration.
    public static let minimumSessions = 2
    /// Days a due check waits for a session with room for it (a limited session length too short for
    /// it, N3) before a short session takes it anyway (owner, 2026-12-01: state-map gap
    /// `strength-check#0`, a lifter who always picks 20 minutes was never checked).
    public static let roomWaitDays = 14
    /// The submaximal test's target reps.
    public static let testReps = 5
    /// The submaximal ramp, as fractions of the test weight.
    static let submaximalRamp: [(fraction: Double, reps: Int)] = [(0.5, 8), (0.7, 4), (0.85, 2)]
    /// The one-rep-max ramp, as fractions of the estimated max.
    static let oneRepMaxRamp: [(fraction: Double, reps: Int)] = [(0.5, 5), (0.7, 3), (0.8, 2), (0.9, 1)]
    /// The three singles, as fractions of the estimated max.
    static let attemptFractions: [Double] = [1.0, 1.025, 1.05]
    public static let rampRestSeconds = 60
    public static let testRestSeconds = 180
    public static let attemptRestSeconds = 240

    /// Due when there is no coach plan, today isn't a light day, no "Not now" is still putting it off
    /// (``CalibrationSettings/askAgainFrom``, w4), and four weeks have passed since the last
    /// calibration (or there has never been one) — and never within ``minimumGapDays`` of the last
    /// one.
    public static func isDue(_ settings: CalibrationSettings, intensity: WorkoutIntensity, today: Date) -> Bool {
        guard !settings.hasCoach, intensity != .light else { return false }
        if let again = settings.askAgainFrom, today < again { return false }
        guard let last = settings.lastCalibration else { return true }
        let since = WorkoutLoadEngine.days(from: last, to: today)
        return since >= minimumGapDays && since >= intervalDays
    }

    /// The day the check fell due for a lift with this history: four weeks after the last check; for a
    /// first check, the day of the lift's second regular weighted session (when it became eligible,
    /// ``isEligible(_:)``); and never before the day a "Not now" asks again (w4). Nil when the history
    /// never made the lift eligible. Bounded by the history's length.
    public static func dueSince(_ settings: CalibrationSettings, history: [LiftExposure]) -> Date? {
        let base: Date?
        if let last = settings.lastCalibration {
            base = last.addingTimeInterval(TimeInterval(max(intervalDays, minimumGapDays)) * 86_400)
        } else {
            let regular = history.filter { $0.weight != nil && $0.calibration == nil && !$0.easierSession }
                .map(\.date).sorted()
            base = regular.count >= minimumSessions ? regular[minimumSessions - 1] : nil
        }
        guard let base else { return nil }
        return settings.askAgainFrom.map { max(base, $0) } ?? base
    }

    /// Whether a due check has waited ``roomWaitDays`` since it fell due (``dueSince(_:history:)``),
    /// so a session too short for it takes it anyway rather than moving it again.
    public static func hasWaitedForRoom(_ settings: CalibrationSettings, history: [LiftExposure], today: Date) -> Bool {
        guard let since = dueSince(settings, history: history) else { return false }
        return WorkoutLoadEngine.days(from: since, to: today) >= roomWaitDays
    }

    /// A lift can be calibrated once it has two regular weighted sessions to ramp from.
    public static func isEligible(_ exposures: [LiftExposure]) -> Bool {
        exposures.filter { $0.weight != nil && $0.calibration == nil && !$0.easierSession }.count >= minimumSessions
    }

    /// The protocol for this lifter: the opt-in max for trained lifters who asked, a strength check
    /// when the estimate is already trusted, the submaximal test otherwise.
    public static func kind(profile: WorkoutProfile, confidence: EstimateConfidence) -> CalibrationKind {
        if profile.oneRepMaxTesting && profile.experience != .beginner { return .oneRepMax }
        return confidence == .high ? .strengthCheck : .submaximal
    }

    /// The sets of one calibration, on the equipment's steps — or, when the location has its weights
    /// set (`ladder`), on loads it has (``snapped(_:onto:)``).
    ///
    /// - Parameters:
    ///   - oneRepMax: the lift's one-rep max estimate the sets are worked from; not positive and finite answers no sets.
    ///   - todaysSuggested: the regular prescription's suggested weight, used by the strength check.
    ///   - todaysReps: the regular prescription's reps, used by the strength check.
    ///   - kind: the calibration protocol (``kind(profile:confidence:)``).
    ///   - step: the equipment's weight step the loads are rounded to; not positive answers no sets.
    ///   - ladder: the loads the location has for this lift; nil keeps the equipment's steps.
    public static func sets(
        kind: CalibrationKind, oneRepMax: Double, todaysSuggested: Double?, todaysReps: Int, step: Double,
        ladder: LoadLadder? = nil
    ) -> [CalibrationSet] {
        guard oneRepMax > 0, oneRepMax.isFinite, step > 0 else { return [] }
        let onSteps = stepSets(kind: kind, oneRepMax: oneRepMax, todaysSuggested: todaysSuggested,
                               todaysReps: todaysReps, step: step)
        guard let ladder else { return onSteps }
        return snapped(onSteps, onto: ladder)
    }

    /// Each set placed on the nearest load the location has (a tie going lighter). Sparse weights can
    /// land two sets on one load, so a ramp set that lands on or above the test (or first attempt), or
    /// on the ramp set before it, is dropped — a ramp only ever climbs toward the test — and an attempt
    /// that lands on the one before it is dropped too.
    public static func snapped(_ sets: [CalibrationSet], onto ladder: LoadLadder) -> [CalibrationSet] {
        let placed = sets.map {
            CalibrationSet(step: $0.step, reps: $0.reps, weight: ladder.nearest(to: $0.weight), restSeconds: $0.restSeconds)
        }
        let key = placed.first { $0.step != .ramp }?.weight ?? .infinity
        var kept: [CalibrationSet] = []
        for set in placed {
            let previous = kept.last(where: { $0.step == set.step })?.weight
            if let previous, abs(previous - set.weight) <= WorkoutLoadEngine.weightTolerance, set.step != .test { continue }
            if set.step == .ramp, set.weight >= key - WorkoutLoadEngine.weightTolerance { continue }
            kept.append(set)
        }
        return kept
    }

    /// The sets on the equipment's steps (the protocol before any location's weights).
    static func stepSets(
        kind: CalibrationKind, oneRepMax: Double, todaysSuggested: Double?, todaysReps: Int, step: Double
    ) -> [CalibrationSet] {
        switch kind {
        case .strengthCheck:
            let weight = todaysSuggested ?? testWeight(oneRepMax: oneRepMax, step: step)
            return [CalibrationSet(step: .test, reps: max(1, todaysReps), weight: weight, restSeconds: testRestSeconds)]
        case .submaximal:
            let test = testWeight(oneRepMax: oneRepMax, step: step)
            let ramp = submaximalRamp.map {
                CalibrationSet(step: .ramp, reps: $0.reps, weight: onStep(test * $0.fraction, step: step),
                               restSeconds: rampRestSeconds)
            }
            return ramp + [CalibrationSet(step: .test, reps: testReps, weight: test, restSeconds: testRestSeconds)]
        case .oneRepMax:
            let ramp = oneRepMaxRamp.map {
                CalibrationSet(step: .ramp, reps: $0.reps, weight: onStep(oneRepMax * $0.fraction, step: step),
                               restSeconds: testRestSeconds)
            }
            let attempts = attemptFractions.map {
                CalibrationSet(step: .attempt, reps: 1, weight: onStep(oneRepMax * $0, step: step),
                               restSeconds: attemptRestSeconds)
            }
            return ramp + attempts
        }
    }

    /// The five-rep weight, stopped with one or two reps left.
    static func testWeight(oneRepMax: Double, step: Double) -> Double {
        let raw = oneRepMax / (1 + (Double(testReps) + WorkoutLoadEngine.testSetRepsInReserve) / 30)
        return onStep(raw, step: step)
    }

    /// `value` on the equipment's steps, never below one step.
    static func onStep(_ value: Double, step: Double) -> Double {
        max(step, WorkoutLoadEngine.rounded(value, toStep: step))
    }
}
