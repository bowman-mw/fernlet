//
//  GuidedRunChanges.swift
//  Fernlet
//
//  Changing a workout while doing it (owner, 2026-12-13): Swap and Add exercise on the runner's
//  exercise card, and a remove button on each "Up next" row. The moves themselves are the run state's
//  own transitions (`GuidedWorkoutRunState`), so the Lock Screen card, the log and a relaunch agree.
//  Only this workout changes: today's plan, later plans and the saved exercise preferences stay as
//  they were, and a planned workout keeps its own lines beside what was done.
//

import FernletLook
import SwiftUI
import FernletDomainModel
import FernletUI

// MARK: - Store seam

extension FernletStore {
    /// The exercises in the current run that "Swap" should not offer again.
    private var guidedRunNames: Set<String> { Set((guidedRunState?.exercises ?? []).map(\.name)) }

    /// What "Swap" offers for the current exercise: the editor's own options at this location.
    func guidedSwapOptions(for name: String) -> [ExerciseTarget] {
        exerciseSwapOptions(for: name, excluding: guidedRunNames)
    }

    /// The normalized names of every exercise the active location has the gear for: what the runner's
    /// searches may show.
    func exerciseNamesWithGearHere() -> Set<String> {
        let location = trainingSettings.activeWorkoutLocation
        return Set(WorkoutExerciseCatalog.allExercises
            .filter { WorkoutSafetyFilter.hasEquipment(for: $0, at: location) }
            .map { WorkoutExerciseCatalog.normalizedName($0.name) })
    }

    /// Swaps the run's current exercise (`id`) for `target`. Sets already done stay logged under the old
    /// one, and the new one takes the sets that were left. The weight comes from the planner, as in the
    /// plan editor. Returns whether it changed; never when the run moved on from `id` meanwhile.
    func guidedSwapCurrentExercise(_ id: UUID, for target: ExerciseTarget) -> Bool {
        // A Lock Screen tap may have moved the run on while the sheet was open.
        reconcileGuidedRunFromAppGroup()
        guard let run = guidedRunState, let current = run.currentExercise, current.id == id,
              let steps = run.exerciseSteps(around: run.exerciseIndex) else { return false }
        // A warm-up set or a check carries its own reps; the lift's are its working sets'.
        let working = run.exercises[steps].first { $0.tracking?.calibrationRaw == nil }
        let goal = settings.selectedGoal
        var row = working.map { GuidedWorkoutEditorSheet.swapped(GuidedRunLoadLog.prescribed($0), to: target, goal: goal) }
            ?? GuidedWorkoutEditorSheet.row(from: target, goal: goal)
        row = PrescribedExercise(
            name: row.name, sets: max(1, run.setsLeftForCurrentExercise ?? row.sets), reps: row.reps,
            role: GuidedRunLoadLog.role(fromRaw: current.roleRaw), fromCatalog: true, holdSeconds: row.holdSeconds
        )
        guard let step = guidedRunStep(for: row) else { return false }
        return changeGuidedRun { $0.swapCurrentExercise(id, for: step, now: Date()) }
    }

    /// Adds `target` right after the run's current exercise. Returns whether it was added.
    func guidedAddExercise(_ target: ExerciseTarget) -> Bool {
        reconcileGuidedRunFromAppGroup()
        let row = GuidedWorkoutEditorSheet.row(from: target, goal: settings.selectedGoal)
        guard guidedRunState?.canAddExercise == true, let step = guidedRunStep(for: row) else { return false }
        return changeGuidedRun { $0.addExerciseAfterCurrent(step) }
    }

    /// Takes the exercise holding step `id` out of the run, when it is still ahead.
    func guidedRemoveUpcoming(_ id: UUID) -> Bool {
        reconcileGuidedRunFromAppGroup()
        return changeGuidedRun { $0.removeUpcomingExercise(id) }
    }

    /// Does the exercise holding step `id` now: the trail's "Do this now". A stop ahead comes forward and
    /// the current lift waits right after it; a stop that was skipped comes back. Returns whether the run moved,
    /// or, for a run the watch carries, whether the watch was asked: it moves the run, and this iPhone shows it.
    func guidedDoNow(_ id: UUID) -> Bool {
        reconcileGuidedRunFromAppGroup()
        if let run = guidedRunState, run.isCarriedByWatch {
            // Asked only for what the watch would do now, as the trail showed it.
            guard let index = run.exercises.firstIndex(where: { $0.id == id }), run.doNowStep(around: index) != nil else { return false }
            return requestOfWatch(GuidedWorkoutRunState.RequestToken.doNow, stepID: id) == .sent
        }
        return changeGuidedRun { state in
            guard let index = state.exercises.firstIndex(where: { $0.id == id }) else { return false }
            return state.doNow(stepAt: index, now: Date())
        }
    }

    /// Runs one change to the run's list and, when it landed, rewrites the run's plain exercise list to
    /// match: the log falls back to that text when no lift was tracked. A planned workout's own lines are
    /// kept aside by the first change.
    private func changeGuidedRun(_ change: (inout GuidedWorkoutRunState) -> Bool) -> Bool {
        var changed = false
        editGuidedRun { state in
            guard change(&state) else { return }
            changed = true
            if state.plannedWorkoutID != nil, state.plannedExercisesText == nil {
                state.plannedExercisesText = state.suggestionExercisesText
            }
            state.suggestionExercisesText = GuidedRunLoadLog.planText(for: state)
        }
        return changed
    }

    /// `row` as a run step: weighed by the planner's one finishing pass, then built as Start builds every
    /// step (rest, last time, gear).
    private func guidedRunStep(for row: PrescribedExercise) -> GuidedWorkoutRunState.Exercise? {
        let empty = WorkoutSuggestion(name: "", exercises: "", notes: "")
        // The pass finishes an edit of a lifting session, so it is handed one: a lift of this run, with
        // `row` in its place.
        let standing = guidedRunState?.exercises
            .first { $0.block == GuidedWorkoutRunState.BlockToken.lifting && $0.fromCatalog && $0.sets >= 1 }
            .map { GuidedRunLoadLog.prescribed($0) }
        let before = WorkoutProgram.SessionSuggestion(
            title: "", timeLabel: "", kind: .strength, exercises: standing.map { [$0] } ?? [], suggestion: empty
        )
        var after = before
        after.exercises = [row]
        let weighed = finishedGuidedSession(after, previous: before).exercises.first { $0.id == row.id } ?? row
        // The finishing pass may lighten a tired muscle's sets; the person's own choice keeps its count.
        var kept = weighed
        kept.sets = row.sets
        after.exercises = [kept]
        return guidedRunExercises(for: after).first
    }
}

// MARK: - Gear

/// The gear line under an exercise's name ("Dumbbell", "Machine", "Cable"), and whether its weight is per
/// hand. Screens only.
enum ExerciseGear {
    /// The gear worth naming: what a weight is held in or pulled through. Bodyweight, a bench or a cardio
    /// machine says nothing about the weight, so it gets no line.
    static func name(_ equipment: Equipment?) -> String? {
        switch equipment {
        case .barbell, .dumbbell, .machine, .cable, .kettlebell, .band: equipment?.displayName
        case .bodyweight, .bench, .cardio, .none?, nil: nil
        }
    }

    /// The gear of the exercise called `name`: the tool its plan weighs it with, else the catalog's.
    static func name(forExercise name: String, weighedWith equipment: Equipment? = nil) -> String? {
        self.name(equipment ?? WorkoutExerciseCatalog.exercise(named: name)?.equipment)
    }

    /// Whether the exercise called `name` is done with a dumbbell in each hand here.
    static func isPerHand(_ name: String, weighedWith equipment: Equipment? = nil) -> Bool {
        guard let target = WorkoutExerciseCatalog.exercise(named: name), target.perHand else { return false }
        return (equipment ?? target.equipment) == .dumbbell
    }
}

/// The small gear line itself. Draws nothing when there is no gear to name.
struct ExerciseGearLine: View {
    let gear: String?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if let gear {
            Text(verbatim: gear)
                .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.rowDetail)
                .foregroundStyle(look?.dim ?? Color.slate)
                .fernletWrappingText()
        }
    }
}

// MARK: - The card's buttons

/// What the runner's card opened: a swap of one exercise, or an exercise to add after it.
enum GuidedRunChangeRequest: Identifiable {
    case swap(id: UUID, name: String, shownName: String, options: [ExerciseTarget])
    case add(after: String)

    var id: String {
        switch self {
        case .swap(let id, _, _, _): "swap.\(id.uuidString)"
        case .add: "add"
        }
    }
}

/// "Swap" and "Add exercise" at the foot of the current exercise's card. Quiet chips: the bar's primary
/// stays the one big control. On a lift only, so a stretch or a cardio part keeps its plain card.
struct GuidedChangeButtons: View {
    var store: FernletStore
    let run: GuidedWorkoutRunState
    @Binding var request: GuidedRunChangeRequest?

    var body: some View {
        if run.canChangeCurrentExercise, let exercise = run.currentExercise {
            FlowLayout(spacing: 8) {
                Button {
                    request = .swap(id: exercise.id, name: exercise.name, shownName: exercise.displayedName,
                                    options: store.guidedSwapOptions(for: exercise.name))
                } label: {
                    Text("Swap")
                }
                .buttonStyle(ChipButtonStyle(selected: false))
                .fernletTapTarget()
                .accessibilityLabel(Text("Swap \(exercise.displayedName)"))
                .accessibilityInputLabels([Text("Swap")])
                .accessibilityIdentifier("workout.guided.swap")
                if run.canAddExercise {
                    Button {
                        request = .add(after: exercise.displayedName)
                    } label: {
                        Text("Add exercise")
                    }
                    .buttonStyle(ChipButtonStyle(selected: false))
                    .fernletTapTarget()
                    .accessibilityIdentifier("workout.guided.add")
                }
            }
        }
    }
}

/// The sheets behind the card's buttons. Both search only what this location has the gear for, and both
/// close by themselves when the run moves on underneath them (a Lock Screen tap, a finish).
struct GuidedRunChangeSheet: ViewModifier {
    var store: FernletStore
    @Binding var request: GuidedRunChangeRequest?

    func body(content: Content) -> some View {
        content
            .sheet(item: $request) { request in
                sheet(for: request).fernletSheet()
            }
            .onChange(of: store.guidedRunState?.currentExercise?.id) { _, _ in request = nil }
    }

    @ViewBuilder private func sheet(for request: GuidedRunChangeRequest) -> some View {
        switch request {
        case .swap(let id, _, let shownName, let options):
            ExerciseSwapSheet(originalName: shownName, options: options, searchedNames: store.exerciseNamesWithGearHere()) { target in
                guard store.guidedSwapCurrentExercise(id, for: target) else { return }
                GuidedRunChangeWords.announce(LocalizedStringResource("Swapped to \(target.displayName).", comment: "VoiceOver, guided workout: said after the current exercise was swapped. The argument is the new exercise."))
            }
        case .add(let name):
            GuidedAddExerciseSheet(afterName: name, searchedNames: store.exerciseNamesWithGearHere()) { target in
                guard store.guidedAddExercise(target) else { return }
                GuidedRunChangeWords.announce(LocalizedStringResource("\(target.displayName) is next.", comment: "VoiceOver, guided workout: said after an exercise was added. The argument is the exercise that now follows the current one."))
            }
        }
    }
}

/// The spoken line and tick after a change: the list that changed is elsewhere on the screen.
enum GuidedRunChangeWords {
    @MainActor static func announce(_ line: LocalizedStringResource) {
        GuidedTouchCue.play(.tick)
        FernletAnnouncer.system.announce(.status, line)
    }
}

/// "Add exercise" during a run: one search, and the pick goes right after the current exercise.
struct GuidedAddExerciseSheet: View {
    @Environment(\.dismiss) private var dismiss
    /// The current exercise, as drawn.
    let afterName: String
    /// The only names the search shows.
    let searchedNames: Set<String>
    let onPick: (ExerciseTarget) -> Void

    @State private var selection: ExerciseTarget?
    @State private var resetToken = 0
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: Text("Add exercise"),
                subtitle: Text("Goes right after \(afterName)",
                               comment: "Guided workout, the Add exercise sheet: where the picked exercise will go. The argument is the exercise being done now."),
                onCancel: { dismiss() }
            )
            ScrollView {
                ExerciseSearchPicker(
                    selectedExercise: $selection, resetToken: $resetToken,
                    title: "Exercise", placeholder: "Search exercise or muscle", onlyNames: searchedNames
                )
                .padding(20)
            }
        }
        .background((look?.paper ?? Color.parchment).ignoresSafeArea())
        .onChange(of: selection) { _, picked in
            guard let picked else { return }
            onPick(picked)
            dismiss()
        }
    }
}

/// The remove button on an "Up next" row: the editor's own trash, named for the exercise it takes out.
struct GuidedRemoveUpcomingButton: View {
    var store: FernletStore
    let exercise: GuidedWorkoutRunState.Exercise
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Button {
            guard store.guidedRemoveUpcoming(exercise.id) else { return }
            GuidedRunChangeWords.announce(LocalizedStringResource("\(exercise.displayedName) removed from this workout.", comment: "VoiceOver, guided workout: said after an upcoming exercise was taken out. The argument is the exercise."))
        } label: {
            if look != nil {
                FernletIconTile(size: 32, isControl: true) {
                    WorldSpriteView(sprite: MoveSprites.trash, scale: 2, tint: WorldPalette.iconInk)
                }
            } else {
                Image(systemName: "trash")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.terracottaInk)
                    .frame(width: 30, height: 30)
            }
        }
        .buttonStyle(.plain)
        .fernletIconButton("Remove \(exercise.displayedName)")
        .accessibilityIdentifier("workout.guided.removeNext")
    }
}
