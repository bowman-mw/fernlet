// CardioLadderTests.swift
// FernletTests
//
// Cardio that builds up (watch plan step 5, section D, 2026-12-19): the approved table, every rule that
// moves or holds a step, and the plan's line for each one. Pure; the app's half is CardioLadderAppTests.

import Foundation
import Testing
import FernletDomainModel

@Suite struct CardioLadderTests {

    typealias Ladder = CardioLadder

    // MARK: Fixtures

    /// The approved lines, step 1 first.
    static let easyLines = [15, 20, 25, 30, 35, 40].map { "Easy cardio - \($0) min" }
    static let steadyLines = [25, 30, 35, 40, 45, 50, 60].map { "Steady cardio - \($0) min" }
    static let intervalLines = [
        "Intervals - 6 × 1 min hard / 2 min easy", "Intervals - 8 × 1 min hard / 2 min easy",
        "Intervals - 8 × 1 min hard / 1 min easy", "Intervals - 10 × 1 min hard / 1 min easy",
        "Intervals - 6 × 2 min hard / 2 min easy", "Intervals - 5 × 3 min hard / 2 min easy",
        "Intervals - 4 × 4 min hard / 3 min easy",
    ]
    static let table: [(kind: Ladder.Kind, lines: [String])] = [
        (.easy, easyLines), (.steady, steadyLines), (.intervals, intervalLines),
    ]

    /// An entry at `step`, `daysAgo` before today.
    func entry(_ outcome: Ladder.Outcome, _ step: Int, daysAgo: Int, kind: Ladder.Kind = .easy, light: Bool = false) -> Ladder.Entry {
        Ladder.Entry(kind: kind, step: step, seconds: Ladder.minutes(for: kind, step: step) * 60, daysAgo: daysAgo,
                     outcome: outcome, isLight: light)
    }

    /// Today's step of easy cardio after `entries`.
    func easyStep(_ entries: [Ladder.Entry], _ today: Ladder.Today = Ladder.Today()) -> Int {
        Ladder.step(for: .easy, entries: entries, today: today)
    }

    /// A guided cardio log of `line`: every part held in full, less `cut` seconds off the end.
    func logged(
        _ line: String, feel: ExerciseEffort? = nil, hot: Bool? = nil, cut: Int = 0, parts: Bool = true,
        intensity: WorkoutIntensity = .moderate
    ) -> Workout {
        var left = cut
        var held: [CardioPartResult] = []
        for segment in WorkoutTimedSessions.classify(line).map({ WorkoutTimedSessions.segments(for: $0, descriptor: line) })?.reversed() ?? [] {
            let off = min(left, segment.seconds)
            left -= off
            held.insert(CardioPartResult(paceToken: segment.pace.rawValue, seconds: segment.seconds - off), at: 0)
        }
        return Workout(name: "Easy cardio", type: .cardio, exercises: line, rpe: nil, notes: "", duration: 20,
                       loggedFromGuidedSession: true, intensity: intensity, cardioPartResults: parts ? held : nil,
                       cardioFeel: feel, cardioAboveTarget: hot)
    }

    func outcome(_ workout: Workout) -> Ladder.Outcome? { Ladder.Entry(workout, daysAgo: 3)?.outcome }

    // MARK: The table

    @Test func everyStepIsTheApprovedLine() {
        for (kind, lines) in Self.table {
            #expect(Ladder.stepCount(of: kind) == lines.count)
            #expect((1...lines.count).map { Ladder.line(for: kind, step: $0) } == lines)
        }
    }

    /// Everyone but a beginner starts at the length every plan had before.
    @Test func theStartIsTodaysLengthOrStepOne() {
        #expect(Ladder.line(for: .easy, step: Ladder.startStep(of: .easy, isBeginner: false)) == WorkoutSessions.easyCardio.conditioning)
        #expect(Ladder.line(for: .steady, step: Ladder.startStep(of: .steady, isBeginner: false)) == WorkoutSessions.longCardio.conditioning)
        #expect(Ladder.line(for: .intervals, step: Ladder.startStep(of: .intervals, isBeginner: false)) == WorkoutSessions.intervals.conditioning)
        for kind in Ladder.Kind.allCases {
            #expect(Ladder.startStep(of: kind, isBeginner: true) == 1)
            #expect(Ladder.step(for: kind, entries: [], today: Ladder.Today(isBeginner: true)) == 1)
        }
    }

    /// Every step's line is timed, gets a machine, reads back as its kind and step, and is drawn.
    @Test func everyReaderKnowsEveryStep() throws {
        let rower = WorkoutExerciseCatalog.allExercises.filter { $0.name == "Rowing machine" }
        for (kind, lines) in Self.table {
            for (index, line) in lines.enumerated() {
                let timed = try #require(WorkoutTimedSessions.classify(line), "\(line)")
                let seconds = WorkoutTimedSessions.segments(for: timed, descriptor: line).reduce(0) { $0 + $1.seconds }
                #expect(seconds == Ladder.minutes(for: kind, step: index + 1) * 60, "\(line)")
                let onMachine = WorkoutCardioMachines.named(line, feasible: rower, seed: 0)
                #expect(onMachine.hasPrefix("Rowing machine - "), "\(line)")
                #expect(onMachine.hasSuffix(" min easy") == (kind != .steady), "\(onMachine)")
                #expect(WorkoutTimedSessions.classify(onMachine) == timed, "\(onMachine)")
                #expect(WorkoutTimedSessions.activityType(forDescriptor: onMachine) == .rowing)
                for text in [line, onMachine] {
                    #expect(Ladder.kind(of: text) == kind, "\(text)")
                    #expect(Ladder.Entry(logged(text), daysAgo: 1)?.step == index + 1, "\(text)")
                    let drawn = text.hasSuffix(" min easy") && kind == .easy ? text.replacing(" min easy", with: " min, easy") : text
                    #expect(WorkoutPlanLine.displayed(text) == drawn, "\(text)")
                }
            }
        }
    }

    @Test func otherLinesAreNotPartOfIt() {
        for line in ["Easy walk - 15 min", "Conditioning intervals - 12 min", "Optional cardio - 10 min", "Mobility flow - 15 min",
                     "Basketball drills / conditioning - 15 min", "Bench press - 3 x 8", "Easy cardio", "Pool swim - 30 min"] {
            #expect(Ladder.kind(of: line) == nil, "\(line)")
        }
        // An interval shape that is none of the steps moves nothing.
        #expect(Ladder.Entry(logged("Intervals - 10 x 30 s fast / 90 s easy"), daysAgo: 1) == nil)
    }

    // MARK: Moving

    @Test func easyIsOneStepUpNextTime() {
        #expect(easyStep([entry(.easy, 2, daysAgo: 3)]) == 3)
    }

    @Test func goodIsAStepUpTheSecondTimeInARow() {
        #expect(easyStep([entry(.good, 2, daysAgo: 3)]) == 2)
        #expect(easyStep([entry(.good, 2, daysAgo: 6), entry(.good, 2, daysAgo: 3)]) == 3)
        #expect(easyStep([entry(.good, 2, daysAgo: 9), entry(.same, 2, daysAgo: 6), entry(.good, 2, daysAgo: 3)]) == 2)
        // After the step up the count starts again.
        #expect(easyStep([entry(.good, 2, daysAgo: 20), entry(.good, 2, daysAgo: 15), entry(.good, 3, daysAgo: 10)]) == 3)
        #expect(easyStep([entry(.good, 2, daysAgo: 20), entry(.good, 2, daysAgo: 15), entry(.good, 3, daysAgo: 10), entry(.good, 3, daysAgo: 2)]) == 4)
    }

    @Test func toughIsTheSameAgainThenOneStepDown() {
        #expect(easyStep([entry(.easy, 2, daysAgo: 16), entry(.tough, 3, daysAgo: 9)]) == 3)
        let twice = [entry(.easy, 2, daysAgo: 16), entry(.tough, 3, daysAgo: 9), entry(.tough, 3, daysAgo: 6)]
        #expect(easyStep(twice) == 2)
        // One Tough at the lower step is the same again, and step 1 is the floor.
        #expect(easyStep(twice + [entry(.tough, 2, daysAgo: 3)]) == 2)
        #expect(easyStep([entry(.tough, 1, daysAgo: 4), entry(.tough, 1, daysAgo: 2)]) == 1)
    }

    @Test func noAnswerIsTheSameAgain() {
        #expect(easyStep([entry(.same, 2, daysAgo: 6), entry(.same, 2, daysAgo: 3)]) == 2)
        // An answer the last one didn't give drops the step up the one before had earned but not taken.
        #expect(easyStep([entry(.easy, 2, daysAgo: 6), entry(.same, 2, daysAgo: 3)]) == 2)
    }

    @Test func threeWeeksOffIsOneStepDown() {
        #expect(easyStep([entry(.same, 2, daysAgo: 20)]) == 2)
        #expect(easyStep([entry(.same, 2, daysAgo: 21)]) == 1)
        #expect(Ladder.step(for: .steady, entries: [entry(.same, 4, daysAgo: 200, kind: .steady)], today: Ladder.Today()) == 3,
                "one break is one step, however long")
        // A break inside the history counts too, and drops the step up earned before it.
        #expect(easyStep([entry(.easy, 2, daysAgo: 30)]) == 1)
        #expect(easyStep([entry(.easy, 2, daysAgo: 40), entry(.same, 1, daysAgo: 5)]) == 1)
    }

    @Test func eachKindMovesOnItsOwnAndStopsAtItsTop() {
        let entries = [entry(.easy, 2, daysAgo: 3)]
        #expect(Ladder.step(for: .steady, entries: entries, today: Ladder.Today()) == 4)
        #expect(Ladder.step(for: .intervals, entries: entries, today: Ladder.Today()) == 3)
        for (kind, lines) in Self.table {
            var climb: [Ladder.Entry] = []
            for (offset, step) in (Ladder.startStep(of: kind, isBeginner: false)...lines.count).enumerated() {
                climb.append(entry(.easy, step, daysAgo: 70 - offset * 7, kind: kind))
            }
            climb.append(entry(.easy, lines.count, daysAgo: 35, kind: kind))
            climb.append(entry(.easy, lines.count, daysAgo: 21 - 1, kind: kind))
            #expect(Ladder.step(for: kind, entries: climb, today: Ladder.Today()) == lines.count, "\(kind)")
        }
    }

    // MARK: Holding back

    /// The step up taken 6 days ago holds the next one back; a day later it doesn't.
    @Test func atMostOneStepUpAWeek() {
        #expect(easyStep([entry(.easy, 2, daysAgo: 8), entry(.easy, 3, daysAgo: 6), entry(.easy, 3, daysAgo: 2)]) == 3)
        #expect(easyStep([entry(.easy, 2, daysAgo: 9), entry(.easy, 3, daysAgo: 7), entry(.easy, 3, daysAgo: 2)]) == 4)
    }

    @Test func aLightDayIsOneStepDownAndCountsNeitherWay() {
        let light = Ladder.Today(isLight: true)
        #expect(easyStep([entry(.same, 2, daysAgo: 3)], light) == 1)
        #expect(easyStep([entry(.easy, 2, daysAgo: 3)], light) == 1, "one below the last one, not below the step up")
        let before = [entry(.easy, 2, daysAgo: 6)]
        for outcome in [Ladder.Outcome.tough, .same, .good, .easy] {
            #expect(easyStep(before + [entry(outcome, 1, daysAgo: 4, light: true), entry(outcome, 1, daysAgo: 2, light: true)]) == 3)
        }
        #expect(easyStep([entry(.same, 2, daysAgo: 25), entry(.same, 1, daysAgo: 10, light: true)]) == 1,
                "a light day doesn't stop three weeks off")
    }

    @Test func aSoreAnkleKneeOrHipHoldsTheStepUp() {
        let sore = Ladder.Today(isSore: true)
        #expect(easyStep([entry(.easy, 2, daysAgo: 3)], sore) == 2)
        #expect(easyStep([entry(.tough, 2, daysAgo: 6), entry(.tough, 2, daysAgo: 3)], sore) == 1, "it still steps down")
        for area in [BodyArea.ankleFoot, .knee, .hip] {
            #expect(InjuryLimits(mildAreas: [area]).holdsCardioBack && InjuryLimits(severeAreas: [area]).holdsCardioBack)
        }
        #expect(!InjuryLimits(severeAreas: [.shoulder], mildAreas: [.wristHand, .lowerBack]).holdsCardioBack)
        #expect(!InjuryLimits.empty.holdsCardioBack)
    }

    /// A step held back by a sore knee was never taken, so it is still one step when the knee is better.
    @Test func aHeldStepIsNotCountedAsTaken() {
        #expect(easyStep([entry(.easy, 2, daysAgo: 12), entry(.easy, 2, daysAgo: 9), entry(.easy, 2, daysAgo: 3)]) == 3)
    }

    /// Nothing changes for heart rate but the step up: an Easy or a Good above the target is the same again.
    @Test func aHeartRateAboveTheTargetOnlyBlocksAStepUp() {
        let line = Self.easyLines[1]
        #expect(outcome(logged(line, feel: .easy)) == .easy)
        #expect(outcome(logged(line, feel: .easy, hot: true)) == .same)
        #expect(outcome(logged(line, feel: .good, hot: true)) == .same)
        #expect(outcome(logged(line, hot: true)) == .same)
        #expect(outcome(logged(line, feel: .tough, hot: true)) == .tough)
        #expect(easyStep([entry(.good, 2, daysAgo: 9), entry(.same, 2, daysAgo: 6), entry(.same, 2, daysAgo: 3)]) == 2, "never down")
    }

    // MARK: The chosen length

    /// Intervals take the highest step that fits the length; nothing is longer than it.
    @Test func intervalsFitTheChosenLength() {
        let climb = [entry(.easy, 3, daysAgo: 30, kind: .intervals), entry(.easy, 4, daysAgo: 20, kind: .intervals),
                     entry(.easy, 5, daysAgo: 10, kind: .intervals), entry(.same, 6, daysAgo: 3, kind: .intervals)]
        #expect(Ladder.step(for: .intervals, entries: climb, today: Ladder.Today()) == 6)
        #expect(Ladder.step(for: .intervals, entries: climb, today: Ladder.Today(limitMinutes: 20)) == 4)
        #expect(Ladder.step(for: .intervals, entries: [entry(.same, 2, daysAgo: 3, kind: .intervals)], today: Ladder.Today(limitMinutes: 20)) == 1)
        #expect(Ladder.step(for: .intervals, entries: climb, today: Ladder.Today(limitMinutes: 30)) == 6)
    }

    /// One short day keeps the step and can't earn the next; two in a row move it to what was done.
    @Test func shorterDaysNeverEarnAJump() {
        let before = [entry(.easy, 2, daysAgo: 30), entry(.easy, 3, daysAgo: 20), entry(.same, 4, daysAgo: 12)]
        #expect(easyStep(before + [entry(.easy, 2, daysAgo: 6)]) == 4)
        #expect(easyStep(before + [entry(.easy, 2, daysAgo: 6), entry(.same, 2, daysAgo: 3)]) == 2)
        #expect(easyStep(before + [entry(.easy, 2, daysAgo: 6), entry(.easy, 2, daysAgo: 3)]) == 3)
        #expect(easyStep(before + [entry(.tough, 2, daysAgo: 6), entry(.tough, 2, daysAgo: 3)]) == 1)
    }

    // MARK: Reading the log

    @Test func stoppingEarlyCountsAsToughWhateverTheAnswer() {
        let steady = Self.steadyLines[3]
        #expect(outcome(logged(steady, feel: .easy, cut: 10 * 60)) == .tough)
        #expect(outcome(logged(steady, cut: 10 * 60)) == .tough)
        #expect(outcome(logged(steady, feel: .good, cut: 30)) == .good, "a few seconds aren't stopping early")
        for line in Self.intervalLines {
            let easyPart = WorkoutTimedSessions.classify(line).flatMap { WorkoutTimedSessions.segments(for: $0, descriptor: line).last?.seconds } ?? 0
            #expect(outcome(logged(line, feel: .good, cut: easyPart)) == .good, "the last easy part may be skipped: \(line)")
            #expect(outcome(logged(line, feel: .good, cut: easyPart + 60)) == .tough, "\(line)")
        }
    }

    /// A workout from before the steps has no answer, and one ticked off has no parts: the same again.
    @Test func olderAndUntimedLogsAreTheSameAgain() {
        #expect(outcome(logged(Self.easyLines[1], parts: false)) == .same)
        #expect(outcome(logged(Self.easyLines[1], feel: .easy, parts: false)) == .same)
        let old = [40, 33, 26, 19, 12, 5].compactMap { Ladder.Entry(logged(Self.steadyLines[3], parts: false), daysAgo: $0) }
        #expect(old.count == 6)
        #expect(Ladder.step(for: .steady, entries: old, today: Ladder.Today()) == 4)
        #expect(Ladder.step(for: .steady, entries: old, today: Ladder.Today(isBeginner: true)) == 1, "beginners start at step 1")
        // Someone whose first one was shorter than the starting length goes on from there.
        let short = [Ladder.Entry(logged("Steady cardio - 30 min"), daysAgo: 4)].compactMap { $0 }
        #expect(Ladder.step(for: .steady, entries: short, today: Ladder.Today()) == 2)
    }

    @Test func onlyAGuidedCardioSessionCounts() {
        var typed = logged(Self.easyLines[1])
        typed.loggedFromGuidedSession = nil
        #expect(Ladder.Entry(typed, daysAgo: 1) == nil)
        var lifting = logged("Bench press - 3 x 8\nSteady cardio - 25 min")
        lifting.type = .fullBody
        #expect(Ladder.Entry(lifting, daysAgo: 1) == nil)
        var planned = logged("Easy cardio - 99 min")
        planned.plannedExercises = Self.easyLines[2]
        #expect(Ladder.Entry(planned, daysAgo: 1)?.step == 3, "a plan's own lines are read")
        #expect(Ladder.Entry(logged(Self.easyLines[1], intensity: .light), daysAgo: 1)?.isLight == true)
    }

    /// Two of a kind on one day are one, by the gentler outcome.
    @Test func twoOnOneDayKeepTheGentlerOutcome() {
        #expect(easyStep([entry(.easy, 2, daysAgo: 3), entry(.same, 2, daysAgo: 3)]) == 2)
        #expect(easyStep([entry(.good, 2, daysAgo: 3), entry(.good, 2, daysAgo: 3)]) == 2, "one Good, not two in a row")
    }

    /// Days are read in date order, today's are left out, and a removed workout undoes its step.
    @Test func theHistoryIsReadByDateAndNothingIsStored() throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_790_000_000))
        func day(_ back: Int, _ workouts: [Workout]) throws -> (date: Date, workouts: [Workout]) {
            (try #require(calendar.date(byAdding: .day, value: -back, to: today)), workouts)
        }
        let days = [try day(0, [logged(Self.easyLines[1], feel: .tough)]), try day(2, [logged(Self.easyLines[2], feel: .tough)]),
                    try day(9, [logged(Self.easyLines[1], feel: .easy)])]
        let entries = Ladder.entries(in: days, today: today)
        #expect(entries.map(\.daysAgo) == [9, 2])
        #expect(easyStep(entries) == 3)
        #expect(easyStep(Ladder.entries(in: Array(days.prefix(2)), today: today)) == 2)
        #expect(easyStep(Ladder.entries(in: [], today: today)) == 2)
    }

    // MARK: Against last time

    @Test func theLineOnlySaysALengthThatChanged() {
        let last = [entry(.easy, 2, daysAgo: 3)]
        #expect(Ladder.change(to: Self.easyLines[2], entries: last) == .more)
        #expect(Ladder.change(to: Self.easyLines[0], entries: last) == .less)
        #expect(Ladder.change(to: "Rowing machine - 20 min easy", entries: last) == nil, "the same length on a machine")
        #expect(Ladder.change(to: Self.easyLines[2], entries: []) == nil, "the first one")
        #expect(Ladder.change(to: Self.steadyLines[0], entries: last) == nil, "another kind")
        #expect(Ladder.change(to: "Mobility flow - 15 min", entries: last) == nil)
        #expect(Ladder.change(to: Self.easyLines[1], entries: last + [entry(.same, 1, daysAgo: 1, light: true)]) == .more,
                "last time is last time, light day or not")
    }

    /// From 8 × 1 / 2 to 8 × 1 / 1 the session gets shorter and harder, so neither word is drawn.
    @Test func intervalsThatGetHarderAndShorterSayNothing() {
        let changes = zip(1...6, 2...7).map { before, after in
            Ladder.change(to: Self.intervalLines[after - 1], entries: [entry(.easy, before, daysAgo: 3, kind: .intervals)])
        }
        #expect(changes == [.more, nil, .more, .more, .more, .more])
        #expect(Ladder.change(to: Self.intervalLines[1], entries: [entry(.tough, 3, daysAgo: 3, kind: .intervals)]) == nil)
    }

    // MARK: The plan

    func cardioSession(
        _ kind: WorkoutIntensity = .moderate, entries: [Ladder.Entry]?, experience: ExperienceLevel = .intermediate,
        length: WorkoutSessionLength = .noLimit, context: String = "", gym: Bool = false, dayTwo: Bool = false
    ) -> WorkoutProgram.SessionSuggestion? {
        let park = WorkoutLocation(name: "Park", ownedEquipment: [])
        return WorkoutProgram.dayPlan(
            goal: .wellness, intensity: kind, profile: WorkoutProfile(experience: experience),
            location: gym ? .fullGym : park, context: context, split: WorkoutSplitCatalog.dailyMove, rotationIndex: 1,
            options: WorkoutSessionOptions(length: length), kind: dayTwo ? .plan : .cardio, cardio: entries
        ).sessions.first
    }

    @Test func thePlanTakesTodaysStep() {
        let earned = [entry(.easy, 2, daysAgo: 3), entry(.easy, 4, daysAgo: 3, kind: .steady), entry(.easy, 3, daysAgo: 3, kind: .intervals)]
        #expect(cardioSession(entries: earned, dayTwo: true)?.suggestion.exercises == Self.easyLines[2], "a split's own cardio day")
        #expect(cardioSession(entries: earned)?.suggestion.exercises == Self.steadyLines[4])
        #expect(cardioSession(.hard, entries: earned)?.suggestion.exercises == Self.intervalLines[3])
        #expect(cardioSession(.light, entries: earned)?.suggestion.exercises == Self.easyLines[0], "a light day")
        #expect(cardioSession(entries: [], experience: .beginner, dayTwo: true)?.suggestion.exercises == Self.easyLines[0])
        #expect(cardioSession(entries: [], dayTwo: true)?.suggestion.exercises == Self.easyLines[1])
        #expect(cardioSession(entries: nil, experience: .beginner, dayTwo: true)?.suggestion.exercises == Self.easyLines[1],
                "with no history passed in the template's line stays")
        let machine = cardioSession(entries: earned, gym: true, dayTwo: true)
        #expect(machine?.suggestion.exercises.hasSuffix(" - 25 min easy") == true, "\(machine?.suggestion.exercises ?? "")")
        #expect(machine?.workout(intensity: .moderate).duration == 25)
        #expect(machine?.suggestion.name == "Easy cardio", "the name the rotation matches stays")
    }

    @Test func thePlanHonoursTheLengthAndTheSoreKnee() {
        let earned = [entry(.easy, 2, daysAgo: 3), entry(.same, 4, daysAgo: 3, kind: .steady), entry(.easy, 4, daysAgo: 3, kind: .intervals)]
        let cut = cardioSession(entries: earned, length: .min30)
        #expect(cut?.suggestion.exercises == Self.steadyLines[1])
        #expect(cut?.suggestion.notes.contains("Shortened to fit 30 min.") == true)
        #expect(cardioSession(entries: earned, length: .min20, dayTwo: true)?.suggestion.exercises == Self.easyLines[1])
        #expect(cardioSession(entries: earned, context: "my knee is sore", dayTwo: true)?.suggestion.exercises == Self.easyLines[1])
        let steps = [entry(.easy, 3, daysAgo: 20, kind: .intervals), entry(.same, 4, daysAgo: 12, kind: .intervals)]
        let intervals = cardioSession(.hard, entries: steps + [entry(.easy, 4, daysAgo: 3, kind: .intervals)], length: .min20)
        #expect(intervals?.suggestion.exercises == Self.intervalLines[3])
        #expect(intervals?.suggestion.notes.contains("Shortened to fit 20 min.") == true)
    }
}
