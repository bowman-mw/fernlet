// HouseholdRefresherSupport.swift
// What the refresher's tests share: a clock the test moves, a carrier that counts, can be held in the
// middle of a call and can misbehave on request, a keeper of the account that writes down what it was
// asked, and a device with a refresher on it. Nothing here waits for the wall clock.

import FernletDomainModel
import Foundation
import Synchronization
import Testing
@testable import FernletHousehold

/// A clock that moves only when the test moves it, and the waits that hang on it.
@MainActor
final class HouseholdRefresherClock {
    private struct Wait {
        let due: Date
        let asked: TimeInterval
        let continuation: CheckedContinuation<Void, any Error>
    }

    private(set) var now: Date
    private var waits: [Int: Wait] = [:]
    private var nextID = 0

    init(now: Date) { self.now = now }

    /// How many waits are running.
    var waitCount: Int { waits.count }

    /// When each running wait ends, from now, shortest first.
    var remaining: [TimeInterval] { waits.values.map { $0.due.timeIntervalSince(now) }.sorted() }

    /// Moves the clock without ending any wait, as a phone that slept or whose clock was set would.
    func set(_ date: Date) { now = date }

    func sleep(_ duration: Duration) async throws {
        let id = nextID
        nextID += 1
        let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    waits[id] = Wait(due: now.addingTimeInterval(seconds), asked: seconds, continuation: continuation)
                }
            }
        } onCancel: {
            Task { @MainActor in self.cancel(id) }
        }
    }

    private func cancel(_ id: Int) {
        waits.removeValue(forKey: id)?.continuation.resume(throwing: CancellationError())
    }

    /// Moves to the next wait's end, if it is no later than `limit`, and ends it.
    func stepToNextWait(noLaterThan limit: Date) -> Bool {
        guard let (id, wait) = waits.min(by: { ($0.value.due, $0.key) < ($1.value.due, $1.key) }), wait.due <= limit else { return false }
        waits[id] = nil
        now = max(now, wait.due)
        wait.continuation.resume()
        return true
    }
}

/// A carrier over the fake cloud that counts every call, can be held in the middle of one, and fails
/// when the test says so.
final class HouseholdRefresherCarrier: HouseholdTransporting {
    /// One save, as it was asked for.
    struct Save: Sendable {
        let names: [String]
        let removed: [String]
        let order: Int
    }

    private struct State {
        var fetches: [Int] = []
        var arrangements = 0
        var settles = 0
        var saves: [Save] = []
        var order = 0
        var running = 0
        var mostAtOnce = 0
        var holdsFetches = false
        var holdsSaves = false
        var endsWhenCancelled = false
        var held: [CheckedContinuation<Void, Never>] = []
        var moreComing = 0
        var failures: [HouseholdSaveFailure] = []
        var alwaysFailing: HouseholdSaveFailure?
    }

    let cloud: HouseholdFakeCloud
    let member: Data
    let client: String
    private let state = Mutex(State())

    init(cloud: HouseholdFakeCloud, member: Data, client: String) {
        self.cloud = cloud
        self.member = member
        self.client = client
    }

    var fetchCount: Int { state.withLock { $0.fetches.count } }
    var settleCount: Int { state.withLock { $0.settles } }
    var arrangeCount: Int { state.withLock { $0.arrangements } }
    var saves: [Save] { state.withLock { $0.saves } }
    var saveCount: Int { saves.count }
    /// The most calls that were under way at one moment.
    var mostAtOnce: Int { state.withLock { $0.mostAtOnce } }
    /// The place of each fetch among all calls.
    var fetchOrders: [Int] { state.withLock { $0.fetches } }
    /// Whether a call is being held.
    var isHeld: Bool { state.withLock { !$0.held.isEmpty } }

    /// Holds every fetch (its reading made, not handed over) until ``release()``. With
    /// `endingWhenCancelled`, a cancelled one ends at once with nothing read, as a good carrier's does.
    func holdFetches(_ holds: Bool, endingWhenCancelled: Bool = false) {
        state.withLock {
            $0.holdsFetches = holds
            $0.endsWhenCancelled = endingWhenCancelled
        }
    }

    /// Holds every save before it reaches the cloud.
    func holdSaves(_ holds: Bool) { state.withLock { $0.holdsSaves = holds } }

    /// Lets go of every held call.
    func release() {
        let held = state.withLock { state in
            defer { state.held = [] }
            return state.held
        }
        for continuation in held { continuation.resume() }
    }

    /// Says that a shelf has more to come, at the next this many fetches.
    func sayMoreComing(_ times: Int) { state.withLock { $0.moreComing = times } }

    /// The next saves fail so, one each.
    func failNextSaves(_ failures: [HouseholdSaveFailure]) { state.withLock { $0.failures = failures } }

    /// Every save fails so until told otherwise.
    func failEverySave(_ failure: HouseholdSaveFailure?) { state.withLock { $0.alwaysFailing = failure } }

    func fetch(_ plan: HouseholdTransportPlan) async -> HouseholdFetchResult {
        let (holds, ends) = begin { $0.fetches.append($0.order); return ($0.holdsFetches, $0.endsWhenCancelled) }
        defer { end() }
        var result = await cloud.fetch(plan, client: client)
        if holds { await hold(endingWhenCancelled: ends) }
        if ends, Task.isCancelled {
            return HouseholdFetchResult(own: HouseholdShelfChanges(member: plan.ownMember, state: .unreachable),
                                        others: plan.shelves.map { HouseholdShelfChanges(member: $0.member, state: .unreachable) })
        }
        let saysMore = state.withLock { state in
            defer { state.moreComing = max(0, state.moreComing - 1) }
            return state.moreComing > 0
        }
        if saysMore { result.own.moreComing = true }
        return result
    }

    func settle() async { state.withLock { $0.settles += 1 } }

    func arrange(_ plan: HouseholdTransportPlan) async -> Bool {
        state.withLock { $0.arrangements += 1 }
        return await cloud.arrange(plan, client: client)
    }

    func save(_ records: [HouseholdSealedRecord], removing names: [String]) async -> HouseholdSaveOutcome {
        let (holds, failure) = begin { state in
            state.saves.append(Save(names: records.map(\.name), removed: names, order: state.order))
            let failure = state.failures.isEmpty ? state.alwaysFailing : state.failures.removeFirst()
            return (state.holdsSaves, failure)
        }
        defer { end() }
        if holds { await hold(endingWhenCancelled: false) }
        if let failure { return HouseholdSaveOutcome(failure: failure) }
        return await cloud.save(records, removing: names, member: member, client: client)
    }

    private func begin<T>(_ body: (inout State) -> T) -> T {
        state.withLock { state in
            state.order += 1
            state.running += 1
            state.mostAtOnce = max(state.mostAtOnce, state.running)
            return body(&state)
        }
    }

    private func end() { state.withLock { $0.running -= 1 } }

    private func hold(endingWhenCancelled: Bool) async {
        guard endingWhenCancelled else {
            await withCheckedContinuation { continuation in
                state.withLock { $0.held.append(continuation) }
            }
            return
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                state.withLock { $0.held.append(continuation) }
                if Task.isCancelled { release() }
            }
        } onCancel: {
            release()
        }
    }
}

/// Writes down what the account was asked.
final class HouseholdRefresherAccount: HouseholdAccountKeeping {
    private struct State {
        var listened: [HouseholdListening] = []
        var stillIn: [@concurrent @Sendable () async -> Bool] = []
        var goings: [HouseholdGoing] = []
        var finished: [Date] = []
        var holdsListening = false
        var held: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    var listened: [HouseholdListening] { state.withLock { $0.listened } }
    var goings: [HouseholdGoing] { state.withLock { $0.goings } }
    var finishCount: Int { state.withLock { $0.finished.count } }
    var isHeld: Bool { state.withLock { !$0.held.isEmpty } }

    /// Asks what the account's keeper asks after its save.
    func isStillIn(_ index: Int) async -> Bool? {
        let asks = state.withLock { $0.stillIn }
        guard asks.indices.contains(index) else { return nil }
        return await asks[index]()
    }

    func holdListening(_ holds: Bool) { state.withLock { $0.holdsListening = holds } }

    func release() {
        let held = state.withLock { state in
            defer { state.held = [] }
            return state.held
        }
        for continuation in held { continuation.resume() }
    }

    // Spelled as the package's: the test target's own default for such a closure is another.
    func listen(_ listening: HouseholdListening, isStillIn: @escaping @concurrent @Sendable () async -> Bool) async {
        let holds = state.withLock { state in
            state.listened.append(listening)
            state.stillIn.append(isStillIn)
            return state.holdsListening
        }
        guard holds else { return }
        await withCheckedContinuation { continuation in
            state.withLock { $0.held.append(continuation) }
        }
    }

    func personWentOut(_ going: HouseholdGoing, now: Date) async { state.withLock { $0.goings.append(going) } }

    func finishWhatIsPending(now: Date) async { state.withLock { $0.finished.append(now) } }
}

/// Keeps in memory what a device writes down, and counts how often it does.
final class HouseholdRefresherStore: HouseholdStoring {
    private struct State {
        var writes = 0
        var held = HouseholdPersistedState(meta: Data(), secrets: Data(), rows: [:], holdings: [:])
    }

    private let state = Mutex(State())

    /// How many times anything was written down, photos included.
    var writeCount: Int { state.withLock { $0.writes } }

    /// Everything written down so far.
    var held: HouseholdPersistedState { state.withLock { $0.held } }

    func load() throws -> HouseholdPersistedState? { held }

    func apply(_ changes: HouseholdStoreChanges) throws {
        state.withLock { state in
            state.writes += 1
            if let meta = changes.meta { state.held.meta = meta }
            if let secrets = changes.secrets { state.held.secrets = secrets }
            for (name, row) in changes.rows { state.held.rows[name] = row }
            for (key, holding) in changes.holdings { state.held.holdings[key] = holding }
        }
    }

    func photo(digest: Data) -> Data? { nil }
    func savePhoto(_ photo: Data, digest: Data) throws { state.withLock { $0.writes += 1 } }
}

/// One device with a refresher on it.
@MainActor
final class HouseholdRefresherDevice {
    let label: String
    let member: HouseholdMemberID
    let identity: TestHouseholdIdentity
    let clock: HouseholdRefresherClock
    let gate = HouseholdRunGate()
    let carrier: HouseholdRefresherCarrier
    let account = HouseholdRefresherAccount()
    let store: HouseholdRefresherStore
    let session: HouseholdSession
    let refresher: HouseholdRefresher
    private(set) var reports: [HouseholdRefreshReport] = []

    /// Puts a refresher on a device of the simulated household, as its launch would. `replica` is
    /// given where the device starts from what it wrote down.
    init(_ phone: SimPhone, replica: HouseholdReplica, cloud: HouseholdFakeCloud, clock: HouseholdRefresherClock,
         store: HouseholdRefresherStore = HouseholdRefresherStore(), resumed: Bool = true) {
        self.store = store
        label = phone.label
        member = phone.member
        identity = phone.identity
        self.clock = clock
        carrier = HouseholdRefresherCarrier(cloud: cloud, member: phone.member.bytes, client: phone.label + ".driven")
        session = HouseholdSession(replica: replica, identity: phone.identity, transport: carrier, store: store,
                                   mayRun: { [gate] in gate.mayRun })
        refresher = HouseholdRefresher(session: session, gate: gate, account: account, now: { clock.now },
                                       sleep: { try await clock.sleep($0) })
        refresher.onRefreshed = { [weak self] in self?.reports.append($0) }
        if resumed { refresher.resume() }
    }

    var replica: HouseholdReplica { get async { await session.replica } }

    /// The person ticks a line, and the refresher hears of it. Returns the line.
    @discardableResult
    func edit(_ text: String = "milk", item: HouseholdItemID = .random()) async throws -> HouseholdItemID {
        let at = clock.now
        try await session.edit { try $0.putJoint(.grocery, item: item, body: Data(text.utf8), now: at) }
        refresher.didEdit()
        return item
    }

    /// The texts of the lines this device shows.
    func lines() async -> [String] {
        await session.replica.visibleRows(of: .grocery).map { String(decoding: $0.row.body, as: UTF8.self) }.sorted()
    }

    /// Whether nothing happens by itself before the clock moves or a held call is let go.
    var isCalm: Bool {
        (refresher.isIdle || carrier.isHeld || account.isHeld)
    }
}

/// A clock and the devices that hang on it.
@MainActor
final class HouseholdRefresherStage {
    let house: SimHouse
    let clock: HouseholdRefresherClock
    private(set) var devices: [HouseholdRefresherDevice] = []
    /// Called after each step of the clock, once everything is calm.
    var afterStep: (@MainActor () async -> Void)?

    /// A household of these phones, settled, on a clock of its own.
    init(_ labels: [String]) async throws {
        house = SimHouse()
        try await house.foundHousehold(labels)
        guard await house.settle(labels) != nil else { throw HouseholdEditError.invalid }
        clock = HouseholdRefresherClock(now: await house.now)
    }

    /// Puts a refresher on one of them.
    func device(_ label: String, resumed: Bool = true) async -> HouseholdRefresherDevice {
        let phone = await house.phone(label)
        let device = HouseholdRefresherDevice(phone, replica: await phone.replica, cloud: house.cloud, clock: clock, resumed: resumed)
        devices.append(device)
        return device
    }

    /// Starts a device again from what it has written down, as a launch does.
    func relaunch(_ device: HouseholdRefresherDevice) async throws -> HouseholdRefresherDevice {
        device.refresher.stop(.agePause)
        await settle()
        devices.removeAll { $0 === device }
        let restored = try HouseholdReplica(restoring: device.store.held)
        let phone = await house.phone(device.label)
        let again = HouseholdRefresherDevice(phone, replica: restored, cloud: house.cloud, clock: clock, store: device.store)
        devices.append(again)
        return again
    }

    /// Lets everything that can happen without the clock happen.
    func settle() async {
        var calm = 0
        for turn in 1 ... 1_000_000 {
            await Task.yield()
            // Every wait a refresher holds is one the clock holds, and the other way round: a wait that
            // has ended or was cancelled, and whose task has not run yet, is seen here.
            let held = devices.reduce(0) { $0 + $1.refresher.waitCount }
            if devices.allSatisfy(\.isCalm), held == clock.waitCount {
                calm += 1
                if calm >= 25 { return }
            } else {
                calm = 0
            }
            // Only to leave a busy machine's other threads their turn: nothing here hangs on how long it is.
            if turn > 2_000, turn.isMultiple(of: 20) { try? await Task.sleep(for: .milliseconds(1)) }
        }
        Issue.record("the refresher never came to rest")
    }

    /// Moves the clock, one wait at a time.
    func advance(_ seconds: TimeInterval) async {
        let limit = clock.now.addingTimeInterval(seconds)
        await settle()
        for _ in 0 ..< 20_000 {
            guard clock.stepToNextWait(noLaterThan: limit) else { break }
            await settle()
            await afterStep?()
        }
        clock.set(limit)
        await settle()
    }
}
