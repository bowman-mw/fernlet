// HouseholdReplica+Ingest.swift
// FernletHousehold
//
// Taking in what a carrier fetched. Any order, any loss, any repeat: the roster of a whole reading
// is applied before its rows (the household plan, section 2: "Every refresh first re-reads the
// roster and key ring"), and a record this phone cannot use yet (no key for it, an author the roster
// does not know, a stamp more than a day ahead) waits as it arrived and is tried again at every
// reading, instead of being dropped.

import FernletDomainModel
import Foundation

/// What one reading changed.
public nonisolated struct HouseholdIngestReport: Equatable, Sendable {
    /// Rows taken as the best copy under their name.
    public var rowsTaken = 0
    /// Records that did not open, did not parse, or were not what their name says.
    public var recordsRefused = 0
    /// Records waiting for a key or for the roster to know their author.
    public var recordsWaiting = 0
    /// Rows waiting for their time.
    public var rowsHeld = 0
    /// Photos that came with rows that were taken, by the digest their row carries.
    public var photos: [Data: Data] = [:]
}

extension HouseholdReplica {
    /// A record that opened to a row.
    struct Opened {
        let shelf: HouseholdMemberID
        let record: HouseholdSealedRecord
        let row: HouseholdLastingRow
        let photo: Data?
    }

    /// The most records of one shelf that may wait.
    static let maxWaitingPerShelf = 256

    /// Takes in one reading, and tries again everything that was waiting.
    public mutating func ingest(_ result: HouseholdFetchResult, now: Date) -> HouseholdIngestReport {
        var report = HouseholdIngestReport()
        guard status.isIn || status == .leaving else { return report }
        skipped = []
        noteAbsence(now: now)
        var opened = openWaiting(report: &report)
        for changes in [result.own] + result.others {
            guard let shelf = HouseholdMemberID(changes.member) else { continue }
            guard note(changes, shelf: shelf, now: now) else { continue }
            for record in changes.changed.prefix(HouseholdBounds.maxRowsPerShelf) {
                open(record, shelf: shelf, into: &opened, report: &report)
            }
        }
        apply(opened, now: now, report: &report)
        settleStanding(after: result, now: now)
        if let access = result.ownAccess, !access.isEmpty, access.count <= HouseholdBounds.maxAccessBytes,
           access != roster.view.access(for: me) {
            accessToAnnounce = access
        } else {
            accessToAnnounce = nil
        }
        isDirty = true
        return report
    }

    /// Tries the waiting records again, after a key arrived.
    public mutating func reopenWaiting(now: Date) -> HouseholdIngestReport {
        var report = HouseholdIngestReport()
        let opened = openWaiting(report: &report)
        apply(opened, now: now, report: &report)
        isDirty = true
        return report
    }

    /// How many records are waiting for a key, for the roster, or for their time.
    public var waitingCount: Int {
        unopened.values.reduce(0) { $0 + $1.count }
    }

    private mutating func openWaiting(report: inout HouseholdIngestReport) -> [Opened] {
        var opened: [Opened] = []
        let waiting = unopened
        unopened = [:]
        for (shelf, records) in waiting {
            for record in records.values {
                open(record, shelf: shelf, into: &opened, report: &report)
            }
        }
        return opened
    }

    /// Notes a shelf's state and what it no longer holds. Returns whether its records can be read.
    private mutating func note(_ changes: HouseholdShelfChanges, shelf: HouseholdMemberID, now: Date) -> Bool {
        switch changes.state {
        case .unreachable:
            return false
        case .gone:
            if case .gone = shelves[shelf] { return false }
            shelves[shelf] = .gone(since: now)
            if shelf == me {
                // Everything of this person's own goes up again once they share again, not only
                // what was unsent: remember the joint rows this shelf carried.
                for name in (holdings[me] ?? [:]).keys {
                    if rows[name]?.author == nil, rows[name] != nil { pendingOwn.insert(name) }
                    setHolding(nil, name: name, shelf: me)
                }
                recreateOwnShelf = false
                if status == .active { status = .ownShelfGone }
            }
            return false
        case .readable:
            shelves[shelf] = .readable
            if shelf == me, status == .ownShelfGone {
                status = .active
                recreateOwnShelf = false
            }
        }
        var absent = changes.removedNames
        if changes.isComplete {
            let present = Set(changes.changed.map(\.name))
            absent += (holdings[shelf] ?? [:]).keys.filter { !present.contains($0) }
        }
        for name in absent {
            setHolding(nil, name: name, shelf: shelf)
            unopened[shelf]?[name] = nil
        }
        return true
    }

    /// Opens one sealed record, or sets it aside for a key this phone does not hold yet.
    private mutating func open(_ record: HouseholdSealedRecord, shelf: HouseholdMemberID,
                               into opened: inout [Opened], report: inout HouseholdIngestReport) {
        guard let keyID = HouseholdSealer.keyID(ofPayload: record.payload) else {
            report.recordsRefused += 1
            return
        }
        var holding = HouseholdHolding(digest: nil, stamp: nil, keyID: keyID, changeTag: record.changeTag)
        guard let key = ring.keys[keyID] else {
            if remember(holding, name: record.name, shelf: shelf), wait(record, shelf: shelf) {
                report.recordsWaiting += 1
            }
            return
        }
        guard let bytes = try? HouseholdSealer.open(record.payload, name: record.name, shelf: shelf,
                                                    household: household, key: key),
              let row = try? HouseholdLastingRow.decode(bytes),
              row.header.household == household, namer.name(for: row) == record.name else {
            report.recordsRefused += 1
            return
        }
        holding.digest = row.digest
        holding.stamp = row.header.stamp
        guard remember(holding, name: record.name, shelf: shelf) else { return }
        var photo: Data?
        if let sealed = record.photo, let digest = row.header.photoDigest, isOn(row.header.kind),
           let plain = try? HouseholdSealer.openPhoto(sealed, name: record.name, shelf: shelf,
                                                      household: household, key: key),
           HouseholdSealer.photoDigest(plain) == digest {
            photo = plain
        }
        opened.append(Opened(shelf: shelf, record: record, row: row, photo: photo))
    }

    /// Keeps a record as it arrived, to try again at the next reading. Bounded for each shelf and
    /// over all, so junk on one shelf cannot push out what is waiting from another.
    @discardableResult
    private mutating func wait(_ record: HouseholdSealedRecord, shelf: HouseholdMemberID) -> Bool {
        let onShelf = unopened[shelf] ?? [:]
        if onShelf[record.name] == nil {
            guard onShelf.count < HouseholdReplica.maxWaitingPerShelf,
                  waitingCount < HouseholdBounds.maxUnopenedRecords else { return false }
        }
        unopened[shelf, default: [:]][record.name] = record
        return true
    }

    /// Records what a shelf holds under a name, within the shelf's bound.
    private mutating func remember(_ holding: HouseholdHolding, name: String, shelf: HouseholdMemberID) -> Bool {
        let shelfHoldings = holdings[shelf] ?? [:]
        guard shelfHoldings[name] != nil || shelfHoldings.count < HouseholdBounds.maxRowsPerShelf else { return false }
        setHolding(holding, name: name, shelf: shelf)
        return true
    }

    /// Applies opened rows: the roster statements among them first, then every row.
    private mutating func apply(_ opened: [Opened], now: Date, report: inout HouseholdIngestReport) {
        var statements: [HouseholdStatement] = []
        for item in opened {
            guard case .authored(let row) = item.row, row.header.kind.known == .roster,
                  !row.header.stamp.isHeld(at: now), let statement = HouseholdStatement(row: row) else { continue }
            statements.append(statement)
        }
        roster.insert(statements)
        for item in opened {
            consider(item, now: now, report: &report)
        }
        noteOwnStanding(now: now)
    }

    /// Takes one opened row if it may be taken and beats what is held; lets it wait if its time or
    /// its author's place in the roster has not come.
    private mutating func consider(_ item: Opened, now: Date, report: inout HouseholdIngestReport) {
        let header = item.row.header
        // A part switched off: the row was opened far enough to see its kind, and is dropped. This is
        // never a removal: the shelf still holds it, and switching the part on reads it again.
        guard isOn(header.kind) else { return }
        if header.kind.known?.mergeRule == .dayFlag {
            guard header.stamp.isDayFlag, header.stamp.date.timeIntervalSince(now) <= HouseholdBounds.stampHoldSeconds else {
                report.recordsRefused += 1
                return
            }
        } else if header.stamp.isHeld(at: now) {
            if wait(item.record, shelf: item.shelf) { report.rowsHeld += 1 }
            return
        }
        if header.kind.known == .roster {
            guard roster.statements[header.item] != nil else { return }
        } else if rank(item.row).standing < 2 {
            // By a phone the roster does not know (yet), or stamped after its phone went (plan
            // section 4: "drops anything on it stamped after the statement"). It waits: a roster
            // statement still on its way, or the person coming back, may change that.
            if wait(item.record, shelf: item.shelf) { report.recordsWaiting += 1 }
            return
        }
        guard mayComeFrom(item.shelf, item.row, name: item.record.name) else { return }
        if header.kind.known?.mergeRule != .dayFlag { clock.observe(header.stamp) }
        if store(item.row, name: item.record.name) { report.rowsTaken += 1 }
        // The photo of a row that is held is kept whether or not the row is new here: a newcomer
        // was handed the rows in person and gets the photos from the shelves.
        if let photo = item.photo, let digest = header.photoDigest, rows[item.record.name]?.bytes == item.row.bytes {
            report.photos[digest] = photo
        }
    }

    /// What may be taken from whose shelf. From the shelf of someone who is in, or this person's
    /// own: anything. From the shelf of someone who is out (its last reading): roster statements,
    /// which the roster judges by itself, and otherwise only rows under names this phone does not
    /// hold yet, so an old key cannot change what the household already has. A joint row carries no
    /// author, so one from such a shelf must also be stamped before its owner went.
    private func mayComeFrom(_ shelf: HouseholdMemberID, _ row: HouseholdLastingRow, name: String) -> Bool {
        let view = roster.view
        if shelf == me || view.isCurrent(shelf) || row.header.kind.known == .roster { return true }
        guard rows[name] == nil else { return false }
        guard case .joint = row else { return true }
        guard let wentAt = view.wentAt(shelf) else { return false }
        return row.header.stamp <= wentAt
    }

    /// After the roster of a reading is in: is this phone still in?
    private mutating func noteOwnStanding(now: Date) {
        if roster.view.isCurrent(device: device.signing, of: me) {
            wasIn = true
            return
        }
        guard status.isIn, wasIn else { return }
        status = .takenOut(at: now)
        ring.forgetAll()
    }

    /// A phone that had no reading for 60 days may hold rows the others removed and have since
    /// dropped the removal of. Before it writes anything it asks every shelf for everything.
    private mutating func noteAbsence(now: Date) {
        guard let lastReadAt, now.timeIntervalSince(lastReadAt) >= HouseholdBounds.removalKeepSeconds else { return }
        needsEverything = true
    }

    /// After a reading: which departed shelves have had their last reading, whether this phone has
    /// caught up after a long absence, and whether every other shelf is gone at once (plan section
    /// 4: "finds every share gone: it stops publishing and keeping, looks again a day later ... and
    /// then asks: Leave, or keep waiting. It never leaves by itself ... One share gone means nothing;
    /// a network error means nothing").
    private mutating func settleStanding(after result: HouseholdFetchResult, now: Date) {
        let view = roster.view
        for changes in result.others where changes.state == .readable && !changes.moreComing {
            guard let shelf = HouseholdMemberID(changes.member) else { continue }
            if view.isCurrent(shelf) {
                finalRead.remove(shelf)
            } else {
                finalRead.insert(shelf)
                unopened[shelf] = nil
            }
        }
        noteCaughtUp(result, now: now)
        // In a household of two, one share is every share: it means only that the other person's
        // shelf is gone. Nothing is asked and the household goes on.
        let others = otherMembers
        let allGone = others.count >= 2 && others.allSatisfy { member in
            if case .gone = shelves[member] { return true }
            return false
        }
        switch status {
        case .active where allGone:
            status = .suspended(since: now)
        case .suspended(let since):
            if !allGone {
                status = .active
            } else if now.timeIntervalSince(since) >= HouseholdBounds.allGoneSeconds {
                status = .askingToLeave(since: now)
            }
        case .askingToLeave where !allGone:
            status = .active
        default:
            break
        }
    }

    /// Notes a reading that reached this person's shelf and every other shelf asked for. If it was a
    /// whole reading, it ends a long absence: joint rows that no shelf shows any more are dropped
    /// (the others removed them and have since dropped the removal), so this phone revives nothing.
    private mutating func noteCaughtUp(_ result: HouseholdFetchResult, now: Date) {
        let readAll = result.own.state == .readable && result.others.allSatisfy { $0.state == .readable }
        guard readAll else { return }
        let wasWhole = result.own.isComplete && result.others.allSatisfy(\.isComplete)
        let wasAway = lastReadAt.map { now.timeIntervalSince($0) >= HouseholdBounds.removalKeepSeconds } ?? false
        if wasAway {
            guard wasWhole else { return }
            dropJointRowsNoShelfShows(now: now)
        }
        if wasWhole { needsEverything = false }
        lastReadAt = now
    }

    private mutating func dropJointRowsNoShelfShows(now: Date) {
        for (name, row) in rows where row.author == nil {
            let isRecentEdit = pendingOwn.contains(name)
                && now.timeIntervalSince(row.header.stamp.date) < HouseholdBounds.removalKeepSeconds
            guard !isRecentEdit, !holdings.contains(where: { $0.value[name] != nil }) else { continue }
            rows[name] = nil
            dirtyRows.insert(name)
            pendingOwn.remove(name)
        }
    }
}
