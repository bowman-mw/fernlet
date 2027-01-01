import CoreLocation
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// A walk started on the World map keeps its points' heights (hike Live Activity step 1, 2026-12-30): the recorder
/// counts a live climb that never goes down, the checkpoint carries the heights, and the logged workout has the climb
/// and descent as a guided run outdoors has them. A checkpoint from before walks kept heights still logs, with none.
@MainActor
struct WorldWalkClimbTests {
    private static let park = GeoPoint(45.5205, -122.6255)
    private nonisolated static let start = Date(timeIntervalSince1970: 2_000_000_000)

    /// A precise reading `step` readings along (14 m and 10 s each, a walking pace) at `altitude`, its height good to
    /// `verticalAccuracy` metres.
    private static func fix(_ step: Int, altitude: Double? = nil, verticalAccuracy: Double? = 4, from start: Date = start) -> WorldFix {
        WorldFix(point: park.offset(east: Double(step) * 14, north: 0), accuracy: 5, at: start.addingTimeInterval(Double(step) * 10),
                 isPrecise: true, speed: 1.4, altitude: altitude, verticalAccuracy: verticalAccuracy)
    }

    /// A hill 40 m up and back down over 81 readings, wavering a little.
    private static func hill(_ step: Int) -> Double {
        100 + Double(step <= 40 ? step : 80 - step) + (step.isMultiple(of: 2) ? 0.3 : -0.3)
    }

    /// A test store whose map location is allowed While Using, precise.
    private static func allowedStore() -> FernletStore {
        let store = makeTestStore()
        store.worldLocation.apply(status: .authorizedWhenInUse, accuracy: .fullAccuracy, observed: false)
        return store
    }

    private static func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "WorldWalkClimbTests.\(UUID().uuidString)"))
    }

    /// The workouts logged on the day of `date`.
    private static func workouts(_ store: FernletStore, on date: Date) -> [Workout] {
        let key = FernletDate.dayKey(for: date)
        return (key == store.todayKey ? store.day : store.loadDay(for: key)).workouts
    }

    /// The store's walk keeps a height only from a reading whose vertical accuracy is within the rule; the point joins
    /// either way.
    @Test func aMapWalkKeepsOnlyGoodHeights() {
        let store = Self.allowedStore()
        let start = Date()
        store.startWorldWalk(at: start)
        #expect(store.worldWalk.keepsHeight)
        let heights: [(altitude: Double?, accuracy: Double?)] = [(50, 4), (52, 15), (90, 16), (90, nil), (nil, 4), (.nan, 4), (55, -1)]
        for (step, height) in heights.enumerated() {
            store.worldLocation.deliver(Self.fix(step, altitude: height.altitude, verticalAccuracy: height.accuracy, from: start))
        }
        #expect(store.worldWalk.points.map(\.altitude) == [50, 52, nil, nil, nil, nil, nil])
        #expect(store.worldWalk.climb.count == 7 && store.worldWalk.climb.known == 2)
        #expect(store.worldWalk.liveClimb == nil, "fewer than half of the points have a height")
        _ = store.endWorldWalk(at: start.addingTimeInterval(70))
    }

    /// Over a hill the live climb and descent never go down, stay at or under the whole line's, and end near the hill's
    /// height; the finished walk says the same as the line measured whole.
    @Test func theLiveClimbOnlyGrowsOverAHill() throws {
        let recorder = WorldWalkRecorder()
        recorder.start(at: Self.start, keepsHeight: true)
        #expect(recorder.liveClimb == nil)
        var last = (up: 0.0, down: 0.0)
        for step in 0...80 {
            recorder.record(Self.fix(step, altitude: Self.hill(step)))
            guard let live = recorder.liveClimb, let total = recorder.climb.total else { continue }
            #expect(live.up >= last.up && live.down >= last.down, "step \(step)")
            #expect(live.up <= total.up && live.down <= total.down, "step \(step)")
            last = live
        }
        #expect(recorder.points.count == 81)
        #expect(abs(last.up - 40) < 3 && last.down > 30 && last.down < 41, "\(last)")
        let whole = try #require(RouteClimb.measure(recorder.points.map(\.altitude)))
        let total = try #require(recorder.climb.total)
        #expect(abs(total.up - whole.up) < 1e-9 && abs(total.down - whole.down) < 1e-9)
        let walk = try #require(recorder.finish(at: Self.start.addingTimeInterval(810)))
        let climb = try #require(walk.climb)
        #expect(climb.up == whole.up && climb.down == whole.down)
    }

    /// Starting, cancelling and finishing each leave an empty tally; a recording not asked to keeps none.
    @Test func theTallyStartsOverWithEachWalk() {
        let recorder = WorldWalkRecorder()
        recorder.start(at: Self.start, keepsHeight: true)
        for step in 0...20 { recorder.record(Self.fix(step, altitude: 100 + Double(step))) }
        #expect((recorder.liveClimb?.up ?? 0) > 10)
        recorder.cancel()
        #expect(recorder.climb == RouteClimb.Tally() && recorder.liveClimb == nil)

        recorder.start(at: Self.start, keepsHeight: true)
        for step in 0...20 { recorder.record(Self.fix(step, altitude: 100 + Double(step))) }
        _ = recorder.finish(at: Self.start.addingTimeInterval(210))
        #expect(recorder.climb == RouteClimb.Tally())
        recorder.start(at: Self.start, keepsHeight: true)
        #expect(recorder.climb == RouteClimb.Tally(), "a new walk starts from nothing")
        recorder.cancel()

        recorder.start(at: Self.start)
        for step in 0...20 { recorder.record(Self.fix(step, altitude: 100 + Double(step))) }
        #expect(recorder.climb.count == 21 && recorder.climb.known == 0 && recorder.liveClimb == nil)
    }

    /// A walk's checkpoint carries its heights through the sealed form: the walk logged from it has them and its climb,
    /// and a recorder that goes on from it counts the same climb again.
    @Test func aCheckpointKeepsTheHeights() throws {
        let before = WorldWalkRecorder()
        before.start(at: Self.start, keepsHeight: true)
        for step in 0...60 { before.record(Self.fix(step, altitude: step == 7 ? nil : Self.hill(step))) }
        let data = try PropertyListEncoder().encode(try #require(before.checkpoint()))
        let checkpoint = try PropertyListDecoder().decode(WorldWalkRecorder.Checkpoint.self, from: data)
        #expect(checkpoint.keepsHeight == true && checkpoint.altitudes?.count == 61 && checkpoint.altitudes?[7] == .some(nil))

        let walk = try #require(WorldWalkRecorder.walk(from: checkpoint))
        #expect(walk.points == before.points)
        let climb = try #require(walk.climb)
        #expect(abs(climb.up - 40) < 3 && climb.down > 15)

        let after = WorldWalkRecorder()
        #expect(after.resume(from: checkpoint))
        #expect(after.climb == before.climb)
        #expect(after.liveClimb?.up == before.liveClimb?.up && after.liveClimb?.down == before.liveClimb?.down)
    }

    /// Ending a walk over a hill logs a workout with its climb and descent, the metres as measured, and saves the line
    /// with its heights.
    @Test func theLoggedWalkHasItsClimbAndDescent() throws {
        let store = Self.allowedStore()
        let defaults = try Self.defaults()
        let start = Date()
        store.startWorldWalk(at: start)
        for step in 0...80 { store.worldLocation.deliver(Self.fix(step, altitude: step == 3 ? nil : Self.hill(step), from: start)) }
        let line = store.worldWalk.points
        let measured = try #require(RouteClimb.measure(line.map(\.altitude)))
        let note = try #require(store.endWorldWalk(at: start.addingTimeInterval(810), defaults: defaults))
        let workout = try #require(Self.workouts(store, on: start.addingTimeInterval(810)).first { $0.id == note.id })
        #expect(workout.elevationGainMeters == measured.up && workout.elevationLossMeters == measured.down)
        #expect(abs(measured.up - 40) < 3 && abs(measured.down - 40) < 3)
        #expect(workout.activityType == .walking && abs((workout.distanceMiles ?? 0) * 1_609.344 - 1_120) < 5)
        let saved = try #require(store.worldRoute(for: workout.id))
        #expect(saved.allSatisfy { $0.altitude != nil }, "the saved line keeps its heights, the missing one filled")
    }

    /// A walk that ended by itself is cut back to its last reading on foot, heights and climb with it.
    @Test func aWalkThatEndedByItselfHasItsClimb() throws {
        let store = Self.allowedStore()
        let defaults = try Self.defaults()
        let start = Date()
        store.startWorldWalk(at: start)
        for step in 0...80 { store.worldLocation.deliver(Self.fix(step, altitude: Self.hill(step), from: start)) }
        // A drive began at the top of the hill: only the way up was walked.
        store.endWorldWalkBySelf(.drive, notAfter: start.addingTimeInterval(400), defaults: defaults)
        let note = try #require(store.worldWalkEndedBySelf)
        let workout = try #require(Self.workouts(store, on: start.addingTimeInterval(400)).first { $0.id == note.id })
        let up = try #require(workout.elevationGainMeters)
        #expect(abs(up - 40) < 3 && workout.elevationLossMeters == 0, "\(up), \(String(describing: workout.elevationLossMeters))")
        #expect(store.worldWalk.climb == RouteClimb.Tally())
    }

    /// A checkpoint from before walks kept heights (no `altitudes`, no `keepsHeight`) is still logged at the next
    /// launch, with no climb; one sealed now is logged with it.
    @Test func anOldCheckpointLogsWithoutAClimb() throws {
        for keepsHeight in [false, true] {
            let store = Self.allowedStore()
            let defaults = try Self.defaults()
            let start = Date()
            let recorder = WorldWalkRecorder()
            recorder.start(at: start, keepsHeight: keepsHeight)
            for step in 0...40 { recorder.record(Self.fix(step, altitude: Self.hill(step), from: start)) }
            let checkpoint = try #require(recorder.checkpoint())
            #expect((checkpoint.altitudes == nil) == !keepsHeight && (checkpoint.keepsHeight == nil) == !keepsHeight)
            try store.worldMapVault.write(PropertyListEncoder().encode(checkpoint), to: FernletStore.walkCheckpointFile)

            store.restoreWorldWalkCheckpoint(defaults: defaults)
            let note = try #require(store.worldWalkEndedBySelf)
            #expect(note.wasSaved && note.isKept)
            let workout = try #require(Self.workouts(store, on: start.addingTimeInterval(400)).first { $0.id == note.id })
            #expect(abs((workout.distanceMiles ?? 0) * 1_609.344 - 560) < 3)
            if keepsHeight {
                #expect(abs((workout.elevationGainMeters ?? 0) - 40) < 3 && workout.elevationLossMeters == 0)
            } else {
                #expect(workout.elevationGainMeters == nil && workout.elevationLossMeters == nil)
                #expect(store.worldRoute(for: workout.id)?.allSatisfy { $0.altitude == nil } == true)
            }
        }
    }

    /// A decoy's walk is as before: nothing sealed while it records, and nothing logged or kept when it ends.
    @Test func aDecoysWalkStillKeepsNothing() throws {
        let store = Self.allowedStore()
        let start = Date()
        store.duressSessionActive = true
        store.startWorldWalk(at: start)
        for step in 0...20 { store.worldLocation.deliver(Self.fix(step, altitude: Self.hill(step), from: start)) }
        #expect(try store.worldMapVault.read(FernletStore.walkCheckpointFile) == nil, "a decoy's walk is never sealed")
        let before = Self.workouts(store, on: start.addingTimeInterval(210)).count
        let note = try #require(store.endWorldWalk(at: start.addingTimeInterval(210)))
        #expect(!note.isKept && Self.workouts(store, on: start.addingTimeInterval(210)).count == before)
        #expect(store.worldRoute(for: note.id) == nil)
    }
}
