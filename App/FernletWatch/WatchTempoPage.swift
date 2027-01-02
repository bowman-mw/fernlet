import FernletDomainCore
import FernletDomainWords
import SwiftUI

/// A set of a lift with a tempo (roadmap N15, the owner's picks of 2026-12-22): five seconds to get into position, then the
/// part of the rep in one large word with the seconds left of it, and a dot for each second of the rep. The lift's name
/// gives way first. A tap on the large word begins the five seconds again.
struct WatchTempoPage: View {
    let run: GuidedWorkoutRunState
    let exercise: GuidedWorkoutRunState.Exercise
    let count: WatchTempoCounter.Count
    let reach: WatchReachNote
    @Binding var editing: WatchNumberKind?
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        TimelineView(.everySecond(on: count.startedAt)) { look in
            let moment = count.moment(at: look.date)
            WatchPage(yielding: 1) {
                switch moment {
                case .ready(let left): ready(left)
                case .counting(let now): counting(now)
                }
            } buttons: {
                if case .counting(let now) = moment {
                    WatchTempoNumbers(run: run, exercise: exercise, rep: count.clock.repText(now.rep), editing: $editing)
                }
                WatchSetButtons(run: run)
            }
        }
    }

    @ViewBuilder private func ready(_ left: Int) -> some View {
        Text(verbatim: exercise.displayedName).watchHeading()
        again {
            Text(verbatim: left.formatted()).font(WatchLook.count).foregroundStyle(WatchLook.ink).lineLimit(1).minimumScaleFactor(0.5)
                .modifier(WatchTightNumerals())
        }
        .accessibilityLabel(Text(verbatim: spokenTempo))
        WatchStatusLine(line: Text("Get into position"), reach: reach, isCentred: true)
        WatchGivesWay { WatchWords.place(of: run)?.watchCentredLine() }
    }

    @ViewBuilder private func counting(_ now: LiftTempoClock.Count) -> some View {
        if reach == .words {
            WatchReachTag(note: .words)
        } else {
            WatchGivesWay {
                // On one line, a little smaller when it's long, and left out before it would be cut.
                ViewThatFits(in: .horizontal) {
                    name(size: 19)
                    name(size: 16)
                    name(size: 13.5)
                    name(size: 12)
                    // Never `EmptyView`: it is no choice at all, and the last name would then be drawn too wide.
                    if reach == .mark { WatchReachTag(note: .mark) } else { Color.clear.frame(width: 0, height: 0) }
                }
            }
        }
        Spacer(minLength: 0)
        again {
            VStack(spacing: 5) {
                WatchTempoWord(now: now)
                WatchTempoDots(clock: count.clock, second: now.second)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: count.clock.repText(now.rep)))
        .accessibilityValue(Text(verbatim: spokenTempo))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { keeper.restartTempo() }
        .accessibilityIdentifier("watch.tempo.word")
    }

    private func name(size: CGFloat) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: exercise.displayedName).watchHeading(size: size).lineLimit(1).fixedSize()
            if reach == .mark { WatchReachTag(note: .mark) }
        }
    }

    private var spokenTempo: String { count.tempo.spokenText(style: count.style) }

    /// What a tap begins the five seconds again on.
    private func again(@ViewBuilder _ label: () -> some View) -> some View {
        Button { keeper.restartTempo() } label: { label().frame(maxWidth: .infinity).contentShape(.rect) }
            .buttonStyle(.plain)
    }
}

/// A row of a ``WatchPage`` that goes before the letters get smaller.
struct WatchGivesWay<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.watchRowsGivenWay) private var givenWay

    var body: some View {
        if givenWay < 1 { content }
    }
}

/// "Down 3": the part of the rep, and the seconds left of one that lasts longer than a second.
struct WatchTempoWord: View {
    let now: LiftTempoClock.Count

    var body: some View {
        // The number's height is kept without one, so nothing on the page moves.
        ZStack(alignment: Alignment(horizontal: .center, vertical: .firstTextBaseline)) {
            Text(verbatim: "0").font(WatchLook.tempoSeconds).hidden()
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text(verbatim: now.word.text).font(WatchLook.tempoWord).foregroundStyle(WatchLook.ink)
                if let left = now.secondsLeft {
                    Text(verbatim: left.formatted()).font(WatchLook.tempoSeconds).foregroundStyle(WatchLook.moss)
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .modifier(WatchTightNumerals())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Gives back the empty room the large face keeps over its capitals and under its descenders, so the rows around it fit.
struct WatchTightNumerals: ViewModifier {
    @ScaledMetric(relativeTo: .largeTitle) private var above = 9.0
    @ScaledMetric(relativeTo: .largeTitle) private var below = 3.0

    func body(content: Content) -> some View { content.padding(.top, -above).padding(.bottom, -below) }
}

/// A dot for each second of the rep, in groups by its parts, filled up to the one being done.
struct WatchTempoDots: View {
    let clock: LiftTempoClock
    let second: Int
    private static let size = 9.0, gap = 4.0, partGap = 9.0

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(1)
            row(0.8)
            row(0.6)
            row(0.35)
        }
    }

    private func row(_ scale: Double) -> some View {
        HStack(spacing: Self.partGap * scale) {
            ForEach(Array(firsts.enumerated()), id: \.offset) { place, first in
                HStack(spacing: Self.gap * scale) {
                    ForEach(0..<clock.phases[place].seconds, id: \.self) { dot(first + $0, size: Self.size * scale) }
                }
            }
        }
        .frame(height: Self.size)
    }

    /// The second each part begins at.
    private var firsts: [Int] {
        clock.phases.indices.map { clock.phases[..<$0].reduce(0) { $0 + $1.seconds } }
    }

    private func dot(_ place: Int, size: Double) -> some View {
        Circle()
            .fill(place <= second ? WatchLook.moss : .clear)
            .strokeBorder(place <= second ? WatchLook.moss : WatchLook.still, lineWidth: 1.5)
            .frame(width: size, height: size)
    }
}

/// The rep the count is in, and the weight, as two slim buttons that open the Crown's screens for the set's reps and weight.
struct WatchTempoNumbers: View {
    let run: GuidedWorkoutRunState
    let exercise: GuidedWorkoutRunState.Exercise
    let rep: String
    @Binding var editing: WatchNumberKind?

    var body: some View {
        if let tracking = exercise.tracking, let reps = run.repsOfCurrentSet {
            HStack(spacing: 7) {
                button(.reps, Text(verbatim: rep), value: Text("\(reps) reps"))
                if tracking.isLoadable {
                    let weight = weight(tracking, perHand: exercise.perHand == true)
                    // "Each" goes before it would be cut; the Crown's screen and VoiceOver keep it.
                    button(.weight, weight, short: self.weight(tracking, perHand: false), value: weight)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(verbatim: rep).watchCentredLine()
        }
    }

    private func weight(_ tracking: GuidedWorkoutRunState.Tracking, perHand: Bool) -> Text {
        let number = Text(verbatim: tracking.selected.map { WatchWords.number($0) } ?? "–")
        return Text("\(number) \(WatchWords.unit(tracking, perHand: perHand))",
                    comment: "Apple Watch workout, spoken: a number and its unit. Both arrive translated.")
    }

    private func button(_ kind: WatchNumberKind, _ label: Text, short: Text? = nil, value: Text) -> some View {
        Button { editing = kind } label: {
            Group {
                if let short {
                    ViewThatFits(in: .horizontal) {
                        label.font(WatchLook.lineBold)
                        label.font(WatchLook.lineBoldSmall)
                        short.font(WatchLook.lineBold).minimumScaleFactor(0.6)
                    }
                } else {
                    // Shrinks by as little as it needs, so the letters don't change size from rep to rep.
                    label.font(WatchLook.lineBold).minimumScaleFactor(0.6)
                }
            }
            .foregroundStyle(WatchLook.ink).lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 5)
                .padding(.horizontal, 3)
                .background(WatchLook.card, in: .rect(cornerRadius: 11))
                .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(WatchLook.cardLine, lineWidth: 1.5) }
                .contentShape(.rect(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kind.name)
        .accessibilityValue(value)
        .accessibilityIdentifier("watch.run.\(kind.rawValue)")
    }
}
