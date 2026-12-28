import FernletDomainModel
import FernletExerciseArt
import FernletLook
import FernletUI
import SwiftUI

/// The exercises of a planned workout from a coach, on the day: who it is from, every line, a way to the page of each one the coach has
/// something to say about, and what was swapped for the day.
struct CoachPlannedLines: View {
    let row: PlannedWorkout
    let dayKey: String
    let coach: String
    let store: FernletStore
    /// The workout may have been changed, for a screen that has to read its day again.
    let onChanged: () -> Void
    @State private var howTo: ExerciseHowToRequest?

    /// One line of the workout, and the stored name it starts with.
    private struct Line: Identifiable {
        let id: Int
        let text: String
        let name: String?
    }

    private var lines: [Line] {
        row.exerciseLines.enumerated().map { place, text in
            Line(id: place, text: text, name: text.range(of: " - ").map { String(text[..<$0.lowerBound]) })
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CoachFromLine(coach: coach)
            // Bounded: a plan's session holds at most `CoachPlanLimits.maxExercisesPerSession`.
            ForEach(lines) { line in
                HStack(alignment: .top, spacing: 8) {
                    words(of: line).frame(maxWidth: .infinity, alignment: .leading)
                    if let name = line.name, store.coachExercise(name, of: row, on: dayKey) != nil {
                        ExerciseHowToButton(exerciseName: name) {
                            howTo = ExerciseHowToRequest(name: name, plannedIn: PlannedExerciseSource(workoutID: row.id, dayKey: dayKey))
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
        .exerciseHowToSheet($howTo, sex: store.effectiveUserProfile.sex, preferences: store)
        // Another day than today isn't observed, so it is read again whenever a page that can change it closes.
        .onChange(of: howTo) { _, open in if open == nil { onChanged() } }
    }

    @ViewBuilder private func words(of line: Line) -> some View {
        let tempo = PlannedWorkoutRun.tempoSplit(line.text)
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: WorkoutMeasurementEntry.drawnLine(tempo?.line ?? line.text, coach: row.coach))
                .font(FernletFramedFont.body)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
            if let tempo { LiftTempoLine(tempo.tempo, style: tempo.style) }
            if let name = line.name, let original = row.coach?.insteadOf[name] {
                Text(verbatim: CoachExerciseCopy.todayInsteadOf(CoachExerciseCopy.inSentence(original, row.coach)))
                    .font(FernletFramedFont.note)
                    .foregroundStyle(WorldPalette.dim)
                    .fernletWrappingText()
            }
        }
        .accessibilityElement(children: .combine)
    }
}
