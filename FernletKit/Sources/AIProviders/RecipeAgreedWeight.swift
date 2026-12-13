// RecipeAgreedWeight.swift
// AIProviders
//
// A weight agreed for something a recipe counts (2026-12-03): "1 head garlic" is 36 g, "1 can chickpeas" 254 g
// drained. The figures are the owner's table (`RecipeAgreedSize`, FernletDomainModel); a weight is never invented.

import Foundation
import FernletDomainModel
import FoodCatalog

/// The owner's agreed weights, as a recipe line finds them.
typealias RecipeAgreedWeight = RecipeAgreedSize

nonisolated extension RecipeAgreedSize {
    /// One food of one weight.
    private struct Food {
        let stems: Set<String>
        let head: String
        let name: String
        let weight: RecipeAgreedWeight
    }

    /// The foods each noun weighs, the one of most words first.
    private static let byNoun: [String: [Food]] = {
        var all: [String: [Food]] = [:]
        for weight in table {
            let foods = weight.foods.components(separatedBy: ", ").compactMap { name -> Food? in
                let stems = name.split(separator: " ").map { FoodWordStem.of(String($0)) }
                return stems.last.map { Food(stems: Set(stems), head: $0, name: name, weight: weight) }
            }
            for noun in weight.nouns.split(separator: " ") { all[String(noun), default: []] += foods }
        }
        return all.mapValues { $0.sorted { $0.stems.count > $1.stems.count } }
    }()

    /// A line's agreed amount.
    struct Amount {
        /// The amount, marked as assumed so the row is one to check.
        let amount: RecipeWeighedAmount
        /// It comes before the row's own count: the owner's figure, or of a kind the row is not named for
        /// ("8 baby potatoes" on USDA's potato).
        let isBeforeOwn: Bool
        /// The words of the food the figure is of.
        let stems: Set<String>
        /// The row the figure is of, and whether the line's food is named exactly as the table names it.
        let rowID: UUID?
        let isExact: Bool
    }

    /// The line's amount by the agreed weight of the food its words name, else of the food's own name; nil
    /// when none is agreed.
    static func amount(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> Amount? {
        guard parsed.quantity > 0, parsed.quantity <= RecipeConversionLimits.maxCount else { return nil }
        for (noun, scale) in nouns(of: parsed) {
            guard let agreed = agreed(noun: noun, parsed: parsed, line: line, on: food), isCounted(agreed, by: noun, in: parsed) else { continue }
            let rowStems = stems(in: food.name)
            guard let amount = held(parsed, noun: noun, scale: scale, grams: agreed.weight.grams, on: food) else { continue }
            // A label by the millilitre has no weight: its own spoon counts.
            guard RecipeLineWeight.converts(1, RecipeUnit.gram.rawValue, on: food) else { continue }
            let isOther = !agreed.stems.isSubset(of: rowStems) && RecipeFoodWording.entry(for: agreed.name)?.target != .row(food.id)
            let rowID = agreed.weight.fdc.flatMap(RecipeApprovedFood.rowID(fdc:))
            let isExact = Set(RecipeFoodMatcher.contentWords(parsed.name).map(FoodWordStem.of)) == agreed.stems
            return Amount(amount: amount, isBeforeOwn: agreed.weight.isOwners || isOther, stems: agreed.stems, rowID: rowID, isExact: isExact)
        }
        return nil
    }

    /// So many of an agreed weight, as the editor row holds it: as the row's own portion or unit where it weighs the same, else
    /// counted by its label where a saved line is known again by it (`RecipeAgreedSizeRows`), else as grams.
    private static func held(_ parsed: ParsedIngredientLine, noun: String, scale: Double?, grams: Double, on food: FoodItem) -> RecipeWeighedAmount? {
        if let size = saved(parsed, noun: noun, scale: scale, grams: grams) {
            let option = RecipePortionOption(source: .agreedSize, label: size.label, gramsPerOne: size.grams, dimension: scale == nil ? .count : .volume)
            if let unit = ownUnit(size.label, grams: size.grams, of: food) {
                return RecipeWeighedAmount(quantity: parsed.quantity, unit: unit.rawValue, isStated: false, isAgreed: true)
            }
            let own = ownPortion(option, of: food)
            if own != nil || isAgreed(label: size.label, grams: size.grams, for: food) {
                return RecipeWeighedAmount(quantity: parsed.quantity, unit: RecipeUnit.each.rawValue, portion: own ?? option, isStated: false, isAgreed: true)
            }
        }
        let all = parsed.quantity * grams * (scale ?? 1)
        guard all.isFinite, all > 0, all <= RecipeConversionLimits.maxGrams else { return nil }
        return RecipeWeighedAmount(quantity: (all * 10).rounded() / 10, unit: RecipeUnit.gram.rawValue, isStated: false, isAgreed: true)
    }

    /// The row's own portion of a label and weight, one of it or of several it states ("10 sprigs"), or nil.
    private static func ownPortion(_ option: RecipePortionOption, of food: FoodItem) -> RecipePortionOption? {
        if let own = RecipePortionPicker.usdaOptions(for: food).first(where: { RecipePortionPicker.sameAmount($0, option) }) { return own }
        guard let grams = option.gramsPerOne, RecipePortionPicker.statesOne(option.label, grams: grams, foodItem: food) else { return nil }
        return RecipePortionOption(source: .usdaPortion, label: option.label, gramsPerOne: grams, dimension: option.dimension)
    }

    /// The unit a label stands for, when the row itself weighs one of it the same.
    static func ownUnit(_ label: String, grams: Double, of food: FoodItem) -> RecipeUnit? {
        guard let unit = label == RecipePortionPicker.gramsForOneLabel ? .each : RecipeUnit.normalized(label),
              let own = RecipeIngredient(foodItemId: food.id, quantity: 1, unit: unit.rawValue).servingConversion(using: food)?.grams,
              abs(own - grams) <= RecipePortionPicker.sameGramsTolerance * grams else { return nil }
        return unit
    }

    /// The label and the grams of one that an agreed weight is saved by: what the line counts by, or its cup or spoon; nil for
    /// another volume.
    private static func saved(_ parsed: ParsedIngredientLine, noun: String, scale: Double?, grams: Double) -> (label: String, grams: Double)? {
        guard let scale else { return (noun == RecipeUnit.each.rawValue ? RecipePortionPicker.gramsForOneLabel : noun, grams) }
        guard let spoon = RecipeUnit.normalized(parsed.unit), [.cup, .tablespoon, .teaspoon].contains(spoon) else { return nil }
        return (spoon.rawValue, (grams * scale * 1_000).rounded() / 1_000)
    }

    /// The label and the grams of one that a line's agreed weight on `food` is saved by, for the list of them
    /// (`RecipeAgreedSizeRows`); nil when none is agreed.
    static func savedSize(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> (label: String, grams: Double)? {
        if case .byEye(let measure) = parsed.unitReading {
            return grams(of: measure, name: parsed.name, on: food).map { (measure.rawValue, $0) }
        }
        for (noun, scale) in nouns(of: parsed) {
            guard let agreed = agreed(noun: noun, parsed: parsed, line: line, on: food), isCounted(agreed, by: noun, in: parsed) else { continue }
            return saved(parsed, noun: noun, scale: scale, grams: agreed.weight.grams)
        }
        return nil
    }

    /// What `measure`, stated by eye, weighs of `food` ("a knob of ginger", "2 sprigs of thyme"), in grams, or nil.
    static func grams(of measure: SubjectiveMeasure, name: String, on food: FoodItem) -> Double? {
        let parsed = ParsedIngredientLine(quantity: 1, unit: measure.rawValue, name: name, unitReading: .byEye(measure))
        guard let agreed = agreed(noun: measure.rawValue, parsed: parsed, line: measure.rawValue + " " + name, on: food) else { return nil }
        // A handful is of the fresh berry or the whole nut: dried ones and their flour weigh another (owner, 2026-12-04).
        if measure == .handful {
            let words = RecipeFoodMatcher.contentWords(name), row = FoodItemSearch.normalized(food.name)
            guard let last = words.last.map(FoodWordStem.of), agreed.stems.contains(last),
                  agreed.weight.grams == 30 || !(words.contains("dried") || row.contains("dried")) else { return nil }
        }
        return agreed.weight.grams
    }

    /// What a bottle is counted by.
    private static let bottle = "bottle"

    /// The nouns a line counts by, each with how many of it one of the line's unit is; nil for a count.
    private static func nouns(of parsed: ParsedIngredientLine) -> [(noun: String, scale: Double?)] {
        switch parsed.unitReading {
        case .countNoun where RecipeFoodWords.containerWords[parsed.unit] != nil: return [(parsed.unit, nil)]
        case .countNoun(let noun): return [(noun.rawValue, nil), (RecipeUnit.each.rawValue, nil)]
        case .bareCount, .countWord: return [(RecipeUnit.each.rawValue, nil)]
        case .bottle: return [(Self.bottle, nil)]
        case .byEye: return []
        case .stated: break
        }
        guard let unit = RecipeUnit.normalized(parsed.unit) else { return [] }
        if unit.isCount { return [(unit == .piece ? RecipeUnit.each.rawValue : unit.rawValue, nil)] }
        // "1 glass milk" (owner, 2026-12-13).
        if unit == .glass { return [(unit.rawValue, nil)] }
        guard unit.isVolume, let wanted = unit.baseAmount(for: 1) else { return [] }
        return [RecipeUnit.cup, .tablespoon, .teaspoon].compactMap { spoon in
            spoon.baseAmount(for: 1).map { (spoon.rawValue, wanted / $0) }
        }
    }

    /// Whether a weight of one ("anchovy fillet") is of what the line counts by: "4 anchovy fillets", and a fillet
    /// of breast is the breast; never "1 bag" of something weighed by the piece.
    private static func isCounted(_ agreed: Food, by noun: String, in parsed: ParsedIngredientLine) -> Bool {
        guard noun == RecipeUnit.each.rawValue, case .countNoun(let counted) = parsed.unitReading else { return true }
        return agreed.stems.contains(counted.rawValue) || (counted == .fillet && agreed.stems.contains("breast"))
    }

    private static func agreed(noun: String, parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> Food? {
        guard let foods = byNoun[noun] else { return nil }
        let name = RecipeFoodMatcher.contentWords(FoodQueryTranslation.english(for: parsed.name)).map(FoodWordStem.of)
        guard let head = name.last(where: { !Self.openHeads.contains($0) }) ?? name.last, let last = name.last else { return nil }
        let lead = line.prefix { $0 != "(" && $0 != "," }
        // "12 shrimp (21/25)": the count to the pound may stand in brackets.
        let numbers = stems(in: line).filter { $0.allSatisfy(\.isNumber) }
        let said = stems(in: String(lead)).union(name).union(parsed.states.map(\.rawValue)).union(numbers)
        let row = stems(in: food.name)
        let named = foods.filter {
            $0.stems.isSubset(of: said) && ($0.stems.contains(head) || $0.stems.contains(last)) && isOf($0, name: name, food: food, row: row)
                && !isAnotherVariety($0, name: name, noun: noun, food: food) && !isAnotherCut($0, name: name)
                && !isDryCup($0, noun: noun, parsed: parsed, food: food) && !isWholeSeed($0, name: name, noun: noun) && !isCutLeaf($0, noun: noun, parsed: parsed, line: line)
        }
        // "Dried ancho chiles" are anchos before they are dried chiles.
        let closest = named.enumerated().max {
            ($0.element.stems.intersection(name).count, $0.element.stems.count, $1.offset) < ($1.element.stems.intersection(name).count, $1.element.stems.count, $0.offset)
        }
        if let closest { return closest.element }
        guard noun != RecipeUnit.each.rawValue, RecipeUnit.normalized(noun)?.isVolume != true else { return nil }
        // "1 block monterey jack" is a block of cheese: the row's own name says it.
        let rowHeads = food.name.split(separator: ",").prefix(2).compactMap { segment in
            FoodItemSearch.normalized(String(segment)).split(separator: " ").last.map { FoodWordStem.of(String($0)) }
        }
        return foods.first { $0.stems.isSubset(of: row) && rowHeads.contains($0.head) }
    }

    /// Last words a food's name may carry and be weighed as the word before them ("mascarpone cheese").
    /// FROZEN ENGLISH MATCHING INPUTS.
    static let openHeads: Set<String> = ["cheese", "nut", "bread", "lettuce"]

    /// What a can or jar of `food` weighs drained and on its label, or nil.
    static func drained(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> (grams: Double, net: Double)? {
        let foods = [RecipeCountNoun.can, .jar].lazy.compactMap { agreed(noun: $0.rawValue, parsed: parsed, line: line, on: food) }
        guard let weight = foods.first(where: { $0.weight.net != nil })?.weight, let net = weight.net, net > 0 else { return nil }
        return (weight.grams, net)
    }

    /// The row an agreed weight is of whose food is exactly `name`, or is said in it beside words that leave the
    /// food alone; for a line nothing else binds ("english cucumber", "instant ramen").
    static func rowID(named name: String, index: FoodReferenceIndex) -> UUID? {
        let words = RecipeFoodMatcher.contentWords(name)
        let stems = Set(words.map(FoodWordStem.of))
        let weights = byNoun.values.joined().filter { $0.weight.fdc != nil && $0.stems.isSubset(of: stems) }
        let found = weights.max { ($0.stems.count, $1.name) < ($1.stems.count, $0.name) }
        guard let found, let fdc = found.weight.fdc else { return nil }
        let rest = words.filter { !found.stems.contains(FoodWordStem.of($0)) }
        // "Oreo thins" are no Oreos: a brand's word is the whole name.
        guard rest.isEmpty || (found.stems.allSatisfy(index.knows) && rest.allSatisfy {
            RecipeFoodWords.changingDescriptors.contains($0) || RecipeFoodWords.descriptors.contains($0)
        }) else { return nil }
        return RecipeApprovedFood.rowID(fdc: fdc)
    }

    /// The last word of a food the table weighs, when a line names it beside words that say how it looks or is sold
    /// ("street taco tortilla" is a tortilla, "baby gem lettuce" a lettuce); never with its fat or sugar left out.
    static func kind(named name: String, index: FoodReferenceIndex) -> String? {
        let words = RecipeFoodMatcher.contentWords(name)
        guard let last = words.last else { return nil }
        let stems = Set(words.map(FoodWordStem.of))
        let named = byNoun.values.joined().filter { $0.stems.count > 1 && $0.stems.isSubset(of: stems) }
            .max { ($0.stems.count, $1.name) < ($1.stems.count, $0.name) }
        guard let named else { return nil }
        let rest = words.filter { !named.stems.contains(FoodWordStem.of($0)) && $0 != last }
        let isBeside = rest.allSatisfy { !index.knows($0) || RecipeFoodWords.besideTheFood.contains($0) }
        return isBeside && rest.allSatisfy { !RecipeFoodWords.fatWords.contains($0) } ? last : nil
    }

    /// Whether a count of a packaged product names a variety the weight is not of: "dried guajillo chiles" are no small
    /// dried red ones.
    private static func isAnotherVariety(_ weighed: Food, name: [String], noun: String, food: FoodItem) -> Bool {
        guard noun == RecipeUnit.each.rawValue, RecipeLineWeight.isPackaged(food), weighed.weight.fdc.flatMap(RecipeApprovedFood.rowID(fdc:)) != food.id else { return false }
        return name.contains { !weighed.stems.contains($0) && !RecipeFoodWords.besideTheFood.contains($0) && !openHeads.contains($0) && !RecipeFoodWords.shapes.contains($0) }
    }

    /// Whether a line names a cut more nearly than a weight does: a flank steak is no "steak".
    private static func isAnotherCut(_ weighed: Food, name: [String]) -> Bool {
        weighed.stems.count == 1 && RecipeFoodWords.cutKinds.contains(weighed.head)
            && name.contains { !weighed.stems.contains($0) && !RecipeFoodWords.besideTheFood.contains($0) }
    }

    /// Whether a weight is of a whole seed and the line's is ground ("ground mustard seed").
    private static func isWholeSeed(_ weighed: Food, name: [String], noun: String) -> Bool {
        guard RecipeUnit.normalized(noun)?.isVolume == true, weighed.head == "seed" else { return false }
        return name.contains { $0 == "ground" || $0 == "powder" || $0 == "powdered" }
    }

    /// Words of a line whose cup of mint is no cup of whole leaves. FROZEN ENGLISH MATCHING INPUTS.
    static let cutLeafWords: Set<String> = ["chopped", "minced", "shredded", "sliced", "dried", "dry", "torn", "finely"]

    /// Whether a weight is of a cup of whole mint leaves and the line's are cut or dried, or counted by the spoon.
    private static func isCutLeaf(_ weighed: Food, noun: String, parsed: ParsedIngredientLine, line: String) -> Bool {
        guard weighed.weight.nouns == RecipeUnit.cup.rawValue, ["mint", "spearmint", "peppermint"].contains(weighed.head) else { return false }
        return RecipeUnit.normalized(parsed.unit) != .cup || !cutLeafWords.isDisjoint(with: FoodWordStem.letters(of: line))
    }

    /// Whether a weight is of a cup of the dry grain and the line's is cooked. A cup of beans is cooked either way.
    private static func isDryCup(_ weighed: Food, noun: String, parsed: ParsedIngredientLine, food: FoodItem) -> Bool {
        guard RecipeUnit.normalized(noun)?.isVolume == true, !weighed.stems.contains("cooked") else { return false }
        let state = RecipeRowState(name: food.name, category: food.category)
        return state.family != .legume && (parsed.states.contains(.cooked) || state.saysCooked)
    }

    /// Whether a weight's food is the bound row's: the row says one of its words, or is the owner's row for them.
    private static func isOf(_ weighed: Food, name: [String], food: FoodItem, row: Set<String>) -> Bool {
        // "1 bunch broccolini": the words are the table's own, whatever row they were bound to.
        if Set(name) == weighed.stems || Set(name.filter { !openHeads.contains($0) }) == weighed.stems { return true }
        if !weighed.stems.isDisjoint(with: row) { return true }
        if !weighed.stems.isDisjoint(with: RecipeFoodWords.broths), !row.isDisjoint(with: RecipeFoodWords.broths) { return true }
        if let fdc = weighed.weight.fdc, RecipeApprovedFood.rowID(fdc: fdc) == food.id { return true }
        // "2 jumbo prawns": a prawn is the owner's row for shrimp.
        return [weighed.name, weighed.head].contains { RecipeFoodWording.entry(for: $0)?.target == .row(food.id) }
    }

    private static func stems(in text: String) -> Set<String> { FoodWordStem.stems(in: text) }
}
