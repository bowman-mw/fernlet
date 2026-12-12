import CryptoKit
import FernletCrypto
import FernletDomainModel
import Foundation
@testable import FernletHousehold

/// One simulated phone: an identity, a session over the fake cloud, and the member it belongs to.
struct SimPhone: Sendable {
    let label: String
    let member: HouseholdMemberID
    let identity: TestHouseholdIdentity
    let session: HouseholdSession

    var replica: HouseholdReplica { get async { await session.replica } }
}

/// What a newcomer is handed in person.
enum SimHandover: Sendable {
    /// Everything the host holds: the roster, the keys and every row.
    case everything
    /// The roster and the keys only, so every other row has to come from a shelf.
    case rosterOnly
}

/// A household of simulated phones over one fake cloud, with a clock the test owns.
actor SimHouse {
    let cloud = HouseholdFakeCloud()
    private(set) var phones: [String: SimPhone] = [:]
    private(set) var now = Date(timeIntervalSince1970: 1_800_000_000)
    /// How far each phone's own clock is from the house's, in seconds.
    private var clockOffsets: [String: TimeInterval] = [:]
    /// What each device says it is in its own row, for those set before the device is made.
    private var deviceKinds: [String: HouseholdDeviceKind] = [:]

    /// Sets what a device will say it is (an iPhone, an iPad), before it founds or joins.
    func setKind(_ label: String, _ kind: HouseholdDeviceKind) { deviceKinds[label] = kind }

    func advance(_ seconds: TimeInterval) { now += seconds }
    func advance(days: Double) { now += days * 86_400 }

    /// Sets a phone's clock wrong by this many seconds (negative is behind).
    func setClockOffset(_ label: String, seconds: TimeInterval) { clockOffsets[label] = seconds }

    /// The time a phone believes it is.
    func now(for label: String) -> Date { now + (clockOffsets[label] ?? 0) }

    func phone(_ label: String) -> SimPhone {
        guard let phone = phones[label] else { preconditionFailure("no phone \(label)") }
        return phone
    }

    /// Founds a household on a new phone.
    @discardableResult
    func found(_ label: String) async throws -> SimPhone {
        let identity = TestHouseholdIdentity()
        let draft = try HouseholdFoundingDraft(keys: identity.keys, access: Data(label.utf8), now: now(for: label))
        let replica = try await identity.found(draft)
        return register(label, member: draft.member, identity: identity, replica: replica)
    }

    /// Adds a new phone in person, hosted by `host`: the hand-over, the newcomer's consent, the
    /// signed statement handed back. A new person's id is the digest of the phone they join with.
    /// `as` gives the member id of someone coming back (any host) or bringing a further phone (the
    /// host must be one of that person's own phones).
    @discardableResult
    func join(_ label: String, host hostLabel: String, as existing: HouseholdMemberID? = nil,
              handingOver: SimHandover = .everything, identity given: TestHouseholdIdentity? = nil,
              relyingOn endings: [HouseholdItemID]? = nil) async throws -> SimPhone {
        let host = phone(hostLabel)
        let identity = given ?? TestHouseholdIdentity()
        let member = existing ?? HouseholdMemberID(firstPhone: identity.keys.signing)
        var handover = await host.session.replica.handover()
        if handingOver == .rosterOnly {
            let rosterRows = handover.rows.filter { bytes in
                (try? HouseholdLastingRow.decode(bytes))?.header.kind.known == .roster
            }
            handover = HouseholdHandover(household: handover.household, nameKey: handover.nameKey,
                                         ring: handover.ring, rows: rosterRows)
        }
        var replica = try HouseholdReplica(joining: handover, me: member, device: identity.keys, now: now(for: label))
        let at = now(for: hostLabel)
        // A person's own further device goes in with the way to their shelf they have now.
        let access = member == host.member ? nil : Data(label.utf8)
        var request = try await host.session.edit { replica in
            try replica.makeAddRequest(member: member, keys: identity.keys, access: access, now: at)
        }
        if let endings {
            // The host names these endings of the person's earlier phones instead of the ones
            // `makeAddRequest` happened to pick. Any ending that counts may be named.
            request = HouseholdAddRequest(household: request.household, host: request.host, member: request.member,
                                          keys: request.keys, access: request.access, stamp: request.stamp, after: endings)
        }
        let consent = try await identity.consent(to: request)
        let statement = try await host.session.completeAdd(request, consent: consent)
        replica.take(handedOver: [statement.bytes], now: now(for: label))
        return register(label, member: member, identity: identity, replica: replica)
    }

    /// Puts a device to work over the fake cloud: its session, under its label.
    func register(_ label: String, member: HouseholdMemberID, identity: TestHouseholdIdentity,
                  replica: HouseholdReplica) -> SimPhone {
        let transport = HouseholdFakeTransport(cloud: cloud, member: member.bytes, client: label)
        let session = HouseholdSession(replica: replica, identity: identity, transport: transport,
                                       deviceKind: deviceKinds[label] ?? .unknown)
        let phone = SimPhone(label: label, member: member, identity: identity, session: session)
        phones[label] = phone
        return phone
    }

    /// Refreshes the named phones in the given order, `rounds` times. Returns how many records were
    /// written to shelves in the last round.
    @discardableResult
    func refresh(_ labels: [String], rounds: Int = 1, sending: HouseholdSending = .everything) async -> Int {
        var savedInLastRound = 0
        for _ in 0 ..< rounds {
            savedInLastRound = 0
            for label in labels {
                let report = await phone(label).session.refresh(now: now(for: label), sending: sending)
                savedInLastRound += report.recordsSaved
            }
        }
        return savedInLastRound
    }

    /// Refreshes every phone, in label order, `rounds` times.
    func refreshAll(rounds: Int = 3) async {
        await refresh(phones.keys.sorted(), rounds: rounds)
    }

    /// What a phone shows: for each known kind, the bytes of every visible row by record name. Of
    /// roster statements, only those that count: one that does not count says nothing to anybody,
    /// and which phones happen to hold it depends on which shelves they read.
    func shown(_ label: String) async -> [String: Data] {
        let replica = await phone(label).session.replica
        let counting = replica.roster.view.validStatements
        var out: [String: Data] = [:]
        for kind in HouseholdKnownKind.allCases where kind != .keyWrap && kind != .device {
            for visible in replica.visibleRows(of: kind) {
                if kind == .roster, !counting.contains(visible.row.header.item) { continue }
                out[visible.name] = visible.row.bytes
            }
        }
        return out
    }

    /// The members a phone believes are in, as hex.
    func members(_ label: String) async -> [String] {
        await phone(label).session.replica.roster.view.currentMembers.map(\.hex)
    }

    // MARK: - Short forms the scenarios use

    /// Founds a household on the first label and adds the rest in person, hosted by the first, then
    /// lets everything settle.
    func foundHousehold(_ labels: [String], rounds: Int = 3) async throws {
        guard let first = labels.first else { return }
        try await found(first)
        await refresh([first])
        for label in labels.dropFirst() {
            try await join(label, host: first)
        }
        await refresh(labels, rounds: rounds)
    }

    /// Writes a row the phone's person owns, with the text as its body.
    func put(_ label: String, _ kind: HouseholdKnownKind, _ item: HouseholdItemID, _ text: String,
             photo: Data? = nil) async throws {
        try await phone(label).session.put(kind, item: item, body: Data(text.utf8), photo: photo, now: now(for: label))
    }

    /// Removes a row the phone's person owns, for everyone.
    func remove(_ label: String, _ kind: HouseholdKnownKind, _ item: HouseholdItemID) async throws {
        try await phone(label).session.remove(kind, item: item, now: now(for: label))
    }

    /// Writes a row everybody may write, with the text as its body.
    func putJoint(_ label: String, _ kind: HouseholdKnownKind, _ item: HouseholdItemID, _ text: String) async throws {
        let at = now(for: label)
        try await phone(label).session.edit { try $0.putJoint(kind, item: item, body: Data(text.utf8), now: at) }
    }

    /// Removes a row everybody may write.
    func removeJoint(_ label: String, _ kind: HouseholdKnownKind, _ item: HouseholdItemID) async throws {
        let at = now(for: label)
        try await phone(label).session.edit { try $0.removeJoint(kind, item: item, now: at) }
    }

    /// Clears the given items of a list on one phone. Returns how many it cleared.
    @discardableResult
    func clear(_ label: String, _ kind: HouseholdKnownKind, _ items: [HouseholdItemID]) async throws -> Int {
        try await phone(label).session.edit { try $0.clear(kind, items: items) }
    }

    /// Sets a day flag on one phone.
    func setDayFlag(_ label: String, _ item: HouseholdItemID, day: UInt32, flag: Bool) async throws {
        try await phone(label).session.edit { try $0.setDayFlag(.walkLine, item: item, day: day, flag: flag) }
    }

    /// The phone's person leaves, and the phone writes the statement to its shelf.
    func leave(_ label: String) async throws {
        try await phone(label).session.leave(now: now(for: label))
        await refresh([label])
    }

    /// The bodies a phone shows for one kind, as text, sorted.
    func texts(_ label: String, _ kind: HouseholdKnownKind) async -> [String] {
        await phone(label).session.replica.visibleRows(of: kind)
            .map { String(decoding: $0.row.body, as: UTF8.self) }.sorted()
    }

    /// The text a phone shows for one item, or `nil` when it shows none. `author` is `nil` for a
    /// row everybody may write.
    func text(_ label: String, _ kind: HouseholdKnownKind, _ item: HouseholdItemID,
              by author: HouseholdMemberID? = nil) async -> String? {
        let replica = await phone(label).session.replica
        let name = replica.namer.name(kind: HouseholdRowKind(kind), author: author, item: item)
        return replica.visibleRows(of: kind).first { $0.name == name }
            .map { String(decoding: $0.row.body, as: UTF8.self) }
    }

    /// The record name of (kind, author, item) in this household.
    func name(_ kind: HouseholdKnownKind, _ item: HouseholdItemID, by author: HouseholdMemberID? = nil,
              asSeenBy label: String) async -> String {
        await phone(label).session.replica.namer.name(kind: HouseholdRowKind(kind), author: author, item: item)
    }

    /// A fresh item id whose record (for this kind and author) has `keeper` as the member every phone
    /// picks to keep it, or has anyone but `notKeeper`. The roster must not change afterwards.
    func item(_ kind: HouseholdKnownKind, by author: HouseholdMemberID? = nil, keptBy keeper: HouseholdMemberID? = nil,
              notKeptBy notKeeper: HouseholdMemberID? = nil, asSeenBy label: String) async -> HouseholdItemID {
        let replica = await phone(label).session.replica
        var candidate = HouseholdItemID.random()
        for _ in 0 ..< 512 {
            let picked = replica.keeper(of: replica.namer.name(kind: HouseholdRowKind(kind), author: author, item: candidate))
            if let keeper, picked == keeper { return candidate }
            if keeper == nil, picked != notKeeper { return candidate }
            candidate = HouseholdItemID.random()
        }
        return candidate
    }

    /// An identity for a new person, chosen so that once they are in they are the keeper every phone
    /// picks for `keeping`, and for none of `notKeeping`. A person's id is a digest of their first
    /// phone, so the pick is known before they join.
    func newcomerIdentity(asSeenBy label: String, keeping: String? = nil, notKeeping: [String] = []) async -> TestHouseholdIdentity {
        let current = await phone(label).session.replica.roster.view.currentMembers
        let purpose = FernletCryptoPurpose.Hash.householdKeeperV1
        var identity = TestHouseholdIdentity()
        for _ in 0 ..< 4_000 {
            let member = HouseholdMemberID(firstPhone: identity.keys.signing)
            func isKeeper(of name: String) -> Bool {
                let mine = HouseholdDigest.full(purpose, [Data(name.utf8), member.bytes])
                return current.allSatisfy { mine.lexicographicallyPrecedes(HouseholdDigest.full(purpose, [Data(name.utf8), $0.bytes])) }
            }
            let keepsWanted = keeping.map(isKeeper(of:)) ?? true
            if keepsWanted, !notKeeping.contains(where: isKeeper(of:)) { return identity }
            identity = TestHouseholdIdentity()
        }
        return identity
    }

    /// Takes one phone of a person out, signed by another phone that is in, and leaves the person's
    /// other phones alone. The core has no call for this yet, so the statement is built by hand.
    func takeOutDevice(_ label: String, signedBy signerLabel: String) async throws {
        let signer = phone(signerLabel)
        let target = phone(label).identity.keys.signing
        let replica = await signer.session.replica
        guard let membership = replica.roster.view.memberships.first(where: { $0.keys.signing == target && $0.endedAt == nil }) else {
            throw HouseholdEditError.notFound
        }
        let honored = replica.roster.honoredStatements(signedBy: target)
        let body = HouseholdStatementBody.ending(takenOut: true, target: membership.addID, honored: honored)
        let at = now(for: signerLabel)
        let stamp = try await signer.session.edit { $0.clock.tick(now: at) }
        let draft = try HouseholdStatement.draft(body: body, household: replica.household, author: signer.member,
                                                 device: signer.identity.keys.signing, stamp: stamp)
        let row = try await signer.identity.sign(draft)
        try await signer.session.edit { try $0.commit(row) }
    }

    /// Whether the named phones all show the same rows and believe the same people are in.
    func agree(_ labels: [String]) async -> Bool {
        guard let first = labels.first else { return true }
        let want = await shown(first)
        let people = await members(first)
        for label in labels.dropFirst() {
            if await shown(label) != want { return false }
            if await members(label) != people { return false }
        }
        return true
    }

    /// What a phone would write to its shelf if it refreshed now, having read nothing new.
    func outbox(_ label: String, sending: HouseholdSending = .everything) async -> HouseholdOutbox {
        let at = now(for: label)
        let outbox = try? await phone(label).session.edit { $0.outbox(now: at, sending: sending) }
        return outbox ?? HouseholdOutbox()
    }

    /// The rows a shelf holds, opened with the reader's keys. Records the reader cannot open are left out.
    func rows(onShelfOf owner: HouseholdMemberID, reader label: String) async -> [String: HouseholdLastingRow] {
        var out: [String: HouseholdLastingRow] = [:]
        for name in await cloud.recordNames(on: owner.bytes) {
            guard let bytes = await openRecord(named: name, on: owner, reader: label),
                  let row = try? HouseholdLastingRow.decode(bytes) else { continue }
            out[name] = row
        }
        return out
    }

    /// How many times any shelf has been written to.
    func totalWrites() async -> Int {
        var total = 0
        for member in Set(phones.values.map(\.member)) {
            total += await cloud.writeCount(member.bytes)
        }
        return total
    }

    /// Refreshes the named phones round after round until a whole round writes nothing to any shelf
    /// and no phone has anything left to write. Returns how many rounds wrote something, or `nil`
    /// when `limit` rounds were not enough.
    func settle(_ labels: [String], limit: Int = 8) async -> Int? {
        for round in 0 ..< limit {
            let before = await totalWrites()
            await refresh(labels)
            guard await totalWrites() == before else { continue }
            var waiting = false
            for label in labels where !(await outbox(label).isEmpty) { waiting = true }
            if !waiting { return round }
        }
        return nil
    }

    /// Seals row bytes the way a phone holding `key` would and puts the record on a shelf through
    /// the carrier, replacing whatever the shelf holds under that name. For tampering scenarios: the
    /// attacker is whoever can write to that shelf.
    @discardableResult
    func plant(_ rowBytes: Data, named name: String, on shelf: HouseholdMemberID, key: HouseholdKey,
               household: HouseholdID) async throws -> HouseholdSaveOutcome {
        let payload = try SimSeal.seal(rowBytes, name: name, shelf: shelf, household: household, key: key)
        return await plant(payload: payload, named: name, on: shelf)
    }

    /// Puts a ready-made payload on a shelf under a name, replacing whatever is there.
    @discardableResult
    func plant(payload: Data, named name: String, on shelf: HouseholdMemberID) async -> HouseholdSaveOutcome {
        let tag = await cloud.record(named: name, on: shelf.bytes)?.changeTag
        let record = HouseholdSealedRecord(name: name, payload: payload, changeTag: tag)
        return await cloud.save([record], removing: [], member: shelf.bytes, client: "attacker")
    }

    /// Opens the record a shelf holds under a name with whichever key of the reader's ring fits, and
    /// returns the row bytes inside, or `nil` when the shelf has no such record or it does not open.
    func openRecord(named name: String, on shelf: HouseholdMemberID, reader label: String) async -> Data? {
        guard let record = await cloud.record(named: name, on: shelf.bytes) else { return nil }
        let replica = await phone(label).session.replica
        guard let keyID = HouseholdSealer.keyID(ofPayload: record.payload), let key = replica.ring.keys[keyID] else { return nil }
        return SimSeal.open(record.payload, name: name, shelf: shelf, household: replica.household, key: key)
    }
}

/// The one place the scenarios seal and open records by hand, as a phone holding `key` would for a
/// record on `shelf`.
enum SimSeal {
    static func seal(_ rowBytes: Data, name: String, shelf: HouseholdMemberID, household: HouseholdID,
                     key: HouseholdKey) throws -> Data {
        try HouseholdSealer.seal(rowBytes, name: name, shelf: shelf, household: household, key: key)
    }

    static func open(_ payload: Data, name: String, shelf: HouseholdMemberID, household: HouseholdID,
                     key: HouseholdKey) -> Data? {
        try? HouseholdSealer.open(payload, name: name, shelf: shelf, household: household, key: key)
    }

    static func openPhoto(_ payload: Data, name: String, shelf: HouseholdMemberID, household: HouseholdID,
                          key: HouseholdKey) -> Data? {
        try? HouseholdSealer.openPhoto(payload, name: name, shelf: shelf, household: household, key: key)
    }

}

extension SimHouse {

    /// One person meets another and hands over, as signed, the statement that says how their shelf
    /// is reached now. A shelf made again is reached another way, and the statement saying so sits
    /// on that very shelf, so it cannot arrive by itself.
    func handOverNewestLink(from label: String, to other: String) async throws {
        let giver = phone(label)
        let links = await giver.session.replica.roster.statements.values.filter {
            if case .link = $0.content { return $0.signerMember == giver.member }
            return false
        }
        guard let newest = links.max(by: { $0.stamp < $1.stamp }) else { return }
        let at = now
        _ = try await phone(other).session.edit { $0.take(handedOver: [newest.row.bytes], now: at) }
    }
}
