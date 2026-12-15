// HouseholdFridgeReading.swift
// FernletHousehold
//
// The fridge's part of a reading (household step 4d): how old a tub is, and the Mine tubs of the person's own drawer. The shared
// tubs are read with the table, from the same rows (`HouseholdTableReading`).
//
// DAYS ARE THIS DEVICE'S. A tub's age is the number of calendar days between the day it was cooked and today, by the calendar this
// device uses now, so a tub put away tonight is "Cooked today" and it leaves at local midnight at the start of day 5. Two devices in
// different time zones may show one tub a day apart for a few hours; that is the person's own clock, and nothing is written of it.

import Foundation

/// The days of a tub.
nonisolated enum HouseholdFridgeDays {
    /// Days since the day `cookedAt` is in, by `calendar`: 0 for today. Negative for a dish dated ahead of this device's calendar.
    static func days(since cookedAt: Date, now: Date, calendar: Calendar) -> Int {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: cookedAt), to: calendar.startOfDay(for: now)).day
        return days ?? Int.max
    }

    /// A tub's age at `now`, 0 to ``HouseholdTub/lastDay``; `nil` once it has left, or for one cooked more than a day ahead of this
    /// device's clock. One dated a little ahead is "Cooked today".
    static func age(of cookedAt: Date, now: Date, calendar: Calendar) -> Int? {
        guard cookedAt <= now.addingTimeInterval(HouseholdTableReading.aheadSeconds) else { return nil }
        let age = max(days(since: cookedAt, now: now, calendar: calendar), 0)
        return age <= HouseholdTub.lastDay ? age : nil
    }

    /// How long after its last day a Mine row is kept in the drawer before it is removed: a day. The reading hides it from the start of
    /// day 5; a device of the person's whose clock is ahead, or in a later time zone, must not take it from the others before then.
    static let removalMargin = 1
    /// When a tub leaves: the start of the fifth day after the one it was cooked on.
    static func leavesAt(_ cookedAt: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: HouseholdTub.lastDay + 1, to: calendar.startOfDay(for: cookedAt))
            ?? cookedAt.addingTimeInterval(TimeInterval(HouseholdTub.lastDay + 1) * 24 * 60 * 60)
    }
}

/// What one reading needs to make a tub, beside the rows.
nonisolated struct HouseholdTableLooking: Sendable {
    /// This person.
    let me: HouseholdMemberID
    /// Their devices' signing keys.
    let devices: [Data]
    /// This device's.
    let device: Data
    /// What they said of dishes.
    let answers: HouseholdDishAnswers
    /// Whether anything can be kept in their drawer: without it there is no Mine.
    let maySay: Bool
    /// The rest of what the reading has at hand.
    let atHand: HouseholdTableAtHand

    /// A tub of a dish that was read.
    func tub(_ key: HouseholdDishKey, _ read: HouseholdDishReading, age: Int, isPrivate: Bool, canShare: Bool) -> HouseholdTub {
        let isMine = key.owner == me
        return HouseholdTub(key: key, isMine: isMine, isPrivate: isPrivate, content: read.content, cookedAt: read.cookedAt, yield: read.yield, age: age,
                            leavesAt: HouseholdFridgeDays.leavesAt(read.cookedAt, calendar: atHand.calendar), fromMeal: read.fromMeal, hasRecipe: !read.isCopy,
                            said: answers.said(of: key, devices: devices), canShare: canShare, canKeep: !isPrivate && isMine && maySay)
    }
}

extension HouseholdTableReading {
    typealias Looking = HouseholdTableLooking

    /// The Mine tubs of this person's drawer, but those of a dish that is a shared tub too (that one is shown), those whose cook is
    /// blocked (hidden, and kept), those past their last day (hidden), and those that are none. A day after that they are noted in
    /// ``overTubs``, to be removed.
    mutating func readMine(_ drawer: HouseholdDrawer?, blocked: Set<HouseholdMemberID>, _ looking: Looking,
                           shared: Set<HouseholdDishKey>) -> [HouseholdTub] {
        guard let drawer else { return [] }
        let now = looking.atHand.now, calendar = looking.atHand.calendar
        var tubs: [HouseholdTub] = []
        // R2: bounded by the rows one drawer holds (HouseholdDrawer.maxRows).
        for row in drawer.visible(.mineTub) {
            guard let body = HouseholdMineTubBody(decoding: row.body), let owner = body.owner, let dish = body.dish else { continue }
            let key = HouseholdDishKey(owner: owner, item: row.item)
            guard let read = owner == looking.me ? HouseholdDishReading(own: dish, item: row.item)
                    : HouseholdDishReading(theirs: dish, item: row.item, hiddenName: looking.atHand.hiddenName) else { continue }
            if HouseholdFridgeDays.days(since: read.cookedAt, now: now, calendar: calendar) > HouseholdTub.lastDay + HouseholdFridgeDays.removalMargin {
                overTubs.append(row.item)
                continue
            }
            guard !blocked.contains(owner), !shared.contains(key),
                  let age = HouseholdFridgeDays.age(of: read.cookedAt, now: now, calendar: calendar) else { continue }
            let onBoard = stands[key].map { $0.standing != .off } ?? false
            tubs.append(looking.tub(key, read, age: age, isPrivate: true, canShare: owner == looking.me || onBoard))
        }
        return tubs
    }
}
