//
//  MoveWatchRunCards.swift
//  Fernlet
//
//  Where a workout on the Apple Watch shows on the iPhone (watch plan step 9, F; the screens approved in English on
//  19 December 2026, their Spanish and the out-of-reach line on 20 December): "Running on Apple Watch" in place of
//  "Workout in progress", with "Continue on iPhone" and its question; "On your Apple Watch" / "Sending to your watch…"
//  on today's workout; the day's row for a workout still on the watch; and, after a watch workout, the higher-maximum
//  card at the top of Move (D). The store's side is `FernletStore+WatchOnPhone.swift`.
//

import FernletLook
import SwiftUI
import FernletDomainModel
import FernletUI
import HealthKitGateway

/// The approved words for a workout on the Apple Watch, as the iPhone says them.
enum WatchRunWords {
    static let running: LocalizedStringResource = "Running on Apple Watch"
    static let waiting: LocalizedStringResource = "Waiting for your watch…"
    /// New on 20 December: the card while the watch is out of reach.
    static let outOfReach: LocalizedStringResource = "Out of reach. Your workout carries on there."
    static let continueHere: LocalizedStringResource = "Continue on iPhone"
    static let continueQuestion: LocalizedStringResource = "Continue on iPhone?"
    static let keepOnWatch: LocalizedStringResource = "Keep it on my watch"
    static let notUsed: LocalizedStringResource = "Anything your watch records after this won't be used."
    /// New on 21 December (watch plan step 10, G): the question's last line, only for a run outdoors.
    static let distanceFromHere = LocalizedStringResource(
        "Your distance counts from here.",
        comment: "Continue on iPhone? question, last line, only for a run, walk or ride outdoors: the iPhone measures the distance from now on and the watch's part is not used.")
    static let onYourWatch: LocalizedStringResource = "On your Apple Watch"
    static let sending: LocalizedStringResource = "Sending to your watch…"
    static let onWatch: LocalizedStringResource = "On Apple Watch"

    /// "Goblet squat · set 2 of 3", "Intervals · round 3 of 8", or a cardio part's name alone. Nil off a step.
    static func step(of run: GuidedWorkoutRunState) -> Text? {
        guard let exercise = run.currentExercise else { return nil }
        let name = exercise.displayedName
        if let segment = exercise.segment {
            guard let round = segment.round, let rounds = segment.rounds else { return Text(verbatim: name) }
            return Text("\(name) · round \(round) of \(rounds)",
                        comment: "Move, Running on Apple Watch card: the cardio part under way on the watch, and its round.")
        }
        return Text("\(name) · set \(run.currentSet) of \(run.totalSetsForCurrent)",
                    comment: "Move, Running on Apple Watch card: the exercise under way on the watch, and its set.")
    }

    /// The question's words: where the workout carries on here from, then what happens to what the watch records, and
    /// for a run outdoors that the distance counts from here.
    static func carriesOn(_ run: GuidedWorkoutRunState) -> String {
        let from: String
        if let exercise = run.currentExercise, exercise.segment != nil || exercise.holdSeconds != nil {
            from = String(localized: "Your workout carries on here from \(exercise.displayedName).",
                          comment: "Continue on iPhone? question, on cardio or a timed step. The argument is the step's name.")
        } else {
            from = String(localized: "Your workout carries on here from set \(run.currentSet) of \(run.totalSetsForCurrent).",
                          comment: "Continue on iPhone? question, on a lift: the set the iPhone carries on from.")
        }
        let outdoors = run.outdoor == nil ? "" : " " + AddressedCopy.plain(distanceFromHere)
        return from + " " + AddressedCopy.plain(notUsed) + outdoors
    }

    /// "Started 9:58 on your watch. It'll appear here when your watch reconnects."
    static func started(_ date: Date) -> Text {
        let time = date.formatted(date: .omitted, time: .shortened)
        if showsOneOClock(date, calendar: .current, hourCycle: Locale.current.hourCycle) {
            // Spanish says "a la 1:15", not "a las": the same English, its own key.
            return Text(LocalizedStringResource(
                "move.watchRun.startedAtOne",
                defaultValue: "Started \(time) on your watch. It'll appear here when your watch reconnects.",
                comment: "Move, a day's workouts: a workout still on the Apple Watch, started when the clock shows 1 (1:15). The argument is the time it started."))
        }
        return Text("Started \(time) on your watch. It'll appear here when your watch reconnects.",
                    comment: "Move, a day's workouts: a workout still on the Apple Watch. The argument is the time it started.")
    }

    /// Whether the clock shows the hour as 1 at `date` (1:15, 1:15 p.m.; not 13:15), for "a la 1:15" in Spanish.
    static func showsOneOClock(_ date: Date, calendar: Calendar, hourCycle: Locale.HourCycle) -> Bool {
        let hour = calendar.component(.hour, from: date)
        switch hourCycle {
        case .oneToTwelve, .zeroToEleven: return hour % 12 == 1
        case .zeroToTwentyThree, .oneToTwentyFour: return hour == 1
        @unknown default: return hour == 1
        }
    }
}

/// What the "Running on Apple Watch" card says under its step, worked out from the run itself: the rest's time left,
/// or a cardio part's pace and time left with the watch's heart rate when there is a fresh one. Pure, for a test.
enum WatchRunStatusLine: Equatable {
    /// "Rest 1:24".
    case rest(seconds: Int)
    /// "Hard · 0:38 · heart rate 152", or without the heart rate.
    case cardio(paceRaw: String, seconds: Int, bpm: Int?)

    /// The line for `run` at `now`; nil in a set counted in reps or a timed step that is not cardio. `bpm` is the
    /// watch's heart rate, given only on cardio.
    static func of(_ run: GuidedWorkoutRunState, at now: Date, bpm: Int?) -> WatchRunStatusLine? {
        if run.isResting {
            guard let end = run.restEndsAt else { return nil }
            return .rest(seconds: run.pausedSecondsLeft ?? secondsLeft(now, end))
        }
        guard run.isWorking, let segment = run.currentExercise?.segment, let window = run.holdWindow else { return nil }
        let left = run.pausedSecondsLeft ?? secondsLeft(max(now, window.lowerBound), window.upperBound)
        return .cardio(paceRaw: segment.paceRaw, seconds: left, bpm: run.isPaused ? nil : bpm)
    }

    /// Whether the card shows a heart rate at all: on a cardio part being worked, never in a rest or on a lift.
    static func showsHeartRate(_ run: GuidedWorkoutRunState) -> Bool {
        run.isWorking && !run.isPaused && run.currentExercise?.segment != nil
    }

    private static func secondsLeft(_ now: Date, _ end: Date) -> Int {
        Int(max(0, end.timeIntervalSince(now)).rounded(.up))
    }

    var text: Text {
        switch self {
        case .rest(let seconds):
            return Text("Rest \(GuidedPausedTime.clock(seconds))",
                        comment: "Move, Running on Apple Watch card: the rest's time left on the watch.")
        case .cardio(let paceRaw, let seconds, let bpm):
            let pace = GuidedSegmentWords.paceWord(paceRaw), time = GuidedPausedTime.clock(seconds)
            guard let bpm else { return Text(verbatim: "\(pace) · \(time)") }
            return Text("\(pace) · \(time) · heart rate \(bpm)",
                        comment: "Move, Running on Apple Watch card on cardio: the pace, the time left and the watch's heart rate.")
        }
    }
}

/// The tag fills of the watch's cards, as drawn on 19 December: a light moss for ready, a light gold for waiting.
/// The tag's dark ink stays above 10:1 on both, in both modes.
enum WatchRunTagFill {
    static let ready = Color(.sRGB, red: 0.886, green: 0.925, blue: 0.824, opacity: 1)
    static let waiting = Color(.sRGB, red: 0.969, green: 0.890, blue: 0.675, opacity: 1)
}

/// "Running on Apple Watch": takes the place of "Workout in progress" while the watch carries the run. Tapping its
/// heading opens the workout, where every button asks the watch; "Skip rest" asks it from here. Out of reach, the
/// buttons that ask hide and the card says so. "Continue on iPhone" asks first.
struct RunningOnWatchCard: View {
    let run: GuidedWorkoutRunState
    var store: FernletStore
    /// Opens the runner on this workout.
    var onOpen: () -> Void
    @State private var asksToContinue = false
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let trail = run.trailProgress
        FernletCard {
            VStack(alignment: .leading, spacing: 12) {
                Button(action: onOpen) { heading }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("workout.watch.open")
                if look != nil, trail.count > 0 {
                    MoveTrailStrip(count: trail.count, current: trail.current, currentName: trail.currentName,
                                   marker: .dot, store: nil)
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    live(at: context.date)
                }
                continueButton
            }
        }
        .fernletPrompt(Text(WatchRunWords.continueQuestion), isPresented: $asksToContinue, tone: .ask) {
            FernletPromptButton(Text(WatchRunWords.keepOnWatch), role: .cancel)
            FernletPromptButton(Text(WatchRunWords.continueHere), role: .main, identifier: "workout.watch.continue.confirm") {
                if store.continueWatchRunHere() { onOpen() }
            }
        } message: {
            Text(verbatim: WatchRunWords.carriesOn(run))
        }
        .onAppear { store.watchLink.noteReach() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.watchLink.noteReach() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("workout.watch.running")
    }

    /// The title and the step under way.
    private var heading: some View {
        HStack(alignment: look == nil ? .center : .top, spacing: 12) {
            Group {
                if look != nil {
                    FernletIconTile(size: 44) { WorldSpriteView(sprite: WorldSprites.shoe, scale: 3) }
                } else {
                    Image(systemName: "applewatch")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Color.moss)
                        .frame(width: 30)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(WatchRunWords.running)
                    .font(look == nil ? .fernlet(.headerMedium) : FernletFramedFont.cardTitle)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                WatchRunWords.step(of: run)?
                    .font(look == nil ? .fernlet(.bubble) : FernletFramedFont.body)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    /// What changes by the second: the status line, "Skip rest", the wait for the watch, or the out-of-reach line.
    @ViewBuilder private func live(at now: Date) -> some View {
        let near = store.watchLink.reach == .near
        let waiting = store.watchLink.isAwaitingAnswer(now: now)
        VStack(alignment: .leading, spacing: 10) {
            if !near {
                Text(WatchRunWords.outOfReach)
                    .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                    .accessibilityIdentifier("workout.watch.outOfReach")
            } else {
                if let line = WatchRunStatusLine.of(run, at: now, bpm: heartRate(at: now)) {
                    line.text
                        .font(look == nil ? .fernlet(.label) : FernletFramedFont.body)
                        .foregroundStyle(look?.text ?? Color.bark)
                        .monospacedDigit()
                        .fernletWrappingText()
                }
                if run.isResting {
                    Button { store.guidedSkipRest() } label: { Text("Skip rest").frame(maxWidth: .infinity) }
                        .buttonStyle(ActionPillButtonStyle(.secondary))
                        .disabled(waiting)
                        .accessibilityIdentifier("workout.watch.skipRest")
                }
                if waiting {
                    FernletTag(text: Text(WatchRunWords.waiting), fill: WatchRunTagFill.waiting)
                        .accessibilityIdentifier("workout.watch.waiting")
                }
            }
        }
    }

    /// The watch's heart rate, on cardio only, while fresh.
    private func heartRate(at now: Date) -> Int? {
        guard WatchRunStatusLine.showsHeartRate(run) else { return nil }
        return store.watchHeartRate.freshReading(at: now)?.bpm
    }

    private var continueButton: some View {
        Button { asksToContinue = true } label: {
            Text(WatchRunWords.continueHere)
                .font(look == nil ? .fernlet(.label) : FernletFramedFont.sheetControl)
                .foregroundStyle(look?.link ?? Color.mossInk)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fernletTapTarget()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("workout.watch.continue")
    }
}

/// "On your Apple Watch" / "Sending to your watch…" on today's workout card, while that session is offered to the watch.
struct WatchPlanTag: View {
    let state: WatchPlanState

    var body: some View {
        switch state {
        case .ready:
            FernletTag(text: Text(WatchRunWords.onYourWatch), fill: WatchRunTagFill.ready)
                .accessibilityIdentifier("workout.watch.ready")
        case .sending:
            FernletTag(text: Text(WatchRunWords.sending), fill: WatchRunTagFill.waiting)
                .accessibilityIdentifier("workout.watch.sending")
        }
    }
}

/// A day's row for a workout still on the watch: its name, "On Apple Watch", and when it started. Only for a workout
/// this iPhone heard start, while the watch is out of reach; the logged row takes its place when the watch is back.
struct WatchWorkoutWaitingRow: View {
    let run: GuidedWorkoutRunState
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AdaptiveStack(spacing: 8, horizontalAlignment: .leading, verticalAlignment: .top) {
                Text(verbatim: WorkoutSessionNames.drawn(run.title))
                    .font(look == nil ? .fernlet(.headerMedium) : .custom(FernletFontName.frauncesSemiBold, size: 20, relativeTo: .title3))
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                Spacer(minLength: 0)
                FernletTag(text: Text(WatchRunWords.onWatch), fill: WatchRunTagFill.waiting)
            }
            if let started = run.startedAt {
                WatchRunWords.started(started)
                    .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.body)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("workout.watch.waitingRow")
    }
}

/// Move's look for a higher maximum after a watch workout (watch plan step 9, D): it runs when a workout from the
/// watch was logged and Move is on screen with the app in front, so the raise comes together with the card.
struct MoveWatchMaxHeartRateCheck: ViewModifier {
    var store: FernletStore
    @Environment(\.scenePhase) private var scenePhase

    /// What the look waits on.
    private struct Trigger: Equatable {
        var run: UUID?
        var active: Bool
    }

    func body(content: Content) -> some View {
        content.task(id: Trigger(run: store.watchRunForMaxCheck?.sessionID, active: scenePhase == .active)) {
            guard scenePhase == .active, store.watchRunForMaxCheck != nil else { return }
            store.noteMaxHeartRateAfterWatchRun()
        }
    }
}
