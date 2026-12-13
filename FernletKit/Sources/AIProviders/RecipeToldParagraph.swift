// RecipeToldParagraph.swift
// AIProviders
//
// A whole recipe told in one paragraph with no line break (2026-12-13): "Gran's rice pudding: bring 1 litre milk to the
// boil. Add 120 g rice and simmer 45 minutes. Stir in 100 g sugar …". Cut before each amount, as a run-on list is, the
// verb before it became a food or the food was lost in the step. Here the sentences stay whole as the method, and the
// foods their verbs take stand above them as the list, under the headings every reader knows.
//
// Only a text that is one line, names its dish first, has no heading, number or list of its own, and takes measured foods
// in two sentences or more. Every word is a FROZEN matching input: `LocalizationBoundaryTests.frozenRecipeNarrative` pins
// them.

import Foundation
import FernletDomainModel

/// Reads a recipe told in one paragraph. See the file header.
nonisolated enum RecipeToldParagraph {
    /// Fewest sentences that take a measured food.
    static let fewestTaking = 2
    /// Most words from a sentence's verb to its amount ("pon a hervir 1 litro").
    private static let mostLeadWords = 3
    /// Most foods one sentence takes: more are a list.
    private static let mostFoods = 2
    /// A dish's name, the mark behind it, and the sentence that follows.
    static let named = #"^([^.!?:]{3,80}?)(?::\s+|\s+[-–—]\s+|[.!]\s+|\s*[\p{Extended_Pictographic}][\p{Extended_Pictographic}\x{FE0F}\x{200D}]*\s+)(\p{L}.+)$"#
    /// Spanish words that end a food inside a sentence, as English ones do (`RecipeNarrative.stopWords`).
    static let foodEnds = #"\s+(?:y|con|en|hasta|durante|por|para|al|a\s+fuego)\s+"#

    /// `text` as its name, its foods and its sentences, under headings; nil for any other text.
    static func lines(of text: String, languages: InputLanguages) -> [String]? {
        let plain = RecipeLineText.line(text)
        guard plain.count <= RecipeMethodSteps.maxCharacters, let found = RecipeLineText.groups(named, in: plain), let name = found[1]?.trimmingCharacters(in: .whitespaces), let told = found[2],
              RecipeNameLine.isTitle(name), !RecipeWebImporter.startsWithAmount(name), opensVerb(told), RecipeSectionHeadings.reading(of: name) == nil else { return nil }
        let sentences = RecipeMethodSteps.sentences(told)
        guard sentences.count > fewestTaking, !sentences.contains(where: { RecipeWebImporter.startsWithAmount($0) || RecipeSectionHeadings.reading(of: $0) != nil || PastedRecipeReader.numberedStep($0) != nil }) else { return nil }
        let units = RecipePostCaption.unitWords(languages: languages)
        var foods: [String] = []
        var taking = 0
        for sentence in sentences.prefix(RecipeWebImporter.maxImportedSteps) {
            let own = Self.foods(of: sentence, languages: languages)
            guard own.count <= mostFoods else { return nil }
            if takes(sentence, units: units), !own.isEmpty { taking += 1 }
            foods += own
        }
        guard taking >= fewestTaking else { return nil }
        return [name, RecipePartsReader.ingredientsHeadingLine] + foods + [RecipePartsReader.stepsHeadingLine] + sentences
    }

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
