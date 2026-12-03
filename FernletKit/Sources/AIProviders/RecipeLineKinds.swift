// RecipeLineKinds.swift
// AIProviders
//
// The kind of a food a recipe line writes after it, behind a comma or in brackets (2026-12-03): "plain Greek yogurt,
// nonfat", "8 slices bacon, turkey", "1 cup milk (2%)". The reader leaves such a tail out of the food's name, and the
// plain food was bound and said to be sure. The kind is read here and the food matched again as if it had been written
// in front; when no row says the kind, the plain row is one to check.
//
// Only a tail that is nothing but kinds, the food's own words and words of preparation is read; a preparation alone
// (", divided", ", melted") is no kind. FROZEN ENGLISH MATCHING INPUTS, pinned by `LocalizationBoundaryTests`.

import Foundation
import FernletDomainModel

/// Reads the kinds a line writes after its food.
nonisolated enum RecipeLineKinds {
    /// Kinds that change a food, each a word or the words of one, folded: fats, animals, plants a milk, flour or oil is
    /// of, colours and varieties, how it is kept or made.
    static let kinds: [String] = [
        "fat free", "non fat", "nonfat", "low fat", "lowfat", "reduced fat", "full fat", "half fat", "light", "lite", "part skim", "skim", "skimmed",
        "semi skimmed", "0%", "1%", "2%", "4%", "5%", "0% fat", "1% fat", "2% fat", "4% fat", "5% fat", "extra lean", "low sodium", "reduced sodium",
        "no salt added", "sugar free", "no sugar added", "unsweetened", "sweetened", "dairy free", "vegan", "plant based", "gluten free", "lactose free",
        "turkey", "chicken", "pork", "beef", "lamb", "veal", "duck", "goat", "sheep", "bison", "venison",
        "almond", "oat", "soy", "coconut", "cashew", "rice", "hemp", "macadamia", "hazelnut", "peanut", "olive", "sesame", "avocado", "canola", "sunflower",
        "rye", "spelt", "buckwheat", "chickpea", "lentil", "cauliflower", "corn", "whole wheat", "wholewheat", "wholemeal", "whole grain", "wholegrain",
        "brown", "white", "red", "green", "yellow", "black", "purple", "orange", "golden", "dark", "milk chocolate", "bittersweet", "semisweet",
        "sweet", "butternut", "acorn", "spaghetti", "napa", "savoy", "portobello", "shiitake", "wild", "farmed", "sockeye", "jasmine", "basmati", "arborio",
        "smoked", "breaded", "battered", "powdered", "creamed", "evaporated", "condensed", "pickled", "cured",
        "corned", "rotisserie", "ground", "smooth", "instant", "quick", "steel cut", "self rising", "greek", "vanilla", "strawberry",
        "chocolate", "salted", "unsalted", "sharp", "mild", "imitation", "zero calorie", "zero sugar", "calorie free", "low calorie", "low carb", "reduced carb", "keto"
    ]
    /// Words a kind's tail may say beside it: they name nothing. FROZEN ENGLISH MATCHING INPUTS.
    static let fillers: Set<String> = [
        "a", "an", "the", "i", "we", "used", "use", "using", "is", "was", "or", "and", "preferably", "ideally", "such", "as", "like", "of", "with", "if", "you",
        "can", "possible", "variety", "type", "kind", "style", "please", "my", "favorite", "favourite", "works", "best", "too", "also", "only", "just", "what",
        "here", "for", "this", "brand", "fat", "any", "good", "quality", "organic", "fresh"
    ]
    /// Most kinds read of one line.
    static let maximumKinds = 4
    /// Most tails read of one line.
    static let maximumTails = 6
    /// A weight or a nutrition figure: such a tail says no kind.
    private static let figure = #"^\d+(?:[.,]\d+)?(?:g|kg|mg|oz|lb|lbs|ml|l|cal|cals|kcal|kj|p|c|f)?$"#

    /// The kinds written after `name` in `line` that the name does not say, in order.
    static func said(in line: String, name: String) -> [String] {
        let named = Set(FoodWordStem.letters(of: name).map(FoodWordStem.of))
        let tails = tails(of: line).prefix(maximumTails)
        let found = tails.flatMap { kinds(of: $0, named: named) }
        var seen: Set<String> = []
        return Array(found.filter { seen.insert($0).inserted && !Set(words(of: $0).map(FoodWordStem.of)).isSubset(of: named) }.prefix(maximumKinds))
    }

    /// Whether `name`, a row's, says `kind`, in one of the ways USDA says it.
    static func says(_ kind: String, name: String) -> Bool {
        let stems = FoodWordStem.stems(in: name)
        return sayings(of: kind).contains { Set(words(of: $0).map { FoodWordStem.of($0.filter { $0 != "%" }) }).isSubset(of: stems) }
    }

    /// The ways a kind is said by a row. FROZEN ENGLISH MATCHING INPUTS.
    static let otherSayings: [String: [String]] = [
        "nonfat": ["fat free", "skim"], "non fat": ["nonfat", "fat free"], "fat free": ["nonfat"], "0%": ["nonfat", "fat free"], "0% fat": ["nonfat", "fat free"],
        "skim": ["nonfat", "fat free"], "skimmed": ["skim", "nonfat"], "low fat": ["lowfat"], "light": ["reduced fat", "low fat", "lowfat", "lite"],
        "lite": ["light", "reduced fat", "low fat"], "1%": ["lowfat", "low fat"], "2%": ["reduced fat"], "whole wheat": ["whole grain"],
        "wholewheat": ["whole wheat", "whole grain"], "wholemeal": ["whole wheat", "whole grain"], "wholegrain": ["whole grain", "whole wheat"],
        "powdered": ["dry", "dried", "powder"], "dried": ["dry"], "ground": ["ground"], "smoked": ["lox"]
    ]

    /// The ways `kinds` are put in front of a food's name: as written, then the first in its other words.
    static func wordings(of kinds: [String]) -> [[String]] {
        guard let first = kinds.first else { return [] }
        return sayings(of: first).prefix(maximumKinds).map { saying in
            ([saying] + kinds.dropFirst()).map { $0.replacingOccurrences(of: "% fat", with: "%") }
        }
    }

    private static func sayings(of kind: String) -> [String] { [kind] + (otherSayings[kind] ?? []) }

    /// What a line writes in brackets, and behind its commas.
    static func tails(of line: String) -> [String] {
        let folded = LanguagePack.folded(line)
        var brackets: [String] = [], outside = "", inside = "", depth = 0
        for character in folded.prefix(RecipeWebImporter.maxImportedIngredientLineCharacters) {
            switch character {
            case "(", "[": depth += 1
            case ")", "]":
                depth = max(0, depth - 1)
                brackets.append(inside)
                inside = ""
            default: if depth > 0 { inside.append(character) } else { outside.append(character) }
            }
        }
        let commas = outside.replacingOccurrences(of: " - ", with: ",").replacingOccurrences(of: ";", with: ",").split(separator: ",").dropFirst().map(String.init)
        return commas + brackets.flatMap { $0.split(separator: ",").map(String.init) }
    }

    /// The kinds of one tail, or none when it says anything else.
    private static func kinds(of tail: String, named: Set<String>) -> [String] {
        let words = words(of: tail)
        guard !words.isEmpty, words.count <= RecipeFoodMatcher.maximumWords, !words.contains(where: isAFigure) else { return [] }
        var found: [String] = [], position = 0
        while position < words.count {
            let kind = kindsByLength.first { phrase in
                position + phrase.count <= words.count && Array(words[position..<(position + phrase.count)]) == phrase
            }
            if let kind {
                // Ground is a kind of meat; of anything else it is how it is cut.
                if kind != ["ground"] || !named.isDisjoint(with: RecipeFoodWords.animals) { found.append(kind.joined(separator: " ")) }
                position += kind.count
            } else if fillers.contains(words[position]) || isPreparation(words[position]) || named.contains(FoodWordStem.of(words[position])) {
                position += 1
            } else {
                return []
            }
        }
        return found
    }

    static func isAFigure(_ word: String) -> Bool { word.range(of: figure, options: .regularExpression) != nil }

    static func isPreparation(_ word: String) -> Bool {
        RecipeFoodWords.descriptors.contains(word) || RecipeFoodState(rawValue: word) != nil || word == "minced"
    }

    static func words(of text: String) -> [String] {
        text.split { !$0.isLetter && !$0.isNumber && $0 != "%" }.map(String.init)
    }

    /// ``kinds`` as words, the longest first.
    private static let kindsByLength: [[String]] = kinds.map { words(of: $0) }.sorted { $0.count > $1.count }
}
