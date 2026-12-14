// HouseholdTodayBoard+Shares.swift
// FernletHousehold
//
// How much of a board is one person's. Counted from what counts most, and never from what came first, so
// that every phone ends with the same rows (see `HouseholdTodayBoard`).

import Foundation

extension HouseholdTodayBoard {
    /// The people who may have a share: everyone who is in, as far as there are shares, in the order they came in;
    /// then, where places are free, those who have gone and still have something here, in the same order.
    func peopleWithAShare(_ roster: HouseholdTodayRoster) -> Set<HouseholdMemberID> {
        let present = roster.members.prefix(HouseholdTodayBounds.maxShares)
        let gone = roster.inOrder(Set(held.values.map(\.row.author)).subtracting(roster.members))
        return Set(present).union(gone.prefix(HouseholdTodayBounds.maxShares - present.count))
    }

    /// The names of what a person wrote, apart from states, that is past their share: everything after the
    /// 24th in order, and everything that has more than the allowed bytes above it.
    func namesOverTheShare(of author: HouseholdMemberID, _ roster: HouseholdTodayRoster, now: Date) -> [HouseholdTodayName] {
        Self.overTheShare(held.values.filter { $0.row.author == author && !$0.isState }.map(\.self), self, roster, now: now)
    }

    private static func overTheShare(_ things: [Held], _ board: HouseholdTodayBoard, _ roster: HouseholdTodayRoster,
                                     now: Date) -> [HouseholdTodayName] {
        let theirs = things.map { (weight: board.weight($0.row, roster, now: now), name: $0.mark.name, size: $0.row.bytes.count) }
            .sorted { $1.weight < $0.weight }
        var over: [HouseholdTodayName] = []
        var bytesAbove = 0
        for (index, thing) in theirs.enumerated() {
            if index >= HouseholdTodayBounds.maxItemsPerMember || bytesAbove > HouseholdTodayBounds.bytesPerMemberBeforeTheLast {
                over.append(thing.name)
            }
            bytesAbove += thing.size
        }
        return over
    }

    /// Holds everybody to their share: of dishes, walks and other things, and of what they said became of dishes,
    /// the newest of it, whoever's the dishes are and whether they are here or not. Somebody with no share has
    /// nothing here.
    mutating func holdShares(_ roster: HouseholdTodayRoster, now: Date) {
        let people = peopleWithAShare(roster)
        var over: [HouseholdTodayName] = []
        for (author, things) in Dictionary(grouping: held.values, by: \.row.author) {
            guard people.contains(author) else {
                over += things.map(\.mark.name)
                continue
            }
            over += Self.overTheShare(things.filter { !$0.isState }, self, roster, now: now)
            over += things.filter(\.isState).map { (weight: weight($0.row, roster, now: now), name: $0.mark.name) }
                .sorted { $1.weight < $0.weight }.dropFirst(HouseholdTodayBounds.maxStatesPerMember).map(\.name)
        }
        for name in over { held[name] = nil }
    }
}
