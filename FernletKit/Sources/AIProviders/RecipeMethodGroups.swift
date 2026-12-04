// RecipeMethodGroups.swift
// AIProviders
//
// The stretches a method is written in, each under a name of its own ("Sponge", "To assemble"). A method keeps
// the order it is written in (2026-12-03): its steps go to the parts of the list only when every name over them is a
// part's, the parts come in that order, and nothing stands before the first. Any other method is the dish's, whole,
// each name in front of the step it opens.

import Foundation
import FernletDomainModel

/// The named stretches of a method. See the file header.
nonisolated enum RecipeMethodGroups {
    /// Whether the line at `index` of a method names a stretch of it with no colon: a short line that ends nothing,
    /// between whole sentences.
    static func isName(at index: Int, in lines: [String]) -> Bool {
        let line = lines[index]
        guard !RecipeLineText.isNote(line), line.first?.isUppercase ?? false, line.last?.isLetter ?? false,
              PastedRecipeReader.wordCount(line) <= RecipeBareHeadings.maxWords, !line.contains(where: { $0.isNumber || ",;/".contains($0) }),
              let next = lines[(index + 1)...].first(where: { !RecipeLineText.isNote($0) }), isWhole(next) else { return false }
        guard let before = lines[..<index].last(where: { !RecipeLineText.isNote($0) }) else { return true }
        return before.hasSuffix(":") || isWhole(before)
    }

    /// Whether a line is a step and no name: numbered, or a sentence with its end.
    private static func isWhole(_ line: String) -> Bool {
        PastedRecipeReader.numberedStep(line) != nil || line.last.map { ".!?)".contains($0) } ?? false
    }

    /// Whether the steps of `method`, the lines behind a text's steps heading, may go to the parts `titles` names.
    static func followsParts(_ method: [String], titles: [String], languages: InputLanguages) -> Bool {
        let keys = titles.map { LanguagePack.folded($0) }
        var last = -1
        var isFinishing = false
        for (index, line) in method.enumerated() {
            let kind = RecipeLineKind(line, languages: languages)
            if kind == .note || kind == .stepsHeading { continue }
            let isEnding = RecipeLineText.has(RecipeTextSplit.finishing, in: line)
            let title = RecipePartsReader.partHeadingTitle(line, kind: kind) ?? (isEnding || isName(at: index, in: method) ? line : nil)
            guard let title else {
                // A step before the first name is the dish's.
                if last < 0 { return false }
                continue
            }
            if isEnding, last >= 0 { isFinishing = true; continue }
            guard !isFinishing, let part = keys.firstIndex(of: LanguagePack.folded(title)), part > last, keys.filter({ $0 == keys[part] }).count == 1 else { return false }
            last = part
        }
        return last >= 0
    }

    /// `method` with each bare name ending in a colon, as the readers know one.
    static func named(_ method: [String]) -> [String] {
        method.indices.map { isName(at: $0, in: method) ? method[$0] + ":" : method[$0] }
    }

    // MARK: - A method with no heading over it

    /// `lines` with the method's heading over the first name behind the list, when a text heads its steps only by names:
    /// a short line with a blank one before it and an instruction behind, over no more amounts, and another such name
    /// below or a word parts are named by.
    static func opened(_ lines: [RecipeTextPreparation.Line], languages: InputLanguages) -> [RecipeTextPreparation.Line] {
        let stretches = lines.indices.filter { opensStretch($0, in: lines) }
        guard !stretches.isEmpty, !lines.contains(where: { !$0.isNote && RecipeSectionHeadings.reading(of: $0.text)?.kind == .steps }),
              let list = lines.lastIndex(where: { !$0.isBlank && !$0.isNote && RecipeLineKind($0.text, languages: languages) == .amount }) else { return lines }
        let names = stretches.filter { $0 > list }
        guard let first = names.first, names.count > 1 || RecipeBareHeadings.sectionWords.contains(RecipeBareHeadings.key(lines[first].text)),
              !lines[list..<first].contains(where: { !$0.isNote && (RecipeLineKind.isInstruction($0.text) || PastedRecipeReader.numberedStep($0.text) != nil) }) else { return lines }
        return Array(lines[..<first]) + [RecipeTextPreparation.Line(text: RecipePartsReader.stepsHeadingLine)] + Array(lines[first...])
    }

    /// Whether the line at `index` stands alone over an instruction.
    private static func opensStretch(_ index: Int, in lines: [RecipeTextPreparation.Line]) -> Bool {
        let line = lines[index]
        guard index > 0, !line.isBlank, !line.isNote, !line.isBulleted, lines[index - 1].isBlank, line.text.first?.isUppercase ?? false, line.text.last.map({ $0.isLetter || $0 == ":" }) ?? false,
              PastedRecipeReader.wordCount(line.text) <= RecipeBareHeadings.maxWords, !line.text.contains(where: { $0.isNumber || ",;/".contains($0) }),
              let next = lines[(index + 1)...].first(where: { !$0.isBlank && !$0.isNote }) else { return false }
        return RecipeSectionHeadings.reading(of: line.text) == nil && RecipeLineKind.isInstruction(next.text) && next.text.hasSuffix(".")
    }
}
