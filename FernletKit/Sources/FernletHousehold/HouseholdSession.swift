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
    /// Rows taken from shelves.
    public var rowsTaken = 0
    /// Records written to this person's shelf.
    public var recordsSaved = 0
    /// Rows handed back as stamped more than a day ahead, waiting for their time.
    public var rowsHeld = 0
    /// Records waiting for a key, for the roster to know their author, or for their time.
    public var recordsWaiting = 0
    /// Why the last save stopped early, if it did.
    public var saveFailure: HouseholdSaveFailure?
    /// Where the phone stands afterwards.
    public var status: HouseholdStatus = .active
}

/// One phone's household at work.
public actor HouseholdSession {
    /// The most times one refresh writes a batch.
    private static let maxSaveRounds = 8
    /// The most times one refresh goes round opening keys.
    private static let maxKeyRounds = 4

    /// The replica.
    public private(set) var replica: HouseholdReplica
    private let identity: any HouseholdDeviceIdentity
    private let transport: any HouseholdTransporting
    private let store: (any HouseholdStoring)?
    private let mayRun: @Sendable () -> Bool
    private var photoCache: [Data: Data] = [:]

    /// Makes a session. `mayRun` is asked before every refresh and every write.
    public init(replica: HouseholdReplica, identity: any HouseholdDeviceIdentity,
                transport: any HouseholdTransporting, store: (any HouseholdStoring)? = nil,
                mayRun: @escaping @Sendable () -> Bool = { true }) {
        self.replica = replica
        self.identity = identity
        self.transport = transport
        self.store = store
        self.mayRun = mayRun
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
        var ingest = replica.ingest(fetched, now: now)
        report.rowsTaken += ingest.rowsTaken
        report.rowsHeld = ingest.rowsHeld
        keep(ingest.photos)
        // R2: bounded by maxKeyRounds.
        for _ in 0 ..< Self.maxKeyRounds {
            guard await openWraps() > 0 else { break }
            ingest = replica.reopenWaiting(now: now)
            report.rowsTaken += ingest.rowsTaken
            keep(ingest.photos)
        }
        // Who may read this person's shelf is arranged after the reading, from the roster as it is
        // now, never from the one this phone held before it read: a phone that was shut for weeks
        // would take off people who joined since and put back people who went.
        // And only when this reading reached the person's own shelf and no shelf has more to come:
        // a reading that brought nothing leaves the roster as old as it was, and
        // a reading that came in parts may lack the very statement that put someone in.
        let readToTheEnd = fetched.own.state == .readable && !fetched.own.moreComing
            && fetched.others.allSatisfy { !$0.moreComing }
        if mayRun(), readToTheEnd, replica.arrangesReaders {
            await transport.arrange(replica.transportPlan(now: now))
        }
        let sending = replica.sendsOnlyOwnEdits(now: now) ? .editsOnly : sending
        if mayRun() { await write(now: now, sending: sending, report: &report) }
        persist()
        report.recordsWaiting = replica.waitingCount
        report.status = replica.status
        return report
    }

    /// Writes this person's shelf without reading first: what a driver uses to send edits a few
    /// seconds after the last one, or when Fernlet leaves the front. It writes only what the last
    /// reading left it able to write.
    public func send(now: Date, sending: HouseholdSending = .editsOnly) async -> HouseholdRefreshReport {
        var report = HouseholdRefreshReport()
        guard mayRun() else { return report }
        report.ran = true
        await write(now: now, sending: sending, report: &report)
        persist()
        report.recordsWaiting = replica.waitingCount
        report.status = replica.status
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
        guard replica.status == .active || replica.status == .leaving else { return }
        if replica.status == .active {
            await announceNewAccess(now: now)
            // Never held back with the echoes: the sooner a going is countersigned, the shorter the
            // time in which the phone that went can still answer it.
            await countersign(now: now)
            await signAgainWhatAFormerPhoneSigned(now: now)
            let editsNeedKey = replica.outbox(now: now, sending: .editsOnly).needsKey
            if sending == .everything || editsNeedKey { await makeKeyIfNeeded(now: now, forEdits: editsNeedKey) }
            // A key made for waiting edits is wrapped at once: its wraps go up with the edits.
            if sending == .everything || editsNeedKey { await writeMissingWraps(now: now) }
        }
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
            guard !records.isEmpty || !outbox.removals.isEmpty else { return }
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
        guard let access = replica.accessToAnnounce, let draft = try? replica.draftLink(access: access, now: now),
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

    /// Removes a row this person owns, for everyone.
    public func remove(_ kind: HouseholdKnownKind, item: HouseholdItemID, now: Date) async throws {
        guard mayRun() else { throw HouseholdEditError.notIn }
        let draft = try replica.draftRemoval(kind, item: item, now: now)
        try replica.commit(try await identity.sign(draft))
        persist()
    }

    /// Finishes adding a phone whose owner consented to `request`, and returns the signed statement
    /// to hand to them.
    public func completeAdd(_ request: HouseholdAddRequest, consent: Data) async throws -> HouseholdAuthoredRow {
        guard mayRun() else { throw HouseholdEditError.notIn }
        let row = try await identity.sign(try replica.draftAdd(request, consent: consent))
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
    public func leave(now: Date) async throws {
        guard mayRun() else { throw HouseholdEditError.notIn }
        var signed: [HouseholdAuthoredRow] = []
        for draft in try replica.draftLeave(now: now) {
            signed.append(try await identity.sign(draft))
        }
        try replica.commitLeave(signed, now: now)
        persist()
    }

    /// Takes only this device out; the person stays in on their other device.
    public func removeThisDevice(now: Date) async throws {
        guard mayRun() else { throw HouseholdEditError.notIn }
        let signed = try await identity.sign(try replica.draftRemoveThisDevice(now: now))
        try replica.commitLeave([signed], now: now)
        persist()
    }

    /// Says this person's shelf is now reached another way.
    public func announceLink(access: Data, now: Date) async throws {
        guard mayRun() else { throw HouseholdEditError.notIn }
        try replica.commit(try await identity.sign(try replica.draftLink(access: access, now: now)))
        persist()
    }

    // MARK: - Photos and the store

    private func keep(_ photos: [Data: Data]) {
        for (digest, photo) in photos {
            guard let store else {
                photoCache[digest] = photo
                continue
            }
            do { try store.savePhoto(photo, digest: digest) } catch { photoCache[digest] = photo }
        }
    }

    /// The photo with this digest, if this phone holds it.
    public func photo(digest: Data) -> Data? {
        photoCache[digest] ?? store?.photo(digest: digest)
    }

    private func persist() {
        guard let store else { return }
        let changes = replica.drainChanges()
        guard !changes.isEmpty else { return }
        do { try store.apply(changes) } catch { replica.markUnsaved(changes) }
    }
}

extension HouseholdReplica {
    /// Notes that a save to the store failed (a phone that locked mid-refresh), so the next one
    /// writes the same rows, holdings, small state and secrets again.
    mutating func markUnsaved(_ changes: HouseholdStoreChanges) {
        dirtyRows.formUnion(changes.rows.keys)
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
