// HouseholdReplica+Outbox.swift
// FernletHousehold
//
// What belongs on this person's own shelf, and so what a refresh writes and takes off it:
//   - every roster statement that counts (plan section 2: "Every phone repeats all roster statements
//     on its own shelf, so someone's leaving is still seen after their shelf is gone");
//   - every row this person owns, and every wrap they made for a phone that is in;
//   - the current row of every joint item this shelf already carries or this phone just wrote;
//   - rows it keeps for people who are out or whose shelf is gone (plan section 5, "Keeping").
// Rows are sealed here, when they are uploaded, so an edit made offline before a key change goes up
// under the new key.

import FernletCrypto
import FernletDomainModel
import Foundation

/// One row to write to this person's shelf.
public nonisolated struct HouseholdOutboxItem: Equatable, Sendable {
    /// The record's name.
    public let name: String
    /// The row.
    public let row: HouseholdLastingRow
    /// The carrier's version mark of the copy being replaced.
    public let changeTag: String?
}

/// What one refresh writes to and takes off this person's shelf.
public nonisolated struct HouseholdOutbox: Equatable, Sendable {
    /// Rows to write, those without a photo first.
    public var items: [HouseholdOutboxItem] = []
    /// Record names to take off the shelf.
    public var removals: [String] = []
    /// `true` when rows are waiting and no key may seal them: this phone has to make one first.
    public var needsKey = false

    /// Whether there is nothing to do.
    public var isEmpty: Bool { items.isEmpty && removals.isEmpty }
}

extension HouseholdReplica {
    /// The most rows one save carries.
    static let outboxBatch = 200

    /// What the carrier should arrange and read: who may read this person's shelf, and whose shelves
    /// to read. Someone who is out is read once more and then never again.
    public var transportPlan: HouseholdTransportPlan {
        guard status.isIn || status == .leaving else {
            return HouseholdTransportPlan(ownMember: me.bytes, readers: [], shelves: [])
        }
        let view = roster.view
        let readers = otherMembers.map { HouseholdShelfPeer(member: $0.bytes, access: view.access(for: $0)) }
        let departed = view.everMembers.filter { !view.isCurrent($0) && !finalRead.contains($0) && $0 != me }
        let shelves = (otherMembers + departed).map { HouseholdShelfPeer(member: $0.bytes, access: view.access(for: $0)) }
        return HouseholdTransportPlan(ownMember: me.bytes, readers: readers, shelves: shelves,
                                      recreateOwnShelf: recreateOwnShelf, needsEverything: needsEverything)
    }

    /// What to write to and take off this person's shelf now. Also the moment old removals are
    /// dropped and rows on no shelf start their 14 days.
    public mutating func outbox(now: Date) -> HouseholdOutbox {
        var out = HouseholdOutbox()
        guard status == .active || status == .leaving else { return out }
        if status == .active { dropOldRemovals(now: now) }
        let wanted = wantedOnOwnShelf(now: now)
        let mine = holdings[me] ?? [:]
        for name in wanted.keys.sorted() {
            guard let row = wanted[name], mine[name]?.digest != row.digest else { continue }
            guard sealingKey(for: row) != nil else {
                out.needsKey = true
                continue
            }
            out.items.append(HouseholdOutboxItem(name: name, row: row, changeTag: mine[name]?.changeTag))
        }
        out.items.sort { ($0.row.header.photoDigest == nil ? 0 : 1, $0.name) < ($1.row.header.photoDigest == nil ? 0 : 1, $1.name) }
        out.items = Array(out.items.prefix(HouseholdReplica.outboxBatch))
        if status == .active {
            out.removals = removals(wanted: wanted, mine: mine)
        }
        return out
    }

    /// Seals one outbox item for the carrier. `photo` is the photo's bytes when the row has one.
    public func seal(_ item: HouseholdOutboxItem, photo: Data?) throws(HouseholdCryptoError) -> HouseholdSealedRecord {
        guard let key = sealingKey(for: item.row) else { throw .noWriteKey }
        let payload = try HouseholdSealer.seal(item.row.bytes, name: item.name, household: household, key: key)
        var sealedPhoto: Data?
        if let digest = item.row.header.photoDigest {
            guard let photo, HouseholdSealer.photoDigest(photo) == digest else { throw .openFailed }
            sealedPhoto = try HouseholdSealer.sealPhoto(photo, name: item.name, household: household, key: key)
        }
        return HouseholdSealedRecord(name: item.name, payload: payload, photo: sealedPhoto, changeTag: item.changeTag)
    }

    /// Takes in what a save did.
    public mutating func apply(_ outcome: HouseholdSaveOutcome, sent: HouseholdOutbox, now: Date) {
        let byName = Dictionary(sent.items.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        for record in outcome.saved {
            guard let item = byName[record.name] else { continue }
            let holding = HouseholdHolding(digest: item.row.digest, stamp: item.row.header.stamp,
                                           keyID: HouseholdSealer.keyID(ofPayload: record.payload),
                                           changeTag: record.changeTag)
            setHolding(holding, name: record.name, shelf: me)
            pendingOwn.remove(record.name)
        }
        for name in outcome.removedNames {
            setHolding(nil, name: name, shelf: me)
            droppedNames.remove(name)
        }
        storageIsFull = outcome.failure == .storageFull
        if outcome.failure == .shelfGone, status == .active {
            status = .ownShelfGone
            shelves[me] = .gone(since: now)
        }
        if !outcome.conflicts.isEmpty {
            let own = HouseholdShelfChanges(member: me.bytes, state: .readable, changed: outcome.conflicts)
            _ = ingest(HouseholdFetchResult(own: own, others: []), now: now)
        }
        finishLeaving(now: now)
        isDirty = true
    }

    /// Once the `left` statements are on the shelf, the person has left: the key ring is forgotten.
    private mutating func finishLeaving(now: Date) {
        guard status == .leaving else { return }
        let mine = holdings[me] ?? [:]
        let unsent = rows.contains { name, row in
            row.header.kind.known == .roster && row.author == me && mine[name]?.digest != row.digest
                && roster.view.validStatements.contains(row.header.item)
        }
        guard !unsent else { return }
        status = .left(at: now)
        ring.forgetAll()
    }

    /// When this person's shelf may be deleted by their own phone: 30 days after they left.
    public func ownShelfDeletionIsDue(now: Date) -> Bool {
        guard case .left(let at) = status else { return false }
        return now.timeIntervalSince(at) >= HouseholdBounds.leaverShelfSeconds
    }

    // MARK: - What belongs on the shelf

    /// The key a row is sealed under. A roster statement is sealed under the newest key that existed
    /// when it was made, so someone who is being taken out can still read that they were; a wrap under
    /// the newest key older than the one it carries, so the phone it is for can open the record;
    /// everything else under the key that may seal new rows.
    func sealingKey(for row: HouseholdLastingRow) -> HouseholdKey? {
        let oldest = ring.keys.values.min { $1.certificate.isNewer(than: $0.certificate) }
        switch row.header.kind.known {
        case .roster:
            return ring.newestKey { $0.madeAt <= row.header.stamp } ?? oldest
        case .keyWrap:
            guard let wrap = try? HouseholdKeyWrap.decode(row.body) else { return writeKey }
            return ring.newestKey { $0.madeAt < wrap.certificate.madeAt } ?? oldest
        default:
            return status == .leaving ? oldest : writeKey
        }
    }

    private mutating func wantedOnOwnShelf(now: Date) -> [String: HouseholdLastingRow] {
        var own: [String: HouseholdLastingRow] = [:]
        var kept: [String: HouseholdLastingRow] = [:]
        let mine = holdings[me] ?? [:]
        let view = roster.view
        for (name, row) in rows where isOn(row.header.kind) {
            switch row.header.kind.known {
            case .roster:
                if view.validStatements.contains(row.header.item) { own[name] = row }
            case .keyWrap:
                if row.author == me, wrapIsForCurrentDevice(row) { own[name] = row }
            default:
                if status == .leaving { continue }
                if row.author == me || (row.author == nil && (mine[name] != nil || pendingOwn.contains(name))) {
                    own[name] = row
                } else if shouldKeep(name: name, row: row, now: now) {
                    kept[name] = row
                }
            }
        }
        let room = max(0, HouseholdBounds.maxRowsPerShelf - own.count)
        for name in kept.keys.sorted().prefix(room) {
            own[name] = kept[name]
        }
        return own
    }

    private func wrapIsForCurrentDevice(_ row: HouseholdLastingRow) -> Bool {
        guard let wrap = try? HouseholdKeyWrap.decode(row.body) else { return false }
        return roster.view.isCurrent(device: wrap.recipient)
    }

    /// Whether this phone keeps someone else's row on its own shelf: the row's own shelf is gone or
    /// its author is out, and this member is the keeper every phone picks, or holds a better copy
    /// than any shelf shows, or the row has been on no shelf for 14 days.
    private mutating func shouldKeep(name: String, row: HouseholdLastingRow, now: Date) -> Bool {
        guard rank(row).standing > 0, !isRemovedByOthers(name: name, row: row) else { return false }
        let view = roster.view
        if let author = row.author, view.isCurrent(author), shelves[author] == .readable { return false }
        var isHeldElsewhere = false
        var worseCopyShows = false
        for member in otherMembers {
            guard shelves[member] == .readable, let holding = holdings[member]?[name] else { continue }
            if holding.digest == row.digest { isHeldElsewhere = true } else if holding.digest != nil { worseCopyShows = true }
        }
        let isKeeper = keeper(of: name) == me
        if isHeldElsewhere {
            orphanSince[name] = nil
            return isKeeper
        }
        if isKeeper || worseCopyShows { return true }
        let since = orphanSince[name] ?? now
        orphanSince[name] = since
        return now.timeIntervalSince(since) >= HouseholdBounds.orphanKeepSeconds
    }

    /// The member every phone picks to keep a row: the lowest digest of the record's name with each
    /// current member's id.
    func keeper(of name: String) -> HouseholdMemberID? {
        let purpose = FernletCryptoPurpose.Hash.householdKeeperV1
        return roster.view.currentMembers.min { lhs, rhs in
            HouseholdDigest.full(purpose, [Data(name.utf8), lhs.bytes])
                .lexicographicallyPrecedes(HouseholdDigest.full(purpose, [Data(name.utf8), rhs.bytes]))
        }
    }

    /// The record names to take off this shelf: rows this phone holds and no longer wants there, and
    /// rows it dropped. A record it cannot open, or does not hold, is left alone.
    private func removals(wanted: [String: HouseholdLastingRow], mine: [String: HouseholdHolding]) -> [String] {
        var out: [String] = []
        for name in mine.keys.sorted() where wanted[name] == nil {
            guard mine[name]?.digest != nil else { continue }
            if let row = rows[name] {
                if isOn(row.header.kind) { out.append(name) }
            } else if droppedNames.contains(name) {
                out.append(name)
            }
        }
        return Array(out.prefix(HouseholdReplica.outboxBatch))
    }

    /// Drops removed and cleared joint rows that are 60 days old, unless some shelf, readable or
    /// merely missing, still holds an older row for the item (plan section 2, "Bounds": "A person
    /// away for months therefore revives nothing").
    private mutating func dropOldRemovals(now: Date) {
        for (name, row) in rows where row.author == nil && row.header.state != .live {
            guard now.timeIntervalSince(row.header.stamp.date) >= HouseholdBounds.removalKeepSeconds else { continue }
            let blocked = holdings.contains { shelf, held in
                guard shelf != me, let holding = held[name] else { return false }
                guard let stamp = holding.stamp else { return true }
                return stamp < row.header.stamp
            }
            guard !blocked else { continue }
            rows[name] = nil
            dirtyRows.insert(name)
            droppedNames.insert(name)
            pendingOwn.remove(name)
        }
    }
}
