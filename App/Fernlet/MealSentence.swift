import Foundation
import FernletDomainModel

/// Whether what was typed into Log meal's "What did you eat?" reads as a meal described in words
/// ("2 eggs and toast") rather than one food to look up ("greek yogurt").
///
/// A described meal hides the catalog rows and Save says it builds the meal (owner, 2026-11-29): the
/// rows searched the sentence as one food, so "2 eggs and toast" listed products that only shared a
/// word with it (French toast casserole bites), and they hid that Save reads the whole sentence through
/// `MealResolutionService`. A dish whose name carries a joiner ("mac and cheese") still reads as a
/// sentence here; Save's whole-description probe binds it as one catalog row before anything splits it.
///
/// The split is ``MealItemSplitter``'s, the one the resolver uses, so a Spanish "y" or "con" counts
/// while Spanish is active and "burger with 2 patties" stays one food.
///
/// A comma inside a catalog row's own name ("Chicken breast, roasted", "Milk, whole") does not make
/// a sentence (owner, 2026-11-30): when the text has a comma and is, case and punctuation aside, the
/// name of a row the catalog holds, it is that one food. Change selection on such a row put its name
/// back in the field, and the comma split it into two foods, so the rows never came back. The rule
/// is commas only: "mac and cheese" still reads as a sentence, and "eggs, toast" names no row.
nonisolated enum MealSentence {
    /// A leading amount ("2 eggs", "1.5 cups rice", "1/2 avocado"), but not a digit that is part of
    /// the food's name ("2% milk", "7up"): the digits must be followed by a space and then a word.
    private static let leadingAmount = #"^\d+(?:[.,/]\d+)?\s+\p{L}"#

    /// True when `text` names more than one food, or opens with an amount.
    ///
    /// `isCatalogName` answers whether a text (already normalized by `FoodItemSearch.normalized`) is
    /// a catalog row's whole name. It is asked only for a text that splits and has a comma, so a
    /// plain word costs no lookup.
    static func describesMeal(
        _ text: String, languages: InputLanguages = .current, isCatalogName: (String) -> Bool = { _ in false }
    ) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.range(of: leadingAmount, options: .regularExpression) != nil { return true }
        guard MealItemSplitter.items(from: trimmed, languages: languages).count > 1 else { return false }
        return !(trimmed.contains(",") && isCatalogName(FoodItemSearch.normalized(trimmed)))
    }
}
