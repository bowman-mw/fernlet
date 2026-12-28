import FernletCoachLink
@testable import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet

/// What a planned workout keeps of a coach's exercise: its bytes, how it gets there, and how the coach's words are read.
@MainActor
@Suite(.serialized) struct CoachExerciseRecordTests {
    private typealias Bench = CoachLinkTestBench
    private static let video = CoachLinkSamples.videoID

    /// The bench press with a video, words, a name of the coach's and a backup.
    private static var full: CoachExercise {
        var exercise = Bench.bench
        exercise.coachVideoID = video
        exercise.description = "Feet flat."
        exercise.coachName = "Sam's bench"
        exercise.backup = CoachBackupExercise(name: "Push-up")
        return exercise
    }

    private static func encoded(_ coach: PlannedWorkoutCoach?) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(coach), as: UTF8.self)
    }

    private static func decoded(_ json: String) throws -> PlannedWorkoutCoach {
        try JSONDecoder().decode(PlannedWorkoutCoach.self, from: Data(json.utf8))
    }

    // MARK: The bytes

    @Test("A record that says nothing new has the bytes it always had")
    func oldBytes() throws {
        let id = Bench.coachID
        #expect(try Self.encoded(PlannedWorkoutCoach(id: id, exerciseNames: ["Bench press": "Sam's bench"]))
            == #"{"exerciseNames":{"Bench press":"Sam's bench"},"id":"\#(id.uuidString)"}"#)
        #expect(try Self.encoded(PlannedWorkoutCoach(id: id)) == #"{"exerciseNames":{},"id":"\#(id.uuidString)"}"#)
        #expect(try Self.encoded(PlannedWorkoutCoach(id: nil, exerciseNames: ["a": "b"])) == #"{"exerciseNames":{"a":"b"}}"#)
    }

    @Test("Everything makes the round trip, and a build from before reads the two keys it knows")
    func roundTrip() throws {
        struct Older: Decodable { var id: UUID?; var exerciseNames: [String: String] }
        var coach = try #require(PlannedWorkoutCoach(id: Bench.coachID, exercises: [Self.full, Bench.row]))
        coach.insteadOf = ["Push-up": "Bench press"]
        #expect(coach.videoIDs == ["Bench press": Self.video] && coach.words == ["Bench press": "Feet flat."] && coach.backups == ["Bench press": "Push-up"])
        let json = try Self.encoded(coach)
        #expect(try Self.decoded(json) == coach)
        let older = try JSONDecoder().decode(Older.self, from: Data(json.utf8))
        #expect(older.id == coach.id && older.exerciseNames == coach.exerciseNames)
    }

    @Test("A bad entry costs only itself, and a bad key only that key")
    func lenient() throws {
        let read = try Self.decoded(#"""
        {"id":"\#(Bench.coachID.uuidString)","exerciseNames":{"Plank":"Hold"},"videoIDs":{"Plank":"no id","Row":"\#(Self.video.uuidString)"},"words":{"Plank":7,"Row":"Pull."},"backups":[1],"insteadOf":{"A":"B","C":null}}
        """#)
        #expect(read.videoIDs == ["Row": Self.video] && read.words == ["Row": "Pull."] && read.backups.isEmpty && read.insteadOf == ["A": "B"])
        #expect(read.id == Bench.coachID && read.exerciseNames == ["Plank": "Hold"])
    }

    @Test("It is bounded like a plan, and keeps nothing of a coach nobody can name")
    func bounds() throws {
        let many = Dictionary(uniqueKeysWithValues: (0..<60).map { ("Lift \($0)", String(repeating: "a", count: 6_000)) })
        let coach = try #require(PlannedWorkoutCoach(id: Bench.coachID, words: many))
        #expect(coach.words.count == CoachPlanLimits.maxExercisesPerSession && coach.words.values.allSatisfy { $0.count == CoachPlanLimits.maxTextCharacters })
        #expect(PlannedWorkoutCoach(id: nil, exercises: [Self.full]) == PlannedWorkoutCoach(id: nil, exerciseNames: ["Bench press": "Sam's bench"]))
    }

    @Test("What the record says is not a change of the person's")
    func fingerprint() {
        var row = PlannedWorkout(name: "Push", split: .push, source: .coach, exercises: "Bench press - 3 x 8", notes: "", duration: nil)
        let before = CoachLinkFingerprint.row(row)
        row.coach = PlannedWorkoutCoach(id: Bench.coachID, exercises: [Self.full])
        #expect(CoachLinkFingerprint.row(row) == before)
    }

    // MARK: From a link

    @Test("A plan by link keeps the video's id, the words and an unused backup")
    func byLink() throws {
        let bench = Bench()
        // On the wire the coach's name comes with the catalog's id; Fernlet's own name takes its place when it is read.
        var sent = Self.full
        (sent.name, sent.catalogID, sent.coachName) = ("Sam's bench", "Bench press", nil)
        _ = try #require(bench.open(try Bench.url(Bench.plan([[Bench.session("Push", [sent, Bench.row])]])), Bench.sam).savedPlan)
        #expect(bench.rows(0).first?.coach == PlannedWorkoutCoach(id: Bench.coachID, exercises: [Self.full]))
        #expect(bench.rows(0).first?.exerciseLines.first == "Bench press - 3 x 8 (rest 90 s)")
    }

    @Test("An exercise the plan defines and only names as a backup stays out of the person's list, and so does its name")
    func definedBackup() throws {
        let definition = CoachExerciseDefinition(name: "Sam's sled drag", primaryMuscles: ["quads"], equipment: "machine", movementPattern: "locomotion")
        var backed = Bench.row
        backed.backup = CoachBackupExercise(name: "Sam's sled drag")
        func save(_ exercises: [CoachExercise]) throws -> CoachLinkTestBench {
            let bench = Bench()
            let decision = try bench.decide(try Bench.url(Bench.plan(newExercises: [definition], [[Bench.session("Sled", exercises)]])), Bench.sam)
            _ = try #require(decision.save(), "\(decision.blockers.map(\.detail))")
            return bench
        }
        let only = try save([backed])
        #expect(only.store.settings.customExercises.isEmpty && only.rows(0).first?.coach?.backups.isEmpty == true)
        let both = try save([backed, CoachExercise(name: "Sam's sled drag", sets: 3, reps: "10")])
        #expect(both.store.settings.customExercises.map(\.name) == ["Sam's sled drag"])
        #expect(both.rows(0).first?.coach?.backups == ["Barbell row": "Sam's sled drag"])
    }

    // MARK: The coach's words

    @Test("The two headings make the two sections in English and Spanish, and any other line is a step", arguments: [
        ("Common mistake:", "Easier version:"), ("common mistake :", "EASIER VERSION:"), ("Error común:", "Versión más fácil:"), ("Error frecuente:", "Version mas facil:"),
    ])
    func sections(_ mistake: String, _ easier: String) throws {
        let words = try #require(CoachExerciseWords("Stand tall.\n\n  Sit down: slowly.  \n\(mistake) Heels up.\n\(easier) Use a box."))
        #expect(words.steps == ["Stand tall.", "Sit down: slowly."] && words.mistake == "Heels up." && words.easier == "Use a box.")
    }

    @Test("Words without a heading are steps, an empty heading is one too, and nothing is nothing")
    func plainWords() throws {
        #expect(CoachExerciseWords(" \n ") == nil)
        #expect(try #require(CoachExerciseWords("Häufiger Fehler: Fersen hoch.")).steps == ["Häufiger Fehler: Fersen hoch."])
        #expect(try #require(CoachExerciseWords("Common mistake:")).steps == ["Common mistake:"])
        #expect(try #require(CoachExerciseWords("Common mistake: One.\nCommon mistake: Two.")).mistake == "One.\nTwo.")
    }
}
