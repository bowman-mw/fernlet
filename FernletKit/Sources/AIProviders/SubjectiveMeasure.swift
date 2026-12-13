// SubjectiveMeasure.swift
// AIProviders
//
// The measures a recipe states by eye — "a drizzle of oil", "2 pinches of salt", "una pizca de sal"
// (owner, 2026-12-02: the reader kept the whole phrase as the ingredient). The food is the words after
// the measure, so "a drizzle of oil" finds oil, and the amount is a small estimate the review shows as
// one and the person can change. A measure no estimate was agreed for ("a bunch of cilantro" on a food
// whose own data states no bunch) leaves the line with no amount, as "salt to taste" is.
//
// Every word here is a FROZEN matching input, English and Spanish, compared folded (no accents, lower
// case), never display copy: `LocalizationBoundaryTests.frozenSubjectiveMeasureWords` pins them.

import Foundation
import FernletDomainModel

/// A measure stated by eye, and what one of it counts as.
nonisolated enum SubjectiveMeasure: String, CaseIterable, Sendable {
    case pinch, dash, drizzle, splash, squeeze, sprinkle, glug, knob, dollop, handful, pat, bunch, sprig

    /// How one of a measure is weighed.
    enum Weight: Equatable, Sendable {
        /// That much of a unit, weighed on the food's own cup or spoon (the owner's figures, 2026-12-02).
        case volume(Double, RecipeUnit)
        /// One cup, of a vegetable or a fresh herb only: a handful of nuts or berries is an agreed weight (`RecipeAgreedSize`).
        case cupOfGreens
        /// The portion of that name the food's own data states (USDA's 5 g pat of butter, its bunch of
        /// spinach); nothing on a food that states none.
        case ownPortion
    }

    /// What one of the measure counts as.
    var weight: Weight {
        switch self {
        case .pinch: .volume(1.0 / 16, .teaspoon)
        case .dash: .volume(1.0 / 8, .teaspoon)
        case .drizzle, .splash, .squeeze, .sprinkle: .volume(1, .teaspoon)
        case .glug, .knob, .dollop: .volume(1, .tablespoon)
        case .handful: .cupOfGreens
        case .pat, .bunch, .sprig: .ownPortion
        }
    }

    /// The words that mean each measure, folded.
    static let words: [String: SubjectiveMeasure] = [
        "pinch": .pinch, "pinches": .pinch, "pizca": .pinch, "pizcas": .pinch,
        "dash": .dash, "dashes": .dash,
        "drizzle": .drizzle, "drizzles": .drizzle, "chorrito": .drizzle, "chorritos": .drizzle,
        "chorro": .drizzle, "chorros": .drizzle,
        "splash": .splash, "splashes": .splash,
        "squeeze": .squeeze, "squeezes": .squeeze,
        "sprinkle": .sprinkle, "sprinkles": .sprinkle, "sprinkling": .sprinkle,
        "glug": .glug, "glugs": .glug,
        "knob": .knob, "knobs": .knob,
        "dollop": .dollop, "dollops": .dollop,
        "handful": .handful, "handfuls": .handful, "punado": .handful, "punados": .handful,
        "fistful": .handful, "fistfuls": .handful,
        "pat": .pat, "pats": .pat,
        "bunch": .bunch, "bunches": .bunch, "manojo": .bunch, "manojos": .bunch,
        "sprig": .sprig, "sprigs": .sprig, "ramita": .sprig, "ramitas": .sprig
    ]
    /// Words that also open a step ("Drizzle olive oil over"), so with no count or article before them
    /// they are a measure only with ``joiners`` straight after ("drizzle of oil").
    static let verbWords: Set<String> = [
        "dash", "drizzle", "pat", "pinch", "splash", "sprinkle", "squeeze"
    ]
    /// How many a lead word means: "a few" is three and "a couple" two, shown as the estimate it is.
    static let leads: [(words: [String], count: Double)] = [
        (["a", "couple", "of"], 2), (["a", "few"], 3), (["a", "couple"], 2), (["a", "good"], 1),
        (["a"], 1), (["an"], 1), (["one"], 1), (["un"], 1), (["una"], 1), (["two"], 2), (["three"], 3),
        (["unos"], 3), (["unas"], 3), (["dos"], 2), (["tres"], 3), (["few"], 3), (["couple"], 2)
    ]
    /// Sizes a measure may carry ("a generous drizzle", "a small knob"). Read past, never scaled.
    static let sizeWords: Set<String> = [
        "small", "little", "tiny", "big", "large", "generous", "good", "heavy", "light", "healthy", "hefty",
        "heaping", "heaped", "scant", "pequeno", "pequena", "buen", "buena", "gran", "grande"
    ]
    /// Words that join a measure to its food.
    static let joiners: Set<String> = ["of", "de"]
    /// What stands behind "or" in a loose count ("a pinch or two of", "a handful or so of").
    static let looseCounts: Set<String> = ["two", "three", "so", "more"]
    /// Fruits a squeeze names the juice of ("squeeze of lime").
    static let squeezedFruits: Set<String> = ["lemon", "lime", "orange"]
    /// Most words read at the start of a line (R2).
    static let maxLeadWords = 8

    /// A line read as a measure by eye: how many of which measure, and the food's words.
    struct Reading: Equatable, Sendable {
        let count: Double
        let measure: SubjectiveMeasure
        let food: String
        /// The line gave a count or an article, rather than opening on the measure itself.
        let isCounted: Bool
    }

    /// Words that only open a measure in a list ("drizzled of sesame oil"), never a step's verb there; a drop
    /// is the smallest measure there is an agreed amount of. FROZEN.
    static let listWords: [String: SubjectiveMeasure] = ["drop": .dash, "drops": .dash, "drizzled": .drizzle, "sprinkled": .sprinkle, "splashed": .splash, "pinched": .pinch]
    /// Most words in a line of a list that opens on a measure with no "of" ("Pinch sea salt").
    static let maxListWords = 5

    /// `line` read as `[a | a few | 2] [generous] drizzle [of] olive oil`, or nil. A line opening on a
    /// word that is also a verb needs "of" after it, so "Drizzle olive oil over the top" stays a step;
    /// in a list of ingredients a short line needs none ("pinch salt", "Dash hot sauce").
    static func reading(of line: String, inList: Bool = false) -> Reading? {
        let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        let folded = words.prefix(maxLeadWords).map { LanguagePack.folded($0) }
        var index = 0
        var count: Double?
        if let first = folded.first, let stated = number(first) {
            count = stated
            index = 1
        } else if let lead = leads.first(where: { folded.starts(with: $0.words) }) {
            count = lead.count
            index = lead.words.count
        }
        if index < folded.count, sizeWords.contains(folded[index]), index + 1 < folded.count { index += 1 }
        guard index < folded.count, let measure = Self.words[folded[index]] ?? listWords[folded[index]] else { return nil }
        let measureWord = folded[index]
        index += 1
        // "Pinch or two of chilli flakes": the first of the two counts.
        if index + 2 < folded.count, folded[index] == "or", looseCounts.contains(folded[index + 1]), joiners.contains(folded[index + 2]) { index += 2 }
        let isJoined = index < folded.count && joiners.contains(folded[index])
        if isJoined { index += 1 }
        let isVerb = verbWords.contains(measureWord) || listWords[measureWord] != nil
        guard index < words.count else { return nil }
        guard isJoined || count != nil || !isVerb || (inList && isShortList(folded, from: index)) else { return nil }
        let food = words[index...].joined(separator: " ")
        guard food.contains(where: \.isLetter) else { return nil }
        return Reading(count: count ?? 1, measure: measure, food: food, isCounted: count != nil)
    }

    /// Whether a line of a list that opens on a verb-like measure is short and names a food straight after it.
    private static func isShortList(_ folded: [String], from index: Int) -> Bool {
        guard folded.count <= maxListWords, index < folded.count else { return false }
        return !PastedRecipeReader.methodWords.contains(folded[index]) && !folded[index...].contains { PastedRecipeReader.methodWords.contains($0) }
    }

    /// The count a first word states in digits ("2", "1/2", "½" folded by the caller), within the bound.
    private static func number(_ word: String) -> Double? {
        guard word.first?.isNumber == true else { return nil }
        let halves = word.split(separator: "/").compactMap { Double($0) }
        guard let first = halves.first, halves.count <= 2 else { return nil }
        let value = halves.count == 2 ? first / halves[1] : first
        return value.isFinite && value > 0 && value <= RecipeConversionLimits.maxCount ? value : nil
    }
}
