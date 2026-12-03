// RecipeApprovedFoodsOwnWords.swift
// AIProviders
//
// Foods the owner named in their own words (2026-12-03): gold, blonde and caramelized chocolate is white chocolate, and
// browned butter is butter. Toasted white chocolate is the white chocolate it was; the others stand in, to check.
//
// FROZEN ENGLISH MATCHING INPUTS, singular, never shown: `LocalizationBoundaryTests.frozenRecipeApprovedFoods` pins them.

import Foundation
import FernletDomainModel

nonisolated extension RecipeApprovedFoods {
    /// The owner's own words for a row, beside the three lists.
    static let ownWords: [RecipeApprovedFood] = [
        .init(167571, "toasted white chocolate, roasted white chocolate"),
        .init(167571, "gold chocolate, blond chocolate, blonde chocolate, caramelized white chocolate, caramelised white chocolate", isStandIn: true),
        .init(173410, "brown butter, browned butter", isStandIn: true)
    ]
}
