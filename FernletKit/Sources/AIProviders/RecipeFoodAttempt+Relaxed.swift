// RecipeFoodAttempt+Relaxed.swift
// AIProviders
//
// The last readings of a recipe line's food words (2026-12-03), after its own words, its spelling and its shape:
// an owner's word inside a longer name, a dry stock cube, a brand named beside its food, a colour or an origin
// left out, and at last a known word that is rare beside a near one ("white whine"). All are to check.

import Foundation
import FernletDomainModel
import FoodCatalog

nonisolated extension RecipeFoodAttempt {
    /// The owner's row for some of the words, the rest of which say how the food looks, is sold or where it is
    /// from: "whole black peppercorns" is the picked peppercorn.
    func pickedByFewerWords(_ words: [String]) -> RecipeFoodMatch? {
        for kept in Self.shortenings(of: words, dropping: RecipeFoodWords.besideAPick, knows: index.knows) {
            guard var found = worded(kept.joined(separator: " ")) ?? plainPick(kept) else { continue }
            found.isAnotherSize = words.contains { RecipeFoodWords.sizeChanging.contains($0) && !kept.contains($0) }
            found.words = kept
            return found
        }
        return pastaByItsShape(words)
    }

    /// The row of a food's leaner kind for a label's word for it: "light mozzarella" is part skim, "lite cheddar" reduced
    /// fat, "fat free ricotta" nonfat.
    func leaner(_ words: [String]) -> RecipeFoodMatch? {
        let base = words.filter { !RecipeFoodWords.leanLabels.contains($0) && !["fat", "free", "0"].contains($0) && !RecipeFoodWords.descriptors.contains($0) }
        let isFree = (words.contains("fat") && words.contains("free")) || words.contains("0")
        guard !base.isEmpty, isFree || words.contains(where: RecipeFoodWords.leanLabels.contains) else { return nil }
        for kind in isFree ? RecipeFoodWords.freeKinds : RecipeFoodWords.leanKinds {
            guard var found = reference(kind + base, byMaker: false) else { continue }
            found.words = kind + base
            return found
        }
        return nil
    }

    /// The owner's pasta for "rigatoni noodles", whose last word only says it is pasta.
    private func pastaByItsShape(_ words: [String]) -> RecipeFoodMatch? {
        guard words.count > 1, let last = words.last.map(FoodWordStem.of), last == "noodle" || last == "pasta",
              var found = worded(words.dropLast().joined(separator: " ")), found.item.category.localizedCaseInsensitiveContains("pasta") else { return nil }
        found.words = Array(words.dropLast())
        return found
    }

    /// The row of the words with one that says how the food was prepared put in full: "powder sugar" is powdered sugar.
    func asPrepared(_ words: [String]) -> RecipeFoodMatch? {
        for position in words.indices.dropLast() {
            let word = words[position]
            guard let full = [word + "ed", word + "d"].first(where: {
                RecipeFoodState(rawValue: $0) == nil && (RecipeFoodWords.descriptors.contains($0) || RecipeFoodWords.spiceForms.contains($0))
            }) else { continue }
            let said = Array(words[..<position]) + [full] + Array(words[(position + 1)...])
            guard var found = asWritten(said) else { continue }
            found.words = said
            return found
        }
        return nil
    }

    /// A stock cube, powder or pot: the dry bouillon of its kind, else the owner's row for a stock cube; never
    /// the broth it makes.
    func dryBroth(_ name: String) -> RecipeFoodMatch? {
        let words = RecipeFoodMatcher.contentWords(name)
        let stems = words.map(FoodWordStem.of)
        guard stems.contains(where: RecipeFoodWords.broths.contains),
              request.isDryBroth || stems.contains(where: RecipeFoodWords.dryBroths.contains) else { return nil }
        if let exact = worded(name) ?? worded(name + " cube"), RecipeRowState(name: exact.item.name, category: exact.item.category).isDried {
            return exact
        }
        let kind = words.filter { !RecipeFoodWords.broths.contains(FoodWordStem.of($0)) && !RecipeFoodWords.dryBroths.contains(FoodWordStem.of($0)) }
        if let found = reference(kind + ["bouillon"]), RecipeRowState(name: found.item.name, category: found.item.category).isDried {
            return marked(found)
        }
        return worded("stock cube").map(marked)
    }

    /// `words` with what is left when nothing else names a food.
    func relaxed(_ words: [String]) -> RecipeFoodMatch? {
        if let found = withoutTail(words) ?? byBrand(words) { return marked(found) }
        let plain = words.filter { !RecipeFoodWords.descriptors.contains($0) }
        if !plain.isEmpty, plain.count < words.count, let found = packaged(plain, inAnyAisle: plain.count > 1) { return marked(found) }
        for kept in Self.shortenings(of: words, dropping: RecipeFoodWords.besideTheFood, knows: index.knows) {
            // "Brown sauce" is no sauce of any kind.
            if kept.count == 1, RecipeFoodWords.classWords.contains(FoodWordStem.of(kept[0])) { continue }
            guard var found = asWritten(kept) ?? packaged(kept, inAnyAisle: false), found.statePenalty < RecipeRowState.conflict,
                  !contradicts(found.item, dropped: words.filter { !kept.contains($0) }) else { continue }
            found.words = kept
            return marked(found)
        }
        let spelled = words.map { RecipeFoodSpelling.variants[$0] ?? $0 }
        if spelled != words, var found = asWritten(spelled) {
            found.words = spelled
            return marked(found)
        }
        let rare = RecipeFoodSpelling.corrections(of: words, in: index, catalog: catalog, includingKnown: true)
        return firstMatch(of: rare) { asWritten($0) ?? withoutShape($0) }.map(marked)
    }

    /// The food without what it is kept in or comes with: "chipotle peppers in adobo", "kidney beans in chilli sauce".
    private func withoutTail(_ words: [String]) -> RecipeFoodMatch? {
        let tokens = FoodWordStem.words(in: request.name)
        guard let tail = tokens.firstIndex(where: { RecipeFoodWords.tailOpeners.contains($0) }), tail > 0 else { return nil }
        let kept = RecipeFoodMatcher.contentWords(tokens[..<tail].joined(separator: " "))
        guard !kept.isEmpty, kept.count < words.count else { return nil }
        return asWritten(kept) ?? packaged(kept, inAnyAisle: false)
    }

    /// A packaged product named by the words that are food, whose maker's field says the others ("Rao's marinara").
    private func byBrand(_ words: [String]) -> RecipeFoodMatch? {
        let brand = words.filter { !index.knows($0) }
        let food = words.filter(index.knows)
        guard !brand.isEmpty, !food.isEmpty else { return nil }
        return RecipePackagedRanking(
            words: food, request: request, catalog: catalog, index: index, brand: Set(brand.map(FoodWordStem.of))).best(inAnyAisle: true)
    }
}
