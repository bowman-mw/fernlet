// HouseholdTodayBoard+Shares.swift
// FernletHousehold
//
// How much of a board is one person's. Counted from what counts most, and never from what came first, so
// that every phone ends with the same rows (see `HouseholdTodayBoard`).

import Foundation

extension HouseholdTodayBoard {
    /// The people who may have a share: everyone who is in, then, where places are free, those who have gone
    /// and still have something here, in id order.
    func peopleWithAShare(_ roster: HouseholdTodayRoster) -> Set<HouseholdMemberID> {
        let present = roster.members.prefix(HouseholdTodayBounds.maxShares)
        let gone = Set(held.values.map(\.row.author)).subtracting(present).sorted()
        return Set(present).union(gone.prefix(HouseholdTodayBounds.maxShares - present.count))
    }

    /// The names of what a person wrote, apart from states, that is past their share: everything after the
    /// 24th in order, and everything that has more than the allowed bytes above it.
    func namesOverTheShare(of author: HouseholdMemberID, _ roster: HouseholdTodayRoster, now: Date) -> [HouseholdTodayName] {
        let theirs = held.values.filter { !$0.isState && $0.row.author == author }
            .map { (weight: weight($0.row, roster, now: now), name: $0.mark.name, size: $0.row.bytes.count) }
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

    /// Holds every person's dishes, walks and other things to their share.
    mutating func holdShares(_ roster: HouseholdTodayRoster, now: Date) {
        let people = peopleWithAShare(roster)
        let authors = Set(held.values.filter { !$0.isState }.map(\.row.author))
        var over: [HouseholdTodayName] = []
        for author in authors {
            if people.contains(author) {
                over += namesOverTheShare(of: author, roster, now: now)
            } else {
                over += held.values.filter { !$0.isState && $0.row.author == author }.map(\.mark.name)
            }
        }
        turnAway(over, now: now)
    }

    /// Holds the states that wait for their dish to 32 a person, the newest ones. Those of a dish that is
    /// here are not counted: there is one to a dish.
    mutating func holdWaitingStates(_ roster: HouseholdTodayRoster, now: Date) {
        let people = peopleWithAShare(roster)
        let waiting = held.values.filter { $0.isState && !holdsDish(of: $0.row.header) }
        var over: [HouseholdTodayName] = []
        for (author, states) in Dictionary(grouping: waiting, by: \.row.author) {
            let ordered = states.map { (weight: weight($0.row, roster, now: now), name: $0.mark.name) }
                .sorted { $1.weight < $0.weight }
            let room = people.contains(author) ? HouseholdTodayBounds.maxWaitingStatesPerMember : 0
            over += ordered.dropFirst(room).map(\.name)
        }
        turnAway(over, now: now)
    }

    private mutating func turnAway(_ names: [HouseholdTodayName], now: Date) {
        for name in names {
            guard let thing = held.removeValue(forKey: name) else { continue }
            refuse(thing, until: now.addingTimeInterval(HouseholdTodayBounds.refusalSeconds), forRoom: true)
        }
    }
}
