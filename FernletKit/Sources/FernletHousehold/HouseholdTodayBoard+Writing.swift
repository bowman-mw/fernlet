// HouseholdTodayBoard+Writing.swift
// FernletHousehold
//
// Writing on the board (household step 3a): the one place that gives a today row its stamp and says who
// may pass it on. What a dish's body holds, and when one is written, is step 3b's.

import Foundation

/// Why a today row could not be written.
public nonisolated enum HouseholdTodayError: Error, Equatable, Sendable {
    /// The body is too large, or the row would be none any device reads.
    case malformed
    /// The dish a state speaks of is not here.
    case noSuchDish
}

extension HouseholdTodayBoard {
    /// Drafts something this person made: a dish, or a walk. `hasBlockedSomeone` says whether this person has
    /// anyone blocked: only their own devices then hand the row out, or it would reach that person through
    /// a housemate's phone.
    /// `value` is a walk's open or over (``HouseholdTodayWalk``); 0 for a dish.
    public mutating func draft(_ kind: HouseholdTodayKind, item: HouseholdItemID, body: Data, rank: UInt8 = HouseholdTodayRank.plain,
                               value: UInt8 = 0, keepUntil: Date, hasBlockedSomeone: Bool, now: Date) throws(HouseholdTodayError) -> HouseholdTodayDraft {
        let stamp = nextStamp(now: now)
        // A day less for a dish than a row may be kept, or what became of it could not outlive it by that day.
        let longest = kind == .dish ? HouseholdTodayBounds.maxDishKeepMilliseconds : HouseholdTodayBounds.maxKeepMilliseconds
        let header = HouseholdTodayHeader(household: household, kind: HouseholdRowKind(kind), owner: me, item: item, stamp: stamp,
                                          keepUntil: Self.keepUntil(Self.milliseconds(keepUntil), stamp: stamp, atMost: longest),
                                          rank: rank, value: value,
                                          passing: passing(kind, owner: me, item: item, hasBlockedSomeone: hasBlockedSomeone))
        return try draft(header, body: body)
    }

    /// Drafts that this person joined `owner`'s walk (household step 4c): only this device hands it out, and only to a device
    /// of the walker's. Somebody's own walk is no walk to join.
    public mutating func draftJoin(owner: HouseholdMemberID, item: HouseholdItemID, keepUntil: Date,
                                   now: Date) throws(HouseholdTodayError) -> HouseholdTodayDraft {
        guard owner != me else { throw .malformed }
        let stamp = nextStamp(now: now)
        let header = HouseholdTodayHeader(household: household, kind: HouseholdRowKind(.walkJoin), owner: owner, item: item, stamp: stamp,
                                          keepUntil: Self.keepUntil(Self.milliseconds(keepUntil), stamp: stamp,
                                                                    atMost: HouseholdTodayBounds.maxKeepMilliseconds),
                                          passing: .writerOnly)
        return try draft(header, body: HouseholdTodayWalk.body)
    }

    /// Drafts what became of a dish that is here, whoever cooked it. It may go no further than the dish may,
    /// and while this person has someone blocked, what they say of somebody else's dish goes to nobody but
    /// from this device.
    ///
    /// Step 4d: a dish that is a tub outlives its row. Where the dish isn't here, a word may still be said of it while a "fridge"
    /// state of it is (its Gone, its Undo), or by its cook, who puts it in the fridge; it then goes no further than those words
    /// may. `body` is a "fridge" state's copy of its dish, and `keepUntil` a tub's own time, kept at least as long as the dish's
    /// day longer, and never longer than a row may be kept.
    public mutating func draftState(_ state: HouseholdTodayDishState, owner: HouseholdMemberID, item: HouseholdItemID,
                                    body: Data = Data(), keepUntil wanted: Date? = nil, hasBlockedSomeone: Bool,
                                    now: Date) throws(HouseholdTodayError) -> HouseholdTodayDraft {
        let dish = dish(of: owner, item)?.row.header
        guard dish != nil || isATub(owner, item, now: now) || (state == .fridge && owner == me) else { throw .noSuchDish }
        let stamp = nextStamp(now: now)
        let passing = passing(.dishState, owner: owner, item: item, hasBlockedSomeone: hasBlockedSomeone)
        var until = wanted.map { Self.milliseconds($0) } ?? tubKeepUntil(owner, item)
        if let dish {
            let (longer, overflow) = dish.keepUntil.addingReportingOverflow(HouseholdTodayBounds.stateOutlivesDishMilliseconds)
            until = max(until, overflow ? .max : longer)
        }
        let header = HouseholdTodayHeader(household: household, kind: HouseholdRowKind(.dishState), owner: owner, item: item,
                                          stamp: stamp, keepUntil: Self.keepUntil(until, stamp: stamp,
                                                                    atMost: HouseholdTodayBounds.maxKeepMilliseconds),
                                          value: state.rawValue, passing: passing)
        return try draft(header, body: body)
    }

    /// Whether a "fridge" state of a dish is here, whoever said it: the dish is a tub, or was one.
    private func isATub(_ owner: HouseholdMemberID, _ item: HouseholdItemID, now: Date) -> Bool {
        held.values.contains { thing in
            thing.isState && thing.row.header.owner == owner && thing.row.header.item == item && thing.row.header.dishState == .fridge
                && !thing.row.header.isExpired(at: now)
        }
    }

    /// The longest any state of a dish here is kept: what a word of a tub is given when its writer names no time.
    private func tubKeepUntil(_ owner: HouseholdMemberID, _ item: HouseholdItemID) -> UInt64 {
        held.values.filter { $0.isState && $0.row.header.owner == owner && $0.row.header.item == item }.map(\.row.header.keepUntil).max() ?? 0
    }

    /// The strictest passing of the states of a dish that are here: how far a word of a dish whose row is gone may go.
    private func statesPassing(_ owner: HouseholdMemberID, _ item: HouseholdItemID) -> HouseholdTodayPassing? {
        held.values.filter { $0.isState && $0.row.header.owner == owner && $0.row.header.item == item }
            .map(\.row.header.passing).max { $0.rawValue < $1.rawValue }
    }

    /// Drafts this person's live rows again, once somebody is blocked, so that only their own devices hand
    /// them out. Each is dated just after the copy it replaces and not now: somebody may have said meanwhile
    /// that the dish is gone, and a row that only changes who may pass it on must not undo that. Both of a
    /// person's devices may do this; the two copies then settle like any others.
    public mutating func draftsAfterBlocking(now: Date) -> [HouseholdTodayDraft] {
        var drafts: [HouseholdTodayDraft] = []
        // R2: bounded by this person's share and the states of dishes (HouseholdTodayBounds.maxStoredRows).
        for name in held.keys.sorted() {
            guard let row = held[name]?.row, row.author == me, !row.header.isExpired(at: now),
                  !row.header.stamp.isHeld(at: now) else { continue }
            let old = row.header
            let wanted = Self.stricter(old.passing, passingWhileBlocking(owner: old.owner))
            guard wanted != old.passing else { continue }
            let header = HouseholdTodayHeader(format: old.format, minReader: old.minReader, household: old.household, kind: old.kind,
                                              owner: old.owner, item: old.item, stamp: Self.justAfter(old.stamp),
                                              keepUntil: old.keepUntil, rank: old.rank, value: old.value, passing: wanted)
            if let draft = try? draft(header, body: row.body) { drafts.append(draft) }
        }
        return drafts + tubDraftsAfterBlocking(now: now)
    }

    /// Step 4d. A tub of this person's whose dish row is gone, and of which only others said anything (somebody put it away): nothing
    /// of theirs is here to narrow how far those words go, and a housemate's phone can't see whom they blocked. So a word of their own
    /// is drafted, as strict as their dish would be now (their own devices only), saying what the newest word says, with the tub's
    /// copy. A word of a dish whose row is gone goes no further than the strictest word of it (`HouseholdTodayBoard+Passing.swift`), so
    /// once this one reaches a housemate their words of the tub go to nobody but this person's devices. It is dated just after the
    /// newest word, so that it changes nothing that was said.
    private func tubDraftsAfterBlocking(now: Date) -> [HouseholdTodayDraft] {
        let words = held.values.filter { thing in
            thing.isState && thing.row.header.owner == me && !thing.row.header.isExpired(at: now) && !thing.row.header.stamp.isHeld(at: now)
        }
        var drafts: [HouseholdTodayDraft] = []
        // R2: bounded by the states one board holds (HouseholdTodayBounds.maxStoredRows).
        for (item, said) in Dictionary(grouping: words, by: \.row.header.item).sorted(by: { $0.key < $1.key })
            where dish(of: me, item).map({ $0.row.header.isExpired(at: now) }) ?? true {
            guard !said.contains(where: { $0.row.author == me }), let newest = Self.newest(said.map(\.row)) else { continue }
            let copy = Self.newest(said.map(\.row).filter { $0.header.dishState == .fridge && !$0.body.isEmpty })?.body ?? Data()
            let header = HouseholdTodayHeader(household: household, kind: HouseholdRowKind(.dishState), owner: me, item: item,
                                              stamp: Self.justAfter(newest.header.stamp), keepUntil: said.map(\.row.header.keepUntil).max() ?? 0,
                                              value: newest.header.value, passing: .ownersDevices)
            if let draft = try? draft(header, body: newest.header.dishState == .fridge ? copy : Data()) { drafts.append(draft) }
        }
        return drafts
    }

    /// Who may pass a person's row on while they have somebody blocked: only their own devices. Those are
    /// the owner's when the thing is theirs. Of somebody else's thing the owner is another person, whose
    /// phone would hand it to anyone, so there it is only the device that wrote it.
    private func passingWhileBlocking(owner: HouseholdMemberID) -> HouseholdTodayPassing {
        owner == me ? .ownersDevices : .writerOnly
    }

    private func dish(of owner: HouseholdMemberID, _ item: HouseholdItemID) -> Held? {
        held[HouseholdTodayName(household: household, kind: HouseholdRowKind(.dish), owner: owner, item: item, author: owner)]
    }

    /// Who may pass on what this person writes now: no further than its kind allows, than the dish it speaks of may go,
    /// and than somebody they have blocked lets it.
    private func passing(_ kind: HouseholdTodayKind, owner: HouseholdMemberID, item: HouseholdItemID,
                         hasBlockedSomeone: Bool) -> HouseholdTodayPassing {
        let whileBlocking: HouseholdTodayPassing = hasBlockedSomeone ? passingWhileBlocking(owner: owner) : .anyone
        switch kind {
        case .walk, .walkJoin: return .writerOnly
        case .dish: return whileBlocking
        case .dishState:
            return Self.stricter(dish(of: owner, item)?.row.header.passing ?? statesPassing(owner, item) ?? .anyone, whileBlocking)
        }
    }

    /// Whether a draft of this device's would let more devices pass it on than a row drafted now: somebody was blocked,
    /// or the dish it speaks of written again, since it was drafted. It is then drafted again and never put here.
    func isTooOpen(_ draft: HouseholdTodayDraft, hasBlockedSomeone: Bool) -> Bool {
        guard let kind = draft.header.kind.today else { return false }
        return draft.header.passing.rawValue < passing(kind, owner: draft.header.owner, item: draft.header.item,
                                                       hasBlockedSomeone: hasBlockedSomeone).rawValue
    }

    private static func stricter(_ one: HouseholdTodayPassing, _ other: HouseholdTodayPassing) -> HouseholdTodayPassing {
        one.rawValue < other.rawValue ? other : one
    }

    private func draft(_ header: HouseholdTodayHeader, body: Data) throws(HouseholdTodayError) -> HouseholdTodayDraft {
        do {
            return try HouseholdTodayDraft(header: header, author: me, device: device, body: body)
        } catch {
            throw .malformed
        }
    }

    // MARK: - Stamps and times

    /// A stamp above everything the board has taken. If this device's clock was far ahead for a while, what
    /// the board's clock remembers of that is let go: every other phone would refuse a row dated so.
    private mutating func nextStamp(now: Date) -> HouseholdStamp {
        if clock.latest.isHeld(at: now) {
            clock = HouseholdClock()
            for thing in held.values where !thing.row.header.stamp.isHeld(at: now) { clock.observe(thing.row.header.stamp) }
        }
        return clock.tick(now: now)
    }

    /// The stamp just above `stamp`, at the same millisecond.
    private static func justAfter(_ stamp: HouseholdStamp) -> HouseholdStamp {
        guard stamp.counter < UInt32.max else {
            return HouseholdStamp(milliseconds: stamp.milliseconds, counter: stamp.counter, tieBreak: UInt64.max)
        }
        return HouseholdStamp(milliseconds: stamp.milliseconds, counter: stamp.counter + 1, tieBreak: HouseholdRandom.word())
    }

    /// A keep-until no device refuses: at most `longest` after the stamp, and that at most seven days.
    private static func keepUntil(_ wanted: UInt64, stamp: HouseholdStamp, atMost longest: UInt64) -> UInt64 {
        let (last, overflow) = stamp.milliseconds.addingReportingOverflow(longest)
        return min(wanted, overflow ? .max : last)
    }

    private static func milliseconds(_ date: Date) -> UInt64 {
        UInt64(exactly: (date.timeIntervalSince1970 * 1000).rounded(.down)) ?? 0
    }

    // MARK: - What a screen may show

    /// The rows of one kind a screen may show: in their time, in a form this build reads, and neither by nor
    /// of somebody this person blocked. Those are kept and passed on all the same. Of what became of a dish, one row
    /// a dish: the newest word of anybody's.
    public func shown(_ kind: HouseholdTodayKind, blocked: Set<HouseholdMemberID>, now: Date) -> [HouseholdTodayRow] {
        let rows = held.values.map(\.row).filter { $0.header.kind.today == kind && mayShow($0, blocked: blocked, now: now) }
        let one = kind == .dishState ? Dictionary(grouping: rows) { HouseholdTodayName(dishOf: $0.header) }.values.compactMap(Self.newest) : rows
        return one.sorted { ($0.header.owner, $0.header.item) < ($1.header.owner, $1.header.item) }
    }

    /// What became of each dish, as far as it counts: one row a dish, in the order of ``shown(_:blocked:now:)`` and with the same
    /// rows left out. Two words count from the cook alone, whoever writes them: that a dish is off the table, and that one the
    /// cook took off is on it again. A housemate's "off" is passed over, and what housemates say of a dish whose cook's own last
    /// word is "off" changes nothing. Of the rest the newest word counts, anybody's. A word this build doesn't know says nothing.
    public func wordsThatCount(blocked: Set<HouseholdMemberID>, now: Date) -> [HouseholdTodayRow] {
        let words = held.values.map(\.row).filter { row in
            row.header.dishState != nil && mayShow(row, blocked: blocked, now: now) && (row.header.dishState != .off || row.author == row.header.owner)
        }
        return Dictionary(grouping: words) { HouseholdTodayName(dishOf: $0.header) }.values.compactMap { words in
            words.first { $0.header.dishState == .off } ?? Self.newest(words)
        }.sorted { ($0.header.owner, $0.header.item) < ($1.header.owner, $1.header.item) }
    }

    /// The newest copy of a dish a "fridge" state carries, as a screen may show it (step 4d): what a tub is read from once its dish's
    /// row is gone. `nil` where no "fridge" state of it carries one.
    public func tubCopy(owner: HouseholdMemberID, item: HouseholdItemID, blocked: Set<HouseholdMemberID>, now: Date) -> HouseholdTodayRow? {
        let copies = held.values.map(\.row).filter { row in
            row.header.owner == owner && row.header.item == item && row.header.dishState == .fridge && !row.body.isEmpty
                && mayShow(row, blocked: blocked, now: now)
        }
        return Self.newest(copies)
    }

    /// Whether a screen may show a row: in its time, in a form this build reads, and neither by nor of somebody blocked.
    private func mayShow(_ row: HouseholdTodayRow, blocked: Set<HouseholdMemberID>, now: Date) -> Bool {
        row.header.isReadable && !row.header.isExpired(at: now) && !row.header.stamp.isHeld(at: now)
            && !blocked.contains(row.author) && !blocked.contains(row.header.owner)
    }

    /// The newest of some rows, by their stamps, and of two with one stamp the one with the larger bytes.
    private static func newest(_ rows: [HouseholdTodayRow]) -> HouseholdTodayRow? {
        rows.max {
            $0.header.stamp == $1.header.stamp ? $0.bytes.lexicographicallyPrecedes($1.bytes) : $0.header.stamp < $1.header.stamp
        }
    }
}
