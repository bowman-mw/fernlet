import DiaryStore
import FernletDomainModel
import FernletScoring
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet
import FernletHousehold

/// Who walked together (household step 4c): the workout's own `walkedWith`, apart from the pets' `cameAlong`, held to its bounds,
/// absent from every row nobody joined (byte-identical), carried by the walk recorder and its checkpoint, added to without a restart,
/// and changing no distance, score or coins.
@MainActor
struct WorkoutWalkedWithTests {
    // MARK: - The field

    @Test func aRowWithoutPeopleStaysByteIdentical() throws {
        let workout = try JSONDecoder().decode(Workout.self, from: Data(WorkoutCameAlongTests.oldRow.utf8))
        #expect(workout.walkedWith == nil)
        let encoded = try #require(String(data: JSONEncoder().encode(workout), encoding: .utf8))
        #expect(!encoded.contains("walkedWith"), "a row nobody joined stays byte-identical")
        let sorted = JSONEncoder()
        sorted.outputFormatting = .sortedKeys
        let again = try sorted.encode(JSONDecoder().decode(Workout.self, from: sorted.encode(workout)))
        #expect(again == (try sorted.encode(workout)), "the same bytes again")
    }

    @Test func thePeopleRoundTripApartFromThePets() throws {
        var workout = try JSONDecoder().decode(Workout.self, from: Data(WorkoutCameAlongTests.oldRow.utf8))
        workout.walkedWith = ["Rae", "Sam"]
        workout.cameAlong = ["Biscuit"]
        let decoded = try JSONDecoder().decode(Workout.self, from: JSONEncoder().encode(workout))
        #expect(decoded == workout && decoded.walkedWith == ["Rae", "Sam"] && decoded.cameAlong == ["Biscuit"])
    }

    @Test func thePeopleAreHeldToTheirBounds() throws {
        let long = String(repeating: "a", count: 40)
        let kept = try #require(Workout.walkedWithNames([" Rae ", "", "Rae", long, "b", "c", "d", "e", "f", "g", "h"]))
        #expect(kept.count == Workout.maxWalkedWith && Workout.maxWalkedWith == 7)
        #expect(kept.first == "Rae" && kept[1].count == Workout.maxCameAlongNameLength)
        #expect(Workout.walkedWithNames(["", "  "]) == nil && Workout.walkedWithNames([]) == nil)
        let json = WorkoutCameAlongTests.oldRow.replacingOccurrences(of: #""duration":24"#,
                                                                     with: #""duration":24,"walkedWith":["a","b","c","d","e","f","g","h",""]"#)
        let decoded = try JSONDecoder().decode(Workout.self, from: Data(json.utf8))
        #expect(decoded.walkedWith?.count == Workout.maxWalkedWith, "a synced row is held to the same bounds")
    }

    // MARK: - The walk

    @Test func theRecorderAndItsCheckpointKeepWhoWalkedTogether() throws {
        let recorder = WorldWalkRecorder()
        let start = Date(timeIntervalSince1970: 1_000_000)
        let item = HouseholdWalkItem.make()
        recorder.start(at: start, cameAlong: ["Biscuit"], walkedWith: ["Mike"], walkItem: item)
        #expect(recorder.walkedWith == ["Mike"] && recorder.cameAlong == ["Biscuit"] && recorder.walkItem == item)
        #expect(recorder.walked(with: "Rae") && !recorder.walked(with: "Rae"), "added once")
        let fix = { (seconds: Double, north: Double) in
            WorldFix(point: GeoPoint(47.6, -122.3).offset(east: 0, north: north), accuracy: 5,
                     at: start.addingTimeInterval(seconds), isPrecise: true)
        }
        recorder.record(fix(0, 0))
        recorder.record(fix(30, 40))
        let checkpoint = try #require(recorder.checkpoint())
        let restored = try PropertyListDecoder().decode(WorldWalkRecorder.Checkpoint.self, from: PropertyListEncoder().encode(checkpoint))
        let walkBack = try #require(WorldWalkRecorder.walk(from: restored))
        #expect(walkBack.walkedWith == ["Mike", "Rae"] && walkBack.walkItem == item, "a restored walk keeps them")
        let walk = try #require(recorder.finish(at: start.addingTimeInterval(60)))
        let workout = FernletStore.walkWorkout(walk)
        #expect(workout.walkedWith == ["Mike", "Rae"] && workout.cameAlong == ["Biscuit"], "people are never pets")
        #expect(recorder.walkedWith.isEmpty && recorder.walkItem == nil && !recorder.walked(with: "Sam"), "nobody added without a walk")
    }

    @Test func addingSomeoneRestartsNothing() {
        let recorder = WorldWalkRecorder()
        let start = Date(timeIntervalSince1970: 1_000_000)
        recorder.start(at: start, walkItem: HouseholdWalkItem.make())
        recorder.record(WorldFix(point: GeoPoint(47.6, -122.3), accuracy: 5, at: start, isPrecise: true))
        let before = (recorder.started, recorder.points, recorder.walkItem)
        #expect(recorder.walked(with: "Mike"))
        #expect(recorder.started == before.0 && recorder.points == before.1 && recorder.walkItem == before.2)
        // R2: seven at most.
        for index in 0 ..< 10 { recorder.walked(with: "Person \(index)") }
        #expect(recorder.walkedWith.count == Workout.maxWalkedWith)
        recorder.cancel()
    }

    @Test func aDecoysWalkHasNobodyAndNoOffer() {
        let app = makeTestStore()
        app.duressSessionActive = true
        app.startWorldWalk(cameAlong: ["Biscuit"], walkedWith: ["Mike"])
        #expect(app.worldWalk.walkedWith.isEmpty && app.worldWalk.walkItem == nil)
        app.worldWalk.cancel()
    }

    @Test func anItemIsSixteenBytesOfHex() {
        let item = HouseholdWalkItem.make()
        #expect(item.count == 32 && HouseholdWalkItem.id(hex: item)?.hex == item)
        #expect(HouseholdWalkItem.id(hex: "zz" + item.dropFirst(2)) == nil && HouseholdWalkItem.id(hex: "abc") == nil)
        #expect(HouseholdWalkItem.id(hex: item.uppercased())?.hex == item)
    }

    @Test func whoWalkedTogetherChangesNoDistanceScoreOrCoins() throws {
        let app = makeTestStore()
        let now = Date()
        let walk = WorldWalkRecorder.Walk(points: [], started: now.addingTimeInterval(-1_800), ended: now)
        var tagged = walk
        tagged.walkedWith = ["Rae"]
        var plain = FernletStore.walkWorkout(walk), together = FernletStore.walkWorkout(tagged)
        #expect(together.walkedWith == ["Rae"])
        together.walkedWith = nil
        plain.id = together.id
        #expect(plain == together, "the same workout but for the names")
        app.addWorkout(FernletStore.walkWorkout(walk), date: app.todayKey)
        let day = app.diary.loadDay(for: app.todayKey)
        let score = app.score(for: day), breakdown = app.scoreBreakdown(for: day), coins = app.earnedCoins, balance = app.coinBalance
        var withRae = try #require(day.workouts.first)
        withRae.walkedWith = ["Rae"]
        #expect(app.diary.updateWorkout(withRae, date: app.todayKey))
        let after = app.diary.loadDay(for: app.todayKey)
        #expect(after.workouts.first?.walkedWith == ["Rae"])
        #expect(after.workouts.first?.distanceMiles == day.workouts.first?.distanceMiles)
        #expect(app.score(for: after) == score)
        #expect(app.scoreBreakdown(for: after) == breakdown)
        #expect(app.earnedCoins == coins && app.coinBalance == balance)
    }
}
