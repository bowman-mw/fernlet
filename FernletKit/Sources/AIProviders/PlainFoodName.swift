// PlainFoodName.swift
// AIProviders
//
// A catalog row's name as a cook would say it, for a prompt (2026-12-12). USDA files food back to front
// with its state behind commas ("Egg, whole, raw", "Cheese, cheddar"), and the on-device model answered
// the swap question for "Egg, whole, raw" with a refusal every time while "eggs" worked every
// time. Only the prompt reads this: the catalog, the recipe and the screen keep the row's own name.

import Foundation
import FernletDomainModel

/// Turns a catalog food name into the plain name a cook would use. See the file header.
public nonisolated enum PlainFoodName {
    /// `food`'s name in plain words. A reference row's is turned round (``turned(_:)``); a packaged product's
    /// and the person's own already read forwards ("Monterey Jack Cheese, Monterey Jack", "Hannaford, Waffles"),
    /// so theirs keeps its order and loses what it repeats and its pack size.
    public static func plain(_ food: FoodItem) -> String {
        let isReference = food.source.isBundledReference && food.dataType != .branded && food.dataType != .restaurant
        return isReference ? turned(food.name) : inOrder(food.name)
    }

    /// Whether `proposed`, a food name a model answered, is only another wording of the food being
    /// replaced: the same words in any number, once the words for its state are set aside ("eggs", "large
    /// egg" and "whole egg" for "Egg, whole, raw").
    static func isSameFood(_ proposed: String, as replaced: FoodItem) -> Bool {
        let wanted = foodStems(plain(replaced))
        return !wanted.isEmpty && foodStems(turned(proposed)) == wanted
    }

    /// A reference row's `name` in plain words: "Egg, whole, raw" is "egg", "Cheese, cheddar" "cheddar cheese", "Spices,
    /// pepper, black" "black pepper", "Chicken, breast, raw" "chicken breast".
    ///
    /// The name's first part is the food and the next one that says which kind joins it; a part that says
    /// only a state, a cut or what USDA measured is left out. A name with no comma and no bracket ("Fish
    /// sauce", a food the person typed) comes back as it is, and so does one nothing would be left of.
    /// R2: bounded by the parts of one name.
    static func turned(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains(",") || trimmed.contains("(") else { return trimmed }
        var parts = trimmed
            .replacingOccurrences(of: #"\([^()]*\)"#, with: " ", options: .regularExpression)
            .split(separator: ",").map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased() }
            .filter { !$0.isEmpty }
        if parts.count > 1, groups.contains(parts[0]), !isOnlyAState(parts[1]) { parts.removeFirst() }
        guard let food = parts.first else { return trimmed }
        guard let kind = parts.dropFirst().prefix(maxPartsRead).first(where: { !isOnlyAState($0) }) else { return food }
        return joined(kind: kind, food: food)
    }

    /// A packaged product's `name` with its parts in order, without the ones it already said and the ones
    /// that only state an amount. R2: bounded by the parts read.
    private static func inOrder(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains(",") else { return trimmed }
        var said: Set<String> = [], kept: [String] = []
        for part in trimmed.split(separator: ",").prefix(maxPartsRead) {
            let words = FoodWordStem.stems(in: String(part))
            guard !words.isSubset(of: said), kept.isEmpty || !part.contains(where: \.isNumber) else { continue }
            said.formUnion(words)
            kept.append(part.split(whereSeparator: \.isWhitespace).joined(separator: " "))
        }
        return kept.isEmpty ? trimmed : kept.joined(separator: " ")
    }

    /// Most parts of a name looked at for its kind (R2).
    private static let maxPartsRead = 8
    /// Most words in a part that is a kind; a longer one is a description.
    private static let maxKindWords = 3

    /// The kind and the food as they are said together: "cheddar cheese", but "chicken breast" and "egg
    /// white"; the kind alone when it says the food itself ("milk, buttermilk").
    private static func joined(kind: String, food: String) -> String {
        let stem = FoodWordStem.of(food)
        if food.split(separator: " ").count == 1, kind.contains(stem) { return kind }
        let words = kind.split(separator: " ").map { FoodWordStem.of(String($0)) }
        let isAPart = partsSaidBehind.contains(words.last ?? "") && !sayItInFront.contains(words.first ?? "")
        let hasParts = stem == "egg" || RecipeFoodWords.animals.contains(stem) || RecipeFoodWords.sea.contains(stem)
        return isAPart && hasParts ? "\(food) \(kind)" : "\(kind) \(food)"
    }

    /// Whether one part of a name says no kind of food: a state, a cut, a measure or a figure.
    private static func isOnlyAState(_ part: String) -> Bool {
        let words = part.split(separator: " ").map(String.init)
        guard words.count <= maxKindWords, !part.contains(where: { $0.isNumber || $0 == "%" }) else { return true }
        // "Milk, whole" is milk, but "whole grain" and "dried" ("Apricots, dried") are kinds.
        return words.contains { stateWords.contains($0) || sizeWords.contains($0) }
    }

    /// The stems of a name's words without the ones that only say its state.
    private static func foodStems(_ name: String) -> Set<String> {
        Set(FoodWordStem.words(in: name).filter { !stateWords.contains($0) && !sizeWords.contains($0) }.map(FoodWordStem.of))
    }

    // MARK: - Word lists (FROZEN ENGLISH MATCHING INPUTS, the catalog's own words)

    /// First parts that only file a food under its group.
    static let groups: Set<String> = [
        "alcoholic beverage", "beverages", "candies", "cereals", "cereals ready-to-eat", "crustaceans", "fish", "leavening agents",
        "mollusks", "nuts", "seaweed", "seeds", "snacks", "soup", "spices", "sweeteners"
    ]
    /// Words of a part that says a food's state, cut, make or measure and not its kind.
    static let stateWords: Set<String> = [
        "raw", "whole", "fresh", "plain", "regular", "cooked", "uncooked", "unprepared", "prepared", "dry", "ripe", "salted", "unsalted",
        "canned", "bottled", "frozen", "fluid", "liquid", "solid", "drained", "boiled", "baked", "roasted", "fried", "broiled", "braised",
        "grilled", "steamed", "stewed", "microwaved", "heated", "unheated", "toasted", "enriched", "unenriched", "fortified", "bleached",
        "unbleached", "pasteurized", "homogenized", "cultured", "nfs", "ns", "with", "without", "added", "flesh", "skin", "meat", "separable",
        "lean", "trimmed", "boneless", "skinless", "bone-in", "choice", "select", "grade", "grades", "average", "year", "mature", "immature",
        "commercial", "commercially", "household", "domestic", "imported", "domesticated", "wild", "farmed", "broilers", "broiler", "fryers",
        "usda", "includes", "composite", "varieties", "commodity", "peeled", "unpeeled", "sliced", "diced", "chopped", "grated",
        "shredded", "crushed", "ready-to-serve", "ready-to-eat", "ready", "home-prepared", "homemade", "creamed", "unsweetened", "all"
    ]
    /// Sizes a cook may put before a food.
    private static let sizeWords: Set<String> = ["large", "medium", "small", "big", "extra", "organic"]
    /// Parts of an egg, an animal or a fish, said behind it.
    private static let partsSaidBehind: Set<String> = [
        "white", "yolk", "breast", "thigh", "wing", "drumstick", "leg", "liver", "loin", "tenderloin", "sirloin", "shoulder", "belly", "rib", "chop",
        "roast", "steak", "shank", "brisket", "chuck", "round", "rump", "neck", "back", "heart", "kidney", "tongue", "fillet", "roe"
    ]
    /// How meat is ground or cured, said in front whatever part follows.
    private static let sayItInFront: Set<String> = ["ground", "cured", "smoked"]
}
