// HouseholdAccountTestSupport.swift
// Two devices of one person, their account and what is in it, for the tests of what is done once for a
// whole account: listening, going, the shelf's deletion and Delete Everything. Over the fake iCloud, with
// a tap on each device's requests so that a test can fail, lose or interrupt any single one of them.

@testable import CloudKitSync
import FernletDomainModel
import Foundation
import Synchronization
import Testing

/// Counts one device's requests, from 1, and does to each what the test says.
final class HouseholdRequestTap: Sendable {
    private struct Held {
        var calls: [HouseholdFakeCall] = []
        var failures: [Int: HouseholdCloudError] = [:]
        var lost: Set<Int> = []
        var hooks: [Int: @Sendable () async -> Void] = [:]
        var refused: [HouseholdFakeCall: HouseholdCloudError] = [:]
        var failingKinds: [HouseholdFakeCall: (occurrence: Int, error: HouseholdCloudError)] = [:]
    }

    private let held = Mutex(Held())

    /// Every request since the last ``reset()``.
    var calls: [HouseholdFakeCall] { held.withLock { $0.calls } }
    /// Forgets the requests and everything asked for.
    func reset() { held.withLock { $0 = Held() } }
    /// Fails request `number` without carrying it out.
    func fail(_ number: Int, with error: HouseholdCloudError = .unreachable) { held.withLock { $0.failures[number] = error } }
    /// Carries request `number` out and says the network failed.
    func lose(_ number: Int) { held.withLock { _ = $0.lost.insert(number) } }
    /// Does something just before request `number` is carried out.
    func at(_ number: Int, _ action: @escaping @Sendable () async -> Void) { held.withLock { $0.hooks[number] = action } }
    /// Fails the `occurrence`th request of a kind (from 1), without carrying it out.
    func fail(_ call: HouseholdFakeCall, occurrence: Int, with error: HouseholdCloudError = .unreachable) {
        held.withLock { $0.failingKinds[call] = (occurrence, error) }
    }
    /// Refuses every request of a kind, until ``reset()``.
    func refuse(_ call: HouseholdFakeCall, with error: HouseholdCloudError = .refused(code: 10)) { held.withLock { $0.refused[call] = error } }

    fileprivate func ask(_ call: HouseholdFakeCall) async throws(HouseholdCloudError) -> Int {
        let (number, hook, failure) = held.withLock { held -> (Int, (@Sendable () async -> Void)?, HouseholdCloudError?) in
            held.calls.append(call)
            let number = held.calls.count
            let kind = held.failingKinds[call].flatMap { failing in
                held.calls.filter { $0 == call }.count == failing.occurrence ? failing.error : nil
            }
            return (number, held.hooks[number], held.failures[number] ?? kind ?? held.refused[call])
        }
        await hook?()
        if let failure { throw failure }
        return number
    }

    fileprivate func answer(_ number: Int) throws(HouseholdCloudError) {
        guard held.withLock({ !$0.lost.contains(number) }) else { throw .unreachable }
    }
}

/// A device's connection with a tap on it.
nonisolated struct HouseholdTappedDatabase: HouseholdCloudDatabase {
    let inner: HouseholdFakeDatabase
    let tap: HouseholdRequestTap

    func account() async -> HouseholdCloudAccount {
        do {
            let number = try await tap.ask(.account)
            let found = await inner.account()
            try tap.answer(number)
            return found
        } catch {
            return .unknown
        }
    }

    func ownZoneNames() async throws(HouseholdCloudError) -> Set<String> {
        let number = try await tap.ask(.ownZoneNames)
        let found = try await inner.ownZoneNames()
        try tap.answer(number)
        return found
    }

    func makeOwnZone(_ name: String) async throws(HouseholdCloudError) {
        let number = try await tap.ask(.makeOwnZone)
        try await inner.makeOwnZone(name)
        try tap.answer(number)
    }

    func deleteOwnZone(_ name: String) async throws(HouseholdCloudError) {
        let number = try await tap.ask(.deleteOwnZone)
        try await inner.deleteOwnZone(name)
        try tap.answer(number)
    }

    func page(of zone: HouseholdCloudZone, since position: Data?,
              namesOnly: Bool) async throws(HouseholdCloudError) -> HouseholdCloudPage {
        let number = try await tap.ask(.page)
        let page = try await inner.page(of: zone, since: position, namesOnly: namesOnly)
        try tap.answer(number)
        return page
    }

    func marks(of names: [String], in zone: HouseholdCloudZone) async throws(HouseholdCloudError) -> [HouseholdCloudRecord] {
        let number = try await tap.ask(.marks)
        let marks = try await inner.marks(of: names, in: zone)
        try tap.answer(number)
        return marks
    }

    func save(_ records: [HouseholdCloudSave], removing names: [String], in ownZone: String,
              parent: String?) async throws(HouseholdCloudError) -> HouseholdCloudSaveResult {
        let number = try await tap.ask(.save)
        let result = try await inner.save(records, removing: names, in: ownZone, parent: parent)
        try tap.answer(number)
        return result
    }

    func share(on ownZone: String, shape: HouseholdShelfShape) async throws(HouseholdCloudError) -> HouseholdCloudShare? {
        let number = try await tap.ask(.share)
        let share = try await inner.share(on: ownZone, shape: shape)
        try tap.answer(number)
        return share
    }

    func makeShare(on ownZone: String, shape: HouseholdShelfShape,
                   openToLink: Bool) async throws(HouseholdCloudError) -> HouseholdCloudShare {
        let number = try await tap.ask(.makeShare)
        let share = try await inner.makeShare(on: ownZone, shape: shape, openToLink: openToLink)
        try tap.answer(number)
        return share
    }

    func changeShare(on ownZone: String, shape: HouseholdShelfShape,
                     _ change: HouseholdCloudShareChange) async throws(HouseholdCloudError) -> HouseholdCloudShareResult {
        let number = try await tap.ask(.changeShare)
        let result = try await inner.changeShare(on: ownZone, shape: shape, change)
        try tap.answer(number)
        return result
    }

    func join(link: String, expecting zone: HouseholdCloudZone) async throws(HouseholdCloudError) {
        let number = try await tap.ask(.join)
        try await inner.join(link: link, expecting: zone)
        try tap.answer(number)
    }

    func sharedZoneChanges(since position: Data?) async throws(HouseholdCloudError) -> HouseholdCloudZoneChanges {
        let number = try await tap.ask(.sharedZoneChanges)
        let changes = try await inner.sharedZoneChanges(since: position)
        try tap.answer(number)
        return changes
    }

    func sharedZones() async throws(HouseholdCloudError) -> Set<HouseholdCloudZone> {
        let number = try await tap.ask(.sharedZones)
        let zones = try await inner.sharedZones()
        try tap.answer(number)
        return zones
    }

    func leave(_ zone: HouseholdCloudZone, shape: HouseholdShelfShape) async throws(HouseholdCloudError) {
        let number = try await tap.ask(.leave)
        try await inner.leave(zone, shape: shape)
        try tap.answer(number)
    }

    func saveSubscriptions(_ subscriptions: [HouseholdCloudSubscription]) async throws(HouseholdCloudError) {
        let number = try await tap.ask(.saveSubscriptions)
        try await inner.saveSubscriptions(subscriptions)
        try tap.answer(number)
    }

    func removeSubscriptions(shared: [String], own: [String]) async throws(HouseholdCloudError) {
        let number = try await tap.ask(.removeSubscriptions)
        try await inner.removeSubscriptions(shared: shared, own: own)
        try tap.answer(number)
    }
}

/// An account's tag as a device reads it, which a test may change.
final class HouseholdTestTag: Sendable {
    private let held = Mutex<String?>(nil)

    var now: String? { held.withLock { $0 } }
    func set(_ tag: String?) { held.withLock { $0 = tag } }
}

/// One device: the real keeper and the real carrier over a tapped connection.
struct HouseholdAccountDevice: Sendable {
    let name: String
    let cloud: HouseholdFakeICloud
    let tap: HouseholdRequestTap
    let files: HouseholdMemoryCloudFiles
    let wipes: HouseholdMemoryWipes
    let clock: HouseholdTestClock
    let gate: HouseholdTestSwitch
    let tag: HouseholdTestTag
    let settings: HouseholdCloudSettings
    let keeper: HouseholdCloudAccountKeeper
    let transport: HouseholdCloudTransport

    /// A device's process, begun over what it wrote down.
    init(_ name: String, cloud: HouseholdFakeICloud, settings: HouseholdCloudSettings, start: Date,
         over old: HouseholdAccountDevice? = nil) {
        self.name = name
        self.cloud = cloud
        self.settings = settings
        let tap = old?.tap ?? HouseholdRequestTap()
        let files = old?.files ?? HouseholdMemoryCloudFiles()
        let wipes = old?.wipes ?? HouseholdMemoryWipes()
        let clock = old?.clock ?? HouseholdTestClock(start)
        let gate = old?.gate ?? HouseholdTestSwitch()
        let tag = old?.tag ?? HouseholdTestTag()
        self.tap = tap
        self.files = files
        self.wipes = wipes
        self.clock = clock
        self.gate = gate
        self.tag = tag
        let database = HouseholdTappedDatabase(inner: HouseholdFakeDatabase(cloud: cloud, device: name), tap: tap)
        let keeper = HouseholdCloudAccountKeeper(database: database, settings: settings, goings: files, wipes: wipes,
                                                 now: { clock.now }, accountTag: { tag.now }, mayContinue: { gate.isOn })
        self.keeper = keeper
        transport = HouseholdCloudTransport(database: database, settings: settings, keeper: files, shelfDeleter: keeper,
                                            now: { clock.now }, accountTag: { tag.now }, mayContinue: { gate.isOn })
    }

    /// The process ends and begins again.
    func restarted() -> HouseholdAccountDevice {
        HouseholdAccountDevice(name, cloud: cloud, settings: settings, start: clock.now, over: self)
    }

    /// The person is out, as the driver says it at this device's clock.
    func wentOut(_ going: HouseholdGoing) async { await keeper.personWentOut(going, now: clock.now) }
    /// What an opening does first.
    func finish() async { await keeper.finishWhatIsPending(now: clock.now) }
    /// Delete Everything is tapped.
    @discardableResult
    func tapDeleteEverything(knownAccount: String? = nil) async -> Bool {
        await keeper.noteWipe(now: clock.now, knownAccount: knownAccount)
    }

    /// The same, and the requests are counted anew from here: the first is the first try's.
    func tapDeleteEverythingAndCountAnew() async {
        await tapDeleteEverything()
        tap.reset()
    }

    /// One try at it.
    @discardableResult
    func runWipe() async -> HouseholdWipeOutcome { await keeper.runWipe(now: clock.now) }
    /// Listens, with nobody going meanwhile.
    func listen(_ listening: HouseholdListening) async { await keeper.listen(listening, isStillIn: { true }) }
    /// The refresh that asks for the shelf's deletion.
    func fetchAndDelete(_ zones: HouseholdOwnZoneNames, access: Data?) async -> HouseholdFetchResult {
        await transport.fetch(HouseholdTransportPlan(ownMember: Data(repeating: 7, count: 16), readers: [], shelves: [],
                                                     deleteOwnShelf: true, ownZones: zones, ownAccess: access, isOut: true))
    }
}

/// Everything of an account's that a going or a wipe may change, to compare two ends.
struct HouseholdAccountEnd: Equatable {
    var records: [String: [String]]
    var subscriptions: [String]
    var shared: Set<HouseholdCloudZone>
}

/// Rae's account with a phone and an iPad in it, and the accounts of two others.
struct HouseholdAccountHome: Sendable {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let rae = "_acc-rae", sam = "_acc-sam", kit = "_acc-kit", zoe = "_acc-zoe"
    static let day: TimeInterval = 86_400
    static let hour: TimeInterval = 3_600
    /// Rae's zones in one household, and in another.
    static let home = zones("a")
    static let cabin = zones("b")
    /// Names that are no household's zone, however near.
    static let strangers = ["com.apple.coredata.cloudkit.zone", "_defaultZone", "hh-", "ho-", "hb-", "hh-XYZ",
                            "hh-" + String(repeating: "A", count: 32), "hh-" + String(repeating: "a", count: 31),
                            "hh-" + String(repeating: "a", count: 33), "ho-" + String(repeating: "g", count: 32),
                            "hx-" + String(repeating: "a", count: 32), "HH-" + String(repeating: "a", count: 32),
                            "ahh-" + String(repeating: "a", count: 32), "photo-backup", "hb-" + String(repeating: "a", count: 31) + " "]

    let cloud: HouseholdFakeICloud
    let phone: HouseholdAccountDevice
    let pad: HouseholdAccountDevice
    let settings: HouseholdCloudSettings

    init(settings: HouseholdCloudSettings = HouseholdCloudSettings()) async {
        self.settings = settings
        cloud = HouseholdFakeICloud(serverNow: Self.start)
        for account in [Self.rae, Self.sam, Self.kit, Self.zoe] {
            await cloud.signIn("maker-" + account, as: account)
        }
        await cloud.signIn("rae-phone", as: Self.rae)
        await cloud.signIn("rae-pad", as: Self.rae)
        phone = HouseholdAccountDevice("rae-phone", cloud: cloud, settings: settings, start: Self.start)
        pad = HouseholdAccountDevice("rae-pad", cloud: cloud, settings: settings, start: Self.start)
    }

    static func zones(_ digit: String, moved: [String] = []) -> HouseholdOwnZoneNames {
        let digits = String(repeating: digit, count: 32)
        return HouseholdOwnZoneNames(shelf: "hh-" + digits, movedShelves: moved.map { "hh-" + String(repeating: $0, count: 32) },
                                     drawer: "ho-" + digits, blocks: "hb-" + digits)
    }

    /// A record the core would name.
    static func row(_ number: Int) -> String {
        let digits = String(number, radix: 16)
        return String(repeating: "0", count: 64 - digits.count) + digits
    }

    static func all(_ zones: HouseholdOwnZoneNames) -> [String] { [zones.shelf] + zones.movedShelves + [zones.drawer, zones.blocks] }

    /// Another device of an account's, for what a test needs to be there.
    func maker(_ account: String) -> HouseholdFakeDatabase { HouseholdFakeDatabase(cloud: cloud, device: "maker-" + account) }

    func server(_ name: String, of account: String = rae) -> HouseholdCloudZone { HouseholdCloudZone(name: name, owner: account) }

    func advance(_ seconds: TimeInterval) async {
        await cloud.advance(seconds)
        phone.clock.advance(seconds)
        pad.clock.advance(seconds)
    }

    /// Makes zones as a device does: zone, birth record, and a share on a shelf. One that is there stays.
    func make(_ names: [String], of account: String = rae, born: Bool = true) async throws {
        for name in names {
            try await maker(account).makeOwnZone(name)
            if born { _ = try await maker(account).save([HouseholdCloudSave(name: "birth", payload: Data())], removing: [], in: name, parent: nil) }
            if name.hasPrefix("hh-"), try await maker(account).share(on: name, shape: settings.shape) == nil {
                _ = try await maker(account).makeShare(on: name, shape: settings.shape, openToLink: false)
            }
        }
    }

    /// Puts a row in a zone at the server's time, as one of the account's other devices.
    func put(_ number: Int, in name: String, of account: String = rae, text: String = "x") async {
        await cloud.plant(Self.row(number), payload: Data(text.utf8), parent: settings.shape == .rootRecord ? "birth" : nil,
                          in: server(name, of: account))
    }

    /// A person's whole place in a household: their zones and a row in each.
    func live(_ zones: HouseholdOwnZoneNames, of account: String = rae) async throws {
        try await make([zones.shelf, zones.drawer, zones.blocks], of: account)
        for name in [zones.shelf, zones.drawer, zones.blocks] { await put(1, in: name, of: account) }
    }

    /// The household zones of an account go and are made again, with a row in each, as after Share again.
    func shareAgain(_ zones: HouseholdOwnZoneNames, of account: String = rae) async throws {
        for name in [zones.shelf, zones.drawer, zones.blocks] { try await maker(account).deleteOwnZone(name) }
        try await live(zones, of: account)
    }

    /// `owner` shares a shelf with `reader`, who accepts. Returns the way in to it.
    @discardableResult
    func letIn(_ reader: String = rae, to shelf: String, of owner: String) async throws -> Data {
        try await make([shelf], of: owner)
        let share = try await maker(owner).changeShare(on: shelf, shape: settings.shape, HouseholdCloudShareChange(adding: [reader])).share
        try await maker(reader).join(link: share.link, expecting: server(shelf, of: owner))
        return try #require(HouseholdCloudWayIn(owner: owner, zone: shelf, link: share.link)).bytes
    }

    /// The way in to Rae's shelf.
    func access(_ shelf: String = home.shelf, of account: String = rae) -> Data? {
        HouseholdCloudWayIn(owner: account, zone: shelf, link: "https://www.icloud.com/share/0abc")?.bytes
    }

    func listening(_ zones: HouseholdOwnZoneNames = home, joining: String = "first", another: Bool = false,
                   access: Data? = nil) -> HouseholdListening {
        HouseholdListening(joining: Data(joining.utf8), ownZones: zones, ownAccess: access, hasAnotherDevice: another)
    }

    func going(_ zones: HouseholdOwnZoneNames = home, joining: String = "first", access: Data?, others: [Data] = []) -> HouseholdGoing {
        HouseholdGoing(joining: Data(joining.utf8), ownZones: zones, ownAccess: access, otherShelves: others)
    }

    func subscriptions(_ account: String = rae) async -> [String] { await cloud.subscriptions(of: account).map(\.id) }

    func end(_ account: String = rae) async -> HouseholdAccountEnd {
        var records: [String: [String]] = [:]
        for name in await cloud.zones(of: account) { records[name] = await cloud.records(in: server(name, of: account)).map(\.name) }
        return HouseholdAccountEnd(records: records, subscriptions: await subscriptions(account), shared: await cloud.sharedZones(of: account))
    }

    /// The calls of a device that change something of an account's, in order.
    func changes(by device: String, under account: String = rae) async -> [HouseholdFakeLogEntry] {
        let changing: Set<HouseholdFakeCall> = [.makeOwnZone, .deleteOwnZone, .save, .makeShare, .changeShare, .join, .leave,
                                                .saveSubscriptions, .removeSubscriptions]
        return await cloud.log(of: device).filter { changing.contains($0.call) && $0.account == account }
    }
}

/// Delete Everything records that can never be written down, as when the defaults refuse.
nonisolated final class HouseholdRefusingWipes: HouseholdWipeRecordKeeping {
    func load() -> [HouseholdWipeRecord] { [] }
    func save(_ records: [HouseholdWipeRecord]) -> Bool { records.isEmpty }
}

/// A `Bool` a closure a test hands over can set.
final class HouseholdTestFlag: Sendable {
    private let held = Mutex(false)

    var isSet: Bool { held.withLock { $0 } }
    func set() { held.withLock { $0 = true } }
}
