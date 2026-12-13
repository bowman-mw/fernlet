// RecipeTerseMethod.swift
// AIProviders
//
// A method in a cook's own shorthand under a list, with no heading over it (2026-12-13): "Fry the paste" / "Chicken in, coat"
// / "Beans 4 mins", "mash, leave chunky", "250 oven. melt butter …", or numbered with bare figures ("4 Beer, scrape
// bottom"). Only its first line reads as an instruction, so the others were foods: four beers and 250 ovens.
//
// Where a blank line parts the list from lines that open as a method does and hold no list of their own, the method's
// heading is put between them. Its words are FROZEN matching inputs: `LocalizationBoundaryTests.frozenRecipeTerseMethod`.

import Foundation
import FernletDomainModel

/// Heads a method written in shorthand. See the file header.
nonisolated enum RecipeTerseMethod {
    /// Fewest amounts above the method for them to be the list.
    static let fewestAmounts = 2
    /// Fewest lines numbered with bare figures, and of those that tell the cook something, for them to be steps.
    static let fewestNumbered = 3
    static let fewestTold = 2
    /// Most words of a line that is verbs and how far to take them ("mash leave chunky").
    static let mostWords = 14

    /// A bare figure before a step. FROZEN.
    static let bareNumber = #"^(\d{1,2})\s+(?=\p{L})"#
    /// A time inside a step. FROZEN.
    static let time = #"\b\d{1,3}(?:\s*[-–]\s*\d{1,3})?\s*(?:more\s+)?(?:mins?|minutes?|hrs?|hours?|secs?|seconds?)\b"#
    /// How such a line starts with the oven. FROZEN.
    static let oven = #"^\W*(?:[1-5]\d{2}\s*(?:°|º|degrees?|deg)?\s*[fc]?\s+oven\b|oven\s+(?:to\s+|at\s+|on\s+)?[1-5]\d{2}\b)"#

    /// Words behind a line's first verb that say how far it goes ("Fry paste in a spoon of the oil until it splits"). FROZEN.
    static let goesOn: Set<String> = ["until", "till", "til", "in", "into", "over", "then", "microwave"]

    /// `lines` with the method's heading before a method in shorthand, its bare figures written as a step's.
    static func headed(_ lines: [RecipeTextPreparation.Line], languages: InputLanguages) -> [RecipeTextPreparation.Line] {
        let readings = lines.map { $0.isBlank || $0.isNote ? nil : RecipeSectionHeadings.reading(of: $0.text) }
        guard !readings.contains(where: { $0?.kind == .steps }), let last = lines.lastIndex(where: { isListed($0, languages: languages) }) else { return lines }
        if let numbered = numberedHeaded(lines, languages: languages) { return numbered }
        let above = lines[...last].filter { isListed($0, languages: languages) }.count
        guard above >= fewestAmounts, let blank = lines[last...].firstIndex(where: \.isBlank), !lines[blank...].contains(where: { $0.text.hasSuffix(":") || $0.isDecorated }),
              let start = lines.indices.first(where: { $0 > blank && lines[$0 - 1].isBlank && !lines[$0].isBlank && !lines[$0].isNote && opens(lines[$0].text) }),
              lines[start...].contains(where: isShorthand), !lines[start...].contains(where: { RecipeLineText.has(RecipeTextPreparation.servingHeading, in: LanguagePack.folded($0.text)) }) else { return lines }
        return Array(lines[..<start]) + [RecipeTextPreparation.Line(text: RecipePartsReader.stepsHeadingLine)] + Array(lines[start...])
    }

    /// Whether a line of the method would be read as a food or a note: it opens on no instruction and ends no sentence.
    private static func isShorthand(_ line: RecipeTextPreparation.Line) -> Bool {
        guard !line.isBlank, !line.isNote, line.text.contains(" ") || line.text.first?.isLetter ?? false, !RecipeLineNoise.isRequest(line.text), !RecipeLineNoise.isMacros(line.text), !RecipeCardLines.isServingsLine(line.text) else { return false }
        return !RecipeLineKind.isInstruction(line.text) && !PastedRecipeReader.readsAsMethod(line.text) && !RecipeLineKind.endsAsSentence(line.text) || RecipeLineText.has(oven, in: line.text)
    }

    /// Whether a line is a food of the list with its amount, and no step that opens on a figure.
    private static func isListed(_ line: RecipeTextPreparation.Line, languages: InputLanguages) -> Bool {
        !line.isBlank && !line.isNote && !RecipeLineText.has(oven, in: line.text) && RecipeMethodSteps.isListLine(PastedRecipeReader.amountFirst(line.text, languages: languages, isIngredient: true), languages: languages)
    }

    /// Whether a line opens a method: an instruction, the oven's heat, or a verb with another verb or a full stop behind it.
    static func opens(_ text: String) -> Bool {
        if RecipeLineNoise.isRequest(text) { return false }
        if RecipeLineKind.isInstruction(text) || RecipeLineText.has(oven, in: text) || RecipeLineNoise.isHeat(text) { return true }
        let words = LanguagePack.folded(text).split { !$0.isLetter && $0 != "-" }.prefix(mostWords + 1).map(String.init)
        guard let first = words.first, words.count >= 2, words.count <= mostWords, RecipeLineKind.cookingVerbs.union(RecipeLineKind.instructionVerbs).union(["mash"]).contains(first),
              !RecipeLineText.has(RecipeMethodSteps.servedLast, in: text) else { return false }
        return RecipeLineText.has(#"^\W*\p{L}+[.]\s"#, in: text) || (words[1] != RecipeLineKind.measureJoiner && words.dropFirst().contains { RecipeLineKind.plainVerbs.contains($0) || goesOn.contains($0) })
    }

    /// `lines` with a run "1 Brown turkey …", "2 Onions + peppers, 8 min", … behind the list as numbered steps under the
    /// method's heading; nil when there is none.
    private static func numberedHeaded(_ lines: [RecipeTextPreparation.Line], languages: InputLanguages) -> [RecipeTextPreparation.Line]? {
        guard let start = lines.indices.first(where: { $0 > 0 && lines[$0 - 1].isBlank && number(lines[$0].text) == 1 }),
              lines[..<start].filter({ isListed($0, languages: languages) }).count >= fewestAmounts else { return nil }
        var run: [Int] = []
        // R2: one pass, ended at the first line that does not count on.
        for index in lines.indices[start...] where !lines[index].isBlank {
            guard number(lines[index].text) == run.count + 1 else { break }
            run.append(index)
        }
        let told = run.filter { index in
            let step = RecipeLineText.replacing(bareNumber, in: lines[index].text, with: "")
            return RecipeLineKind.isInstruction(step) || RecipeLineText.has(time, in: step) || LanguagePack.folded(step).split { !$0.isLetter }.dropFirst().contains { RecipeLineKind.plainVerbs.contains(String($0)) || $0 == "scrape" }
        }
        guard run.count >= fewestNumbered, told.count >= fewestTold, told.count * 2 >= run.count, let end = run.last, !lines[(end + 1)...].contains(where: { isListed($0, languages: languages) }) else { return nil }
        var headed = lines
        for index in run { headed[index].text = RecipeLineText.replacing(bareNumber, in: lines[index].text, with: "$1. ") }
        headed.insert(RecipeTextPreparation.Line(text: RecipePartsReader.stepsHeadingLine), at: start)
        return headed
    }

    private static func number(_ text: String) -> Int? {
        RecipeLineText.groups(bareNumber, in: text)?[1].flatMap(Int.init)
    }
}
