import FernletDomainModel
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// A spot, a start, and the runs and readings these suites use (watch plan step 6).
@MainActor
enum GuidedOutdoorFixture {
    typealias Run = GuidedWorkoutRunState
    nonisolated static let park = GeoPoint(45.5213, -122.6253)
    nonisolated static let start = Date(timeIntervalSince1970: 2_000_000_000)
    nonisolated static let steady = "Steady cardio - 20 min"

    static func at(_ second: TimeInterval) -> Date { start.addingTimeInterval(second) }

    /// A precise reading `east` metres along, `second` after `start`.
    static func fix(_ east: Double, _ second: TimeInterval, altitude: Double? = nil, from start: Date = start) -> WorldFix {
        WorldFix(point: park.offset(east: east, north: 0), accuracy: 5, at: start.addingTimeInterval(second), isPrecise: true,
                 altitude: altitude, verticalAccuracy: altitude == nil ? nil : 3)
    }

    static func point(_ east: Double, altitude: Double? = nil) -> RoutePoint {
        RoutePoint(park.offset(east: east, north: 0), altitude: altitude)
    }

    static func kept(_ second: TimeInterval) -> WorldWalkRecorder.Kept {
        WorldWalkRecorder.Kept(at: at(second), movingSeconds: 0, movingMetres: 0)
    }

    static func part(_ seconds: Int, pace: String = "steady", line: String = steady) -> Run.Exercise {
        Run.Exercise(name: "Steady cardio", sets: 1, reps: "\(seconds) s", roleRaw: "accessory", fromCatalog: false, restSeconds: 0,
                     holdSeconds: seconds, blockRaw: "cardio", leadInSeconds: 0,
                     segment: Run.Segment(paceRaw: pace, round: nil, rounds: nil, descriptor: line))
    }

    static func lift() -> Run.Exercise {
        Run.Exercise(name: "Squat", sets: 1, reps: "8", roleRaw: "main", fromCatalog: true, restSeconds: 60)
    }

    /// A started run of `steps`, outdoors as `outdoor`.
    static func run(_ steps: [Run.Exercise], outdoor: GuidedOutdoorActivity? = .run) -> Run {
        var run = Run(sessionID: UUID(), committedDayKey: "2033-05-18", intensityRaw: "moderate", title: "Cardio",
                      suggestionExercisesText: "", suggestionNotes: "", sessionKindRaw: "cardio", exercises: steps,
                      updatedAt: start)
        run.outdoorRaw = outdoor?.rawValue
        run.begin(now: start)
        return run
    }

    /// A session with one line per entry, as the Ready screen holds it.
    static func session(_ lines: [String], title: String = "Cardio") -> WorkoutProgram.SessionSuggestion {
        WorkoutProgram.SessionSuggestion(
            title: title, timeLabel: "", kind: .cardio,
            exercises: lines.map { PrescribedExercise(name: $0, sets: 0, reps: "", role: .accessory, fromCatalog: false) },
            suggestion: WorkoutSuggestion(name: title, exercises: lines.joined(separator: "\n"), notes: ""))
    }
}

/// The choice: when it is offered, what it suggests, and what it stands for.
@MainActor
struct GuidedOutdoorChoiceTests {
    private typealias Fixture = GuidedOutdoorFixture

    @Test func theChoiceIsAFrozenTokenAndAnOlderRunHasNone() throws {
        #expect(GuidedOutdoorActivity.allCases.map(\.rawValue) == ["run", "walk", "ride"])
        var run = Fixture.run([Fixture.part(600)])
        let saved = try JSONEncoder().encode(run)
        #expect(try JSONDecoder().decode(GuidedWorkoutRunState.self, from: saved).outdoor == .run)
        run.outdoorRaw = nil
        let older = try JSONEncoder().encode(run)
        #expect(!String(decoding: older, as: UTF8.self).contains("outdoorRaw"), "no key for a run never asked")
        #expect(try JSONDecoder().decode(GuidedWorkoutRunState.self, from: older).outdoor == nil)
        run.outdoorRaw = "skate"
        #expect(run.outdoor == nil, "a newer build's token reads as indoors")
    }

    /// The run's file is in the app group: it says that the run is outdoors and nothing about where or how far.
    @Test func theRunFileHoldsNoPlaceDistanceOrClimb() throws {
        let saved = try JSONEncoder().encode(Fixture.run([Fixture.part(600)]))
        let text = String(decoding: saved, as: UTF8.self).lowercased()
        for word in ["latitude", "longitude", "altitude", "distance", "metres", "meters", "elevation", "climb", "route"] {
            #expect(!text.contains(word), "\(word)")
        }
    }

    @Test func eachChoiceHasItsActivityAndItsFastestReading() {
        #expect(GuidedOutdoorActivity.allCases.map(\.activityType) == [.running, .walking, .cycling])
        #expect(GuidedOutdoorActivity.allCases.map(\.speedCap) == [7, 7, 22])
        #expect(GuidedOutdoorActivity.allCases.map(\.outing) == [.run, .walk, .ride])
    }

    @Test func aCardioLineThatNamesNoMachineIsOffered() {
        func offered(_ lines: [String]) -> Bool {
            GuidedOutdoorChoice.isOffered(for: Fixture.session(lines), planActivity: nil)
        }
        #expect(offered(["Steady cardio - 20 min"]))
        #expect(offered(["Intervals - 8 × 1 min hard / 1 min easy"]))
        #expect(!offered(["Rowing machine - 20 min"]))
        #expect(!offered(["Stationary bike - 20 min easy"]))
        #expect(!offered(["Treadmill run - 20 min"]), "a machine the planner never names is one all the same")
        #expect(offered(["Rowing machine - 20 min", "Steady cardio - 20 min"]), "one line outdoors is enough")
        #expect(!offered(["Mobility flow - 15 min"]))
        #expect(!offered(["Squat"]))
        #expect(!offered(["Pool swim - 30 min"]))
    }

    @Test func aPlannedOutingWithNoTimedLineIsOffered() {
        func offered(_ plan: WorkoutActivityType?) -> Bool {
            GuidedOutdoorChoice.isOffered(for: Fixture.session(["Saturday, easy"]), planActivity: plan)
        }
        for outing in [WorkoutActivityType.running, .walking, .hiking, .cycling] { #expect(offered(outing), "\(outing)") }
        for other in [WorkoutActivityType.indoorCycling, .rowing, .yoga, .swimmingPool] { #expect(!offered(other), "\(other)") }
        #expect(!offered(nil))
        #expect(!GuidedOutdoorChoice.isOffered(for: Fixture.session(["Treadmill run - 20 min"]), planActivity: .running),
                "its own line says where")
    }

    @Test func theSuggestionFollowsThePlanThenTheWords() {
        func suggested(_ lines: [String], title: String = "Cardio", plan: WorkoutActivityType? = nil) -> GuidedOutdoorActivity? {
            GuidedOutdoorChoice.suggested(for: Fixture.session(lines, title: title), planActivity: plan)
        }
        #expect(suggested(["Steady cardio - 20 min"]) == nil, "the plain line says nothing")
        #expect(suggested(["Brisk walk - 20 min"]) == .walk)
        #expect(suggested(["Easy run - 20 min"]) == .run)
        #expect(suggested(["Bike cardio - 20 min"]) == .ride)
        #expect(suggested(["Walk and run - 20 min"]) == nil, "both named: the person says")
        #expect(suggested(["Steady cardio - 20 min"], title: "Long run") == .run)
        #expect(suggested(["Steady cardio - 20 min"], plan: .hiking) == .walk)
        #expect(suggested(["Easy run - 20 min"], plan: .cycling) == .ride)
        #expect(suggested(["Treadmill walk - 20 min"]) == nil, "not offered, so nothing to suggest")
    }
}

/// When a run listens, and which readings it keeps.
@MainActor
struct GuidedOutdoorGateTests {
    private typealias Fixture = GuidedOutdoorFixture
    private func at(_ second: TimeInterval) -> Date { Fixture.at(second) }

    /// The claim runs from the start, a lift before the cardio included, to the end of the last cardio part.
    @Test func theClaimLastsFromTheStartToTheLastCardioPart() {
        var run = Fixture.run([Fixture.lift(), Fixture.part(600), Fixture.lift()])
        #expect(GuidedOutdoorGate.wantsClaim(run) && !GuidedOutdoorGate.isOnMeasuredPart(run))
        run.markSetDone(now: at(60))
        #expect(GuidedOutdoorGate.wantsClaim(run) && GuidedOutdoorGate.isOnMeasuredPart(run))
        run.pause(now: at(90))
        #expect(GuidedOutdoorGate.wantsClaim(run), "a pause keeps it")
        run.markSetDone(now: at(700))
        #expect(!GuidedOutdoorGate.wantsClaim(run), "only a lift left")

        #expect(!GuidedOutdoorGate.wantsClaim(Fixture.run([Fixture.part(600)], outdoor: nil)), "never indoors")
        var done = Fixture.run([Fixture.part(600)])
        done.markSetDone(now: at(600))
        #expect(!GuidedOutdoorGate.wantsClaim(done))
    }

    @Test func aReadingCountsOnlyDuringItsPart() {
        var run = Fixture.run([Fixture.lift(), Fixture.part(600), Fixture.lift()])
        #expect(!GuidedOutdoorGate.keepsReading(run, at: at(10)), "a lift")
        run.markSetDone(now: at(60))
        #expect(!GuidedOutdoorGate.keepsReading(run, at: at(59)), "taken before the part, handed over late")
        #expect(GuidedOutdoorGate.keepsReading(run, at: at(60)))
        #expect(GuidedOutdoorGate.keepsReading(run, at: at(660)))
        #expect(!GuidedOutdoorGate.keepsReading(run, at: at(661)), "its time is over")
        run.outdoorRaw = nil
        #expect(!GuidedOutdoorGate.keepsReading(run, at: at(100)))
    }

    @Test func aPauseDropsReadingsThenAndLate() {
        var run = Fixture.run([Fixture.part(600)])
        run.pause(now: at(100))
        #expect(!GuidedOutdoorGate.keepsReading(run, at: at(120)))
        run.resume(now: at(200))
        #expect(!GuidedOutdoorGate.keepsReading(run, at: at(150)), "taken in the pause, handed over after it")
        #expect(GuidedOutdoorGate.keepsReading(run, at: at(201)))
        #expect(GuidedOutdoorGate.keepsReading(run, at: at(700)), "the part ends as much later")
    }

    /// A planned "Running" is one step marked done: the whole run counts, however long.
    @Test func aRunWithNoCardioPartsCountsWhole() {
        var step = Fixture.lift()
        step.sets = 0
        var run = Fixture.run([step])
        #expect(GuidedOutdoorGate.wantsClaim(run) && GuidedOutdoorGate.isOnMeasuredPart(run))
        #expect(GuidedOutdoorGate.keepsReading(run, at: at(9_000)))
        #expect(!GuidedOutdoorGate.keepsReading(run, at: at(-5)))
        run.pause(now: at(9_100))
        #expect(!GuidedOutdoorGate.keepsReading(run, at: at(9_101)))
    }

    /// A part on a machine beside an outdoor part: only the outdoor one listens.
    @Test func aPartOnAMachineIsNotMeasured() {
        let run = Fixture.run([Fixture.part(300, line: "Rowing machine - 5 min"), Fixture.part(300)])
        #expect(GuidedOutdoorGate.wantsClaim(run) && !GuidedOutdoorGate.keepsReading(run, at: at(10)))
    }
}

/// What the readings add up to.
@MainActor
struct GuidedOutdoorSummaryTests {
    private typealias Fixture = GuidedOutdoorFixture
    private typealias Line = (points: [RoutePoint], kept: [WorldWalkRecorder.Kept])
    private func at(_ second: TimeInterval) -> Date { Fixture.at(second) }

    /// A point every ten metres, one kept at each of `seconds`, `altitudes` up when given.
    private func line(_ seconds: [TimeInterval], altitudes: [Double?] = []) -> Line {
        let points = seconds.indices.map { index in
            Fixture.point(Double(index) * 10, altitude: altitudes.indices.contains(index) ? altitudes[index] : nil)
        }
        return (points, seconds.map(Fixture.kept))
    }

    private func summary(_ line: Line, _ run: GuidedWorkoutRunState) -> GuidedOutdoorSummary? {
        GuidedOutdoorSummary.make(points: line.points, kept: line.kept, state: run)
    }

    @Test func eachPartHasItsShareAndTheyAddUp() throws {
        var run = Fixture.run([Fixture.part(60, pace: "hard"), Fixture.part(60, pace: "easy")])
        run.markSetDone(now: at(60))
        run.markSetDone(now: at(120))
        let made = try #require(summary(line([0, 30, 55, 65, 90, 115]), run))
        #expect(abs(made.metres - 50) < 0.1)
        let hard = try #require(made.parts[run.exercises[0].id])
        let easy = try #require(made.parts[run.exercises[1].id])
        #expect(abs(hard.metres - 20) < 0.1)
        #expect(abs(easy.metres - 30) < 0.1, "the step into it is its own")
        #expect(made.climb == nil && made.descent == nil && hard.climb == nil, "no heights")
        let logged = try #require(GuidedRunTimedLog.cardioParts(of: run, measured: made.parts))
        #expect(logged.map(\.distanceMeters) == [hard.metres, easy.metres])
        #expect(logged.map(\.seconds) == [60, 60])
    }

    /// The distance across a pause is not the run's, however far the person went during it.
    @Test func aStepAcrossAPauseAddsNothing() throws {
        var run = Fixture.run([Fixture.part(600)])
        run.pause(now: at(25))
        run.resume(now: at(45))
        run.markSetDone(now: at(620))
        let made = try #require(summary(line([0, 10, 20, 50, 60]), run))
        #expect(abs(made.metres - 30) < 0.1)
    }

    @Test func aLiftBetweenTwoPartsIsNoDistance() throws {
        var run = Fixture.run([Fixture.part(60), Fixture.lift(), Fixture.part(60)])
        run.markSetDone(now: at(60))
        run.markSetDone(now: at(300))
        run.markSetDone(now: at(360))
        let made = try #require(summary(line([0, 30, 305, 330]), run))
        #expect(abs(made.metres - 20) < 0.1)
        #expect(made.parts.count == 2)
        #expect(made.parts.values.allSatisfy { abs($0.metres - 10) < 0.1 })
    }

    /// Lost signal within a part: the line goes straight on, as a map walk's does.
    @Test func aGapWithinAPartStillCounts() throws {
        let made = try #require(summary(line([0, 10, 200, 210]), Fixture.run([Fixture.part(600)])))
        #expect(abs(made.metres - 30) < 0.1)
    }

    @Test func climbNeedsHalfTheHeights() throws {
        let run = Fixture.run([Fixture.part(600)])
        let seconds = (0..<20).map { TimeInterval($0 * 10) }
        let hill: [Double?] = (0..<20).map { Double($0) * 2 }
        let up = try #require(summary(line(seconds, altitudes: hill), run))
        let climbed = try #require(up.climb)
        #expect(climbed > 30 && climbed <= 38 && up.descent == 0)
        #expect(up.parts.values.first?.climb == climbed)
        let sparse: [Double?] = hill.enumerated().map { $0.offset % 3 == 0 ? $0.element : nil }
        let unknown = try #require(summary(line(seconds, altitudes: sparse), run))
        #expect(unknown.climb == nil && unknown.descent == nil && unknown.metres > 0)
    }

    /// A lift ridden up during a pause is no climb: each stretch is measured on its own.
    @Test func theHeightGainedInAPauseIsNoClimb() throws {
        var run = Fixture.run([Fixture.part(600)])
        run.pause(now: at(45))
        run.resume(now: at(85))
        let made = try #require(summary(line([0, 10, 20, 30, 40, 90, 100, 110, 120, 130],
                                             altitudes: [5, 5, 5, 5, 5, 80, 80, 80, 80, 80]), run))
        #expect(made.climb == 0 && made.descent == 0)
    }

    @Test func tooLittleToGoOnIsNothing() {
        var run = Fixture.run([Fixture.part(600)])
        #expect(summary(line([]), run) == nil)
        #expect(summary(line([0]), run) == nil)
        #expect(GuidedOutdoorSummary.make(points: line([0, 10]).points, kept: [], state: run) == nil)
        run.pause(now: at(5))
        run.resume(now: at(15))
        #expect(summary(line([0, 20]), run) == nil, "no step that counts")
    }

    /// A saved line keeps heights only when every point has one, so a missing one takes its nearest neighbour's.
    @Test func missingHeightsAreFilledBeforeSaving() {
        func heights(_ altitudes: [Double?]) -> [Double?] {
            let points = altitudes.enumerated().map { Fixture.point(Double($0.offset) * 10, altitude: $0.element) }
            return GuidedOutdoorSummary.filledHeights(points).map(\.altitude)
        }
        #expect(heights([nil, 4, nil, nil, 9, 12]) == [4, 4, 4, 9, 9, 12])
        #expect(heights([7, 8, nil]) == [7, 8, 8])
        #expect(heights([7, nil, nil]) == [nil, nil, nil], "fewer than half are known")
        #expect(heights([]).isEmpty)
    }
}

/// The director over a fake phone: the claim, the sealed copy, and what drops a line.
@MainActor
struct GuidedOutdoorDirectorTests {
    private typealias Fixture = GuidedOutdoorFixture

    /// What the director asked of the phone.
    @MainActor
    private final class Phone {
        var holds = false
        var isActive = true
        var isDecoy = false
        var isLocked = false
        var now = Fixture.start
        var claims = 0
        var sealed: [UUID: Data] = [:]
        var writes = 0

        func director(_ recorder: WorldWalkRecorder) -> GuidedOutdoorDirector {
            GuidedOutdoorDirector(recorder: recorder, seams: .init(
                claim: {
                    self.holds = true
                    self.claims += 1
                },
                release: { self.holds = false }, holdsClaim: { self.holds }, isAppActive: { self.isActive },
                now: { self.now }, isDecoy: { self.isDecoy },
                readCheckpoint: { id in
                    if self.isLocked { throw WorldMapVault.VaultError.keyUnavailable }
                    return self.sealed[id]
                },
                writeCheckpoint: { data, id in
                    self.writes += 1
                    self.sealed = [id: data]
                },
                removeCheckpoint: { self.sealed = [:] }))
        }
    }

    /// A drive during a pause: the first reading after it joins at once, and the drive adds no distance.
    @Test func aDriveDuringAPauseNeitherCountsNorBlocksTheRest() {
        let phone = Phone(), recorder = WorldWalkRecorder()
        let director = phone.director(recorder)
        var run = Fixture.run([Fixture.part(1_200)])
        director.runChanged(to: run)
        walk(director, run, to: 60)
        run.pause(now: Fixture.at(65))
        director.runChanged(to: run)
        run.resume(now: Fixture.at(185))
        director.runChanged(to: run)
        for step in 0...3 { director.record(Fixture.fix(9_000 + Double(step) * 20, 190 + Double(step) * 10), in: run) }
        #expect(isAbout(director.metres, 180))
    }

    /// Walks along from `first` second to `last`, 20 m every ten seconds.
    private func walk(_ director: GuidedOutdoorDirector, _ run: GuidedWorkoutRunState, from first: Int = 0, to last: Int) {
        for second in stride(from: first, through: last, by: 10) {
            director.record(Fixture.fix(Double(second) * 2, TimeInterval(second)), in: run)
        }
    }

    private func isAbout(_ metres: Double?, _ expected: Double) -> Bool {
        metres.map { abs($0 - expected) < 0.5 } ?? false
    }

    @Test func aRunIndoorsNeverClaims() {
        let phone = Phone(), recorder = WorldWalkRecorder()
        let director = phone.director(recorder)
        director.runChanged(to: Fixture.run([Fixture.part(600)], outdoor: nil))
        #expect(phone.claims == 0 && !recorder.isRecording && director.tracedRunID == nil)
    }

    @Test func theClaimIsTakenOnlyInFrontAndGivenBackAfterTheLastPart() {
        let phone = Phone(), recorder = WorldWalkRecorder()
        let director = phone.director(recorder)
        var run = Fixture.run([Fixture.part(600), Fixture.lift()], outdoor: .ride)
        phone.isActive = false
        director.runChanged(to: run)
        #expect(!phone.holds, "background location begins in front")
        phone.isActive = true
        director.runChanged(to: run)
        director.runChanged(to: run)
        #expect(phone.holds && phone.claims == 1)
        #expect(recorder.isRecordingRide && recorder.keepsHeight)
        walk(director, run, to: 50)
        #expect(isAbout(director.metres, 100))
        run.markSetDone(now: Fixture.at(600))
        director.runChanged(to: run)
        #expect(!phone.holds && recorder.points.count == 6, "the line waits for the finish")
        director.record(Fixture.fix(900, 610), in: run)
        #expect(recorder.points.count == 6)
    }

    /// The metres shown are the log's: both leave a pause out.
    @Test func theMetresShownAreTheMetresLogged() throws {
        let phone = Phone()
        let director = phone.director(WorldWalkRecorder())
        var run = Fixture.run([Fixture.part(600)])
        director.runChanged(to: run)
        #expect(director.metres == nil, "still finding")
        walk(director, run, to: 60)
        run.pause(now: Fixture.at(65))
        director.runChanged(to: run)
        walk(director, run, from: 70, to: 100)
        #expect(phone.holds && isAbout(director.metres, 120), "still held, standing still")
        run.resume(now: Fixture.at(105))
        director.runChanged(to: run)
        walk(director, run, from: 110, to: 150)
        let shown = try #require(director.metres)
        run.markSetDone(now: Fixture.at(650))
        director.runChanged(to: run)
        let trace = try #require(director.take(for: run))
        let made = try #require(GuidedOutdoorSummary.make(points: trace.points, kept: trace.kept, state: run))
        #expect(abs(made.metres - shown) < 0.001 && isAbout(shown, 200))
        #expect(director.take(for: run) == nil, "taken once")
        #expect(phone.sealed.isEmpty && director.metres == nil)
    }

    @Test func halfAnHourOfNothingGivesTheClaimBack() {
        let phone = Phone(), recorder = WorldWalkRecorder()
        let director = phone.director(recorder)
        var run = Fixture.run([Fixture.lift(), Fixture.part(6_000)])
        director.runChanged(to: run)
        phone.now = Fixture.at(1_500)
        run.markSetDone(now: phone.now)
        phone.isActive = false
        director.runChanged(to: run)
        #expect(!director.releaseIfIdle(at: Fixture.at(1_900)), "the run moved, so a long lift is no reason to let go")
        director.record(Fixture.fix(0, 1_510), in: run)
        director.record(Fixture.fix(20, 1_520), in: run)
        #expect(!director.releaseIfIdle(at: Fixture.at(3_319)) && phone.holds)
        #expect(director.releaseIfIdle(at: Fixture.at(3_320)) && !phone.holds)
        #expect(recorder.points.count == 2 && phone.sealed[run.sessionID] != nil, "the line stays")
        phone.now = Fixture.at(3_400)
        run.pause(now: phone.now)
        director.runChanged(to: run)
        #expect(!phone.holds, "not from the Lock Screen")
        phone.isActive = true
        director.runChanged(to: run)
        #expect(phone.holds)
    }

    @Test func theLineIsSealedAboutOnceAMinute() {
        let phone = Phone()
        let director = phone.director(WorldWalkRecorder())
        let run = Fixture.run([Fixture.part(600)])
        director.runChanged(to: run)
        director.record(Fixture.fix(0, 0), in: run)
        #expect(phone.writes == 0, "one point is no line")
        walk(director, run, from: 10, to: 60)
        #expect(phone.writes == 1)
        walk(director, run, from: 70, to: 130)
        #expect(phone.writes == 3)
    }

    /// Fernlet closed and opened again: the run goes on from its sealed line, and no other run ever does.
    @Test func aRelaunchGoesOnFromTheSealedLine() {
        let phone = Phone(), run = Fixture.run([Fixture.part(600)])
        let before = phone.director(WorldWalkRecorder())
        before.runChanged(to: run)
        walk(before, run, to: 10)

        let recorder = WorldWalkRecorder()
        let after = phone.director(recorder)
        phone.isLocked = true
        after.runChanged(to: run)
        #expect(!recorder.isRecording && phone.sealed[run.sessionID] != nil, "not written over before it can be read")
        phone.isLocked = false
        after.runChanged(to: run)
        #expect(recorder.points.count == 2 && isAbout(after.metres, 20))
        walk(after, run, from: 20, to: 30)
        #expect(isAbout(after.metres, 60))

        let other = Fixture.run([Fixture.part(600)])
        after.runChanged(to: other)
        #expect(recorder.points.isEmpty && after.tracedRunID == other.sessionID && phone.sealed.isEmpty)
    }

    /// A copy with fewer than two points, or one that can't be read, is no line to go on from: the run starts fresh.
    @Test func aCopyThatCantBeReadStartsFresh() {
        let phone = Phone(), recorder = WorldWalkRecorder()
        let run = Fixture.run([Fixture.part(600)])
        phone.sealed[run.sessionID] = Data("not a line".utf8)
        let director = phone.director(recorder)
        director.runChanged(to: run)
        #expect(recorder.isRecording && recorder.points.isEmpty && director.metres == nil)
    }

    /// A finish on the Lock Screen that launched Fernlet: the log reads the sealed line.
    @Test func aFinishAfterAColdLaunchReadsTheSealedLine() {
        let phone = Phone()
        var run = Fixture.run([Fixture.part(600)])
        let before = phone.director(WorldWalkRecorder())
        before.runChanged(to: run)
        walk(before, run, to: 10)
        run.markSetDone(now: Fixture.at(600))
        let after = phone.director(WorldWalkRecorder())
        after.runChanged(to: run)
        #expect(phone.claims == 1, "a finished run claims nothing")
        #expect(after.take(for: run)?.points.count == 2 && phone.sealed.isEmpty)
    }

    @Test func givingUpOrClearingLeavesNothing() {
        let phone = Phone(), recorder = WorldWalkRecorder()
        let director = phone.director(recorder)
        let run = Fixture.run([Fixture.part(600)])
        var givenUp = run
        givenUp.end(now: Fixture.at(40))
        for ending in [nil, givenUp] {
            director.runChanged(to: run)
            walk(director, run, to: 30)
            #expect(!phone.sealed.isEmpty && phone.holds)
            director.runChanged(to: ending)
            #expect(!recorder.isRecording && phone.sealed.isEmpty && !phone.holds && director.metres == nil)
        }
    }

    /// A decoy opening or closing drops the line, and the rest of that run isn't logged as if it were all of it. A run
    /// started in a decoy is measured, and sealed nowhere.
    @Test func aDecoyDropsTheLineAndSealsNothing() {
        let phone = Phone(), recorder = WorldWalkRecorder()
        let director = phone.director(recorder)
        let run = Fixture.run([Fixture.part(600)])
        director.runChanged(to: run)
        walk(director, run, to: 30)
        phone.isDecoy = true
        director.decoyChanged(during: run)
        #expect(!recorder.isRecording && phone.sealed.isEmpty && !phone.holds)
        director.runChanged(to: run)
        #expect(!recorder.isRecording && !phone.holds)
        let writes = phone.writes

        let decoys = Fixture.run([Fixture.part(600)])
        director.runChanged(to: decoys)
        walk(director, decoys, to: 130)
        #expect(isAbout(director.metres, 260) && phone.writes == writes)
        phone.isDecoy = false
        director.decoyChanged(during: decoys)
        director.runChanged(to: decoys)
        #expect(!recorder.isRecording && director.take(for: decoys) == nil)
    }

    @Test func losingLocationKeepsTheLineSoFar() {
        let phone = Phone(), recorder = WorldWalkRecorder()
        let director = phone.director(recorder)
        let run = Fixture.run([Fixture.part(600)])
        director.runChanged(to: run)
        walk(director, run, to: 30)
        phone.holds = false
        director.locationLost()
        #expect(recorder.points.count == 4 && phone.writes == 2)
        director.runChanged(to: run)
        #expect(phone.holds, "asked for again at the next change in front")
    }
}
