import SwiftUI
import FernletDomainModel
import FernletUI

/// What the Edit sheet's "Add exercise" page hands back to ``EditWorkoutSheet``.
enum EditWorkoutAddition: Equatable {
    /// A lift entered set by set: it joins the sheet's lifts as a new draft (`ExerciseSetsDraft/Origin/new`),
    /// and on save becomes a structured record beside its readable line.
    case sets(ExerciseSetsDraft)
    /// An exercise with no sets to record (a treadmill walk, a timed row): its one readable line.
    case line(String)
}

/// The routes inside ``EditWorkoutSheet``'s stack: one lift's sets, or the "Add exercise" page.
enum EditWorkoutRoute: Hashable {
    /// The lift with this draft id, its sets open on their own page.
    case lift(UUID)
    /// ``EditWorkoutAddExercisePage``.
    case addExercise
}

/// The Edit sheet's "Add exercise" page, so a workout can be logged as it goes: log the first lift,
/// then open the logged workout and add the next one to what is already there.
///
/// The same idiom as the Log sheet's own exercise page (`b3-workout-exercise`): search the catalog
/// (or keep a typed name), then a strength lift's sets row by row in ``ExerciseSetsEditor``, or the
/// builder's speed / incline / minutes fields for anything else, and "Add to workout" at the foot.
/// Nothing is saved here: the addition goes back to the sheet, whose Save writes it with the rest.
struct EditWorkoutAddExercisePage: View {
    var store: FernletStore
    /// The back control's word: the sheet's title.
    var back: Text
    var onAdd: (EditWorkoutAddition) -> Void

    @State private var draft = WorkoutExerciseDraft()
    @State private var setsDraft: ExerciseSetsDraft?
    @State private var lastTime: String?
    @Environment(\.fernletFramedLook) private var look

    private var isStrength: Bool { draft.exercise?.inputKind == .strength }

    var body: some View {
        MoveLiftPage(title: draft.exercise.map { Text(verbatim: $0.displayName) } ?? Text("Add exercise"),
                     subtitle: lastTime.map { Text("Last time: \($0)") },
                     buttonLabel: "Add to workout", buttonDisabled: draft.exercise == nil,
                     back: back, onButton: addTapped) {
            if draft.exercise == nil {
                ExerciseSearchPicker(selectedExercise: $draft.exercise, resetToken: $draft.resetToken,
                                     autofocus: true, allowsTypedExercise: true)
            } else {
                fields
            }
        }
        .onChange(of: draft.exercise) { _, exercise in
            lastTime = exercise.flatMap { store.exerciseHistoryEntry(named: $0.name)?.lastTimeRecallValues }
            resetSetsDraft(for: exercise)
        }
    }

    /// The picked exercise's fields, then Change (back to the search).
    @ViewBuilder private var fields: some View {
        if isStrength, let current = setsDraft {
            // Never a force-unwrapping binding: Add to workout pops this page while it still draws.
            ExerciseSetsEditor(draft: Binding(get: { setsDraft ?? current }, set: { setsDraft = $0 }),
                               identifier: "workout.edit.add.sets", showsName: look != nil)
        } else if !isStrength {
            WorkoutExerciseBuilder(
                selectedExercise: $draft.exercise, sets: $draft.sets, reps: $draft.reps, weight: $draft.weight,
                speed: $draft.speed, incline: $draft.incline, minutes: $draft.minutes, details: $draft.details,
                resetToken: $draft.resetToken, showAddButton: false, showsPicker: false, onAdd: addTapped
            )
        }
        Button("Change") { draft.exercise = nil }
            .font(FernletFramedFont.sheetControl)
            .foregroundStyle(look?.link ?? Color.moss)
            .fernletTapTarget()
            .accessibilityIdentifier("workout.edit.add.change")
    }

    /// A fresh row of sets for a newly picked lift, in the unit the person's region weighs in.
    private func resetSetsDraft(for exercise: ExerciseTarget?) {
        guard let exercise, exercise.inputKind == .strength else {
            setsDraft = nil
            return
        }
        guard setsDraft?.name != exercise.name else { return }
        setsDraft = ExerciseSetsDraft.blank(
            name: exercise.name, unit: WorkoutLoadContextBuilder.defaultUnit(for: .current),
            equipment: exercise.equipment)
    }

    /// Hands the pick back: a lift's sets, or the line an exercise without sets reads as.
    private func addTapped() {
        guard let exercise = draft.exercise else { return }
        if exercise.inputKind == .strength, var sets = setsDraft {
            sets.name = exercise.name
            onAdd(.sets(sets))
        } else if let entry = draft.entry() {
            onAdd(.line(entry.summary))
        }
    }
}
