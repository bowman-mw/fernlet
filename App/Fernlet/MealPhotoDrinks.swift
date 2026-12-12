import Foundation
import FernletDomainModel

/// Which foods of a meal photo are drinks, and which of them the person named (owner, 2026-12-12).
///
/// A drink in the picture is left out: telling one from its glass is too much to ask of a photo. A drink
/// the person typed in the meal's name ("tacos and a coke") is kept. The model is asked for the same, and
/// this is the rule in code, because the model does not always listen.
///
/// Every word and category here is a FROZEN matching input (localization wall): it is compared with the
/// model's English, the catalog's English, and what a person may type in English or Spanish. None is drawn.
nonisolated enum MealPhotoDrinks {
    /// The words for one kind of drink, English and Spanish, lowercased with the accents off. A typed
    /// word and the model's word name the same drink when both are in one list.
    static let kinds: [Set<String>] = [
        ["coke", "cola", "coca", "cocacola", "pepsi", "sprite", "fanta", "soda", "sodas", "pop", "refresco", "refrescos", "gaseosa"],
        ["water", "agua"],
        ["coffee", "cafe", "espresso", "latte", "cappuccino", "capuchino", "americano", "cortado", "mocha", "macchiato"],
        ["tea", "te", "matcha", "chai", "infusion"],
        ["juice", "jugo", "zumo"],
        ["lemonade", "limonada", "limeade", "aguafresca"],
        ["beer", "beers", "cerveza", "cervezas", "cana", "chela", "ale", "lager", "stout", "ipa"],
        ["wine", "vino", "champagne", "prosecco", "cava", "sangria"],
        ["cocktail", "cocktails", "coctel", "margarita", "mojito", "martini", "whiskey", "whisky", "vodka", "gin", "ginebra", "rum", "ron", "tequila", "mezcal"],
        ["kombucha"], ["horchata"],
        ["drink", "drinks", "beverage", "beverages", "bebida", "bebidas"]
    ]

    /// The kind that names any drink at all: typed, it keeps every drink in the picture.
    private static let anyDrink: Set<String> = ["drink", "drinks", "bebida", "bebidas"]

    /// Words that make a "juice" an ingredient, not something to drink.
    private static let cookingJuices: Set<String> = ["lemon", "lime"]

    /// Catalog categories that hold only drinks, lowercased, without the survey prefix.
    static let categories: Set<String> = [
        "alcohol", "alcoholic beverages", "beer", "beverages", "bottled water", "coffee",
        "diet soft drinks", "diet sport and energy drinks", "energy, protein & muscle recovery drinks",
        "enhanced water", "flavored or carbonated water", "fruit drinks", "iced & bottle tea",
        "liquor and cocktails", "non alcoholic beverages ready to drink", "other diet drinks", "other drinks",
        "plant based water", "soda", "soft drinks", "sport and energy drinks", "sport drinks", "tap water",
        "tea", "water", "wine"
    ]

    /// Whether a food's own words say it is a drink: its last word, before any "with" ("iced tea",
    /// "water with lemon"), so "water chestnuts", "beer batter" and "coffee cake" stay food.
    static func isDrink(named name: String) -> Bool {
        let words = headWords(of: name)
        guard let last = words.last, kinds.contains(where: { $0.contains(last) }) else { return false }
        return !(last == "juice" && words.contains(where: cookingJuices.contains))
    }

    /// Whether a food is a drink by its words, or by the catalog row it bound to.
    static func isDrink(named name: String, boundTo item: FoodItem) -> Bool {
        isDrink(named: name) || categories.contains(normalizedCategory(item.category))
    }

    /// Whether the person's own words name this drink, or drinks at large ("a burger and a drink").
    static func isNamed(_ drink: String, in typedName: String?) -> Bool {
        guard let typedName else { return false }
        let typed = Set(words(of: typedName))
        guard typed.isDisjoint(with: anyDrink) else { return true }
        let named = words(of: drink)
        guard typed.isDisjoint(with: named) else { return true }
        return kinds.contains { kind in !kind.isDisjoint(with: typed) && !kind.isDisjoint(with: named) }
    }

    /// The drinks the person typed as foods of their own ("a coke" in "tacos and a coke").
    static func drinks(in typedName: String?) -> [String] {
        guard let typedName else { return [] }
        return MealItemSplitter.items(from: typedName).filter { item in
            isDrink(named: item) && Set(words(of: item)).isDisjoint(with: anyDrink)
        }
    }

    /// A category as ``categories`` spells it: lowercase, single spaces, no survey prefix.
    static func normalizedCategory(_ category: String) -> String {
        let text = category.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let prefix = "survey (fndds) - "
        let bare = text.hasPrefix(prefix) ? String(text.dropFirst(prefix.count)) : text
        return bare.replacingOccurrences(of: " - ", with: " ")
    }

    /// The words that say what `name` is: those before "with" or "con".
    private static func headWords(of name: String) -> [String] {
        Array(words(of: name).prefix { $0 != "with" && $0 != "con" })
    }

    /// `text`'s words, lowercased, accents off, "coca-cola" as two.
    private static func words(of text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased().split { !$0.isLetter }.map(String.init)
    }
}
