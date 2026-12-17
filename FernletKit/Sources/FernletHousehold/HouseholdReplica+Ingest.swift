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
        // R2: bounded by the shelves asked for.
        for changes in [result.own] + result.others { noteCarrierDate(changes.newestDate) }
        settleTakenOut(now: now)
        noteOwnShelfUse(result.own, now: now)
        guard status.isIn || status == .leaving || isReadingOn(now: now) else { return report }
        wasShutBeforeThisReading = lastReadAt.map { now.timeIntervalSince($0) >= HouseholdBounds.allGoneSeconds } ?? false
        wasStaleBeforeThisReading = ownShelfIsStale
        noteOwnShelfFreshness(result.own)
        skipped = []
        if isBackFromAbsence(now: now) { needsEverything = true }
        let turnedAwayBefore = turnedAwayWaiting
        turnedAwayWaiting = false
        let alreadyFinal = finalRead
        firstSightOnOwnShelf = []
        heldOnOwnShelfBefore = [:]
        var opened = openWaiting(report: &report)
        for changes in [result.own] + result.others {
            guard let shelf = HouseholdMemberID(changes.member) else { continue }
            guard note(changes, shelf: shelf, now: now) else { continue }
            for record in changes.changed.prefix(HouseholdBounds.maxRowsPerShelf) {
                open(record, shelf: shelf, into: &opened, report: &report)
            }
        }
        apply(opened, now: now, report: &report)
        releaseHandedAhead(now: now)
        settleStanding(after: result, alreadyFinal: alreadyFinal, now: now)
        settleFormerPhones(after: result, now: now)
        settleTurnedAway(result, before: turnedAwayBefore, now: now)
        // Said whenever it differs from what THIS device last said, not from what the roster shows: a
        // statement that a wrong clock dated later must not make a device say the same thing at every
        // reading, and each device's word has to be on record when another of the person's is lost.
        if let access = result.ownAccess, !access.isEmpty, access.count <= HouseholdBounds.maxAccessBytes,
           access != accessThisDeviceSaid {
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
        firstSightOnOwnShelf = []
        heldOnOwnShelfBefore = [:]
        let opened = openWaiting(report: &report)
        apply(opened, now: now, report: &report)
        isDirty = true
        return report
    }

    /// Merges the copies of this person's own records that a save found already on the shelf (a
    /// second phone of theirs wrote them). Nothing about any other shelf is concluded from it.
    mutating func mergeOwnConflicts(_ records: [HouseholdSealedRecord], now: Date) {
        var report = HouseholdIngestReport()
        heldOnOwnShelfBefore = [:]
        var opened: [Opened] = []
        for record in records.prefix(HouseholdBounds.maxRowsPerShelf) {
            open(record, shelf: me, into: &opened, report: &report)
        }
        apply(opened, now: now, report: &report)
        isDirty = true
    }

    /// How many records are waiting for a key, for the roster, or for their time.
    public var waitingCount: Int {
        unopened.values.reduce(0) { $0 + $1.count }
    }

    /// Whether this phone has had no reading for 60 days. Until it has read every shelf it can from
    /// the start, it writes nothing: it may hold lines the others removed long ago.
    public func isBackFromAbsence(now: Date) -> Bool {
        guard let lastReadAt else { return false }
        return now.timeIntervalSince(lastReadAt) >= HouseholdBounds.removalKeepSeconds
    }

    /// Whether a phone that was taken out is still in the day in which it goes on reading.
    func isReadingOn(now: Date) -> Bool {
        guard case .takenOut(let at) = status else { return false }
        return now.timeIntervalSince(at) < HouseholdBounds.allGoneSeconds
    }

    /// A day after this phone was taken out, with nothing having said otherwise, it forgets its keys.
    mutating func settleTakenOut(now: Date) {
        guard case .takenOut = status, !isReadingOn(now: now), !ring.keys.isEmpty else { return }
        ring.forgetAll()
        isDirty = true
    }

    private mutating func openWaiting(report: inout HouseholdIngestReport) -> [Opened] {
        var opened: [Opened] = []
        let waiting = unopened
        unopened = [:]
        // Every waiting record is looked at again now, so what is held for its time is told afresh.
        heldForTime = [:]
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
            if shelf == me { ownShelfWentAway() }
            return false
        case .readable:
            shelves[shelf] = .readable
            if shelf == me, status == .ownShelfGone {
                status = .active
                // Made again here, or by the person's other device, which may have left every share
                // when it deleted everything: what was noted about the others being gone says nothing.
                sharedAgainAt = now
                if !recreateOwnShelf { dropGoneNotes() }
                recreateOwnShelf = false
            }
        }
        var absent = changes.removedNames
        if changes.isComplete {
            let present = Set(changes.changed.map(\.name)).union(changes.namesInEarlierParts)
            absent += (holdings[shelf] ?? [:]).keys.filter { !present.contains($0) }
        }
        for name in absent {
            setHolding(nil, name: name, shelf: shelf)
            unopened[shelf]?[name] = nil
        }
        return true
    }

    /// This person's own shelf is gone, whether a reading or a save found it so. Everything of their
    /// own goes up again once they share again, not only what was unsent: nothing is taken to be on
    /// the shelf any more, and the joint rows it carried are remembered.
    mutating func ownShelfWentAway() {
        for name in (holdings[me] ?? [:]).keys {
            if rows[name]?.author == nil, rows[name] != nil { pendingOwn.insert(name) }
            setHolding(nil, name: name, shelf: me)
        }
        recreateOwnShelf = false
        // Also when the phone was already waiting because every other shelf was gone (the person's
        // other device used Delete Everything: the shares went first, then the shelf). Its own shelf
        // being gone is the thing the person can do something about, so that is what it says.
        switch status {
        case .active, .suspended, .askingToLeave: status = .ownShelfGone
        case .ownShelfGone, .leaving, .left, .takenOut: break
        }
    }

    /// Opens one sealed record, or sets it aside for a key this phone does not hold yet.
    private mutating func open(_ record: HouseholdSealedRecord, shelf: HouseholdMemberID,
                               into opened: inout [Opened], report: inout HouseholdIngestReport) {
        guard let keyID = HouseholdSealer.keyID(ofPayload: record.payload) else {
            report.recordsRefused += 1
            return
        }
        var holding = HouseholdHolding(digest: nil, stamp: nil, keyID: keyID, changeTag: record.changeTag)
        heldForTime[shelf]?.remove(record.name)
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
        if shelf == me {
            if let before = holdings[me]?[record.name]?.digest {
                heldOnOwnShelfBefore[record.name] = before
            } else {
                firstSightOnOwnShelf.insert(record.name)
            }
        }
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
                  waitingCount < HouseholdBounds.maxUnopenedRecords else {
                // No room: the record is not kept, so it has to be asked for again once a key
                // arrives or the roster grows.
                turnedAwayWaiting = true
                return false
            }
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
            // A roster statement is never held for being ahead of this phone's clock: who is in does
            // not hang on any stamp, and a phone whose clock is slow must still learn that someone
            // went, or it would go on sealing under a key they hold.
            guard case .authored(let row) = item.row, row.header.kind.known == .roster,
                  let statement = HouseholdStatement(row: row) else { continue }
            statements.append(statement)
        }
        if roster.insert(statements) > 0 { rosterGrew = true }
        noteWhoHasGone(now: now)
        for item in opened {
            consider(item, now: now, report: &report)
        }
        noteOwnStanding(now: now)
    }

    /// Notes, on this phone's own clock, when it learned that each person had gone. Someone who
    /// went may read every shelf for a day more, counted from then. A device that had not read for a
    /// day or longer, of a person who has another device in, gives nobody that day: the other device,
    /// which shares this shelf, was there to give it, and this one would only put back, weeks later,
    /// someone the other took off long ago. A device that has never read its person's shelf whole
    /// (added by code or in a hangout, or begun again from its kept secrets) dates each going by the
    /// statements that ended the person, held to the last day: everyone who ever went is new to it,
    /// so the day it learned proves nothing, but a going an hour old keeps what is left of its day,
    /// as the person's other device gives it, and one from long ago gets none. Otherwise the two
    /// devices of one person would put the same person on and off their shared shelf in turn.
    private mutating func noteWhoHasGone(now: Date) {
        let view = roster.view
        let hasAnotherDevice = view.memberships.contains { $0.member == me && $0.endedAt == nil && $0.keys.signing != device.signing }
        // Asked of the whole refresh, not of this moment: a going sealed under a key this device got
        // a moment ago opens after the reading has already been noted.
        let wasShut = wasShutBeforeThisReading
        let isFirstReading = wasStaleBeforeThisReading
        let learned = hasAnotherDevice && wasShut ? now.addingTimeInterval(-HouseholdBounds.allGoneSeconds) : now
        // R2: bounded by everyone the roster ever put in (HouseholdBounds.maxRosterStatements).
        for member in view.everMembers {
            if view.isCurrent(member) {
                learnedGone[member] = nil
            } else if learnedGone[member] == nil {
                learnedGone[member] = isFirstReading ? Self.wentAt(member, in: view, now: now) : learned
            }
        }
    }

    /// When `member`, who is out, went, by the statements that ended them: the last of their devices'
    /// endings, held between a day ago and now (a stamp is the signer's clock). A day ago when no
    /// ending is dated.
    static func wentAt(_ member: HouseholdMemberID, in view: HouseholdRosterView, now: Date) -> Date {
        let dayAgo = now.addingTimeInterval(-HouseholdBounds.allGoneSeconds)
        let ended = view.memberships.filter { $0.member == member }.compactMap { $0.endedAt?.date }.max() ?? dayAgo
        return min(now, max(dayAgo, ended))
    }

    /// Takes one opened row if it may be taken and beats what is held; lets it wait if its time or
    /// its author's place in the roster has not come.
    private mutating func consider(_ item: Opened, now: Date, report: inout HouseholdIngestReport) {
        let header = item.row.header
        // A part switched off: the row was opened far enough to see its kind, and is dropped. This is
        // never a removal: the shelf still holds it, and switching the part on reads it again.
        guard isOn(header.kind) else { return }
        // Somebody else's devices are nothing to this phone: only its own person's are taken.
        if header.kind.known == .device, item.row.author != me { return }
        if header.kind.known?.mergeRule == .dayFlag {
            guard header.stamp.isDayFlag, header.stamp.date.timeIntervalSince(now) <= HouseholdBounds.stampHoldSeconds else {
                report.recordsRefused += 1
                return
            }
        } else if header.stamp.isHeld(at: now), header.kind.known != .roster, header.kind.known != .keyWrap {
            // Held: its stamp would win a merge it has not earned yet. Roster statements and key
            // wraps are not merged by stamp, and a slow clock must not keep them from this phone.
            if wait(item.record, shelf: item.shelf) {
                report.rowsHeld += 1
                heldForTime[item.shelf, default: []].insert(item.record.name)
            }
            return
        }
        if header.kind.known == .roster {
            guard roster.statements[header.item] != nil else { return }
        } else if rank(item.row).standing < 2 {
            // By a phone the roster does not know (yet). It waits: a roster statement may still be
            // on its way.
            if wait(item.record, shelf: item.shelf) { report.recordsWaiting += 1 }
            return
        }
        if header.kind.known?.mergeRule != .dayFlag, !header.stamp.isHeld(at: now) { clock.observe(header.stamp) }
        if take(item.row, name: item.record.name, from: item.shelf) { report.rowsTaken += 1 }
        // The photo of a row that is held is kept whether or not the row is new here: a newcomer
        // was handed the rows in person and gets the photos from the shelves.
        if let photo = item.photo, let digest = header.photoDigest, rows[item.record.name]?.bytes == item.row.bytes {
            report.photos[digest] = photo
        }
    }

    /// Takes a row read from a shelf.
    ///
    /// A row signed by a phone that is out never replaces a row this phone holds, wherever it is
    /// read from and whatever stamp it carries: a phone that has gone changes nothing the household
    /// holds. No stamp is asked: a phone that is out still holds its signing key and can write any
    /// date, and an honest one that was taken out in the very moment it wrote (a key it had just
    /// made, a last recipe) would be turned away by a date test on some phones and not on others.
    /// Under a name this phone does not hold, such a row is taken, kept and passed on like any row.
    ///
    /// A row signed by a phone that is in replaces a held copy signed by a phone that is out,
    /// whatever the stamps say: the person's own present phone is the better witness of their row.
    /// So that an old row of the present phone, shown again by anyone, cannot undo a former phone's
    /// newer one for good, the present phone signs again what its own shelf holds from a former
    /// phone (`draftResigns`), and that row then wins by the ordinary rule.
    ///
    /// From the shelf of someone who has gone (its last reading), nothing replaces a held row. What
    /// is taken there under a new name is marked, and gives way once to a different copy that a
    /// shelf of someone who is in shows under that name.
    private mutating func take(_ row: HouseholdLastingRow, name: String, from shelf: HouseholdMemberID) -> Bool {
        if row.header.kind.known == .roster { return store(row, name: name) }
        if row.author == me, row.header.kind.known != .keyWrap {
            // This person's own row. Their own shelf is written by their own account only, so there
            // a row of theirs is taken by the ordinary rule, a former phone's included, until that
            // shelf has been read to the end once since the phone went: a lost phone's last edit or
            // removal is not undone by the phone that replaces it. After that, and from anybody
            // else's shelf at any time, it never replaces the copy this phone holds: nobody is a
            // better witness of this person's rows than their own present phone.
            if shelf == me, !isByASettledFormerPhone(row) {
                // Removed on one device, changed on another that did not know: the removal stands.
                switch removalAgainstEdit(row, name: name) {
                case .removalArrived, .sharedAgain: return replace(name, with: row)
                case .removalWaits, .sharedAgainHere: return false
                case .neither: break
                }
                if firstSightOnOwnShelf.contains(name), let held = rows[name], held.bytes != row.bytes,
                   case .authored(let copy) = held, copy.device != device.signing {
                    noteRowUnder(name, held)
                    return replace(name, with: row)
                }
                // A present phone's signature over what a phone that is out signed takes its place, as it
                // does on every other device (and as `commit` does for this device's own): otherwise two
                // equal copies would be told apart by their bytes alone, differently on each device.
                if let held = rows[name], held.bytes != row.bytes, isByAPhoneThatIsOut(held), !isByAPhoneThatIsOut(row),
                   held.header.stamp <= row.header.stamp {
                    return replace(name, with: row)
                }
                let held = rows[name], isStored = store(row, name: name)
                noteRowUnder(name, isStored ? held : row)
                return isStored
            }
            return rows[name] == nil && store(row, name: name)
        }
        let fromSomeoneIn = shelf == me || roster.view.isCurrent(shelf)
        if let held = rows[name], held.bytes != row.bytes {
            guard fromSomeoneIn else { return false }
            if provisional.remove(name) != nil { return replace(name, with: row) }
            guard !isByAPhoneThatIsOut(row) else { return false }
            return isByAPhoneThatIsOut(held) ? replace(name, with: row) : store(row, name: name)
        }
        guard rows[name] == nil else { return false }
        guard fromSomeoneIn || roster.view.everMembers.contains(shelf), store(row, name: name) else { return false }
        if !fromSomeoneIn { provisional.insert(name) }
        return true
    }

    /// Whether a row was signed by a former phone of this person whose rows on their own shelf have
    /// already been read to the end once.
    func isByASettledFormerPhone(_ row: HouseholdLastingRow) -> Bool {
        guard case .authored(let authored) = row else { return false }
        return settledFormerPhones.contains(authored.device)
    }

    /// A former phone of this person is settled after a whole reading of their own shelf (everything
    /// on it, not only what is new: a carrier may answer "nothing new" a moment before it shows what
    /// another phone saved) with nothing on it still to be opened (a new phone gets its keys a moment
    /// after its first reading). A record that never opens (sealed under a key the lost phone made
    /// and nobody else got) does not hold this up for ever: 14 days after the phone was noticed, the
    /// time a record waits for its key, it is settled all the same. One whole reading is asked for,
    /// once.
    private mutating func settleFormerPhones(after result: HouseholdFetchResult, now: Date) {
        let view = roster.view
        settledFormerPhones = settledFormerPhones.filter { !view.isCurrent(device: $0, of: me) }
        let former = Set(view.memberships.filter { $0.member == me && $0.endedAt != nil }.map(\.keys.signing))
            .filter { !view.isCurrent(device: $0, of: me) }
        let open = former.subtracting(settledFormerPhones)
        formerPhonesNoticed = formerPhonesNoticed.filter { open.contains($0.key) }
        formerPhonesReadWhole.formIntersection(open)
        guard !open.isEmpty else { return }
        if result.own.state == .readable, result.own.isComplete, !result.own.moreComing { formerPhonesReadWhole.formUnion(open) }
        let nothingWaits = (unopened[me] ?? [:]).isEmpty && !(holdings[me] ?? [:]).values.contains(where: { $0.digest == nil })
        for device in open {
            let noticed = formerPhonesNoticed[device] ?? now
            formerPhonesNoticed[device] = noticed
            guard formerPhonesReadWhole.contains(device) else {
                if status.isIn { needsEverything = true }
                continue
            }
            if nothingWaits || now.timeIntervalSince(noticed) >= HouseholdBounds.orphanKeepSeconds {
                settledFormerPhones.insert(device)
            }
        }
    }

    /// Puts a row in the place of the held one, without asking the stamps.
    mutating func replace(_ name: String, with row: HouseholdLastingRow) -> Bool {
        noteLastLive(name, becoming: row)
        rows[name] = row
        dirtyRows.insert(name)
        return true
    }

    /// Whether an authored row was signed by a phone that is no longer in as its author's.
    func isByAPhoneThatIsOut(_ row: HouseholdLastingRow) -> Bool {
        guard case .authored(let authored) = row else { return false }
        return !roster.view.isCurrent(device: authored.device, of: authored.author)
    }

    /// After the roster of a reading is in: is this phone still in? A phone that reads it was
    /// taken out stops writing at once and goes on reading for a day; if the statement turns out
    /// not to count, it is back in as if nothing had happened.
    mutating func noteOwnStanding(now: Date) {
        if roster.view.isCurrent(device: device.signing, of: me) {
            wasIn = true
            if case .takenOut = status, !ring.keys.isEmpty { status = .active }
            return
        }
        // Out by its own roster: it was in before, or the roster holds an ended membership of this
        // very device (it was taken out before its first reading, and would otherwise go on
        // believing it is still joining, with the key ring in hand).
        let wasEnded = roster.view.memberships.contains { $0.keys.signing == device.signing && $0.member == me && $0.endedAt != nil }
        guard status.isIn, wasIn || wasEnded else { return }
        status = .takenOut(at: now)
    }

    /// Applies rows handed over in person whose time has come.
    private mutating func releaseHandedAhead(now: Date) {
        for (name, row) in handedAhead where !row.header.stamp.isHeld(at: now) {
            handedAhead[name] = nil
            if case .authored(let authored) = row, authored.header.kind.known == .roster,
               let statement = HouseholdStatement(row: authored) {
                roster.insert([statement])
            }
            clock.observe(row.header.stamp)
            // By the same rule as a row handed over at its time: a row by a phone that is out
            // replaces nothing held, however long it waited.
            _ = takeHandedOver(row, name: name)
        }
    }

    /// After a reading: which departed shelves have had their last reading, whether this phone has
    /// caught up after a long absence, and whether every other shelf is gone at once (plan section
    /// 4: "finds every share gone: it stops publishing and keeping, looks again a day later ... and
    /// then asks: Leave, or keep waiting. It never leaves by itself ... One share gone means nothing;
    /// a network error means nothing").
    private mutating func settleStanding(after result: HouseholdFetchResult, alreadyFinal: Set<HouseholdMemberID>, now: Date) {
        let view = roster.view
        // What still waits from a shelf whose last reading was an earlier one is dropped now. Not
        // at the last reading itself: the key that opens it may have come with that very reading.
        // Nor at the next few: a wrap of the key may be written by a phone that is opened days
        // later. It waits as long as a row on no shelf waits for a keeper, and no longer.
        for shelf in alreadyFinal where !view.isCurrent(shelf) {
            if let learned = learnedGone[shelf], now.timeIntervalSince(learned) < HouseholdBounds.orphanKeepSeconds { continue }
            unopened[shelf] = nil
        }
        for changes in result.others where changes.state == .readable && !changes.moreComing {
            guard let shelf = HouseholdMemberID(changes.member) else { continue }
            if view.isCurrent(shelf) { finalRead.remove(shelf) } else { finalRead.insert(shelf) }
        }
        noteCaughtUp(result, now: now)
        // A shelf that never existed (a member with no iCloud) is neither read nor gone, and is
        // not asked about. In a household where only one other shelf has ever been read, that one
        // going means only that; nothing is asked and the household goes on.
        let allGone = everyOtherShelfIsGone
        // The person has just chosen to share again: for a day what is theirs goes up to the new
        // shelf even if every other shelf is gone (their other device left those shares when it
        // deleted everything). Only then does the waiting start.
        let justSharedAgain = sharedAgainAt.map { now.timeIntervalSince($0) < HouseholdBounds.allGoneSeconds } ?? false
        switch status {
        case .active where allGone && !justSharedAgain:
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

    /// A device that was shut for a day or more, of a person with another device in, holds an old
    /// picture of their shelf until it has read it whole.
    private mutating func noteOwnShelfFreshness(_ own: HouseholdShelfChanges) {
        let view = roster.view
        let hasAnotherDevice = view.memberships.contains { $0.member == me && $0.endedAt == nil && $0.keys.signing != device.signing }
        if wasShutBeforeThisReading, hasAnotherDevice { ownShelfIsStale = true }
        // Set at joining too (`init(joining:)`), for every device, until its first whole reading.
        if ownShelfIsStale, own.state == .readable, own.isComplete, !own.moreComing { ownShelfIsStale = false }
    }

    /// Whether every other shelf this phone has ever read is gone, and there are at least two.
    var everyOtherShelfIsGone: Bool {
        let known = otherMembers.filter { shelves[$0] != nil }
        return known.count >= 2 && known.allSatisfy { member in
            if case .gone = shelves[member] { return true }
            return false
        }
    }

    /// Whether the person has just shared again while every other shelf is gone. For that day only
    /// what they wrote themself goes up: this phone cannot read anyone, so it cannot know whether
    /// it is still in, and answers nothing it read before.
    public func sendsOnlyOwnEdits(now: Date) -> Bool {
        guard let sharedAgainAt, now.timeIntervalSince(sharedAgainAt) < HouseholdBounds.allGoneSeconds else { return false }
        return everyOtherShelfIsGone
    }

    /// Notes a reading that reached this person's own shelf: this phone was awake and could read.
    /// A shelf of somebody else that does not answer holds nobody up, for however long. A phone
    /// that had no reading at all for 60 days first needs a whole reading of the shelves that do
    /// answer. What it remembers of a shelf that did not answer is from before it went away, so
    /// that shelf is marked, and stays marked until it has been read whole.
    private mutating func noteCaughtUp(_ result: HouseholdFetchResult, now: Date) {
        guard result.own.state == .readable else { return }
        let read = result.others.filter { $0.state == .readable }
        let wasWhole = result.own.isComplete && read.allSatisfy(\.isComplete)
        if isBackFromAbsence(now: now) {
            guard wasWhole else { return }
            let answered = Set(read.compactMap { HouseholdMemberID($0.member) })
            staleShelves = Set(holdings.keys.filter { $0 != me && !answered.contains($0) })
            settleJointRowsAfterAbsence(now: now)
        } else if !staleShelves.isEmpty {
            noteStaleShelvesThatAnswered(read, now: now)
        }
        if wasWhole {
            needsEverything = false
            lastWholeReadAt = now
        }
        lastReadAt = now
    }

    /// A marked shelf that answers is read whole before anything is concluded from it.
    private mutating func noteStaleShelvesThatAnswered(_ read: [HouseholdShelfChanges], now: Date) {
        var changed = false
        for changes in read {
            guard let shelf = HouseholdMemberID(changes.member), staleShelves.contains(shelf) else { continue }
            if changes.isComplete, !changes.moreComing {
                staleShelves.remove(shelf)
                changed = true
            } else {
                needsEverything = true
            }
        }
        if changed { settleJointRowsAfterAbsence(now: now) }
    }

    /// After an absence of 60 days: a joint line that no shelf shows any more was removed by the
    /// others, who have since dropped the removal, so it is dropped here too and revives nothing.
    /// This person's own unsent edit of a line, if it is older than 60 days, needs a witness other
    /// than their own shelf: with none it goes with the line, and while only shelves that have not
    /// answered since are remembered to hold the line, it waits unsent.
    private mutating func settleJointRowsAfterAbsence(now: Date) {
        for (name, row) in rows where row.author == nil {
            let isPending = pendingOwn.contains(name)
            let isOld = now.timeIntervalSince(row.header.stamp.date) >= HouseholdBounds.removalKeepSeconds
            if isPending, !isOld { continue }
            let witnesses = holdings.filter { $0.value[name] != nil && ($0.key != me || !isPending) }.map(\.key)
            if witnesses.isEmpty {
                rows[name] = nil
                dirtyRows.insert(name)
                pendingOwn.remove(name)
                heldBackOwn.remove(name)
            } else if isPending, witnesses.allSatisfy({ staleShelves.contains($0) }) {
                heldBackOwn.insert(name)
            } else {
                heldBackOwn.remove(name)
            }
        }
    }

    /// Records that found no room to wait have to be asked for again. A whole reading tells afresh
    /// whether any were turned away; otherwise the note stands. Everything is asked for again when
    /// the roster grew, when a key arrives (`accept`), and at most once a day besides (a phone
    /// whose clock is slow turns rows away for their time, and nothing announces that time).
    private mutating func settleTurnedAway(_ result: HouseholdFetchResult, before: Bool, now: Date) {
        let wasWhole = result.own.state == .readable && result.own.isComplete
            && result.others.allSatisfy { $0.state != .readable || $0.isComplete }
        if !wasWhole { turnedAwayWaiting = turnedAwayWaiting || before }
        defer { rosterGrew = false }
        guard turnedAwayWaiting, !wasWhole else { return }
        let aDayOn = lastWholeReadAt.map { now.timeIntervalSince($0) >= HouseholdBounds.allGoneSeconds } ?? true
        if rosterGrew || aDayOn { needsEverything = true }
    }
}
