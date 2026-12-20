//
//  GuidedEasingCard.swift
//  Fernlet
//
//  "Your heart rate is staying high" (watch plan step 5, section A; drawn and worded by the owner,
//  2026-12-19): the one time a workout offers something easier, in the rest after it was seen. A longer
//  rest, the next weight down, or nothing. Any answer, or leaving the rest, ends it for that workout.
//
//  The run keeps where the offer stands (`GuidedWorkoutRunState.Easing`), so a relaunch never repeats it.
//  It is drawn in the runner only: the Lock Screen says nothing about a heart rate while lifting.
//

import SwiftUI
import FernletDomainModel
import FernletUI

/// What the easing card offers, worked out from the run.
enum GuidedEasing {
    /// One step lighter than what is being lifted, by the same step the runner's − takes (`GuidedWeightStep`,
    /// else this location's weights, else the gear's step), as the run would keep it.
    ///
    /// Nil when there is nothing lighter, no weight at all, in a strength check, whose weights are the test, and on
    /// an assisted machine, where the number is help and a smaller one is harder.
    static func lighterWeight(in run: GuidedWorkoutRunState, fineStep: Double?) -> Double? {
        guard let exercise = run.currentExercise, let tracking = exercise.tracking, tracking.isLoadable,
              tracking.calibrationRaw == nil, !WorkoutAssistedLifts.contains(exercise.name),
              let selected = tracking.selected else { return nil }
        let next = fineStep.map { tracking.finelyStepped(direction: -1, by: $0, start: nil) }
            ?? tracking.steppedWeight(direction: -1, start: nil)
        var eased = run
        eased.selectWeight(next, forExercise: exercise.id, asPicked: fineStep != nil)
        guard let placed = eased.currentExercise?.tracking?.selected, placed > 0, placed < selected - 0.01 else { return nil }
        return placed
    }
}

extension FernletStore {
    /// Whether the runner draws the easing card for `run` now. Never in a decoy.
    func offersEasing(in run: GuidedWorkoutRunState) -> Bool {
        run.offersEasing && !duressSessionActive
    }

    /// "Rest 1 more minute": lengthens the rest and answers the card. Returns whether the rest moved; it does not
    /// at its ten-minute limit.
    func guidedEaseWithMoreRest() -> Bool {
        var moved = false
        let now = Date()
        moveGuidedRun { state in
            moved = state.adjustRest(by: GuidedWorkoutRunState.easingRestSeconds, now: now)
            state.settleEasing()
        }
        return moved
    }

    /// "Use 15 lb": takes `weight` for the sets of the current lift still to do, and answers the card. `asPicked`
    /// keeps a weight reached by a finer step where it is (``GuidedWeightStep``).
    func guidedEaseWithLess(_ weight: Double, asPicked: Bool) {
        editGuidedRun { state in
            guard let exercise = state.currentExercise else { return }
            state.selectWeight(weight, forExercise: exercise.id, asPicked: asPicked)
            state.settleEasing()
        }
    }

    /// "Not now": answers the card and changes nothing else.
    func guidedEaseNotNow() {
        editGuidedRun { $0.settleEasing() }
    }
}

/// The card in a rest. Draws nothing unless the run offers it.
struct GuidedEasingCard: View {
    let run: GuidedWorkoutRunState
    var store: FernletStore
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if store.offersEasing(in: run) {
            VStack(spacing: 12) {
                Text("Your heart rate is staying high", comment: "Guided workout, a card during a rest between sets of a lift: its title. Shown at most once in a workout.")
                    .font(look == nil ? .fernlet(.headerMedium) : FernletFramedFont.cardTitle)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                    .accessibilityAddTraits(.isHeader)
                Text("Take a longer rest or a lighter weight if you like.", comment: "Guided workout, the line under 'Your heart rate is staying high'. Both are optional.")
                    .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
                restButton
                lighterButton
                notNowButton
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(16)
            .modifier(MoveInsetCardFrame())
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("workout.guided.easing")
        }
    }

    private var restButton: some View {
        Button {
            let moved = store.guidedEaseWithMoreRest()
            FernletAnnouncer.system.announce(.status, moved
                ? LocalizedStringResource("Added 1 minute of rest.", comment: "VoiceOver, guided workout: said after 'Rest 1 more minute'.")
                : GuidedRunAnnouncement.restAdjusted(adding: true, moved: false))
            GuidedTouchCue.play(GuidedTouchCue.restAdjust(moved: moved))
        } label: {
            Text("Rest 1 more minute", comment: "Guided workout, a button that lengthens the rest going on by one minute.")
                .fernletWrappingText()
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.secondary))
        .accessibilityIdentifier("workout.guided.easing.rest")
    }

    @ViewBuilder private var lighterButton: some View {
        let fineStep = run.currentExercise?.tracking.flatMap { GuidedWeightStep.picked(for: $0) }
        if let tracking = run.currentExercise?.tracking, let weight = GuidedEasing.lighterWeight(in: run, fineStep: fineStep) {
            let shown = GuidedLoadFormat.weight(weight, unit: GuidedLoadFormat.unit(tracking))
            Button {
                store.guidedEaseWithLess(weight, asPicked: fineStep != nil)
                FernletAnnouncer.system.announce(.status, LocalizedStringResource("Your next set is \(shown).", comment: "VoiceOver, guided workout: said after a lighter weight was picked. The argument is the weight, e.g. '15 lb'."))
                GuidedTouchCue.play(.tick)
            } label: {
                Text("Use \(shown)", comment: "Guided workout, a button that picks a lighter weight for the sets still to do. The argument is the weight, e.g. '15 lb'.")
                    .fernletWrappingText()
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.secondary))
            .accessibilityIdentifier("workout.guided.easing.lighter")
        }
    }

    private var notNowButton: some View {
        Button { store.guidedEaseNotNow() } label: {
            Text("Not now")
                .font(look == nil ? .fernlet(.label) : FernletFramedFont.sheetControl)
                .foregroundStyle(look?.link ?? Color.slate)
                .frame(maxWidth: .infinity)
                .fernletTapTarget()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("workout.guided.easing.notNow")
    }
}
