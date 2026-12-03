import FernletDomainModel
import FernletUI
import FoodCatalog
import Foundation

extension FernletStore {
    /// What the amount sheet asks about `recipe`: its units, what a number of servings gives (worked out as
    /// the log itself works it out, so the sheet and the meal agree to the gram) and whether it may ask what
    /// the whole dish weighs.
    ///
    /// `cookedServings` is the yield it was just cooked at; `mealType` is the meal the sheet files under,
    /// nil where the meal is already known. `asksWeight` false keeps the question away where the dish in
    /// the pot may not be the recipe's own size.
    func howMuchQuestion(
        for recipe: RecipeDefinition, initial: ChosenAmount = .oneServing, mealType: MealType? = nil,
        cookedServings: Int? = nil, asksWeight: Bool = true
    ) -> HowMuchQuestion {
        let foods = recipe.isWebImport ? [] : foodCatalog.items(forRecipe: recipe)
        let subject = amountSubject(of: recipe, cookedServings: cookedServings)
        return HowMuchQuestion(
            name: recipe.name,
            subject: subject,
            macros: { Self.macros(of: recipe, servings: $0, foods: foods) },
            initial: initial,
            isCooked: cookedServings != nil,
            asksWeight: asksWeight && subject.measure == nil,
            mealType: mealType
        )
    }

    /// What `recipe`'s amount is of. Its "Makes" is the book's own, read now: a page, a card or a cook holds
    /// a copy of the recipe from before the dish was weighed.
    func amountSubject(of recipe: RecipeDefinition, cookedServings: Int? = nil) -> AmountSubject {
        var current = recipe
        if let live = recipes.first(where: { $0.id == recipe.id }) ?? savedRecipes.first(where: { $0.id == recipe.id }) {
            current.makes = live.makes
        }
        return AmountSubject(recipe: current, cookedServings: cookedServings)
    }

    /// What a held tile's amount is of.
    func amountSubject(of item: RecipeTileHold.Item) -> AmountSubject {
        switch item {
        case .recipe(let recipe, _), .planned(let recipe, _, _): amountSubject(of: recipe)
        case .product(let product): product.amountSubject
        }
    }

    /// What the amount sheet asks about a saved product.
    func howMuchQuestion(
        for product: FoodItem, initial: ChosenAmount = .oneServing, mealType: MealType? = nil
    ) -> HowMuchQuestion {
        HowMuchQuestion(
            name: FoodNames.shown(product),
            subject: product.amountSubject,
            macros: { product.scaledMacros(by: $0) },
            initial: initial,
            servingLine: BarcodeServingStepView.servingLine(of: product),
            mealType: mealType
        )
    }

    /// The macros a log of `servings` servings of `recipe` would have; none for no servings.
    private static func macros(of recipe: RecipeDefinition, servings: Double, foods: [FoodItem]) -> Macros {
        guard servings.isFinite, servings > 0 else { return Macros(protein: 0, carbs: 0, fat: 0) }
        if let webImport = recipe.webImport { return webImport.macros.scaled(by: servings) }
        return MealBuilder.mealFromRecipe(recipe, mealType: .snack, foodItems: foods, servings: servings)?.macros
            ?? Macros(protein: 0, carbs: 0, fat: 0)
    }

    /// Keeps what one serving of `recipe` weighs, as the recipe's "Makes" amount (the whole recipe's). A dish
    /// of more grams than a Makes holds is kept in kilograms.
    func keepServingMeasure(_ measure: ServingMeasure, of recipe: RecipeDefinition) {
        let whole = measure.unit.tidyAmount(measure.perServing * Double(max(recipe.servings, 1)))
        let makes = RecipeYield(quantity: whole, unit: measure.unit.rawValue)
        guard !makes.isValid, measure.unit == .gram else {
            setRecipeMakes(makes, forRecipeID: recipe.id)
            return
        }
        setRecipeMakes(RecipeYield(quantity: whole / 1000, unit: RecipeUnit.kilogram.rawValue), forRecipeID: recipe.id)
    }
}
