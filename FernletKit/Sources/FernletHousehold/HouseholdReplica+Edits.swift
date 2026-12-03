// HouseholdReplica+Edits.swift
// FernletHousehold
//
// What this phone writes: its own rows, the rows everybody may write, roster statements, keys and
// wraps. Anything that needs this phone's signature is drafted here and committed once the phone's
// identity has signed it, so the replica itself never touches a private key.

import FernletCrypto
import Foundation

/// Why an edit was refused.
public nonisolated enum HouseholdEditError: Error, Equatable, Sendable {
    /// This phone is not in the household, or not at the moment.
    case notIn
    /// The kind may not be written this way, or the row is not this person's to write.
    case notAllowed
    /// The body, the photo or the access token is too large.
    case tooLarge
    /// Eight people are in.
    case householdFull
    /// The person already has three phones in.
    case tooManyDevices
    /// This phone has signed as many roster statements as one phone may.
    case rosterFull
    /// The row to act on is not held.
    case notFound
    /// A signed row was not what was drafted, or a signature did not verify.
    case invalid
}

extension HouseholdReplica {
    // MARK: - This person's own rows

    /// Drafts a row this person owns. `photo` is the photo's bytes, bound to the row by its digest.
    public mutating func draftAuthored(_ kind: HouseholdKnownKind, item: HouseholdItemID, body: Data,
                                       photo: Data? = nil, state: HouseholdRowState = .live,
                                       now: Date) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        guard status == .active || status == .ownShelfGone, roster.view.isCurrent(device: device.signing) else { throw .notIn }
        guard kind.rowClass == .authored, kind != .roster, kind != .keyWrap, state != .cleared else { throw .notAllowed }
        guard body.count <= HouseholdBounds.maxBodyBytes, (photo?.count ?? 0) <= HouseholdBounds.maxPhotoBytes else { throw .tooLarge }
        let header = HouseholdRowHeader(household: household, kind: HouseholdRowKind(kind), item: item,
                                        stamp: clock.tick(now: now), state: state,
                                        photoDigest: photo.map(HouseholdSealer.photoDigest))
        return try draft(header: header, body: body)
    }

    /// Drafts the removal of a row this person owns. It goes for everyone, and sharing the item again
    /// later is a newer row.
    public mutating func draftRemoval(_ kind: HouseholdKnownKind, item: HouseholdItemID,
                                      now: Date) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        guard ownRow(kind, item: item) != nil else { throw .notFound }
        return try draftAuthored(kind, item: item, body: Data(), state: .removed, now: now)
    }

    /// Takes in a row this phone's identity has just signed: an own row, a roster statement or a wrap.
    public mutating func commit(_ row: HouseholdAuthoredRow) throws(HouseholdEditError) {
        guard row.author == me, row.device == device.signing, row.header.household == household else { throw .invalid }
        if row.header.kind.known == .roster {
            guard let statement = HouseholdStatement(row: row) else { throw .invalid }
            roster.insert([statement])
        }
        clock.observe(row.header.stamp)
        store(.authored(row), name: namer.name(for: .authored(row)))
        isDirty = true
    }

    private func draft(header: HouseholdRowHeader, body: Data) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        do {
            return try HouseholdAuthoredDraft(header: header, author: me, device: device.signing, body: body)
        } catch {
            throw .tooLarge
        }
    }

    // MARK: - Rows everybody may write

    /// Writes a row everybody may write.
    public mutating func putJoint(_ kind: HouseholdKnownKind, item: HouseholdItemID, body: Data,
                                  now: Date) throws(HouseholdEditError) {
        guard kind.mergeRule == .newestStamp, kind != .departedRemoval else { throw .notAllowed }
        try writeJoint(kind, item: item, body: body, stamp: clock.tick(now: now), state: .live)
    }

    /// Removes a row everybody may write. Removing is a value, never an absence.
    public mutating func removeJoint(_ kind: HouseholdKnownKind, item: HouseholdItemID,
                                     now: Date) throws(HouseholdEditError) {
        guard kind.mergeRule == .newestStamp, kind != .departedRemoval else { throw .notAllowed }
        try writeJoint(kind, item: item, body: Data(), stamp: clock.tick(now: now), state: .removed)
    }

    /// Clears the rows this phone sees, and exactly those: each cleared row carries the stamp of the
    /// row it saw, so anything written at the same moment stays, and two phones clearing at once is
    /// the same as one. Returns how many were cleared.
    public mutating func clear(_ kind: HouseholdKnownKind, items: [HouseholdItemID]) throws(HouseholdEditError) -> Int {
        guard kind.mergeRule == .newestStamp, kind != .departedRemoval else { throw .notAllowed }
        var cleared = 0
        for item in items.prefix(HouseholdBounds.maxRowsPerShelf) {
            let name = namer.name(kind: HouseholdRowKind(kind), author: nil, item: item)
            guard let seen = rows[name], seen.header.state == .live else { continue }
            try writeJoint(kind, item: item, body: Data(), stamp: seen.header.stamp, state: .cleared)
            cleared += 1
        }
        return cleared
    }

    /// Writes a day flag (a pet's walk line): the day and the flag and nothing finer.
    public mutating func setDayFlag(_ kind: HouseholdKnownKind, item: HouseholdItemID, day: UInt32,
                                    flag: Bool) throws(HouseholdEditError) {
        guard kind.mergeRule == .dayFlag else { throw .notAllowed }
        try writeJoint(kind, item: item, body: Data(), stamp: .dayFlag(day: day, flag: flag), state: .live)
    }

    /// Removes a row of someone who is no longer in, for everyone. Nobody may change such a row;
    /// anyone may remove it.
    public mutating func removeDeparted(rowNamed name: String, now: Date) throws(HouseholdEditError) {
        guard let row = rows[name], let author = row.author else { throw .notFound }
        guard !roster.view.isCurrent(author) else { throw .notAllowed }
        try writeJoint(.departedRemoval, item: HouseholdReplica.removalItem(forRecordNamed: name),
                       body: Data(name.utf8), stamp: clock.tick(now: now), state: .live)
    }

    private mutating func writeJoint(_ kind: HouseholdKnownKind, item: HouseholdItemID, body: Data,
                                     stamp: HouseholdStamp, state: HouseholdRowState) throws(HouseholdEditError) {
        guard status == .active || status == .ownShelfGone, roster.view.isCurrent(device: device.signing) else { throw .notIn }
        guard kind.rowClass == .joint else { throw .notAllowed }
        let header = HouseholdRowHeader(household: household, kind: HouseholdRowKind(kind), item: item,
                                        stamp: stamp, state: state)
        guard let row = try? HouseholdJointRow(header: header, body: body) else { throw .tooLarge }
        let name = namer.name(for: .joint(row))
        pendingOwn.insert(name)
        store(.joint(row), name: name)
        isDirty = true
    }

    // MARK: - The roster

    /// Starts adding a phone: checks the seats and hands back what the newcomer's phone consents to.
    /// A person coming back, or bringing a new phone, keeps their member id.
    public mutating func makeAddRequest(member: HouseholdMemberID, keys: HouseholdDeviceKeys, access: Data?,
                                        now: Date) throws(HouseholdEditError) -> HouseholdAddRequest {
        try checkMaySign()
        guard (access?.count ?? 0) <= HouseholdBounds.maxAccessBytes else { throw .tooLarge }
        let view = roster.view
        if !view.isCurrent(member) {
            guard view.currentMembers.count < HouseholdBounds.maxMembers else { throw .householdFull }
        }
        guard view.currentDevices(of: member).count < HouseholdBounds.maxDevicesPerMember else { throw .tooManyDevices }
        guard !view.isCurrent(device: keys.signing) else { throw .notAllowed }
        return HouseholdAddRequest(household: household, host: device.signing, member: member, keys: keys,
                                   access: access, stamp: clock.tick(now: now))
    }

    /// Drafts the `added` statement for a request the newcomer's phone has consented to.
    public func draftAdd(_ request: HouseholdAddRequest, consent: Data) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        guard request.household == household, request.host == device.signing else { throw .invalid }
        return try statementDraft(HouseholdStatementBody.added(request, consent: consent), stamp: request.stamp)
    }

    /// Drafts this person's leaving: one `left` for each of their phones that is in, this phone's
    /// last. Each names what the phone it ends signed that stays honoured.
    public mutating func draftLeave(now: Date) throws(HouseholdEditError) -> [HouseholdAuthoredDraft] {
        guard status.isIn else { throw .notIn }
        let open = roster.openMemberships(of: me)
        guard let own = open.first(where: { $0.keys.signing == device.signing }) else { throw .notIn }
        var drafts: [HouseholdAuthoredDraft] = []
        for membership in open where membership.addID != own.addID {
            drafts.append(try endingDraft(membership, takenOut: false, alsoHonoring: [], now: now))
        }
        drafts.append(try endingDraft(own, takenOut: false, alsoHonoring: drafts.map(\.header.item), now: now))
        return drafts
    }

    /// Takes in the signed `left` statements. They are still to be written to the shelf.
    public mutating func commitLeave(_ rows: [HouseholdAuthoredRow]) throws(HouseholdEditError) {
        for row in rows {
            try commit(row)
        }
        status = .leaving
    }

    /// Drafts taking a person out: one `takenOut` for each of their phones that is in. Any member may,
    /// and it does what leaving does.
    public mutating func draftTakeOut(_ member: HouseholdMemberID, now: Date) throws(HouseholdEditError) -> [HouseholdAuthoredDraft] {
        try checkMaySign()
        guard member != me else { throw .notAllowed }
        let open = roster.openMemberships(of: member)
        guard !open.isEmpty else { throw .notFound }
        var drafts: [HouseholdAuthoredDraft] = []
        for membership in open {
            drafts.append(try endingDraft(membership, takenOut: true, alsoHonoring: [], now: now))
        }
        return drafts
    }

    /// Drafts a statement that this person's shelf is now reached another way.
    public mutating func draftLink(access: Data, now: Date) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        try checkMaySign()
        guard access.count <= HouseholdBounds.maxAccessBytes else { throw .tooLarge }
        return try statementDraft(HouseholdStatementBody.link(access: access), stamp: clock.tick(now: now))
    }

    private mutating func endingDraft(_ membership: HouseholdMembership, takenOut: Bool,
                                      alsoHonoring extra: [HouseholdItemID],
                                      now: Date) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        let honored = roster.honoredStatements(signedBy: membership.keys.signing) + extra
        guard honored.count <= HouseholdBounds.maxHonoredStatements else { throw .rosterFull }
        let body = HouseholdStatementBody.ending(takenOut: takenOut, target: membership.addID, honored: honored)
        return try statementDraft(body, stamp: clock.tick(now: now))
    }

    private func statementDraft(_ body: Data, stamp: HouseholdStamp) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        do {
            return try HouseholdStatement.draft(body: body, household: household, author: me,
                                                device: device.signing, stamp: stamp)
        } catch {
            throw .tooLarge
        }
    }

    /// A phone may sign roster statements while it is in and has room left for its own leaving.
    private func checkMaySign() throws(HouseholdEditError) {
        guard status == .active, roster.view.isCurrent(device: device.signing) else { throw .notIn }
        let signed = roster.honoredStatements(signedBy: device.signing).count
        guard signed < HouseholdBounds.maxHonoredStatements - HouseholdBounds.maxDevicesPerMember - 1 else { throw .rosterFull }
    }

    // MARK: - Keys

    /// Drafts a new key, numbered above every key heard of, for this phone's identity to sign.
    public mutating func draftKey(now: Date) -> HouseholdKeyDraft {
        HouseholdKeyDraft(number: ring.highestNumber + 1, household: household, makerMember: me,
                          maker: device.signing, madeAt: clock.tick(now: now))
    }

    /// Takes a key into the ring: one this phone made, one opened from a wrap, or one handed over.
    @discardableResult
    public mutating func accept(_ key: HouseholdKey) -> Bool {
        guard key.certificate.household == household else { return false }
        isDirty = true
        return ring.add(key)
    }

    /// The wraps sealed to this phone for keys it does not hold yet.
    public func wrapsToOpen() -> [HouseholdKeyWrap] {
        var out: [HouseholdKeyWrap] = []
        for row in rows.values where row.header.kind.known == .keyWrap && row.header.state == .live {
            guard let wrap = try? HouseholdKeyWrap.decode(row.body), wrap.recipient == device.signing,
                  wrap.certificate.household == household, ring.keys[wrap.certificate.id] == nil else { continue }
            out.append(wrap)
        }
        return out
    }

    /// Drafts wraps for every phone that is in and has no copy, on a shelf that can be read, of a key
    /// still in use (plan section 4: "any phone holding a key in use seals it to any current device
    /// that has no copy on a readable shelf").
    public mutating func draftMissingWraps(now: Date) throws(HouseholdEditError) -> [HouseholdAuthoredDraft] {
        guard status == .active, roster.view.isCurrent(device: device.signing) else { return [] }
        let covered = coveredWraps()
        var drafts: [HouseholdAuthoredDraft] = []
        for key in keysInUse() {
            for recipient in roster.view.currentDevices where recipient.signing != device.signing {
                let item = HouseholdKeyWrap.item(key: key.certificate.id, recipient: recipient.signing)
                guard !covered.contains(item), drafts.count < HouseholdBounds.maxKeys else { continue }
                guard let wrap = try? HouseholdKeyWrap.make(key, for: recipient) else { continue }
                let header = HouseholdRowHeader(household: household, kind: HouseholdRowKind(.keyWrap),
                                                item: item, stamp: clock.tick(now: now))
                drafts.append(try draft(header: header, body: wrap.body))
            }
        }
        return drafts
    }

    /// The held keys that still seal something on a shelf, and the key that seals new rows.
    private func keysInUse() -> [HouseholdKey] {
        var ids = Set<HouseholdKeyID>()
        for shelf in holdings.values {
            for holding in shelf.values {
                if let keyID = holding.keyID { ids.insert(keyID) }
            }
        }
        if let writeKey { ids.insert(writeKey.certificate.id) }
        return ids.sorted().compactMap { ring.keys[$0] }
    }

    /// The wrap items some shelf that can be read already holds.
    private func coveredWraps() -> Set<HouseholdItemID> {
        var covered = Set<HouseholdItemID>()
        for (name, row) in rows where row.header.kind.known == .keyWrap && row.header.state == .live {
            let onShelf = holdings.contains { shelf, held in
                shelves[shelf] == .readable && held[name]?.digest == row.digest
            }
            if onShelf || row.author == me { covered.insert(row.header.item) }
        }
        return covered
    }

    // MARK: - This person's own shelf

    /// The person chose to share again after their shelf went away. The next reading makes a new one.
    public mutating func shareAgain() {
        guard status == .ownShelfGone else { return }
        recreateOwnShelf = true
        isDirty = true
    }
}
