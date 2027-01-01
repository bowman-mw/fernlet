import CoreLocation
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// A spot, a start and the readings these suites walk along (watch plan step 6).
private enum GuidedOutdoorGround {
    static let park = GeoPoint(45.5205, -122.6255)
    static let start = Date(timeIntervalSince1970: 2_000_000_000)

    /// A precise reading `east` metres along at `second` after `start`.
    static func fix(_ east: Double, _ second: Double, from start: Date = start, speed: Double? = nil,
                    altitude: Double? = nil, verticalAccuracy: Double? = nil) -> WorldFix {
        WorldFix(point: park.offset(east: east, north: 0), accuracy: 5, at: start.addingTimeInterval(second),
                 isPrecise: true, speed: speed, altitude: altitude, verticalAccuracy: verticalAccuracy)
    }

    /// A line through `steps`, each metres east and north of the park.
    static func line(_ steps: [(east: Double, north: Double)]) -> [RoutePoint] {
        steps.map { RoutePoint(park.offset(east: $0.east, north: $0.north)) }
    }
}

/// Who holds the one background claim: the map's walk and a guided run each give back only their own.
@MainActor
struct WorldWalkHolderTests {
    private typealias Ground = GuidedOutdoorGround

    /// A source allowed While Using, precise, with background mapping off.
    private static func source(_ manager: CLLocationManager = CLLocationManager()) -> WorldLocationSource {
        let source = WorldLocationSource(manager: manager, backgroundMapping: { false })
        source.apply(status: .authorizedWhenInUse, accuracy: .fullAccuracy, observed: false)
        return source
    }

    @Test func theHoldersAreFrozenTokens() {
        #expect(WorldWalkHolder.allCases.map(\.rawValue) == ["world", "guided"])
    }

    /// A guided claim records without being the person's map walk, in whichever order the two end.
    @Test func eachHolderGivesBackOnlyItsOwnClaim() {
        for (first, second) in [(WorldWalkHolder.world, WorldWalkHolder.guided), (.guided, .world)] {
            let source = Self.source()
            source.startWalk(for: .guided)
            #expect(source.isRecordingWalk && !source.isWalking, "a guided run is never the map's walk")
            source.startWalk()
            #expect(source.isWalking && source.walkHolders == [.world, .guided])
            source.stopWalk(for: first)
            #expect(source.walkHolders == [second] && source.isRecordingWalk)
            source.stopWalk(for: first)
            #expect(source.walkHolders == [second], "a claim given back twice takes nobody else's")
            source.stopWalk(for: second)
            #expect(!source.isRecordingWalk && !source.isWalking && !source.isFollowingMap)
        }
    }

    /// The background request lasts until the last claim goes, and the app going to the background never stops it.
    @Test func theBackgroundRequestEndsWithTheLastClaim() {
        guard WorldLocationSource.declaresBackgroundLocation else { return }
        let manager = CLLocationManager()
        let source = Self.source(manager)
        source.startWalk()
        source.startWalk(for: .guided)
        source.stopWalk()
        source.stopForeground()
        #expect(manager.allowsBackgroundLocationUpdates && !manager.pausesLocationUpdatesAutomatically)
        source.stopWalk(for: .guided)
        #expect(!manager.allowsBackgroundLocationUpdates)
    }

    /// Readings come at the full pace for a guided run with the map behind another page, and aren't the map's own.
    @Test func aGuidedRunKeepsTheFullPaceOffTheMap() {
        let manager = CLLocationManager()
        let source = Self.source(manager)
        source.startForeground()
        source.setMapOnScreen(false)
        #expect(source.isFollowingMap && manager.distanceFilter == WorldLocationSource.offMapPace.distanceFilter)
        source.startWalk(for: .guided)
        #expect(!source.isFollowingMap && manager.distanceFilter == WorldLocationSource.fullPace.distanceFilter)
        #expect(manager.desiredAccuracy == WorldLocationSource.fullPace.accuracy)
        source.stopWalk(for: .guided)
        #expect(manager.desiredAccuracy == WorldLocationSource.offMapPace.accuracy)
    }

    /// A drive found and half an hour of standing still end the map's walk, never a guided claim; its readings go on.
    @Test func onlyTheMapsWalkEndsByItself() {
        let source = Self.source()
        var ended: [WorldWalkEnd] = [], readings = 0
        source.onWalkEnded = { end, _ in ended.append(end) }
        source.walkIsStill = { _ in true }
        source.onFix = { _ in readings += 1 }
        source.startWalk(for: .guided)
        #expect(!source.walkWatch(at: Ground.start) && source.walkHolders == [.guided], "stillness ends no guided claim")

        source.startWalk()
        source.hintDrive(true, now: Ground.start)
        for step in 0...8 {
            source.deliver(Ground.fix(Double(step) * 60, Double(step) * 5, speed: 12))
        }
        #expect(source.rides.isDriving && ended == [.drive], "the drive ended the map's walk")
        #expect(source.walkHolders == [.guided] && readings == 9)
        source.stopWalk(for: .guided)
    }

    /// While a guided run records, a drive found starts no trace even with Always and background mapping on.
    @Test func noTraceStartsDuringAGuidedRun() {
        let source = WorldLocationSource(backgroundMapping: { true })
        source.answer(status: .authorizedAlways, accuracy: .fullAccuracy)
        source.startWalk(for: .guided)
        source.hintDrive(true, now: Ground.start)
        for step in 0...8 {
            source.deliver(Ground.fix(Double(step) * 60, Double(step) * 5, speed: 12))
        }
        #expect(source.rides.isDriving && source.trace == nil && !source.isListening)
        source.stopWalk(for: .guided)
        source.setLowPowerAlways(false)
    }

    /// Location withdrawn in iOS's Settings ends both claims, and each side hears once.
    @Test func aWithdrawnPermissionEndsBothClaims() {
        let source = Self.source()
        var ended: [WorldWalkEnd] = [], lost = 0
        source.onWalkEnded = { end, _ in ended.append(end) }
        source.onGuidedLocationLost = { [weak source] in
            lost += 1
            #expect(source?.walkHolders.isEmpty == true, "told after the claim is given back")
        }
        source.startWalk()
        source.startWalk(for: .guided)
        source.apply(status: .denied, accuracy: .fullAccuracy)
        #expect(ended == [.locationOff] && lost == 1 && !source.isRecordingWalk)
        source.startWalk(for: .guided)
        #expect(!source.isRecordingWalk, "no claim without permission")
        source.apply(status: .denied, accuracy: .fullAccuracy)
        #expect(lost == 1, "told once")
    }

    /// A guided run picked up again at a relaunch, before CoreLocation's first answer: its claim waits for the answer.
    @Test func aGuidedClaimWaitsForTheFirstAnswer() {
        let source = WorldLocationSource(backgroundMapping: { false })
        source.startWalk(for: .guided)
        #expect(!source.isRecordingWalk)
        source.answer(status: .authorizedWhenInUse, accuracy: .fullAccuracy)
        #expect(source.walkHolders == [.guided])
        source.stopWalk(for: .guided)

        let givenBack = WorldLocationSource(backgroundMapping: { false })
        givenBack.startWalk(for: .guided)
        givenBack.stopWalk(for: .guided)
        givenBack.answer(status: .authorizedWhenInUse, accuracy: .fullAccuracy)
        #expect(!givenBack.isRecordingWalk, "given back before the answer came")
    }
}

/// The recorder's own speed cap, heights and picking up from a checkpoint; a recording that asks for none keeps none (a
/// map walk asks for heights since 2026-12-30, `WorldWalkClimbTests`).
@MainActor
struct GuidedOutdoorRecorderTests {
    private typealias Ground = GuidedOutdoorGround

    /// A ride's cap lets bike speeds join its line; past it, and at a map walk's cap, they don't. Nonsense is a walk's cap.
    @Test func theSpeedCapIsTheRecordings() {
        for (cap, kept) in [(22.0, 4), (WorldWalkRecorder.maxSpeed, 1), (.nan, 1), (-3, 1)] {
            let recorder = WorldWalkRecorder()
            recorder.start(at: Ground.start, speedCap: cap)
            for step in 0...3 { recorder.record(Ground.fix(Double(step) * 100, Double(step) * 10, speed: step == 0 ? 1 : 10)) }
            recorder.record(Ground.fix(1_300, 40, speed: 30))
            recorder.record(Ground.fix(1_300, 40))
            #expect(recorder.points.count == kept, "cap \(cap)")
            #expect(recorder.isRecordingRide == (cap == 22))
            recorder.cancel()
            #expect(!recorder.isRecordingRide && recorder.speedCap == WorldWalkRecorder.maxSpeed)
        }
    }

    /// After a pause the step from the last kept point isn't judged by its speed: the person may have been driven meanwhile.
    @Test func aStepAcrossABreakIsTakenWhateverItsSpeed() {
        let recorder = WorldWalkRecorder()
        recorder.start(at: Ground.start)
        recorder.record(Ground.fix(0, 0))
        recorder.record(Ground.fix(5_000, 60))
        #expect(recorder.points.count == 1, "too fast without a break")
        recorder.record(Ground.fix(5_000, 60), afterBreak: true)
        recorder.record(Ground.fix(5_020, 70))
        #expect(recorder.points.count == 3)
        #expect(abs(recorder.movingMetres - 20) < 1, "the step across the break adds nothing")
    }

    /// Heights are kept only when asked for, and only good ones; the point itself always joins.
    @Test func heightsAreKeptOnlyWhenAskedAndGood() {
        let fixes = [Ground.fix(0, 0, altitude: 50, verticalAccuracy: 4), Ground.fix(20, 10, altitude: 52, verticalAccuracy: 15),
                     Ground.fix(40, 20, altitude: 90, verticalAccuracy: 16), Ground.fix(60, 30, altitude: 90),
                     Ground.fix(80, 40), Ground.fix(100, 50, altitude: .nan, verticalAccuracy: 4)]
        let guided = WorldWalkRecorder(), walk = WorldWalkRecorder()
        guided.start(at: Ground.start, keepsHeight: true)
        walk.start(at: Ground.start)
        for fix in fixes {
            guided.record(fix)
            walk.record(fix)
        }
        #expect(guided.points.map(\.altitude) == [50, 52, nil, nil, nil, nil])
        #expect(walk.points.count == 6 && walk.points.allSatisfy { $0.altitude == nil }, "a recording that asked for none keeps none")
        #expect(guided.kept.count == 6 && guided.kept.last?.at == Ground.start.addingTimeInterval(50))
    }

    /// The checkpoint of a recording that keeps no heights (a map walk's before 2026-12-30) holds none of the new keys,
    /// and one from before them still reads as the walk it was.
    @Test func aMapWalksCheckpointIsUnchanged() throws {
        let walk = WorldWalkRecorder()
        walk.start(at: Ground.start)
        walk.record(Ground.fix(0, 0, altitude: 50, verticalAccuracy: 4))
        walk.record(Ground.fix(20, 10, altitude: 50, verticalAccuracy: 4))
        let checkpoint = try #require(walk.checkpoint())
        let data = try PropertyListEncoder().encode(checkpoint)
        let keys = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]).keys
        #expect(Set(keys) == ["started", "kind", "decidesByPace", "points", "kept"])
        let read = try PropertyListDecoder().decode(WorldWalkRecorder.Checkpoint.self, from: data)
        #expect(read == checkpoint && WorldWalkRecorder.walk(from: read)?.points.count == 2)
    }

    /// A guided run goes on from its sealed checkpoint with its start, line, heights (a missing one too), pace and
    /// settings, and the next reading adds to it.
    @Test func aRunGoesOnFromItsCheckpoint() throws {
        let before = WorldWalkRecorder()
        before.start(at: Ground.start, kind: .run, speedCap: 22, keepsHeight: true)
        before.record(Ground.fix(0, 0, altitude: 50, verticalAccuracy: 4))
        before.record(Ground.fix(30, 10))
        before.record(Ground.fix(60, 20, altitude: 54, verticalAccuracy: 4))
        let data = try PropertyListEncoder().encode(try #require(before.checkpoint()))
        let checkpoint = try PropertyListDecoder().decode(WorldWalkRecorder.Checkpoint.self, from: data)

        let after = WorldWalkRecorder()
        #expect(after.resume(from: checkpoint))
        #expect(after.started == Ground.start && after.kind == .run && after.speedCap == 22 && after.keepsHeight)
        #expect(after.points == before.points && after.kept == before.kept)
        #expect(after.points.map(\.altitude) == [50, nil, 54])
        #expect(after.movingSeconds == before.movingSeconds && after.movingMetres == before.movingMetres)
        after.record(Ground.fix(260, 35, speed: 15))
        #expect(after.points.count == 4, "a ride's speed still joins")
        #expect(!after.resume(from: checkpoint), "never over a recording under way")
        #expect(WorldWalkRecorder.walk(from: checkpoint)?.points.map(\.altitude) == [50, nil, 54])
    }

    /// A checkpoint too short to log, or whose parts disagree, resumes nothing and leaves the recorder free.
    @Test func aBrokenCheckpointResumesNothing() {
        let kept = (0..<3).map { WorldWalkRecorder.Kept(at: Ground.start.addingTimeInterval(Double($0)), movingSeconds: 0,
                                                         movingMetres: 0) }
        let points = (0..<3).map { Ground.park.offset(east: Double($0) * 10, north: 0) }
        func checkpoint(_ points: [GeoPoint], _ kept: [WorldWalkRecorder.Kept], _ altitudes: [Double?]? = nil) -> WorldWalkRecorder.Checkpoint {
            WorldWalkRecorder.Checkpoint(started: Ground.start, kind: "run", decidesByPace: false, points: points, kept: kept,
                                         altitudes: altitudes)
        }
        let broken = [checkpoint([points[0]], [kept[0]]), checkpoint(points, Array(kept.prefix(2))),
                      checkpoint(points, kept, [1, 2]), checkpoint([points[0], GeoPoint(95, 0)], Array(kept.prefix(2)))]
        let recorder = WorldWalkRecorder()
        for saved in broken {
            #expect(!recorder.resume(from: saved) && !recorder.isRecording)
            #expect(WorldWalkRecorder.walk(from: saved) == nil)
        }
        #expect(recorder.resume(from: checkpoint(points, kept)))
    }
}

/// One outing is one workout: the map's walk and the automatic bike ride step aside for a guided run outdoors.
@MainActor
struct GuidedOutdoorOneWorkoutTests {
    private typealias Ground = GuidedOutdoorGround

    /// A store, and defaults with "Log my bike rides" on and checked through two days ago.
    private static func store(now: Date) throws -> (FernletStore, UserDefaults) {
        let defaults = try #require(UserDefaults(suiteName: "GuidedOutdoorOneWorkoutTests.\(UUID().uuidString)"))
        WorldMapPreferences.setLogsBikeRides(true, in: defaults)
        WorldMapPreferences.setBikeRidesCheckedThrough(now.addingTimeInterval(-48 * 3_600), in: defaults)
        return (makeTestStore(), defaults)
    }

    /// A 20-minute bike ride that ended `minutesAgo`.
    private static func ride(endedMinutesAgo minutesAgo: Double, now: Date) -> WorldBikeRide {
        let ended = now.addingTimeInterval(-minutesAgo * 60)
        return WorldBikeRide(started: ended.addingTimeInterval(-20 * 60), ended: ended, metres: 6_000)
    }

    /// A 20-minute cycling workout that ended `minutesAgo`.
    private static func cycling(endedMinutesAgo minutesAgo: Double, now: Date, miles: Double? = 4, guided: Bool? = true,
                                pauses: [WorkoutPause]? = nil) -> Workout {
        let ended = now.addingTimeInterval(-minutesAgo * 60)
        return Workout(name: "Cycling", type: .cardio, mode: .activity, activityType: .cycling, exercises: "", rpe: nil,
                       notes: "", duration: 20, distanceMiles: miles, loggedFromGuidedSession: guided, intensity: .moderate,
                       completedAt: ended, loggedAt: ended, pauses: pauses)
    }

    /// No map walk starts while a guided run records, not even its claim; once it is over, one does.
    @Test func noMapWalkStartsDuringAGuidedRun() {
        let store = makeTestStore()
        store.worldLocation.apply(status: .authorizedWhenInUse, accuracy: .fullAccuracy, observed: false)
        store.guidedOutdoorRecorder.start(at: Ground.start)
        store.startWorldWalk(at: Ground.start)
        #expect(!store.worldWalk.isRecording && !store.worldLocation.isWalking)
        store.guidedOutdoorRecorder.cancel()
        store.startWorldWalk(at: Ground.start)
        #expect(store.worldWalk.isRecording && store.worldLocation.isWalking)
        store.worldWalk.cancel()
        store.worldLocation.stopWalk()
    }

    /// A detected ride that overlaps the guided ride recording now is not logged, and its checkpoint moves on; one that
    /// ended before it, or beside a guided run on foot, is logged.
    @Test func aRideDuringAGuidedRideLogsNothing() throws {
        let now = Date()
        let (store, defaults) = try Self.store(now: now)
        let ride = Self.ride(endedMinutesAgo: 5, now: now)
        store.guidedOutdoorRecorder.start(at: ride.started.addingTimeInterval(60), speedCap: 22)
        #expect(store.logWorldBikeRide(ride, defaults: defaults) == nil)
        #expect(WorldMapPreferences.bikeRidesCheckedThrough(in: defaults) == ride.ended, "never looked at again")
        #expect(store.worldLocation.rides.loggedRide == nil)
        store.guidedOutdoorRecorder.cancel()
        #expect(store.logWorldBikeRide(ride, defaults: defaults) == nil, "already checked")

        let (other, otherDefaults) = try Self.store(now: now)
        other.guidedOutdoorRecorder.start(at: ride.ended, speedCap: 22)
        #expect(!other.overlapsGuidedOutdoorRide(ride), "it ended before the guided ride began")
        other.guidedOutdoorRecorder.cancel()
        other.guidedOutdoorRecorder.start(at: ride.started)
        #expect(other.logWorldBikeRide(ride, defaults: otherDefaults) != nil, "a run on foot covers no bike ride")
        other.guidedOutdoorRecorder.cancel()
    }

    /// A detected ride that overlaps a logged guided ride is not logged; a ride apart from it, a hand-logged ride and a
    /// guided ride with no distance hold nothing back.
    @Test func aRideOverALoggedGuidedRideLogsNothing() throws {
        let now = Date()
        let rows: [(workout: Workout, covers: Bool)] = [
            (Self.cycling(endedMinutesAgo: 4, now: now), true),
            (Self.cycling(endedMinutesAgo: 60, now: now), false),
            (Self.cycling(endedMinutesAgo: 4, now: now, guided: nil), false),
            (Self.cycling(endedMinutesAgo: 4, now: now, miles: nil), false)
        ]
        for (index, row) in rows.enumerated() {
            let (store, defaults) = try Self.store(now: now)
            let ride = Self.ride(endedMinutesAgo: 5, now: now)
            store.addWorkout(row.workout, date: FernletDate.dayKey(for: row.workout.completedAt))
            #expect((store.logWorldBikeRide(ride, defaults: defaults) == nil) == row.covers, "row \(index)")
            #expect(WorldMapPreferences.bikeRidesCheckedThrough(in: defaults) == ride.ended)
        }
    }

    /// The logged minutes leave pauses out, so the guided ride's start is worked back through them.
    @Test func aPausedGuidedRideCoversItsWholeTime() throws {
        let now = Date()
        let (store, defaults) = try Self.store(now: now)
        let ended = now.addingTimeInterval(-4 * 60)
        // Ten minutes ridden, forty paused, ten ridden: the detected ride ended in the first ten.
        let pause = WorkoutPause(startedAt: ended.addingTimeInterval(-50 * 60), seconds: 40 * 60)
        let workout = Self.cycling(endedMinutesAgo: 4, now: now, pauses: [pause])
        store.addWorkout(workout, date: FernletDate.dayKey(for: workout.completedAt))
        let ride = Self.ride(endedMinutesAgo: 56, now: now)
        #expect(store.overlapsGuidedOutdoorRide(ride))
        #expect(store.logWorldBikeRide(ride, defaults: defaults) == nil)
    }
}

/// What a line says about itself: its climb, the view that shows it, and its shape.
struct GuidedOutdoorLineTests {
    private typealias Ground = GuidedOutdoorGround

    /// A hill counts nearly whole up and down; wavering under 3 m counts nothing.
    @Test func climbCountsHillsNotWaver() throws {
        let up = (0...50).map { 100 + Double($0) }
        let hill = try #require(RouteClimb.measure((up + up.reversed()).map(Optional.some)))
        #expect(abs(hill.up - 50) < 3 && abs(hill.down - 50) < 3, "\(hill)")
        let flat = try #require(RouteClimb.measure((0..<200).map { 100 + ($0.isMultiple(of: 2) ? 1.4 : -1.4) }))
        #expect(flat.up == 0 && flat.down == 0)
        let drop = try #require(RouteClimb.measure((0...30).map { 80 - Double($0) }))
        #expect(drop.up == 0 && drop.down > 26)
    }

    /// Fewer than half of the points with a height, or fewer than two heights, is no climb at all.
    @Test func climbNeedsHalfTheHeights() {
        #expect(RouteClimb.measure([]) == nil && RouteClimb.measure([5]) == nil)
        #expect(RouteClimb.measure([1, 2, nil, nil, nil]) == nil)
        #expect(RouteClimb.measure([1, 2, nil, nil]) != nil)
        #expect(RouteClimb.measure([1, .nan, nil]) == nil)
    }

    /// A seeded line of heights for the tally's checks: flat, wavering, hills, steps or noise by `seed`, with gaps (many
    /// in every fifth line) and now and then a height that isn't a number.
    private static func heights(seed: Int) -> [Double?] {
        var state = UInt64(seed) &* 0x9E37_79B9_7F4A_7C15
        func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(1 << 53)
        }
        var height = 100.0
        return (0..<Int(next() * 300)).map { index -> Double? in
            switch seed % 5 {
            case 0: height += (next() - 0.5) * 2
            case 1: height += sin(Double(index) / 9) * 2 + (next() - 0.5) * 3
            case 2: break
            case 3: height += (next() - 0.5) * 20
            default: height += next() < 0.5 ? 1 : -0.7
            }
            if next() < (seed % 5 == 3 ? 0.55 : 0.1) { return nil }
            return next() < 0.01 ? .nan : height
        }
    }

    /// Fed one height at a time over 400 seeded lines, the tally's total is `measure`'s at every prefix (nil together),
    /// and its settled climb and descent never go down and never pass the total.
    @Test func theTallyAgreesWithMeasureAndItsSettledPartOnlyGrows() {
        var compared = 0, settledSeen = 0
        for seed in 1...400 {
            let line = Self.heights(seed: seed)
            var tally = RouteClimb.Tally()
            var last = (up: 0.0, down: 0.0)
            for (index, height) in line.enumerated() {
                tally.add(height)
                let whole = RouteClimb.measure(Array(line[...index]))
                let total = tally.total
                #expect((whole == nil) == (total == nil) && (total == nil) == (tally.settled == nil), "seed \(seed) at \(index)")
                guard let whole, let total, let settled = tally.settled else { continue }
                compared += 1
                #expect(abs(whole.up - total.up) <= 1e-9 && abs(whole.down - total.down) <= 1e-9, "seed \(seed) at \(index)")
                #expect(settled.up >= last.up && settled.down >= last.down, "seed \(seed) at \(index)")
                #expect(settled.up <= total.up && settled.down <= total.down, "seed \(seed) at \(index)")
                if settled.up > 0 { settledSeen += 1 }
                last = settled
            }
            #expect(tally.count == line.count)
        }
        #expect(compared > 20_000 && settledSeen > 5_000, "\(compared), \(settledSeen)")
    }

    /// The tally says nothing under `measure`'s own rule (no heights, one, or fewer than half), and counts a hill whole
    /// once the line has gone two heights past it.
    @Test func theTallyKeepsTheHalfHeightsRule() throws {
        var tally = RouteClimb.Tally()
        #expect(tally.settled == nil && tally.total == nil && tally.count == 0)
        tally.add(5)
        #expect(tally.settled == nil && tally.total == nil, "one height")
        tally.add(9)
        #expect(tally.settled?.up == 0 && tally.total?.up == RouteClimb.measure([5, 9])?.up)
        for _ in 0..<3 { tally.add(nil) }
        #expect(tally.settled == nil && tally.total == nil && tally.count == 5 && tally.known == 2, "two of five")
        tally.add(.nan)
        tally.add(12)
        tally.add(14)
        #expect(tally.known == 4 && tally.count == 8 && tally.total != nil, "half again")

        var hill = RouteClimb.Tally()
        for step in 0...50 { hill.add(100 + Double(step)) }
        let rising = try #require(hill.settled)
        #expect(rising.up > 44 && rising.up < 50 && rising.down == 0, "the rise under way counts as far as it is settled")
        for step in 0...50 { hill.add(150 - Double(step)) }
        let settled = try #require(hill.settled), total = try #require(hill.total)
        #expect(abs(total.up - 50) < 3 && settled.up == total.up && settled.down <= total.down && settled.down > 40)
    }

    /// The whole line is in view with a margin, in the picture's shape, and a short line still shows about 200 m.
    @Test func theFrameHoldsTheWholeLine() throws {
        let line = Ground.line([(0, 0), (900, 300), (1_500, -200)])
        for aspect in [0.5, 1, 2.4] {
            let view = try #require(RouteFrame.viewport(around: line, aspect: aspect))
            #expect(abs(view.width / view.height - aspect) < 1e-6)
            for point in line {
                let unit = WebMercator.unit(point.point)
                #expect(unit.x > view.minX && unit.x < view.minX + view.width)
                #expect(unit.y > view.minY && unit.y < view.minY + view.height)
            }
        }
        let short = try #require(RouteFrame.viewport(around: Ground.line([(0, 0), (10, 0)]), aspect: 2))
        let metres = short.height / WebMercator.unitsPerMetre(at: Ground.park.latitude)
        #expect(abs(metres - RouteFrame.minimumSpan) < 1, "\(metres)")
    }

    @Test func noFrameForALineThatCannotBeFramed() {
        let line = Ground.line([(0, 0), (900, 300)])
        #expect(RouteFrame.viewport(around: [], aspect: 1) == nil)
        #expect(RouteFrame.viewport(around: line, aspect: 0) == nil && RouteFrame.viewport(around: line, aspect: .nan) == nil)
        #expect(RouteFrame.viewport(around: line + [RoutePoint(GeoPoint(.nan, 0))], aspect: 1) == nil)
        let fiji = [RoutePoint(GeoPoint(-17, 179.99)), RoutePoint(GeoPoint(-17, -179.99))]
        #expect(RouteFrame.viewport(around: fiji, aspect: 1) == nil && RouteShape.describe(fiji) == nil)
    }

    /// A loop ends within 50 m of its start, or 5 % of a long line; anything else is one way, with how far it ended.
    @Test func aLineIsALoopOrOneWay() throws {
        let block = Ground.line([(0, 0), (0, 300), (300, 300), (300, 0), (30, 0)])
        #expect(RouteShape.describe(block) == RouteShape(form: .loop, firstHeading: .n))
        let long = Ground.line([(0, 0), (2_000, 0), (2_000, 100), (150, 100)])
        #expect(RouteShape.describe(long)?.form == .loop, "180 m apart on 3.95 km")
        let away = try #require(RouteShape.describe(Ground.line([(0, 0), (-400, 0)])))
        guard case .oneWay(let distance) = away.form else {
            Issue.record("a straight line is one way")
            return
        }
        #expect(abs(distance - 400) < 1 && away.firstHeading == .w)
    }

    /// Every one of the eight directions is read off the line's first stretch, whatever it does later.
    @Test func theFirstHeadingIsTheFirstStretchs() {
        let ways: [(CompassPoint, Double, Double)] = [(.n, 0, 1), (.ne, 1, 1), (.e, 1, 0), (.se, 1, -1), (.s, 0, -1),
                                                      (.sw, -1, -1), (.w, -1, 0), (.nw, -1, 1)]
        for (compass, east, north) in ways {
            let line = Ground.line([(0, 0), (east * 100, north * 100), (700, 700)])
            #expect(RouteShape.describe(line)?.firstHeading == compass)
        }
        #expect(RouteShape.describe(Ground.line([(0, 0), (40, 0)])) == nil, "too short to say")
        #expect(RouteShape.describe([]) == nil)
        let circling = Ground.line([(0, 0), (25, 0), (0, 0), (0, 300)])
        #expect(RouteShape.describe(circling)?.firstHeading == nil, "its first stretch came straight back")
    }
}
