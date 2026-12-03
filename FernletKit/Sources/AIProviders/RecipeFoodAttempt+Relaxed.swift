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
        for kept in Self.shortenings(of: words, dropping: RecipeFoodWords.besideAPick, knows: index.knows) where !dropsItsColour(words, kept: kept) {
            guard var found = worded(kept.joined(separator: " ")) ?? plainPick(kept) else { continue }
            found.isAnotherSize = words.contains { RecipeFoodWords.sizeChanging.contains($0) && !kept.contains($0) }
            found.words = kept
            return found
        }
        return pastaByItsShape(words)
    }

    /// The chocolate of its colour for what it is sold as: "white chocolate chips", "dark chocolate baking bar". A bar or a chunk of
    /// no colour is any chocolate, to check.
    func chocolate(_ words: [String]) -> RecipeFoodMatch? {
        guard let at = words.lastIndex(of: "chocolate"), at + 1 < words.count else { return nil }
        let forms = words[(at + 1)...].map(FoodWordStem.of), joined = words[..<at].joined(separator: " ").replacingOccurrences(of: "semi sweet", with: "semisweet")
        let before = joined.split(separator: " ").map(String.init), kinds = RecipeFoodWords.chocolateColours.union(RecipeFoodWords.chocolateKinds)
        let isColoured = before.contains(where: kinds.contains)
        guard forms.allSatisfy((isColoured ? RecipeFoodWords.chocolateForms : RecipeFoodWords.chocolatePieces).contains),
              forms.contains(where: { $0 != "baking" && $0 != "melting" }), !forms.contains("wafer") || forms.contains("baking") || forms.contains("melting"),
              before.allSatisfy({ kinds.contains($0) || RecipeFoodWords.descriptors.contains($0) || Double($0) != nil }),
              var found = asWritten(before + ["chocolate"]) ?? (isColoured ? packaged(before + ["chocolate"], inAnyAisle: true) : nil) else { return nil }
        found.words = before + ["chocolate"]
        return isColoured ? found : marked(found)
    }

    /// The dried food a powder is: "nonfat milk powder" is dry nonfat milk, by the owner's dry milk where its name says the
    /// other words. Never a whole class of foods ("cheese powder").
    func powdered(_ words: [String]) -> RecipeFoodMatch? {
        guard words.contains("powder"), words.count > 1 else { return nil }
        let named = words.filter { $0 != "powder" && $0 != "dry" && $0 != "dried" }.map { RecipeFoodWords.leanMilk.contains($0) ? "nonfat" : $0 }
        guard let head = named.last, !RecipeFoodWords.classWords.contains(FoodWordStem.of(head)) else { return nil }
        for base in [named] + Self.wholeMilkWords(named).suffix(1) {
            for said in ["dry", "dried"] {
                guard var found = worded(said + " " + head).flatMap({ Self.says(base, $0.item) ? $0 : nil }) ?? asWritten([said] + base),
                      RecipeRowState(name: found.item.name, category: found.item.category).isDried, Self.says(base, found.item) else { continue }
                found.words = [said] + base
                return found
            }
        }
        return nil
    }

    private static func says(_ words: [String], _ item: FoodItem) -> Bool {
        FoodWordStem.stems(in: item.name).isSuperset(of: words.map(FoodWordStem.of))
    }

    /// Whether words left out are the colour of a chocolate, which a row of chocolate that does not say it is not.
    static func dropsAChocolate(_ dropped: [String], item: FoodItem) -> Bool {
        let colours = dropped.filter(RecipeFoodWords.chocolateColours.contains)
        guard !colours.isEmpty else { return false }
        let said = FoodWordStem.stems(in: item.name)
        return said.contains("chocolate") && !said.isSuperset(of: colours)
    }

    /// Whether a colour left out makes another food: reference rows say it of the food ("white cake mix"), or a
    /// sauce is named by it ("white barbecue sauce").
    private func dropsItsColour(_ words: [String], kept: [String]) -> Bool {
        guard let last = kept.last.map(FoodWordStem.of) else { return false }
        let food = kept.filter { !RecipeFoodWords.descriptors.contains($0) && !RecipeFoodWords.shapes.contains(FoodWordStem.of($0)) }.map(FoodWordStem.of)
        return words.contains { word in
            guard !kept.contains(word), RecipeFoodWords.colours.contains(word) else { return false }
            if words.contains("chocolate") { return true }
            return RecipeFoodWords.colouredClasses.contains(last) || !index.rows(sayingAll: [FoodWordStem.of(word)] + food).isEmpty
        }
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
                RecipeFoodState(rawValue: $0) == nil
                    && (RecipeFoodWords.descriptors.contains($0) || RecipeFoodWords.spiceForms.contains($0) || index.documentCount(of: $0) > 0)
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
        if let found = withoutTail(words) ?? byBrand(words) ?? meat(words) { return marked(found) }
        let plain = words.filter { !RecipeFoodWords.descriptors.contains($0) }
        if !plain.isEmpty, plain.count < words.count, let found = packaged(plain, inAnyAisle: plain.count > 1) { return marked(found) }
        for kept in Self.shortenings(of: words, dropping: RecipeFoodWords.besideTheFood, knows: index.knows) {
            // "Brown sauce" is no sauce of any kind.
            if kept.count == 1, RecipeFoodWords.classWords.contains(FoodWordStem.of(kept[0])) { continue }
            if dropsItsColour(words, kept: kept) { continue }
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

    /// A meat or fish sold by weight whose product also says its part or how it is kept ("Turkey Breast Cutlets", "King Crab
    /// Legs").
    private func meat(_ words: [String]) -> RecipeFoodMatch? {
        guard request.isWeighed else { return nil }
        return RecipePackagedRanking(words: words, request: request, catalog: catalog, index: index, asMeat: true).best(inAnyAisle: false)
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
