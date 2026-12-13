// HouseholdCloudKitDatabase.swift
// CloudKitSync
//
// The household's only conversation with CloudKit. Everything the carrier asks for as plain values
// (HouseholdCloudTypes.swift) is turned into CloudKit calls here and what comes back is turned into
// plain values again; nothing here tries twice, waits, remembers or decides. Kept in one file so that
// what Apple is ever told, and what is ever read off somebody's Apple Account, can be read in one place:
//
//   - one record type with a sealed payload and an optional sealed photo, and no other field;
//   - shares with no title, picture or type, that nobody but their owner can write to;
//   - of the people on a share: the record id Apple made for them in this app, whether they are its
//     owner, what they may do and whether they have left. Never a name, an address or a number;
//   - subscriptions that show nothing and say nothing.
//
// Requests to be let in (iOS 26) are off in a new share, and this file never touches that switch: the
// SDK's header says it starts off, a new share reads off, and setting it stops a process that lacks the
// entitlement for it (tried on macOS 26.5, 2026-12-03).
//
// CloudKit raises exceptions that Swift cannot catch for an empty or long name and for adding or
// removing a share's owner. Some of those names come from other people, so every name is checked
// before CloudKit sees it.

import CloudKit
import FernletFoundation
import Foundation

// MARK: - The conformer

/// The household's carrier's way to CloudKit.
///
/// Making one touches nothing but this object: no network, no account. Its only stored reference is
/// CloudKit's container, which is thread-safe.
public nonisolated final class HouseholdCloudKitDatabase: HouseholdCloudDatabase {
    /// The share record's name in the root-record shape. The whole-zone shape's is Apple's own.
    static let rootShareName = "household-share"
    /// The folder, in the temporary directory, that holds a save's photo files while it runs.
    static let photoFolderName = "household-photos"
    /// The longest name CloudKit takes, in bytes, for a record, a zone, an owner or a subscription.
    static let maxNameBytes = 255
    /// The largest archived reading position worth opening.
    static let maxPositionBytes = 64 * 1024
    /// How long CloudKit may say nothing during a request, in seconds.
    static let requestTimeout: TimeInterval = 60
    /// How long a request may take in all, in seconds: a batch of photos on a slow network.
    static let resourceTimeout: TimeInterval = 5 * 60

    /// The households' own iCloud container (owner, 2026-12-11), apart from the one that holds Fernlet's
    /// synced data: neither can disturb the other's zones, and a record type deployed for households can
    /// never be in Fernlet's schema. Nothing else is stored in it.
    public static let containerIdentifier = "iCloud.MBO.Fernlet.Household"

    private let container: CKContainer

    /// Makes a way to CloudKit.
    public init(container: CKContainer = CKContainer(identifier: HouseholdCloudKitDatabase.containerIdentifier)) {
        self.container = container
    }

    /// One's own zones.
    private var privateDatabase: CKDatabase { container.privateCloudDatabase }
    /// What others share with this account.
    private var sharedDatabase: CKDatabase { container.sharedCloudDatabase }

    private func database(of zone: HouseholdCloudZone) -> CKDatabase {
        zone.owner == nil ? privateDatabase : sharedDatabase
    }

    /// Asks a database something, with an end to how long that may take. CloudKit's own default is seven
    /// days for one request, and only one refresh of a household runs at a time.
    private func ask<Answer>(_ database: CKDatabase,
                             _ body: @Sendable (CKDatabase) async throws -> Answer) async throws -> Answer {
        try await database.configuredWith(configuration: patience(), body: body)
    }

    /// Asks the container something, as ``ask(_:_:)``.
    private func askContainer<Answer>(_ body: @Sendable (CKContainer) async throws -> Answer) async throws -> Answer {
        try await container.configuredWith(configuration: patience(), body: body)
    }

    /// How long a request may take. Somebody is looking at the screen whenever one runs.
    private func patience() -> CKOperation.Configuration {
        let configuration = Self.newPatience()
        configuration.container = container
        return configuration
    }

    /// See ``patience()``.
    static func newPatience() -> CKOperation.Configuration {
        let configuration = CKOperation.Configuration()
        configuration.qualityOfService = .userInitiated
        configuration.timeoutIntervalForRequest = requestTimeout
        configuration.timeoutIntervalForResource = resourceTimeout
        return configuration
    }

    // MARK: The account

    public func account() async -> HouseholdCloudAccount {
        do {
            let status = try await askContainer { try await $0.accountStatus() }
            guard status == .available else { return Self.account(status: status, recordName: nil) }
            let me = try await askContainer { try await $0.userRecordID() }
            return Self.account(status: status, recordName: me.recordName)
        } catch {
            return .unknown
        }
    }

    /// What a status and the record id Apple made for the person say.
    static func account(status: CKAccountStatus, recordName: String?) -> HouseholdCloudAccount {
        switch status {
        case .available:
            guard let recordName, isName(recordName), recordName != CKCurrentUserDefaultName else { return .unknown }
            return .available(recordName: recordName)
        case .noAccount: return .none
        case .restricted: return .restricted
        case .couldNotDetermine, .temporarilyUnavailable: return .unknown
        @unknown default: return .unknown
        }
    }

    // MARK: One's own zones

    public func ownZoneNames() async throws(HouseholdCloudError) -> Set<String> {
        do {
            let zones = try await ask(privateDatabase) { try await $0.allRecordZones() }
            return Set(zones.map(\.zoneID.zoneName).filter { $0 != CKRecordZone.ID.defaultZoneName })
        } catch {
            throw HouseholdCloudErrors.map(error)
        }
    }

    public func makeOwnZone(_ name: String) async throws(HouseholdCloudError) {
        let zone = try Self.ownZoneID(name)
        do {
            let results = try await ask(privateDatabase) { try await $0.modifyRecordZones(saving: [CKRecordZone(zoneID: zone)], deleting: []) }
            try Self.check(results.saveResults.values.map { $0.map { _ in () } })
        } catch {
            throw HouseholdCloudErrors.map(error)
        }
    }

    public func deleteOwnZone(_ name: String) async throws(HouseholdCloudError) {
        let zone = try Self.ownZoneID(name)
        do {
            let results = try await ask(privateDatabase) { try await $0.modifyRecordZones(saving: [], deleting: [zone]) }
            try Self.check(Array(results.deleteResults.values))
        } catch {
            let mapped = HouseholdCloudErrors.map(error)
            guard !HouseholdCloudErrors.saysGone(mapped) else { return }
            throw mapped
        }
    }

    // MARK: Reading

    public func page(of zone: HouseholdCloudZone, since position: Data?,
                     namesOnly: Bool) async throws(HouseholdCloudError) -> HouseholdCloudPage {
        let id = try Self.zoneID(zone)
        let token = try position.map(Self.token(in:))
        do {
            let keys = namesOnly ? [] : Self.contentKeys
            let changes = try await ask(database(of: zone)) {
                try await $0.recordZoneChanges(inZoneWith: id, since: token, desiredKeys: keys, resultsLimit: HouseholdCloudLimits.pageSize)
            }
            let records = try Self.records(changes.modificationResultsByID.mapValues { $0.map(\.record) }, namesOnly: namesOnly)
            let removed = changes.deletions.filter { Self.isRow(type: $0.recordType, name: $0.recordID.recordName) }
            return HouseholdCloudPage(records: records, removed: removed.map(\.recordID.recordName).sorted(),
                                      position: try Self.position(of: changes.changeToken), moreComing: changes.moreComing)
        } catch {
            throw Self.readingError(HouseholdCloudErrors.map(error), isShared: zone.owner != nil)
        }
    }

    public func marks(of names: [String], in zone: HouseholdCloudZone) async throws(HouseholdCloudError) -> [HouseholdCloudRecord] {
        let id = try Self.zoneID(zone)
        let asked = Set(names).filter(Self.isName).sorted()
        guard !asked.isEmpty else { return [] }
        do {
            let ids = asked.map { CKRecord.ID(recordName: $0, zoneID: id) }
            let found = try await ask(database(of: zone)) { try await $0.records(for: ids, desiredKeys: []) }
            return try Self.marks(found)
        } catch {
            throw Self.readingError(HouseholdCloudErrors.map(error), isShared: zone.owner != nil)
        }
    }

    // MARK: Writing

    public func save(_ records: [HouseholdCloudSave], removing names: [String], in ownZone: String,
                     parent: String?) async throws(HouseholdCloudError) -> HouseholdCloudSaveResult {
        let zone = try Self.ownZoneID(ownZone)
        try Self.check(records, removing: names, parent: parent)
        var result = HouseholdCloudSaveResult()
        guard !records.isEmpty || !names.isEmpty else { return result }
        let folder = HouseholdPhotoFolder()
        defer { folder.remove() }
        do {
            let bases = try await bases(of: records, in: zone)
            let sorted = Self.sort(records, by: bases)
            result.missing = sorted.missing
            var conflicts = sorted.conflicts
            var failures = sorted.failures
            if !sorted.ready.isEmpty || !names.isEmpty {
                let built = try Self.build(sorted.ready, bases: bases, zone: zone, parent: parent, folder: folder)
                let goners = names.map { CKRecord.ID(recordName: $0, zoneID: zone) }
                let told = try await ask(privateDatabase) {
                    try await $0.modifyRecords(saving: built, deleting: goners, savePolicy: .ifServerRecordUnchanged, atomically: false)
                }
                Self.note(told.saveResults, of: sorted.ready, in: &result, conflicts: &conflicts, failures: &failures)
                Self.note(told.deleteResults, of: names, in: &result, failures: &failures)
            }
            await readConflicts(conflicts, in: zone, into: &result, failures: &failures)
            result.failure = HouseholdCloudErrors.mostTelling(failures)
            return result
        } catch {
            throw HouseholdCloudErrors.map(error)
        }
    }

    /// The stored copies a save replaces, with no payload or photo: enough to compare the version mark
    /// and to write to, so that nothing but the mark has to be kept on the phone.
    private func bases(of records: [HouseholdCloudSave], in zone: CKRecordZone.ID) async throws -> [String: HouseholdSaveBase] {
        let replacing = records.filter { $0.expectedTag != nil }.map(\.name)
        guard !replacing.isEmpty else { return [:] }
        let ids = replacing.map { CKRecord.ID(recordName: $0, zoneID: zone) }
        let found = try await ask(privateDatabase) { try await $0.records(for: ids, desiredKeys: []) }
        return Dictionary(found.map { ($0.key.recordName, Self.base($0.value)) }, uniquingKeysWith: { first, _ in first })
    }

    /// Reads, whole, the stored copies that stood in a save's way. What could not be read is left out
    /// of every list, which says it was not written.
    private func readConflicts(_ names: [String], in zone: CKRecordZone.ID, into result: inout HouseholdCloudSaveResult,
                               failures: inout [HouseholdCloudError]) async {
        guard !names.isEmpty else { return }
        do {
            let ids = names.map { CKRecord.ID(recordName: $0, zoneID: zone) }
            let found = try await ask(privateDatabase) { try await $0.records(for: ids, desiredKeys: Self.contentKeys) }
            Self.note(conflicts: names, found: found, in: &result, failures: &failures)
        } catch {
            failures.append(HouseholdCloudErrors.map(error))
        }
    }

    // MARK: One's own share

    public func share(on ownZone: String, shape: HouseholdShelfShape) async throws(HouseholdCloudError) -> HouseholdCloudShare? {
        let zone = try Self.ownZoneID(ownZone)
        do {
            guard let share = try await fetchShare(on: zone, shape: shape) else { return nil }
            return try Self.value(of: share)
        } catch {
            throw HouseholdCloudErrors.map(error)
        }
    }

    public func makeShare(on ownZone: String, shape: HouseholdShelfShape,
                          openToLink: Bool) async throws(HouseholdCloudError) -> HouseholdCloudShare {
        let zone = try Self.ownZoneID(ownZone)
        do {
            if let share = try await fetchShare(on: zone, shape: shape) { return try Self.value(of: share) }
            var root: CKRecord?
            if shape == .rootRecord {
                let birth = CKRecord.ID(recordName: HouseholdCloudLimits.birthName, zoneID: zone)
                root = try await ask(privateDatabase) { try await $0.record(for: birth) }
            }
            let share = try Self.newShare(on: zone, shape: shape, root: root, openToLink: openToLink)
            return try Self.value(of: try await saveShare(share, with: root))
        } catch let error as CKError {
            guard let share = error.serverRecord as? CKShare else { throw HouseholdCloudErrors.map(error) }
            return try Self.value(of: share)
        } catch {
            throw HouseholdCloudErrors.map(error)
        }
    }

    public func changeShare(on ownZone: String, shape: HouseholdShelfShape,
                            _ change: HouseholdCloudShareChange) async throws(HouseholdCloudError) -> HouseholdCloudShareResult {
        let zone = try Self.ownZoneID(ownZone)
        do {
            guard let share = try await fetchShare(on: zone, shape: shape) else { throw HouseholdCloudError.notFound }
            let people = share.participants.map(Self.person)
            let plan = try HouseholdSharePlan(change, people: people, permission: share.publicPermission)
            let looked = try await lookUp(plan.lookUp, sharedBy: share)
            let didChange = Self.apply(plan, joining: looked.found, to: share)
            let saved = didChange ? try await saveShare(share, with: nil) : share
            return HouseholdCloudShareResult(share: try Self.value(of: saved), notFound: plan.malformed.union(looked.notFound))
        } catch {
            throw HouseholdCloudErrors.map(error)
        }
    }

    private func fetchShare(on zone: CKRecordZone.ID, shape: HouseholdShelfShape) async throws -> CKShare? {
        let id = CKRecord.ID(recordName: Self.shareName(shape), zoneID: zone)
        do {
            return try await ask(privateDatabase) { try await $0.record(for: id) } as? CKShare
        } catch {
            guard HouseholdCloudErrors.map(error) == .notFound else { throw error }
            return nil
        }
    }

    /// Saves a share, and in the root-record shape its root with it, all or nothing and only if
    /// nobody changed it since it was read.
    private func saveShare(_ share: CKShare, with root: CKRecord?) async throws -> CKShare {
        let records = [root, share].compactMap { $0 }
        let results = try await ask(privateDatabase) {
            try await $0.modifyRecords(saving: records, deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: true)
        }
        let told = results.saveResults.first { $0.key.recordName == share.recordID.recordName }?.value
        // CloudKit's own error is passed on: it holds the share that is there already.
        if case .failure(let error)? = told, HouseholdCloudErrors.map(error) == .changedOnServer { throw error }
        try Self.check(results.saveResults.values.map { $0.map { _ in () } })
        guard let saved = try told?.get() as? CKShare else { throw HouseholdCloudError.unreachable }
        return saved
    }

    /// Finds people by the record id Apple made for them in this app, to let them in to read only.
    ///
    /// The account's own id is never looked up: adding a share's owner to it stops the app.
    private func lookUp(_ names: Set<String>, sharedBy share: CKShare)
        async throws -> (found: [CKShare.Participant], notFound: Set<String>) {
        guard !names.isEmpty else { return ([], []) }
        let me = try await askContainer { try await $0.userRecordID() }.recordName
        let own: Set<String> = [me, CKCurrentUserDefaultName, share.owner.userIdentity.userRecordID?.recordName ?? me]
        let asked = names.subtracting(own)
        var missed = names.intersection(own)
        guard !asked.isEmpty else { return ([], missed) }
        let results: [CKRecord.ID: Result<CKShare.Participant, any Error>]
        do {
            let ids = asked.sorted().map { CKRecord.ID(recordName: $0) }
            results = try await askContainer { try await $0.shareParticipants(forUserRecordIDs: ids) }
        } catch {
            guard HouseholdCloudErrors.isLookupMiss(error) else { throw error }
            return ([], names)
        }
        var found: [CKShare.Participant] = []
        // R2: bounded by the readers asked for.
        for name in asked.sorted() {
            switch results.first(where: { $0.key.recordName == name })?.value {
            case .success(let participant)? where participant.role != .owner:
                participant.permission = .readOnly
                found.append(participant)
            case .failure(let error)? where !HouseholdCloudErrors.isLookupMiss(error):
                throw error
            case .success?, .failure?, nil:
                missed.insert(name)
            }
        }
        return (found, missed)
    }

    // MARK: Other people's shelves

    public func join(link: String, expecting zone: HouseholdCloudZone) async throws(HouseholdCloudError) {
        let expected = try Self.zoneID(zone)
        guard zone.owner != nil, let url = Self.url(of: link) else { throw .notFound }
        do {
            let metadata = try await askContainer { try await $0.shareMetadata(for: url) }
            let owners = [metadata.share.recordID.zoneID.ownerName, metadata.ownerIdentity.userRecordID?.recordName]
            let seen = HouseholdShareTarget(container: metadata.containerIdentifier,
                                            zoneName: metadata.share.recordID.zoneID.zoneName,
                                            owners: owners.compactMap { $0 }, isMine: metadata.participantRole == .owner)
            guard seen.leads(to: expected, in: container.containerIdentifier) else { throw HouseholdCloudError.notFound }
            guard metadata.participantStatus != .accepted else { return }
            let results = try await askContainer { container in try await container.accept([metadata]) }
            try Self.check(results.values.map { $0.map { _ in () } })
        } catch {
            throw HouseholdCloudErrors.map(error)
        }
    }

    public func sharedZoneChanges(since position: Data?) async throws(HouseholdCloudError) -> HouseholdCloudZoneChanges {
        var token = try position.map(Self.token(in:))
        var all = HouseholdZoneFold()
        var last = position
        do {
            // R2: bounded by maxPages. What is left after that comes with the next call, from `last`.
            for _ in 0 ..< HouseholdCloudLimits.maxPages {
                let since = token
                let page = try await ask(sharedDatabase) {
                    try await $0.databaseChanges(since: since, resultsLimit: HouseholdCloudLimits.pageSize)
                }
                all.add(changed: page.modifications.map { Self.zone($0.zoneID) },
                        lost: page.deletions.map { (Self.zone($0.zoneID), Self.loss($0.reason)) })
                last = try Self.position(of: page.changeToken)
                token = page.changeToken
                guard page.moreComing else { break }
            }
        } catch {
            throw HouseholdCloudErrors.map(error)
        }
        guard let last else { throw .unreachable }
        return HouseholdCloudZoneChanges(changed: all.changed, lost: all.lost, position: last)
    }

    public func sharedZones() async throws(HouseholdCloudError) -> Set<HouseholdCloudZone> {
        do {
            let zones = try await ask(sharedDatabase) { try await $0.allRecordZones() }.map { Self.zone($0.zoneID) }
            return Set(zones.filter { HouseholdCloudLimits.isHouseholdZone($0.name) })
        } catch {
            throw HouseholdCloudErrors.map(error)
        }
    }

    public func leave(_ zone: HouseholdCloudZone, shape: HouseholdShelfShape) async throws(HouseholdCloudError) {
        // Deleting the share of one's own zone would end it for everyone.
        guard zone.owner != nil else { throw HouseholdCloudErrors.malformed }
        let share = CKRecord.ID(recordName: Self.shareName(shape), zoneID: try Self.zoneID(zone))
        do {
            let results = try await ask(sharedDatabase) { try await $0.modifyRecords(saving: [], deleting: [share]) }
            try Self.check(Array(results.deleteResults.values))
        } catch {
            let mapped = HouseholdCloudErrors.map(error)
            guard !HouseholdCloudErrors.saysGone(mapped) else { return }
            throw mapped
        }
    }

    // MARK: Hearing of changes

    public func saveSubscriptions(_ subscriptions: [HouseholdCloudSubscription]) async throws(HouseholdCloudError) {
        var shared: [CKSubscription] = []
        var own: [CKSubscription] = []
        // R2: bounded by the subscriptions asked for, at most three.
        for wanted in subscriptions {
            let made = try Self.subscription(wanted)
            if wanted.scope == .sharedDatabase { shared.append(made) } else { own.append(made) }
        }
        var failures: [HouseholdCloudError] = []
        // Both are tried: one refused kind must not cost the other.
        for (database, wanted) in [(sharedDatabase, shared), (privateDatabase, own)] where !wanted.isEmpty {
            do {
                let results = try await ask(database) { try await $0.modifySubscriptions(saving: wanted, deleting: []) }
                try Self.check(results.saveResults.values.map { $0.map { _ in () } })
            } catch {
                failures.append(HouseholdCloudErrors.map(error))
            }
        }
        if let failure = HouseholdCloudErrors.mostTelling(failures) { throw failure }
    }

    public func removeSubscriptions(shared: [String], own: [String]) async throws(HouseholdCloudError) {
        guard (shared + own).allSatisfy(Self.isName) else { throw HouseholdCloudErrors.malformed }
        var failures: [HouseholdCloudError] = []
        for (database, ids) in [(sharedDatabase, Set(shared).sorted()), (privateDatabase, Set(own).sorted())] where !ids.isEmpty {
            do {
                let results = try await ask(database) { try await $0.modifySubscriptions(saving: [], deleting: ids) }
                failures += results.deleteResults.values.compactMap { HouseholdCloudErrors.failure(of: $0) }
            } catch {
                failures.append(HouseholdCloudErrors.map(error))
            }
        }
        let lasting = failures.filter { !HouseholdCloudErrors.saysGone($0) }
        if let failure = HouseholdCloudErrors.mostTelling(lasting) { throw failure }
    }
}

/// A listing of zones followed over several pages: what a later page says replaces what an earlier one
/// said. Zones that are no household's are left out, so what is kept is bounded by the shelves joined.
nonisolated struct HouseholdZoneFold: Equatable, Sendable {
    /// Zones with something new, in the order they were first told.
    private(set) var changed: [HouseholdCloudZone] = []
    /// Zones that are gone, and why.
    private(set) var lost: [HouseholdCloudZone: HouseholdCloudLoss] = [:]

    /// Adds a page. A zone in both lists of one page counts as changed: reading it will tell.
    mutating func add(changed newer: [HouseholdCloudZone], lost gone: [(HouseholdCloudZone, HouseholdCloudLoss)]) {
        // R2: both loops are bounded by the page, which is asked for with a limit.
        for (zone, reason) in gone where HouseholdCloudLimits.isHouseholdZone(zone.name) {
            lost[zone] = reason
            changed.removeAll { $0 == zone }
        }
        for zone in newer where HouseholdCloudLimits.isHouseholdZone(zone.name) {
            lost[zone] = nil
            if !changed.contains(zone) { changed.append(zone) }
        }
    }
}

// MARK: - Names and positions

extension HouseholdCloudKitDatabase {
    /// Whether CloudKit takes `text` as a name without raising an exception.
    static func isName(_ text: String) -> Bool {
        (1 ... maxNameBytes).contains(text.utf8.count) && text.utf8.allSatisfy { (33 ... 126).contains($0) }
    }

    /// The id of a zone of one's own. Only a household's zones are ever named here, so nothing in this
    /// file can reach the mirror's.
    static func ownZoneID(_ name: String) throws(HouseholdCloudError) -> CKRecordZone.ID {
        guard HouseholdCloudLimits.isHouseholdZone(name) else { throw HouseholdCloudErrors.malformed }
        return CKRecordZone.ID(zoneName: name, ownerName: CKCurrentUserDefaultName)
    }

    /// The id of one's own zone, or of one somebody shares.
    static func zoneID(_ zone: HouseholdCloudZone) throws(HouseholdCloudError) -> CKRecordZone.ID {
        guard let owner = zone.owner else { return try ownZoneID(zone.name) }
        guard HouseholdCloudLimits.isHouseholdZone(zone.name), isName(owner), owner != CKCurrentUserDefaultName else {
            throw HouseholdCloudErrors.malformed
        }
        return CKRecordZone.ID(zoneName: zone.name, ownerName: owner)
    }

    /// A zone as the carrier names it.
    static func zone(_ id: CKRecordZone.ID) -> HouseholdCloudZone {
        HouseholdCloudZone(name: id.zoneName, owner: id.ownerName == CKCurrentUserDefaultName ? nil : id.ownerName)
    }

    /// The share record's name in a shape.
    static func shareName(_ shape: HouseholdShelfShape) -> String {
        switch shape {
        case .wholeZone: return CKRecordNameZoneWideShare
        case .rootRecord: return rootShareName
        }
    }

    /// A share's link, or `nil` when the text cannot be one.
    static func url(of link: String) -> URL? {
        guard (1 ... HouseholdCloudLimits.maxWayInBytes).contains(link.utf8.count), let url = URL(string: link),
              url.scheme?.lowercased() == "https", url.host()?.isEmpty == false else { return nil }
        return url
    }

    /// Why a zone went, as Apple says it.
    static func loss(_ reason: CKDatabase.DatabaseChange.Deletion.Reason) -> HouseholdCloudLoss {
        switch reason {
        case .deleted: return .deleted
        case .purged: return .purged
        case .encryptedDataReset: return .encryptedReset
        @unknown default: return .deleted
        }
    }

    /// A reading position as bytes the carrier keeps.
    static func position(of token: CKServerChangeToken) throws -> Data {
        try NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
    }

    /// The reading position in bytes the carrier kept. Bytes that are none are a position too old to
    /// use: the carrier then reads from the start.
    static func token(in position: Data) throws(HouseholdCloudError) -> CKServerChangeToken {
        guard position.count <= maxPositionBytes else { throw .positionExpired }
        do {
            guard let token = try NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: position) else {
                throw HouseholdCloudError.positionExpired
            }
            return token
        } catch {
            throw .positionExpired
        }
    }

    /// What an error means when it came from reading somebody else's shelf: being refused there, or not
    /// finding what was shared, is how being taken off reads.
    static func readingError(_ error: HouseholdCloudError, isShared: Bool) -> HouseholdCloudError {
        guard isShared else { return error }
        switch error {
        case .notFound, .refused(code: CKError.Code.permissionFailure.rawValue): return .zoneLost(.shareEnded)
        default: return error
        }
    }

    /// Throws the most telling failure among results, if there is one.
    static func check(_ results: [Result<Void, any Error>]) throws(HouseholdCloudError) {
        let failures = results.compactMap { HouseholdCloudErrors.failure(of: $0) }
        guard let failure = HouseholdCloudErrors.mostTelling(failures) else { return }
        throw failure
    }
}

// MARK: - Records

extension HouseholdCloudKitDatabase {
    /// The only two fields ever asked for, whatever else a record may hold.
    static let contentKeys = [HouseholdCloudLimits.payloadField, HouseholdCloudLimits.photoField]

    /// Whether a record is a household row, rather than a share's own record or something foreign.
    static func isRow(type: CKRecord.RecordType, name: String) -> Bool {
        guard type == HouseholdCloudLimits.recordType else { return false }
        return name != CKRecordNameZoneWideShare && name != rootShareName
    }

    /// A stored record as the carrier sees it, or `nil` when it is no household row. Content larger
    /// than the core allows is left out, so the name is still known.
    static func value(of record: CKRecord, namesOnly: Bool = false) -> HouseholdCloudRecord? {
        let name = record.recordID.recordName
        guard isRow(type: record.recordType, name: name) else { return nil }
        var payload = Data()
        var photo: Data?
        if !namesOnly {
            let stored = record[HouseholdCloudLimits.payloadField] as? Data ?? Data()
            payload = stored.count <= HouseholdCloudLimits.maxPayloadBytes ? stored : Data()
            photo = (record[HouseholdCloudLimits.photoField] as? CKAsset).flatMap(bytes(of:))
        }
        return HouseholdCloudRecord(name: name, payload: payload, photo: photo, changeTag: record.recordChangeTag ?? "",
                                    createdAt: record.creationDate ?? .distantPast,
                                    modifiedAt: record.modificationDate ?? .distantPast)
    }

    /// The bytes of a downloaded asset, or `nil` when there are none or too many.
    static func bytes(of asset: CKAsset) -> Data? {
        guard let url = asset.fileURL else { return nil }
        do {
            guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  (1 ... HouseholdCloudLimits.maxPhotoBytes).contains(size) else { return nil }
            return try Data(contentsOf: url)
        } catch {
            FernletAuditLog.log("household.cloud.photoUnreadable", context: ["errorType": "\(type(of: error))"])
            return nil
        }
    }

    /// A page's records, by name. One that could not be read for a reason that stays is delivered with
    /// its name alone, so the page is not stuck on it and the name is still known; for any other reason
    /// the page is tried again later.
    static func records(_ results: [CKRecord.ID: Result<CKRecord, any Error>], namesOnly: Bool) throws(HouseholdCloudError)
        -> [HouseholdCloudRecord] {
        var out: [HouseholdCloudRecord] = []
        var passing: [HouseholdCloudError] = []
        var unreadable = 0
        // R2: bounded by the page, which is asked for with a limit.
        for (id, result) in results.sorted(by: { $0.key.recordName < $1.key.recordName }) {
            switch result {
            case .success(let record):
                if let value = value(of: record, namesOnly: namesOnly) { out.append(value) }
            case .failure(let error):
                switch HouseholdCloudErrors.map(error) {
                case .refused, .notFound, .tooLarge, .changedOnServer:
                    unreadable += 1
                    guard isRow(type: HouseholdCloudLimits.recordType, name: id.recordName) else { continue }
                    out.append(HouseholdCloudRecord(name: id.recordName, payload: Data(), changeTag: "",
                                                    createdAt: .distantPast, modifiedAt: .distantPast))
                case let other:
                    passing.append(other)
                }
            }
        }
        if let failure = HouseholdCloudErrors.mostTelling(passing) { throw failure }
        if unreadable > 0 { FernletAuditLog.log("household.cloud.unreadable", context: ["count": "\(unreadable)"]) }
        return out
    }

    /// Records read for their marks alone. Ones that are not there are left out.
    static func marks(_ results: [CKRecord.ID: Result<CKRecord, any Error>]) throws(HouseholdCloudError) -> [HouseholdCloudRecord] {
        let failures = results.values.compactMap { HouseholdCloudErrors.failure(of: $0) }.filter { $0 != .notFound }
        if let failure = HouseholdCloudErrors.mostTelling(failures) { throw failure }
        return results.values.compactMap { result in
            guard case .success(let record) = result else { return nil }
            return value(of: record, namesOnly: true)
        }.sorted { $0.name < $1.name }
    }
}

// MARK: - Saving

/// What is stored where a save wants to replace something.
nonisolated enum HouseholdSaveBase {
    /// The stored copy, with no payload or photo.
    case found(CKRecord)
    /// Nothing is stored under that name.
    case absent
    /// It could not be told.
    case failed(HouseholdCloudError)
}

/// A save request's records, sorted by what can be done with each.
nonisolated struct HouseholdSortedSaves: Equatable {
    /// To be sent.
    var ready: [HouseholdCloudSave] = []
    /// Stored in another version.
    var conflicts: [String] = []
    /// To be replaced, and not there.
    var missing: [String] = []
    /// What stopped the rest.
    var failures: [HouseholdCloudError] = []

    /// Sorts one record by what is stored under its name. One that was not told of counts as unreachable.
    mutating func add(_ save: HouseholdCloudSave, over base: HouseholdSaveBase?) {
        guard let expected = save.expectedTag else { return ready.append(save) }
        switch base {
        case .found(let record)? where record.recordChangeTag == expected: ready.append(save)
        case .found?: conflicts.append(save.name)
        case .absent?: missing.append(save.name)
        case .failed(let error)?: failures.append(error)
        case nil: failures.append(.unreachable)
        }
    }
}

extension HouseholdCloudKitDatabase {
    /// Refuses a request CloudKit would raise an exception for, or that the core's caps forbid.
    static func check(_ records: [HouseholdCloudSave], removing names: [String], parent: String?) throws(HouseholdCloudError) {
        let all = records.map(\.name) + names
        guard (all + [parent].compactMap { $0 }).allSatisfy(isName), Set(all).count == all.count else {
            throw HouseholdCloudErrors.malformed
        }
        let fits = records.allSatisfy {
            $0.payload.count <= HouseholdCloudLimits.maxPayloadBytes && ($0.photo?.count ?? 0) <= HouseholdCloudLimits.maxPhotoBytes
        }
        guard fits else { throw .tooLarge }
    }

    /// What reading a stored copy said.
    static func base(_ result: Result<CKRecord, any Error>) -> HouseholdSaveBase {
        switch result {
        case .success(let record):
            return record.recordType == HouseholdCloudLimits.recordType ? .found(record) : .failed(HouseholdCloudErrors.malformed)
        case .failure(let error):
            let mapped = HouseholdCloudErrors.map(error)
            return mapped == .notFound ? .absent : .failed(mapped)
        }
    }

    /// Sorts a request by the copies it wants to replace.
    static func sort(_ records: [HouseholdCloudSave], by bases: [String: HouseholdSaveBase]) -> HouseholdSortedSaves {
        records.reduce(into: HouseholdSortedSaves()) { $0.add($1, over: bases[$1.name]) }
    }

    /// The records to send.
    static func build(_ saves: [HouseholdCloudSave], bases: [String: HouseholdSaveBase], zone: CKRecordZone.ID, parent: String?,
                      folder: HouseholdPhotoFolder) throws -> [CKRecord] {
        try saves.enumerated().map { index, save in
            var base: CKRecord?
            if save.expectedTag != nil, case .found(let stored)? = bases[save.name] { base = stored }
            let photo = try save.photo.map { try folder.keep($0, number: index) }
            return record(of: save, photo: photo, over: base, zone: zone, parent: parent)
        }
    }

    /// The one place a household record is made. A field with nothing in it is absent, and setting it
    /// so also takes it off a stored copy that had it.
    static func record(of save: HouseholdCloudSave, photo: URL?, over base: CKRecord?, zone: CKRecordZone.ID,
                       parent: String?) -> CKRecord {
        let id = CKRecord.ID(recordName: save.name, zoneID: zone)
        let record = base ?? CKRecord(recordType: HouseholdCloudLimits.recordType, recordID: id)
        record[HouseholdCloudLimits.payloadField] = save.payload.isEmpty ? nil : save.payload as CKRecordValue
        record[HouseholdCloudLimits.photoField] = photo.map { CKAsset(fileURL: $0) }
        if let parent, parent != save.name {
            record.parent = CKRecord.Reference(recordID: CKRecord.ID(recordName: parent, zoneID: zone), action: .none)
        }
        return record
    }

    /// Notes what became of each record sent.
    static func note(_ results: [CKRecord.ID: Result<CKRecord, any Error>], of sent: [HouseholdCloudSave],
                     in result: inout HouseholdCloudSaveResult, conflicts: inout [String], failures: inout [HouseholdCloudError]) {
        let byName = Dictionary(results.map { ($0.key.recordName, $0.value) }, uniquingKeysWith: { first, _ in first })
        // R2: bounded by the request.
        for save in sent {
            switch byName[save.name] {
            case .success(let record)?:
                result.saved.append(HouseholdCloudRecord(name: save.name, payload: save.payload, photo: save.photo,
                                                         changeTag: record.recordChangeTag ?? "",
                                                         createdAt: record.creationDate ?? .distantPast,
                                                         modifiedAt: record.modificationDate ?? .distantPast))
            case .failure(let error)?:
                switch HouseholdCloudErrors.map(error) {
                case .changedOnServer: conflicts.append(save.name)
                case .notFound where save.expectedTag != nil: result.missing.append(save.name)
                case let other: failures.append(other)
                }
            case nil:
                failures.append(.unreachable)
            }
        }
    }

    /// Notes what became of each name taken out. One that was not there counts as taken out.
    static func note(_ results: [CKRecord.ID: Result<Void, any Error>], of names: [String],
                     in result: inout HouseholdCloudSaveResult, failures: inout [HouseholdCloudError]) {
        let byName = Dictionary(results.map { ($0.key.recordName, $0.value) }, uniquingKeysWith: { first, _ in first })
        // R2: bounded by the request.
        for name in names {
            switch byName[name].map({ HouseholdCloudErrors.failure(of: $0) }) {
            case .some(nil), .some(.notFound): result.removed.append(name)
            case .some(let error?): failures.append(error)
            case nil: failures.append(.unreachable)
            }
        }
    }

    /// Notes the stored copies that stood in the way. One that went meanwhile is missing.
    static func note(conflicts names: [String], found: [CKRecord.ID: Result<CKRecord, any Error>],
                     in result: inout HouseholdCloudSaveResult, failures: inout [HouseholdCloudError]) {
        let byName = Dictionary(found.map { ($0.key.recordName, $0.value) }, uniquingKeysWith: { first, _ in first })
        // R2: bounded by the request.
        for name in names {
            switch byName[name] {
            case .success(let record)?:
                if let value = value(of: record) { result.conflicts.append(value) } else { failures.append(HouseholdCloudErrors.malformed) }
            case .failure(let error)?:
                let mapped = HouseholdCloudErrors.map(error)
                if mapped == .notFound { result.missing.append(name) } else { failures.append(mapped) }
            case nil:
                failures.append(.unreachable)
            }
        }
    }
}

/// One save's photo files: sealed bytes CloudKit uploads from disk, in a folder of the save's own that
/// is taken away when the save ends.
nonisolated struct HouseholdPhotoFolder: Sendable {
    /// Where the files are. Not made until there is one.
    let url: URL

    /// Names a folder nobody else uses.
    init(in directory: URL = FileManager.default.temporaryDirectory) {
        url = directory.appending(path: HouseholdCloudKitDatabase.photoFolderName, directoryHint: .isDirectory)
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    }

    /// Writes one photo, readable only while the phone is unlocked, and says where. The file's name is
    /// a number, never the record's.
    func keep(_ photo: Data, number: Int) throws -> URL {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        let file = url.appending(path: "\(number)", directoryHint: .notDirectory)
        try photo.write(to: file, options: [.atomic, .completeFileProtection])
        return file
    }

    /// Takes away what saves that were cut short have left. Returns whether nothing is left.
    static func removeAll(in directory: URL = FileManager.default.temporaryDirectory) -> Bool {
        let all = directory.appending(path: HouseholdCloudKitDatabase.photoFolderName, directoryHint: .isDirectory)
        guard FileManager.default.fileExists(atPath: all.path) else { return true }
        do {
            try FileManager.default.removeItem(at: all)
            return true
        } catch {
            FernletAuditLog.log("household.cloud.photosNotRemoved", context: ["errorType": "\(type(of: error))"])
            return false
        }
    }

    /// Takes the folder and everything in it away.
    func remove() {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            FernletAuditLog.log("household.cloud.photoFolderKept", context: ["errorType": "\(type(of: error))"])
        }
    }
}

// MARK: - Shares

/// The only three things ever read off somebody on a share.
nonisolated struct HouseholdSharePerson: Equatable, Sendable {
    /// The record id Apple made for them in this app. Not an address or a number.
    var recordName: String?
    /// Whether the share is theirs.
    var isOwner: Bool
    /// What they may do.
    var permission: CKShare.ParticipantPermission
    /// Whether they left, or were taken off, and are still listed. Such a person reads nothing, and has
    /// to be let in again like anybody who is not listed.
    var hasLeft = false
}

/// What a change to a share comes to, given who is on it.
nonisolated struct HouseholdSharePlan: Equatable, Sendable {
    /// What anyone with the link may do afterwards: nothing, or read.
    var permission: CKShare.ParticipantPermission
    /// Who is taken off.
    var removing: Set<String>
    /// Who is already on it and has to be set back to reading.
    var settingBack: Set<String>
    /// Who has to be looked up to be added.
    var lookUp: Set<String>
    /// Names no account can have.
    var malformed: Set<String>

    /// Works a change out.
    ///
    /// People can be added or taken off only while the link is closed (Apple's rule, and an exception
    /// otherwise), so a change that asks for both is refused. Anybody who may do more than read is set
    /// back, asked for or not. Somebody named twice is taken off.
    init(_ change: HouseholdCloudShareChange, people: [HouseholdSharePerson],
         permission current: CKShare.ParticipantPermission) throws(HouseholdCloudError) {
        let wasOpen = current == .readOnly || current == .readWrite
        permission = change.openToLink ?? wasOpen ? .readOnly : .none
        guard permission == .none || (change.adding.isEmpty && change.removing.isEmpty) else { throw HouseholdCloudErrors.malformed }
        let others = people.filter { !$0.isOwner && !$0.hasLeft }
        let named = Set(others.compactMap(\.recordName))
        let adding = change.adding.subtracting(change.removing)
        malformed = adding.filter { !HouseholdCloudKitDatabase.isName($0) }
        removing = change.removing.intersection(named)
        lookUp = adding.subtracting(named).subtracting(malformed)
        let wrong = others.filter { $0.permission == .readWrite || ($0.permission != .readOnly && adding.contains($0.recordName ?? "")) }
        settingBack = permission == .none ? Set(wrong.compactMap(\.recordName)).subtracting(removing) : []
    }
}

/// Where a share's link turned out to lead.
nonisolated struct HouseholdShareTarget: Equatable, Sendable {
    /// The app's container it is in.
    var container: String
    /// The shared zone.
    var zoneName: String
    /// Whose it is, as often as it was said.
    var owners: [String]
    /// Whether it is this account's own.
    var isMine: Bool

    /// Whether this is the shelf that was expected: in this container, that zone, that owner and nobody
    /// else, and not one's own.
    func leads(to expected: CKRecordZone.ID, in ownContainer: String?) -> Bool {
        guard !isMine, container == ownContainer, zoneName == expected.zoneName else { return false }
        let said = Set(owners).subtracting([CKCurrentUserDefaultName])
        return said == [expected.ownerName]
    }
}

extension HouseholdCloudKitDatabase {
    /// A new share with nobody on it, no title, no picture and no type. In the root-record shape it
    /// needs the stored root.
    static func newShare(on zone: CKRecordZone.ID, shape: HouseholdShelfShape, root: CKRecord?,
                         openToLink: Bool) throws(HouseholdCloudError) -> CKShare {
        let share: CKShare
        switch shape {
        case .wholeZone:
            share = CKShare(recordZoneID: zone)
        case .rootRecord:
            guard let root, root.recordType == HouseholdCloudLimits.recordType else { throw .notFound }
            share = CKShare(rootRecord: root, shareID: CKRecord.ID(recordName: rootShareName, zoneID: zone))
        }
        share.publicPermission = openToLink ? .readOnly : .none
        return share
    }

    /// The three things read off somebody on a share.
    static func person(_ participant: CKShare.Participant) -> HouseholdSharePerson {
        HouseholdSharePerson(recordName: participant.userIdentity.userRecordID?.recordName,
                             isOwner: participant.role == .owner, permission: participant.permission,
                             hasLeft: participant.acceptanceStatus == .removed)
    }

    /// Who reads a shelf, from the people on its share.
    static func readers(_ people: [HouseholdSharePerson]) -> (all: Set<String>, writers: Set<String>) {
        let others = people.filter { !$0.isOwner && !$0.hasLeft }
        return (Set(others.compactMap(\.recordName)), Set(others.filter { $0.permission == .readWrite }.compactMap(\.recordName)))
    }

    /// A stored share as the carrier sees it. One that has no link yet cannot be used yet.
    static func value(of share: CKShare) throws(HouseholdCloudError) -> HouseholdCloudShare {
        guard let link = share.url?.absoluteString else { throw .unreachable }
        let found = readers(share.participants.map(person))
        return HouseholdCloudShare(link: link, isOpenToLink: share.publicPermission == .readOnly || share.publicPermission == .readWrite,
                                   readers: found.all, writers: found.writers, createdAt: share.creationDate ?? .distantPast)
    }

    /// Carries a plan out on a fetched share, and says whether there is anything to save.
    static func apply(_ plan: HouseholdSharePlan, joining: [CKShare.Participant], to share: CKShare) -> Bool {
        var didChange = false
        if share.publicPermission != plan.permission {
            share.publicPermission = plan.permission
            didChange = true
        }
        // R2: bounded by the people on the share, 100 at most (Apple's limit).
        for participant in share.participants where participant.role != .owner && participant.acceptanceStatus != .removed {
            guard let name = participant.userIdentity.userRecordID?.recordName else { continue }
            if plan.removing.contains(name) {
                share.removeParticipant(participant)
                didChange = true
            } else if plan.settingBack.contains(name) {
                participant.permission = .readOnly
                share.addParticipant(participant)
                didChange = true
            }
        }
        // R2: bounded by the readers asked for.
        for participant in joining where participant.role != .owner {
            participant.permission = .readOnly
            share.addParticipant(participant)
            didChange = true
        }
        return didChange
    }
}

// MARK: - Subscriptions

extension HouseholdCloudKitDatabase {
    /// A subscription that shows nothing and carries nothing: something changed, and no more.
    static func subscription(_ wanted: HouseholdCloudSubscription) throws(HouseholdCloudError) -> CKSubscription {
        guard isName(wanted.id) else { throw HouseholdCloudErrors.malformed }
        let made: CKSubscription
        switch wanted.scope {
        case .sharedDatabase:
            made = CKDatabaseSubscription(subscriptionID: wanted.id)
        case .ownZone(let name):
            made = CKRecordZoneSubscription(zoneID: try ownZoneID(name), subscriptionID: wanted.id)
        }
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true
        made.notificationInfo = info
        return made
    }
}

// MARK: - Errors

/// Every CloudKit error, as the household's carrier needs to tell it apart.
public nonisolated enum HouseholdCloudErrors {
    /// How many nested errors one partial failure is read for (Power of 10: a fixed loop bound).
    static let maximumErrorsRead = 512

    /// What a request this file will not send is answered with.
    static let malformed = HouseholdCloudError.refused(code: CKError.Code.invalidArguments.rawValue)

    /// What an error means. Never throws, and never looks at anything but codes, the pause asked for and
    /// the errors nested inside.
    public static func map(_ error: any Error) -> HouseholdCloudError {
        if let ours = error as? HouseholdCloudError { return ours }
        let top = error as NSError
        guard top.domain != CKErrorDomain else { return map(cloudKit: top) }
        guard let inner = top.userInfo[NSUnderlyingErrorKey] as? NSError, inner.domain == CKErrorDomain else { return .unreachable }
        return map(cloudKit: inner)
    }

    /// The most telling of several errors, or `nil` when there are none: one that says to wait, then who
    /// may use iCloud at all, then what stands in the way of everything, then of one thing.
    static func mostTelling(_ errors: [HouseholdCloudError]) -> HouseholdCloudError? {
        errors.min { rank($0) < rank($1) }
    }

    /// Whether an error says that what was to be taken away is not there.
    static func saysGone(_ error: HouseholdCloudError) -> Bool {
        switch error {
        case .notFound, .zoneLost: return true
        default: return false
        }
    }

    /// The failure in a result, if it is one.
    static func failure<Success>(of result: Result<Success, any Error>) -> HouseholdCloudError? {
        guard case .failure(let error) = result else { return nil }
        return map(error)
    }

    /// Whether looking somebody up failed because of who they are, rather than because of the network
    /// or the account.
    static func isLookupMiss(_ error: any Error) -> Bool {
        let codes: [CKError.Code] = [.unknownItem, .participantMayNeedVerification, .permissionFailure, .invalidArguments]
        let mapped = map(error)
        return mapped == .notFound || codes.contains { mapped == .refused(code: $0.rawValue) }
    }

    private static func map(cloudKit error: NSError) -> HouseholdCloudError {
        guard error.code == CKError.Code.partialFailure.rawValue else { return single(error) }
        let nested = (error.userInfo[CKPartialErrorsByItemIDKey] as? [AnyHashable: any Error] ?? [:]).values.prefix(maximumErrorsRead)
        // A partial failure inside another is not opened again.
        let told = nested.map { ($0 as NSError).domain == CKErrorDomain ? single($0 as NSError) : HouseholdCloudError.unreachable }
        return mostTelling(told + [pause(error)].compactMap { $0 }) ?? single(error)
    }

    /// The pause an error asks for, no longer than is honoured.
    private static func pause(_ error: NSError) -> HouseholdCloudError? {
        guard let seconds = error.userInfo[CKErrorRetryAfterKey] as? Double, seconds > 0 else { return nil }
        return .pause(seconds: min(seconds, HouseholdCloudLimits.maxPause))
    }

    private static func single(_ error: NSError) -> HouseholdCloudError {
        guard let code = CKError.Code(rawValue: error.code) else { return pause(error) ?? .refused(code: error.code) }
        switch code {
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .zoneBusy, .requestRateLimited, .serverResponseLost,
             .operationCancelled, .accountTemporarilyUnavailable, .internalError, .batchRequestFailed:
            return pause(error) ?? .unreachable
        case .notAuthenticated: return .noAccount
        case .managedAccountRestricted: return .restricted
        case .quotaExceeded: return .storageFull
        case .zoneNotFound: return .zoneLost(wasReset(error) ? .encryptedReset : .missing)
        case .userDeletedZone: return .zoneLost(wasReset(error) ? .encryptedReset : .purged)
        case .changeTokenExpired: return .positionExpired
        case .limitExceeded: return .tooLarge
        case .unknownItem: return .notFound
        case .serverRecordChanged: return .changedOnServer
        default: return pause(error) ?? .refused(code: error.code)
        }
    }

    private static func wasReset(_ error: NSError) -> Bool {
        (error.userInfo[CKErrorUserDidResetEncryptedDataKey] as? NSNumber)?.boolValue ?? false
    }

    /// Where an error stands among others, and what decides between two of a kind: the longer pause, the
    /// lower code.
    private static func rank(_ error: HouseholdCloudError) -> (Int, Double) {
        switch error {
        case .pause(let seconds): return (0, -seconds)
        case .noAccount: return (1, 0)
        case .restricted: return (2, 0)
        case .storageFull: return (3, 0)
        case .zoneLost(let loss): return (4, rank(loss))
        case .positionExpired: return (5, 0)
        case .tooLarge: return (6, 0)
        case .refused(let code): return (7, Double(code))
        case .changedOnServer: return (8, 0)
        case .notFound: return (9, 0)
        case .unreachable: return (10, 0)
        }
    }

    private static func rank(_ loss: HouseholdCloudLoss) -> Double {
        switch loss {
        case .encryptedReset: return 0
        case .purged: return 1
        case .deleted: return 2
        case .shareEnded: return 3
        case .missing: return 4
        }
    }
}
