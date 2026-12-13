import Foundation
import FernletDomainModel

/// Which foods of a meal photo are drinks, and which of them the person named (owner, 2026-12-12).
///
/// A drink in the picture is left out: telling one from its glass is too much to ask of a photo. A drink
/// the person typed in the meal's name ("tacos and a coke") is kept. The model is not
/// asked for this: with a line about drinks it called a smoothie no food (tested 2026-12-12), and it never
/// listed a typed drink at all. So the rule is here, in code.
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

    /// The drinks the person typed as foods of their own ("a coke" in "tacos and a coke", "una coca" in
    /// "tacos y una coca"), in English or Spanish whatever the app runs in.
    static func drinks(in typedName: String?) -> [String] {
        guard let typedName else { return [] }
        return MealItemSplitter.items(from: typedName, languages: bothLanguages).filter { item in
            let words = plainWords(of: item)
            if plainDrinks[words.joined(separator: " ")] != nil { return true }
            guard Set(words).isDisjoint(with: anyDrink) else { return false }
            return isDrink(named: item) || words.first.map(spanishHeads.contains) == true
        }
    }

    /// What to look a typed drink up as: its plain row in ``plainDrinks``, else its English, else its own
    /// words. The catalog's best hit for a bare "pepsi" was a bottled water, and for "lemonade" a can of
    /// frozen concentrate.
    static func catalogName(forTyped drink: String) -> String {
        let typed = plainWords(of: drink).joined(separator: " ")
        guard !typed.isEmpty else { return drink }
        if let plain = plainDrinks[typed] { return plain }
        let english = FoodQueryTranslation.english(for: typed, languages: bothLanguages)
        return plainDrinks[english] ?? english
    }

    /// The catalog's plain row for a drink named by its brand or its everyday word. FROZEN matching input.
    /// Milk is left out on purpose: "cereal with milk" would gain a whole glass.
    static let plainDrinks: [String: String] = [
        "coke": cola, "coca": cola, "coca cola": cola, "cocacola": cola, "cola": cola, "pepsi": cola, "pop": cola,
        "sodas": cola, "soft drink": cola,
        "diet coke": dietCola, "coke zero": dietCola, "diet pepsi": dietCola, "pepsi zero": dietCola, "diet soda": dietCola,
        "coca light": dietCola, "coca zero": dietCola, "coca cola light": dietCola, "coca cola zero": dietCola,
        "latte": "coffee latte", "cappuccino": "coffee cappuccino", "capuchino": "coffee cappuccino", "cafe con leche": "coffee latte",
        "black coffee": "coffee", "americano": "coffee", "coffee brewed": "coffee", "cafe negro": "coffee",
        "lemonade": "lemonade fruit juice drink", "green tea": greenTea, "tea green": greenTea, "te verde": greenTea,
        "iced tea": icedTea, "tea iced": icedTea, "hot chocolate": "hot chocolate", "energy drink": "energy drink",
        "sparkling water": "water", "mineral water": "water", "water carbonated": "water", "agua mineral": "water"
    ]
    private static let cola = "soda"
    private static let dietCola = "soft drink cola diet"
    private static let greenTea = "tea hot leaf green"
    private static let icedTea = "tea iced brewed black unsweetened"

    /// English and Spanish, in the Spanish of the app's own region when it runs in one.
    private static var bothLanguages: InputLanguages {
        InputLanguages([.spanish], localization: InputLanguages.current.localization)
    }

    /// Spanish puts the drink first: "jugo de naranja", "vino tinto", "agua con gas".
    private static let spanishHeads: Set<String> = [
        "agua", "cafe", "cerveza", "jugo", "limonada", "refresco", "te", "vino", "zumo"
    ]

    /// Words in front of a drink that are not its name: "a glass of red wine", "una lata de cerveza".
    private static let leadingWords: Set<String> = [
        "a", "an", "the", "some", "one", "of", "glass", "cup", "can", "bottle", "mug",
        "un", "una", "el", "la", "de", "vaso", "copa", "taza", "lata", "botella"
    ]

    /// `text`'s words without the ``leadingWords`` in front.
    private static func plainWords(of text: String) -> [String] {
        Array(words(of: text).drop(while: leadingWords.contains))
    }

    /// What one drink of `item` weighs, from the portions its own source states: one can, bottle, shot or
    /// glass (``FoodPortionReader/oneDrinkPortion(in:)``), else one cup, else eight fluid ounces. Nil when it
    /// states none of them, so no size is invented.
    static func oneDrinkGrams(of item: FoodItem) -> Double? {
        if let one = FoodPortionReader.oneDrinkPortion(in: item.portions) { return one.gramWeight }
        let single = item.portions.prefix(FoodPortionReader.maxPortionsRead).filter { $0.amount == 1 && $0.hasValidGramMeasure }
        if let cup = single.first(where: { $0.unit == "cup" || $0.unit.hasPrefix("cup (8 fl oz") || $0.unit.hasPrefix("cup 8 fl oz") }) {
            return cup.gramWeight
        }
        // A few rows label a whole glass "fl oz" (240 g), so the weight must be one ounce's.
        return single.first { $0.unit.hasPrefix("fl oz") && $0.gramWeight < 40 }.map { $0.gramWeight * fluidOuncesInAGlass }
    }

    /// The fluid ounces of one glass of a drink whose source states only fluid ounces, such as a juice.
    private static let fluidOuncesInAGlass = 8.0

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
