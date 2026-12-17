// HouseholdAccount.swift
// FernletDomainModel
//
// The rest of the seam between the household core and whatever carries a household (see
// HouseholdTransport.swift, which carries the shared rows). Two things are here, and both are the
// person's own rather than the household's:
//
//   - the DRAWER: private household things that follow a person through their own storage and never
//     through the household. Its records are a Swift type of their own, so nothing that carries a
//     shelf, a hand-over or a catch-up can be given one;
//   - the ACCOUNT: what is done once for the whole account and never for one device (listening for
//     changes, leaving the other shelves, deleting everything). One device out is not the person out
//     (the household plan, section 18), so each of these says whose going it follows.

import Foundation

/// Whether this build has households at all.
///
/// `false` until step 2e of the household plan, which gives them a way in after the two-account test.
/// Nothing makes a household while it is `false`. Set back to `false` after households were live, it is the OFF SWITCH:
/// a household already on a device is paused there (``isPaused``), keeps its page and its Leave, and Delete Everything
/// still empties its iCloud.
public nonisolated enum HouseholdBuild {
    /// Whether households are switched on in this build.
    public static let isSwitchedOn = false

    /// Whether a household's phones and iPads catch up with each other when they are near, without internet or
    /// iCloud (step 3a): the radio, its identity, the board of what passes only in person, and the switch that
    /// turns it off.
    ///
    /// `false` until the table (step 3b) has something to show, and apart from ``isSwitchedOn`` because
    /// households may go live before it. While it is `false` none of those is made at all.
    public static let catchesUpInPerson = false

    /// Whether a household that is already on this device stands still: in a release build with households switched off.
    /// Nothing is read, sent or deleted then; leaving and Delete Everything stay. Never in a Debug build, whose tests open
    /// households while the switch is off.
    public static var isPaused: Bool {
        #if DEBUG
        false
        #else
        !isSwitchedOn
        #endif
    }

    /// Whether Settings lists the household's page: where households are switched on, and in every Debug
    /// build, where the page can be looked at but no household can be made. A device with a household lists it whatever
    /// this says (`FernletStore.listsHouseholdInSettings`).
    public static var isInSettings: Bool {
        #if DEBUG
        true
        #else
        isSwitchedOn
        #endif
    }
}

// MARK: - The drawer

/// Which of a person's own private zones a record belongs to.
public nonisolated enum HouseholdDrawerZone: String, CaseIterable, Hashable, Sendable {
    /// Just you groceries, Mine tubs, answers. Follows the person while their own sync is on.
    case drawer
    /// Who the person has blocked. Whatever the sync switch says.
    case blocks
}

/// One sealed record of a person's own drawer.
///
/// Not a ``HouseholdSealedRecord``: "never sent to the household" is a property of the types.
public nonisolated struct HouseholdSealedDrawerRecord: Equatable, Sendable {
    /// The record's name in its zone: lower-case hex of an HMAC.
    public var name: String
    /// The sealed, padded row.
    public var payload: Data
    /// The carrier's own version mark, as for a shelf's record.
    public var changeTag: String?

    /// Makes a record.
    public init(name: String, payload: Data, changeTag: String? = nil) {
        self.name = name
        self.payload = payload
        self.changeTag = changeTag
    }
}

/// What a carrier is asked for when a drawer zone is read or written.
public nonisolated struct HouseholdDrawerPlan: Equatable, Sendable {
    /// The names of this person's own zones.
    public var ownZones: HouseholdOwnZoneNames
    /// How the roster says this person's shelf is reached, for the same comparison of accounts as
    /// ``HouseholdTransportPlan/ownAccess``.
    public var ownAccess: Data?
    /// `true` when the zone is to be read from the start.
    public var needsEverything: Bool
    /// `true` when a zone this device once saw and that is gone may be made again: the person turned
    /// their sync on again, or shared again. Without it a gone drawer is never made again. A zone
    /// nobody has seen yet is made with the first record that goes in it.
    public var mayMakeAgain: Bool

    /// Makes a plan.
    public init(ownZones: HouseholdOwnZoneNames, ownAccess: Data? = nil, needsEverything: Bool = false,
                mayMakeAgain: Bool = false) {
        self.ownZones = ownZones
        self.ownAccess = ownAccess
        self.needsEverything = needsEverything
        self.mayMakeAgain = mayMakeAgain
    }
}

/// What a carrier could tell about a drawer zone.
public nonisolated enum HouseholdDrawerState: Equatable, Sendable {
    /// The zone was read.
    case readable
    /// There is no such zone, and this device has never seen one.
    case absent
    /// It could not be reached this time. Means nothing.
    case unreachable
    /// This device once saw it, and it is no longer there. Nothing missing is read as a removal.
    case gone
}

/// What changed in a drawer zone since the carrier last reported it.
public nonisolated struct HouseholdDrawerChanges: Equatable, Sendable {
    /// What the carrier could tell.
    public var state: HouseholdDrawerState
    /// `true` when ``changed`` is everything in the zone.
    public var isComplete: Bool
    /// Records that are new or different.
    public var changed: [HouseholdSealedDrawerRecord]
    /// Names the zone no longer holds. Never a removal of the row itself.
    public var removedNames: [String]
    /// The newest date the carrier itself put on a record this report is about, if it keeps any. Never a device's
    /// clock: it is how a device tells that its own clock is behind.
    public var newestDate: Date?

    /// Makes a report.
    public init(state: HouseholdDrawerState, isComplete: Bool = false, changed: [HouseholdSealedDrawerRecord] = [],
                removedNames: [String] = [], newestDate: Date? = nil) {
        self.state = state
        self.isComplete = isComplete
        self.changed = changed
        self.removedNames = removedNames
        self.newestDate = newestDate
    }
}

/// What a save to a drawer zone did.
public nonisolated struct HouseholdDrawerSaveOutcome: Equatable, Sendable {
    /// Records now in the zone, each with its new change tag.
    public var saved: [HouseholdSealedDrawerRecord]
    /// Records the zone refused because it held a different version: its current copies.
    public var conflicts: [HouseholdSealedDrawerRecord]
    /// Names taken out of the zone.
    public var removedNames: [String]
    /// Set when the save stopped early. ``HouseholdSaveFailure/shelfGone`` means the drawer zone.
    public var failure: HouseholdSaveFailure?
    /// The newest date the carrier itself put on a record this report is about, if it keeps any. Never a device's
    /// clock: it is how a device tells that its own clock is behind.
    public var newestDate: Date?

    /// Makes an outcome.
    public init(saved: [HouseholdSealedDrawerRecord] = [], conflicts: [HouseholdSealedDrawerRecord] = [],
                removedNames: [String] = [], failure: HouseholdSaveFailure? = nil, newestDate: Date? = nil) {
        self.saved = saved
        self.conflicts = conflicts
        self.removedNames = removedNames
        self.failure = failure
        self.newestDate = newestDate
    }
}

/// Carries a person's private household things between their own devices, and nowhere else.
public protocol HouseholdDrawerCarrying: Sendable {
    /// Reads what changed in one of the person's own private zones.
    func fetchDrawer(_ zone: HouseholdDrawerZone, plan: HouseholdDrawerPlan) async -> HouseholdDrawerChanges
    /// Says that everything the last ``fetchDrawer(_:plan:)`` of this zone handed over has been
    /// written down on this device.
    func settleDrawer(_ zone: HouseholdDrawerZone) async
    /// Writes records, each only if the zone's copy is the one its change tag names.
    func saveDrawer(_ records: [HouseholdSealedDrawerRecord], removing names: [String], zone: HouseholdDrawerZone,
                    plan: HouseholdDrawerPlan) async -> HouseholdDrawerSaveOutcome
}

// MARK: - The account

/// What an account is to listen for, and for which coming-in.
public nonisolated struct HouseholdListening: Equatable, Sendable {
    /// The coming-in this belongs to: the id of the person's newest counting `added` that has not
    /// ended. A save for one coming-in never outlives it.
    public var joining: Data
    /// The names of this person's own zones.
    public var ownZones: HouseholdOwnZoneNames
    /// How the roster says this person's shelf is reached, for the comparison of accounts.
    public var ownAccess: Data?
    /// Whether the roster shows another device of this person's in: only then is a change on one's
    /// own zones worth hearing of.
    public var hasAnotherDevice: Bool

    /// Makes a wish to listen.
    public init(joining: Data, ownZones: HouseholdOwnZoneNames, ownAccess: Data? = nil, hasAnotherDevice: Bool) {
        self.joining = joining
        self.ownZones = ownZones
        self.ownAccess = ownAccess
        self.hasAnotherDevice = hasAnotherDevice
    }
}

/// A person who is out on every device, as the account's keeper needs to know it.
public nonisolated struct HouseholdGoing: Equatable, Sendable {
    /// The coming-in that ended last.
    public var joining: Data
    /// The names of this person's own zones.
    public var ownZones: HouseholdOwnZoneNames
    /// How the roster says this person's shelf was reached, for the comparison of accounts.
    public var ownAccess: Data?
    /// How the roster says every other person's shelf is reached: the shares to leave. An account can
    /// hold two households' shares, and the other one's are not touched.
    public var otherShelves: [Data]

    /// Makes a going.
    public init(joining: Data, ownZones: HouseholdOwnZoneNames, ownAccess: Data? = nil, otherShelves: [Data] = []) {
        self.joining = joining
        self.ownZones = ownZones
        self.ownAccess = ownAccess
        self.otherShelves = otherShelves
    }
}

/// Does what is done once for a whole account. Everything here is written down before it is tried and
/// tried again until it is done.
public protocol HouseholdAccountKeeping: Sendable {
    /// Saves what the account is to hear of. Asked for at the first refresh of every launch, whatever
    /// this device remembers: another device of the person's may have removed it. Afterwards it asks
    /// whether the person is still in that coming-in, and takes it back if not.
    func listen(_ listening: HouseholdListening, isStillIn: @escaping @Sendable () async -> Bool) async
    /// The person is out on every device: stop listening, leave the other shelves, and note what is
    /// needed to tell, 30 days on, whether their shelf is in use again. Called at every opening while
    /// the person is out; doing it twice does nothing more.
    func personWentOut(_ going: HouseholdGoing, now: Date) async
    /// Tries again whatever is written down and not done yet.
    func finishWhatIsPending(now: Date) async
}
