import SwiftUI

/// The workout being done, and one swipe to the side the four things needed less often.
struct WatchRunView: View {
    let run: GuidedWorkoutRunState
    @State private var side = false
    /// The room the two page dots take at the bottom.
    private static let dots = 10.0

    var body: some View {
        TabView(selection: $side) {
            WatchStepPage(run: run).safeAreaPadding(.bottom, Self.dots).tag(false)
            WatchControlsPage(run: run) { side = false }.safeAreaPadding(.bottom, Self.dots).tag(true)
        }
        .tabViewStyle(.page)
        .modifier(WatchTitle(title: Text(verbatim: run.title), color: run.isPaused ? WatchLook.dim : WatchLook.moss))
    }
}

/// Where the run is: a pause, a rest, a countdown or a set. It moves a timed step on when its countdown runs out.
struct WatchStepPage: View {
    let run: GuidedWorkoutRunState
    @Environment(WatchRunKeeper.self) private var keeper
    @State private var reach = WatchReachNote.none
    /// How long the words stand before the mark takes their place.
    private static let words = Duration.seconds(5)
    /// The set being done. A new one gets a fresh page, which starts at its top however far the last was scrolled.
    private var place: [Int] { [run.exerciseIndex, run.currentSet] }

    var body: some View {
        Group {
            if run.isPaused {
                WatchPausedPage(run: run)
            } else if run.isResting {
                WatchRestPage(run: run, reach: reach).id(place)
            } else {
                WatchSetPage(run: run, reach: reach).id(place)
            }
        }
        .task(id: keeper.isPhoneInReach) {
            reach = keeper.isPhoneInReach ? .none : .words
            guard reach == .words else { return }
            do { try await Task.sleep(for: Self.words) } catch { return }
            reach = .mark
        }
        .task(id: run.isPaused ? nil : run.holdWindow?.upperBound) {
            guard !run.isPaused, let end = run.holdWindow?.upperBound, await Self.wait(until: end) else { return }
            keeper.holdEnded(at: end, now: Date())
        }
        .task(id: run.isPaused ? nil : run.restEndsAt) {
            guard !run.isPaused, let end = run.restEndsAt, end > Date(), await Self.wait(until: end) else { return }
            keeper.restEnded(at: end)
        }
    }

    /// Waits for `end`. False when the step changed first.
    private static func wait(until end: Date) async -> Bool {
        do {
            try await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            return true
        } catch {
            return false
        }
    }
}

/// A set to do, a hold or a cardio part.
struct WatchSetPage: View {
    let run: GuidedWorkoutRunState
    let reach: WatchReachNote
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        WatchPage {
            if reach == .words { WatchReachTag(note: .words) }
            if let exercise = run.currentExercise {
                HStack(alignment: .top, spacing: 4) {
                    (exercise.segment.map { WatchWords.pace($0.paceRaw) } ?? Text(verbatim: exercise.displayedName)).watchHeading()
                    Spacer(minLength: 0)
                    if reach == .mark { WatchReachTag(note: .mark) }
                }
                if let window = run.holdWindow {
                    WatchCountdown(window: window)
                    if exercise.segment == nil { WatchHoldLine(window: window) }
                    WatchWords.place(of: run)?.watchLine().frame(maxWidth: .infinity)
                } else {
                    WatchWords.place(of: run)?.watchLine()
                    if exercise.sets < 1 { Text("Take it at your own pace.").watchLine() }
                    WatchWords.cue(exercise.tracking?.calibrationRaw)?.watchLine()
                    WatchNumbers(run: run, exercise: exercise)
                }
            }
        } buttons: {
            if run.canPutOffStrengthCheck {
                Button("Not now") { keeper.tap { $0.putOffStrengthCheck(now: Date()) } }.buttonStyle(WatchButtonStyle())
            }
            if run.currentExercise?.segment != nil {
                if let next = WatchWords.next(after: run) {
                    Text("\(Text("Next").font(WatchLook.lineBold).foregroundStyle(WatchLook.ink)) \(next)",
                         comment: "Apple Watch workout: what follows a cardio part, e.g. 'Next Easy pace · 1 min'. Both parts arrive translated.")
                        .watchLine()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Button { keeper.tap { $0.markSetDone(now: Date()) } } label: { Text(WatchWords.doneSet(run)) }
                    .buttonStyle(WatchButtonStyle(kind: .main))
                    .handGestureShortcut(.primaryAction)
                    .accessibilityIdentifier("watch.run.doneSet")
            }
        }
    }
}

/// The time left, in large numbers. A fixed window, so it stops at 0:00 however long the person takes.
struct WatchCountdown: View {
    let window: ClosedRange<Date>

    var body: some View {
        Text(timerInterval: window, countsDown: true)
            .font(WatchLook.count)
            .foregroundStyle(WatchLook.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

extension TimelineSchedule where Self == PeriodicTimelineSchedule {
    /// Looks every second, with one of the looks at `moment` itself. A list of dates will not do: it begins at its
    /// first date, come or not, and passes over one already gone.
    static func everySecond(on moment: Date) -> Self { .periodic(from: moment.addingTimeInterval(-86_400), by: 1) }
}

/// "Get into position" until a hold starts, then "Hold".
struct WatchHoldLine: View {
    let window: ClosedRange<Date>

    var body: some View {
        TimelineView(.everySecond(on: window.lowerBound)) { moment in
            (moment.date >= window.lowerBound ? Text("Hold") : Text("Get into position")).watchLine().frame(maxWidth: .infinity)
        }
    }
}

/// The set's reps and weight. A tap opens the Crown's screen for that number.
struct WatchNumbers: View {
    let run: GuidedWorkoutRunState
    let exercise: GuidedWorkoutRunState.Exercise
    @State private var editing: WatchNumberKind?
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        if let tracking = exercise.tracking, let reps = run.repsOfCurrentSet {
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                tile(.reps, value: reps.formatted(), unit: Text("reps", comment: "Apple Watch workout: the word under the number of reps of a set."))
                if tracking.isLoadable {
                    tile(.weight, value: tracking.selected.map { WatchWords.number($0) } ?? "–",
                         unit: WatchWords.unit(tracking, perHand: exercise.perHand == true))
                }
            }
            .padding(.top, 3)
            .sheet(item: $editing) { WatchNumberView(kind: $0, run: run) }
        }
    }

    private func tile(_ kind: WatchNumberKind, value: String, unit: Text) -> some View {
        Button { editing = kind } label: {
            VStack(spacing: 0) {
                Text(verbatim: value).font(WatchLook.number).foregroundStyle(WatchLook.ink).lineLimit(1).minimumScaleFactor(0.6)
                unit.font(WatchLook.line).foregroundStyle(WatchLook.dim).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(WatchLook.card, in: .rect(cornerRadius: 11))
            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(WatchLook.cardLine, lineWidth: 1.5) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kind.name)
        .accessibilityValue(Text("\(Text(verbatim: value)) \(unit)", comment: "Apple Watch workout, spoken: a number and its unit. Both arrive translated."))
        .accessibilityIdentifier("watch.run.\(kind.rawValue)")
    }
}

/// Which number the Crown is changing.
enum WatchNumberKind: String, Identifiable {
    case reps, weight
    var id: String { rawValue }
    var name: Text { self == .reps ? Text("Reps") : Text("Weight") }
}

/// One number, turned with the Crown. Nothing changes until "Done".
struct WatchNumberView: View {
    let kind: WatchNumberKind
    let run: GuidedWorkoutRunState
    @State private var dial: WatchNumberDial
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.dismiss) private var dismiss

    init(kind: WatchNumberKind, run: GuidedWorkoutRunState) {
        self.kind = kind
        self.run = run
        let weight = run.currentExercise?.tracking.flatMap { WatchNumberDial.weight($0) }
        _dial = State(initialValue: kind == .weight ? weight ?? .reps(0) : .reps(run.repsOfCurrentSet ?? 0))
    }

    var body: some View {
        NavigationStack {
            WatchPage {
                kind.name.watchHeading()
                WatchDialView(dial: $dial, unit: unit, line: Text("Turn the Crown", comment: "Apple Watch workout: under a number that the Digital Crown changes."),
                              name: kind.name)
            } buttons: {
                Button("Done", action: keep).buttonStyle(WatchButtonStyle(kind: .main)).accessibilityIdentifier("watch.number.done")
            }
            .modifier(WatchTitle(title: Text(verbatim: run.title), isOpened: true))
        }
    }

    private var unit: Text? {
        guard kind == .weight, let exercise = run.currentExercise, let tracking = exercise.tracking else { return nil }
        return WatchWords.unit(tracking, perHand: exercise.perHand == true)
    }

    private func keep() {
        let value = dial.value
        keeper.tap {
            // The iPhone may have moved the run on meanwhile: the number belongs to the set it was opened on.
            guard let exercise = $0.currentExercise, exercise.id == run.currentExercise?.id, $0.currentSet == run.currentSet else { return }
            switch kind {
            case .reps: $0.setRepsOfCurrentSet(Int(value))
            case .weight: $0.selectWeight(value, forExercise: exercise.id, asPicked: true)
            }
        }
        dismiss()
    }
}

/// A number the Crown turns, with a line under it.
struct WatchDialView: View {
    @Binding var dial: WatchNumberDial
    var unit: Text?
    let line: Text
    let name: Text
    @State private var turned = 0.0
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 2) {
            number
                .font(WatchLook.dial)
                .foregroundStyle(WatchLook.moss)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            line.watchLine().multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .focusable()
        .focused($isFocused)
        .digitalCrownRotation($turned, from: 0, through: Double(dial.stops.count - 1), by: 1, sensitivity: .low,
                              isContinuous: false, isHapticFeedbackEnabled: true)
        .onChange(of: turned) { dial.move(to: Int(turned.rounded())) }
        .onAppear {
            turned = Double(dial.place)
            isFocused = true
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(number)
        .accessibilityAdjustableAction { turned = min(max(0, turned + ($0 == .increment ? 1 : -1)), Double(dial.stops.count - 1)) }
    }

    private var number: Text {
        let value = Text(verbatim: WatchWords.number(dial.value))
        guard let unit else { return value }
        return Text("\(value) \(unit)", comment: "Apple Watch workout, spoken: a number and its unit. Both arrive translated.")
    }
}

/// A rest: the time left, what comes next, and 15 seconds either way.
struct WatchRestPage: View {
    let run: GuidedWorkoutRunState
    let reach: WatchReachNote
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        WatchPage {
            if reach == .words { WatchReachTag(note: .words) }
            if let start = run.restStartedAt, let end = run.restEndsAt, start <= end {
                WatchCountdown(window: start...end)
                    .overlay(alignment: .topTrailing) { if reach == .mark { WatchReachTag(note: .mark) } }
            }
            (run.currentExercise?.restIsLearned == true ? Text("Your usual rest") : Text("Rest")).watchLine().frame(maxWidth: .infinity)
        } buttons: {
            if let exercise = run.currentExercise {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: exercise.displayedName).font(WatchLook.lineBold).foregroundStyle(WatchLook.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    WatchWords.place(of: run)?.watchLine()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
            HStack(spacing: 6) {
                adjust(-GuidedWorkoutRunState.restAdjustStepSeconds, Text("−15 s"))
                adjust(GuidedWorkoutRunState.restAdjustStepSeconds, Text("+15 s"))
            }
            Button { keeper.tap { $0.skipRest(now: Date()) } } label: { WatchRestWords(end: run.restEndsAt) }
                .buttonStyle(WatchButtonStyle(kind: .main))
                .handGestureShortcut(.primaryAction)
                .accessibilityIdentifier("watch.run.skipRest")
        }
    }

    private func adjust(_ seconds: Int, _ label: Text) -> some View {
        Button { keeper.tap { run in if !run.adjustRest(by: seconds, now: Date()) { return } } } label: { label.lineLimit(1).minimumScaleFactor(0.6) }
            .buttonStyle(WatchButtonStyle())
    }
}

/// "Skip rest" while the time runs, "Start next set" once it is over, as on the iPhone.
struct WatchRestWords: View {
    let end: Date?

    var body: some View {
        if let end {
            TimelineView(.everySecond(on: end)) { moment in
                if moment.date >= end { Text("Start next set") } else { Text("Skip rest") }
            }
        } else {
            Text("Skip rest")
        }
    }
}

/// The run stands still: the time it stands at, in grey.
struct WatchPausedPage: View {
    let run: GuidedWorkoutRunState
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        WatchPage {
            if let left = run.pausedSecondsLeft {
                Text(verbatim: GuidedPausedTime.clock(left))
                    .font(WatchLook.count).foregroundStyle(WatchLook.still).lineLimit(1).minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity)
            } else if let exercise = run.currentExercise {
                Text(verbatim: exercise.displayedName).watchHeading()
            }
            Text("Paused").watchLine().frame(maxWidth: .infinity)
        } buttons: {
            Button("Resume") { keeper.tap { $0.resume(now: Date()) } }
                .buttonStyle(WatchButtonStyle(kind: .main))
                .handGestureShortcut(.primaryAction)
                .accessibilityIdentifier("watch.run.resume")
        }
    }
}

/// What the page says about an iPhone out of reach: nothing, the words for a few seconds, then a mark.
enum WatchReachNote { case none, words, mark }

/// "Continuing on Apple Watch", or the mark that stands for it.
struct WatchReachTag: View {
    let note: WatchReachNote
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let words = Text("Continuing on Apple Watch", comment: "Apple Watch workout: the iPhone is out of reach, so the watch carries on alone.")
        Group {
            if note == .mark {
                Image(systemName: "iphone.slash").accessibilityLabel(words)
            } else {
                words.lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(WatchLook.tag)
        .foregroundStyle(WatchLook.gold)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(WatchLook.goldFill, in: .rect(cornerRadius: 7))
    }
}
