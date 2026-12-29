//
//  PlannedWorkoutShareSheet.swift
//  Fernlet
//
//  "Share Push day" for a workout that isn't done yet (2026-12-13): the finished workout's sheet
//  (``FinishedWorkoutShareSheet``) with the plan's day and notes listed, and no weights to include.
//

import FernletLook
import FernletUI
import SwiftUI

/// Shares one planned workout from its row in Move or a day's page.
///
/// Everything that goes is listed: the day, the exercises and the notes. The ways out are the finished
/// workout's (``WorkoutShareWays``).
struct PlannedWorkoutShareSheet: View {
    let share: PlannedWorkoutShare
    var store: FernletStore

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    FernletFramedSection("What they get") {
                        titledRow("Day", share.dayText)
                        ForEach(Array(share.lines.enumerated()), id: \.offset) { _, line in
                            Text(verbatim: line)
                                .font(FernletFramedFont.rowTitleBold)
                                .foregroundStyle(WorldPalette.bark)
                                .fernletWrappingText()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 10)
                        }
                        if !share.notes.isEmpty {
                            titledRow("Notes", share.notes)
                        }
                    }
                    Text("Weights you wrote in the exercises stay with you. Fernlet works out their own.")
                        .font(FernletFramedFont.body)
                        .foregroundStyle(WorldPalette.dim)
                        .fernletWrappingText()
                        .padding(.horizontal, 6)
                    WorkoutShareWays(name: share.name, scheduledStartDayKey: share.dayKey, store: store,
                                     packet: { share.packet }, text: { share.text })
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, 24)
            }
            .background(WorldPalette.paper)
            .fernletSheetToolbar(title: Text(verbatim: FinishedWorkoutShareSheet.title(for: share.name)), onDone: { dismiss() })
        }
    }

    /// A small title over what it names, read as one by VoiceOver.
    private func titledRow(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(FernletFramedFont.rowDetail)
                .foregroundStyle(WorldPalette.dim)
            Text(verbatim: value)
                .font(FernletFramedFont.body)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}
