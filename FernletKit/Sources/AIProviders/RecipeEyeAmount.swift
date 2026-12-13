// RecipeEyeAmount.swift
// AIProviders
//
// Amounts by eye that no estimate was agreed for (2026-12-13): "a grating of nutmeg", "big spoonful yogurt", "a few
// grinds of pepper". `SubjectiveMeasure` reads the measures the owner gave a figure; any other was a short phrase to the
// readers, so a line that opened on one could name a second dish or a part, and its food was lost. Here such a line is an
// ingredient with no amount: its food is the words behind the measure, and nothing is weighed.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenSubjectiveMeasureWords` pins them.

import Foundation
import FernletDomainModel

/// Reads a line that opens on an amount by eye. See the file header.
nonisolated enum RecipeEyeAmount {
    /// How such a line counts or sizes its measure: what makes one with no "of" behind it an amount.
    static let lead = #"(?:(?:an?|one|another|some|(?:a\s+)?few|a\s+couple(?:\s+of)?)\s+)?(?:(?:small|little|tiny|big|large|huge|generous|good|heaped|heaping|level|scant|light|fine)\s+)?"#
    /// The measures no estimate was agreed for.
    static let measures = #"(?:spoonfuls?|gratings?|scrapings?|grinds?|grindings?|twists?|shavings?|dustings?|scatterings?|smears?|slugs?|lumps?|blobs?)"#

    /// The food of a line that opens on one of ``measures`` ("a grating of nutmeg"), or nil for any other line. With no "of"
    /// behind it the measure needs a count or a size in front ("big spoonful yogurt"): "Grind pepper" is a step.
    static func food(of line: String) -> String? {
        guard line.first?.isLetter ?? false, PastedRecipeReader.looksLikeIngredient(line), !line.hasSuffix(":"),
              let found = RecipeLineText.groups("^(" + lead + ")" + measures + #"(\s+of)?\s+(?:the\s+)?(\p{L}.*)$"#, in: line), let food = found[3] else { return nil }
        let isCounted = !(found[1] ?? "").isEmpty
        return found[2] != nil || isCounted ? food : nil
    }

    /// Whether a line counts or sizes such a measure, so that it is an amount whatever stands around it.
    static func isCounted(_ line: String) -> Bool {
        food(of: line) != nil && !RecipeLineText.has("^" + measures, in: line)
    }

    /// Whether a line opens on any amount by eye, agreed or not, and so names a food: never a dish or a part.
    static func opens(_ line: String) -> Bool {
        if food(of: line) != nil { return true }
        guard let byEye = SubjectiveMeasure.reading(of: line) else { return false }
        return byEye.isCounted || RecipeLineText.has(#"^(?:\S+\s+){1,4}(?:of|de)\s"#, in: line)
    }
}
