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
    static func lowEnd(of line: String) -> String? { read(line)?.low }

    /// The two amounts of a range that opens `line`, or nil.
    static func ends(of line: String) -> (low: Double, high: Double)? { read(line)?.ends }

    /// A leading range: the line cut to its low amount, and its two amounts.
    private static func read(_ line: String) -> (low: String, ends: (low: Double, high: Double))? {
        let text = droppingApproximateMark(line)
        guard let range = text.range(of: "^" + number + joiner + number, options: [.regularExpression, .caseInsensitive]),
              let low = text.range(of: "^" + number, options: .regularExpression),
              let high = text[range].range(of: number + "$", options: .regularExpression),
              let lowAmount = value(text[low]), let highAmount = value(text[high]), lowAmount < highAmount else { return nil }
        let rest = text[range.upperBound...]
        guard let next = rest.first, !next.isNumber, !"/.,-–—".contains(next), rest.contains(where: \.isLetter),
              rest.range(of: containerPattern, options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        let separator = next.isWhitespace ? "" : " "
        return (String(text[low]) + separator + String(rest), (lowAmount, highAmount))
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

    /// When a wording's words mean its row.
    enum Use: Sendable, Equatable {
        /// Whatever the line says.
        case always
        /// Only by the spoon or the pinch: a counted "pepper" is the vegetable.
        case spoonOnly
        /// Not by the spoon: a spoon of "red pepper" is the spice.
        case notBySpoon
        /// Not by the teaspoon or the pinch: a teaspoon of "coriander" is the ground seed.
        case notByTeaspoon
        /// By the spoon or the tube: a spoon of British "tomato puree" is the paste.
        case spoonOrTube
        /// Not by weight or in a can, jar or other pack: a cup of "diced tomatoes" is fresh.
        case loose
        /// By the spoon or the pinch and not chopped: a spoon of "thyme" is the dried herb, a sprig or a cup the fresh one.
        case drySpoon
        /// By the spoon, the pinch or the weight: a counted "pimenton" is the vegetable.
        case spoonOrWeight
        /// By the teaspoon it may be another form ("dill" may be dried): one to check.
        case checkByTeaspoon
    }

    /// One line of the wording table: words a recipe names a food by, and the food they mean.
    struct Entry: Sendable, Equatable {
        /// What the words mean.
        enum Target: Sendable, Equatable {
            /// One catalog row.
            case row(UUID)
            /// A seasoning or sweetener that counts nothing.
            case nothing
        }
        /// The words, in either number ("spring onion" answers "spring onions").
        let words: String
        /// What they mean.
        let target: Target
        /// When they mean it.
        var use = Use.always
        /// The food is close, not the same (cream cheese for "philadelphia"): the row is one to check.
        var isToCheck = false
    }

    /// Words that mean one row, looked up before anything is searched (``entry(for:)``): the owner's picks
    /// (`RecipeApprovedFoods`). To add one, add its words to a line there, or a line with the row's FDC number;
    /// each is the owner's call. An entry answers a food that is exactly its words in their order ("chocolate
    /// milk" is no milk chocolate), plural-aware; a line that says more ("baby courgette") is searched as it stands and reaches the entry
    /// again once the extra word is left out. The words are FROZEN ENGLISH MATCHING INPUTS.
    static let entries: [Entry] = RecipeApprovedFoods.all.flatMap { pick in
        pick.words.components(separatedBy: ", ").map { words in
            Entry(words: words, target: pick.rowID.map(Entry.Target.row) ?? .nothing, use: pick.use, isToCheck: pick.isStandIn)
        }
    }

    /// The entry whose words are exactly `name`'s, or nil; the one that is always meant when several are.
    static func entry(for name: String) -> Entry? {
        let entries = entries(for: name)
        return entries.first { $0.use == .always } ?? entries.first
    }

    /// Every entry whose words are exactly `name`'s: one food by the spoon and another by the can.
    static func entries(for name: String) -> [Entry] { entriesByKey[key(of: name)] ?? [] }

    /// Whether `name` is only seasoning blends or sweeteners without calories, which count nothing (the owner's
    /// pick 11, 2026-12-03): such a line binds no food, and is not one nothing matched. The rule is
    /// `RecipeCountsNothing`'s, which a saved recipe reads too.
    static func countsNothing(_ name: String, amount: RecipeCountsNothing.Amount = .unstated) -> Bool {
        RecipeCountsNothing.isNothing(named: name, amount: amount)
    }

    /// Most words beside a food's name, on either side, that are read with it.
    static let maximumBeside = 3

    /// What of a line counts nothing in little: the food's name, or the third list's exact words around it, which the reader
    /// keeps apart ("dried celery leaf", "oregano sprig"), the longest first; never across a sign ("2 corn, husks removed" is
    /// no corn husk). Nil when it is a food that counts.
    static func seasoning(named name: String, in line: String) -> String? {
        let named = RecipeLinePieces.words(of: name)
        let piece = RecipeLinePieces.pieces(of: line).lazy.compactMap { words -> (words: [String], start: Int)? in
            RecipeLinePieces.position(of: named, in: words).map { (words, $0) }
        }.first
        guard let piece else { return countsNothing(name) ? name : nil }
        let start = piece.start, end = piece.start + named.count
        for before in (0...min(start, maximumBeside)).reversed() {
            for after in (0...min(piece.words.count - end, maximumBeside)).reversed() where before + after > 0 {
                let wording = piece.words[(start - before)..<(end + after)].joined(separator: " ")
                // "Dried sage leaf" is the owner's row, "sage leaf" in it no other spice.
                if entries(for: wording).contains(where: { $0.target != .nothing }) { return nil }
                if RecipeCountsNothing.isListedSpice(wording) { return wording }
            }
        }
        return countsNothing(name) ? name : nil
    }

    /// The largest number that may open a blend's name ("13 spice").
    static let maximumNumber = 14.0

    /// How much of its food a line says, as far as counting nothing goes: the top of a range ("2-3 tbsp"). A line with no
    /// amount says none.
    static func amount(of parsed: ParsedIngredientLine?, line: String) -> RecipeCountsNothing.Amount {
        guard let parsed else { return .unstated }
        if parsed.unitReading == .bottle { return .packed }
        // "7 spice" is the blend's name, and no seven of it.
        if RecipeUnit.normalized(parsed.unit) == .serving, parsed.quantity == parsed.quantity.rounded(), parsed.quantity < maximumNumber,
           countsNothing("\(Int(parsed.quantity)) " + parsed.name) { return .unstated }
        let low = parsed.quantity, high = RecipeAmountRange.ends(of: RecipeWebImporter.foldingVulgarFractions(line))
        // The unit's own amount may be another than the line's ("2-3 T" of 15 ml), so the top is read as a share of the low end.
        let top = high.flatMap { $0.low > 0 ? low * $0.high / $0.low : nil } ?? low
        return RecipeCountsNothing.amount(top, unit: parsed.unit, of: parsed.name)
    }

    /// Plurals that are only ever a unit: "grams flour" is no gram flour, "pounds cake" no pound cake.
    static let unitPlurals: Set<String> = ["grams", "pounds", "ounces"]

    /// What two wordings of one food share: their words' stems in order, joiners left out.
    private static func key(of name: String) -> String {
        let folded = LanguagePack.folded(name)
        let joined = folded.contains { $0 == "'" || $0 == "’" } ? folded.replacingOccurrences(of: "['’]s\\b", with: "s", options: .regularExpression) : folded
        return joined.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            .filter { !RecipeFoodWords.joiners.contains($0) }.map { unitPlurals.contains($0) ? $0 : FoodWordStem.of($0) }.joined(separator: " ")
    }

    /// ``entries`` by their words, in the table's order.
    private static let entriesByKey: [String: [Entry]] = Dictionary(grouping: entries) { key(of: $0.words) }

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

    /// The words to search for a variety USDA has no row of its own for, or a cheese named with the slices
    /// it is counted in ("swiss slices" is swiss, 2026-12-03: it bound a cake), or nil.
    static func plainQuery(for name: String) -> String? {
        if let cheese = withoutSliceWord(name) { return varietyQuery(for: cheese) ?? cheese }
        if let query = varietyQuery(for: name) { return query }
        // A line in the app's language is read by the catalog's words for it ("pimentón ahumado").
        let english = FoodQueryTranslation.english(for: name)
        return english == name ? nil : varietyQuery(for: english)
    }

    /// `name` without the slice word it ends on, when what is left is a cheese: a recipe default ("swiss",
    /// "american cheese") or words that say cheese. Nil otherwise: "apple slices" stays as it is.
    private static func withoutSliceWord(_ name: String) -> String? {
        var words = name.split(separator: " ").map(String.init)
        guard words.count >= 2, let last = words.last,
              RecipeAssumedAmount.countedSliceWords.contains(LanguagePack.folded(last)) else { return nil }
        words.removeLast()
        let rest = words.joined(separator: " ")
        let tokens = FoodItemSearch.searchTokens(in: rest)
        guard FoodPlainness.recipeDefaultID(for: tokens) != nil || tokens.contains("cheese") || tokens.contains("queso")
        else { return nil }
        return rest
    }

    /// ``plainQuery(for:)`` for words as they stand.
    private static func varietyQuery(for name: String) -> String? {
        let words = Set(LanguagePack.folded(name).split { !$0.isLetter }.map(String.init))
        guard !words.isEmpty else { return nil }
        return varieties.first { $0.food.isSubset(of: words) && words.isSubset(of: $0.food.union($0.varieties)) }?.query
    }
}
