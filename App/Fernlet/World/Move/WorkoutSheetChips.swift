import FernletLook
import SwiftUI
import FernletDomainModel
import FernletUI

// The pieces the two workout sheets gained with the logging sheets' redesign (owner, 2026-12-02).
// Log workout: the Recent lifts are one wrapping row of text chips ("no need for icons, they take up too
// much space"), where they were full rows with a framed +. Suggest workout: the pixel icons of the three
// "How are you feeling?" slots.

/// Which Recent chips are already in the workout.
///
/// A Recent chip adds the catalog exercise its logged name finds first (`WorkoutSheet.prefillDraft(from:)`),
/// so "already added" asks the same question of the workout's rows: is that exercise listed? The catalog
/// search walks every exercise, so the card resolves each chip once and keeps the answers
/// (``targets(forLoggedNames:resolve:)``) rather than searching on every redraw.
nonisolated enum WorkoutRecentChipRules {
    /// The frozen name of the catalog exercise a Recent chip adds: the first search result for the logged
    /// name, exactly what the sheet's tap picks. Nil when the catalog has no match.
    static func catalogTarget(forLoggedName name: String) -> String? {
        (WorkoutExerciseCatalog.exercise(named: name) ?? WorkoutExerciseCatalog.search(name).first)?.name
    }

    /// Each logged name's exercise, by logged name; a name the catalog does not know is left out.
    static func targets(
        forLoggedNames names: [String],
        resolve: (String) -> String? = { WorkoutRecentChipRules.catalogTarget(forLoggedName: $0) }
    ) -> [String: String] {
        var targets: [String: String] = [:]
        for name in names {
            guard let target = resolve(name) else { continue }
            targets[name] = target
        }
        return targets
    }

    /// Whether the chip for `loggedName` is already in the workout: its exercise is one of the listed
    /// rows' exercises (`rowExerciseNames`, frozen names). A chip with no known exercise is never added.
    static func isAdded(loggedName: String, targets: [String: String], rowExerciseNames: Set<String>) -> Bool {
        guard let target = targets[loggedName] else { return false }
        return rowExerciseNames.contains(target)
    }
}

/// Log workout's Recent lifts: one framed card with the "Recent" label, a dim "Tap to add", and one
/// wrapping row of text chips, five at most.
///
/// Each chip reads the exercise's name in bold and last time's values after it, with no icon. A tap adds
/// the lift to the workout with last time's sets (the sheet's `addRecent`, which also plays the
/// feedback). A chip whose exercise is already listed takes the chosen chip's look with a small pixel
/// check before its name, and a tap on it does nothing; removing the row frees the chip again.
struct WorkoutRecentChipsCard: View {
    /// The last few distinct exercises, newest first. The sheet reads them once per presentation.
    let entries: [TrainerExportBundle.ExerciseHistoryEntry]
    /// The frozen names of the exercises listed in the workout right now.
    let rowExerciseNames: Set<String>
    /// Adds an entry's lift to the workout with last time's sets.
    let onAdd: (TrainerExportBundle.ExerciseHistoryEntry) -> Void
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Each entry's catalog exercise, resolved when the card appears and when the entries or the
    /// workout's rows change (a row can bring a new exercise of the person's own), never per redraw.
    @State private var targets: [String: String] = [:]

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 4) {
                header
                // The Passport index's wrapping layout rather than `FlowLayout`: it offers each chip the
                // row's width, so a long exercise name wraps inside its chip where `FlowLayout`, which
                // lays every child at its ideal width, would run it past the card's edge.
                PassportFlowLayout(spacing: 8, lineSpacing: 0) {
                    ForEach(entries, id: \.name) { entry in
                        chip(entry)
                    }
                }
            }
        }
        .onAppear { resolveTargets() }
        .onChange(of: entries.map(\.name)) { resolveTargets() }
        .onChange(of: rowExerciseNames) { resolveTargets() }
    }

    /// "Recent" with "Tap to add" at the trailing edge; one under the other at the accessibility text
    /// sizes. The caption is for the eye: each chip already says "Add" to VoiceOver.
    private var header: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        return layout {
            SectionLabel("Recent")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Tap to add")
                .font(FernletFramedFont.note)
                .foregroundStyle(look?.dim ?? Color.slate)
                .accessibilityHidden(true)
        }
    }

    /// The chip for one entry. It is drawn through the display lookup and still adds by the logged name.
    private func chip(_ entry: TrainerExportBundle.ExerciseHistoryEntry) -> some View {
        WorkoutRecentChip(name: ExerciseHowToCatalog.displayName(for: entry.name),
                          recall: entry.lastTimeRecallValues,
                          isAdded: WorkoutRecentChipRules.isAdded(loggedName: entry.name, targets: targets,
                                                                  rowExerciseNames: rowExerciseNames),
                          identifier: "workout.recentExercise.\(entry.name)") { onAdd(entry) }
    }

    /// Looks each entry's exercise up again, and keeps the answers only when they changed.
    private func resolveTargets() {
        let resolved = WorkoutRecentChipRules.targets(forLoggedNames: entries.map(\.name))
        if resolved != targets { targets = resolved }
    }
}

/// One Recent chip on the Log workout sheet: the exercise's name in bold and last time's values in the
/// dim colour, in the framed chip. Added, it is the chosen chip with a pixel check before the name, and
/// its tap does nothing.
///
/// VoiceOver reads "Add Rows, 3x10 @ 135 lb" and, once added, the value "Added"; Voice Control answers
/// to the exercise's name.
struct WorkoutRecentChip: View {
    /// The exercise's name as drawn.
    let name: String
    /// Last time's sets, reps and weight, or nil when none was logged.
    let recall: String?
    /// Whether the exercise is already in the workout.
    let isAdded: Bool
    /// The chip's accessibility identifier.
    let identifier: String
    /// Adds the lift; never called while `isAdded`.
    let action: () -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Button {
            if !isAdded { action() }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if isAdded {
                    WorldSpriteView(sprite: WorldSprites.check, scale: 2, tint: onChosen)
                }
                Text(verbatim: name)
                if let recall {
                    // On the chosen chip's accent the dim ink would be too faint, so it takes the chip's own.
                    Text(verbatim: recall)
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(isAdded ? onChosen : (look?.dim ?? Color.slate))
                        .layoutPriority(1)
                }
            }
            .multilineTextAlignment(.leading)
        }
        .buttonStyle(ChipButtonStyle(selected: isAdded))
        .accessibilityLabel(spokenLabel)
        .accessibilityValue(isAdded ? Text("Added") : Text(verbatim: ""))
        .accessibilityHint(isAdded ? Text(verbatim: "") : Text("Adds it with last time's sets."))
        // Voice Control: the exercise is what a user says.
        .accessibilityInputLabels([Text(verbatim: name)])
        .accessibilityIdentifier(identifier)
    }

    /// The ink on a chosen chip's fill.
    private var onChosen: Color { look?.onAccent ?? Color.parchment }

    /// "Add Rows, 3x10 @ 135 lb": what a tap does and last time's values, as one spoken line.
    private var spokenLabel: Text {
        if let recall {
            Text("Add \(name), \(recall)")
        } else {
            Text("Add \(name)")
        }
    }
}

/// The pixel icons of Suggest workout's "How are you feeling?" slots: a leaf for Light, a shoe for
/// Moderate, a dumbbell for Hard.
nonisolated enum WorkoutFeelingSprites {
    /// The slot icon for `intensity`.
    static func sprite(for intensity: WorkoutIntensity) -> WorldSprite {
        switch intensity {
        case .light: WorldSprites.leaf
        case .moderate: WorldSprites.shoe
        case .hard: WorldSprites.dumbbell
        }
    }
}
