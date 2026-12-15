// HouseholdFridgeWording.swift
// Fernlet
//
// Sentences and small readings the fridge's screens put together (household step 4d): a tub's age in days and in words, who
// cooked it, the tags under it, what VoiceOver hears of it, the question Leftovers asks, and the two rows on Food. Pure: nothing
// here reads the store.

import FernletDomainModel
import FernletHousehold
import FernletUI
import Foundation

/// Puts the fridge's sentences together.
enum HouseholdFridgeWording {
    nonisolated private static func plain(_ line: LocalizedStringResource) -> String { AddressedCopy.plain(line) }

    // MARK: - Age

    /// How many days old a dish is at `now`: this device's calendar day of `now` less the day it was cooked. A dish cooked a
    /// little ahead of the clock is 0. A day is a calendar day, so a night with a clock change is one day too.
    nonisolated static func age(_ cookedAt: Date, now: Date, calendar: Calendar = .current) -> Int {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: cookedAt), to: calendar.startOfDay(for: now)).day ?? 0
        return max(days, 0)
    }

    /// Whether a tub is on its last day: it leaves at midnight.
    nonisolated static func isLastDay(_ cookedAt: Date, now: Date, calendar: Calendar = .current) -> Bool {
        age(cookedAt, now: now, calendar: calendar) >= HouseholdFridgeBoard.lastDay
    }

    /// "Cooked today", "1 day old", "2 days old", "3 days old", "4 days old, last day".
    nonisolated static func age(words days: Int) -> LocalizedStringResource {
        switch days {
        case ...0: HouseholdFridgeCopy.cookedToday
        case 1: HouseholdFridgeCopy.oneDayOld
        case 2: HouseholdFridgeCopy.twoDaysOld
        case 3: HouseholdFridgeCopy.threeDaysOld
        default: HouseholdFridgeCopy.lastDay
        }
    }

    /// The digit on a tub's paper label in the picture, or `nil` for a dish cooked today, which has no label.
    nonisolated static func label(days: Int) -> Int? { days > 0 ? min(days, HouseholdFridgeBoard.lastDay) : nil }

    // MARK: - A tub

    /// Who cooked a tub, as its row names them: "You", "Mike", or "Someone" while the name isn't known here.
    static func cook(_ tub: HouseholdFridgeTub) -> String {
        tub.isMine ? plain(HouseholdRecipeCopy.you) : tub.cook.name ?? plain(HouseholdPageCopy.someone)
    }

    /// "Cooked by you", "Cooked by Mike".
    static func cookedBy(_ tub: HouseholdFridgeTub) -> LocalizedStringResource {
        tub.isMine ? HouseholdTableCopy.cookedByYou : HouseholdTableCopy.cooked(by: cook(tub))
    }

    /// The tags under a tub: Mine, or that the person had some.
    nonisolated static func tags(_ tub: HouseholdFridgeTub) -> [LocalizedStringResource] {
        [tub.isPrivate ? HouseholdFridgeCopy.mineTag : nil, tub.hadSome ? HouseholdTableCopy.youHadSome : nil].compactMap { $0 }
    }

    /// "Turkey chili, 1 day old, Cooked by Mike, You had some": a tub to VoiceOver. The last day is said in words.
    static func spoken(_ tub: HouseholdFridgeTub, now: Date, calendar: Calendar = .current) -> String {
        ([tub.name, plain(age(words: age(tub.cookedAt, now: now, calendar: calendar))), plain(cookedBy(tub))] + tags(tub).map { plain($0) })
            .joined(separator: ", ")
    }

    // MARK: - Leftovers

    /// "Turkey chili goes in as a tub, cooked today at 6:10 PM.", or yesterday, or on a weekday.
    static func goesIn(_ offer: HouseholdLeftoversOffer, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> LocalizedStringResource {
        let time = HouseholdTableWording.time(offer.cookedAt, calendar: calendar, locale: locale)
        if calendar.isDate(offer.cookedAt, inSameDayAs: now) || offer.cookedAt > now { return HouseholdFridgeCopy.goesInToday(offer.dish, at: time) }
        if HouseholdTableWording.isYesterday(offer.cookedAt, now: now, calendar: calendar) { return HouseholdFridgeCopy.goesInYesterday(offer.dish, at: time) }
        var day = Date.FormatStyle.dateTime.weekday(.wide).locale(locale)
        (day.calendar, day.timeZone) = (calendar, calendar.timeZone)
        return HouseholdFridgeCopy.goesIn(offer.dish, on: offer.cookedAt.formatted(day), at: time)
    }

    /// The small line in the question: where Mine stays, while iCloud sync is off; otherwise that Mine stays in the person's
    /// own fridge, where Anyone's comes first. Where Mine comes first, nothing.
    nonisolated static func mineNote(_ offer: HouseholdLeftoversOffer) -> LocalizedStringResource? {
        if let device = offer.mineStaysOn { return HouseholdFridgeCopy.mineStaysOn(device) }
        return offer.mineFirst ? nil : HouseholdFridgeCopy.mineNote
    }

    // MARK: - On Food

    /// "2 dishes", or "Nothing on it".
    nonisolated static func dishes(_ count: Int) -> LocalizedStringResource {
        count > 0 ? HouseholdTableCopy.dishes(count) : HouseholdFridgeCopy.nothingOnIt
    }

    /// "4 tubs", or "Empty".
    nonisolated static func tubs(_ count: Int) -> LocalizedStringResource {
        count > 0 ? HouseholdFridgeCopy.tubs(count) : HouseholdFridgeCopy.empty
    }
}

/// Which of the two rows on Food show: the table and the fridge, always there in a household.
nonisolated struct HouseholdFoodRowsShown: Equatable, Sendable {
    /// How many dishes the table's row says; `nil`: no row.
    let table: Int?
    /// How many tubs the fridge's row says; `nil`: no row.
    let fridge: Int?

    /// The rows for these boards. None with no household or in a decoy (the boards are off); none either while Catch up in
    /// person is off here and both are empty. Somebody alone in the household has no table row while nothing is on it.
    init(table: HouseholdTableBoard, fridge: HouseholdFridgeBoard) {
        let isEmpty = table.table.dishes.isEmpty && fridge.tubs.isEmpty
        guard fridge.isOn, !(fridge.catchUpIsOff && isEmpty) else {
            (self.table, self.fridge) = (nil, nil)
            return
        }
        self.table = table.rowCount
        self.fridge = fridge.tubs.count
    }

    /// Whether neither shows: Food is today's.
    var isEmpty: Bool { table == nil && fridge == nil }
}
