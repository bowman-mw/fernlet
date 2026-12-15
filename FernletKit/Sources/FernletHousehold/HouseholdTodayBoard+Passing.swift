// HouseholdTodayBoard+Passing.swift
// FernletHousehold
//
// What a phone tells a housemate's phone it holds, and what it then hands over (household step 3a). It
// gives everything the board holds and each row's `passing` allows, so one phone brings another what a
// third wrote though those two never met.
//
// THE LIST TELLS NO MORE THAN THE ROWS WOULD. It names a row to a phone only where that phone may have the row from
// here, or wrote it, or has offered it. Otherwise somebody blocked could read off it, at every housemate's phone,
// that something is kept from them, whose it is and the very moment it was written. A phone that holds an older
// copy of what is left out offers it, and is told from then on "not this very row", which it knew.

import Foundation

extension HouseholdTodayBoard {
    /// The list a swap sends the device `partner`: the rows held that it may know of, then those it offered that need
    /// not be offered again.
    public func list(for partner: Data, roster view: HouseholdRosterView, now: Date) -> [HouseholdTodayEntry] {
        let roster = HouseholdTodayRoster(view)
        var entries: [HouseholdTodayEntry] = []
        for name in held.keys.sorted() {
            guard let thing = held[name], mayTell(of: thing, to: partner, roster, now: now) else { continue }
            let givesWay = thing.row.header.stamp.isHeld(at: now)
                || (!thing.isState && !roster.isCurrent(thing.row.device, of: thing.row.author))
            entries.append(givesWay ? .notThisOne(thing.mark) : HouseholdTodayEntry(
                mark: thing.mark, rank: Self.rank(of: thing.row), stamp: thing.row.header.stamp))
        }
        let listed = Set(entries.map(\.mark))
        entries += refused.filter { $0.value.offeredBy.contains(partner) && $0.value.holds(at: now) && !listed.contains($0.key) }.keys
            .sorted { ($0.name, HouseholdHex.string($0.check)) < ($1.name, HouseholdHex.string($1.check)) }
            .map(HouseholdTodayEntry.notThisOne)
        return Array(entries.prefix(HouseholdTodayBounds.maxEntries))
    }

    /// Whether the device `partner` may be told that this row is here: it wrote the row, or could be handed it. What
    /// became of a dish that is not here is told to nobody but its writer: whether the partner may have the dish is
    /// not known. Step 4d: unless the dish is a tub (a "fridge" state of it is here), which outlives its dish's row: then such a
    /// word goes as far as the strictest state of that dish here may go, which is the dish's own reach when they were written,
    /// narrowed when its cook blocks someone.
    func mayTell(of thing: Held, to partner: Data, _ roster: HouseholdTodayRoster, now: Date) -> Bool {
        if thing.row.device == partner { return true }
        guard roster.mayPass(thing.row, from: device, to: partner) else { return false }
        guard thing.isState else { return true }
        if let dish = held[HouseholdTodayName(dishOf: thing.row.header)], !dish.row.header.isExpired(at: now) {
            return roster.mayPass(dish.row, from: device, to: partner)
        }
        return mayPassAsATub(thing, to: partner, roster)
    }

    /// Whether a state of a dish that is not here may go to `partner` (step 4d): as far as the strictest state of the dish here.
    private func mayPassAsATub(_ thing: Held, to partner: Data, _ roster: HouseholdTodayRoster) -> Bool {
        let header = thing.row.header
        let states = held.values.filter { $0.isState && $0.row.header.owner == header.owner && $0.row.header.item == header.item }
        guard states.contains(where: { $0.row.header.dishState == .fridge }),
              let strictest = states.max(by: { $0.row.header.passing.rawValue < $1.row.header.passing.rawValue }) else { return false }
        return roster.mayPass(strictest.row, from: device, to: partner)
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
                && mayHaveTheDish(of: thing, partner: partner, theirs: theirs, roster, now: now)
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
        let rank = Self.rank(of: thing.row), stamp = thing.row.header.stamp
        guard !entries.contains(where: { $0.isOf(thing.mark, rank: rank, stamp: stamp) }) else { return false }
        // Nobody takes a dish by a device that is out over anything.
        guard thing.isState || roster.isCurrent(thing.row.device, of: thing.row.author) else { return entries.isEmpty }
        return !entries.contains { $0.isBetter(thanRank: rank, stamp: stamp) }
    }

    /// A state goes only to a device that may have the dish it speaks of. Where the dish is not here, that is
    /// one that says it has it, or (step 4d) has an older word of this very place, or may have the tub (``mayTell(of:to:_:now:)``).
    private func mayHaveTheDish(of thing: Held, partner: Data, theirs: [HouseholdTodayName: [HouseholdTodayEntry]],
                                _ roster: HouseholdTodayRoster, now: Date) -> Bool {
        guard thing.isState else { return true }
        let dish = HouseholdTodayName(dishOf: thing.row.header)
        guard let held = held[dish], !held.row.header.isExpired(at: now) else {
            return theirs[dish] != nil || theirs[thing.mark.name] != nil || mayPassAsATub(thing, to: partner, roster)
        }
        return roster.mayPass(held.row, from: device, to: partner)
    }
}
