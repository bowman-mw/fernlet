// HouseholdTodayBoard.swift
// FernletHousehold
//
// What one device holds of what passes only in person (household step 3a): the dishes, what became of
// them, the walks. A value with no I/O and no clock of its own but the stamps it hands out; a swap hands
// it what a housemate's phone sent and asks it what to send back.
//
// EVERY PHONE ENDS WITH THE SAME ROWS, whatever order they came in, however often, and at the bounds too.
//
//   - A place (`HouseholdTodayName`) is one writer's, for one thing. In it the row that counts most stays: by a
//     device that is in before one that is out, then the higher rank, then the newer stamp, then the larger bytes.
//     Nobody's row ever takes the place of somebody else's.
//   - What became of a dish is the newest word of any of them. There neither the rank nor whether the writer's
//     device is still in says anything: a "gone" stays said when whoever said it leaves, or gets a new phone.
//     Whoever could carry such a row of a device that is out is in themselves, and could say the same.
//   - A person's share is their 24 things that count most, in that same order, as many of them as fit in 1 MB
//     counted from the top, and the newest 64 things they said of dishes. "Keep what you have and refuse the rest",
//     the core's rule for shelves, would depend on what came first, and two phones that met a 25th dish in different
//     orders would offer each other the missing one for ever. Counted from the top, each ends with the same 24.
//   - A share is by who WROTE a row, never by whose thing it says it is. So nobody can push out anything but their
//     own things, with dishes, with states or with anything a later build adds. Who has a share at all, where there
//     are more people than shares, goes by when they came in (`HouseholdTodayRoster`).
//
// Two things do depend on the order, on purpose. A dish by a device that is out never takes the place of anything
// (a lost phone cannot rewrite what it left), so between two of those the first one stays. And where a person over
// their share writes a large row again smaller, what had no room comes back at the next swap and not by itself.
// Both end quiet, because a phone remembers what it was offered in vain and tells whoever offered it.

import Foundation

/// What a board did with rows that were handed to it.
public nonisolated struct HouseholdTodayTaken: Equatable, Sendable {
    /// Rows that are on the board now and were not before.
    public var taken = 0
    /// Rows that were turned away.
    public var refused = 0
    /// Rows that wait for the roster to know their writer.
    public var waiting = 0
    /// Whether anything is different from before: what is written down has to be written again.
    public var changed = false

    /// Nothing happened.
    public init() {}
}

/// What one device holds of what passes only in person.
public nonisolated struct HouseholdTodayBoard: Sendable {
    /// A row with the two things that are asked of it again and again.
    struct Held: Sendable {
        let row: HouseholdTodayRow
        let mark: HouseholdTodayMark

        init(_ row: HouseholdTodayRow) {
            self.row = row
            mark = HouseholdTodayMark(row)
        }

        var isState: Bool { row.header.kind.today == .dishState }
    }

    /// A row that other phones offered and need not offer again, and until when.
    struct Refusal: Sendable {
        var until: Date
        /// It had no room in its writer's share: forgotten as soon as anything leaves the board.
        var isForRoom: Bool
        /// The devices that offered it. Nobody else is told: that a row is known here says that it exists.
        var offeredBy: Set<Data>

        /// Whether it still holds at `now`. One that would hold for longer than any is made for was made while this
        /// device's clock was ahead, and says nothing.
        func holds(at now: Date) -> Bool {
            now < until && until <= now.addingTimeInterval(HouseholdTodayBounds.refusalSeconds)
        }
    }

    /// The household.
    public let household: HouseholdID
    /// This person.
    public let me: HouseholdMemberID
    /// This device's signing key.
    public let device: Data
    /// "When you're close": whether this device takes part. This device only.
    public var isOn = true
    /// What is held, by the place it takes.
    var held: [HouseholdTodayName: Held] = [:]
    /// Rows by devices the roster never knew, in the order they came.
    var forTheRoster: [Held] = []
    /// What was offered in vain and not forgotten yet. Not written down.
    var refused: [HouseholdTodayMark: Refusal] = [:]
    /// The board's own clock, so that a wrong clock here cannot reach the shelf.
    var clock = HouseholdClock()

    /// An empty board.
    public init(household: HouseholdID, me: HouseholdMemberID, device: Data) {
        self.household = household
        self.me = me
        self.device = Data(device)
    }

    /// How many rows are held.
    public var count: Int { held.count }

    // MARK: - What counts more

    /// How much a row counts. The larger one stays.
    struct Weight: Comparable {
        /// 0 for one dated more than a day ahead of this device's clock, which only this device's own rows
        /// can be, written while its clock was wrong.
        let timely: Int
        let standing: Int
        let rank: UInt8
        let stamp: HouseholdStamp
        let bytes: Data

        static func < (lhs: Weight, rhs: Weight) -> Bool {
            if lhs.timely != rhs.timely { return lhs.timely < rhs.timely }
            if lhs.standing != rhs.standing { return lhs.standing < rhs.standing }
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            if lhs.stamp != rhs.stamp { return lhs.stamp < rhs.stamp }
            return lhs.bytes.lexicographicallyPrecedes(rhs.bytes)
        }
    }

    static func rank(of row: HouseholdTodayRow) -> UInt8 { row.header.kind.today == .dishState ? 0 : row.header.rank }

    /// What a row counts. Of what became of a dish only the stamp speaks, and the bytes between two of one stamp: the
    /// same here, where one takes the other's place, as where a share is cut, or the two would undo each other.
    func weight(_ row: HouseholdTodayRow, _ roster: HouseholdTodayRoster, now: Date) -> Weight {
        let standing = row.header.kind.today == .dishState ? .current : roster.standing(of: row.device, as: row.author)
        return Weight(timely: row.header.stamp.isHeld(at: now) ? 0 : 1, standing: standing.rawValue,
                      rank: Self.rank(of: row), stamp: row.header.stamp, bytes: row.bytes)
    }

    // MARK: - Taking rows

    /// Takes rows the device `partner` handed over, as signed. Nothing is taken unless both that device and
    /// this one are in, by the roster as it is given now.
    public mutating func take(_ rows: [Data], from partner: Data, roster view: HouseholdRosterView,
                              now: Date) -> HouseholdTodayTaken {
        let before = Snapshot(self)
        settle(roster: view, now: now)
        let roster = HouseholdTodayRoster(view)
        guard roster.isCurrent(partner), roster.isCurrent(device, of: me), partner != device else {
            return report(since: before, of: rows.count)
        }
        var arrivals: [Held] = []
        // R2: bounded by maxEntries.
        for bytes in rows.prefix(HouseholdTodayBounds.maxEntries) {
            guard let row = try? HouseholdTodayRow.decode(bytes), row.header.household == household else { continue }
            // Not remembered as refused: whoever may hand it over still can, and must not be told "not this one".
            guard roster.mayPass(row, from: partner, to: device) else { continue }
            let arrival = Held(row)
            guard let lapse = untimely(arrival.row.header, now: now) else {
                arrivals.append(arrival)
                continue
            }
            if isKnown(arrival, roster) { remember(arrival, offeredBy: partner, until: lapse) }
        }
        place(arrivals, roster, now: now)
        // With nothing more to say, the same phone would offer the same row at every swap: one that is not here now,
        // and one that is, where the list does not say so (``mayTell(of:to:_:now:)``).
        for arrival in arrivals where isKnown(arrival, roster) {
            let here = held[arrival.mark.name]
            if let here, here.row.bytes == arrival.row.bytes, mayTell(of: here, to: partner, roster, now: now) { continue }
            remember(arrival, offeredBy: partner, until: now.addingTimeInterval(HouseholdTodayBounds.refusalSeconds),
                     forRoom: here == nil)
        }
        return report(since: before, of: rows.count)
    }

    /// Puts a row of this device's own on the board. Returns whether it is there now.
    public mutating func put(_ row: HouseholdTodayRow, roster view: HouseholdRosterView, now: Date) -> Bool {
        guard row.author == me, row.device == device, row.header.household == household else { return false }
        let roster = HouseholdTodayRoster(view)
        guard roster.isCurrent(device, of: me), !row.header.isExpired(at: now) else { return false }
        let mine = Held(row)
        place([mine], roster, now: now)
        return held[mine.mark.name]?.mark == mine.mark
    }

    /// Drops what is over, tries again what waited for the roster, and holds every share to its bounds: for
    /// the roster as it is now and the time it is now.
    @discardableResult
    public mutating func settle(roster view: HouseholdRosterView, now: Date) -> HouseholdTodayTaken {
        let before = Snapshot(self)
        dropWhatIsOver(now: now)
        let waited = forTheRoster
        forTheRoster = []
        place(waited, HouseholdTodayRoster(view), now: now)
        return report(since: before, of: 0)
    }

    /// Which rows were where, to say afterwards what is different.
    private struct Snapshot {
        let held: Set<HouseholdTodayMark>
        let waiting: Set<HouseholdTodayMark>

        init(_ board: HouseholdTodayBoard) {
            held = Set(board.held.values.map(\.mark))
            waiting = Set(board.forTheRoster.map(\.mark))
        }
    }

    private func report(since before: Snapshot, of handedOver: Int) -> HouseholdTodayTaken {
        let after = Snapshot(self)
        var report = HouseholdTodayTaken()
        report.taken = after.held.subtracting(before.held).count
        report.waiting = after.waiting.subtracting(before.waiting).count
        report.refused = max(0, handedOver - report.taken - report.waiting)
        report.changed = after.held != before.held || after.waiting != before.waiting
        return report
    }

    /// Until when a row that is over, or dated more than a day ahead, is not looked at again; `nil` for one of now.
    /// With its sender's clock or this one's wrong it would otherwise be sent at every swap.
    private func untimely(_ header: HouseholdTodayHeader, now: Date) -> Date? {
        let lapse = now.addingTimeInterval(HouseholdTodayBounds.refusalSeconds)
        if header.isExpired(at: now) { return lapse }
        guard header.stamp.isHeld(at: now) else { return nil }
        return min(lapse, header.stamp.date.addingTimeInterval(-HouseholdBounds.stampHoldSeconds))
    }

    /// Whether the roster knows the device as its author's, now or once. Nothing is remembered of any other row:
    /// anybody can sign one in anybody's name.
    private func isKnown(_ arrival: Held, _ roster: HouseholdTodayRoster) -> Bool {
        switch roster.standing(of: arrival.row.device, as: arrival.row.author) {
        case .current, .out: return true
        case .unknown, .somebodyElses: return false
        }
    }

    /// Puts rows where they belong, and holds every share to its bounds.
    private mutating func place(_ arrivals: [Held], _ roster: HouseholdTodayRoster, now: Date) {
        var known: [Held] = []
        for arrival in arrivals {
            switch roster.standing(of: arrival.row.device, as: arrival.row.author) {
            case .current, .out: known.append(arrival)
            case .unknown: wait(arrival)
            case .somebodyElses: break
            }
        }
        let bodies = known.filter { !$0.isState }
        for arrival in bodies where isIn(arrival, roster) { merge(arrival, roster, now: now) }
        holdShares(roster, now: now)
        for arrival in bodies where !isIn(arrival, roster) { takeWhereNothingIs(arrival, roster, now: now) }
        for arrival in known where arrival.isState { merge(arrival, roster, now: now) }
        holdShares(roster, now: now)
    }

    private func isIn(_ arrival: Held, _ roster: HouseholdTodayRoster) -> Bool {
        roster.isCurrent(arrival.row.device, of: arrival.row.author)
    }

    /// A row by a device that is in, or what anybody said of a dish: it stays where it counts more than what is
    /// there.
    private mutating func merge(_ arrival: Held, _ roster: HouseholdTodayRoster, now: Date) {
        if let current = held[arrival.mark.name] {
            guard current.row.bytes != arrival.row.bytes,
                  weight(current.row, roster, now: now) < weight(arrival.row, roster, now: now) else { return }
            if arrival.row.bytes.count < current.row.bytes.count { forgetWhatHadNoRoom() }
        }
        held[arrival.mark.name] = arrival
        refused[arrival.mark] = nil
        clock.observe(arrival.row.header.stamp)
    }

    /// A dish or a walk by a device that is out: only where nothing is, and only where it moves nothing.
    private mutating func takeWhereNothingIs(_ arrival: Held, _ roster: HouseholdTodayRoster, now: Date) {
        let name = arrival.mark.name
        guard held[name] == nil else { return }
        held[name] = arrival
        guard namesOverTheShare(of: arrival.row.author, roster, now: now).isEmpty else {
            held[name] = nil
            return
        }
        refused[arrival.mark] = nil
    }

    /// Keeps a row until the roster knows its writer, as far as there is room. Bounded apart from everything
    /// else: a phone that is in can sign any number of rows with keys nobody knows.
    private mutating func wait(_ arrival: Held) {
        guard !forTheRoster.contains(where: { $0.mark == arrival.mark }) else { return }
        let bytes = forTheRoster.reduce(arrival.row.bytes.count) { $0 + $1.row.bytes.count }
        guard forTheRoster.count < HouseholdTodayBounds.maxRowsForTheRoster,
              bytes <= HouseholdTodayBounds.maxBytesForTheRoster else { return }
        forTheRoster.append(arrival)
    }

    /// Remembers that `partner` offered a row in vain, so that it is told.
    private mutating func remember(_ arrival: Held, offeredBy partner: Data, until: Date, forRoom: Bool = false) {
        guard refused[arrival.mark] != nil || refused.count < HouseholdTodayBounds.maxRefused else { return }
        var refusal = refused[arrival.mark] ?? Refusal(until: until, isForRoom: forRoom, offeredBy: [])
        refusal.until = until
        refusal.isForRoom = forRoom
        if refusal.offeredBy.count < HouseholdTodayBounds.maxPartners { refusal.offeredBy.insert(partner) }
        refused[arrival.mark] = refusal
    }

    /// Drops every row whose time is over, whatever it is.
    private mutating func dropWhatIsOver(now: Date) {
        refused = refused.filter { $0.value.holds(at: now) }
        let left = held.filter { !$0.value.row.header.isExpired(at: now) }
        let waiting = forTheRoster.filter { !$0.row.header.isExpired(at: now) }
        guard left.count != held.count || waiting.count != forTheRoster.count else { return }
        held = left
        forTheRoster = waiting
        forgetWhatHadNoRoom()
    }

    /// There is room again for what had none: it is welcome once more.
    private mutating func forgetWhatHadNoRoom() {
        refused = refused.filter { !$0.value.isForRoom }
    }
}
