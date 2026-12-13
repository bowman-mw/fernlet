// HouseholdTodayBoard.swift
// FernletHousehold
//
// What one device holds of what passes only in person (household step 3a): the dishes, what became of
// them, the walks. A value with no I/O and no clock of its own but the stamps it hands out; a swap hands
// it what a housemate's phone sent and asks it what to send back.
//
// EVERY PHONE ENDS WITH THE SAME ROWS, whatever order they came in, however often, and at the bounds too.
//
//   - In one place (`HouseholdTodayName`) the row that counts most stays: by a device that is in before
//     one that is out, then the higher rank, then the newer stamp, then the larger bytes. Of a dish's
//     state the rank says nothing.
//   - A person's share is their 24 things that count most, in that same order, and as many of them as fit
//     in 1 MB counted from the top. "Keep what you have and refuse the rest", the core's rule for shelves,
//     would depend on what came first, and two phones that met a 25th dish in different orders would offer
//     each other the missing one for ever. Counted from the top, each ends with the same 24. Nobody can
//     push out anything but their own things, as with the core's rule.
//   - A share is by who WROTE a row, never by whose thing it says it is. A state of somebody else's dish
//     counts against nobody while the dish is here (there is one to a dish); without its dish it waits,
//     within 32 of its writer's own. So no flood of states moves a dish.
//
// Two things do depend on the order, on purpose. A row by a device that is out never takes the place of
// anything (a lost phone cannot rewrite what it left), so between two of those the first one stays. And
// where a person over their share writes a large row again smaller, what had no room comes back at the
// next swap and not by itself. Both end quiet, because a phone lists what it refused.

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

    /// Why a row is not wanted, and until when.
    struct Refusal: Sendable {
        let until: Date
        /// It had no room in its writer's share: forgotten as soon as anything leaves the board.
        let isForRoom: Bool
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
    /// What was turned away and not forgotten yet. Not written down.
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

    func weight(_ row: HouseholdTodayRow, _ roster: HouseholdTodayRoster, now: Date) -> Weight {
        Weight(timely: row.header.stamp.isHeld(at: now) ? 0 : 1,
               standing: roster.standing(of: row.device, as: row.author).rawValue,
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
        for bytes in rows.prefix(HouseholdTodayBounds.maxEntries) {
            guard let row = try? HouseholdTodayRow.decode(bytes), row.header.household == household else { continue }
            // Not remembered as refused: whoever may hand it over still can, and must not be told "not this one".
            guard roster.mayPass(row, from: partner, to: device) else { continue }
            let arrival = Held(row)
            if isOfNow(arrival, roster, now: now) { arrivals.append(arrival) }
        }
        place(arrivals, roster, now: now)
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

    /// Whether a row is neither over nor dated more than a day ahead. One that is, is remembered as refused:
    /// with its sender's clock or this one's wrong it would be sent at every swap. Only where the roster knows
    /// the device as its author's: nobody can have a row of somebody else's turned away by signing one like it.
    private mutating func isOfNow(_ arrival: Held, _ roster: HouseholdTodayRoster, now: Date) -> Bool {
        let header = arrival.row.header
        let isOver = header.isExpired(at: now)
        guard isOver || header.stamp.isHeld(at: now) else { return true }
        switch roster.standing(of: arrival.row.device, as: arrival.row.author) {
        case .current, .out:
            let lapse = now.addingTimeInterval(HouseholdTodayBounds.refusalSeconds)
            let inTime = header.stamp.date.addingTimeInterval(-HouseholdBounds.stampHoldSeconds)
            refuse(arrival, until: isOver ? lapse : min(lapse, inTime))
        case .unknown, .somebodyElses:
            break
        }
        return false
    }

    /// Puts rows where they belong: what has a body first, so that a state that came with its dish finds it.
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
        let states = known.filter(\.isState)
        for arrival in states where isIn(arrival, roster) { merge(arrival, roster, now: now) }
        for arrival in states where !isIn(arrival, roster) { takeWhereNothingIs(arrival, roster, now: now) }
        holdWaitingStates(roster, now: now)
    }

    private func isIn(_ arrival: Held, _ roster: HouseholdTodayRoster) -> Bool {
        roster.isCurrent(arrival.row.device, of: arrival.row.author)
    }

    /// A row by a device that is in: it stays where it counts more than what is there.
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

    /// A row by a device that is out: only where nothing is, and only where it moves nothing.
    private mutating func takeWhereNothingIs(_ arrival: Held, _ roster: HouseholdTodayRoster, now: Date) {
        let name = arrival.mark.name
        if held[name]?.row.bytes == arrival.row.bytes { return }
        guard held[name] == nil else {
            refuse(arrival, until: now.addingTimeInterval(HouseholdTodayBounds.refusalSeconds))
            return
        }
        let people = peopleWithAShare(roster)
        held[name] = arrival
        let peopleAfter = peopleWithAShare(roster)
        let movesSomething = !people.isSubset(of: peopleAfter)
            || (!arrival.isState && !namesOverTheShare(of: arrival.row.author, roster, now: now).isEmpty)
        guard !movesSomething, peopleAfter.contains(arrival.row.author) else {
            held[name] = nil
            refuse(arrival, until: now.addingTimeInterval(HouseholdTodayBounds.refusalSeconds), forRoom: true)
            return
        }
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

    mutating func refuse(_ arrival: Held, until: Date, forRoom: Bool = false) {
        guard refused[arrival.mark] != nil || refused.count < HouseholdTodayBounds.maxRefused else { return }
        refused[arrival.mark] = Refusal(until: until, isForRoom: forRoom)
    }

    /// Drops every row whose time is over, whatever it is.
    private mutating func dropWhatIsOver(now: Date) {
        refused = refused.filter { now < $0.value.until }
        let left = held.filter { !$0.value.row.header.isExpired(at: now) }
        let waiting = forTheRoster.filter { !$0.row.header.isExpired(at: now) }
        guard left.count != held.count || waiting.count != forTheRoster.count else { return }
        held = left
        forTheRoster = waiting
        forgetWhatHadNoRoom()
    }

    /// There is room again for what had none: it is not listed as refused any more.
    private mutating func forgetWhatHadNoRoom() {
        refused = refused.filter { !$0.value.isForRoom }
    }

    /// Whether this device holds the dish a state speaks of.
    func holdsDish(of header: HouseholdTodayHeader) -> Bool { held[HouseholdTodayName(dishOf: header)] != nil }
}
