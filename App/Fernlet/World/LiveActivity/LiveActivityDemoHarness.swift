// LiveActivityDemoHarness.swift
// Fernlet (app target, DEBUG only).
//
// `FERNLET_UI_TEST_LIVE_ACTIVITY=<scene>` puts one canned workout, cooking or walk Live Activity on screen at
// launch, so the World look of the Lock Screen card and the Dynamic Island (World Review Batch 4,
// b4-la-* and b4-di-*) can be screenshotted on the simulator and checked on a device without walking
// a real workout or recipe to the right step. The values are the approved pages' own ("Upper body",
// "Goblet squat", "Chicken rice bowl"); nothing is read from or written to the store, and nothing of
// the person's reaches the activity. Release builds compile `install()` to a no-op.

#if DEBUG
import ActivityKit
import Foundation
#endif

/// DEBUG-only: requests one canned Live Activity named by `FERNLET_UI_TEST_LIVE_ACTIVITY`.
///
/// Scenes: `workout-set`, `workout-rest`, `workout-resume`, `workout-cardio`, `workout-hold`, `workout-warmup`,
/// `workout-superset`, `workout-drop`, `workout-step`, `workout-paused`, `cook-step`, `cook-notimer`, `cook-last`, `cook-paused`, and `both`
/// (a rest and a timed step at once, for the minimal island); `walk`, `walk-metric`, `walk-first`, `walk-run`,
/// `walk-done`, `walk-paused` and `walk-both` (a walk beside a rest, for the minimal island) are the approved
/// hike drawings' numbers (2026-12-30). A paused scene's snapshot goes stale and is
/// re-posted, which is how an orphaned run looks; `workout-resume` is a rest the person paused. Every activity of both kinds is ended first,
/// so one launch shows exactly one scene.
@MainActor
enum LiveActivityDemoHarness {
    #if DEBUG
    /// Whether this launch was asked for a canned scene: its workout card is then not retired for having no run.
    static var keepsCannedCards: Bool { ProcessInfo.processInfo.environment["FERNLET_UI_TEST_LIVE_ACTIVITY"] != nil }

    /// Request the scene the launch environment names, if any. Call once the app is in the foreground
    /// (ActivityKit refuses a request from the background).
    ///
    /// The request waits a few seconds: at launch and on every foreground the store retires any workout
    /// or cooking activity with no run behind it (`reconcileGuidedRunFromAppGroup()`), and a canned
    /// activity has none, so one requested at once is ended a moment later.
    static func install() {
        guard let scene = ProcessInfo.processInfo.environment["FERNLET_UI_TEST_LIVE_ACTIVITY"] else { return }
        Task { @MainActor in
            do {
                try await Task.sleep(for: .seconds(settleSeconds))
            } catch {
                return
            }
            requestScene(scene)
        }
    }

    /// Seconds to let the launch reconcile settle before requesting.
    private static let settleSeconds = 5

    /// End every activity of every kind, then request the scene's.
    private static func requestScene(_ scene: String) {
        for activity in Activity<WorkoutActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        for activity in Activity<CookingActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        for activity in Activity<WalkActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        let now = Date()
        let paused = scene.hasSuffix("-paused")
        let stale = paused ? now.addingTimeInterval(3) : nil
        if paused {
            // The system marks an activity stale no sooner than two minutes after it is posted, and refuses
            // a request that is stale already; re-posting the same content once it is stale shows the paused card.
            Task { @MainActor in
                do {
                    try await Task.sleep(for: .seconds(settleSeconds))
                } catch {
                    return
                }
                await markStale()
            }
        }
        if scene.hasPrefix("outdoor") {
            requestOutdoor(scene, now: now)
        } else if scene.hasPrefix("walk") {
            requestWalk(scene, now: now, stale: stale)
        } else if scene == "both" {
            // A rest and a timed step at once: the island shows one compact and the other minimal.
            request(WorkoutActivityAttributes(workoutTitle: "Upper body"), workoutState("workout-rest", now: now), stale: nil)
            request(CookingActivityAttributes(recipeName: "Chicken rice bowl"), cookingState("cook-step", now: now), stale: nil)
        } else if scene.hasPrefix("cook") {
            request(CookingActivityAttributes(recipeName: "Chicken rice bowl"), cookingState(scene, now: now), stale: stale)
        } else {
            let title = scene == "workout-cardio" ? "Easy run-walk" : (scene == "workout-hold" ? "Stretch" : "Upper body")
            request(WorkoutActivityAttributes(workoutTitle: title), workoutState(scene, now: now), stale: stale)
        }
    }

    /// Re-post every activity's content with a stale date already passed, so it is drawn as paused.
    private static func markStale() async {
        let past = Date().addingTimeInterval(-1)
        for activity in Activity<WorkoutActivityAttributes>.activities {
            await activity.update(ActivityContent(state: activity.content.state, staleDate: past))
        }
        for activity in Activity<CookingActivityAttributes>.activities {
            await activity.update(ActivityContent(state: activity.content.state, staleDate: past))
        }
        for activity in Activity<WalkActivityAttributes>.activities {
            await activity.update(ActivityContent(state: activity.content.state, staleDate: past))
        }
    }

    /// One request; a refusal is printed, never thrown (the harness is a screenshot aid).
    private static func request<A: ActivityAttributes>(_ attributes: A, _ state: A.ContentState, stale: Date?) {
        do {
            _ = try Activity.request(attributes: attributes, content: ActivityContent(state: state, staleDate: stale))
        } catch {
            print("[live-activity-demo] request refused: \(error)")
        }
    }

    /// The workout scene's snapshot: the approved pages' goblet squat, side plank and run-walk.
    private static func workoutState(_ scene: String, now: Date) -> WorkoutActivityAttributes.ContentState {
        typealias State = WorkoutActivityAttributes.ContentState
        let load = State.Load(weight: 25, suggested: 25, rangeLow: 25, rangeHigh: 30, unitRaw: "lb",
                              lastSets: 3, lastReps: "10", lastWeight: 25, lastUnitRaw: "lb")
        var state = State(exerciseName: "Goblet squat", setNumber: 2, totalSets: 3, reps: "10", phase: .working,
                          restStartedAt: nil, restEndsAt: nil, exerciseIndex: 2, totalExercises: 6, load: load)
        switch scene {
        case "workout-rest":
            state.phase = .resting
            state.setNumber = 3
            state.restStartedAt = now
            state.restEndsAt = now.addingTimeInterval(90)
        case "workout-resume":
            state.phase = .resting
            state.restStartedAt = now.addingTimeInterval(-6)
            state.restEndsAt = now.addingTimeInterval(84)
            state.isPaused = true
            state.pausedSecondsLeft = 84
        case "workout-warmup":
            state.setNumber = 1
            state.warmUpSet = 1
            state.warmUpSets = 3
        case "workout-step":
            state = State(exerciseName: "Brisk walk", setNumber: 1, totalSets: 1, reps: "", phase: .working,
                          restStartedAt: nil, restEndsAt: nil, exerciseIndex: 0, totalExercises: 3)
        case "workout-hold":
            state = State(exerciseName: "Side plank", setNumber: 1, totalSets: 1, reps: "20 s", phase: .working,
                          restStartedAt: nil, restEndsAt: nil, exerciseIndex: 3, totalExercises: 5,
                          holdStartsAt: now.addingTimeInterval(4), holdEndsAt: now.addingTimeInterval(24), sideRaw: "left")
        case "workout-superset", "workout-drop":
            state = supersetState(isDrop: scene == "workout-drop")
        case "workout-cardio":
            state = cardioState(now: now)
        default:
            break
        }
        return state
    }

    /// A superset's first lift with the second one next, or that lift's drop.
    private static func supersetState(isDrop: Bool) -> WorkoutActivityAttributes.ContentState {
        typealias State = WorkoutActivityAttributes.ContentState
        let load = State.Load(weight: isDrop ? 45 : 90, unitRaw: "lb", lastSets: isDrop ? nil : 3, lastReps: isDrop ? nil : "8",
                              lastWeight: isDrop ? nil : 90, lastUnitRaw: isDrop ? nil : "lb")
        return State(exerciseName: "Hip adduction", setNumber: 1, totalSets: 3, reps: "8", phase: .working,
                     restStartedAt: nil, restEndsAt: nil, exerciseIndex: 3, totalExercises: 5, load: load,
                     isDrop: isDrop ? true : nil, isDropToFailure: isDrop ? true : nil, nextName: "Hip abduction", isLastSet: false)
    }

    /// A run-walk's easy round with a live heart rate in range.
    private static func cardioState(now: Date) -> WorkoutActivityAttributes.ContentState {
        typealias State = WorkoutActivityAttributes.ContentState
        return State(exerciseName: "Run", setNumber: 1, totalSets: 1, reps: "", phase: .working,
                     restStartedAt: nil, restEndsAt: nil, exerciseIndex: 1, totalExercises: 3,
                     holdStartsAt: now, holdEndsAt: now.addingTimeInterval(180), paceRaw: "easy", round: 2, rounds: 4,
                     zone: State.Zone(target: 2, bpm: 118, low: 110, high: 125))
    }

    /// A guided workout outdoors (hike Live Activity step 6): `outdoor-run` an easy round with 1.2 mi and 310 ft,
    /// `outdoor-metric` the same in kilometres, `outdoor-first` before a climb, `outdoor-steady` a walk with nothing
    /// counting down, `outdoor-resume` paused by the person, `outdoor-both` beside a cooking step.
    private static func requestOutdoor(_ scene: String, now: Date) {
        typealias State = WorkoutActivityAttributes.ContentState
        var state = cardioState(now: now)
        state.outdoor = State.Outdoor(metres: 1_931, up: 94.5, imperial: scene != "outdoor-metric")
        var title = "Easy run-walk"
        if scene == "outdoor-first" {
            state.outdoor = State.Outdoor(metres: 322, up: nil, imperial: true)
        } else if scene == "outdoor-steady" {
            title = "Hill walk"
            state = State(exerciseName: "Brisk walk", setNumber: 1, totalSets: 1, reps: "", phase: .working,
                          restStartedAt: nil, restEndsAt: nil, exerciseIndex: 1, totalExercises: 3,
                          outdoor: State.Outdoor(metres: 3_862, up: 256, imperial: true))
        } else if scene == "outdoor-resume" {
            state.isPaused = true
            state.pausedSecondsLeft = 84
        }
        request(WorkoutActivityAttributes(workoutTitle: title), state, stale: nil)
        if scene == "outdoor-both" {
            request(CookingActivityAttributes(recipeName: "Chicken rice bowl"), cookingState("cook-step", now: now), stale: nil)
        }
    }

    /// The cooking scene's snapshot: the approved pages' chicken rice bowl.
    private static func cookingState(_ scene: String, now: Date) -> CookingActivityAttributes.ContentState {
        guard scene != "cook-last" else {
            return CookingActivityAttributes.ContentState(
                stepText: "Slice the chicken and pile everything into bowls.", stepNumber: 8, stepCount: 8,
                isLastStep: true, timerStartedAt: nil, timerEndsAt: nil)
        }
        let timed = scene != "cook-notimer"
        return CookingActivityAttributes.ContentState(
            stepText: "Simmer the rice, covered, until the water is gone.", stepNumber: 3, stepCount: 8,
            isLastStep: false, timerStartedAt: timed ? now : nil, timerEndsAt: timed ? now.addingTimeInterval(765) : nil)
    }

    /// The approved hike drawings' hill, one number per column as the app would send them (0 to 255).
    private static let walkHill: [UInt8] = [2, 2, 3, 3, 4, 5, 5, 6, 8, 9, 9, 10, 12, 13, 13, 12, 12, 13, 15, 16, 18, 19, 19, 20,
                                            22, 23, 22, 21, 21, 22, 24, 25, 27, 28, 28, 27, 26, 26, 27, 29, 30, 31]
        .map { UInt8(min(255, $0 * 255 / 31)) }

    /// A walk scene: 2.4 mi with 840 ft up and 120 ft down after 1:12:40 (3.9 km, 256 m and 37 m where the scene
    /// reads kilometres), the first minutes before a climb, or the finished walk's 5.1 mi.
    private static func requestWalk(_ scene: String, now: Date, stale: Date?) {
        typealias State = WalkActivityAttributes.ContentState
        let imperial = scene != "walk-metric"
        let kind: WalkActivityAttributes.Kind = scene == "walk-run" ? .run : .walk
        var started = now.addingTimeInterval(-4_360)
        var state = State(kind: kind, metres: 3_862, up: 256, down: 36.6, profile: walkHill, phase: .walking, ended: nil)
        if scene == "walk-first" {
            started = now.addingTimeInterval(-250)
            state = State(kind: kind, metres: 322, up: nil, down: nil, profile: [], phase: .walking, ended: nil)
        } else if scene == "walk-done" {
            started = now.addingTimeInterval(-9_065)
            state = State(kind: kind, metres: 8_208, up: 451.1, down: 446.5, profile: walkHill + walkHill.reversed().dropFirst(36),
                          phase: .done, ended: now)
        }
        request(WalkActivityAttributes(started: started, imperial: imperial), state, stale: stale)
        if scene == "walk-both" {
            request(WorkoutActivityAttributes(workoutTitle: "Upper body"), workoutState("workout-rest", now: now), stale: nil)
        }
    }
    #else
    /// Release: never.
    static var keepsCannedCards: Bool { false }

    /// Release: no hook, nothing to request.
    static func install() {}
    #endif
}
