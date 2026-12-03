// RecipeLineWording.swift
// AIProviders
//
// How recipe lines word an amount or a food that the catalog words another way (the owner's picks of
// 2026-12-02, after the Mac and Cheese import that could not be saved): a range of amounts ("3-4 cups"
// is the low end, to check), a food left to the cook ("your pasta of choice" is pasta, to check), and a
// variety USDA has no row of its own for ("smoked paprika" is paprika, "mild-medium cheddar" cheddar).
//
// Recipe lines only: the typed meal search never reads this. Every word is a FROZEN matching input,
// compared folded, never display copy: `LocalizationBoundaryTests.frozenRecipeLineWording` pins them.

import Foundation
import FernletDomainModel

/// A range of amounts at the start of a line, read as its low end.
nonisolated enum RecipeAmountRange {
    /// One amount: "1 1/2", "3/4", "2.5" or "3".
    static let number = #"(\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?)"#
    /// What stands between a range's two amounts: a dash, or "to", "or", "a", "o" (Spanish),
    /// "à" (French) and "bis" (German).
    static let joiner = #"(?:\s*[-–—]\s*|\s+(?:to|or|a|o|à|bis)\s+)"#
    /// A container after the second amount: "1 - 15 oz can beans" is one can, not a range.
    static let containerPattern =
        #"^[\s-]*(?:oz|ounces?|g|grams?|ml|l|lbs?|pounds?)\.?\)?\s+(?:can|jar|tin|package|pkg|packet|bag|box|bottle|carton|container|tub|block|stick)s?\b"#
    /// Marks that open an approximate amount ("~3 cups", "≈ 3 cups").
    static let approximateMarks: Set<Character> = ["~", "≈"]

    /// `line` without a leading "~" or "≈" before its amount; unchanged when no amount follows.
    static func droppingApproximateMark(_ line: String) -> String {
        guard let first = line.first, approximateMarks.contains(first) else { return line }
        let rest = line.drop { approximateMarks.contains($0) || $0.isWhitespace }
        return rest.first?.isNumber == true ? String(rest) : line
    }

    /// `line` with a leading range cut to its low amount ("3-4 cups milk" is "3 cups milk"), or nil when
    /// it opens with none. The second amount must be the larger and have words after it.
    static func lowEnd(of line: String) -> String? {
        let text = droppingApproximateMark(line)
        guard let range = text.range(of: "^" + number + joiner + number, options: [.regularExpression, .caseInsensitive]),
              let low = text.range(of: "^" + number, options: .regularExpression),
              let high = text[range].range(of: number + "$", options: .regularExpression),
              let lowAmount = value(text[low]), let highAmount = value(text[high]), lowAmount < highAmount else { return nil }
        let rest = text[range.upperBound...]
        guard let next = rest.first, !next.isNumber, !"/.,-–—".contains(next), rest.contains(where: \.isLetter),
              rest.range(of: containerPattern, options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        let separator = next.isWhitespace ? "" : " "
        return String(text[low]) + separator + String(rest)
    }

    /// An amount's value: whole, fraction or both.
    private static func value(_ text: Substring) -> Double? {
        let parts = text.split(separator: " ").prefix(2).map { part -> Double? in
            let halves = part.split(separator: "/").compactMap { Double($0) }
            guard let first = halves.first else { return nil }
            guard halves.count == 2 else { return first }
            return halves[1] > 0 ? first / halves[1] : nil
        }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        return parts.compactMap { $0 }.reduce(0, +)
    }
}

/// The words a recipe line names its food by, folded to the ones the catalog is searched with.
nonisolated enum RecipeFoodWording {
    /// Openers of a food left to the cook.
    static let choiceOpeners: [String] = [
        "your favorite ", "your favourite ", "your preferred ", "your choice of ", "any kind of ", "any type of ",
        "choice of ", "favorite ", "favourite ", "your ", "any ", "tu ", "cualquier "
    ]
    /// Endings of a food left to the cook.
    static let choiceEndings: [String] = [
        " of your choice", " of your choosing", " of choice", " you like", " you prefer", " you have",
        " de tu preferencia", " de tu eleccion", " que prefieras", " que tengas", " a tu gusto"
    ]
    /// A variety worded onto a food that USDA keeps one row of: every word of the line's food must be
    /// `food`'s, or one of `varieties`, and it must say all of `food`'s words.
    struct Variety: Sendable, Equatable {
        /// Words the food must say.
        let food: Set<String>
        /// Words it may say besides.
        let varieties: Set<String>
        /// The words the catalog is searched with.
        let query: String
    }
    /// The varieties, first match first.
    static let varieties: [Variety] = [
        Variety(food: ["paprika"], varieties: ["smoked", "sweet", "hot", "regular", "hungarian", "spanish", "ground"], query: "paprika"),
        Variety(food: ["cheddar"], varieties: cheddarWords, query: "cheddar cheese"),
        Variety(food: ["gouda"], varieties: ["smoked", "aged", "young", "cheese"], query: "gouda cheese"),
        Variety(food: ["pepper", "jack"], varieties: ["cheese", "monterey"], query: "monterey cheese"),
        Variety(food: ["monterey", "jack"], varieties: ["cheese"], query: "monterey cheese"),
        Variety(food: ["monterrey", "jack"], varieties: ["cheese"], query: "monterey cheese"),
        Variety(food: ["colby", "jack"], varieties: ["cheese"], query: "colby cheese"),
        Variety(food: ["american", "cheese"], varieties: ["white", "yellow", "deli", "singles", "single", "slices", "slice"], query: "american cheese"),
        // A bare "oil" bound almond oil ("vegetable oil" palm kernel) and a bare "broth" fish broth: the shortest names.
        Variety(food: ["oil"], varieties: ["cooking", "neutral"], query: "canola oil"),
        Variety(food: ["broth"], varieties: [], query: "chicken broth"),
        Variety(food: ["stock"], varieties: [], query: "chicken broth"),
        Variety(food: ["cayenne"], varieties: ["ground"], query: "cayenne pepper"),
        Variety(food: ["aceite", "oliva"], varieties: ["de", "virgen", "extra"], query: "olive oil"),
        Variety(food: ["aceite"], varieties: ["de", "cocina"], query: "canola oil"),
        Variety(food: ["caldo"], varieties: ["de", "pollo"], query: "chicken broth")
    ]
    /// How a cheddar's age and colour are worded.
    static let cheddarWords: Set<String> = [
        "mild", "medium", "sharp", "extra", "mature", "aged", "white", "yellow", "orange", "cheese", "and", "or"
    ]

    /// One line of the wording table: words a recipe names a food by, and the food they mean.
    struct Entry: Sendable, Equatable {
        /// What the words mean.
        enum Target: Sendable, Equatable {
            /// One catalog row.
            case row(UUID)
            /// The words the catalog is searched with instead.
            case words(String)
        }
        /// The words, in any order and either number ("spring onion" answers "spring onions").
        let words: String
        /// What they mean.
        let target: Target
        /// The food is close, not the same ("cotija" read as feta): the row is one to check.
        var isToCheck = false
    }

    /// Words that mean one row or other words, looked up before anything is searched (``entry(for:)``).
    ///
    /// Empty on 2026-12-02: each entry is the owner's call. To add some, add lines here, for example
    /// `Entry(words: "courgette", target: .words("zucchini"))` or
    /// `Entry(words: "ap flour", target: .row(allPurposeID))`. An entry answers a food that is exactly its
    /// words, in any order, plural-aware; a line that says more ("baby courgette") is searched as it
    /// stands and reaches the entry again once the extra word is left out. The words are FROZEN ENGLISH
    /// MATCHING INPUTS: pin them in `LocalizationBoundaryTests.frozenRecipeFoodMatching`.
    static let entries: [Entry] = []

    /// The entry whose words are exactly `name`'s, or nil.
    static func entry(for name: String) -> Entry? {
        guard !entries.isEmpty else { return nil }
        let stems = Set(LanguagePack.folded(name).split { !$0.isLetter }.map { FoodWordStem.of(String($0)) })
        return entryByStems[stems]
    }

    /// ``entries`` by their words' stems, the first of two alike kept.
    private static let entryByStems: [Set<String>: Entry] = Dictionary(
        entries.map { entry in (Set(entry.words.split(separator: " ").map { FoodWordStem.of(String($0)) }), entry) },
        uniquingKeysWith: { kept, _ in kept })

    /// `name` without the words that leave the food to the cook ("your pasta of choice" is "pasta"), or
    /// nil when it carries none or nothing else is left.
    static func openChoice(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let folded = LanguagePack.folded(trimmed)
        guard folded.count == trimmed.count else { return nil }
        let lead = choiceOpeners.first { folded.hasPrefix($0) }?.count ?? 0
        let tail = choiceEndings.first { folded.hasSuffix($0) }?.count ?? 0
        guard lead > 0 || tail > 0, lead + tail < trimmed.count else { return nil }
        let rest = trimmed.dropFirst(lead).dropLast(tail).trimmingCharacters(in: .whitespaces)
        return rest.count >= FoodItemSearch.minimumQueryLength ? rest : nil
    }

    /// The words to search for a variety USDA has no row of its own for, or nil.
    static func plainQuery(for name: String) -> String? {
        if let query = varietyQuery(for: name) { return query }
        // A line in the app's language is read by the catalog's words for it ("pimentón ahumado").
        let english = FoodQueryTranslation.english(for: name)
        return english == name ? nil : varietyQuery(for: english)
    }

    /// ``plainQuery(for:)`` for words as they stand.
    private static func varietyQuery(for name: String) -> String? {
        let words = Set(LanguagePack.folded(name).split { !$0.isLetter }.map(String.init))
        guard !words.isEmpty else { return nil }
        return varieties.first { $0.food.isSubset(of: words) && words.isSubset(of: $0.food.union($0.varieties)) }?.query
    }
}
