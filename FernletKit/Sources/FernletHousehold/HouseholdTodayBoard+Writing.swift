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
    public mutating func draft(_ kind: HouseholdTodayKind, item: HouseholdItemID, body: Data, rank: UInt8 = HouseholdTodayRank.plain,
                               keepUntil: Date, hasBlockedSomeone: Bool, now: Date) throws(HouseholdTodayError) -> HouseholdTodayDraft {
        let stamp = nextStamp(now: now)
        let passing: HouseholdTodayPassing = kind == .walk ? .writerOnly : (hasBlockedSomeone ? .ownersDevices : .anyone)
        let header = HouseholdTodayHeader(household: household, kind: HouseholdRowKind(kind), owner: me, item: item, stamp: stamp,
                                          keepUntil: Self.keepUntil(Self.milliseconds(keepUntil), stamp: stamp), rank: rank,
                                          passing: passing)
        return try draft(header, body: body)
    }

    /// Drafts what became of a dish that is here, whoever cooked it. It may go no further than the dish may,
    /// and while this person has someone blocked, what they say of somebody else's dish goes to nobody but
    /// from this device.
    public mutating func draftState(_ state: HouseholdTodayDishState, owner: HouseholdMemberID, item: HouseholdItemID,
                                    hasBlockedSomeone: Bool, now: Date) throws(HouseholdTodayError) -> HouseholdTodayDraft {
        let name = HouseholdTodayName(household: household, kind: HouseholdRowKind(.dish), owner: owner, item: item, author: owner)
        guard let dish = held[name]?.row.header else { throw .noSuchDish }
        let stamp = nextStamp(now: now)
        let passing = Self.stricter(dish.passing, hasBlockedSomeone ? passingWhileBlocking(owner: owner) : .anyone)
        let (longer, overflow) = dish.keepUntil.addingReportingOverflow(HouseholdTodayBounds.stateOutlivesDishMilliseconds)
        let header = HouseholdTodayHeader(household: household, kind: HouseholdRowKind(.dishState), owner: owner, item: item,
                                          stamp: stamp, keepUntil: Self.keepUntil(overflow ? .max : longer, stamp: stamp),
                                          value: state.rawValue, passing: passing)
        return try draft(header, body: Data())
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
        return drafts
    }

    /// Who may pass a person's row on while they have somebody blocked: only their own devices. Those are
    /// the owner's when the thing is theirs. Of somebody else's thing the owner is another person, whose
    /// phone would hand it to anyone, so there it is only the device that wrote it.
    private func passingWhileBlocking(owner: HouseholdMemberID) -> HouseholdTodayPassing {
        owner == me ? .ownersDevices : .writerOnly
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

    /// A keep-until no device refuses: at most seven days after the stamp.
    private static func keepUntil(_ wanted: UInt64, stamp: HouseholdStamp) -> UInt64 {
        let (last, overflow) = stamp.milliseconds.addingReportingOverflow(HouseholdTodayBounds.maxKeepMilliseconds)
        return min(wanted, overflow ? .max : last)
    }

    private static func milliseconds(_ date: Date) -> UInt64 {
        UInt64(exactly: (date.timeIntervalSince1970 * 1000).rounded(.down)) ?? 0
    }

    // MARK: - What a screen may show

    /// The rows of one kind a screen may show: in their time, in a form this build reads, and neither by nor
    /// of somebody this person blocked. Those are kept and passed on all the same.
    public func shown(_ kind: HouseholdTodayKind, blocked: Set<HouseholdMemberID>, now: Date) -> [HouseholdTodayRow] {
        held.values.map(\.row).filter { row in
            row.header.kind.today == kind && row.header.isReadable && !row.header.isExpired(at: now)
                && !row.header.stamp.isHeld(at: now) && !blocked.contains(row.author) && !blocked.contains(row.header.owner)
        }.sorted { ($0.header.owner, $0.header.item) < ($1.header.owner, $1.header.item) }
    }
}
