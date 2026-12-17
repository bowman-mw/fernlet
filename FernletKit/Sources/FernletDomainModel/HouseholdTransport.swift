// HouseholdTransport.swift
// FernletDomainModel
//
// The seam between the household core (FernletHousehold, which never imports CloudKit) and whatever
// carries a household's sealed records between its members' phones. It lives here because both sides
// can see this module and neither may see the other: FernletHousehold must not import CloudKit, and
// CloudKitSync must not import FernletHousehold (S3BoundaryTests). Everything on it is opaque bytes
// and names: no row, key, member name or kind crosses it in the clear.
//
// What is deliberately NOT here: how a person is given read access, what a member can see of another's
// account, whose storage a record counts against, and which reason the carrier gives when a shelf goes
// away. Nobody has proved those about iCloud yet (the household plan of 2026-12-03, the claims marked
// unproven or conflict), so they stay inside the carrier that step 2b writes. The core hands over
// opaque access tokens and reads back only "readable", "nothing to say" or "gone".

import Foundation

/// One sealed household record as a carrier stores it: an opaque name, an opaque sealed payload and,
/// for some, an opaque sealed photo.
///
/// The name is an HMAC and the payload is padded and sealed before it reaches this type, so a carrier
/// (and whoever runs it) learns sizes in a few fixed steps and nothing else.
public nonisolated struct HouseholdSealedRecord: Equatable, Sendable {
    /// The record's name on its shelf: lower-case hex of an HMAC, stable for the life of the row.
    public var name: String
    /// The sealed, padded row.
    public var payload: Data
    /// The sealed photo that belongs to the row, when it has one.
    public var photo: Data?
    /// The carrier's own version mark for the stored record, handed back unchanged on the next save
    /// so that two devices of one person cannot silently overwrite each other. `nil` for a record
    /// that has never been saved. Opaque to the core.
    public var changeTag: String?
    /// `true` for the two kinds of record that say who is in and how to go on reading (a roster
    /// statement, a key wrap) and hold nothing anybody put in. A carrier that had to move a shelf to
    /// a new zone (``HouseholdTransportPlan/rotationIsDue``) writes these to the zone it left as
    /// well, so a device that was shut meanwhile finds its way. The core sets it on what it saves; a
    /// carrier reports `false`.
    public var showsTheWay: Bool

    /// Makes a record.
    public init(name: String, payload: Data, photo: Data? = nil, changeTag: String? = nil, showsTheWay: Bool = false) {
        self.name = name
        self.payload = payload
        self.photo = photo
        self.changeTag = changeTag
        self.showsTheWay = showsTheWay
    }
}

/// The names of a person's own zones, which every device of theirs works out alike from the
/// household's name key (the household plan, section 18), so two devices make or find the same ones.
///
/// Each is a two-letter prefix, a hyphen and 32 lower-case hex digits of an HMAC. A carrier checks the
/// form and reads nothing else into it.
public nonisolated struct HouseholdOwnZoneNames: Equatable, Sendable {
    /// The shelf: what this person shares with the household.
    public var shelf: String
    /// The shelf's later names, one for each going the roster shows, oldest first. Empty until
    /// somebody goes, and used only by a carrier that lets people in by an open link and so has to
    /// move a shelf to take somebody off it: the last one is where it belongs now.
    public var movedShelves: [String]
    /// The drawer: private household things that follow the person, never shared.
    public var drawer: String
    /// Who this person has blocked, never shared.
    public var blocks: String

    /// Makes a set of names.
    public init(shelf: String, movedShelves: [String] = [], drawer: String, blocks: String) {
        self.shelf = shelf
        self.movedShelves = movedShelves
        self.drawer = drawer
        self.blocks = blocks
    }
}

/// A member's shelf as the core names it to a carrier: whose it is, and the opaque token the carrier
/// needs to reach that person.
public nonisolated struct HouseholdShelfPeer: Equatable, Sendable {
    /// The member's household id, 16 bytes.
    public var member: Data
    /// What the carrier needs to reach this person's shelf or to let them read one's own. The core
    /// carries it inside signed roster statements and never reads it. `nil` until the person has one.
    public var access: Data?

    /// Makes a peer.
    public init(member: Data, access: Data? = nil) {
        self.member = member
        self.access = access
    }
}

/// What a carrier could tell about one shelf at one refresh.
public nonisolated enum HouseholdShelfState: Equatable, Sendable {
    /// The shelf was read; the changes beside this state are current.
    case readable
    /// The shelf could not be reached this time (no network, a busy server, another Apple Account
    /// signed in, a share not accepted yet). It means nothing: the core keeps what it knew.
    case unreachable
    /// The shelf, or this phone's way to read it, is no longer there. The token says why in the
    /// carrier's own words, for a log only: the core treats every reason alike and deletes nothing.
    case gone(reason: String)
}

/// What changed on one shelf since the carrier last reported it.
public nonisolated struct HouseholdShelfChanges: Equatable, Sendable {
    /// Whose shelf, as a 16-byte member id.
    public var member: Data
    /// What the carrier could tell.
    public var state: HouseholdShelfState
    /// `true` when ``changed`` is everything on the shelf rather than what is new: names absent from
    /// a complete report are no longer held there.
    public var isComplete: Bool
    /// Records that are new or different. May repeat ones already delivered, and may arrive late or
    /// out of order: the core takes any order.
    public var changed: [HouseholdSealedRecord]
    /// Names the shelf no longer holds. An absence is never a removal of the row itself.
    public var removedNames: [String]
    /// `true` when the carrier knows it has not handed over everything that changed yet (a long
    /// list comes in parts). A reading with more to come is never taken as a shelf's last reading.
    public var moreComing: Bool
    /// The names this same whole reading already handed over in earlier parts. Only a complete
    /// report carries any: together with ``changed`` they are everything on the shelf.
    public var namesInEarlierParts: [String]
    /// The newest date the carrier itself put on a record this report is about, if it keeps any. Never a device's
    /// clock: it is how a device tells that its own clock is behind.
    public var newestDate: Date?

    /// Makes a report.
    public init(member: Data, state: HouseholdShelfState, isComplete: Bool = false,
                changed: [HouseholdSealedRecord] = [], removedNames: [String] = [], moreComing: Bool = false,
                namesInEarlierParts: [String] = [], newestDate: Date? = nil) {
        self.member = member
        self.state = state
        self.isComplete = isComplete
        self.changed = changed
        self.removedNames = removedNames
        self.moreComing = moreComing
        self.namesInEarlierParts = namesInEarlierParts
        self.newestDate = newestDate
    }
}

/// What the core wants a carrier to arrange before it reads: who may read this person's shelf, and
/// whose shelves to read.
public nonisolated struct HouseholdTransportPlan: Equatable, Sendable {
    /// This person's own member id, 16 bytes.
    public var ownMember: Data
    /// The people who may read this person's shelf. Anyone not listed is to be taken off it. Acted
    /// on by ``HouseholdTransporting/arrange(_:)`` only: a reading never changes who may read.
    public var readers: [HouseholdShelfPeer]
    /// People who may not read this person's shelf whatever else is said: the ones they blocked. An
    /// account one of their ways in names is not let in by anybody else's either.
    public var barred: [HouseholdShelfPeer]
    /// The other shelves to read.
    public var shelves: [HouseholdShelfPeer]
    /// `true` once the person has chosen to share again after their own shelf went away. A carrier
    /// never makes a shelf again without it.
    public var recreateOwnShelf: Bool
    /// `true` when the core lost track of records that were waiting (a restart) and wants every
    /// shelf reported whole, not only what is new.
    public var needsEverything: Bool
    /// `true` when this device wants its person's own shelf reported whole, not only what is new:
    /// it was shut for a day or more and another device of the person may have written meanwhile.
    public var needsOwnShelfWhole: Bool
    /// `true` once this person's own shelf is due to be deleted: 30 days after they left or were
    /// taken out. The carrier deletes it and keeps trying until it is gone, unless a record on it
    /// carries a later date than the newest there when this person went (as this device found them
    /// then, and once more at its next opening within a day, since another device may still have
    /// been sending): then another device of the person is using it (they came back, or stayed in on
    /// it), and the carrier drops the deletion for good. The dates are the carrier's own, never a
    /// device's clock, and who may read the shelf being changed is not a record being written.
    public var deleteOwnShelf: Bool
    /// The names of this person's own zones. `nil` only in a plan made without a name key (tests of
    /// the seam itself); a carrier that needs names then reaches nothing.
    public var ownZones: HouseholdOwnZoneNames?
    /// How the roster says this person's own shelf is reached, when it says so at all. A carrier
    /// compares the account in it with the one signed in (a device that later signs in to another
    /// account is not this person's carrier any more), and never makes a first shelf where the
    /// roster says there was one.
    public var ownAccess: Data?
    /// `true` when someone who could read this shelf has gone and their day of reading on is over.
    /// Only a carrier that lets people in by an open link does anything with it: it moves the shelf
    /// to the last of ``HouseholdOwnZoneNames/movedShelves``, because such a link cannot be taken back from one
    /// person.
    public var rotationIsDue: Bool
    /// `true` when this device is out: a carrier makes no first shelf for it.
    public var isOut: Bool

    /// Makes a plan.
    public init(ownMember: Data, readers: [HouseholdShelfPeer], shelves: [HouseholdShelfPeer],
                recreateOwnShelf: Bool = false, needsEverything: Bool = false, deleteOwnShelf: Bool = false,
                needsOwnShelfWhole: Bool = false, ownZones: HouseholdOwnZoneNames? = nil, ownAccess: Data? = nil,
                rotationIsDue: Bool = false, barred: [HouseholdShelfPeer] = [], isOut: Bool = false) {
        self.ownMember = ownMember
        self.readers = readers
        self.shelves = shelves
        self.recreateOwnShelf = recreateOwnShelf
        self.needsEverything = needsEverything
        self.deleteOwnShelf = deleteOwnShelf
        self.needsOwnShelfWhole = needsOwnShelfWhole
        self.ownZones = ownZones
        self.ownAccess = ownAccess
        self.rotationIsDue = rotationIsDue
        self.barred = barred
        self.isOut = isOut
    }
}

/// One refresh's reading: this person's own shelf, and each other shelf asked for.
public nonisolated struct HouseholdFetchResult: Equatable, Sendable {
    /// This person's own shelf, which a second device of theirs may also have written.
    public var own: HouseholdShelfChanges
    /// The other shelves, in any order. A shelf left out is treated as unreachable.
    public var others: [HouseholdShelfChanges]
    /// How this person's shelf is reached now, in the carrier's own opaque form, when the carrier
    /// knows it. A shelf that was made again is reached another way than before; the core then
    /// signs a statement saying so, which has to reach the others in person, because nobody can
    /// read a shelf they cannot reach yet. `nil` when unknown or unchanged.
    public var ownAccess: Data?

    /// Makes a result.
    public init(own: HouseholdShelfChanges, others: [HouseholdShelfChanges], ownAccess: Data? = nil) {
        self.own = own
        self.others = others
        self.ownAccess = ownAccess
    }
}

/// Why a save stopped before everything was written.
public nonisolated enum HouseholdSaveFailure: Equatable, Sendable {
    /// No network, or the server was busy. Try again later.
    case unreachable
    /// The person's own storage is full. Others' things still arrive; theirs wait.
    case storageFull
    /// The person's own shelf is not there. Nothing is sent again until they choose.
    case shelfGone
    /// The carrier asked for a pause of this many seconds.
    case retryAfter(seconds: Double)
}

/// What a save did.
public nonisolated struct HouseholdSaveOutcome: Equatable, Sendable {
    /// Records now on the shelf, each with its new ``HouseholdSealedRecord/changeTag``.
    public var saved: [HouseholdSealedRecord]
    /// Records the shelf refused because it held a different version: the shelf's current copies,
    /// for the core to merge before it tries again.
    public var conflicts: [HouseholdSealedRecord]
    /// Names taken off the shelf.
    public var removedNames: [String]
    /// Set when the save stopped early; whatever is not in the lists above was not written.
    public var failure: HouseholdSaveFailure?
    /// The newest date the carrier itself put on a record this report is about, if it keeps any. Never a device's
    /// clock: it is how a device tells that its own clock is behind.
    public var newestDate: Date?

    /// Makes an outcome.
    public init(saved: [HouseholdSealedRecord] = [], conflicts: [HouseholdSealedRecord] = [],
                removedNames: [String] = [], failure: HouseholdSaveFailure? = nil, newestDate: Date? = nil) {
        self.saved = saved
        self.conflicts = conflicts
        self.removedNames = removedNames
        self.failure = failure
        self.newestDate = newestDate
    }
}

/// Carries a household's sealed records between its members' phones.
///
/// A person writes only to their own shelf and reads everyone's. The core never assumes a delivery
/// is complete, ordered, single or prompt, and it never reads an absence as a removal, so a carrier
/// is free to be late, to repeat itself and to lose a shelf.
public protocol HouseholdTransporting: Sendable {
    /// Reads this person's shelf and the shelves asked for, after making or deleting the person's
    /// own shelf when the plan says so. It does not change who may read the shelf.
    func fetch(_ plan: HouseholdTransportPlan) async -> HouseholdFetchResult
    /// Says that everything the last ``fetch(_:)`` handed over has been written down on this device.
    /// Until then a carrier keeps its reading positions where they were, so a device that is shut
    /// between the reading and the writing is handed the same things again.
    func settle() async
    /// Arranges who may read this person's shelf: exactly ``HouseholdTransportPlan/readers``. The
    /// core calls it after a reading, with the roster as that reading left it, and only from a
    /// device that may (one that is in). Returns whether nobody can read the shelf now who is not
    /// listed: somebody who was blocked is then off it, and what waited for that may go up.
    func arrange(_ plan: HouseholdTransportPlan) async -> Bool
    /// Writes records to this person's own shelf, each only if the shelf's copy is the one its
    /// ``HouseholdSealedRecord/changeTag`` names, and takes the named records off it.
    func save(_ records: [HouseholdSealedRecord], removing names: [String]) async -> HouseholdSaveOutcome
}

extension HouseholdTransporting {
    /// A carrier that keeps no reading positions has nothing to settle.
    public func settle() async {}
}
