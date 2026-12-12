// HouseholdCloudAccountKeeper.swift
// CloudKitSync
//
// What is done once for a whole iCloud account and never for one device (plan sections 2, 5 and 18):
// listening for changes, leaving the others' shelves, deleting the shelf 30 days after a going, and
// Delete Everything. One owner, in order: every one of these goes through one queue, and each is written
// down before it is tried. The app makes one keeper for its process (`HouseholdCloud.accountKeeper`).
//
// WHO SAYS SO. Everything but Delete Everything is asked for by the household's driver, and only when the
// roster shows the person out on every device. Delete Everything is the account's, from any device of it,
// and needs no key: it names no household, only when it was tapped and under which account.
//
// BY ICLOUD'S DATES. A zone has one fixed name, so a delete or a leaving that is tried again later could
// hit what the person's other device has done since. They are told apart by iCloud's own dates on the
// shelf's records and on each zone's birth record, never by a link and never by a device's clock alone.
//
// BETWEEN TWO REQUESTS. A guard is asked before every request (`HouseholdCloudGuard`): a decoy, a pause or
// another account's tag stops the rest at once. Delete Everything has a guard of its own that no decoy
// stops. Before every request that changes something, and once more before anything is written down as
// done, the keeper asks whose account it is: the app may have slept in between.

import FernletDomainModel
import FernletFoundation
import Foundation

/// How one try at a Delete Everything ended.
public nonisolated enum HouseholdWipeOutcome: Equatable, Sendable {
    /// Nothing was owed.
    case nothingPending
    /// Done: nothing of the household's is left in the account, or only what was made since the tap.
    case done
    /// Not all of it could be done. It is tried again.
    case waiting
}

/// Does what is done once for a whole account.
public actor HouseholdCloudAccountKeeper {
    /// How long after a going the shelf's dates are looked at a second time, at the latest.
    static let secondLookWithin: TimeInterval = 24 * 60 * 60
    /// A second look is another opening, not the same one.
    static let secondLookAfter: TimeInterval = 60
    /// How long a shelf is kept after this device learned that its person went.
    static let shelfKeptFor: TimeInterval = 30 * 24 * 60 * 60

    /// iCloud behind ``gate``, for everything but Delete Everything.
    let database: any HouseholdCloudDatabase
    /// Asked before every request of a listening or a going.
    let gate: HouseholdCloudGuard
    /// iCloud behind ``wipeGate``, for Delete Everything.
    let wipeDatabase: any HouseholdCloudDatabase
    /// Asked before every request of Delete Everything. No decoy stops it: a silent wipe runs inside one.
    let wipeGate: HouseholdCloudGuard
    let settings: HouseholdCloudSettings
    let goings: any HouseholdGoingRecordKeeping
    let wipes: any HouseholdWipeRecordKeeping
    let now: @Sendable () -> Date
    let accountTag: @Sendable () -> String?

    /// What the account was last asked to hear of, in this process. Cleared by every removal.
    var listeningTo: HouseholdListening?
    /// Whether iCloud refused the subscription. Recorded and never shown.
    public internal(set) var wasRefused = false

    private var isBusy = false
    private var waitingTurns: [CheckedContinuation<Void, Never>] = []

    /// Makes a keeper. Nothing is asked of iCloud until it is used.
    ///
    /// - Parameter mayContinue: Asked before every request but Delete Everything's.
    init(database: any HouseholdCloudDatabase, settings: HouseholdCloudSettings, goings: any HouseholdGoingRecordKeeping,
         wipes: any HouseholdWipeRecordKeeping, now: @escaping @Sendable () -> Date,
         accountTag: @escaping @Sendable () -> String?, mayContinue: @escaping @Sendable () -> Bool) {
        gate = HouseholdCloudGuard(now: now, accountTag: accountTag, mayContinue: mayContinue)
        self.database = HouseholdGuardedDatabase(database: database, gate: gate)
        wipeGate = HouseholdCloudGuard(now: now, accountTag: accountTag, mayContinue: { true })
        wipeDatabase = HouseholdGuardedDatabase(database: database, gate: wipeGate)
        self.settings = settings
        self.goings = goings
        self.wipes = wipes
        self.now = now
        self.accountTag = accountTag
    }

    /// Runs one piece of work with no other between its requests.
    func exclusively<T: Sendable>(_ work: () async -> T) async -> T {
        if isBusy {
            await withCheckedContinuation { waitingTurns.append($0) }
        }
        isBusy = true
        let result = await work()
        if waitingTurns.isEmpty {
            isBusy = false
        } else {
            waitingTurns.removeFirst().resume()
        }
        return result
    }

    // MARK: - The account

    /// The record id of the account signed in now, if it may be used.
    func signedIn(through database: any HouseholdCloudDatabase) async -> String? {
        guard case .available(let recordName) = await database.account() else { return nil }
        return recordName
    }

    /// Whether the account signed in now is the one `mark` was made under.
    func isSignedIn(_ mark: String) async -> Bool {
        guard let recordName = await signedIn(through: database) else { return false }
        return HouseholdAccountMark.matches(mark, tag: accountTag(), account: recordName)
    }

    /// Asked right before every request that changes something, and before anything is written down as
    /// done: the app may have slept since the last request, and woken under another account.
    func mayChange(_ mark: String) async throws(HouseholdCloudError) {
        guard await isSignedIn(mark) else { throw .noAccount }
    }

    /// Whether the rest of this try stops after `error`: a pause iCloud asked for, an account that is not
    /// the one any more, or a guard that lets nothing more through. Anything else stops one step only.
    func stops(after error: HouseholdCloudError, at gate: HouseholdCloudGuard) -> Bool {
        switch error {
        case .pause(let seconds):
            gate.pause(for: seconds)
            return true
        case .noAccount, .restricted:
            return true
        case .unreachable, .storageFull, .zoneLost, .notFound, .positionExpired, .tooLarge, .changedOnServer, .refused:
            return !gate.mayAsk
        }
    }

    /// Every subscription there could be for these zones, the account's one on the shared database included.
    func removeSubscriptions(zones: Set<String>, through database: any HouseholdCloudDatabase) async throws(HouseholdCloudError) {
        var own: [String] = []
        // R2: bounded by the zones of one account.
        for zone in zones.sorted() {
            if HouseholdCloudLimits.isZoneName(zone, prefix: HouseholdCloudLimits.shelfPrefix) {
                own.append(HouseholdPush.ownSubscriptionID(forShelf: zone))
            } else if HouseholdCloudLimits.isZoneName(zone, prefix: HouseholdCloudLimits.drawerPrefix) {
                own.append(HouseholdPush.drawerSubscriptionID(forDrawer: zone))
            }
        }
        listeningTo = nil
        try await database.removeSubscriptions(shared: [HouseholdCloudLimits.sharedSubscription], own: own)
    }

    /// Removes this household's subscriptions; the one on the shared database only while no other
    /// household's shelf is in the account, since it is one for the account.
    func removeUnlessAnotherHousehold(shelves: Set<String>, drawer: String, mark: String) async throws(HouseholdCloudError) {
        let others = try await database.ownZoneNames().filter {
            HouseholdCloudLimits.isZoneName($0, prefix: HouseholdCloudLimits.shelfPrefix) && !shelves.contains($0)
        }
        try await mayChange(mark)
        guard others.isEmpty else {
            let own = shelves.sorted().map { HouseholdPush.ownSubscriptionID(forShelf: $0) } + [HouseholdPush.drawerSubscriptionID(forDrawer: drawer)]
            return try await database.removeSubscriptions(shared: [], own: own)
        }
        try await removeSubscriptions(zones: shelves.union([drawer]), through: database)
    }

    // MARK: - The goings written down

    /// Every going written down, newest first.
    func allGoings() -> [HouseholdGoingRecord] {
        guard var head = goings.loadGoing() else { return [] }
        let earlier = head.earlier.prefix(HouseholdGoingRecord.maxGoings - 1).map { record in
            var flat = record
            flat.earlier = []
            return flat
        }
        head.earlier = []
        return [head] + earlier
    }

    /// Writes them down, those that still owe something first, and no more than the bound.
    func keepGoings(_ records: [HouseholdGoingRecord]) {
        let ordered = records.filter(\.owesSomething) + records.filter { !$0.owesSomething }
        var kept = Array(ordered.prefix(HouseholdGoingRecord.maxGoings))
        guard !kept.isEmpty else {
            if !goings.saveGoing(nil) { FernletAuditLog.log("household.cloud.goingNotKept", context: [:]) }
            return
        }
        var head = kept.removeFirst()
        head.earlier = kept
        if !goings.saveGoing(head) { FernletAuditLog.log("household.cloud.goingNotKept", context: [:]) }
    }

    /// The going of one coming-in.
    func going(_ joining: Data) -> HouseholdGoingRecord? { allGoings().first { $0.joining == joining } }

    /// Writes one going down again, as it is now.
    func update(_ record: HouseholdGoingRecord) {
        let all = allGoings()
        guard all.contains(where: { $0.joining == record.joining }) else { return }
        keepGoings(all.map { $0.joining == record.joining ? record : $0 })
    }
}

// MARK: - Listening

extension HouseholdCloudAccountKeeper: HouseholdAccountKeeping {
    /// Saves what the account is to hear of, and takes it back if the person went meanwhile.
    public func listen(_ listening: HouseholdListening, isStillIn: @escaping @Sendable () async -> Bool) async {
        await exclusively {
            gate.begin()
            guard gate.isRunning, HouseholdCloudTransport.areWellFormed(listening.ownZones) else { return }
            // Written down at once, network or not: the next opening tries what is pending first.
            endGoings(of: listening)
            guard let recordName = await signedIn(through: database) else { return }
            if let said = HouseholdCloudWayIn.owner(in: listening.ownAccess), said != recordName { return }
            joiningSupersedesWipes(account: recordName)
            await supersedeGoings(for: listening, account: recordName)
            await saveSharedSubscription(listening)
            if listening.hasAnotherDevice { await listenToOwnZones(listening.ownZones) }
            guard await !isStillIn() else { return }
            do throws(HouseholdCloudError) {
                try await removeUnlessAnotherHousehold(shelves: Set([listening.ownZones.shelf] + listening.ownZones.movedShelves),
                                                       drawer: listening.ownZones.drawer,
                                                       mark: HouseholdAccountMark.mark(ofAccount: recordName))
            } catch {
                FernletAuditLog.log("household.cloud.subscriptionNotTakenBack", context: [:])
            }
        }
    }

    private func saveSharedSubscription(_ listening: HouseholdListening) async {
        do throws(HouseholdCloudError) {
            try await database.saveSubscriptions([HouseholdCloudSubscription(id: HouseholdCloudLimits.sharedSubscription, scope: .sharedDatabase)])
            wasRefused = false
            listeningTo = listening
        } catch {
            _ = stops(after: error, at: gate)
            // Only a refusal is one: a network that is not there says nothing about iCloud's answer.
            if case .refused = error { wasRefused = true }
            if case .restricted = error { wasRefused = true }
            FernletAuditLog.log("household.cloud.subscriptionNotSaved", context: [:])
        }
    }

    /// One's own zones are heard of one by one: the drawer may not be there yet, and that is no reason
    /// not to hear of the shelf.
    private func listenToOwnZones(_ zones: HouseholdOwnZoneNames) async {
        let shelf = zones.movedShelves.last ?? zones.shelf
        let wanted = [(HouseholdPush.ownSubscriptionID(forShelf: zones.shelf), zones.shelf),
                      (HouseholdPush.ownSubscriptionID(forShelf: shelf), shelf),
                      (HouseholdPush.drawerSubscriptionID(forDrawer: zones.drawer), zones.drawer)]
        var asked: Set<String> = []
        // R2: bounded by the three above.
        for (id, zone) in wanted where asked.insert(id).inserted {
            if zone == shelf, zone != zones.shelf, settings.wayIn != .byLink { continue }
            do throws(HouseholdCloudError) {
                try await database.saveSubscriptions([HouseholdCloudSubscription(id: id, scope: .ownZone(zone))])
            } catch {
                FernletAuditLog.log("household.cloud.ownSubscriptionNotSaved", context: [:])
                guard !stops(after: error, at: gate) else { return }
            }
        }
    }

    /// The person is in the household they went from: nothing of that going is owed any more, whichever
    /// coming-in it was. Decided without asking iCloud, so that it holds offline too.
    private func endGoings(of listening: HouseholdListening) {
        let owner = HouseholdCloudWayIn.owner(in: listening.ownAccess).map(HouseholdAccountMark.mark(ofAccount:))
        let all = allGoings()
        let kept = all.filter { record in
            !(record.owesSomething && record.shelves.contains(listening.ownZones.shelf) && (owner == nil || owner == record.account))
        }
        if kept.count != all.count { keepGoings(kept) }
    }

    /// Coming into another household ends what an earlier going owed the subscription: it is one for the
    /// account, and the new household's now. The old one's own-zone subscriptions and shares go, and its
    /// shelf is deleted 30 days on by this keeper, since no core will ask for it any more.
    private func supersedeGoings(for listening: HouseholdListening, account recordName: String) async {
        let tag = accountTag()
        let older = allGoings().filter { record in
            record.owesSomething && !record.shelves.contains(listening.ownZones.shelf)
                && HouseholdAccountMark.matches(record.account, tag: tag, account: recordName)
        }
        // R2: bounded by the goings kept.
        for var record in older {
            if !record.subscriptionsDone {
                let own = record.shelves.map { HouseholdPush.ownSubscriptionID(forShelf: $0) } + [HouseholdPush.drawerSubscriptionID(forDrawer: record.drawer)]
                do throws(HouseholdCloudError) {
                    try await mayChange(record.account)
                    try await database.removeSubscriptions(shared: [], own: own)
                    record.subscriptionsDone = true
                } catch {
                    guard !stops(after: error, at: gate) else { return }
                }
            }
            record.deletesItself = true
            update(record)
            guard await leaveShares(record.joining) else { return }
        }
    }
}

// MARK: - Going

extension HouseholdCloudAccountKeeper {
    /// The person is out on every device.
    public func personWentOut(_ going: HouseholdGoing, now: Date) async {
        await exclusively {
            gate.begin()
            guard HouseholdCloudTransport.areWellFormed(going.ownZones) else { return }
            if !allGoings().contains(where: { $0.joining == going.joining }) {
                // Written down before anything is asked of iCloud but whose account it is.
                guard await writeDown(going, now: now) else { return }
            }
            await finishGoings(now: now)
        }
    }

    /// Tries again whatever is written down and not done yet.
    public func finishWhatIsPending(now: Date) async {
        await exclusively {
            _ = await finishWipe(now: now)
            gate.begin()
            await finishGoings(now: now)
        }
    }

    private func writeDown(_ going: HouseholdGoing, now: Date) async -> Bool {
        let owner = HouseholdCloudWayIn.owner(in: going.ownAccess)
        let signedIn = owner == nil ? await signedIn(through: database) : nil
        guard let account = owner ?? signedIn else { return false }
        let mark = HouseholdAccountMark.mark(ofAccount: account)
        let shelves = [going.ownZones.shelf] + going.ownZones.movedShelves
        let readable = going.otherShelves.compactMap { HouseholdCloudWayIn($0) }
        var record = HouseholdGoingRecord(joining: going.joining, account: mark, shelves: shelves, drawer: going.ownZones.drawer,
                                          blocks: going.ownZones.blocks,
                                          owners: going.otherShelves.filter { HouseholdCloudWayIn($0) == nil }.compactMap { HouseholdCloudWayIn.owner(in: $0) },
                                          learnedAt: now)
        record.shares = readable.map(\.sharedZone)
        var others: [HouseholdGoingRecord] = []
        // R2: bounded by the goings kept.
        for var old in allGoings() {
            guard old.owesSomething, old.account == mark else {
                others.append(old)
                continue
            }
            if !Set(old.shelves).isDisjoint(with: shelves) {
                // An earlier going of the same household: what it still owes goes on with this one.
                if !old.sharesDone {
                    record.shares += old.shares
                    record.owners += old.owners
                }
                continue
            }
            // Another household's, which this device has come out of since: nobody else will ask for it.
            old.deletesItself = true
            others.append(old)
        }
        record.shares = Array(Set(record.shares)).sorted { ($0.owner ?? "", $0.name) < ($1.owner ?? "", $1.name) }
            .prefix(HouseholdCloudLimits.maxShelves).map(\.self)
        record.owners = Array(Set(record.owners)).sorted().prefix(HouseholdCloudLimits.maxShelves).map(\.self)
        keepGoings([record] + others)
        return true
    }

    /// Does what each going still owes, under its own account and never under another.
    func finishGoings(now: Date) async {
        // R2: bounded by the goings kept.
        for record in allGoings() where record.owesSomething {
            guard gate.mayAsk else { return }
            await finishGoing(record.joining, now: now)
        }
    }

    private func finishGoing(_ joining: Data, now: Date) async {
        guard let record = going(joining), record.owesSomething, await isSignedIn(record.account) else { return }
        guard await lookAtDates(joining, now: now), await dropIfBack(joining) else { return }
        guard await stopListening(joining), await leaveShares(joining) else { return }
        if going(joining)?.deletesItself == true { _ = await deleteZones(joining) }
    }

    /// Notes the newest of iCloud's own dates on the shelf, when this device learned of the going and
    /// once more at its next opening within a day, since the person's other device may still have been
    /// sending; and at the first look, when iCloud says each shelf was made. Returns whether this try
    /// goes on.
    private func lookAtDates(_ joining: Data, now: Date) async -> Bool {
        guard var record = going(joining), record.owesSomething else { return true }
        let since = now.timeIntervalSince(record.learnedAt)
        let isFirst = record.looks == 0 && since <= Self.secondLookWithin
        let isSecond = record.looks == 1 && (Self.secondLookAfter ... Self.secondLookWithin).contains(since)
        guard isFirst || isSecond else { return true }
        do throws(HouseholdCloudError) {
            let newest = try await newestDate(in: record.shelves)
            if isFirst { record.births = try await births(of: record.shelves) }
            try await mayChange(record.account)
            record.newest = [record.newest, newest].compactMap(\.self).max()
            record.looks += 1
            update(record)
            return true
        } catch {
            FernletAuditLog.log("household.cloud.datesNotRead", context: [:])
            return !stops(after: error, at: gate)
        }
    }

    /// Once the dates were looked at, a shelf that is in use again ends the going: the person is back,
    /// on this device or another, and nothing more is done for it. Asked again before anything still owed
    /// is tried. Returns whether this try goes on.
    private func dropIfBack(_ joining: Data) async -> Bool {
        guard let record = going(joining), record.owesSomething, record.looks > 0,
              !record.subscriptionsDone || !record.sharesDone || record.deletesItself else { return true }
        do throws(HouseholdCloudError) {
            guard try await isInUseAgain(record) else { return true }
            try await mayChange(record.account)
            drop(record)
            return true
        } catch {
            return !stops(after: error, at: gate)
        }
    }

    /// Nothing more is done for this going, and it keeps nothing of anybody's.
    func drop(_ record: HouseholdGoingRecord) {
        var over = record.stripped
        over.isDropped = true
        update(over)
        FernletAuditLog.log("household.cloud.shelfInUseAgain", context: [:])
    }

    /// Whether a shelf of this going is in use again: a record on it newer than the newest one as the
    /// person went, or a shelf made again since (its birth record is another).
    func isInUseAgain(_ record: HouseholdGoingRecord) async throws(HouseholdCloudError) -> Bool {
        if let newest = try await newestDate(in: record.shelves), newest > (record.newest ?? .distantPast) { return true }
        return try await births(of: record.shelves).contains { zone, born in record.births[zone] != born }
    }

    /// When iCloud says each of these zones that is there was made: `distantPast` for one with no birth
    /// record.
    func births(of zones: [String]) async throws(HouseholdCloudError) -> [String: Date] {
        var found: [String: Date] = [:]
        // R2: bounded by a person's shelves.
        for zone in zones.prefix(HouseholdCloudLimits.maxShelves) {
            do throws(HouseholdCloudError) {
                let marks = try await database.marks(of: [HouseholdCloudLimits.birthName], in: HouseholdCloudZone(name: zone))
                found[zone] = marks.first?.createdAt ?? .distantPast
            } catch .zoneLost {
                continue
            }
        }
        return found
    }

    /// The newest of iCloud's own dates on the records of these zones: the household's, not a share's,
    /// a birth record's or a throwaway one's. `nil` when there is none.
    func newestDate(in zones: [String]) async throws(HouseholdCloudError) -> Date? {
        var newest: Date?
        // R2: bounded by a person's shelves.
        for zone in zones.prefix(HouseholdCloudLimits.maxShelves) {
            var position: Data?
            // R2: bounded by the pages of one call.
            for _ in 0 ..< HouseholdCloudLimits.maxPages {
                let page: HouseholdCloudPage
                do throws(HouseholdCloudError) {
                    page = try await database.page(of: HouseholdCloudZone(name: zone), since: position, namesOnly: true)
                } catch .zoneLost {
                    break
                }
                for record in page.records where HouseholdCloudTransport.isRecordName(record.name) {
                    newest = max(newest ?? record.modifiedAt, record.modifiedAt)
                }
                position = page.position
                guard page.moreComing else { break }
            }
        }
        return newest
    }

    /// Returns whether this try goes on.
    private func stopListening(_ joining: Data) async -> Bool {
        guard var record = going(joining), record.owesSomething, !record.subscriptionsDone else { return true }
        do throws(HouseholdCloudError) {
            try await removeUnlessAnotherHousehold(shelves: Set(record.shelves), drawer: record.drawer, mark: record.account)
            try await mayChange(record.account)
            record.subscriptionsDone = true
            update(record)
            return true
        } catch {
            FernletAuditLog.log("household.cloud.stillListening", context: [:])
            return !stops(after: error, at: gate)
        }
    }

    /// Leaves this going's shelves of others, each by its zone; one that cannot be left keeps no other.
    /// Returns whether this try goes on.
    func leaveShares(_ joining: Data) async -> Bool {
        guard var record = going(joining), record.owesSomething, !record.sharesDone else { return true }
        do throws(HouseholdCloudError) {
            let present = try await database.sharedZones()
            var wanted = present.intersection(record.shares)
            if !record.owners.isEmpty { wanted.formUnion(try await sharesByOwner(record, present: present)) }
            var isAllLeft = true
            // R2: bounded by the shelves one person may read.
            for zone in wanted.sorted(by: { ($0.owner ?? "", $0.name) < ($1.owner ?? "", $1.name) }).prefix(HouseholdCloudLimits.maxShelves) {
                try await mayChange(record.account)
                do throws(HouseholdCloudError) {
                    try await database.leave(zone, shape: settings.shape)
                } catch {
                    guard !stops(after: error, at: gate) else { throw error }
                    isAllLeft = false
                }
            }
            try await mayChange(record.account)
            record.sharesDone = isAllLeft
            update(record)
            if !isAllLeft { FernletAuditLog.log("household.cloud.sharesNotLeft", context: [:]) }
            return true
        } catch {
            FernletAuditLog.log("household.cloud.sharesNotLeft", context: [:])
            return !stops(after: error, at: gate)
        }
    }

    /// The shelves of people whose ways in this build reads only the owner of: left only while the account
    /// holds no other household's shelf, which they could be in too.
    private func sharesByOwner(_ record: HouseholdGoingRecord, present: Set<HouseholdCloudZone>) async throws(HouseholdCloudError) -> Set<HouseholdCloudZone> {
        let isAlone = try await !database.ownZoneNames().contains {
            HouseholdCloudLimits.isZoneName($0, prefix: HouseholdCloudLimits.shelfPrefix) && !record.shelves.contains($0)
        }
        guard isAlone else { return [] }
        return present.filter {
            $0.owner.map(record.owners.contains) == true && HouseholdCloudLimits.isZoneName($0.name, prefix: HouseholdCloudLimits.shelfPrefix)
        }
    }
}

// MARK: - The shelf, 30 days on

extension HouseholdCloudAccountKeeper: HouseholdShelfDeleting {
    /// Deletes the shelf and the private zones beside it 30 days after this device learned of the going,
    /// unless iCloud's dates say a shelf is in use again: then this going never deletes it. A going whose
    /// dates were never read deletes nothing: the shelf stays, sealed, until Delete Everything.
    func deleteShelfAfterGoing(_ zone: String, ownZones: HouseholdOwnZoneNames, account: String) async -> Bool {
        await exclusively {
            gate.begin()
            guard let record = allGoings().first(where: { $0.owesSomething && $0.shelves.contains(zone) }),
                  HouseholdAccountMark.matches(record.account, tag: accountTag(), account: account) else { return false }
            return await deleteZones(record.joining)
        }
    }

    /// Deletes a going's zones when it is time. Returns whether all of them are gone.
    func deleteZones(_ joining: Data) async -> Bool {
        guard let record = going(joining), record.owesSomething, record.looks > 0,
              now().timeIntervalSince(record.learnedAt) >= Self.shelfKeptFor, await isSignedIn(record.account) else { return false }
        do throws(HouseholdCloudError) {
            let isInUse = try await isInUseAgain(record)
            try await mayChange(record.account)
            guard !isInUse else {
                drop(record)
                return false
            }
            var isAllGone = true
            // R2: bounded by a person's zones.
            for name in record.shelves + [record.drawer, record.blocks] {
                try await mayChange(record.account)
                do throws(HouseholdCloudError) {
                    try await database.deleteOwnZone(name)
                } catch {
                    guard !stops(after: error, at: gate) else { throw error }
                    isAllGone = false
                }
            }
            try await mayChange(record.account)
            guard isAllGone else { throw .unreachable }
            update(record.stripped)
            return true
        } catch {
            FernletAuditLog.log("household.cloud.shelfNotDeleted", context: [:])
            return false
        }
    }
}
