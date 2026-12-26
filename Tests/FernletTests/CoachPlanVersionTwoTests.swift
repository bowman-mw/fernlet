import CryptoKit
import Foundation
import Testing
@testable import FernletDomainModel
import FernletExchange
import FernletFoundation
@testable import Fernlet

/// Version 2 of the coach plan format (2026-12-24): which version a plan is written as, its structured keys
/// there and back, an exercise found by its catalog id, a backup held to the same safety check, and the
/// coach's rest carried from the plan to the guided run.
///
/// Serialized: the store tests stand up a real `FernletStore` and start a run.
@MainActor
@Suite(.serialized) struct CoachPlanVersionTwoTests {

    // MARK: Fixtures

    private static let planID = UUID(uuidString: "6F0A9C3E-2B7D-4E1A-9C55-1D2E3F405162") ?? UUID()
    private static let videoID = UUID(uuidString: "0F1E2D3C-4B5A-4678-9ABC-DEF012345678") ?? UUID()

    private static func plan(_ exercises: [CoachExercise], newExercises: [CoachExerciseDefinition] = []) -> CoachPlan {
        CoachPlan(planID: planID, title: "Block", coachDisplayName: "Sam", days: [
            CoachPlanDay(dayIndex: 1, title: "Push", sessions: [CoachSession(title: "Push", exercises: exercises)]),
        ], newExercises: newExercises)
    }

    /// Exercises that between them set every structured key.
    private static let structured = [
        CoachExercise(name: "Bench press", catalogID: "Bench press", sets: 3, reps: "8", restSeconds: 0, superset: "A",
                      dropSet: WorkoutDropSet(weightPercent: 60, reps: 8), switchSeconds: 0, block: "Main work",
                      backup: CoachBackupExercise(name: "Push-up", catalogID: "Push-up"), coachVideoID: videoID,
                      description: "Feet flat, bar to the lower chest."),
        CoachExercise(name: "Barbell row", sets: 3, reps: "8", superset: "A", dropSet: WorkoutDropSet()),
        CoachExercise(name: "Plank", sets: 3, reps: "30 s", restSeconds: 90),
    ]

    /// Puts `plan` on today's calendar through the review, as an import does, and returns its row.
    private static func imported(_ plan: CoachPlan, into store: FernletStore) throws -> PlannedWorkout {
        let review = store.reviewCoachPlan(plan, startingOn: store.todayKey)
        #expect(review.isImportable, "\(review.blockers.map(\.detail))")
        _ = try #require(store.applyCoachPlan(review, startingOn: store.todayKey, struckExerciseKeys: [], collisionPolicy: .keepBoth))
        return try #require(store.loadDay(for: store.todayKey).plannedWorkouts.first)
    }

    // MARK: Versions

    @Test("A plan is written as the lowest version that carries it, though this build reads two")
    func lowestVersion() {
        #expect(CoachPlan.newestReadableSchemaVersion == 2)
        let plain = Self.plan([CoachExercise(name: "Bench press", catalogID: "Bench press", sets: 3, reps: "8", restSeconds: 90, guidance: "RPE 7")])
        #expect(plain.schemaVersion == 1)
        #expect(Self.plan(Self.structured).schemaVersion == 2)
        // Stamped again on the way out, whatever it said.
        var stale = plain
        stale.schemaVersion = 2
        #expect(stale.atLowestSchemaVersion.schemaVersion == 1)
        var newer = plain
        newer.schemaVersion = 3
        #expect(newer.atLowestSchemaVersion == newer, "a newer build's plan keeps its number")
    }

    @Test("Any one structured key makes the plan version 2", arguments: [
        CoachExercise(name: "Squat", sets: 3, reps: "5", superset: "A"),
        CoachExercise(name: "Squat", sets: 3, reps: "5", dropSet: WorkoutDropSet()),
        CoachExercise(name: "Squat", sets: 3, reps: "5", switchSeconds: 0),
        CoachExercise(name: "Squat", sets: 3, reps: "5", block: "Main work"),
        CoachExercise(name: "Squat", sets: 3, reps: "5", backup: CoachBackupExercise(name: "Leg press")),
        CoachExercise(name: "Squat", sets: 3, reps: "5", coachVideoID: UUID()),
        CoachExercise(name: "Squat", sets: 3, reps: "5", description: "Sit back."),
        CoachExercise(name: "Squat", sets: 3, reps: "5", weight: CoachExerciseWeight(value: 60, unit: .kg)),
    ])
    func eachKeyIsStructured(_ exercise: CoachExercise) throws {
        let packet = try WorkoutPlanExchangePacket(plan: Self.plan([exercise]))
        #expect(packet.plan.schemaVersion == 2)
        #expect(packet.formatVersion == 3)
        #expect(try WorkoutPlanExchangePacket.decode(packet.encodedData()) == packet)
        // In a change to a planned workout as well as in a new day.
        let edits = CoachPlan(title: "", coachDisplayName: "Sam", days: [],
                              edits: [CoachPlanEdit(targetID: UUID(), action: .replace, exercises: [exercise])])
        #expect(edits.schemaVersion == 2)
    }

    /// The bytes an earlier build hashed for a trainer's structured day, written by hand.
    @Test("A version 1 plan's exercises hash to the bytes they always did")
    func versionOneBytes() throws {
        let exercise = CoachExercise(name: "Bench press", catalogID: "Bench press", sets: 3, reps: "8", restSeconds: 90, guidance: "RPE 7")
        let packet = try WorkoutPlanExchangePacket(plan: Self.plan([exercise]))
        let id = Self.planID.uuidString
        let preimage = #"{"format":"fernlet.exchange.workout-plan","originContentID":"\#(id)","packetID":"\#(id)","#
            + #""plan":{"coachDisplayName":"Sam","days":[{"dayIndex":1,"isRestDay":false,"sessions":[{"exercises":["#
            + #"{"catalogID":"Bench press","guidance":"RPE 7","name":"Bench press","reps":"8","restSeconds":90,"sets":3}],"#
            + #""kind":"strength","title":"Push"}],"title":"Push"}],"edits":[],"format":"fernlet.coach.plan","newExercises":[],"#
            + #""planID":"\#(id)","schemaVersion":1,"startPolicy":{"kind":"onAccept"},"title":"Block"},"version":1}"#
        #expect(packet.formatVersion == 1)
        #expect(packet.contentHash == SHA256.hash(data: Data(preimage.utf8)).map { String(format: "%02x", $0) }.joined())
    }

    @Test("Every structured key makes the round trip, under its frozen name")
    func roundTrip() throws {
        let packet = try WorkoutPlanExchangePacket(plan: Self.plan(Self.structured))
        let data = try packet.encodedData()
        #expect(try WorkoutPlanExchangePacket.decode(data).plan == Self.plan(Self.structured))
        let text = String(decoding: data, as: UTF8.self)
        for key in [#""superset":"A""#, #""switchSeconds":0"#, #""dropSet":{"reps":8,"weightPercent":60}"#, #""dropSet":{"weightPercent":50}"#,
                    #""block":"Main work""#, #""backup":{"catalogID":"Push-up","name":"Push-up"}"#,
                    #""coachVideoID":"\#(Self.videoID.uuidString)""#, #""description":"Feet flat"#, #""schemaVersion":2"#] {
            #expect(text.contains(key), "\(key)")
        }
    }

    @Test("Structured exercises are refused under an older packet version")
    func crossedVersions() throws {
        var packet = try WorkoutPlanExchangePacket(plan: Self.plan(Self.structured))
        packet.formatVersion = 1
        // The version is inside the hash, so changing it alone already fails.
        #expect(throws: ExchangePacketError.invalidHash) { try WorkoutPlanExchangePacket.decode(packet.encodedData()) }
        #expect(throws: ExchangePacketError.invalidPayload) {
            try WorkoutPlanExchangePacket(plan: Self.plan(Self.structured), weights: [.init(line: 0, weight: 100, unit: .lb)])
        }
    }

    @Test("The new keys are read leniently and kept in bounds, and the export prompt still asks for version 1")
    func lenientKeys() throws {
        let long = String(repeating: "a", count: 200)
        let text = """
        { "format": "\(CoachPlan.formatTag)", "schemaVersion": 2, "days": [ { "dayIndex": 1, "sessions": [ { "exercises": [
          { "name": "Squat", "sets": 3, "reps": "5", "superset": "A", "switchSeconds": 500, "block": "\(long)", "backup": "Leg press" },
          { "name": "Plank", "sets": 3, "reps": "30 s", "switchSeconds": {}, "block": "  ", "backup": 4, "coachVideoID": "https://x.test", "description": 7 }
        ] } ] } ] }
        """
        let found = try CoachPlanImporter.decode(pastedText: text).get().days[0].sessions[0].exercises
        #expect(found[0].switchSeconds == 30)
        #expect(found[0].block?.count == CoachPlanLimits.maxNameCharacters)
        #expect(found[0].backup == CoachBackupExercise(name: "Leg press"))
        #expect(!found[1].isStructured)
        #expect(CoachPlan.baseSchemaVersion == 1)
    }

    // MARK: Weight

    @Test("A coach's weight travels as entered, in its own unit, and a plan without one is written as before")
    func weightRoundTrip() throws {
        let exercises = [
            CoachExercise(name: "Bench press", sets: 3, reps: "8", weight: CoachExerciseWeight(value: 60, unit: .kg)),
            CoachExercise(name: "Barbell row", sets: 3, reps: "8", weight: CoachExerciseWeight(value: 135, unit: .lb)),
            CoachExercise(name: "Lateral raise", sets: 3, reps: "12", weight: CoachExerciseWeight(value: 7.25, unit: .kg)),
            CoachExercise(name: "Calf raise", sets: 3, reps: "12", weight: CoachExerciseWeight(value: 62.55, unit: .kg)),
        ]
        let packet = try WorkoutPlanExchangePacket(plan: Self.plan(exercises))
        #expect(packet.plan.schemaVersion == 2)
        #expect(packet.formatVersion == 3)
        let data = try packet.encodedData()
        #expect(try WorkoutPlanExchangePacket.decode(data).plan == Self.plan(exercises))
        let text = String(decoding: data, as: UTF8.self)
        for key in [#""weight":{"unit":"kg","value":60}"#, #""weight":{"unit":"lb","value":135}"#,
                    #""weight":{"unit":"kg","value":7.25}"#, #""weight":{"unit":"kg","value":62.55}"#] {
            #expect(text.contains(key), "\(key)")
        }
        #expect(exercises.map { $0.weight?.text } == ["60 kg", "135 lb", "7.25 kg", "62.55 kg"], "never rounded or converted")
        #expect(CoachExerciseWeight(value: 2.5, unit: .lb)?.text == "2.5 lb")
        #expect(CoachExerciseWeight(value: 0.05, unit: .kg)?.text == "0.05 kg")
        #expect(CoachExerciseWeight(value: 5_000, unit: .lb)?.text == "5000 lb")
        // No weight, no key: the bytes of every plan written before.
        let plain = try WorkoutPlanExchangePacket(plan: Self.plan([CoachExercise(name: "Bench press", sets: 3, reps: "8")]))
        #expect(plain.formatVersion == 1)
        #expect(!String(decoding: try plain.encodedData(), as: UTF8.self).contains("weight"))
    }

    @Test("A weight that isn't a number above 0 with a unit of kg or lb costs only the weight", arguments: [
        #"{ "value": 60, "unit": "stone" }"#, #"{ "value": 60, "unit": "KG" }"#, #"{ "value": 60 }"#, #"{ "unit": "kg" }"#,
        #"{ "value": 0, "unit": "kg" }"#, #"{ "value": -5, "unit": "kg" }"#, #"{ "value": 5000.5, "unit": "lb" }"#,
        #"{ "value": 60.125, "unit": "kg" }"#, #"{ "value": "60", "unit": "kg" }"#,
        "60", #""60 kg""#, "null", #"[60, "kg"]"#, "true",
    ])
    func malformedWeight(_ weight: String) throws {
        let text = """
        { "format": "\(CoachPlan.formatTag)", "schemaVersion": 2, "days": [ { "dayIndex": 1, "sessions": [ { "exercises": [
          { "name": "Squat", "sets": 3, "reps": "5", "restSeconds": 90, "weight": \(weight) },
          { "name": "Plank", "sets": 3, "reps": "30 s", "weight": { "value": 10, "unit": "kg" } }
        ] } ] } ] }
        """
        let found = try CoachPlanImporter.decode(pastedText: text).get().days[0].sessions[0].exercises
        #expect(found[0].weight == nil)
        #expect(found[0].restSeconds == 90)
        #expect(!found[0].isStructured)
        #expect(found[1].weight == CoachExerciseWeight(value: 10, unit: .kg))
        #expect(CoachExerciseWeight(value: .infinity, unit: .kg) == nil)
        #expect(CoachExerciseWeight(value: .nan, unit: .kg) == nil)
    }

    @Test("The imported line says the weight after the reps, and the guided run starts at it as written")
    func weightReachesTheRun() throws {
        let store = makeTestStore()
        let planned = try Self.imported(Self.plan([
            CoachExercise(name: "Bench press", sets: 3, reps: "8", restSeconds: 90, guidance: "RPE 7",
                          weight: CoachExerciseWeight(value: 62.5, unit: .kg)),
            CoachExercise(name: "Barbell row", sets: 3, reps: "8-10", weight: CoachExerciseWeight(value: 135, unit: .lb)),
            CoachExercise(name: "Lateral raise", sets: 3, reps: "12", weight: CoachExerciseWeight(value: 7.25, unit: .kg)),
            CoachExercise(name: "Leg curl", sets: 3, reps: "12"),
        ]), into: store)
        let lines = planned.exercises.components(separatedBy: "\n")
        #expect(lines == [
            "Bench press - 3 x 8 @ 62.5 kg (RPE 7) (rest 90 s)",
            "Barbell row - 3 x 8-10 @ 135 lb",
            "Lateral raise - 3 x 12 @ 7.25 kg",
            "Leg curl - 3 x 12",
        ])
        let parsed = lines.map(ExerciseLineParser.parse)
        #expect(parsed.map { $0?.weight } == [62.5, 135, 7.25, nil])
        #expect(parsed.map { $0?.weightUnit } == ["kg", "lb", "kg", nil])
        let session = try #require(store.guidedSession(forPlanned: planned, date: store.todayKey))
        #expect(session.exercises.map(\.restSecondsOverride) == [90, nil, nil, nil], "the rest is still read past the weight")
        #expect(store.startGuidedRun(session))
        let run = try #require(store.guidedRunState)
        #expect(run.exercises.map { $0.tracking?.asWritten } == [true, true, true, nil])
        #expect(run.exercises[0].tracking?.suggested == 62.5)
        #expect(run.exercises[0].tracking?.unitRaw == "kg")
        #expect(run.exercises[1].tracking?.suggested == 135)
        #expect(run.exercises[1].tracking?.unitRaw == "lb")
    }

    // MARK: Catalog ids

    @Test("An exercise is found by its catalog id first, then by its name")
    func catalogIDFirst() throws {
        let definition = CoachExerciseDefinition(name: "Sam's bench", primaryMuscles: ["chest"], equipment: "barbell", movementPattern: "push")
        let plan = Self.plan([
            CoachExercise(name: "Sam's bench", catalogID: "bench press", sets: 3, reps: "8",
                          backup: CoachBackupExercise(name: "Floor press-up", catalogID: "Push-up")),
            CoachExercise(name: "Barbell row", catalogID: "nobody-knows-this", sets: 3, reps: "8"),
        ], newExercises: [definition])
        let store = makeTestStore()
        let review = store.reviewCoachPlan(plan, startingOn: store.todayKey)
        #expect(review.isImportable, "\(review.blockers.map(\.detail))")
        let exercises = review.plan.days[0].sessions[0].exercises
        #expect(exercises.map(\.name) == ["Bench press", "Barbell row"])
        #expect(exercises[0].backup?.name == "Push-up")
        #expect(review.newExercises.isEmpty, "the definition defines nothing any more")

        let draft = CoachPlanDraft(reading: CoachPlanReading(plan: plan), catalog: WorkoutExerciseCatalog.baseExercises)
        #expect(draft.matches.questions.isEmpty)
        #expect(draft.plan.days[0].sessions[0].exercises.map(\.name) == ["Bench press", "Barbell row"])
    }

    // MARK: The coach, and their names

    private static let coachID = UUID(uuidString: "11111111-2222-4333-8444-555555555555") ?? UUID()

    private static func samsPlan(displayName: String = "Sam") -> CoachPlan {
        var plan = plan([
            CoachExercise(name: "Sam's bench", catalogID: "Bench press", sets: 3, reps: "8", guidance: "RPE 7"),
            CoachExercise(name: "Barbell row", catalogID: "Barbell row", sets: 3, reps: "8"),
        ])
        plan.coachID = coachID
        plan.coachDisplayName = displayName
        return plan.atLowestSchemaVersion
    }

    @Test("The coach's id travels only in version 2, and a friend's share never has one")
    func coachIDOnTheWire() throws {
        let packet = try WorkoutPlanExchangePacket(plan: Self.samsPlan())
        #expect(packet.formatVersion == 3)
        #expect(packet.plan.schemaVersion == 2)
        let data = try packet.encodedData()
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains(#""coachID":"\#(Self.coachID.uuidString)""#))
        #expect(!text.contains("coachName"))
        #expect(try WorkoutPlanExchangePacket.decode(data).plan == Self.samsPlan())
        // The name screens draw never travels, even off a plan already matched to a catalog.
        let resolved = Self.samsPlan().resolvingCatalogIDs(in: WorkoutExerciseCatalog.baseExercises)
        #expect(resolved.days[0].sessions[0].exercises.map(\.coachName) == ["Sam's bench", nil])
        #expect(!String(decoding: try WorkoutPlanExchangePacket(plan: resolved).encodedData(), as: UTF8.self).contains("Sam's bench"))

        var share = ExchangeWorkoutPlanBuilder.finishedPlan(id: UUID(), name: "Push", isActivity: false, lines: ["Squat - 3 x 5"])
        #expect(try WorkoutPlanExchangePacket(plan: share).formatVersion == 1)
        #expect(try WorkoutPlanExchangePacket(plan: share).sharedWorkout != nil)
        share.coachID = Self.coachID
        #expect(try WorkoutPlanExchangePacket(plan: share).sharedWorkout == nil, "a coach called Fernlet is still a coach")
    }

    @Test("The review, the calendar and the run show the coach's name; the line and history keep Fernlet's")
    func coachNameIsDrawn() throws {
        let store = makeTestStore()
        store.settings.workoutProfile.avoidedMovements = [.push]
        let review = store.reviewCoachPlan(Self.samsPlan(), startingOn: store.todayKey)
        let bench = try #require(review.plan.days[0].sessions[0].exercises.first)
        #expect(bench.name == "Bench press")
        #expect(bench.line == "Bench press - 3 x 8 (RPE 7)")
        #expect(bench.displayLine == "Sam's bench - 3 x 8 (RPE 7)")
        let flag = try #require(review.safetyFlags.first)
        #expect(flag.exerciseName == "Bench press")
        #expect(flag.coachName == "Sam's bench")

        let planned = try Self.imported(Self.samsPlan(), into: store)
        #expect(planned.exerciseLines == ["Bench press - 3 x 8 (RPE 7)", "Barbell row - 3 x 8"])
        #expect(planned.coach == PlannedWorkoutCoach(id: Self.coachID, exerciseNames: ["Bench press": "Sam's bench"]))
        #expect(planned.exerciseLines.map { WorkoutMeasurementEntry.drawnLine($0, coach: planned.coach) }
            == ["Sam's bench - 3 x 8 (RPE 7)", "Barbell row - 3 x 8"])

        let session = try #require(store.guidedSession(forPlanned: planned, date: store.todayKey))
        #expect(store.startGuidedRun(session))
        var run = try #require(store.guidedRunState)
        #expect(run.exercises.map(\.name) == ["Bench press", "Barbell row"])
        #expect(run.exercises.map(\.displayedName) == ["Sam's bench", "Barbell row"])
        #expect(run.exercises[0].writtenLine == "Bench press - 3 x 8 (RPE 7)", "the stored line, which the log can fall back to")

        for _ in 0..<20 where !run.isDone {
            if run.isResting { run.skipRest(now: Date()) } else { run.markSetDone(now: Date()) }
        }
        let logged = PlannedWorkoutRun.loggedWorkout(for: planned, run: run, todayKey: store.todayKey)
        #expect(!logged.exercises.contains("Sam's bench"))
        #expect(logged.exerciseResults?.first?.name == "Bench press")
        #expect(logged.plannedExercises == planned.exercises)
    }

    @Test("A coach who renames themselves is still the same coach on what is stored")
    func renamedCoach() throws {
        let before = try Self.imported(Self.samsPlan(displayName: "Sam"), into: makeTestStore())
        let after = try Self.imported(Self.samsPlan(displayName: "Samira Coaching"), into: makeTestStore())
        #expect(before.coach == after.coach)
        #expect(after.coach?.id == Self.coachID)
    }

    @Test("A change to a planned workout brings its coach and names, and a rename alone keeps them")
    func editKeepsTheCoach() throws {
        let store = makeTestStore()
        let planned = try Self.imported(Self.samsPlan(), into: store)
        func after(_ edit: CoachPlanEdit, from coach: UUID) -> PlannedWorkout? {
            store.resolveEdits([edit], coachID: coach).0.first?.after
        }
        let other = UUID()
        #expect(after(CoachPlanEdit(targetID: planned.id, action: .adjust, title: "Push day"), from: other)?.coach == planned.coach)
        var lift = CoachExercise(name: "Barbell row", sets: 3, reps: "8")
        lift.coachName = "Big row"
        let replaced = after(CoachPlanEdit(targetID: planned.id, action: .replace, exercises: [lift]), from: other)
        #expect(replaced?.coach == PlannedWorkoutCoach(id: other, exerciseNames: ["Barbell row": "Big row"]))
    }

    /// `PlannedWorkout` as a build before the coach's record reads it: the keys it knows, and no others.
    private struct OlderPlannedWorkout: Decodable {
        var name: String
        var exercises: String
    }

    @Test("The stored record makes the round trip, an older build ignores it, and a broken one costs only itself")
    func storedRecord() throws {
        let coach = PlannedWorkoutCoach(id: Self.coachID, exerciseNames: ["Bench press": "Sam's bench"])
        let planned = PlannedWorkout(name: "Push", split: .push, source: .coach, exercises: "Bench press - 3 x 8", notes: "",
                                     duration: nil, coach: coach)
        let data = try JSONEncoder().encode(planned)
        #expect(try JSONDecoder().decode(PlannedWorkout.self, from: data).coach == coach)
        #expect(try JSONDecoder().decode(OlderPlannedWorkout.self, from: data).exercises == "Bench press - 3 x 8")

        var plain = planned
        plain.coach = nil
        #expect(!String(decoding: try JSONEncoder().encode(plain), as: UTF8.self).contains("coach\":{"))
        let broken = String(decoding: data, as: UTF8.self).replacing(Self.coachID.uuidString, with: "Sam")
        let read = try JSONDecoder().decode(PlannedWorkout.self, from: Data(broken.utf8))
        #expect(read.coach == nil)
        #expect(read.exercises == planned.exercises)
        #expect(PlannedWorkoutCoach(id: nil) == nil)
    }

    // MARK: Backups

    @Test("A backup is held to the same avoid and equipment check as the exercise it replaces")
    func backupIsChecked() throws {
        let store = makeTestStore()
        store.settings.workoutProfile.avoidedMovements = [.squat]
        store.settings.workoutLocations = [WorkoutLocation(name: "Living room", ownedEquipment: [])]
        store.settings.activeWorkoutLocationID = store.settings.workoutLocations[0].id
        let plan = Self.plan([CoachExercise(name: "Push-up", sets: 3, reps: "10", backup: CoachBackupExercise(name: "Back squat"))])
        let review = store.reviewCoachPlan(plan, startingOn: store.todayKey)
        let flag = try #require(review.safetyFlags.first)
        #expect(review.safetyFlags.count == 1)
        #expect(flag.exerciseName == "Back squat")
        #expect(flag.backupFor == "Push-up")
        #expect(flag.reason.contains("you avoid squat movements"))
        #expect(flag.reason.contains("Living room has no \(Equipment.barbell.displayName)"))

        let prescribed = store.reviewCoachPlan(Self.plan([CoachExercise(name: "Back squat", sets: 3, reps: "10")]), startingOn: store.todayKey)
        #expect(prescribed.safetyFlags.map(\.reason) == [flag.reason], "one check, one set of words")
        #expect(prescribed.safetyFlags.first?.backupFor == nil)
    }

    @Test("A backup nobody has or defines stops the plan, and leaving it out keeps its exercise")
    func unknownBackup() {
        let plan = Self.plan([CoachExercise(name: "Push-up", sets: 3, reps: "10", backup: CoachBackupExercise(name: "Zorble press"))])
        let issues = plan.validate(knownExerciseNames: Set(WorkoutExerciseCatalog.baseExercises.map(\.name)))
        #expect(issues.map(\.subject) == ["Zorble press"])
        let trimmed = plan.leavingOutExercises(["zorble press"])
        #expect(trimmed.days[0].sessions[0].exercises.map(\.name) == ["Push-up"])
        #expect(trimmed.days[0].sessions[0].exercises[0].backup == nil)
    }

    // MARK: Rest

    @Test("The coach's rest, 0 included, reaches the guided run, and a pair's switch with it")
    func restReachesTheRun() throws {
        let store = makeTestStore()
        let planned = try Self.imported(Self.plan([
            CoachExercise(name: "Bench press", sets: 3, reps: "8", restSeconds: 0, superset: "A", switchSeconds: 0),
            CoachExercise(name: "Barbell row", sets: 3, reps: "8", superset: "A"),
            CoachExercise(name: "Lateral raise", sets: 3, reps: "12", restSeconds: 90, guidance: "RPE 7"),
            CoachExercise(name: "Calf raise", sets: 3, reps: "12", restSeconds: 5_000),
            CoachExercise(name: "Leg curl", sets: 3, reps: "12"),
        ]), into: store)
        #expect(planned.exercises.components(separatedBy: "\n") == [
            "Bench press - 3 x 8 (rest 0 s) (switch 0 s) (superset A)",
            "Barbell row - 3 x 8 (superset A)",
            "Lateral raise - 3 x 12 (RPE 7) (rest 90 s)",
            "Calf raise - 3 x 12 (rest 900 s)",
            "Leg curl - 3 x 12",
        ])
        let session = try #require(store.guidedSession(forPlanned: planned, date: store.todayKey))
        #expect(session.exercises.map(\.restSecondsOverride) == [0, nil, 90, 900, nil])
        #expect(store.startGuidedRun(session))
        let run = try #require(store.guidedRunState)
        #expect(run.exercises[0].restSeconds == 0)
        #expect(run.exercises[0].switchSeconds == 0)
        #expect(run.exercises[1].switchSeconds == WorkoutSupersets.defaultSwitchSeconds)
        #expect(run.exercises[2].restSeconds == 90)
        #expect(run.exercises[2].writtenLine == "Lateral raise - 3 x 12 (RPE 7) (rest 90 s)", "the coach's cue stays on screen")
        #expect(run.exercises[3].restSeconds == 900)
        #expect(run.exercises[0].writtenLine == nil, "the timers show the rest and the switch")
    }

    @Test("A rest is read only where the line plainly says one", arguments: [
        ("Bench press - 3 x 8 (rest 90 s)", 90), ("Bench press - 3 x 8 (rest 0 s)", 0),
        ("Bench press - 3 x 8 (RPE 7, rest 2 min)", 120), ("Bench press - 3 x 8 (90 s rest between sets)", 90),
        ("Bench press - 3 x 8 (rest 2–3 min)", 120), ("Bench press - 3 x 8 (rest 2 min) (rest 60 s)", 60),
        ("Bench press - 3 x 8 (rest 4000 s)", 900), ("Bench press - 3 x 8 (rest-pause, 15 s)", nil),
        ("Bench press - 3 x 8 (rest of the set slow 3)", nil), ("Bench press - 3 x 8 (rest 2)", nil),
        ("Bench press - 3 x 8 (2 s pause)", nil), ("Bench press - 3 x 8", nil),
    ] as [(String, Int?)])
    func readingRest(_ line: String, seconds: Int?) {
        #expect(WorkoutPacingCue.restSeconds(inLine: line) == seconds)
    }

    @Test("Guidance that already says the rest isn't said twice, and the cues paste back as they were")
    func restIsSaidOnce() throws {
        #expect(CoachExercise(name: "Squat", sets: 3, reps: "5", restSeconds: 120, guidance: "rest 2 min, RPE 8").line
            == "Squat - 3 x 5 (rest 2 min, RPE 8)")
        #expect(CoachExercise(name: "Squat", sets: 3, reps: "5", restSeconds: 90, guidance: "rest 2 min").line
            == "Squat - 3 x 5 (rest 2 min) (rest 90 s)")
        let line = "Leg curl - 3 x 12 (rest 90 s) (switch 0 s) (drop set: 50%, to failure) (superset A)"
        let found = try CoachPlanImporter.read(pastedText: line + "\nLeg extension - 3 x 12 (superset A)").get()
            .plan.days.flatMap(\.sessions).flatMap(\.exercises)
        #expect(found.map(\.restSeconds) == [90, nil])
        #expect(found.map(\.switchSeconds) == [0, nil])
        #expect(found.first?.line == line)
        #expect(found.first?.displayLine == line, "in English the drawn line is the stored one")
    }

    @Test("The runner's own editor keeps its range")
    func editorRange() {
        #expect(CoachPlanLimits.restRange == 0...900)
        #expect(WorkoutRestGuidance.editableRange == 20...300)
    }
}
