import CloudKitSync
import CoreLocation
import FernletDomainModel
import FernletFoundation
import FernletPersistence
import FoodCatalog
import Foundation
import LocalPersistence
import Testing
import WorldMapStore
@testable import Fernlet

/// A guided run outdoors through the store (watch plan step 6): the claim on location, both ways a finish is logged,
/// the sealed line and the one waiting for the phone to be unlocked, a decoy, a wipe, and the rows' route flags.
///
/// Serialized, as the other suites that start guided runs are: each stands up a real store and its Live Activity.
@MainActor
@Suite(.serialized)
struct GuidedOutdoorStoreTests {
    private typealias Fixture = GuidedOutdoorFixture

    /// A store whose location is allowed While Using, precise.
    private static func store(isPrecise: Bool = true) -> FernletStore {
        allow(makeTestStore(), isPrecise: isPrecise)
    }

    /// `store` with location allowed, and the guided run's director told that the app is in front (a test host isn't
    /// always).
    private static func allow(_ store: FernletStore, isPrecise: Bool = true) -> FernletStore {
        store.worldLocation.apply(status: .authorizedWhenInUse, accuracy: isPrecise ? .fullAccuracy : .reducedAccuracy,
                                  observed: false)
        var seams = store.guidedOutdoorSeams()
        seams.isAppActive = { true }
        store.guidedOutdoor = GuidedOutdoorDirector(recorder: store.guidedOutdoorRecorder, seams: seams)
        return store
    }

    /// Starts a 20-minute cardio session outdoors. The run, as started.
    @discardableResult
    private static func start(_ store: FernletStore, as outdoor: GuidedOutdoorActivity? = .run,
                              lines: [String] = [GuidedOutdoorFixture.steady]) throws -> GuidedWorkoutRunState {
        #expect(store.startGuidedRun(Fixture.session(lines), outdoor: outdoor))
        return try #require(store.guidedRunState)
    }

    /// Hands over `count` readings 20 m and ten seconds apart from the run's start.
    private static func walk(_ store: FernletStore, _ run: GuidedWorkoutRunState, count: Int = 11, altitude: Double? = nil) throws {
        let started = try #require(run.startedAt)
        for step in 0..<count {
            store.worldLocation.deliver(Fixture.fix(Double(step) * 20, Double(step) * 10, altitude: altitude, from: started))
        }
    }

    private static func logged(_ store: FernletStore) -> Workout? {
        store.day.workouts.last { $0.loggedFromGuidedSession == true }
    }

    private static func metres(_ workout: Workout) -> Double { (workout.distanceMiles ?? 0) * 1_609.344 }

    // MARK: The start

    @Test func theChoiceIsKeptOnlyForASessionThatCanBeOutdoors() throws {
        let store = Self.store()
        #expect(store.offersGuidedOutdoor(for: Fixture.session([Fixture.steady])))
        #expect(!store.offersGuidedOutdoor(for: Fixture.session(["Rowing machine - 20 min"])))
        let machine = try Self.start(store, lines: ["Rowing machine - 20 min"])
        #expect(machine.outdoorRaw == nil && !store.holdsGuidedOutdoorLocation && store.guidedOutdoorProgress == nil)
        store.abandonGuidedRun()
        let indoors = try Self.start(store, as: nil)
        #expect(indoors.outdoorRaw == nil && !store.holdsGuidedOutdoorLocation)
        store.abandonGuidedRun()
        let outdoors = try Self.start(store, as: .walk)
        #expect(outdoors.outdoor == .walk && store.holdsGuidedOutdoorLocation && store.guidedOutdoorRecorder.isRecording)
        store.abandonGuidedRun()
        #expect(!store.holdsGuidedOutdoorLocation && !store.guidedOutdoorRecorder.isRecording)
    }

    /// One outing is one workout: a map walk still recording is logged before the guided run starts, and none starts
    /// beside it.
    @Test func aMapWalkEndsBeforeAGuidedRunOutdoors() throws {
        let store = Self.store()
        store.startWorldWalk()
        let run = try Self.start(store)
        #expect(!store.worldWalk.isRecording && !store.worldLocation.isWalking && store.holdsGuidedOutdoorLocation)
        #expect(store.day.workouts.count == 1, "the walk was logged")
        store.startWorldWalk()
        #expect(!store.worldWalk.isRecording && store.guidedRunState?.sessionID == run.sessionID)
        store.abandonGuidedRun()
    }

    // MARK: What the runner shows

    @Test func theProgressFindsMeasuresAndStandsStill() throws {
        let store = Self.store()
        let run = try Self.start(store)
        #expect(store.guidedOutdoorProgress == .finding)
        try Self.walk(store, run, count: 2)
        guard case .metres(let covered)? = store.guidedOutdoorProgress else {
            Issue.record("no distance")
            return
        }
        #expect(abs(covered - 20) < 0.5)
        store.moveGuidedRun { $0.pause(now: Date()) }
        store.worldLocation.deliver(Fixture.fix(400, 60, from: try #require(run.startedAt)))
        #expect(store.guidedOutdoorProgress == .metres(covered), "still shown, standing still")
        store.worldLocation.apply(status: .denied, accuracy: .fullAccuracy)
        #expect(store.guidedOutdoorProgress == nil && !store.holdsGuidedOutdoorLocation, "no permission, no distance")
        store.abandonGuidedRun()
    }

    @Test func withoutPreciseLocationTheRunnerSaysSo() throws {
        let store = Self.store(isPrecise: false)
        try Self.start(store)
        #expect(store.guidedOutdoorProgress == .notPrecise)
        store.abandonGuidedRun()
    }

    // MARK: The finish

    /// A generated session: the log has the distance, the climb, the part's share and the chosen activity; its line is
    /// sealed under the logged workout's own id; and it is on the timeline as a run.
    @Test func aFinishedRunCarriesItsDistanceAndItsLine() throws {
        let store = Self.store()
        let run = try Self.start(store)
        try Self.walk(store, run, altitude: 30)
        #expect(Self.logged(store) == nil)
        store.guidedMarkSetDone()
        let workout = try #require(Self.logged(store))
        #expect(abs(Self.metres(workout) - 200) < 1)
        #expect(workout.elevationGainMeters == 0 && workout.elevationLossMeters == 0, "level ground")
        #expect(workout.activityType == .running && workout.id != run.sessionID)
        #expect(store.hasWorkoutRoute(workout.id))
        let line = try #require(store.worldRoute(for: workout.id))
        #expect(line.allSatisfy { $0.altitude == 30 })
        #expect(try store.worldPlaces.store.deviceState().pending.contains { $0.kind == .run && $0.workoutID == workout.id })
        #expect(!store.holdsGuidedOutdoorLocation && !store.guidedOutdoorRecorder.isRecording)
        #expect(try store.worldMapVault.read(FernletStore.guidedOutdoorCheckpointFile(for: run.sessionID)) == nil)

        // The finish seen again logs nothing more and leaves nothing behind.
        store.reconcileGuidedRunFromAppGroup()
        #expect(store.day.workouts.count == 1)

        #expect(store.deleteWorkoutRoute(workout.id) && !store.hasWorkoutRoute(workout.id))
        #expect(Self.logged(store)?.distanceMiles == workout.distanceMiles, "the workout keeps its distance")
    }

    /// A planned run: what was measured replaces the distance the plan aimed for.
    @Test func aPlannedRunLogsWhatWasMeasured() throws {
        let store = Self.store()
        let planned = PlannedWorkout(name: "Saturday run", split: .cardio, source: .user, mode: .activity, activityType: .running,
                                     exercises: "Running", muscleGroups: [], notes: "", duration: nil, targetDistanceMiles: 6)
        store.planWorkout(planned, date: store.todayKey)
        let session = try #require(store.guidedSession(forPlanned: planned, date: store.todayKey))
        #expect(store.offersGuidedOutdoor(for: session) && store.suggestedGuidedOutdoor(for: session) == .run)
        #expect(store.startGuidedRun(session, outdoor: .run))
        let run = try #require(store.guidedRunState)
        try Self.walk(store, run)
        store.guidedMarkSetDone()
        let workout = try #require(store.day.workouts.first { $0.plannedWorkoutID == planned.id })
        #expect(abs(Self.metres(workout) - 200) < 1, "never the six miles planned")
        #expect(store.hasWorkoutRoute(workout.id))
    }

    /// A planned hike walked outdoors stays a hike; a lift session with a run at its end stays a lift session.
    @Test func theActivityFollowsTheChoiceOnlyWhereItFits() {
        let store = Self.store()
        let run = Fixture.run([Fixture.part(600)], outdoor: .walk)
        func activity(_ mode: WorkoutMode, _ type: WorkoutActivityType?) -> WorkoutActivityType? {
            let workout = Workout(name: "Out", type: .cardio, mode: mode, activityType: type, exercises: "", rpe: nil, notes: "",
                                  duration: 10, intensity: .light)
            return store.measuringOutdoors(workout, from: run, outdoors: nil).activityType
        }
        #expect(activity(.activity, .hiking) == .hiking)
        #expect(activity(.activity, .hiit) == .walking)
        #expect(activity(.strengthTraining, nil) == nil)
    }

    @Test func noLineIsKeptWithSaveNewRoutesOff() throws {
        let store = Self.store()
        let defaults = try #require(UserDefaults(suiteName: "GuidedOutdoorStoreTests.\(UUID().uuidString)"))
        WorldMapPreferences.setSaveNewRoutes(false, in: defaults)
        var run = Fixture.run([Fixture.part(600)])
        run.markSetDone(now: Fixture.at(600))
        let points = [Fixture.point(0), Fixture.point(20)], kept = [Fixture.kept(0), Fixture.kept(10)]
        let summary = try #require(GuidedOutdoorSummary.make(points: points, kept: kept, state: run))
        let finish = GuidedOutdoorFinish(trace: GuidedOutdoorTrace(points: points, kept: kept), summary: summary)
        let workout = Workout(name: "Run", type: .cardio, exercises: "", rpe: nil, notes: "", duration: 10, intensity: .light)
        store.keepGuidedOutdoor(finish, of: workout, from: run, defaults: defaults)
        #expect(!store.hasWorkoutRoute(workout.id))
        #expect(try store.worldPlaces.store.deviceState().pending.contains { $0.workoutID == workout.id }, "as a map walk")
        store.keepGuidedOutdoor(finish, of: workout, from: run, defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))
        #expect(store.hasWorkoutRoute(workout.id), "on until turned off")
    }

    /// Fernlet closed mid-run: the next launch goes on from the sealed line.
    @Test func theSealedCopyIsBoundToItsRun() throws {
        let store = Self.store()
        let run = try Self.start(store)
        try Self.walk(store, run)
        #expect(try store.worldMapVault.read(FernletStore.guidedOutdoorCheckpointFile(for: run.sessionID)) != nil)
        #expect(throws: WorldMapVault.VaultError.unopenable) {
            try store.worldMapVault.read(FernletStore.guidedOutdoorCheckpointFile(for: UUID()))
        }
        store.abandonGuidedRun()
        #expect(try store.worldMapVault.read(FernletStore.guidedOutdoorCheckpointFile(for: run.sessionID)) == nil)
    }

    // MARK: A decoy and a wipe

    @Test func aDecoyMeasuresAndKeepsNoLine() throws {
        let store = Self.store()
        let before = try Self.start(store)
        try Self.walk(store, before)
        store.duressSessionActive = true
        #expect(!store.guidedOutdoorRecorder.isRecording && store.guidedOutdoorProgress == nil, "the edge drops it")
        store.abandonGuidedRun()

        let run = try Self.start(store)
        try Self.walk(store, run)
        #expect(try store.worldMapVault.read(FernletStore.guidedOutdoorCheckpointFile(for: run.sessionID)) == nil)
        store.guidedMarkSetDone()
        let workout = try #require(Self.logged(store))
        #expect(abs(Self.metres(workout) - 200) < 1, "logged as the decoy logs anything")
        #expect(!store.hasWorkoutRoute(workout.id) && !store.deleteWorkoutRoute(workout.id))
        store.duressSessionActive = false
        #expect(!store.hasWorkoutRoute(workout.id), "never kept")
        #expect(try store.worldPlaces.store.deviceState().pending.isEmpty)
    }

    @Test func aWipeTakesTheLineSoFarAndEveryRoute() throws {
        let store = Self.store()
        let saved = UUID()
        try store.worldRoutes.save([Fixture.point(0), Fixture.point(50)], for: saved)
        #expect(store.hasWorkoutRoute(saved))
        try Self.walk(store, try Self.start(store))
        _ = store.resetAll()
        #expect(store.guidedRunState == nil && !store.guidedOutdoorRecorder.isRecording && !store.holdsGuidedOutdoorLocation)
        #expect(!store.hasWorkoutRoute(saved))
        #expect(try store.worldMapVault.fileNames(withPrefix: "guided-", limit: 10).isEmpty)
    }

    // MARK: The rows' route flag

    /// Every workout row asks as it draws: the vault is read for the first only, and again after each change.
    @Test func theRouteFlagsAreReadOnceAndAgainAfterAChange() throws {
        let store = Self.store()
        let workout = Workout(name: "Run", type: .cardio, exercises: "", rpe: nil, notes: "", duration: 10, intensity: .light)
        store.addWorkout(workout, date: store.todayKey)
        #expect(!store.hasWorkoutRoute(workout.id))
        try store.worldRoutes.save([Fixture.point(0), Fixture.point(50)], for: workout.id)
        #expect(!store.hasWorkoutRoute(workout.id), "behind the store's back: answered from memory")
        let revision = store.workoutRouteRevision
        store.workoutRoutesChanged()
        #expect(store.workoutRouteRevision > revision && store.hasWorkoutRoute(workout.id))
        #expect(store.removeWorkout(id: workout.id, date: store.todayKey))
        #expect(!store.hasWorkoutRoute(workout.id), "gone with its workout")

        try store.worldRoutes.save([Fixture.point(0), Fixture.point(50)], for: workout.id)
        store.workoutRoutesChanged()
        #expect(store.hasWorkoutRoute(workout.id))
        #expect(store.deleteAllWorldRoutes() && !store.hasWorkoutRoute(workout.id), "gone with them all")
    }

    /// A map walk's line counts at once, without anything else asking the vault again.
    @Test func aMapWalksLineIsSeenAtOnce() throws {
        let store = Self.store()
        let defaults = try #require(UserDefaults(suiteName: "GuidedOutdoorStoreTests.\(UUID().uuidString)"))
        #expect(!store.hasWorkoutRoute(UUID()))
        let began = Date()
        store.startWorldWalk(at: began)
        for step in 0...5 { store.worldLocation.deliver(Fixture.fix(Double(step) * 14, Double(step) * 10, from: began)) }
        let walk = try #require(store.finishWorldWalk(at: began.addingTimeInterval(60), defaults: defaults))
        #expect(store.hasWorkoutRoute(walk.id))
    }

    // MARK: A locked phone

    /// A vault whose keys and folder a test can take away.
    private nonisolated final class LockedVault: @unchecked Sendable {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("GuidedOutdoor-\(UUID().uuidString)")
        private let keys = WorldMapKeys.ephemeral()
        private let lock = NSLock()
        private var locked = false

        /// Whether the phone is locked: the store key can't be read, the buffer key still can.
        var isLocked: Bool {
            get { lock.withLock { locked } }
            set { lock.withLock { locked = newValue } }
        }

        @MainActor func vault() -> WorldMapVault {
            WorldMapVault(directory: folder, keys: WorldMapKeys(key: { role in
                if role == .store, self.isLocked { throw WorldMapVault.VaultError.keyUnavailable }
                return try self.keys.key(role)
            }, removeAll: { true }))
        }
    }

    private static func store(over vault: WorldMapVault) -> FernletStore {
        let controller = PersistenceController(inMemory: true)
        let legacy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        return allow(FernletStore(
            repository: CoreDataFernletRepository(controller: controller, legacyRepository: LocalFernletRepository(fileURL: legacy)),
            savedRecipeRepository: SavedRecipeRepository(controller: controller,
                                                         legacyRepository: LegacySavedRecipeJSONRepository(fileURL: legacy)),
            customItemRepository: CustomItemRepository(controller: controller),
            coinLedgerRepository: CoinLedgerRepository(controller: controller),
            milestoneLedgerRepository: MilestoneLedgerRepository(controller: controller),
            foodCatalog: FoodCatalog(source: InMemoryBundledFoodSource([])),
            sensitiveVisibilityDefaults: uniqueSensitiveVisibilityDefaults(), appGroupDirectory: uniqueAppGroupDirectory(),
            sharedRecipeImportQueueFileURL: uniqueSharedRecipeImportQueueURL(),
            photoDocumentsDirectory: uniquePhotoDirectory(), proximitySupportDirectory: uniqueProximityDirectory(),
            heartDropKeychainService: uniqueHeartDropKeychainService(), aiQuotaDefaults: uniqueAIQuotaDefaults(),
            foodSearchCorrectionDefaults: uniqueFoodSearchCorrectionDefaults(), worldMapVault: vault))
    }

    /// A finish with the phone locked: the line waits under the buffer key, and is saved when Fernlet is next in front.
    @Test func aLineFinishedWhileLockedIsSavedAtTheNextFront() throws {
        let locked = LockedVault()
        let store = Self.store(over: locked.vault())
        let run = try Self.start(store)
        try Self.walk(store, run)
        locked.isLocked = true
        store.guidedMarkSetDone()
        let workout = try #require(Self.logged(store))
        let waiting = FernletStore.waitingGuidedLineFile(for: workout.id)
        #expect(try store.worldMapVault.read(waiting) != nil && store.worldRoutes.workoutIDs().isEmpty)
        #expect(store.hasWorkoutRoute(workout.id) && store.worldRoute(for: workout.id) != nil, "a waiting line is a line")

        store.moveWaitingGuidedLines()
        #expect(try store.worldMapVault.read(waiting) != nil, "still locked: it waits on")
        store.duressSessionActive = true
        locked.isLocked = false
        store.moveWaitingGuidedLines()
        #expect(try store.worldMapVault.read(waiting) != nil, "a decoy moves nothing")
        store.duressSessionActive = false
        store.moveWaitingGuidedLines()
        #expect(try store.worldMapVault.read(waiting) == nil && store.worldRoutes.workoutIDs() == [workout.id])
        #expect(store.hasWorkoutRoute(workout.id) && store.worldRoute(for: workout.id)?.isEmpty == false)
    }

    /// A waiting line goes with its workout, with its own delete, and at the front edge once its workout is gone.
    @Test func aWaitingLineGoesWithItsWorkout() throws {
        let locked = LockedVault()
        let store = Self.store(over: locked.vault())
        func finishLocked() throws -> Workout {
            locked.isLocked = false
            let run = try Self.start(store)
            try Self.walk(store, run)
            locked.isLocked = true
            store.guidedMarkSetDone()
            return try #require(Self.logged(store))
        }
        let first = try finishLocked()
        #expect(store.hasWorkoutRoute(first.id))
        #expect(store.removeWorkout(id: first.id, date: store.todayKey))
        #expect(!store.hasWorkoutRoute(first.id))
        #expect(try store.worldMapVault.read(FernletStore.waitingGuidedLineFile(for: first.id)) == nil)

        let orphan = UUID()
        let old = FernletDate.dayKey(for: Date().addingTimeInterval(-10 * 86_400))
        let left = GuidedOutdoorWaitingLine(dayKey: old, line: WorldRouteCodec.encode([Fixture.point(0), Fixture.point(50)]))
        try store.worldMapVault.write(PropertyListEncoder().encode(left), to: FernletStore.waitingGuidedLineFile(for: orphan))
        locked.isLocked = false
        store.moveWaitingGuidedLines()
        #expect(!store.hasWorkoutRoute(orphan) && store.worldRoute(for: orphan) == nil, "its workout is not in the log")
    }

    /// A day that couldn't be read looks like one without the workout, so its line waits for a week.
    @Test func aWaitingLineOutlastsADayThatCantBeRead() throws {
        let store = Self.store()
        let id = UUID()
        let left = GuidedOutdoorWaitingLine(dayKey: store.todayKey, line: WorldRouteCodec.encode([Fixture.point(0), Fixture.point(50)]))
        try store.worldMapVault.write(PropertyListEncoder().encode(left), to: FernletStore.waitingGuidedLineFile(for: id))
        store.moveWaitingGuidedLines()
        #expect(try store.waitingGuidedLine(for: id)?.points.count == 2)
        #expect(try store.worldRoutes.route(for: id) == nil, "not saved while its workout isn't found")
        #expect(!FernletStore.waitsOn(dayKey: "2026-01-01", now: Date(timeIntervalSince1970: 1_768_500_000)))
        #expect(!FernletStore.waitsOn(dayKey: "not a day", now: Date()))
    }

    /// A ride inside a lifting session keeps its distance on its part: Apple Health would file the workout's as walking.
    @Test func aRideInsideALiftingSessionIsNotAWalkingDistance() throws {
        var part = Fixture.part(600)
        part.startedAt = Fixture.start
        part.heldSeconds = 600
        for (activity, whole) in [(GuidedOutdoorActivity.ride, false), (.run, true)] {
            let run = Fixture.run([part], outdoor: activity)
            let points = [Fixture.point(0), Fixture.point(50), Fixture.point(100)]
            let kept = [Fixture.kept(10), Fixture.kept(20), Fixture.kept(30)]
            let summary = try #require(GuidedOutdoorSummary.make(points: points, kept: kept, state: run))
            let finish = GuidedOutdoorFinish(trace: GuidedOutdoorTrace(points: points, kept: kept), summary: summary)
            let lifting = Workout(name: "Full body", type: .fullBody, mode: .strengthTraining, exercises: "", rpe: nil, notes: "",
                                  duration: 40, intensity: .moderate)
            let logged = Self.store().measuringOutdoors(lifting, from: run, outdoors: finish)
            #expect((logged.distanceMiles != nil) == whole, "\(activity)")
            #expect((logged.cardioPartResults?.first?.distanceMeters ?? 0) > 90)
        }
    }

    /// A vault that can't be listed has not said that there are no lines: the answer isn't kept.
    @Test func aVaultThatCantBeReadIsNotRememberedAsEmpty() throws {
        let locked = LockedVault()
        let store = Self.store(over: locked.vault())
        let id = UUID()
        try store.worldRoutes.save([Fixture.point(0), Fixture.point(50)], for: id)
        // A file where the folder was makes every listing fail.
        let aside = locked.folder.appendingPathExtension("aside")
        try FileManager.default.moveItem(at: locked.folder, to: aside)
        try Data().write(to: locked.folder)
        store.workoutRoutesChanged()
        #expect(!store.hasWorkoutRoute(id) && store.workoutRouteIDs == nil)
        try FileManager.default.removeItem(at: locked.folder)
        try FileManager.default.moveItem(at: aside, to: locked.folder)
        let revision = store.workoutRouteRevision
        store.moveWaitingGuidedLines()
        #expect(store.workoutRouteRevision > revision, "the front edge has the views ask again")
        #expect(store.hasWorkoutRoute(id))
    }
}
