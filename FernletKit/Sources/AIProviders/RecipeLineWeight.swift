// RecipeLineWeight.swift
// AIProviders
//
// What a recipe line's amount weighs on the food it bound (2026-12-02): by an agreed weight of the owner's or
// where the food's own data is unsure (`RecipeAgreedWeight`), else on that data, else as a recipe means an amount the
// data states several ways (`RecipeAssumedAmount`), else by a USDA typical size (`TypicalPortionTable`). Never a guess: an amount nothing
// weighs keeps its count and the editor asks what one weighs. It is never read as servings of 100 g.

import Foundation
import FernletDomainModel

/// A line's amount as the editor row holds it.
nonisolated struct RecipeWeighedAmount: Equatable {
    /// How many.
    let quantity: Double
    /// The `RecipeUnit` token.
    let unit: String
    /// The named portion the amount is counted in.
    var portion: RecipePortionOption?
    /// The amount weighs on the food's own data as the line states it; nothing was assumed.
    let isStated: Bool
    /// By an agreed weight, which a size written on the line replaces.
    var isAgreed = false
    /// By another food's measure, or a liquid's volume as its weight: an estimate the row says it is.
    var isEstimate = false
}

/// How well a row weighs a line's amount, worst first.
nonisolated enum RecipeWeighing: Int, Comparable {
    /// Not at all.
    case unweighed
    /// By a typical size, or a size the line does not say.
    case typical
    /// On its own data, read as a recipe means it.
    case assumed
    /// On its own data as the line states it.
    case stated

    static func < (first: RecipeWeighing, second: RecipeWeighing) -> Bool { first.rawValue < second.rawValue }
}

/// Weighs a recipe line's amount on a food. Stateless.
nonisolated enum RecipeLineWeight {
    /// How well `food` weighs the line.
    static func weighing(of parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> RecipeWeighing {
        if let amount = own(parsed, line: line, on: food) {
            // A count that is not the size or the noun the line says is worth looking past for a row that states it.
            if amount.isStated || parsed.unitReading == .bottle { return .stated }
            return parsed.unitReading == .stated || isAMelon(parsed) ? .assumed : .typical
        }
        if isAMelon(parsed) { return .unweighed }
        if assumed(parsed, line: line, on: food) != nil { return .assumed }
        let isTypical = typical(parsed, on: food) != nil || RecipeAgreedWeight.amount(parsed, line: line, on: food) != nil
        return isTypical ? .typical : .unweighed
    }

    /// The line's amount on `food`, or nil: on its own data as the line states it, by an agreed weight, as a
    /// recipe means it, or by a typical size. An agreed weight of the owner's, or of a kind the row is not
    /// named for ("8 baby potatoes"), comes before the row's own count.
    static func amount(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> RecipeWeighedAmount? {
        let own = own(parsed, line: line, on: food)
        // A row's own bottle is the bottle it is sold in.
        if parsed.unitReading == .bottle, let own { return own }
        // An agreed slice of bacon is raw: "6 slices bacon, cooked" are the cooked row's own.
        if parsed.states.contains(.cooked), let own, own.isStated { return own }
        let agreed = RecipeAgreedWeight.amount(parsed, line: line, on: food)
        // USDA's size where the owner has only a bare one is one to check.
        if let agreed, let own, saysItsOwnSize(own, beside: agreed, line: line) {
            return RecipeWeighedAmount(quantity: own.quantity, unit: own.unit, portion: own.portion, isStated: false)
        }
        if let agreed, agreed.isBeforeOwn || own?.isStated != true || (agreed.isExact && areFarApart(own, agreed.amount, on: food))
            || (agreed.rowID == food.id && size(in: line) == nil && differs(own, from: agreed.amount, on: food)) {
            return agreed.amount
        }
        return own ?? (isAMelon(parsed) ? nil : assumed(parsed, line: line, on: food) ?? typical(parsed, on: food))
    }

    /// Whether the line counts melons, which only their rows' own "melon" weighs.
    private static func isAMelon(_ parsed: ParsedIngredientLine) -> Bool {
        guard parsed.unitReading == .bareCount || parsed.unitReading == .countWord, let last = RecipeFoodMatcher.contentWords(parsed.name).last else { return false }
        return melons.contains(FoodWordStem.of(last))
    }

    /// How many times one weight may be another and still be of one thing.
    static let outlier = 2.0

    /// Whether the row's own portion is another thing than the agreed one (a 139 g "slice" of French bread).
    private static func areFarApart(_ own: RecipeWeighedAmount?, _ agreed: RecipeWeighedAmount, on food: FoodItem) -> Bool {
        guard let first = own.flatMap({ grams($0, on: food) }), let second = grams(agreed, on: food), first > 0, second > 0 else { return false }
        return first > second * outlier || second > first * outlier
    }

    /// Whether the line says a size that the row states and the agreed weight does not ("10 small shrimp").
    private static func saysItsOwnSize(_ own: RecipeWeighedAmount, beside agreed: RecipeAgreedWeight.Amount, line: String) -> Bool {
        guard own.isStated, let size = size(in: line), size != FoodPortionReader.defaultSize, let label = own.portion?.label else { return false }
        return !agreed.stems.isSuperset(of: size.split(separator: " ").map(String.init)) && FoodItemSearch.normalized(label).split(separator: " ").contains(Substring(size))
    }

    /// Whether the row's own one is another than the one of its portions the owner's table takes ("ear, small").
    private static func differs(_ own: RecipeWeighedAmount?, from agreed: RecipeWeighedAmount, on food: FoodItem) -> Bool {
        guard let first = own.flatMap({ grams($0, on: food) }), let second = grams(agreed, on: food) else { return false }
        return abs(first - second) > cupTolerance * max(first, second)
    }

    /// What `amount` weighs on `food`, in grams, or nil.
    static func grams(_ amount: RecipeWeighedAmount, on food: FoodItem) -> Double? {
        if let perOne = amount.portion?.gramsPerOne { return perOne * amount.quantity }
        return RecipeIngredient(foodItemId: food.id, quantity: amount.quantity, unit: amount.unit).servingConversion(using: food)?.grams
    }

    /// The amount an unweighed line keeps: its own count, as "each" when it states no unit a food can
    /// be measured in. A bare count is never left as "serving", which counts 100 g of a reference row, nor
    /// as "each" of a packaged food, which counts its label's serving.
    static func unweighed(_ parsed: ParsedIngredientLine, on food: FoodItem) -> RecipeWeighedAmount {
        let unit: String
        switch parsed.unitReading {
        case .stated: unit = parsed.unit
        case .countWord, .bareCount, .bottle, .byEye, .countNoun:
            let each = RecipeUnit.each.rawValue
            unit = converts(parsed.quantity, each, on: food) ? RecipeUnit.piece.rawValue : each
        }
        return RecipeWeighedAmount(quantity: parsed.quantity, unit: unit, isStated: false)
    }

    // MARK: - The food's own data

    private static func own(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> RecipeWeighedAmount? {
        switch parsed.unitReading {
        case .byEye: return nil
        case .countNoun(let noun): return counted(parsed.quantity, noun: noun, word: parsed.unit, line: line, on: food)
        case .bottle:
            return RecipeWebImporter.bottleGrams(of: parsed, on: food).map {
                RecipeWeighedAmount(quantity: $0, unit: RecipeUnit.gram.rawValue, isStated: false)
            }
        case .stated, .countWord, .bareCount: break
        }
        if isAMelon(parsed) { return wholeMelon(parsed, line: line, on: food) }
        if parsed.unitReading != .stated, let sized = RecipeLineInches.sized(parsed.quantity, line: line, on: food) ?? sized(parsed.quantity, line: line, on: food) { return sized }
        if parsed.unitReading == .bareCount || parsed.unitReading == .countWord, !isPackaged(food), size(in: line) == nil,
           let whole = FoodPortionReader.one(of: ["whole"], size: nil, in: food.portions), whole.option.label == "whole" {
            // USDA's survey calls one of a vegetable "whole".
            return RecipeWeighedAmount(quantity: parsed.quantity, unit: RecipeUnit.each.rawValue, portion: whole.option, isStated: true)
        }
        let isTheSize = parsed.unitReading == .stated || (saysItsSize(line: line, food: food) && RecipeLineInches.stated(in: line) == nil)
        if let plain = besideItsSize(parsed, line: line, on: food) { return plain }
        for unit in units(of: parsed, line: line, on: food)
        where converts(parsed.quantity, unit, on: food) && !isYield(unit, of: food) && !isUnsaidStick(unit, line: line, food: food)
            && !isAGroup(unit, of: food) && !isDoubtedCup(unit, quantity: parsed.quantity, line: line, food: food) {
            return RecipeWeighedAmount(quantity: parsed.quantity, unit: unit, isStated: isTheSize && !isForeignCup(unit, of: food))
        }
        if let patty = patty(parsed, on: food) { return patty }
        if RecipeUnit.normalized(parsed.unit) == .slice { return sliced(parsed.quantity, line: line, on: food) }
        return parsed.unitReading == .stated ? nil : named(parsed, line: line, on: food)
    }

    /// The portion a survey row calls its usual one.
    static let usualSize = "regular"

    /// So many of the portion a survey row calls its usual one.
    private static func usual(_ quantity: Double, of food: FoodItem) -> RecipeWeighedAmount? {
        let usual = RecipePortionPicker.usdaOptions(for: food).first { $0.dimension == .count && $0.label == usualSize }
        guard let usual, quantity <= RecipeConversionLimits.maxCount else { return nil }
        return RecipeWeighedAmount(quantity: quantity, unit: RecipeUnit.each.rawValue, portion: usual, isStated: true)
    }

    /// So many of the portion named by the food's own noun, where the one the row counts by is of a size the line does not say: a
    /// "cookie" beside a "large" one of 32 g.
    private static func besideItsSize(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> RecipeWeighedAmount? {
        guard parsed.unitReading != .stated, !isPackaged(food), let each = FoodPortionReader.eachPortion(in: food.portions),
              RecipeLineInches.saysUnsaidSize(each, line: line, food: food) else { return nil }
        if let usual = usual(parsed.quantity, of: food) { return usual }
        guard let named = named(parsed, line: line, on: food), let label = named.portion?.label,
              RecipeLineInches.unsaid.isDisjoint(with: FoodWordStem.words(in: label)) else { return nil }
        return named
    }

    /// Products whose label's serving is one of them. FROZEN ENGLISH MATCHING INPUTS.
    static let oneServing: Set<String> = ["burger", "patty"]
    /// What one patty weighs, in grams.
    static let pattyGrams: ClosedRange<Double> = 50...230
    /// Breads whose label's serving is one of them, and what one weighs: a bun, a roll, a bagel. FROZEN ENGLISH MATCHING INPUTS.
    static let oneBread: Set<String> = ["bun", "roll", "bagel"]
    static let breadGrams: ClosedRange<Double> = 20...160

    /// So many burgers or patties, when the product is sold as them: its label's serving is one (never the 100 g a row is put on).
    private static func patty(_ parsed: ParsedIngredientLine, on food: FoodItem) -> RecipeWeighedAmount? {
        guard parsed.unitReading == .bareCount || parsed.unitReading == .countWord, isPackaged(food), parsed.quantity <= RecipeConversionLimits.maxCount,
              RecipeUnit.normalized(food.servingUnit) == .gram, pattyGrams.contains(labelGrams(of: food)),
              FoodWordStem.words(in: food.name).map(FoodWordStem.of).contains(where: oneServing.contains) else { return nil }
        return RecipeWeighedAmount(quantity: parsed.quantity * labelGrams(of: food), unit: RecipeUnit.gram.rawValue, isStated: false)
    }

    /// So many buns, rolls or bagels of a product sold as them, its label's serving being one ("4 brioche buns"): where no
    /// reference row weighs the line.
    static func breads(_ parsed: ParsedIngredientLine, on food: FoodItem) -> RecipeWeighedAmount? {
        guard parsed.unitReading == .bareCount || parsed.unitReading == .countWord, isPackaged(food), parsed.quantity <= RecipeConversionLimits.maxCount,
              RecipeUnit.normalized(food.servingUnit) == .gram, breadGrams.contains(labelGrams(of: food)),
              FoodWordStem.words(in: String(food.name.prefix { $0 != "," })).last.map(FoodWordStem.of).map(oneBread.contains) == true,
              RecipeFoodMatcher.contentWords(parsed.name).last.map(FoodWordStem.of).map(oneBread.contains) == true else { return nil }
        return RecipeWeighedAmount(quantity: parsed.quantity * labelGrams(of: food), unit: RecipeUnit.gram.rawValue, isStated: false)
    }

    /// What one of a gram label's servings weighs: the serving a row put on 100 g keeps as a count, else its serving.
    static func labelGrams(of food: FoodItem) -> Double {
        let kept = food.portions.prefix(FoodPortionReader.maxPortionsRead).first {
            $0.amount == 1 && $0.unit == RecipeUnit.each.rawValue && $0.gramWeight > 0 && ($0.description ?? "").hasPrefix("1 serving (")
        }
        return kept?.gramWeight ?? food.servingSize
    }

    /// So many slices, of the size the line says, when the row states several.
    private static func sliced(_ quantity: Double, line: String, on food: FoodItem) -> RecipeWeighedAmount? {
        guard !isPackaged(food), quantity <= RecipeConversionLimits.maxCount,
              let one = FoodPortionReader.one(of: ["slice", "slices"], size: size(in: line), in: food.portions, leading: true) else { return nil }
        return RecipeWeighedAmount(quantity: quantity, unit: RecipeUnit.each.rawValue, portion: one.option, isStated: one.isCertain)
    }

    /// What one of a vegetable is, when its row states no count by the vegetable's name: "1 cauliflower"
    /// is a head of it, "2 corn" two ears. FROZEN ENGLISH MATCHING INPUTS.
    static let wholeNouns: Set<String> = ["head", "ear"]
    /// Melons whose rows count a "melon". FROZEN ENGLISH MATCHING INPUTS.
    static let melons: Set<String> = ["watermelon", "cantaloupe", "honeydew", "melon"]

    /// So many of the food, when the row's own portion is named by the food's head noun: a bare "8
    /// chicken drumsticks" on a row that states a drumstick, "4 pork chops" a chop, "6 anchovies" an anchovy.
    private static func named(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> RecipeWeighedAmount? {
        guard !isPackaged(food), parsed.quantity <= RecipeConversionLimits.maxCount,
              let head = RecipeFoodMatcher.contentWords(parsed.name).last else { return nil }
        let stem = FoodWordStem.of(head)
        let isProduce = RecipeRowState(name: food.name, category: food.category).family == .produce
        let nouns: Set<String> = [head, stem, stem + "s", stem + "es"]
        let portions = wholes(of: food, line: line)
        guard let one = FoodPortionReader.one(of: nouns, size: size(in: line), in: portions)
            ?? (isProduce ? FoodPortionReader.one(of: wholeNouns, size: size(in: line), in: portions) : nil) else { return nil }
        // "Bagel Thin" is no bagel where the row states a regular one.
        if size(in: line) == nil, !RecipeLineInches.unsaid.isDisjoint(with: FoodWordStem.words(in: one.option.label)), let usual = usual(parsed.quantity, of: food) { return usual }
        return RecipeWeighedAmount(quantity: parsed.quantity, unit: RecipeUnit.each.rawValue, portion: one.option, isStated: one.isCertain)
    }

    /// So many melons, or so much of one: its row's "melon", of the size the line says. A whole watermelon weighs more
    /// than a recipe line may, so it is left to the person; a quarter of one is not.
    private static func wholeMelon(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> RecipeWeighedAmount? {
        guard !isPackaged(food) else { return nil }
        let melons = wholes(of: food, line: line).filter {
            $0.amount >= 1 && $0.gramWeight > 0 && $0.gramWeight <= maximumMelon && FoodWordStem.stems(in: FoodPortionReader.measureText(of: $0)).contains("melon")
        }.sorted { $0.gramWeight / $0.amount < $1.gramWeight / $1.amount }
        let said = size(in: line)
        let wanted = said ?? FoodPortionReader.defaultSize
        let ofSize = melons.first { FoodWordStem.words(in: $0.unit.isEmpty ? $0.description ?? "" : $0.unit).contains(wanted) }
        guard let chosen = ofSize ?? (said == nil || said == FoodPortionReader.defaultSize ? melons.first : nil) else { return nil }
        let each = chosen.gramWeight / chosen.amount, grams = each * parsed.quantity
        guard grams.isFinite, grams > 0, grams <= RecipeConversionLimits.maxGrams else { return nil }
        guard each <= RecipeConversionLimits.maxGrams, let label = FoodPortionReader.householdLabel(of: chosen) else {
            return RecipeWeighedAmount(quantity: grams.rounded(), unit: RecipeUnit.gram.rawValue, isStated: false)
        }
        let option = RecipePortionOption(source: .usdaPortion, label: label, gramsPerOne: each, dimension: .count)
        return RecipeWeighedAmount(
            quantity: parsed.quantity, unit: RecipeUnit.each.rawValue, portion: option, isStated: ofSize != nil || melons.count == 1)
    }

    /// The heaviest melon a row may state, in grams.
    static let maximumMelon = 12_000.0

    /// The units a line is tried in on `food`. "2 american cheese slices" counts slices before anything
    /// else one of the food may be. A packaged label's serving is not one item (the label does not say
    /// what it counts): "12 wonton wrappers" counted twelve servings of several wrappers each.
    static func units(of parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> [String] {
        let slices = parsed.unitReading == .bareCount && RecipeAssumedAmount.countsSlices(line)
        let own = isPackaged(food) && parsed.unitReading != .stated ? [] : parsed.candidateUnits(on: food).filter {
            $0 != RecipeUnit.serving.rawValue || parsed.unitReading == .stated || !servesAnother(food, line: line)
        }
        return (slices ? [RecipeUnit.slice.rawValue] : []) + own
    }

    /// Words of a survey row's serving that make it no plain one of the food: "1 extra large pancake", "1 large single
    /// serving bag". FROZEN ENGLISH MATCHING INPUTS.
    static let otherServings: Set<String> = ["extra", "large", "jumbo", "giant", "thick", "bag", "tray", "container", "order"]
    /// Words that make a serving any one of them. FROZEN ENGLISH MATCHING INPUTS.
    static let anyServing: Set<String> = ["regular", "any"]

    /// Whether a survey row's one serving is a size or a pack of the food that the line does not say.
    private static func servesAnother(_ food: FoodItem, line: String) -> Bool {
        guard food.dataType == .survey, let serving = food.portions.first(where: { $0.unit == food.servingUnit }) else { return false }
        let said = Set(FoodWordStem.words(in: serving.description ?? serving.unit))
        return anyServing.isDisjoint(with: said) && !otherServings.intersection(said).subtracting(FoodWordStem.words(in: line)).isEmpty
    }

    /// Whether `food` is a bundled packaged product, whose one portion is its label's serving.
    static func isPackaged(_ food: FoodItem) -> Bool {
        food.source.isBundledReference && food.dataType == .branded
    }

    /// Whether the converter weighs the amount on `food`.
    static func converts(_ quantity: Double, _ unit: String, on food: FoodItem) -> Bool {
        RecipeIngredient(foodItemId: food.id, quantity: quantity, unit: unit).servingConversion(using: food) != nil
    }

    /// Whether a cup or spoon is Canada's, which is not the size a recipe's is.
    private static func isForeignCup(_ unit: String, of food: FoodItem) -> Bool {
        food.source == .canadianNutrientFile && RecipeUnit.normalized(unit)?.isVolume == true
    }

    /// Whether a food's own cup is what a cup of something else makes ("1 cup, unpopped, yields" of
    /// popcorn), which no line's cup is.
    private static func isYield(_ unit: String, of food: FoodItem) -> Bool {
        guard let wanted = RecipeUnit.normalized(unit), wanted.isVolume, RecipeUnit.normalized(food.servingUnit)?.isVolume == true else { return false }
        return food.portions.contains { $0.recipeUnit?.isVolume == true && FoodPortionReader.statesYield($0) }
    }

    /// Whether a food's own cup or spoon is not the one a recipe means: a powder that states a scoop is weighed by
    /// it, a seed's cup is shelled, and a survey row's cup that USDA's own cup of the food contradicts.
    private static func isDoubtedCup(_ unit: String, quantity: Double, line: String, food: FoodItem) -> Bool {
        guard let wanted = RecipeUnit.normalized(unit), wanted.isVolume else { return false }
        if isScooped(food) { return true }
        if !shelledCups(of: food).isEmpty, !saysShell(line) { return true }
        return isBesideTypical(unit, quantity: quantity, food: food)
    }

    /// Whether a survey row's cup is far from USDA's own cup of the food (a 225 g cup of chocolate chips).
    private static func isBesideTypical(_ unit: String, quantity: Double, food: FoodItem) -> Bool {
        guard food.dataType == .supplementalReference || food.dataType == .survey, quantity > 0,
              let wanted = RecipeUnit.normalized(unit), wanted.isVolume,
              let typical = TypicalPortionTable.grams(quantity: quantity, unit: wanted, for: food),
              let own = RecipeIngredient(foodItemId: food.id, quantity: quantity, unit: unit).servingConversion(using: food)?.grams else { return false }
        return abs(typical - own) > cupTolerance * max(typical, own)
    }

    /// Whether a food is weighed by its scoop, so a cup of it is another powder's or a drink's.
    static func isScooped(_ food: FoodItem) -> Bool {
        food.portions.contains { FoodItemSearch.normalized($0.unit) == "scoop" }
    }

    /// Whether one of a food is a group of them ("unit 2 large or 5 small" of scallops).
    private static func isAGroup(_ unit: String, of food: FoodItem) -> Bool {
        guard RecipeUnit.normalized(unit)?.isCount == true else { return false }
        return food.portions.contains { portion in
            let text = FoodItemSearch.normalized(portion.unit).split(separator: " ")
            return text.first == "unit" && text.contains { Int($0).map { $0 > 1 } ?? false }
        }
    }

    /// How far a survey row's cup may be from USDA's own, as a share of the larger.
    static let cupTolerance = 0.2

    /// A seed's or nut's cups without the shell, where its row states one with it too.
    private static func shelledCups(of food: FoodItem) -> [RecipePortionOption] {
        let volumes = RecipePortionPicker.usdaOptions(for: food).filter { $0.dimension == .volume }
        guard volumes.contains(where: { FoodItemSearch.normalized($0.label).contains("in shell") || FoodItemSearch.normalized($0.label).contains("nfs") })
        else { return [] }
        return volumes.filter { FoodItemSearch.normalized($0.label).contains("without shell") }
    }

    private static func saysShell(_ line: String) -> Bool {
        let folded = LanguagePack.folded(line)
        return folded.contains("in shell") || folded.contains("in the shell") || folded.contains("unshelled")
    }

    /// Whether one of a food is only its "stick", which the line does not say: a graham cracker is no stick.
    private static func isUnsaidStick(_ unit: String, line: String, food: FoodItem) -> Bool {
        guard RecipeUnit.normalized(unit) == .each, let one = FoodPortionReader.eachPortion(in: food.portions),
              case .count(let noun, _)? = one.measure else { return false }
        // One broccoli is no stalk of it.
        if let noun, RecipeRowState(name: food.name, category: food.category).family == .produce, producePieces.contains(noun) {
            return isAPiece([noun], line: line, food: food)
        }
        guard noun == "stick" else { return false }
        return !LanguagePack.folded(line + " " + food.name).split { !$0.isLetter }.contains { $0.hasPrefix("stick") }
    }

    /// Pieces of a vegetable or fruit. FROZEN ENGLISH MATCHING INPUTS.
    static let producePieces: Set<String> = ["stalk", "leaf", "floret", "slice", "wedge", "ball", "strip", "ring", "cube"]

    // MARK: - Sizes and nouns

    /// The size words a line may say of one of a food, longest first. FROZEN ENGLISH MATCHING INPUTS.
    static let sizes = FoodPortionReader.sizeWords

    /// Short forms of a size. FROZEN ENGLISH MATCHING INPUTS.
    static let shortSizes: [String: String] = ["lg": "large", "lrg": "large", "med": "medium", "sm": "small", "xl": "extra large"]

    /// The size `line` says before its food ("2 large tomatoes"), or nil.
    static func size(in line: String) -> String? {
        let words = LanguagePack.folded(line).split { !$0.isLetter }.prefix(4).map { shortSizes[String($0)] ?? String($0) }.joined(separator: " ")
        return sizes.first { (" " + words + " ").contains(" " + $0 + " ") }
    }

    /// Whether what one of `food` weighs is the size the line says: none, medium, or one its name states
    /// ("Eggs, Grade A, Large").
    private static func saysItsSize(line: String, food: FoodItem) -> Bool {
        guard let size = size(in: line), size != FoodPortionReader.defaultSize else { return true }
        return FoodItemSearch.normalized(food.name).split(separator: " ").contains(Substring(size))
    }

    /// Portions that are a piece of a food, never one of it: "10 watermelon balls", "small wedge/slice". FROZEN ENGLISH.
    static let pieceWords: Set<String> = [
        "ball", "wedge", "slice", "cube", "leaf", "stalk", "floret", "spear", "strip", "ring", "half", "quarter", "piece", "chunk", "stick", "miniature"
    ]

    /// Whether `words` name a piece that neither the line nor the food's own name says.
    private static func isAPiece(_ words: Set<String>, line: String, food: FoodItem) -> Bool {
        let pieces = words.intersection(pieceWords)
        guard !pieces.isEmpty else { return false }
        return pieces.isDisjoint(with: Set(FoodWordStem.letters(of: line).map(FoodWordStem.of)).union(FoodWordStem.stems(in: food.name)))
    }

    /// The food's portions that may be one of it.
    private static func wholes(of food: FoodItem, line: String) -> [FoodPortion] {
        food.portions.filter { !isAPiece(FoodWordStem.stems(in: FoodPortionReader.measureText(of: $0)), line: line, food: food) }
    }

    /// The food's own portion of the size the line says ("1 large onion" is USDA's 150 g one).
    private static func sized(_ quantity: Double, line: String, on food: FoodItem) -> RecipeWeighedAmount? {
        guard let size = size(in: line), size != FoodPortionReader.defaultSize, quantity <= RecipeConversionLimits.maxCount else { return nil }
        let options = RecipePortionPicker.usdaOptions(for: food).filter { option in
            let label = FoodItemSearch.normalized(option.label)
            return option.dimension == .count && (label == size || label.hasPrefix(size + " ")) && !label.contains("extra " + size)
                && !isAPiece(FoodWordStem.stems(in: option.label), line: line, food: food)
        }
        guard let option = options.first else { return nil }
        return RecipeWeighedAmount(quantity: quantity, unit: RecipeUnit.each.rawValue, portion: option, isStated: true)
    }

    /// So many of what the line counts the food by, when the food states one ("2 stalks celery").
    private static func counted(
        _ quantity: Double, noun: RecipeCountNoun, word: String, line: String, on food: FoodItem
    ) -> RecipeWeighedAmount? {
        guard quantity <= RecipeConversionLimits.maxCount,
              let one = FoodPortionReader.one(of: noun == .container ? [word, word + "s"] : noun.portionWords, size: size(in: line), in: food.portions, leading: noun.isContainer)
        else { return link(quantity, noun: noun, on: food) }
        return RecipeWeighedAmount(quantity: quantity, unit: RecipeUnit.each.rawValue, portion: one.option, isStated: one.isCertain && !noun.isContainer)
    }

    /// What one link of a sausage or one fillet of a fish weighs on a label of them.
    static let linkGrams: ClosedRange<Double> = 20...120

    /// So many links of a packaged sausage, or fillets of a product named a fillet, whose label's serving is one.
    private static func link(_ quantity: Double, noun: RecipeCountNoun, on food: FoodItem) -> RecipeWeighedAmount? {
        let label = labelGrams(of: food), said = FoodWordStem.stems(in: food.name + " " + food.category)
        guard (noun == .link && said.contains("sausage")) || (noun == .fillet && FoodWordStem.stems(in: food.name).contains("fillet")),
              isPackaged(food), RecipeUnit.normalized(food.servingUnit) == .gram, linkGrams.contains(label), quantity <= RecipeConversionLimits.maxCount else { return nil }
        return RecipeWeighedAmount(quantity: quantity * label, unit: RecipeUnit.gram.rawValue, isStated: false)
    }

    // MARK: - Assumptions and typical sizes

    private static func assumed(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> RecipeWeighedAmount? {
        guard !(parsed.unitReading == .stated && (isScooped(food) || isBesideTypical(parsed.unit, quantity: parsed.quantity, food: food))
                && RecipeUnit.normalized(parsed.unit)?.isVolume == true) else { return nil }
        guard !isPackaged(food) || RecipeAssumedAmount.cheeseCategories.contains(food.category) else { return nil }
        for unit in units(of: parsed, line: line, on: food) {
            guard let recipeUnit = RecipeUnit.normalized(unit),
                  let reading = RecipeAssumedAmount.reading(quantity: parsed.quantity, unit: recipeUnit, line: line, food: food) else { continue }
            let isStated = RecipeAssumedAmount.isStated(unit: recipeUnit, line: line, food: food)
            switch reading {
            case .portion(let option, let quantity):
                return RecipeWeighedAmount(quantity: quantity, unit: unit, portion: option, isStated: isStated)
            case .grams(let grams):
                return RecipeWeighedAmount(quantity: grams, unit: RecipeUnit.gram.rawValue, isStated: isStated)
            case .unit(let one, let quantity):
                return RecipeWeighedAmount(quantity: quantity, unit: one.rawValue, isStated: false)
            case .servings(let count):
                return RecipeWeighedAmount(quantity: count, unit: RecipeUnit.serving.rawValue, isStated: false)
            }
        }
        return nil
    }

    private static func typical(_ parsed: ParsedIngredientLine, on food: FoodItem) -> RecipeWeighedAmount? {
        if case .countNoun(let noun) = parsed.unitReading { return typicalNoun(noun, quantity: parsed.quantity, on: food) }
        for unit in parsed.candidateUnits(on: food) {
            guard let recipeUnit = RecipeUnit.normalized(unit), parsed.quantity > 0,
                  let total = TypicalPortionTable.grams(quantity: parsed.quantity, unit: recipeUnit, for: food) else { continue }
            let perOne = total / parsed.quantity
            let option = RecipePortionPicker.choices(for: food).options.first {
                $0.source == .typicalSize && abs(($0.gramsPerOne ?? -1) - perOne) <= 0.05
            }
            if let option { return RecipeWeighedAmount(quantity: parsed.quantity, unit: unit, portion: option, isStated: false) }
            return RecipeWeighedAmount(quantity: total, unit: RecipeUnit.gram.rawValue, isStated: false)
        }
        return nil
    }

    /// So many of a typical size named by the noun ("stalk" of celery).
    private static func typicalNoun(_ noun: RecipeCountNoun, quantity: Double, on food: FoodItem) -> RecipeWeighedAmount? {
        guard let entry = TypicalPortionTable.entry(for: food) else { return nil }
        let sizes = entry.portions.filter { portion in
            portion.dimension == .count && !noun.portionWords.isDisjoint(with: FoodWordStem.words(in: portion.label))
        }
        guard let one = sizes.first(where: { $0.label.contains(FoodPortionReader.defaultSize) }) ?? sizes.first else { return nil }
        let option = RecipePortionOption(source: .typicalSize, label: one.label, gramsPerOne: one.grams, dimension: .count)
        return RecipeWeighedAmount(quantity: quantity, unit: RecipeUnit.each.rawValue, portion: option, isStated: false)
    }
}

nonisolated extension RecipeCountNoun {
    /// The words a catalog portion may name this noun by ("rib" of celery is USDA's "stalk"). FROZEN
    /// ENGLISH MATCHING INPUTS.
    var portionWords: Set<String> {
        switch self {
        case .stalk, .rib: ["stalk", "stalks", "rib", "ribs"]
        case .ear, .cob: ["ear", "ears", "cob", "cobs"]
        case .leaf: ["leaf", "leaves"]
        case .sprig: ["sprig", "sprigs"]
        case .fillet: ["fillet", "fillets", "filet"]
        case .strip, .rasher: ["strip", "strips", "slice", "slices", "rasher"]
        case .link: ["link", "links"]
        case .can: ["can", "cans"]
        case .package: ["package", "pkg"]
        case .packet, .envelope: ["packet", "packets", "envelope"]
        default: [rawValue, rawValue + "s"]
        }
    }
}
