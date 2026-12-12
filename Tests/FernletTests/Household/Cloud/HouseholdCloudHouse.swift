@testable import CloudKitSync
import FernletDomainModel
@testable import FernletHousehold
import Foundation
import Synchronization
import Testing

/// What one device's carrier and keeper remember, in memory, so a test can end the process and begin it
/// again, or look.
nonisolated final class HouseholdMemoryCloudFiles: HouseholdCloudStateKeeping, HouseholdGoingRecordKeeping {
    private struct Held {
        var state: HouseholdCloudState?
        var going: HouseholdGoingRecord?
        var refusesToSave = false
    }

    private let held = Mutex(Held())

    func load() -> HouseholdCloudState? { held.withLock { $0.state } }
    func save(_ state: HouseholdCloudState) -> Bool {
        held.withLock {
            guard !$0.refusesToSave else { return false }
            $0.state = state
            return true
        }
    }

    func wipe() -> Bool {
        held.withLock { $0 = Held() }
        return true
    }

    func loadGoing() -> HouseholdGoingRecord? { held.withLock { $0.going } }
    func saveGoing(_ record: HouseholdGoingRecord?) -> Bool {
        held.withLock { $0.going = record }
        return true
    }

    func setRefusesToSave(_ refuses: Bool) { held.withLock { $0.refusesToSave = refuses } }
}

/// The Delete Everything records of one device, in memory.
nonisolated final class HouseholdMemoryWipes: HouseholdWipeRecordKeeping {
    private let held = Mutex<[HouseholdWipeRecord]>([])

    func load() -> [HouseholdWipeRecord] { held.withLock { $0 } }
    func save(_ records: [HouseholdWipeRecord]) -> Bool {
        held.withLock { $0 = records }
        return true
    }
}

/// A clock a test owns, read from anywhere.
final class HouseholdTestClock: Sendable {
    private let held: Mutex<Date>

    init(_ start: Date) { held = Mutex(start) }

    var now: Date { held.withLock { $0 } }
    func advance(_ seconds: TimeInterval) { held.withLock { $0 += seconds } }
}

/// A switch a test owns, read from anywhere.
final class HouseholdTestSwitch: Sendable {
    private let held = Mutex(true)

    var isOn: Bool { held.withLock { $0 } }
    func set(_ isOn: Bool) { held.withLock { $0 = isOn } }
}

/// One simulated device over the real carrier and keeper and a fake iCloud.
struct CloudPhone: Sendable {
    let label: String
    let account: String
    let member: HouseholdMemberID
    let identity: TestHouseholdIdentity
    let session: HouseholdSession
    let transport: HouseholdCloudTransport
    let keeper: HouseholdCloudAccountKeeper
    let files: HouseholdMemoryCloudFiles
    let wipes: HouseholdMemoryWipes
    let store: HouseholdMemoryStore
    /// `mayRun` and `mayContinue` of this device.
    let gate: HouseholdTestSwitch
    /// How far this device's clock is from the house's.
    let clock: HouseholdTestClock

    var replica: HouseholdReplica { get async { await session.replica } }
    /// The zone this person's shelf is in, as the servers name it.
    func shelf() async -> HouseholdCloudZone { HouseholdCloudZone(name: await replica.ownZoneNames.shelf, owner: account) }
}

/// A household's store in memory, as much of it as a session asks for.
final class HouseholdMemoryStore: HouseholdStoring {
    private struct Held {
        var state: HouseholdPersistedState?
        var photos: [Data: Data] = [:]
        var refusesToSave = false
    }

    private let held = Mutex(Held())

    /// The store refuses to write, as it does while the phone is locked.
    struct Locked: Error {}

    func load() throws -> HouseholdPersistedState? { held.withLock { $0.state } }
    func apply(_ changes: HouseholdStoreChanges) throws {
        try held.withLock { held throws(Locked) in
            guard !held.refusesToSave else { throw Locked() }
            var state = held.state ?? HouseholdPersistedState(meta: Data(), secrets: Data(), rows: [:], holdings: [:])
            if let meta = changes.meta { state.meta = meta }
            if let secrets = changes.secrets { state.secrets = secrets }
            for (name, bytes) in changes.rows { state.rows[name] = bytes }
            for (key, holding) in changes.holdings { state.holdings[key] = holding }
            held.state = state
        }
    }

    func photo(digest: Data) -> Data? { held.withLock { $0.photos[digest] } }
    func savePhoto(_ photo: Data, digest: Data) throws { held.withLock { $0.photos[digest] = photo } }
    func setRefusesToSave(_ refuses: Bool) { held.withLock { $0.refusesToSave = refuses } }
}

/// A household of simulated devices over the real carrier and one fake iCloud, with clocks the test owns.
actor CloudHouse {
    let cloud: HouseholdFakeICloud
    let settings: HouseholdCloudSettings
    private(set) var phones: [String: CloudPhone] = [:]
    private(set) var now = Date(timeIntervalSince1970: 1_800_000_000)

    init(settings: HouseholdCloudSettings = HouseholdCloudSettings(),
         icloud: @escaping @Sendable (inout HouseholdFakeSettings) -> Void = { _ in }) async {
        self.settings = settings
        cloud = HouseholdFakeICloud(serverNow: Date(timeIntervalSince1970: 1_800_000_000))
        await cloud.set(icloud)
    }

    func advance(_ seconds: TimeInterval) async {
        now += seconds
        await cloud.advance(seconds)
        for phone in phones.values { phone.clock.advance(seconds) }
    }

    func advance(days: Double) async { await advance(days * 86_400) }

    func phone(_ label: String) -> CloudPhone {
        guard let phone = phones[label] else { preconditionFailure("no phone \(label)") }
        return phone
    }

    /// Sets a device's clock wrong by this many seconds (negative is behind).
    func setClockOffset(_ label: String, seconds: TimeInterval) { phone(label).clock.advance(seconds) }

    private func parts(_ label: String, account: String, files: HouseholdMemoryCloudFiles, wipes: HouseholdMemoryWipes,
                       gate: HouseholdTestSwitch, clock: HouseholdTestClock) async -> (HouseholdCloudTransport, HouseholdCloudAccountKeeper) {
        await cloud.addAccount(account)
        let database = await cloud.database(label, account: account)
        let cloud = self.cloud
        let tag: @Sendable () -> String? = { nil }
        _ = cloud
        let keeper = HouseholdCloudAccountKeeper(database: database, settings: settings, goings: files, wipes: wipes,
                                                 now: { clock.now }, accountTag: tag, mayContinue: { gate.isOn })
        let transport = HouseholdCloudTransport(database: database, settings: settings, keeper: files, shelfDeleter: keeper,
                                                now: { clock.now }, accountTag: tag, mayContinue: { gate.isOn })
        return (transport, keeper)
    }

    /// Founds a household on a new device. Its shelf is made by its first refresh.
    @discardableResult
    func found(_ label: String, account: String? = nil) async throws -> CloudPhone {
        let identity = TestHouseholdIdentity()
        let draft = try HouseholdFoundingDraft(keys: identity.keys, access: nil, now: now)
        let replica = try await identity.found(draft)
        return await register(label, account: account ?? "_acc-\(label)", member: draft.member, identity: identity, replica: replica)
    }

    /// Adds a new device in person, hosted by `host`: the hand-over, the newcomer's empty shelf, their
    /// consent with the way in, and the signed statement handed back. `as` is the member id of a person
    /// who comes back, or brings a further device (then the host is one of their own).
    @discardableResult
    func join(_ label: String, host hostLabel: String, as existing: HouseholdMemberID? = nil, account: String? = nil,
              withoutShelf: Bool = false, identity given: TestHouseholdIdentity? = nil) async throws -> CloudPhone {
        let host = phone(hostLabel)
        let identity = given ?? TestHouseholdIdentity()
        let member = existing ?? HouseholdMemberID(firstPhone: identity.keys.signing)
        let account = account ?? "_acc-\(label)"
        var replica = try HouseholdReplica(joining: await host.session.replica.handover(), me: member, device: identity.keys, now: now)
        let files = HouseholdMemoryCloudFiles(), wipes = HouseholdMemoryWipes(), gate = HouseholdTestSwitch()
        let clock = HouseholdTestClock(now)
        let (transport, keeper) = await parts(label, account: account, files: files, wipes: wipes, gate: gate, clock: clock)
        let isFurther = member == host.member
        let current = await host.session.replica.roster.view.access(for: member)
        let access = withoutShelf ? nil : isFurther ? current : await transport.prepareShelf(replica.ownZoneNames)
        let at = host.clock.now
        let request = try await host.session.edit { replica in
            try replica.makeAddRequest(member: member, keys: identity.keys, access: access, now: at)
        }
        let consent = try await identity.consent(to: request)
        let statement = try await host.session.completeAdd(request, consent: consent)
        replica.take(handedOver: [statement.bytes], now: now)
        let store = HouseholdMemoryStore()
        let session = HouseholdSession(replica: replica, identity: identity, transport: transport, store: store, mayRun: { gate.isOn })
        let phone = CloudPhone(label: label, account: account, member: member, identity: identity, session: session, transport: transport,
                               keeper: keeper, files: files, wipes: wipes, store: store, gate: gate, clock: clock)
        phones[label] = phone
        return phone
    }

    private func register(_ label: String, account: String, member: HouseholdMemberID, identity: TestHouseholdIdentity,
                          replica: HouseholdReplica) async -> CloudPhone {
        let files = HouseholdMemoryCloudFiles(), wipes = HouseholdMemoryWipes(), gate = HouseholdTestSwitch()
        let clock = HouseholdTestClock(now)
        let (transport, keeper) = await parts(label, account: account, files: files, wipes: wipes, gate: gate, clock: clock)
        let store = HouseholdMemoryStore()
        let session = HouseholdSession(replica: replica, identity: identity, transport: transport, store: store, mayRun: { gate.isOn })
        let phone = CloudPhone(label: label, account: account, member: member, identity: identity, session: session, transport: transport,
                               keeper: keeper, files: files, wipes: wipes, store: store, gate: gate, clock: clock)
        phones[label] = phone
        return phone
    }

    /// Ends a device's process and begins it again from what it wrote down.
    @discardableResult
    func restart(_ label: String) async throws -> CloudPhone {
        let old = phone(label)
        guard let state = try old.store.load() else { throw HouseholdMemoryStore.Locked() }
        let (transport, keeper) = await parts(label, account: old.account, files: old.files, wipes: old.wipes, gate: old.gate, clock: old.clock)
        let gate = old.gate
        let session = HouseholdSession(replica: try HouseholdReplica(restoring: state), identity: old.identity, transport: transport,
                                       store: old.store, mayRun: { gate.isOn })
        let phone = CloudPhone(label: label, account: old.account, member: old.member, identity: old.identity, session: session,
                               transport: transport, keeper: keeper, files: old.files, wipes: old.wipes, store: old.store,
                               gate: old.gate, clock: old.clock)
        phones[label] = phone
        return phone
    }

    /// Refreshes the named devices in order, `rounds` times, as an opened Fernlet does: again at once
    /// while there is more to come. Returns the last report of each.
    @discardableResult
    func refresh(_ labels: [String], rounds: Int = 1, sending: HouseholdSending = .everything) async -> [String: HouseholdRefreshReport] {
        var last: [String: HouseholdRefreshReport] = [:]
        for _ in 0 ..< rounds {
            for label in labels {
                let phone = phone(label)
                for _ in 0 ..< 40 {
                    let report = await phone.session.refresh(now: phone.clock.now, sending: sending)
                    last[label] = report
                    guard report.moreComing else { break }
                }
            }
        }
        return last
    }

    /// Founds a household on the first label and adds the rest in person, then lets everything settle.
    func foundHousehold(_ labels: [String], rounds: Int = 3) async throws {
        guard let first = labels.first else { return }
        try await found(first)
        await refresh([first])
        for label in labels.dropFirst() { try await join(label, host: first) }
        await refresh(labels, rounds: rounds)
    }

    func put(_ label: String, _ kind: HouseholdKnownKind, _ item: HouseholdItemID, _ text: String, photo: Data? = nil) async throws {
        let phone = phone(label)
        try await phone.session.put(kind, item: item, body: Data(text.utf8), photo: photo, now: phone.clock.now)
    }

    func remove(_ label: String, _ kind: HouseholdKnownKind, _ item: HouseholdItemID) async throws {
        let phone = phone(label)
        try await phone.session.remove(kind, item: item, now: phone.clock.now)
    }

    func putJoint(_ label: String, _ kind: HouseholdKnownKind, _ item: HouseholdItemID, _ text: String) async throws {
        let at = phone(label).clock.now
        try await phone(label).session.edit { try $0.putJoint(kind, item: item, body: Data(text.utf8), now: at) }
    }

    func removeJoint(_ label: String, _ kind: HouseholdKnownKind, _ item: HouseholdItemID) async throws {
        let at = phone(label).clock.now
        try await phone(label).session.edit { try $0.removeJoint(kind, item: item, now: at) }
    }

    func leave(_ label: String) async throws {
        let phone = phone(label)
        try await phone.session.leave(now: phone.clock.now)
        await refresh([label])
    }

    /// The bodies a device shows for one kind, as text, sorted.
    func texts(_ label: String, _ kind: HouseholdKnownKind) async -> [String] {
        await phone(label).session.replica.visibleRows(of: kind).map { String(decoding: $0.row.body, as: UTF8.self) }.sorted()
    }

    /// What a device shows: the bytes of every visible row by record name, roster statements that count.
    func shown(_ label: String) async -> [String: Data] {
        let replica = await phone(label).session.replica
        let counting = replica.roster.view.validStatements
        var out: [String: Data] = [:]
        for kind in HouseholdKnownKind.allCases where kind != .keyWrap && kind != .device {
            for visible in replica.visibleRows(of: kind) {
                if kind == .roster, !counting.contains(visible.row.header.item) { continue }
                out[visible.name] = visible.row.bytes
            }
        }
        return out
    }

    func members(_ label: String) async -> [HouseholdMemberID] { await phone(label).session.replica.roster.view.currentMembers }

    func status(_ label: String) async -> HouseholdStatus { await phone(label).session.replica.status }

    /// Whether the named devices show the same and believe the same people are in.
    func agree(_ labels: [String]) async -> Bool {
        guard let first = labels.first else { return true }
        let want = await shown(first)
        let people = await members(first)
        for label in labels.dropFirst() {
            if await shown(label) != want { return false }
            if await members(label) != people { return false }
        }
        return true
    }

    /// Refreshes the named devices until a whole round stores nothing anywhere. Returns the rounds it
    /// took, or `nil` when `limit` were not enough.
    func settle(_ labels: [String], limit: Int = 10) async -> Int? {
        for round in 0 ..< limit {
            let before = await cloud.everythingEverStored().count
            await refresh(labels)
            if await cloud.everythingEverStored().count == before { return round }
        }
        return nil
    }

    /// One person meets another and hands over every roster statement they hold, as signed.
    func handOverRoster(from label: String, to other: String) async throws {
        let rows = await phone(label).session.replica.roster.statements.values.map(\.row.bytes)
        let at = phone(other).clock.now
        _ = try await phone(other).session.edit { $0.take(handedOver: rows, now: at) }
    }

    /// Who is on the share of a device's person, by account.
    func readers(of label: String) async -> Set<String> {
        Set((await cloud.participants(of: await phone(label).shelf()) ?? [:]).keys)
    }
}
