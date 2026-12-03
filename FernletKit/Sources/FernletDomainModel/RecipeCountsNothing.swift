// RecipeCountsNothing.swift
// FernletDomainModel
//
// The seasoning blends and the sweeteners without calories that count nothing in a recipe (the owner's pick 11,
// 2026-12-03). One rule, read by the recipe import, the editor and a saved recipe alike (2026-12-03): a name
// counts nothing only when every food it names does, so the sugar of "sugar & stevia" and the steak of "steak with
// seasoning" are never lost.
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
    /// Words that may stand beside a sweetener and say its form ("Swerve confectioners", "stevia packet").
    static let sweetenerForms: Set<String> = [
        "brown", "golden", "granulated", "powdered", "powder", "confectioner", "icing", "packet", "drop", "liquid", "lakanto", "pure"
    ]
    /// Words that say the sweetener stands in for sugar ("Swerve brown sugar").
    static let sugarWords: Set<String> = ["sugar", "sweetener"]
    /// A sweetener blended with sugar counts ("Splenda Sugar Blend").
    static let blendWord = "blend"
    /// Words between two foods of one name, English and Spanish.
    static let joints: Set<String> = ["and", "or", "with", "in", "plus", "y", "o", "con"]
    /// Signs between two foods of one name.
    static let signs = "&+/,;()"
    /// Words that name nothing beside a food.
    static let fillers: Set<String> = ["a", "an", "the", "of", "to", "taste", "some", "your", "favorite", "favourite", "optional", "more", "extra"]
    /// Most foods of one name read (R2).
    static let maximumParts = 8

    /// Whether every food `name` names counts nothing.
    public static func isNothing(named name: String) -> Bool {
        // "Herb and garlic seasoning" is one blend, "steak + seasoning" two foods.
        if !name.contains(where: signs.contains) {
            let whole = words(of: plain(name)).map(FoodWordStem.of)
            if isOne(of: blendKeys, whole) || isOne(of: sweetenerKeys, whole) { return true }
        }
        let parts = parts(of: name)
        return !parts.isEmpty && parts.allSatisfy(isNothing(part:))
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

    /// Whether one food's words count nothing.
    static func isNothing(part: [String]) -> Bool {
        let stems = part.filter { !fillers.contains($0) }.map(FoodWordStem.of)
        guard !stems.isEmpty else { return false }
        if isOne(of: blendKeys, stems) || isOne(of: blendKeys, stems.filter { !blendEndings.contains($0) }) { return true }
        guard !stems.contains(blendWord) else { return false }
        let formed = stems.filter { !sweetenerForms.contains($0) }
        return isOne(of: sweetenerKeys, stems) || isOne(of: sweetenerKeys, formed)
            || isOne(of: sweetenerKeys, formed.filter { !sugarWords.contains($0) })
    }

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
