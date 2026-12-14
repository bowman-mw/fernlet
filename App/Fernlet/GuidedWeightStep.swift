//
//  GuidedWeightStep.swift
//  Fernlet
//
//  How far one tap on the runner's − and + moves the weight (owner, 2026-12-13: "12.5 and the 1lb
//  increments should be available on the weight selection"). The person's own choice, kept on this
//  device per kind of gear. It never reaches the load engine: what Fernlet suggests, and how it
//  progresses, still follow `WorkoutLoadEngine.step(for:unit:)` and the location's weights.
//

import SwiftUI
import FernletDomainModel
import FernletUI

/// The runner's weight steps: the finer ones a person can pick, and the pick, remembered per gear and unit.
enum GuidedWeightStep {
    /// The finer steps offered beside the gear's own: 1 and 2.5 lb, or 0.5 and 1 kg. None for a lift
    /// that takes no weight.
    static func finer(for tracking: GuidedWorkoutRunState.Tracking) -> [Double] {
        guard let step = tracking.step, tracking.isLoadable else { return [] }
        let offered = tracking.unitRaw == LoadUnit.kg.rawValue ? [0.5, 1] : [1, 2.5]
        return offered.filter { $0 < step - 0.01 }
    }

    /// The finer step picked for this lift's gear, or nil for the gear's own step (and the weights the
    /// location has, when it knows them).
    static func picked(for tracking: GuidedWorkoutRunState.Tracking, in defaults: UserDefaults = .standard) -> Double? {
        guard let stored = steps(in: defaults)[gear(of: tracking)] else { return nil }
        return finer(for: tracking).first { abs($0 - stored) < 0.01 }
    }

    /// Remembers `step` for this lift's gear; nil goes back to the gear's own.
    static func pick(_ step: Double?, for tracking: GuidedWorkoutRunState.Tracking, in defaults: UserDefaults = .standard) {
        var kept = steps(in: defaults)
        kept[gear(of: tracking)] = step
        defaults.set(kept, forKey: defaultsKey)
    }

    /// Forgets every picked step: "Delete everything" (`FernletStore.resetAll`).
    static func clearAll(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }

    /// Where every gear's step is kept, under one fixed name so the wipe can clear it: gear and unit → step.
    static let defaultsKey = "fernlet.workoutWeightSteps"

    private static func steps(in defaults: UserDefaults) -> [String: Double] {
        defaults.dictionary(forKey: defaultsKey) as? [String: Double] ?? [:]
    }

    /// One entry per gear and unit, so 2.5 lb dumbbells never change the barbell's plates.
    private static func gear(of tracking: GuidedWorkoutRunState.Tracking) -> String {
        "\(tracking.equipmentRaw ?? "other").\(tracking.unitRaw ?? "lb")"
    }
}

/// "Change by: 1 lb · 2.5 lb · 5 lb" under the runner's weight. The last chip is the gear's own step, or
/// "Your weights" when this location's weights are known and − and + walk through them.
struct GuidedWeightStepChips: View {
    let tracking: GuidedWorkoutRunState.Tracking
    @Binding var picked: Double?
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// One centred row, like the weight over it; the chips wrap at accessibility sizes.
    private var layout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(FlowLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
    }

    var body: some View {
        let finer = GuidedWeightStep.finer(for: tracking)
        if !finer.isEmpty {
            VStack(alignment: look == nil ? .leading : .center, spacing: 6) {
                Text("Change by",
                     comment: "Guided workout: the small label over chips that set how far − and + move the weight, e.g. '1 lb', '2.5 lb', '5 lb'.")
                    .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.body)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .accessibilityHidden(true)
                layout {
                    ForEach(finer, id: \.self) { step in
                        chip(Text(verbatim: GuidedLoadFormat.weight(step, unit: GuidedLoadFormat.unit(tracking))),
                             step: step, identifier: "workout.guided.weightStep.\(step)")
                    }
                    chip(usualLabel, step: nil, identifier: "workout.guided.weightStep.usual")
                }
            }
        }
    }

    /// The gear's own step, or the location's weights when the run carries them.
    private var usualLabel: Text {
        if let loads = tracking.loads, !loads.isEmpty {
            return Text("Your weights",
                        comment: "Guided workout: a chip under 'Change by'. Picking it makes − and + move through the weights the person said this location has.")
        }
        return Text(verbatim: GuidedLoadFormat.weight(tracking.step ?? 0, unit: GuidedLoadFormat.unit(tracking)))
    }

    private func chip(_ label: Text, step: Double?, identifier: String) -> some View {
        Button {
            GuidedWeightStep.pick(step, for: tracking)
            picked = step
            GuidedTouchCue.play(.tick)
        } label: {
            label
        }
        .buttonStyle(ChipButtonStyle(selected: picked == step))
        .accessibilityLabel(Text("Change by \(label)",
                                 comment: "VoiceOver name of a chip that sets how far − and + move the weight. The argument is a weight, e.g. '2.5 lb', or 'Your weights'."))
        .accessibilityInputLabels([label])
        .accessibilityIdentifier(identifier)
    }
}
