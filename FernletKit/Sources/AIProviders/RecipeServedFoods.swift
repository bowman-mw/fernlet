// RecipeServedFoods.swift
// AIProviders
//
// The foods a list ends on that go to the table with the dish (2026-12-13): "Flatbreads, pickles and hot sauce to serve",
// "Toasted sesame seeds and sliced spring onion, to finish". They were one food, the first, or a step. What they are for
// says that each piece is a food, so any words may name one; a piece of preparation alone stays with the food before it.
//
// Its words are FROZEN matching inputs: `LocalizationBoundaryTests.frozenRecipeServedFoods`.

import Foundation
import FernletDomainModel

/// Cuts a line of foods that are served with the dish. See the file header.
nonisolated enum RecipeServedFoods {
    /// What the foods are for, at the line's end.
    static let purpose = #"\s*,?\s*(?:\(\s*)?\b(?:for\s+(?:the\s+)?(?:serving|garnish(?:ing)?|topping|decoration|decorating|table)|to\s+(?:serve|finish|garnish|top|decorate)|para\s+(?:servir|decorar|acompanar))(?:\s*\)|\s*\(optional\)|,?\s+optional)?\W*$"#
    /// What a line of foods holds no word of: one says what is done, or goes on about one food.
    static let excluded: Set<String> = ["or", "if", "then", "until", "with", "plus", "extra", "more", "from", "than", "the", "your", "it", "o", "con", "mas"]
    /// Most foods of one line, and most words of one.
    static let mostFoods = 8
    static let mostWords = 5

    /// Each food of `line`, the last with what they are for; nil for any line that is no such list.
    static func shares(of line: String) -> [String]? {
        guard line.count <= RecipeCardLines.maxCharacters, let end = RecipeLineText.range(of: purpose, in: line, caseless: true) else { return nil }
        let body = String(line[..<end.lowerBound])
        let folded = LanguagePack.folded(body)
        guard !body.contains(where: { $0.isNumber || ":.!?()½¼¾⅓⅔".contains($0) }), !RecipeLineSeveral.compounds.contains(where: { folded.contains($0) }),
              !folded.split(whereSeparator: { !$0.isLetter }).contains(where: { excluded.contains(String($0)) }) else { return nil }
        var foods: [String] = []
        for piece in RecipeLineSeveral.list(body).prefix(mostFoods + 1) {
            if isPreparation(piece), let last = foods.indices.last { foods[last] += ", " + piece } else { foods.append(piece) }
        }
        guard foods.count >= 2, foods.count <= mostFoods, foods.allSatisfy({ PastedRecipeReader.wordCount($0) <= mostWords && !opensOtherwise($0) }) else { return nil }
        foods[foods.count - 1] += line[end]
        return foods
    }

    /// Whether a piece only says how the food before it is cut or cooked ("roughly chopped").
    private static func isPreparation(_ piece: String) -> Bool {
        LanguagePack.folded(piece).split { !$0.isLetter }.map(String.init).allSatisfy { RecipeLineFoods.preparation.contains($0) || RecipeLineFoods.adverbs.contains($0) }
    }

    /// Whether a piece opens as a note or an instruction.
    private static func opensOtherwise(_ piece: String) -> Bool {
        let first = LanguagePack.folded(piece).split { !$0.isLetter }.first.map(String.init) ?? ""
        return RecipeLineSeveral.noteOpeners.contains(first) || (RecipeLineKind.plainVerbs.contains(first) && !RecipeLineKind.foodVerbs.contains(first))
    }
}
