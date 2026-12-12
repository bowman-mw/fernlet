// HouseholdReplica+Lifecycle.swift
// FernletHousehold
//
// How a replica begins (founding a household, or being handed one in person) and how it is written
// down and read back. The hand-over is plain values: the step that adds joining seals and sends it
// over a verified link (plan section 4, "Joining, in a hangout"); nothing here touches a radio.

import FernletCrypto
import Foundation

/// Everything a founder's phone has to sign to start a household.
public nonisolated struct HouseholdFoundingDraft: Sendable {
    /// The new household's id: a digest of its one founding statement.
    public let household: HouseholdID
    /// The founder.
    public let member: HouseholdMemberID
    /// The founder's phone.
    public let keys: HouseholdDeviceKeys
    /// The founding statement, to be signed as a row.
    public let statement: HouseholdAuthoredDraft
    /// The first key, to be signed as a certificate.
    public let key: HouseholdKeyDraft
    private let nameKey: Data

    /// Drafts a household founded on the phone with `keys`. The founder's member id is that of their
    /// first phone, like everyone's.
    public init(keys: HouseholdDeviceKeys, access: Data?, now: Date) throws(HouseholdDecodingError) {
        let member = HouseholdMemberID(firstPhone: keys.signing)
        var clock = HouseholdClock()
        let nonce = HouseholdRandom.bytes(HouseholdStatementBody.nonceByteCount)
        let body = HouseholdStatementBody.founded(nonce: nonce, agreement: keys.agreement, access: access)
        let stamp = clock.tick(now: now)
        household = HouseholdStatement.householdID(founder: keys.signing, member: member, stamp: stamp, body: body)
        self.member = member
        self.keys = keys
        nameKey = HouseholdRandom.bytes(HouseholdRecordNamer.keyByteCount)
        statement = try HouseholdStatement.draft(body: body, household: household, author: member,
                                                 device: keys.signing, stamp: stamp)
        key = HouseholdKeyDraft(number: 1, household: household, makerMember: member, maker: keys.signing,
                                madeAt: clock.tick(now: now), ended: HouseholdRosterView.empty.endedDigest)
    }

    /// The founder's replica, once the statement and the key are signed.
    public func replica(statement: HouseholdAuthoredRow, key: HouseholdKey) throws(HouseholdEditError) -> HouseholdReplica {
        guard let namer = HouseholdRecordNamer(nameKey: nameKey) else { throw .invalid }
        var replica = HouseholdReplica(household: household, me: member, device: keys, namer: namer)
        guard replica.accept(key) else { throw .invalid }
        try replica.commit(statement)
        guard replica.roster.view.isCurrent(device: keys.signing, of: member) else { throw .invalid }
        replica.wasIn = true
        replica.lastReadAt = statement.header.stamp.date
        return replica
    }
}

/// What a newcomer is handed, in person, before anything else: the household, its keys, and every
/// row the host holds as its author wrote it. A host cannot alter a row: each is checked on arrival.
public nonisolated struct HouseholdHandover: Equatable, Sendable {
    /// The household.
    public let household: HouseholdID
    /// The key that names records.
    public let nameKey: Data
    /// The key ring, as ``HouseholdKeyRing/encoded()`` writes it.
    public let ring: Data
    /// Roster statements and text rows, exactly as written. Photos follow from each shelf.
    public let rows: [Data]

    /// Makes a hand-over.
    public init(household: HouseholdID, nameKey: Data, ring: Data, rows: [Data]) {
        self.household = household
        self.nameKey = nameKey
        self.ring = ring
        self.rows = rows
    }
}

extension HouseholdReplica {
    /// What this phone hands a newcomer.
    public func handover() -> HouseholdHandover {
        let ordered = rows.keys.sorted().compactMap { rows[$0]?.bytes }
        return HouseholdHandover(household: household, nameKey: namer.nameKey, ring: ring.encoded(), rows: ordered)
    }

    /// A newcomer's replica from a hand-over. The newcomer is not in until the `added` statement they
    /// consent to reaches them, through ``take(handedOver:now:)`` or a shelf.
    public init(joining handover: HouseholdHandover, me: HouseholdMemberID, device: HouseholdDeviceKeys,
                now: Date) throws(HouseholdDecodingError) {
        guard let namer = HouseholdRecordNamer(nameKey: handover.nameKey) else { throw .malformed }
        self.init(household: handover.household, me: me, device: device, namer: namer)
        ring = try HouseholdKeyRing(decoding: handover.ring)
        guard ring.keys.values.allSatisfy({ $0.certificate.household == household }) else { throw .malformed }
        lastReadAt = now
        // A device that has never read its person's shelf arranges no readers until it has read it
        // whole: what it was handed is the host's picture, not the shelf's.
        ownShelfIsStale = true
        // Everything from the start: a phone that was in before may keep a carrier that remembers how far
        // it had read, and what it read then is not in this new replica.
        needsEverything = true
        take(handedOver: handover.rows, now: now)
    }

    /// One row handed over in person, from someone who is in: it replaces a copy this phone took
    /// at somebody's last reading; a row signed by a phone that is out never replaces a held row.
    mutating func takeHandedOver(_ row: HouseholdLastingRow, name: String) -> Bool {
        if row.header.kind.known == .roster { return store(row, name: name) }
        // Somebody else's devices are nothing to this phone.
        if row.header.kind.known == .device, row.author != me { return false }
        // This person's own row, in somebody else's copy: never over the copy this phone holds.
        if row.author == me, row.header.kind.known != .keyWrap {
            return rows[name] == nil && rank(row).standing == 2 && store(row, name: name)
        }
        if let held = rows[name], held.bytes != row.bytes {
            if provisional.remove(name) != nil { return replace(name, with: row) }
            guard !isByAPhoneThatIsOut(row) else { return false }
            return isByAPhoneThatIsOut(held) ? replace(name, with: row) : store(row, name: name)
        }
        // A row by a phone the roster has never known is not taken.
        return rows[name] == nil && rank(row).standing == 2 && store(row, name: name)
    }

    /// Takes in rows passed phone to phone, exactly as their authors wrote them: roster statements
    /// first, then the rest. Returns how many were taken. A row that does not verify is left out; one
    /// stamped more than a day ahead waits for its time. A row handed over in person replaces a copy
    /// this phone took at somebody's last reading.
    @discardableResult
    public mutating func take(handedOver bytes: [Data], now: Date) -> Int {
        // A device that is out takes nothing more: what it knows is old, and one statement handed
        // to it could make it believe its person went.
        guard status.isIn || status == .leaving || isReadingOn(now: now) else { return 0 }
        var decoded: [HouseholdLastingRow] = []
        for rowBytes in bytes.prefix(HouseholdBounds.maxRowsPerPhone) {
            guard let row = try? HouseholdLastingRow.decode(rowBytes), row.header.household == household else { continue }
            let isMergedByStamp = row.header.kind.known != .roster && row.header.kind.known != .keyWrap
                && row.header.kind.known?.mergeRule != .dayFlag
            if row.header.stamp.isHeld(at: now), isMergedByStamp {
                let name = namer.name(for: row)
                if handedAhead[name] != nil || handedAhead.count < HouseholdBounds.maxHeldRows { handedAhead[name] = row }
                continue
            }
            decoded.append(row)
        }
        var statements: [HouseholdStatement] = []
        for case .authored(let row) in decoded where row.header.kind.known == .roster {
            if let statement = HouseholdStatement(row: row) { statements.append(statement) }
        }
        roster.insert(statements)
        // What is handed over can say this phone is out, like what is read from a shelf: it then
        // stops writing at once.
        noteOwnStanding(now: now)
        var taken = 0
        for row in decoded where isOn(row.header.kind) {
            if row.header.kind.known == .roster, roster.statements[row.header.item] == nil { continue }
            if row.header.kind.known?.mergeRule != .dayFlag, !row.header.stamp.isHeld(at: now) { clock.observe(row.header.stamp) }
            if takeHandedOver(row, name: namer.name(for: row)) { taken += 1 }
        }
        isDirty = true
        return taken
    }
}
