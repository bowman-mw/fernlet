// HouseholdDrawerTestSupport.swift
// A small iCloud with a person's two private zones in it, the carrier each of their devices has, and
// the places a device writes things down, all in memory. Every name starts with `HouseholdDrawer`, so
// the file can sit beside the other Household test files in one target.

import CryptoKit
import FernletCrypto
import FernletDomainModel
import Foundation
@testable import FernletHousehold

/// Fixed inputs.
enum HouseholdDrawerFixed {
    static let nameKey = HouseholdUnitBytes.run(0x00, 32)
    static let household = HouseholdID(unchecked: HouseholdUnitBytes.run(0x10, 16))
    static let member = HouseholdMemberID(unchecked: HouseholdUnitBytes.run(0xa0, 16))
    static let otherMember = HouseholdMemberID(unchecked: HouseholdUnitBytes.run(0x60, 16))
    static let item = HouseholdItemID(unchecked: HouseholdUnitBytes.run(0xb0, 16))
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let zones = HouseholdOwnZoneNames(shelf: "hh-00000000000000000000000000000000",
                                             drawer: "ho-00000000000000000000000000000000",
                                             blocks: "hb-00000000000000000000000000000000")

    static func sealer(_ zone: HouseholdDrawerZone = .drawer, household: HouseholdID = household,
                       member: HouseholdMemberID = member, nameKey: Data = nameKey) -> HouseholdDrawerSealer {
        HouseholdDrawerSealer(namer: HouseholdRecordNamer(nameKey: nameKey)!, household: household, member: member, zone: zone)
    }

    /// `days` days and `seconds` seconds after the start.
    static func day(_ days: Double, _ seconds: Double = 0) -> Date {
        start.addingTimeInterval(days * 86_400 + seconds)
    }

    /// The item with this number.
    static func item(_ number: Int) -> HouseholdItemID {
        var bytes = Data(count: 16)
        bytes[14] = UInt8(number / 256)
        bytes[15] = UInt8(number % 256)
        return HouseholdItemID(unchecked: bytes)
    }

    /// A row as it may be in the zone.
    static func row(_ kind: HouseholdKnownDrawerKind = .justYou, _ item: HouseholdItemID = item, at date: Date,
                    counter: UInt32 = 0, tieBreak: UInt64 = 1, state: HouseholdRowState = .live, body: String = "",
                    format: UInt8 = HouseholdDrawerFormat.body) -> HouseholdDrawerRow {
        let stamp = HouseholdStamp(milliseconds: UInt64(date.timeIntervalSince1970 * 1000), counter: counter, tieBreak: tieBreak)
        return try! HouseholdDrawerRow(format: format, household: household, member: member, zone: kind.zone,
                                       kind: HouseholdDrawerKind(kind), item: item, stamp: stamp, state: state,
                                       body: Data(body.utf8))
    }

    /// A row sealed as the zone holds it.
    static func sealed(_ row: HouseholdDrawerRow, tag: String? = "t") -> HouseholdSealedDrawerRecord {
        try! sealer(row.zone).seal(row, changeTag: tag)
    }

    /// Any bytes sealed under a zone's real key and the real authenticated data for `name`, as only a
    /// device of the person's could, for what no honest build would write.
    static func sealedByHand(_ plaintext: Data, name: String, zone: HouseholdDrawerZone = .drawer,
                             version: UInt8 = 1, authenticated: Data? = nil) throws -> HouseholdSealedDrawerRecord {
        let key = HouseholdDrawerSealer.derivedKey(nameKey: SymmetricKey(data: nameKey), household: household,
                                                   member: member, zone: zone)
        var padded = HouseholdByteWriter()
        padded.appendData(plaintext)
        padded.appendFixed(Data(count: 1024 - 29 - 4 - plaintext.count))
        // purpose: FernletCryptoPurpose.AEAD.householdDrawerRowV1 leads the authenticated data.
        let box = try ChaChaPoly.seal(padded.bytes, using: key,
                                      authenticating: authenticated ?? self.authenticated(name: name, zone: zone))
        return HouseholdSealedDrawerRecord(name: name, payload: Data([version]) + box.combined, changeTag: "by-hand")
    }

    /// The authenticated data, written out field by field.
    static func authenticated(purpose: CryptographicPurpose = FernletCryptoPurpose.AEAD.householdDrawerRowV1,
                              household: HouseholdID = household, member: HouseholdMemberID = member, name: String,
                              zone: HouseholdDrawerZone = .drawer) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendPurpose(purpose)
        writer.appendFixed(household.bytes)
        writer.appendFixed(member.bytes)
        writer.appendByte(zone == .drawer ? 2 : 3)
        writer.appendData(Data(name.utf8))
        return writer.bytes
    }
}

/// The person's private zones as iCloud holds them.
actor HouseholdDrawerFakeCloud {
    struct Stored {
        var payload: Data
        var tag: String
        var sequence: Int
    }

    struct Zone {
        let incarnation: Int
        var records: [String: Stored] = [:]
        var removed: [String: Int] = [:]
    }

    private(set) var zones: [HouseholdDrawerZone: Zone] = [:]
    private var sequence = 0
    private var incarnations = 0

    func next() -> Int {
        sequence += 1
        return sequence
    }

    var latest: Int { sequence }

    func make(_ zone: HouseholdDrawerZone) {
        incarnations += 1
        zones[zone] = Zone(incarnation: incarnations)
    }

    func delete(_ zone: HouseholdDrawerZone) { zones[zone] = nil }

    func names(_ zone: HouseholdDrawerZone) -> Set<String> { Set((zones[zone]?.records ?? [:]).keys) }

    func holds(_ zone: HouseholdDrawerZone) -> Bool { zones[zone] != nil }

    /// Writes one record if the tag is the stored copy's. Returns the stored copy, and whether it was written.
    func write(_ record: HouseholdSealedDrawerRecord, zone: HouseholdDrawerZone) -> (copy: HouseholdSealedDrawerRecord, done: Bool)? {
        guard var held = zones[zone] else { return nil }
        let stored = held.records[record.name]
        guard stored?.tag == record.changeTag else {
            // A version mark for a record that is no longer there: refused, with nothing to show.
            guard let stored else { return nil }
            return (HouseholdSealedDrawerRecord(name: record.name, payload: stored.payload, changeTag: stored.tag), false)
        }
        let mark = next()
        held.records[record.name] = Stored(payload: record.payload, tag: "tag-\(mark)", sequence: mark)
        held.removed[record.name] = nil
        zones[zone] = held
        return (HouseholdSealedDrawerRecord(name: record.name, payload: record.payload, changeTag: "tag-\(mark)"), true)
    }

    func remove(_ name: String, zone: HouseholdDrawerZone) {
        guard zones[zone]?.records.removeValue(forKey: name) != nil else { return }
        zones[zone]?.removed[name] = next()
    }

    /// Puts a record in whatever is there, for what no honest device would write.
    func force(_ record: HouseholdSealedDrawerRecord, zone: HouseholdDrawerZone) {
        let mark = next()
        zones[zone]?.records[record.name] = Stored(payload: record.payload, tag: "forced-\(mark)", sequence: mark)
    }
}

/// One device's carrier of the person's private zones.
actor HouseholdDrawerFakeCarrier: HouseholdDrawerCarrying {
    /// A reading position: which making of the zone, and how far.
    private struct Position {
        let incarnation: Int
        let sequence: Int
    }

    private let cloud: HouseholdDrawerFakeCloud
    private var settled: [HouseholdDrawerZone: Position] = [:]
    private var handed: [HouseholdDrawerZone: Position] = [:]
    private var known: Set<HouseholdDrawerZone> = []
    private(set) var calls: [String] = []
    private var log: HouseholdDrawerEventLog?
    private(set) var plans: [HouseholdDrawerPlan] = []
    private(set) var savedCounts: [Int] = []
    private var isUnreachable = false
    private var refusesEverything = false
    private var losesOutcomes = false
    private var duringFetch: (@Sendable () async -> Void)?
    private var duringSave: (@Sendable () async -> Void)?

    init(cloud: HouseholdDrawerFakeCloud) { self.cloud = cloud }

    func setUnreachable(_ value: Bool) { isUnreachable = value }
    func setRefusesEverything(_ value: Bool) { refusesEverything = value }
    func setLosesOutcomes(_ value: Bool) { losesOutcomes = value }
    func setDuringFetch(_ body: (@Sendable () async -> Void)?) { duringFetch = body }
    func setDuringSave(_ body: (@Sendable () async -> Void)?) { duringSave = body }
    func setLog(_ value: HouseholdDrawerEventLog?) { log = value }
    func forgetCalls() { calls = [] }

    private func note(_ call: String) {
        calls.append(call)
        log?.add(call)
    }

    func fetchDrawer(_ zone: HouseholdDrawerZone, plan: HouseholdDrawerPlan) async -> HouseholdDrawerChanges {
        note("fetch")
        plans.append(plan)
        let changes = await read(zone, plan: plan)
        await duringFetch?()
        return changes
    }

    private func read(_ zone: HouseholdDrawerZone, plan: HouseholdDrawerPlan) async -> HouseholdDrawerChanges {
        guard !isUnreachable else { return HouseholdDrawerChanges(state: .unreachable) }
        guard let held = await cloud.zones[zone] else {
            return HouseholdDrawerChanges(state: known.contains(zone) ? .gone : .absent)
        }
        known.insert(zone)
        handed[zone] = Position(incarnation: held.incarnation, sequence: await cloud.latest)
        let position = settled[zone]
        let isComplete = plan.needsEverything || position?.incarnation != held.incarnation
        let from = isComplete ? 0 : position?.sequence ?? 0
        let changed = held.records.filter { $0.value.sequence > from }.map { name, stored in
            HouseholdSealedDrawerRecord(name: name, payload: stored.payload, changeTag: stored.tag)
        }
        let removed = isComplete ? [] : held.removed.filter { $0.value > from }.map(\.key)
        return HouseholdDrawerChanges(state: .readable, isComplete: isComplete, changed: changed, removedNames: removed)
    }

    func settleDrawer(_ zone: HouseholdDrawerZone) async {
        note("settle")
        settled[zone] = handed[zone]
    }

    func saveDrawer(_ records: [HouseholdSealedDrawerRecord], removing names: [String], zone: HouseholdDrawerZone,
                    plan: HouseholdDrawerPlan) async -> HouseholdDrawerSaveOutcome {
        note("save")
        savedCounts.append(records.count)
        var outcome = HouseholdDrawerSaveOutcome()
        guard !isUnreachable else { return HouseholdDrawerSaveOutcome(failure: .unreachable) }
        if refusesEverything {
            // Another copy every time, and never one that opens.
            return HouseholdDrawerSaveOutcome(conflicts: records.map { record in
                HouseholdSealedDrawerRecord(name: record.name, payload: Data([1]) + Data(count: 1023), changeTag: "refused-\(calls.count)")
            })
        }
        if await !cloud.holds(zone) {
            guard !known.contains(zone) || plan.mayMakeAgain else { return HouseholdDrawerSaveOutcome(failure: .shelfGone) }
            await cloud.make(zone)
            known.insert(zone)
        }
        for record in records {
            guard let written = await cloud.write(record, zone: zone) else { continue }
            if written.done { outcome.saved.append(written.copy) } else { outcome.conflicts.append(written.copy) }
        }
        for name in names {
            await cloud.remove(name, zone: zone)
            outcome.removedNames.append(name)
        }
        await duringSave?()
        return losesOutcomes ? HouseholdDrawerSaveOutcome(failure: .unreachable) : outcome
    }
}

/// What happened, in order, over a gate, a carrier and a store.
final class HouseholdDrawerEventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [String] = []

    var events: [String] {
        lock.lock()
        defer { lock.unlock() }
        return kept
    }

    func add(_ event: String) {
        lock.lock()
        kept.append(event)
        lock.unlock()
    }
}

/// Says whether a session may run, and can be told to say no from a certain question on.
final class HouseholdDrawerGate: @unchecked Sendable {
    private let lock = NSLock()
    private var allowed: Int
    private var asked = 0

    private let log: HouseholdDrawerEventLog?

    /// Says yes this many times, then no.
    init(allowing: Int = .max, log: HouseholdDrawerEventLog? = nil) {
        allowed = allowing
        self.log = log
    }

    var mayRun: Bool {
        lock.lock()
        defer { lock.unlock() }
        asked += 1
        log?.add(asked <= allowed ? "yes" : "no")
        return asked <= allowed
    }

    /// From now on: no.
    func close() {
        lock.lock()
        allowed = asked
        lock.unlock()
    }

    func open() {
        lock.lock()
        allowed = Int.max
        lock.unlock()
    }
}

/// Where a device writes its blocks down, with a note of when it did.
final class HouseholdDrawerMemoryStore: HouseholdDrawerStoring, @unchecked Sendable {
    /// The store cannot write just now (a locked phone).
    struct Locked: Error {}

    private let lock = NSLock()
    private var blocks: [HouseholdDrawerZone: Data] = [:]
    private var isLocked = false
    private var writes = 0
    private var log: HouseholdDrawerEventLog?

    func setLog(_ value: HouseholdDrawerEventLog?) {
        lock.lock()
        log = value
        lock.unlock()
    }

    var writeCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return writes
    }

    func setLocked(_ value: Bool) {
        lock.lock()
        isLocked = value
        lock.unlock()
    }

    func loadDrawer(_ zone: HouseholdDrawerZone) throws -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return blocks[zone]
    }

    func saveDrawer(_ data: Data, zone: HouseholdDrawerZone) throws {
        lock.lock()
        defer { lock.unlock() }
        guard !isLocked else { throw Locked() }
        blocks[zone] = data
        writes += 1
        log?.add("write down")
    }
}

/// One device of the person's.
final class HouseholdDrawerDevice {
    let zone: HouseholdDrawerZone
    let carrier: HouseholdDrawerFakeCarrier
    let store = HouseholdDrawerMemoryStore()
    let gate = HouseholdDrawerGate()
    private let makesGoneZoneAgain: Bool
    private(set) var session: HouseholdDrawerSession

    init(_ cloud: HouseholdDrawerFakeCloud, zone: HouseholdDrawerZone = .drawer, isOn: Bool = true,
         makesGoneZoneAgain: Bool = false) throws {
        self.zone = zone
        self.makesGoneZoneAgain = makesGoneZoneAgain
        carrier = HouseholdDrawerFakeCarrier(cloud: cloud)
        session = try Self.open(zone: zone, isOn: isOn, carrier: carrier, store: store, gate: gate,
                                makesGoneZoneAgain: makesGoneZoneAgain)
    }

    /// Fernlet was shut and opened: what is written down is all there is.
    func restart(isOn: Bool = true) throws {
        session = try Self.open(zone: zone, isOn: isOn, carrier: carrier, store: store, gate: gate,
                                makesGoneZoneAgain: makesGoneZoneAgain)
    }

    private static func open(zone: HouseholdDrawerZone, isOn: Bool, carrier: HouseholdDrawerFakeCarrier,
                             store: HouseholdDrawerMemoryStore, gate: HouseholdDrawerGate,
                             makesGoneZoneAgain: Bool) throws -> HouseholdDrawerSession {
        let drawer = try HouseholdDrawer.stored(in: store, sealer: HouseholdDrawerFixed.sealer(zone), isOn: isOn)
        return HouseholdDrawerSession(drawer: drawer, carrier: carrier, store: store, parts: {
            HouseholdDrawerParts(ownZones: HouseholdDrawerFixed.zones, ownAccess: Data("way-in".utf8),
                                 makesGoneZoneAgain: makesGoneZoneAgain)
        }, mayRun: { gate.mayRun })
    }

    /// The bodies of one kind that are there, in item order.
    func bodies(_ kind: HouseholdKnownDrawerKind = .justYou) async -> [String] {
        await session.visible(kind).map { String(decoding: $0.body, as: UTF8.self) }
    }

    func put(_ item: HouseholdItemID, _ body: String, _ kind: HouseholdKnownDrawerKind = .justYou, now: Date) async throws {
        try await session.put(kind, item: item, body: Data(body.utf8), now: now)
    }
}
