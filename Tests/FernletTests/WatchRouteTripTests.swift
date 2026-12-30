import FernletDomainModel
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// A run outdoors on the Apple Watch, after the finish (watch plan step 10, 2026-12-21, shape 5 and 6, picks E, G and H):
/// the run's distance, climb and parts go with the finished run, the line as a file beside it whatever "Save new routes"
/// says, and the iPhone says `saved` only once it has both. Nothing here is proof on a watch.
@MainActor
enum WatchRouteFixture {
    typealias Run = GuidedWorkoutRunState
    static let park = GeoPoint(45.5213, -122.6253)

    /// A line of `steps` readings 20 m and 10 s apart along a part of `run`, each `speed` m/s by its own reading when
    /// given, climbing a metre a reading.
    static func line(for run: Run, steps: Int = 11, speed: (Int) -> Double? = { _ in nil }) throws -> WatchRouteLine {
        var line = try #require(WatchRouteLine(for: run))
        let from = try #require(run.setStartedAt ?? run.startedAt)
        for step in 0..<steps {
            let reading = RouteReading(point: park.offset(east: Double(step) * 20, north: 0), accuracy: 5,
                                       at: from.addingTimeInterval(Double(step) * 10 + 1), isPrecise: true,
                                       speed: speed(step), altitude: 50 + Double(step), verticalAccuracy: 3)
            let kept = line.record(reading, in: run)
            #expect(kept, "reading \(step) was not kept")
        }
        return line
    }

    /// The finished run under way on `carrier` and its line kept with it, as the keeper does at a natural finish. The
    /// states on the way go to `deliver`.
    static func finish(_ carrier: inout WatchRunCarrier, line: WatchRouteLine?,
                       deliver: (WatchRunCarrier.Reply) -> Void = { _ in }) throws -> Run {
        let end = (carrier.run?.startedAt ?? Date()).addingTimeInterval(300)
        for _ in 1...200 {
            guard let moved = carrier.move({ $0.isResting ? $0.skipRest(now: end) : $0.markSetDone(now: end) }) else { break }
            if moved.isDone, let route = line?.finished(in: moved) { carrier.keepRoute(route) }
            deliver(.state(moved))
        }
        let run = try #require(carrier.run)
        #expect(run.isFinishedNaturally)
        return run
    }

    /// The bytes the keeper sends for `reply`: the state, then for a finished run outdoors its line.
    static func messages(for reply: WatchRunCarrier.Reply, from carrier: WatchRunCarrier) throws -> (state: Data?, line: Data?) {
        guard case .state(let run) = reply else { return (nil, nil) }
        let link = try #require(carrier.linkID)
        let state = try WatchLinkFixture.message(WatchLink.Kind.state, carrier.stateBody(for: run), about: run, link: link,
                                                 sender: Run.CarrierToken.watch)
        let line = try carrier.routeBody(for: run).map {
            try WatchLinkFixture.message(WatchLink.Kind.route, $0, about: run, link: link, sender: Run.CarrierToken.watch)
        }
        return (state, line)
    }
}

// MARK: - The watch sends (shape 5, E)

@MainActor
@Suite struct WatchRouteSendingTests {
    private typealias F = WatchLinkFixture
    private typealias R = WatchRouteFixture

    /// A finished outdoor run on a watch, with its line, and the steps it ran.
    private static func finished(savesRoutes: Bool = true) throws -> (watch: WatchRunCarrier, run: F.Run, route: WatchRoute) {
        let (desk, offered) = try WatchOutdoorFixture.watch(outdoor: true, steps: [GuidedOutdoorFixture.part(1_200)])
        var watch = offered
        var context = desk.context
        context.savesToHealth = true
        context.savesNewRoutes = savesRoutes
        _ = watch.receive(try F.message(WatchLink.Kind.context, context, link: desk.linkID), now: F.start)
        let begunStarted = watch.start(now: Date(), outdoor: .run)
        let begun = try #require(begunStarted)
        let line = try R.line(for: begun)
        let run = try R.finish(&watch, line: line)
        return (watch, run, try #require(watch.routes.first))
    }

    /// The finished run's state carries the distance, climb and parts beside the run, and says the line follows; the
    /// run itself never holds them, and an earlier build reads the run alone.
    @Test func theFinishedRunCarriesItsSummaryBesideTheRun() throws {
        let (watch, run, route) = try Self.finished()
        let summary = try #require(route.summary)
        #expect(abs(summary.metres - 200) < 1 && summary.climb != nil)
        let body = watch.stateBody(for: run)
        #expect(body.run == run && body.outdoor == summary && body.line == true)
        let bytes = try JSONEncoder().encode(body)
        #expect(try JSONDecoder().decode(F.Run.self, from: bytes) == run, "an earlier build reads the run alone")
        #expect(try JSONDecoder().decode(WatchStateBody.self, from: bytes) == body)
        let alone = String(decoding: try JSONEncoder().encode(run), as: UTF8.self)
        for word in ["watchOutdoor", "metres", "climb", "latitude", "watchLine"] {
            #expect(!alone.contains(word), "the run itself holds \(word)")
        }
        var plain = try WatchOutdoorFixture.watch(outdoor: true).watch
        let indoorsStarted = plain.start(now: F.start, outdoor: nil)
        let indoors = try #require(indoorsStarted)
        #expect(plain.stateBody(for: indoors) == WatchStateBody(run: indoors) && plain.routeBody(for: indoors) == nil)
    }

    /// The line goes as a file whatever "Save new routes" says (E), with the day and the planned workout.
    @Test func theLineIsSentWhateverSaveNewRoutesSays() throws {
        for saves in [true, false] {
            let (watch, run, route) = try Self.finished(savesRoutes: saves)
            #expect(watch.savesNewRoutes == saves)
            let body = try #require(watch.routeBody(for: run))
            #expect(body.line == route.line && body.dayKey == run.committedDayKey && body.plannedWorkoutID == run.plannedWorkoutID)
        }
    }

    /// A newer plan cancels only an older plan (or an earlier build's untagged file), never a line on its way.
    @Test func planFilesNoLongerCancelRouteFiles() {
        let session = UUID()
        #expect(!WatchFileTag.isReplacedByNewPlan(WatchFileTag.metadata(for: .route(session))))
        #expect(WatchFileTag.isReplacedByNewPlan(WatchFileTag.metadata(for: .plan)))
        #expect(WatchFileTag.isReplacedByNewPlan(nil), "an earlier build sent only plans")
        #expect(WatchFileTag.metadata(for: .result) == nil && WatchFileTag.metadata(for: .live) == nil)
    }

    /// Sent again on reconnect, a line still on its way is not handed over twice; another run's is.
    @Test func aLineOnItsWayIsNotSentTwice() {
        let session = UUID(), other = UUID()
        let outstanding = [WatchFileTag.metadata(for: .plan), WatchFileTag.metadata(for: .route(session)), nil]
        #expect(WatchFileTag.isOnItsWay(session, among: outstanding))
        #expect(!WatchFileTag.isOnItsWay(other, among: outstanding))
        #expect(!WatchFileTag.isOnItsWay(session, among: [WatchFileTag.metadata(for: .plan)]))
    }

    /// A long line is read from a file; no other kind as large is.
    @Test func onlyALineMayBeLargerThanAContext() throws {
        var generator = SystemRandomNumberGenerator()
        let noise = Data((0..<400_000).map { _ in UInt8.random(in: 0...255, using: &generator) })
        let body = WatchRouteBody(dayKey: "2027-01-15", plannedWorkoutID: nil, line: noise, fast: nil)
        let run = F.plan()
        let line = try F.message(WatchLink.Kind.route, body, about: run, link: UUID(), sender: F.Run.CarrierToken.watch)
        #expect(line.count > WatchLink.maxContextBytes && line.count <= WatchLink.maxFileBytes)
        guard case .message(let head, let opened) = WatchLink.read(line) else {
            Issue.record("a long line was not read")
            return
        }
        #expect(head.kind == WatchLink.Kind.route && WatchLink.body(WatchRouteBody.self, of: opened) == body)
        let state = try F.message(WatchLink.Kind.state, body, about: run, link: UUID(), sender: F.Run.CarrierToken.watch)
        guard case .unreadable = WatchLink.read(state) else {
            Issue.record("a state as large as a line was read")
            return
        }
    }

    /// The points of the sent line reached faster than a car are named by their place in the line as the iPhone reads it.
    @Test func theFastPointsAreTheSentLinesOwn() throws {
        let run = GuidedOutdoorFixture.run([GuidedOutdoorFixture.part(1_200)], outdoor: .ride)
        // Straight on, so the codec keeps the two ends and a bend: the fast stretch turns north.
        var line = try #require(WatchRouteLine(for: run))
        let from = try #require(run.setStartedAt ?? run.startedAt)
        for step in 0..<20 {
            let east = Double(min(step, 10)) * 100, north = Double(max(0, step - 10)) * 100
            let reading = RouteReading(point: R.park.offset(east: east, north: north), accuracy: 5,
                                       at: from.addingTimeInterval(Double(step) * 10), isPrecise: true,
                                       speed: step > 10 ? 10 : 5)
            let kept = line.record(reading, in: run)
            #expect(kept)
        }
        let route = try #require(line.finished(in: run))
        let points = try #require(WorldRouteCodec.decode(route.line))
        let fast = try #require(route.fast)
        #expect(!fast.isEmpty && fast.allSatisfy { points.indices.contains($0) })
        for index in fast {
            #expect(points[index].point.distance(to: R.park.offset(east: 1_000, north: 0)) > 50, "a point reached on foot")
        }
        #expect(fast.contains(points.count - 1), "the last point was reached fast")
        #expect(WorldRouteCodec.encode(line.routePoints) == route.line, "one codec, the same bytes")
    }

    /// The codec keeps the same points by place as it writes.
    @Test func theCodecNamesThePointsItKeeps() {
        let points = (0..<50).map { RoutePoint(R.park.offset(east: Double($0) * 10, north: $0 == 25 ? 30 : 0)) }
            + [RoutePoint(GeoPoint(200, 0))]
        let kept = WorldRouteCodec.keptIndices(of: points)
        #expect(kept == [0, 24, 25, 26, 49], "the ends and the bend; the invalid point is dropped")
        #expect(WorldRouteCodec.decode(WorldRouteCodec.encode(points))?.count == kept.count)
    }
}

// MARK: - The iPhone takes it in (shape 6, E, H)

@MainActor
@Suite(.serialized)
struct WatchRouteReceivingTests {
    private typealias R = WatchRouteFixture
    private typealias Run = GuidedWorkoutRunState

    /// A watch whose lines wait until the test hands them over, as a file arrives later than a message.
    final class LineWatch: WatchTransport {
        var onMessage: ((Data) -> Void)?
        var onChange: (() -> Void)?
        var hasCounterpart = true
        var isReachable = true
        var carrier = WatchRunCarrier()
        private(set) var sent: [String] = []
        /// Lines on their way, oldest first.
        var lines: [Data] = []
        func start() {}

        func send(_ data: Data, as delivery: WatchDelivery) -> Bool {
            guard isReachable || delivery != .live else { return false }
            if case .message(let head, _) = WatchLink.read(data) { sent.append(head.kind) }
            for reply in carrier.receive(data, now: Date()) { deliver(reply) }
            return true
        }

        func deliver(_ reply: WatchRunCarrier.Reply) {
            guard let sent = try? R.messages(for: reply, from: carrier) else { return }
            if let line = sent.line { lines.append(line) }
            if let state = sent.state { onMessage?(state) }
        }

        /// Hands the lines on their way over.
        func handOverLines() {
            let waiting = lines
            lines = []
            for line in waiting { onMessage?(line) }
        }

        var savedCount: Int { sent.filter { $0 == WatchLink.Kind.saved }.count }
    }

    private let directory = uniqueAppGroupDirectory()

    /// A store with a 20-minute steady cardio session as today's approved workout, offered to a watch outdoors.
    private func linked() throws -> (store: FernletStore, watch: LineWatch, planned: WorkoutProgram.SessionSuggestion) {
        let store = makeTestStore(appGroupDirectory: directory), watch = LineWatch()
        store.startWatchLink(over: watch)
        let planned = GuidedOutdoorFixture.session([GuidedOutdoorFixture.steady])
        let base = store.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        store.replaceGuidedWorkoutPlan(
            WorkoutProgram.DayPlan(splitName: "Test", dayTitle: "Day", sessions: [planned], droppedSlots: [], locationName: "Test"),
            replacing: Set(base.sessions.map(\.id)))
        store.approveTodaysGuidedPlan()
        #expect(watch.carrier.plan?.sessionID == planned.id)
        return (store, watch, planned)
    }

    /// Starts the watch's plan outdoors and walks it to its end with a 200 m line. The finished run.
    private func runOutdoors(_ watch: LineWatch) throws -> Run {
        let begunStarted = watch.carrier.start(now: Date(), outdoor: .run)
        let begun = try #require(begunStarted)
        #expect(begun.outdoor == .run, "the iPhone did not offer the plan outdoors")
        watch.deliver(.state(begun))
        let line = try R.line(for: begun)
        var replies: [WatchRunCarrier.Reply] = []
        let run = try R.finish(&watch.carrier, line: line) { replies.append($0) }
        // Told once the carrier is done moving, as the keeper sends after it writes its file.
        for reply in replies { watch.deliver(reply) }
        return run
    }

    private static func metres(_ workout: Workout?) -> Double { (workout?.distanceMiles ?? 0) * 1_609.344 }

    /// Logged with the watch's distance and climb, on Where you've been; `saved` waits for the line, then the watch lets
    /// both go, and the line is on Home's map with its workout.
    @Test func aRunOutdoorsOnTheWatchIsLoggedWithItsDistanceAndSavedWithItsLine() throws {
        let (store, watch, planned) = try linked()
        let run = try runOutdoors(watch)
        let logged = try #require(store.day.workouts.first { $0.id == planned.id })
        #expect(abs(Self.metres(logged) - 200) < 1 && logged.elevationGainMeters != nil)
        #expect(logged.activityType == GuidedOutdoorActivity.run.activityType)
        #expect(try store.worldPlaces.store.deviceState().pending.contains { $0.workoutID == planned.id }, "Where you've been")
        #expect(watch.savedCount == 0 && watch.carrier.waiting.count == 1, "saved before the line came")
        let copies = watch.lines.count
        #expect(copies > 0)
        watch.handOverLines()
        // The line goes with every state the watch sends: each copy is answered, as an earlier answer may be lost.
        #expect(watch.savedCount >= 1, "saved once the line came")
        #expect(watch.savedCount == copies, "each copy of the line answered")
        #expect(watch.carrier.waiting.isEmpty, "the watch lets the run go")
        #expect(watch.carrier.routes.isEmpty, "the watch lets the line go")
        #expect(store.hasWorkoutRoute(planned.id) && store.watchLink.desk?.hasLine(run.sessionID) == true)
    }

    /// The watch's own line, heights and all, sees farther from high ground when it reaches the iPhone (heights build plan,
    /// pick 9), and not with the fog's switch for it off.
    @Test func aWatchLineFromHighGroundClearsFarther() throws {
        // 10 m everywhere from 45 to 50 N and 125 to 120 W; the watch's readings are 50 to 60 m up.
        let tiles = [22: WorldLandTestFile.Tile(raw: WorldLandTestFile.level(1))]
        let land = try WorldLandRegion(data: WorldLandTestFile(south: 90, west: -250, tiles: tiles).build())
        let beside = MercatorHexGrid.cell(containing: R.park.offset(east: 100, north: 75))
        for reach in [true, false] {
            try WorldFogReachFeature.$testOverride.withValue(reach) {
                let (store, watch, _) = try linked()
                store.worldFog.load()
                store.worldFog.atlas.mapLand = [land]
                _ = try runOutdoors(watch)
                watch.handOverLines()
                #expect(store.worldFog.visibleCells.contains(MercatorHexGrid.cell(containing: R.park.offset(east: 100, north: 0))))
                #expect(store.worldFog.visibleCells.contains(beside) == reach)
            }
        }
    }

    /// With "Save new routes" off the line still comes (E): the iPhone uncovers the map along it as a walk on the iPhone
    /// would (owner, 2026-12-21), throws it away, keeps the workout's distance and Where you've been entry, and answers
    /// `saved`.
    @Test func withSaveNewRoutesOffTheLineIsThrownAwayAndTheRunSaved() throws {
        let (store, watch, planned) = try linked()
        store.worldFog.load()
        _ = try runOutdoors(watch)
        let defaults = try #require(UserDefaults(suiteName: "WatchRouteReceivingTests.\(UUID().uuidString)"))
        WorldMapPreferences.setSaveNewRoutes(false, in: defaults)
        let line = try #require(watch.lines.first)
        guard case .message(let head, let opened) = WatchLink.read(line),
              let body = WatchLink.body(WatchRouteBody.self, of: opened) else {
            Issue.record("the line could not be read")
            return
        }
        store.takeLineFromWatch(head, body, defaults: defaults)
        #expect(watch.savedCount == 1 && watch.carrier.waiting.isEmpty && watch.carrier.routes.isEmpty)
        #expect(!store.hasWorkoutRoute(planned.id), "a line kept with Save new routes off")
        let along = MercatorHexGrid.cell(containing: R.park.offset(east: 100, north: 0))
        #expect(store.worldFog.visibleCells.contains(along), "the map along the line, as a walk uncovers it")
        let stamped = try #require(store.worldFog.atlas.book.firstVisit(.country, token: "US"), "the passport's stamp")
        #expect(body.startedAt.map { Calendar.current.isDate(stamped, inSameDayAs: $0) } == true, "on the run's day")
        #expect(abs(Self.metres(store.day.workouts.first { $0.id == planned.id }) - 200) < 1)
        #expect(try store.worldPlaces.store.deviceState().pending.contains { $0.workoutID == planned.id })
    }

    /// A line that comes before its workout waits for it, and goes on the row when the workout is logged; the line sent
    /// again is only answered.
    @Test func aLineThatComesFirstWaitsForItsWorkout() throws {
        let (store, watch, planned) = try linked()
        let begunStarted = watch.carrier.start(now: Date(), outdoor: .run)
        let begun = try #require(begunStarted)
        watch.deliver(.state(begun))
        let line = try R.line(for: begun)
        var held: [WatchRunCarrier.Reply] = []
        let run = try R.finish(&watch.carrier, line: line) { held.append($0) }
        let sent = try R.messages(for: .state(run), from: watch.carrier)
        watch.onMessage?(try #require(sent.line))
        #expect(store.day.workouts.isEmpty && watch.savedCount == 0)
        #expect(store.hasWorkoutRoute(run.sessionID), "it waits under the workout's id")
        for reply in held { watch.deliver(reply) }
        watch.lines.removeAll()
        #expect(store.day.workouts.map(\.id) == [planned.id])
        #expect(watch.savedCount == 1 && watch.carrier.waiting.isEmpty)
        #expect(store.hasWorkoutRoute(planned.id))
        watch.onMessage?(try #require(sent.line))
        #expect(watch.savedCount == 2, "a line sent again was not answered")
    }

    /// In a decoy no line is taken or counted, so the watch keeps it for later.
    @Test func inADecoyNoLineIsTaken() throws {
        let (store, watch, _) = try linked()
        let run = try runOutdoors(watch)
        store.duressSessionActive = true
        watch.handOverLines()
        #expect(store.watchLink.desk?.hasLine(run.sessionID) != true && watch.savedCount == 0)
        #expect(watch.carrier.routes.count == 1)
        store.duressSessionActive = false
        #expect(!store.hasWorkoutRoute(run.sessionID))
    }

    /// Nothing in the app group holds a place, a distance or a climb.
    @Test func nothingInTheAppGroupHoldsAPlaceOrADistance() throws {
        let (_, watch, _) = try linked()
        _ = try runOutdoors(watch)
        watch.handOverLines()
        let files = try FileManager.default.subpathsOfDirectory(atPath: directory.path)
        #expect(!files.isEmpty)
        for name in files {
            let url = directory.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url) else { continue }
            let text = String(decoding: data, as: UTF8.self)
            for word in ["watchOutdoor", "metres", "climb", "latitude", "longitude"] {
                #expect(!text.contains(word), "\(name) holds \(word)")
            }
        }
    }

    // MARK: Continue on iPhone (G)

    /// A run taken back partway uses none of the watch's line: the watch deletes it, and a copy sent anyway is not
    /// taken. This iPhone measures from the moment it took the run back.
    @Test func aRunTakenBackUsesNoneOfTheWatchsLine() throws {
        let (store, watch, _) = try linked()
        let begunStarted = watch.carrier.start(now: Date(), outdoor: .run)
        let begun = try #require(begunStarted)
        watch.deliver(.state(begun))
        let takenAt = Date().addingTimeInterval(30), before = Date()
        #expect(store.continueWatchRunHere(now: takenAt))
        let taken = try #require(store.guidedRunState)
        #expect(!taken.isCarriedByWatch && taken.outdoor == .run)
        #expect(watch.carrier.run == nil && watch.carrier.routes.isEmpty, "the watch let its part go")
        #expect(GuidedOutdoorDirector.measuresFrom(taken, now: takenAt) == takenAt)
        #expect(GuidedOutdoorDirector.measuresFrom(begun, now: takenAt) == begun.startedAt)
        let started = try #require(store.guidedOutdoorRecorder.checkpoint()?.started)
        #expect(started >= before && started > (begun.startedAt ?? .distantFuture), "measured from the take-back, not the start")

        let body = WatchRouteBody(dayKey: begun.committedDayKey, plannedWorkoutID: nil,
                                  line: WorldRouteCodec.encode([RoutePoint(R.park), RoutePoint(R.park.offset(east: 50, north: 0))]))
        let line = try WatchLinkFixture.message(WatchLink.Kind.route, body, about: begun,
                                                link: try #require(store.watchLink.desk?.linkID), sender: Run.CarrierToken.watch)
        watch.onMessage?(line)
        #expect(store.watchLink.desk?.hasLine(begun.sessionID) != true && !store.hasWorkoutRoute(begun.sessionID))
        store.abandonGuidedRun()
    }

    /// The question says the distance counts from here, only for a run outdoors.
    @Test func theQuestionSaysTheDistanceCountsFromHereOnlyOutdoors() {
        let line = "Your distance counts from here."
        let outdoors = GuidedOutdoorFixture.run([GuidedOutdoorFixture.part(600)], outdoor: .walk)
        let inside = GuidedOutdoorFixture.run([GuidedOutdoorFixture.part(600)], outdoor: nil)
        #expect(WatchRunWords.carriesOn(outdoors).hasSuffix(" " + line))
        #expect(!WatchRunWords.carriesOn(inside).contains(line))
        #expect(WatchRunWords.carriesOn(inside).hasSuffix("won't be used."))
    }
}

// MARK: - The map along a watch line (H)

@MainActor
@Suite struct WatchRouteFogTests {
    private static let here = GeoPoint(45.5205, -122.6255)

    /// Whether the phone's data can be read; the test turns it.
    private final class Unlock {
        var isOn = true
    }

    private static func keeper(_ vault: WorldMapVault, unlocked: Unlock = Unlock(), uncovers: Bool = true,
                               savesRoutes: Bool = true) throws -> WorldFogKeeper {
        let defaults = try #require(UserDefaults(suiteName: "WatchRouteFogTests.\(UUID().uuidString)"))
        WorldMapPreferences.setUncoverAsYouGo(uncovers, in: defaults)
        WorldMapPreferences.setSaveNewRoutes(savesRoutes, in: defaults)
        let keeper = WorldFogKeeper(vault: vault, defaults: defaults, isProtectedDataAvailable: { unlocked.isOn })
        keeper.load()
        return keeper
    }

    /// A thinned straight line 1 km long: its two ends.
    private static let straight = [here, here.offset(east: 400, north: 0), here.offset(east: 1_000, north: 0)]

    /// The walked circle along the whole line, between its points too, as readings on foot would lift it.
    @Test func aWatchLineUncoversTheMapAsWalking() throws {
        let vault = WorldMapVault.ephemeral()
        defer { _ = vault.clearAll() }
        let keeper = try Self.keeper(vault)
        #expect(keeper.liftReceivedWalk(Self.straight, fast: []) > 0)
        for metres in stride(from: 0.0, through: 1_000, by: 50) {
            #expect(keeper.visibleCells.contains(MercatorHexGrid.cell(containing: Self.here.offset(east: metres, north: 0))),
                    "\(metres) m along: a thinned straight stretch longer than two readings is joined too")
        }
        let edge = Set(MercatorHexGrid.cells(around: Self.here.offset(east: 200, north: 0), within: WorldFogKeeper.liftRadius))
        #expect(edge.isSubset(of: keeper.visibleCells), "the walked circle, not the drive's lane")
        #expect(keeper.drivenCells.isEmpty)
    }

    /// A stretch reached faster than a car lifts the drive's lane, see-through; walking clears what it shares.
    @Test func aStretchFasterThanACarIsDriven() throws {
        let vault = WorldMapVault.ephemeral()
        defer { _ = vault.clearAll() }
        let keeper = try Self.keeper(vault)
        keeper.liftReceivedWalk(Self.straight, fast: [2])
        let drivenMiddle = MercatorHexGrid.cell(containing: Self.here.offset(east: 800, north: 0))
        #expect(keeper.drivenCells.contains(drivenMiddle) && keeper.visibleCells.contains(drivenMiddle))
        let walked = Set(WorldFogKeeper.walkedStretch(from: Self.straight[0], to: Self.straight[1]))
        #expect(keeper.drivenCells.isDisjoint(with: walked), "a walked cell is walked")
        let cells = WorldFogKeeper.receivedWalk(Self.straight, fast: [2])
        #expect(Set(cells.driven).isDisjoint(with: Set(cells.walked)))
        #expect(!cells.driven.contains(MercatorHexGrid.cell(containing: Self.here.offset(east: 800, north: 60))),
                "the lane, not the walked circle")
    }

    /// The passport takes a watch line's points in order, as a walk's readings (owner, 2026-12-21), dated evenly by the
    /// distance along it from the run's start to its finish; a stretch faster than a car too, as a drive's readings
    /// stamp. "Save new routes" plays no part; nothing in a decoy, with uncovering off or without the run's times.
    @Test func aWatchLineStampsThePassport() throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000), end = start.addingTimeInterval(1_000)
        let times = WorldFogKeeper.receivedTimes(Self.straight, over: start...end)
        #expect(times.map { $0.timeIntervalSince(start).rounded() } == [0, 400, 1_000])
        #expect(WorldFogKeeper.receivedTimes([Self.here, Self.here], over: start...end) == [start, start], "a line that never moves")
        for saves in [true, false] {
            let vault = WorldMapVault.ephemeral()
            defer { _ = vault.clearAll() }
            let keeper = try Self.keeper(vault, savesRoutes: saves)
            keeper.liftReceivedWalk(Self.straight, fast: [2], span: start...end)
            #expect(keeper.atlas.book.firstVisit(.country, token: "US") == start, "the first point at the run's start")
        }
        let vault = WorldMapVault.ephemeral()
        defer { _ = vault.clearAll() }
        let off = try Self.keeper(vault, uncovers: false)
        off.liftReceivedWalk(Self.straight, fast: [], span: start...end)
        let decoy = try Self.keeper(vault)
        decoy.setDecoy(true)
        decoy.liftReceivedWalk(Self.straight, fast: [], span: start...end)
        decoy.setDecoy(false)
        let untimed = try Self.keeper(vault)
        untimed.liftReceivedWalk(Self.straight, fast: [])
        #expect(untimed.atlas.book.isEmpty && off.atlas.book.isEmpty && decoy.atlas.book.isEmpty)
    }

    /// Nothing in a decoy, nothing with uncovering off; a locked phone keeps the cells for the unlock. "Save new routes"
    /// plays no part, as for a walk on the iPhone (owner, 2026-12-21).
    @Test func nothingInADecoyOrWithUncoveringOff() throws {
        let vault = WorldMapVault.ephemeral()
        defer { _ = vault.clearAll() }
        let off = try Self.keeper(vault, uncovers: false)
        #expect(off.liftReceivedWalk(Self.straight, fast: []) == 0 && off.visibleCells.isEmpty)
        let offRoutesOff = try Self.keeper(vault, uncovers: false, savesRoutes: false)
        #expect(offRoutesOff.liftReceivedWalk(Self.straight, fast: []) == 0 && offRoutesOff.visibleCells.isEmpty)
        let another = WorldMapVault.ephemeral()
        defer { _ = another.clearAll() }
        let routesOff = try Self.keeper(another, savesRoutes: false)
        #expect(routesOff.liftReceivedWalk(Self.straight, fast: []) > 0, "routes off, uncovering on: the map is uncovered")
        let decoy = try Self.keeper(vault)
        decoy.setDecoy(true)
        #expect(decoy.liftReceivedWalk(Self.straight, fast: []) == 0 && decoy.visibleCells.isEmpty)
        decoy.setDecoy(false)
        #expect(decoy.visibleCells.isEmpty, "nothing was kept behind the decoy")

        let lock = Unlock()
        let locked = try Self.keeper(vault, unlocked: lock)
        lock.isOn = false
        #expect(locked.liftReceivedWalk(Self.straight, fast: [2]) == 0 && locked.visibleCells.isEmpty)
        lock.isOn = true
        locked.load()
        #expect(locked.visibleCells.contains(MercatorHexGrid.cell(containing: Self.here)))
        #expect(locked.drivenCells.contains(MercatorHexGrid.cell(containing: Self.here.offset(east: 800, north: 0))))
    }

    /// A thinned straight stretch is joined in pieces a walk's readings could be apart; a jump of more than 50 km is not.
    @Test func aLongStretchIsJoinedAndAJumpIsNot() throws {
        let pieces = WorldFogKeeper.receivedPieces(from: Self.here, to: Self.here.offset(east: 1_200, north: 0))
        #expect(pieces.count == 3)
        #expect(pieces.allSatisfy { ($0.from?.distance(to: $0.to) ?? .infinity) <= WorldFogKeeper.maxJoin + 1 })
        let jump = WorldFogKeeper.receivedPieces(from: Self.here, to: Self.here.offset(east: 60_000, north: 0))
        #expect(jump.count == 1 && jump.first?.from == nil)
    }

    /// The rule that a reading faster than a car drives is the iPhone's own speed.
    @Test func theCarSpeedIsTheIPhonesOwn() {
        #expect(RouteLineRules.carSpeed == WorldRideWatch.carSpeed)
    }
}
