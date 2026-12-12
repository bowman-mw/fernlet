// HouseholdFakeICloud.swift
// An iCloud in memory, for every test of the household's carrier (step 2b).
//
// It answers the seam in CloudKitSync/HouseholdCloudTypes.swift the way the household plan of
// 2026-12-03 (sections 2, 3, 13 and 18) and the probe's results say iCloud does, and can be made to
// answer each way nobody has proved or disproved yet. Three parts:
//
//   - HouseholdFakeICloud: the servers. Accounts, zones, records, shares, subscriptions, a clock of
//     their own, and everything a test sets or looks at.
//   - HouseholdFakeDatabase: one device's connection, which is what the code under test is given.
//   - HouseholdFakeSettings: what is unproven, and what can go wrong for everybody.
//
// Nothing here waits or reads the real time, and one list of steps always gives one list of answers.
// Server-side zones are named by HouseholdCloudZone with the owner filled in; a device names its own
// zones with no owner, as the seam does.

import CloudKitSync
import Foundation
import Testing

// MARK: - What a test sets

/// What the second device of an account, or a reader, is told of a shared zone that went away and that
/// they were let into again before they asked (plan section 18, probe step D4).
enum HouseholdFakeRemadeNews: String, CaseIterable, Sendable {
    /// Only that there is something new.
    case changedOnly
    /// That it went, and that there is something new.
    case lostAndChanged
    /// Only that it went.
    case lostOnly
    /// Nothing.
    case nothing
}

/// How silent pushes reach devices.
enum HouseholdFakePushDelivery: String, CaseIterable, Sendable {
    /// As soon as the change is stored.
    case prompt
    /// Not at all.
    case never
    /// When the test releases them.
    case late
    /// Twice.
    case doubled
    /// Each one before those that came earlier.
    case outOfOrder
}

/// Everything about iCloud that is unproven, or that goes wrong for everybody at once. The defaults are
/// what the plan expects.
struct HouseholdFakeSettings: Sendable {
    /// Whether a position from a zone that was deleted and made again under its name is too old. When
    /// `false` it silently reads the new zone from its start, with the names that are gone.
    var remadeZoneExpiresPositions = true
    /// What is told of a shared zone lost and come back between two askings.
    var remadeZoneNews = HouseholdFakeRemadeNews.changedOnly
    /// Whether asking what changed from the start also tells of zones lost long ago.
    var firstChangesTellOldLosses = false
    /// Whether reading a zone that is gone says only ``HouseholdCloudLoss/missing``, whatever the reason.
    /// What changed among the shared zones still says why.
    var readingSaysOnlyMissing = false
    /// What a person who was not invited gets from a link that is not open.
    var uninvitedJoin = HouseholdCloudError.refused(code: 10)
    /// Whether the owner's list still shows someone who left.
    var leavingIsUnseen = false
    /// Whether a zone shared whole vanishes when a second person is in. Never in the root-record shape.
    var zoneVanishesOnSecondAccept = false
    /// What is said of a zone that vanished so.
    var vanishedZoneLoss = HouseholdCloudLoss.missing
    /// Whether nobody can be found by record id.
    var lookupsAreRefused = false
    /// Whether a subscription on one's own zone ends with the zone.
    var subscriptionsEndWithTheirZone = true
    /// Whether a change to a share, a zone's end, or somebody joining sends pushes too.
    var sharesAndEndingsSendPushes = false
    /// Whether the copies handed back on a conflict come without their photos.
    var conflictsLackPhotos = false
    /// Whether each record is delivered twice.
    var deliversTwice = false
    /// Whether an older version of each record is delivered on a later page than the newer one.
    var deliversOldVersionsLate = false
    /// A smaller page than ``HouseholdCloudLimits/pageSize``.
    var pageSize: Int?
    /// How pushes arrive.
    var pushes = HouseholdFakePushDelivery.prompt
    /// The most records in one save, and names in one asking for marks: Apple's own limit.
    var countLimit = 400
    /// The most payload bytes in one save: Apple's own limit.
    var byteLimit = 2 * 1024 * 1024
    /// The most bytes in one record, its photo left out: Apple's own limit.
    var recordByteLimit = 1024 * 1024
}

/// The calls of the seam, by name.
enum HouseholdFakeCall: String, CaseIterable, Sendable {
    case account, ownZoneNames, makeOwnZone, deleteOwnZone, page, marks, save, share, makeShare, changeShare
    case join, sharedZoneChanges, sharedZones, leave, saveSubscriptions, removeSubscriptions
}

// MARK: - What a test looks at

/// One call a device made, whatever it was answered.
struct HouseholdFakeLogEntry: Equatable, Sendable {
    /// Who asked.
    var device: String
    /// The account signed in there, if one was.
    var account: String?
    /// What was asked.
    var call: HouseholdFakeCall
    /// The zone it was about, its owner filled in where an account was signed in.
    var zone: HouseholdCloudZone?
    /// The records saved or asked for, or the ids of subscriptions saved.
    var names: [String] = []
    /// The records, or the subscriptions, taken away.
    var removed: [String] = []
}

/// A push as a device hears it.
struct HouseholdFakePush: Equatable, Sendable {
    /// Counts up over everything ever sent, so a test can tell two apart.
    var number: Int
    /// Who hears it.
    var device: String
    /// The account it was sent to.
    var account: String
    /// The subscription it came by.
    var subscription: String
    /// What that subscription listens to.
    var scope: HouseholdCloudSubscription.Scope
    /// What changed. For the test alone: Apple's push for a shared database does not name it.
    var cause: HouseholdCloudZone
}

/// Somebody on a share.
struct HouseholdFakeParticipant: Equatable, Sendable {
    /// Whether they accepted it (and have not left).
    var isAccepted: Bool
    /// Whether they may do more than read.
    var mayWrite = false
    /// Whether they came by an open link rather than being added.
    var cameByLink = false
}

/// A share as the server holds it.
struct HouseholdFakeShare: Equatable, Sendable {
    /// The link that leads to it, its own for life.
    let link: String
    /// How it was made.
    let shape: HouseholdShelfShape
    /// Whether anyone who holds the link may read.
    var isOpen: Bool
    /// Everybody on it but the owner, by account.
    var participants: [String: HouseholdFakeParticipant] = [:]
    /// When it was made, by the server's clock.
    let createdAt: Date
}

/// A record that was once stored, and where.
struct HouseholdFakeStored: Equatable, Sendable {
    /// The zone, its owner filled in.
    var zone: HouseholdCloudZone
    /// The record as it was stored.
    var record: HouseholdCloudRecord
}

// MARK: - The servers

/// iCloud, in memory.
actor HouseholdFakeICloud {
    /// The most of anything a test may make, so that a loop gone wrong fails instead of filling memory.
    enum Bounds {
        static let accounts = 64
        static let zonesPerAccount = 100
        static let recordsPerZone = 10_000
        static let participants = 100
        static let subscriptions = 100
        static let versionsKept = 50
        static let logEntries = 50_000
        static let pushes = 20_000
    }

    /// A record and its place in its zone's list of changes.
    private struct Held {
        var record: HouseholdCloudRecord
        var parent: String?
        var changedAt: Int
    }

    /// A record that was taken out.
    private struct Removal {
        var parent: String?
        var at: Int
    }

    /// One zone, for as long as it is there.
    private struct Zone {
        /// Tells a zone from one of the same name before it.
        let incarnation: Int
        var records: [String: Held] = [:]
        var removals: [String: Removal] = [:]
        /// Superseded versions, oldest first.
        var versions: [String: [HouseholdCloudRecord]] = [:]
        var share: HouseholdFakeShare?
        /// The share's own record takes a place in the list of changes, and is never handed over.
        var shareChangedAt: Int?
        /// Counts up when the test makes every position too old.
        var positionAge = 0
        /// Every name a zone of this name held before this one was made.
        var formerNames: Set<String> = []
    }

    /// What is left of a zone that went.
    private struct Tombstone {
        var reason: HouseholdCloudLoss
        var names: Set<String>
    }

    /// What one account is told of the zones shared with it.
    private struct Feed {
        var changedAt: [HouseholdCloudZone: Int] = [:]
        var lost: [HouseholdCloudZone: (at: Int, reason: HouseholdCloudLoss)] = [:]
        var positionAge = 0
    }

    /// An account.
    private struct Account {
        var feed = Feed()
        var sharedSubscriptions: Set<String> = []
        /// Subscriptions on one's own zones: id, then zone name.
        var ownSubscriptions: [String: String] = [:]
        var isFull = false
        var cannotMakeShares = false
        var isRestricted = false
    }

    /// A position in a zone's changes, or in an account's.
    private struct Position: Codable {
        /// The zone, or nothing for the list of shared zones.
        var zone: HouseholdCloudZone?
        /// The account whose list of shared zones it is.
        var account: String?
        var incarnation = 0
        var age = 0
        /// Everything up to here has been handed over.
        var sequence = 0
        /// Removals up to here are older than this reading.
        var floor = 0
        /// Where the reading this belongs to began.
        var start = 0
        /// Whether the next page is the one with old versions.
        var isLate = false
    }

    /// An answer a test has written in advance.
    private struct Scripted {
        var error: HouseholdCloudError
        var left: Int
        var call: HouseholdFakeCall?
        var device: String?
        /// Whether the call is carried out first and only its answer is lost.
        var landsFirst: Bool
    }

    /// A save that is to stop part of the way.
    private struct Stop {
        var device: String?
        var after: Int
        var error: HouseholdCloudError
    }

    /// A zone nobody can reach, or one device cannot.
    private struct Blockage: Hashable {
        var zone: HouseholdCloudZone
        var device: String?
    }

    /// Something a test wants to happen just before a device's next call of a kind.
    private struct Interlude {
        var device: String
        var call: HouseholdFakeCall
        var action: @Sendable () async -> Void
    }

    /// The servers' clock. No phone's, and moved by the test alone.
    private(set) var serverNow: Date
    private(set) var settings = HouseholdFakeSettings()

    private var accounts: [String: Account] = [:]
    private var zones: [HouseholdCloudZone: Zone] = [:]
    private var tombstones: [HouseholdCloudZone: Tombstone] = [:]
    /// Counts up with every change anywhere.
    private var sequence = 0
    private var incarnations = 0
    private var tags = 0
    private var links = 0
    private var pushNumber = 0

    private var devices: [String: String?] = [:]
    private var offline: Set<String> = []
    private var unknownAccounts: Set<String> = []
    private var blockages: Set<Blockage> = []
    private var scripted: [Scripted] = []
    private var stops: [Stop] = []
    private var interludes: [Interlude] = []

    private var entries: [HouseholdFakeLogEntry] = []
    private var counts: [String: [HouseholdFakeCall: Int]] = [:]
    private var stored: [HouseholdFakeStored] = []
    private var inboxes: [String: [HouseholdFakePush]] = [:]
    private var heldPushes: [HouseholdFakePush] = []
    /// What waits for a device that cannot be reached: only the newest.
    private var waitingPushes: [String: HouseholdFakePush] = [:]

    /// Makes an iCloud whose clock reads `serverNow`.
    init(serverNow: Date = Date(timeIntervalSince1970: 1_796_000_000)) {
        self.serverNow = serverNow
    }
}

// MARK: - One device

/// One device's connection to the fake iCloud.
nonisolated struct HouseholdFakeDatabase: HouseholdCloudDatabase {
    /// The servers.
    let cloud: HouseholdFakeICloud
    /// What the servers and the test call this device.
    let device: String

    func account() async -> HouseholdCloudAccount {
        await cloud.interlude(before: .account, on: device)
        return await cloud.account(asked: device)
    }

    func ownZoneNames() async throws(HouseholdCloudError) -> Set<String> {
        await cloud.interlude(before: .ownZoneNames, on: device)
        return try await cloud.ownZoneNames(for: device)
    }

    func makeOwnZone(_ name: String) async throws(HouseholdCloudError) {
        await cloud.interlude(before: .makeOwnZone, on: device)
        try await cloud.makeOwnZone(name, for: device)
    }

    func deleteOwnZone(_ name: String) async throws(HouseholdCloudError) {
        await cloud.interlude(before: .deleteOwnZone, on: device)
        try await cloud.deleteOwnZone(name, for: device)
    }

    func page(of zone: HouseholdCloudZone, since position: Data?,
              namesOnly: Bool) async throws(HouseholdCloudError) -> HouseholdCloudPage {
        await cloud.interlude(before: .page, on: device)
        return try await cloud.page(of: zone, since: position, namesOnly: namesOnly, for: device)
    }

    func marks(of names: [String], in zone: HouseholdCloudZone) async throws(HouseholdCloudError) -> [HouseholdCloudRecord] {
        await cloud.interlude(before: .marks, on: device)
        return try await cloud.marks(of: names, in: zone, for: device)
    }

    func save(_ records: [HouseholdCloudSave], removing names: [String], in ownZone: String,
              parent: String?) async throws(HouseholdCloudError) -> HouseholdCloudSaveResult {
        await cloud.interlude(before: .save, on: device)
        return try await cloud.save(records, removing: names, in: ownZone, parent: parent, for: device)
    }

    func share(on ownZone: String, shape: HouseholdShelfShape) async throws(HouseholdCloudError) -> HouseholdCloudShare? {
        await cloud.interlude(before: .share, on: device)
        return try await cloud.share(on: ownZone, shape: shape, for: device)
    }

    func makeShare(on ownZone: String, shape: HouseholdShelfShape,
                   openToLink: Bool) async throws(HouseholdCloudError) -> HouseholdCloudShare {
        await cloud.interlude(before: .makeShare, on: device)
        return try await cloud.makeShare(on: ownZone, shape: shape, openToLink: openToLink, for: device)
    }

    func changeShare(on ownZone: String, shape: HouseholdShelfShape,
                     _ change: HouseholdCloudShareChange) async throws(HouseholdCloudError) -> HouseholdCloudShareResult {
        await cloud.interlude(before: .changeShare, on: device)
        return try await cloud.changeShare(on: ownZone, shape: shape, change, for: device)
    }

    func join(link: String, expecting zone: HouseholdCloudZone) async throws(HouseholdCloudError) {
        await cloud.interlude(before: .join, on: device)
        try await cloud.join(link: link, expecting: zone, for: device)
    }

    func sharedZoneChanges(since position: Data?) async throws(HouseholdCloudError) -> HouseholdCloudZoneChanges {
        await cloud.interlude(before: .sharedZoneChanges, on: device)
        return try await cloud.sharedZoneChanges(since: position, for: device)
    }

    func sharedZones() async throws(HouseholdCloudError) -> Set<HouseholdCloudZone> {
        await cloud.interlude(before: .sharedZones, on: device)
        return try await cloud.sharedZones(for: device)
    }

    func leave(_ zone: HouseholdCloudZone, shape: HouseholdShelfShape) async throws(HouseholdCloudError) {
        await cloud.interlude(before: .leave, on: device)
        try await cloud.leave(zone, shape: shape, for: device)
    }

    func saveSubscriptions(_ subscriptions: [HouseholdCloudSubscription]) async throws(HouseholdCloudError) {
        await cloud.interlude(before: .saveSubscriptions, on: device)
        try await cloud.saveSubscriptions(subscriptions, for: device)
    }

    func removeSubscriptions(shared: [String], own: [String]) async throws(HouseholdCloudError) {
        await cloud.interlude(before: .removeSubscriptions, on: device)
        try await cloud.removeSubscriptions(shared: shared, own: own, for: device)
    }
}

// MARK: - Accounts and devices

extension HouseholdFakeICloud {
    /// Signs a device in (or out, with `nil`) and gives its connection.
    func database(_ device: String, account: String?) -> HouseholdFakeDatabase {
        signIn(device, as: account)
        return HouseholdFakeDatabase(cloud: self, device: device)
    }

    /// Signs a device in as an account, which is made if there is none, or out with `nil`.
    func signIn(_ device: String, as account: String?) {
        devices[device] = .some(account)
        if let account { addAccount(account) }
    }

    /// Makes an account that no device is signed in to. One that is there is left alone.
    func addAccount(_ account: String) {
        guard accounts[account] == nil else { return }
        guard accounts.count < Bounds.accounts else {
            Issue.record("more accounts than the fake iCloud holds")
            return
        }
        accounts[account] = Account()
    }

    /// The account a device is signed in to.
    func account(of device: String) -> String? { devices[device] ?? nil }

    /// Changes what is unproven or goes wrong.
    func set(_ change: @Sendable (inout HouseholdFakeSettings) -> Void) { change(&settings) }

    /// Moves the servers' clock.
    func advance(_ seconds: TimeInterval) { serverNow = serverNow.addingTimeInterval(seconds) }

    /// Cuts a device off, or lets it back. What was pushed meanwhile comes down to the newest one.
    func setOffline(_ device: String, _ isOffline: Bool) {
        if isOffline {
            offline.insert(device)
        } else {
            offline.remove(device)
            if let push = waitingPushes.removeValue(forKey: device) { hand(over: push) }
        }
    }

    /// Makes a device unable to tell its account, with everything else working.
    func setAccountUnknown(_ device: String, _ isUnknown: Bool) {
        if isUnknown { unknownAccounts.insert(device) } else { unknownAccounts.remove(device) }
    }

    /// Makes a zone unreachable, for one device or for all.
    func setUnreachable(_ zone: HouseholdCloudZone, _ isUnreachable: Bool, for device: String? = nil) {
        let blockage = Blockage(zone: zone, device: device)
        if isUnreachable { blockages.insert(blockage) } else { blockages.remove(blockage) }
    }

    /// Fills an account's storage, or makes room. Saves and making a share fail; deletes work.
    func setFull(_ account: String, _ isFull: Bool) { accounts[account]?.isFull = isFull }

    /// Makes an account unable to make a share for want of room, though it has some (the family report).
    func setCannotMakeShares(_ account: String, _ cannot: Bool) { accounts[account]?.cannotMakeShares = cannot }

    /// Restricts an account, or lifts it.
    func setRestricted(_ account: String, _ isRestricted: Bool) { accounts[account]?.isRestricted = isRestricted }

    /// Answers the next `count` calls with an error, without doing anything.
    func answer(_ error: HouseholdCloudError, next count: Int, to call: HouseholdFakeCall? = nil, from device: String? = nil) {
        scripted.append(Scripted(error: error, left: count, call: call, device: device, landsFirst: false))
    }

    /// Asks for a pause in answer to the next `count` calls.
    func pauseNext(_ count: Int, seconds: Double, from device: String? = nil) {
        answer(.pause(seconds: seconds), next: count, from: device)
    }

    /// Carries out the next `count` calls and then says the network failed.
    func loseAnswers(next count: Int, to call: HouseholdFakeCall = .save, from device: String? = nil) {
        scripted.append(Scripted(error: .unreachable, left: count, call: call, device: device, landsFirst: true))
    }

    /// Stops the next save after `count` records, with the rest (and its removals) not done.
    func stopNextSave(after count: Int, with error: HouseholdCloudError, from device: String? = nil) {
        stops.append(Stop(device: device, after: count, error: error))
    }

    /// Does something, once, just before a device's next call of a kind is answered: another device
    /// saving, an account changing, or a wait the test ends. The call waits for it.
    func before(_ call: HouseholdFakeCall, on device: String, _ action: @escaping @Sendable () async -> Void) {
        interludes.append(Interlude(device: device, call: call, action: action))
    }

    /// Runs what ``before(_:on:_:)`` was given.
    fileprivate func interlude(before call: HouseholdFakeCall, on device: String) async {
        guard let index = interludes.firstIndex(where: { $0.device == device && $0.call == call }) else { return }
        let found = interludes.remove(at: index)
        await found.action()
    }
}

// MARK: - Looking and meddling

extension HouseholdFakeICloud {
    /// The names of an account's own zones.
    func zones(of account: String) -> Set<String> {
        Set(zones.keys.filter { $0.owner == account }.map(\.name))
    }

    /// The zones an account has accepted and can read.
    func sharedZones(of account: String) -> Set<HouseholdCloudZone> {
        Set(zones.filter { $0.value.share?.participants[account]?.isAccepted == true }.keys)
    }

    /// Everything a zone holds, by name.
    func records(in zone: HouseholdCloudZone) -> [HouseholdCloudRecord] {
        (zones[zone]?.records ?? [:]).values.map(\.record).sorted { $0.name < $1.name }
    }

    /// One record.
    func record(_ name: String, in zone: HouseholdCloudZone) -> HouseholdCloudRecord? {
        zones[zone]?.records[name]?.record
    }

    /// The record each record of a zone is a child of, where it is one's.
    func parents(in zone: HouseholdCloudZone) -> [String: String] {
        (zones[zone]?.records ?? [:]).compactMapValues(\.parent)
    }

    /// A zone's share.
    func share(of zone: HouseholdCloudZone) -> HouseholdFakeShare? { zones[zone]?.share }

    /// Who is on a zone's share, accepted or not. `nil` when it is not shared.
    func participants(of zone: HouseholdCloudZone) -> [String: HouseholdFakeParticipant]? {
        zones[zone]?.share?.participants
    }

    /// Which making of a zone this is: another number after it was deleted and made again.
    func incarnation(of zone: HouseholdCloudZone) -> Int? { zones[zone]?.incarnation }

    /// An account's subscriptions, by id.
    func subscriptions(of account: String) -> [HouseholdCloudSubscription] {
        guard let held = accounts[account] else { return [] }
        let shared = held.sharedSubscriptions.map { HouseholdCloudSubscription(id: $0, scope: .sharedDatabase) }
        let own = held.ownSubscriptions.map { HouseholdCloudSubscription(id: $0.key, scope: .ownZone($0.value)) }
        return (shared + own).sorted { $0.id < $1.id }
    }

    /// Every call, in order, of one device or of all.
    func log(of device: String? = nil) -> [HouseholdFakeLogEntry] {
        entries.filter { device == nil || $0.device == device }
    }

    /// How often a device made a call, or any call.
    func count(_ call: HouseholdFakeCall? = nil, from device: String) -> Int {
        guard let call else { return (counts[device] ?? [:]).values.reduce(0, +) }
        return counts[device]?[call] ?? 0
    }

    /// Forgets the calls made so far.
    func clearLog() {
        entries = []
        counts = [:]
    }

    /// Every record any save or planting ever stored, in zones that have gone since too.
    func everythingEverStored() -> [HouseholdFakeStored] { stored }

    /// Makes a zone for an account, as another app part or an older build would.
    func plantZone(_ zone: HouseholdCloudZone) {
        guard let owner = zone.owner else {
            Issue.record("a planted zone needs an owner")
            return
        }
        addAccount(owner)
        if zones[zone] == nil { openZone(zone) }
    }

    /// Puts a record in a zone whatever it holds, as nobody's device. Everybody who listens hears of it.
    func plant(_ name: String, payload: Data, photo: Data? = nil, parent: String? = nil, in zone: HouseholdCloudZone) {
        guard zones[zone] != nil else {
            Issue.record("no such zone to plant in")
            return
        }
        let save = HouseholdCloudSave(name: name, payload: payload, photo: photo)
        store(save, parent: parent, in: zone)
        noteChange(in: zone, by: nil)
    }

    /// Takes a record out, as nobody's device.
    func forceDeleteRecord(_ name: String, in zone: HouseholdCloudZone) {
        guard remove(name, in: zone) else { return }
        noteChange(in: zone, by: nil)
    }

    /// Ends a zone for a reason.
    func forceDeleteZone(_ zone: HouseholdCloudZone, reason: HouseholdCloudLoss = .deleted) {
        endZone(zone, reason: reason, by: nil)
    }

    /// Ends a zone's share, the zone and its records staying.
    func forceDeleteShare(of zone: HouseholdCloudZone) { endShare(of: zone, by: nil) }

    /// Takes somebody off a share, as another of the owner's devices would.
    func forceRemoveParticipant(_ account: String, from zone: HouseholdCloudZone) {
        takeOff(account, zone, reason: .shareEnded)
        noteShareChange(in: zone, by: nil)
    }

    /// Lets a person on a share write, or stops it.
    func setMayWrite(_ account: String, _ mayWrite: Bool, in zone: HouseholdCloudZone) {
        zones[zone]?.share?.participants[account]?.mayWrite = mayWrite
    }

    /// Writes to somebody else's zone the way a device that does not keep to the seam could: refused
    /// unless the account is on the share and may write.
    func tryToWrite(_ save: HouseholdCloudSave, parent: String? = nil, to zone: HouseholdCloudZone,
                    from device: String) throws(HouseholdCloudError) {
        let account = try begin(.save, on: device, zone: zone, names: [save.name])
        let key = try readable(zone, by: account, on: device)
        let mayWrite = key.owner == account || zones[key]?.share?.participants[account]?.mayWrite == true
        guard mayWrite else { throw .refused(code: 10) }
        guard zones[key]?.records[save.name]?.record.changeTag == save.expectedTag else { throw .changedOnServer }
        store(save, parent: parent, in: key)
        noteChange(in: key, by: device)
    }

    /// Takes everything the app keeps out of an account, as Settings does.
    func purge(_ account: String) { endAllZones(of: account, reason: .purged) }

    /// Resets an account's encrypted data.
    func resetEncryptedData(of account: String) { endAllZones(of: account, reason: .encryptedReset) }

    /// Makes every reading position of a zone too old.
    func expirePositions(of zone: HouseholdCloudZone) { zones[zone]?.positionAge += 1 }

    /// Makes every position in an account's list of shared zones too old.
    func expireSharedPositions(of account: String) { accounts[account]?.feed.positionAge += 1 }

    private func endAllZones(of account: String, reason: HouseholdCloudLoss) {
        for zone in zones.keys.filter({ $0.owner == account }).sorted(by: { $0.name < $1.name }) {
            endZone(zone, reason: reason, by: nil)
        }
    }
}

// MARK: - Pushes

extension HouseholdFakeICloud {
    /// What a device has heard and nobody has taken.
    func pushes(for device: String) -> [HouseholdFakePush] { inboxes[device] ?? [] }

    /// Takes what a device has heard.
    func takePushes(for device: String) -> [HouseholdFakePush] { inboxes.removeValue(forKey: device) ?? [] }

    /// How many are held back by ``HouseholdFakePushDelivery/late``.
    func heldPushCount() -> Int { heldPushes.count }

    /// Lets held pushes go, in order or reversed; with `newestOnly`, one for each device as Apple keeps
    /// them.
    func releasePushes(reversed: Bool = false, newestOnly: Bool = false) {
        var going = heldPushes
        heldPushes = []
        if newestOnly {
            var newest: [String: HouseholdFakePush] = [:]
            for push in going { newest[push.device] = push }
            going = newest.values.sorted { $0.number < $1.number }
        }
        for push in reversed ? going.reversed() : going { deliver(push) }
    }

    /// Tells everybody who listens to a zone, but the device that changed it.
    private func push(_ zone: HouseholdCloudZone, by author: String?, also former: Set<String> = []) {
        guard settings.pushes != .never else { return }
        for device in devices.keys.sorted() where device != author {
            guard let account = devices[device] ?? nil, let held = accounts[account] else { continue }
            if account == zone.owner {
                for id in held.ownSubscriptions.keys.sorted() where held.ownSubscriptions[id] == zone.name {
                    send(to: device, account, id, .ownZone(zone.name), zone)
                }
            } else if former.contains(account) || zones[zone]?.share?.participants[account]?.isAccepted == true {
                for id in held.sharedSubscriptions.sorted() { send(to: device, account, id, .sharedDatabase, zone) }
            }
        }
    }

    private func send(to device: String, _ account: String, _ id: String, _ scope: HouseholdCloudSubscription.Scope,
                      _ cause: HouseholdCloudZone) {
        pushNumber += 1
        let push = HouseholdFakePush(number: pushNumber, device: device, account: account, subscription: id, scope: scope,
                                     cause: cause)
        guard settings.pushes == .late else { return deliver(push) }
        heldPushes.append(push)
        if heldPushes.count > Bounds.pushes { heldPushes.removeFirst() }
    }

    /// Hands a push to a device, or keeps the newest for one that cannot be reached.
    private func deliver(_ push: HouseholdFakePush) {
        if offline.contains(push.device) {
            waitingPushes[push.device] = push
        } else {
            hand(over: push)
        }
    }

    private func hand(over push: HouseholdFakePush) {
        var inbox = inboxes[push.device] ?? []
        switch settings.pushes {
        case .outOfOrder: inbox.insert(push, at: 0)
        case .doubled: inbox += [push, push]
        case .prompt, .never, .late: inbox.append(push)
        }
        inboxes[push.device] = Array(inbox.suffix(Bounds.pushes))
    }
}

// MARK: - What the servers keep

extension HouseholdFakeICloud {
    private func next() -> Int {
        sequence += 1
        return sequence
    }

    private func openZone(_ zone: HouseholdCloudZone) {
        incarnations += 1
        var fresh = Zone(incarnation: incarnations)
        fresh.formerNames = tombstones.removeValue(forKey: zone)?.names ?? []
        zones[zone] = fresh
    }

    /// Stores a record under a new mark, whatever was there.
    @discardableResult
    private func store(_ save: HouseholdCloudSave, parent: String?, in zone: HouseholdCloudZone) -> HouseholdCloudRecord {
        tags += 1
        let old = zones[zone]?.records[save.name]?.record
        let record = HouseholdCloudRecord(name: save.name, payload: save.payload, photo: save.photo, changeTag: "tag-\(tags)",
                                          createdAt: old?.createdAt ?? serverNow, modifiedAt: serverNow)
        if let old {
            let versions = (zones[zone]?.versions[save.name] ?? []) + [old]
            zones[zone]?.versions[save.name] = Array(versions.suffix(Bounds.versionsKept))
        }
        zones[zone]?.records[save.name] = Held(record: record, parent: parent, changedAt: next())
        zones[zone]?.removals[save.name] = nil
        stored.append(HouseholdFakeStored(zone: zone, record: record))
        if stored.count > Bounds.logEntries { stored.removeFirst() }
        return record
    }

    /// Takes a record out. In the root-record shape the share goes with its root.
    private func remove(_ name: String, in zone: HouseholdCloudZone) -> Bool {
        guard let held = zones[zone]?.records.removeValue(forKey: name) else { return false }
        zones[zone]?.removals[name] = Removal(parent: held.parent, at: next())
        zones[zone]?.versions[name] = nil
        if name == HouseholdCloudLimits.birthName, zones[zone]?.share?.shape == .rootRecord { endShare(of: zone, by: nil) }
        return true
    }

    /// A zone's records changed: its readers' lists say so, and those who listen hear.
    private func noteChange(in zone: HouseholdCloudZone, by device: String?) {
        for account in readers(of: zone) { accounts[account]?.feed.changedAt[zone] = next() }
        push(zone, by: device)
    }

    /// A zone's share changed. It is a record of the zone like any other, and is never handed over.
    private func noteShareChange(in zone: HouseholdCloudZone, by device: String?) {
        zones[zone]?.shareChangedAt = next()
        for account in readers(of: zone) { accounts[account]?.feed.changedAt[zone] = next() }
        if settings.sharesAndEndingsSendPushes { push(zone, by: device) }
    }

    private func readers(of zone: HouseholdCloudZone) -> [String] {
        (zones[zone]?.share?.participants ?? [:]).filter(\.value.isAccepted).keys.sorted()
    }

    /// Tells an account that a zone shared with it is gone.
    private func lose(_ zone: HouseholdCloudZone, _ account: String, reason: HouseholdCloudLoss) {
        accounts[account]?.feed.lost[zone] = (next(), reason)
        accounts[account]?.feed.changedAt[zone] = nil
    }

    /// Takes somebody off a share. Only one who had accepted loses anything.
    private func takeOff(_ account: String, _ zone: HouseholdCloudZone, reason: HouseholdCloudLoss) {
        let removed = zones[zone]?.share?.participants.removeValue(forKey: account)
        if removed?.isAccepted == true { lose(zone, account, reason: reason) }
    }

    private func endShare(of zone: HouseholdCloudZone, by device: String?) {
        guard zones[zone]?.share != nil else { return }
        let gone = readers(of: zone)
        for account in gone { lose(zone, account, reason: .shareEnded) }
        zones[zone]?.share = nil
        zones[zone]?.shareChangedAt = next()
        if settings.sharesAndEndingsSendPushes { push(zone, by: device, also: Set(gone)) }
    }

    private func endZone(_ zone: HouseholdCloudZone, reason: HouseholdCloudLoss, by device: String?) {
        guard let held = zones[zone] else { return }
        let gone = readers(of: zone)
        for account in gone { lose(zone, account, reason: reason) }
        let names = held.formerNames.union(held.records.keys).union(held.removals.keys)
        tombstones[zone] = Tombstone(reason: reason, names: names)
        zones[zone] = nil
        if settings.sharesAndEndingsSendPushes { push(zone, by: device, also: Set(gone)) }
        guard settings.subscriptionsEndWithTheirZone, let owner = zone.owner else { return }
        let kept = accounts[owner]?.ownSubscriptions.filter { $0.value != zone.name }
        accounts[owner]?.ownSubscriptions = kept ?? [:]
    }
}

// MARK: - Answering: the beginning and the end of a call

extension HouseholdFakeICloud {
    /// Writes a call down and says whose it is, or why it gets no further. A task that was cancelled
    /// asks nothing.
    private func begin(_ call: HouseholdFakeCall, on device: String, zone: HouseholdCloudZone? = nil, names: [String] = [],
                       removed: [String] = []) throws(HouseholdCloudError) -> String {
        guard !Task.isCancelled else { throw .unreachable }
        let signedIn = devices[device] ?? nil
        note(call, on: device, signedIn, zone, names, removed)
        guard let account = signedIn else { throw .noAccount }
        guard accounts[account]?.isRestricted != true else { throw .restricted }
        guard !offline.contains(device) else { throw .unreachable }
        if let error = script(call, device, landsFirst: false) { throw error }
        return account
    }

    /// The end of a call that was carried out: its answer may be lost all the same.
    private func end(_ call: HouseholdFakeCall, on device: String) throws(HouseholdCloudError) {
        if let error = script(call, device, landsFirst: true) { throw error }
    }

    private func note(_ call: HouseholdFakeCall, on device: String, _ account: String?, _ zone: HouseholdCloudZone?,
                      _ names: [String], _ removed: [String]) {
        var named = zone
        if let zone, zone.owner == nil { named = HouseholdCloudZone(name: zone.name, owner: account) }
        entries.append(HouseholdFakeLogEntry(device: device, account: account, call: call, zone: named, names: names,
                                             removed: removed))
        if entries.count > Bounds.logEntries { entries.removeFirst() }
        counts[device, default: [:]][call, default: 0] += 1
    }

    /// The first scripted answer that fits, used up by one.
    private func script(_ call: HouseholdFakeCall, _ device: String, landsFirst: Bool) -> HouseholdCloudError? {
        let found = scripted.firstIndex {
            $0.left > 0 && $0.landsFirst == landsFirst && ($0.call ?? call) == call && ($0.device ?? device) == device
        }
        guard let found else { return nil }
        scripted[found].left -= 1
        let error = scripted[found].error
        if scripted[found].left == 0 { scripted.remove(at: found) }
        return error
    }

    private func reach(_ zone: HouseholdCloudZone, from device: String) throws(HouseholdCloudError) {
        guard !blockages.contains(Blockage(zone: zone, device: nil)), !blockages.contains(Blockage(zone: zone, device: device)) else {
            throw .unreachable
        }
    }

    /// The server's name for a zone of one's own that is there.
    private func ownZone(_ name: String, of account: String, on device: String) throws(HouseholdCloudError) -> HouseholdCloudZone {
        let zone = HouseholdCloudZone(name: name, owner: account)
        try reach(zone, from: device)
        guard zones[zone] != nil else { throw .zoneLost(lossShown(tombstones[zone]?.reason)) }
        return zone
    }

    /// The server's name for a zone this account may read, its own or one it accepted.
    private func readable(_ zone: HouseholdCloudZone, by account: String,
                          on device: String) throws(HouseholdCloudError) -> HouseholdCloudZone {
        guard zone.owner != nil else { return try ownZone(zone.name, of: account, on: device) }
        try reach(zone, from: device)
        guard zones[zone]?.share?.participants[account]?.isAccepted == true else {
            throw .zoneLost(lossShown(accounts[account]?.feed.lost[zone]?.reason))
        }
        return zone
    }

    private func lossShown(_ reason: HouseholdCloudLoss?) -> HouseholdCloudLoss {
        settings.readingSaysOnlyMissing ? .missing : reason ?? .missing
    }

    private func encode(_ position: Position) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        do {
            return try encoder.encode(position)
        } catch {
            Issue.record("a position could not be written: \(error)")
            return Data()
        }
    }

    private func decode(_ data: Data) throws(HouseholdCloudError) -> Position {
        do {
            return try JSONDecoder().decode(Position.self, from: data)
        } catch {
            throw .positionExpired
        }
    }
}

// MARK: - Answering: accounts and one's own zones

extension HouseholdFakeICloud {
    fileprivate func account(asked device: String) -> HouseholdCloudAccount {
        guard !Task.isCancelled else { return .unknown }
        let signedIn = devices[device] ?? nil
        note(.account, on: device, signedIn, nil, [], [])
        guard let account = signedIn else { return .none }
        guard accounts[account]?.isRestricted != true else { return .restricted }
        guard !offline.contains(device), !unknownAccounts.contains(device) else { return .unknown }
        return .available(recordName: account)
    }

    fileprivate func ownZoneNames(for device: String) throws(HouseholdCloudError) -> Set<String> {
        let account = try begin(.ownZoneNames, on: device)
        try end(.ownZoneNames, on: device)
        return zones(of: account)
    }

    fileprivate func makeOwnZone(_ name: String, for device: String) throws(HouseholdCloudError) {
        let zone = HouseholdCloudZone(name: name)
        let account = try begin(.makeOwnZone, on: device, zone: zone)
        let key = HouseholdCloudZone(name: name, owner: account)
        try reach(key, from: device)
        if zones[key] == nil {
            guard zones(of: account).count < Bounds.zonesPerAccount else { throw .refused(code: 15) }
            openZone(key)
        }
        try end(.makeOwnZone, on: device)
    }

    fileprivate func deleteOwnZone(_ name: String, for device: String) throws(HouseholdCloudError) {
        let account = try begin(.deleteOwnZone, on: device, zone: HouseholdCloudZone(name: name))
        let key = HouseholdCloudZone(name: name, owner: account)
        try reach(key, from: device)
        endZone(key, reason: .deleted, by: device)
        try end(.deleteOwnZone, on: device)
    }

    fileprivate func save(_ records: [HouseholdCloudSave], removing names: [String], in ownName: String, parent: String?,
                          for device: String) throws(HouseholdCloudError) -> HouseholdCloudSaveResult {
        let account = try begin(.save, on: device, zone: HouseholdCloudZone(name: ownName), names: records.map(\.name),
                                removed: names)
        let zone = try ownZone(ownName, of: account, on: device)
        try checkRequest(records, names)
        var result = HouseholdCloudSaveResult()
        let stop = takeStop(device)
        if accounts[account]?.isFull == true, !records.isEmpty {
            result.failure = .storageFull
        } else {
            for (index, record) in records.enumerated() where index < stop?.after ?? .max {
                put(record, parent: parent, in: zone, &result)
            }
        }
        if let stop, records.count + names.count > stop.after {
            result.failure = result.failure ?? stop.error
        } else {
            for name in names {
                _ = remove(name, in: zone)
                result.removed.append(name)
            }
        }
        if !result.saved.isEmpty || !result.removed.isEmpty { noteChange(in: zone, by: device) }
        try end(.save, on: device)
        return result
    }

    /// What Apple refuses before it looks at any record.
    private func checkRequest(_ records: [HouseholdCloudSave], _ removed: [String]) throws(HouseholdCloudError) {
        let names = records.map(\.name) + removed
        guard Set(names).count == names.count, names.allSatisfy({ (1 ... 255).contains($0.utf8.count) }) else {
            throw .refused(code: 12)
        }
        guard names.count <= settings.countLimit else { throw .tooLarge }
        guard records.map(\.payload.count).reduce(0, +) <= settings.byteLimit else { throw .tooLarge }
    }

    private func takeStop(_ device: String) -> Stop? {
        guard let index = stops.firstIndex(where: { ($0.device ?? device) == device }) else { return nil }
        return stops.remove(at: index)
    }

    /// Saves one record only if the server's copy is the one it replaces.
    private func put(_ save: HouseholdCloudSave, parent: String?, in zone: HouseholdCloudZone,
                     _ result: inout HouseholdCloudSaveResult) {
        let current = zones[zone]?.records[save.name]?.record
        if var copy = current, copy.changeTag != save.expectedTag {
            if settings.conflictsLackPhotos { copy.photo = nil }
            result.conflicts.append(copy)
        } else if current == nil, save.expectedTag != nil {
            result.missing.append(save.name)
        } else if save.payload.count > settings.recordByteLimit {
            result.failure = result.failure ?? .tooLarge
        } else if let parent, parent == save.name || zones[zone]?.records[parent] == nil {
            // A parent has to be there, or come earlier in the same request; nothing is its own.
            result.failure = result.failure ?? .refused(code: 31)
        } else if current == nil, zones[zone]?.records.count ?? 0 >= Bounds.recordsPerZone {
            result.failure = result.failure ?? .refused(code: 15)
        } else {
            result.saved.append(store(save, parent: parent, in: zone))
        }
    }
}

// MARK: - Answering: reading

extension HouseholdFakeICloud {
    /// A place in a zone's list of changes.
    private struct Change {
        /// What changed there.
        enum Kind { case record(HouseholdCloudRecord), removal(String), share }
        var at: Int
        var kind: Kind
    }

    fileprivate func page(of zone: HouseholdCloudZone, since position: Data?, namesOnly: Bool,
                          for device: String) throws(HouseholdCloudError) -> HouseholdCloudPage {
        let account = try begin(.page, on: device, zone: zone)
        let key = try readable(zone, by: account, on: device)
        guard let held = zones[key] else { throw .zoneLost(.missing) }
        var page: HouseholdCloudPage
        let reading = try resume(position, key, held)
        if reading.position.isLate {
            page = latePage(reading.position, held, for: account, owner: key.owner)
        } else {
            page = plainPage(reading.position, held, for: account, owner: key.owner)
            if reading.bringsFormerNames { page.removed += held.formerNames.subtracting(held.records.keys).sorted() }
        }
        if namesOnly { page.records = page.records.map(Self.bare) }
        if settings.deliversTwice { page.records = page.records.flatMap { [$0, $0] } }
        try end(.page, on: device)
        return page
    }

    fileprivate func marks(of names: [String], in zone: HouseholdCloudZone,
                           for device: String) throws(HouseholdCloudError) -> [HouseholdCloudRecord] {
        let account = try begin(.marks, on: device, zone: zone, names: names)
        let key = try readable(zone, by: account, on: device)
        guard names.count <= settings.countLimit else { throw .tooLarge }
        guard let held = zones[key] else { throw .zoneLost(.missing) }
        try end(.marks, on: device)
        return Set(names).sorted().compactMap { name in
            guard let record = held.records[name] else { return nil }
            return sees(account, key.owner, name, record.parent, held) ? Self.bare(record.record) : nil
        }
    }

    private static func bare(_ record: HouseholdCloudRecord) -> HouseholdCloudRecord {
        var copy = record
        copy.payload = Data()
        copy.photo = nil
        return copy
    }

    /// In the root-record shape only the root and its children are shared.
    private func sees(_ account: String, _ owner: String?, _ name: String, _ parent: String?, _ zone: Zone) -> Bool {
        guard account != owner, zone.share?.shape == .rootRecord else { return true }
        return name == HouseholdCloudLimits.birthName || parent == HouseholdCloudLimits.birthName
    }

    /// Where a reading goes on from, and whether it is owed the names of a zone that went before.
    private func resume(_ data: Data?, _ zone: HouseholdCloudZone,
                        _ held: Zone) throws(HouseholdCloudError) -> (position: Position, bringsFormerNames: Bool) {
        let fresh = Position(zone: zone, incarnation: held.incarnation, age: held.positionAge, floor: sequence)
        guard let data else { return (fresh, false) }
        let position = try decode(data)
        guard position.zone == zone else { throw .positionExpired }
        if position.incarnation != held.incarnation, !settings.remadeZoneExpiresPositions { return (fresh, true) }
        guard position.incarnation == held.incarnation, position.age == held.positionAge else { throw .positionExpired }
        return (position, false)
    }

    private func changes(in held: Zone, after position: Position, for account: String, owner: String?) -> [Change] {
        var found: [Change] = []
        for (name, record) in held.records where record.changedAt > position.sequence {
            guard sees(account, owner, name, record.parent, held) else { continue }
            found.append(Change(at: record.changedAt, kind: .record(record.record)))
        }
        for (name, removal) in held.removals where removal.at > max(position.sequence, position.floor) {
            guard sees(account, owner, name, removal.parent, held) else { continue }
            found.append(Change(at: removal.at, kind: .removal(name)))
        }
        if let at = held.shareChangedAt, at > position.sequence { found.append(Change(at: at, kind: .share)) }
        return found.sorted { $0.at < $1.at }
    }

    private func plainPage(_ position: Position, _ held: Zone, for account: String, owner: String?) -> HouseholdCloudPage {
        let all = changes(in: held, after: position, for: account, owner: owner)
        let size = min(max(settings.pageSize ?? HouseholdCloudLimits.pageSize, 1), HouseholdCloudLimits.pageSize)
        let mine = all.prefix(size)
        var page = HouseholdCloudPage(position: Data(), moreComing: all.count > size)
        for change in mine {
            switch change.kind {
            case .record(let record): page.records.append(record)
            case .removal(let name): page.removed.append(name)
            case .share: break
            }
        }
        var after = position
        if page.moreComing {
            after.sequence = mine.last?.at ?? position.sequence
        } else {
            after.sequence = sequence
            after.isLate = !oldVersions(after, held, for: account, owner: owner).isEmpty
            page.moreComing = after.isLate
            if !after.isLate { after.start = after.sequence }
        }
        page.position = encode(after)
        return page
    }

    /// The last superseded version of each record this reading has brought, where that is asked for.
    private func oldVersions(_ position: Position, _ held: Zone, for account: String, owner: String?) -> [HouseholdCloudRecord] {
        guard settings.deliversOldVersionsLate else { return [] }
        let brought = held.records.filter { $0.value.changedAt > position.start && $0.value.changedAt <= position.sequence }
        return brought.keys.sorted().compactMap { name in
            guard sees(account, owner, name, held.records[name]?.parent, held) else { return nil }
            return held.versions[name]?.last
        }
    }

    private func latePage(_ position: Position, _ held: Zone, for account: String, owner: String?) -> HouseholdCloudPage {
        var after = position
        after.isLate = false
        after.start = after.sequence
        let more = !changes(in: held, after: after, for: account, owner: owner).isEmpty
        return HouseholdCloudPage(records: oldVersions(position, held, for: account, owner: owner), position: encode(after),
                                  moreComing: more)
    }
}

// MARK: - Answering: sharing one's own

extension HouseholdFakeICloud {
    private func value(of share: HouseholdFakeShare) -> HouseholdCloudShare {
        HouseholdCloudShare(link: share.link, isOpenToLink: share.isOpen, readers: Set(share.participants.keys),
                            writers: Set(share.participants.filter(\.value.mayWrite).keys), createdAt: share.createdAt)
    }

    fileprivate func share(on ownName: String, shape: HouseholdShelfShape,
                           for device: String) throws(HouseholdCloudError) -> HouseholdCloudShare? {
        let account = try begin(.share, on: device, zone: HouseholdCloudZone(name: ownName))
        let zone = try ownZone(ownName, of: account, on: device)
        try end(.share, on: device)
        guard let share = zones[zone]?.share, share.shape == shape else { return nil }
        return value(of: share)
    }

    fileprivate func makeShare(on ownName: String, shape: HouseholdShelfShape, openToLink: Bool,
                               for device: String) throws(HouseholdCloudError) -> HouseholdCloudShare {
        let account = try begin(.makeShare, on: device, zone: HouseholdCloudZone(name: ownName))
        let zone = try ownZone(ownName, of: account, on: device)
        if let held = zones[zone]?.share { throw held.shape == shape ? .changedOnServer : .refused(code: 30) }
        if shape == .rootRecord, zones[zone]?.records[HouseholdCloudLimits.birthName] == nil { throw .notFound }
        guard accounts[account]?.isFull != true, accounts[account]?.cannotMakeShares != true else { throw .storageFull }
        links += 1
        let link = "https://www.icloud.com/share/0fake" + String(repeating: "0", count: max(0, 6 - "\(links)".count)) + "\(links)"
        let share = HouseholdFakeShare(link: link, shape: shape, isOpen: openToLink, createdAt: serverNow)
        zones[zone]?.share = share
        noteShareChange(in: zone, by: device)
        try end(.makeShare, on: device)
        return value(of: share)
    }

    fileprivate func changeShare(on ownName: String, shape: HouseholdShelfShape, _ change: HouseholdCloudShareChange,
                                 for device: String) throws(HouseholdCloudError) -> HouseholdCloudShareResult {
        let account = try begin(.changeShare, on: device, zone: HouseholdCloudZone(name: ownName),
                                names: change.adding.sorted(), removed: change.removing.sorted())
        let zone = try ownZone(ownName, of: account, on: device)
        guard let share = zones[zone]?.share, share.shape == shape else { throw .notFound }
        let isOpen = change.openToLink ?? share.isOpen
        guard !isOpen || (change.adding.isEmpty && change.removing.isEmpty) else { throw .refused(code: 12) }
        let found: Set<String> = settings.lookupsAreRefused ? [] : change.adding.filter { accounts[$0] != nil }
        let newcomers = found.subtracting(share.participants.keys).subtracting([account])
        guard share.participants.count + newcomers.count <= Bounds.participants else { throw .refused(code: 29) }
        zones[zone]?.share?.isOpen = isOpen
        if share.isOpen, !isOpen {
            for (person, held) in share.participants where held.cameByLink { takeOff(person, zone, reason: .shareEnded) }
        }
        for person in change.removing.sorted() { takeOff(person, zone, reason: .shareEnded) }
        for person in newcomers.sorted() {
            zones[zone]?.share?.participants[person] = HouseholdFakeParticipant(isAccepted: false)
        }
        noteShareChange(in: zone, by: device)
        try end(.changeShare, on: device)
        guard let now = zones[zone]?.share else { throw .notFound }
        return HouseholdCloudShareResult(share: value(of: now), notFound: change.adding.subtracting(found))
    }
}

// MARK: - Answering: others' zones

extension HouseholdFakeICloud {
    fileprivate func join(link: String, expecting expected: HouseholdCloudZone, for device: String) throws(HouseholdCloudError) {
        let account = try begin(.join, on: device, zone: expected, names: [link])
        let led = zones.first { $0.value.share?.link == link }?.key
        guard let zone = led, let share = zones[zone]?.share, zone.owner != account else { throw .notFound }
        try reach(zone, from: device)
        guard zone == expected else { throw .notFound }
        if let mine = share.participants[account] {
            if !mine.isAccepted { accept(zone, account, device) }
        } else {
            guard share.isOpen else { throw settings.uninvitedJoin }
            guard share.participants.count < Bounds.participants else { throw .refused(code: 29) }
            zones[zone]?.share?.participants[account] = HouseholdFakeParticipant(isAccepted: false, cameByLink: true)
            accept(zone, account, device)
        }
        try end(.join, on: device)
    }

    private func accept(_ zone: HouseholdCloudZone, _ account: String, _ device: String) {
        zones[zone]?.share?.participants[account]?.isAccepted = true
        noteShareChange(in: zone, by: device)
        guard settings.zoneVanishesOnSecondAccept, zones[zone]?.share?.shape == .wholeZone else { return }
        if readers(of: zone).count >= 2 { endZone(zone, reason: settings.vanishedZoneLoss, by: nil) }
    }

    fileprivate func sharedZones(for device: String) throws(HouseholdCloudError) -> Set<HouseholdCloudZone> {
        let account = try begin(.sharedZones, on: device)
        try end(.sharedZones, on: device)
        return sharedZones(of: account)
    }

    fileprivate func sharedZoneChanges(since position: Data?,
                                       for device: String) throws(HouseholdCloudError) -> HouseholdCloudZoneChanges {
        let account = try begin(.sharedZoneChanges, on: device)
        let feed = accounts[account]?.feed ?? Feed()
        var since = Position(account: account, age: feed.positionAge)
        if let position {
            since = try decode(position)
            guard since.zone == nil, since.account == account, since.age == feed.positionAge else { throw .positionExpired }
        }
        var after = since
        after.sequence = sequence
        var changes = HouseholdCloudZoneChanges(position: encode(after))
        for zone in sharedZones(of: account).sorted(by: Self.inOrder) where feed.changedAt[zone] ?? 0 > since.sequence {
            let cameBack = position != nil && feed.lost[zone]?.at ?? 0 > since.sequence
            if !cameBack || [.changedOnly, .lostAndChanged].contains(settings.remadeZoneNews) { changes.changed.append(zone) }
            if cameBack, [.lostOnly, .lostAndChanged].contains(settings.remadeZoneNews) {
                changes.lost[zone] = feed.lost[zone]?.reason
            }
        }
        let gone = feed.lost.filter { $0.value.at > since.sequence && feed.changedAt[$0.key] == nil }
        if position != nil || settings.firstChangesTellOldLosses { changes.lost.merge(gone.mapValues(\.reason)) { old, _ in old } }
        try end(.sharedZoneChanges, on: device)
        return changes
    }

    private static func inOrder(_ one: HouseholdCloudZone, _ other: HouseholdCloudZone) -> Bool {
        (one.owner ?? "", one.name) < (other.owner ?? "", other.name)
    }

    fileprivate func leave(_ zone: HouseholdCloudZone, shape: HouseholdShelfShape,
                           for device: String) throws(HouseholdCloudError) {
        let account = try begin(.leave, on: device, zone: zone)
        guard zone.owner != nil, zone.owner != account else { throw .refused(code: 12) }
        try reach(zone, from: device)
        if let share = zones[zone]?.share, share.shape == shape, share.participants[account]?.isAccepted == true {
            if settings.leavingIsUnseen {
                zones[zone]?.share?.participants[account]?.isAccepted = false
                lose(zone, account, reason: .shareEnded)
            } else {
                takeOff(account, zone, reason: .shareEnded)
            }
            noteShareChange(in: zone, by: device)
        }
        try end(.leave, on: device)
    }
}

// MARK: - Answering: subscriptions

extension HouseholdFakeICloud {
    fileprivate func saveSubscriptions(_ subscriptions: [HouseholdCloudSubscription],
                                       for device: String) throws(HouseholdCloudError) {
        let account = try begin(.saveSubscriptions, on: device, names: subscriptions.map(\.id))
        var failure: HouseholdCloudError?
        for subscription in subscriptions {
            let count = (accounts[account]?.sharedSubscriptions.count ?? 0) + (accounts[account]?.ownSubscriptions.count ?? 0)
            switch subscription.scope {
            case _ where count >= Bounds.subscriptions:
                failure = failure ?? .refused(code: 15)
            case .sharedDatabase:
                accounts[account]?.sharedSubscriptions.insert(subscription.id)
            case .ownZone(let name):
                do {
                    _ = try ownZone(name, of: account, on: device)
                    accounts[account]?.ownSubscriptions[subscription.id] = name
                } catch {
                    failure = failure ?? error
                }
            }
        }
        if let failure { throw failure }
        try end(.saveSubscriptions, on: device)
    }

    fileprivate func removeSubscriptions(shared: [String], own: [String], for device: String) throws(HouseholdCloudError) {
        let account = try begin(.removeSubscriptions, on: device, removed: shared + own)
        for id in shared { accounts[account]?.sharedSubscriptions.remove(id) }
        for id in own { accounts[account]?.ownSubscriptions[id] = nil }
        try end(.removeSubscriptions, on: device)
    }
}
