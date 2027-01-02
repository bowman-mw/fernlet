// WorkoutActivityAttributes.swift
// FernletWidgets  —  compiled into BOTH the Fernlet app target AND the FernletWidgets extension.
//
// The ActivityKit contract for the guided-workout Live Activity. The APP target REQUESTS and UPDATES
// the activity (`WorkoutLiveActivityController`); the WIDGET target RENDERS it (`WorkoutLiveActivity`).
// Both targets must compile this one file — that dual target membership is the #1 ActivityKit setup
// pitfall. It is wired via a second `PBXFileSystemSynchronizedBuildFileExceptionSet` on the
// FernletWidgets folder group that adds this file to the Fernlet target (the folder's default owner is
// FernletWidgets), mirroring how Info.plist is EXCLUDED via its own exception set.
//
// S3 wall: plain Codable/Hashable value types only — no Private* store imports, no app/domain-model
// imports. The type is a byte-portable snapshot, exactly like the app-group JSON contracts alongside
// it in WidgetSharedModels.swift. The rest timer ticks natively via `Text(timerInterval:)`, so the
// ContentState only changes on discrete moves — a set, an exercise, a ±15 s rest adjustment, a weight
// picked in the app — never per-second, never via push. The two exceptions are bounded: during
// guided cardio with a live heart rate (opt-in), the app pushes a changed reading at most every five seconds
// (`GuidedZoneDirector`); and outdoors, a changed distance or climb at most every fifteen
// (`GuidedOutdoorCardRule`). Both from its own process, still never via push.

import ActivityKit
import Foundation

/// The ActivityKit contract for the guided-workout Live Activity: the fixed attributes (workout
/// title) plus the per-set ``ContentState`` snapshot.
///
/// Compiled into BOTH targets: the app's `WorkoutLiveActivityController` requests and updates the
/// activity with these values, and the widget's `WorkoutLiveActivity` renders them. A plain
/// Codable/Hashable value type with no app or domain-model imports (S3 wall) —
/// ``CookingActivityAttributes`` mirrors this shape for cooking mode. The rest timer ticks natively
/// via `Text(timerInterval:)`, so the content state only changes on discrete moves (a set, an
/// exercise, a ±15 s rest adjustment, a weight picked in the app) — never per-second, never via push.
///
/// `nonisolated`, with its nested types, so the app target's default main-actor isolation does not
/// make its `ActivityAttributes` conformance an isolated one: ActivityKit enumerates, updates and
/// ends activities from `@concurrent` code, and ``LiveActivityRunReflectable`` holds its
/// `Attributes` to `Sendable`, which an isolated conformance cannot meet.
nonisolated struct WorkoutActivityAttributes: ActivityAttributes {
    /// The workout's title (e.g. "Push day"). Fixed for the life of the activity.
    var workoutTitle: String

    /// The dynamic per-set snapshot the widget renders: exercise name, set/exercise cursors, the
    /// two-case phase, the optional fixed rest window, and the set's display-only load line.
    ///
    /// Produced only by `GuidedWorkoutRunState.contentState` (the app-group run state's Live Activity
    /// mapping), so both drivers — the in-app guided sheet and the Lock Screen intents — publish
    /// byte-identical snapshots. Two additions are laid over it from the app's memory, which the run
    /// state never stores (`GuidedWorkoutActivityBridge.sync(to:zone:outdoor:)`): during guided cardio
    /// the live heart-rate reading over ``zone``, and outdoors the distance and climb in ``outdoor``. A
    /// Lock Screen tap publishes the run's own zone (the talk test) until the app's next reading; it
    /// keeps the distance and climb (``GuidedWorkoutCardMemory``).
    nonisolated struct ContentState: Codable, Hashable {
        /// The two-case rendering phase: `working` = doing a set (show set / reps), `resting` =
        /// between sets (show the countdown).
        ///
        /// Deliberately narrower than the run state's three-case ``GuidedWorkoutRunState/Phase`` —
        /// the Live Activity surface only ever renders while a workout is in progress, so `.done`
        /// never reaches it (the activity is ended the instant a run finishes).
        nonisolated enum Phase: String, Codable, Hashable {
            case working
            case resting
        }

        /// The exercise's name as drawn — the run step's `displayedName`, already in the user's
        /// language. Display only; nothing reads it back as an identifier.
        var exerciseName: String
        var setNumber: Int
        var totalSets: Int
        var reps: String
        var phase: Phase
        /// The FIXED rest window. Paired so the widget can render
        /// `Text(timerInterval: restStartedAt...restEndsAt, countsDown: true)` — a valid, non-inverting
        /// range that clamps to 0:00 once the deadline passes. A live `Date()...restEndsAt` lower bound
        /// would invert and fatalError once the rest expires (over-resting is a designed state). Both
        /// are set only while `phase == .resting` and cleared together otherwise.
        var restStartedAt: Date?
        var restEndsAt: Date?
        var exerciseIndex: Int
        var totalExercises: Int
        /// The FIXED hold window of a timed step being worked (a stretch, a plank), paired like the
        /// rest window so `Text(timerInterval:)` never inverts; both nil for a rep-counted set.
        var holdStartsAt: Date? = nil
        var holdEndsAt: Date? = nil
        /// The step's session block (`GuidedWorkoutRunState.BlockToken`) and side ("left"/"right"),
        /// as raw strings; nil for an untagged lifting step and a two-sided one.
        var blockRaw: String? = nil
        var sideRaw: String? = nil
        /// The current set's weight and last time's numbers for the lift — DISPLAY ONLY: the Live
        /// Activity never edits a weight (the runner's weight panel is the one place one is picked).
        /// Nil for a step with nothing to show (a stretch, a cardio line, a lift never logged and
        /// given no weight), and in a payload from before load display existed.
        var load: Load? = nil
        /// A timed cardio segment's pace — "steady" | "hard" | "easy", a
        /// `GuidedWorkoutRunState.PaceToken` — and, for an interval, its round and the rounds in all.
        /// Its countdown is the hold window above. Nil on every other step, and in a payload from
        /// before guided cardio existed.
        var paceRaw: String? = nil
        var round: Int? = nil
        var rounds: Int? = nil
        /// A timed cardio segment's heart-rate cue: the zone its pace aims for and — while Fernlet is
        /// reading a live heart rate — the reading against that zone's range. Nil on every other step,
        /// and in a payload from before heart-rate zones existed.
        var zone: Zone? = nil
        /// On a lift's lighter warm-up set, its place among them ("Warm-up 1 of 3") — the run state's
        /// `warmUpPosition`. Both nil on every other step, and in a payload from before the Live
        /// Activity labelled warm-up sets (round 2, R2), so an older payload still decodes.
        var warmUpSet: Int? = nil
        var warmUpSets: Int? = nil
        /// True while the person has the run paused, with the seconds then left of its rest, hold or cardio
        /// part (nil for a set counted in reps). Both nil for a run going on, and in a payload from before
        /// a run could be paused. Not the stale card: that one means Fernlet itself went away.
        var isPaused: Bool? = nil
        var pausedSecondsLeft: Int? = nil
        /// True on the drop straight after a set, with ``reps`` then its own number, or `isDropToFailure`. Both nil on
        /// every other step, and in a payload from before the runner walked drop sets.
        var isDrop: Bool? = nil
        var isDropToFailure: Bool? = nil
        /// The lift that follows this set with no rest, inside a superset ("Next: Leg curl"), as drawn. Nil when a
        /// rest comes next, outside a superset, and in a payload from before the runner walked supersets.
        var nextName: String? = nil
        /// Whether finishing this set finishes the workout. Nil in an older payload, where the counts say it.
        var isLastSet: Bool? = nil
        /// A workout outdoors that this iPhone measures: how far it has gone and climbed, present exactly when the
        /// runner's own distance line has a distance. Nil indoors, before the first good reading, with Precise
        /// Location off, off a measured part, for a run the Apple Watch carries, once the trace is dropped (a decoy
        /// opening or closing), and in a payload from before the card showed them. From the app's memory only: never
        /// in the run's app-group file.
        var outdoor: Outdoor? = nil
        /// True on a snapshot posted once the rest's timer has run out: the card then says so in words
        /// beside the countdown's 0:00 (roadmap N118). Set only by `GuidedWorkoutActivityBridge`, from the
        /// clock at the posting; nil while the rest still runs, off a rest, and in a payload from before
        /// the card alerted at a rest's end, so an older widget still decodes.
        var restIsOver: Bool? = nil

        /// The warm-up position when both halves are present and in order, else nil.
        var warmUp: (index: Int, count: Int)? {
            guard let warmUpSet, let warmUpSets, warmUpSet >= 1, warmUpSet <= warmUpSets else { return nil }
            return (warmUpSet, warmUpSets)
        }

        /// The heart-rate cue's numbers. A type of its own, outside ActivityKit, so the Apple Watch app can
        /// read the same ones; the payload's keys are unchanged.
        typealias Zone = WorkoutRunZone

        /// The distance and climb of a workout outdoors, outside ActivityKit for the same reason as ``Zone``.
        typealias Outdoor = WorkoutRunOutdoor

        /// The load line's numbers, outside ActivityKit for the same reason as ``Zone``.
        typealias Load = WorkoutRunLoad
    }
}
