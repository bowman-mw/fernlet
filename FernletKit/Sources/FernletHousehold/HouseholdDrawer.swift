// HouseholdDrawer.swift
// FernletHousehold
//
// One private zone of one person, as one device holds it (plan section 18, "Private household things:
// the drawer"): its rows, what the zone holds, what still has to go up, and a clock of its own, so that
// a wrong clock in the drawer cannot reach the shelf. A value type with no I/O; `HouseholdDrawerSession`
// drives it.
//
// THE RULES IT KEEPS. The newest stamp wins, then the state, then the bytes. Removing is a value, kept
// until it has been in the zone for 60 days; nothing missing is read as a removal, with one exception:
// a device that had no reading for 60 days reads everything before it writes anything, and then drops
// what the zone once showed it and no longer does. A row stamped more than a day ahead waits, unapplied,
// and moves no clock. A zone that was there and is gone is not written to until the person says so.

import FernletCrypto
import FernletDomainModel
import Foundation

/// Why a drawer could not be edited.
public nonisolated enum HouseholdDrawerError: Error, Equatable, Sendable {
    /// The session was told not to run.
    case notNow
    /// The kind lives in the person's other private zone.
    case wrongZone
    /// The body is too large.
    case tooLarge
    /// The zone holds as many rows as it may.
    case full
    /// There is nothing there to remove.
    case notFound
    /// A newer Fernlet wrote what is there, and this one may not write over it.
    case newerFormat
}

/// What the zone is known to hold under one name.
nonisolated struct HouseholdDrawerHolding: Equatable, Sendable {
    /// The digest of the row the record opened to, or `nil` when it opened to nothing usable.
    var digest: Data?
    /// The row's stamp, when it opened.
    var stamp: HouseholdStamp?
    /// The carrier's version mark.
    var changeTag: String?
    /// `true` when a newer Fernlet wrote it in a form this one cannot read: it is never written over.
    var isNewer: Bool
    /// When this device first knew the zone to hold exactly this. A removal's 60 days count from here
    /// at the earliest, so each device has had them to read it in.
    var since: Date
}

/// One private zone of one person, as one device holds it.
public nonisolated struct HouseholdDrawer: Sendable {
    /// Rows one zone may hold, removals included: a grocery line stays 60 days after it was carried in, and a household that
    /// shops for two dinners a day goes through some thousand in that time.
    public static let maxRows = 2_000
    /// Sealed records that may wait: for their time, or for a Fernlet that can read them.
    public static let maxWaiting = 256
    /// Records, and names to take out, that one save carries.
    static let batch = 100
    /// The most names this device remembers the zone holding.
    static let maxHoldings = maxRows + maxWaiting
    /// The longest version mark kept over a restart. Without one a save is refused, read and tried again.
    static let maxTagBytes = 1024
    /// How long a device may go without a whole reading while the zone holds more than it could take.
    static let fullRetrySeconds: TimeInterval = 24 * 60 * 60

    /// Names, seals and opens the zone's rows.
    public let sealer: HouseholdDrawerSealer
    /// Whether the person's own iCloud sync is on, on this device. Off: nothing is read or written, the
    /// rows stay and edits add up. ``HouseholdDrawerZone/blocks`` does not follow it.
    public var isOn: Bool
    /// Every row, by record name, removals included.
    public internal(set) var rows: [String: HouseholdDrawerRow] = [:]
    /// What the zone is known to hold.
    var holdings: [String: HouseholdDrawerHolding] = [:]
    /// The names this device has seen in the zone as it is now (a zone that went away was another one).
    var seen: Set<String> = []
    /// The names this device still has to send.
    var pending: Set<String> = []
    /// Records as they arrived that cannot be used yet. Not written down: a restart reads everything.
    var waiting: [String: HouseholdSealedDrawerRecord] = [:]
    /// The drawer's own clock.
    public internal(set) var clock = HouseholdClock()
    /// `true` while the zone is gone and nothing is sent to it.
    public internal(set) var isGone = false
    /// `true` once the person said a gone zone may be made again, until there is one.
    public internal(set) var makesAgain = false
    /// Whether this device ever saw the zone.
    var hasSeenZone = false
    /// Whether the next reading has to be of everything.
    public internal(set) var needsEverything = true
    /// Whether the zone held more than this device could take.
    var turnedAway = false
    /// When the zone last answered, or Apple last said there is none to read.
    public internal(set) var lastReadAt: Date?
    /// When it was last read whole.
    var lastWholeReadAt: Date?
    /// The newest date the carrier itself put on a record this device read or wrote: what says that the clock is behind.
    var carrierDate: Date?

    /// An empty drawer.
    public init(sealer: HouseholdDrawerSealer, isOn: Bool) {
        self.sealer = sealer
        self.isOn = isOn
    }

    /// Which of the person's private zones this is.
    public var zone: HouseholdDrawerZone { sealer.zone }

    /// Whether anything is read or written. Who is blocked follows the person whatever the sync switch
    /// says, or a device with it off and one with it on would undo each other.
    public var isActive: Bool { zone == .blocks || isOn }

    /// How many records wait for their time or for a newer Fernlet.
    public var waitingCount: Int { waiting.count }

    // MARK: - What a screen may show

    /// The rows of one kind that are there, in item order.
    public func visible(_ kind: HouseholdKnownDrawerKind) -> [HouseholdDrawerRow] {
        rows.values.filter { $0.isShown && $0.kind.known == kind }.sorted { $0.item < $1.item }
    }

    /// The row of one item, when it is there.
    public func visible(_ kind: HouseholdKnownDrawerKind, item: HouseholdItemID) -> HouseholdDrawerRow? {
        guard let row = rows[sealer.name(kind: HouseholdDrawerKind(kind), item: item)], row.isShown else { return nil }
        return row
    }

    /// How many rows that are there a newer Fernlet wrote in a form this one does not show.
    public var unreadableRowCount: Int {
        rows.values.filter { $0.state == .live && $0.kind.known != nil && $0.isFromANewerFernlet }.count
    }

    // MARK: - Edits

    /// Puts something in, or writes it anew. It goes up with the next write.
    public mutating func put(_ kind: HouseholdKnownDrawerKind, item: HouseholdItemID, body: Data,
                             now: Date) throws(HouseholdDrawerError) {
        guard body.count <= HouseholdBounds.maxBodyBytes else { throw .tooLarge }
        dropOldRemovals(now: now)
        let name = try editableName(kind, item: item, removing: false)
        guard rows[name] != nil || rows.count < Self.maxRows else { throw .full }
        try write(kind, item: item, name: name, state: .live, body: body, now: now)
    }

    /// Takes something out. Removing is a row like any other, so putting it in again works.
    public mutating func remove(_ kind: HouseholdKnownDrawerKind, item: HouseholdItemID,
                                now: Date) throws(HouseholdDrawerError) {
        dropOldRemovals(now: now)
        let name = try editableName(kind, item: item, removing: true)
        guard let held = rows[name], held.state == .live else { throw .notFound }
        try write(kind, item: item, name: name, state: .removed, body: Data(), now: now)
    }

    /// The name to write under, unless a newer Fernlet's row is there. Removing one this device can read
    /// the outside of is allowed: nothing of it has to be carried over.
    private func editableName(_ kind: HouseholdKnownDrawerKind, item: HouseholdItemID,
                              removing: Bool) throws(HouseholdDrawerError) -> String {
        guard kind.zone == zone else { throw .wrongZone }
        let name = sealer.name(kind: HouseholdDrawerKind(kind), item: item)
        if holdings[name]?.isNewer == true { throw .newerFormat }
        if !removing, let held = rows[name], held.state == .live, held.isFromANewerFernlet { throw .newerFormat }
        return name
    }

    private mutating func write(_ kind: HouseholdKnownDrawerKind, item: HouseholdItemID, name: String,
                                state: HouseholdRowState, body: Data, now: Date) throws(HouseholdDrawerError) {
        do {
            let row = try HouseholdDrawerRow(household: sealer.household, member: sealer.member, zone: zone,
                                                kind: HouseholdDrawerKind(kind), item: item, stamp: nextStamp(now: now),
                                                state: state, body: body)
            replaceOwn(name, with: row)
        } catch {
            throw .tooLarge
        }
    }

    // MARK: - Where the zone stands

    /// The person turned their sync on here, or shared again: a zone that is gone may be made again, and
    /// everything goes up. It changes nothing while the zone is there.
    public mutating func mayMakeAgain() {
        makesAgain = true
    }

    /// Whether this device has had no reading for 60 days. Until it has read everything it writes
    /// nothing: it may hold what the person removed long ago on another device.
    public func isBackFromAbsence(now: Date) -> Bool {
        guard let lastReadAt else { return false }
        return now.timeIntervalSince(lastReadAt) >= HouseholdBounds.removalKeepSeconds
    }

    /// Whether anything may be sent: the zone was asked about at least once, the last answer is not 60
    /// days old, and it is not gone.
    func mayWrite(now: Date) -> Bool {
        guard isActive, lastReadAt != nil, !isBackFromAbsence(now: now) else { return false }
        return !isGone || makesAgain
    }

    /// What to ask the carrier.
    public func plan(ownZones: HouseholdOwnZoneNames, ownAccess: Data?, now: Date) -> HouseholdDrawerPlan {
        let sinceWhole = lastWholeReadAt.map { now.timeIntervalSince($0) }
        let retriesFull = turnedAway && (sinceWhole.map { $0 >= Self.fullRetrySeconds } ?? true)
        return HouseholdDrawerPlan(ownZones: ownZones, ownAccess: ownAccess,
                                   needsEverything: needsEverything || retriesFull || isBackFromAbsence(now: now),
                                   mayMakeAgain: makesAgain)
    }

    // MARK: - Tidying

    /// Forgets removals that are 60 days old and under whose name the zone holds nothing: one nobody ever
    /// had to be told of, or one that has been in the zone its 60 days and is out of it again. With the
    /// live row still in the zone, as far as is known, a removal stays however old it is.
    ///
    /// The blocks zone keeps its unblocks: they also pass in person, and another of the person's devices that
    /// has not been met for 60 days may still hand over the older block, which an unblock forgotten here could
    /// no longer outweigh (review 2026-12-17). Only the oldest beyond ``keptUnblocks`` go, as before.
    mutating func dropOldRemovals(now: Date) {
        let old = rows.filter { $0.value.state != .live && holdings[$0.key] == nil && isOld($0.value, now: now) }
        guard zone == .blocks else {
            for name in old.keys { forget(name) }
            return
        }
        let removals = rows.values.filter { $0.state != .live }.count
        guard removals > Self.keptUnblocks else { return }
        // R2: bounded by maxRows.
        for (name, _) in old.sorted(by: { ($0.value.stamp, $0.key) < ($1.value.stamp, $1.key) }).prefix(removals - Self.keptUnblocks) {
            forget(name)
        }
    }

    /// The most unblocks the blocks zone keeps however old they are: one for each person a roster can name.
    static let keptUnblocks = HouseholdBounds.maxRosterStatements

    /// Whether a row was written 60 days ago or longer.
    func isOld(_ row: HouseholdDrawerRow, now: Date) -> Bool {
        now.timeIntervalSince(row.stamp.date) >= HouseholdBounds.removalKeepSeconds
    }

    /// Forgets a row here. Never a removal: nothing is sent.
    mutating func forget(_ name: String) {
        rows[name] = nil
        pending.remove(name)
        seen.remove(name)
    }
}
