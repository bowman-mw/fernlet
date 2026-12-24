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
    /// The first step of the stop the person tapped. A step, not a stop's place, so the pick stays on its
    /// exercise when the run's order changes.
    @State private var pickedStep: UUID?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if look != nil, let run, run.isWorking || run.isResting || run.isFinishedNaturally {
            let trail = run.trailProgress
            let picked = run.isDone ? nil : pickedStop(in: trail, of: run)
            VStack(spacing: 8) {
                MoveTrailStrip(count: trail.count, current: trail.current, currentName: trail.currentName,
                               resting: run.isResting, store: store, leftBehind: trail.leftBehind,
                               selected: picked, selectedName: picked.map { trail.stops[$0].name },
                               onSelect: run.isDone ? nil : { pick($0, in: trail, of: run) })
                if let picked {
                    GuidedTrailStopCard(store: store, run: run, stop: trail.stops[picked],
                                        isBehind: picked < trail.current) { pickedStep = nil }
                }
            }
            // The header's own side padding, so the first stop sits under the session's name.
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            // The run moved (a set, a skip, a Lock Screen tap): the pick was about the step it left.
            .onChange(of: run.currentExercise?.id) { _, _ in pickedStep = nil }
        }
    }

    /// The stop holding the picked step, unless it is the stop the run is at.
    private func pickedStop(in trail: MoveTrailProgress, of run: GuidedWorkoutRunState) -> Int? {
        guard let pickedStep else { return nil }
        let stop = trail.stops.firstIndex { stop in run.exercises[stop.steps].contains { $0.id == pickedStep } }
        return stop == trail.current ? nil : stop
    }

    /// A tap on `stop`: picks it, or puts the pick down for the same stop again and for the current one.
    private func pick(_ stop: Int, in trail: MoveTrailProgress, of run: GuidedWorkoutRunState) {
        guard trail.stops.indices.contains(stop), stop != trail.current,
              let first = run.exercises[trail.stops[stop].steps].first?.id else {
            pickedStep = nil
            return
        }
        pickedStep = pickedStep == first ? nil : first
    }
}

/// What a tapped stop of the runner's trail is (owner, 2026-12-17): its name, its sets or whether it is
/// done or was skipped, and "Do this now" when the run can go to it (`GuidedWorkoutRunState/doNowStep(around:)`).
/// A stop ahead comes forward and the current lift waits right after it; a skipped stop comes back.
struct GuidedTrailStopCard: View {
    var store: FernletStore
    /// The live run.
    let run: GuidedWorkoutRunState
    /// The tapped stop.
    let stop: MoveTrailProgress.Stop
    /// Whether the stop is behind the run.
    let isBehind: Bool
    /// Puts the pick down after the run moved.
    let onDone: () -> Void
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The stop's steps, clamped to the run.
    private var steps: ArraySlice<GuidedWorkoutRunState.Exercise> {
        run.exercises[stop.steps.clamped(to: 0..<run.exercises.count)]
    }

    /// The step "Do this now" would start; nil when the run can't go to this stop.
    private var target: GuidedWorkoutRunState.Exercise? {
        run.doNowStep(around: stop.steps.lowerBound).map { run.exercises[$0] }
    }

    /// Side by side, or stacked when the text is large.
    private var layout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
    }

    var body: some View {
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: stop.name)
                    .font(look == nil ? .fernlet(.body) : MoveFont.rowTitle)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                detail
                    .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.rowDetail)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if let target { doNowButton(target) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .modifier(MoveInsetCardFrame())
        // In line with the cards of the page below, which sit 4 pt further in than the strip.
        .padding(.horizontal, 4)
    }

    /// Under the name: "Skipped" or "Done" for a stop behind the run, its sets for one ahead.
    private var detail: Text {
        if isBehind {
            return steps.contains(where: { $0.leftAfterSets != nil }) ? Text(MoveTrailCopy.skipped) : Text("Done")
        }
        let working = steps.filter { !$0.isRampSet }
        // A superset's lifts, each with its sets, or one line for them all when they match.
        let counted = (working.isEmpty ? Array(steps.prefix(1)) : working).filter { $0.fromCatalog && $0.sets >= 1 && !$0.reps.isEmpty }
        let lines = counted.map { $0.sets > 1 ? "\($0.sets) × \($0.reps)" : $0.reps }
        return Text(verbatim: Set(lines).count > 1 ? lines.joined(separator: " + ") : lines.first ?? "")
    }

    /// "Do this now": moves the run to `target`, then says so.
    private func doNowButton(_ target: GuidedWorkoutRunState.Exercise) -> some View {
        Button {
            guard store.guidedDoNow(target.id) else { return }
            onDone()
            GuidedRunChangeWords.announce(LocalizedStringResource("Doing \(isBehind ? target.displayedName : stop.name) now.", comment: "VoiceOver, guided workout: said after the person picked another exercise on the trail to do now. The argument is that exercise."))
        } label: {
            Text("Do this now")
        }
        .buttonStyle(ChipButtonStyle(selected: false))
        .fernletTapTarget()
        .accessibilityLabel(Text("Do \(stop.name) now"))
        .accessibilityInputLabels([Text("Do this now")])
        .accessibilityIdentifier("workout.guided.doNow")
    }
}

/// A trail row's words in the runner: one line of text (it wraps), and a quiet second line for a
/// one-sided step ("Left side"). VoiceOver reads the two as one element.
struct GuidedTrailRowText: View {
    /// The row's words.
    let text: Text
    /// `text` as a string, for a row whose own words are long ("Calentamiento · 23 estiramientos"): it draws
    /// smaller where one of them is wider than the row, rather than break. Nil for a row that only wraps.
    var words: String?
    /// "Left side" / "Right side" under them, for a one-sided step.
    var side: Text?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            text
                .foregroundStyle(look?.text ?? Color.bark)
                .fernletWrappingText()
                .shrinksToWholeWords(words, font: look == nil ? .fernlet(.body) : FernletFramedFont.rowTitle)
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
                    let words = Self.words(for: stop)
                    GuidedTrailRowText(text: Text(verbatim: words), words: words, side: secondLine(of: stop))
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
        let timed = GuidedRunDuration.minutes(of: run)?.minutes
        let words = String(localized: "Your trail").uppercased(with: .current)
        // The minutes under the label where a word of it would break beside them (large text). Beside the
        // label's letters: its framed square and gap, and the caption's letter spacing.
        return WholeWordsStack(alignment: .firstTextBaseline, spacing: 16, stackSpacing: 2) {
            SectionLabel("Your trail")
                .frame(maxWidth: .infinity, alignment: .leading)
                .keepsWholeWords(words, font: FernletFramedFont.sectionLabel, beside: 18 + CGFloat(words.count))
            if let minutes = GuidedRunTimedLog.heldMinutes(for: run) ?? timed {
                Text("\(minutes) min")
                    .font(MoveFont.rowValue)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .layoutPriority(1)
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
    static func words(for stop: MoveTrailProgress.Stop) -> String {
        switch stop.block {
        case GuidedWorkoutRunState.BlockToken.warmUp: String(localized: "Warm-up · \(stop.steps.count) stretches")
        case GuidedWorkoutRunState.BlockToken.coolDown: String(localized: "Cool-down · \(stop.steps.count) stretches")
        default: stop.name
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
