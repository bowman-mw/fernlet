// HouseholdReplica.swift
// FernletHousehold
//
// One phone's whole view of its household: the roster, the key ring, every row it holds, what each
// shelf holds, and a clock. A value type with no I/O: a refresh hands it what a carrier fetched and
// asks what to write, and everything it decides is a function of what it has been given, in any
// order (plan section 2).
//
// THE RULE EVERYTHING FOLLOWS (plan section 1, point 2): nothing disappears by being absent. A row
// goes away only when someone who may remove it wrote a removal. A shelf that vanishes, a share that
// ends, a leaver or a Delete Everything removes nothing here.

import FernletCrypto
import FernletDomainModel
import Foundation

/// Where this phone stands in its household.
public nonisolated enum HouseholdStatus: Equatable, Sendable {
    /// In, reading and writing.
    case active
    /// In, but this person's own shelf went away. Nothing is sent again until they choose to share
    /// again or to leave.
    case ownShelfGone
    /// Every other shelf is gone at once. Nothing is written or kept; looked at again a day later.
    case suspended(since: Date)
    /// Every other shelf stayed gone for a day. The phone asks the person: leave, or keep waiting.
    /// It never leaves by itself, because this is also what a fault in the carrier would look like.
    case askingToLeave(since: Date)
    /// The person chose to leave; the statement saying so is still to be written to their shelf.
    case leaving
    /// The person left.
    case left(at: Date)
    /// This phone was taken out. For a day it goes on reading (and writes nothing), so that a
    /// statement that turns out not to count does not put it out for good; then it forgets its keys.
    case takenOut(at: Date)

    /// Whether the phone still takes part.
    public var isIn: Bool {
        switch self {
        case .active, .ownShelfGone, .suspended, .askingToLeave: return true
        case .leaving, .left, .takenOut: return false
        }
    }
}

/// What this phone last knew of a shelf.
public nonisolated enum HouseholdShelfStanding: Equatable, Sendable {
    /// Read at least once and not known to be gone.
    case readable
    /// Gone since this time. Its rows stay; keeping begins.
    case gone(since: Date)
}

/// What one shelf holds under one record name, as this phone last saw it.
public nonisolated struct HouseholdHolding: Equatable, Sendable {
    /// The digest of the row the record opened to, or `nil` while this phone has no key for it.
    public var digest: Data?
    /// The row's stamp, when it opened.
    public var stamp: HouseholdStamp?
    /// The key the record is sealed under.
    public var keyID: HouseholdKeyID?
    /// The carrier's version mark.
    public var changeTag: String?

    /// Makes a holding.
    public init(digest: Data?, stamp: HouseholdStamp?, keyID: HouseholdKeyID?, changeTag: String?) {
        self.digest = digest
        self.stamp = stamp
        self.keyID = keyID
        self.changeTag = changeTag
    }
}

/// Names one shelf's holding: whose shelf, and which record.
public nonisolated struct HouseholdHoldingKey: Hashable, Sendable {
    /// Whose shelf.
    public let shelf: HouseholdMemberID
    /// The record's name.
    public let name: String

    /// Makes a key.
    public init(shelf: HouseholdMemberID, name: String) {
        self.shelf = shelf
        self.name = name
    }
}

/// A row as a screen may show it.
public nonisolated struct HouseholdVisibleRow: Equatable, Sendable {
    /// The record's name.
    public let name: String
    /// The row.
    public let row: HouseholdLastingRow
    /// `false` when a newer Fernlet wrote it and this one may not show its body.
    public let isReadable: Bool
    /// `true` when its author is no longer in: nobody may change it, anyone may remove it.
    public let authorHasLeft: Bool
}

/// One phone's view of its household.
public nonisolated struct HouseholdReplica: Sendable {
    /// The household.
    public let household: HouseholdID
    /// This person.
    public let me: HouseholdMemberID
    /// This phone.
    public let device: HouseholdDeviceKeys
    /// Names this household's records.
    public let namer: HouseholdRecordNamer
    /// The keys this phone holds.
    public internal(set) var ring = HouseholdKeyRing()
    /// Who is in.
    public internal(set) var roster: HouseholdRoster
    /// This phone's hybrid clock.
    public internal(set) var clock = HouseholdClock()
    /// Where this phone stands.
    public internal(set) var status: HouseholdStatus = .active
    /// The best row held under each record name.
    public internal(set) var rows: [String: HouseholdLastingRow] = [:]
    /// What each shelf holds, by owner then record name.
    public internal(set) var holdings: [HouseholdMemberID: [String: HouseholdHolding]] = [:]
    /// What this phone last knew of each shelf.
    public internal(set) var shelves: [HouseholdMemberID: HouseholdShelfStanding] = [:]
    /// Sealed records waiting for a key, for the roster to know their author, or for their time,
    /// by owner then record name. Tried again at every reading; not written down.
    public internal(set) var unopened: [HouseholdMemberID: [String: HouseholdSealedRecord]] = [:]
    /// When each record name was first seen to be on no shelf.
    public internal(set) var orphanSince: [String: Date] = [:]
    /// Departed members whose shelf has had its last reading.
    public internal(set) var finalRead: Set<HouseholdMemberID> = []
    /// The parts this person switched off on this phone.
    public internal(set) var disabledParts: Set<HouseholdPart> = []
    /// Set once the person chooses to share again after their shelf went away.
    public internal(set) var recreateOwnShelf = false
    /// Set while the person's own storage is full: others' things arrive, theirs wait.
    public internal(set) var storageIsFull = false
    /// When this phone learned that each person had gone. For a day from then they may still read
    /// every shelf, so that their phone can read why. This phone's own clock, never a stamp.
    var learnedGone: [HouseholdMemberID: Date] = [:]
    /// Record names taken at the last reading of the shelf of someone who had gone. They are kept
    /// and passed on like any row, and give way once to a different copy that a shelf of someone
    /// who is in shows under the same name: the household's copy, where it has one, is the one
    /// that stands.
    var provisional: Set<String> = []
    /// The last live form of each of this person's own shared things (a recipe, a product, a food) that has
    /// been removed since, by record name. A removal carries no body, so without this, sharing the thing
    /// again would lose its photo and its link to the original (plan section 18, "What goes up, and when",
    /// 5). Kept by each device that held the live row, whichever device removed it.
    var lastLive: [String: HouseholdLastingRow] = [:]
    /// Of two live rows of one own recipe that this person's devices both wrote, the one that did not stand, by record name, as
    /// the last reading met it: what it says may be in no other. Memory only: it is looked at right after the reading.
    var rowsUnder: [String: HouseholdLastingRow] = [:]
    /// The names under which last live rows were last written down, with the digest written.
    var lastLiveSaved: [String: Data] = [:]
    /// What this person's own shelf held under each name before the reading or the conflict in hand, for the
    /// names that reading brought: how an unsent edit is told from one the shelf has already had. Not
    /// written down.
    var heldOnOwnShelfBefore: [String: Data] = [:]
    /// The names under which rows handed over ahead of their time were last written down.
    var aheadSaved: Set<String> = []
    /// People this person has blocked: taken off this person's own shelf.
    public internal(set) var blocked: Set<HouseholdMemberID> = []
    /// Set when somebody was blocked, until a carrier says the shelf's readers are arranged without them.
    /// Nothing goes up meanwhile: what this person puts in must not reach them.
    public internal(set) var readersAreOwed = false
    /// Rows handed over in person that are stamped more than a day ahead, waiting for their time.
    var handedAhead: [String: HouseholdLastingRow] = [:]
    /// The records read from each shelf that wait because their rows are stamped more than a day ahead
    /// of this device's clock, by shelf then record name. Worked out afresh at every reading, like the
    /// records themselves; not written down. What a screen reads is ``heldAhead``.
    var heldForTime: [HouseholdMemberID: Set<String>] = [:]
    /// What each device this one added by code said it was (code 1), by its signing key: the list says
    /// "iPad, Not opened yet" before the device has written its own row. Written down; this device only.
    var addedDeviceKinds: [Data: HouseholdDeviceKind] = [:]
    /// When the person chose to leave, while the statement is still to be written to their shelf.
    var leavingSince: Date?
    /// The key this phone made because the person's own edits were waiting for one. Its wraps go up
    /// with those edits instead of waiting with the other echoes.
    var keyMadeForEdits: HouseholdKeyID?
    /// Record names this phone is seeing opened on its person's own shelf for the first time, in the
    /// run of rows in hand. If it already holds a copy under such a name that it did not sign
    /// itself (handed over by a host, or read from somebody's shelf), the shelf's copy takes its
    /// place whatever the stamps say: a host must not be able to hand a new phone a row that beats
    /// its person's own shelf. Worked out from what is written down, so a restart loses nothing.
    var firstSightOnOwnShelf: Set<String> = []
    /// When this phone first noticed each former phone of its person that is not settled yet.
    var formerPhonesNoticed: [Data: Date] = [:]
    /// Former phones for which this run of Fernlet has had a whole reading of the own shelf.
    var formerPhonesReadWhole: Set<Data> = []
    /// Set once a device that is out sees that something on its person's shelf changed which it
    /// did not write: another device of the person is using the shelf. It then never asks for the
    /// shelf to be deleted.
    var ownShelfUsedByAnother = false
    /// When a device that is out last read its person's shelf to the end and found nothing changed
    /// by another device.
    var ownShelfCheckedAt: Date?
    /// Set when this device opens after a day or more with another device of its person in, until
    /// it has read the person's own shelf whole. Until then it does not arrange readers.
    var ownShelfIsStale = false
    /// Whether this device had not read for a day or more before the reading in hand. Not written down.
    var wasShutBeforeThisReading = false
    /// Whether this device had not yet read its person's own shelf whole when the reading in hand began:
    /// a device just added by code or in a hangout, or begun again from its kept secrets. Not written down.
    var wasStaleBeforeThisReading = false
    /// When the person's shelf was made again after they chose to share again. Not written down.
    var sharedAgainAt: Date?
    /// Former phones of this person whose rows on the person's own shelf this phone has read to the
    /// end at least once since it learned they were out. What such a phone signed up to then is
    /// the person's own (a lost phone's last edits); what appears on the shelf from it afterwards
    /// replaces nothing held (a lost phone that still has the person's account).
    var settledFormerPhones: Set<Data> = []
    /// Set when waiting records were turned away for want of room: once a key arrives or the roster
    /// grows, and otherwise once a day, every shelf is asked for everything again. A whole reading
    /// that turns nothing away clears it.
    var turnedAwayWaiting = false
    /// Whether the reading in hand added a roster statement. Not written down.
    var rosterGrew = false
    /// When this phone last had a whole reading. Not written down.
    var lastWholeReadAt: Date?
    /// Other people's shelves that did not answer at the reading that ended a 60-day absence. What
    /// this phone remembers of them is from before it went away, and proves nothing about now.
    var staleShelves: Set<HouseholdMemberID> = []
    /// This person's own unsent edits of joint lines, older than 60 days, that only such a shelf is
    /// remembered to hold. They are not sent until a shelf that has answered since shows the line:
    /// the others may have removed it long ago and since dropped the removal.
    var heldBackOwn: Set<String> = []
    /// How the carrier says this person's shelf is reached now, when that differs from what the
    /// roster says: the session signs a `link` statement for it. Not written down; the carrier says
    /// it again at every reading.
    public internal(set) var accessToAnnounce: Data?
    /// Whether this phone has ever been in. A phone that was in and is not any more has been taken
    /// out; a newcomer still waiting for its `added` has not.
    var wasIn = false
    /// When this phone last read its own shelf and every other shelf it asked for.
    var lastReadAt: Date?
    /// When each thing this phone would write in answer to what it read (an echo) may go up: the time
    /// it was first noticed plus a random wait, by record name, and two marks that are not record
    /// names. Written down, so someone who opens Fernlet for ten seconds at a time sends it at their
    /// next opening.
    var echoDue: [String: Date] = [:]
    /// The newest date the carrier itself put on a record this phone read or wrote: what says that the clock is behind.
    var carrierDate: Date?
    /// Rows that could not be sealed this time (a photo not held), left out until the next reading.
    var skipped: Set<String> = []
    /// Joint rows this phone wrote that are not on its shelf yet.
    var pendingOwn: Set<String> = []
    /// Record names this phone dropped and still has to take off its shelf.
    var droppedNames: Set<String> = []
    /// Set when records are waiting that a restart would lose, so the next reading asks for everything.
    public internal(set) var needsEverything = false
    /// Record names whose stored form changed since the store last drained them.
    var dirtyRows: Set<String> = []
    /// Shelf holdings that changed since the store last drained them.
    var dirtyHoldings: Set<HouseholdHoldingKey> = []
    /// Set when anything but a row changed since the store last drained.
    var isDirty = true
    /// The secrets as the store last heard them, so the keychain is written only when they change.
    var savedSecrets: Data?

    /// A replica with nothing in it. Founding and joining fill it.
    init(household: HouseholdID, me: HouseholdMemberID, device: HouseholdDeviceKeys,
         namer: HouseholdRecordNamer) {
        self.household = household
        self.me = me
        self.device = device
        self.namer = namer
        roster = HouseholdRoster(household: household)
    }

    /// The other people who are in, in id order.
    public var otherMembers: [HouseholdMemberID] {
        roster.view.currentMembers.filter { $0 != me }
    }

    /// Whether a part is switched on for this phone.
    public func isOn(_ kind: HouseholdRowKind) -> Bool {
        guard let part = kind.known?.part else { return true }
        return !disabledParts.contains(part)
    }

    /// Switches a part on or off for this phone. Nothing already put in moves.
    public mutating func setPart(_ part: HouseholdPart, on: Bool) {
        if on {
            // Rows of this part were opened and dropped while it was off; read every shelf from the start.
            if disabledParts.remove(part) != nil { needsEverything = true }
        } else {
            disabledParts.insert(part)
        }
        isDirty = true
    }

    /// The key that may seal new rows: the newest held key made by a phone that is in, whose
    /// certificate saw the same people gone as this phone does. Once anyone else goes, no older key
    /// matches, whatever any clock says. `nil` means this phone has to make one.
    public var writeKey: HouseholdKey? {
        let view = roster.view
        return ring.newestKey { certificate in
            certificate.ended == view.endedDigest
                && view.isCurrent(device: certificate.maker, of: certificate.makerMember)
        }
    }

    // MARK: - Ranking

    /// How much a copy of a row counts against another copy under the same name: first whether its
    /// author may have written it, then its stamp, then its state.
    struct Rank: Comparable {
        /// 2 for a row by a phone that is or was its author's, 0 for a row by a phone the roster does
        /// not know. Only 2 is taken, shown or kept.
        let standing: Int
        let stamp: HouseholdStamp
        let state: UInt8

        static func < (lhs: Rank, rhs: Rank) -> Bool {
            if lhs.standing != rhs.standing { return lhs.standing < rhs.standing }
            if lhs.stamp != rhs.stamp { return lhs.stamp < rhs.stamp }
            return lhs.state < rhs.state
        }
    }

    func rank(_ row: HouseholdLastingRow) -> Rank {
        let header = row.header
        guard case .authored(let authored) = row else {
            return Rank(standing: 2, stamp: header.stamp, state: header.state.rawValue)
        }
        let isTheirs = roster.view.accepts(device: authored.device, member: authored.author)
        return Rank(standing: isTheirs ? 2 : 0, stamp: header.stamp, state: header.state.rawValue)
    }

    /// Whether `candidate` should replace `current` under one record name.
    func beats(_ candidate: HouseholdLastingRow, _ current: HouseholdLastingRow) -> Bool {
        let lhs = rank(candidate)
        let rhs = rank(current)
        if lhs != rhs { return rhs < lhs }
        return current.bytes.lexicographicallyPrecedes(candidate.bytes)
    }

    // MARK: - Reading

    /// The rows of one kind a screen may show: there, by someone the roster knows, in a part that is
    /// on, and not removed by anyone who may.
    ///
    /// `evenIfOff` gives those this device still holds of a part that is switched off here: what arrived before it was.
    public func visibleRows(of kind: HouseholdKnownKind, evenIfOff: Bool = false) -> [HouseholdVisibleRow] {
        let wanted = HouseholdRowKind(kind)
        guard isOn(wanted) || evenIfOff else { return [] }
        let view = roster.view
        var out: [HouseholdVisibleRow] = []
        for (name, row) in rows where row.header.kind == wanted && row.header.state == .live {
            guard rank(row).standing == 2, !isRemovedByOthers(name: name, row: row) else { continue }
            let gone = row.author.map { !view.isCurrent($0) } ?? false
            out.append(HouseholdVisibleRow(name: name, row: row, isReadable: row.header.isReadable,
                                           authorHasLeft: gone))
        }
        return out.sorted { $0.name < $1.name }
    }

    /// How many rows a newer Fernlet wrote that this one keeps and cannot show.
    public var unreadableRowCount: Int {
        rows.values.filter { $0.header.kind.known != nil && !$0.header.isReadable }.count
    }

    /// Whether a day flag (a pet's walk line) is set for `day`.
    public func dayFlag(_ kind: HouseholdKnownKind, item: HouseholdItemID, day: UInt32) -> Bool {
        guard kind.mergeRule == .dayFlag else { return false }
        let name = namer.name(kind: HouseholdRowKind(kind), author: nil, item: item)
        guard let row = rows[name], row.header.state == .live else { return false }
        return row.header.stamp.dayNumber == day && row.header.stamp.counter == 1
    }

    /// The row this person wrote for (kind, item), which is also the ledger of what they share.
    public func ownRow(_ kind: HouseholdKnownKind, item: HouseholdItemID) -> HouseholdLastingRow? {
        rows[namer.name(kind: HouseholdRowKind(kind), author: me, item: item)]
    }

    /// Whether a departed member's row has been removed by someone else (plan section 2: "A departed
    /// member's item: anyone may remove it for all").
    func isRemovedByOthers(name: String, row: HouseholdLastingRow) -> Bool {
        guard let author = row.author, !roster.view.isCurrent(author) else { return false }
        let removalName = namer.name(kind: HouseholdRowKind(.departedRemoval), author: nil,
                                     item: HouseholdReplica.removalItem(forRecordNamed: name))
        guard let removal = rows[removalName], removal.header.state == .live else { return false }
        return removal.header.stamp >= row.header.stamp
    }

    static func removalItem(forRecordNamed name: String) -> HouseholdItemID {
        let purpose = FernletCryptoPurpose.Hash.householdRowDigestV1
        return HouseholdItemID(unchecked: HouseholdDigest.sixteen(purpose, [Data([0x02]), Data(name.utf8)]))
    }

    // MARK: - Storing a row

    /// Sets or clears what a shelf holds under a name, and remembers that the store has to hear of it.
    mutating func setHolding(_ holding: HouseholdHolding?, name: String, shelf: HouseholdMemberID) {
        guard holdings[shelf]?[name] != holding else { return }
        holdings[shelf, default: [:]][name] = holding
        dirtyHoldings.insert(HouseholdHoldingKey(shelf: shelf, name: name))
    }

    /// Puts a row under its name if it beats what is held. Returns whether it was taken.
    @discardableResult
    mutating func store(_ row: HouseholdLastingRow, name: String) -> Bool {
        if let current = rows[name] {
            guard current.bytes != row.bytes, beats(row, current) else { return false }
        } else {
            guard rows.count < HouseholdBounds.maxRowsPerPhone else { return false }
        }
        noteLastLive(name, becoming: row)
        rows[name] = row
        dirtyRows.insert(name)
        return true
    }
}
