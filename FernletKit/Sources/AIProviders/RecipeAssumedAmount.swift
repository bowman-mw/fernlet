// RecipeAssumedAmount.swift
// AIProviders
//
// An amount the bound food's own data states in several ways that disagree, read the way a recipe means
// it (the owner's picks of 2026-12-02):
//
// - A CUP OF CHEESE that does not say how is shredded. USDA's own survey does the same: on all 29
//   cheeses stating both, its unspecified "cup, NFS" weighs exactly its "cup, shredded". A line that
//   says diced, cubed or melted takes that cup.
// - A SPOON OF A DRIED HERB stated both as leaves and ground is the leaves, unless the line says ground.
// - ANY OTHER FOOD whose cups or spoons disagree by how it is cut ("cup, chopped" of onion is 160 g and
//   "cup, sliced" 115 g) is the one the line says, else the one ``cutPreference(for:)`` puts first.
// - SLICE, PIECE, SINGLE AND EACH are one thing on a food with one such portion, and on a packaged
//   cheese sold as slices or singles one is the label's serving (19-21 g).
//
// Never the converter's answer: `RecipeServingConversion` still refuses these, so a typed meal's amount
// stays grounded in one stated portion. A row weighed here is a row to check, showing the portion taken.

import Foundation
import FernletDomainModel

/// What a recipe line's amount counts as on a food whose own portions disagree.
nonisolated enum RecipeAssumedAmount: Equatable {
    /// So many of one of the food's own portions.
    case portion(RecipePortionOption, quantity: Double)
    /// So many grams.
    case grams(Double)
    /// So many of another count unit, the one the food's own data states exactly.
    case unit(RecipeUnit, quantity: Double)
    /// So many of the label's own serving.
    case servings(Double)

    /// The catalog categories of a cheese. FROZEN, compared exactly.
    static let cheeseCategories: Set<String> = ["Cheese", "Dairy and Egg Products", "Survey (FNDDS) - Cheese"]
    /// The catalog categories of a dried herb or spice. FROZEN, compared exactly.
    static let spiceCategories: Set<String> = ["Herbs & Spices", "Herbs/Spices/Extracts", "Spices and Herbs"]
    /// How a line words a cup of cheese that is not shredded, and the cup it means.
    static let cheeseCups: [(word: String, portion: String)] = [
        ("diced", "diced"), ("cubed", "diced"), ("cubes", "diced"), ("melted", "melted")
    ]
    /// The words that count one slice, piece or single of a food.
    static let oneOfThem: Set<String> = ["slice", "piece", "single", "each", "item"]
    /// The words a packaged cheese is sold as slices by.
    static let slicedWords: Set<String> = ["slice", "slices", "sliced", "single", "singles"]
    /// Whether a line with no unit counts slices ("2 american cheese slices").
    static func countsSlices(_ line: String) -> Bool {
        !countedSliceWords.isDisjoint(with: LanguagePack.folded(line).split { !$0.isLetter }.map(String.init))
    }
    /// The words that count slices of a food named before them.
    static let countedSliceWords: Set<String> = ["slice", "slices", "single", "singles"]
    /// The label servings that are one slice of packaged cheese, in grams.
    static let sliceGrams: ClosedRange<Double> = 10...35

    /// The amount `quantity` `unit` of `food` counts as, for the line worded `line`; nil when nothing
    /// here reads it.
    static func reading(quantity: Double, unit: RecipeUnit, line: String, food: FoodItem) -> RecipeAssumedAmount? {
        guard quantity.isFinite, quantity > 0 else { return nil }
        let words = Set(LanguagePack.folded(line).split { !$0.isLetter }.map(String.init))
        if unit.isVolume { return volume(quantity: quantity, unit: unit, words: words, food: food) }
        return unit.isCount ? count(quantity: quantity, unit: unit, food: food) : nil
    }

    /// The grams one reading weighs, for the web estimate; nil for a serving (its grams are the label's).
    func grams(on food: FoodItem) -> Double? {
        switch self {
        case .portion(let option, let quantity): option.gramsPerOne.map { $0 * quantity }
        case .grams(let grams): grams
        case .unit(let unit, let quantity):
            RecipeIngredient(foodItemId: food.id, quantity: quantity, unit: unit.rawValue).servingConversion(using: food)?.grams
        case .servings(let count): RecipeUnit.normalized(food.servingUnit) == .gram ? food.servingSize * count : nil
        }
    }

    private static func volume(quantity: Double, unit: RecipeUnit, words: Set<String>, food: FoodItem) -> RecipeAssumedAmount? {
        let volumes = RecipePortionPicker.usdaOptions(for: food).filter { $0.dimension == .volume }
        guard let wanted = wantedQualifier(words: words, food: food, volumes: volumes) else { return nil }
        let stated = volumes.filter { qualifier(of: $0) == wanted }
        // Two of one name differ by the ice in the glass ("fl oz (with ice)"): the heavier is the food alone.
        if let own = stated.last(where: { TypicalPortionTable.volumeUnit(ofLabel: $0.label) == unit }) {
            return .portion(own, quantity: quantity)
        }
        guard let basis = stated.last, let perOne = basis.gramsPerOne,
              let basisUnit = TypicalPortionTable.volumeUnit(ofLabel: basis.label),
              let basisMilliliters = basisUnit.baseAmount(for: 1), let milliliters = unit.baseAmount(for: quantity) else { return nil }
        let grams = (milliliters / basisMilliliters * perOne * 10).rounded() / 10
        return grams > 0 && grams <= RecipeConversionLimits.maxGrams ? .grams(grams) : nil
    }

    /// The cut a line's volume is measured in: cheese shredded, a dried herb as leaves, any other food the
    /// cut the line says, else the first of the food's own in ``cutPreference(for:)``. Nil when the food
    /// states no cut.
    private static func wantedQualifier(words: Set<String>, food: FoodItem, volumes: [RecipePortionOption]) -> String? {
        if cheeseCategories.contains(food.category), volumes.contains(where: { qualifier(of: $0) == "shredded" }) {
            return cheeseCups.first { words.contains($0.word) }?.portion ?? "shredded"
        }
        if spiceCategories.contains(food.category), volumes.contains(where: { qualifier(of: $0) == "leaves" }) {
            return words.contains("ground") ? "ground" : "leaves"
        }
        let cuts = volumes.map(qualifier).filter { !$0.isEmpty }
        if let shelled = cuts.first(where: { $0 == "without shell" }), !words.contains("shell") { return shelled }
        let stems = Set(words.map(FoodWordStem.of))
        let exact = cuts.first { cut in cut.split(separator: " ").contains { stems.contains(FoodWordStem.of(String($0))) } }
        if let said = exact ?? cuts.first(where: { says(words, cut: $0) }) { return said }
        let preference = cutPreference(for: food)
        for wanted in preference {
            if let cut = cuts.first(where: { $0.split(separator: " ").contains(Substring(wanted)) }) { return cut }
        }
        // "1 cup orzo" is none of the shells, elbows and penne a row keeps a cup of.
        let kinds = Set(cuts.filter { cut in !cutForms.contains { forms in cut.split(separator: " ").contains { forms.contains(String($0)) } } })
        return kinds.count >= maximumKinds && !volumes.contains { qualifier(of: $0).isEmpty } ? nil : volumes.first.map(qualifier)
    }

    /// From how many shapes on, a row's cups are of its shapes and not of the food.
    static let maximumKinds = 3

    /// Whether the line's words say a cut ("sliced" says "slices").
    private static func says(_ words: Set<String>, cut: String) -> Bool {
        cut.split(separator: " ").contains { word in
            let word = String(word)
            return cutForms.contains { $0.contains(word) && !words.isDisjoint(with: $0) }
        }
    }

    /// Whether the line itself says the cut the amount is read in, so nothing is assumed.
    static func isStated(unit: RecipeUnit, line: String, food: FoodItem) -> Bool {
        guard unit.isVolume else { return false }
        let words = Set(LanguagePack.folded(line).split { !$0.isLetter }.map(String.init))
        let volumes = RecipePortionPicker.usdaOptions(for: food).filter { $0.dimension == .volume }
        return wantedQualifier(words: words, food: food, volumes: volumes).map { says(words, cut: $0) } ?? false
    }

    /// The words one cut is said by. FROZEN.
    static let cutForms: [Set<String>] = [
        ["chopped", "chop"], ["diced", "dice", "cubed", "cubes"], ["sliced", "slices", "slivered"], ["ground"],
        ["shredded", "grated"], ["whole"], ["halves", "halved"], ["pieces"], ["crushed"], ["mashed"], ["packed"], ["unpacked"],
        ["sifted"], ["unsifted"], ["pureed", "puree"], ["melted"], ["crumbled"], ["julienne", "julienned"], ["raw"], ["cooked"], ["leaves"]
    ]
    /// The cut assumed when the line says none, first the likeliest. FROZEN.
    static let usualCuts = ["chopped", "diced", "shredded", "grated", "cubes", "cubed", "ground", "packed", "unsifted", "sliced", "pieces", "whole"]
    /// The same for nuts and seeds, which a recipe measures whole unless it says otherwise. FROZEN.
    static let nutCuts = ["whole", "shelled", "halves", "hulled", "pieces", "chopped"]

    /// The cuts of `food` in the order they are assumed.
    static func cutPreference(for food: FoodItem) -> [String] {
        food.category == "Nut and Seed Products" ? nutCuts : usualCuts
    }

    private static func count(quantity: Double, unit: RecipeUnit, food: FoodItem) -> RecipeAssumedAmount? {
        guard quantity <= RecipeConversionLimits.maxCount else { return nil }
        // One cauliflower is not its one "piece", nor one squash its "slice": a vegetable is counted whole.
        if unit == .each, RecipeRowState(name: food.name, category: food.category).family == .produce { return nil }
        // One of slice, piece and each stated exactly, and no other: that is what one of the food is.
        let stated = Set(food.portions.compactMap(\.exactRecipeUnit).filter(\.isCount))
        if stated.count == 1, let unit = stated.first,
           RecipeIngredient(foodItemId: food.id, quantity: quantity, unit: unit.rawValue).servingConversion(using: food) != nil {
            return .unit(unit, quantity: quantity)
        }
        let counts = RecipePortionPicker.usdaOptions(for: food).filter { $0.dimension == .count }
        let ones = counts.filter { oneOfThem.contains(FoodItemSearch.normalized($0.label)) }
        if ones.count == 1 { return .portion(ones[0], quantity: quantity) }
        guard ones.isEmpty, counts.isEmpty, food.dataType == .branded, cheeseCategories.contains(food.category),
              RecipeUnit.normalized(food.servingUnit) == .gram, sliceGrams.contains(food.servingSize),
              !slicedWords.isDisjoint(with: FoodItemSearch.normalized(food.name).split(separator: " ").map(String.init))
        else { return nil }
        return .servings(quantity)
    }

    /// What a volume label says after its unit ("cup, shredded" and "cup shredded" are "shredded").
    private static func qualifier(of option: RecipePortionOption) -> String {
        let words = FoodItemSearch.normalized(option.label).split(separator: " ")
        return words.dropFirst(words.first == "fl" ? 2 : 1).joined(separator: " ")
    }
}
