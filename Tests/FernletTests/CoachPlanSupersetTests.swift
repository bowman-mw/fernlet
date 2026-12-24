import Foundation
import Testing
@testable import FernletDomainModel
import FernletExchange
import FernletFoundation
@testable import Fernlet

/// Supersets and drop sets in pasted and coach plans (supersets, step 4, 2026-12-21): the written forms
/// the text reader groups, the drop-set words it reads, the JSON keys, the cues in the imported lines, and
/// the exchange packet, which sends the keys only in a version older builds turn away.
@MainActor
@Suite(.serialized)
struct CoachPlanSupersetTests {

    private let catalog = WorkoutExerciseCatalog.baseExercises

    private func exercises(_ text: String) throws -> [CoachExercise] {
        let reading = try CoachPlanImporter.read(pastedText: text).get()
        return reading.plan.days.flatMap(\.sessions).flatMap(\.exercises)
    }

    private func labels(_ text: String) throws -> [String?] {
        try exercises(text).map(\.superset)
    }

    private func json(_ exercises: String) -> String {
        """
        { "format": "\(CoachPlan.formatTag)", "title": "Block", "coachDisplayName": "AI",
          "days": [ { "dayIndex": 1, "title": "Legs", "sessions": [ { "title": "Legs", "kind": "strength",
            "exercises": [\(exercises)] } ] } ] }
        """
    }

    // MARK: - Groups in written plans

    @Test("A superset heading groups the lifts under it until a blank line", arguments: [
        "Superset A:", "Superset:", "Superset 1", "**Superset B**", "## Circuit", "Giant set:", "Tri-set:", "Super set (3 rounds):",
    ])
    func heading(_ heading: String) throws {
        let text = "Day 1: Legs\n\(heading)\nLeg extension 3x12\nLeg curl 3x12\n\nCalf raise 3x15"
        #expect(try labels(text) == ["A", "A", nil])
        #expect(try exercises(text).map(\.name) == ["Leg extension", "Leg curl", "Calf raise"])
    }

    @Test("The next heading ends a group, and a second group is B")
    func headingEndsAtHeading() throws {
        let text = """
        Day 1
        Superset:
        - Leg extension 3x12
        - Leg curl 3x12
        Accessories:
        - Calf raise 3x15
        Superset:
        - Biceps curl 3x10
        - Triceps pushdown 3x10
        """
        #expect(try labels(text) == ["A", "A", nil, "B", "B"])
    }

    @Test("A superset heading's own line can hold its lifts")
    func headingWithLifts() throws {
        let found = try exercises("Superset: Biceps curl 3x10 / Triceps pushdown 3x10")
        #expect(found.map(\.name) == ["Biceps curl", "Triceps pushdown"])
        #expect(found.map(\.superset) == ["A", "A"])
    }

    @Test("Circuit training with a time is an activity, not a group")
    func circuitTraining() throws {
        let reading = try CoachPlanImporter.read(pastedText: "Day 1\nBench press 3x8\nCircuit training 30 min").get()
        #expect(reading.plan.days[0].sessions.flatMap(\.exercises).map(\.superset) == [nil])
    }

    @Test("A1 and A2 labels group lifts of one letter, and are taken off the names")
    func letterMarks() throws {
        let text = """
        A1. Bench press 3x8
        A2. Barbell row 3x8
        B1) Squat 3x5
        C1 Leg extension 3x12
        C2 Leg curl 3x12
        """
        let found = try exercises(text)
        #expect(found.map(\.name) == ["Bench press", "Barbell row", "Squat", "Leg extension", "Leg curl"])
        #expect(found.map(\.superset) == ["A", "A", nil, "B", "B"])
    }

    @Test("Marks run from A to K, and 1a / 1b groups by its number")
    func marksPastD() throws {
        let found = try exercises("E1. Leg curl 3x12\nE2. Leg extension 3x12\nK1) Calf raise 3x15\n1a. Biceps curl 3x10\n1b. Triceps pushdown 3x10")
        #expect(found.map(\.name) == ["Leg curl", "Leg extension", "Calf raise", "Biceps curl", "Triceps pushdown"])
        #expect(found.map(\.superset) == ["A", "A", nil, "B", "B"])
    }

    @Test("A lift written with no sets under a marked name keeps its mark")
    func markOnHeldName() throws {
        let found = try exercises("A1. Bench press\n3 x 8\nA2. Barbell row\n3 x 8")
        #expect(found.map(\.name) == ["Bench press", "Barbell row"])
        #expect(found.map(\.superset) == ["A", "A"])
    }

    @Test("\"Superset with\" is two lifts in one group; one written without sets takes the first one's")
    func supersetWith() throws {
        let found = try exercises("Bench press 3x8 superset with Barbell row 3x10\nLeg extension 3x12 superset with Leg curl")
        #expect(found.map(\.name) == ["Bench press", "Barbell row", "Leg extension", "Leg curl"])
        #expect(found.map(\.sets) == [3, 3, 3, 3])
        #expect(found.map(\.reps) == ["8", "10", "12", "12"])
        #expect(found.map(\.superset) == ["A", "A", "B", "B"])
    }

    @Test("A group holds six; a seventh starts a new group, which alone is none")
    func sevenMembers() throws {
        let names = ["Squat", "Leg press", "Leg extension", "Leg curl", "Calf raise", "Hip thrust", "Lunge", "Step-up"]
        let seven = "Circuit:\n" + names.prefix(7).map { "\($0) 3x10" }.joined(separator: "\n")
        #expect(try labels(seven) == ["A", "A", "A", "A", "A", "A", nil])
        let eight = "Circuit:\n" + names.map { "\($0) 3x10" }.joined(separator: "\n")
        #expect(try labels(eight) == ["A", "A", "A", "A", "A", "A", "B", "B"])
    }

    @Test("A group of one is no group")
    func loneMember() throws {
        #expect(try labels("Superset:\nBench press 3x8\n\nBarbell row 3x8") == [nil, nil])
        #expect(try labels("A1. Bench press 3x8\nB1. Barbell row 3x8") == [nil, nil])
    }

    @Test("Fernlet's own lines pasted back keep their superset and drop set")
    func ownLinesRoundTrip() throws {
        let found = try exercises("Leg curl - 3 x 12 (drop set: 50%, to failure) (superset A)\nLeg extension - 3 x 12 (superset A)")
        #expect(found.map(\.name) == ["Leg curl", "Leg extension"])
        #expect(found.map(\.superset) == ["A", "A"])
        #expect(found[0].dropSet == WorkoutDropSet())
        #expect(found[0].guidance == nil)
        #expect(found[0].line == "Leg curl - 3 x 12 (drop set: 50%, to failure) (superset A)")
    }

    // MARK: - Drop sets in written plans

    @Test("Drop-set words become the lift's drop set and leave its name and guidance", arguments: [
        ("Hip adduction machine 3 x 6-8, drop to half weight and go to failure", "Hip adduction machine", 50, nil, nil),
        ("Leg extension 3x12 + drop set", "Leg extension", 50, nil, nil),
        ("Leg press 3 x 10, drop 20%, then 10 reps", "Leg press", 80, 10, nil),
        ("Cable fly 3x12 (drop to 60% for 12 reps)", "Cable fly", 60, 12, nil),
        ("Leg extension drop set 3x12", "Leg extension", 50, nil, nil),
        ("Leg curl 3x12, RPE 8, drop set: 70%, to failure", "Leg curl", 70, nil, "RPE 8"),
        ("Leg curl 3x12, dropset", "Leg curl", 50, nil, nil),
    ] as [(String, String, Int, Int?, String?)])
    func dropWords(_ line: String, name: String, percent: Int, reps: Int?, guidance: String?) throws {
        let found = try #require(try exercises(line).first)
        #expect(found.name == name)
        #expect(found.dropSet == WorkoutDropSet(weightPercent: percent, reps: reps))
        #expect(found.guidance == guidance)
    }

    @Test("To failure alone, and an exercise called a drop, are no drop set")
    func notADrop() throws {
        let failure = try #require(try exercises("Bench press 3x8, last set to failure").first)
        #expect(failure.dropSet == nil)
        #expect(failure.guidance?.contains("to failure") == true)
        let pushUp = try #require(try exercises("Drop push-up 3x8").first)
        #expect(pushUp.name == "Drop push-up")
        #expect(pushUp.dropSet == nil)
    }

    @Test("A drop written on its own line belongs to the lift above it")
    func dropOnItsOwnLine() throws {
        let found = try exercises("Leg extension 3x12\nThen drop to half and go to failure\nLeg curl 3x12\nDrop set: 1 x 15")
        #expect(found.map(\.name) == ["Leg extension", "Leg curl"])
        #expect(found[0].dropSet == WorkoutDropSet())
        #expect(found[1].dropSet == WorkoutDropSet(reps: 15))
    }

    // MARK: - JSON

    @Test("The JSON keys are read leniently and kept in bounds")
    func jsonKeys() throws {
        let text = json("""
        { "name": "Leg extension", "sets": 3, "reps": "12", "superset": "b", "dropSet": { "weightPercent": 200 } },
        { "name": "Leg curl", "sets": 3, "reps": "12", "superset": "B", "dropSet": { "weightPercent": "60%", "reps": 8 } },
        { "name": "Calf raise", "sets": 3, "reps": "15", "superset": "Z", "dropSet": true },
        { "name": "Leg press", "sets": 3, "reps": "10", "superset": 3, "dropSet": { "reps": "to failure" } },
        { "name": "Squat", "sets": 3, "reps": "5", "dropSet": false }
        """)
        let found = try CoachPlanImporter.decode(pastedText: text).get().days[0].sessions[0].exercises
        #expect(found.map(\.superset) == ["B", "B", nil, nil, nil])
        #expect(found.map(\.dropSet) == [WorkoutDropSet(weightPercent: 90), WorkoutDropSet(weightPercent: 60, reps: 8),
                                         WorkoutDropSet(), WorkoutDropSet(), nil])
        #expect(found[0].line == "Leg extension - 3 x 12 (drop set: 90%, to failure) (superset B)")
        #expect(found[1].line == "Leg curl - 3 x 12 (drop set: 60%, 8 reps) (superset B)")
        #expect(found[4].line == "Squat - 3 x 5")
    }

    @Test("A line's cues are the frozen ones, guidance first, and read back")
    func lineCues() {
        let exercise = CoachExercise(name: "Hip adduction machine", sets: 3, reps: "6-8", guidance: "RPE 8", superset: "a",
                                     dropSet: WorkoutDropSet())
        #expect(exercise.superset == "A")
        #expect(exercise.line == "Hip adduction machine - 3 x 6-8 (RPE 8) (drop set: 50%, to failure) (superset A)")
        #expect(WorkoutSupersets.label(inLine: exercise.line) == "A")
        #expect(WorkoutDropSet.prescribed(inLine: exercise.line) == WorkoutDropSet())
    }

    @Test("An exchange packet sends the keys only as version 3; without them its bytes are an older build's")
    func packetKeysNeedVersionThree() throws {
        func plan(grouped: Bool) -> CoachPlan {
            let exercises = [
                CoachExercise(name: "Leg extension", sets: 3, reps: "12", superset: grouped ? "A" : nil,
                              dropSet: grouped ? WorkoutDropSet() : nil),
                CoachExercise(name: "Leg curl", sets: 3, reps: "12", superset: grouped ? "A" : nil),
            ]
            let session = CoachSession(title: "Legs", exercises: exercises)
            return CoachPlan(planID: UUID(uuidString: "6F0A9C3E-2B7D-4E1A-9C55-1D2E3F405162") ?? UUID(), title: "Legs",
                             coachDisplayName: "Coach", startPolicy: .onAccept,
                             days: [CoachPlanDay(dayIndex: 1, title: "Legs", sessions: [session])])
        }
        let grouped = try WorkoutPlanExchangePacket(plan: plan(grouped: true))
        let plain = try WorkoutPlanExchangePacket(plan: plan(grouped: false))
        let plainText = String(decoding: try plain.encodedData(), as: UTF8.self)
        #expect(plain.formatVersion == 1)
        #expect(plain.plan.schemaVersion == 1)
        #expect(!plainText.contains("\"superset\""))
        #expect(!plainText.contains("\"dropSet\""))
        #expect(grouped.formatVersion == 3)
        #expect(grouped.plan.schemaVersion == 2)
        #expect(grouped.contentHash != plain.contentHash)
        #expect(try WorkoutPlanExchangePacket.decode(grouped.encodedData()).plan == plan(grouped: true))
        #expect(try WorkoutPlanExchangePacket.decode(plain.encodedData()).plan == plan(grouped: false))
    }

    // MARK: - Import

    @Test("An imported plan's calendar lines carry the cues")
    func importedLines() throws {
        let store = makeTestStore()
        let text = json("""
        { "name": "Hip adduction machine", "sets": 3, "reps": "6-8", "superset": "A", "dropSet": { "weightPercent": 50 } },
        { "name": "Hip abduction machine", "sets": 3, "reps": "6-8", "superset": "A", "dropSet": {} },
        { "name": "Leg press", "sets": 3, "reps": "10" }
        """)
        let draft = CoachPlanDraft(reading: try CoachPlanImporter.read(pastedText: text).get(), catalog: catalog)
        #expect(draft.matches.questions.isEmpty)
        let review = store.reviewCoachPlan(draft.settled([:]), startingOn: store.todayKey)
        #expect(review.isImportable)
        _ = try #require(store.applyCoachPlan(review, startingOn: store.todayKey, struckExerciseKeys: [], collisionPolicy: .keepBoth))
        let planned = try #require(store.loadDay(for: store.todayKey).plannedWorkouts.first)
        let lines = planned.exercises.components(separatedBy: "\n")
        #expect(lines == [
            "Hip adduction machine - 3 x 6-8 (drop set: 50%, to failure) (superset A)",
            "Hip abduction machine - 3 x 6-8 (drop set: 50%, to failure) (superset A)",
            "Leg press - 3 x 10",
        ])
        #expect(lines.map(WorkoutSupersets.label(inLine:)) == ["A", "A", nil])
    }
}
