// PlainFoodGroup.swift
// FernletDomainModel
//
// The six plain food groups the food score's variety part counts (owner's pick 2026-12-01,
// "variety by food groups"). A group is stamped on each food of a meal when the meal is logged
// (`MealComponentSnapshot.foodGroup`); the map from a catalog category to a group lives in
// `FoodCatalog` (`PlainFoodGroupMap`), the layer that can see the catalog.

import Foundation

/// One of the six plain food groups a logged food can belong to.
///
/// The raw value is a FROZEN English token: it is stored on `MealComponentSnapshot` inside the
/// synced day payload, so it is never renamed and never drawn. No screen shows a food group today.
/// A food that fits none of the six (a drink, a sweet, an oil, a mixed dish) has no group.
public nonisolated enum PlainFoodGroup: String, Codable, CaseIterable, Sendable {
    /// Vegetables, fresh, frozen or canned.
    case vegetables
    /// Fruit and fruit juice.
    case fruit
    /// Grains: bread, rice, pasta, cereal, other baked goods.
    case grains
    /// Protein foods: meat, poultry, fish and eggs.
    case proteinFoods
    /// Dairy and its alternatives: milk, cheese, yogurt, plant milks.
    case dairy
    /// Beans, peas, lentils, nuts and seeds.
    case beansAndNuts

    /// Whether the group is a vegetable or a fruit, which the food score's plants part reads.
    public var isProduce: Bool { self == .vegetables || self == .fruit }
}
