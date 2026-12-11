//
//  GuidedRunRowing.swift
//  Fernlet
//
//  The rowing machine's numbers at a guided session's finish (owner's picks 2026-12-11). A finished
//  run logs itself (`FernletStore.finishGuidedRunLogging`) with the minutes it held; when the session
//  had a "Rowing machine" line, the done screen offers "Add meters and split", which opens
//  `RowingLogSheet` and writes the monitor's numbers onto the row that run logged, through the same
//  `updateWorkout` the Edit sheet uses (so a Health copy Fernlet wrote is re-synced).
//

import SwiftUI
import FernletDomainModel
import FernletUI

extension GuidedWorkoutRunState {
    /// Whether the run had a step on the rowing machine: a timed "Rowing machine - 20 min" segment
    /// or a "Rowing machine" exercise.
    var includesRowingMachine: Bool {
        exercises.contains { exercise in
            RowingLog.namesRowingMachine(exercise.name)
                || exercise.segment.map { RowingLog.namesRowingMachine($0.descriptor) } == true
        }
    }
}

extension FernletStore {
    /// The workout a finished guided run logged, on the day it was filed under, or nil when there is
    /// none (the run was not logged, or the row was removed since).
    ///
    /// The run's own id first (a planned run's row carries it), then its plan's completion, then the
    /// latest guided row under the run's title — the same keys the store's own reconciliation uses.
    func loggedWorkout(forGuidedRun run: GuidedWorkoutRunState) -> Workout? {
        guard !run.committedDayKey.isEmpty else { return nil }
        let workouts = loadDay(for: run.committedDayKey).workouts
        if let byID = workouts.first(where: { $0.id == run.sessionID }) { return byID }
        if let planID = run.plannedWorkoutID,
           let byPlan = workouts.last(where: { $0.plannedWorkoutID == planID && $0.loggedFromGuidedSession == true }) {
            return byPlan
        }
        return workouts.last { $0.loggedFromGuidedSession == true && $0.name == run.title }
    }

    /// Writes `log` onto the row a finished guided run logged (``Workout/applyRowingLog(_:)``).
    /// - Returns: false when the row cannot be found or the store refused the edit.
    func saveRowingLog(_ log: RowingLog?, forGuidedRun run: GuidedWorkoutRunState) -> Bool {
        guard var workout = loggedWorkout(forGuidedRun: run) else { return false }
        workout.applyRowingLog(log)
        return updateWorkout(workout, date: run.committedDayKey)
    }
}

/// The done screen's "Add meters and split" for a session with a rowing machine line: opens
/// ``RowingLogSheet`` for the row the run logged, and once saved offers to change it.
struct GuidedRowingButton: View {
    let run: GuidedWorkoutRunState
    var store: FernletStore
    @State private var showsSheet = false

    var body: some View {
        if run.includesRowingMachine, let logged = store.loggedWorkout(forGuidedRun: run) {
            Button {
                showsSheet = true
            } label: {
                (logged.rowingLog == nil ? Text("Add meters and split") : Text("Change meters and split"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.secondary))
            .accessibilityIdentifier("workout.guided.rowing")
            .sheet(isPresented: $showsSheet) {
                RowingLogSheet(store: store, run: run, log: logged.rowingLog)
                    .fernletSheet()
            }
        }
    }
}

/// The rowing machine's numbers for a finished guided session: the shared ``RowingLogEditor`` under
/// the sheet header, saved onto the row the run logged.
struct RowingLogSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: FernletStore
    let run: GuidedWorkoutRunState
    @State private var draft: RowingLogDraft
    @State private var showsSaveFailed = false
    @Environment(\.fernletFramedLook) private var look

    init(store: FernletStore, run: GuidedWorkoutRunState, log: RowingLog?) {
        self.store = store
        self.run = run
        _draft = State(initialValue: RowingLogDraft(log: log))
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Time and meters as the monitor shows them. The split works itself out.")
                        .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                        .foregroundStyle(look?.dim ?? Color.slate)
                        .fernletWrappingText()
                    RowingLogEditor(draft: $draft, identifier: "workout.guided.rowing")
                }
                .padding(20)
            }
            SheetSaveBar(disabled: draft.log == nil || draft.isIncomplete(allowingTimeOnly: false)) { save() }
        }
        .background((look?.paper ?? Color.parchment).ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text("Rowing machine"), onCancel: { dismiss() })
        }
        .keyboardDoneToolbar()
        .fernletPrompt("This one couldn't be saved", isPresented: $showsSaveFailed, tone: .fact) {
            FernletPromptButton("OK", role: .cancel)
        } message: {
            Text("The session isn't in your log any more, so there's nothing to add these to.")
        }
    }

    private func save() {
        guard let log = draft.log, !draft.isIncomplete(allowingTimeOnly: false) else { return }
        guard store.saveRowingLog(log, forGuidedRun: run) else {
            showsSaveFailed = true
            return
        }
        dismiss()
    }
}
