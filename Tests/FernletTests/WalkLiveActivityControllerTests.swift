import ActivityKit
import CoreLocation
import FernletDomainModel
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// A walk card's sink that keeps what it was asked, in order, and shows nothing.
@MainActor
final class FakeWalkActivitySink: WalkActivitySink {
    /// One thing the sink was asked.
    enum Call: Equatable {
        case show(WalkActivityAttributes.ContentState, started: Date, imperial: Bool, stale: Date?)
        case update(WalkActivityAttributes.ContentState, stale: Date?)
        case finish(WalkActivityAttributes.ContentState, stale: Date?, leaves: Date)
        case removeAll
        case removeWalking
    }

    /// Everything asked so far, oldest first.
    private(set) var calls: [Call] = []

    /// `nonisolated`, so a test store can be built with one anywhere.
    nonisolated init() {}

    func show(_ attributes: WalkActivityAttributes, _ content: ActivityContent<WalkActivityAttributes.ContentState>) {
        calls.append(.show(content.state, started: attributes.started, imperial: attributes.imperial, stale: content.staleDate))
    }

    func update(_ content: ActivityContent<WalkActivityAttributes.ContentState>) {
        calls.append(.update(content.state, stale: content.staleDate))
    }

    func finish(_ content: ActivityContent<WalkActivityAttributes.ContentState>, leaves: Date) {
        calls.append(.finish(content.state, stale: content.staleDate, leaves: leaves))
    }

    func removeAll() { calls.append(.removeAll) }

    func removeWalking() { calls.append(.removeWalking) }
}

/// The walk card's life with a real map walk (hike Live Activity step 4, 2026-12-31): each edge that starts, redraws
/// or ends it, through the store and a fake sink.
@MainActor
struct WalkLiveActivityControllerTests {
    private typealias Call = FakeWalkActivitySink.Call
    private static let park = GeoPoint(45.5205, -122.6255)

    /// A clock the test moves.
    private final class Clock {
        var now = Date()
    }

    /// A store whose location is allowed, its walk card going to `sink` by `clock`, in US units.
    private struct Rig {
        let store: FernletStore
        let sink = FakeWalkActivitySink()
        let clock = Clock()
        let start: Date

        @MainActor init() {
            store = makeTestStore()
            store.worldLocation.apply(status: .authorizedWhenInUse, accuracy: .fullAccuracy, observed: false)
            start = clock.now
            let clock = clock
            store.walkCard = WalkLiveActivityController(sink: sink, clock: { clock.now },
                                                        locale: { Locale(identifier: "en_US") })
        }

        /// Hands over reading `step`, 14 m and ten seconds after the one before and 2 m higher, as the clock reaches it.
        @MainActor func walk(_ steps: ClosedRange<Int>) {
            for step in steps {
                clock.now = start.addingTimeInterval(Double(step) * 10)
                store.worldLocation.deliver(WorldFix(
                    point: park.offset(east: Double(step) * 14, north: 0), accuracy: 5, at: clock.now, isPrecise: true,
                    speed: 1.4, altitude: 100 + Double(step) * 2, verticalAccuracy: 4))
            }
        }

        /// How many times the sink was asked for each kind of end.
        @MainActor var finishes: Int { sink.calls.filter { if case .finish = $0 { true } else { false } }.count }
        @MainActor var updates: Int { sink.calls.filter { if case .update = $0 { true } else { false } }.count }
        @MainActor var shows: Int { sink.calls.filter { if case .show = $0 { true } else { false } }.count }
    }

    // MARK: Start

    @Test("the card starts with the walk, in the person's units, and a second start shows no second card")
    func starts() {
        let rig = Rig()
        rig.store.startWorldWalk(at: rig.start)
        let empty = WalkCardState.make(kind: .walk, metres: 0, climb: nil, altitudes: [])
        #expect(rig.sink.calls == [.show(empty, started: rig.start, imperial: true,
                                         stale: rig.start.addingTimeInterval(30 * 60))])
        rig.store.startWorldWalk(at: rig.start.addingTimeInterval(5))
        #expect(rig.shows == 1)
    }

    @Test("kilometres where the locale reads them, and a saved run's card says run")
    func startsMetricRun() {
        let sink = FakeWalkActivitySink()
        let recorder = WorldWalkRecorder()
        let card = WalkLiveActivityController(sink: sink, locale: { Locale(identifier: "es_ES") })
        card.start(recorder)
        #expect(sink.calls.isEmpty, "no walk, no card")
        recorder.start(at: Date(), kind: .run)
        card.start(recorder)
        guard case .show(let state, _, let imperial, _)? = sink.calls.first else {
            Issue.record("no card")
            return
        }
        #expect(state.kind == .run && !imperial)
    }

    // MARK: Update

    @Test("readings redraw the card at most every 15 seconds, stale half an hour on")
    func updates() throws {
        let rig = Rig()
        rig.store.startWorldWalk(at: rig.start)
        rig.walk(0...1)
        #expect(rig.updates == 0, "ten seconds in: too soon")
        rig.walk(2...40)
        let states = rig.sink.calls.compactMap { call -> WalkActivityAttributes.ContentState? in
            if case .update(let state, _) = call { state } else { nil }
        }
        #expect(states.count >= 10 && states.count <= 20, "\(states.count) redraws in 400 s")
        #expect(zip(states, states.dropFirst()).allSatisfy { $0.metres < $1.metres && ($0.up ?? 0) <= ($1.up ?? 0) })
        let last = try #require(states.last)
        #expect(last.phase == .walking && (last.up ?? 0) > 50 && !last.profile.isEmpty)
        guard case .update(_, let stale)? = rig.sink.calls.last else {
            Issue.record("no update")
            return
        }
        #expect(stale.map { $0 > rig.clock.now.addingTimeInterval(29 * 60) } == true)
    }

    @Test("a reading that changes no shown text redraws nothing")
    func standsStill() {
        let rig = Rig()
        rig.store.startWorldWalk(at: rig.start)
        rig.walk(0...20)
        let before = rig.sink.calls.count
        for second in [300.0, 400, 500] {
            rig.clock.now = rig.start.addingTimeInterval(second)
            rig.store.worldLocation.deliver(WorldFix(point: Self.park.offset(east: 280.5, north: 0), accuracy: 5,
                                                     at: rig.clock.now, isPrecise: true, speed: 0, altitude: 140,
                                                     verticalAccuracy: 4))
        }
        #expect(rig.sink.calls.count <= before + 1, "at most the redraw the 15 s rule held back")
    }

    // MARK: End

    @Test("End shows Walk done with the logged numbers for half an hour, and nothing after it", arguments: [true, false])
    func endsByHand(byBar: Bool) throws {
        let rig = Rig()
        rig.store.startWorldWalk(at: rig.start)
        rig.walk(0...30)
        let logged: Workout?
        if byBar {
            let note = try #require(rig.store.endWorldWalk(at: rig.clock.now))
            logged = rig.store.day.workouts.first { $0.id == note.id }
        } else {
            logged = rig.store.finishWorldWalk(at: rig.clock.now)
        }
        guard case .finish(let state, let stale, let leaves)? = rig.sink.calls.last else {
            Issue.record("no done card")
            return
        }
        #expect(state.phase == .done && state.ended == rig.clock.now && stale == nil)
        #expect(leaves == rig.clock.now.addingTimeInterval(30 * 60))
        #expect(abs(state.metres - 420) < 2 && state.up != nil)
        // The day's workout, when the test's day is still the store's.
        if let logged { #expect(logged.elevationGainMeters == state.up) }
        let count = rig.sink.calls.count
        rig.walk(31...40)
        _ = rig.store.endWorldWalk(at: rig.clock.now)
        #expect(rig.sink.calls.count == count)
    }

    @Test("a walk that ends by itself shows Walk done too, half an hour from now")
    func endsByItself() {
        let rig = Rig()
        rig.store.startWorldWalk(at: rig.start)
        rig.walk(0...30)
        let moved = rig.clock.now
        rig.clock.now = moved.addingTimeInterval(WorldWalkRecorder.stillTime)
        rig.store.worldLocation.walkWatch(at: rig.clock.now)
        guard case .finish(let state, _, let leaves)? = rig.sink.calls.last else {
            Issue.record("no done card")
            return
        }
        #expect(state.phase == .done && state.ended == moved, "the walk ended at its last reading on foot")
        #expect(leaves == rig.clock.now.addingTimeInterval(30 * 60), "the card's half hour starts now")
    }

    @Test("a walk that ends by itself with nothing to log has its card taken down")
    func endsWithNothing() {
        let rig = Rig()
        rig.store.startWorldWalk(at: rig.start)
        rig.walk(0...0)
        rig.store.worldLocation.apply(status: .denied, accuracy: .fullAccuracy)
        #expect(!rig.store.worldWalk.isRecording && rig.finishes == 0)
        #expect(rig.sink.calls.last == .removeAll)
    }

    @Test("Undo takes the Walk done card down, in a decoy too, but never a new walk's card", arguments: [false, true])
    func undo(inDecoy: Bool) throws {
        let rig = Rig()
        rig.store.duressSessionActive = inDecoy
        rig.store.startWorldWalk(at: rig.start)
        rig.walk(0...10)
        let first = try #require(rig.store.endWorldWalk(at: rig.clock.now))
        #expect(rig.finishes == 1)
        #expect(rig.store.undoWorldWalk(first) == !inDecoy, "a decoy's walk was never logged")
        #expect(rig.sink.calls.last == .removeAll)

        rig.store.startWorldWalk(at: rig.clock.now)
        rig.walk(11...20)
        let second = try #require(rig.store.endWorldWalk(at: rig.clock.now))
        rig.store.startWorldWalk(at: rig.clock.now)
        let count = rig.sink.calls.count
        #expect(rig.store.undoWorldWalk(second) == !inDecoy)
        #expect(rig.sink.calls.count == count, "the card is the new walk's")
        rig.store.duressSessionActive = false
    }

    @Test("a guided run outdoors takes the card down at once, with no Walk done, and the walk is still logged")
    func guidedRunTakesOver() {
        let rig = Rig()
        rig.store.startWorldWalk(at: rig.start)
        rig.walk(0...10)
        #expect(rig.store.startGuidedRun(GuidedOutdoorFixture.session([GuidedOutdoorFixture.steady]), outdoor: .run))
        #expect(!rig.store.worldWalk.isRecording && rig.finishes == 0)
        #expect(rig.sink.calls.last == .removeAll)
        let count = rig.sink.calls.count
        rig.store.startWorldWalk(at: rig.clock.now)
        #expect(rig.sink.calls.count == count, "no walk, so no card, beside a guided run")
        rig.store.abandonGuidedRun()
    }

    // MARK: A decoy

    @Test("a decoy opening takes a walk's card down at once; its own walk has its own card, gone when it closes")
    func decoy() {
        let rig = Rig()
        rig.store.startWorldWalk(at: rig.start)
        rig.walk(0...10)
        rig.store.duressSessionActive = true
        #expect(rig.finishes == 0 && rig.sink.calls.last == .removeAll)
        let count = rig.sink.calls.count
        rig.walk(11...20)
        #expect(rig.sink.calls.count == count, "the dropped walk never redraws")

        rig.store.startWorldWalk(at: rig.clock.now)
        #expect(rig.shows == 2)
        rig.walk(21...40)
        _ = rig.store.endWorldWalk(at: rig.clock.now)
        #expect(rig.finishes == 1, "a decoy's walk ends as any does")
        rig.store.duressSessionActive = false
        #expect(rig.sink.calls.last == .removeAll, "its Walk done goes with the decoy")
    }

    @Test("a Walk done card goes when a decoy opens, and stays when the lock only changes")
    func decoyAfterTheWalk() {
        let rig = Rig()
        rig.store.startWorldWalk(at: rig.start)
        rig.walk(0...10)
        _ = rig.store.endWorldWalk(at: rig.clock.now)
        rig.store.duressSessionActive = false
        #expect(!rig.sink.calls.contains(.removeAll), "the flag is mirrored on every lock change")
        rig.store.duressSessionActive = true
        #expect(rig.sink.calls.last == .removeAll)
        rig.store.duressSessionActive = false
    }

    @Test("the flag mirrored again with no decoy edge (Private opened or closed) keeps the walk and its card",
          arguments: [false, true])
    func mirroredFlagKeepsTheWalk(inDecoy: Bool) throws {
        let rig = Rig()
        rig.store.duressSessionActive = inDecoy
        let before = rig.sink.calls.count
        rig.store.startWorldWalk(at: rig.start)
        rig.walk(0...10)
        // Private opens, then locks again: each lock-state change writes the flag as it already was.
        for _ in 0..<2 { rig.store.duressSessionActive = inDecoy }
        #expect(rig.store.worldWalk.isRecording && rig.store.worldLocation.isWalking)
        #expect(rig.store.worldWalk.points.count == 11)
        #expect(!rig.sink.calls.dropFirst(before).contains(.removeAll))
        // A decoy's walk is never sealed; the person's own stays sealed.
        #expect((try rig.store.worldMapVault.read(FernletStore.walkCheckpointFile) != nil) == !inDecoy)
        let updates = rig.updates
        rig.walk(11...20)
        #expect(rig.updates > updates, "the card goes on")
        let note = try #require(rig.store.endWorldWalk(at: rig.clock.now))
        #expect(abs(note.metres - 280) < 2 && note.isKept == !inDecoy && rig.finishes == 1)
        rig.store.duressSessionActive = false
    }

    @Test("a walk recording on either real decoy edge is dropped with its card, and neither side keeps it",
          arguments: [true, false])
    func decoyEdgeDropsTheWalk(opening: Bool) throws {
        let rig = Rig()
        rig.store.duressSessionActive = !opening
        rig.store.startWorldWalk(at: rig.start)
        rig.walk(0...10)
        rig.store.duressSessionActive = opening
        #expect(!rig.store.worldWalk.isRecording && !rig.store.worldLocation.isWalking)
        #expect(rig.sink.calls.last == .removeAll && rig.finishes == 0)
        #expect(try rig.store.worldMapVault.read(FernletStore.walkCheckpointFile) == nil)
        rig.store.duressSessionActive = false
        rig.walk(11...20)
        #expect(rig.store.endWorldWalk(at: rig.clock.now) == nil)
        rig.store.restoreWorldWalkCheckpoint()
        #expect(rig.store.worldWalkEndedBySelf == nil && rig.store.day.workouts.isEmpty)
    }

    // MARK: Delete everything, and a launch

    @Test("delete everything takes the card down, and no later reading or end shows one again")
    func wipe() {
        let rig = Rig()
        rig.store.startWorldWalk(at: rig.start)
        rig.walk(0...10)
        _ = rig.store.resetAll()
        #expect(rig.sink.calls.last == .removeAll && rig.finishes == 0)
        let count = rig.sink.calls.count
        rig.walk(11...20)
        _ = rig.store.endWorldWalk(at: rig.clock.now)
        #expect(rig.sink.calls.count == count)
    }

    @Test("delete everything mid-walk stops the walk: nothing records, is sealed or is logged later")
    func wipeStopsTheWalk() throws {
        let rig = Rig()
        rig.store.startWorldWalk(at: rig.start)
        rig.walk(0...10)
        #expect(try rig.store.worldMapVault.read(FernletStore.walkCheckpointFile) != nil)
        _ = rig.store.resetAll()
        #expect(!rig.store.worldWalk.isRecording && !rig.store.worldLocation.isWalking)
        #expect(rig.store.worldWalk.points.isEmpty)
        // Past the next checkpoint's minute.
        rig.walk(11...30)
        #expect(rig.store.worldWalk.points.isEmpty)
        #expect(try rig.store.worldMapVault.read(FernletStore.walkCheckpointFile) == nil)
        #expect(rig.store.endWorldWalk(at: rig.clock.now) == nil)
        rig.store.restoreWorldWalkCheckpoint()
        #expect(rig.store.worldWalkEndedBySelf == nil && rig.store.day.workouts.isEmpty)
    }

    @Test("a launch takes down a card left recording, but never the card of a walk under way")
    func orphans() async {
        let rig = Rig()
        await LaunchPreparationService().prepare(store: rig.store)
        #expect(rig.sink.calls == [.removeWalking])
        rig.store.startWorldWalk(at: rig.start)
        rig.store.walkCard.removeOrphans(besides: rig.store.worldWalk)
        #expect(rig.sink.calls.filter { $0 == .removeWalking }.count == 1)
        rig.walk(0...10)
        #expect(rig.updates > 0, "the walk's card goes on")
    }
}
