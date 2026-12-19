// HouseholdCloudTypes.swift
// CloudKitSync
//
// What the household's carrier asks of iCloud, as plain values, so that every decision it makes is
// tested against a fake iCloud and only one file speaks CloudKit (HouseholdCloudKitDatabase.swift).
//
// Whatever nobody has yet proved about shared zones (the household plan of 2026-12-03, sections 2, 3
// and 13, the claims marked unproven or conflict) is either behind this protocol or one of the two
// settings in HouseholdCloudSettings. Nothing above the carrier knows which way they turn out.

import Foundation

// MARK: - Settings

/// How a shelf is shared. For the two-account test to decide; households were switched on with the first choice.
public nonisolated enum HouseholdShelfShape: String, Sendable, CaseIterable {
    /// The whole zone is shared. The first choice.
    case wholeZone
    /// One root record is shared and every row is its child: the older shape, for if a zone shared
    /// whole disappears when a second person joins (plan section 2, "The whole-zone risk").
    case rootRecord
}

/// How people are let into a shelf (plan section 3, "Ways in").
public nonisolated enum HouseholdWayInKind: String, Sendable, CaseIterable {
    /// Each person is added by the record id Apple made for this app. Private, removable one by one.
    case byRecordID
    /// Anyone who holds the link may read. Taking somebody off means moving the shelf.
    case byLink
}

/// The two settings the two-account test decides, and nothing else does.
public nonisolated struct HouseholdCloudSettings: Equatable, Sendable {
    /// How a shelf is shared.
    public var shape: HouseholdShelfShape
    /// How people are let in.
    public var wayIn: HouseholdWayInKind

    /// Makes settings. The defaults are the plan's first choices.
    public init(shape: HouseholdShelfShape = .wholeZone, wayIn: HouseholdWayInKind = .byRecordID) {
        self.shape = shape
        self.wayIn = wayIn
    }
}

// MARK: - Bounds and names

/// Every cap and fixed name the household's carrier holds itself to.
public nonisolated enum HouseholdCloudLimits {
    /// The one record type (plan section 2, "A shelf's records").
    public static let recordType = "HouseholdRow"
    /// The sealed row. Bytes.
    public static let payloadField = "payload"
    /// The sealed photo. Asset.
    public static let photoField = "photo"
    /// The record every zone gets when it is made: a fixed name and nothing in it, whose creation date
    /// from Apple is the zone's age. In the root-record shape it is the root. The core never sees it.
    public static let birthName = "birth"
    /// What a throwaway record's name begins with (one is saved and removed to read Apple's clock).
    public static let clockPrefix = "clock-"
    /// The record a device writes when it takes up a shelf that was there already: by its date, whoever
    /// decides whether to delete the shelf after a going sees that the person is back. Empty, and named
    /// like a row so that it counts, but no HMAC of the core's is ever this.
    public static let presenceName = String(repeating: "f", count: 63) + "e"

    /// Whether a record is one the carrier keeps from the core.
    public static func isCarriersOwn(_ name: String) -> Bool {
        name == birthName || name == presenceName || name.hasPrefix(clockPrefix)
    }
    /// The subscription on the shared database. One for an account.
    public static let sharedSubscription = "household-v1"
    /// What the two subscriptions on one's own zones begin with, before the zone's 32 digits.
    public static let ownSubscriptionPrefix = "household-own-"
    /// See ``ownSubscriptionPrefix``.
    public static let drawerSubscriptionPrefix = "household-drawer-"
    /// What the names of a person's zones begin with.
    public static let shelfPrefix = "hh-"
    /// See ``shelfPrefix``.
    public static let drawerPrefix = "ho-"
    /// See ``shelfPrefix``.
    public static let blocksPrefix = "hb-"
    /// How many lower-case hex digits follow a prefix.
    public static let zoneDigits = 32
    /// Records one shelf may hold (the core's own cap). More are not read.
    public static let maxRecordsPerShelf = 5_000
    /// The largest sealed payload a record may carry (the core's own cap).
    public static let maxPayloadBytes = 256 * 1024
    /// The largest sealed photo a record may carry.
    public static let maxPhotoBytes = 256 * 1024
    /// Records asked for in one page of a zone's changes.
    public static let pageSize = 200
    /// Bytes of one shelf handed over in one reading; a longer list comes in parts.
    public static let maxBytesPerReading = 16 * 1024 * 1024
    /// Records in one save request, and their payload bytes (Apple allows 400 and 2 MB).
    public static let saveBatchCount = 100
    /// See ``saveBatchCount``.
    public static let saveBatchBytes = 1024 * 1024
    /// Bytes of one private zone handed over in one reading: all it may hold.
    public static let maxDrawerBytesPerReading = 64 * 1024 * 1024
    /// Pages of any one listing followed in one call.
    public static let maxPages = 200
    /// Times one call tries again after the server says something changed under it.
    public static let maxTries = 4
    /// The other shelves a person may read: 7 people, and those who went lately.
    public static let maxShelves = 64
    /// The longest way in, in bytes (the core's own cap on an access token).
    public static let maxWayInBytes = 1024
    /// How long other shelves that were lost when this person's other device deleted everything are
    /// reported unreachable after sharing again (plan section 18).
    public static let sharedAgainGrace: TimeInterval = 30 * 24 * 60 * 60
    /// How long a moved shelf's old zone stays (plan section 3).
    public static let formerShelfKeep: TimeInterval = 60 * 24 * 60 * 60
    /// The longest pause asked for by the server that is honoured as asked.
    public static let maxPause: TimeInterval = 6 * 60 * 60

    /// Whether `name` is a well-formed household zone name with `prefix`.
    public static func isZoneName(_ name: String, prefix: String) -> Bool {
        guard name.hasPrefix(prefix) else { return false }
        let digits = name.utf8.dropFirst(prefix.utf8.count)
        return digits.count == zoneDigits && digits.allSatisfy { (48 ... 57).contains($0) || (97 ... 102).contains($0) }
    }

    /// Whether `name` is any household zone's.
    public static func isHouseholdZone(_ name: String) -> Bool {
        [shelfPrefix, drawerPrefix, blocksPrefix].contains { isZoneName(name, prefix: $0) }
    }
}

// MARK: - Errors

/// Why a zone, or a way into it, is not there.
public nonisolated enum HouseholdCloudLoss: String, Equatable, Sendable, Codable {
    /// The zone was deleted.
    case deleted
    /// Its owner deleted the app's data in Settings.
    case purged
    /// Its owner reset their encrypted data.
    case encryptedReset
    /// The share ended, or this account was taken off it.
    case shareEnded
    /// It is simply not there.
    case missing
}

/// What iCloud said, as the household's carrier needs to tell it apart. Every CloudKit error is
/// mapped to one of these in one place.
public nonisolated enum HouseholdCloudError: Error, Equatable, Sendable {
    /// No network, the service is not answering, or the call was cancelled.
    case unreachable
    /// The server asked for a pause of this many seconds.
    case pause(seconds: Double)
    /// Nobody is signed in.
    case noAccount
    /// This account may not use iCloud here (parental controls, a managed account).
    case restricted
    /// The zone owner's storage is full.
    case storageFull
    /// The zone is not there, or not any more.
    case zoneLost(HouseholdCloudLoss)
    /// A record, a share or an account that was named is not there.
    case notFound
    /// The reading position is too old: read from the start.
    case positionExpired
    /// A request was too large: ask for less.
    case tooLarge
    /// Somebody changed it first: read it again.
    case changedOnServer
    /// The server refused it: not allowed, or not the kind of thing it takes.
    case refused(code: Int)
}

// MARK: - Values

/// A zone as the carrier names it: one of this account's own, or one somebody shared with it.
public nonisolated struct HouseholdCloudZone: Hashable, Sendable, Codable {
    /// The zone's name.
    public var name: String
    /// The record id Apple made for its owner, or `nil` for one's own zone.
    public var owner: String?

    /// Makes a zone.
    public init(name: String, owner: String? = nil) {
        self.name = name
        self.owner = owner
    }
}

/// A record as iCloud holds it.
public nonisolated struct HouseholdCloudRecord: Equatable, Sendable {
    /// The record's name.
    public var name: String
    /// The sealed row. Empty for a birth record.
    public var payload: Data
    /// The sealed photo, where there is one and it was asked for.
    public var photo: Data?
    /// iCloud's version mark.
    public var changeTag: String
    /// When iCloud says the record was made. Read only to judge a zone's age, and whether a shelf is
    /// in use after its person went; never shown, kept with a row or handed to the core.
    public var createdAt: Date
    /// When iCloud says it last changed. As ``createdAt``.
    public var modifiedAt: Date

    /// Makes a record.
    public init(name: String, payload: Data, photo: Data? = nil, changeTag: String, createdAt: Date, modifiedAt: Date) {
        self.name = name
        self.payload = payload
        self.photo = photo
        self.changeTag = changeTag
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }
}

/// A record to save: only if iCloud's copy is the one `expectedTag` names, or if there is none yet and
/// it is `nil`.
public nonisolated struct HouseholdCloudSave: Equatable, Sendable {
    /// The record's name.
    public var name: String
    /// The sealed row. Empty for a birth record.
    public var payload: Data
    /// The sealed photo.
    public var photo: Data?
    /// iCloud's version mark of the copy this replaces.
    public var expectedTag: String?

    /// Makes a save.
    public init(name: String, payload: Data, photo: Data? = nil, expectedTag: String? = nil) {
        self.name = name
        self.payload = payload
        self.photo = photo
        self.expectedTag = expectedTag
    }
}

/// What one save request did, record by record.
public nonisolated struct HouseholdCloudSaveResult: Equatable, Sendable {
    /// Records now stored, with their new tags and dates.
    public var saved: [HouseholdCloudRecord] = []
    /// Records iCloud refused because it holds another version: its copies.
    public var conflicts: [HouseholdCloudRecord] = []
    /// Names whose copy to replace is no longer there.
    public var missing: [String] = []
    /// Names taken out. One that was not there counts.
    public var removed: [String] = []
    /// The first thing that stopped the rest, if anything did.
    public var failure: HouseholdCloudError?

    /// Makes a result.
    public init() {}
}

/// One page of a zone's changes.
public nonisolated struct HouseholdCloudPage: Equatable, Sendable {
    /// Records that are new or different. The share's own record is left out.
    public var records: [HouseholdCloudRecord] = []
    /// Names no longer there.
    public var removed: [String] = []
    /// The reading position after this page.
    public var position: Data
    /// Whether there is more.
    public var moreComing: Bool

    /// Makes a page.
    public init(records: [HouseholdCloudRecord] = [], removed: [String] = [], position: Data, moreComing: Bool) {
        self.records = records
        self.removed = removed
        self.position = position
        self.moreComing = moreComing
    }
}

/// What changed among the zones others share with this account.
public nonisolated struct HouseholdCloudZoneChanges: Equatable, Sendable {
    /// Zones with something new, newly shared ones among them.
    public var changed: [HouseholdCloudZone] = []
    /// Zones that are gone, and why.
    public var lost: [HouseholdCloudZone: HouseholdCloudLoss] = [:]
    /// The reading position afterwards.
    public var position: Data

    /// Makes changes.
    public init(changed: [HouseholdCloudZone] = [], lost: [HouseholdCloudZone: HouseholdCloudLoss] = [:], position: Data) {
        self.changed = changed
        self.lost = lost
        self.position = position
    }
}

/// Who reads a shelf, as iCloud holds it.
public nonisolated struct HouseholdCloudShare: Equatable, Sendable {
    /// The link that leads to it.
    public var link: String
    /// Whether anyone who holds the link may read.
    public var isOpenToLink: Bool
    /// The record ids of the people on it, the owner left out. Nothing else is read of anybody.
    public var readers: Set<String>
    /// Of those, the ones who may do more than read. There should be none.
    public var writers: Set<String>
    /// When iCloud says the share was made.
    public var createdAt: Date

    /// Makes a share.
    public init(link: String, isOpenToLink: Bool, readers: Set<String> = [], writers: Set<String> = [], createdAt: Date) {
        self.link = link
        self.isOpenToLink = isOpenToLink
        self.readers = readers
        self.writers = writers
        self.createdAt = createdAt
    }
}

/// A change to who reads a shelf. People are added to read only, always.
public nonisolated struct HouseholdCloudShareChange: Equatable, Sendable {
    /// Record ids to let in.
    public var adding: Set<String> = []
    /// Record ids to take off.
    public var removing: Set<String> = []
    /// Whether anyone with the link may read, when that changes.
    public var openToLink: Bool?

    /// Makes a change.
    public init(adding: Set<String> = [], removing: Set<String> = [], openToLink: Bool? = nil) {
        self.adding = adding
        self.removing = removing
        self.openToLink = openToLink
    }
}

/// What changing a share did.
public nonisolated struct HouseholdCloudShareResult: Equatable, Sendable {
    /// The share as it is now.
    public var share: HouseholdCloudShare
    /// Record ids that could not be found by lookup.
    public var notFound: Set<String>

    /// Makes a result.
    public init(share: HouseholdCloudShare, notFound: Set<String> = []) {
        self.share = share
        self.notFound = notFound
    }
}

/// A silent subscription to save.
public nonisolated struct HouseholdCloudSubscription: Equatable, Sendable {
    /// What it listens to.
    public enum Scope: Equatable, Sendable {
        /// Everything others share with this account.
        case sharedDatabase
        /// One of this account's own zones.
        case ownZone(String)
    }

    /// Its id.
    public var id: String
    /// What it listens to.
    public var scope: Scope

    /// Makes a subscription.
    public init(id: String, scope: Scope) {
        self.id = id
        self.scope = scope
    }
}

/// Whether this iPhone's account can be used.
public nonisolated enum HouseholdCloudAccount: Equatable, Sendable {
    /// Signed in, and the record id Apple made for this person in this app.
    case available(recordName: String)
    /// Nobody is signed in, or iCloud is off for Fernlet.
    case none
    /// This account may not use iCloud here.
    case restricted
    /// It cannot be told just now.
    case unknown
}

// MARK: - The seam

/// What the household's carrier asks of iCloud. One conformer speaks CloudKit; the tests' is a fake.
///
/// Every call throws ``HouseholdCloudError`` and nothing else. Nothing here retries, waits, remembers
/// or decides.
public nonisolated protocol HouseholdCloudDatabase: Sendable {
    /// The account, asked of iCloud.
    func account() async -> HouseholdCloudAccount

    /// The names of this account's own custom zones.
    func ownZoneNames() async throws(HouseholdCloudError) -> Set<String>
    /// Makes a zone of one's own. One that is already there is no error.
    func makeOwnZone(_ name: String) async throws(HouseholdCloudError)
    /// Deletes a zone of one's own. One that is not there is no error.
    func deleteOwnZone(_ name: String) async throws(HouseholdCloudError)

    /// One page of a zone's changes since `position` (from the start when `nil`). With `namesOnly`,
    /// payloads and photos are not downloaded.
    func page(of zone: HouseholdCloudZone, since position: Data?, namesOnly: Bool) async throws(HouseholdCloudError) -> HouseholdCloudPage
    /// The named records of a zone, with no payload or photo. Ones that are not there are left out.
    func marks(of names: [String], in zone: HouseholdCloudZone) async throws(HouseholdCloudError) -> [HouseholdCloudRecord]
    /// Writes to a zone of one's own, record by record. `parent` is the root record every saved one
    /// becomes a child of, in the root-record shape.
    func save(_ records: [HouseholdCloudSave], removing names: [String], in ownZone: String,
              parent: String?) async throws(HouseholdCloudError) -> HouseholdCloudSaveResult

    /// The share on a zone of one's own, or `nil` when it is not shared.
    func share(on ownZone: String, shape: HouseholdShelfShape) async throws(HouseholdCloudError) -> HouseholdCloudShare?
    /// Shares a zone of one's own, with nobody on it.
    func makeShare(on ownZone: String, shape: HouseholdShelfShape, openToLink: Bool) async throws(HouseholdCloudError) -> HouseholdCloudShare
    /// Changes who reads a zone of one's own. Throws ``HouseholdCloudError/changedOnServer`` when the
    /// share changed under it.
    func changeShare(on ownZone: String, shape: HouseholdShelfShape,
                     _ change: HouseholdCloudShareChange) async throws(HouseholdCloudError) -> HouseholdCloudShareResult

    /// Joins the shelf a link leads to, reading only. Where the link leads is looked at first: when it
    /// is not `zone`, nothing is joined and it throws ``HouseholdCloudError/notFound``. Joining twice
    /// is no error.
    func join(link: String, expecting zone: HouseholdCloudZone) async throws(HouseholdCloudError)
    /// What changed among the zones others share with this account, followed to its end.
    func sharedZoneChanges(since position: Data?) async throws(HouseholdCloudError) -> HouseholdCloudZoneChanges
    /// The zones others share with this account.
    func sharedZones() async throws(HouseholdCloudError) -> Set<HouseholdCloudZone>
    /// Leaves one. One that is not there is no error.
    func leave(_ zone: HouseholdCloudZone, shape: HouseholdShelfShape) async throws(HouseholdCloudError)

    /// Saves silent subscriptions. Saving the same id again is no error.
    func saveSubscriptions(_ subscriptions: [HouseholdCloudSubscription]) async throws(HouseholdCloudError)
    /// Removes subscriptions on the shared database and on one's own zones. One that is not there is no error.
    func removeSubscriptions(shared: [String], own: [String]) async throws(HouseholdCloudError)
}
