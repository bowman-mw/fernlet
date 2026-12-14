// RecipeToldParagraph.swift
// AIProviders
//
// What a recipe told in sentences is read by (2026-12-13): how a text names itself before it tells ("Gran's rice pudding:
// bring …"), what ends a food in a Spanish sentence, and the measured foods that only a sentence behind a list states
// ("… Add 120 g rice and simmer"). The telling itself is read by `RecipeToldText`.
//
// Every word is a FROZEN matching input: `LocalizationBoundaryTests.frozenRecipeNarrative` pins them.

import Foundation
import FernletDomainModel

/// Reads a recipe told in one paragraph. See the file header.
nonisolated enum RecipeToldParagraph {
    /// Most words from a sentence's verb to its amount ("pon a hervir 1 litro").
    private static let mostLeadWords = 3
    /// A dish's name, the mark behind it, and the sentence that follows.
    static let named = #"^([^.!?:]{3,80}?)(?::\s+|\s+[-–—]\s+|[.!]\s+|\s*[\p{Extended_Pictographic}][\p{Extended_Pictographic}\x{FE0F}\x{200D}]*\s+)(\p{L}.+)$"#
    /// Spanish words that end a food inside a sentence, as English ones do (`RecipeNarrative.stopWords`).
    static let foodEnds = #"\s+(?:y|con|en|hasta|durante|por|para|al|a\s+fuego)\s+"#

    /// Whether a sentence opens on a verb that tells the cook to do something.
    private static func opensVerb(_ sentence: String) -> Bool {
        let word = LanguagePack.folded(String(sentence.prefix { $0.isLetter }))
        return RecipeLineKind.cookingVerbs.contains(word) || RecipeLineKind.plainVerbs.contains(word) || RecipeLineKind.instructionVerbs.contains(word)
    }

    /// Whether a sentence opens on its verb and a measured amount straight behind it.
    private static func takes(_ sentence: String, units: Set<String>) -> Bool {
        guard opensVerb(sentence) else { return false }
        let tokens = sentence.split(separator: " ").prefix(RecipePostCaption.maxTokens).map(String.init)
        return RecipePostCaption.amountStarts(tokens).contains { (1...mostLeadWords).contains($0) && RecipePostCaption.isMeasured(tokens, at: $0, units: units) }
    }

    /// The foods a sentence states an amount of, each a line of its own; not what it takes of one already there ("2 tbsp of
    /// the sugar").
    private static func foods(of sentence: String, languages: InputLanguages) -> [String] {
        let cut = languages.languages.contains(.spanish) ? RecipeLineText.replacing(foodEnds, in: sentence, with: " , ") : sentence
        return RecipeNarrative.ingredients(in: cut, languages: languages).filter { !RecipeLineText.has(#"\b(?:of\s+(?:the|it|this)|del|de\s+(?:la|los|las))\b"#, in: $0) }
    }

    /// `lines`, a list and the sentences behind it, with a measured food that only a sentence states ("… Add 120 g rice and
    /// simmer") put at the list's end; the sentence stays whole. A food the list names is none.
    static func withTakenFoods(_ lines: [String], languages: InputLanguages) -> [String] {
        guard let last = lines.lastIndex(where: { RecipeWebImporter.startsWithAmount($0) && !RecipeLineNoise.isHeat($0) && !RecipeLineNoise.isTime($0) }), last + 1 < lines.count else { return lines }
        let units = RecipePostCaption.unitWords(languages: languages)
        var named = RecipePartLinker.forms(lines[...last].flatMap { RecipePartLinker.contentWords($0) })
        var foods: [String] = []
        for sentence in lines[(last + 1)...].flatMap({ RecipeMethodSteps.sentences($0) }) where takes(sentence, units: units) {
            for food in self.foods(of: sentence, languages: languages) {
                let words = RecipePartLinker.contentWords(food)
                guard !words.isEmpty, !words.contains(where: { RecipePartLinker.says(named, $0) }) else { continue }
                named.formUnion(RecipePartLinker.forms(words))
                foods.append(food)
            }
        }
        return Array(lines[...last]) + foods + Array(lines[(last + 1)...])
    }
}
