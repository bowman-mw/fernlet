// HouseholdSession.swift
// FernletHousehold
//
// One phone's household at work: a replica, this phone's identity, a carrier and somewhere to write
// things down. A refresh reads every shelf, takes in what it finds, opens any key sealed to this
// phone, makes a key or wraps where the rules ask for one, and writes this person's shelf.
//
// Nothing here runs by itself: no timer, no subscription, no background task. Whoever owns a session
// decides when it refreshes, and `mayRun` lets them stop it cold (a decoy session, an age pause).

import CryptoKit
import FernletCrypto
import FernletDomainModel
import FernletFoundation
import Foundation

/// Where a session writes its replica and photos down.
public protocol HouseholdStoring: Sendable {
    /// The stored replica, or `nil` when there is none.
    func load() throws -> HouseholdPersistedState?
    /// Writes changes down.
    func apply(_ changes: HouseholdStoreChanges) throws
    /// The photo with this digest, if held.
    func photo(digest: Data) -> Data?
    /// Keeps a photo under its digest.
    func savePhoto(_ photo: Data, digest: Data) throws
}

/// What one refresh did.
public nonisolated struct HouseholdRefreshReport: Equatable, Sendable {
    /// `false` when the session was told not to run.
    public var ran = false
    /// Whether this refresh read the person's own shelf to its end, or the person never had one (no iCloud): what
    /// was done on this device may be weighed against the rows now. `false` offline.
    public var ownShelfWasRead = false
    /// Rows taken from shelves.
    public var rowsTaken = 0
    /// Records written to this person's shelf.
    public var recordsSaved = 0
    /// Rows handed back as stamped more than a day ahead, waiting for their time.
    public var rowsHeld = 0
    /// Every row that waits for being dated more than a day ahead after this refresh, and from how many
    /// shelves: the household page's date-and-time line shows while they come from two or more.
    public var heldAhead = HouseholdHeldAhead()
    /// Records waiting for a key, for the roster to know their author, or for their time.
    public var recordsWaiting = 0
    /// Why the last save stopped early, if it did.
    public var saveFailure: HouseholdSaveFailure?
    /// `true` when some shelf has more to come: whoever drives the session refreshes again at once.
    public var moreComing = false
    /// When the next thing this phone holds back (an echo) may go up. `nil` when nothing waits.
    public var nextEchoDue: Date?
    /// Whether this phone's roster shows its person out on every device: only then is anything done
    /// for the whole account.
    public var personIsOut = false
    /// Where the phone stands afterwards.
    public var status: HouseholdStatus = .active
    /// Whether this person's own way in names the iCloud account of someone else who is in: this device then
    /// stopped writing and sharing (``HouseholdSession/sharesAnotherMembersAccount``).
    public var sharesAnotherMembersAccount = false
}

/// What taking rows handed over in person did.
public nonisolated struct HouseholdInPersonReport: Equatable, Sendable {
    /// `false` when the session was told not to run: nothing was taken.
    public var ran = false
    /// Rows taken.
    public var rowsTaken = 0
    /// Whether the roster holds statements it did not hold before, this device's countersigning included.
    public var rosterGrew = false
    /// Keys that a wrap opened to.
    public var keysGained = 0
    /// Whether everything is written down. Only then may the other device be told that it was taken.
    public var isWritten = false
}

/// One phone's household at work.
public actor HouseholdSession {
    /// The most times one refresh writes a batch.
    private static let maxSaveRounds = 8
    /// The most times one refresh goes round opening keys.
    private static let maxKeyRounds = 4

    /// The replica.
    public internal(set) var replica: HouseholdReplica
    private let identity: any HouseholdDeviceIdentity
    private let transport: any HouseholdTransporting
    private let store: (any HouseholdStoring)?
    private let mayRun: @Sendable () -> Bool
    /// Why the household is stopped, when `mayRun` says no: asked only by leaving.
    private let stopReason: @Sendable () -> HouseholdStopReason?
    /// What this device is, for the row it writes about itself.
    private let deviceKind: HouseholdDeviceKind
    private var photoCache: [Data: Data] = [:]
    /// The numbers of the code runs this device has answered with a code 2, newest last.
    private var answeredRuns: [Data] = []
    /// The most run numbers remembered.
    static let maxAnsweredRuns = 64
    /// Whether two ways in name one iCloud account, when the owner can tell (the app:
    /// `HouseholdCloudWayIn.isSameAccount`). The core reads no way in itself.
    private let accountsMatch: (@Sendable (_ lhs: Data?, _ rhs: Data?) -> Bool)?
    /// Whether, at the last reading, this person's own way in named the iCloud account of someone else who
    /// is in. Two people who joined with no iCloud and later signed in to one account can each announce
    /// a way in before the other's reaches them; once either reading shows both, the device that sees it
    /// writes nothing more, shares its person's shelf with nobody new and announces nothing, until a
    /// reading shows the two apart again. Asked again at every reading; `false` without `accountsMatch`.
    public private(set) var sharesAnotherMembersAccount = false

    /// Makes a session. `mayRun` is asked before every refresh and every write. `stopReason` says why
    /// the household is stopped while `mayRun` says no, for the one thing a person may do then: leave
    /// (an age pause, another Apple Account). `deviceKind` is what this device says it is in its own row
    /// (an iPhone, an iPad), which it writes once, at its first whole reading of its person's shelf.
    /// `accountsMatch` says whether two ways in name one iCloud account: with it, this device never
    /// announces a way in to its person's shelf on the account of someone else who is in (a person who
    /// joined with no iCloud and later signed in to another member's account). Without it, nothing is
    /// compared.
    public init(replica: HouseholdReplica, identity: any HouseholdDeviceIdentity,
                transport: any HouseholdTransporting, store: (any HouseholdStoring)? = nil,
                deviceKind: HouseholdDeviceKind = .unknown,
                accountsMatch: (@Sendable (_ lhs: Data?, _ rhs: Data?) -> Bool)? = nil,
                mayRun: @escaping @Sendable () -> Bool = { true },
                stopReason: @escaping @Sendable () -> HouseholdStopReason? = { nil }) {
        self.replica = replica
        self.identity = identity
        self.transport = transport
        self.store = store
        self.deviceKind = deviceKind
        self.accountsMatch = accountsMatch
        self.mayRun = mayRun
        self.stopReason = stopReason
    }

    /// Makes a session that asks `gate` whether it may run, and why not.
    public init(replica: HouseholdReplica, identity: any HouseholdDeviceIdentity,
                transport: any HouseholdTransporting, store: (any HouseholdStoring)? = nil,
                deviceKind: HouseholdDeviceKind = .unknown,
                accountsMatch: (@Sendable (_ lhs: Data?, _ rhs: Data?) -> Bool)? = nil, gate: HouseholdRunGate) {
        self.init(replica: replica, identity: identity, transport: transport, store: store, deviceKind: deviceKind,
                  accountsMatch: accountsMatch, mayRun: { gate.mayRun }, stopReason: { gate.stopReason })
    }

    // MARK: - Refresh

    /// Reads every shelf, takes in what it finds, and writes this person's shelf. With `.editsOnly`
    /// the rows this phone would write in answer to what it read (echoes) wait for a later refresh:
    /// no wraps are made, and a key only if the person's own edits are waiting for one.
    public func refresh(now: Date, sending: HouseholdSending = .everything) async -> HouseholdRefreshReport {
        var report = HouseholdRefreshReport()
        guard mayRun() else { return report }
        report.ran = true
        let fetched = await transport.fetch(replica.transportPlan(now: now))
        // Stopped while reading: nothing of it is taken in or written down, and the carrier, which is
        // not told to settle, hands it over again.
        guard mayRun() else { return report }
        var ingest = replica.ingest(fetched, now: now)
        report.rowsTaken += ingest.rowsTaken
        report.rowsHeld = ingest.rowsHeld
        report.moreComing = fetched.own.moreComing || fetched.others.contains { $0.moreComing }
        var keptEveryPhoto = keep(ingest.photos)
        // R2: bounded by maxKeyRounds.
        for _ in 0 ..< Self.maxKeyRounds {
            guard await openWraps() > 0, mayRun() else { break }
            ingest = replica.reopenWaiting(now: now)
            report.rowsTaken += ingest.rowsTaken
            keptEveryPhoto = keep(ingest.photos) && keptEveryPhoto
        }
        // Who may read this person's shelf is arranged after the reading, from the roster as it is
        // now, never from the one this phone held before it read: a phone that was shut for weeks
        // would take off people who joined since and put back people who went.
        // And only when this reading reached the person's own shelf and no shelf has more to come:
        // a reading that brought nothing leaves the roster as old as it was, and
        // a reading that came in parts may lack the very statement that put someone in.
        noteSharedAccount(reading: fetched)
        report.sharesAnotherMembersAccount = sharesAnotherMembersAccount
        let readToTheEnd = fetched.own.state == .readable && !fetched.own.moreComing
            && fetched.others.allSatisfy { !$0.moreComing }
        report.ownShelfWasRead = readToTheEnd || replica.shelves[replica.me] == nil
        if readToTheEnd { await arrangeReaders(now: now) }
        if mayRun(), fetched.own.state == .readable, !fetched.own.moreComing { await writeOwnDeviceRow(now: now) }
        let sending = replica.sendsOnlyOwnEdits(now: now) ? .editsOnly : sending
        replica.noteEchoes(now: now)
        if mayRun(), !sharesAnotherMembersAccount { await write(now: now, sending: sending, report: &report) }
        // Again: what went up is no longer waited for, and the next time is the next one's.
        replica.noteEchoes(now: now)
        // The carrier's reading positions move only once what was read is written down here, photos too.
        if persist(), keptEveryPhoto, mayRun() { await transport.settle() }
        finish(&report, now: now)
        return report
    }

    /// Takes rows another device handed over in person, as signed: roster statements and key wraps, or only
    /// those `kinds` names, and nothing else whatever is handed over. Opens every wrap sealed to this device
    /// and what waited for its key, countersigns a going it learns of, as a refresh does, and writes it all
    /// down. Nothing goes to a shelf: the next refresh sends what there is to send.
    public func takeInPerson(_ rows: [Data], only kinds: Set<HouseholdKnownKind> = [.roster, .keyWrap],
                             now: Date) async -> HouseholdInPersonReport {
        var report = HouseholdInPersonReport()
        guard mayRun() else { return report }
        report.ran = true
        let statementsBefore = replica.roster.statements.count
        let allowed = rows.prefix(HouseholdBounds.maxRosterStatements).filter { bytes in
            // The signature is checked when the row is taken.
            guard let kind = try? HouseholdLastingRow.decode(bytes, verifying: false).header.kind.known else { return false }
            return kinds.contains(kind)
        }
        if !allowed.isEmpty { report.rowsTaken = replica.take(handedOver: Array(allowed), now: now) }
        // R2: bounded by maxKeyRounds.
        for _ in 0 ..< Self.maxKeyRounds {
            let gained = await openWraps()
            guard gained > 0, mayRun() else { break }
            report.keysGained += gained
            keep(replica.reopenWaiting(now: now).photos)
        }
        if mayRun(), replica.status == .active, !sharesAnotherMembersAccount { await countersign(now: now) }
        report.rosterGrew = replica.roster.statements.count > statementsBefore
        report.isWritten = persist()
        return report
    }

    /// Arranges who may read this person's shelf, after a reading that reached the end, from the roster as it
    /// is now. Not while this person's way in names another member's account.
    private func arrangeReaders(now: Date) async {
        guard mayRun(), replica.arrangesReaders, !sharesAnotherMembersAccount else { return }
        let plan = replica.transportPlan(now: now)
        if await transport.arrange(plan), Set(plan.barred.map(\.member)) == Set(replica.blocked.map(\.bytes)) {
            replica.readersAreOwed = false
        }
    }

    /// Compares this person's way in, as this reading's carrier gives it or else as the roster says it, with
    /// the ways in of everyone else who is in, the ones this reading brought among them (second 2c review,
    /// finding 3).
    private func noteSharedAccount(reading fetched: HouseholdFetchResult) {
        let own = fetched.ownAccess ?? replica.roster.view.access(for: replica.me)
        let shares = own.map(namesAnotherMembersAccount) ?? false
        if shares != sharesAnotherMembersAccount {
            FernletAuditLog.log("household.account.sharedWithAnotherMember", context: ["shares": shares ? "true" : "false"])
        }
        sharesAnotherMembersAccount = shares
    }

    /// The end of every report.
    private func finish(_ report: inout HouseholdRefreshReport, now: Date) {
        report.recordsWaiting = replica.waitingCount
        report.heldAhead = replica.heldAhead
        report.status = replica.status
        report.personIsOut = replica.personIsOut
        report.nextEchoDue = replica.nextEchoDue
    }

    /// Writes this person's shelf without reading first: what a driver uses to send edits a few
    /// seconds after the last one, or when Fernlet leaves the front. It writes only what the last
    /// reading left it able to write.
    public func send(now: Date, sending: HouseholdSending = .editsOnly) async -> HouseholdRefreshReport {
        var report = HouseholdRefreshReport()
        guard mayRun(), !sharesAnotherMembersAccount else { return report }
        report.ran = true
        await write(now: now, sending: sending, report: &report)
        persist()
        finish(&report, now: now)
        return report
    }

    /// Opens every wrap sealed to this phone. Returns how many keys it gained.
    private func openWraps() async -> Int {
        var gained = 0
        for wrap in replica.wrapsToOpen() {
            guard let secret = try? await identity.sharedSecret(withEphemeralPublicKey: wrap.ephemeral),
                  let key = try? wrap.open(sharedSecret: secret, recipient: identity.keys) else { continue }
            if replica.accept(key) { gained += 1 }
        }
        return gained
    }

    private func write(now: Date, sending: HouseholdSending, report: inout HouseholdRefreshReport) async {
        switch replica.status {
        case .suspended, .askingToLeave:
            // Nothing is written, but a new way to this shelf is signed all the same: when every share
            // ended at once, it is what meeting in person passes on to mend it.
            await announceNewAccess(now: now)
            return
        case .active, .leaving:
            break
        case .ownShelfGone, .left, .takenOut:
            return
        }
        // Somebody was blocked and is maybe still on the shelf: nothing new may reach them. Leaving is the
        // exception, since nothing but roster statements and wraps goes up then, and a device that has left
        // never arranges again.
        guard !replica.readersAreOwed || replica.status == .leaving else { return }
        if replica.status == .active {
            // Never held back with the echoes: the sooner a going is countersigned, the shorter the
            // time in which the phone that went can still answer it.
            await countersign(now: now)
            await signAgainWhatAFormerPhoneSigned(now: now)
            await dateAgainWhatIsAhead(now: now)
            await sayDecisionsAgain(now: now)
            let editsNeedKey = replica.outbox(now: now, sending: .editsOnly).needsKey
            let keysAreDue = sending == .everything || (sending == .dueEchoes && replica.echoIsDue(HouseholdReplica.keysEcho, now: now))
            if keysAreDue || editsNeedKey { await makeKeyIfNeeded(now: now, forEdits: editsNeedKey) }
            // A key made for waiting edits is wrapped at once: its wraps go up with the edits.
            if keysAreDue || editsNeedKey { await writeMissingWraps(now: now) }
            // After the key: a new way in is then sealed under a key no one who has gone holds.
            await announceNewAccess(now: now)
        }
        // Written down before anything goes up: a key that seals what a save carries, or a statement this
        // phone has signed, must not be lost with a process that is ended between the two.
        guard persist() else { return }
        // R2: bounded by maxSaveRounds.
        for _ in 0 ..< Self.maxSaveRounds {
            let outbox = replica.outbox(now: now, sending: sending)
            guard !outbox.isEmpty else { return }
            var records: [HouseholdSealedRecord] = []
            for item in outbox.items {
                var photoBytes: Data?
                if let digest = item.row.header.photoDigest { photoBytes = photo(digest: digest) }
                guard let record = try? replica.seal(item, photo: photoBytes) else {
                    replica.skip(item.name)
                    continue
                }
                records.append(record)
            }
            // Asked before every save: this phone may have been stopped while a key was made or a row
            // signed, or between two saves.
            guard !records.isEmpty || !outbox.removals.isEmpty, mayRun() else { return }
            let outcome = await transport.save(records, removing: outbox.removals)
            replica.apply(outcome, sent: outbox, now: now)
            report.recordsSaved += outcome.saved.count
            report.saveFailure = outcome.failure
            guard outcome.failure == nil, outcome.conflicts.isEmpty else { return }
        }
    }

    /// Signs a `link` statement when the carrier says this person's shelf is reached another way
    /// than the roster says (a shelf made again gets a new way in). It goes on this person's own
    /// shelf, where nobody can read it yet: it reaches the others in person, and each who has it
    /// repeats it on their own shelf.
    private func announceNewAccess(now: Date) async {
        guard let access = replica.accessToAnnounce, !namesAnotherMembersAccount(access),
              let draft = try? replica.draftLink(access: access, now: now),
              let row = try? await identity.sign(draft) else { return }
        do { try replica.commit(row) } catch { return }
    }

    /// Whether `access` names the iCloud account of someone else who is in: one account let in twice. A
    /// person who joined with no account mark and no way in (no iCloud then) was compared with nobody, so
    /// the way in this device would announce later is compared here, before anyone is pointed at it.
    private func namesAnotherMembersAccount(_ access: Data) -> Bool {
        guard let accountsMatch else { return false }
        let view = replica.roster.view
        // R2: bounded by the members in (eight).
        for other in view.currentMembers.prefix(HouseholdBounds.maxMembers) where other != replica.me {
            if accountsMatch(view.access(for: other), access) { return true }
        }
        return false
    }

    /// Writes this device's own row (what it is) at its first whole reading of its person's shelf. It is
    /// the sign that the device has opened the shelf, so only the device itself writes it, and once: a
    /// device that holds its row puts the same one back after Share again (the outbox), never a new one.
    private func writeOwnDeviceRow(now: Date) async {
        guard !replica.ownShelfIsStale, !replica.hasOwnDeviceRow,
              let draft = try? replica.draftDeviceRow(kind: deviceKind, now: now),
              let row = try? await identity.sign(draft) else { return }
        do { try replica.commit(row) } catch { return }
    }

    /// Countersigns other people's goings, so a phone that went cannot later rewrite what it left
    /// (the roster's rules 2 and 3).
    private func countersign(now: Date) async {
        for draft in replica.draftCountersigns(now: now) {
            guard let row = try? await identity.sign(draft) else { continue }
            do { try replica.commit(row) } catch { continue }
        }
    }

    /// Dates now what this phone wrote while its clock was far ahead, once the clock is right again.
    private func dateAgainWhatIsAhead(now: Date) async {
        for draft in replica.redateWhatIsAhead(now: now) {
            guard let row = try? await identity.sign(draft) else { continue }
            do { try replica.commit(row) } catch { continue }
        }
    }

    /// Signs again, with this phone, the person's own rows that a former phone of theirs signed and
    /// their own shelf holds. They go up as the person's edits.
    private func signAgainWhatAFormerPhoneSigned(now: Date) async {
        for draft in replica.draftResigns(now: now) {
            guard let row = try? await identity.sign(draft) else { continue }
            do { try replica.commit(row) } catch { continue }
        }
    }

    /// Makes a key when no held key may seal new rows (plan section 4: "makes one itself if none has
    /// reached it").
    private func makeKeyIfNeeded(now: Date, forEdits: Bool) async {
        guard replica.writeKey == nil, replica.roster.view.isCurrent(device: identity.keys.signing, of: replica.me) else { return }
        let draft = replica.draftKey(now: now)
        let purpose = FernletCryptoPurpose.Signature.householdKeyCertificateV1
        guard let signature = try? await identity.sign(draft.transcript, purpose: purpose),
              let key = try? draft.signed(with: signature) else { return }
        replica.accept(key)
        if forEdits { replica.noteKeyMadeForEdits(key.certificate.id) }
    }

    private func writeMissingWraps(now: Date) async {
        guard let drafts = try? replica.draftMissingWraps(now: now) else { return }
        for draft in drafts {
            guard let row = try? await identity.sign(draft) else { continue }
            do { try replica.commit(row) } catch { continue }
        }
    }

    // MARK: - Edits

    /// Whether an edit would be taken now: nothing stops the household here, and this device is in.
    var mayEditNow: Bool { mayRun() && replica.mayEdit }

    /// Runs an edit that needs no signature (a joint row, a switch) and writes it down.
    public func edit<T: Sendable>(_ body: @Sendable (inout HouseholdReplica) throws -> T) throws -> T {
        guard mayRun() else { throw HouseholdEditError.notIn }
        let result = try body(&replica)
        persist()
        return result
    }

    /// Writes a row this person owns, with its photo when it has one.
    public func put(_ kind: HouseholdKnownKind, item: HouseholdItemID, body: Data, photo: Data? = nil,
                    now: Date) async throws {
        guard mayRun() else { throw HouseholdEditError.notIn }
        let draft = try replica.draftAuthored(kind, item: item, body: body, photo: photo, now: now)
        if let photo, let digest = draft.header.photoDigest { keep([digest: photo]) }
        try replica.commit(try await identity.sign(draft))
        persist()
    }

    /// Removes a row this person owns, for everyone. `decidedAt` is when they did it, where that is not now.
    public func remove(_ kind: HouseholdKnownKind, item: HouseholdItemID, now: Date, decidedAt: Date? = nil) async throws {
        guard mayRun() else { throw HouseholdEditError.notIn }
        let draft = try replica.draftRemoval(kind, item: item, now: now, decidedAt: decidedAt)
        try replica.commit(try await identity.sign(draft))
        persist()
    }

    /// Finishes adding a phone whose owner consented to `request`, and returns the signed statement
    /// to hand to them.
    public func completeAdd(_ request: HouseholdAddRequest, consent: Data) async throws -> HouseholdAuthoredRow {
        guard mayRun() else { throw HouseholdEditError.notIn }
        let row = try await identity.sign(try replica.draftAdd(request, consent: consent))
        // Asked again after signing, with nothing awaited before the statement is kept: another add may have
        // been kept while this phone signed (two consents at once), and only one may take the last seat.
        try replica.checkSeats(member: request.member, keys: request.keys, in: replica.roster.view)
        try replica.commit(row)
        persist()
        return row
    }

    /// Takes a person out. Any member may; it does what leaving does.
    public func takeOut(_ member: HouseholdMemberID, now: Date) async throws {
        guard mayRun() else { throw HouseholdEditError.notIn }
        for draft in try replica.draftTakeOut(member, now: now) {
            try replica.commit(try await identity.sign(draft))
        }
        persist()
    }

    /// Takes one phone out and leaves its owner in on their others.
    public func takeOut(phone signingKey: Data, now: Date) async throws {
        guard mayRun() else { throw HouseholdEditError.notIn }
        for draft in try replica.draftTakeOut(phone: signingKey, now: now) {
            try replica.commit(try await identity.sign(draft))
        }
        persist()
    }

    /// Leaves. The statement is written to this person's shelf by the next refresh; nobody is told.
    ///
    /// Also while the household is stopped, for two reasons only (plan section 18; spec section 15):
    /// an age pause ("Leave stays available"), and another Apple Account signed in while no other
    /// device of the person is in (with one in, leaving would end that one too, so it is refused with
    /// ``HouseholdEditError/notAllowed``). The leaving is then signed and written down on this device,
    /// and nothing goes anywhere: the next refresh, once the household may run again under the
    /// person's own account, writes it to their shelf, and until then it can pass in person. In a
    /// decoy, during a wipe, and before the household was ever let run, it is refused and nothing is
    /// signed.
    ///
    /// The gate may not know of another account: the carrier is what finds one. So the caller says
    /// what the carrier last said (`carrierSaysAnotherAccount`: the app passes whether its health is
    /// waiting for another account), and while it says so a person with another device in is refused
    /// here too, whether or not the gate is open.
    public func leave(now: Date, carrierSaysAnotherAccount: Bool = false) async throws {
        _ = try leavingIsStopped(carrierSaysAnotherAccount: carrierSaysAnotherAccount)
        var signed: [HouseholdAuthoredRow] = []
        for draft in try replica.draftLeave(now: now) {
            signed.append(try await identity.sign(draft))
        }
        // Asked again: a decoy or a wipe may have begun while the phone signed, and then nothing is kept.
        let whileStopped = try leavingIsStopped(carrierSaysAnotherAccount: carrierSaysAnotherAccount)
        try replica.commitLeave(signed, now: now)
        persist(evenWhileStopped: whileStopped)
    }

    /// Whether a leaving goes through the door for a stopped household: `false` while the household
    /// runs, `true` while it is stopped for an age pause or another Apple Account (with no other device
    /// of the person in). Throws for every other stop, and, under another account by the gate or by
    /// the carrier, while another device of the person is in.
    private func leavingIsStopped(carrierSaysAnotherAccount: Bool = false) throws(HouseholdEditError) -> Bool {
        if mayRun() {
            if carrierSaysAnotherAccount { try refuseLeavingAnotherDevice() }
            return false
        }
        switch stopReason() {
        case .agePause:
            return true
        case .anotherAccount:
            try refuseLeavingAnotherDevice()
            return true
        case .decoy, .wipe, nil:
            throw .notIn
        }
    }

    /// Under another account, leaving would end the person's other device too, which stays in under
    /// their own: refused while one is in.
    private func refuseLeavingAnotherDevice() throws(HouseholdEditError) {
        guard replica.roster.openMemberships(of: replica.me).count <= 1 else { throw .notAllowed }
    }

    /// Takes only this device out; the person stays in on their other device.
    public func removeThisDevice(now: Date) async throws {
        guard mayRun() else { throw HouseholdEditError.notIn }
        let signed = try await identity.sign(try replica.draftRemoveThisDevice(now: now))
        try replica.commitLeave([signed], now: now)
        persist()
    }

    /// Says this person's shelf is now reached another way. Refused as ``HouseholdEditError/notAllowed``
    /// when the way in names the iCloud account of someone else who is in (with `accountsMatch`).
    public func announceLink(access: Data, now: Date) async throws {
        guard mayRun() else { throw HouseholdEditError.notIn }
        guard !namesAnotherMembersAccount(access) else { throw HouseholdEditError.notAllowed }
        try replica.commit(try await identity.sign(try replica.draftLink(access: access, now: now)))
        persist()
    }

    // MARK: - For the code steps and a replacing add (`HouseholdDeviceCodeHost.swift`, `HouseholdReplacingAdd.swift`)

    /// Whether the session may run now.
    var mayRunNow: Bool { mayRun() }

    /// This device's identity.
    var codeIdentity: any HouseholdDeviceIdentity { identity }

    /// Writes down what changed.
    func keepWhatChanged() {
        persist()
    }

    /// Notes that this device answers the run with `number` (code 2). Returns `false` when it has
    /// answered that run already: each run is answered once. Kept in memory, newest last, at most
    /// ``maxAnsweredRuns``; a run lives five minutes.
    func noteAnsweredRun(_ number: Data) -> Bool {
        guard !answeredRuns.contains(number) else { return false }
        answeredRuns.append(number)
        if answeredRuns.count > Self.maxAnsweredRuns { answeredRuns.removeFirst() }
        return true
    }

    /// Takes back the note of the run with `number`: no code 2 was made for it after all.
    func forgetAnsweredRun(_ number: Data) {
        answeredRuns.removeAll { $0 == number }
    }

    // MARK: - Photos and the store

    /// Keeps photos that came with rows. Returns whether each is written down: one that is only held in
    /// memory is lost with the process, so the carrier is then not told to move on.
    @discardableResult
    private func keep(_ photos: [Data: Data]) -> Bool {
        guard mayRun() else { return photos.isEmpty }
        var keptAll = true
        for (digest, photo) in photos {
            guard let store else {
                photoCache[digest] = photo
                continue
            }
            do {
                try store.savePhoto(photo, digest: digest)
            } catch {
                photoCache[digest] = photo
                keptAll = false
            }
        }
        return keptAll
    }

    /// Keeps one photo under its digest, for a put made in another file.
    func keepPhoto(_ photo: Data, digest: Data) {
        keep([digest: photo])
    }

    /// The photo with this digest, if this phone holds it.
    public func photo(digest: Data) -> Data? {
        photoCache[digest] ?? store?.photo(digest: digest)
    }

    /// Writes down what changed. Returns whether nothing is left unwritten.
    @discardableResult
    private func persist(evenWhileStopped: Bool = false) -> Bool {
        // A household that was stopped meanwhile (a decoy, a wipe) writes nothing down: after a wipe it
        // would make the store again. What changed stays marked and goes with the next one that may.
        // A leaving signed while the household is paused by age or under another account is the one
        // thing written down while stopped, and only while it is still stopped for that.
        let mayKeep = evenWhileStopped && ((try? leavingIsStopped()) ?? false)
        guard mayRun() || mayKeep else { return false }
        guard let store else { return true }
        let changes = replica.drainChanges()
        guard !changes.isEmpty else { return true }
        do {
            try store.apply(changes)
            return true
        } catch {
            replica.markUnsaved(changes)
            return false
        }
    }
}

extension HouseholdReplica {
    /// Notes that a save to the store failed (a phone that locked mid-refresh), so the next one
    /// writes the same rows, holdings, small state and secrets again.
    mutating func markUnsaved(_ changes: HouseholdStoreChanges) {
        // Rows handed over ahead of their time are written again from `handedAhead`, the next time.
        for name in changes.rows.keys where name.hasPrefix(HouseholdReplica.aheadPrefix) {
            if changes.rows[name] ?? nil == nil { aheadSaved.insert(name) } else { aheadSaved.remove(name) }
        }
        // So are the last live rows, from `lastLive`.
        for name in changes.rows.keys where name.hasPrefix(HouseholdReplica.lastLivePrefix) {
            let shared = String(name.dropFirst(HouseholdReplica.lastLivePrefix.count))
            lastLiveSaved[shared] = changes.rows[name] ?? nil == nil ? Data() : nil
        }
        dirtyRows.formUnion(changes.rows.keys.filter {
            !$0.hasPrefix(HouseholdReplica.aheadPrefix) && !$0.hasPrefix(HouseholdReplica.lastLivePrefix)
        })
        dirtyHoldings.formUnion(changes.holdings.keys)
        if changes.secrets != nil { savedSecrets = nil }
        isDirty = true
    }
}

extension HouseholdDeviceIdentity {
    /// Signs a founding draft and returns the founder's replica.
    public func found(_ draft: HouseholdFoundingDraft) async throws -> HouseholdReplica {
        let statement = try await sign(draft.statement)
        let purpose = FernletCryptoPurpose.Signature.householdKeyCertificateV1
        let key = try draft.key.signed(with: try await sign(draft.key.transcript, purpose: purpose))
        return try draft.replica(statement: statement, key: key)
    }

    /// Signs a newcomer's consent to an `added` statement.
    public func consent(to request: HouseholdAddRequest) async throws -> Data {
        guard request.keys == keys else { throw HouseholdCryptoError.invalidKey }
        return try await sign(request.consentTranscript, purpose: FernletCryptoPurpose.Signature.householdRosterV1)
    }
}
