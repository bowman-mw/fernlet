//
//  LiftTempoLine.swift
//  Fernlet
//
//  "Tempo 3-1-1-0" on the plan, on the Ready list and on the workout's card, and "Remove tempo" on the exercise's own
//  page (roadmap N15, the owner's pick G, 2026-12-22). A tempo comes in with an imported plan; nothing here types one in.
//

import SwiftUI
import FernletDomainModel
import FernletUI

/// A lift's tempo on a line of its own, read out in words.
struct LiftTempoLine: View {
    private let tempo: LiftTempo?
    private let numbers: String
    private let style: LiftTempoStyle
    @Environment(\.fernletFramedLook) private var look

    init(_ tempo: LiftTempo, style: LiftTempoStyle) {
        self.tempo = tempo
        self.numbers = tempo.text
        self.style = style
    }

    /// The tempo a run carries.
    init(_ carried: GuidedWorkoutRunState.Tempo) {
        self.tempo = LiftTempo(text: carried.text)
        self.numbers = carried.text
        self.style = carried.style
    }

    var body: some View {
        Text(verbatim: LiftTempo.lineText(numbers))
            .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.rowDetail)
            .foregroundStyle(look?.dim ?? Color.slate)
            .fernletWrappingText()
            .accessibilityLabel(Text(verbatim: tempo?.spokenText(style: style) ?? LiftTempo.lineText(numbers)))
            .accessibilityIdentifier("workout.tempo")
    }
}

/// The tempo on the exercise's own page, with the one thing to do about it.
struct LiftTempoRemoval: View {
    let tempo: LiftTempo
    let style: LiftTempoStyle
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LiftTempoLine(tempo, style: style)
            Button(action: onRemove) {
                Text("Remove tempo", comment: "Move, an exercise in a planned workout: takes the tempo an imported plan gave this lift off it.")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.secondary))
            .accessibilityIdentifier("plan.removeTempo")
        }
    }
}
