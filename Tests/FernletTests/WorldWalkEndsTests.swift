import CoreLocation
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// The blue button's walk gaps from the state map (owner's picks of 2026-11-30): a walk the person started ends by
/// itself when location is turned off, a drive, a bike ride or a flight starts, or it stands still 30 minutes, and is
/// logged up to its last reading on foot; a reading faster than a car never joins it; a walk Fernlet closed on is
/// logged from its sealed checkpoint at the next launch; and a drive that ends on a reading looks for a hotel round that
/// reading, not the one before it.
@MainActor
struct WorldWalkEndsTests {
    private static let park = GeoPoint(45.5205, -122.6255)

    /// A precise reading `east` metres along at `second` after `start`.
    private static func fix(_ east: Double, _ second: Double, from start: Date, speed: Double? = nil,
                            accuracy: Double = 5) -> WorldFix {
        WorldFix(point: park.offset(east: east, north: 0), accuracy: accuracy, at: start.addingTimeInterval(second),
                 isPrecise: true, speed: speed)
    }

    /// A test store whose map location is allowed While Using, precise (as iOS would answer).
    private static func allowedStore() -> FernletStore {
        let store = makeTestStore()
        store.worldLocation.apply(status: .authorizedWhenInUse, accuracy: .fullAccuracy, observed: false)
        return store
    }

    private static func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "WorldWalkEndsTests.\(UUID().uuidString)"))
    }

    /// The workouts logged on the day of `date`.
    private static func workouts(_ store: FernletStore, on date: Date) -> [Workout] {
        let key = FernletDate.dayKey(for: date)
        return (key == store.todayKey ? store.day : store.loadDay(for: key)).workouts
    }

    // MARK: Gap 1: location turned off mid-walk

    /// Location withdrawn in iOS's Settings mid-walk: the walk is logged as far as it went, Home hears of it, the
    /// recorder and the source both stop, and a new walk starts again once location is back (it used to stay stuck
    /// recording until a relaunch).
    @Test func locationTurnedOffLogsTheWalkAndFreesTheButton() throws {
        let store = Self.allowedStore()
        let start = Date()
        store.startWorldWalk(at: start)
        #expect(store.worldLocation.isWalking && store.worldWalk.isRecording)
        for step in 0...30 {
            store.worldLocation.deliver(Self.fix(Double(step) * 14, Double(step) * 10, from: start, speed: 1.4))
        }
        #expect(store.worldWalk.points.count == 31)

        store.worldLocation.apply(status: .denied, accuracy: .fullAccuracy)

        #expect(!store.worldWalk.isRecording && !store.worldLocation.isWalking)
        let note = try #require(store.worldWalkEndedBySelf)
        #expect(note.isKept && !note.wasSaved && note.kind == .walk)
        #expect(abs(note.metres - 420) < 5 && note.minutes == 5, "\(note)")
        let logged = Self.workouts(store, on: start).filter { $0.id == note.id }
        #expect(logged.count == 1 && logged.first?.activityType == .walking)

        store.worldLocation.apply(status: .authorizedWhenInUse, accuracy: .fullAccuracy)
        store.startWorldWalk(at: start.addingTimeInterval(600))
        #expect(store.worldWalk.isRecording && store.worldLocation.isWalking, "the blue button can walk again")
        _ = store.endWorldWalk(at: start.addingTimeInterval(660))
    }

    /// The source on its own: losing the permission tells the store once, with no cut-off time, and stops the walk.
    @Test func theSourceTellsWhenLocationEndsAWalk() {
        let source = WorldLocationSource(backgroundMapping: { false })
        source.apply(status: .authorizedWhenInUse, accuracy: .fullAccuracy, observed: false)
        var heard: [WorldWalkEnd] = []
        var cutoffs: [Date?] = []
        source.onWalkEnded = { end, notAfter in
            heard.append(end)
            cutoffs.append(notAfter)
        }
        source.startWalk()
        #expect(source.isWalking)
        source.apply(status: .denied, accuracy: .fullAccuracy)
        #expect(heard == [.locationOff] && cutoffs == [nil] && !source.isWalking)
        source.apply(status: .notDetermined, accuracy: .fullAccuracy)
        #expect(heard == [.locationOff], "told once")
    }

    // MARK: Gap 3: a walk is on foot, and ends by itself

    /// A walk that turns into a drive ends when car detection finds the drive: logged up to its last reading on foot,
    /// with none of the car's readings in its line or its distance (a forgotten walk used to log the drive as a run).
    @Test func aDriveEndsTheWalkAtItsLastReadingOnFoot() throws {
        let store = Self.allowedStore()
        let start = Date()
        store.startWorldWalk(at: start, decidesByPace: true)
        store.worldLocation.hintDrive(true, now: start)
        for step in 0...20 {
            store.worldLocation.deliver(Self.fix(Double(step) * 14, Double(step) * 10, from: start, speed: 1.4))
        }
        let walkedTo = 20.0 * 14, walkedFor = 200.0
        for step in 1...12 where store.worldWalk.isRecording {
            store.worldLocation.deliver(Self.fix(walkedTo + Double(step) * 60, walkedFor + Double(step) * 5, from: start,
                                                 speed: 12))
        }
        #expect(store.worldLocation.rides.isDriving, "the drive was found")
        #expect(!store.worldWalk.isRecording && !store.worldLocation.isWalking)
        let note = try #require(store.worldWalkEndedBySelf)
        #expect(note.kind == .walk, "a walking pace: never a run")
        #expect(abs(note.metres - walkedTo) < 5, "\(note.metres)")
        let workout = try #require(Self.workouts(store, on: start).first(where: { $0.id == note.id }))
        #expect(abs(workout.completedAt.timeIntervalSince(start) - walkedFor) < 1, "ends at the last reading on foot")
    }

    /// Readings faster than a car's speed never join a walk, by their own speed or by the step they imply (the far
    /// side of a flight); a sprint, jitter within a second and a slow car's reading at walking pace still do.
    @Test func readingsFasterThanACarNeverJoinAWalk() {
        #expect(WorldWalkRecorder.maxSpeed == 7.0)
        #expect(!WorldWalkRecorder.isTooFast(nil) && !WorldWalkRecorder.isTooFast(-1) && !WorldWalkRecorder.isTooFast(6.5))
        #expect(WorldWalkRecorder.isTooFast(7.5))
        #expect(!WorldWalkRecorder.isTooFast(metres: 40, seconds: 2), "under five seconds says nothing")
        #expect(WorldWalkRecorder.isTooFast(metres: 3_000, seconds: 60))
        #expect(!WorldWalkRecorder.isTooFast(metres: 300, seconds: 60))
        #expect(WorldWalkRecorder.isTooFast(metres: 10, seconds: -1), "a step back in time")

        let recorder = WorldWalkRecorder()
        let start = Date()
        recorder.start(at: start)
        recorder.record(Self.fix(0, 0, from: start, speed: 1.4))
        recorder.record(Self.fix(14, 10, from: start, speed: 1.4))
        recorder.record(Self.fix(200, 20, from: start, speed: 18))
        recorder.record(Self.fix(900_000, 7_200, from: start))
        recorder.record(Self.fix(28, 20, from: start, speed: 1.4))
        #expect(recorder.points.count == 3)
        let walk = recorder.finish(at: start.addingTimeInterval(30))
        #expect(walk.map { abs($0.metres - 28) < 1 } == true)
    }

    /// A walk ends by itself after 30 minutes with nothing new on its line, logged at its last kept point; a walk
    /// still moving never does, and one with too little on it is dropped.
    @Test func aWalkStandingStillEndsAfterHalfAnHour() throws {
        let store = Self.allowedStore()
        let start = Date()
        store.startWorldWalk(at: start)
        for step in 0...6 {
            store.worldLocation.deliver(Self.fix(Double(step) * 14, Double(step) * 10, from: start, speed: 1.4))
        }
        let lastMoved = start.addingTimeInterval(60)
        #expect(store.worldWalk.lastMovedAt == lastMoved)
        #expect(store.worldLocation.walkWatch(at: lastMoved.addingTimeInterval(29 * 60)), "29 minutes: still walking")
        #expect(store.worldWalk.isRecording)
        #expect(!store.worldLocation.walkWatch(at: lastMoved.addingTimeInterval(WorldWalkRecorder.stillTime)))
        #expect(!store.worldWalk.isRecording && !store.worldLocation.isWalking)
        let note = try #require(store.worldWalkEndedBySelf)
        let workout = try #require(Self.workouts(store, on: start).first(where: { $0.id == note.id }))
        #expect(abs(workout.completedAt.timeIntervalSince(lastMoved)) < 1)

        let recorder = WorldWalkRecorder()
        recorder.start(at: start)
        recorder.record(Self.fix(0, 0, from: start))
        #expect(recorder.finish(notAfter: nil) == nil, "one point: nothing walked to log")
        #expect(!recorder.isRecording)
    }

    /// The rules the source reads: a drive or a ride under way ends the walk; on foot, nothing does.
    @Test func aDriveOrARideEndsAWalk() {
        #expect(WorldLocationSource.walkEnd(driving: true, cycling: false) == .drive)
        #expect(WorldLocationSource.walkEnd(driving: false, cycling: true) == .ride)
        #expect(WorldLocationSource.walkEnd(driving: false, cycling: false) == nil)
        let start = Date()
        let kept = (0..<5).map { WorldWalkRecorder.Kept(at: start.addingTimeInterval(Double($0) * 10), movingSeconds: 0,
                                                         movingMetres: 0) }
        #expect(WorldWalkRecorder.cut(kept, notAfter: start.addingTimeInterval(25)).count == 3)
        #expect(WorldWalkRecorder.cut(kept, notAfter: nil).count == 5)
        #expect(WorldWalkRecorder.cut(kept, notAfter: start.addingTimeInterval(-1)).isEmpty)
    }

    // MARK: Gap 2: a walk Fernlet closed on

    /// The walk so far is sealed about once a minute; when Fernlet closes on it (the recorder's memory is gone), the
    /// next front edge logs it ending at its last saved reading, with the "saved" note, and removes the file.
    @Test func aWalkFernletClosedOnIsLoggedAtTheNextLaunch() throws {
        let store = Self.allowedStore()
        let defaults = try Self.defaults()
        let start = Date()
        store.startWorldWalk(at: start, decidesByPace: true)
        for step in 0...10 {
            store.worldLocation.deliver(Self.fix(Double(step) * 14, Double(step) * 10, from: start, speed: 1.4))
        }
        #expect(store.worldWalk.checkpointedAt == start.addingTimeInterval(60), "sealed at the first reading, then a minute on")
        // Fernlet is closed: nothing in memory survives.
        store.worldWalk.cancel()
        store.worldLocation.stopWalk()

        store.restoreWorldWalkCheckpoint(defaults: defaults)
        let note = try #require(store.worldWalkEndedBySelf)
        #expect(note.wasSaved && note.isKept && note.kind == .walk)
        #expect(WorldWalkCopy.logged(note).hasPrefix("Your walk was saved when Fernlet closed"))
        let workout = try #require(Self.workouts(store, on: start).first(where: { $0.id == note.id }))
        #expect(abs(workout.completedAt.timeIntervalSince(start) - 60) < 1, "ends at the last saved reading")
        #expect(abs((workout.distanceMiles ?? 0) * 1_609.344 - 84) < 2)
        #expect(try store.worldMapVault.read(FernletStore.walkCheckpointFile) == nil, "the file goes once logged")

        store.worldWalkEndedBySelf = nil
        store.restoreWorldWalkCheckpoint(defaults: defaults)
        #expect(store.worldWalkEndedBySelf == nil, "logged once")
    }

    /// Ending a walk by hand removes its checkpoint; a decoy seals nothing; and a walk still recording never logs its
    /// own checkpoint.
    @Test func checkpointsFollowTheWalkAndNeverADecoy() throws {
        let store = Self.allowedStore()
        let start = Date()
        store.startWorldWalk(at: start)
        for step in 0...3 {
            store.worldLocation.deliver(Self.fix(Double(step) * 14, Double(step) * 10, from: start, speed: 1.4))
        }
        #expect(try store.worldMapVault.read(FernletStore.walkCheckpointFile) != nil)
        store.restoreWorldWalkCheckpoint()
        #expect(store.worldWalkEndedBySelf == nil && store.worldWalk.isRecording, "the file is the walk under way")
        _ = store.endWorldWalk(at: start.addingTimeInterval(60))
        #expect(try store.worldMapVault.read(FernletStore.walkCheckpointFile) == nil)

        store.duressSessionActive = true
        store.startWorldWalk(at: start.addingTimeInterval(120))
        for step in 0...3 {
            store.worldLocation.deliver(Self.fix(Double(step) * 14, 120 + Double(step) * 10, from: start, speed: 1.4))
        }
        #expect(store.worldWalk.points.count == 4)
        #expect(try store.worldMapVault.read(FernletStore.walkCheckpointFile) == nil, "a decoy's walk is never sealed")
        let decoyWalk = store.endWorldWalk(at: start.addingTimeInterval(180))
        #expect(decoyWalk?.isKept == false)

        let recorder = WorldWalkRecorder()
        recorder.start(at: start, kind: .run)
        recorder.record(Self.fix(0, 0, from: start))
        recorder.record(Self.fix(20, 10, from: start))
        let checkpoint = try #require(recorder.checkpoint())
        let encoded = try PropertyListEncoder().encode(checkpoint)
        let decoded = try PropertyListDecoder().decode(WorldWalkRecorder.Checkpoint.self, from: encoded)
        let walk = try #require(WorldWalkRecorder.walk(from: decoded))
        #expect(walk.kind == .run && walk.points.count == 2 && walk.ended == start.addingTimeInterval(10))
    }

    // MARK: Gap 5: the drive's end looks round the reading that ended it

    /// A drive that ends parked on the first reading after the phone came back out (iOS paused the updates while it
    /// was put away) looks for a hotel round that reading, not round the last one in the car.
    @Test func aDriveEndLooksRoundTheReadingThatEndedIt() async {
        let source = WorldLocationSource()
        let finder = WalkEndsFinder()
        source.hotelOffers.finder = finder
        source.hotelOffers.mayLook = { _ in true }
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        source.hintDrive(true, now: start)
        for step in 0...2 {
            source.deliver(Self.fix(Double(step) * 60, Double(step) * 5, from: start, speed: 12, accuracy: 8))
        }
        #expect(source.rides.isDriving)
        let lastInCar = Self.park.offset(east: 120, north: 0)
        let arrived = lastInCar.offset(east: 100, north: 0)
        source.deliver(WorldFix(point: arrived, accuracy: 8, at: start.addingTimeInterval(10 + 10 * 60), isPrecise: true,
                                speed: 0))
        #expect(!source.rides.isDriving && source.rides.lastDriveEnd == .parked)
        await source.hotelOffers.lookup?.value
        #expect(finder.asked.count == 1)
        #expect(finder.asked.first.map { $0.distance(to: arrived) < 1 } == true, "round the new reading")
        #expect(source.latest?.point == arrived)
    }

    // MARK: Gaps 6 and 7

    /// A trip on always offers End trip, whatever "Airports and flights" says (a flight the gate found starts one with
    /// the switch off); a decoy offers no trip row.
    @Test func aTripOnAlwaysOffersEndTrip() {
        let store = makeTestStore()
        #expect(store.worldLocation.flights.startTrip(to: nil, at: Date()))
        #expect(store.worldQuickStartTripOption == .endTrip(city: nil))
        store.duressSessionActive = true
        #expect(store.worldQuickStartTripOption == nil)
    }

    /// "Log my bike rides" turns off, forgetting its checkpoint, once Motion & Fitness is no longer allowed; allowed,
    /// it stays on; a decoy never touches it.
    @Test func theBikeSwitchFollowsMotion() throws {
        let store = makeTestStore()
        let defaults = try Self.defaults()
        let motion = WalkEndsMotion()
        store.worldLocation.rides.replaceMotion(with: motion)
        WorldMapPreferences.setLogsBikeRides(true, in: defaults)
        WorldMapPreferences.setBikeRidesCheckedThrough(Date(), in: defaults)
        #expect(!store.followWorldMotionPermission(defaults: defaults))
        #expect(WorldMapPreferences.logsBikeRides(in: defaults))

        motion.permission = .denied
        store.duressSessionActive = true
        #expect(!store.followWorldMotionPermission(defaults: defaults), "a decoy leaves the real person's switch")
        store.duressSessionActive = false
        #expect(store.followWorldMotionPermission(defaults: defaults))
        #expect(!WorldMapPreferences.logsBikeRides(in: defaults))
        #expect(WorldMapPreferences.bikeRidesCheckedThrough(in: defaults) == nil)
        #expect(!store.followWorldMotionPermission(defaults: defaults), "already off")
    }
}

/// Motion & Fitness as these tests set it: an answer, and no activity.
@MainActor
private final class WalkEndsMotion: WorldMotionReading {
    var permission: WorldMotionPermission = .allowed

    func requestAccess() async -> Bool { permission == .allowed }

    func samples(from start: Date, to end: Date) async -> [WorldMotionSample] { [] }
}

/// Apple Maps as these tests set it: answers nothing, and keeps each point it was asked round.
@MainActor
private final class WalkEndsFinder: WorldNearbyFinding {
    private(set) var asked: [GeoPoint] = []

    func places(around point: GeoPoint, radius: Double, categories: [WorldNearbyCategory]) async -> [WorldNearbyPlace]? {
        asked.append(point)
        return []
    }
}
