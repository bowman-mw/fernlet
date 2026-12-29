@testable import Fernlet
@testable import FernletCoachPairing
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing

/// The finished workouts of a check-in, and what never gets into one.
@MainActor
@Suite(.serialized, .coachMeetingOn) struct CoachCheckInWorkoutsTests {
    private typealias Bench = CheckInFactsBench
    private typealias Exercise = CheckIn.Exercise

    private func exercises(_ workout: Workout) throws -> [Exercise] {
        let bench = try Bench()
        bench.store.addWorkout(workout, date: Bench.key(19))
        let made = try bench.gather().workouts
        #expect(try made.map(\.day) == [CheckInSamples.day(19)] && made.map(\.id) == [workout.id] && made.map(\.title) == [workout.name])
        return try #require(made.first).exercises
    }

    // MARK: Lines

    @Test("What was recorded set by set goes as it was recorded")
    func results() throws {
        let results = [ExerciseResult(name: "Back squat", prescribedSets: 3, targetReps: 8, selectedWeight: 100, unit: .kg, actualReps: [8, 8, 6]),
                       ExerciseResult(name: "Push-up", prescribedSets: 2, targetReps: 12)]
        let made = try exercises(Bench.workout("Legs", results.map(\.loggedLine), results: results)), weight = try CheckInSamples.amount(100_000, .kilogram)
        #expect(made == [Exercise(name: "Back squat", sets: [8, 8, 6].map { .init(reps: $0, weight: weight) }),
                         Exercise(name: "Push-up", sets: [.init(reps: 12), .init(reps: 12)])])
    }

    @Test("The same exercise twice keeps the sets of each")
    func twice() throws {
        let results = [5, 10].map { ExerciseResult(name: "Row", prescribedSets: 1, targetReps: $0) }
        #expect(try exercises(Bench.workout("Back", results.map(\.loggedLine), results: results)).map(\.sets) == [[.init(reps: 5)], [.init(reps: 10)]])
    }

    @Test("Plain lines are read for sets, holds and minutes, and what can't be read goes as it was typed")
    func lines() throws {
        let made = try exercises(Bench.workout("Mixed", ["Bench press - 3 x 8 @ 135 lb (RPE 7)", "Plank - 2 x 30 s", "Rowing machine - 12 min", "Easy stretching"]))
        let press = Exercise.Set(reps: 8, weight: try CheckInSamples.amount(135_000, .pound))
        #expect(made == [Exercise(name: "Bench press", sets: [press, press, press]), Exercise(name: "Plank", sets: [.init(seconds: 30), .init(seconds: 30)]),
                         Exercise(name: "Rowing machine", sets: [.init(seconds: 720)]), Exercise(name: "Easy stretching")])
    }

    @Test("A skipped exercise is said to be, and warm-up sets stay out")
    func skipped() throws {
        let warmUp = "Back squat - 1 x 8 @ 45 lb \(WorkoutWarmUpSets.rampLineTag)"
        try #require(WorkoutWarmUpSets.isRampLine(warmUp))
        #expect(try exercises(Bench.workout("Legs", [warmUp, "Leg press - skipped"])) == [Exercise(name: "Leg press", isSkipped: true)])
    }

    @Test("They go by the hour, with the minutes if there are any that can be right")
    func order() throws {
        let bench = try Bench()
        var late = Bench.workout("Late", ["Run"], minutes: 0), early = Bench.workout("Early", ["Row"])
        (late.completedAt, early.completedAt) = (bench.now.addingTimeInterval(3_600), bench.now)
        bench.store.addWorkout(late, date: Bench.key(20))
        bench.store.addWorkout(early, date: Bench.key(20))
        bench.store.addWorkout(Bench.workout("Long ago", ["Row"]), date: Bench.key(6))
        let made = try bench.gather().workouts
        #expect(made.map(\.title) == ["Early", "Late"] && made.map(\.minutes) == [40, nil] && made.allSatisfy { $0.plan == nil && $0.planDay == nil })
    }

    @Test("A workout another app saved to Apple Health goes, and is marked on the phone only")
    func fromAppleHealth() throws {
        let bench = try Bench()
        var other = Bench.workout("Morning run", ["Run"]), ours = Bench.workout("Legs", ["Squat"])
        (other.healthKitUUID, ours.healthKitUUID, ours.healthKitAuthored) = (UUID(), UUID(), true)
        bench.store.addWorkout(other, date: Bench.key(19))
        bench.store.addWorkout(ours, date: Bench.key(19))
        let facts = try bench.gather()
        #expect(Set(facts.workouts.map(\.id)) == [other.id, ours.id] && facts.healthWorkouts == [other.id])
    }

    // MARK: From the coach's plan

    private func receipt(_ row: UUID, plan: UUID, day: Int, isVouchedFor: Bool? = true) -> CoachLinkReceipt {
        CoachLinkReceipt(digest: UUID().uuidString, kind: .plan, contentID: plan, title: "", coachID: Bench.coachID, isFromPairedCoach: isVouchedFor, coachName: "Sam",
                         savedAt: Date(), rows: [CoachLinkReceiptRow(slot: CoachLinkSlot(day: day, session: 0), rowID: row, dayKey: Bench.key(20), written: "", sent: "")])
    }

    @Test("A workout of the coach's plan that is done says which plan, which day and what was swapped")
    func fromPlan() throws {
        let bench = try Bench(), plan = UUID(), swapped = PlannedWorkoutCoach(id: Bench.coachID, insteadOf: ["Leg press": "Goblet squat"])
        let planned = Bench.planned("Leg press - 3 x 10\nPlank - 2 x 30 s", coach: swapped)
        try bench.store.coachLinkInbox.update { $0.receipts = [receipt(UUID(), plan: UUID(), day: 1), receipt(planned.id, plan: plan, day: 3)] }
        bench.store.planWorkout(planned, date: Bench.key(20))
        bench.store.completePlannedWorkout(planned, date: Bench.key(20))
        #expect(bench.store.day.plannedWorkouts.isEmpty)
        let made = try #require(try bench.gather().workouts.first)
        #expect(made.plan == plan && made.planDay == 2, "days are counted from zero")
        #expect(made.exercises.map(\.name) == ["Leg press", "Plank"] && made.exercises.map(\.insteadOf) == ["Goblet squat", nil])
        #expect(try CheckInDraftSamples.read(bench.gather(), CoachCheckInChoices()).checkIn.workouts == [made])
        #expect(try bench.gather().savedPlans.contains(plan))
    }

    @Test("A plan nobody vouched for isn't named, and neither is anyone else's")
    func notFromPlan() throws {
        let bench = try Bench(), pasted = Bench.planned("Row - 3 x 10", coach: PlannedWorkoutCoach(id: Bench.coachID))
        let strangers = Bench.planned("Row - 3 x 10", coach: PlannedWorkoutCoach(id: UUID()))
        let own = Bench.planned("Row - 3 x 10", coach: nil)
        try bench.store.coachLinkInbox.update { $0.receipts = [receipt(pasted.id, plan: UUID(), day: 1, isVouchedFor: nil)] }
        for planned in [pasted, strangers, own] {
            bench.store.planWorkout(planned, date: Bench.key(20))
            bench.store.completePlannedWorkout(planned, date: Bench.key(20))
        }
        let facts = try bench.gather()
        #expect(facts.workouts.count == 3 && facts.workouts.allSatisfy { $0.plan == nil && $0.planDay == nil } && facts.savedPlans.isEmpty)
        #expect(try bench.store.coachBook.checkIns(for: bench.coach.id).done.map(\.workout) == [pasted.id])
    }

    @Test("A count that can't be right stays out, and the rest still goes")
    func oddCounts() throws {
        let odd = ExerciseResult(name: "Row", prescribedSets: 3, targetReps: 8, actualReps: [8, 20_000, -1])
        let bench = try Bench()
        bench.store.addWorkout(Bench.workout("Back", [odd.loggedLine], results: [odd]), date: Bench.key(19))
        let read = try CheckInDraftSamples.read(bench.gather(), CoachCheckInChoices())
        #expect(read.checkIn.workouts?.first?.exercises.first?.sets.map(\.reps).first == 8 && !read.text.contains("20000"))
    }

    // MARK: What never goes

    @Test("The journal, notes, and who came along are never in it, with every switch on")
    func never() throws {
        let bench = try Bench(), store = bench.store
        store.addJournal(text: "Secret-journal", tag: .hard, date: Bench.key(19))
        store.addJournal(text: "Secret-today", tag: .hard, date: Bench.key(20))
        store.setSleep(hours: 7, quality: .poor, note: "Secret-sleep", date: Bench.key(19))
        try bench.eat("Soup", on: 19, note: "Secret-meal")
        store.addWorkout(Bench.workout("Walk", ["Walk - 40 min"], notes: "Secret-workout", cameAlong: ["Secret-dog"], walkedWith: ["Secret-friend"]), date: Bench.key(19))
        store.setBottleCount(2, date: Bench.key(19))
        store.settings.userProfile.age = 47
        store.settings.userProfile.weightPounds = 165
        store.settings.workoutProfile.injuryAreas = [.knee: .severe]
        store.settings.workoutProfile.injuryNotes = "Since May"
        let text = try CheckInDraftSamples.read(bench.gather(), { var all = CheckInDraftSamples.choices(); all.pickedAreas = Set(BodyArea.allCases); return all }())
        #expect(Set(text.checkIn.sentParts) == CheckInDraftSamples.everything, "every part has something in it")
        #expect(!text.text.contains("Secret") && !text.text.contains("poor") && !text.text.contains("hard"))
        #expect(!text.text.contains(bench.coach.id.uuidString) && !text.text.contains(Bench.coachID.uuidString))
    }

    @Test("Notes of a planned workout without exercises never go once it is done")
    func plannedNotes() throws {
        let bench = try Bench(), planned = Bench.planned("", coach: nil, notes: "Secret-plan")
        bench.store.planWorkout(planned, date: Bench.key(20))
        bench.store.completePlannedWorkout(planned, date: Bench.key(20))
        let read = try CheckInDraftSamples.read(bench.gather(), CoachCheckInChoices())
        #expect(read.checkIn.workouts?.count == 1 && !read.text.contains("Secret"))
    }
}
