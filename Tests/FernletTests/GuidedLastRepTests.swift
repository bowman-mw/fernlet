// GuidedLastRepTests.swift
// FernletTests
//
// "How was the last rep?" in the guided runner: when it is asked, that a late answer lands on the lift it is about, and
// that last time's note comes back at the lift's next session.

import Foundation
import Testing
import FernletDomainModel
import FernletFoundation
@testable import Fernlet

@MainActor
@Suite(.serialized) struct GuidedLastRepTests {
    private typealias Run = GuidedWorkoutRunState
    private let now = Date(timeIntervalSince1970: 2_000_000_000)

    private func lift(_ name: String, sets: Int = 2, calibration: String? = nil) -> Run.Exercise {
        var tracking = Run.Tracking(targetReps: 8, askReasonOnOverride: false, easierSession: false, compoundsBefore: 0)
        tracking.selected = 40
        tracking.unitRaw = "lb"
        tracking.calibrationRaw = calibration
        return Run.Exercise(name: name, sets: sets, reps: "8", roleRaw: "main", fromCatalog: true, restSeconds: 60,
                            blockRaw: Run.BlockToken.lifting, tracking: tracking)
    }

    private func run(_ steps: [Run.Exercise]) -> Run {
        var run = Run(sessionID: UUID(), committedDayKey: "2033-05-18", intensityRaw: "moderate", title: "Push",
                      suggestionExercisesText: "", suggestionNotes: "", sessionKindRaw: "strength", exercises: steps, updatedAt: now)
        run.begin(now: now)
        return run
    }

    // MARK: When

    @Test func itIsAskedAfterTheLastSetUntilTheNextSetIsDone() {
        var run = run([lift("Bench press"), lift("Row")])
        run.markSetDone(now: now)
        #expect(run.lastRepLift == nil, "a set is left")
        run.skipRest(now: now)
        run.markSetDone(now: now)
        #expect(run.lastRepLift?.name == "Bench press" && run.currentExercise?.name == "Row")
        run.skipRest(now: now)
        run.markSetDone(now: now)
        #expect(run.lastRepLift == nil, "the next lift is under way")
        run.skipRest(now: now)
        run.markSetDone(now: now)
        #expect(run.isDone && run.lastRepLift?.name == "Row", "the last lift is asked about too")
    }

    @Test func warmUpSetsMaxAttemptsAndSkippedLiftsAreNotAskedAbout() {
        for kind in [Run.CalibrationToken.ramp, Run.CalibrationToken.attempt] {
            var run = run([lift("Squat", sets: 1, calibration: kind), lift("Row")])
            run.markSetDone(now: now)
            #expect(run.lastRepLift == nil, "\(kind)")
        }
        var skipped = run([lift("Bench press", sets: 1), lift("Row", sets: 1)])
        skipped.markSetDone(now: now)
        skipped.exercises[0].tracking?.skipped = true
        #expect(skipped.lastRepLift == nil)
        var left = run([lift("Bench press", sets: 1), lift("Row")])
        left.markSetDone(now: now)
        left.markCurrentSkipped()
        #expect(left.lastRepLift == nil, "the lift after it was skipped")
        var timed = lift("Plank", sets: 1)
        timed.holdSeconds = 30
        #expect(!timed.asksLastRep)
    }

    // MARK: Which lift

    @Test func aLateAnswerLandsOnTheLiftItIsAbout() throws {
        var run = run([lift("Bench press", sets: 1), lift("Row")])
        run.markSetDone(now: now)
        let asked = try #require(run.lastRepLift)
        run.skipRest(now: now)
        run.markSetDone(now: now)
        run.setLastRep(LastRepNote.missedHalfway.rawValue, effort: ExerciseEffort.tough.rawValue, forExercise: asked.id)
        let results = run.exercises.compactMap { GuidedRunLoadLog.result(for: $0) }
        #expect(results.map(\.lastRep) == [.missedHalfway, nil] && results.map(\.effort) == [.tough, nil])
        run.setLastRep(nil, effort: nil, forExercise: asked.id)
        #expect(run.exercises[0].tracking?.lastRepRaw == nil && run.exercises[0].tracking?.effortRaw == nil)
    }

    @Test func aRunFromBeforeOpensAndAsksNothing() throws {
        var run = run([lift("Bench press", sets: 1), lift("Row")])
        let bytes = try JSONEncoder().encode(run)
        let text = String(decoding: bytes, as: UTF8.self)
        for key in ["justDoneLift", "lastRepRaw", "previousSets"] { #expect(!text.contains(key), "\(key) is written unset") }
        #expect(try JSONDecoder().decode(Run.self, from: bytes).lastRepLift == nil)
        run.markSetDone(now: now)
        #expect(try JSONDecoder().decode(Run.self, from: JSONEncoder().encode(run)).lastRepLift?.name == "Bench press")
    }

    // MARK: Logged and shown again

    private let session: WorkoutProgram.SessionSuggestion = {
        let weight = WeightPrescription(low: 95, high: 110, suggested: 100, step: 5, unit: .lb, confidence: .low)
        let step = PrescribedExercise(name: "Bench press", sets: 1, reps: "8", role: .main, fromCatalog: true,
                                      guidance: LoadGuidance(targetReps: 8, prescription: weight, equipment: .barbell, unit: .lb))
        return WorkoutProgram.SessionSuggestion(title: "Push", timeLabel: "", kind: .strength, exercises: [step],
                                                suggestion: WorkoutSuggestion(name: "Push", exercises: step.line, notes: ""))
    }()

    /// The last lift's answer comes after the run is logged, so it goes onto the logged row, sets and line with it.
    @Test func theLastLiftsAnswerGoesOntoTheLoggedRow() throws {
        let store = makeTestStore()
        #expect(store.startGuidedRun(session))
        store.guidedMarkSetDone()
        let run = try #require(store.guidedRunState)
        let asked = try #require(run.lastRepLift)
        #expect(run.isDone && asked.name == "Bench press")
        let row = try #require(store.loggedWorkout(forGuidedRun: run))
        #expect(row.exerciseResults?.first?.lastRep == nil)

        #expect(store.saveLastRep(.missedAlmost, reps: 6, for: asked, inGuidedRun: run)?.lastRep == .missedAlmost)
        let answered = try #require(store.loggedWorkout(forGuidedRun: run))
        let result = try #require(answered.exerciseResults?.first)
        #expect(result.lastRep == .missedAlmost && result.effort == .tough && result.repsPerSet == [6])
        #expect(answered.exerciseLines.contains(result.loggedLine), "the row's line still says the old reps")
        #expect(store.saveLastRep(nil, reps: 6, for: asked, inGuidedRun: run)?.effortToken == nil)
        #expect(store.day.workouts.count == 1)
    }

    private func day(_ key: String, _ note: LastRepNote?, check: CalibrationStep? = nil) -> FernletDay {
        let result = ExerciseResult(name: "Bench press", prescribedSets: 2, targetReps: 8, selectedWeight: 40, unit: .lb,
                                    calibration: check, lastRep: note)
        return FernletDay(date: key, workouts: [Workout(
            name: "Push", type: .upper, exercises: result.loggedLine, rpe: nil, notes: "", duration: nil,
            loggedFromGuidedSession: true, intensity: .moderate, exerciseResults: [result]
        )])
    }

    @Test func onlyTheNewestSessionsNoteIsLastTimes() {
        let key = WorkoutExerciseCatalog.normalizedName("Bench press")
        let noted = [day("2026-12-01", .slow), day("2026-12-05", .missedBarely), day("2026-12-07", .easy, check: .ramp)]
        let last = GuidedRunLoadLog.previousSets(in: noted.shuffled())[key]
        #expect(last?.noteRaw == "missedBarely" && last?.reps == [8, 8] && last?.weights == [40, 40] && last?.unitRaw == "lb")
        #expect(GuidedRunLoadLog.previousSets(in: noted + [day("2026-12-09", nil)])[key] == nil, "an older note is not last time's")
    }

    @Test func theNextRunCarriesLastTimesNote() throws {
        let store = makeTestStore()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now
        let key = FernletDate.dayKey(for: yesterday)
        let workout = try #require(day(key, .missedHalfway).workouts.first)
        store.addWorkout(workout, date: key)
        #expect(store.startGuidedRun(session))
        let lift = try #require(store.guidedRunState?.exercises.first { $0.name == "Bench press" && $0.tracking != nil })
        #expect(lift.lastRepBefore?.note == .missedHalfway && lift.lastRepBefore?.nextRep == 9)
        var check = lift
        check.tracking?.calibrationRaw = Run.CalibrationToken.ramp
        #expect(check.lastRepBefore == nil, "a warm-up set has no last time")
    }

    // MARK: Never shared

    /// The note stays the person's own: what a friend or an export gets does not name it.
    @Test func nothingSharedOrExportedNamesIt() throws {
        let root = RepoRoot.url
        let files = try #require(FileManager.default.enumerator(at: root.appending(path: "App/Fernlet"), includingPropertiesForKeys: nil))
        var checked = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            let name = file.lastPathComponent
            guard name.contains("Export") || name.contains("Share") || name.contains("Sharing") else { continue }
            checked += 1
            let source = try String(contentsOf: file, encoding: .utf8)
            // Not `lastReps`: a pasted plan's reps, there long before.
            #expect(source.firstMatch(of: /[lL]astRep(?!s\b)/) == nil, "\(name)")
        }
        #expect(checked > 0)
    }
}
