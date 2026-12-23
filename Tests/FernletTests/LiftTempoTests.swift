// LiftTempoTests.swift
// FernletTests
//
// Pins a lift's tempo (roadmap N15, the owner's picks of 2026-12-21 and 12-22): what an imported plan's words become,
// what is left alone, how every bundled lift is marked, the clock the watch counts with, and that the plan, the run and
// "Remove tempo" agree about it.

import Foundation
import Testing
@testable import Fernlet
@testable import FernletDomainModel

@MainActor
struct LiftTempoTests {
    private static func line(_ guidance: String, name: String = "Goblet squat", reps: String = "10") -> String {
        CoachExercise(name: name, sets: 3, reps: reps, guidance: guidance).line
    }

    private static func tempo(_ text: String) throws -> LiftTempo { try #require(LiftTempo(text: text)) }

    /// The first day's exercises of a plan pasted as text.
    private static func pasted(_ text: String) throws -> [CoachExercise] {
        let found = try #require(CoachPlanTextReader.read(text, today: Date(timeIntervalSince1970: 1_797_000_000), calendar: .current))
        return found.plan.days.first?.sessions.first?.exercises ?? []
    }

    // MARK: - Reading a plan

    @Test(arguments: [
        ("3-1-1-0", "tempo 3-1-1-0"),
        ("RPE 7, 3110", "tempo 3-1-1-0, RPE 7"),
        ("31X0", "tempo 3-1-X-0"),
        ("tempo 3110", "tempo 3-1-1-0"),
        ("Tempo: 3/1/x/0, RPE 7", "tempo 3-1-X-0, RPE 7"),
        ("31X0 tempo, rest 90 s", "tempo 3-1-X-0, rest 90 s"),
        ("lower for 3 seconds, pause 1 second at the bottom, lift explosively", "tempo 3-1-X-0"),
        ("Lower over three seconds. Then lift fast. Rest 90 seconds", "tempo 3-0-X-0, Rest 90 seconds"),
        ("3s eccentric, 1s pause, 1s concentric, no pause at the top", "tempo 3-1-1-0"),
        ("hold dumbbells at your sides, 3 s down, 1 s up", "tempo 3-0-1-0, hold dumbbells at your sides"),
    ])
    func aTempoIsWrittenInOneForm(_ guidance: String, _ expected: String) {
        #expect(Self.line(guidance) == "Goblet squat - 3 x 10 (\(expected))")
    }

    /// What can't be read for certain stays as the plan wrote it.
    @Test(arguments: [
        "RPE 7", "RPE 7, 1500", "2s lowering", "tempo 3-1-1", "tempo 3110, 4010", "tempo 5-3-1-1-0", "tempo 3-1-1-0-2",
        "tempo 11-1-1-0", "tempo 3-X-1-0", "slow and controlled", "rest 90 seconds",
        "lower for 3 seconds, pause briefly at the bottom, lift for 1 second", "lower 2.5 seconds, lift 1 second",
        "lower for 3 seconds, lift 1 second, lift explosively",
    ])
    func whatCannotBeReadStaysInThePlansWords(_ guidance: String) {
        #expect(Self.line(guidance) == "Goblet squat - 3 x 10 (\(guidance))")
        #expect(LiftTempo.split(Self.line(guidance)) == nil)
    }

    /// "Up" is the slow half of a pulldown, and "lower" could be either.
    @Test func directionsAreReadByTheLift() {
        #expect(Self.line("3 seconds up, 1 second down", name: "Lat pulldown") == "Lat pulldown - 3 x 10 (tempo 3-0-1-0)")
        let unclear = "lower for 3 seconds, lift 1 second"
        #expect(Self.line(unclear, name: "Lat pulldown") == "Lat pulldown - 3 x 10 (\(unclear))")
    }

    @Test func aHoldKeepsItsWords() {
        #expect(Self.line("3110", name: "Plank", reps: "30 s") == "Plank - 3 x 30 s (3110)")
        #expect(PlannedWorkoutRun.tempoSplit("Plank - 3 x 30 s (tempo 3-1-1-0)") == nil)
    }

    @Test func aTempoKeyInAPlansJSONIsRead() throws {
        let text = try JSONDecoder().decode(CoachExercise.self, from: Data(#"{"name":"Goblet squat","sets":3,"reps":10,"tempo":"3-1-X-0","guidance":"RPE 7"}"#.utf8))
        #expect(text.line == "Goblet squat - 3 x 10 (tempo 3-1-X-0, RPE 7)")
        let number = try JSONDecoder().decode(CoachExercise.self, from: Data(#"{"name":"Goblet squat","sets":3,"reps":10,"tempo":3110}"#.utf8))
        #expect(number.line == "Goblet squat - 3 x 10 (tempo 3-1-1-0)")
    }

    @Test func aPastedPlanGivesItsTempo() throws {
        let table = """
        Day 1: Legs
        | Exercise | Sets | Reps | Tempo | Rest |
        |---|---|---|---|---|
        | Goblet squat | 3 | 10 | 3110 | 90 |
        """
        let lines = """
        Day 1: Legs
        Goblet squat 3x10, tempo 3-1-1-0
        Romanian deadlift 3x8 @ 31X0
        """
        let fromTable = try #require(Self.pasted(table).first)
        #expect(LiftTempo.split(fromTable.line)?.tempo.text == "3-1-1-0")
        let fromLines = try Self.pasted(lines)
        #expect(fromLines.map { LiftTempo.split($0.line)?.tempo.text } == ["3-1-1-0", "3-1-X-0"])
        #expect(fromLines.map(\.reps) == ["10", "8"])
    }

    // MARK: - The catalogue

    private struct Row: Decodable {
        let name: String
        let tempoStart: String?
        let tempoWords: String?
    }

    /// A new lift cannot ship without saying which half it begins with and what its halves are called.
    @Test func everyBundledLiftIsMarked() throws {
        let data = try Data(contentsOf: RepoRoot.url("WorkoutPack/Workouts/Exercises-v1.json"))
        let targets = try JSONDecoder().decode([ExerciseTarget].self, from: data)
        let rows = try JSONDecoder().decode([Row].self, from: data)
        let table = try WorkoutExerciseCatalog.tempoStyleTable(from: data)
        #expect(targets.count == rows.count)
        for (target, row) in zip(targets, rows) {
            let isMarked = table[WorkoutExerciseCatalog.normalizedName(row.name)] != nil
            #expect(isMarked == WorkoutExerciseCatalog.takesTempo(target), "\(row.name)")
            #expect((row.tempoStart != nil) == isMarked && (row.tempoWords != nil) == isMarked, "\(row.name)")
        }
        #expect(table.count == 166)
    }

    @Test(arguments: [
        ("Goblet squat", LiftTempoStyle.Start.lowering, "Down", "Up"), ("Deadlift", .lifting, "Down", "Up"),
        ("Lat pulldown", .lifting, "Up", "Down"), ("Cable row", .lifting, "Back", "Pull"),
        ("Something of a coach's own", .lowering, "Down", "Up"),
    ])
    func aLiftGoesAsItReallyDoes(_ name: String, _ start: LiftTempoStyle.Start, _ lowering: String, _ lifting: String) {
        let style = WorkoutExerciseCatalog.tempoStyle(for: name)
        #expect(style.start == start)
        #expect(style.loweringWord.rawValue == lowering.lowercased())
        #expect(style.liftingWord.rawValue == lifting.lowercased())
    }

    // MARK: - The clock

    private static func clock(_ text: String, _ start: LiftTempoStyle.Start = .lowering, reps: Int? = 2, firstRep: Int = 1) throws -> LiftTempoClock {
        LiftTempoClock(tempo: try tempo(text), style: LiftTempoStyle(start: start, words: .downUp), plannedReps: reps, firstRep: firstRep)
    }

    private static func said(_ clock: LiftTempoClock, _ seconds: Range<Int>) -> [String] {
        seconds.map { second in
            switch clock.moment(at: second) {
            case .ready(let left): "ready \(left)"
            case .counting(let count): "\(count.rep) \(count.word.rawValue)\(count.secondsLeft.map { " \($0)" } ?? "")"
            }
        }
    }

    @Test func fiveSecondsThenEachPartWithItsSecondsLeft() throws {
        let clock = try Self.clock("3-1-1-0")
        #expect(Self.said(clock, 0..<11) == ["ready 5", "ready 4", "ready 3", "ready 2", "ready 1",
                                             "1 down 3", "1 down 2", "1 down 1", "1 hold", "1 up", "2 down 3"])
        #expect(Self.said(clock, 15..<16) == ["3 down 3"], "it counts on past the planned reps")
    }

    /// 3-1-1-0 on a deadlift is up 1, down 3, hold 1 on the floor.
    @Test func aLiftThatBeginsByGoingUpKeepsWhatItsNumbersMean() throws {
        #expect(Self.said(try Self.clock("3-1-1-0", .lifting), 5..<10) == ["1 up", "1 down 3", "1 down 2", "1 down 1", "1 hold"])
    }

    @Test func theSlowAndTheFastPartEachKeepTheirTap() throws {
        let down = try Self.clock("3-1-X-0"), up = try Self.clock("3-1-X-0", .lifting)
        #expect((0..<10).map(down.tap) == [nil, nil, nil, nil, nil, .lowering, .click, .click, .click, .lifting])
        #expect((5..<10).map(up.tap) == [.lifting, .lowering, .click, .click, .click])
    }

    @Test func oneLongerTapAfterTheLastPlannedRep() throws {
        let clock = try Self.clock("2-0-1-0")
        #expect((5..<18).map(clock.tap).filter { $0 == .plannedRepsDone }.count == 1)
        #expect(clock.tap(at: 11) == .plannedRepsDone)
        let open = try Self.clock("2-0-1-0", reps: nil)
        #expect(!(0..<200).map(open.tap).contains(.plannedRepsDone))
        // Resumed on the first rep past the plan: it was tapped before the pause.
        #expect(!(0..<200).map(try Self.clock("2-0-1-0", firstRep: 3).tap).contains(.plannedRepsDone))
    }

    @Test func aPauseTakesTheSameRepUpAgainAfterFiveSeconds() throws {
        let clock = try Self.clock("3-1-1-0", reps: 10)
        #expect(clock.rep(at: 2) == 1)
        #expect(clock.rep(at: 17) == 3)
        let again = try Self.clock("3-1-1-0", reps: 10, firstRep: clock.rep(at: 17))
        #expect(Self.said(again, 4..<6) == ["ready 1", "3 down 3"])
    }

    @Test func theTempoIsSaidInTheOrderItGoes() throws {
        let squat = try Self.tempo("3-1-1-0").spokenText(style: .unknown)
        #expect(squat == "Tempo: down 3 seconds, hold 1, up 1")
        let deadlift = LiftTempoStyle(start: .lifting, words: .downUp)
        #expect(try Self.tempo("3-0-X-0").spokenText(style: deadlift) == "Tempo: up, down 3 seconds")
        #expect(try Self.tempo("3-0-1-0").spokenText(style: deadlift) == "Tempo: up 1 second, down 3")
        #expect(try Self.clock("3-1-1-0", reps: 10).repText(4) == "Rep 4 of 10")
        #expect(try Self.clock("3-1-1-0", reps: 10).repText(11) == "Rep 11")
    }

    // MARK: - The plan and the run

    @Test func aStepShowsItsTempoApartFromThePlansLine() {
        func step(_ line: String) -> WorkoutPlanRun.Step {
            WorkoutPlanRun.step(for: line, parsed: PlannedWorkoutRun.parsedLine(line), location: .fullGym,
                                load: WorkoutLoadContext(exposures: [:], today: Date(timeIntervalSince1970: 1_800_000_000), defaultUnit: .lb), catalog: WorkoutExerciseCatalog.baseExercises)
        }
        let plain = step("Goblet squat - 3 x 10 (tempo 3-1-1-0)")
        #expect(plain.tempo?.text == "3-1-1-0")
        #expect(plain.writtenLine == nil, "the tempo has a line of its own")
        #expect(plain.exercise.sets == 3 && plain.exercise.reps == "10")
        #expect(step("Goblet squat - 3 x 10 (tempo 3-1-1-0, RPE 7)").writtenLine == "Goblet squat - 3 x 10 (RPE 7)")
        #expect(step("Goblet squat 3x10 tempo 3110").tempo?.text == "3-1-1-0")
        let hold = step("Plank - 3 x 30 s (tempo 3-1-1-0)")
        #expect(hold.tempo == nil)
        #expect(hold.writtenLine == "Plank - 3 x 30 s (tempo 3-1-1-0)")
        #expect(step("Tempo run - 30 min").tempo == nil)
    }

    /// A superset is read only from the very end of a line, so a tempo is written before the cues, and one that
    /// was typed after them does not hide them.
    @Test func aTempoLeavesTheSupersetAndDropSetCuesToBeRead() throws {
        #expect(LiftTempo.line("Leg curl - 3 x 12 (drop set: 50%, to failure) (superset A)", withTempo: "3-1-1-0")
                == "Leg curl - 3 x 12 (tempo 3-1-1-0) (drop set: 50%, to failure) (superset A)")
        #expect(LiftTempo.line("Leg curl - 3 x 12 (RPE 7)", withTempo: "3-1-1-0") == "Leg curl - 3 x 12 (RPE 7) (tempo 3-1-1-0)")
        // The plan sheet's row, written back into the plan's steps.
        let row = try #require(WorkoutSheetRules.exerciseEntries(from: "Leg curl - 3 x 12 (tempo 3-1-1-0) (superset A)").first)
        #expect(row.tempo?.text == "3-1-1-0")
        #expect(WorkoutSupersets.label(inLine: row.summary) == "A")
        #expect(WorkoutSheetRules.exerciseEntries(from: row.summary).first?.tempo == row.tempo)
        for line in ["Leg curl - 3 x 12 (tempo 3-1-1-0) (drop set: 50%, to failure) (superset A)",
                     "Leg curl - 3 x 12 (drop set: 50%, to failure) (superset A) (tempo 3-1-1-0)"] {
            let step = WorkoutPlanRun.step(
                for: line, parsed: PlannedWorkoutRun.parsedLine(line), location: .fullGym,
                load: WorkoutLoadContext(exposures: [:], today: Date(timeIntervalSince1970: 1_800_000_000), defaultUnit: .lb),
                catalog: WorkoutExerciseCatalog.baseExercises)
            #expect(step.tempo?.text == "3-1-1-0", "\(line)")
            #expect(step.exercise.superset == "A", "\(line)")
            #expect(step.exercise.dropSet?.weightPercent == 50, "\(line)")
        }
    }

    /// A coach's own lift done as written logs its line with the tempo the run kept apart from it.
    @Test func aLiftDoneAsWrittenLogsItsTempo() throws {
        let store = makeTestStore()
        let planned = PlannedWorkout(name: "Coach day", split: .legs, source: .coach,
                                     exercises: "Sandbag shouldering - 1 x 8 (tempo 2-0-1-0)",
                                     muscleGroups: [.quads], notes: "", duration: 10)
        store.planWorkout(planned, date: store.todayKey)
        #expect(store.startGuidedRun(try #require(store.guidedSession(forPlanned: planned, date: store.todayKey))))
        store.guidedMarkSetDone()
        let logged = try #require(store.day.workouts.first { $0.name == "Coach day" })
        #expect(logged.exercises.contains("Sandbag shouldering - 1 x 8 (tempo 2-0-1-0)"))
    }

    @Test func theRunCarriesTheTempoAndAnOlderRunStillReads() throws {
        let store = makeTestStore()
        let planned = PlannedWorkout(name: "Coach legs", split: .legs, source: .coach,
                                     exercises: "Deadlift - 1 x 5 (tempo 3-1-X-0)\nSandbag shouldering - 1 x 8 (tempo 2-0-1-0)",
                                     muscleGroups: [.quads], notes: "", duration: 30)
        store.planWorkout(planned, date: store.todayKey)
        #expect(store.startGuidedRun(try #require(store.guidedSession(forPlanned: planned, date: store.todayKey))))
        let run = try #require(store.guidedRunState)
        #expect(run.exercises.map { $0.tempo?.text } == ["3-1-X-0", "2-0-1-0"])
        #expect(run.exercises.first?.tempo?.startRaw == "lifting")
        #expect(GuidedRunLoadLog.planText(for: run).contains("Sandbag shouldering - 1 x 8 (tempo 2-0-1-0)"))

        let sent = try JSONEncoder().encode(run)
        #expect(try JSONDecoder().decode(GuidedWorkoutRunState.self, from: sent) == run)
        let older = String(decoding: sent, as: UTF8.self).replacing(/"tempo":\{[^}]*\},?/, with: "").replacing(",}", with: "}")
        let read = try JSONDecoder().decode(GuidedWorkoutRunState.self, from: Data(older.utf8))
        #expect(read.exercises.allSatisfy { $0.tempo == nil })
    }

    // MARK: - The watch

    /// A time the test turns by hand: each wait is noted and let go once the time has come.
    @MainActor private final class Hands {
        var time = Date(timeIntervalSince1970: 1_000)
        var taps: [LiftTempoClock.Tap] = []
        private var waiting: [(Date, CheckedContinuation<Void, Never>)] = []

        func counter() -> WatchTempoCounter {
            let counter = WatchTempoCounter(now: { [unowned self] in time }, wait: { [unowned self] due in
                if due <= time { return }
                await withCheckedContinuation { waiting.append((due, $0)) }
                try Task.checkCancellation()
            })
            counter.onTap = { [unowned self] in taps.append($0) }
            return counter
        }

        /// Turns the time on, a second at a time, letting what waits run after each.
        func turn(_ seconds: Int) async {
            await settle()
            for _ in 0..<seconds {
                time += 1
                release { $0 <= time }
                await settle()
            }
        }

        /// Lets every wait go, so no continuation is left when the test ends.
        func finish() async {
            for _ in 0..<5 { release { _ in true }; await settle() }
        }

        private func release(_ isDue: (Date) -> Bool) {
            let due = waiting.filter { isDue($0.0) }
            waiting.removeAll { isDue($0.0) }
            due.forEach { $0.1.resume() }
        }

        private func settle() async { for _ in 0..<20 { await Task.yield() } }
    }

    private static func watchRun(_ tempo: String? = "3-1-1-0", calibration: String? = nil, sets: Int = 2) -> GuidedWorkoutRunState {
        var lift = GuidedWorkoutRunState.Exercise(
            name: "Goblet squat", sets: sets, reps: "2", roleRaw: "main", fromCatalog: true, restSeconds: 60,
            tracking: .init(targetReps: 2, rangeLow: nil, rangeHigh: nil, suggested: 25, step: 5, unitRaw: "lb", equipmentRaw: "dumbbell",
                            confidenceRaw: nil, askReasonOnOverride: false, calibrationRaw: calibration, easierSession: false,
                            compoundsBefore: 0, selected: 25, loads: nil))
        lift.tempo = tempo.map { GuidedWorkoutRunState.Tempo(text: $0, startRaw: "lowering", wordsRaw: "downUp") }
        var run = WatchLinkFixture.plan()
        run.exercises = [lift]
        run.begin(now: Date(timeIntervalSince1970: 1_000))
        return run
    }

    @Test func theWristIsTappedThroughASet() async throws {
        let hands = Hands(), counter = hands.counter()
        counter.follow(Self.watchRun(), isOn: true)
        await hands.turn(16)
        #expect(hands.taps == [.lowering, .click, .click, .click, .lifting, .lowering, .click, .click, .click, .lifting, .plannedRepsDone, .click])
        counter.follow(nil, isOn: true)
        #expect(counter.count == nil)
        await hands.finish()
        #expect(hands.taps.count == 12, "nothing after the set")
    }

    @Test func aPauseStopsTheTapsAndTakesTheRepUpAgain() async throws {
        let hands = Hands(), counter = hands.counter()
        var run = Self.watchRun()
        counter.follow(run, isOn: true)
        await hands.turn(12)
        run.pause(now: hands.time)
        counter.follow(run, isOn: true)
        #expect(counter.count == nil)
        let before = hands.taps.count
        await hands.turn(8)
        #expect(hands.taps.count == before)
        run.resume(now: hands.time)
        counter.follow(run, isOn: true)
        let count = try #require(counter.count)
        #expect(count.moment(at: hands.time) == .ready(secondsLeft: 5))
        #expect(count.clock.firstRep == 2)
        counter.restart()
        #expect(counter.count?.clock.firstRep == 1, "a tap on the word begins the set's count again")
        counter.follow(nil, isOn: true)
        await hands.finish()
    }

    /// A phone asleep or an app held back gives no burst of taps afterwards.
    @Test func whatWasSleptThroughIsNotTapped() async throws {
        let hands = Hands(), counter = hands.counter()
        counter.follow(Self.watchRun(), isOn: true)
        await hands.turn(6)
        let before = hands.taps.count
        hands.time += 60
        await hands.turn(1)
        #expect(hands.taps.count <= before + 2)
        counter.follow(nil, isOn: true)
        await hands.finish()
    }

    @Test func onlyALiftsOwnSetsAreCounted() {
        let counter = WatchTempoCounter(wait: { _ in try await Task.sleep(for: .seconds(60)) })
        func counts(_ run: GuidedWorkoutRunState, isOn: Bool = true) -> Bool {
            counter.follow(run, isOn: isOn)
            defer { counter.follow(nil, isOn: isOn) }
            return counter.count != nil
        }
        #expect(counts(Self.watchRun()))
        #expect(counts(Self.watchRun(calibration: GuidedWorkoutRunState.CalibrationToken.ramp, sets: 1)), "a warm-up set")
        #expect(!counts(Self.watchRun(calibration: GuidedWorkoutRunState.CalibrationToken.test)))
        #expect(!counts(Self.watchRun(calibration: GuidedWorkoutRunState.CalibrationToken.attempt)))
        #expect(!counts(Self.watchRun(nil)))
        #expect(!counts(Self.watchRun("fast")))
        #expect(!counts(Self.watchRun(), isOn: false))
        var resting = Self.watchRun()
        resting.markSetDone(now: Date(timeIntervalSince1970: 1_030))
        #expect(resting.isResting && !counts(resting))
        resting.skipRest(now: Date(timeIntervalSince1970: 1_040))
        #expect(counts(resting))
    }

    /// The count is a guide: whatever it reached, the reps logged are the plan's or the person's own.
    @Test func theCountNeverChangesTheRepsDone() {
        let counter = WatchTempoCounter(wait: { _ in try await Task.sleep(for: .seconds(60)) })
        var run = Self.watchRun(sets: 1)
        counter.follow(run, isOn: true)
        let begun = counter.count?.startedAt
        run.setRepsOfCurrentSet(5)
        counter.follow(run, isOn: true)
        #expect(counter.count?.clock.plannedReps == 5 && counter.count?.startedAt == begun, "the count goes on with the new number")
        run.markSetDone(now: Date(timeIntervalSince1970: 1_300))
        counter.follow(run, isOn: true)
        #expect(counter.count == nil)
        #expect(run.exercises[0].tracking?.actualReps == [5])
    }

    @Test func stopTempoIsRememberedAndAnOlderFileCountsIt() throws {
        var kept = WatchKeptLog()
        #expect(kept.usesTempo)
        kept.useTempo(false)
        kept = try JSONDecoder().decode(WatchKeptLog.self, from: JSONEncoder().encode(kept))
        #expect(!kept.usesTempo)
        kept.useTempo(true)
        #expect(kept.usesTempo)
    }

    @Test func removingTheTempoLeavesTheRestOfTheLine() throws {
        var entry = try #require(WorkoutSheetRules.exerciseEntries(from: "Goblet squat - 3 x 10 @ 40 lb (tempo 3-1-1-0, RPE 7)").first)
        #expect(entry.tempo?.text == "3-1-1-0")
        #expect(entry.summary == "Goblet squat 3x10 @40 lb (RPE 7) (tempo 3-1-1-0)")
        #expect(!entry.detailWithoutTempo.contains("tempo"))
        #expect(WorkoutSheetRules.exerciseEntries(from: entry.summary).first?.tempo == entry.tempo, "an untouched plan keeps it")
        entry.tempo = nil
        #expect(entry.summary == "Goblet squat 3x10 @40 lb (RPE 7)")
    }
}
