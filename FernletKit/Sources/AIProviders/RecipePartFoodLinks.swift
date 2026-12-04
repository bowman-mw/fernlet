// RecipePartFoodLinks.swift
// AIProviders
//
// Which of the helper's links between a line and an earlier part are kept (2026-12-03). On the owner's posts all
// of them were wrong: the on-device model tied "2 tbsp butter", "1 cucumber" and "300 g pasta" to a part. A line
// that names a food by itself is that food, so its unsure link from the helper is dropped; a line that names none
// ("3 tbsp green sauce", "90 ml dill oil") keeps it. The rules' own links, sure or not, are never touched.

import Foundation
import FernletDomainModel
import FoodCatalog

extension RecipePartsReading {
    /// The reading without the helper's links on lines that name a food of `catalog` themselves. R2: one
    /// match per helper link, at most ``RecipePartHelperLinks/maxLinesSent``.
    nonisolated public func droppingHelperLinks(onFoodsOf catalog: FoodCatalog) -> RecipePartsReading {
        let rules = RecipePartLinker.proposals(for: parts)
        let lines = Dictionary(parts.flatMap(\.lines).map { ($0.id, $0.line) }, uniquingKeysWith: { kept, _ in kept })
        var kept = self
        kept.links = links.filter { link in
            guard !link.isSure, !rules.contains(where: { $0.lineID == link.lineID && $0.partID == link.partID }),
                  let line = lines[link.lineID] else { return true }
            return !Self.namesAFood(line, catalog: catalog)
        }
        return kept
    }

    /// Whether a line's own words, as written, are a catalog food: the owner's pick, their own food, or a reference
    /// row; never one found by leaving words out, nor a whole class of foods ("sauce"), nor a sauce or dough whose
    /// row says more than the line ("green sauce" on an enchilada sauce), nor one the owner's row only stands in for, which
    /// a part may make ("brown butter").
    private nonisolated static func namesAFood(_ line: PastedIngredientLine, catalog: FoodCatalog) -> Bool {
        let parsed = PastedRecipeReader.parsedLine(line)
            ?? ParsedIngredientLine(quantity: 1, unit: RecipeUnit.each.rawValue, name: line.food, unitReading: .bareCount)
        let words = RecipeFoodMatcher.contentWords(parsed.name)
        guard parsed.name.count >= FoodItemSearch.minimumQueryLength, let last = words.last,
              !(words.count == 1 && RecipeFoodWords.classWords.contains(FoodWordStem.of(last))),
              let found = RecipeFoodMatcher.match(
                PastedRecipeReader.foodRequest(for: parsed, name: parsed.name, line: line.original), catalog: catalog)
        else { return false }
        if RecipeFoodWording.entry(for: parsed.name)?.isToCheck == true { return false }
        if !found.isPlain, RecipeFoodWords.madeParts.contains(FoodWordStem.of(last)) { return false }
        return found.kind != .packaged && !found.isAdjusted
    }
}
