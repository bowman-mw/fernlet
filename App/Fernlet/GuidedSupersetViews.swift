//
//  GuidedSupersetViews.swift
//  Fernlet
//
//  Supersets and drop sets on the guided runner's screens (owner's picks, 2026-12-23): the line saying what follows
//  a set with no rest, the switch counting on top of the next lift, and the drop as a step of its own. The order and
//  the numbers are the run's (`GuidedWorkoutRunState+Supersets.swift`).
//

import SwiftUI
import FernletDomainModel
import FernletUI

// MARK: - Store seam

extension FernletStore {
    /// Leaves out the drop after the set just done. Nothing of it is logged.
    func guidedSkipDrop() {
        guard guidedRunState?.isOnDrop == true else { return }
        if askWatch(GuidedWorkoutRunState.RequestToken.skipDrop) { return }
        moveGuidedRun { $0.skipDrop(now: Date()) }
    }

    /// The weight of the drop being done.
    func guidedSetDropWeight(_ weight: Double, asPicked: Bool) {
        editGuidedRun { $0.setDropWeight(weight, asPicked: asPicked) }
    }

    /// The reps the drop being done got.
    func guidedSetDropReps(_ reps: Int) {
        editGuidedRun { $0.setDropReps(reps) }
    }
}

// MARK: - Words

/// The runner's superset and drop-set lines.
enum GuidedSupersetWords {
    /// "Superset, then Leg curl", "Superset, then rest", or "Superset" when the workout ends with this set; nil
    /// outside a superset and on its warm-up sets.
    static func place(_ run: GuidedWorkoutRunState) -> Text? {
        guard run.currentSuperset?.members.contains(run.exerciseIndex) == true else { return nil }
        if let next = run.switchesTo {
            return Text("Superset, then \(next.displayedName)",
                        comment: "Guided workout, over the exercise's name: this set is part of a superset, and the named exercise follows it with no rest.")
        }
        guard run.restAfterCurrentSet != nil else { return Text("Superset") }
        return Text("Superset, then rest",
                    comment: "Guided workout, over the exercise's name: this is the last set of the superset's round, and a rest follows it.")
    }

    /// The drop that follows a set, or the one being done: "Drop to 45 lb, to failure", "Drop to 45 lb, 8 reps", and
    /// without a weight "Drop set, to failure" or "Drop set, 8 reps". `weight` arrives formatted.
    static func drop(weight: String?, reps: Int?) -> LocalizedStringResource {
        switch (weight, reps) {
        case (let weight?, let reps?):
            LocalizedStringResource("Drop to \(weight), \(reps) reps", comment: "Guided workout: what to do straight after a set, with no rest: the lighter weight, formatted with its unit, and the reps, e.g. 'Drop to 45 lb, 8 reps'.")
        case (let weight?, nil):
            LocalizedStringResource("Drop to \(weight), to failure", comment: "Guided workout: what to do straight after a set, with no rest: the lighter weight, formatted with its unit, until no more reps go up, e.g. 'Drop to 45 lb, to failure'.")
        case (nil, let reps?):
            LocalizedStringResource("Drop set, \(reps) reps", comment: "Guided workout: the step straight after a set, at a lighter weight, for this many reps, e.g. 'Drop set, 8 reps'.")
        case (nil, nil):
            LocalizedStringResource("Drop set, to failure", comment: "Guided workout: the step straight after a set, at a lighter weight, done until no more reps go up.")
        }
    }

    /// The drop that follows the current set, or the one being done, as drawn, or with its unit in full to be spoken.
    static func drop(of run: GuidedWorkoutRunState, spoken: Bool = false) -> LocalizedStringResource? {
        guard let exercise = run.currentExercise, let planned = exercise.dropSet else { return nil }
        let weight = run.drop.map(\.weight) ?? exercise.tracking?.selected.flatMap { exercise.dropWeight(after: $0) }
        let drawn = weight.flatMap { weight in
            exercise.tracking.map {
                WorkoutActivityLoadText.weight(weight, unit: GuidedLoadFormat.unit($0), width: spoken ? .wide : .abbreviated, locale: .current)
            }
        }
        return drop(weight: drawn.map { WorkoutActivityLoadText.each($0, perHand: exercise.perHand == true) }, reps: planned.reps)
    }
}

// MARK: - The set's card

/// "Superset, then Leg curl" over the exercise's name.
struct GuidedSupersetLine: View {
    let run: GuidedWorkoutRunState
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if let line = GuidedSupersetWords.place(run) {
            line
                .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.rowDetail)
                .foregroundStyle(look?.link ?? Color.moss)
                .fernletWrappingText()
                .accessibilityIdentifier("workout.guided.superset")
        }
    }
}

/// The switch to a superset's next lift, on top of that lift's card: "Switch", "to Leg curl", and the seconds
/// counting down. It goes away by itself; nothing needs a tap.
struct GuidedSwitchCard: View {
    let run: GuidedWorkoutRunState
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if let exercise = run.currentExercise, let end = run.switchEndsAt, run.isWorking, run.drop == nil {
            if let left = run.pausedAt.flatMap({ run.switchSecondsLeft(at: $0) }) {
                card(exercise.displayedName, time: Text(verbatim: GuidedPausedTime.clock(left)))
            } else if !run.isPaused {
                let start = end.addingTimeInterval(-TimeInterval(GuidedWorkoutRunState.maxSwitchSeconds))
                TimelineView(.explicit([start, end])) { context in
                    if context.date < end, Date() < end {
                        card(exercise.displayedName, time: Text(timerInterval: start...end, countsDown: true))
                    }
                }
            }
        }
    }

    private func card(_ name: String, time: Text) -> some View {
        // At the largest sizes the time goes under the name, so no word is broken.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout {
            Text("Switch to \(name)", comment: "Guided workout, inside a superset: the seconds to get to the next exercise, counting down beside it. The argument is that exercise.")
                .font(look == nil ? .fernlet(.label) : FernletFramedFont.bodyBold)
                .foregroundStyle(look?.text ?? Color.bark)
                .fernletWrappingText()
                .frame(maxWidth: .infinity, alignment: .leading)
            time
                .font(look == nil ? .fernlet(.stat) : .custom(FernletFontName.frauncesSemiBold, size: 28, relativeTo: .title))
                .monospacedDigit()
                .foregroundStyle(look?.text ?? Color.bark)
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
                .fixedSize()
                .accessibilityAddTraits(.updatesFrequently)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background { if let look { RoundedRectangle(cornerRadius: 14).fill(look.sage) } }
        .modifier(GuidedSwitchFrame())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("workout.guided.switch")
    }
}

/// The switch card's frame: the look's ink line round its sage fill, or today's card.
private struct GuidedSwitchFrame: ViewModifier {
    @Environment(\.fernletFramedLook) private var look

    func body(content: Content) -> some View {
        if let look {
            content.overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth))
        } else {
            content.modifier(MoveInsetCardFrame())
        }
    }
}

/// Brings the runner's page back to its top as a switch or a drop begins, so the countdown and the drop's weight are
/// on screen however far down the page was read.
struct GuidedStepScroll: ViewModifier {
    let run: GuidedWorkoutRunState?
    @State private var position = ScrollPosition(edge: .top)

    /// The step on screen; it changes with every step, and never with a pause.
    private var place: [Int] {
        guard let run else { return [] }
        return [run.exerciseIndex, run.currentSet, run.isOnDrop ? 1 : 0]
    }

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onChange(of: place) {
                if run?.isOnDrop == true || run?.switchEndsAt != nil { position.scrollTo(edge: .top) }
            }
    }
}

/// "Straight after this set: Drop to 45 lb, to failure", under a set that has a drop.
struct GuidedDropAhead: View {
    let run: GuidedWorkoutRunState
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if run.drop == nil, let line = GuidedSupersetWords.drop(of: run) {
            VStack(alignment: .leading, spacing: 2) {
                if look != nil {
                    SectionLabel("Straight after this set")
                } else {
                    Text("Straight after this set", comment: "Guided workout: the heading over the drop that follows the current set with no rest.")
                        .font(.fernlet(.labelSmall))
                        .tracking(0.6)
                        .textCase(.uppercase)
                        .foregroundStyle(Color.slate)
                }
                Text(line)
                    .font(.fernlet(.body))
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .modifier(MoveInsetCardFrame())
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("workout.guided.dropAhead")
        }
    }
}

// MARK: - The drop

/// The drop straight after a set: the lift, that it takes no rest, the weight worked out for it, and the reps it got.
/// Nothing counts down.
struct GuidedDropCard: View {
    var store: FernletStore
    let exercise: GuidedWorkoutRunState.Exercise
    let drop: GuidedWorkoutRunState.DropStep
    /// The lift's record with the drop's weight in place of the set's (``GuidedWorkoutRunState/currentTracking``).
    let tracking: GuidedWorkoutRunState.Tracking?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Drop set, no rest", comment: "Guided workout, over the exercise's name: a lighter set straight after the one just done.")
                    .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.rowDetail)
                    .foregroundStyle(look?.link ?? Color.moss)
                    .fernletWrappingText()
                Text(verbatim: exercise.displayedName)
                    .font(look == nil ? .fernlet(.displayMedium) : .custom(FernletFontName.frauncesSemiBold, size: 30, relativeTo: .largeTitle))
                    .foregroundStyle(look?.text ?? Color.bark)
                    .accessibilityAddTraits(.isHeader)
                target
                    .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                    .foregroundStyle(look?.dim ?? Color.slate)
            }
            if let tracking {
                if tracking.isLoadable, drop.weight != nil {
                    GuidedWeightPicker(store: store, exerciseID: exercise.id, tracking: tracking, isDrop: true)
                        .frame(maxWidth: .infinity, alignment: look == nil ? .leading : .center)
                }
                reps
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(look == nil ? 20 : 16)
        .modifier(MoveInsetCardFrame(cornerRadius: look == nil ? 16 : 14))
    }

    /// "To failure", or the prescribed reps.
    private var target: Text {
        guard let reps = exercise.dropSet?.reps else { return Text("To failure") }
        return Text("\(reps) reps")
    }

    /// "Reps you finished": the drop's own, starting at the set's number.
    private var reps: some View {
        let value = Binding { drop.reps } set: {
            store.guidedSetDropReps($0)
            GuidedTouchCue.play(.tick)
        }
        return FernletStepper("Reps you finished", value: value, in: 0...GuidedWorkoutRunState.maxDropReps, step: 1,
                              display: Text(verbatim: drop.reps.formatted()))
            .titled(Text("Reps you finished", comment: "Guided workout, after 'Missed the next one': how many reps the last set got, beside − and +.")
                .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                .foregroundStyle(look?.text ?? Color.bark))
            .stackingTitleWhenNarrow()
            .accessibilityIdentifier("workout.guided.drop.reps")
    }
}
