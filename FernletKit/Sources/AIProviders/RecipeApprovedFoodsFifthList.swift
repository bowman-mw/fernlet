// RecipeApprovedFoodsFifthList.swift
// AIProviders
//
// The owner's fifth list (nine picks, approved 2026-12-13), what a reading check found missing: strained yogurt is Greek
// yogurt, Fage by its fat, and gandules in a can are the cooked peas. Its weights are in `RecipeAgreedSize.picks5`, the oil a
// fry leaves behind in `RecipeFriedFat`.
//
// FROZEN ENGLISH MATCHING INPUTS, singular, never shown: `LocalizationBoundaryTests.frozenRecipeApprovedFoods` pins them.

import Foundation
import FernletDomainModel

nonisolated extension RecipeApprovedFoods {
    /// The fifth list, whole.
    static let fifthList: [RecipeApprovedFood] = [
        .init(2705422, "strained yogurt, strained yoghurt, strained plain yogurt, strained plain yoghurt, strained whole milk yogurt, strained greek yogurt, strained greek yoghurt, "
            + "full fat strained yogurt, full fat strained yoghurt"),
        .init(2705424, "fage 0%, fage 0% yogurt, fage 0% yoghurt, fage 0% greek yogurt, fage 0% greek yoghurt, fage total 0%, fage total 0% yogurt, fage total 0% greek yogurt"),
        .init(2705423, "fage 2%, fage 2% yogurt, fage 2% yoghurt, fage 2% greek yogurt, fage 2% greek yoghurt, fage total 2%, fage total 2% yogurt, fage total 2% greek yogurt"),
        .init(2705422, "fage 5%, fage 5% yogurt, fage 5% yoghurt, fage 5% greek yogurt, fage 5% greek yoghurt, fage total 5%, fage total 5% yogurt, fage total 5% greek yogurt"),
        .init(170430, "canned gandule, canned gandules verdes")
    ]
}
