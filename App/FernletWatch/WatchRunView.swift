import SwiftUI

/// The pages of a workout, side by side.
enum WatchRunSide: Hashable {
    /// Left of the workout, outdoors alone (watch plan step 10b, pick B).
    case map
    /// The workout itself, shown first.
    case step
    /// The four things needed less often.
    case controls
}

/// The workout being done, with the things needed less often one swipe to the side, and outdoors the map one swipe to the
/// other.
struct WatchRunView: View {
    let run: GuidedWorkoutRunState
    @State private var side = WatchRunSide.step
    /// Where the pages begin: under the name and the clock.
    @State private var top: CGFloat = 0
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        let hasMap = WatchMapRules.hasMapPage(isOutdoors: run.outdoor != nil, access: keeper.locationAccess)
        TabView(selection: $side) {
            if hasMap {
                WatchRunMap(run: run, isInFront: side == .map).modifier(WatchTopLine(top: top)).tag(WatchRunSide.map)
            }
            WatchStepPage(run: run).modifier(WatchTopLine(top: top)).tag(WatchRunSide.step)
            WatchControlsPage(run: run) { side = .step }.modifier(WatchTopLine(top: top)).tag(WatchRunSide.controls)
        }
        .tabViewStyle(.page)
        // Location was turned off with the map in front: its page is gone, and the workout takes its place.
        .onChange(of: hasMap) { if !hasMap, side == .map { side = .step } }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { top = $0 }
        .modifier(WatchTitle(title: Text(verbatim: run.title), color: run.isPaused ? WatchLook.dim : WatchLook.moss))
    }
}

/// Begins a page of the workout at the line the other begins at. watchOS gives the second page less room at its
/// top, which would put its first button under the clock.
struct WatchTopLine: ViewModifier {
    let top: CGFloat
    @State private var own: CGFloat?

    func body(content: Content) -> some View {
        content
            .padding(.top, max(0, top - (own ?? top)))
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { own = $0 }
    }
}

/// Where the run is: a pause, a rest, a countdown or a set. The keeper moves a timed step on when its countdown runs
/// out, with the screen on or off.
struct WatchStepPage: View {
    let run: GuidedWorkoutRunState
    @Environment(WatchRunKeeper.self) private var keeper
    @State private var reach = WatchReachNote.none
    /// The safety or check note read last.
    @State private var noteRead: String?
    /// How long the words stand before the mark takes their place.
    private static let words = Duration.seconds(5)
    /// The set being done. A new one gets a fresh page.
    private var place: [Int] { [run.exerciseIndex, run.currentSet, run.drop == nil ? 0 : 1] }

    var body: some View {
        Group {
            if run.isPaused {
                WatchPausedPage(run: run)
            } else if run.isResting, run.offersEasing {
                WatchEasingPage(run: run).id(place)
            } else if run.isResting {
                WatchRestPage(run: run, reach: reach).id(place)
            } else if let note = run.checkNote, note != noteRead {
                WatchCheckNotePage(run: run) { noteRead = note }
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
    }
}

/// What a test set or a max attempt needs the person to know, on a page of its own before the first such set.
struct WatchCheckNotePage: View {
    let run: GuidedWorkoutRunState
    let read: () -> Void

    var body: some View {
        WatchPage {
            if let exercise = run.currentExercise {
                Text(verbatim: exercise.displayedName).watchHeading()
                WatchWords.cue(exercise.tracking?.calibrationRaw)?.watchLine()
            }
        } buttons: {
            HStack(spacing: 6) {
                WatchPutOffButton(run: run)
                Button("OK", action: read)
                    .buttonStyle(WatchButtonStyle(kind: .main, fills: true))
                    .handGestureShortcut(.primaryAction)
                    .accessibilityIdentifier("watch.run.noteRead")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// "Not now" beside the button of a strength check: it puts the check off. Nothing at any other time.
struct WatchPutOffButton: View {
    let run: GuidedWorkoutRunState
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        if run.canPutOffStrengthCheck {
            Button("Not now") { keeper.tap { $0.putOffStrengthCheck(now: Date()) } }.buttonStyle(WatchButtonStyle(fills: true))
        }
    }
}

/// A set to do, a hold or a cardio part.
struct WatchSetPage: View {
    let run: GuidedWorkoutRunState
    let reach: WatchReachNote
    @Environment(WatchRunKeeper.self) private var keeper
    @State private var editing: WatchNumberKind?

    var body: some View {
        Group {
            if let exercise = run.currentExercise, let count = keeper.tempoCount(for: run) {
                // The tempo's five seconds begin once the switch to this lift is over.
                TimelineView(.everySecond(on: count.startedAt)) { moment in
                    if run.switchEnd(at: moment.date) != nil { page } else { tempoPage(exercise, count) }
                }
            } else {
                page
            }
        }
        .sheet(item: $editing) { WatchNumberView(kind: $0, run: run) }
    }

    private func tempoPage(_ exercise: GuidedWorkoutRunState.Exercise, _ count: WatchTempoCounter.Count) -> some View {
        WatchTempoPage(run: run, exercise: exercise, count: count, reach: reach, editing: $editing)
    }

    private var page: some View {
        // A cardio part's two heart-rate rows give way before anything else gets smaller.
        WatchPage(yielding: run.currentExercise?.segment == nil ? 0 : WatchHeartRateRows.count) {
            if let exercise = run.currentExercise {
                (exercise.segment.map { WatchWords.pace($0.paceRaw) } ?? Text(verbatim: exercise.displayedName)).watchHeading()
                if let window = run.holdWindow {
                    WatchCountdown(window: window)
                    if exercise.segment == nil {
                        WatchHoldLine(window: window, place: WatchWords.place(of: run), reach: reach)
                    } else {
                        WatchRoundLine(run: run, reach: reach)
                        WatchHeartRateRows()
                    }
                } else {
                    if GuidedOutdoorGate.distanceTakesThePaceLine(run), keeper.showsDistance(of: run) {
                        WatchRoundLine(run: run, reach: reach, isCentred: false)
                    } else if let end = run.switchEndsAt, run.drop == nil {
                        WatchSwitchLine(run: run, end: end, reach: reach)
                    } else {
                        WatchStatusLine(line: exercise.sets < 1 ? Text("Take it at your own pace.") : WatchWords.place(of: run), reach: reach)
                    }
                    WatchNumbers(run: run, exercise: exercise, editing: $editing)
                }
            }
        } buttons: {
            if run.currentExercise?.segment != nil {
                if let next = WatchWords.next(after: run) { WatchNextLine(next: next) }
            } else {
                WatchSetButtons(run: run)
            }
        }
    }
}

/// "Done set", with "Not now" beside it on a strength check.
struct WatchSetButtons: View {
    let run: GuidedWorkoutRunState
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        HStack(spacing: 6) {
            WatchPutOffButton(run: run)
            Button { keeper.tap { $0.markSetDone(now: Date()) } } label: { Text(WatchWords.doneSet(run)) }
                .buttonStyle(WatchButtonStyle(kind: .main, fills: true))
                .handGestureShortcut(.primaryAction)
                .accessibilityIdentifier("watch.run.doneSet")
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The heart rate on a cardio part (owner, 2026-12-20, pick C): the reading against the part's aim, then a calm word
/// for where it sits, as on the iPhone's workout card. No colour, so never colour alone; nothing while lifting; gone 20
/// seconds after the last reading, with nothing said. When the page is full the word gives way first, then the
/// reading (``WatchPage``); VoiceOver reads the whole of it as one sentence while the reading shows.
struct WatchHeartRateRows: View {
    /// The rows that may give way: the reading, then the word.
    static let count = WatchSessionRules.heartRateRows
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.watchRowsGivenWay) private var givenWay

    var body: some View {
        if givenWay < Self.count, let at = keeper.latestReadingAt {
            // Looks again once the reading is too old, so the line goes.
            TimelineView(.periodic(from: at, by: WatchHeartRateReading.freshSeconds + 1)) { moment in
                if let line = keeper.heartRateLine(at: moment.date), let bpm = line.bpm, let range = line.range, let band = line.band {
                    rows(bpm: bpm, range: range, word: WatchWords.band(band))
                }
            }
        }
    }

    private func rows(bpm: Int, range: ClosedRange<Int>, word: Text) -> some View {
        VStack(spacing: 0) {
            Text("\(bpm) bpm · aim \(range.lowerBound)–\(range.upperBound)",
                 comment: "Apple Watch, guided cardio: the live heart rate in beats per minute and the target range to aim for, e.g. '118 bpm · aim 110–125'. Gentle: 'aim', never a limit.")
                .watchLine(WatchLook.ink)
                .lineLimit(1)
            if givenWay < 1 { word.watchLine() }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(bpm: bpm, range: range, word: word))
        .accessibilityAddTraits(.updatesFrequently)
    }

    /// The rows as VoiceOver reads them, as one sentence whatever has given way. Nothing to tap.
    private static func spoken(bpm: Int, range: ClosedRange<Int>, word: Text) -> Text {
        Text("Heart rate \(bpm), aiming for \(range.lowerBound) to \(range.upperBound), \(word)",
             comment: "VoiceOver, Apple Watch guided cardio: the live heart rate, the range to aim for and where it sits, e.g. 'Heart rate 118, aiming for 110 to 125, a little high'. The last part is 'in range', 'a little high' or 'a little low'.")
    }
}

/// What follows a cardio part, e.g. "Next Easy pace · 1 min". While the heart rate shows, it keeps to one line, a
/// little smaller, so the reading has room (owner, 2026-12-20, pick A); otherwise it wraps.
struct WatchNextLine: View {
    let next: Text
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.watchRowsGivenWay) private var givenWay

    var body: some View {
        if let at = keeper.latestReadingAt {
            // Looks again when the heart-rate line does, so both change together.
            TimelineView(.periodic(from: at, by: WatchHeartRateReading.freshSeconds + 1)) { moment in
                line(oneLine: WatchSessionRules.nextKeepsToOneLine(
                    showsHeartRate: keeper.heartRateLine(at: moment.date) != nil, rowsGivenWay: givenWay))
            }
        } else {
            line(oneLine: false)
        }
    }

    private func line(oneLine: Bool) -> some View {
        Text("\(Text("Next").font(WatchLook.lineBold).foregroundStyle(WatchLook.ink)) \(next)",
             comment: "Apple Watch workout: what follows a cardio part, e.g. 'Next Easy pace · 1 min'. Both parts arrive translated.")
            .watchLine()
            .lineLimit(oneLine ? 1 : nil)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The line under a name or a time. While the iPhone is out of reach it says so there for a few seconds, then
/// keeps the mark beside the line, so nothing on the page moves.
struct WatchStatusLine: View {
    let line: Text?
    let reach: WatchReachNote
    var isCentred = false
    /// What VoiceOver reads for the line, when it differs from what it shows.
    var spoken: Text?

    var body: some View {
        HStack(spacing: 6) {
            if reach == .words {
                WatchReachTag(note: .words)
            } else {
                (spoken.map { line?.accessibilityLabel($0) } ?? line)?.watchLine().multilineTextAlignment(isCentred ? .center : .leading)
                if reach == .mark { WatchReachTag(note: .mark) }
            }
        }
        .frame(maxWidth: .infinity, alignment: isCentred ? .center : .leading)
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

/// "Get into position" until a hold starts, then "Hold", with the side it is for: "Hold · Left side".
struct WatchHoldLine: View {
    let window: ClosedRange<Date>
    let place: Text?
    let reach: WatchReachNote

    var body: some View {
        TimelineView(.everySecond(on: window.lowerBound)) { moment in
            WatchStatusLine(line: line(moment.date >= window.lowerBound ? Text("Hold") : Text("Get into position")), reach: reach, isCentred: true)
        }
    }

    private func line(_ now: Text) -> Text {
        guard let place else { return now }
        return Text("\(now) · \(place)", comment: "Apple Watch workout, a hold: what to do now, then its side or set, e.g. 'Hold · Left side'. Both arrive translated.")
    }
}

/// "Switch 0:08" on arriving at a superset's next lift, then the set's own line.
struct WatchSwitchLine: View {
    let run: GuidedWorkoutRunState
    let end: Date
    let reach: WatchReachNote

    var body: some View {
        TimelineView(.everySecond(on: end)) { moment in
            WatchStatusLine(line: run.switchSecondsLeft(at: moment.date).map { WatchWords.switching($0) } ?? WatchWords.place(of: run), reach: reach)
        }
    }
}

/// The set's reps and weight, or its drop's. A tap opens the Crown's screen for that number.
struct WatchNumbers: View {
    let run: GuidedWorkoutRunState
    let exercise: GuidedWorkoutRunState.Exercise
    @Binding var editing: WatchNumberKind?

    var body: some View {
        if let tracking = run.currentTracking, let reps = run.repsOfCurrentSet {
            HStack(spacing: 8) {
                tile(.reps, value: reps.formatted(), unit: Text("reps", comment: "Apple Watch workout: the word under the number of reps of a set."))
                if tracking.isLoadable {
                    tile(.weight, value: tracking.selected.map { WatchWords.number($0) } ?? "–",
                         unit: WatchWords.unit(tracking, perHand: exercise.perHand == true))
                }
            }
            .padding(.top, 2)
        }
    }

    private func tile(_ kind: WatchNumberKind, value: String, unit: Text) -> some View {
        Button { editing = kind } label: {
            VStack(spacing: 0) {
                Text(verbatim: value).font(WatchLook.number).foregroundStyle(WatchLook.ink).lineLimit(1).minimumScaleFactor(0.6)
                unit.font(WatchLook.line).foregroundStyle(WatchLook.dim).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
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
        let weight = run.currentTracking.flatMap { WatchNumberDial.weight($0) }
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
            .modifier(WatchCrown(dial: $dial))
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
            guard let exercise = $0.currentExercise, exercise.id == run.currentExercise?.id, $0.currentSet == run.currentSet,
                  $0.isOnDrop == run.isOnDrop else { return }
            switch kind {
            case .reps: $0.setRepsOfCurrentSet(Int(value))
            case .weight where run.isOnDrop: $0.setDropWeight(value, asPicked: true)
            case .weight: $0.selectWeight(value, forExercise: exercise.id, asPicked: true)
            }
        }
        dismiss()
    }
}

/// Turns a dial with the Crown. It sits on the whole page, which stays the same view whatever text size it takes.
struct WatchCrown: ViewModifier {
    @Binding var dial: WatchNumberDial
    @State private var turned = 0.0
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .focused($isFocused)
            .digitalCrownRotation($turned, from: 0, through: Double(dial.stops.count - 1), by: 1, sensitivity: .low,
                                  isContinuous: false, isHapticFeedbackEnabled: true)
            .onChange(of: turned) { dial.move(to: Int(turned.rounded())) }
            .onChange(of: dial.place) { if Int(turned.rounded()) != dial.place { turned = Double(dial.place) } }
            .onAppear {
                turned = Double(dial.place)
                isFocused = true
            }
    }
}

/// The number the Crown is turning, with a line under it.
struct WatchDialView: View {
    @Binding var dial: WatchNumberDial
    var unit: Text?
    let line: Text
    let name: Text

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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(number)
        .accessibilityAdjustableAction { dial.move(to: dial.place + ($0 == .increment ? 1 : -1)) }
    }

    private var number: Text {
        let value = Text(verbatim: WatchWords.number(dial.value))
        guard let unit else { return value }
        return Text("\(value) \(unit)", comment: "Apple Watch workout, spoken: a number and its unit. Both arrive translated.")
    }
}

/// A rest: the time left with 15 seconds either way beside it, then what comes next.
struct WatchRestPage: View {
    let run: GuidedWorkoutRunState
    let reach: WatchReachNote
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        WatchPage {
            HStack(spacing: 4) {
                adjust(-GuidedWorkoutRunState.restAdjustStepSeconds, Text("−15 s"))
                if let start = run.restStartedAt, let end = run.restEndsAt, start <= end { WatchCountdown(window: start...end) }
                adjust(GuidedWorkoutRunState.restAdjustStepSeconds, Text("+15 s"))
            }
            WatchStatusLine(line: run.restedLift?.restIsLearned == true ? Text("Your usual rest") : Text("Rest"), reach: reach, isCentred: true)
        } buttons: {
            if let exercise = run.currentExercise {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: exercise.displayedName).font(WatchLook.lineBold).foregroundStyle(WatchLook.ink).minimumScaleFactor(0.7)
                    WatchWords.place(of: run)?.watchLine()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
            Button { keeper.tap { $0.skipRest(now: Date()) } } label: { WatchRestWords(end: run.restEndsAt) }
                .buttonStyle(WatchButtonStyle(kind: .main))
                .handGestureShortcut(.primaryAction)
                .accessibilityIdentifier("watch.run.skipRest")
        }
    }

    private func adjust(_ seconds: Int, _ label: Text) -> some View {
        Button { keeper.tap { run in if !run.adjustRest(by: seconds, now: Date()) { return } } } label: { label.lineLimit(1) }
            .buttonStyle(WatchButtonStyle())
            .frame(width: 46)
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
            Text("Paused").watchCentredLine()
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

    var body: some View {
        let words = Text("Continuing on Apple Watch", comment: "Apple Watch workout: the iPhone is out of reach, so the watch carries on alone.")
        Group {
            if note == .mark {
                Image(systemName: "iphone.slash").accessibilityLabel(words)
            } else {
                words.lineLimit(1).minimumScaleFactor(0.6)
            }
        }
        .font(WatchLook.tag)
        .foregroundStyle(WatchLook.gold)
        .padding(.horizontal, 6)
        .padding(.vertical, 1.5)
        .background(WatchLook.goldFill, in: .rect(cornerRadius: 7))
    }
}
