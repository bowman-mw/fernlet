import SwiftUI

/// Slow breathing (watch plan step 11, pick I): choose, Begin, breathe with the circle or with closed eyes by the taps, and
/// a closing line. The patterns, their taps and their words are the iPhone's (``BreathingPreset``); ``WatchBreather`` leads.
struct WatchSlowBreathingPage: View {
    let close: () -> Void
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.scenePhase) private var scenePhase
    @State private var breather = WatchBreather(awake: WatchMindfulSession())

    var body: some View {
        Group {
            switch breather.stage {
            case .setup: WatchBreathingSetup(chosen: keeper.everyday.kept.pattern, minutes: keeper.everyday.kept.minutes, begin: begin)
            case .running(let clock): WatchBreathingPacer(clock: clock) { breather.end() }
            case .finished(let minutes): WatchBreathingDone(minutes: minutes, close: close)
            }
        }
        // The arrow is there before a session alone: End is the way out of one, and Done the way on.
        .modifier(WatchTitle(title: Text("Slow breathing"), back: breather.stage == .setup ? close : nil))
        .onAppear {
            breather.onTap = { [keeper] in keeper.tapWrist(done: $0 == .done) }
            // The one place a session is told of: led to its end, and no other.
            breather.onFinish = { [keeper] clock, end in
                keeper.everyday.breathed(clock.pattern, minutes: clock.minutes, endedAt: end)
                WatchAnnouncer.say(BreathingCopy.allDone)
            }
        }
        // Leaving the app or the page abandons the session. Putting the wrist down does not.
        .onChange(of: scenePhase) { if scenePhase == .background { breather.wentOffScreen() } }
        .onDisappear { breather.end() }
    }

    private func begin(_ pattern: WatchBreath.Pattern, minutes: Int) {
        keeper.everyday.choseBreathing(pattern, minutes: minutes)
        breather.begin(pattern, minutes: minutes)
    }
}

/// The pattern, its rhythm and the length. It opens on what was last used on this watch.
struct WatchBreathingSetup: View {
    @State var chosen: WatchBreath.Pattern
    @State var minutes: Int
    let begin: (WatchBreath.Pattern, Int) -> Void

    var body: some View {
        WatchPage {
            HStack(spacing: 6) {
                ForEach(WatchBreath.Pattern.allCases, id: \.self) { pattern in
                    Button { chosen = pattern } label: { Text(pattern.preset.name).lineLimit(1) }
                        .buttonStyle(WatchChoiceStyle(isChosen: pattern == chosen))
                        .accessibilityIdentifier("watch.breathing.\(pattern.rawValue)")
                }
            }
            Text(chosen.preset.caption).font(WatchLook.small).foregroundStyle(WatchLook.dim)
                .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
            HStack(spacing: 6) {
                ForEach(Array(WatchBreath.lengths), id: \.self) { length in
                    Button { minutes = length } label: { self.length(length).lineLimit(1) }
                        .buttonStyle(WatchChoiceStyle(isChosen: length == minutes))
                        .accessibilityLabel(Text("\(length) min"))
                        .accessibilityIdentifier("watch.breathing.minutes.\(length)")
                }
            }
        } buttons: {
            Button("Begin") { begin(chosen, minutes) }
                .buttonStyle(WatchButtonStyle(kind: .main))
                .handGestureShortcut(.primaryAction)
                .accessibilityIdentifier("watch.breathing.begin")
        }
    }

    /// "1 min", then "2" and "3" alone, which the first explains.
    private func length(_ minutes: Int) -> Text {
        minutes == WatchBreath.lengths.lowerBound ? Text("\(minutes) min") : Text(minutes, format: .number)
    }
}

/// One of a few: the chosen one gold.
struct WatchChoiceStyle: ButtonStyle {
    let isChosen: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(WatchLook.lineBold)
            .minimumScaleFactor(0.6)
            .foregroundStyle(WatchLook.ink)
            .frame(maxWidth: .infinity, minHeight: 24)
            .padding(.vertical, 6)
            .padding(.horizontal, 7)
            .background(isChosen ? WatchLook.goldFill : WatchLook.card, in: .rect(cornerRadius: 11))
            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(isChosen ? WatchLook.gold : WatchLook.cardLine, lineWidth: 1.5) }
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.rect(cornerRadius: 11))
            .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// The circle, the part of the breath and the seconds left of it.
struct WatchBreathingPacer: View {
    let clock: WatchBreathingClock
    let end: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// VoiceOver speaks a changed value only of the element it stands on, so it is put on the circle as a session begins.
    @AccessibilityFocusState private var isHeard: Bool
    private static let bottom = 18.0

    var body: some View {
        VStack(spacing: 6) {
            // Drawn anew each second from the start alone, so it is right whenever watchOS draws it.
            TimelineView(.everySecond(on: clock.startedAt)) { look in
                let moment = clock.moment(at: look.date)
                WatchBreathingCircle(moment: moment, isStill: reduceMotion, showsCount: look.cadence <= .seconds)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(BreathingCopy.pacerLabel))
                    .accessibilityValue(Text(moment.phase.label))
                    .accessibilityAddTraits(.updatesFrequently)
                    .accessibilityFocused($isHeard)
                    .accessibilityIdentifier("watch.breathing.pacer")
            }
            Button("End", action: end)
                .buttonStyle(WatchButtonStyle())
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityIdentifier("watch.breathing.end")
        }
        .padding(.horizontal, 4)
        .padding(.bottom, Self.bottom)
        .ignoresSafeArea(.container, edges: .bottom)
        .onAppear { isHeard = true }
    }
}

/// The circle at one moment: it grows over a breath in, rests while the breath is held, and shrinks over a breath out. With
/// Reduce Motion it stays as it is and the words change alone.
struct WatchBreathingCircle: View {
    let moment: WatchBreathingClock.Moment
    let isStill: Bool
    let showsCount: Bool
    /// How it is drawn first, so the first breath in grows out of something.
    @State private var scale = Self.least
    /// The smallest, as a share of the room: the words fit in it too.
    private static let least = 0.72

    var body: some View {
        GeometryReader { room in
            let side = min(room.size.width, room.size.height)
            ZStack {
                Circle().fill(WatchBreathingCircle.fill)
                    .overlay { Circle().strokeBorder(WatchLook.moss, lineWidth: 3) }
                    .frame(width: side * (isStill ? 1 : scale), height: side * (isStill ? 1 : scale))
                words.frame(width: side * Self.least * 0.78, height: side * Self.least * 0.8)
            }
            .frame(width: room.size.width, height: room.size.height)
        }
        .onChange(of: moment.step, initial: true) {
            guard !isStill else { return }
            withAnimation(.easeInOut(duration: Double(moment.secondsLeft))) { scale = Self.shown(moment.phase.targetScale) }
        }
    }

    private var words: some View {
        VStack(spacing: 0) {
            Text(moment.phase.label).font(WatchLook.breath).minimumScaleFactor(0.6)
            if showsCount { Text(moment.secondsLeft, format: .number).font(WatchLook.number).monospacedDigit().minimumScaleFactor(0.6) }
        }
        .lineLimit(1)
        .foregroundStyle(WatchLook.ink)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private static let fill = Color(red: 0.184, green: 0.290, blue: 0.157)

    /// The iPhone's scale of the breath, from its smallest (0.55) to 1, on this circle.
    private static func shown(_ target: Double) -> Double {
        let smallest = 0.55
        return least + (target - smallest) / (1 - smallest) * (1 - least)
    }
}

/// "All done" and the iPhone's closing line for the length.
struct WatchBreathingDone: View {
    let minutes: Int
    let close: () -> Void

    var body: some View {
        WatchPage {
            Text(BreathingCopy.allDone).watchHeading().padding(.top, 14)
            Text(BreathingCopy.finished(minutes: minutes)).watchLine()
        } buttons: {
            Button("Done", action: close)
                .buttonStyle(WatchButtonStyle(kind: .main))
                .handGestureShortcut(.primaryAction)
                .accessibilityIdentifier("watch.breathing.done")
        }
    }
}
