import Foundation
import Testing
import FernletDomainModel
import FernletFoundation
@testable import Fernlet

/// Pins idea 6 — editing reps and weights after a run, and the Log sheet's set-by-set entry: a
/// correction round-trips through the record, its line and the stored JSON; a corrected set changes
/// the next prescription; a lift entered set by set is recorded exactly as a guided run records it;
/// and records written before (or after) this build still decode and keep what they carry.
@MainActor
struct WorkoutSetEditingTests {

    // MARK: - Fixtures

    static let base = Date(timeIntervalSince1970: 1_790_000_000)

    func day(_ offset: Int) -> Date { Self.base.addingTimeInterval(Double(offset) * 86_400) }

    func dayKey(_ offset: Int) -> String { FernletDate.dayKey(for: day(offset)) }

    /// A guided bench press: 3 × 8 at 100 lb, prescribed 95–110 lb, completed as prescribed.
    func guidedBench(selected: Double = 100) -> ExerciseResult {
        ExerciseResult(name: "Bench press", prescribedSets: 3, targetReps: 8, rangeLow: 95, rangeHigh: 110,
                       suggestedWeight: 100, selectedWeight: selected, unit: .lb, equipment: .barbell,
                       confidence: .low)
    }

    /// A guided row the way the runner logs it: the warm-up and cool-down summaries around the lift's line.
    func guidedWorkout(_ result: ExerciseResult) -> Workout {
        let text = "Warm-up stretch flow - 8 min\n\(result.loggedLine)\nCool-down stretches - 3 min"
        return Workout(name: "Push", type: .upper, exercises: text, rpe: nil, notes: "", duration: nil,
                       loggedFromGuidedSession: true, intensity: .moderate, exerciseResults: [result])
    }

    func handWorkout(_ text: String) -> Workout {
        Workout(name: "Legs", type: .lower, exercises: text, rpe: nil, notes: "", duration: nil, intensity: .moderate)
    }

    /// Edits the first draft of `workout` with `change` and writes it back, as the Edit sheet's save does.
    func edited(_ workout: Workout, _ change: (inout ExerciseSetsDraft) -> Void) throws -> Workout {
        let original = WorkoutSetEditing.drafts(for: workout, defaultUnit: .lb)
        var drafts = original
        try #require(!drafts.isEmpty)
        change(&drafts[0])
        return WorkoutSetEditing.applying(drafts, original: original, to: workout)
    }

    /// The load engine's next bench session from `workouts` logged on day 20, planned on day 22.
    func nextBench(after workouts: [Workout]) -> LiftPlan {
        let todayKey = dayKey(22)
        let days = [dayKey(20): FernletDay(date: dayKey(20), workouts: workouts)]
        let context = WorkoutLoadContextBuilder.build(
            days: days, today: FernletDay(date: todayKey), todayKey: todayKey, settings: FernletSettings(),
            locale: Locale(identifier: "en_US")
        )
        return WorkoutLoadEngine.plan(WorkoutLoadEngine.LiftInputs(
            scheme: RepScheme(low: 8, high: 12), baseSets: 3, exposures: context.history(for: "Bench press"),
            equipment: .barbell, isLowerBody: false, defaultUnit: .lb, today: day(22)
        ))
    }

    func rows(_ sets: [(Int, String)]) -> [SetRowDraft] {
        sets.map { SetRowDraft(reps: $0.0, weight: $0.1) }
    }

    // MARK: - Editing round-trips

    @Test func aCorrectedSetRewritesTheRecordAndItsLineTogether() throws {
        let workout = guidedWorkout(guidedBench())
        let fixed = try edited(workout) { $0.rows[2].reps = 6; $0.rows[2].weight = "95" }
        let result = try #require(fixed.exerciseResults?.first)
        #expect(result.actualReps == [8, 8, 6])
        #expect(result.setWeights == [100, 100, 95])
        #expect(result.selectedWeight == 100)
        #expect((result.rangeLow, result.rangeHigh, result.suggestedWeight) == (95, 110, 100))
        #expect(fixed.exerciseLines == [
            "Warm-up stretch flow - 8 min",
            "Bench press - 3 x 8 @ 100 lb (did 8 @ 100, 8 @ 100, 6 @ 95)",
            "Cool-down stretches - 3 min",
        ])
        let parsed = try #require(ExerciseLineParser.parse(fixed.exerciseLines[1]))
        #expect((parsed.sets, parsed.repsCount, parsed.weight, parsed.weightUnit) == (3, 8, 100, "lb"))

        let stored = try JSONDecoder().decode(Workout.self, from: JSONEncoder().encode(fixed))
        #expect(stored.exerciseResults == fixed.exerciseResults)
        #expect(stored.exercises == fixed.exercises)
        let reopened = WorkoutSetEditing.drafts(for: stored, defaultUnit: .kg)
        #expect(reopened.first?.loggedSets == [
            LoggedSet(reps: 8, weight: 100), LoggedSet(reps: 8, weight: 100), LoggedSet(reps: 6, weight: 95),
        ])
        #expect(reopened.first?.unit == .lb)
    }

    @Test func puttingTheSetsBackReadsAsCompletedAsPrescribedAgain() throws {
        let workout = guidedWorkout(guidedBench())
        let fixed = try edited(workout) { $0.rows[2].reps = 6; $0.rows[2].weight = "95" }
        let undone = try edited(fixed) { $0.rows[2].reps = 8; $0.rows[2].weight = "100" }
        #expect(undone.exerciseResults == workout.exerciseResults)
        #expect(undone.exercises == workout.exercises)
    }

    @Test func effortAndReasonAreEditableAndAnUnknownTokenSurvivesOtherEdits() throws {
        let rated = try edited(guidedWorkout(guidedBench())) { $0.lastRep = .slow; $0.overrideReason = .pain }
        #expect(rated.exerciseResults?.first?.effort == .tough && rated.exerciseResults?.first?.lastRep == .slow)
        #expect(rated.exerciseResults?.first?.overrideReason == .pain)

        var future = guidedBench()
        future.effortToken = "exhausted"
        let kept = try edited(guidedWorkout(future)) { $0.rows[0].reps = 7 }
        #expect(kept.exerciseResults?.first?.effortToken == "exhausted")
        #expect(kept.exerciseResults?.first?.actualReps == [7, 8, 8])
    }

    @Test func aCorrectedUnitRelabelsTheLiftWithoutConvertingIt() throws {
        let fixed = try edited(guidedWorkout(guidedBench(selected: 45))) { $0.unit = .kg }
        let result = try #require(fixed.exerciseResults?.first)
        #expect(result.unit == .kg)
        #expect(result.selectedWeight == 45)
        #expect(fixed.exerciseLines.contains("Bench press - 3 x 8 @ 45 kg"))
    }

    @Test func untouchedDraftsChangeNothing() throws {
        let workout = guidedWorkout(guidedBench())
        let drafts = WorkoutSetEditing.drafts(for: workout, defaultUnit: .lb)
        #expect(WorkoutSetEditing.applying(drafts, original: drafts, to: workout) == workout)
        let hand = handWorkout("Squat 5x5 @225lb\nPlank 3 x 30 s")
        let handDrafts = WorkoutSetEditing.drafts(for: hand, defaultUnit: .lb)
        #expect(WorkoutSetEditing.applying(handDrafts, original: handDrafts, to: hand) == hand)
    }

    @Test func onlyRecordsAndHandWrittenSetLinesAreEditableAndHealthImportsNever() {
        #expect(WorkoutSetEditing.drafts(for: guidedWorkout(guidedBench()), defaultUnit: .lb).map(\.name) == ["Bench press"])
        let planOnly = Workout(name: "Push", type: .upper, exercises: "Bench press - 3 x 8", rpe: nil, notes: "",
                               duration: nil, loggedFromGuidedSession: true, intensity: .moderate)
        #expect(WorkoutSetEditing.drafts(for: planOnly, defaultUnit: .lb).isEmpty)
        let hand = handWorkout("Squat 5x5 @225lb\nPlank 3 x 30 s\nCurl 3x8-12\n20 min row")
        let drafts = WorkoutSetEditing.drafts(for: hand, defaultUnit: .kg)
        #expect(drafts.map(\.name) == ["Squat"])
        #expect(drafts.first?.loggedSets == Array(repeating: LoggedSet(reps: 5, weight: 225), count: 5))
        #expect(drafts.first?.unit == .lb)
        var imported = guidedWorkout(guidedBench())
        imported.healthKitUUID = UUID()
        #expect(imported.isHealthImported)
        #expect(WorkoutSetEditing.drafts(for: imported, defaultUnit: .lb).isEmpty)
    }

    /// The owner's log of 2026-12-22: a lift typed without its sets, then the same lift logged properly.
    @Test func aWordedLineInAGuidedLogCanBeCorrectedOrTakenOut() throws {
        var workout = guidedWorkout(guidedBench())
        workout.exercises += "\nBench press 6 reps\nBack squat 3 sets"
        let original = WorkoutSetEditing.drafts(for: workout, defaultUnit: .lb)
        #expect(original.map(\.origin) == [.result(0), .line("Bench press 6 reps")], "listed beside the lift's own record")
        #expect(original[1].loggedSets == [LoggedSet(reps: 6, weight: nil)])

        var drafts = original
        drafts[1].rows[0].reps = 5
        let corrected = WorkoutSetEditing.applying(drafts, original: original, to: workout)
        #expect(corrected.exerciseResults?.count == 2)
        #expect(corrected.exerciseLines.contains("Bench press - 1 x 5"))
        #expect(!corrected.exerciseLines.contains("Bench press 6 reps"))

        drafts.remove(at: 1)
        let gone = WorkoutSetEditing.removedLines(drafts, original: original)
        #expect(gone == ["Bench press 6 reps"])
        let removed = WorkoutSetEditing.removing(lines: gone, from: workout)
        #expect(removed.exerciseLines == workout.exerciseLines.filter { $0 != "Bench press 6 reps" })
        #expect(removed.exerciseResults == workout.exerciseResults)
    }

    @Test func aLineWithNoSetsToCorrectCanBeTakenOutButARecordsCannot() {
        var workout = guidedWorkout(guidedBench())
        workout.exercises += "\nBack squat 3 sets\nBack squat 3 sets\nEasy cardio - 20 min"
        let drafts = WorkoutSetEditing.drafts(for: workout, defaultUnit: .lb)
        let plain = WorkoutSetEditing.plainLines(of: workout, drafts: drafts)
        #expect(plain.filter { $0 == "Back squat 3 sets" }.count == 2)
        #expect(!plain.contains(guidedBench().loggedLine))
        #expect(!plain.contains("Easy cardio - 20 min"), "its minutes are recorded elsewhere")
        let once = WorkoutSetEditing.removing(lines: ["Back squat 3 sets"], from: workout)
        #expect(once.exerciseLines.filter { $0 == "Back squat 3 sets" }.count == 1)
        var imported = workout
        imported.healthKitUUID = UUID()
        #expect(WorkoutSetEditing.plainLines(of: imported, drafts: []).isEmpty)
        #expect(WorkoutSetEditing.removing(lines: ["Back squat 3 sets"], from: imported) == imported)
    }

    @Test func aCorrectedHandWrittenLineBecomesARecordInPlace() throws {
        let hand = handWorkout("Squat 5x5 @225lb\nPlank 3 x 30 s")
        let fixed = try edited(hand) { $0.rows[4].reps = 3 }
        let result = try #require(fixed.exerciseResults?.first)
        #expect(fixed.exerciseResults?.count == 1)
        #expect((result.name, result.prescribedSets, result.targetReps) == ("Squat", 5, 5))
        #expect(result.actualReps == [5, 5, 5, 5, 3])
        #expect(result.selectedWeight == 225)
        #expect(result.unit == .lb)
        #expect(fixed.exerciseLines == ["Squat - 5 x 5 @ 225 lb (did 5, 5, 5, 5, 3)", "Plank 3 x 30 s"])
    }

    @Test func replacingALineLeavesTheRestAndAppendsWhenItIsGone() {
        var workout = handWorkout("A 3x5\n  B 3x5  \nC 3x5")
        workout.replaceExerciseLine("B 3x5", with: "B - 3 x 5 @ 100 lb")
        #expect(workout.exercises == "A 3x5\nB - 3 x 5 @ 100 lb\nC 3x5")
        workout.replaceExerciseLine("D 3x5", with: "D - 3 x 5")
        #expect(workout.exerciseLines.last == "D - 3 x 5")
        var empty = handWorkout("")
        empty.replaceExerciseLine("", with: "E - 1 x 1")
        #expect(empty.exercises == "E - 1 x 1")
    }

    // MARK: - The draft's rows

    @Test func rowsAddRepeatAndRemoveWithinTheirBounds() {
        var draft = ExerciseSetsDraft.blank(name: "Bench press", unit: .lb, equipment: .barbell)
        draft.rows[0].weight = "100"
        draft.addSet()
        #expect(draft.rows.map(\.reps) == [8, 8])
        #expect(draft.rows[1].weight.isEmpty)
        #expect(draft.inheritedWeight(before: 1) == 100)
        draft.rows[1].weight = "95"
        draft.repeatLastSet()
        #expect(draft.rows.last?.weight == "95")
        #expect(draft.loggedSets.map(\.weight) == [100, 95, 95])
        for _ in 0..<(ExerciseResult.maxSets + 5) { draft.repeatLastSet() }
        #expect(draft.rows.count == ExerciseResult.maxSets)
        for row in draft.rows { draft.removeSet(id: row.id) }
        #expect(draft.rows.count == 1)
    }

    @Test func typedWeightsReadLocaleTolerantlyAndBlanksRepeatTheSetAbove() {
        #expect(SetRowDraft.weight(from: "62,5") == 62.5)
        #expect(SetRowDraft.weight(from: " 62.5 ") == 62.5)
        #expect(SetRowDraft.weight(from: "100 lb") == 100)
        #expect(SetRowDraft.weight(from: "") == nil)
        #expect(SetRowDraft.weight(from: "heavy") == nil)
        #expect(SetRowDraft.weight(from: "-5") == nil)
        let sets = [LoggedSet(reps: 8, weight: nil), LoggedSet(reps: 8, weight: 100), LoggedSet(reps: 8, weight: nil),
                    LoggedSet(reps: 6, weight: 95), LoggedSet(reps: 6, weight: nil)]
        #expect(LoggedSet.filledWeights(sets) == [100, 100, 100, 95, 95])
        #expect(LoggedSet.filledWeights([LoggedSet(reps: 10, weight: nil)]) == nil)
    }

    // MARK: - A corrected set feeds the engine

    @Test func aCorrectedMissChangesTheNextPrescription() throws {
        let workout = guidedWorkout(guidedBench())
        let before = nextBench(after: [workout])
        #expect(before.change == .moreReps)
        #expect((before.reps, before.prescription?.suggested) == (9, 100))

        // One miss now holds the load rather than cutting it (round 2, G10: lighter takes two misses in
        // a row on unflagged days), so the corrected miss stops the rep step and repeats today's weight.
        let missed = try edited(workout) { $0.rows[2].reps = 5 }
        let after = nextBench(after: [missed])
        #expect(after.change == .same)
        #expect((after.reps, after.prescription?.suggested) == (8, 100))
    }

    @Test func aCorrectedWeightIsWhatTheNextSessionBuildsOn() throws {
        let workout = guidedWorkout(guidedBench())
        let heavier = try edited(workout) { draft in
            for index in draft.rows.indices { draft.rows[index].weight = "110" }
        }
        #expect(heavier.exerciseResults?.first?.setWeights == nil)
        let plan = nextBench(after: [heavier])
        #expect(plan.change == .moreReps)
        #expect(plan.prescription?.suggested == 110)
    }

    @Test func aLighterLastSetRepeatsTheLoadInsteadOfProgressing() throws {
        let dropped = try edited(guidedWorkout(guidedBench())) { $0.rows[2].weight = "95" }
        let droppedResult = try #require(dropped.exerciseResults?.first)
        let exposure = LiftExposure(date: day(20), result: droppedResult)
        #expect(exposure.weight == 100)
        #expect(exposure.workingSetReps == [8, 8])
        #expect((exposure.lighterSets, exposure.shortfall, exposure.completed) == (1, 0, false))
        let plan = nextBench(after: [dropped])
        #expect(plan.change == .same)
        #expect((plan.reps, plan.prescription?.suggested) == (8, 100))
    }

    // MARK: - w2 the question before a weight far above the rest is saved

    @Test func aSetMoreThanOneAndAHalfTimesLastTimeOrTheOtherSetsAsksOnce() throws {
        func ask(_ weights: [Double?], last: Double? = nil, settled: Set<String> = []) -> SetWeightQuestion? {
            SetWeightCheck.question(lift: "Bench press", weights: weights, lastTime: last, unit: .lb, settled: settled)
        }
        // Last time: exactly 1.5 times saves quietly, a hair over asks.
        #expect(ask([75, 75, 75], last: 50) == nil)
        let overLast = try #require(ask([50, 50, 500], last: 50))
        #expect((overLast.weight, overLast.usual, overLast.reference) == (500, 50, .lastTime))
        #expect(ask([75.5], last: 50)?.reference == .lastTime)
        // The session's other sets, when there is no last time (or it does not stand out against it).
        let overOthers = try #require(ask([50, 50, 500]))
        #expect((overOthers.weight, overOthers.usual, overOthers.reference) == (500, 50, .otherSets))
        #expect(ask([100, 100, 150]) == nil, "exactly 1.5 times the other sets")
        #expect(ask([100, 100, 155])?.usual == 100)
        #expect(ask([135, 185, 225, 275], last: 250) == nil, "a pyramid climbs in steps under 1.5 times")
        #expect(ask([500, 500, 50], last: 450) == nil, "only the heaviest is ever asked about, never a lighter set")
        // Nothing to compare against, blanks and zeros.
        #expect(ask([500]) == nil)
        #expect(ask([nil, 0, nil], last: 50) == nil)
        #expect(ask([], last: 50) == nil)
        // Never twice for the same value; a different value asks again.
        let asked = SetWeightCheck.key(lift: "bench press", weight: 500)
        #expect(overLast.key == asked, "the key reads the lift by its normalized name")
        #expect(ask([50, 50, 500], last: 50, settled: [asked]) == nil)
        #expect(ask([50, 50, 5000], last: 50, settled: [asked])?.weight == 5000)
        #expect(SetWeightCheck.key(lift: "Squat", weight: 500) != asked, "another lift's 500 is its own question")
        // Last time in the other unit is converted before it is compared.
        #expect(SetWeightCheck.weight(100, unitToken: "kg", in: .lb).map { ($0 * 10).rounded() / 10 } == 220.5)
        #expect(SetWeightCheck.weight(100, unitToken: nil, in: .kg) == 100)
        #expect(SetWeightCheck.weight(0, unitToken: "lb", in: .lb) == nil && SetWeightCheck.weight(nil, unitToken: "lb", in: .lb) == nil)
    }

    @Test func theEditSheetAsksOnlyAboutAChangedLiftsNewWeight() throws {
        let workout = guidedWorkout(guidedBench(selected: 50))
        let original = WorkoutSetEditing.drafts(for: workout, defaultUnit: .lb)
        func ask(_ drafts: [ExerciseSetsDraft], settled: Set<String> = [], last: Double? = 50) -> SetWeightQuestion? {
            WorkoutSetEditing.weightQuestion(in: drafts, original: original, settled: settled) { _, _ in last }
        }
        #expect(ask(original) == nil, "an untouched lift is never asked about")
        var typo = original
        typo[0].rows[2].weight = "500"
        let asked = try #require(ask(typo))
        #expect((asked.lift, asked.weight, asked.usual, asked.unit) == ("Bench press", 500, 50, .lb))
        #expect(ask(typo, settled: [asked.key]) == nil, "Keep 500 or Fix it: the same value is not asked about again")
        // Only the reps changed: the weights the sheet opened with were saved once already.
        var heavyAlready = WorkoutSetEditing.drafts(for: guidedWorkout(guidedBench(selected: 500)), defaultUnit: .lb)
        let openedHeavy = heavyAlready
        heavyAlready[0].rows[0].reps = 6
        let question = WorkoutSetEditing.weightQuestion(in: heavyAlready, original: openedHeavy, settled: []) { _, _ in 50 }
        #expect(question == nil)
        // A blank row repeats the set above it, as it will be saved.
        var blank = original
        blank[0].rows[0].weight = "500"
        blank[0].rows[1].weight = ""
        blank[0].rows[2].weight = ""
        #expect(blank[0].filledWeights == [500, 500, 500])
        #expect(ask(blank)?.reference == .lastTime)
        #expect(ask(blank, last: nil) == nil, "every set at one weight and no last time: nothing to compare")
    }

    @Test func theRunnersRepsEditorAsksAboutATypedWeightFarAboveLastTime() throws {
        let weight = WeightPrescription(low: 45, high: 55, suggested: 50, step: 5, unit: .lb, confidence: .low)
        let step = PrescribedExercise(
            name: "Bench press", sets: 3, reps: "8", role: .main, fromCatalog: true,
            guidance: LoadGuidance(targetReps: 8, prescription: weight, equipment: .barbell, unit: .lb)
        )
        let tracking = try #require(GuidedRunLoadLog.tracking(for: step))
        let last = GuidedWorkoutRunState.LastTime(sets: 3, reps: "8", weight: 50, unitRaw: "lb")
        var rows = GuidedRepsRow.rows(for: tracking, sets: 3)
        let opened = SetWeightCheck.keys(lift: step.name, weights: GuidedRepsRow.filledWeights(rows))
        #expect(GuidedRepsRow.weightQuestion(for: rows, lift: step.name, tracking: tracking, lastTime: last, settled: opened) == nil)
        rows[2].weight = "500"
        let asked = try #require(
            GuidedRepsRow.weightQuestion(for: rows, lift: step.name, tracking: tracking, lastTime: last, settled: opened)
        )
        #expect((asked.weight, asked.usual, asked.reference) == (500, 50, .lastTime))
        #expect(asked.titleText == "500 lb? Last time was 50." && asked.keepText == "Keep 500")
        var others = asked
        others.reference = .otherSets
        #expect(others.titleText == "500 lb? Your next heaviest set is 50.")
        let settled = opened.union([asked.key])
        #expect(GuidedRepsRow.weightQuestion(for: rows, lift: step.name, tracking: tracking, lastTime: last, settled: settled) == nil)
        // Last time logged in kilograms is read in the lift's pounds: 30 kg is about 66 lb, so 90 lb is under 1.5 times.
        let metric = GuidedWorkoutRunState.LastTime(sets: 3, reps: "8", weight: 30, unitRaw: "kg")
        rows[2].weight = "90"
        rows[0].weight = "90"
        rows[1].weight = "90"
        #expect(GuidedRepsRow.weightQuestion(for: rows, lift: step.name, tracking: tracking, lastTime: metric, settled: opened) == nil)
    }

    // MARK: - Set-by-set entry records what a guided run records

    @Test func aLiftEnteredSetBySetIsRecordedAsTheRunnerRecordsIt() throws {
        let weight = WeightPrescription(low: 95, high: 110, suggested: 100, step: 5, unit: .lb, confidence: .low)
        let step = PrescribedExercise(
            name: "Bench press", sets: 3, reps: "8", role: .main, fromCatalog: true,
            guidance: LoadGuidance(targetReps: 8, prescription: weight, equipment: .barbell, unit: .lb)
        )
        let exercise = GuidedWorkoutRunState.Exercise(
            id: step.id, name: step.name, sets: step.sets, reps: step.reps, roleRaw: "main", fromCatalog: true,
            restSeconds: 90, holdSeconds: nil, blockRaw: step.block.rawValue, tracking: GuidedRunLoadLog.tracking(for: step)
        )
        var run = GuidedWorkoutRunState(sessionID: UUID(), committedDayKey: dayKey(20), intensityRaw: "moderate",
                                        title: "Push", suggestionExercisesText: "", suggestionNotes: "",
                                        sessionKindRaw: "strength", exercises: [exercise])
        run.setActualReps([8, 8, 6], forExercise: step.id)
        let guided = try #require(GuidedRunLoadLog.log(for: run)?.results.first)

        var draft = ExerciseSetsDraft.blank(name: "Bench press", unit: .lb, equipment: .barbell)
        draft.rows = rows([(8, "100"), (8, ""), (6, "")])
        let manual = try #require(draft.handLoggedResult())

        #expect(manual.loggedLine == guided.loggedLine)
        #expect(manual.loggedLine == "Bench press - 3 x 8 @ 100 lb (did 8, 8, 6)")
        #expect(manual.loggedSets == guided.loggedSets)
        #expect((manual.prescribedSets, manual.targetReps, manual.actualReps) == (3, 8, [8, 8, 6]))
        #expect(manual.unit == .lb)
        #expect(manual.equipment == .barbell)
        #expect(manual.workingWeight == 100)
        let fromGuided = LiftExposure(date: day(20), result: guided)
        let fromManual = LiftExposure(date: day(20), result: manual)
        #expect((fromManual.weight, fromManual.unit, fromManual.targetReps) == (fromGuided.weight, fromGuided.unit, fromGuided.targetReps))
        #expect((fromManual.repsPerSet, fromManual.setWeights) == (fromGuided.repsPerSet, fromGuided.setWeights))
        #expect((fromManual.completed, fromManual.shortfall, fromManual.structured) == (false, 2, true))
        #expect(WorkoutLoadEngine.estimatedMax(of: fromManual, in: .lb) == WorkoutLoadEngine.estimatedMax(of: fromGuided, in: .lb))
    }

    @Test func differentWeightsPerSetAreKeptAsStructureAndAsText() throws {
        var draft = ExerciseSetsDraft.blank(name: "Romanian deadlift", unit: .kg, equipment: .barbell)
        draft.rows = rows([(8, "62,5"), (8, ""), (6, "60")])
        let result = try #require(draft.handLoggedResult())
        #expect(result.setWeights == [62.5, 62.5, 60])
        #expect((result.selectedWeight, result.targetReps) == (62.5, 8))
        #expect(result.loggedLine == "Romanian deadlift - 3 x 8 @ 62.5 kg (did 8 @ 62.5, 8 @ 62.5, 6 @ 60)")
        let parsed = try #require(ExerciseLineParser.parse(result.loggedLine))
        #expect((parsed.sets, parsed.repsCount, parsed.weight, parsed.weightUnit) == (3, 8, 62.5, "kg"))

        let entry = WorkoutExerciseEntry(exercise: ExerciseTarget(name: "Romanian deadlift", primaryMuscles: []),
                                         sets: "", reps: "", weight: "", speed: "", incline: "", details: "",
                                         result: result)
        #expect(entry.summary == result.loggedLine)
        #expect(entry.detailSummary == "3 x 8 @ 62.5 kg (did 8 @ 62.5, 8 @ 62.5, 6 @ 60)")
    }

    @Test func aBodyweightLiftEnteredSetBySetCarriesNoWeight() throws {
        var draft = ExerciseSetsDraft.blank(name: "Pull-up", unit: .lb, equipment: .bodyweight)
        draft.rows = rows([(10, ""), (8, ""), (6, "")])
        let result = try #require(draft.handLoggedResult())
        #expect(result.selectedWeight == nil && result.unit == nil && result.setWeights == nil)
        #expect(result.loggedLine == "Pull-up - 3 x 10 (did 10, 8, 6)")
        #expect(ExerciseSetsDraft.blank(name: "  ", unit: .lb, equipment: nil).handLoggedResult() == nil)
    }

    @Test func theEngineReadsARowsRecordAndItsOtherHandWrittenLines() throws {
        var squat = ExerciseSetsDraft.blank(name: "Back squat", unit: .lb, equipment: .barbell)
        squat.rows = rows([(5, "200"), (5, ""), (5, "")])
        let record = try #require(squat.handLoggedResult())
        let text = "\(record.loggedLine)\nBack squat 1x3 @250 lb\nBench press 3x8 @135 lb"
        let row = Workout(name: "Mixed", type: .fullBody, exercises: text, rpe: nil, notes: "", duration: nil,
                          intensity: .moderate, exerciseResults: [record])
        let todayKey = dayKey(22)
        let context = WorkoutLoadContextBuilder.build(
            days: [dayKey(20): FernletDay(date: dayKey(20), workouts: [row])], today: FernletDay(date: todayKey),
            todayKey: todayKey, settings: FernletSettings(), locale: Locale(identifier: "en_US")
        )
        #expect(context.history(for: "Back squat").map(\.weight) == [200])
        #expect(context.history(for: "Back squat").map(\.structured) == [true])
        #expect(context.history(for: "Bench press").map(\.weight) == [135])
        #expect(context.history(for: "Bench press").map(\.structured) == [false])
    }

    // MARK: - Old and newer records decode

    @Test func aResultFromBeforePerSetWeightsDecodesAndKeepsItsShape() throws {
        let json = #"{"compoundsBefore":0,"name":"Bench press","prescribedSets":3,"selectedWeight":105,"targetReps":8,"unitToken":"lb"}"#
        let result = try JSONDecoder().decode(ExerciseResult.self, from: Data(json.utf8))
        #expect(result.setWeights == nil && result.parkedUnknownKeys.isEmpty)
        #expect(result.loggedLine == "Bench press - 3 x 8 @ 105 lb")
        // Re-encoded, it carries exactly the keys it came with: no per-set or parking artifact.
        let reencoded = try JSONEncoder().encode(result)
        let object = try #require(try JSONSerialization.jsonObject(with: reencoded) as? [String: Any])
        #expect(Set(object.keys) == ["compoundsBefore", "name", "prescribedSets", "selectedWeight", "targetReps", "unitToken"])
        #expect(try JSONDecoder().decode(ExerciseResult.self, from: reencoded) == result)
    }

    @Test func aNewerBuildsKeysAreParkedAndWrittenBack() throws {
        let json = #"{"name":"Bench press","prescribedSets":2,"targetReps":8,"selectedWeight":100,"unitToken":"lb","setWeights":[100,95],"futureTempo":{"down":3,"cues":["slow"]}}"#
        let result = try JSONDecoder().decode(ExerciseResult.self, from: Data(json.utf8))
        #expect(result.setWeights == [100, 95])
        #expect(result.parkedUnknownKeys["futureTempo"] == .object(["down": .integer(3), "cues": .array([.string("slow")])]))
        let again = try JSONDecoder().decode(ExerciseResult.self, from: JSONEncoder().encode(result))
        #expect(again == result)
        var corrected = result
        corrected.record([LoggedSet(reps: 8, weight: 100), LoggedSet(reps: 7, weight: 100)], unit: .lb)
        #expect(corrected.parkedUnknownKeys == result.parkedUnknownKeys)
    }

    @Test func implausibleOrMisalignedWeightsReadAsAbsent() throws {
        let negative = #"{"name":"Bench press","prescribedSets":2,"targetReps":8,"selectedWeight":100,"unitToken":"lb","setWeights":[100,-5]}"#
        let decoded = try JSONDecoder().decode(ExerciseResult.self, from: Data(negative.utf8))
        #expect(decoded.setWeights == nil)
        let misaligned = ExerciseResult(name: "Bench press", prescribedSets: 3, targetReps: 8, selectedWeight: 100,
                                        unit: .lb, setWeights: [100, 95])
        #expect(misaligned.alignedSetWeights == nil)
        #expect(misaligned.workingWeight == 100)
        #expect(misaligned.loggedLine == "Bench press - 3 x 8 @ 100 lb")
        let exposure = LiftExposure(date: day(0), weight: 100, unit: .lb, targetReps: 8, repsPerSet: [8, 8, 8],
                                    setWeights: [100, 95])
        #expect(exposure.setWeights == nil && exposure.completed)
    }

    @Test func aWorkoutWithPerSetWeightsRoundTripsAndOneWithoutStaysByteIdentical() throws {
        var draft = ExerciseSetsDraft.blank(name: "Bench press", unit: .lb, equipment: .barbell)
        draft.rows = rows([(8, "100"), (8, ""), (6, "95")])
        let result = try #require(draft.handLoggedResult())
        let workout = Workout(name: "Push", type: .upper, exercises: result.loggedLine, rpe: nil, notes: "",
                              duration: nil, intensity: .moderate, exerciseResults: [result])
        let decoded = try JSONDecoder().decode(Workout.self, from: JSONEncoder().encode(workout))
        #expect(decoded.exerciseResults == [result])
        let plain = handWorkout("Squat 5x5 @225lb")
        let encoded = try #require(String(data: JSONEncoder().encode(plain), encoding: .utf8))
        #expect(!encoded.contains("exerciseResults") && !encoded.contains("setWeights"))
    }
}

// MARK: - w6 (W11) a unit change converts the stored range

extension WorkoutSetEditingTests {

    /// 100 lb in a 95–110 lb range, corrected to 45 kg in the Edit sheet: the range stayed in pounds,
    /// so 45 read as far under it — a lighter override, dropped from the trend.
    @Test func changingTheUnitConvertsTheStoredRange() throws {
        let workout = guidedWorkout(guidedBench())
        let saved = try edited(workout) { draft in
            draft.unit = .kg
            draft.rows = rows([(8, "45"), (8, "45"), (8, "45")])
        }
        let result = try #require(saved.exerciseResults?.first)
        #expect((result.unit, result.selectedWeight) == (.kg, 45))
        let low = try #require(result.rangeLow)
        let high = try #require(result.rangeHigh)
        let suggested = try #require(result.suggestedWeight)
        #expect(abs(low - 95 / LoadUnit.poundsPerKilogram) < 0.001)
        #expect(abs(high - 110 / LoadUnit.poundsPerKilogram) < 0.001)
        #expect(abs(suggested - 100 / LoadUnit.poundsPerKilogram) < 0.001)
        let exposure = LiftExposure(date: day(20), result: result)
        #expect(exposure.overrideDirection == nil, "45 kg is inside what was 95–110 lb")
        #expect(WorkoutTrend.isEvidence(exposure))
        #expect(result.loggedLine == "Bench press - 3 x 8 @ 45 kg")
        // The same unit changes nothing, and an unloaded record has no range to convert.
        var same = guidedBench()
        same.record([LoggedSet(reps: 8, weight: 105), LoggedSet(reps: 8, weight: 105), LoggedSet(reps: 8, weight: 105)], unit: .lb)
        #expect((same.rangeLow, same.rangeHigh, same.suggestedWeight) == (95, 110, 100))
        // The next plan reads last time in kilograms, inside its range.
        let next = nextBench(after: [saved])
        #expect(next.unit == .kg)
        #expect(next.previousWeight == 45)
    }

    /// w2: of several hand-written lines of one lift on one day, the one with the most sets is the
    /// session — a single heavier line no longer becomes next time's weight.
    @Test func severalHandWrittenLinesKeepTheOneWithTheMostSets() {
        let plan = nextBench(after: [handWorkout("Bench press 3x8 @ 100 lb\nBench press 1x8 @ 300 lb")])
        #expect(plan.previousWeight == 100)
        let tie = nextBench(after: [handWorkout("Bench press 3x8 @ 100 lb\nBench press 3x8 @ 110 lb")])
        #expect(tie.previousWeight == 110, "a tie keeps the heavier")
    }

    // MARK: - Adding to a logged workout (owner, 2026-11-29: log as you go)

    /// A lift added in the Edit sheet joins the log: its record after the others, its line appended,
    /// every existing line and record untouched.
    @Test func aLiftAddedInTheEditSheetJoinsTheLog() throws {
        let workout = guidedWorkout(guidedBench())
        let original = WorkoutSetEditing.drafts(for: workout, defaultUnit: .lb)
        var added = ExerciseSetsDraft.blank(name: "Barbell row", unit: .lb, equipment: .barbell)
        added.rows = rows([(10, "95"), (10, ""), (8, "")])
        let saved = WorkoutSetEditing.applying(original + [added], original: original, to: workout)

        let results = try #require(saved.exerciseResults)
        #expect(results.count == 2)
        #expect(results[0] == guidedBench(), "the logged lift changed")
        #expect(results[1].name == "Barbell row")
        #expect(results[1].actualReps == [10, 10, 8])
        #expect(Array(saved.exerciseLines.prefix(3)) == workout.exerciseLines)
        #expect(saved.exerciseLines.last == results[1].loggedLine)

        // Reopened, the added lift is one of the editable lifts, once.
        let reopened = WorkoutSetEditing.drafts(for: saved, defaultUnit: .lb)
        #expect(reopened.map(\.name) == ["Bench press", "Barbell row"])
    }

    /// Logging as you go (owner's gym report 2026-12-15): a lift first saved with one set and grown to three
    /// in later visits reads "3 x 10", with its one line rewritten in place. A guided lift keeps its plan.
    @Test func aLiftGrownSetBySetCountsItsSets() throws {
        let workout = handWorkout("Plank hold")
        var first = ExerciseSetsDraft.blank(name: "Leg extension", unit: .lb, equipment: nil)
        first.rows = rows([(10, "120")])
        let once = WorkoutSetEditing.applying([first], original: [], to: workout)
        #expect(once.exerciseLines.last == "Leg extension - 1 x 10 @ 120 lb")

        let opened = WorkoutSetEditing.drafts(for: once, defaultUnit: .lb)
        var grown = opened
        let at = try #require(grown.firstIndex { $0.name == "Leg extension" })
        grown[at].rows = rows([(10, "120"), (10, "130"), (10, "140")])
        let saved = WorkoutSetEditing.applying(grown, original: opened, to: once)
        let result = try #require(saved.exerciseResults?.last)
        #expect(result.prescribedSets == 3)
        #expect(saved.exerciseLines == ["Plank hold", "Leg extension - 3 x 10 @ 140 lb (did 10 @ 120, 10 @ 130, 10 @ 140)"])

        let guided = guidedWorkout(guidedBench())
        let guidedOpened = WorkoutSetEditing.drafts(for: guided, defaultUnit: .lb)
        var extra = guidedOpened
        extra[0].rows = rows([(8, "100"), (8, "100"), (8, "100"), (6, "100")])
        let guidedSaved = WorkoutSetEditing.applying(extra, original: guidedOpened, to: guided)
        #expect(guidedSaved.exerciseResults?.first?.prescribedSets == 3, "a guided plan is history")
    }

    /// Adding to a hand-logged row with nothing parseable keeps its lines and appends the new one.
    @Test func addingToAnEmptyHandLogAppendsTheLift() throws {
        let workout = handWorkout("Plank hold")
        var added = ExerciseSetsDraft.blank(name: "Goblet squat", unit: .lb, equipment: nil)
        added.rows = rows([(12, "40")])
        let saved = WorkoutSetEditing.applying([added], original: [], to: workout)
        #expect(saved.exerciseLines.first == "Plank hold")
        #expect(saved.exerciseLines.count == 2)
        #expect(saved.exerciseResults?.count == 1)
    }

    /// An exercise without sets is appended as its line, in order, blanks skipped.
    @Test func linesAddedWithoutSetsAreAppendedInOrder() {
        let workout = handWorkout("Squat 5x5 @225lb")
        let saved = WorkoutSetEditing.appending(lines: ["Treadmill 3 mph", "  ", "Rowing machine - 10 min"], to: workout)
        #expect(saved.exerciseLines == ["Squat 5x5 @225lb", "Treadmill 3 mph", "Rowing machine - 10 min"])
        #expect(WorkoutSetEditing.appending(lines: [], to: workout) == workout)
    }

    /// "Add exercise" is offered on Fernlet's own strength rows, never on an activity or a Health import.
    @Test func addingIsOfferedOnlyOnStrengthRowsFernletOwns() {
        #expect(WorkoutSetEditing.canAddExercises(to: handWorkout("Squat 5x5")))
        #expect(WorkoutSetEditing.canAddExercises(to: guidedWorkout(guidedBench())))
        var walk = handWorkout("")
        walk.mode = .activity
        #expect(!WorkoutSetEditing.canAddExercises(to: walk))
        var imported = handWorkout("Squat 5x5")
        imported.healthKitUUID = UUID()
        #expect(!WorkoutSetEditing.canAddExercises(to: imported))
        #expect(WorkoutSetEditing.appending(lines: ["Squat 3x5"], to: imported) == imported)
    }
}
