import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// Pins prescribed drop sets' plan half (the owner, 2026-12-21): the frozen cue and how it is read back
/// beside a superset's, the drop's weight, its time (no rest before it), and today's plan file keeping it.
@MainActor
struct WorkoutDropSetTests {

    func lift(_ name: String, drop: WorkoutDropSet? = nil, superset: String? = nil) -> PrescribedExercise {
        PrescribedExercise(name: name, sets: 3, reps: "6-8", role: .accessory, fromCatalog: true,
                           restSecondsOverride: 90, superset: superset, dropSet: drop)
    }

    @Test func theLineCarriesTheDropBeforeTheSupersetCue() {
        let step = lift("Hip adduction machine", drop: WorkoutDropSet(), superset: "A")
        #expect(step.line == "Hip adduction machine - 3 x 6-8 (drop set: 50%, to failure) (superset A)")
        #expect(lift("Leg curl", drop: WorkoutDropSet(weightPercent: 60, reps: 8)).line
                == "Leg curl - 3 x 6-8 (drop set: 60%, 8 reps)")
    }

    @Test func theCueIsReadBack() {
        let line = "Hip adduction machine - 3 x 6-8 (drop set: 50%, to failure) (superset A)"
        #expect(WorkoutDropSet.prescribed(inLine: line) == WorkoutDropSet())
        #expect(WorkoutSupersets.label(inLine: line) == "A")
        #expect(WorkoutDropSet.prescribed(inLine: "Leg curl - 3 x 12 (Drop Set: 70 %, 10 reps)")
                == WorkoutDropSet(weightPercent: 70, reps: 10))
        #expect(WorkoutDropSet.prescribed(inLine: "Leg curl - 3 x 12 (RPE 8)") == nil)
        #expect(WorkoutDropSet.removingCue(WorkoutSupersets.removingCue(line)) == "Hip adduction machine - 3 x 6-8")
    }

    @Test func aDropIsKeptWithinItsRange() {
        #expect(WorkoutDropSet(weightPercent: 5).weightPercent == 30)
        #expect(WorkoutDropSet(weightPercent: 100).weightPercent == 90)
        #expect(WorkoutDropSet(reps: 0).reps == 1)
    }

    @Test func theDropWeightRoundsDownToTheGearsStep() {
        #expect(WorkoutDropSet().weight(after: 95, step: 5) == 45)
        #expect(WorkoutDropSet().weight(after: 5, step: 5) == 5)
    }

    @Test func aDropAddsItsSecondsToEachSetWithNoRest() {
        let plain = WorkoutSessionTime.seconds(of: [lift("Leg curl")], goal: .strength)
        let dropped = WorkoutSessionTime.seconds(of: [lift("Leg curl", drop: WorkoutDropSet())], goal: .strength)
        #expect(dropped - plain == 3 * WorkoutDropSet.dropSeconds)
    }

    @Test func theOwnersHipSupersetTakesItsRounds() {
        let steps = [lift("Hip adduction machine", drop: WorkoutDropSet(), superset: "A"),
                     lift("Hip abduction machine", drop: WorkoutDropSet(), superset: "A")]
        // Three rounds of (45 + 30 drop) + 10 switch + (45 + 30 drop), two round rests of 90.
        #expect(WorkoutSessionTime.seconds(of: steps, goal: .strength) == 3 * 160 + 2 * 90)
    }

    @Test func todaysPlanFileKeepsTheDrop() throws {
        let stored = GuidedPlanRecord.StoredStep(lift("Leg curl", drop: WorkoutDropSet(weightPercent: 60, reps: 8)))
        let data = try JSONEncoder().encode(stored)
        let back = try JSONDecoder().decode(GuidedPlanRecord.StoredStep.self, from: data).step
        #expect(back.dropSet == WorkoutDropSet(weightPercent: 60, reps: 8))
        #expect(GuidedPlanRecord.StoredStep(lift("Leg curl")).step.dropSet == nil)
    }
}
