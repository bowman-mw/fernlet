// TranslatedRecipeReading.swift
// AIProviders
//
// A reading made from a translated recipe's English, put back beside what was written (owner picks
// 2026-12-02): each ingredient line quotes its original and carries its doubt, and the name and steps
// are in the app's language. The matcher still reads the English.

import Foundation
import FernletDomainModel

extension TranslatedRecipeText {
    /// `draft`, read from ``english``, with the way back. A step the on-device model reworded, so that
    /// no line matches it, is shown as the model wrote it in an English app; in another language the
    /// line-by-line reader's steps are used, every one of which is a line.
    nonisolated public func applied(to draft: PastedRecipeDraft) -> PastedRecipeDraft {
        var applied = draft
        applied.ingredients = draft.ingredients.map(quoting)
        applied.steps = shownSteps(draft.steps)
        applied.name = shownName(draft.name)
        applied.notes = draft.notes.split(whereSeparator: \.isNewline).map { shown(String($0)) }.joined(separator: "\n")
        applied.translation = .translated(self)
        return applied
    }

    /// `reading`, read from ``english`` (or from pictures in English), with the way back.
    nonisolated public func applied(to reading: RecipePartsReading) -> RecipePartsReading {
        var applied = reading
        for index in applied.parts.indices {
            for line in applied.parts[index].lines.indices {
                applied.parts[index].lines[line].line = quoting(applied.parts[index].lines[line].line)
            }
            applied.parts[index].steps = applied.parts[index].steps.map(shown)
            applied.parts[index].title = applied.parts[index].title.map(shownTitle)
        }
        applied.dishTitle = reading.dishTitle.map(shownTitle)
        applied.dishSteps = reading.dishSteps.map(shown)
        applied.dishNotes = reading.dishNotes.split(whereSeparator: \.isNewline).map { shown(String($0)) }.joined(separator: "\n")
        applied.translation = .translated(self)
        return applied
    }

    /// A page's own draft, whose lines these are in order: the name, the ingredients, the steps.
    nonisolated func draft(from draft: PastedRecipeDraft) -> PastedRecipeDraft {
        guard lines.count == 1 + draft.ingredients.count + draft.steps.count else { return draft }
        var translated = draft
        translated.name = lines[0].display
        translated.ingredients = zip(draft.ingredients, lines.dropFirst()).flatMap { _, line in
            SharedRecipePageReader.ingredientLines(line.english).map { share in
                var read = share
                read.written = line.original
                read.isDoubted = line.isToCheck || share.isDoubted
                return read
            }
        }
        translated.steps = lines.suffix(draft.steps.count).map(\.display)
        translated.translation = .translated(self)
        return translated
    }

    /// `line` quoting what was written. A line the model reworded past recognition has no original to
    /// quote, so it is one to check.
    nonisolated private func quoting(_ line: PastedIngredientLine) -> PastedIngredientLine {
        var quoted = line
        guard let found = self.line(readAs: line.original) else {
            quoted.isDoubted = true
            return quoted
        }
        quoted.written = found.original
        quoted.isDoubted = found.isToCheck || line.isDoubted
        return quoted
    }

    nonisolated private func shown(_ english: String) -> String {
        line(readAs: english).map { Self.unnumbered($0.display) } ?? english
    }

    nonisolated private func shownSteps(_ steps: [String]) -> [String] {
        guard plan.readsInAnotherLanguage, steps.contains(where: { line(readAs: $0) == nil }) else { return Self.once(steps.map(shown)) }
        return Self.once((PastedRecipeReader.readLineByLine(english, languages: .englishOnly)?.steps ?? steps).map(shown))
    }

    /// `steps` without one shown again straight behind itself: two English steps cut where the writer's sentence was
    /// not ("10 min. Licuar …") both show the whole of it, which is written once.
    nonisolated static func once(_ steps: [String]) -> [String] {
        steps.enumerated().filter { $0.offset == 0 || $0.element != steps[$0.offset - 1] }.map(\.element)
    }

    /// The name in the app's language. One the model worded itself stands in an English app; in another
    /// language it gives way to the line-by-line reader's.
    nonisolated private func shownName(_ name: String) -> String {
        if let line = line(forEnglish: name) { return line.display }
        guard plan.readsInAnotherLanguage else { return name }
        return (PastedRecipeReader.readLineByLine(english, languages: .englishOnly)?.name).map(shown) ?? name
    }

    /// A part's title ("Walnut pesto", taken from "For the walnut pesto:") in the app's language.
    nonisolated private func shownTitle(_ title: String) -> String {
        if let line = line(forEnglish: title) { return line.display }
        guard plan.readsInAnotherLanguage else { return title }
        let wanted = LanguagePack.folded(title)
        let heading = lines.first { $0.english.hasSuffix(":") && LanguagePack.folded($0.english).contains(wanted) }
        guard let heading else { return title }
        var shown = heading.display.trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        if let opener = RecipePartsReader.headingOpeners.first(where: { shown.lowercased().hasPrefix($0) }) {
            shown = String(shown.dropFirst(opener.count))
        }
        return shown.prefix(1).uppercased() + shown.dropFirst()
    }
}
