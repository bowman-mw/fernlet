// HouseholdCloudTransport.swift
// CloudKitSync
//
// The household's carrier over iCloud (the household plan of 2026-12-03, sections 2, 3, 5 and 18): each
// person's shelf is one zone in their own private database, shared whole and read-only with the
// others, and read by them in the shared database. It conforms to `HouseholdTransporting`, the seam the
// core is written against, and sees opaque names, sealed bytes, ways in and 16-byte member ids. It
// speaks to iCloud through `HouseholdCloudDatabase` only.
//
// What nobody has proved about iCloud stays in here: which reason a lost shelf comes with (every loss of
// somebody else's is one case), how people are let in and what a shelf is shared as
// (`HouseholdCloudSettings`), what a zone made again under one name looks like (its birth record tells).
//
// The carrier never acts for the account by itself: it makes the person's shelf again only when told to,
// changes who reads it only in `arrange`, deletes it only when the account's keeper agrees, and leaves
// nobody's shelf. One device out is not the person out; deciding that is the core's.

import FernletDomainModel
import FernletFoundation
import Foundation

/// Why this person's things wait on the phone, for the household page. Tokens, not display text.
public nonisolated enum HouseholdCloudWait: String, Equatable, Sendable {
    /// Nobody is signed in to iCloud.
    case noAccount
    /// This account may not use iCloud here.
    case restricted
    /// Another Apple Account is signed in than the one the household belongs to.
    case anotherAccount
    /// iCloud could not be reached.
    case unreachable
    /// iCloud asked for a pause.
    case paused
    /// The person's iCloud is full.
    case storageFull
    /// The shelf itself cannot be shared for want of room. Not said to be the person's own iCloud: a
    /// family member who is not the organiser is reported to get this with room to spare.
    case noRoomToShare
    /// The person's shelf is gone.
    case shelfGone
}

/// How the carrier is doing.
public nonisolated struct HouseholdCloudHealth: Equatable, Sendable {
    /// Why this person's things wait, if they do.
    public var waiting: HouseholdCloudWait?
    /// How many people could not be found by their record id, and so were not let in.
    public var readersNotFound = 0
    /// How many people's ways in this build cannot read.
    public var readersUnknown = 0

    /// Nothing wrong.
    public init() {}
}

/// Carries a household over iCloud.
public actor HouseholdCloudTransport {
    /// How long the same list of readers is not looked at again, while this process runs.
    static let arrangeAgainAfter: TimeInterval = 600

    /// iCloud, behind ``gate``: every request of the carrier's is asked of it first.
    let database: any HouseholdCloudDatabase
    let gate: HouseholdCloudGuard
    let settings: HouseholdCloudSettings
    let keeper: any HouseholdCloudStateKeeping
    /// Says whether this person's shelf may be deleted after they went, and does it.
    let shelfDeleter: (any HouseholdShelfDeleting)?
    let now: @Sendable () -> Date
    let accountTag: @Sendable () -> String?

    /// What is remembered, as it was last written down.
    var state: HouseholdCloudState?
    /// The same, with what the readings since the last ``settle()`` moved on.
    var working: HouseholdCloudState?
    /// Whole readings that are under way, by what is being read. Not written down: a restart begins them again.
    var wholeReadings: [HouseholdCloudReadingKey: HouseholdCloudWholeReading] = [:]
    /// The same, with what the readings since the last ``settle()`` moved on.
    var workingWhole: [HouseholdCloudReadingKey: HouseholdCloudWholeReading] = [:]
    /// Whether the last reading was whole for every shelf that answered.
    var lastReadingWasWhole = false
    /// Whether the last reading said that this person's own shelf is gone.
    var lastReadingSaidGone = false
    /// The account as the last call found it.
    var account: String?
    /// Who was let in last, and when that was looked at.
    var lastArranged: (readers: Set<String>, at: Date)?
    /// How the carrier is doing.
    public internal(set) var health = HouseholdCloudHealth()
    /// Private zones whose birth record this process has seen to.
    var drawersWithBirth: Set<String> = []

    private var isBusy = false
    private var waitingTurns: [CheckedContinuation<Void, Never>] = []

    /// Makes a carrier. Nothing is asked of iCloud until it is used.
    init(database: any HouseholdCloudDatabase, settings: HouseholdCloudSettings, keeper: any HouseholdCloudStateKeeping,
         shelfDeleter: (any HouseholdShelfDeleting)?, now: @escaping @Sendable () -> Date,
         accountTag: @escaping @Sendable () -> String?, mayContinue: @escaping @Sendable () -> Bool) {
        gate = HouseholdCloudGuard(now: now, accountTag: accountTag, mayContinue: mayContinue)
        self.database = HouseholdGuardedDatabase(database: database, gate: gate)
        self.settings = settings
        self.keeper = keeper
        self.shelfDeleter = shelfDeleter
        self.now = now
        self.accountTag = accountTag
        state = keeper.load()
    }

    /// Forgets everything this device remembers of the carrier. Nothing of iCloud's is touched. Returns
    /// whether it is gone.
    public func wipe() -> Bool {
        state = nil
        working = nil
        wholeReadings = [:]
        workingWhole = [:]
        lastArranged = nil
        account = nil
        return keeper.wipe()
    }

    // MARK: - One piece of work at a time

    /// Runs one piece of work with no other between its requests. An actor alone does not give that: its
    /// other callers get in at every wait.
    func exclusively<T: Sendable>(_ work: () async -> T) async -> T {
        if isBusy {
            await withCheckedContinuation { waitingTurns.append($0) }
        }
        isBusy = true
        let result = await work()
        if waitingTurns.isEmpty {
            isBusy = false
        } else {
            // The turn passes on without ever being free, so nobody can get in ahead.
            waitingTurns.removeFirst().resume()
        }
        return result
    }

    // MARK: - What is remembered

    /// The state for the household these zones belong to, beginning anew for another household.
    ///
    /// - Parameter hadAShelf: Whether the core knew this person's shelf before. Where the carrier then
    ///   remembers nothing (its file was lost), it cannot tell whether the shelf was made again meanwhile,
    ///   so it says once that it is gone, and everything of this person's goes up again.
    func prepareState(for zones: HouseholdOwnZoneNames, hadAShelf: Bool = false) {
        if state?.shelf != zones.shelf {
            var fresh = HouseholdCloudState(shelf: zones.shelf)
            fresh.saysGoneOnce = hadAShelf
            fresh.hasSeenShelf = hadAShelf
            state = fresh
            wholeReadings = [:]
            lastArranged = nil
        }
        working = state
        workingWhole = wholeReadings
        lastReadingSaidGone = false
    }

    /// Changes what is remembered at once: facts about the account and the zones, which hold whether or
    /// not a reading is ever written down.
    func commit(_ change: (inout HouseholdCloudState) -> Void) {
        if var current = state {
            change(&current)
            state = current
            keep(current)
        }
        if var current = working {
            change(&current)
            working = current
        }
    }

    /// Writes the state down, unless the household was stopped meanwhile: after a wipe that would make
    /// the file again.
    private func keep(_ state: HouseholdCloudState) {
        guard gate.isRunning else { return }
        if !keeper.save(state) { FernletAuditLog.log("household.cloud.stateNotKept", context: [:]) }
    }

    // MARK: - The account

    /// Whether the account signed in now is the one this household belongs to, and may be used. Says why
    /// not in ``health``.
    ///
    /// The record id Apple made for this person in this app decides: the one the carrier first worked
    /// under, and the one the roster says this person's shelf is reached at, must both be it. The
    /// account's tag is only what tells, at once and without asking, that it changed in the middle of a
    /// call. A device signed in to somebody else's account therefore writes nothing there, reads nothing,
    /// and announces nothing.
    func accountIsUsable(ownAccess: Data?) async -> Bool {
        guard gate.isRunning else { return false }
        gate.begin()
        if gate.pausedUntil != nil {
            health.waiting = .paused
            return false
        }
        let tag = accountTag()
        switch await database.account() {
        case .none: health.waiting = .noAccount
        case .restricted: health.waiting = .restricted
        case .unknown: health.waiting = .unreachable
        case .available(let recordName):
            if let known = state?.account, known != recordName {
                health.waiting = .anotherAccount
                return false
            }
            if let said = HouseholdCloudWayIn.owner(in: ownAccess), said != recordName {
                health.waiting = .anotherAccount
                return false
            }
            account = recordName
            if state?.account == nil || (tag != nil && state?.accountTag != tag) {
                commit {
                    $0.account = recordName
                    $0.accountTag = tag ?? $0.accountTag
                }
            }
            return gate.mayAsk
        }
        return false
    }

    /// Looks again whose account it is: before something is made in it, before anything made is taken for
    /// made, and before a loss is believed. Under another account, or when it cannot be told, nothing more
    /// is asked in this call.
    func confirmAccount() async throws(HouseholdCloudError) {
        guard await isStillTheSameAccount() else { throw .noAccount }
    }

    /// See ``confirmAccount()``.
    func isStillTheSameAccount() async -> Bool {
        guard gate.isRunning else { return false }
        // Nothing is asked of iCloud during a pause it asked for: the tag alone tells then.
        if gate.pausedUntil != nil { return gate.isUnderOneAccount }
        guard gate.isUnderOneAccount, let account, case .available(account) = await database.account(),
              gate.isUnderOneAccount else {
            health.waiting = .anotherAccount
            gate.stop()
            return false
        }
        return gate.isRunning
    }

    /// Notes what stopped a request, for the next calls and the household page.
    func note(_ error: HouseholdCloudError) {
        switch error {
        case .pause(let seconds):
            gate.pause(for: seconds)
            health.waiting = .paused
        case .noAccount: health.waiting = .noAccount
        case .restricted: health.waiting = .restricted
        case .storageFull: if health.waiting != .noRoomToShare { health.waiting = .storageFull }
        case .unreachable, .zoneLost, .notFound, .positionExpired, .tooLarge, .changedOnServer, .refused:
            if health.waiting == nil { health.waiting = .unreachable }
        }
    }
}

/// Deletes this person's shelf, and their private zones with it, once they have gone. Decided from
/// iCloud's own dates by whoever wrote down when they went.
nonisolated protocol HouseholdShelfDeleting: Sendable {
    /// Deletes the shelf `zone` and the private zones, unless the shelf is in use again. Returns whether
    /// it is gone.
    func deleteShelfAfterGoing(_ zone: String, ownZones: HouseholdOwnZoneNames, account: String) async -> Bool
}

/// What is being read: this person's shelf, another's, or a private zone.
nonisolated enum HouseholdCloudReadingKey: Hashable, Sendable {
    /// This person's own shelf.
    case own
    /// Another person's, by member id in hex.
    case peer(String)
    /// One of this person's private zones.
    case drawer(HouseholdDrawerZone)

    /// Whether it is a private zone.
    var isDrawer: Bool {
        if case .drawer = self { return true }
        return false
    }
}

/// A whole reading under way.
nonisolated struct HouseholdCloudWholeReading: Equatable, Sendable {
    /// How far it has got. `nil` at the start.
    var position: Data?
    /// What it has handed over so far, by name.
    var names: Set<String> = []
    /// Whether the birth record was met.
    var metBirth = false
    /// Whether it reached the end. It is kept until every other shelf that answers has too, so that a
    /// long one is not begun again for each of them.
    var reachedEnd = false
}

extension HouseholdCloudTransport: HouseholdTransporting {
    /// Reads this person's shelf and the shelves asked for.
    public func fetch(_ plan: HouseholdTransportPlan) async -> HouseholdFetchResult {
        await exclusively { await fetchAlone(plan) }
    }

    /// What the last reading handed over has been written down: its positions hold.
    public func settle() async {
        await exclusively {
            guard var settled = working, let state else { return }
            // The private zones are settled by themselves, each when its own rows are written down.
            settled.drawers = state.drawers
            if lastReadingSaidGone { settled.saysGoneOnce = false }
            let drawers = wholeReadings.filter { $0.key.isDrawer }
            let shelves = lastReadingWasWhole ? [:] : workingWhole.filter { !$0.key.isDrawer }
            self.state = settled
            working = settled
            wholeReadings = shelves.merging(drawers) { first, _ in first }
            workingWhole = wholeReadings
            keep(settled)
        }
    }

    /// Arranges who may read this person's shelf.
    @discardableResult
    public func arrange(_ plan: HouseholdTransportPlan) async -> Bool {
        await exclusively { await arrangeAlone(plan) }
    }

    /// Writes to this person's shelf.
    public func save(_ records: [HouseholdSealedRecord], removing names: [String]) async -> HouseholdSaveOutcome {
        await exclusively { await saveAlone(records, removing: names) }
    }

    private func fetchAlone(_ plan: HouseholdTransportPlan) async -> HouseholdFetchResult {
        let nothing = HouseholdFetchResult(own: HouseholdShelfChanges(member: plan.ownMember, state: .unreachable),
                                           others: plan.shelves.map { HouseholdShelfChanges(member: $0.member, state: .unreachable) })
        guard let zones = plan.ownZones, Self.areWellFormed(zones) else { return nothing }
        let notFound = health.readersNotFound
        health = HouseholdCloudHealth()
        // Said until arranging finds them; a reading does not look.
        health.readersNotFound = notFound
        prepareState(for: zones, hadAShelf: Self.saysShared(plan.ownAccess) && !plan.needsOwnShelfWhole)
        guard await accountIsUsable(ownAccess: plan.ownAccess) else { return nothing }
        // What others' shelves did before this person shared again is followed to its end first, so it
        // is not taken for something that happened since.
        let zoneChanges = await followSharedZones()
        if plan.recreateOwnShelf, zoneChanges != nil { startGrace() }
        // The core has taken the shelf made again: a later sharing again waits for the others anew.
        if !plan.recreateOwnShelf, working?.graceBegun == true { commit { $0.graceBegun = false } }
        var own = await readOwnShelf(plan, zones: zones, mayMake: !plan.isOut && zoneChanges != nil)
        if plan.deleteOwnShelf, own.state != .unreachable { own = await deleteOwnShelf(zones, plan: plan, read: own) }
        let others = await readOthers(plan, zoneChanges: zoneChanges)
        // Whatever was concluded, it was concluded under one account.
        guard await isStillTheSameAccount() else {
            working = state
            workingWhole = wholeReadings
            lastReadingSaidGone = false
            return nothing
        }
        let readable = ([own] + others).filter { $0.state == .readable }
        let askedWhole = plan.needsEverything ? readable : [own]
        lastReadingWasWhole = own.state == .readable && askedWhole.allSatisfy { $0.isComplete && !$0.moreComing }
        if !plan.needsEverything, !plan.needsOwnShelfWhole { workingWhole = workingWhole.filter { !$0.value.reachedEnd } }
        return HouseholdFetchResult(own: own, others: others, ownAccess: own.state == .readable ? ownAccess : nil)
    }

    /// How this person's shelf is reached, once it is made and shared.
    private var ownAccess: Data? {
        guard let account, let zone = working?.ownZone else { return nil }
        return HouseholdCloudWayIn(owner: account, zone: zone, link: working?.ownLink ?? "")?.bytes
    }

    /// Whether a way in says the shelf was made and shared once.
    nonisolated static func saysShared(_ access: Data?) -> Bool {
        HouseholdCloudWayIn(access).map { !$0.link.isEmpty } ?? (access != nil)
    }

    /// Whether the names the core gave are names of household zones.
    static func areWellFormed(_ zones: HouseholdOwnZoneNames) -> Bool {
        ([zones.shelf] + zones.movedShelves).allSatisfy { HouseholdCloudLimits.isZoneName($0, prefix: HouseholdCloudLimits.shelfPrefix) }
            && HouseholdCloudLimits.isZoneName(zones.drawer, prefix: HouseholdCloudLimits.drawerPrefix)
            && HouseholdCloudLimits.isZoneName(zones.blocks, prefix: HouseholdCloudLimits.blocksPrefix)
    }

    /// The person went 30 days ago or more. The keeper says whether the shelf is in use again.
    private func deleteOwnShelf(_ zones: HouseholdOwnZoneNames, plan: HouseholdTransportPlan,
                                read: HouseholdShelfChanges) async -> HouseholdShelfChanges {
        guard gate.mayAsk, let shelfDeleter, let account else { return read }
        // Also where the shelf is gone already: what goes with it may have been left by an earlier try.
        guard await shelfDeleter.deleteShelfAfterGoing(working?.ownZone ?? zones.shelf, ownZones: zones, account: account) else {
            return read
        }
        commit {
            $0.ownZone = nil
            $0.ownLink = nil
            $0.ownPosition = nil
        }
        return HouseholdShelfChanges(member: plan.ownMember, state: .gone(reason: HouseholdCloudLoss.deleted.rawValue))
    }
}
