// GuidedWorkoutRunState.swift
// FernletWidgets  —  compiled into BOTH the Fernlet app target AND the FernletWidgets extension.
//
// The serializable source of truth for an in-progress guided workout. It lives in the app-group
// container so the interactive Live Activity buttons ("Done set" / "Skip rest") can advance the
// workout from the Lock Screen / Dynamic Island — even when the app is suspended or was terminated
// and the system cold-launches it just to run the intent. The app mirrors this state into the group
// on every in-app transition and reconciles back from it on foreground, so the in-app guided sheet
// and the Live Activity never disagree about which set you're on.
//
// Dual target membership (like WorkoutActivityAttributes.swift): the WIDGET target references it in
// the App Intents; the APP target reads/writes it (FernletStore) and maps it to/from the domain.
// It is wired into the Fernlet target via the FernletWidgets folder's build-file exception set.
//
// S3 wall: plain Codable/Hashable value types on Foundation alone — no Private* stores, no
// FernletDomainModel import. The APP target owns the domain⇄run-state mapping (it can import both);
// this shared type stays byte-portable, storing roles/kinds/intensity as raw strings. It imports no
// ActivityKit either, because the Apple Watch app runs the same transitions and watchOS has none: the
// Live Activity's side of the run is `GuidedWorkoutRunState+LiveActivity.swift`
// (`GuidedRunStatePortabilityTests` holds both rules).

import Foundation

/// What a guided run outdoors is, as the person chose it before starting (watch plan step 6, 2026-12-19).
///
/// The raw values are FROZEN tokens: a run in progress stores one. Foundation alone, so the watch reads
/// the same choice; the iPhone's side of it (the activity it logs as, the fastest a reading may be) is
/// `GuidedOutdoorRun.swift` in the app.
nonisolated enum GuidedOutdoorActivity: String, Codable, Hashable, Sendable, CaseIterable {
    /// A run.
    case run
    /// A walk or a hike.
    case walk
    /// A bike ride.
    case ride
}

/// A guided workout in progress, captured as a flat value so it survives process death in the
/// app-group container and can be advanced by an App Intent with no live app state.
///
/// Carries everything a cold-launched process needs: the full `exercises` list (so a Lock Screen
/// "Done set" needs no domain plan) and the complete logging payload (session id, day key,
/// intensity, title, notes) so a workout finished entirely from the Lock Screen can still be logged
/// on the app's next reconcile. Persisted as ISO-8601 JSON by ``GuidedWorkoutRunStateStore``; its
/// two writers (the app while foregrounded, the App Intents otherwise) never run concurrently. All
/// transitions are pure `mutating` functions mirroring the old WorkoutSessionRunner state machine,
/// and the rest-window invariant (`restStartedAt`/`restEndsAt` set and cleared together, only while
/// `.resting`) keeps the widget's `Text(timerInterval:)` from ever seeing an inverting range.
struct GuidedWorkoutRunState: Codable, Hashable {

    /// The runner's live phase.
    ///
    /// `.done` covers both a natural finish and an abandon; the `completedNaturally` flag
    /// distinguishes them (only a natural finish is logged).
    enum Phase: String, Codable, Hashable {
        case working
        case resting
        case done
    }

    /// One prescribed movement, with its per-exercise rest baked in at build time.
    ///
    /// The rest is a research-backed default (overridable by the editor / the future coach app),
    /// baked in so advancing the workout from a cold-launched intent needs no rest-length
    /// computation.
    struct Exercise: Codable, Hashable, Identifiable {
        var id: UUID
        var name: String
        /// Prescribed set count. A cardio/mobility descriptor line carries 0 and is walked as a
        /// single step (see `totalSetsForCurrent`).
        var sets: Int
        var reps: String
        /// "main" | "accessory" | "core" — mirror of the domain `SlotRole` (which has no raw value).
        var roleRaw: String
        var fromCatalog: Bool
        /// Rest AFTER a set of this exercise, in seconds. Baked in when the run is built.
        var restSeconds: Int
        /// Seconds each set is held, for a timed step (a stretch, a plank, a carry); nil when the set
        /// is counted in reps. Optional so a run persisted by an older build still decodes.
        var holdSeconds: Int?
        /// The session block this step belongs to — a ``BlockToken`` value; nil reads as lifting.
        var blockRaw: String?
        /// "left" | "right" for a one-sided step — the domain `ExerciseSide` raw value; nil otherwise.
        var sideRaw: String?
        /// The load plan and what actually happened, for a rep-counted lift the planner prescribed;
        /// nil on every other step and in a run persisted before load tracking existed.
        var tracking: Tracking?
        /// The name screens draw for this step, in the user's language, baked in by the app when the
        /// run is built (this file cannot import the domain's lookup). Display only: ``name`` stays
        /// the FROZEN catalog name that logging, progression and matching read. Nil in a run persisted
        /// before display names existed, which then draws ``name``.
        var displayName: String?
        /// Last time's numbers for this lift, baked in when the run starts so the Live Activity can
        /// show them with no app state; nil for a step never logged, a timed or uncounted step, and a
        /// run persisted before the Live Activity showed them.
        var lastTime: LastTime?
        /// Seconds of "get ready" before this timed step's hold; nil is the usual
        /// ``GuidedWorkoutRunState/holdLeadInSeconds``. A cardio segment that follows straight on from
        /// the one before carries 0 — an interval's easy part starts the moment its hard part ends.
        var leadInSeconds: Int?
        /// The timed cardio segment this step is — its pace, round and source line; nil otherwise.
        var segment: Segment?
        /// Seconds of this step actually timed so far, added as each of its sets is moved on from (its
        /// countdown running out, "Next", a skip, the Lock Screen) — kept for a cardio segment or a
        /// stretch-session step only, and what such a run logs as its length. Nil until then.
        var heldSeconds: Int?
        /// A planned workout's line exactly as written, when it says more than this step shows (a coach's
        /// cue, "each side") — drawn under the name. Nil on every other step, and in an older run.
        var writtenLine: String?
        /// The gear this step is done with, in the user's language ("Dumbbell", "Machine"), baked in by the
        /// app as ``displayName`` is. Display only. Nil for a step with no gear worth naming, and in an
        /// older run.
        var gearName: String?
        /// The step is done with a dumbbell in each hand, so its weights read "20 lb each". Display only:
        /// every stored weight is one dumbbell's, with or without it. Nil otherwise, and in an older run.
        var perHand: Bool?
        /// How many of this step's sets were done when the run left it unfinished: by "Skip to next
        /// exercise", or by a tap on another stop of the trail (``GuidedWorkoutRunState/doNow(stepAt:now:)``).
        /// A step left behind with this mark can be come back to; one waiting ahead starts again at
        /// its next set. Nil for a step the run never left, once the run is back on it, and in an older run.
        var leftAfterSets: Int?
        /// When the run first came to this step, and when it last left it (a step come back to keeps its
        /// first start). Both nil for a step never reached, the second while it is the current one, and
        /// both in an older run.
        var startedAt: Date?
        var endedAt: Date?
        /// Seconds of each rest taken after a set of this step, in order: the time until the next set was
        /// started, at most the rest as set at that moment. Nil with none, and in an older run.
        var restTaken: [Int]?
        /// ``restSeconds`` is the rest the person usually takes, which Fernlet learned, so the rest screen says
        /// so. Nil otherwise, and in an older run.
        var restIsLearned: Bool?
        /// The sets of the lift's session before this one, when it left a note about its last rep. Baked in when
        /// the run starts; nil otherwise, and in an older run.
        var previousSets: PreviousSets?
        /// The tempo a planned workout gives this lift. Nil on every other step, and in an older run.
        var tempo: Tempo?
        /// The label of the superset this lift is in (the domain's `PrescribedExercise.superset`); the lifts in a row
        /// with the same one are done round by round (``GuidedWorkoutRunState/supersetGroups``). Nil outside a
        /// superset, and in an older run.
        var superset: String?
        /// Seconds from this lift's set to the next lift's in the round; nil is
        /// ``GuidedWorkoutRunState/defaultSwitchSeconds``.
        var switchSeconds: Int?
        /// The drop done straight after each set. Nil without one, and in an older run.
        var dropSet: DropSet?
        /// Sets of this step finished so far, kept for a superset's steps only: the run goes back and forth between
        /// them, so the cursor alone can't say. Apart from ``leftAfterSets``, which says a step was skipped.
        var turnSets: Int?

        /// The middle one of ``restTaken``, so one long wait for the rack does not count as the person's
        /// rest. The log keeps it. Nil when no rest was taken.
        var usualRestTaken: Int? {
            guard let restTaken, !restTaken.isEmpty else { return nil }
            return restTaken.sorted()[restTaken.count / 2]
        }

        init(
            id: UUID = UUID(), name: String, sets: Int, reps: String, roleRaw: String, fromCatalog: Bool,
            restSeconds: Int, holdSeconds: Int? = nil, blockRaw: String? = nil, sideRaw: String? = nil,
            tracking: Tracking? = nil, displayName: String? = nil, lastTime: LastTime? = nil,
            leadInSeconds: Int? = nil, segment: Segment? = nil
        ) {
            self.id = id
            self.name = name
            self.sets = sets
            self.reps = reps
            self.roleRaw = roleRaw
            self.fromCatalog = fromCatalog
            self.restSeconds = restSeconds
            self.holdSeconds = holdSeconds
            self.blockRaw = blockRaw
            self.sideRaw = sideRaw
            self.tracking = tracking
            self.displayName = displayName
            self.lastTime = lastTime
            self.leadInSeconds = leadInSeconds
            self.segment = segment
        }

        /// The step's block, with an untagged step (any run built before blocks existed) as lifting.
        var block: String { blockRaw ?? BlockToken.lifting }

        /// The name a screen, a spoken transition or the Live Activity draws: ``displayName`` when
        /// the app baked one in, else the frozen ``name``.
        var displayedName: String { displayName ?? name }

        /// This step's lead-in before its hold starts, in seconds — never negative.
        var holdLeadIn: Int { max(0, leadInSeconds ?? GuidedWorkoutRunState.holdLeadInSeconds) }

        /// The exercise this step belongs to, for the changeover estimate: the domain's
        /// `WorkoutSessionTime.exerciseKey(_:)`, spelled here because this file cannot import the domain
        /// (a test pins the two equal). Nil for a warm-up or cool-down stretch, which takes no changeover;
        /// one key for a whole stretch session; a cardio segment's plan line; else the frozen name.
        var changeoverKey: String? {
            switch block {
            case BlockToken.warmUp, BlockToken.coolDown: return nil
            case BlockToken.mobility: return BlockToken.mobility
            default: return segment?.descriptor ?? name
            }
        }

        /// A ramp-up set: a warm-up set before a heavy lift, or a calibration's ramp — light, one set,
        /// never a working set. The runner calls both "Warm-up set"; the log tags both "(ramp-up)".
        var isRampSet: Bool { tracking?.calibrationRaw == CalibrationToken.ramp }

        /// Whether "How was the last rep?" applies: a counted lift that was done, not a warm-up set or a max attempt.
        var asksLastRep: Bool {
            guard let tracking, fromCatalog, holdSeconds == nil else { return false }
            return tracking.skipped != true && !isRampSet && tracking.calibrationRaw != CalibrationToken.attempt
        }
    }

    /// A lift's tempo (the domain `LiftTempo` and `LiftTempoStyle`), spelled as tokens because this shared file cannot
    /// import the domain. All FROZEN.
    struct Tempo: Codable, Hashable {
        /// The four parts as a plan writes them, lowering first: "3-1-1-0", with "X" for as fast as possible.
        var text: String
        /// "lowering" | "lifting": the half a rep of this lift begins with.
        var startRaw: String
        /// "downUp" | "upDown" | "pull" | "push": what the two halves are called.
        var wordsRaw: String
    }

    /// One timed cardio segment (the domain `CardioSegment`), spelled as tokens because this shared
    /// file cannot import the domain.
    struct Segment: Codable, Hashable {
        /// "steady" | "hard" | "easy" — a ``PaceToken`` value.
        var paceRaw: String
        /// The 1-based round of an interval set, and the rounds in all; nil for a steady segment.
        var round: Int?
        var rounds: Int?
        /// The plan line the segment was read from — what the log folds the segments back into.
        var descriptor: String
    }

    /// The pace tokens, spelled here because this shared file cannot import the domain: each equals the
    /// domain `CardioPace` case's raw value (pinned by a test), and like it is FROZEN.
    nonisolated enum PaceToken {
        static let steady = "steady"
        static let hard = "hard"
        static let easy = "easy"
    }

    /// The heart-rate zone a segment of pace `paceRaw` aims for: 4 for an interval's hard part, 2 for an
    /// easy or steady one. Spelled here because this shared file cannot import the domain; equal to
    /// `HeartRateZones.targetZone(for:)` for every pace (pinned by a test). An unknown token (a newer
    /// build's) aims as steady, which only ever changes a cue on screen.
    nonisolated static func targetZone(paceRaw: String) -> Int {
        paceRaw == PaceToken.hard ? 4 : 2
    }

    /// One lift's load plan (fixed when the run starts) and what happened (set in the app as the
    /// lifter picks a weight, edits reps, says how the last rep went, or why they left the range).
    ///
    /// Tokens are the domain's raw values (`LoadUnit`, `Equipment`, `EstimateConfidence`,
    /// `CalibrationStep`, `ExerciseEffort`, `OverrideReason`), spelled as strings because this shared
    /// file cannot import the domain. Untouched, the lift logs as "completed as prescribed" at
    /// `selected` — the suggestion, preselected — with no extra step. Each set keeps the weight it was
    /// done at (``doneWeights``, s4): changing `selected` afterwards moves only the sets still to do.
    struct Tracking: Codable, Hashable {
        var targetReps: Int
        var rangeLow: Double?
        var rangeHigh: Double?
        var suggested: Double?
        /// The equipment's weight step; nil when the lift takes no load.
        var step: Double?
        var unitRaw: String?
        var equipmentRaw: String?
        var confidenceRaw: String?
        var askReasonOnOverride: Bool
        var calibrationRaw: String?
        var easierSession: Bool
        var compoundsBefore: Int

        /// The weight the lifter will use; the suggestion until they change it.
        var selected: Double?
        /// Reps per set when they differed from the target; nil = completed as prescribed.
        var actualReps: [Int]?
        var effortRaw: String?
        /// How the last rep went, a domain `LastRepNote` raw value, always with the ``effortRaw`` it counts as.
        /// Nil until answered, and in an older run.
        var lastRepRaw: String?
        var overrideReasonRaw: String?
        /// The runner skipped past this lift; it is logged as skipped and never read as a result.
        var skipped: Bool?
        /// The weight came written in a planned workout's line: `suggested` is that weight, preselected as
        /// written, with no range around it. Nil for the engine's own suggestion, and in an older run.
        var asWritten: Bool?
        /// The loads the location owns for this lift's gear, lightest first, at most ``maxLoads`` (R6,
        /// 2026-10-20): the lighter and heavier buttons step through these instead of by ``step``. Nil
        /// when the location's weights say nothing, and in a run persisted before they were carried —
        /// optional, so such a run still decodes.
        var loads: [Double]?
        /// Each set's weight when the reps editor changed one (`b3-edit-reps` draft 2: a set lifted at
        /// another weight, or a drop set), lined up with ``actualReps``. Nil = every set at ``selected``,
        /// and in a run persisted before the editor carried weights — optional, so such a run decodes.
        var actualWeights: [Double]?
        /// Which of the edited sets are drop sets (a lighter set straight after the one before it), so
        /// the editor marks them again when reopened. Nil when there are none. Display only: the log
        /// records a drop set as one more set at its weight.
        var actualDrops: [Bool]?
        /// The weight on the bar when each finished set's Done was tapped, in set order (s4, 2026-11-10):
        /// written by ``GuidedWorkoutRunState/markSetDone(now:)`` wherever it runs, the Lock Screen
        /// included, so a weight changed mid-lift moves only the sets still to do. Nil until a set of a
        /// loaded lift is done with a weight picked, and in a run persisted before sets recorded one —
        /// optional, so such a run decodes and logs every set at ``selected`` as it always did. The key
        /// is a FROZEN token. An edit (``actualWeights``) wins over it.
        var doneWeights: [Double]?
        /// On a strength check's step: the lift's usual working sets, as planned before the check
        /// replaced them (w4, 2026-11-10; the domain's `LoadGuidance.UsualSets`). "Not now" falls back
        /// to them, so the lift is still trained that day
        /// (``GuidedWorkoutRunState/putOffStrengthCheck(now:)``). Nil on every other step and in a run
        /// persisted before checks carried them — optional, so such a run decodes and "Not now"
        /// moves past the check as it did. The key is a FROZEN token.
        var usual: UsualSets?

        /// A lift's usual working sets behind a strength check (``usual``): sets, reps, the weight
        /// range they would have been prescribed at, and the lift's ordinary rest. Field names are
        /// FROZEN tokens (a run in progress stores them).
        struct UsualSets: Codable, Hashable {
            var sets: Int
            var reps: Int
            var rangeLow: Double?
            var rangeHigh: Double?
            var suggested: Double?
            var confidenceRaw: String?
            var restSeconds: Int
            /// ``restSeconds`` is the rest the person usually takes (``Exercise/restIsLearned``).
            var restIsLearned: Bool?
        }

        /// Sets an edit may carry at most.
        static let maxSets = 20
        /// Owned loads a run carries for one lift at most (the planner sends 48 around the suggestion).
        static let maxLoads = 64

        /// The weight one tap of the lighter (`direction` −1) or heavier (+1) button picks: the next
        /// owned load that way when the location's weights are known, else one ``step``. At the end of
        /// the owned loads it stays put — unless the carried loads are only a window of what the
        /// location owns (``windowMayBeCut(direction:)``), where it carries on by the step, so a strong
        /// first-timer is not stopped at the 48th load. With nothing picked yet (a lift with no history,
        /// w1) it starts at the lightest load the location owns — the empty bar, the lightest dumbbell —
        /// and opens upward from there; from `start` when the location's weights are not known.
        func steppedWeight(direction: Int, start: Double?) -> Double? {
            guard let selected else { return loads?.first ?? start }
            let byStep = step.map { selected + Double(direction.signum()) * $0 }
            guard let loads, !loads.isEmpty else { return byStep }
            let next = direction > 0
                ? loads.first(where: { $0 > selected + 0.01 }) : loads.last(where: { $0 < selected - 0.01 })
            if let next { return next }
            guard windowMayBeCut(direction: direction), let byStep, byStep > 0 else { return selected }
            return byStep
        }

        /// The next weight one tap away when the lifter picked a finer step than the gear's own (12.5 lb,
        /// or a pound at a time): the next multiple of `fine` past the selected weight, so 12.5 goes to 13
        /// by ones and 11 to 12.5 by halves of five. Never under one step. With nothing picked yet it
        /// starts where ``steppedWeight(direction:start:)`` does.
        func finelyStepped(direction: Int, by fine: Double, start: Double?) -> Double? {
            guard fine > 0, let selected else { return steppedWeight(direction: direction, start: start) }
            let place = selected / fine
            let next = direction > 0 ? (place + 0.001).rounded(.down) + 1 : (place - 0.001).rounded(.up) - 1
            return max(fine, next * fine)
        }

        /// Owned loads the planner carries into a run at most — the domain's
        /// `LoadGuidance.maxRunnerLoads`, spelled here because this shared file cannot import the
        /// domain (a test pins the two equal).
        static let carriedWindow = 48

        /// Whether the carried loads may stop short of what the location owns in `direction`: only a
        /// full window can have been cut. Its top always can; its bottom only when it was taken around
        /// a suggestion — with none (a lift with no history, w1) the window starts at the lightest load
        /// the location owns, and nothing is lighter than the empty bar.
        func windowMayBeCut(direction: Int) -> Bool {
            guard let loads, loads.count >= Self.carriedWindow else { return false }
            return direction > 0 || suggested != nil
        }

        /// `weight` placed on the owned loads (the nearest, a tie going lighter), or on the step when
        /// none are known — or when `weight` lies past an end of a carried window that may be cut
        /// (``windowMayBeCut(direction:)``), where the nearest carried load would pull it back in.
        func snapped(_ weight: Double) -> Double? {
            if let loads, let first = loads.first, let last = loads.last, let step, step > 0,
               (weight > last + 0.01 && windowMayBeCut(direction: 1))
                || (weight < first - 0.01 && windowMayBeCut(direction: -1)) {
                return max(step, (weight / step).rounded() * step)
            }
            if let loads, !loads.isEmpty {
                var best = loads[0]
                for load in loads.prefix(Self.maxLoads) where abs(load - weight) < abs(best - weight) - 1e-9 { best = load }
                return best
            }
            guard let step, step > 0 else { return nil }
            return max(step, (weight / step).rounded() * step)
        }

        /// The weight each of `count` sets is logged at when no edit says otherwise (s4): the weight on
        /// the bar when its Done was tapped (``doneWeights``), and for a set never marked done — one
        /// still to do, a set the reps editor added — the weight selected now, else the last done one.
        /// Nil when the lift has no weight at all.
        func setWeights(count: Int) -> [Double]? {
            let done = Array((doneWeights ?? []).prefix(Self.maxSets))
            guard let fallback = selected ?? done.last else { return nil }
            return (0..<min(max(0, count), Self.maxSets)).map { $0 < done.count ? done[$0] : fallback }
        }

        /// The lift takes a load: the runner shows its weight picker.
        var isLoadable: Bool { step != nil && unitRaw != nil }

        /// The chosen weight sits outside the prescribed range.
        var isOutsideRange: Bool {
            guard let selected, let rangeLow, let rangeHigh else { return false }
            return selected < rangeLow - 0.01 || selected > rangeHigh + 0.01
        }
    }

    /// Last time's numbers for one lift — the logged history the runner's "Last time" pill reads
    /// (`FernletStore.exerciseHistoryEntries()`), carried as numbers so the widget formats them in its
    /// own locale. Display only; every field optional, so a partial record still decodes.
    struct LastTime: Codable, Hashable {
        var sets: Int?
        /// The reps as logged ("8", "8-10").
        var reps: String?
        var weight: Double?
        /// "lb" | "kg" — the domain `LoadUnit` raw value; nil when the logged line never said.
        var unitRaw: String?
    }

    /// One lift's sets the time before, with the note about the last rep: "Last time: 40 lb × 6, rep 7 got
    /// halfway", and what this session's note is compared with. Only a session with a note is carried.
    struct PreviousSets: Codable, Hashable {
        var reps: [Int]
        /// Lined up with ``reps``; nil for an unloaded lift.
        var weights: [Double]?
        /// "lb" | "kg", the domain `LoadUnit` raw value.
        var unitRaw: String?
        /// The domain `LastRepNote` raw value.
        var noteRaw: String
    }

    /// Calibration-step tokens, spelled here for the same reason as ``BlockToken``.
    enum CalibrationToken {
        static let ramp = "ramp"
        static let test = "test"
        static let attempt = "attempt"
    }

    /// The session-block tokens, spelled here because this shared file cannot import the domain:
    /// each equals the domain `SessionBlock` case's raw value (pinned by a test), and like it is
    /// FROZEN — a run in progress stores them.
    enum BlockToken {
        static let warmUp = "warmUp"
        static let activation = "activation"
        static let lifting = "lifting"
        static let cardio = "cardio"
        static let coolDown = "coolDown"
        static let mobility = "mobility"
    }

    /// Seconds between a timed step starting and its hold starting: time to get into position, so a
    /// 20-second stretch is held for 20 seconds, not 15. `nonisolated` so the Move tab's nonisolated
    /// time estimate can read it under the app target's default main-actor isolation.
    nonisolated static let holdLeadInSeconds = 5

    /// The changeover before an exercise after the run's first, and the least rest between two lifts — moving to the next station, loading a
    /// bar. The domain's `WorkoutSessionTime.changeoverSeconds`, spelled here because this file cannot
    /// import the domain (a test pins the two equal), so a started run counts down from the plan card's
    /// estimate.
    nonisolated static let changeoverSeconds = 60

    /// One "−15 s" / "+15 s" tap on the Lock Screen, the Dynamic Island or the runner. The buttons'
    /// words spell the same 15 (pinned by a test).
    nonisolated static let restAdjustStepSeconds = 15
    /// A "−15 s" never leaves less than this much of a rest: it shortens, it does not skip.
    nonisolated static let minimumRestLeftSeconds = 5
    /// A "+15 s" never stretches a rest past this, counted from when the rest began.
    nonisolated static let maximumRestSeconds = 10 * 60

    // MARK: Identity + logging payload
    // Enough to log the finished workout from a cold-launched process, without the domain plan.

    /// The `SessionSuggestion.id` this run walks — the dedup key against `guidedCompletedSessionIDs`.
    var sessionID: UUID
    /// The day the plan was committed to. A rest between sets can cross local midnight; the workout is
    /// logged under this day (like `completeGuidedRunnerSession`), not "today".
    var committedDayKey: String
    /// Committed `WorkoutIntensity` raw value — so the logged row reflects how the plan was built.
    var intensityRaw: String
    /// The workout title (also the Live Activity title).
    var title: String
    /// The suggestion's human-readable exercise list + notes (what the logged `Workout` records).
    /// Follows the steps when the person swaps, adds or removes an exercise during the run: the app
    /// rewrites it with the change, and ``plannedExercisesText`` keeps a planned workout's own lines.
    var suggestionExercisesText: String
    var suggestionNotes: String
    /// `SessionKind` raw value — picks the logged `Workout`'s mode/type.
    var sessionKindRaw: String

    var exercises: [Exercise]

    /// The planned workout this run walks — a row the person planned ahead or a coach's plan put on the
    /// calendar — which a natural finish completes, as "log it" does. Nil for the app's own sessions,
    /// and in a run persisted before planned workouts could be guided.
    var plannedWorkoutID: UUID?
    /// A planned workout's lines as planned, kept by the first swap, add or remove during its run, so the
    /// plan can be put back as written. Nil while nothing was changed, for every other run, and in an
    /// older run.
    var plannedExercisesText: String?

    /// True when the lifter answered "no" to the Ready screen's optional "Eaten in the last few
    /// hours?" (G12, `WorkoutFuelCheck`). Every tracked lift's result carries it, so a shortfall in the
    /// later sets is held rather than counted as a miss; it never changes a weight. Nil when not asked,
    /// answered "yes", or in a run persisted before the question existed — which decodes unchanged.
    var unfueled: Bool?
    /// The person closed the runner with "Close for now" while the run went on, so a launch leaves it to
    /// the Resume card (`GuidedRunReopen`). Nil otherwise, and in a run persisted before it was kept.
    var closedForNow: Bool?
    /// The step whose last set was the last one done, while nothing was done after it (``lastRepLift``). Nil
    /// otherwise, and in an older run.
    var justDoneLift: UUID?
    /// The lift just finished, while the rest before the next lift goes on (``isBetweenLifts``): the cursor is on
    /// the next lift already. Nil otherwise, and in an older run.
    var restAfterLift: UUID?
    /// The drop being done, between its set and what follows. Nil otherwise, and in an older run.
    var drop: DropStep?
    /// When the switch to the superset's next lift ends; its set began with one. Nil otherwise, and in an older run.
    var switchEndsAt: Date?
    /// When the drop or the superset's next lift came up straight after a set, with no rest between, for
    /// ``isRepeatTap(at:)``. Nil otherwise, and in an older run.
    var turnBeganAt: Date?

    /// The person's term of address when the run started, as a FROZEN ``AddressToken``: the form the
    /// background rest-over alert is worded in when a Lock Screen tap cold-launches the app before its
    /// profile is loaded (state-map risk `guided-workout-run#0`, owner 2026-12-01). Kept only in the
    /// run's app-group file on this phone and cleared with it. Nil in a run persisted before it
    /// existed, which then reads as an unanswered profile does (masculine).
    var addressRaw: String?

    /// The frozen tokens of ``addressRaw``. Persisted in the run file: never localized or renamed.
    enum AddressToken {
        static let feminine = "feminine"
        static let masculine = "masculine"
    }

    // MARK: Cursor

    /// 0-based index into `exercises`.
    var exerciseIndex: Int
    /// 1-based set counter for the current exercise.
    var currentSet: Int
    var phase: Phase
    /// The FIXED rest window (paired), so the widget renders a non-inverting `Text(timerInterval:)`.
    var restStartedAt: Date?
    var restEndsAt: Date?
    /// Seconds of the most recent rest — surfaced separately so tests can assert length without a clock.
    /// A "−15 s" / "+15 s" (``adjustRest(by:now:)``) moves it with the window.
    var restDuration: Int
    /// When the current set began — stamped on start, on moving to the next exercise, and on leaving
    /// a rest. A timed step's hold window counts from here (``holdWindow``); nil in a run persisted
    /// before holds existed, which then simply shows no countdown.
    var setStartedAt: Date?
    /// True only after the run was walked all the way to the end. An abandon leaves it false, so
    /// nothing is logged.
    var completedNaturally: Bool
    /// When the run began: stamped once when the app starts it and never moved, so a run resumed
    /// after a relaunch, or advanced from the Lock Screen, keeps its real start. The logged
    /// workout's duration counts from here. Nil in a run persisted before durations were recorded,
    /// which then logs without one.
    var startedAt: Date?
    /// When the run finished naturally, stamped by the finishing transition itself, so a finish
    /// tapped on the Lock Screen and logged at the app's next reconcile still ends at the tap. Nil
    /// until then, and after an abandon.
    var finishedAt: Date?
    /// When the run was given up without logging (``end(now:)``). Nil for every other run.
    var abandonedAt: Date?
    /// When the run was paused; nil while it is going. Resuming moves the open set and rest on by the time
    /// away, so neither runs out meanwhile.
    var pausedAt: Date?
    /// Seconds spent paused so far, left out of the logged length. Nil when the run was never paused.
    var pausedSeconds: Int?
    /// Each pause that ended, in order, for the workout's log and its Apple Health copy. At most
    /// ``maxPauses``; a later one still counts in ``pausedSeconds``. Nil when the run was never paused.
    var pauses: [Pause]?
    /// The grant the run is carried under once a watch can carry it (`GuidedRunAuthority.swift`). Nil for
    /// a run only this iPhone ever had.
    var authority: Authority?
    /// The lifts whose heart rate stayed high in this workout, and the one offer to ease off it makes
    /// (`GuidedWorkoutRunState+Easing.swift`). Nil until a heart rate has, and in an older run.
    var easing: Easing?
    /// What the heart rate showed in a workout the Apple Watch carried, for the iPhone to learn a higher maximum from
    /// (`GuidedWorkoutRunState+Easing.swift`, watch plan step 9). Stamped by the watch as the workout finishes, so it
    /// leaves the watch with the finished workout. Nil on the iPhone's own runs, without heart rate, and in an older run.
    var watchHeartRate: WatchHeartRate?
    /// What the run is when the person said at its start that it is outdoors: a ``GuidedOutdoorActivity`` raw
    /// value (watch plan step 6). Nil for a run indoors or never asked, and in an older run. Only the choice:
    /// this file never holds a place, a distance or a climb, which the app keeps sealed on its own side.
    var outdoorRaw: String?
    /// What the person answered on the watch after the finish: how hard the workout was, 1 to 10, or how a cardio
    /// workout felt (an `ExerciseEffort` raw value). On the iPhone the answer goes straight onto the logged row,
    /// so these stay nil there, and in an older run.
    var finishEffort: Int?
    var finishFeelRaw: String?
    /// The form of this file and the rules that moved the run, stamped when it starts, so a phone and a
    /// watch on different builds know what the other wrote. Nil in a run started before they were kept.
    var schemaVersion: Int?
    var engineVersion: Int?
    /// This build's ``schemaVersion`` and ``engineVersion``. The first goes up when an older build could no
    /// longer read the file, the second when the same tap would move a run differently.
    static let currentSchemaVersion = 1
    static let currentEngineVersion = 3
    /// When this run was last written to the app group. Stamped on every persist. Reconcile uses its
    /// age to tell a live run (recently touched — e.g. a rest that crossed local midnight) from a run
    /// the process merely outlived (untouched for hours → abandoned), instead of keying off the day.
    var updatedAt: Date

    /// A run untouched for longer than this is treated as abandoned and retired on the next reconcile.
    /// Generous: a real session (even a long over-rest) is touched far more often; only a genuinely
    /// left-behind run reaches it.
    static let abandonedAfter: TimeInterval = 6 * 60 * 60

    init(
        sessionID: UUID,
        committedDayKey: String,
        intensityRaw: String,
        title: String,
        suggestionExercisesText: String,
        suggestionNotes: String,
        sessionKindRaw: String,
        exercises: [Exercise],
        exerciseIndex: Int = 0,
        currentSet: Int = 1,
        phase: Phase = .working,
        restStartedAt: Date? = nil,
        restEndsAt: Date? = nil,
        restDuration: Int = 0,
        setStartedAt: Date? = nil,
        completedNaturally: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.sessionID = sessionID
        self.committedDayKey = committedDayKey
        self.intensityRaw = intensityRaw
        self.title = title
        self.suggestionExercisesText = suggestionExercisesText
        self.suggestionNotes = suggestionNotes
        self.sessionKindRaw = sessionKindRaw
        self.exercises = exercises
        self.exerciseIndex = exerciseIndex
        self.currentSet = currentSet
        self.phase = phase
        self.restStartedAt = restStartedAt
        self.restEndsAt = restEndsAt
        self.restDuration = restDuration
        self.setStartedAt = setStartedAt
        self.completedNaturally = completedNaturally
        self.updatedAt = updatedAt
    }

    // MARK: Derived

    var currentExercise: Exercise? {
        exercises.indices.contains(exerciseIndex) ? exercises[exerciseIndex] : nil
    }

    /// A cardio/conditioning descriptor (`sets == 0`) is one completable step.
    var totalSetsForCurrent: Int {
        max(1, currentExercise?.sets ?? 1)
    }

    var totalExercises: Int { exercises.count }

    var isWorking: Bool { phase == .working }
    var isResting: Bool { phase == .resting }
    var isDone: Bool { phase == .done }
    /// A natural finish that should be logged (as opposed to an abandon).
    var isFinishedNaturally: Bool { phase == .done && completedNaturally }

    /// Sets of the current exercise already done — what the runner's segmented set strip fills.
    ///
    /// `currentSet` is 1-based and advances the moment a rest BEGINS, so "completed" is
    /// `currentSet - 1` in both the working and the resting phase: while working, the current set
    /// is in progress (not done); while resting, the counter already points at the next set. On a drop the
    /// current set is done too.
    var setsCompletedForCurrent: Int {
        max(0, min(currentSet - (drop == nil ? 1 : 0), totalSetsForCurrent))
    }

    /// The fixed hold window of the current set, for a timed step that is being worked: from the end
    /// of its lead-in to the end of the hold. Fixed (not `Date()`-based), so a countdown over it never
    /// inverts however long the user takes; nil for a rep-counted set, while resting, or without a
    /// set start. A pause leaves it where it was and a resume moves it on, so nothing may wait for its
    /// end while ``isPaused``.
    var holdWindow: ClosedRange<Date>? {
        guard phase == .working, let exercise = currentExercise, let hold = exercise.holdSeconds, hold > 0,
              let setStartedAt else {
            return nil
        }
        let start = setStartedAt.addingTimeInterval(TimeInterval(exercise.holdLeadIn))
        return start...start.addingTimeInterval(TimeInterval(hold))
    }

    /// What the run is outdoors (``outdoorRaw``); nil indoors, when never asked, and for a token a newer
    /// build wrote.
    var outdoor: GuidedOutdoorActivity? { outdoorRaw.flatMap(GuidedOutdoorActivity.init(rawValue:)) }

    /// The current step's block, or lifting when there is none.
    var currentBlock: String { currentExercise?.block ?? BlockToken.lifting }

    /// The current step's 1-based position within its block, and the block's size ("Warm-up · 3 of 23").
    /// A lift's ramp-up sets count as the lift they lead into, so a session with warm-up sets still
    /// reads "Exercise 2 of 5" — the card itself says "Warm-up set 1 of 3". A superset counts as one exercise
    /// (owner, 2026-12-23).
    var blockPosition: (index: Int, count: Int) {
        let block = currentBlock
        let groups = supersetGroups
        let followers = Set(groups.flatMap { $0.members.dropFirst() })
        let indices = exercises.indices.filter {
            exercises[$0].block == block && !exercises[$0].isRampSet && !followers.contains($0)
        }
        let first = groups.first { $0.span.contains(exerciseIndex) }?.members.first
        let anchor = first ?? (currentExercise?.isRampSet == true
            ? indices.first(where: { $0 > exerciseIndex }) ?? exerciseIndex
            : exerciseIndex)
        let position = (indices.firstIndex(of: anchor) ?? 0) + 1
        return (position, max(1, indices.count))
    }

    /// The current step's place among its lift's ramp-up sets ("Warm-up set 2 of 3"): the ramp-up
    /// steps of the same lift in a row around the cursor. Nil on any other step.
    var warmUpPosition: (index: Int, count: Int)? {
        guard currentExercise?.isRampSet == true else { return nil }
        let run = warmUpRun(around: exerciseIndex)
        return (exerciseIndex - run.lowerBound + 1, run.count)
    }

    /// Whether the rest of the current lift's warm-up sets can be skipped — the runner's quiet "Skip
    /// warm-up sets" secondary, on a ramp-up step whose lift is still ahead.
    var canSkipWarmUpSets: Bool {
        guard isWorking || isResting, currentExercise?.isRampSet == true else { return false }
        return warmUpRun(around: exerciseIndex).upperBound < exercises.count - 1
    }

    /// Whether the cursor is on a strength check that can be put off — the runner's "Not now" (w4): any
    /// step of a calibration (its ramp, its test set, a max attempt) while the run is live. Never a
    /// plain warm-up set, whose lift is ordinary working sets.
    var canPutOffStrengthCheck: Bool {
        (isWorking || isResting) && strengthCheckRun(around: exerciseIndex) != nil
    }

    /// Whether this run's strength check went untested: it has a test set or max attempts, and every
    /// one of them was skipped ("Not now", or skipped past). A finished run like this counts as "not
    /// now" (w4). False for a run with no check, and once any test set or attempt was done.
    var strengthCheckWasSkipped: Bool {
        let tests = exercises.filter {
            let raw = $0.tracking?.calibrationRaw
            return raw == CalibrationToken.test || raw == CalibrationToken.attempt
        }
        return !tests.isEmpty && tests.allSatisfy { $0.tracking?.skipped == true }
    }

    /// The steps of the strength check that include `index`: the same lift's calibration steps in a
    /// row around it, when one of them is the test set or a max attempt. Nil off a check — a warm-up
    /// set leads into working sets, not a test. Bounded: each walk moves one step inside `exercises`.
    private func strengthCheckRun(around index: Int) -> ClosedRange<Int>? {
        guard exercises.indices.contains(index), exercises[index].tracking?.calibrationRaw != nil else { return nil }
        let name = exercises[index].name
        var start = index
        while start > 0, exercises[start - 1].name == name, exercises[start - 1].tracking?.calibrationRaw != nil { start -= 1 }
        var end = index
        while end + 1 < exercises.count, exercises[end + 1].name == name,
              exercises[end + 1].tracking?.calibrationRaw != nil { end += 1 }
        let hasTest = exercises[start...end].contains {
            let raw = $0.tracking?.calibrationRaw
            return raw == CalibrationToken.test || raw == CalibrationToken.attempt
        }
        return hasTest ? start...end : nil
    }

    /// The ramp-up steps of one lift in a row that include `index` (just `index` off a ramp-up step).
    /// Bounded: each walk moves one step at a time inside `exercises`.
    private func warmUpRun(around index: Int) -> ClosedRange<Int> {
        guard exercises.indices.contains(index) else { return index...index }
        let name = exercises[index].name
        var start = index
        while start > 0, exercises[start - 1].isRampSet, exercises[start - 1].name == name { start -= 1 }
        var end = index
        while end + 1 < exercises.count, exercises[end + 1].isRampSet, exercises[end + 1].name == name { end += 1 }
        return start...end
    }

    /// Whether the rest of the current block can be skipped from here — the runner's quiet "Skip
    /// warm-up" / "Skip cool-down" secondary, and "Skip cardio" / "Finish early" while a timed cardio
    /// or stretch block still has more ahead (on its last step, "Next" does the same thing).
    var canSkipBlock: Bool {
        guard isWorking || isResting else { return false }
        switch currentBlock {
        case BlockToken.warmUp, BlockToken.coolDown: return true
        case BlockToken.cardio, BlockToken.mobility: return hasMoreOfCurrentBlock
        default: return false
        }
    }

    /// Whether a later step belongs to the current step's block.
    var hasMoreOfCurrentBlock: Bool {
        let block = currentBlock
        return exercises.indices.contains { $0 > exerciseIndex && exercises[$0].block == block }
    }

    /// Whether anything follows the current block — a skipped cardio block hands over to it ("Skip
    /// cardio"); with nothing after, the skip finishes the session ("Finish early").
    var hasStepAfterCurrentBlock: Bool {
        let block = currentBlock
        return exercises.indices.contains { $0 > exerciseIndex && exercises[$0].block != block }
    }

    /// Whether the run can jump past the rest of the current exercise to the next one — the
    /// runner's quiet "Skip to next exercise" secondary. False on the last exercise (there is
    /// nothing next; finishing early is the End affordance's job), once the run is done, and on a drop, which has
    /// its own skip (``skipDrop(now:)``).
    var canSkipToNextExercise: Bool {
        (isWorking || isResting) && drop == nil && hasStepAfterCurrentLift
    }

    /// Whether the run can skip its LAST lift and finish — the runner's "Skip and finish", in the
    /// skip-to-next slot where ``canSkipToNextExercise`` has nothing next. Only on a tracked lift, so
    /// the skip can be marked and the log reads "skipped" rather than the plan's sets as done; never in
    /// a warm-up, cool-down, cardio or stretch step, which `GuidedBlockSkip` and "Next" already end.
    var canSkipAndFinish: Bool {
        guard isWorking || isResting, drop == nil, !hasStepAfterCurrentLift,
              currentExercise?.tracking != nil, !canSkipBlock else { return false }
        switch currentBlock {
        case BlockToken.warmUp, BlockToken.coolDown, BlockToken.cardio, BlockToken.mobility: return false
        default: return true
        }
    }

    /// A rough time-left estimate for the header ("Exercise 1 of 5 · 38 min left"), in seconds.
    ///
    /// Heuristic, documented so it can be tuned in one place:
    /// - every remaining set of a catalog exercise costs `workSecondsPerSet` (default 45s — a
    ///   typical 8–12-rep working set) and its drop ``dropSeconds``, plus that exercise's baked `restSeconds`
    ///   between its own sets (`sets - 1` rests per exercise); an in-flight rest counts as one whole rest of its own
    ///   window's length, so a "+15 s" or "−15 s" moves the estimate with it;
    /// - a descriptor line (`sets == 0` — cardio/mobility walked as one step) costs the minutes it
    ///   names ("Gentle mobility + walk - 12 min"), else `descriptorSeconds` (default 5 min). A line
    ///   the app times as cardio never arrives as one: it is expanded into countdown segments when the
    ///   run is built, so an interval line costs its rounds here and on the plan card alike;
    /// - the working phase counts the current set as still ahead; the resting phase counts the
    ///   upcoming set (the counter already advanced when the rest began);
    /// - a superset costs what is left of its rounds (``secondsLeft(of:workSecondsPerSet:)``);
    /// - each exercise still ahead after the run's first adds its changeover, the rest between two lifts or
    ///   else ``changeoverSeconds`` (``changeoverSecondsAhead()``); the current step's own changeover is already behind it.
    ///
    /// At the start of a run this is the plan card's estimate to the second (the domain's
    /// `WorkoutSessionTime`, which a session-length budget fits by; pinned by a test).
    /// Pure over the value's own fields — no clock — so it stays deterministic and testable.
    /// Bounded: one pass over `exercises` (capped by the plan-session exercise limit).
    func estimatedSecondsRemaining(workSecondsPerSet: Int = 45, descriptorSeconds: Int = 300) -> Int {
        guard !isDone else { return 0 }
        let groups = supersetGroups
        var total = 0
        for (index, exercise) in exercises.enumerated()
        where index >= exerciseIndex && !groups.contains(where: { $0.span.contains(index) }) {
            if exercise.sets < 1 {
                total += Self.descriptorSeconds(named: exercise.name, fallback: descriptorSeconds)
                continue
            }
            // A timed cardio part's get-ready lead-in is left out, as the plan card's estimate leaves it out.
            let perSet = Self.setSeconds(of: exercise, work: workSecondsPerSet)
            let isCurrent = index == exerciseIndex
            let setsAhead = max(0, exercise.sets - (isCurrent ? setsCompletedForCurrent : exercise.leftAfterSets ?? exercise.turnSets ?? 0))
            // The in-flight rest at its own (possibly adjusted) length, plus one between each pair ahead.
            let inFlightRest = isCurrent && isResting ? inFlightRestSeconds(fallback: exercise.restSeconds) : 0
            // On a drop its set is done, so a rest comes before each set ahead.
            let isDropping = isCurrent && drop != nil
            let restsBetween = isDropping ? setsAhead : max(0, setsAhead - 1)
            total += setsAhead * perSet + restsBetween * max(0, exercise.restSeconds) + inFlightRest
            if isDropping { total += Self.dropSeconds }
        }
        for group in groups where group.span.upperBound >= exerciseIndex {
            total += secondsLeft(of: group, workSecondsPerSet: workSecondsPerSet)
        }
        return total + changeoverSecondsAhead()
    }

    /// The changeovers still ahead, in seconds: one before each step after the current one, the rest between two
    /// lifts (``restBeforeNextLift(after:)``) or else ``changeoverSeconds``, for each that starts an exercise (``Exercise/changeoverKey``, a key other than the step
    /// before it's), unless it starts the run's first exercise. The domain's
    /// `WorkoutSessionTime.changeoverSeconds(in:restSeconds:)` counted from the current step, so a run starts at the plan
    /// card's total. A superset is one exercise here. Bounded: one pass over `exercises`.
    func changeoverSecondsAhead() -> Int {
        let groups = supersetGroups
        var previousKey: String?
        var started = false
        var ahead = 0
        for (index, exercise) in exercises.enumerated() {
            let group = groups.first { $0.span.contains(index) }
            let key = group.map { "superset \($0.span.lowerBound)" } ?? exercise.changeoverKey
            let startsExercise = key != nil && key != previousKey
            previousKey = key
            guard startsExercise else { continue }
            if started && index > exerciseIndex { ahead += restBeforeNextLift(after: index - 1) ?? Self.changeoverSeconds }
            started = true
        }
        return ahead
    }

    /// The rest between the step at `index` and the one after it, in seconds, when they are two lifts: the
    /// finished lift's own rest, at least ``changeoverSeconds`` (owner, 2026-12-22). Nil when none is taken: into
    /// or out of a warm-up, activation, cardio, stretch or cool-down step, and from one step of a lift to its next
    /// (warm-up sets, a strength check). The domain's `WorkoutSessionTime.restBetweenLifts(_:_:restSeconds:)`.
    ///
    /// A superset has no such rest between its own lifts. After it comes its round's rest, its first lift's, by the
    /// same rule.
    func restBeforeNextLift(after index: Int) -> Int? {
        guard exercises.indices.contains(index), exercises.indices.contains(index + 1) else { return nil }
        let group = supersetGroup(at: index)
        guard group?.span.contains(index + 1) != true else { return nil }
        let done = exercises[group?.members.first ?? index], next = exercises[index + 1]
        guard done.block == BlockToken.lifting, next.block == BlockToken.lifting, done.sets >= 1, next.sets >= 1,
              done.changeoverKey != next.changeoverKey else { return nil }
        return max(done.restSeconds, Self.changeoverSeconds)
    }

    /// The rest going on, from start to end; nil off a rest.
    var restWindow: ClosedRange<Date>? {
        guard isResting, let start = restStartedAt, let end = restEndsAt, start <= end else { return nil }
        return start...end
    }

    /// Whether the rest going on is the one between two lifts, not between two sets of one.
    var isBetweenLifts: Bool { isResting && restAfterLift != nil }

    /// The lift the rest going on follows: the finished one between two lifts, the round's last one inside a
    /// superset, else the current one. Nil off a rest.
    var restedLift: Exercise? {
        guard isResting else { return nil }
        if restAfterLift == nil, let group = currentSuperset {
            let rounds = group.members.compactMap { exercises[$0].turnSets }.max()
            return group.members.last { exercises[$0].turnSets == rounds }.map { exercises[$0] } ?? currentExercise
        }
        guard let restAfterLift else { return currentExercise }
        return exercises.first { $0.id == restAfterLift } ?? currentExercise
    }

    /// A descriptor step's seconds: the minutes its trailing clause names ("Steady cardio - 20 min"
    /// → 1,200), else `fallback`. The rule of the domain's `WorkoutProgram.descriptorMinutes(in:)` —
    /// the first of " - ", " – ", " — " splits, and the clause must be a number then "min" — spelled
    /// here because this shared file cannot import the domain (a test pins the two equal).
    nonisolated static func descriptorSeconds(named name: String, fallback: Int) -> Int {
        for separator in [" - ", " – ", " — "] {
            guard let range = name.range(of: separator) else { continue }
            let clause = name[range.upperBound...].trimmingCharacters(in: .whitespaces)
            let digits = clause.prefix(while: \.isNumber)
            let unit = clause.dropFirst(digits.count).trimmingCharacters(in: .whitespaces).lowercased()
            guard let minutes = Int(digits), minutes > 0, minutes <= 600, unit.hasPrefix("min") else { return fallback }
            return minutes * 60
        }
        return fallback
    }

    /// The in-flight rest's whole length: its fixed window, which "−15 s" / "+15 s" move, or
    /// `fallback` (the exercise's baked rest) when the window is missing.
    func inFlightRestSeconds(fallback: Int) -> Int {
        guard let start = restStartedAt, let end = restEndsAt, start <= end else { return max(0, fallback) }
        return Int(end.timeIntervalSince(start).rounded())
    }

    // MARK: Transitions (pure — mirror the old WorkoutSessionRunner state machine)

    /// Starts the run at its first step.
    mutating func begin(now: Date) {
        schemaVersion = Self.currentSchemaVersion
        engineVersion = Self.currentEngineVersion
        startedAt = now
        enter(exerciseIndex, atSet: currentSet, now: now)
    }

    /// Puts the cursor on the step at `index`, working on `set`, and notes the time the step before it was
    /// left and this one was come to.
    mutating func enter(_ index: Int, atSet set: Int, now: Date) {
        leaveCurrentStep(now: now)
        exerciseIndex = index
        currentSet = set
        restStartedAt = nil
        restEndsAt = nil
        restAfterLift = nil
        drop = nil
        switchEndsAt = nil
        turnBeganAt = nil
        setStartedAt = now
        phase = .working
        guard exercises.indices.contains(index) else { return }
        exercises[index].startedAt = exercises[index].startedAt ?? now
        exercises[index].endedAt = nil
    }

    /// Notes the time the current step was left. Nothing for a step never started, or already left.
    private mutating func leaveCurrentStep(now: Date) {
        guard exercises.indices.contains(exerciseIndex), exercises[exerciseIndex].startedAt != nil,
              exercises[exerciseIndex].endedAt == nil else { return }
        exercises[exerciseIndex].endedAt = now
    }

    /// One pause that ended: when it began and the whole seconds it lasted.
    struct Pause: Codable, Hashable, Sendable {
        var startedAt: Date
        var seconds: Int
    }

    /// Pauses a run keeps apart at most (R3). `Workout.maxPauses` is the same number.
    static let maxPauses = 64

    /// Whether the run is paused.
    var isPaused: Bool { pausedAt != nil }

    /// What was left, when the run was paused, of its rest or of the hold or cardio part being worked, in
    /// whole seconds as the countdown drew them; nil for a run going on, or a set counted in reps.
    ///
    /// A pause in a hold's lead-in gives the whole hold, as its countdown does.
    var pausedSecondsLeft: Int? {
        guard let pausedAt else { return nil }
        if isResting {
            guard let start = restStartedAt, let end = restEndsAt, start <= end else { return nil }
            return Self.secondsLeft(from: max(start, pausedAt), to: end)
        }
        guard let window = holdWindow else { return nil }
        return Self.secondsLeft(from: max(window.lowerBound, pausedAt), to: window.upperBound)
    }

    /// The whole seconds from `now` to `end`, rounded up and never below zero.
    private static func secondsLeft(from now: Date, to end: Date) -> Int {
        Int(max(0, end.timeIntervalSince(now)).rounded(.up))
    }

    /// Pauses the run where it is, in a set or a rest, on the second its countdown shows.
    ///
    /// The moment kept is a whole number of seconds from the clock that was running. The file keeps whole
    /// seconds, so any other moment could read back with the time left one second off.
    mutating func pause(now: Date) {
        guard !isPaused, isWorking || isResting else { return }
        guard let clock = isResting ? restEndsAt : setStartedAt else {
            pausedAt = now
            return
        }
        pausedAt = clock.addingTimeInterval(now.timeIntervalSince(clock).rounded(.down))
    }

    /// Goes on from a pause: the open set and rest move on by the time away. Every other transition does
    /// this first, so a tap on a paused run is never lost and never counts the pause.
    mutating func resume(now: Date) {
        guard let since = pausedAt else { return }
        let away = max(0, now.timeIntervalSince(since).rounded())
        pausedAt = nil
        pausedSeconds = (pausedSeconds ?? 0) + Int(away)
        if away >= 1, (pauses?.count ?? 0) < Self.maxPauses {
            pauses = (pauses ?? []) + [Pause(startedAt: since, seconds: Int(away))]
        }
        setStartedAt = setStartedAt?.addingTimeInterval(away)
        switchEndsAt = switchEndsAt?.addingTimeInterval(away)
        restStartedAt = restStartedAt?.addingTimeInterval(away)
        restEndsAt = restEndsAt?.addingTimeInterval(away)
    }

    /// Keeps how long the rest being left was: until `now`, at most to its end as it stands. A rest between lifts
    /// is not kept, nor one after a superset's round: ``Exercise/restTaken`` teaches the rest between a lift's own sets.
    private mutating func recordRestTaken(now: Date) {
        guard !isBetweenLifts, currentSuperset == nil, let start = restStartedAt, let end = restEndsAt, exercises.indices.contains(exerciseIndex) else { return }
        let taken = Int(max(0, min(now, end).timeIntervalSince(start)).rounded())
        let before = exercises[exerciseIndex].restTaken ?? []
        guard before.count < Tracking.maxSets else { return }
        exercises[exerciseIndex].restTaken = before + [taken]
    }

    /// Mark the current set done. A set with a drop goes straight on to it; anything else, the drop included, moves
    /// on (``moveOn(now:)``). A loaded lift's set keeps the weight on the bar at this tap
    /// (``Tracking/doneWeights``, s4), and a drop is logged under its set.
    mutating func markSetDone(now: Date) {
        guard phase == .working, let exercise = currentExercise else { return }
        resume(now: now)
        if drop != nil {
            recordDrop()
            drop = nil
            moveOn(now: now)
            return
        }
        recordHeld(now: now)
        recordDoneWeight()
        let isSkipped = exercise.leftAfterSets != nil
        if !isSkipped, currentSuperset != nil { exercises[exerciseIndex].turnSets = currentSet }
        if !isSkipped, exercise.dropSet != nil {
            justDoneLift = nil
            beginDrop(now: now)
        } else {
            moveOn(now: now)
        }
    }

    /// Goes on from a finished set. In a superset: its next turn (``takeNextTurn(in:now:)``). Else more sets of this
    /// exercise → rest; last set of this exercise → the next exercise, after a rest when both are lifts
    /// (``restBeforeNextLift(after:)``); last set of the last exercise → done.
    mutating func moveOn(now: Date) {
        guard let exercise = currentExercise else { return }
        if let group = currentSuperset {
            takeNextTurn(in: group, now: now)
            return
        }
        let total = max(1, exercise.sets)
        justDoneLift = currentSet >= total && exercise.asksLastRep ? exercise.id : nil
        if currentSet < total {
            currentSet += 1
            beginRest(seconds: exercise.restSeconds, now: now)
        } else if exerciseIndex < exercises.count - 1 {
            // Skipped, whatever was done of it: the person wants the next one now.
            let rest = exercise.leftAfterSets == nil ? restBeforeNextLift(after: exerciseIndex) : nil
            arrive(at: exerciseIndex + 1, now: now)
            guard let rest else { return }
            restAfterLift = exercise.id
            beginRest(seconds: rest, now: now)
        } else {
            finish(at: now)
        }
    }

    /// Moves the run onto the step at `index`, working: at its first set, or at the set after the ones
    /// done before the run left it (``Exercise/leftAfterSets``), whose mark it clears. A superset is come to where
    /// it stands (``nextTurn(in:after:)``). Nothing moves for an index outside the run.
    mutating func arrive(at index: Int, now: Date) {
        guard exercises.indices.contains(index) else { return }
        if let group = supersetGroup(at: index), let turn = nextTurn(in: group, after: nil) {
            enter(turn.index, atSet: finishedSets(at: turn.index) + 1, now: now)
            return
        }
        let total = max(1, exercises[index].sets)
        let done = min(max(0, exercises[index].leftAfterSets ?? exercises[index].turnSets ?? 0), total - 1)
        exercises[index].leftAfterSets = nil
        exercises[index].turnSets = nil
        enter(index, atSet: done + 1, now: now)
    }

    /// End the rest early and resume the next set (counters were advanced when the rest began).
    mutating func skipRest(now: Date) {
        guard phase == .resting else { return }
        resume(now: now)
        recordRestTaken(now: now)
        if isBetweenLifts { justDoneLift = nil }
        restAfterLift = nil
        restStartedAt = nil
        restEndsAt = nil
        if currentExercise == nil {
            finish(at: now)
        } else {
            setStartedAt = now
            phase = .working
        }
    }

    /// Whether the current rest's timer has run out, when `finishedEnd` is the end of the last one seen to
    /// reach zero. "+15 s" moves the end, so a lengthened rest is running again.
    func isRestOver(finishedEnd: Date?) -> Bool {
        guard phase == .resting, !isPaused, let restEndsAt, let finishedEnd else { return false }
        return restEndsAt == finishedEnd
    }

    /// Move the current rest's end by `seconds` — the "−15 s" / "+15 s" buttons. Returns whether it moved.
    ///
    /// A shorter rest never ends sooner than ``minimumRestLeftSeconds`` from `now` (a rest already
    /// that close, or over, is left alone — "Skip rest" ends it). A longer one starts from `now` when
    /// the timer has already run out, so "+15 s" over 0:00 means fifteen more seconds, and never runs
    /// past ``maximumRestSeconds`` from the rest's start. Only the end moves: the window stays fixed
    /// and ordered (`restStartedAt <= restEndsAt`), so the countdowns never invert; `restDuration`
    /// and the time-left estimate follow it.
    mutating func adjustRest(by seconds: Int, now: Date) -> Bool {
        guard phase == .resting, seconds != 0 else { return false }
        resume(now: now)
        guard let start = restStartedAt, let end = restEndsAt, start <= end else {
            return false
        }
        let earliestEnd = max(start, now.addingTimeInterval(TimeInterval(Self.minimumRestLeftSeconds)))
        let proposed: Date
        if seconds > 0 {
            let latestEnd = start.addingTimeInterval(TimeInterval(Self.maximumRestSeconds))
            proposed = min(max(end, now).addingTimeInterval(TimeInterval(seconds)), latestEnd)
            guard proposed > end, proposed >= earliestEnd else { return false }
        } else {
            proposed = max(end.addingTimeInterval(TimeInterval(seconds)), earliestEnd)
            guard proposed < end else { return false }
        }
        restEndsAt = proposed
        restDuration = Int(proposed.timeIntervalSince(start).rounded())
        return true
    }

    /// Skip the rest of the warm-up or of a timed cardio block (to the first step after it), or of the
    /// cool-down or a stretch session. Skipping the cool-down finishes the run NATURALLY — the work is
    /// done, so it is logged — and so does a block with nothing after it ("Finish early": the run logs
    /// the time actually held). Any other block is left alone (`canSkipBlock` is false there).
    mutating func skipBlock(now: Date) {
        guard canSkipBlock else { return }
        resume(now: now)
        recordHeld(now: now)
        let block = currentBlock
        let next = exercises.indices.first { $0 > exerciseIndex && exercises[$0].block != block }
        // A timed cardio block hands over to what follows it (the cool-down), as the warm-up does.
        guard block == BlockToken.warmUp || block == BlockToken.cardio, let next else {
            finish(at: now)
            return
        }
        enter(next, atSet: 1, now: now)
    }

    /// Skip the last lift and finish the run — "Skip and finish", after the person confirms. The lift is
    /// marked skipped (as "Skip to next exercise" marks one), so the log reads "skipped" and invents no
    /// sets for it; then the run finishes NATURALLY, as the last "Finish workout" set does, so what was
    /// done before is logged. Nothing moves unless ``canSkipAndFinish``.
    mutating func skipAndFinish(now: Date) {
        guard canSkipAndFinish else { return }
        resume(now: now)
        markCurrentSkipped()
        finish(at: now)
    }

    /// Skip the current lift's remaining warm-up sets, the current one included, to its first working
    /// set — "Skip warm-up sets". The skipped sets are marked skipped, so the log leaves them out; any
    /// done before stay logged as ramp-ups. Nothing else moves (`canSkipWarmUpSets` guards it).
    mutating func skipWarmUpSets(now: Date) {
        guard canSkipWarmUpSets else { return }
        resume(now: now)
        let run = warmUpRun(around: exerciseIndex)
        for index in exerciseIndex...run.upperBound where exercises[index].tracking != nil {
            exercises[index].tracking?.skipped = true
        }
        if let group = currentSuperset, let turn = nextTurn(in: group, after: nil) {
            enter(turn.index, atSet: finishedSets(at: turn.index) + 1, now: now)
        } else {
            enter(run.upperBound + 1, atSet: 1, now: now)
        }
    }

    /// Put the current strength check off — the runner's "Not now" (w4): its remaining steps, the
    /// current one included, are marked skipped and the lift falls back to its usual working sets for
    /// this session (``Tracking/usual``), so it is still trained today: they become the next step,
    /// straight after the check. A check that carries none (an older run) moves to the first step after
    /// it, or finishes naturally when nothing follows. Ramp sets already done stay logged as ramp-ups;
    /// the test never leaves a result, so no estimate reads it. The app records the two-week deferral
    /// (`WorkoutCalibrationDeferral`); this only moves the run.
    mutating func putOffStrengthCheck(now: Date) {
        guard canPutOffStrengthCheck, let check = strengthCheckRun(around: exerciseIndex) else { return }
        resume(now: now)
        let usual = usualSetsStep(behind: check)
        for index in exerciseIndex...check.upperBound where exercises[index].tracking != nil {
            exercises[index].tracking?.skipped = true
        }
        if let usual { exercises.insert(usual, at: check.upperBound + 1) }
        guard check.upperBound < exercises.count - 1 else {
            finish(at: now)
            return
        }
        enter(check.upperBound + 1, atSet: 1, now: now)
    }

    /// The lift's usual working sets as a step of their own, built from what the strength check at
    /// `check` carries (``Tracking/usual``): the check's lift, gear, unit and owned loads, the usual
    /// sets, reps, range and rest, the suggestion preselected, and nothing of the check itself. Nil when
    /// the check carries none.
    private func usualSetsStep(behind check: ClosedRange<Int>) -> Exercise? {
        guard let source = exercises[check].last(where: { $0.tracking?.usual != nil }),
              var tracking = source.tracking, let usual = tracking.usual else { return nil }
        tracking.targetReps = max(1, usual.reps)
        tracking.rangeLow = usual.rangeLow
        tracking.rangeHigh = usual.rangeHigh
        tracking.suggested = usual.suggested
        tracking.selected = usual.suggested
        tracking.confidenceRaw = usual.confidenceRaw ?? tracking.confidenceRaw
        tracking.calibrationRaw = nil
        tracking.skipped = nil
        tracking.actualReps = nil
        tracking.actualWeights = nil
        tracking.actualDrops = nil
        tracking.doneWeights = nil
        tracking.effortRaw = nil
        tracking.lastRepRaw = nil
        tracking.overrideReasonRaw = nil
        tracking.usual = nil
        var step = Exercise(
            name: source.name, sets: min(max(1, usual.sets), Tracking.maxSets), reps: String(max(1, usual.reps)),
            roleRaw: source.roleRaw, fromCatalog: source.fromCatalog, restSeconds: max(0, usual.restSeconds),
            blockRaw: source.blockRaw, tracking: tracking, displayName: source.displayName, lastTime: source.lastTime
        )
        step.restIsLearned = usual.restIsLearned
        step.previousSets = source.previousSets
        return step
    }

    /// Adds the current timed set's held seconds to its step — from the end of its lead-in to `now`, no
    /// more than the hold, no less than nothing — for a cardio segment or a stretch-session step only,
    /// whose run logs its length from them (`GuidedRunTimedLog`).
    private mutating func recordHeld(now: Date) {
        guard let window = holdWindow, exercises.indices.contains(exerciseIndex),
              currentBlock == BlockToken.cardio || currentBlock == BlockToken.mobility else { return }
        let hold = window.upperBound.timeIntervalSince(window.lowerBound)
        let held = min(max(0, now.timeIntervalSince(window.lowerBound)), hold)
        exercises[exerciseIndex].heldSeconds = (exercises[exerciseIndex].heldSeconds ?? 0) + Int(held.rounded())
    }

    /// Records the weight on the bar for the set being finished (s4): the lift's selected weight, at
    /// the current set's place in ``Tracking/doneWeights``. A recorded transition, not an edit — it runs
    /// in whichever process marks the set done. Nothing is recorded for an unloaded lift, a lift with
    /// no weight picked, or one being skipped past. Sets finished before any weight was recorded (an
    /// older build's run, a weight picked late) take this one, as they logged before.
    private mutating func recordDoneWeight() {
        guard exercises.indices.contains(exerciseIndex), var tracking = exercises[exerciseIndex].tracking,
              tracking.isLoadable, tracking.skipped != true, let weight = tracking.selected else { return }
        let setIndex = min(max(1, currentSet), Tracking.maxSets) - 1
        var done = Array((tracking.doneWeights ?? []).prefix(setIndex))
        done += Array(repeating: weight, count: setIndex - done.count)
        done.append(weight)
        tracking.doneWeights = done
        exercises[exerciseIndex].tracking = tracking
    }

    /// Abandon the run: `.done` but `completedNaturally` stays false, so nothing is logged. Nothing for a
    /// run already over.
    mutating func end(now: Date) {
        guard !isDone else { return }
        resume(now: now)
        leaveCurrentStep(now: now)
        restStartedAt = nil
        restEndsAt = nil
        drop = nil
        switchEndsAt = nil
        turnBeganAt = nil
        abandonedAt = now
        phase = .done
    }

    mutating func beginRest(seconds: Int, now: Date) {
        let s = max(0, seconds)
        restDuration = s
        restStartedAt = now
        restEndsAt = now.addingTimeInterval(TimeInterval(s))
        phase = .resting
        offerEasingInThisRest()
    }

    /// A rest between lifts as it stands, to carry on over another next lift.
    private struct LiftRest {
        let lift: UUID
        let start: Date
        let end: Date
    }

    /// The rest between lifts going on; nil in any other.
    private var restBetweenLifts: LiftRest? {
        guard isResting, let restAfterLift, let restStartedAt, let restEndsAt else { return nil }
        return LiftRest(lift: restAfterLift, start: restStartedAt, end: restEndsAt)
    }

    /// Goes on with `rest` after the person put another lift next: they are still resting. Nothing for nil, or
    /// when what is next is no lift.
    private mutating func goOn(with rest: LiftRest?) {
        guard let rest, currentBlock == BlockToken.lifting else { return }
        restAfterLift = rest.lift
        restStartedAt = rest.start
        restEndsAt = rest.end
        phase = .resting
        offerEasingInThisRest()
    }

    /// The natural finish, stamped with the transition's own time (``finishedAt``).
    mutating func finish(at now: Date) {
        leaveCurrentStep(now: now)
        restStartedAt = nil
        restEndsAt = nil
        drop = nil
        switchEndsAt = nil
        turnBeganAt = nil
        restAfterLift = nil
        completedNaturally = true
        finishedAt = now
        phase = .done
    }

    // MARK: Load tracking (in-app only; the Live Activity never edits these)

    /// The index of the step with `id`, or nil.
    private func index(of id: UUID) -> Int? {
        exercises.firstIndex { $0.id == id }
    }

    /// The weight the lifter picked for one lift, snapped to the location's owned loads when the run
    /// carries them (R6), else to the equipment's step, and kept positive. It is the weight of the
    /// sets still to do only (s4): a finished set keeps the weight it was done at
    /// (``Tracking/doneWeights``), and where the reps editor already listed each set's weight, only the
    /// sets not yet done follow the new pick — never a finished set, never a drop set.
    ///
    /// `asPicked` keeps the weight where the lifter put it, to the half unit: a finer step than the
    /// gear's own (``Tracking/finelyStepped(direction:by:start:)``) would otherwise be pulled back.
    mutating func selectWeight(_ weight: Double?, forExercise id: UUID, asPicked: Bool = false) {
        guard let index = index(of: id), var tracking = exercises[index].tracking, tracking.isLoadable else { return }
        if let weight, weight.isFinite,
           let placed = asPicked ? max(0.5, (weight * 2).rounded() / 2) : tracking.snapped(weight) {
            tracking.selected = placed
            if var edited = tracking.actualWeights {
                let done = finishedSets(at: index), sets = max(1, exercises[index].sets)
                let rows = Tracking.rows(count: edited.count, drops: tracking.actualDrops)
                for (place, row) in rows.enumerated() where !row.isDrop && row.set > done && row.set <= sets {
                    edited[place] = placed
                }
                tracking.actualWeights = edited
            }
        } else {
            tracking.selected = nil
        }
        exercises[index].tracking = tracking
    }

    /// The reps of each set when they differed. All-on-target clears the edit (back to "as
    /// prescribed"). A missed max attempt drops the attempts after it.
    mutating func setActualReps(_ reps: [Int], forExercise id: UUID) {
        guard let index = index(of: id), var tracking = exercises[index].tracking else { return }
        let clean = Array(reps.prefix(Tracking.maxSets)).map { max(0, $0) }
        let asPrescribed = Array(repeating: tracking.targetReps, count: max(1, exercises[index].sets))
        tracking.actualReps = clean == asPrescribed && tracking.actualDrops == nil ? nil : clean
        exercises[index].tracking = tracking
        if tracking.calibrationRaw == CalibrationToken.attempt, clean.allSatisfy({ $0 == 0 }) {
            dropAttempts(after: index)
        }
    }

    /// Each set's reps and weight from the reps editor (`b3-edit-reps` draft 2), with which sets are
    /// drop sets. The weights are kept only for a lift that takes a load and only when one differs from
    /// what the taps recorded (``Exercise/rowWeights(count:drops:)``: the weight each finished set was done
    /// at, ``Tracking/selected`` for the rest) or nothing was selected; the drop marks only when there
    /// is one. Kept weights win over the taps' record in the log. The reps go through
    /// ``setActualReps(_:forExercise:)``, so a drop set — one more set — always reads as edited.
    mutating func setActualSets(reps: [Int], weights: [Double], drops: [Bool], forExercise id: UUID) {
        guard let index = index(of: id), var tracking = exercises[index].tracking else { return }
        let count = min(reps.count, Tracking.maxSets)
        let cleanWeights = weights.prefix(count).map { $0.isFinite ? max(0, $0) : 0 }
        let differs = exercises[index].rowWeights(count: count, drops: Array(drops.prefix(count))).map { tapped in
            zip(cleanWeights, tapped).contains { abs($0 - $1) > 0.01 }
        } ?? cleanWeights.contains { $0 > 0 }
        let keepsWeights = tracking.isLoadable && cleanWeights.count == count && differs
        tracking.actualWeights = keepsWeights ? Array(cleanWeights) : nil
        let cleanDrops = Array(drops.prefix(count))
        tracking.actualDrops = cleanDrops.contains(true) ? cleanDrops : nil
        exercises[index].tracking = tracking
        setActualReps(Array(reps.prefix(count)), forExercise: id)
    }

    /// How the lift's last rep went, with the effort it counts as; nil clears both. By the step's id, so an
    /// answer given during the next lift still lands on the one it is about.
    mutating func setLastRep(_ raw: String?, effort effortRaw: String?, forExercise id: UUID) {
        guard let index = index(of: id), exercises[index].tracking != nil else { return }
        exercises[index].tracking?.lastRepRaw = raw
        exercises[index].tracking?.effortRaw = effortRaw
    }

    /// The lift to ask "How was the last rep?" about now: the one whose last set was the last thing done. Nil once
    /// a set of the next step is done, once the next lift is skipped, and for a lift that is not asked about (``Exercise/asksLastRep``).
    /// After a superset, the first of its lifts with no answer yet (``lastRepLifts``).
    var lastRepLift: Exercise? {
        let lifts = lastRepLifts
        return lifts.first { $0.tracking?.lastRepRaw == nil } ?? lifts.last
    }

    /// Why the lifter left the range; nil clears it.
    mutating func setOverrideReason(_ raw: String?, forExercise id: UUID) {
        guard let index = index(of: id), exercises[index].tracking != nil else { return }
        exercises[index].tracking?.overrideReasonRaw = raw
    }

    /// Marks the current step left, and a tracked lift skipped, before the runner jumps past it. The
    /// sets done so far are kept (``Exercise/leftAfterSets``), so the step can be come back to.
    mutating func markCurrentSkipped() {
        guard exercises.indices.contains(exerciseIndex) else { return }
        justDoneLift = nil
        exercises[exerciseIndex].leftAfterSets = setsCompletedForCurrent
        guard exercises[exerciseIndex].tracking != nil else { return }
        exercises[exerciseIndex].tracking?.skipped = true
    }

    /// Moves past the rest of the current exercise to the next one, as the iPhone's "Skip to next exercise"
    /// does: the lift is marked skipped, and what was done stays done. Nothing on the last exercise. The watch's
    /// own skip and a skip the iPhone asks of the watch (``RequestToken/skipExercise``).
    mutating func skipToNextExercise(now: Date) {
        guard canSkipToNextExercise else { return }
        markCurrentSkipped()
        let from = exerciseIndex
        for _ in 0...(2 * totalSetsForCurrent) where !isDone && exerciseIndex == from {
            if isResting { skipRest(now: now) } else { markSetDone(now: now) }
        }
    }

    /// Removes the remaining max attempts of the same lift after a miss: only steps after both
    /// `index` and the cursor, so the cursor stays on the step it was on.
    private mutating func dropAttempts(after index: Int) {
        let name = exercises[index].name
        let floor = max(index, exerciseIndex)
        exercises = exercises.enumerated().compactMap { offset, exercise in
            let isLaterAttempt = offset > floor && exercise.name == name
                && exercise.tracking?.calibrationRaw == CalibrationToken.attempt
            return isLaterAttempt ? nil : exercise
        }
    }

    // MARK: What the current step shows

    /// The current segment's heart-rate cue as the run alone knows it: the zone its pace aims for, which
    /// the widget words as the talk test. Nil on every other step. The live reading is the app's to lay
    /// over it (`GuidedZoneDirector`) — the run never stores a heart rate.
    var currentZone: WorkoutRunZone? {
        guard let segment = currentExercise?.segment else { return nil }
        return WorkoutRunZone(target: Self.targetZone(paceRaw: segment.paceRaw))
    }

    /// The current set's load line for the Live Activity — the weight the runner shows (the
    /// suggestion, preselected, or the lifter's own pick), the engine's range, and last time's
    /// numbers. Display only. Nil for a timed step and for a step with nothing to show.
    var currentLoad: WorkoutRunLoad? {
        guard let exercise = currentExercise, exercise.holdSeconds == nil else { return nil }
        if let drop {
            // The drop's own weight: last time's numbers are the set's.
            guard let weight = drop.weight else { return nil }
            return WorkoutRunLoad(weight: weight, unitRaw: exercise.tracking?.unitRaw, perHand: exercise.perHand)
        }
        let tracking = exercise.tracking?.isLoadable == true ? exercise.tracking : nil
        let last = exercise.lastTime
        let load = WorkoutRunLoad(
            weight: tracking?.selected, suggested: tracking?.suggested,
            rangeLow: tracking?.rangeLow, rangeHigh: tracking?.rangeHigh, unitRaw: tracking?.unitRaw,
            lastSets: last?.sets, lastReps: last?.reps, lastWeight: last?.weight, lastUnitRaw: last?.unitRaw,
            perHand: exercise.perHand
        )
        return load.isEmpty ? nil : load
    }
}

// MARK: - Changing the workout while doing it

/// Swap, add and remove during a run (owner, 2026-12-13). Pure transitions like the rest of the state,
/// so the Lock Screen card, the log and a relaunch all read the same steps. They change this run only:
/// no later plan and no saved preference.
extension GuidedWorkoutRunState {
    /// Steps a run may hold at most. A whole session with its stretches is well under it; past it, an
    /// added exercise is refused.
    static let maxSteps = 150

    /// The steps that belong to one exercise around `index`: its warm-up sets, its strength check and its
    /// working sets, a stretch's two sides, or one cardio line's parts. They are changed together.
    /// Bounded: each walk moves one step inside `exercises`.
    func exerciseSteps(around index: Int) -> ClosedRange<Int>? {
        guard exercises.indices.contains(index) else { return nil }
        var start = index
        while start > 0, isSameExercise(start - 1, index) { start -= 1 }
        var end = index
        while end + 1 < exercises.count, isSameExercise(end + 1, index) { end += 1 }
        return start...end
    }

    /// Whether two steps are the same exercise in the same part of the session. A cardio line's parts go
    /// by the line they were read from.
    private func isSameExercise(_ first: Int, _ second: Int) -> Bool {
        let one = exercises[first], other = exercises[second]
        return one.block == other.block && one.name == other.name && one.segment?.descriptor == other.segment?.descriptor
    }

    /// Whether the current step is a lift, the only kind of step the card offers Swap and Add on. Not on a drop,
    /// which is the end of a set.
    var canChangeCurrentExercise: Bool {
        (isWorking || isResting) && drop == nil && currentExercise?.block == BlockToken.lifting
    }

    /// Whether one more exercise fits.
    var canAddExercise: Bool { canChangeCurrentExercise && exercises.count < Self.maxSteps }

    /// Sets of the current exercise not done yet, the one in progress included: what a swapped-in exercise
    /// takes over. Warm-up sets do not count. A strength check counts as the working sets it replaced
    /// (``Tracking/usual``). Nil when only `fallback` can say (a check from an older run, a line with no sets).
    var setsLeftForCurrentExercise: Int? {
        guard let steps = exerciseSteps(around: exerciseIndex) else { return nil }
        let ahead = exercises[exerciseIndex...steps.upperBound]
        if let usual = ahead.lazy.compactMap({ $0.tracking?.usual }).first { return min(max(1, usual.sets), Tracking.maxSets) }
        let working = ahead.filter { $0.tracking?.calibrationRaw == nil }
        let sets = working.reduce(0) { $0 + max(0, $1.sets) }
        let done = currentExercise?.tracking?.calibrationRaw == nil ? setsCompletedForCurrent : 0
        guard sets - done > 0 else { return nil }
        return min(sets - done, Tracking.maxSets)
    }

    /// Puts `replacement` in place of the current exercise (`id`). Sets already done stay under the old
    /// exercise, which keeps only those; the new one gets only the sets that were left, and starts at its
    /// first. Warm-up sets and strength-check steps still ahead leave with the old exercise; those already
    /// done stay. In a superset the new one takes the old one's place in the rounds, and what was done of the old
    /// one goes before the superset. Returns whether it changed: never when the run moved on from `id`, or for the
    /// same exercise.
    mutating func swapCurrentExercise(_ id: UUID, for replacement: Exercise, now: Date) -> Bool {
        guard canChangeCurrentExercise, let current = currentExercise, current.id == id,
              current.name != replacement.name, let steps = exerciseSteps(around: exerciseIndex) else { return false }
        resume(now: now)
        var next = replacement
        next.sets = setsLeftForCurrentExercise ?? min(max(1, replacement.sets), Tracking.maxSets)
        next.dropSet = next.holdSeconds == nil ? exercises[steps.upperBound].dropSet : nil
        let done = setsCompletedForCurrent
        if let group = currentSuperset {
            joinSuperset(&next, inPlaceOf: exercises[steps.upperBound], leads: group.members.first == steps.upperBound)
            swapInSuperset(group, steps: steps, for: next, now: now)
            return true
        }
        let firstReplaced = done > 0 ? exerciseIndex + 1 : exerciseIndex
        if done > 0 {
            keepOnlyDoneSets(done, at: exerciseIndex)
            leaveCurrentStep(now: now)
        }
        exercises.replaceSubrange(firstReplaced..<(steps.upperBound + 1), with: [next])
        let rest = restBetweenLifts
        enter(firstReplaced, atSet: 1, now: now)
        goOn(with: rest)
        return true
    }

    /// Gives `next` the place `old` has in its superset: its label and switch, and the round's rest when it leads.
    private func joinSuperset(_ next: inout Exercise, inPlaceOf old: Exercise, leads: Bool) {
        next.superset = old.superset
        next.switchSeconds = old.switchSeconds
        guard leads else { return }
        next.restSeconds = old.restSeconds
        next.restIsLearned = nil
    }

    /// The superset's side of a swap: `next` in place of the steps, and what was done of them before the superset.
    private mutating func swapInSuperset(_ group: SupersetGroup, steps: ClosedRange<Int>, for next: Exercise, now: Date) {
        leaveCurrentStep(now: now)
        let kept = takeDoneSteps(of: steps)
        exercises.replaceSubrange(steps, with: [next])
        exercises.insert(contentsOf: kept, at: group.span.lowerBound)
        let rest = restBetweenLifts
        enter(steps.lowerBound + kept.count, atSet: 1, now: now)
        goOn(with: rest)
    }

    /// The steps in `steps` with a set done, cut to those sets and out of any superset: what stays in the log when
    /// the rest of them leaves the run.
    private mutating func takeDoneSteps(of steps: ClosedRange<Int>) -> [Exercise] {
        var kept: [Exercise] = []
        for index in steps {
            let done = finishedSets(at: index)
            guard done > 0 else { continue }
            if done < max(1, exercises[index].sets) { keepOnlyDoneSets(done, at: index) }
            var step = exercises[index]
            step.leftAfterSets = nil
            step.turnSets = nil
            step.superset = nil
            step.switchSeconds = nil
            kept.append(step)
        }
        return kept
    }

    /// Puts `exercise` right after the current one, its warm-up sets and check included, or after the whole
    /// superset. The run stays on the set it is on. Returns whether it was added.
    mutating func addExerciseAfterCurrent(_ exercise: Exercise) -> Bool {
        guard canAddExercise, let steps = stopSteps(around: exerciseIndex) else { return false }
        exercises.insert(exercise, at: steps.upperBound + 1)
        return true
    }

    /// Whether the step `id` can be removed: it has something left to do and is not part of the current exercise.
    func canRemoveUpcoming(_ id: UUID) -> Bool { upcomingSteps(of: id) != nil }

    /// Takes the exercise that step `id` belongs to out of this run, its warm-up sets with it. Only an
    /// exercise still to do can go, so nothing done is ever lost: a step that waits with sets
    /// already done (``Exercise/leftAfterSets``) keeps those, cut to them and put behind the run.
    /// A superset loses the one lift: what is left of it goes on, as ordinary sets when that is a single lift.
    /// Returns whether it was removed.
    mutating func removeUpcomingExercise(_ id: UUID) -> Bool {
        guard let steps = upcomingSteps(of: id), let current = currentExercise?.id else { return false }
        let group = supersetGroup(at: steps.lowerBound)
        var kept = takeDoneSteps(of: steps)
        exercises.removeSubrange(steps)
        if let group, !group.span.contains(exerciseIndex) {
            let rest = group.span.lowerBound..<(group.span.upperBound + 1 - steps.count)
            // The other lifts were finished before the superset was put off: nothing is left to come back to.
            if !rest.isEmpty, !rest.contains(where: { turnsLeft(at: $0) > 0 }) {
                kept = exercises[rest] + kept
                exercises.removeSubrange(rest)
            }
        }
        exercises.insert(contentsOf: kept, at: currentSuperset?.span.lowerBound ?? exerciseIndex)
        exerciseIndex = index(of: current) ?? exerciseIndex
        dropLoneSupersetLabels()
        return true
    }

    /// The steps of the exercise holding `id` when it is still to be done: ahead of the run, or another lift of the
    /// current superset with a set left. Nil otherwise.
    private func upcomingSteps(of id: UUID) -> ClosedRange<Int>? {
        guard isWorking || isResting, let index = exercises.firstIndex(where: { $0.id == id }),
              let steps = exerciseSteps(around: index) else { return nil }
        if let group = currentSuperset, group.span.contains(index) {
            let isWaiting = !steps.contains(exerciseIndex) && steps.contains { turnsLeft(at: $0) > 0 }
            return isWaiting ? steps : nil
        }
        return steps.lowerBound > exerciseIndex ? steps : nil
    }

    /// Cuts the step at `index` to its first `done` sets, with their edited reps and weights. It is marked
    /// as an easier session, because sets left out by a swap say nothing about the weight: the load
    /// engine neither raises nor lowers it on them. A plan's written line goes, since it names the sets planned.
    private mutating func keepOnlyDoneSets(_ done: Int, at index: Int) {
        guard exercises.indices.contains(index), done > 0 else { return }
        exercises[index].sets = done
        exercises[index].restTaken = exercises[index].restTaken.map { Array($0.prefix(done)) }
        exercises[index].writtenLine = nil
        guard var tracking = exercises[index].tracking else { return }
        let rows = Self.editedRows(covering: done, drops: tracking.actualDrops)
        tracking.actualReps = tracking.actualReps.map { Array($0.prefix(rows)) }
        tracking.actualWeights = tracking.actualWeights.map { Array($0.prefix(rows)) }
        tracking.actualDrops = tracking.actualDrops.map { Array($0.prefix(rows)) }
        if tracking.actualReps == Array(repeating: tracking.targetReps, count: done), tracking.actualWeights == nil {
            tracking.actualReps = nil
        }
        tracking.doneWeights = tracking.doneWeights.map { Array($0.prefix(done)) }
        tracking.easierSession = true
        exercises[index].tracking = tracking
    }

    /// How many rows of the reps editor hold the first `done` sets: a drop set is one more row, kept with
    /// the set it follows. Bounded by the editor's own cap.
    private static func editedRows(covering done: Int, drops: [Bool]?) -> Int {
        guard let drops else { return done }
        var sets = 0
        for (row, isDrop) in drops.prefix(Tracking.maxSets).enumerated() where !isDrop {
            sets += 1
            if sets > done { return row }
        }
        return min(drops.count, Tracking.maxSets)
    }
}

// MARK: - Doing another exercise now

/// "Do this now" from the trail's stops (owner, 2026-12-17): a tap on a stop ahead does that exercise
/// next and keeps the current one waiting right after it; a tap on a stop that was skipped brings it
/// back. The run stays one list walked by one cursor: the steps are put in the new order, so the Lock
/// Screen card, the log and a relaunch all read the same run. Sets already done are never lost.
extension GuidedWorkoutRunState {
    /// Whether a step of `block` is an exercise of the session's middle, the ones "Do this now" moves:
    /// a lift or an activation exercise. Never a warm-up or cool-down stretch, a cardio part or a
    /// stretch-session step. A superset is one stop: it moves whole, and each of its lifts keeps its own
    /// count of sets.
    static func isMovable(block: String) -> Bool {
        block == BlockToken.lifting || block == BlockToken.activation
    }

    /// The step a "Do this now" on the exercise around `index` would start, or nil when it can't be
    /// done now. Ahead of the run: the first step of a lift or activation exercise that is not the
    /// current exercise, while the current step is one too. Behind it: the exercise's working step that
    /// was left unfinished (``Exercise/leftAfterSets``), while the current step is one of those or part
    /// of the cool-down. Never on a drop, which ends its set first.
    func doNowStep(around index: Int) -> Int? {
        guard isWorking || isResting, drop == nil,
              exercises.indices.contains(index), exercises.indices.contains(exerciseIndex),
              Self.isMovable(block: exercises[index].block),
              let here = stopSteps(around: exerciseIndex), let there = stopSteps(around: index),
              !here.contains(index) else { return nil }
        if there.lowerBound > exerciseIndex {
            return Self.isMovable(block: currentBlock) ? there.lowerBound : nil
        }
        guard Self.isMovable(block: currentBlock) || currentBlock == BlockToken.coolDown else { return nil }
        return there.first { exercises[$0].leftAfterSets != nil && exercises[$0].tracking?.calibrationRaw == nil }
    }

    /// Whether the step at `index` was left unfinished behind the run and can still be come back to:
    /// what the trail draws as a stop not walked.
    func wasLeftBehind(_ index: Int) -> Bool {
        guard exercises.indices.contains(index), index < exerciseIndex || isDone else { return false }
        let step = exercises[index]
        return step.leftAfterSets != nil && Self.isMovable(block: step.block) && step.tracking?.calibrationRaw == nil
    }

    /// Does the exercise around `index` now (``doNowStep(around:)``). The rest of the current lift, the
    /// set in progress included, waits right after it and starts again at that set. An exercise brought back
    /// from behind loses its skipped mark and starts at the set after the ones it had done; from the
    /// cool-down it goes in before the cool-down, which then starts again. Returns whether the run moved.
    mutating func doNow(stepAt index: Int, now: Date) -> Bool {
        guard let target = doNowStep(around: index) else { return false }
        resume(now: now)
        leaveCurrentStep(now: now)
        guard let there = stopSteps(around: target) else { return false }
        let isAhead = target > exerciseIndex
        let coming = isAhead ? Array(there) : there.filter {
            exercises[$0].leftAfterSets != nil && exercises[$0].tracking?.calibrationRaw == nil
        }
        // A superset's lifts keep their own counts, so there is nothing to note for one.
        let done = setsCompletedForCurrent
        if currentSuperset == nil, done > 0, Self.isMovable(block: currentBlock) { exercises[exerciseIndex].leftAfterSets = done }
        let place = Self.isMovable(block: currentBlock) ? currentSuperset?.span.lowerBound ?? exerciseIndex : firstStepOfCurrentBlock
        var moved = coming.map { exercises[$0] }
        if !isAhead {
            for step in moved.indices {
                moved[step].tracking?.skipped = nil
                moved[step].turnSets = moved[step].leftAfterSets
                moved[step].leftAfterSets = nil
            }
        }
        for step in coming.reversed() { exercises.remove(at: step) }
        let landing = isAhead ? place : place - coming.count
        exercises.insert(contentsOf: moved, at: landing)
        let rest = restBetweenLifts
        arrive(at: landing, now: now)
        goOn(with: rest)
        return true
    }

    /// The first step of the unbroken run of the current block's steps that ends at the cursor.
    /// Bounded: each pass moves one step back inside `exercises`.
    private var firstStepOfCurrentBlock: Int {
        let block = currentBlock
        var start = min(max(0, exerciseIndex), max(0, exercises.count - 1))
        while start > 0, exercises[start - 1].block == block { start -= 1 }
        return start
    }
}
