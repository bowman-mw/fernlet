import Foundation
import Testing
@testable import FernletDomainModel
import FernletFoundation
@testable import Fernlet

/// Pasting a plan in (2026-12-18): small slips in the JSON, plans written in ordinary text, cardio and
/// activities, matching names to the person's exercises, and exercises the plan creates.
@MainActor
@Suite(.serialized)
struct CoachPlanPasteTests {

    private let catalog = WorkoutExerciseCatalog.baseExercises

    private func reading(_ text: String) throws -> CoachPlanReading {
        try CoachPlanImporter.read(pastedText: text).get()
    }

    private func draft(_ text: String) throws -> CoachPlanDraft {
        CoachPlanDraft(reading: try reading(text), catalog: catalog)
    }

    private func json(sessions: String, newExercises: String = "") -> String {
        """
        { "format": "\(CoachPlan.formatTag)", "title": "Block", "coachDisplayName": "AI",
          "days": [ { "dayIndex": 1, "title": "Day", "sessions": [\(sessions)] } ],
          "newExercises": [\(newExercises)] }
        """
    }

    private func exercise(_ name: String, sets: String = "3", reps: String = "\"8\"", more: String = "") -> String {
        #"{ "name": "\#(name)", "sets": \#(sets), "reps": \#(reps)\#(more) }"#
    }

    private func lines(_ plan: CoachPlan, day: Int = 0) -> [String] {
        plan.days[day].sessions.flatMap(\.exercises).map(\.line)
    }

    // MARK: - Small slips

    @Test("Numbers written as words are read, and a range keeps its own words")
    func looseNumbers() throws {
        let text = json(sessions: #"{ "title": "Push", "exercises": [\#(exercise("Bench press", sets: "\"3-4\"", reps: "10", more: #", "restSeconds": "90s""#))] }"#)
        let found = try #require(try reading(text).plan.days.first?.sessions.first?.exercises.first)
        #expect(found.sets == 3)
        #expect(found.restSeconds == 90)
        #expect(found.guidance == "3-4 sets")
    }

    @Test("Rest times in the ways an assistant writes them", arguments: [
        ("90", 90), ("90s", 90), ("2 min", 120), ("1:30", 90), ("2-3 minutes", 120), ("1 min 30 sec", 90),
    ])
    func restTimes(text: String, seconds: Int) {
        #expect(CoachPlanLooseValues.seconds(in: text) == seconds)
    }

    @Test("Comments and curly quotes don't stop a plan")
    func commentsAndCurlyQuotes() throws {
        let plain = json(sessions: #"{ "title": "Push", "exercises": [\#(exercise("Bench press"))] }"#)
        let curly = plain.replacingOccurrences(of: "\"", with: "\u{201C}") + "\n"
        let commented = plain.replacingOccurrences(of: "\"days\"", with: "// the week\n\"days\"")
        #expect(try lines(reading(curly).plan) == ["Bench press - 3 x 8"])
        #expect(try lines(reading(commented).plan) == ["Bench press - 3 x 8"])
    }

    @Test("A plan's JSON cut short is refused, never pieced together from its text")
    func truncatedJSON() {
        let text = String(json(sessions: #"{ "title": "Push 3x8", "exercises": [\#(exercise("Bench press"))] }"#).dropLast(60))
        guard case .failure(let problem) = CoachPlanImporter.read(pastedText: text) else {
            Issue.record("a truncated plan must not be read")
            return
        }
        #expect(problem == .noJSONFound)
    }

    @Test("A page of notes fits; a runaway one is still refused")
    func longText() throws {
        func plan(_ count: Int) throws -> CoachPlan {
            let notes = String(repeating: "a", count: count)
            return try reading(json(sessions: #"{ "title": "Push", "notes": "\#(notes)", "exercises": [\#(exercise("Bench press"))] }"#)).plan
        }
        let known = Set(catalog.map(\.name))
        #expect(try plan(4_000).validate(knownExerciseNames: known).filter(\.isBlocking).isEmpty)
        #expect(try plan(CoachPlanLimits.maxTextCharacters + 1).validate(knownExerciseNames: known).contains(where: \.isBlocking))
    }

    // MARK: - Written plans

    @Test("Headings, bullets and notes become days and exercises, and the rest is handed back")
    func writtenPlan() throws {
        let found = try reading("""
        Here's a plan based on your data!
        # Upper/Lower
        ## Day 1 – Upper
        1. **Barbell Bench Press** – 4 x 6–8 @ 185 lb, rest 2–3 min
        2. Cable row: 3 sets of 10 reps
        - Plank 3 x 30s
        ## Day 2 – Rest
        ## Day 3 – Lower
        - Back squat 5x5
        ### Progression
        - Add 5 lb each week.
        """)
        #expect(found.plan.title == "Upper/Lower")
        #expect(found.plan.days.map(\.dayIndex) == [1, 2, 3])
        #expect(found.plan.days.map(\.isRestDay) == [false, true, false])
        #expect(lines(found.plan) == ["Barbell Bench Press - 4 x 6-8 (@ 185 lb, rest 2–3 min)", "Cable row - 3 x 10", "Plank - 3 x 30 s"])
        #expect(found.plan.days[0].sessions[0].exercises[0].restSeconds == 120)
        #expect(found.unusedLines == ["Here's a plan based on your data!", "Progression", "Add 5 lb each week."])
    }

    @Test("A plan written by weekday starts on that weekday")
    func weekdays() throws {
        // 2026-12-18 is a Friday.
        let today = try #require(FernletDate.date(fromDayKey: "2026-12-18"))
        let found = try #require(CoachPlanTextReader.read(
            "Monday & Thursday: Upper\nBench press 3x8\nTuesday: Lower\nBack squat 3x8", today: today, calendar: .current))
        #expect(found.plan.startPolicy == .fixedDate(dayKey: "2026-12-21"))
        #expect(found.plan.days.map(\.dayIndex) == [1, 2, 4])
    }

    @Test("Tables are read by their headings, with one column for sets and reps or two")
    func tables() throws {
        let found = try reading("""
        ### Day 1: Push
        | Exercise | Sets | Reps | Rest | Notes |
        |---|---|---|---|---|
        | Bench Press | 4 | 6-8 | 2 min | RPE 8 |
        ### Day 2: Pull
        | Exercise | Sets x Reps |
        |---|---|
        | Pull-Up | 4 x 6 |
        """)
        #expect(lines(found.plan) == ["Bench Press - 4 x 6-8 (rest 2 min, RPE 8)"])
        #expect(lines(found.plan, day: 1) == ["Pull-Up - 4 x 6"])
    }

    @Test("A blank day cell carries the day above on")
    func blankDayCell() throws {
        let found = try reading("""
        | Day | Exercise | Sets | Reps |
        |---|---|---|---|
        | Monday | Bench press | 3 | 8 |
        | | Dip | 3 | 10 |
        | Wednesday | Back squat | 5 | 5 |
        """)
        #expect(lines(found.plan) == ["Bench press - 3 x 8", "Dip - 3 x 10"])
        #expect(found.plan.days.map(\.dayIndex) == [1, 3])
        #expect(found.unusedLines.isEmpty)
    }

    @Test("A day of sport is a session, on its own line or in the heading")
    func sportDays() throws {
        let plan = try draft("Day 1\nTennis 60 min\nDay 2: Active recovery\nDay 3: Golf\nDay 4: Push\nBench press 3x8").plan
        #expect(plan.days.map { $0.sessions.first?.activityTarget?.activity } == [.tennis, nil, .golf, nil])
        #expect(plan.days[0].sessions[0].activityTarget?.minutes == 60)
        #expect(plan.days[1].isRestDay)
    }

    @Test("In a circuit of drills, one Fernlet doesn't know is asked about, not lost to the notes")
    func unknownDrillInACircuit() throws {
        let list = [exercise("Burpee", sets: "4", reps: "\"30 s\""), exercise("Battle ropes", sets: "4", reps: "\"30 s\"")]
        let found = try draft(json(sessions: #"{ "title": "HIIT", "kind": "cardio", "exercises": [\#(list.joined(separator: ","))] }"#))
        #expect(found.matches.questions.map(\.name) == ["Battle ropes"])
    }

    @Test("Weeks move the days on")
    func weeks() throws {
        let found = try reading("Week 1\nDay 1: Upper\nBench press 3x8\nWeek 2\nDay 1: Upper\nBench press 4x8")
        #expect(found.plan.days.map(\.dayIndex) == [1, 8])
    }

    @Test("Prose that mentions sets and reps is not a plan")
    func prose() {
        for text in ["I can't help with that.", "I'd suggest starting with 3x8 on most lifts. What equipment do you have?"] {
            #expect(throws: CoachPlanImportFailure.self) { try CoachPlanImporter.read(pastedText: text).get() }
        }
    }

    // MARK: - Cardio and activities

    @Test("A run written as an exercise comes in as a run, with nothing to define")
    func runWrittenAsExercise() throws {
        let definition = #"{ "name": "Easy run", "primaryMuscles": ["quads"], "equipment": "bodyweight", "movementPattern": "locomotion" }"#
        let plan = try draft(json(
            sessions: #"{ "title": "Easy run", "kind": "cardio", "exercises": [\#(exercise("Easy run", sets: "1", reps: "\"30 min\""))] }"#,
            newExercises: definition)).plan
        let session = try #require(plan.days.first?.sessions.first)
        #expect(session.activityTarget == CoachActivityTarget(activity: .running, minutes: 30, miles: nil, effort: nil))
        #expect(session.exercises.isEmpty)
        #expect(plan.newExercises.isEmpty, "a run must never join the exercise list")
        #expect(plan.validate(knownExerciseNames: Set(catalog.map(\.name))).filter(\.isBlocking).isEmpty)
    }

    @Test("A ride on a lifting day is a workout of its own, and a short warm-up is a note")
    func cardioBesideLifting() throws {
        let list = [exercise("Easy jog", sets: "1", reps: "\"5 min\""), exercise("Bench press"),
                    exercise("Zone 2 bike ride", sets: "1", reps: "\"25 min\"")].joined(separator: ",")
        let sessions = try draft(json(sessions: #"{ "title": "Push", "kind": "strength", "exercises": [\#(list)] }"#)).plan.days[0].sessions
        #expect(sessions.count == 2)
        #expect(sessions[0].exercises.map(\.name) == ["Bench press"])
        #expect(sessions[0].conditioning == "Easy jog, 5 min")
        #expect(sessions[1].activityTarget?.activity == .cycling)
        #expect(sessions[1].activityTarget?.minutes == 25)
    }

    @Test("Activities are read from their own words", arguments: [
        ("Cardio: 30 min easy run", WorkoutActivityType.running), ("Row erg", .rowing), ("Table tennis", .tableTennis),
        ("indoorCycling", .indoorCycling), ("Vinyasa yoga", .yoga), ("Zone 2", .mixedCardio),
    ])
    func activityWords(text: String, activity: WorkoutActivityType) {
        #expect(CoachPlanActivityWords.activity(named: text) == activity)
    }

    @Test("Intervals never become a made-up length or distance")
    func intervalsHaveNoTotal() {
        #expect(CoachPlanActivityWords.minutes(in: "4 x 4 min hard") == nil)
        #expect(CoachPlanActivityWords.minutes(in: "5 min warm-up, 20 min easy") == nil)
        #expect(CoachPlanActivityWords.miles(in: "5k easy") == 3.11)
    }

    @Test("A planned activity is saved as the plan sheet saves one")
    func activityIsSaved() throws {
        let store = makeTestStore()
        let text = json(sessions: #"{ "title": "", "kind": "sport", "activity": "tennis", "durationMinutes": "60 min", "effort": 6 }"#)
            .replacingOccurrences(of: #""title": "Day""#, with: #""title": """#)
        let review = store.reviewCoachPlan(try draft(text).settled([:]), startingOn: store.todayKey)
        #expect(review.isImportable)
        _ = try #require(store.applyCoachPlan(review, startingOn: store.todayKey, struckExerciseKeys: [], collisionPolicy: .keepBoth))
        let planned = try #require(store.loadDay(for: store.todayKey).plannedWorkouts.first)
        #expect(planned.mode == .activity)
        #expect(planned.activityType == .tennis)
        #expect(planned.duration == 60)
        #expect(planned.targetEffort == 6)
        #expect(planned.name == WorkoutActivityType.tennis.defaultName)
    }

    @Test("A change can lengthen a planned run without touching the rest of it")
    func editLengthensARun() throws {
        let store = makeTestStore()
        let run = PlannedWorkout(name: "Morning run", split: .cardio, source: .user, mode: .activity, activityType: .running,
                                 exercises: "Running", notes: "", duration: 30)
        store.planWorkout(run, date: store.todayKey)
        let text = """
        { "format": "\(CoachPlan.formatTag)", "title": "Longer", "coachDisplayName": "AI", "days": [], "newExercises": [],
          "edits": [ { "targetID": "\(run.id.uuidString)", "action": "adjust", "durationMinutes": 45 } ] }
        """
        let review = store.reviewCoachPlan(try draft(text).settled([:]), startingOn: store.todayKey)
        #expect(review.isImportable)
        let result = try #require(store.applyCoachPlan(review, startingOn: store.todayKey, struckExerciseKeys: [], collisionPolicy: .keepBoth))
        #expect(result.editedCount == 1)
        let planned = try #require(store.loadDay(for: store.todayKey).plannedWorkouts.first)
        #expect(planned.duration == 45)
        #expect(planned.activityType == .running)
        #expect(planned.exercises == "Running")
    }

    // MARK: - Names

    @Test("Other names for a known lift are read as it", arguments: [
        ("Barbell bench press", "Bench press"), ("Seated cable row", "Cable row"), ("DB RDL", "Dumbbell Romanian deadlift"),
        ("Pull-ups", "Pull-up"), ("Conventional deadlift", "Deadlift"), ("Tricep pushdown", "Triceps pushdown"),
    ])
    func knownByAnotherName(written: String, exercise: String) {
        #expect(CoachPlanExerciseMatcher(catalog: catalog).match(written) == .same(as: exercise))
    }

    @Test("A name that could be several exercises is asked about, never guessed", arguments: ["Squat", "Row", "Shoulder press", "Pendlay row"])
    func ambiguousNames(written: String) {
        guard case .unsure(let candidates) = CoachPlanExerciseMatcher(catalog: catalog).match(written) else {
            Issue.record("\(written) must be asked about")
            return
        }
        #expect(!candidates.isEmpty && candidates.count <= CoachPlanExerciseMatcher.maxCandidates)
    }

    @Test("Every catalog name is itself, and every plan alias belongs to a real exercise")
    func aliasesAreSound() {
        let matcher = CoachPlanExerciseMatcher(catalog: catalog)
        for target in catalog { #expect(matcher.match(target.name) == .known) }
        for (name, aliases) in CoachPlanExerciseMatcher.planAliases {
            #expect(catalog.contains { $0.name == name }, "\(name) is not in the catalog")
            for alias in aliases {
                let match = matcher.match(alias)
                #expect(match == .same(as: name) || match == .known, "\(alias) reads as \(match)")
                let stored = WorkoutExerciseCatalog.storedName(for: alias)
                #expect(stored == alias || stored == name, "\(alias) is a name of \(stored)")
            }
        }
    }

    @Test("A plan waits until every unknown name is answered, and a left-out one is gone")
    func questionsBlockUntilAnswered() throws {
        let store = makeTestStore()
        let list = [exercise("Squat"), exercise("Dragon flag"), exercise("Bench press")].joined(separator: ",")
        let found = try draft(json(sessions: #"{ "title": "Full", "exercises": [\#(list)] }"#))
        #expect(found.matches.questions.map(\.name) == ["Squat", "Dragon flag"])
        #expect(!store.reviewCoachPlan(found.settled([:]), startingOn: store.todayKey).isImportable)
        let answers: [String: CoachPlanNameAnswer] = ["squat": .same(as: "Back squat"), "dragon flag": .leftOut]
        let settled = found.settled(answers)
        #expect(settled.days[0].sessions[0].exercises.map(\.name) == ["Back squat", "Bench press"])
        #expect(found.leftOutCount(answers) == 1)
        #expect(store.reviewCoachPlan(settled, startingOn: store.todayKey).isImportable)
    }

    @Test("A needless, broken definition of a known exercise doesn't stop the plan")
    func needlessDefinition() throws {
        let definition = #"{ "name": "Bench press", "primaryMuscles": ["pecs"], "equipment": "rack", "movementPattern": "press" }"#
        let plan = try draft(json(sessions: #"{ "title": "Push", "exercises": [\#(exercise("Bench press"))] }"#, newExercises: definition)).plan
        #expect(plan.newExercises.isEmpty)
        #expect(plan.validate(knownExerciseNames: Set(catalog.map(\.name))).filter(\.isBlocking).isEmpty)
    }

    // MARK: - New exercises

    @Test("An exercise the plan creates joins the list with its steps, and editing it keeps them")
    func newExerciseKeepsItsSteps() throws {
        WorkoutExerciseCatalog.registerCustomExercises([])
        defer { WorkoutExerciseCatalog.registerCustomExercises([]) }
        let store = makeTestStore()
        // Close to "Cable row", and marked new: it must stay its own exercise.
        let definition = #"{ "name": "Low cable row", "isNew": true, "primaryMuscles": ["lats"], "equipment": "cable", "movementPattern": "pull", "howTo": ["Sit tall.", "", "Pull."] }"#
        let found = try draft(json(sessions: #"{ "title": "Pull", "exercises": [\#(exercise("Low cable row"))] }"#, newExercises: definition))
        #expect(found.matches.renames.isEmpty && found.matches.questions.isEmpty)
        let review = store.reviewCoachPlan(found.settled([:]), startingOn: store.todayKey)
        _ = try #require(store.applyCoachPlan(review, startingOn: store.todayKey, struckExerciseKeys: [], collisionPolicy: .keepBoth))
        let saved = try #require(store.settings.customExercises.first { $0.name == "Low cable row" })
        #expect(saved.howTo == ["Sit tall.", "Pull."])
        #expect(WorkoutExerciseCatalog.howToSteps(for: "Low cable row") == saved.howTo)
        #expect(CustomExerciseDraft(saved).target.howTo == saved.howTo)
        let copy = try JSONDecoder().decode(ExerciseTarget.self, from: JSONEncoder().encode(saved))
        #expect(copy == saved)
    }

    @Test("Steps are held to a how-to's own size")
    func stepsAreBounded() {
        let steps = ExerciseTarget.boundedHowTo(Array(repeating: String(repeating: "a", count: 1_000), count: 50))
        #expect(steps.count == ExerciseTarget.maxHowToSteps)
        #expect(steps.allSatisfy { $0.count == ExerciseTarget.maxHowToStepCharacters })
    }

    // MARK: - The prompt

    @Test("The prompt's own example is a plan Fernlet reads without a question")
    func promptExampleRoundTrips() throws {
        let store = makeTestStore()
        let text = try #require(store.coachHandoffClipboardText(options: .coreOnly))
        let start = try #require(text.range(of: "REPLY WITH EXACTLY THIS SHAPE:"))
        let block = try #require(text[start.upperBound...].components(separatedBy: "```").dropFirst().first)
        // The example's edit points at a placeholder id, which a real reply copies from the data.
        let example = block.replacingOccurrences(of: "copy an id from plannedWorkouts in my data, exactly", with: UUID().uuidString)
        let found = try draft(example)
        #expect(found.matches.questions.isEmpty)
        #expect(found.plan.days[1].sessions[0].activityTarget?.activity == .running)
        #expect(found.plan.validate(knownExerciseNames: Set(catalog.map(\.name))).filter(\.isBlocking).isEmpty)
    }
}
