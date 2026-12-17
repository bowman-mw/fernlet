// HouseholdReplica+Outbox.swift
// FernletHousehold
//
// What belongs on this person's own shelf, and so what a refresh writes and takes off it:
//   - every roster statement that counts (plan section 2: "Every phone repeats all roster statements
//     on its own shelf, so someone's leaving is still seen after their shelf is gone");
//   - every row this person owns, and every wrap they made for a phone that is in;
//   - every joint row this phone wrote (one that somebody's newer row has overtaken is left as it
//     is: it loses on every phone anyway, and rewriting it would make eight phones answer one edit);
//   - rows it keeps for people who are out or whose shelf is gone (plan section 5, "Keeping").
// Rows are sealed here, when they are uploaded, so an edit made offline before a key change goes up
// under the new key.
//
// EDITS AND ECHOES (plan section 2, "Echoes"). A reading may make this phone write. Such rows come
// out marked apart from the person's own edits, in two kinds, because the carrier's driver delays
// them so eight open phones do not all answer at once: rows that belong on every phone's shelf
// (repeated roster statements, a day flag's repeat), compared with this phone's own shelf only and
// never dropped because another phone has them; and rows of which one copy is enough (kept rows, key
// wraps), which are looked at again each time and dropped if another phone did it. Taking in the
// same rows twice writes nothing, so it always ends.

import FernletCrypto
import FernletDomainModel
import Foundation

/// Why a row is being written to this person's shelf.
public nonisolated enum HouseholdOutboxReason: Equatable, Sendable {
    /// The person edited something.
    case edit
    /// Something read belongs on every phone's shelf: a roster statement, a day flag's repeat.
    case everyShelf
    /// Something read needs one copy somewhere: a kept row, a key wrap.
    case once
}

/// What a refresh may send.
public nonisolated enum HouseholdSending: Equatable, Sendable {
    /// The person's edits and every echo.
    case everything
    /// The person's edits, and each echo whose wait is over (`HouseholdReplica+Echoes.swift`).
    case dueEchoes
    /// The person's edits only. Echoes wait.
    case editsOnly
}

/// One row to write to this person's shelf.
public nonisolated struct HouseholdOutboxItem: Equatable, Sendable {
    /// The record's name.
    public let name: String
    /// The row.
    public let row: HouseholdLastingRow
    /// Whether the person edited it or this phone is answering something it read.
    public let reason: HouseholdOutboxReason
    /// The carrier's version mark of the copy being replaced.
    public let changeTag: String?
}

/// What one refresh writes to and takes off this person's shelf.
public nonisolated struct HouseholdOutbox: Equatable, Sendable {
    /// Rows to write, those without a photo first.
    public var items: [HouseholdOutboxItem] = []
    /// Record names to take off the shelf.
    public var removals: [String] = []
    /// `true` when the person's own edits are waiting and no key may seal them: this phone makes one
    /// at once.
    public var needsKey = false

    /// Whether there is nothing to do.
    public var isEmpty: Bool { items.isEmpty && removals.isEmpty }
}

extension HouseholdReplica {
    /// The most rows one save carries.
    static let outboxBatch = 200

    /// What the carrier should arrange and read: who may read this person's shelf, and whose shelves
    /// to read. Someone this phone learned less than a day ago had gone still reads every shelf for
    /// that day, so that their phone can read that it was taken out; someone who is out is read once
    /// more and then never again. Someone this person blocked reads nothing of theirs.
    public func transportPlan(now: Date) -> HouseholdTransportPlan {
        let view = roster.view
        let justGone = view.everMembers.filter { member in
            guard member != me, !view.isCurrent(member) else { return false }
            // No note yet: this phone signed the going itself and has not read since. Its next
            // reading starts the day, on its own clock and never on the statement's stamp.
            guard let learned = learnedGone[member] else { return true }
            return now.timeIntervalSince(learned) < HouseholdBounds.allGoneSeconds
        }
        let readers = (otherMembers + justGone).filter { !blocked.contains($0) }
            .map { HouseholdShelfPeer(member: $0.bytes, access: view.access(for: $0)) }
        guard status.isIn || status == .leaving || isReadingOn(now: now) else {
            // Out: read nobody. This person's own shelf stays as it is, with nothing new, so the
            // others can read it once more; it is deleted 30 days after they went.
            return HouseholdTransportPlan(ownMember: me.bytes, readers: readers, shelves: [],
                                          deleteOwnShelf: ownShelfDeletionIsDue(now: now),
                                          ownZones: ownZoneNames, ownAccess: view.access(for: me),
                                          barred: barredPeers, isOut: true)
        }
        let departed = view.everMembers.filter { !view.isCurrent($0) && !finalRead.contains($0) && $0 != me }
        let shelves = (otherMembers + departed).map { HouseholdShelfPeer(member: $0.bytes, access: view.access(for: $0)) }
        return HouseholdTransportPlan(ownMember: me.bytes, readers: readers, shelves: shelves,
                                      recreateOwnShelf: recreateOwnShelf,
                                      needsEverything: needsEverything || isBackFromAbsence(now: now),
                                      needsOwnShelfWhole: ownShelfIsStale,
                                      ownZones: ownZoneNames, ownAccess: view.access(for: me),
                                      rotationIsDue: justGone.isEmpty && view.goingCount > 0, barred: barredPeers)
    }

    /// The people this person blocked, as a carrier is told of them.
    private var barredPeers: [HouseholdShelfPeer] {
        blocked.sorted().map { HouseholdShelfPeer(member: $0.bytes, access: roster.view.access(for: $0)) }
    }

    /// Whether this device may tell the carrier who reads its person's shelf: only while it is in
    /// by its own roster. A device that is still joining, or holds a roster it can read nothing in,
    /// would take everyone off. A device that is out stops reading, so its roster no longer moves:
    /// it would go on setting the readers of a shelf its person may still be using, or be using
    /// again. When a person goes, the readers stay as their device last arranged them, which is
    /// what the others need for their one more reading.
    ///
    /// And not while what it knows of its person's own shelf is a day or more old and another
    /// device of theirs is in: that device may have arranged the readers since, from a newer
    /// roster. It first reads the own shelf whole (`ownShelfIsStale`).
    public var arrangesReaders: Bool {
        roster.view.isCurrent(device: device.signing, of: me) && !ownShelfIsStale
    }

    /// What to write to and take off this person's shelf now. Also the moment old removals are
    /// dropped and rows on no shelf start their 14 days. With `.editsOnly`, echoes and tidying wait.
    public mutating func outbox(now: Date, sending: HouseholdSending = .everything) -> HouseholdOutbox {
        var out = HouseholdOutbox()
        finishLeavingIfNowhereToWrite(now: now)
        // The `left` statements may be on the shelf already: saved, and the process ended before that was
        // written down here. Reading the shelf shows them, and the leaving ends.
        finishLeaving(now: now)
        // Back after 60 days: nothing is written until every shelf has been read from the start.
        guard status == .active || status == .leaving, !isBackFromAbsence(now: now) else { return out }
        if status == .active { dropOldRemovals(now: now) }
        let wanted = wantedOnOwnShelf(now: now)
        let mine = holdings[me] ?? [:]
        for name in wanted.rows.keys.sorted() where !skipped.contains(name) {
            guard let entry = wanted.rows[name], mine[name]?.digest != entry.row.digest else { continue }
            // The wraps of a key whose own wait is over have waited with it.
            let isDue = echoIsDue(name, now: now)
                || (entry.row.header.kind.known == .keyWrap && echoIsDue(Self.keysEcho, now: now))
            guard sending == .everything || entry.reason == .edit || (sending == .dueEchoes && isDue) else { continue }
            guard sealingKey(for: entry.row) != nil else {
                if entry.reason == .edit { out.needsKey = true }
                continue
            }
            out.items.append(HouseholdOutboxItem(name: name, row: entry.row, reason: entry.reason,
                                                 changeTag: mine[name]?.changeTag))
        }
        out.items.sort { ($0.row.header.photoDigest == nil ? 0 : 1, $0.name) < ($1.row.header.photoDigest == nil ? 0 : 1, $1.name) }
        out.items = Array(out.items.prefix(HouseholdReplica.outboxBatch))
        if status == .active, sending == .everything || (sending == .dueEchoes && echoIsDue(Self.tidyingEcho, now: now)) {
            out.removals = removals(wanted: wanted, mine: mine)
        }
        return out
    }

    /// Leaves a row out of the outbox until the next reading: it could not be sealed (its photo is
    /// not held), and must not keep others from being sent.
    public mutating func skip(_ name: String) {
        skipped.insert(name)
    }

    /// Seals one outbox item for the carrier. `photo` is the photo's bytes when the row has one.
    public func seal(_ item: HouseholdOutboxItem, photo: Data?) throws(HouseholdCryptoError) -> HouseholdSealedRecord {
        guard let key = sealingKey(for: item.row) else { throw .noWriteKey }
        let payload = try HouseholdSealer.seal(item.row.bytes, name: item.name, shelf: me, household: household, key: key)
        var sealedPhoto: Data?
        if let digest = item.row.header.photoDigest {
            guard let photo, HouseholdSealer.photoDigest(photo) == digest else { throw .openFailed }
            sealedPhoto = try HouseholdSealer.sealPhoto(photo, name: item.name, shelf: me, household: household, key: key)
        }
        let kind = item.row.header.kind.known
        return HouseholdSealedRecord(name: item.name, payload: payload, photo: sealedPhoto, changeTag: item.changeTag,
                                     showsTheWay: kind == .roster || kind == .keyWrap)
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
            // Only what was sent is no longer waiting: the person may have edited it again meanwhile.
            if rows[record.name]?.digest == item.row.digest { pendingOwn.remove(record.name) }
            echoDue[record.name] = nil
        }
        for name in outcome.removedNames {
            setHolding(nil, name: name, shelf: me)
            droppedNames.remove(name)
        }
        storageIsFull = outcome.failure == .storageFull
        // Their iCloud is full, so the `left` has nowhere to go either: refused again a day after choosing, they have left
        // all the same. Told by this refusal and not by an earlier one: there may be room by now.
        if storageIsFull, status == .leaving, hasWaitedToLeave(now: now) { finishAsOut(now: now) }
        if outcome.failure == .shelfGone {
            shelves[me] = .gone(since: now)
            ownShelfWentAway()
            if status == .leaving {
                // Nowhere to write the `left`: the person has left all the same.
                finishAsOut(now: now)
            }
        }
        if !outcome.conflicts.isEmpty { mergeOwnConflicts(outcome.conflicts, now: now) }
        finishLeaving(now: now)
        isDirty = true
    }

    /// Once the `left` statements are on the shelf, the person has left: the key ring is forgotten.
    private mutating func finishLeaving(now: Date) {
        guard status == .leaving else { return }
        let mine = holdings[me] ?? [:]
        let unsent = rows.contains { name, row in
            row.header.kind.known == .roster && row.author == me && mine[name]?.digest != row.digest
                && roster.view.validStatements.contains(row.header.item) && !skipped.contains(name)
        }
        guard !unsent else { return }
        finishAsOut(now: now)
    }

    /// When this person's shelf may be deleted by their own device: 30 days after the person left or
    /// was taken out, which has the same effect as leaving.
    ///
    /// The shelf is the person's, not the device's, and a device that is out stops reading, so what
    /// it knows is old. So all of this has to hold: its roster shows the person out on every device;
    /// 30 days have passed since it went and since it learned the person had; nothing has been
    /// written to the shelf by another device since this one stopped (`ownShelfUsedByAnother`: the
    /// person stayed in, or came back, on it); and one reading of the shelf, made after those 30
    /// days, showed that. So the first opening after 30 days only looks, and a later one deletes.
    /// With several devices, the last to stop is the one that deletes.
    public func ownShelfDeletionIsDue(now: Date) -> Bool {
        guard personIsOut, !ownShelfUsedByAnother else { return false }
        switch status {
        case .left(let at), .takenOut(let at):
            let since = max(at, learnedGone[me] ?? at)
            let due = since.addingTimeInterval(HouseholdBounds.leaverShelfSeconds)
            guard now >= due, let checked = ownShelfCheckedAt else { return false }
            return checked >= due
        case .active, .ownShelfGone, .suspended, .askingToLeave, .leaving:
            return false
        }
    }

    /// Notes what a device that is out can still tell about its person's shelf without any key:
    /// whether a record on it changed that this device did not write. Then another device of the
    /// person is using the shelf, and this one never asks for it to be deleted.
    mutating func noteOwnShelfUse(_ own: HouseholdShelfChanges, now: Date) {
        guard own.state == .readable, !status.isIn, status != .leaving, !isReadingOn(now: now) else { return }
        let mine = holdings[me] ?? [:]
        let changedByAnother = own.changed.contains { mine[$0.name]?.changeTag != $0.changeTag }
        let removedByAnother = own.removedNames.contains { mine[$0] != nil }
        if changedByAnother || removedByAnother {
            ownShelfUsedByAnother = true
        } else if !own.moreComing {
            ownShelfCheckedAt = now
        }
        isDirty = true
    }

    /// The end of a leaving. If this device's roster still shows its person in (only this device was
    /// removed), it goes on reading for a day like a device that was taken out, so that it learns
    /// if the person ended up out after all (their other device removed itself at the same moment),
    /// and then forgets its keys. Otherwise the person has left, and the keys are forgotten now.
    mutating func finishAsOut(now: Date) {
        if roster.view.isCurrent(me) {
            status = .takenOut(at: now)
        } else {
            status = .left(at: now)
            ring.forgetAll()
        }
    }

    /// A person with no shelf of their own (no iCloud) has nowhere to write that they left. A day
    /// after choosing, they have left all the same: the statement stays in what this phone holds
    /// and can pass in person.
    private mutating func finishLeavingIfNowhereToWrite(now: Date) {
        guard status == .leaving, shelves[me] != .readable, hasWaitedToLeave(now: now) else { return }
        finishAsOut(now: now)
        isDirty = true
    }

    /// Whether a day has passed since the person chose to leave.
    private func hasWaitedToLeave(now: Date) -> Bool {
        guard let leavingSince else { return false }
        return now.timeIntervalSince(leavingSince) >= HouseholdBounds.allGoneSeconds
    }

    // MARK: - What belongs on the shelf

    /// The key a row is sealed under. A roster statement is sealed under the newest established key
    /// that existed when it was made, so someone who is being taken out can still read that they
    /// were; a wrap under the newest established key older than the one it carries, so the phone it
    /// is for can open the record; everything else under the key that may seal new rows.
    func sealingKey(for row: HouseholdLastingRow) -> HouseholdKey? {
        switch row.header.kind.known {
        case .roster where status == .active && HouseholdReplica.isLink(row):
            // How a shelf is reached is for those who are in, and for nobody who has gone: it goes under
            // the key that seals new rows, which a device that was shut gets as a wrap first.
            return writeKey
        case .roster:
            let established = establishedKeys()
            return newest(of: established) { $0.madeAt <= row.header.stamp } ?? oldest(of: established)
        case .keyWrap:
            let established = establishedKeys()
            guard let wrap = try? HouseholdKeyWrap.decode(row.body) else { return writeKey }
            return newest(of: established) { $0.madeAt < wrap.certificate.madeAt } ?? oldest(of: established)
        default:
            return status == .leaving ? oldest(of: establishedKeys()) : writeKey
        }
    }

    /// The held keys the household is known to use: those this phone made, those that seal something
    /// on the shelf of someone who is in or on this person's own, and the key that seals new rows. A
    /// key that only ever arrived from the shelf of someone who is out is not among them.
    private func establishedKeys() -> [HouseholdKey] {
        var ids = Set<HouseholdKeyID>()
        for (shelf, held) in holdings where shelf == me || roster.view.isCurrent(shelf) {
            for holding in held.values {
                if let keyID = holding.keyID { ids.insert(keyID) }
            }
        }
        if let writeKey { ids.insert(writeKey.certificate.id) }
        return ring.keys.values.filter { ids.contains($0.certificate.id) || $0.certificate.maker == device.signing }
    }

    /// Whether a row is a statement of how a shelf is reached.
    private static func isLink(_ row: HouseholdLastingRow) -> Bool {
        guard case .authored(let authored) = row, let statement = HouseholdStatement(row: authored) else { return false }
        if case .link = statement.content { return true }
        return false
    }

    private func newest(of keys: [HouseholdKey], where passes: (HouseholdKeyCertificate) -> Bool) -> HouseholdKey? {
        keys.filter { passes($0.certificate) }.max { $1.certificate.isNewer(than: $0.certificate) }
    }

    private func oldest(of keys: [HouseholdKey]) -> HouseholdKey? {
        keys.min { $1.certificate.isNewer(than: $0.certificate) }
    }

    /// What belongs on this person's shelf, why, and which records there are to be left as they are.
    struct Wanted {
        var rows: [String: (row: HouseholdLastingRow, reason: HouseholdOutboxReason)] = [:]
        var leftAlone: Set<String> = []
    }

    mutating func wantedOnOwnShelf(now: Date) -> Wanted {
        var wanted = Wanted()
        var kept: [String: HouseholdLastingRow] = [:]
        let view = roster.view
        let wrapsElsewhere = wrapsHeldByOthers()
        for (name, row) in rows where isOn(row.header.kind) {
            switch row.header.kind.known {
            case .roster:
                guard view.validStatements.contains(row.header.item) else { continue }
                let isOwn: Bool
                if case .authored(let authored) = row {
                    // A person who is leaving has nothing else to wait for: what their other device signed
                    // goes with it, or the leaving would never end.
                    isOwn = authored.device == device.signing || (status == .leaving && authored.author == me)
                } else {
                    isOwn = false
                }
                wanted.rows[name] = (row, isOwn ? .edit : .everyShelf)
            case .keyWrap:
                guard row.author == me else { continue }
                guard wantsOwnWrap(name: name, row: row, heldElsewhere: wrapsElsewhere) else { continue }
                // The wraps of a key this phone made go up with whatever is sealed under it: otherwise
                // nobody else could read that until this phone opens again. The key itself has waited
                // its turn already, unless the person's own edits needed it.
                let isOfOwnKey = (try? HouseholdKeyWrap.decode(row.body))?.certificate.maker == device.signing
                wanted.rows[name] = (row, isOfOwnKey ? .edit : .once)
            case .device:
                // Only this device puts its own row up. Another device's own row on the shelf is left as it
                // is: put back by anyone else after the shelf was made again, it would say a wiped device
                // had opened it.
                guard status != .leaving, case .authored(let authored) = row, authored.author == me else { continue }
                if authored.device == device.signing, !isByAPhoneThatIsOut(row) {
                    wanted.rows[name] = (row, .edit)
                } else if holdings[me]?[name] != nil {
                    wanted.leftAlone.insert(name)
                }
            default:
                guard status != .leaving else { continue }
                if row.author == me {
                    // A row a phone of this person that is out signed is never put on the shelf by
                    // this phone: what the shelf holds of it stays as it is until this phone has
                    // signed it again (`draftResigns`), and a copy that came from anywhere else
                    // (handed over, or on somebody's shelf) stays here. So nobody can get this phone
                    // to publish, as its person's own, a row signed by a phone somebody else added
                    // under their name: such a phone can only be in while this one is out, and a
                    // phone that is out writes nothing. A row another present device of this person
                    // signed goes up like its own (after Share again, whichever device is opened
                    // first puts back the rows of both).
                    if isByAPhoneThatIsOut(row) {
                        if holdings[me]?[name] != nil { wanted.leftAlone.insert(name) }
                        continue
                    }
                    wanted.rows[name] = (row, .edit)
                } else if row.author == nil, let reason = ownJointReason(name: name, row: row, now: now, wanted: &wanted) {
                    wanted.rows[name] = (row, reason)
                } else if !wanted.leftAlone.contains(name), shouldKeep(name: name, row: row, now: now) {
                    kept[name] = row
                }
            }
        }
        let room = max(0, HouseholdBounds.maxRowsPerShelf - wanted.rows.count - wanted.leftAlone.count)
        for name in kept.keys.sorted().prefix(room) {
            if let row = kept[name] { wanted.rows[name] = (row, .once) }
        }
        return wanted
    }

    /// Why a joint row goes on this shelf, or `nil` when it does not: the person just wrote it, or
    /// the shelf already has exactly it, or it is a day flag this shelf repeats. A copy on this shelf
    /// that somebody's newer row has overtaken is left alone, unless the newer row is an old removal:
    /// then the overtaken copy comes off, so that the removal can be dropped one day.
    private mutating func ownJointReason(name: String, row: HouseholdLastingRow, now: Date,
                                         wanted: inout Wanted) -> HouseholdOutboxReason? {
        if heldBackOwn.contains(name) {
            // An old unsent edit after a long absence, with no witness yet that the line still
            // exists: neither sent nor taken off.
            wanted.leftAlone.insert(name)
            return nil
        }
        if pendingOwn.contains(name) { return .edit }
        guard let mine = holdings[me]?[name] else { return nil }
        if mine.digest == row.digest { return .edit }
        if row.header.kind.known?.mergeRule == .dayFlag { return .everyShelf }
        let isOldRemoval = row.header.state != .live
            && now.timeIntervalSince(row.header.stamp.date) >= HouseholdBounds.removalKeepSeconds
        if isOldRemoval { return nil }
        if shouldKeep(name: name, row: row, now: now) { return .once }
        wanted.leftAlone.insert(name)
        return nil
    }

    /// Whether a wrap this phone made still belongs on its shelf. One that has not gone up yet is
    /// dropped when another phone's wrap of the same key for the same phone is already on a shelf.
    private mutating func wantsOwnWrap(name: String, row: HouseholdLastingRow, heldElsewhere: Set<HouseholdItemID>) -> Bool {
        guard wrapIsForCurrentDevice(row) else { return false }
        if holdings[me]?[name] != nil { return true }
        guard heldElsewhere.contains(row.header.item) else { return true }
        rows[name] = nil
        dirtyRows.insert(name)
        return false
    }

    /// The wrap items some other phone's wrap already covers on a shelf that can be read.
    private func wrapsHeldByOthers() -> Set<HouseholdItemID> {
        var covered = Set<HouseholdItemID>()
        for (name, row) in rows where row.header.kind.known == .keyWrap && row.author != me {
            guard vettedWrap(row) != nil else { continue }
            let onShelf = holdings.contains { shelf, held in
                shelves[shelf] == .readable && held[name]?.digest == row.digest
            }
            if onShelf { covered.insert(row.header.item) }
        }
        return covered
    }

    private func wrapIsForCurrentDevice(_ row: HouseholdLastingRow) -> Bool {
        guard let wrap = try? HouseholdKeyWrap.decode(row.body) else { return false }
        return roster.view.isCurrent(device: wrap.recipient)
    }

    /// Whether this phone keeps someone else's row on its own shelf: the row's own shelf is gone or
    /// its author is out, and this member is the keeper every phone picks, or holds a better copy
    /// than any shelf shows, or the row has been on no shelf for 14 days.
    private mutating func shouldKeep(name: String, row: HouseholdLastingRow, now: Date) -> Bool {
        guard rank(row).standing == 2, !isRemovedByOthers(name: name, row: row) else { return false }
        let view = roster.view
        if let author = row.author, view.isCurrent(author) {
            // The author is in. Their own shelf is where the row lives: keep it only if that shelf
            // has been read, is gone or no longer shows this row.
            guard let standing = shelves[author] else { return false }
            if standing == .readable, holdings[author]?[name]?.digest == row.digest { return false }
        } else if row.author == nil {
            // A joint row is kept only when some shelf is known to have held it.
            guard holdings.contains(where: { $0.key != me && $0.value[name] != nil }) else { return false }
        }
        var isHeldElsewhere = false
        var worseCopyShows = false
        for member in otherMembers {
            guard shelves[member] == .readable, let holding = holdings[member]?[name] else { continue }
            if holding.digest == row.digest {
                isHeldElsewhere = true
            } else if holding.digest != nil, row.author != nil {
                worseCopyShows = true
            }
        }
        // A copy this phone took at somebody's last reading, under a name it did not hold, may not
        // be the household's: another phone may hold the row as it was before the person went.
        // So this phone does not put it up as keeper. It waits twice as long as a row on no shelf
        // waits, which gives a phone that holds the household's copy the time to put that up
        // first; this phone then takes that copy instead.
        let isUnsure = provisional.contains(name)
        let isKeeper = keeper(of: name) == me && !isUnsure
        if isHeldElsewhere {
            orphanSince[name] = nil
            return isKeeper
        }
        // Already kept here and on no other shelf: it stays until the keeper everyone picks now
        // (a newcomer, perhaps) shows it on theirs.
        if isKeeper || (worseCopyShows && !isUnsure) || holdings[me]?[name]?.digest == row.digest { return true }
        let since = orphanSince[name] ?? now
        orphanSince[name] = since
        let wait = isUnsure ? 2 * HouseholdBounds.orphanKeepSeconds : HouseholdBounds.orphanKeepSeconds
        return now.timeIntervalSince(since) >= wait
    }

    /// The member every phone picks to keep a row: the lowest digest of the record's name with the
    /// id of each member who is in and whose own shelf has been read and is not gone.
    func keeper(of name: String) -> HouseholdMemberID? {
        let purpose = FernletCryptoPurpose.Hash.householdKeeperV1
        // Someone whose own shelf is gone, or who never had one (no iCloud), cannot keep anything.
        let able = roster.view.currentMembers.filter { $0 == me || shelves[$0] == .readable }
        return able.min { lhs, rhs in
            HouseholdDigest.full(purpose, [Data(name.utf8), lhs.bytes])
                .lexicographicallyPrecedes(HouseholdDigest.full(purpose, [Data(name.utf8), rhs.bytes]))
        }
    }

    /// The record names to take off this shelf: rows this phone holds and no longer wants there, and
    /// rows it dropped. A record it cannot open, or does not hold, is left alone.
    func removals(wanted: Wanted, mine: [String: HouseholdHolding]) -> [String] {
        var out: [String] = []
        for name in mine.keys.sorted() where wanted.rows[name] == nil && !wanted.leftAlone.contains(name) {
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
                // A cleared row carries the stamp of the row it cleared: that row, still on a shelf,
                // is older in the sense that matters and would come back.
                return stamp < row.header.stamp || (stamp == row.header.stamp && holding.digest != row.digest)
            }
            guard !blocked else { continue }
            rows[name] = nil
            dirtyRows.insert(name)
            droppedNames.insert(name)
            pendingOwn.remove(name)
        }
    }
}
