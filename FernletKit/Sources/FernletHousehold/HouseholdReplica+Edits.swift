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
    /// A newer Fernlet wrote the row that is held, and this one may not change it: writing its own
    /// older form over it would drop what the newer one added. Removing one's own item is allowed.
    case newerFormat
}

extension HouseholdReplica {
    // MARK: - This person's own rows

    /// Drafts a row this person owns. `photo` is the photo's bytes, bound to the row by its digest.
    public mutating func draftAuthored(_ kind: HouseholdKnownKind, item: HouseholdItemID, body: Data,
                                       photo: Data? = nil, state: HouseholdRowState = .live,
                                       now: Date) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        guard (photo?.count ?? 0) <= HouseholdBounds.maxPhotoBytes else { throw .tooLarge }
        return try draftAuthored(kind, item: item, body: body, photoDigest: photo.map(HouseholdSealer.photoDigest),
                                 state: state, now: now)
    }

    /// The same, with the digest of a photo this phone keeps or that stays what it was.
    mutating func draftAuthored(_ kind: HouseholdKnownKind, item: HouseholdItemID, body: Data, photoDigest: Data?,
                                state: HouseholdRowState, now: Date) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        guard mayEdit else { throw .notIn }
        // A device's own row has a door of its own (`draftDeviceRow`): its item is its signer's.
        guard kind.rowClass == .authored, kind != .roster, kind != .keyWrap, kind != .device, state != .cleared else {
            throw .notAllowed
        }
        // Removing one's own item is always allowed; changing a row a newer Fernlet wrote is not.
        let held = rows[namer.name(kind: HouseholdRowKind(kind), author: me, item: item)]
        if state != .removed, let held, HouseholdReplica.isFromANewerFernlet(held) { throw .newerFormat }
        guard body.count <= HouseholdBounds.maxBodyBytes else { throw .tooLarge }
        let header = HouseholdRowHeader(household: household, kind: HouseholdRowKind(kind), item: item,
                                        stamp: nextStamp(now: now), state: state, photoDigest: photoDigest)
        return try draft(header: header, body: body)
    }

    /// Drafts the removal of a row this person owns. It goes for everyone, and sharing the item again
    /// later is a newer row. `decidedAt` is when the person did it, where that is not now (``HouseholdRemovalNote``).
    public mutating func draftRemoval(_ kind: HouseholdKnownKind, item: HouseholdItemID, now: Date,
                                      decidedAt: Date? = nil) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        guard ownRow(kind, item: item) != nil else { throw .notFound }
        return try draftAuthored(kind, item: item, body: decidedAt.map(HouseholdRemovalNote.body) ?? Data(), state: .removed, now: now)
    }

    /// Takes in a row this phone's identity has just signed: an own row, a roster statement or a wrap.
    public mutating func commit(_ row: HouseholdAuthoredRow) throws(HouseholdEditError) {
        guard row.author == me, row.device == device.signing, row.header.household == household else { throw .invalid }
        if row.header.kind.known == .roster {
            guard let statement = HouseholdStatement(row: row) else { throw .invalid }
            roster.insert([statement])
            resumeIfFewRemain()
        }
        // A statement is never merged by its stamp, and a `link` may be dated past this clock on purpose.
        if row.header.kind.known != .roster { clock.observe(row.header.stamp) }
        let name = namer.name(for: .authored(row))
        if let held = rows[name], held.bytes != row.bytes, isByAPhoneThatIsOut(held), held.header.stamp <= row.header.stamp {
            // This phone's own signature over what a former phone signed: it takes its place.
            _ = replace(name, with: .authored(row))
        } else if let held = rows[name], held.author == me, row.header.kind.known != .roster, row.header.kind.known != .keyWrap,
                  held.header.stamp.isFarAhead(of: row.header.stamp) {
            // Written while this phone's clock was far ahead, and the clock has begun again since.
            _ = replace(name, with: .authored(row))
        } else {
            store(.authored(row), name: name)
        }
        if accessToAnnounce == accessThisDeviceSaid { accessToAnnounce = nil }
        isDirty = true
    }

    /// Whether the person may edit: while their phone is in. When their own shelf is gone, or every
    /// other shelf is, edits are taken and wait; nothing is written until that is over.
    var mayEdit: Bool {
        guard roster.view.isCurrent(device: device.signing, of: me) else { return false }
        switch status {
        case .active, .ownShelfGone, .suspended, .askingToLeave: return true
        case .leaving, .left, .takenOut: return false
        }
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
        try writeJoint(kind, item: item, body: body, stamp: nextStamp(now: now), state: .live)
    }

    /// Removes a row everybody may write. Removing is a value, never an absence.
    public mutating func removeJoint(_ kind: HouseholdKnownKind, item: HouseholdItemID,
                                     now: Date) throws(HouseholdEditError) {
        guard kind.mergeRule == .newestStamp, kind != .departedRemoval else { throw .notAllowed }
        try writeJoint(kind, item: item, body: Data(), stamp: nextStamp(now: now), state: .removed)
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
                       body: Data(name.utf8), stamp: nextStamp(now: now), state: .live)
    }

    private mutating func writeJoint(_ kind: HouseholdKnownKind, item: HouseholdItemID, body: Data,
                                     stamp: HouseholdStamp, state: HouseholdRowState) throws(HouseholdEditError) {
        guard mayEdit else { throw .notIn }
        guard kind.rowClass == .joint else { throw .notAllowed }
        let header = HouseholdRowHeader(household: household, kind: HouseholdRowKind(kind), item: item,
                                        stamp: stamp, state: state)
        guard let row = try? HouseholdJointRow(header: header, body: body) else { throw .tooLarge }
        let name = namer.name(for: .joint(row))
        // Only an edit of an ordinary joint row is refused over a newer Fernlet's row. A joint row
        // is not signed, so anyone in the household can write one that claims any form: if that
        // also stopped it being removed or cleared, one member (or someone on their way out) could
        // fix a line in place for good. A removal carries nothing a newer form could lose.
        let isAnEdit = state == .live && kind.mergeRule == .newestStamp && kind != .departedRemoval
        if isAnEdit, let held = rows[name], HouseholdReplica.isFromANewerFernlet(held) { throw .newerFormat }
        pendingOwn.insert(name)
        // A row dated far ahead of a stamp this phone makes is one its own clock dated so (`HouseholdClockReset`).
        if kind.mergeRule != .dayFlag, let held = rows[name], held.header.stamp.isFarAhead(of: stamp) {
            _ = replace(name, with: .joint(row))
        } else {
            store(.joint(row), name: name)
        }
        isDirty = true
    }

    /// Whether a held row is live and was written by a Fernlet newer than this one: it needs a newer
    /// reader than this build is, or its body is in a newer form than this build writes. Such a row
    /// is kept and passed on exactly as it is, and is never written over from here: an older build
    /// on a person's other device (or, for a joint row, on anyone's) would otherwise replace it
    /// with its own older form under a newer stamp, and everyone would lose what was added. A
    /// build that has shipped cannot be taught this later, so the first one refuses.
    static func isFromANewerFernlet(_ row: HouseholdLastingRow) -> Bool {
        row.header.state == .live
            && (row.header.minReader > HouseholdFormat.reader || row.header.format > HouseholdFormat.body)
    }

    /// Whether this build may edit the row held under a name. A screen says "Update Fernlet to
    /// change this" where it may not. Removing it is always possible: one's own item, and any joint
    /// row (removed, it can be written afresh in this build's form).
    public func mayChange(rowNamed name: String) -> Bool {
        guard let row = rows[name] else { return true }
        return !HouseholdReplica.isFromANewerFernlet(row)
    }

    // MARK: - The roster

    /// Starts adding a phone: checks the seats and hands back what the newcomer's phone consents to.
    ///
    /// A new person's id is ``HouseholdMemberID/init(firstPhone:)`` of the phone they join with. A
    /// further phone of someone who is in is added by one of that person's own phones, with the way to
    /// their shelf they have now (`access` `nil` means that one; another is refused). Someone who
    /// has gone (left, taken out, a lost phone taken out first) is added again under their old id by
    /// anyone; the statement names the endings of their earlier phones.
    public mutating func makeAddRequest(member: HouseholdMemberID, keys: HouseholdDeviceKeys, access: Data?,
                                        now: Date) throws(HouseholdEditError) -> HouseholdAddRequest {
        try checkMaySign()
        guard (access?.count ?? 0) <= HouseholdBounds.maxAccessBytes else { throw .tooLarge }
        let view = roster.view
        try checkSeats(member: member, keys: keys, in: view)
        guard !view.isCurrent(device: keys.signing) else { throw .notAllowed }
        var after: [HouseholdItemID] = []
        var access = access
        if member == me {
            // This person's own further phone: name the `added` this phone is in by.
            after = roster.openMemberships(of: me).filter { $0.keys.signing == device.signing }.map(\.addID)
            guard !after.isEmpty else { throw .notIn }
            // It writes to the person's own shelf, in their own account, so it is put in with the way
            // to that shelf the person has now, never another (plan section 18, J3): a device under
            // another account would otherwise point everyone at a shelf in that account. None given is
            // the person's current one, so that every device has it on record (K2).
            let current = view.access(for: me)
            if let access, access != current { throw .notAllowed }
            access = current
        } else {
            let earlier = view.memberships.filter { $0.member == member }
            if earlier.isEmpty {
                guard member == HouseholdMemberID(firstPhone: keys.signing) else { throw .notAllowed }
            }
            guard earlier.allSatisfy({ $0.endedAt != nil }) else { throw .notAllowed }
            after = Array(earlier.compactMap(\.endings.first).sorted().prefix(HouseholdAddRequest.maxAfter))
        }
        return HouseholdAddRequest(household: household, host: device.signing, member: member, keys: keys,
                                   access: access, stamp: nextStamp(now: now), after: after)
    }

    /// Drafts the `added` statement for a request the newcomer's phone has consented to. The seats are
    /// checked again, as the roster stands now: two requests made at once (two runs of the codes, two
    /// yeses in a hangout) each passed ``makeAddRequest(member:keys:access:now:)``, and only the first
    /// to finish may take the last of eight seats or a person's third device.
    public func draftAdd(_ request: HouseholdAddRequest, consent: Data) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        try draftAdd(request, consent: consent, ending: [])
    }

    /// The same, counting none of the person's phones whose `added` is in `ending` (held take-outs that
    /// are kept together with this statement: ``HouseholdReplacingAdd``).
    func draftAdd(_ request: HouseholdAddRequest, consent: Data,
                  ending: Set<HouseholdItemID>) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        guard request.household == household, request.host == device.signing else { throw .invalid }
        try checkSeats(member: request.member, keys: request.keys, in: roster.view, ending: ending)
        return try statementDraft(HouseholdStatementBody.added(request, consent: consent), stamp: request.stamp)
    }

    /// Whether `member` may have the phone with `keys` put in, as `view` stands: a person who is not in
    /// needs a free seat of eight, and a person has three phones in at most. The phone itself is not
    /// counted, so the same request finished twice asks nothing more the second time; phones whose
    /// `added` is in `ending` are about to be taken out and are not counted either.
    func checkSeats(member: HouseholdMemberID, keys: HouseholdDeviceKeys, in view: HouseholdRosterView,
                    ending: Set<HouseholdItemID> = []) throws(HouseholdEditError) {
        if !view.isCurrent(member) {
            guard view.currentMembers.count < HouseholdBounds.maxMembers else { throw .householdFull }
        }
        let others = view.memberships.filter { membership in
            membership.member == member && membership.endedAt == nil && membership.keys.signing != keys.signing
                && !ending.contains(membership.addID)
        }
        guard others.count < HouseholdBounds.maxDevicesPerMember else { throw .tooManyDevices }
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

    /// Drafts taking only this device out, while the person stays in on another device of theirs:
    /// one `left` for this device's own `added` and nothing else. Offered only when another device
    /// of the person is in; with none, it would be leaving, which is `draftLeave`.
    ///
    /// ONE DEVICE OUT IS NOT THE PERSON OUT. After this the device forgets its keys and writes
    /// nothing. It leaves the person's shelf, its readers and its deletion alone
    /// (`ownShelfDeletionIsDue`, `arrangesReaders`). Whatever a carrier or a screen does for someone
    /// who has gone (leaving the others' shares, removing the account's subscription, copying
    /// the household's recipes into the person's own book, words that say "you left") belongs to a
    /// person who is out on every device (`personIsOut`), never to this.
    public mutating func draftRemoveThisDevice(now: Date) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        // Not while the person's shelf is gone: there would be nowhere to say it, and nobody would
        // learn that this device went.
        try checkMaySign()
        let open = roster.openMemberships(of: me)
        guard let own = open.first(where: { $0.keys.signing == device.signing }) else { throw .notIn }
        // And only once another device of theirs has opened the shelf (its own row is there): one that
        // was added and never opened it has no keys, and would be the only one left (plan section 18).
        guard open.count > 1, anotherDeviceHasOpened else { throw .notAllowed }
        return try endingDraft(own, takenOut: false, alsoHonoring: [], now: now)
    }

    /// Whether this device's roster shows its person was in and is now out on every device. Only
    /// then is anything done that concerns the person and their account rather than this device.
    public var personIsOut: Bool {
        let view = roster.view
        return view.memberships.contains { $0.member == me && $0.endedAt != nil } && !view.isCurrent(me)
    }

    /// Takes in the signed `left` statements. They are still to be written to the shelf; when this
    /// person's shelf is gone there is nowhere to write them, and the person has left at once.
    public mutating func commitLeave(_ rows: [HouseholdAuthoredRow], now: Date) throws(HouseholdEditError) {
        let shelfIsGone = status == .ownShelfGone
        for row in rows {
            try commit(row)
        }
        guard shelfIsGone else {
            status = .leaving
            leavingSince = now
            return
        }
        status = .left(at: now)
        ring.forgetAll()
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

    /// Drafts taking one phone out and leaving the person in on their others: a lost phone, before
    /// its owner is added again on a new one. Any member may.
    public mutating func draftTakeOut(phone signingKey: Data, now: Date) throws(HouseholdEditError) -> [HouseholdAuthoredDraft] {
        try checkMaySign()
        guard signingKey != device.signing else { throw .notAllowed }
        let open = roster.view.memberships.filter { $0.keys.signing == signingKey && $0.endedAt == nil }
        guard !open.isEmpty else { throw .notFound }
        var drafts: [HouseholdAuthoredDraft] = []
        for membership in open {
            drafts.append(try endingDraft(membership, takenOut: true, alsoHonoring: [], now: now))
        }
        return drafts
    }

    /// Drafts this phone's countersigning of other people's goings: a `takenOut` of every `added`
    /// that has ended without two other members' phones having said so. Until then a later statement
    /// by the phone that went could still pass for one written at the same moment (the roster's
    /// rules 2 and 3). One copy from one phone is enough; a second is harmless.
    public mutating func draftCountersigns(now: Date) -> [HouseholdAuthoredDraft] {
        guard status == .active || status == .ownShelfGone, (try? checkMaySign(allowingGoneShelf: true)) != nil else { return [] }
        var drafts: [HouseholdAuthoredDraft] = []
        for membership in roster.view.memberships where membership.endedAt != nil && membership.member != me {
            guard !membership.endedBy.contains(me), membership.endedBy.count < 2,
                  drafts.count < HouseholdBounds.maxDevicesPerMember * HouseholdBounds.maxMembers else { continue }
            if let draft = try? endingDraft(membership, takenOut: true, alsoHonoring: [], now: now) {
                drafts.append(draft)
            }
        }
        return drafts
    }

    /// The most rows signed again in one refresh.
    static let resignBatch = 64

    /// Drafts this phone's own signature over rows that a former phone of this person signed and
    /// that this person's own shelf holds: the same kind, item, state, body, photo and stamp. The
    /// stamp is kept, so the row is no newer than it was: a removal or an edit the person made
    /// since, on any phone, still wins. Other phones never let a row by a phone that is out replace
    /// what they hold, so without this a lost phone's last edits would reach nobody who held an
    /// older copy; and once the present phone has signed them, nobody can undo them by showing an
    /// older row of its. Only what the person's own shelf holds is signed again (only their own
    /// account writes it): a row under their name that came from anywhere else is not theirs to
    /// vouch for.
    public mutating func draftResigns(now: Date) -> [HouseholdAuthoredDraft] {
        guard status == .active, roster.view.isCurrent(device: device.signing, of: me),
              roster.view.memberships.contains(where: { $0.member == me && $0.endedAt != nil }) else { return [] }
        let mine = holdings[me] ?? [:]
        var drafts: [HouseholdAuthoredDraft] = []
        for name in mine.keys.sorted() {
            // A device's own row is that device's alone: never signed again by another.
            guard drafts.count < HouseholdReplica.resignBatch, let row = rows[name], case .authored(let authored) = row,
                  authored.author == me, row.header.kind.known != .roster, row.header.kind.known != .keyWrap,
                  row.header.kind.known != .device,
                  row.header.isReadable, !HouseholdReplica.isFromANewerFernlet(row),
                  isByAPhoneThatIsOut(row), mine[name]?.digest == row.digest else { continue }
            let header = HouseholdRowHeader(household: household, kind: row.header.kind, item: row.header.item,
                                            stamp: row.header.stamp, state: row.header.state,
                                            photoDigest: row.header.photoDigest)
            if let draft = try? draft(header: header, body: authored.body) { drafts.append(draft) }
        }
        return drafts
    }

    /// Drafts a statement that this person's shelf is now reached another way.
    public mutating func draftLink(access: Data, now: Date) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        try checkMaySign()
        guard access.count <= HouseholdBounds.maxAccessBytes else { throw .tooLarge }
        return try statementDraft(HouseholdStatementBody.link(access: access), stamp: linkStamp(now: now))
    }

    private mutating func endingDraft(_ membership: HouseholdMembership, takenOut: Bool,
                                      alsoHonoring extra: [HouseholdItemID],
                                      now: Date) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        let honored = roster.honoredStatements(signedBy: membership.keys.signing, alsoHonoring: extra)
        let body = HouseholdStatementBody.ending(takenOut: takenOut, target: membership.addID, honored: honored)
        return try statementDraft(body, stamp: nextStamp(now: now))
    }

    private func statementDraft(_ body: Data, stamp: HouseholdStamp) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        do {
            return try HouseholdStatement.draft(body: body, household: household, author: me,
                                                device: device.signing, stamp: stamp)
        } catch {
            throw .tooLarge
        }
    }

    /// A phone may sign roster statements while it is in and has room left for its own leaving. A
    /// phone that is waiting because every share is gone may still sign: taking the vanished people
    /// out is how one person carries a household on.
    func checkMaySign(allowingGoneShelf: Bool = false) throws(HouseholdEditError) {
        switch status {
        case .active, .suspended, .askingToLeave: break
        case .ownShelfGone:
            if !allowingGoneShelf { throw .notIn }
        case .leaving, .left, .takenOut: throw .notIn
        }
        guard roster.view.isCurrent(device: device.signing, of: me) else { throw .notIn }
        let signed = roster.statements.values.filter { $0.signer == device.signing }.count
        guard signed < HouseholdBounds.maxHonoredStatements - HouseholdBounds.maxDevicesPerMember - 1 else { throw .rosterFull }
    }

    /// A phone that was waiting because every share was gone goes on once fewer than two other
    /// people remain: one share gone means nothing.
    private mutating func resumeIfFewRemain() {
        switch status {
        case .suspended, .askingToLeave:
            if otherMembers.count < 2 { status = .active }
        default:
            break
        }
    }

    // MARK: - Keys

    /// Drafts a new key, numbered above every key held, for this phone's identity to sign. Its
    /// certificate records who this phone sees as gone.
    public mutating func draftKey(now: Date) -> HouseholdKeyDraft {
        HouseholdKeyDraft(number: ring.nextNumber, household: household, makerMember: me,
                          maker: device.signing, madeAt: nextStamp(now: now), ended: roster.view.endedDigest)
    }

    /// Notes that a key was made because the person's own edits were waiting for one.
    public mutating func noteKeyMadeForEdits(_ id: HouseholdKeyID) {
        keyMadeForEdits = id
    }

    /// Takes a key into the ring: one this phone made, one opened from a wrap, or one handed over.
    /// When the ring is full, the oldest key that seals nothing on any shelf makes room.
    @discardableResult
    public mutating func accept(_ key: HouseholdKey) -> Bool {
        guard key.certificate.household == household else { return false }
        let inUse = keyIDsInUse()
        isDirty = true
        guard ring.add(key, isInUse: { inUse.contains($0) }) else { return false }
        // Records were turned away for want of room while this key was missing: ask again. The
        // whole reading that follows says afresh whether any still are.
        if turnedAwayWaiting { needsEverything = true }
        return true
    }

    /// A wrap row's wrap, when the row is one this phone may act on: written by a phone that is or
    /// was a member's, naming the wrap it carries, for a key made by one.
    func vettedWrap(_ row: HouseholdLastingRow) -> HouseholdKeyWrap? {
        // A wrap written by a phone that is, or was, a member's. One by a phone that had gone when it
        // was written was not taken in the first place (`take`): a wrap is a row like any other. A
        // key only opens what was sealed under it; whether it may seal anything new is another
        // question (`writeKey`).
        guard case .authored(let authored) = row, row.header.kind.known == .keyWrap, row.header.state == .live,
              roster.view.accepts(device: authored.device, member: authored.author),
              let wrap = try? HouseholdKeyWrap.decode(row.body), wrap.item == row.header.item,
              wrap.certificate.household == household else { return nil }
        let certificate = wrap.certificate
        guard roster.view.accepts(device: certificate.maker, member: certificate.makerMember) else { return nil }
        return wrap
    }

    /// The wraps sealed to this phone for keys it does not hold yet.
    public func wrapsToOpen() -> [HouseholdKeyWrap] {
        // Someone who has gone has forgotten the key ring, and takes no key back.
        guard status.isIn else { return [] }
        var out: [HouseholdKeyWrap] = []
        for row in rows.values where row.header.kind.known == .keyWrap {
            guard let wrap = vettedWrap(row), wrap.recipient == device.signing,
                  ring.keys[wrap.certificate.id] == nil else { continue }
            guard !involvesAPhoneThatIsOut(row, wrap) || isWaitedFor(wrap.certificate.id) else { continue }
            out.append(wrap)
        }
        return out
    }

    /// Whether a wrap was written by, or carries a key made by, a phone that is out now.
    private func involvesAPhoneThatIsOut(_ row: HouseholdLastingRow, _ wrap: HouseholdKeyWrap) -> Bool {
        let certificate = wrap.certificate
        return isByAPhoneThatIsOut(row) || !roster.view.isCurrent(device: certificate.maker, of: certificate.makerMember)
    }

    /// Whether some shelf holds a record sealed under this key that this phone has not opened. A
    /// key from someone who is out is taken only for that: to read what they shared while they
    /// were in (a recipe sealed under a key they made just before being taken out). It is never
    /// taken for its own sake, so someone who has gone cannot fill the key ring.
    private func isWaitedFor(_ key: HouseholdKeyID) -> Bool {
        holdings.values.contains { shelf in shelf.values.contains { $0.keyID == key && $0.digest == nil } }
    }

    /// Drafts wraps for every phone that is in and has no copy, on a shelf that can be read, of a key
    /// still in use (plan section 4: "any phone holding a key in use seals it to any current device
    /// that has no copy on a readable shelf").
    public mutating func draftMissingWraps(now: Date) throws(HouseholdEditError) -> [HouseholdAuthoredDraft] {
        guard status == .active, roster.view.isCurrent(device: device.signing, of: me) else { return [] }
        let covered = coveredWraps()
        var drafts: [HouseholdAuthoredDraft] = []
        for key in keysInUse() {
            for recipient in roster.view.currentDevices where recipient.signing != device.signing {
                let item = HouseholdKeyWrap.item(key: key.certificate.id, recipient: recipient.signing)
                guard !covered.contains(item), drafts.count < HouseholdBounds.maxKeys else { continue }
                guard let wrap = try? HouseholdKeyWrap.make(key, for: recipient) else { continue }
                let header = HouseholdRowHeader(household: household, kind: HouseholdRowKind(.keyWrap),
                                                item: item, stamp: nextStamp(now: now))
                drafts.append(try draft(header: header, body: wrap.body))
            }
        }
        return drafts
    }

    /// Whether ``draftMissingWraps(now:)`` would draft anything.
    var hasMissingWraps: Bool {
        guard status == .active, roster.view.isCurrent(device: device.signing, of: me) else { return false }
        let covered = coveredWraps()
        let recipients = roster.view.currentDevices.map(\.signing).filter { $0 != device.signing }
        return keysInUse().contains { key in
            recipients.contains { !covered.contains(HouseholdKeyWrap.item(key: key.certificate.id, recipient: $0)) }
        }
    }

    /// The ids of the keys that seal something on a shelf, and of the key that seals new rows.
    func keyIDsInUse() -> Set<HouseholdKeyID> {
        var ids = Set<HouseholdKeyID>()
        for shelf in holdings.values {
            for holding in shelf.values {
                if let keyID = holding.keyID { ids.insert(keyID) }
            }
        }
        if let writeKey { ids.insert(writeKey.certificate.id) }
        return ids
    }

    /// The held keys that still seal something on a shelf, and the key that seals new rows.
    private func keysInUse() -> [HouseholdKey] {
        keyIDsInUse().sorted().compactMap { ring.keys[$0] }
    }

    /// The wrap items that need nothing more from this phone: those its person's phones have written, and those
    /// others' wraps cover.
    private func coveredWraps() -> Set<HouseholdItemID> {
        var covered = wrapsCoveredByOthers()
        for row in rows.values where row.author == me && vettedWrap(row) != nil { covered.insert(row.header.item) }
        return covered
    }

    /// The wrap items other people's wraps cover on shelves that can be read. Only the phone a wrap is for can tell
    /// whether it opens, so one person's word is not enough: a changed app could write wraps that open nothing, and
    /// everybody would take it that the phone has its key. The key maker's own wrap covers (a key whose maker keeps it
    /// from somebody is replaced when they next write), and so do those of two different people. One is enough for the
    /// phone that made the key: it has it.
    func wrapsCoveredByOthers() -> Set<HouseholdItemID> {
        var covered = Set<HouseholdItemID>(), writers: [HouseholdItemID: HouseholdMemberID] = [:]
        // R2: bounded by the rows one phone holds.
        for (name, row) in rows where row.header.kind.known == .keyWrap && row.author != me {
            guard let wrap = vettedWrap(row), let author = row.author else { continue }
            let onShelf = holdings.contains { shelf, held in
                shelves[shelf] == .readable && held[name]?.digest == row.digest
            }
            guard onShelf else { continue }
            let item = row.header.item
            let isFromTwo = writers[item].map { $0 != author } ?? false
            if isFromTwo || author == wrap.certificate.makerMember || wrap.recipient == wrap.certificate.maker { covered.insert(item) }
            writers[item] = author
        }
        return covered
    }

    // MARK: - This person's own shelf

    /// Blocks or unblocks someone: a blocked person is taken off this person's own shelf at the next
    /// reading, so nothing new of theirs reaches them. What that person already holds stays.
    public mutating func setBlocked(_ member: HouseholdMemberID, _ isBlocked: Bool) {
        if isBlocked {
            blocked.insert(member)
            // Nothing more goes up until the shelf's readers have been arranged without them.
            readersAreOwed = true
        } else {
            blocked.remove(member)
        }
        isDirty = true
    }

    /// The person chose to keep waiting after every share stayed gone for a day. Looked at again a
    /// day from now.
    public mutating func keepWaiting(now: Date) {
        guard case .askingToLeave = status else { return }
        status = .suspended(since: now)
        isDirty = true
    }

    /// The person chose to share again after their shelf went away. The next reading makes a new one.
    ///
    /// What this phone noted about the other shelves being gone is dropped for good: their other
    /// device may have left every one of those shares when it deleted everything, and each comes back
    /// only when its owner's phone lets this account in again (plan section 18, D1). Until then this
    /// phone has never read them, as far as it knows: nothing is asked, nothing is kept for them, and
    /// what is this person's goes up. A shelf that is really gone is noted again when the carrier says
    /// so.
    public mutating func shareAgain() {
        guard status == .ownShelfGone else { return }
        recreateOwnShelf = true
        dropGoneNotes()
        isDirty = true
    }

    /// Forgets that other shelves were gone: they may come back as their owners let this person in again.
    mutating func dropGoneNotes() {
        for (member, standing) in shelves where member != me {
            if case .gone = standing { shelves[member] = nil }
        }
        isDirty = true
    }

    /// How this device itself last said its person's shelf is reached: in the `added` it consented to,
    /// or in a `link` it signed since. `nil` when it never said.
    var accessThisDeviceSaid: Data? {
        var said: (stamp: HouseholdStamp, access: Data)?
        for membership in roster.view.memberships where membership.keys.signing == device.signing {
            guard let access = membership.access else { continue }
            if said.map({ $0.stamp < membership.addedAt }) ?? true { said = (membership.addedAt, access) }
        }
        for statement in roster.statements.values where statement.signer == device.signing {
            guard case .link(let access) = statement.content else { continue }
            if said.map({ $0.stamp < statement.stamp }) ?? true { said = (statement.stamp, access) }
        }
        return said?.access
    }

    /// A stamp for a new `link`: above every `added` of this person's and every `link` of theirs, so the
    /// newest way in is the one everybody reads even when a host's clock was ahead at the joining. Not
    /// taken into the clock: one wrong clock must not date everything this device writes after it.
    mutating func linkStamp(now: Date) -> HouseholdStamp {
        let ticked = nextStamp(now: now)
        var newest = ticked
        for membership in roster.view.memberships where membership.member == me { newest = max(newest, membership.addedAt) }
        for statement in roster.statements.values where statement.signerMember == me {
            if case .link = statement.content { newest = max(newest, statement.stamp) }
        }
        guard newest > ticked else { return ticked }
        return HouseholdStamp(milliseconds: newest.milliseconds, counter: newest.counter &+ 1, tieBreak: HouseholdRandom.word())
    }
}
