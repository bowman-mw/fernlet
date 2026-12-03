// RecipeCountsNothing.swift
// FernletDomainModel
//
// The seasoning blends and the sweeteners without calories that count nothing in a recipe (the owner's pick 11,
// 2026-12-03), and the spices no catalog row is of (`RecipeCountsNothing.spices`, the third list). One rule, read by the
// recipe import, the editor and a saved recipe alike (2026-12-03): a name counts nothing only when every food it names
// does, so the sugar of "sugar & stevia" and the steak of "steak with seasoning" are never lost, and a seasoning only in
// so little of it (`RecipeCountsNothing.Amount`).
//
// FROZEN ENGLISH MATCHING INPUTS, folded and compared whole, never shown: `RecipeSeasoningTests` pins every list.

import Foundation

/// Whether a recipe's food words name only what counts nothing. Pure word matching.
public nonisolated enum RecipeCountsNothing {
    /// The owner's seasoning blends, in the singular, the first list's and the second's.
    public static let blends: [String] = [
        "cajun seasoning", "creole seasoning", "old bay", "tony chachere", "lemon pepper", "steak seasoning", "jerk seasoning",
        "blackening seasoning", "adobo seasoning", "sazon", "tajin", "zaatar", "sumac", "msg", "five spice", "star anise", "asafoetida",
        "curry leaf",
        "italian seasoning", "mixed herb", "dried mixed herb", "italian herb", "herbes de provence", "herb de provence",
        "garam masala", "chaat masala", "tandoori masala", "curry masala", "all purpose seasoning", "mixed spice",
        "herb and garlic seasoning", "garlic and herb seasoning", "greek seasoning", "bbq seasoning", "bbq rub", "dry rub",
        "burger seasoning", "montreal steak seasoning", "fajita spice", "taco spice", "jerk spice", "cajun", "cajun spice",
        "shawarma spice", "shawarma seasoning", "piri piri seasoning", "peri peri seasoning", "ras el hanout", "baharat",
        "togarashi", "shichimi togarashi", "adobo", "mrs dash", "chinese 5 spice", "chinese five spice", "5 spice",
        "za'atar"
    ]
    /// The owner's sweeteners without calories.
    public static let sweeteners: [String] = [
        "erythritol", "monk fruit", "monk fruit sweetener", "swerve", "allulose", "stevia", "truvia", "zero calorie sweetener",
        "sugar substitute", "splenda",
        "monkfruit", "monkfruit sweetener", "monk fruit sweetener with erythritol", "lakanto",
        "lakanto monkfruit sweetener", "brown sugar swerve", "swerve brown sugar", "brown swerve", "brown sugar substitute",
        "brown sugar erythritol", "powdered erythritol", "powdered swerve", "powdered sweetener", "confectioners swerve",
        "sweetener", "granulated sweetener", "sweetener of choice", "stevia drop", "liquid stevia",
        "zero calorie brown sugar", "sugar free sweetener", "golden monk fruit sweetener", "brown monk fruit sweetener"
    ]
    /// Words that may follow a blend's name ("Old Bay seasoning", "five spice powder").
    static let blendEndings: Set<String> = ["seasoning", "powder", "blend"]
    /// Words that may stand beside a sweetener named by its own name and say its form ("Swerve confectioners", "stevia packet").
    /// Never beside the bare word: a "liquid sweetener" is honey or syrup.
    static let sweetenerForms: Set<String> = [
        "golden", "granulated", "powdered", "powder", "confectioner", "icing", "packet", "drop", "liquid", "lakanto", "pure"
    ]
    /// Words that say a named sweetener is one ("Swerve sweetener"). Sugar is not among them: "Truvia brown sugar" is sold with it.
    static let sweetenerWords: Set<String> = ["sweetener"]
    /// A sweetener blended with sugar counts ("Splenda Sugar Blend").
    static let blendWord = "blend"
    /// Words between two foods of one name, English and Spanish.
    static let joints: Set<String> = ["and", "or", "with", "in", "plus", "y", "o", "con"]
    /// Signs between two foods of one name.
    static let signs = "&+/,;()"
    /// Words that name nothing beside a food, English and Spanish: how much of it, and what it is for.
    static let fillers: Set<String> = [
        "a", "an", "the", "of", "to", "taste", "some", "your", "favorite", "favourite", "optional", "more", "extra", "for", "serve", "serving", "garnish", "topping", "as", "needed",
        "al", "gusto", "para", "servir", "decorar", "adornar"
    ]
    /// Most foods of one name read (R2).
    static let maximumParts = 8

    /// What one food's words are, when they count nothing.
    enum Kind: Sendable {
        /// A seasoning, so little of which counts nothing.
        case seasoning
        /// A sweetener without calories, which counts nothing at any amount.
        case sweetener
    }

    /// Whether every food `name` names counts nothing in so much of it.
    public static func isNothing(named name: String, amount: Amount = .unstated) -> Bool {
        let kinds = kinds(named: name)
        guard !kinds.isEmpty else { return false }
        return kinds.allSatisfy { kind in
            switch kind {
            case .sweetener?: true
            case .seasoning?: amount.isLittle
            case nil: false
            }
        }
    }

    /// Whether `name` is only sweeteners without calories, which stand in for as much sugar.
    public static func isSweetener(named name: String) -> Bool {
        let kinds = kinds(named: name)
        return !kinds.isEmpty && kinds.allSatisfy { $0 == .sweetener }
    }

    /// Words and signs that join a food and the seasoning it comes with.
    static let seasoningJoints = #"\s+(?:with|and|plus)\s+|\s*[&+]\s*"#

    /// The food of a name that is a food and the seasonings or sweeteners it comes with, folded: "beef" of "beef with
    /// seasoning", "brown sugar" of "brown sugar plus sugar substitute". Nil for any other name, a blend's own ("garlic and
    /// herb seasoning") among them.
    public static func food(besideSeasoningIn name: String) -> String? {
        guard kinds(named: name).contains(where: { $0 != nil }) else { return nil }
        let parts = plain(name).replacingOccurrences(of: seasoningJoints, with: "\n", options: .regularExpression).split(separator: "\n").prefix(maximumParts)
        guard parts.count > 1, let food = parts.first.map(String.init), kind(part: words(of: food)) == nil,
              !RecipeSeasonings.isSeasoning(named: food), parts.dropFirst().allSatisfy({ kind(part: words(of: String($0))) != nil }) else { return nil }
        return food
    }

    /// What each food of `name` is; nil for one that counts. The name is one food when the lists write it whole.
    static func kinds(named name: String) -> [Kind?] {
        // "Herb and garlic seasoning" is one blend, "steak + seasoning" two foods.
        if let whole = spiceKind(tokens(of: name)) { return [whole] }
        if !name.contains(where: signs.contains) {
            let whole = words(of: plain(name)).map(FoodWordStem.of)
            if isOne(of: blendKeys, whole) { return [.seasoning] }
            if isOne(of: sweetenerKeys, whole) { return [.sweetener] }
        }
        return parts(of: name).map(kind(part:))
    }

    /// `name` folded, with "Tony Chachere's" and "confectioners'" one word each.
    private static func plain(_ name: String) -> String {
        LanguagePack.folded(name).filter { $0 != "'" && $0 != "\u{2019}" }
    }

    private static func words(of text: String) -> [String] {
        text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// The foods of `name`, each its folded words, cut at commas, joints and signs.
    static func parts(of name: String) -> [[String]] {
        let pieces = plain(name).split { signs.contains($0) }
        return pieces.prefix(maximumParts).flatMap { piece -> [[String]] in
            return words(of: String(piece)).split { joints.contains($0) }.map(Array.init)
        }.prefix(maximumParts).map { $0 }
    }

    /// What one food's words are, or nil when they count.
    static func kind(part: [String]) -> Kind? {
        let said = part.filter { !fillers.contains($0) }, stems = said.map(FoodWordStem.of)
        guard !stems.isEmpty else { return nil }
        if let spice = spiceKind(part) ?? spiceKind(said) { return spice }
        if isOne(of: blendKeys, stems) || isOne(of: blendKeys, stems.filter { !blendEndings.contains($0) }) { return .seasoning }
        guard !stems.contains(blendWord) else { return nil }
        // "Granulated Swerve sweetener" is Swerve; a "liquid sweetener" is none of the list's.
        let formed = stems.filter { !sweetenerForms.contains($0) }, named = formed.filter { !sweetenerWords.contains($0) }
        let isSweetener = isOne(of: sweetenerKeys, stems) || (!named.isEmpty && (isOne(of: sweetenerKeys, formed) || isOne(of: sweetenerKeys, named)))
        return isSweetener ? .sweetener : nil
    }

    /// The seasoning `words` are in the owner's third list, as they stand or in the singular: exact words, with nothing added.
    private static func spiceKind(_ words: [String]) -> Kind? {
        guard !words.isEmpty, words.count <= maximumSpiceWords else { return nil }
        if spiceKeys.contains(words.joined(separator: " ")) { return .seasoning }
        return spiceKeys.contains(words.map(FoodWordStem.of).joined(separator: " ")) ? .seasoning : nil
    }

    /// Whether `name` is exactly one of the third list's spices, in either number.
    public static func isListedSpice(_ name: String) -> Bool { spiceKind(tokens(of: name)) != nil }

    /// The words of a whole name, an ampersand among them; none when it holds a sign that parts two foods.
    private static func tokens(of name: String) -> [String] {
        let spaced = plain(name).replacingOccurrences(of: "&", with: " & ")
        guard !spaced.contains(where: { $0 != "&" && signs.contains($0) }) else { return [] }
        return spaced.split { !$0.isLetter && !$0.isNumber && $0 != "&" }.map(String.init)
    }

    /// Most words of one of the third list's names.
    static let maximumSpiceWords = 6
    /// The third list by its words. Built when first asked for, off any screen's first frame.
    private static let spiceKeys: Set<String> = Set(spices.map { word in
        // Written folded already; only a sign or a hyphen parts it otherwise.
        word.contains { $0 == "'" || $0 == "-" || $0 == "&" } ? tokens(of: word).joined(separator: " ") : word
    })

    /// Whether `stems` are one of `keys`, written apart or as one word ("monkfruit").
    private static func isOne(of keys: Set<String>, _ stems: [String]) -> Bool {
        !stems.isEmpty && keys.contains(stems.joined())
    }

    private static let blendKeys = keys(of: blends)
    private static let sweetenerKeys = keys(of: sweeteners)

    private static func keys(of names: [String]) -> Set<String> {
        Set(names.map { name in name.split(separator: " ").map { FoodWordStem.of(String($0)) }.joined() })
    }
}
