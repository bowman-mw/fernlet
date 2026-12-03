// RecipeRowState.swift
// AIProviders
//
// How a catalog row's name says the food is kept or cooked, held against what a recipe line says
// (2026-12-02): "1 tsp dried thyme" is the dried row and not the fresh herb, "500 g chicken thighs" the
// raw meat and not the breaded one, "1 can black beans" the canned row.

import Foundation
import FernletDomainModel

/// The state a row's name and category say.
nonisolated struct RecipeRowState: Equatable {
    /// What kind of food the row is filed as, which decides its state when the line says none.
    enum Family: Equatable {
        case meat, curedMeat, produce, egg, spice, soup, legume, other
    }

    /// The penalty from which a row is the food in another state than the line says.
    static let conflict = 3

    let family: Family
    let isCooked: Bool
    /// The name says the word "cooked" itself: rice, quinoa, beans, measured dry as often as not.
    let saysCooked: Bool
    let isUncooked: Bool
    let isDried: Bool
    let isCanned: Bool
    let isFrozen: Bool
    let isFresh: Bool
    let isDrained: Bool
    /// A nut or seed, which is sold dried whether a line says so or not.
    let isNut: Bool
    /// Breaded, battered or sauced: the food with something on it.
    let isCoated: Bool
    /// A survey row of no one kind ("Blackeyed peas, NFS"), which is as it is eaten.
    let isUnspecified: Bool

    /// Whether food of this family is raw unless a line says otherwise.
    var isSoldRaw: Bool {
        switch family {
        case .meat, .curedMeat, .produce, .egg: true
        case .spice, .soup, .legume, .other: false
        }
    }

    /// Whether rows of this family lead by how plainly they are named.
    var isByPlainness: Bool {
        switch family {
        case .meat, .curedMeat, .produce, .egg, .soup: true
        case .spice, .legume, .other: false
        }
    }

    /// Reads a row's name and category.
    init(name: String, category: String) {
        let stems = Set(Self.stateWords(in: name).map(FoodWordStem.of))
        family = Self.family(ofCategory: category, stems: stems)
        isUncooked = !stems.isDisjoint(with: RecipeFoodWords.uncooked)
        // FNDDS's beans "from dried" are cooked; USDA's dry ones are "mature seeds, raw".
        let isFromDried = family == .legume && stems.isSuperset(of: ["from", "dried"])
        isCooked = !stems.isDisjoint(with: RecipeFoodWords.cooked) || isFromDried
        saysCooked = stems.contains("cooked")
        isDried = !stems.isDisjoint(with: RecipeFoodWords.dried) && !isFromDried
        isCanned = !stems.isDisjoint(with: RecipeFoodWords.canned)
        isFrozen = stems.contains("frozen")
        isFresh = stems.contains("fresh")
        isDrained = stems.contains("drained")
        isNut = FoodItemSearch.normalized(category).contains("nut and seed") && !stems.contains("coconut")
        isCoated = !stems.isDisjoint(with: RecipeFoodWords.coated)
        isUnspecified = stems.contains("nfs")
    }

    /// The words of `name`, without the "dry" of "dry roasted": how a nut is cooked, not a dry one.
    static func stateWords(in name: String) -> [String] {
        let words = FoodWordStem.words(in: name)
        return words.indices.filter { !(words[$0] == "dry" && $0 + 1 < words.count && words[$0 + 1].hasPrefix("roast")) }.map { words[$0] }
    }

    /// What kind of food a category files.
    static func family(ofCategory category: String, stems: Set<String>) -> Family {
        let normalized = FoodItemSearch.normalized(category)
        if RecipeFoodWords.spiceCategories.contains(normalized) { return .spice }
        if normalized.hasPrefix("soup") || normalized.contains("soups") { return .soup }
        if normalized.hasPrefix("legume") || normalized.contains("beans peas legumes") { return .legume }
        if normalized.contains("egg"), stems.contains("egg") { return .egg }
        if RecipeFoodWords.curedMeatCategories.contains(where: normalized.contains) { return .curedMeat }
        if RecipeFoodWords.meatCategories.contains(where: normalized.contains) { return .meat }
        // A juice is sold in cans and bottles as often as fresh.
        if stems.contains("juice") || stems.contains("cider") { return .other }
        if RecipeFoodWords.produceCategories.contains(where: normalized.contains) { return .produce }
        return .other
    }

    /// How far the row is from what `states` say: 0 agrees, 1 says nothing of it, ``conflict`` or more
    /// is another state. With nothing said, meat, eggs and produce are raw; grains, pulses, herbs and the
    /// rest keep the catalog's own order.
    func penalty(for states: Set<RecipeFoodState>) -> Int {
        cookingPenalty(states) + keepingPenalty(states)
    }

    private func cookingPenalty(_ states: Set<RecipeFoodState>) -> Int {
        if states.contains(.cooked) {
            return isCooked && !isUncooked ? 0 : (isUncooked ? Self.conflict : 1)
        }
        if !states.isDisjoint(with: [.raw, .uncooked, .dry]) {
            return isUncooked ? 0 : (isCooked ? Self.conflict : 1)
        }
        // Canned food is not raw.
        if states.contains(.canned), isCanned, !saysCooked { return 0 }
        if family == .soup { return isDried || isUncooked ? Self.conflict : 0 }
        guard family != .spice, family != .legume, family != .other else { return 0 }
        if isCooked { return family == .curedMeat && !isCoated ? 1 : Self.conflict }
        return isUncooked || (family != .meat && isFresh) ? 0 : 1
    }

    private func keepingPenalty(_ states: Set<RecipeFoodState>) -> Int {
        var penalty = 0
        if states.contains(.canned) {
            // Canned food is never raw.
            penalty += isCanned ? (states.contains(.drained) && !isDrained ? 1 : 0) : (isUncooked && family != .other ? Self.conflict : 2)
        } else if isCanned, family == .meat || family == .curedMeat || family == .produce || family == .egg || !states.isDisjoint(with: [.fresh, .frozen, .dry, .dried]) {
            penalty += Self.conflict
        }
        if states.contains(.dried) {
            penalty += isDried || isNut || (family == .legume && isUncooked) ? 0 : (isFresh || (isUncooked && family != .other) || (family == .legume && (isCanned || isCooked)) ? Self.conflict : 1)
        } else if states.contains(.fresh) {
            penalty += isDried || (family == .spice && !isFresh) ? Self.conflict : 0
        } else if isDried, family == .produce || family == .meat {
            penalty += Self.conflict
        }
        if states.contains(.frozen) {
            penalty += isFrozen ? 0 : 1
        } else if isFrozen, family == .produce || family == .meat {
            penalty += 1
        }
        return penalty
    }

    /// Whether the row is cooked, canned, frozen or dried although the line does not say so: the food is
    /// assumed to be in that state, so the match is one to check.
    func isAssumed(for states: Set<RecipeFoodState>) -> Bool {
        if isCoated { return true }
        if isCooked, !isUncooked, family == .meat || family == .produce || family == .egg || saysCooked, !states.contains(.cooked) { return true }
        if family == .legume, isCooked || isCanned || isUncooked || isUnspecified, states.isEmpty { return true }
        if isCanned, isDrained, !states.contains(.drained) { return true }
        if isCanned, family == .meat || family == .produce, !states.contains(.canned) { return true }
        if isDried, family == .produce, states.isDisjoint(with: [.dried, .dry]) { return true }
        return false
    }

    /// Whether two rows are the food in one state.
    func isSameState(as other: RecipeRowState) -> Bool {
        // A nut is sold roasted and dried alike: only food that is cooked to be eaten differs by it.
        let cookingMatters = isByPlainness || saysCooked || other.saysCooked || family == .legume
        return (!cookingMatters || isCooked == other.isCooked) && isCanned == other.isCanned && (!cookingMatters || isDried == other.isDried)
    }
}
