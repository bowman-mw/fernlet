import DiaryStore
import FernletDomainModel
import FernletScoring
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// Who came along on a walk or a run (household step 4b): the workout's own `cameAlong`, held to its bounds, absent from every row
/// nobody came along on (byte-identical), carried by the walk recorder and its checkpoint, and changing no distance, score or coins.
@MainActor
struct WorkoutCameAlongTests {
    static let oldRow = #"""
    {"name":"Walking","type":"Cardio","mode":"activity","activityType":"walking","exercises":"","notes":"",
     "duration":24,"distanceMiles":0.8,"muscleGroups":[],"unknownMuscleGroupTokens":[],"intensity":"light",
     "completedAt":0,"loggedAt":0}
    """#

    // MARK: - The field

    @Test func aRowWithoutNamesStaysByteIdentical() throws {
        let workout = try JSONDecoder().decode(Workout.self, from: Data(Self.oldRow.utf8))
        #expect(workout.cameAlong == nil)
        let encoded = try #require(String(data: JSONEncoder().encode(workout), encoding: .utf8))
        #expect(!encoded.contains("cameAlong"), "a row nobody came along on stays byte-identical")
    }

    @Test func theNamesRoundTrip() throws {
        var workout = try JSONDecoder().decode(Workout.self, from: Data(Self.oldRow.utf8))
        workout.cameAlong = ["Biscuit", "Mochi"]
        let decoded = try JSONDecoder().decode(Workout.self, from: JSONEncoder().encode(workout))
        #expect(decoded == workout && decoded.cameAlong == ["Biscuit", "Mochi"])
    }

    @Test func theNamesAreHeldToTheirBounds() throws {
        let long = String(repeating: "a", count: 40)
        let names = [" Biscuit ", "", "Biscuit", long, "b", "c", "d", "e", "f", "g"]
        let kept = try #require(Workout.cameAlongNames(names))
        #expect(kept.count == Workout.maxCameAlong)
        #expect(kept.first == "Biscuit" && kept[1].count == Workout.maxCameAlongNameLength)
        #expect(Workout.cameAlongNames(["", "  "]) == nil && Workout.cameAlongNames([]) == nil)
        let json = Self.oldRow.replacingOccurrences(of: #""duration":24"#,
                                                    with: #""duration":24,"cameAlong":["a","b","c","d","e","f","g",""]"#)
        let decoded = try JSONDecoder().decode(Workout.self, from: Data(json.utf8))
        #expect(decoded.cameAlong?.count == Workout.maxCameAlong, "a synced row is held to the same bounds")
    }

    // MARK: - The walk

    @Test func theRecorderAndItsCheckpointKeepWhoCameAlong() throws {
        let recorder = WorldWalkRecorder()
        let start = Date(timeIntervalSince1970: 1_000_000)
        recorder.start(at: start, cameAlong: ["Biscuit"])
        #expect(recorder.cameAlong == ["Biscuit"])
        let fix = { (seconds: Double, north: Double) in
            WorldFix(point: GeoPoint(47.6, -122.3).offset(east: 0, north: north), accuracy: 5,
                     at: start.addingTimeInterval(seconds), isPrecise: true)
        }
        recorder.record(fix(0, 0))
        recorder.record(fix(30, 40))
        let checkpoint = try #require(recorder.checkpoint())
        let restored = try PropertyListDecoder().decode(WorldWalkRecorder.Checkpoint.self, from: PropertyListEncoder().encode(checkpoint))
        #expect(WorldWalkRecorder.walk(from: restored)?.cameAlong == ["Biscuit"], "a restored walk keeps them")
        let walk = try #require(recorder.finish(at: start.addingTimeInterval(60)))
        #expect(walk.cameAlong == ["Biscuit"] && FernletStore.walkWorkout(walk).cameAlong == ["Biscuit"])
        #expect(recorder.cameAlong.isEmpty)
    }

    @Test func movesSaveKeepsNamesOnlyOnAWalkOrARun() {
        let chips = [HouseholdPetChipEntry(id: "Biscuit", name: "Biscuit"), HouseholdPetChipEntry(id: "Mochi", name: "Mochi")]
        #expect(FernletStore.savedCameAlong(["Biscuit"], chips: chips, ticked: ["Mochi"], activity: .walking) == ["Mochi"])
        #expect(FernletStore.savedCameAlong(["Biscuit"], chips: [], ticked: [], activity: .running) == ["Biscuit"],
                "no chips (a decoy): the names stay as they were")
        #expect(FernletStore.savedCameAlong(["Biscuit"], chips: [], ticked: ["Biscuit"], activity: .cycling) == nil,
                "a walk changed to a ride keeps no names")
        #expect(FernletStore.savedCameAlong(["Biscuit"], chips: chips, ticked: [], activity: .walking) == nil)
    }

    @Test func aDecoysWalkHasNobodyAlong() {
        let app = makeTestStore()
        app.duressSessionActive = true
        app.startWorldWalk(cameAlong: ["Biscuit"])
        #expect(app.worldWalk.cameAlong.isEmpty)
        app.worldWalk.cancel()
    }

    @Test func whoCameAlongChangesNoDistanceScoreOrCoins() throws {
        let app = makeTestStore()
        let now = Date()
        let walk = WorldWalkRecorder.Walk(points: [], started: now.addingTimeInterval(-1_800), ended: now)
        var tagged = walk
        tagged.cameAlong = ["Biscuit"]
        var plain = FernletStore.walkWorkout(walk), withPets = FernletStore.walkWorkout(tagged)
        #expect(withPets.cameAlong == ["Biscuit"])
        withPets.cameAlong = nil
        plain.id = withPets.id
        #expect(plain == withPets, "the same workout but for the names")
        app.addWorkout(FernletStore.walkWorkout(walk), date: app.todayKey)
        let id = try #require(app.diary.loadDay(for: app.todayKey).workouts.first?.id)
        let day = app.diary.loadDay(for: app.todayKey)
        let score = app.score(for: day), breakdown = app.scoreBreakdown(for: day), coins = app.earnedCoins, balance = app.coinBalance
        app.setCameAlong(workoutID: id, dayKey: app.todayKey, names: ["Biscuit"])
        let after = app.diary.loadDay(for: app.todayKey)
        #expect(after.workouts.first?.cameAlong == ["Biscuit"])
        #expect(after.workouts.first?.distanceMiles == day.workouts.first?.distanceMiles)
        #expect(after.workouts.first?.duration == day.workouts.first?.duration)
        #expect(app.score(for: after) == score)
        #expect(app.scoreBreakdown(for: after) == breakdown)
        #expect(app.earnedCoins == coins && app.coinBalance == balance)
    }
}
