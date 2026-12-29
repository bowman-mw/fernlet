import AIProviders
import FernletDomainModel
import FernletFoundation
import FernletScoring
import Foundation
import FoodCatalog

/// Turns what the on-device model saw in a meal photo into foods from Fernlet's own list.
///
/// The trust boundary between the model and the review sheet. The model gives a name and rough grams;
/// here each name binds to a catalog row or is named as not found, drinks are left out unless the person
/// typed them (``MealPhotoDrinks``), and the grams stop at two usual servings of the food they bound to
/// (owner, 2026-12-12: a Caesar salad came back as 150 g of every food, the cheese and dressing included).
@MainActor
enum MealPhotoBinder {
    /// How many usual servings of one food a guess may reach.
    static let maximumServings = 2.0
    /// The grams one food may have when the catalog cannot say what a usual serving weighs.
    static let gramRange: ClosedRange<Double> = 1...1500

    /// The sheet's draft for `answer`, or nil when no food bound or the whole is too much for one meal;
    /// the caller then asks the Vision reader.
    ///
    /// - Parameters:
    ///   - answer: What the model saw: the foods with their rough grams, and its name for the dish.
    ///   - typedName: What the person calls the meal. It is the meal's name, and the only thing that
    ///     keeps a drink.
    ///   - mealType: The slot chosen, or nil to read it from the name and the clock.
    ///   - catalog: The food list each name is bound to.
    ///   - namesDish: Whether the model's own name for the dish may be the meal's name. It is English, so
    ///     only an app in English uses it; otherwise the meal is named by its foods.
    static func draft(
        from answer: MealPhotoAnswer, typedName: String?, mealType: MealType?, catalog: FoodCatalog, namesDish: Bool
    ) -> MealPhotoDraft? {
        var bound: [BoundFood] = []
        var unmatched: [String] = []
        for food in answer.foods.prefix(MealPhotoAnswer.maximumFoods) {
            guard let match = match(for: catalogName(for: food.name, beside: answer.foods), catalog: catalog) else {
                if !MealPhotoDrinks.isDrink(named: food.name) || MealPhotoDrinks.isNamed(food.name, in: typedName) {
                    unmatched.append(food.name)
                }
                continue
            }
            if MealPhotoDrinks.isDrink(named: food.name, boundTo: match.item),
               !MealPhotoDrinks.isNamed(food.name, in: typedName) { continue }
            bound = merging(BoundFood(item: match.item, score: match.score, grams: food.grams, isUnsure: food.isUnsure), into: bound)
        }
        var items = bound.compactMap(item(for:))
        addTypedDrinks(typedName, to: &items, unmatched: &unmatched, seen: answer.foods.map(\.name), catalog: catalog)
        guard !items.isEmpty, isPlausible(items) else { return nil }
        let dish = namesDish ? sentenceCased(answer.dish) : nil
        return MealPhotoDraft(
            title: typedName ?? dish, mealType: mealType ?? MealParser.classifyMealType(typedName ?? ""),
            items: items, unmatchedItems: unmatched.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        )
    }

    /// Names the model used on the 2026-12-12 test photos whose best catalog hit was another food: "bun" found
    /// a frosted cinnamon bun, "curry" a curry that brings its own rice beside the rice on the plate, and
    /// "pizza crust" a whole pepperoni pizza under the sauce and cheese. FROZEN matching input: the model's
    /// English to the catalog's, never drawn.
    static let catalogNames: [String: String] = [
        "bun": "roll white hamburger bun", "buns": "roll white hamburger bun", "curry": "beef curry", "fried potatoes": "fries",
        "granola": "cereal granola", "pizza crust": "flatbread", "squid noodles": "noodles", "wonton noodles": "noodles"
    ]

    /// What to look `name` up as: its entry in ``catalogNames``, else the name. The chips of fish and chips
    /// are fries; on any other plate "chips" keeps its own meaning. FROZEN matching input, never drawn.
    static func catalogName(for name: String, beside foods: [MealPhotoFood]) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = name.lowercased()
        if key == "chips", foods.contains(where: { $0.name.lowercased().contains("fish") }) { return "fries" }
        return catalogNames[key] ?? name
    }

    /// One catalog row and what the model said of it.
    private struct BoundFood {
        let item: FoodItem
        var score: Int
        var grams: Double
        var isUnsure: Bool
    }

    /// The catalog row for a food's name, by the rule a described meal binds its foods: the best hit, or
    /// none when even that matched on a tag and not on the name.
    private static func match(for name: String, catalog: FoodCatalog) -> (item: FoodItem, score: Int)? {
        let query = MealDecompositionResolver.componentQuery(ingredient: name, preparation: "none")
        guard let match = catalog.scoredResults(for: query, limit: 1).first,
              match.score >= FoodItemSearch.minimumBindScore else { return nil }
        return match
    }

    /// `foods` with `food` added, or with its grams added to the same row when two names bound to one.
    /// The row is unsure only while every name behind it was.
    private static func merging(_ food: BoundFood, into foods: [BoundFood]) -> [BoundFood] {
        var foods = foods
        guard let index = foods.firstIndex(where: { $0.item.id == food.item.id }) else { return foods + [food] }
        foods[index].grams += food.grams
        foods[index].score = min(foods[index].score, food.score)
        foods[index].isUnsure = foods[index].isUnsure && food.isUnsure
        return foods
    }

    /// The sheet's row for one food: its grams limited, or one usual serving when the catalog cannot
    /// weigh the food at all.
    private static func item(for food: BoundFood) -> MealPhotoDraft.Item? {
        let grams = limitedGrams(food.grams, of: food.item)
        guard let component = MealComponentCorrectionInput.weighed(grams, of: food.item, bindScore: food.score)
            ?? MealComponentCorrectionInput.fresh(from: food.item) else { return nil }
        return MealPhotoDraft.Item(component: component, isUnsure: food.isUnsure)
    }

    /// `grams` in whole grams, at most ``maximumServings`` usual servings of `item`. A usual serving is
    /// the amount "Add an item" starts on.
    static func limitedGrams(_ grams: Double, of item: FoodItem) -> Double {
        let guess = grams.isFinite ? grams : gramRange.lowerBound
        let most = usualServingGrams(of: item).map { $0 * maximumServings } ?? gramRange.upperBound
        return max(gramRange.lowerBound, min(guess, most, gramRange.upperBound).rounded())
    }

    /// What one usual serving of `item` weighs, or nil when its data cannot say: the serving its source
    /// states ("tbsp (1 NLEA serving)"), else two spoons of something eaten by the spoon, else the amount
    /// "Add an item" starts on.
    ///
    /// One small piece is not a serving: "Add an item" starts olives on one olive and cucumber on one slice,
    /// and two of those would have cut a bowl of either to a bite, so a serving is never under ``smallestServing``.
    static func usualServingGrams(of item: FoodItem) -> Double? {
        let stated = item.portions.first { $0.unit.localizedCaseInsensitiveContains("serving") && $0.gramWeight > 0 }
        if let stated { return max(smallestServing, stated.gramWeight) }
        if spoonedCategories.contains(MealPhotoDrinks.normalizedCategory(item.category)) { return smallestServing }
        let unit = item.preferredRecipeUnit
        let grams = item.gramsEquivalent(quantity: item.defaultRecipeQuantity(for: unit), unit: unit.rawValue)
        return grams.flatMap { $0.isFinite && $0 > 0 ? max(smallestServing, $0) : nil }
    }

    /// The least a usual serving weighs: two tablespoons, or a small handful.
    static let smallestServing = 30.0

    /// Catalog categories eaten by the spoon, whose rows carry only a 100 g reference (FROZEN matching input).
    private static let spoonedCategories: Set<String> = [
        "butter and animal fats", "cream cheese, sour cream, whipped cream", "fats and oils", "jams, syrups, toppings",
        "mayonnaise", "mustard and other condiments", "salad dressing & mayonnaise", "salad dressings and vegetable oils",
        "soy-based condiments", "tomato-based condiments"
    ]

    /// A typed drink's row at one drink (``MealPhotoDrinks/oneDrinkGrams(of:)``), or at the amount "Add an
    /// item" starts on when the food's data states no such size.
    private static func oneDrink(of item: FoodItem, bindScore: Int) -> MealComponentCorrectionInput? {
        MealPhotoDrinks.oneDrinkGrams(of: item).flatMap { MealComponentCorrectionInput.weighed($0, of: item, bindScore: bindScore) }
            ?? MealComponentCorrectionInput.fresh(from: item)
    }

    /// Adds each drink the person typed that the model left out, at one drink: a can, a glass or a cup. On
    /// the test photos the model never listed a typed drink, so this is how one is kept. One the catalog
    /// lacks is named as not found.
    private static func addTypedDrinks(
        _ typedName: String?, to items: inout [MealPhotoDraft.Item], unmatched: inout [String], seen: [String], catalog: FoodCatalog
    ) {
        for drink in MealPhotoDrinks.drinks(in: typedName).prefix(MealPhotoAnswer.maximumFoods)
        where !seen.contains(where: { MealPhotoDrinks.isDrink(named: $0) && MealPhotoDrinks.isNamed($0, in: drink) }) {
            if let food = match(for: MealPhotoDrinks.catalogName(forTyped: drink), catalog: catalog),
               let component = oneDrink(of: food.item, bindScore: food.score) {
                items.append(MealPhotoDraft.Item(component: component))
            } else {
                unmatched.append(drink)
            }
        }
    }

    /// The single-log limits a described meal has too (``MealPlausibility``). The other half of that
    /// check, a floor on calories per gram, is not used: it would refuse a plain salad or a bowl of broth.
    private static func isPlausible(_ items: [MealPhotoDraft.Item]) -> Bool {
        let calories = items.reduce(0) { $0 + $1.component.snapshot.macros.calories }
        let grams = items.reduce(0.0) { $0 + ($1.component.unit == RecipeUnit.gram.rawValue ? $1.component.quantity : 0) }
        return calories <= MealPlausibility.maxSingleLogCalories && grams <= MealPlausibility.maxSingleLogGrams
    }

    /// "beef stew" as a title, "Beef stew"; nil when the model named no dish.
    private static func sentenceCased(_ dish: String) -> String? {
        let dish = dish.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = dish.first else { return nil }
        return first.uppercased() + dish.dropFirst()
    }
}
