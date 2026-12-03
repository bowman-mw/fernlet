import FernletDomainModel
import FernletScoring
import Foundation

/// The meals behind Home's "Haven't had these in a while" chips: pure, with no view and no store.
///
/// A meal is one once it was logged at least twice among the store's newest 50 and is not among the
/// latest seven. Most-logged first; the newest log wins a tie, so two reads agree.
nonisolated enum ForgottenFavorites {
    /// The most chips the card shows.
    static let limit = 3
    /// How many logs of a name make it a favorite.
    static let minimumLogs = 2
    /// Fewer recent meals than this, and there is nothing to have forgotten.
    static let minimumRecentMeals = 5
    /// How many of the newest meals count as "lately".
    static let latelyCount = 7

    /// The favorites in `recentMeals`, newest first as the store keeps them (at most 50): the newest log
    /// of each, which is what a chip is drawn from and copies.
    static func meals(from recentMeals: [Meal]) -> [Meal] {
        guard recentMeals.count >= minimumRecentMeals else { return [] }
        let lately = Set(recentMeals.prefix(latelyCount).map { $0.name.lowercased() })
        return Dictionary(grouping: recentMeals, by: \.name)
            .filter { $0.value.count >= minimumLogs && !lately.contains($0.key.lowercased()) }
            .compactMap { group in
                group.value.max { $0.loggedAt < $1.loggedAt }.map { (meal: $0, count: group.value.count) }
            }
            .sorted { ($0.count, $0.meal.loggedAt) > ($1.count, $1.meal.loggedAt) }
            .prefix(limit)
            .map(\.meal)
    }
}

/// Home's "Haven't had these in a while" chips on the store.
extension FernletStore {
    /// Logs `favorite` again for today, filed by the time now (owner, 2026-12-03: "Recipe first, else last
    /// time"). A name that is one saved recipe's in full logs a serving of that recipe as it is now; any
    /// other meal is copied as it was last logged, as Recent does. Never read from the name's words: that
    /// guessed its numbers.
    ///
    /// - Returns: The logged meal, for the host's strip.
    @discardableResult func logForgottenFavorite(_ favorite: Meal) -> Meal {
        let mealType = MealParser.classifyMealType(favorite.name)
        if let recipe = recipe(namedInFull: favorite.name) {
            if savedRecipes.contains(where: { $0.id == recipe.id }) {
                return logSavedRecipe(recipe, mealType: mealType)
            }
            if let meal = logRecipe(recipe, mealType: mealType) { return meal }
        }
        return copyMeal(favorite, mealType: mealType)
    }

    /// The one saved recipe `name` is the whole name of, read as Log meal reads it
    /// (``namedRecipePick(for:)``). Nil for none, for several that fit equally, and for a name with an
    /// amount in front ("2 chili"): those are copied as last logged instead.
    private func recipe(namedInFull name: String) -> RecipeDefinition? {
        guard let pick = namedRecipePick(for: name), !pick.isTied, pick.servings == 1 else { return nil }
        return pick.recipe
    }
}
