import FernletCoachLink
import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// "Saved, 4 workouts", who it is from, and Undo. On top of the new plan, and of the recipe page.
struct CoachLinkSavedBanner: View {
    let title: String
    let source: String
    /// Takes it back; returns what to say when that failed, nil when it worked.
    let onUndo: () -> String?
    /// Why the last Undo did nothing.
    @State private var problem: String?

    var body: some View {
        CoachLinkCard(fill: CoachLinkPalette.green, spacing: 8) {
            WholeWordsStack(spacing: 12, stackSpacing: 4) {
                HStack(spacing: 13) {
                    WorldSpriteView(sprite: WorldSprites.check, scale: 3, tint: CoachLinkPalette.icon)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: title).font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                        Text(verbatim: source).font(FernletFramedFont.note).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .keepsWholeWords(title, font: FernletFramedFont.rowTitleBold, beside: 40)
                Button { problem = onUndo() } label: {
                    Text("Undo").font(FernletFramedFont.button).foregroundStyle(WorldPalette.mossInk)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .layoutPriority(1)
                .accessibilityIdentifier("coachLink.undo")
            }
            if let problem { CoachLinkText(problem).accessibilityIdentifier("coachLink.undoProblem") }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coachLink.saved")
    }
}

/// A coach's plan that is on the calendar: just saved, with what was chosen and Undo, or saved before.
struct CoachLinkPlanPage: View {
    let store: FernletStore
    let receipt: CoachLinkReceipt
    /// What was just saved; nil for a plan opened again.
    let saved: CoachLinkSavedPlan?
    let onClose: () -> Void
    @State private var days: [CoachLinkSavedPlan.Day] = []

    var body: some View {
        WorldPanelFrame(panel: .move, title: saved == nil ? receipt.title : Self.newPlan, onClose: onClose) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) { page }.padding(18)
                }
                .fernletPageBackground()
                .navigationTitle("")
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: String.self) { MoveDayDetailView(store: store, dateKey: $0, showsPlanSourceTag: true) }
            }
        }
        .onAppear { days = CoachLinkKeptPlan.days(of: receipt, in: store) }
        .accessibilityIdentifier("coachLink.planPage")
    }

    private static var newPlan: String {
        String(localized: "coachLink.saved.plate", defaultValue: "Your new plan", comment: "Title of the page of a coach's plan that was just saved")
    }

    private var coach: String? { saved?.standing.coachName }

    @ViewBuilder private var page: some View {
        if let saved {
            CoachLinkSavedBanner(title: CoachLinkCopy.saved(saved.workoutCount), source: CoachLinkCopy.source(saved.standing)) { undo(saved) }
        }
        if let start = receipt.startDayKey {
            CoachLinkPlanCard(title: receipt.title, detail: CoachLinkCopy.starts(start), days: CoachLinkTrail.days(of: days, startingOn: start))
        }
        if let saved, !saved.choices.isEmpty { CoachLinkChoicesSection(choices: saved.choices, coach: coach) }
        if !days.isEmpty {
            FernletFramedSection(header: Text(verbatim: String(localized: "coachLink.saved.workouts", defaultValue: "The workouts",
                                                          comment: "Heading over the workouts of a saved plan, one row each"))) {
                ForEach(rows) { CoachLinkWorkoutRow(row: $0) }
            }
        }
        if let saved { extras(saved) }
    }

    @ViewBuilder private func extras(_ saved: CoachLinkSavedPlan) -> some View {
        if let coach, saved.link.newVideoCount > 0 {
            CoachLinkNote(text: CoachLinkCopy.videos(saved.link.newVideoCount, coach: coach), fill: CoachLinkPalette.yellow) {
                WorldSpriteView(sprite: FriendsSprites.camera, scale: 2).accessibilityHidden(true)
            }
        }
        if let note = saved.note {
            VStack(alignment: .leading, spacing: 9) {
                SectionLabel(verbatim: CoachLinkCopy.note(coach: coach))
                CoachLinkCard { CoachLinkText(note) }
            }
        }
    }

    private var rows: [CoachLinkWorkoutRow.Row] {
        days.flatMap { day in day.workouts.map { .init(dayKey: day.dayKey, workout: $0) } }
    }

    private func undo(_ saved: CoachLinkSavedPlan) -> String? {
        guard CoachLinkSaver.undo(saved, in: store) else {
            return String(localized: "coachLink.undo.failed", defaultValue: "That couldn’t be undone. You can try again.",
                          comment: "Undo on a coach's plan or recipe that was just saved could not write to the phone")
        }
        onClose()
        return nil
    }
}

/// "What you chose": one row for each day.
struct CoachLinkChoicesSection: View {
    let choices: [CoachLinkChoice]
    let coach: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// One day's choices.
    private struct Row: Identifiable {
        let id: String
        let choices: [CoachLinkChoice]
    }

    private var rows: [Row] {
        Dictionary(grouping: choices, by: \.dayKey).map { Row(id: $0.key, choices: $0.value) }.sorted { $0.id < $1.id }
    }

    var body: some View {
        FernletFramedSection(header: Text(verbatim: String(localized: "coachLink.saved.chose", defaultValue: "What you chose",
                                                          comment: "Heading over what the person decided about a coach's plan, day by day"))) {
            ForEach(rows) { row in
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 16))
                layout {
                    Text(verbatim: CoachLinkCopy.shortDay(row.id))
                        .font(FernletFramedFont.note).foregroundStyle(WorldPalette.dim)
                        .frame(minWidth: 52, alignment: .leading)
                    CoachLinkText(CoachLinkCopy.chosen(row.choices, coach: coach))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// One workout of a saved plan: its day, its name and its size. Opens the day.
struct CoachLinkWorkoutRow: View {
    /// The workout and its day.
    struct Row: Identifiable {
        let dayKey: String
        let workout: PlannedWorkout
        var id: UUID { workout.id }
    }

    let row: Row
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isTall = dynamicTypeSize.isAccessibilitySize
        let layout = isTall ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 14))
        NavigationLink(value: row.dayKey) {
            HStack(spacing: 14) {
                WorldSpriteView(sprite: CoachLinkTrailView.sprite(CoachLinkTrail.kind(of: row.workout)), scale: 2, tint: CoachLinkPalette.icon)
                    .frame(width: 26)
                layout {
                    Text(verbatim: CoachLinkCopy.shortDay(row.dayKey))
                        .font(FernletFramedFont.note).foregroundStyle(WorldPalette.dim)
                        .frame(minWidth: 52, alignment: .leading)
                    Text(verbatim: row.workout.displayedName)
                        .font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(verbatim: CoachLinkCopy.size(of: row.workout) ?? "")
                        .font(FernletFramedFont.note).foregroundStyle(WorldPalette.dim)
                }
                .multilineTextAlignment(.leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(FernletRowButtonStyle(showsChevron: true))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("coachLink.workout")
    }
}
