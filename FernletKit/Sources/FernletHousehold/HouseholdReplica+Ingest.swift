// HouseholdReplica+Ingest.swift
// FernletHousehold
//
// Taking in what a carrier fetched. Any order, any loss, any repeat: the roster and the keys of a
// whole reading are applied before its rows (plan section 2, "Every refresh first re-reads the
// roster and key ring"), and a record this phone cannot open yet waits for its key instead of being
// dropped.

import FernletDomainModel
import Foundation

/// What one reading changed.
public nonisolated struct HouseholdIngestReport: Equatable, Sendable {
    /// Rows taken as the best copy under their name.
    public var rowsTaken = 0
    /// Records that did not open, did not parse, or were not what their name says.
    public var recordsRefused = 0
    /// Records waiting for a key.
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
        let name: String
        let row: HouseholdLastingRow
        let photo: Data?
    }

    /// Takes in one reading.
    public mutating func ingest(_ result: HouseholdFetchResult, now: Date) -> HouseholdIngestReport {
        var report = HouseholdIngestReport()
        guard status.isIn else { return report }
        var opened: [Opened] = []
        for changes in [result.own] + result.others {
            guard let shelf = HouseholdMemberID(changes.member) else { continue }
            guard note(changes, shelf: shelf, now: now) else { continue }
            for record in changes.changed.prefix(HouseholdBounds.maxRowsPerShelf) {
                open(record, shelf: shelf, into: &opened, report: &report)
            }
        }
        apply(opened, now: now, report: &report)
        settleStanding(after: result, now: now)
        isDirty = true
        return report
    }

    /// Tries the waiting records again, after a key arrived.
    public mutating func reopenWaiting(now: Date) -> HouseholdIngestReport {
        var report = HouseholdIngestReport()
        var opened: [Opened] = []
        let waiting = unopened
        unopened = [:]
        for (shelf, records) in waiting {
            for record in records.values {
                open(record, shelf: shelf, into: &opened, report: &report)
            }
        }
        apply(opened, now: now, report: &report)
        releaseHeld(now: now, report: &report)
        isDirty = true
        return report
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
                for name in (holdings[me] ?? [:]).keys {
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
            setAside(record, shelf: shelf, holding: holding, report: &report)
            return
        }
        guard let bytes = try? HouseholdSealer.open(record.payload, name: record.name, household: household, key: key),
              let row = try? HouseholdLastingRow.decode(bytes),
              row.header.household == household, namer.name(for: row) == record.name else {
            report.recordsRefused += 1
            return
        }
        holding.digest = row.digest
        holding.stamp = row.header.stamp
        guard remember(holding, name: record.name, shelf: shelf) else { return }
        var photo: Data?
        if let sealed = record.photo, let digest = row.header.photoDigest,
           let plain = try? HouseholdSealer.openPhoto(sealed, name: record.name, household: household, key: key),
           HouseholdSealer.photoDigest(plain) == digest {
            photo = plain
        }
        opened.append(Opened(shelf: shelf, name: record.name, row: row, photo: photo))
    }

    private mutating func setAside(_ record: HouseholdSealedRecord, shelf: HouseholdMemberID,
                                   holding: HouseholdHolding, report: inout HouseholdIngestReport) {
        guard remember(holding, name: record.name, shelf: shelf) else { return }
        let waiting = unopened.values.reduce(0) { $0 + $1.count }
        guard waiting < HouseholdBounds.maxUnopenedRecords || unopened[shelf]?[record.name] != nil else { return }
        unopened[shelf, default: [:]][record.name] = record
        report.recordsWaiting += 1
    }

    /// Records what a shelf holds under a name, within the shelf's bound.
    private mutating func remember(_ holding: HouseholdHolding, name: String, shelf: HouseholdMemberID) -> Bool {
        let shelfHoldings = holdings[shelf] ?? [:]
        guard shelfHoldings[name] != nil || shelfHoldings.count < HouseholdBounds.maxRowsPerShelf else { return false }
        setHolding(holding, name: name, shelf: shelf)
        return true
    }

    /// Applies opened rows: roster statements and key certificates first, then everything.
    private mutating func apply(_ opened: [Opened], now: Date, report: inout HouseholdIngestReport) {
        var statements: [HouseholdStatement] = []
        for item in opened {
            guard case .authored(let row) = item.row, !item.row.header.stamp.isHeld(at: now) else { continue }
            if row.header.kind.known == .roster, let statement = HouseholdStatement(row: row) {
                statements.append(statement)
            }
            if row.header.kind.known == .keyWrap, let wrap = try? HouseholdKeyWrap.decode(row.body),
               wrap.certificate.household == household {
                ring.note(wrap.certificate)
            }
        }
        roster.insert(statements)
        for item in opened {
            consider(item, now: now, report: &report)
        }
        noteOwnStanding(now: now)
    }

    /// Takes one opened row if it may be taken and beats what is held.
    private mutating func consider(_ item: Opened, now: Date, report: inout HouseholdIngestReport) {
        let header = item.row.header
        guard isOn(header.kind), mayComeFrom(item.shelf, item.row) else { return }
        if header.kind.known?.mergeRule == .dayFlag {
            guard header.stamp.isDayFlag else {
                report.recordsRefused += 1
                return
            }
        } else if header.stamp.isHeld(at: now) {
            hold(item.row, name: item.name, report: &report)
            return
        } else {
            clock.observe(header.stamp)
        }
        guard store(item.row, name: item.name) else { return }
        report.rowsTaken += 1
        if let photo = item.photo, let digest = header.photoDigest {
            report.photos[digest] = photo
        }
    }

    /// A joint row carries no author, so where it was read from is all there is: one read from the
    /// shelf of someone who is out, stamped after they went, is not taken (plan section 4, "drops
    /// anything on it stamped after the statement").
    private func mayComeFrom(_ shelf: HouseholdMemberID, _ row: HouseholdLastingRow) -> Bool {
        guard case .joint = row, shelf != me else { return true }
        let view = roster.view
        if view.isCurrent(shelf) { return true }
        let ends = view.memberships.filter { $0.member == shelf }.compactMap(\.endedAt)
        guard let lastEnd = ends.max() else { return false }
        return row.header.stamp <= lastEnd
    }

    private mutating func hold(_ row: HouseholdLastingRow, name: String, report: inout HouseholdIngestReport) {
        if let waiting = held[name] {
            guard beats(row, waiting) else { return }
        } else {
            guard held.count < HouseholdBounds.maxHeldRows else { return }
        }
        held[name] = row
        report.rowsHeld += 1
    }

    /// Applies held rows whose time has come.
    mutating func releaseHeld(now: Date, report: inout HouseholdIngestReport) {
        for (name, row) in held where !row.header.stamp.isHeld(at: now) {
            held[name] = nil
            if case .authored(let authored) = row, authored.header.kind.known == .roster,
               let statement = HouseholdStatement(row: authored) {
                roster.insert([statement])
            }
            clock.observe(row.header.stamp)
            if store(row, name: name) { report.rowsTaken += 1 }
        }
    }

    /// After the roster of a reading is in: is this phone still in?
    private mutating func noteOwnStanding(now: Date) {
        let view = roster.view
        guard status.isIn, view.memberships.contains(where: { $0.keys.signing == device.signing }) else { return }
        guard !view.isCurrent(device: device.signing) else { return }
        status = .takenOut(at: now)
        ring.forgetAll()
    }

    /// After a reading: which departed shelves have had their last reading, and whether every other
    /// shelf is gone at once (plan section 4: "finds every share gone ... looks again a day later ...
    /// One share gone means nothing; a network error means nothing").
    private mutating func settleStanding(after result: HouseholdFetchResult, now: Date) {
        let view = roster.view
        for changes in result.others where changes.state == .readable {
            guard let shelf = HouseholdMemberID(changes.member) else { continue }
            if view.isCurrent(shelf) { finalRead.remove(shelf) } else { finalRead.insert(shelf) }
        }
        if result.own.isComplete, result.others.allSatisfy(\.isComplete), unopened.values.allSatisfy(\.isEmpty) {
            needsEverything = false
        }
        let others = otherMembers
        let allGone = !others.isEmpty && others.allSatisfy { member in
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
                status = .takenOut(at: now)
                ring.forgetAll()
            }
        default:
            break
        }
    }
}
