// HouseholdCarrierBench.swift
// What the tests of the carrier by itself share: people, each with devices whose carrier runs over one
// fake iCloud, driven by plans made by hand. No core session, no keys, no rows: records are made-up
// names and bytes, so what is tested is what the carrier hands over and nothing above it.

@testable import CloudKitSync
import FernletDomainModel
import Foundation
import Synchronization
import Testing

// MARK: - A device's line to iCloud, watched

/// A device's connection that can be cut off by its own gate after a number of requests, notes what was
/// asked afterwards all the same, and lets a test do something just after a request was answered.
final class CarrierLine: HouseholdCloudDatabase {
    private struct Held {
        var made: [HouseholdFakeCall] = []
        var stopAfter: Int?
        var late: [String] = []
        var afterwards: [(call: HouseholdFakeCall, skipping: Int, action: @Sendable () async -> Void)] = []
    }

    let inner: HouseholdFakeDatabase
    /// What the carrier asks before every request.
    let gate: HouseholdTestSwitch
    private let held = Mutex(Held())

    init(_ inner: HouseholdFakeDatabase, gate: HouseholdTestSwitch) {
        self.inner = inner
        self.gate = gate
    }

    /// Requests made since the test last set or opened the gate.
    var made: [HouseholdFakeCall] { held.withLock { $0.made } }
    /// What was asked after the gate closed, each with what came before it.
    var late: [String] { held.withLock { $0.late } }

    /// Closes the gate once `count` requests have been made from now on.
    func stop(after count: Int) {
        held.withLock { $0 = Held(stopAfter: count) }
        gate.set(count > 0)
    }

    /// Opens the gate for good.
    func goOn() {
        held.withLock { $0 = Held() }
        gate.set(true)
    }

    /// Does something, once, as soon as a call of a kind has been answered, `skipping` so many first.
    func after(_ call: HouseholdFakeCall, skipping: Int = 0, _ action: @escaping @Sendable () async -> Void) {
        held.withLock { $0.afterwards.append((call, skipping, action)) }
    }

    private func begin(_ call: HouseholdFakeCall) {
        let isOpen = gate.isOn
        held.withLock {
            if !isOpen { $0.late.append("\($0.made.last?.rawValue ?? "nothing") then \(call.rawValue)") }
            $0.made.append(call)
        }
    }

    private func end(_ call: HouseholdFakeCall) async {
        let action: (@Sendable () async -> Void)? = held.withLock { held in
            guard let index = held.afterwards.firstIndex(where: { $0.call == call }) else { return nil }
            guard held.afterwards[index].skipping == 0 else {
                held.afterwards[index].skipping -= 1
                return nil
            }
            return held.afterwards.remove(at: index).action
        }
        await action?()
        if held.withLock({ $0.stopAfter != nil && $0.made.count >= $0.stopAfter ?? 0 }) { gate.set(false) }
    }

    private func watched<T: Sendable>(_ call: HouseholdFakeCall,
                                      _ work: () async throws(HouseholdCloudError) -> T) async throws(HouseholdCloudError) -> T {
        begin(call)
        do throws(HouseholdCloudError) {
            let result = try await work()
            await end(call)
            return result
        } catch {
            await end(call)
            throw error
        }
    }

    func account() async -> HouseholdCloudAccount {
        begin(.account)
        let result = await inner.account()
        await end(.account)
        return result
    }

    func ownZoneNames() async throws(HouseholdCloudError) -> Set<String> {
        try await watched(.ownZoneNames) { () async throws(HouseholdCloudError) in try await inner.ownZoneNames() }
    }

    func makeOwnZone(_ name: String) async throws(HouseholdCloudError) {
        try await watched(.makeOwnZone) { () async throws(HouseholdCloudError) in try await inner.makeOwnZone(name) }
    }

    func deleteOwnZone(_ name: String) async throws(HouseholdCloudError) {
        try await watched(.deleteOwnZone) { () async throws(HouseholdCloudError) in try await inner.deleteOwnZone(name) }
    }

    func page(of zone: HouseholdCloudZone, since position: Data?, namesOnly: Bool) async throws(HouseholdCloudError) -> HouseholdCloudPage {
        try await watched(.page) { () async throws(HouseholdCloudError) in
            try await inner.page(of: zone, since: position, namesOnly: namesOnly)
        }
    }

    func marks(of names: [String], in zone: HouseholdCloudZone) async throws(HouseholdCloudError) -> [HouseholdCloudRecord] {
        try await watched(.marks) { () async throws(HouseholdCloudError) in try await inner.marks(of: names, in: zone) }
    }

    func save(_ records: [HouseholdCloudSave], removing names: [String], in ownZone: String,
              parent: String?) async throws(HouseholdCloudError) -> HouseholdCloudSaveResult {
        try await watched(.save) { () async throws(HouseholdCloudError) in
            try await inner.save(records, removing: names, in: ownZone, parent: parent)
        }
    }

    func share(on ownZone: String, shape: HouseholdShelfShape) async throws(HouseholdCloudError) -> HouseholdCloudShare? {
        try await watched(.share) { () async throws(HouseholdCloudError) in try await inner.share(on: ownZone, shape: shape) }
    }

    func makeShare(on ownZone: String, shape: HouseholdShelfShape, openToLink: Bool) async throws(HouseholdCloudError) -> HouseholdCloudShare {
        try await watched(.makeShare) { () async throws(HouseholdCloudError) in
            try await inner.makeShare(on: ownZone, shape: shape, openToLink: openToLink)
        }
    }

    func changeShare(on ownZone: String, shape: HouseholdShelfShape,
                     _ change: HouseholdCloudShareChange) async throws(HouseholdCloudError) -> HouseholdCloudShareResult {
        try await watched(.changeShare) { () async throws(HouseholdCloudError) in
            try await inner.changeShare(on: ownZone, shape: shape, change)
        }
    }

    func join(link: String, expecting zone: HouseholdCloudZone) async throws(HouseholdCloudError) {
        try await watched(.join) { () async throws(HouseholdCloudError) in try await inner.join(link: link, expecting: zone) }
    }

    func sharedZoneChanges(since position: Data?) async throws(HouseholdCloudError) -> HouseholdCloudZoneChanges {
        try await watched(.sharedZoneChanges) { () async throws(HouseholdCloudError) in
            try await inner.sharedZoneChanges(since: position)
        }
    }

    func sharedZones() async throws(HouseholdCloudError) -> Set<HouseholdCloudZone> {
        try await watched(.sharedZones) { () async throws(HouseholdCloudError) in try await inner.sharedZones() }
    }

    func leave(_ zone: HouseholdCloudZone, shape: HouseholdShelfShape) async throws(HouseholdCloudError) {
        try await watched(.leave) { () async throws(HouseholdCloudError) in try await inner.leave(zone, shape: shape) }
    }

    func saveSubscriptions(_ subscriptions: [HouseholdCloudSubscription]) async throws(HouseholdCloudError) {
        try await watched(.saveSubscriptions) { () async throws(HouseholdCloudError) in
            try await inner.saveSubscriptions(subscriptions)
        }
    }

    func removeSubscriptions(shared: [String], own: [String]) async throws(HouseholdCloudError) {
        try await watched(.removeSubscriptions) { () async throws(HouseholdCloudError) in
            try await inner.removeSubscriptions(shared: shared, own: own)
        }
    }
}

/// The account's tag as a device reads it, which a test changes.
final class CarrierTag: Sendable {
    private let held = Mutex<String?>(nil)

    var value: String? { held.withLock { $0 } }
    func set(_ tag: String?) { held.withLock { $0 = tag } }
}

/// The calls that change something in iCloud.
let carrierWrites: Set<HouseholdFakeCall> = [.makeOwnZone, .deleteOwnZone, .save, .makeShare, .changeShare, .join, .leave,
                                             .saveSubscriptions, .removeSubscriptions]

// MARK: - A device

/// One device of one person, its carrier and what it wrote down. No core.
struct CarrierDevice: Sendable {
    let label: String
    let account: String
    let member: Data
    let zones: HouseholdOwnZoneNames
    let settings: HouseholdCloudSettings
    let cloud: HouseholdFakeICloud
    let line: CarrierLine
    let files: HouseholdMemoryCloudFiles
    let clock: HouseholdTestClock
    let tag: CarrierTag
    let deleter: CarrierDeleter
    let transport: HouseholdCloudTransport

    /// The first zone of this person's shelf, as the servers name it.
    var shelf: HouseholdCloudZone { HouseholdCloudZone(name: zones.shelf, owner: account) }
    /// The drawer.
    var drawer: HouseholdCloudZone { HouseholdCloudZone(name: zones.drawer, owner: account) }

    /// How this person's shelf is reached, as the servers have it. `nil` while it is not shared.
    func wayIn(_ zone: HouseholdCloudZone? = nil) async -> Data? {
        let at = zone ?? shelf
        guard let share = await cloud.share(of: at) else { return nil }
        return HouseholdCloudWayIn(owner: account, zone: at.name, link: share.link)?.bytes
    }

    /// This person as others' plans name them.
    func peer() async -> HouseholdShelfPeer { HouseholdShelfPeer(member: member, access: await wayIn()) }

    /// A plan of this person's.
    func plan(readers: [HouseholdShelfPeer] = [], shelves: [HouseholdShelfPeer] = []) -> HouseholdTransportPlan {
        HouseholdTransportPlan(ownMember: member, readers: readers, shelves: shelves, ownZones: zones)
    }

    /// Reads, and says it was written down.
    @discardableResult
    func read(_ plan: HouseholdTransportPlan) async -> HouseholdFetchResult {
        let result = await transport.fetch(plan)
        await transport.settle()
        return result
    }

    /// Reads nobody else's.
    @discardableResult
    func read() async -> HouseholdFetchResult { await read(plan()) }

    /// Reads with a changed plan.
    @discardableResult
    func read(shelves: [HouseholdShelfPeer] = [], _ change: (inout HouseholdTransportPlan) -> Void) async -> HouseholdFetchResult {
        var plan = plan(shelves: shelves)
        change(&plan)
        return await read(plan)
    }

    /// The end of this process and the beginning of the next, with what was written down.
    func restarted() -> CarrierDevice {
        let line = CarrierLine(line.inner, gate: self.line.gate)
        return CarrierDevice(label: label, account: account, member: member, zones: zones, settings: settings, cloud: cloud, line: line,
                             files: files, clock: clock, tag: tag, deleter: deleter,
                             transport: Self.carrier(line, settings, files, clock, tag, deleter))
    }

    static func carrier(_ line: CarrierLine, _ settings: HouseholdCloudSettings, _ files: HouseholdMemoryCloudFiles,
                        _ clock: HouseholdTestClock, _ tag: CarrierTag, _ deleter: CarrierDeleter) -> HouseholdCloudTransport {
        let gate = line.gate
        return HouseholdCloudTransport(database: line, settings: settings, keeper: files, shelfDeleter: deleter,
                                       now: { clock.now }, accountTag: { tag.value }, mayContinue: { gate.isOn })
    }
}

/// Stands in for the account's keeper: says what a test tells it to, and counts being asked.
final class CarrierDeleter: HouseholdShelfDeleting {
    private let held = Mutex((agrees: false, asked: [String]()))

    var asked: [String] { held.withLock { $0.asked } }
    func setAgrees(_ agrees: Bool) { held.withLock { $0.agrees = agrees } }
    func deleteShelfAfterGoing(_ zone: String, ownZones: HouseholdOwnZoneNames, account: String) async -> Bool {
        held.withLock {
            $0.asked.append(zone)
            return $0.agrees
        }
    }
}

// MARK: - A home

/// People in one iCloud, with one clock the test moves.
struct CarrierHome: Sendable {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    let cloud: HouseholdFakeICloud
    let settings: HouseholdCloudSettings
    let clock: HouseholdTestClock

    init(_ settings: HouseholdCloudSettings = HouseholdCloudSettings(),
         icloud: @escaping @Sendable (inout HouseholdFakeSettings) -> Void = { _ in }) async {
        self.settings = settings
        clock = HouseholdTestClock(Self.start)
        cloud = HouseholdFakeICloud(serverNow: Self.start)
        await cloud.set(icloud)
    }

    /// A device of a person. `who` is the person: one digit, the same for every device of theirs.
    func device(_ label: String, _ who: Int, account: String? = nil) async -> CarrierDevice {
        let account = account ?? "_acc-\(who)"
        let line = CarrierLine(await cloud.database(label, account: account), gate: HouseholdTestSwitch())
        let files = HouseholdMemoryCloudFiles(), tag = CarrierTag(), deleter = CarrierDeleter()
        return CarrierDevice(label: label, account: account, member: Self.member(who), zones: Self.zones(who), settings: settings,
                             cloud: cloud, line: line, files: files, clock: clock, tag: tag, deleter: deleter,
                             transport: CarrierDevice.carrier(line, settings, files, clock, tag, deleter))
    }

    /// Moves every clock.
    func advance(_ seconds: TimeInterval) async {
        clock.advance(seconds)
        await cloud.advance(seconds)
    }

    /// Two people who have each made a shelf, let the other in, and read it.
    func pair() async -> (rae: CarrierDevice, sam: CarrierDevice) {
        let rae = await device("rae-phone", 1)
        let sam = await device("sam-phone", 2)
        await introduce([rae, sam])
        return (rae, sam)
    }

    /// Makes everybody's shelf, lets everybody in everywhere, and has everybody read everybody once.
    func introduce(_ people: [CarrierDevice]) async {
        for person in people { await person.read() }
        for person in people {
            var others: [HouseholdShelfPeer] = []
            for other in people where other.member != person.member { others.append(await other.peer()) }
            await person.transport.arrange(person.plan(readers: others))
        }
        for person in people {
            var others: [HouseholdShelfPeer] = []
            for other in people where other.member != person.member { others.append(await other.peer()) }
            await person.read(person.plan(shelves: others))
        }
        for person in people {
            let others = people.filter { $0.member != person.member }.map(\.account)
            #expect(await cloud.sharedZones(of: person.account).count == others.count)
        }
    }

    /// Puts a record on a shelf as nobody's device.
    func put(_ number: Int, _ text: String, on device: CarrierDevice) async {
        await cloud.plant(Self.name(number), payload: Data(text.utf8), parent: Self.parent(device.settings), in: device.shelf)
    }

    /// Takes one off.
    func takeOff(_ number: Int, from device: CarrierDevice) async {
        await cloud.forceDeleteRecord(Self.name(number), in: device.shelf)
    }

    static func parent(_ settings: HouseholdCloudSettings) -> String? {
        settings.shape == .rootRecord ? HouseholdCloudLimits.birthName : nil
    }

    static func member(_ who: Int) -> Data { Data(repeating: UInt8(who), count: 16) }

    /// A record's name, as the core's are.
    static func name(_ number: Int) -> String {
        let digits = String(number, radix: 16)
        return String(repeating: "0", count: 64 - digits.count) + digits
    }

    static func zones(_ who: Int, moved: Int = 0) -> HouseholdOwnZoneNames {
        let digits = { (kind: Int) in String(format: "%02x%02x", who, kind) + String(repeating: "0", count: 28) }
        return HouseholdOwnZoneNames(shelf: "hh-" + digits(0), movedShelves: (0 ..< moved).map { "hh-" + digits($0 + 1) },
                                     drawer: "ho-" + digits(0xd0), blocks: "hb-" + digits(0xb0))
    }

    /// A record as the core would save it.
    static func record(_ number: Int, _ text: String, photo: String? = nil, tag: String? = nil, way: Bool = false) -> HouseholdSealedRecord {
        HouseholdSealedRecord(name: name(number), payload: Data(text.utf8), photo: photo.map { Data($0.utf8) }, changeTag: tag, showsTheWay: way)
    }
}

// MARK: - Looking at answers

extension HouseholdShelfChanges {
    /// Names handed over, by number.
    var numbers: [Int] { changed.compactMap { Int($0.name, radix: 16) } }
    /// Names said to be gone, by number.
    var removedNumbers: [Int] { removedNames.compactMap { Int($0, radix: 16) } }
    /// Names handed over in earlier parts, by number.
    var earlierNumbers: [Int] { namesInEarlierParts.compactMap { Int($0, radix: 16) } }
    /// What was handed over, as text.
    var texts: [String] { changed.map { String(decoding: $0.payload, as: UTF8.self) } }
    /// Whether it is gone, whatever the reason.
    var isGone: Bool {
        if case .gone = state { return true }
        return false
    }
}

extension HouseholdFetchResult {
    /// What was said of somebody.
    func of(_ device: CarrierDevice) -> HouseholdShelfChanges? { others.first { $0.member == device.member } }
    /// The ids answered, in order.
    var answered: [Data] { others.map(\.member) }
}
