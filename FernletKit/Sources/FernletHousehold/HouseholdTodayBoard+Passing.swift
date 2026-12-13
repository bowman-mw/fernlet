// HouseholdTodayBoard+Passing.swift
// FernletHousehold
//
// What a phone tells a housemate's phone it holds, and what it then hands over (household step 3a). It
// gives everything the board holds and each row's `passing` allows, so one phone brings another what a
// third wrote though those two never met.

import Foundation

extension HouseholdTodayBoard {
    /// The list a swap sends: every row held, then those that are not to be sent again.
    public func list(roster view: HouseholdRosterView, now: Date) -> [HouseholdTodayEntry] {
        let roster = HouseholdTodayRoster(view)
        var entries: [HouseholdTodayEntry] = []
        for name in held.keys.sorted() {
            guard let thing = held[name] else { continue }
            let givesWay = !roster.isCurrent(thing.row.device, of: thing.row.author) || thing.row.header.stamp.isHeld(at: now)
            entries.append(givesWay ? Self.notThisOne(thing.mark) : HouseholdTodayEntry(
                mark: thing.mark, rank: Self.rank(of: thing.row), stamp: thing.row.header.stamp))
        }
        let listed = Set(entries.map(\.mark))
        let turnedAway = refused.filter { now < $0.value.until && !listed.contains($0.key) }.keys
            .sorted { ($0.name, HouseholdHex.string($0.check)) < ($1.name, HouseholdHex.string($1.check)) }
        entries += turnedAway.map(Self.notThisOne)
        return Array(entries.prefix(HouseholdTodayBounds.maxEntries))
    }

    private static func notThisOne(_ mark: HouseholdTodayMark) -> HouseholdTodayEntry {
        HouseholdTodayEntry(mark: mark, rank: 0, stamp: HouseholdTodayEntry.noStamp)
    }

    /// What to hand the device `partner`, which sent `list`: the rows it lacks or has older and may have,
    /// the newest first, as many as fit in `byteLimit`; and whether that left any behind.
    public func rows(lackedBy list: [HouseholdTodayEntry], partner: Data, roster view: HouseholdRosterView,
                     byteLimit: Int, now: Date) -> (rows: [HouseholdTodayRow], leftSome: Bool) {
        let roster = HouseholdTodayRoster(view)
        let theirs = Dictionary(grouping: list, by: \.mark.name)
        let wanted = held.values.filter { thing in
            !thing.row.header.isExpired(at: now) && !thing.row.header.stamp.isHeld(at: now)
                && roster.mayPass(thing.row, from: device, to: partner)
                && isLacked(thing, theirs[thing.mark.name] ?? [], roster)
                && mayHaveTheDish(of: thing, partner: partner, theirs: theirs, roster)
        }.sorted { ($1.row.header.stamp, $0.mark.name) < ($0.row.header.stamp, $1.mark.name) }
        var rows: [HouseholdTodayRow] = []
        var bytes = 0
        for thing in wanted {
            bytes += thing.row.bytes.count
            guard bytes <= byteLimit, rows.count < HouseholdTodayBounds.maxEntries else { return (rows, true) }
            rows.append(thing.row)
        }
        return (rows, false)
    }

    /// Whether the partner would take this row in place of what it listed there.
    private func isLacked(_ thing: Held, _ entries: [HouseholdTodayEntry], _ roster: HouseholdTodayRoster) -> Bool {
        guard !entries.contains(where: { $0.mark.check == thing.mark.check }) else { return false }
        // Nobody takes a row by a device that is out over anything.
        guard roster.isCurrent(thing.row.device, of: thing.row.author) else { return entries.isEmpty }
        return !entries.contains { $0.isBetter(thanRank: Self.rank(of: thing.row), stamp: thing.row.header.stamp) }
    }

    /// A state goes only to a device that may have the dish it speaks of. Where the dish is not here, that is
    /// one that says it has it.
    private func mayHaveTheDish(of thing: Held, partner: Data, theirs: [HouseholdTodayName: [HouseholdTodayEntry]],
                                _ roster: HouseholdTodayRoster) -> Bool {
        guard thing.isState else { return true }
        let dish = HouseholdTodayName(dishOf: thing.row.header)
        guard let held = held[dish] else { return theirs[dish] != nil }
        return roster.mayPass(held.row, from: device, to: partner)
    }
}
