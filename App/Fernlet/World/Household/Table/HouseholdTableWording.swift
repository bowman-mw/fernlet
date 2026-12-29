// HouseholdTableWording.swift
// Fernlet
//
// Sentences and small readings the shared table's screens put together (step 3b): when a dish was cooked and when it leaves,
// who is here, the line on the strip, and where a helping goes in the day. Pure: nothing here reads the store.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletScoring
import FernletUI
import Foundation

/// Puts the table's sentences together.
enum HouseholdTableWording {
    nonisolated private static func plain(_ line: LocalizedStringResource) -> String { AddressedCopy.plain(line) }

    // MARK: - A dish

    /// "Cooked today, 6:10 PM", "Cooked yesterday, 6:10 PM", "Cooked Friday, 6:30 PM".
    static func cooked(_ date: Date, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let time = time(date, calendar: calendar, locale: locale)
        if calendar.isDate(date, inSameDayAs: now) { return plain(HouseholdTableCopy.cookedToday(time)) }
        if isYesterday(date, now: now, calendar: calendar) { return plain(HouseholdTableCopy.cookedYesterday(time)) }
        var day = Date.FormatStyle.dateTime.weekday(.wide).locale(locale)
        (day.calendar, day.timeZone) = (calendar, calendar.timeZone)
        return plain(HouseholdTableCopy.cooked(on: date.formatted(day), at: time))
    }

    /// "6:10 PM", as this device writes a time.
    static func time(_ date: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
    }

    /// Whether `date` is in the day before `now`, by the calendar.
    static func isYesterday(_ date: Date, now: Date, calendar: Calendar = .current) -> Bool {
        calendar.date(byAdding: .day, value: -1, to: now).map { calendar.isDate(date, inSameDayAs: $0) } ?? false
    }

    /// "Leaves today", "Leaves tomorrow"; `nil` while it stays longer.
    static func leaves(_ date: Date, now: Date, calendar: Calendar = .current) -> LocalizedStringResource? {
        if calendar.isDate(date, inSameDayAs: now) || date < now { return HouseholdTableCopy.leavesToday }
        return calendar.date(byAdding: .day, value: 1, to: now).map { calendar.isDate(date, inSameDayAs: $0) } == true ? HouseholdTableCopy.leavesTomorrow : nil
    }

    /// Who a dish is from, as its card names them: "You", "Sam", or "Someone" while the name isn't known here.
    static func cook(_ dish: HouseholdTableDish, in board: HouseholdTableBoard) -> String {
        dish.isMine ? plain(HouseholdRecipeCopy.you) : board.cook(dish)?.name ?? plain(HouseholdPageCopy.someone)
    }

    /// "Cooked by you", "Cooked by Sam".
    static func cookedBy(_ dish: HouseholdTableDish, in board: HouseholdTableBoard) -> LocalizedStringResource {
        dish.isMine ? HouseholdTableCopy.cookedByYou : HouseholdTableCopy.cooked(by: cook(dish, in: board))
    }

    /// The tags under a dish: that the person had some, and that it is about to leave.
    static func tags(_ dish: HouseholdTableDish, now: Date, calendar: Calendar = .current) -> [LocalizedStringResource] {
        [dish.said == .had ? HouseholdTableCopy.youHadSome : nil, leaves(dish.leavesAt, now: now, calendar: calendar)].compactMap { $0 }
    }

    /// "Garlic bread, Cooked today, 6:20 PM, Cooked by Sam, You had some": a dish to VoiceOver.
    static func spoken(_ dish: HouseholdTableDish, in board: HouseholdTableBoard, now: Date, withTags: Bool = true, calendar: Calendar = .current, locale: Locale = .current) -> String {
        ([dish.name, cooked(dish.cookedAt, now: now, calendar: calendar, locale: locale), plain(cookedBy(dish, in: board))]
            + (withTags ? tags(dish, now: now, calendar: calendar).map { plain($0) } : [])).joined(separator: ", ")
    }

    /// The picture of a dish where it has no photo: the recipe book's own rule.
    static func icon(_ dish: HouseholdTableDish) -> DishArt.Icon {
        RecipeTileModel.icon(for: dish.content.recipe, foods: RecipeTileModel.foodIndex(dish.content.foods))
    }

    // MARK: - Lists

    /// "Turkey chili and Garlic bread".
    static func names(_ names: [String], locale: Locale = .current) -> String { names.formatted(.list(type: .and).locale(locale)) }

    /// "Mike is here", "Mike and Sam are here", "Mike and 2 others are here"; `nil` for nobody.
    static func here(_ people: [String], locale: Locale = .current) -> String? {
        guard let first = people.first else { return nil }
        switch people.count {
        case 1: return plain(HouseholdTableCopy.isHere(first))
        case 2: return plain(HouseholdTableCopy.areHere(names(people, locale: locale)))
        default: return plain(HouseholdTableCopy.othersAreHere(first, others: people.count - 1))
        }
    }

    /// The two lines of the card that asks: who is here and what is on the table, or with nobody to name what is on it and what
    /// that is.
    static func ask(_ dishes: [HouseholdTableDish], here people: [String], locale: Locale = .current) -> (title: String, detail: String)? {
        guard let first = dishes.first else { return nil }
        let onIt = plain(dishes.count == 1 ? HouseholdTableCopy.isOn(first.name) : HouseholdTableCopy.dishesAreOn(dishes.count))
        if let here = here(people, locale: locale) { return (here, onIt) }
        return (plain(HouseholdTableCopy.dishesAreOn(dishes.count)), names(dishes.map(\.name), locale: locale))
    }

    // MARK: - The line on the strip

    /// The meal inside a sentence: "dinner".
    static func word(_ meal: MealType, locale: Locale = .current) -> String { meal.displayName.lowercased(with: locale) }

    /// The line's words, why a dish stays here under them, and what a tap does.
    static func line(_ line: HouseholdTableLine, in board: HouseholdTableBoard, locale: Locale = .current)
        -> (text: LocalizedStringResource, detail: LocalizedStringResource?, action: LocalizedStringResource?) {
        guard line.isOn else {
            let text = line.meal.map { HouseholdTableCopy.justYour(word($0, locale: locale)) } ?? HouseholdTableCopy.justYours
            return line.isTooLong ? (text, HouseholdTableCopy.tooLong, nil) : (text, nil, HouseholdTableCopy.putOn)
        }
        guard let notice = board.lineNotice else { return (HouseholdTableCopy.on(for: board.household), nil, HouseholdTableCopy.takeOff) }
        let why = notice == .switchIsOff ? HouseholdTableCopy.switchIsOff : HouseholdTableCopy.localNetworkIsOff
        return (HouseholdTableCopy.onOnThisOnly(board.device), why, HouseholdTableCopy.takeOff)
    }

    /// The line as VoiceOver is told it, after what was logged: "On the table for Maple Street".
    static func spoken(_ line: HouseholdTableLine, in board: HouseholdTableBoard, locale: Locale = .current) -> String {
        let words = self.line(line, in: board, locale: locale)
        return [words.text, words.detail].compactMap { $0 }.map { plain($0) }.joined(separator: ", ")
    }

    // MARK: - Where a helping goes

    /// "Yesterday's dinner": the answer's first letter is a capital in every language.
    static func yesterdays(_ meal: MealType, locale: Locale = .current) -> String {
        let words = plain(HouseholdTableCopy.yesterdays(word(meal, locale: locale)))
        return String(words.prefix(1)).uppercased(with: locale) + words.dropFirst()
    }

    /// "Goes in your day as dinner at 6:10 PM. …", or that each goes in at its own time.
    static func goesIn(_ helpings: [HouseholdTableHelping], calendar: Calendar = .current, locale: Locale = .current) -> LocalizedStringResource? {
        guard let first = helpings.first else { return nil }
        let clock = time(first.time, calendar: calendar, locale: locale)
        let isOneTime = helpings.allSatisfy { $0.meal == first.meal && time($0.time, calendar: calendar, locale: locale) == clock && calendar.isDate($0.time, inSameDayAs: first.time) }
        return isOneTime ? HouseholdTableCopy.goesIn(as: word(first.meal, locale: locale), at: clock) : HouseholdTableCopy.goInEach
    }
}

/// How much of one dish, while the sheet is open: None until an amount is chosen.
struct HouseholdTableDraft: Equatable {
    /// The amount, once it isn't None.
    var choice = ChosenAmount.oneServing
    /// Whether it is None.
    var isNone = true
    /// For a dish cooked yesterday: whether it was had today.
    var isToday = false

    /// Whether the sheet asks when it was had: the dish was cooked yesterday, by the calendar.
    static func asksWhen(_ dish: HouseholdTableDish, now: Date, calendar: Calendar = .current) -> Bool {
        HouseholdTableWording.isYesterday(dish.cookedAt, now: now, calendar: calendar)
    }

    /// When it was had: when it was cooked, for a dish of today and for yesterday's dinner; otherwise now.
    func time(of dish: HouseholdTableDish, now: Date, calendar: Calendar = .current) -> Date {
        let wasCookedThen = calendar.isDate(dish.cookedAt, inSameDayAs: now) || (Self.asksWhen(dish, now: now, calendar: calendar) && !isToday)
        return wasCookedThen ? min(dish.cookedAt, now) : now
    }

    /// What goes in the day; `nil` for None.
    func helping(of dish: HouseholdTableDish, now: Date, calendar: Calendar = .current) -> HouseholdTableHelping? {
        guard !isNone, choice.isLoggable(for: dish.amountSubject) else { return nil }
        let time = time(of: dish, now: now, calendar: calendar)
        return HouseholdTableHelping(key: dish.key, amount: LoggedAmount(choice, of: dish.amountSubject), meal: Self.meal(at: time, calendar: calendar), time: time)
    }

    /// The meal of a time, by the app's own rule.
    static func meal(at time: Date, calendar: Calendar = .current) -> MealType {
        MealParser.classifyMealType("", hour: calendar.component(.hour, from: time))
    }
}

extension HouseholdTableDish {
    /// What its amount is of: the servings that were cooked, where the cook said.
    var amountSubject: AmountSubject { AmountSubject(recipe: content.recipe, cookedServings: yield) }

    /// The macros of a number of servings, from the foods that came with the dish.
    func macros(servings: Double) -> Macros {
        let nothing = Macros(protein: 0, carbs: 0, fat: 0)
        guard servings.isFinite, servings > 0 else { return nothing }
        if let page = content.recipe.webImport { return page.macros.scaled(by: servings) }
        return MealBuilder.mealFromRecipe(content.recipe, mealType: .snack, foodItems: content.foods, servings: servings)?.macros ?? nothing
    }
}
