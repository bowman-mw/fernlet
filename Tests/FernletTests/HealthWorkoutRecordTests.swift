import Foundation
import HealthKit
import Testing
import FernletDomainModel
@testable import HealthKitGateway
@testable import Fernlet

/// What a logged workout's Apple Health copy carries (watch plan step 4): its pauses, climb and effort, with the
/// length always the one the log shows.
@MainActor
@Suite struct HealthWorkoutRecordTests {
    private let end = Date(timeIntervalSince1970: 2_000_000_000)

    private func at(_ minutesBefore: Double) -> Date { end.addingTimeInterval(-minutesBefore * 60) }

    private func workout(pauses: [WorkoutPause]? = nil) -> Workout {
        Workout(name: "Legs", type: .fullBody, exercises: "", rpe: nil, notes: "", duration: 30, intensity: .moderate,
                completedAt: end, pauses: pauses)
    }

    /// The time Apple Health counts: the span less its pauses.
    private func counted(_ span: HealthWorkoutSpan) -> TimeInterval {
        span.end.timeIntervalSince(span.start) - span.pauses.reduce(0) { $0 + $1.duration }
    }

    // MARK: The span

    @Test func withoutAPauseTheWorkoutIsItsLength() {
        let span = HealthWorkoutSpan(end: end, seconds: 1800)
        #expect(span.start == at(30) && span.end == end)
        #expect(span.pauses.isEmpty && span.events.isEmpty)
    }

    @Test func aPauseMovesTheStartBackAndStaysOutOfTheLength() {
        let span = HealthWorkoutSpan(end: end, seconds: 1800, pauses: [
            WorkoutPause(startedAt: at(30), seconds: 300), WorkoutPause(startedAt: at(10), seconds: 60)
        ])
        #expect(span.start == at(36))
        #expect(span.pauses.map(\.start) == [at(30), at(10)])
        #expect(counted(span) == 1800)
        #expect(span.events.map(\.type) == [.pause, .resume, .pause, .resume])
        #expect(span.events.map(\.dateInterval.start) == [at(30), at(25), at(10), at(9)])
    }

    /// A length corrected to less than was recorded keeps only the pauses inside it.
    @Test func aShorterCorrectedLengthDropsThePausesBeforeIt() {
        let span = HealthWorkoutSpan(end: end, seconds: 300, pauses: [
            WorkoutPause(startedAt: at(30), seconds: 300), WorkoutPause(startedAt: at(4), seconds: 60)
        ])
        #expect(span.pauses.map(\.start) == [at(4)])
        #expect(span.start == at(6) && counted(span) == 300)
    }

    /// Pauses that overlap, or run past the finish, can't be right and are left out.
    @Test func pausesThatCannotBeRightAreLeftOut() {
        let span = HealthWorkoutSpan(end: end, seconds: 1800, pauses: [
            WorkoutPause(startedAt: at(12), seconds: 300), WorkoutPause(startedAt: at(10), seconds: 60),
            WorkoutPause(startedAt: at(1), seconds: 600), WorkoutPause(startedAt: at(20), seconds: 0)
        ])
        #expect(span.pauses.map(\.start) == [at(10)])
        #expect(counted(span) == 1800)
        #expect(HealthWorkoutSpan(end: end, seconds: -5).start == end)
    }

    // MARK: Effort and climb

    @Test func theRatingIsTheSlidersOwnNumber() throws {
        var rated = workout()
        let span = HealthWorkoutSpan(end: end, seconds: 1800)
        #expect(HealthKitService.effortSample(for: rated, span: span) == nil)
        rated.effort = 6
        let sample = try #require(HealthKitService.effortSample(for: rated, span: span))
        #expect(sample.quantity.doubleValue(for: .appleEffortScore()) == 6)
        #expect(sample.startDate == span.start && sample.endDate == end)
        #expect(sample.metadata?["fernlet.workoutID"] as? String == rated.id.uuidString)
        for outside in [0, 11, -3] {
            rated.effort = outside
            #expect(HealthKitService.effortSample(for: rated, span: span) == nil)
        }
    }

    @Test func theClimbGoesUnderHealthsOwnKeys() throws {
        var hike = workout()
        #expect(HealthKitService.makeMetadata(for: hike)[HKMetadataKeyElevationAscended] == nil)
        hike.elevationGainMeters = 210
        hike.elevationLossMeters = 0
        let metadata = HealthKitService.makeMetadata(for: hike)
        let climb = try #require(metadata[HKMetadataKeyElevationAscended] as? HKQuantity)
        #expect(climb.doubleValue(for: .meter()) == 210)
        #expect(metadata[HKMetadataKeyElevationDescended] == nil)
        #expect(metadata["fernlet.workoutID"] as? String == hike.id.uuidString)
    }

    /// The Health sheet asks to save the person's own rating (owner's yes 2026-12-19), never Apple Watch's estimate.
    @Test func theHealthSheetAsksForThePersonsOwnEffort() {
        let asked = HealthAuthorizationPresentation.writeTypeIdentifiers(for: .workoutLogging)
        #expect(asked.contains(HKQuantityTypeIdentifier.workoutEffortScore.rawValue))
        #expect(!asked.contains(HKQuantityTypeIdentifier.estimatedWorkoutEffortScore.rawValue))
        #expect(HealthKitService.writeCapability(for: HKQuantityType(.workoutEffortScore)) == .workoutLogging)
        #expect(HealthKitService.writeCapability(for: HKQuantityType(.estimatedWorkoutEffortScore)) == nil)
    }

    // MARK: The log

    @Test func aRunKeepsEachPauseForItsLog() {
        var run = GuidedWorkoutRunState(
            sessionID: UUID(), committedDayKey: "2026-12-19", intensityRaw: "moderate", title: "Legs",
            suggestionExercisesText: "", suggestionNotes: "", sessionKindRaw: "fullBody",
            exercises: [.init(name: "Squat", sets: 3, reps: "10", roleRaw: "main", fromCatalog: true, restSeconds: 90)],
            updatedAt: end)
        run.begin(now: end)
        #expect(GuidedRunDuration.pauses(of: run) == nil)
        run.pause(now: end.addingTimeInterval(60))
        run.resume(now: end.addingTimeInterval(60.2))
        #expect(run.pauses == nil, "a tap and back is no pause")
        run.pause(now: end.addingTimeInterval(100))
        run.resume(now: end.addingTimeInterval(160))
        #expect(GuidedRunDuration.pauses(of: run) == [WorkoutPause(startedAt: end.addingTimeInterval(100), seconds: 60)])
        for index in 0..<80 {
            let start = 1_000 + TimeInterval(index) * 10
            run.pause(now: end.addingTimeInterval(start))
            run.resume(now: end.addingTimeInterval(start + 5))
        }
        #expect(run.pauses?.count == GuidedWorkoutRunState.maxPauses && run.pausedSeconds == 60 + 80 * 5)
        #expect(GuidedWorkoutRunState.maxPauses == Workout.maxPauses)
    }

    @Test func aRowKeepsItsPausesAndGainsNoKeyWithout() throws {
        let plain = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(workout())) as? [String: Any])
        #expect(plain["pauses"] == nil)
        let pause = WorkoutPause(startedAt: at(10), seconds: 60)
        let row = workout(pauses: [pause, WorkoutPause(startedAt: at(5), seconds: 0)])
        #expect(row.pauses == [pause])
        let back = try JSONDecoder().decode(Workout.self, from: JSONEncoder().encode(row))
        #expect(back.pauses == [pause])
        #expect(workout(pauses: Array(repeating: pause, count: 90)).pauses?.count == Workout.maxPauses)
    }
}
