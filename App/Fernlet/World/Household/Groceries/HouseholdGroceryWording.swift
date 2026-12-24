// HouseholdGroceryWording.swift
// Fernlet
//
// Sentences and small readings the groceries screens put together (step 3c): a line's name and amount as this device says them,
// what VoiceOver hears of one, what was typed into a field read as a name and an amount, a dinner's day, and the text that is
// shared. Pure: nothing here reads the store.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import FoodCatalog
import Foundation

/// Puts the groceries screens' sentences together.
enum HouseholdGroceryWording {
    nonisolated private static func plain(_ line: LocalizedStringResource) -> String { AddressedCopy.plain(line) }

    // MARK: - A line

    /// The line's name as this device shows it: a catalog food in its language, anything else as it was typed.
    static func name(_ line: HouseholdGroceryLine) -> String { FoodNames.shown(line.name) }

    /// "Turkey chili, Lentil soup": the dinners a line is for, as far as they may be named; `nil` for none.
    static func dinners(_ line: HouseholdGroceryLine) -> String? {
        let names = line.dinnerNames
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    /// "Onions, 3, Turkey chili, Lentil soup": a line to VoiceOver.
    static func spoken(_ line: HouseholdGroceryLine) -> String {
        [name(line), amount(line.amount), dinners(line)].compactMap { $0 }.joined(separator: ", ")
    }

    /// A line's icon: the same table as a recipe's ingredients, with the few things only a grocery list has.
    static func sprite(_ name: String) -> WorldSprite { HouseholdGrocerySprites.sprite(named: name) }

    // MARK: - Amounts

    /// How much, as the line says it: "3", "1 lb", "2 cups", "1 medium (118 g)", "1 box"; `nil` where nothing was said.
    static func amount(_ amount: HouseholdGroceryAmount) -> String? {
        switch amount {
        case .none: return nil
        case .text(let typed):
            let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
            return typed.isEmpty ? nil : typed
        case .measure(let quantity, let token, let grams):
            guard let unit = RecipeUnit.normalized(token) else {
                let count = [AmountNumber.display(quantity), RecipePortionWords.shown(token, count: quantity)].joined(separator: " ").trimmingCharacters(in: .whitespaces)
                return grams.map { "\(count) (\(AmountText.measure($0, unit: .gram)))" } ?? count
            }
            return measure(quantity, unit: unit)
        }
    }

    private static func measure(_ quantity: Double, unit: RecipeUnit) -> String {
        switch unit {
        // "3", as a shopping list says it: the unit of a whole thing is the thing.
        case .each: return AmountNumber.display(quantity)
        case .serving: return AmountText.servings(quantity)
        case .milligram, .gram, .kilogram, .milliliter, .liter, .ounce, .pound: return AmountText.measure(quantity, unit: unit)
        case .fluidOunce, .cup, .tablespoon, .teaspoon, .glass, .slice, .piece:
            return "\(AmountNumber.display(quantity)) \(word(unit, isOne: quantity <= 1))"
        }
    }

    /// The unit's word beside a number. The catalog has the plural ("Cups", "Tazas"); one of it drops the last letter, which is
    /// right for each of these words in both languages. The spoons have a short form of their own.
    private static func word(_ unit: RecipeUnit, isOne: Bool, locale: Locale = .current) -> String {
        if unit == .fluidOunce { return unit.rawValue }
        if unit == .tablespoon { return plain(isOne ? HouseholdGroceryCopy.tablespoon : HouseholdGroceryCopy.tablespoons) }
        if unit == .teaspoon { return plain(isOne ? HouseholdGroceryCopy.teaspoon : HouseholdGroceryCopy.teaspoons) }
        // "Glass (12 US fl oz)": the size is for the unit menu.
        if unit == .glass { return String(unit.label.prefix { $0 != "(" }).trimmingCharacters(in: .whitespaces).lowercased(with: locale) }
        let many = unit.label.lowercased(with: locale)
        return isOne && many.hasSuffix("s") ? String(many.dropLast()) : many
    }

    /// What somebody typed as an amount: "5", "2 cups", or their own words. Nothing typed is no amount.
    static func amount(from typed: String) -> HouseholdGroceryAmount {
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return .none }
        if let count = AmountNumber.parse(typed) { return .measure(count, unit: RecipeUnit.each.rawValue) }
        let words = typed.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        if let (count, used) = number(leading: words), let unit = RecipeUnit.normalized(words.dropFirst(used).joined(separator: " ")) {
            return .measure(count, unit: unit.rawValue)
        }
        return .text(String(typed.prefix(maxAmountCharacters)))
    }

    /// The longest amount a field takes.
    static let maxAmountCharacters = 40
    /// The longest name a field takes.
    static let maxNameCharacters = 120

    // MARK: - What is typed into Add something

    /// The number `words` begin with, and how many of them it takes: "1 1/2" is two. `nil` when nothing comes after it.
    private static func number(leading words: [String]) -> (count: Double, words: Int)? {
        // R2: two words, or one.
        for taken in [2, 1] where words.count > taken {
            if let count = AmountNumber.parse(words.prefix(taken).joined(separator: " ")) { return (count, taken) }
        }
        return nil
    }

    /// What people buy things in: a number and one of these before a name is its amount ("1 box birthday cookies"). And what garlic
    /// comes in.
    private static let packs: Set<String> = [
        "box", "boxes", "jar", "jars", "can", "cans", "bag", "bags", "pack", "packs", "packet", "packets", "bottle", "bottles", "bunch", "bunches",
        "loaf", "loaves", "carton", "cartons", "roll", "rolls", "dozen", "clove", "cloves",
        "caja", "cajas", "bote", "botes", "frasco", "frascos", "lata", "latas", "bolsa", "bolsas", "paquete", "paquetes", "botella", "botellas",
        "manojo", "manojos", "barra", "barras", "rollo", "rollos", "docena", "docenas", "diente", "dientes"
    ]

    /// "2 cups milk", "1 1/2 cups flour", "3 onions", "1 box birthday cookies", "Milk": a name, and the amount written before it. A number that
    /// belongs to the name stays there ("2% milk", "7up"); anything it doesn't know is the name as it was typed.
    static func typed(_ text: String) -> (name: String, amount: HouseholdGroceryAmount)? {
        let line = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNameCharacters))
        guard !line.isEmpty else { return nil }
        let all = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        // A number and nothing else ("1 1/2") is what was typed, and no amount of anything.
        guard AmountNumber.parse(line) == nil, let (count, used) = number(leading: all) else { return (line, .none) }
        let words = Array(all.dropFirst(used))
        if words.count >= 2, packs.contains(words[0].lowercased()) {
            return (name(after: 1, of: words), .text(all.prefix(used + 1).joined(separator: " ")))
        }
        // R2: a unit of two words ("fl oz"), or of one.
        for taken in [2, 1] where words.count > taken {
            if let unit = RecipeUnit.normalized(words.prefix(taken).joined(separator: " ").lowercased()) {
                return (name(after: taken, of: words), .measure(count, unit: unit.rawValue))
            }
        }
        return (name(words), .measure(count, unit: RecipeUnit.each.rawValue))
    }

    /// The name after a unit of `taken` words, without the "of" between them.
    private static func name(after taken: Int, of words: [String]) -> String {
        let rest = Array(words.dropFirst(taken))
        return name(rest.count >= 2 && ["of", "de"].contains(rest[0].lowercased()) ? Array(rest.dropFirst()) : rest)
    }

    /// Words as a name, with a capital first letter as the list's other names have.
    private static func name(_ words: [String]) -> String {
        let name = words.joined(separator: " ")
        return name.prefix(1).localizedUppercase + name.dropFirst()
    }

    /// What to look for among the basics for a typed name: as it was typed, and the frozen name of a suggestion this device
    /// words that way ("Leche" is Milk).
    static func basicNames(_ typed: String) -> [String] {
        let folded = fold(typed)
        return [typed] + HouseholdGrocerySuggestions.all.filter { fold($0.word) == folded && $0.token != typed }.map(\.token)
    }

    /// The same for a whole field: the name that was read out of it, and the words as they stand, whose own reading may know an
    /// amount this one doesn't. Nothing typed has none.
    static func basicNames(inField text: String) -> [String] {
        guard let typed = typed(text) else { return [] }
        return basicNames(typed.name) + [text]
    }

    // MARK: - The basics

    /// A basic as this device says it: one of the suggestions in its language, anything else as it was typed.
    static func basic(_ basic: HouseholdGroceryBasic) -> String { suggestion(basic)?.word ?? basic.name }

    /// The suggestion a basic was added from.
    static func suggestion(_ basic: HouseholdGroceryBasic) -> HouseholdGrocerySuggestion? {
        HouseholdGrocerySuggestions.all.first { fold($0.token) == fold(basic.name) }
    }

    /// The suggestions that aren't among the basics yet.
    static func suggestions(beside basics: [HouseholdGroceryBasic]) -> [HouseholdGrocerySuggestion] {
        let held = Set(basics.map { fold($0.name) })
        return HouseholdGrocerySuggestions.all.filter { !held.contains(fold($0.token)) && !held.contains(fold($0.word)) }
    }

    /// "Milk, olive oil, paper towels": the basics in a row's second line; `nil` for none.
    static func list(_ basics: [HouseholdGroceryBasic]) -> String? {
        let words = basics.map { basic($0) }
        guard let first = words.first else { return nil }
        return ([first] + words.dropFirst().map { $0.prefix(1).localizedLowercase + $0.dropFirst() }).joined(separator: ", ")
    }

    private static func fold(_ word: String) -> String {
        word.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    // MARK: - Which dinners?

    /// The lines under the title: "From the planner, this week.", "… next week.", or "From the planner, Dec 6 – 12.", and that nothing
    /// is planned then. `shown` is a day of the planner's week, `nil` for this one.
    static func planned(_ shown: Date?, isEmpty: Bool, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> [String] {
        let week = HouseholdGroceryWeek.interval(of: shown ?? now, calendar: calendar)
        guard let week, week != HouseholdGroceryWeek.interval(of: now, calendar: calendar) else {
            return [plain(isEmpty ? HouseholdGroceryCopy.nothingPlanned : HouseholdGroceryCopy.fromThePlanner)]
        }
        var line = plain(HouseholdGroceryCopy.fromThePlannerNextWeek)
        if week != HouseholdGroceryWeek.interval(of: now, later: 1, calendar: calendar), let last = calendar.date(byAdding: .day, value: 6, to: week.start) {
            let days = Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated).day()
            line = plain(HouseholdGroceryCopy.fromThePlanner(days.format(week.start ..< last)))
        }
        return isEmpty ? [line, plain(HouseholdGroceryCopy.nothingPlannedThen)] : [line]
    }

    /// "Monday · 5 things", "Thursday, breakfast · 3 things"; "5 things" for one picked from the recipe book.
    static func detail(_ dinner: HouseholdGroceryChoice, locale: Locale = .current) -> String {
        guard let day = dinner.day else { return plain(HouseholdGroceryCopy.things(dinner.things)) }
        var said = day.formatted(.dateTime.weekday(.wide).locale(locale))
        said = said.prefix(1).localizedUppercase + said.dropFirst()
        if let meal = dinner.meal, meal != .dinner {
            said = plain(HouseholdGroceryCopy.dayAndMeal(said, meal: meal.displayName.lowercased(with: locale)))
        }
        return plain(HouseholdGroceryCopy.dayAndThings(said, count: dinner.things))
    }

    /// "Add 2 dinners", or "Add 2" with a meal that isn't a dinner among them.
    static func addButton(_ ticked: [HouseholdGroceryChoice]) -> LocalizedStringResource {
        ticked.allSatisfy(\.isDinner) ? HouseholdGroceryCopy.addDinners(ticked.count) : HouseholdGroceryCopy.add(ticked.count)
    }

    /// "It's there once, for 4. …"; without the number where there is none, or where it is there more than once.
    static func again(_ already: HouseholdGroceryDinner) -> LocalizedStringResource {
        guard already.times <= 1, let cookFor = already.cookFor else { return HouseholdGroceryCopy.thereAlready }
        return HouseholdGroceryCopy.thereOnce(cookFor)
    }

    // MARK: - Notices and text

    /// "Onions are on this iPhone's list only", "Milk is on this iPhone's list only". English has to choose; a name in the
    /// plural ends in an s, but for a few words that always do.
    static func onThisOnly(_ thing: String, device: String) -> LocalizedStringResource {
        let last = thing.lowercased().split(separator: " ").last.map(String.init) ?? ""
        let isMany = last.hasSuffix("s") && !last.hasSuffix("ss") && !last.hasSuffix("us")
        return isMany ? HouseholdGroceryCopy.areOnThisOnly(thing, device: device) : HouseholdGroceryCopy.isOnThisOnly(thing, device: device)
    }

    /// The person's Just you list as text: what Leave offers to copy. Both what is still to get and what is in its basket, since
    /// both go; `nil` while there is nothing. With groceries switched off here it is still in the drawer, and goes just the same.
    static func justYouList(_ board: HouseholdGroceryBoard) -> String? {
        let lines = justYouLines(board.shelf)
        return lines.isEmpty ? nil : text(lines)
    }

    /// Every line of Just you, what is still to get and then what is in its basket, also with groceries switched off here.
    static func justYouLines(_ shelf: HouseholdGroceryShelf) -> [HouseholdGroceryLine] {
        shelf.isOn ? shelf.mine + shelf.mineBasket : shelf.mineWhileOff
    }

    /// The text that is shared or copied: the heading, then "- Onions (3)" for each line. No dinner and no household in it.
    static func text(_ lines: [HouseholdGroceryLine]) -> String {
        let heading = String(localized: "grocery.shareText.title", defaultValue: "Shopping list",
                             comment: "First line of the shopping list Fernlet shares to Notes or another app")
        return ([heading, ""] + lines.map { asText($0) }).joined(separator: "\n")
    }

    /// "- Onions (3)".
    static func asText(_ line: HouseholdGroceryLine) -> String { "- " + name(line) + (amount(line.amount).map { " (\($0))" } ?? "") }
}
