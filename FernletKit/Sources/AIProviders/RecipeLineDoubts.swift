// RecipeLineDoubts.swift
// AIProviders
//
// What in a recipe line makes its row one to check whatever it bound (2026-12-03): a choice of foods, a word read
// as another, a size the row's one is not, a can's liquid, a shell or bone weighed as meat.

import Foundation
import FernletDomainModel
import FoodCatalog

/// The doubts a line raises.
nonisolated enum RecipeLineDoubts {
    /// Whether the row of `food` for `line` is one to check.
    static func isDoubted(_ parsed: ParsedIngredientLine, line: String, food: FoodItem, index: FoodReferenceIndex) -> Bool {
        offersAChoice(line) || !isSaid(parsed.name, in: line) || weighsItsLiquid(line, food: food)
            || (parsed.unitReading != .stated && (countsAnotherSize(line, food: food) || (parsed.alternate == nil && saysAnUnstatedSize(line, food: food)))) || weighsItsWaste(parsed, line: line)
            || isHeaped(parsed, line: line) || isACubeSteak(parsed, line: line)
            || !RecipeFoodWords.curedShapes.isDisjoint(with: words(of: line)) || isInACarton(parsed, line: line, food: food)
            || RecipeLineInches.isOpen(parsed, line: line, on: food) || namesInBrackets(parsed, line: line, food: food, index: index) || RecipeFractionPack.isDoubted(parsed, line: line, on: food) || RecipeDryPulses.isACan(parsed, line: line, on: food)
    }

    /// Whether a line counts a small one where the row neither is nor states one ("1 small eggplant" on USDA's one of 1-1/4 lb).
    private static func saysAnUnstatedSize(_ line: String, food: FoodItem) -> Bool {
        guard let size = RecipeLineWeight.size(in: line), size.hasSuffix("small"), !FoodItemSearch.normalized(food.name).contains(size) else { return false }
        return !food.portions.prefix(FoodPortionReader.maxPortionsRead).contains { FoodItemSearch.normalized($0.unit + " " + ($0.description ?? "")).contains(size) }
    }

    /// Most words a bracket that names a kind has ("(sivri)", "(lap cheong)").
    static let maximumBracketName = 2

    /// Whether a bracket behind the name names the food by a word no reference row says ("green peppers (sivri)", "rice cakes
    /// (tteok)"): a kind of it the catalog has not, to check. "Pasta (penne)" is a shape the rows know.
    private static func namesInBrackets(_ parsed: ParsedIngredientLine, line: String, food: FoodItem, index: FoodReferenceIndex) -> Bool {
        // A longer bracket is a note ("(instead of mayo)").
        guard let words = RecipeLineNames.inBrackets(parsed, line: line), words.count <= maximumBracketName else { return false }
        let said = FoodWordStem.stems(in: food.name)
        // "Mayonnaise (Duke's)": a maker's name is no kind.
        return words.contains { !index.knows($0) && !said.contains(FoodWordStem.of($0)) && !RecipeFoodWords.descriptors.contains($0) && !$0.hasSuffix("'s") }
    }

    /// Words that say a food is sold in a carton. FROZEN ENGLISH MATCHING INPUTS.
    static let cartons: Set<String> = ["carton", "cartons"]

    /// Whether a line's milk is in a carton and the row's is canned ("coconut milk (carton)" is the drink).
    private static func isInACarton(_ parsed: ParsedIngredientLine, line: String, food: FoodItem) -> Bool {
        RecipeFoodMatcher.contentWords(parsed.name).last == "milk" && !cartons.isDisjoint(with: words(of: line)) && RecipeRowState(name: food.name, category: food.category).isCanned
    }

    /// Whether a line offers a choice of foods ("butter or oil"), outside a note in brackets.
    private static func offersAChoice(_ line: String) -> Bool {
        let plain = line.replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
        return words(of: plain).contains("or")
    }

    /// Whether a can's own size was weighed as food that is drained: the size counts the liquid too.
    private static func weighsItsLiquid(_ line: String, food: FoodItem) -> Bool {
        RecipeDrainedCan.leavesLiquidOut(food) && RecipeDrainedCan.isSizedCan(line)
    }

    /// Whether the line counts a size the row's one is not ("12 jumbo shrimp").
    private static func countsAnotherSize(_ line: String, food: FoodItem) -> Bool {
        let named = Set(FoodWordStem.words(in: food.name))
        return words(of: line).prefix(4).contains { RecipeFoodWords.sizeChanging.contains($0) && !named.contains($0) }
    }

    /// Words straight before "steak" that may make it a cut of its own. FROZEN ENGLISH MATCHING INPUTS.
    static let steakWords: Set<String> = ["cube", "cubed", "minute"]

    /// Whether a steak may be a cube steak, a cut of its own the reader takes for cubes of steak.
    private static func isACubeSteak(_ parsed: ParsedIngredientLine, line: String) -> Bool {
        guard RecipeFoodMatcher.contentWords(parsed.name).map(FoodWordStem.of) == ["steak"] else { return false }
        let said = words(of: line)
        return said.indices.dropFirst().contains { FoodWordStem.of(said[$0]) == "steak" && steakWords.contains(said[$0 - 1]) }
    }

    /// Whether a spoon or cup is heaped, which no portion states.
    private static func isHeaped(_ parsed: ParsedIngredientLine, line: String) -> Bool {
        RecipeUnit.normalized(parsed.unit)?.isVolume == true && !RecipeFoodWords.heapedWords.isDisjoint(with: words(of: line))
    }

    /// Whether a weight counts a shell or bone the row leaves out ("2 lb clams", "3 lb short ribs", a whole chicken).
    private static func weighsItsWaste(_ parsed: ParsedIngredientLine, line: String) -> Bool {
        let said = Set(words(of: line))
        let isWeighed = (RecipeUnit.normalized(parsed.unit) ?? .each).dimension == .mass || parsed.alternate.flatMap { RecipeUnit.normalized($0.unit) }?.dimension == .mass
        guard isWeighed else { return false }
        if said.isSuperset(of: ["bone", "in"]) || said.isSuperset(of: ["on", "cob"]) || said.contains("pods") { return true }
        guard RecipeFoodWords.wasteGone.isDisjoint(with: said) else { return false }
        let stems = Set(RecipeFoodMatcher.contentWords(parsed.name).map(FoodWordStem.of))
        // A bird named by nothing but its name is a whole one ("4 lb chicken", "a 5-lb roasting chicken").
        if !stems.isDisjoint(with: RecipeFoodWords.birds), stems.subtracting(RecipeFoodWords.birds).isSubset(of: RecipeFoodWords.wholeBirdWords) { return true }
        if stems.contains("leg"), !stems.isDisjoint(with: RecipeFoodWords.birds) { return true }
        return !stems.isDisjoint(with: RecipeFoodWords.boughtWithWaste)
    }

    /// Whether the line says every word of its food's name: a name read as another word ("flower" as flour,
    /// "raspberrys" as raspberries) is one to check. A longer form of a word counts ("1 lemon, juiced" is
    /// lemon juice).
    private static func isSaid(_ name: String, in line: String) -> Bool {
        let said = FoodWordStem.words(in: line)
        guard !said.contains(where: isMisspeltPlural) else { return false }
        let stems = said.map(FoodWordStem.of)
        return RecipeFoodMatcher.contentWords(name).allSatisfy { word in
            // The reader writes "5% fat" as 95/5.
            if word.allSatisfy(\.isNumber) { return true }
            let stem = FoodWordStem.of(word)
            return stems.contains { $0.hasPrefix(stem) } || said.contains { $0.hasPrefix(stem) }
        }
    }

    /// Plurals a recipe writes without their e.
    static let misspeltPlurals: Set<String> = ["tomatos", "potatos", "potatoe", "tomatoe"]

    /// Whether a word is a plural spelt without its e ("raspberrys", "tomatos").
    private static func isMisspeltPlural(_ word: String) -> Bool {
        if misspeltPlurals.contains(word) { return true }
        guard word.count > 4, word.hasSuffix("ys"), let before = word.dropLast(2).last else { return false }
        return !"aeiou".contains(before)
    }

    private static func words(of line: String) -> [String] {
        FoodWordStem.letters(of: line)
    }
}
