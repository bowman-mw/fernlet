// RecipeLineNames.swift
// AIProviders
//
// A food's name read again where the line's amount, size or bracket took a word of it or lent it one (2026-12-03): "1 whole
// wheat english muffin" is whole wheat, "4 burrito-size flour tortillas" flour tortillas, "1 cup mochiko (glutinous rice
// flour)" what its bracket says when its own name names nothing.
//
// FROZEN ENGLISH MATCHING INPUTS, compared folded and pinned by `LocalizationBoundaryTests`.

import Foundation
import FernletDomainModel
import FoodCatalog

/// Reads a food's name again.
nonisolated enum RecipeLineNames {
    /// What "whole" is a kind of, beside being a count.
    static let wholeKinds: Set<String> = ["wheat", "grain", "milk", "wheatmeal", "grains"]
    /// Words that only say how much so a describing word is.
    static let adverbs: Set<String> = ["very", "really", "quite", "slightly", "perfectly"]
    /// Words that name a tortilla's size or use.
    static let tortillaWords: Set<String> = ["soft", "taco", "burrito", "fajita", "enchilada", "size", "sized", "style"]
    /// What raw garlic is counted by.
    static let garlicUnits: Set<String> = ["clove", "head", "bulb"]

    /// Whether a line counts garlic by its cloves or heads, which only raw garlic has.
    static func countsCloves(_ line: String) -> Bool {
        !garlicUnits.isDisjoint(with: FoodWordStem.letters(of: line).map(FoodWordStem.of))
    }
    /// How a line says a roast is sliced.
    static let slicedWords: Set<String> = ["sliced", "thinly", "shaved", "slices", "deli"]
    /// Words of a bracket that are a note, never a food's other name.
    static let notes: Set<String> = [
        "optional", "about", "see", "note", "notes", "recipe", "below", "above", "divided", "room", "temperature", "to", "or", "if", "for", "such", "like", "i", "we", "use", "used", "my", "your",
        "any", "plus", "more", "less", "each", "total", "from", "store", "bought", "homemade", "works", "can", "also", "not", "no", "thawed", "drained", "packed", "adjust", "taste", "extra", "brand"
    ]
    /// A weight written as about what one of the food weighs: ", about 600 g".
    static let aboutPattern = #",\s*(?:about|approx\.?|approximately|roughly|around|~|weighing(?:\s+about)?)\s*(\d+(?:\.\d+)?)\s*(g|grams?|kg|oz|ounces?|lbs?|pounds?)\b(?!\s*each)"#

    /// `parsed` with its food's name read again.
    static func renamed(_ parsed: ParsedIngredientLine, line: String) -> ParsedIngredientLine {
        var words = parsed.name.split(separator: " ").map(String.init)
        guard let first = words.first.map(LanguagePack.folded) else { return parsed }
        let said = LanguagePack.folded(line).split { !$0.isLetter }.map(String.init)
        // Three cloves of fried garlic are the cloves.
        if countsCloves(line), RecipeApprovedFoods.onlyRow(of: parsed.name) != nil { return parsed.naming(["garlic"]) }
        if wholeKinds.contains(first), zip(said, said.dropFirst()).contains(where: { $0 == "whole" && $1 == first }) { words.insert("whole", at: 0) }
        if first == "cake", said.contains("pound"), words.count == 1, parsed.quantity == 1 { words.insert("pound", at: 0) }
        words = sliced(plainTortilla(withoutAdverbs(withoutGrades(words))), said: said)
        return words.joined(separator: " ") == parsed.name ? parsed : parsed.naming(words)
    }

    /// Words that say how good or how made a food is, and the word they follow ("sushi-grade", "Dutch-process", "day-old"),
    /// left out of its name. FROZEN ENGLISH MATCHING INPUTS.
    static let grades: [(first: String, second: String)] = [
        ("sushi", "grade"), ("sashimi", "grade"), ("restaurant", "grade"), ("dutch", "process"), ("dutch", "processed"), ("day", "old")
    ]
    /// Dishes a cut of meat is sold for, which name no other meat ("beef stroganoff strips"). FROZEN ENGLISH MATCHING INPUTS.
    static let dishCuts: Set<String> = ["stroganoff", "fajita", "kebab", "kabob", "bulgogi", "shawarma", "gyro"]
    /// Cuts a line may name a cutlet by. FROZEN ENGLISH MATCHING INPUTS.
    static let cutletWords: [String: String] = ["schnitzel": "cutlet", "schnitzels": "cutlets"]

    /// A name without its grade written as one word ("sushi-grade"), the dish a cut is for, and with a schnitzel read as the cutlet
    /// it is. A grade written apart ("sushi grade tuna") is read as it was.
    private static func withoutGrades(_ words: [String]) -> [String] {
        // "Day-old rice" is the leftover cooked rice the reread reads it as.
        let isGrain = words.last.map { RecipeLineRereading.grains.contains(FoodWordStem.of(LanguagePack.folded($0))) } ?? false
        var parts = words.filter { word in
            let halves = LanguagePack.folded(word).split(separator: "-").map(String.init)
            return isGrain || !(halves.count == 2 && grades.contains { $0.first == halves[0] && $0.second == halves[1] })
        }
        let all = words
        let isMeat = parts.contains { RecipeFoodWords.animals.contains(LanguagePack.folded($0)) }
        parts = parts.filter { !(isMeat && dishCuts.contains(LanguagePack.folded($0))) }.map { cutletWords[LanguagePack.folded($0)] ?? $0 }
        return parts.isEmpty || parts == all ? words : parts
    }

    /// A name without words like "very", and the look or size they stand before ("very ripe large bananas").
    private static func withoutAdverbs(_ words: [String]) -> [String] {
        guard let at = words.firstIndex(where: { adverbs.contains(LanguagePack.folded($0)) }), at + 1 < words.count,
              RecipeFoodWords.descriptors.contains(LanguagePack.folded(words[at + 1])) else { return words }
        let rest = words[words.index(after: at)...].drop { RecipeFoodWords.descriptors.contains(LanguagePack.folded($0)) }
        return rest.isEmpty ? words : Array(words[..<at]) + rest
    }

    /// Sliced roast beef is the cooked one of a delicatessen, never the joint.
    private static func sliced(_ words: [String], said: [String]) -> [String] {
        guard words.map(LanguagePack.folded) == ["roast", "beef"], !slicedWords.isDisjoint(with: said) else { return words }
        return ["deli"] + words
    }

    /// A tortilla's name without the words for its size ("soft taco size flour tortillas").
    private static func plainTortilla(_ words: [String]) -> [String] {
        let parts = words.flatMap { $0.split(separator: "-").map(String.init) }, folded = parts.map(LanguagePack.folded)
        guard let last = folded.last, FoodWordStem.of(last) == "tortilla", folded.contains("size") || folded.contains("sized") || folded.contains("taco") || folded.contains("fajita") else { return words }
        let kept = parts.filter { !tortillaWords.contains(LanguagePack.folded($0)) }
        return kept.isEmpty ? words : (folded.contains("burrito") ? ["large"] : []) + kept
    }

    /// What a line says one of its food about weighs, or nil.
    static func about(_ line: String) -> RecipeLineMeasure? {
        guard let found = RecipeLineText.groups(aboutPattern, in: LanguagePack.folded(line)), let quantity = found[1].flatMap(Double.init),
              let unit = found[2].flatMap({ RecipeUnit.normalized($0) }), quantity > 0 else { return nil }
        return RecipeLineMeasure(quantity: quantity, unit: unit.rawValue)
    }

    /// The food a bracket straight behind the name gives as its other name, or nil: "mung bean vermicelli" of "glass noodles
    /// (mung bean vermicelli)".
    static func inBrackets(_ parsed: ParsedIngredientLine, line: String) -> [String]? {
        let folded = LanguagePack.folded(line)
        guard let named = folded.range(of: LanguagePack.folded(parsed.name)) else { return nil }
        let rest = folded[named.upperBound...].drop(while: \.isWhitespace)
        guard rest.first == "(", let end = rest.firstIndex(of: ")") else { return nil }
        let inside = rest[rest.index(after: rest.startIndex)..<end]
        let words = inside.split { !$0.isLetter && $0 != "'" }.map(String.init)
        guard !words.isEmpty, words.count <= RecipeFoodMatcher.maximumWords, !inside.contains(where: \.isNumber), notes.isDisjoint(with: words),
              !words.allSatisfy({ RecipeFoodWords.descriptors.contains($0) || RecipeFoodWords.origins.contains($0) }) else { return nil }
        return words
    }
}
