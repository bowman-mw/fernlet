import SwiftUI
import FernletUI

// The guided runner's trail (the Move trail review, "Fernlet Move Trail", approved 2026-12-02, section
// B): the strip pinned under the session's name while a run is going, the Ready screen's plan as the
// standing trail, and the finished screen's "Your trail" card. World build only: `GuidedWorkoutSheet`
// draws none of these without the framed look. The trail itself is ``MoveTrailStrip`` and
// ``MoveTrailStack``; where a run is on it is ``MoveTrailProgress``.

/// The runner's pinned trail strip: ``MoveTrailStrip`` for the run, under the header and above the
/// scrolling content, while the run is working, resting, or finished naturally. Nothing on the Ready
/// screen (no run), after an abandon, or without the framed look.
///
/// One view behind one condition, so the strip keeps its identity from the first set to the flag:
/// that is what lets Sprout hop when the run's stop changes, and close its eyes for a rest without
/// starting again. The same 42 pt in every phase; it never scrolls with the content. VoiceOver reads
/// it as the strip's one element ("Trail"), with no action of its own.
struct GuidedRunTrailStrip: View {
    /// The sheet's run; nil on the Ready screen.
    let run: GuidedWorkoutRunState?
    /// Where Sprout's look is read.
    var store: FernletStore
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if look != nil, let run, run.isWorking || run.isResting || run.isFinishedNaturally {
            let trail = run.trailProgress
            MoveTrailStrip(count: trail.count, current: trail.current, currentName: trail.currentName,
                           resting: run.isResting, store: store)
                // The header's own side padding, so the first stop sits under the session's name.
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
        }
    }
}

/// A trail row's words in the runner: one line of text (it wraps), and a quiet second line for a
/// one-sided step ("Left side"). VoiceOver reads the two as one element.
struct GuidedTrailRowText: View {
    /// The row's words.
    let text: Text
    /// "Left side" / "Right side" under them, for a one-sided step.
    var side: Text?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            text
                .font(look == nil ? .fernlet(.body) : FernletFramedFont.rowTitle)
                .foregroundStyle(look?.text ?? Color.bark)
                .fernletWrappingText()
            if let side {
                side
                    .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.rowDetail)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
            }
        }
        // Room between one wrapped row and the next: the trail draws no rules and no gaps.
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// The Ready screen's plan under the World look: one framed card holding the standing trail, Sprout on
/// its first stop and the flag at its end, in place of a framed row per step.
///
/// Each direct child of `rows` is one stop; the caller tags it with `moveTrailStop(_:)`.
struct GuidedReadyTrailCard<Rows: View>: View {
    private let store: FernletStore?
    private let rows: Rows

    /// - Parameters:
    ///   - store: Where Sprout's look is read; nil draws a teal dot in its place.
    ///   - rows: The plan's rows, one stop each.
    init(store: FernletStore?, @ViewBuilder rows: () -> Rows) {
        self.store = store
        self.rows = rows()
    }

    var body: some View {
        MoveTrailStack(current: 0, store: store) { rows }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(MoveInsetCardFrame())
    }
}

/// The finished screen's "Your trail" card: the trail the run walked, every stop ticked but one that
/// was skipped or never reached (``MoveTrailProgress/skipped``; VoiceOver reads "Skipped" on those),
/// and the minutes the run logs. Nothing to beat: the names, the ticks and the one time.
struct GuidedDoneTrailCard: View {
    /// The finished run.
    let run: GuidedWorkoutRunState
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let trail = run.trailProgress
        VStack(alignment: .leading, spacing: 6) {
            header
            MoveTrailStack(current: trail.count, skipped: trail.skipped, showsCompanion: false, store: nil) {
                // Bounded: a run's stops, fixed once it is done.
                ForEach(Array(trail.stops.enumerated()), id: \.offset) { index, stop in
                    GuidedTrailRowText(text: Self.words(for: stop), side: secondLine(of: stop))
                        .accessibilityValue(trail.skipped.contains(index) ? Text(MoveTrailCopy.skipped) : Text(verbatim: ""))
                        .moveTrailStop(kind(of: stop))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(MoveInsetCardFrame())
    }

    /// "Your trail", and at the trailing edge the minutes the run logs: the time held for a timed
    /// cardio or stretch run (`GuidedRunTimedLog.heldMinutes(for:)`), else start to finish
    /// (``GuidedRunDuration``), the log's own choice. No time for a run that recorded neither.
    private var header: some View {
        let timed = GuidedRunDuration.minutes(startedAt: run.startedAt, finishedAt: run.finishedAt)?.minutes
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            SectionLabel("Your trail")
            Spacer(minLength: 8)
            if let minutes = GuidedRunTimedLog.heldMinutes(for: run) ?? timed {
                Text("\(minutes) min")
                    .font(MoveFont.rowValue)
                    .foregroundStyle(look?.text ?? Color.bark)
            }
        }
    }

    /// The stop's first run step; nil only for a stop that names steps outside the run.
    private func firstStep(of stop: MoveTrailProgress.Stop) -> GuidedWorkoutRunState.Exercise? {
        run.exercises.indices.contains(stop.steps.lowerBound) ? run.exercises[stop.steps.lowerBound] : nil
    }

    /// The quiet line under a stop's name: its side ("Left side"), or an interval round's place
    /// ("Round 3 of 8"), so eight rounds of one line do not read as eight copies.
    private func secondLine(of stop: MoveTrailProgress.Stop) -> Text? {
        let first = firstStep(of: stop)
        if let round = first?.segment?.round, let rounds = first?.segment?.rounds {
            return Text("Round \(round) of \(rounds)")
        }
        return GuidedSideLabel(raw: first?.sideRaw)?.text
    }

    /// A stop's words: the warm-up and the cool-down as their stretch counts, any other stop by name.
    static func words(for stop: MoveTrailProgress.Stop) -> Text {
        switch stop.block {
        case GuidedWorkoutRunState.BlockToken.warmUp: Text("Warm-up · \(stop.steps.count) stretches")
        case GuidedWorkoutRunState.BlockToken.coolDown: Text("Cool-down · \(stop.steps.count) stretches")
        default: Text(verbatim: stop.name)
        }
    }

    /// The picture in a stop's node, from its block; a lifting or activation stop is a hold when its
    /// first step is timed, else sets.
    private func kind(of stop: MoveTrailProgress.Stop) -> MoveTrailStopKind {
        switch stop.block {
        case GuidedWorkoutRunState.BlockToken.warmUp: .warmUp
        case GuidedWorkoutRunState.BlockToken.coolDown: .coolDown
        case GuidedWorkoutRunState.BlockToken.cardio: .cardio
        case GuidedWorkoutRunState.BlockToken.mobility: .hold
        default: firstStep(of: stop)?.holdSeconds == nil ? .sets : .hold
        }
    }
}
