// HouseholdFoodCopy.swift
// FernletDomainModel
//
// The mark on a copy of somebody else's household food that was taken into a recipe (household step 2e, the owner's
// pick of 2026-12-12: the recipe keeps the numbers it had, and "what you put in a recipe doesn't count as something you
// saved"). A copy is a food of the person's own like any other, so nothing but this mark tells it apart.
//
// A TAG, in the manner of "web-query:" and "imported": the synced food carries its tags as plain strings, so a Fernlet
// from before households keeps it and hands it back, and the person's other devices read the same.

import Foundation

extension FoodItem {
    /// What the tag begins with; the id of the food it is a copy of follows (frozen: it is in the person's synced foods).
    private static let householdCopyPrefix = "household-copy:"

    /// Whether `tag` is the mark.
    public static func isHouseholdCopyMark(_ tag: String) -> Bool { tag.hasPrefix(householdCopyPrefix) }

    /// Whether this food is a copy of a household food that only a recipe asked for. Such a one answers no barcode scan, is
    /// not listed among the person's products and foods, and never starts shared. THE ONE READER of the mark.
    public var isHouseholdCopy: Bool { tags.contains(where: Self.isHouseholdCopyMark) }

    /// The household food this is a copy of, by the id it has there: a search by name leaves the copy out where it finds that
    /// one. `nil` for a food that is no copy, and for a mark that says no id.
    public var householdCopyOriginal: UUID? {
        tags.first(where: Self.isHouseholdCopyMark).flatMap { UUID(uuidString: String($0.dropFirst(Self.householdCopyPrefix.count))) }
    }

    /// Whether this is the copy of a household RECIPE that a recipe of the person's own uses: its numbers as they were then.
    public var isCopyOfAHouseholdRecipe: Bool { isHouseholdCopy && category == RecipeFoodSync.frozenCategory }

    /// A copy of this household food for a recipe of the person's own: under `id`, marked with the id it has in the household.
    public func householdCopy(id: UUID = UUID()) -> FoodItem {
        var copy = self
        if !isHouseholdCopy { copy.tags.append(Self.householdCopyPrefix + self.id.uuidString) }
        copy.id = id
        return copy
    }

    /// This food with the mark `copy` has, if it is one: the same food, typed over.
    public func keepingHouseholdCopyMark(of copy: FoodItem) -> FoodItem {
        guard !isHouseholdCopy else { return self }
        var food = self
        food.tags += copy.tags.filter(Self.isHouseholdCopyMark)
        return food
    }

    /// This food without the mark: one the person saved themself, or one on its way to somebody else.
    public func withoutHouseholdCopyMark() -> FoodItem {
        var food = self
        food.tags.removeAll(where: Self.isHouseholdCopyMark)
        return food
    }

    /// Whether two foods say the same numbers for the same serving: then a scan offers only one of them. The serving's amount
    /// and unit, and the grams to the tenth they are typed at.
    public func hasSameNumbers(as other: FoodItem) -> Bool {
        let unit = RecipeUnit.normalized(servingUnit)?.rawValue ?? servingUnit
        let otherUnit = RecipeUnit.normalized(other.servingUnit)?.rawValue ?? other.servingUnit
        // The fibre inside the carbohydrate is no number of its own: an older Fernlet writes a food back without it.
        let (mine, theirs) = (exactMacros, other.exactMacros)
        return servingSize == other.servingSize && unit == otherUnit
            && mine.carrying(alcohol: mine.alcohol, fiber: 0) == theirs.carrying(alcohol: theirs.alcohol, fiber: 0)
    }
}
