import FernletCoachLink
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
@testable import Fernlet

/// The questions a plan from a link asks, what each answer does, Undo, and the same plan sent again.
@MainActor
@Suite(.serialized) struct CoachLinkDecisionTests {
    private typealias Bench = CoachLinkTestBench

    private static func with(_ exercise: CoachExercise, _ change: (inout CoachExercise) -> Void) -> CoachExercise {
        var copy = exercise
        change(&copy)
        return copy
    }

    private static func names(_ row: PlannedWorkout?) -> [String] {
        (row?.exerciseLines ?? []).map { String($0.prefix { $0 != "-" }).trimmingCharacters(in: .whitespaces) }
    }

    // MARK: Exercises

    @Test("Each answer is for that one, on that day, and nothing saves until all are given")
    func perOccurrence() throws {
        let bench = Bench()
        bench.store.settings.workoutProfile.avoidedMovements = [.push]
        let backed = Self.with(Bench.bench) { $0.backup = CoachBackupExercise(name: "Barbell row") }
        let clashing = Self.with(Bench.bench) { $0.backup = CoachBackupExercise(name: "Push-up") }
        let decision = try bench.decide(try Bench.url(Bench.plan([
            [Bench.session("One", [backed, Bench.plank])], [Bench.session("Two", [clashing, Bench.plank])],
            [Bench.session("Three", [backed, Bench.plank])],
        ])))
        let questions = decision.exerciseQuestions
        #expect(questions.map(\.id) == ["1/0/0", "2/0/0", "3/0/0"])
        #expect(questions.map(\.dayKey) == [bench.day(0), bench.day(1), bench.day(2)])
        #expect(questions.map(\.backup?.name) == ["Barbell row", nil, "Barbell row"], "a backup has to pass the same check")
        #expect(questions.allSatisfy { !$0.reason.isEmpty })
        #expect(decision.save() == nil)
        #expect(decision.saveProblem == .questionsLeft)
        decision.answer(questions[1], .useBackup)
        #expect(decision.unansweredCount == 3, "there is no such answer without a backup that passes")
        decision.answer(questions[0], .useBackup)
        decision.answer(questions[1], .leaveOut)
        #expect(decision.unansweredCount == 1)
        #expect(decision.save() == nil)
        #expect(bench.rows(0).isEmpty)
        decision.answer(questions[2], .keep)
        let saved = try #require(decision.save())
        #expect(bench.rows(0).first?.exerciseLines.first == "Barbell row - 3 x 8 (rest 90 s)", "the main exercise's sets, reps and rest")
        #expect(Self.names(bench.rows(1).first) == ["Plank"])
        #expect(Self.names(bench.rows(2).first) == ["Bench press", "Plank"])
        #expect(saved.choices.map(\.kind) == [
            .usedBackup(backup: "Barbell row", insteadOf: "Bench press"), .leftOut("Bench press"), .kept("Bench press"),
        ])
    }

    @Test("The coach's weight is saved in the line, and a backup swapped in doesn't take it")
    func weightAndBackup() throws {
        let bench = Bench()
        bench.store.settings.workoutProfile.avoidedMovements = [.push]
        let heavy = Self.with(Bench.bench) {
            $0.weight = CoachExerciseWeight(value: 60, unit: .kg)
            $0.backup = CoachBackupExercise(name: "Barbell row")
        }
        let row = Self.with(Bench.row) { $0.weight = CoachExerciseWeight(value: 135, unit: .lb) }
        let decision = try bench.decide(try Bench.url(Bench.plan([
            [Bench.session("One", [heavy, row])], [Bench.session("Two", [heavy, row])],
        ])))
        let questions = decision.exerciseQuestions
        #expect(questions.count == 2)
        decision.answer(questions[0], .useBackup)
        decision.answer(questions[1], .keep)
        _ = try #require(decision.save())
        #expect(bench.rows(0).first?.exerciseLines == ["Barbell row - 3 x 8 (rest 90 s)", "Barbell row - 3 x 10 @ 135 lb (rest 60 s)"],
                "60 kg was for the bench press")
        #expect(bench.rows(1).first?.exerciseLines == ["Bench press - 3 x 8 @ 60 kg (rest 90 s)", "Barbell row - 3 x 10 @ 135 lb (rest 60 s)"])
    }

    @Test("An unused backup stays for later; one that was used, or that only the plan defines, doesn't")
    func unusedBackup() throws {
        let slot = CoachLinkSlot(day: 1, session: 0)
        let definition = CoachExerciseDefinition(name: "Sam's sled drag", primaryMuscles: ["quads"], equipment: "machine", movementPattern: "locomotion")
        let backed = Self.with(Bench.bench) { $0.backup = CoachBackupExercise(name: "Push-up") }
        let defined = Self.with(Bench.row) { $0.backup = CoachBackupExercise(name: "Sam's sled drag") }
        func settled(_ exercises: [CoachExercise], _ answers: [String: CoachLinkExerciseAnswer] = [:]) -> CoachPlan {
            CoachLinkPlanSettler.settled(Bench.plan(newExercises: [definition], [[Bench.session("S", exercises)]]), slots: [slot], answers: answers).plan
        }
        func backups(_ plan: CoachPlan) -> [String?] { plan.days[0].sessions[0].exercises.map(\.backup?.name) }
        #expect(backups(settled([backed, defined])) == ["Push-up", nil])
        #expect(settled([backed, defined]).newExercises.isEmpty)
        #expect(backups(settled([backed, defined], ["1/0/0": .useBackup])) == [nil, nil])
        let used = settled([defined, defined], ["1/0/0": .useBackup])
        #expect(backups(used) == [nil, "Sam's sled drag"] && used.newExercises == [definition], "it is in the person's list anyway")
    }

    @Test("Half of a pair left alone is an ordinary exercise with the pair's rest")
    func halfAPair() throws {
        let slot = CoachLinkSlot(day: 1, session: 0)
        let first = Self.with(Bench.bench) { $0.superset = "A"; $0.switchSeconds = 5; $0.restSeconds = 120 }
        let second = Self.with(Bench.row) { $0.superset = "A"; $0.switchSeconds = 5; $0.restSeconds = 15 }
        let plan = Bench.plan([[Bench.session("Pair", [first, second, Bench.plank])]])
        func left(_ position: Int) -> [CoachExercise] {
            CoachLinkPlanSettler.settled(plan, slots: [slot], answers: ["1/0/\(position)": .leaveOut]).plan.days[0].sessions[0].exercises
        }
        for position in [0, 1] {
            let alone = try #require(left(position).first)
            #expect(alone.superset == nil)
            #expect(alone.switchSeconds == nil)
            #expect(alone.restSeconds == 120)
        }
        #expect(left(2).map(\.superset) == ["A", "A"])
        #expect(left(2).map(\.restSeconds) == [120, 15])
    }

    @Test("Two supersets that become neighbours stay two, and three minus one is still a superset")
    func otherGroups() {
        let slot = CoachLinkSlot(day: 1, session: 0)
        func member(_ rest: Int) -> CoachExercise { Self.with(Bench.row) { $0.superset = "A"; $0.restSeconds = rest } }
        func settled(_ exercises: [CoachExercise], without position: Int) -> [CoachExercise] {
            CoachLinkPlanSettler.settled(Bench.plan([[Bench.session("S", exercises)]]), slots: [slot],
                                         answers: ["1/0/\(position)": .leaveOut]).plan.days[0].sessions[0].exercises
        }
        #expect(settled([member(90), member(0), Bench.plank, member(60), member(0)], without: 2).map(\.superset) == ["A", "A", "B", "B"])
        let two = settled([member(90), member(0), member(0)], without: 0)
        #expect(two.map(\.superset) == ["A", "A"])
        #expect(two.map(\.restSeconds) == [90, 0])
    }

    @Test("Leaving everything out saves nothing and says why")
    func nothingLeft() throws {
        let bench = Bench()
        bench.store.settings.workoutProfile.avoidedMovements = [.push]
        let swim = bench.planSwim(on: 0)
        let decision = try bench.decide(try Bench.url(Bench.plan([[Bench.session("One", [Bench.bench])]])))
        decision.answer(decision.exerciseQuestions[0], .leaveOut)
        decision.answerAllDays(.swap)
        #expect(decision.save() == nil)
        #expect(decision.saveProblem == .nothingLeft)
        #expect(bench.rows(0) == [swim])
    }

    @Test("An unknown exercise, an unknown backup or a change to a planned workout blocks the plan")
    func blockers() throws {
        let bench = Bench()
        let unknown = CoachExercise(name: "Zorbing with a twist", sets: 3, reps: "8")
        let backed = Self.with(Bench.row) { $0.backup = CoachBackupExercise(name: "Zorbing with a twist") }
        var changing = Bench.plan([[Bench.session("One", [Bench.row])]])
        changing.edits = [CoachPlanEdit(targetID: bench.planSwim(on: 3).id, action: .delete)]
        for plan in [Bench.plan([[Bench.session("One", [unknown])]]), Bench.plan([[Bench.session("One", [backed])]]), changing] {
            let decision = try bench.decide(try Bench.url(plan))
            #expect(!decision.blockers.isEmpty)
            #expect(!decision.canSave)
            #expect(decision.save() == nil)
            #expect(decision.saveProblem == .blocked)
        }
        #expect(bench.rows(0).isEmpty)
        #expect(bench.rows(3).count == 1)
    }

    // MARK: Days

    @Test("Swap and keep both are per day, and a done workout never changes")
    func days() throws {
        let bench = Bench()
        let done = bench.planSwim(on: 0)
        bench.store.completePlannedWorkout(done, date: bench.day(0))
        let logged = bench.store.loadDay(for: bench.day(0)).workouts
        #expect(logged.count == 1)
        for offset in 0...2 { bench.planSwim(on: offset) }
        let one = [Bench.session("Row", [Bench.row])]
        let decision = try bench.decide(try Bench.url(Bench.plan([one, one, one])))
        #expect(decision.dayQuestions.map(\.dayKey) == [bench.day(0), bench.day(1), bench.day(2)])
        #expect(decision.dayQuestions.first?.yours.map(\.name) == ["Swim"])
        #expect(decision.dayQuestions.first?.theirs.map(\.title) == ["Row"])
        decision.answerAllDays(.swap)
        decision.answer(decision.dayQuestions[1], .keepBoth)
        let saved = try #require(decision.save())
        #expect(bench.rows(0).map(\.name) == ["Row"])
        #expect(bench.rows(1).map(\.name) == ["Swim", "Row"])
        #expect(bench.rows(2).map(\.name) == ["Row"])
        #expect(bench.store.loadDay(for: bench.day(0)).workouts == logged)
        #expect(saved.workoutCount == 3)
    }

    @Test("The start is the plan's own day while it is ahead; moving it keeps the answers that still apply")
    func startDay() throws {
        let bench = Bench()
        bench.store.settings.workoutProfile.avoidedMovements = [.push]
        bench.planSwim(on: 4)
        let one = [[Bench.session("One", [Bench.bench, Bench.row])]]
        #expect(try bench.decide(try Bench.url(Bench.plan(start: bench.day(-3), one))).startDayKey == bench.day(0))
        let decision = try bench.decide(try Bench.url(Bench.plan(start: bench.day(4), one)))
        #expect(decision.startDayKey == bench.day(4))
        decision.answer(decision.exerciseQuestions[0], .keep)
        decision.answer(try #require(decision.dayQuestions.first), .swap)
        #expect(decision.canSave)
        decision.startDayKey = bench.day(-1)
        decision.startDayKey = "someday"
        #expect(decision.startDayKey == bench.day(4))
        bench.planSwim(on: 5)
        decision.startDayKey = bench.day(5)
        #expect(decision.exerciseQuestions.map(\.dayKey) == [bench.day(5)])
        #expect(decision.unansweredCount == 1, "the exercise is settled, the new day is not")
        decision.startDayKey = bench.day(4)
        #expect(decision.unansweredCount == 0)
    }

    @Test("A workout planned after the answer is asked about before anything is swapped")
    func calendarMoved() throws {
        let bench = Bench()
        bench.planSwim(on: 0)
        let decision = try bench.decide(try Bench.url(Bench.plan([[Bench.session("Row", [Bench.row])]])))
        decision.answerAllDays(.swap)
        bench.planSwim(on: 0)
        #expect(decision.save() == nil)
        #expect(decision.saveProblem == .questionsLeft)
        #expect(bench.rows(0).count == 2)
    }

    // MARK: Undo

    @Test("Undo restores what was swapped, removes new exercises, and lets the link work again")
    func undo() throws {
        let bench = Bench()
        let swim = bench.planSwim(on: 0)
        let definition = CoachExerciseDefinition(name: "Sam's sled drag", primaryMuscles: ["quads"], equipment: "machine", movementPattern: "locomotion")
        let sled = CoachExercise(name: "Sam's sled drag", sets: 3, reps: "20 m")
        let url = try Bench.url(Bench.plan(newExercises: [definition], [[Bench.session("Sled", [sled])], [Bench.session("Row", [Bench.row])]]))
        let decision = try bench.decide(url)
        decision.answerAllDays(.swap)
        let saved = try #require(decision.save(), "\(decision.blockers.map(\.detail))")
        #expect(bench.store.settings.customExercises.map(\.name) == ["Sam's sled drag"])
        #expect(CoachLinkSaver.undo(saved, in: bench.store))
        #expect(bench.rows(0) == [swim])
        #expect(bench.rows(1).isEmpty)
        #expect(bench.store.settings.customExercises.isEmpty)
        #expect(bench.open(url).isPlan)
    }

    @Test("Undo leaves a workout that was edited or done since")
    func undoKeepsTheirs() throws {
        let bench = Bench()
        let one = [Bench.session("Row", [Bench.row])]
        let saved = try #require(bench.open(try Bench.url(Bench.plan([one, one, one])), Bench.sam).savedPlan)
        bench.store.completePlannedWorkout(try #require(bench.rows(0).first), date: bench.day(0))
        var edited = try #require(bench.rows(1).first)
        edited.notes = "Slower."
        bench.store.planWorkout(edited, date: bench.day(1))
        #expect(CoachLinkSaver.undo(saved, in: bench.store))
        #expect(bench.store.loadDay(for: bench.day(0)).workouts.count == 1)
        #expect(bench.rows(1) == [edited])
        #expect(bench.rows(2).isEmpty)
    }

    // MARK: The same plan again

    /// Four days saved: the first done, the second changed by the person, and the plan as sent.
    private func sentBefore(_ bench: Bench) throws -> (id: UUID, days: [[CoachSession]]) {
        let id = UUID()
        let days = (1...4).map { [Bench.session("Row \($0)", [Bench.row])] }
        #expect(bench.open(try Bench.url(Bench.plan(id: id, days)), Bench.sam).savedPlan != nil)
        bench.store.completePlannedWorkout(try #require(bench.rows(0).first), date: bench.day(0))
        var edited = try #require(bench.rows(1).first)
        edited.exercises = "Barbell row - 5 x 5"
        bench.store.planWorkout(edited, date: bench.day(1))
        return (id, days)
    }

    @Test("Only what the coach changed is replaced; what both changed is asked; done stays")
    func update() throws {
        let bench = Bench()
        var (id, days) = try sentBefore(bench)
        let untouched = bench.rows(3)
        for index in 0...2 { days[index] = [Bench.session("New \(index + 1)", [Bench.plank])] }
        let url = try Bench.url(Bench.plan(id: id, days), name: "Samira")
        let decision = try bench.decide(url, Bench.sam)
        #expect(decision.isUpdate)
        #expect(decision.dayQuestions.isEmpty)
        let question = try #require(decision.changeQuestions.first)
        #expect(decision.changeQuestions.count == 1)
        #expect(question.dayKey == bench.day(1))
        #expect(question.mine?.exercises == "Barbell row - 5 x 5")
        #expect(question.theirs?.title == "New 2")
        #expect(decision.save() == nil)
        #expect(bench.rows(2).map(\.name) == ["Row 3"], "nothing moves until it is answered")
        decision.answer(question, .keepMine)
        let saved = try #require(decision.save())
        #expect(saved.isUpdate)
        #expect(bench.rows(0).isEmpty)
        #expect(bench.store.loadDay(for: bench.day(0)).workouts.count == 1)
        #expect(bench.rows(1).map(\.exercises) == ["Barbell row - 5 x 5"])
        #expect(bench.rows(2).map(\.name) == ["New 3"])
        #expect(bench.rows(3) == untouched)
        // The kept one is settled: sent again in another link, there is nothing to ask.
        let again = try bench.decide(try Bench.url(Bench.plan(id: id, days)), Bench.sam)
        #expect(again.canSave)
        // Undo brings the earlier version and its receipt back.
        #expect(CoachLinkSaver.undo(saved, in: bench.store))
        #expect(bench.rows(2).map(\.name) == ["Row 3"])
        #expect(try bench.decide(url, Bench.sam).changeQuestions.count == 1)
    }

    @Test("Using the coach's replaces the person's; a day the coach took out goes")
    func updateUsesTheirs() throws {
        let bench = Bench()
        var (id, days) = try sentBefore(bench)
        days[1] = [Bench.session("New 2", [Bench.plank])]
        days[3] = []
        let decision = try bench.decide(try Bench.url(Bench.plan(id: id, days)), Bench.sam)
        decision.answer(try #require(decision.changeQuestions.first), .useTheirs)
        #expect(decision.save() != nil)
        #expect(bench.rows(1).map(\.name) == ["New 2"])
        #expect(bench.rows(2).map(\.name) == ["Row 3"])
        #expect(bench.rows(3).isEmpty)
        #expect(try bench.store.coachLinkInbox.contents().receipts.map(\.rows.isEmpty) == [false, true], "only the newest keeps rows")
    }

    @Test("A workout the person removed is asked about when the coach changes it, and stays gone when not")
    func updateAfterRemoval() throws {
        let bench = Bench()
        var (id, days) = try sentBefore(bench)
        bench.store.deletePlannedWorkout(try #require(bench.rows(2).first), date: bench.day(2))
        bench.store.deletePlannedWorkout(try #require(bench.rows(3).first), date: bench.day(3))
        days[2] = [Bench.session("New 3", [Bench.plank])]
        let decision = try bench.decide(try Bench.url(Bench.plan(id: id, days)), Bench.sam)
        let question = try #require(decision.changeQuestions.first)
        #expect(decision.changeQuestions.count == 1)
        #expect(question.mine == nil)
        decision.answer(question, .useTheirs)
        #expect(decision.save() != nil)
        #expect(bench.rows(2).map(\.name) == ["New 3"])
        #expect(bench.rows(3).isEmpty)
    }

    @Test("Someone else's plan under the same id is a new plan")
    func samePlanAnotherCoach() throws {
        let bench = Bench()
        let (id, days) = try sentBefore(bench)
        let decision = try bench.decide(try Bench.url(Bench.plan(id: id, days), coachID: UUID()))
        #expect(!decision.isUpdate)
        #expect(decision.dayQuestions.count == 3)
    }
}
