// HouseholdGroceryThings.swift
// Fernlet
//
// What a dinner needs, as it goes on a grocery list (household step 3c). Pure: the recipe, its foods and the recipes it uses are
// handed in.
//
// A recipe with structured lines is scaled by Cook for, each food once, named and measured as the recipe page does it; the
// food's FROZEN name is kept and each device shows its own. A web recipe goes on line by line as the page wrote it.
//
// A RECIPE INSIDE A RECIPE is one line on the recipe page ("Pesto, 1 serving"), and so it is here for a dinner the household
// has. For a dinner that is just the person's that line would name one of their recipes to everybody, so what that recipe needs
// goes on instead. One that isn't on this device, or lies too deep, can't be worked out: ``Needs/isWhole`` says so, and the sheet
// counts such a dinner as it counts one whose own recipe isn't here.

import FernletDomainModel
import FernletHousehold
import FoodCatalog
import Foundation

/// Works out what a dinner needs.
struct HouseholdGroceryThings {
    /// One thing.
    struct Thing: Equatable {
        /// The name to save.
        var name: String
        /// How much.
        var amount: HouseholdGroceryAmount
        /// What to look for among the basics.
        var matchNames: [String]
    }

    /// What a dinner needs.
    struct Needs: Equatable {
        /// The things.
        var things: [Thing] = []
        /// Whether that is all of it.
        var isWhole = true
    }

    /// The foods of a recipe's lines.
    let foods: (RecipeDefinition) -> [FoodItem]
    /// A recipe another one uses, by its id.
    let recipe: (UUID) -> RecipeDefinition?

    /// The things of `dinner`, cooked for `yield` (as the recipe has it, with `nil`). `isShared` says whether the household has
    /// the recipe.
    func needs(of dinner: RecipeDefinition, yield: Int?, isShared: Bool) -> Needs {
        var out: [Thing] = [], isWhole = true
        var waiting: [(recipe: RecipeDefinition, factor: Double, depth: Int)] = [(dinner, Self.factor(dinner, yield: yield), 0)]
        // R2: bounded: each turn takes one recipe, recipes are nested `RecipeNestingLimits.maxDepth` deep at most, and the things of
        // one dinner are capped.
        while !waiting.isEmpty, out.count < Self.maxThings {
            let (recipe, factor, depth) = waiting.removeFirst()
            if let page = recipe.webImport, !page.ingredientLines.isEmpty {
                out += page.ingredientLines.map { Thing(name: $0, amount: .none, matchNames: [$0]) }
                continue
            }
            let foods = Dictionary(foods(recipe).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            // R2: bounded by the lines of one recipe.
            for line in recipe.ingredients {
                let food = foods[line.foodItemId]
                if !isShared, food?.isRecipeFood == true || line.householdRecipeName != nil {
                    guard depth < RecipeNestingLimits.maxDepth, let used = self.recipe(line.foodItemId) else {
                        isWhole = false
                        continue
                    }
                    waiting.append((used, factor * line.quantity / Double(max(used.servings, 1)), depth + 1))
                } else {
                    Self.add(Self.thing(line, food: food, factor: factor), to: &out)
                }
            }
        }
        return Needs(things: Array(out.prefix(Self.maxThings)), isWhole: isWhole)
    }

    /// The most things one dinner puts on a list.
    static let maxThings = SharedRecipeLimits.maxIngredients * 2

    private static func factor(_ recipe: RecipeDefinition, yield: Int?) -> Double {
        guard let yield, RecipeScaling.isScalable(recipe) else { return 1 }
        return RecipeScaling.scaleFactor(baseServings: recipe.servings, targetYield: yield)
    }

    private static func thing(_ line: RecipeIngredient, food: FoodItem?, factor: Double) -> Thing {
        let name = food?.name ?? line.householdRecipeName ?? RecipeIngredientLine.displayName(nil)
        return Thing(name: name, amount: amount(line, factor: factor), matchNames: food.map { [$0.name, FoodNames.shown($0)] } ?? [name])
    }

    /// The amount as the recipe page says it: "1 medium (118 g)", "2 cup".
    static func amount(_ line: RecipeIngredient, factor: Double = 1) -> HouseholdGroceryAmount {
        let quantity = line.quantity * factor
        guard quantity.isFinite, quantity > 0 else { return .none }
        if let measure = line.householdMeasure, measure.isValid, RecipeUnit.normalized(line.unit) == .gram {
            return .measure(quantity / measure.gramsPerUnit, unit: measure.label, grams: quantity)
        }
        return .measure(quantity, unit: RecipeUnit.normalized(line.unit)?.rawValue ?? line.unit)
    }

    /// Adds a thing, to one of the same name and unit that is there already.
    private static func add(_ thing: Thing, to things: inout [Thing]) {
        for index in things.indices where things[index].name == thing.name {
            guard case .measure(let held, let unit, let grams) = things[index].amount, case .measure(let more, unit: unit, let others) = thing.amount else { continue }
            things[index].amount = .measure(held + more, unit: unit, grams: grams.flatMap { grams in others.map { grams + $0 } })
            return
        }
        things.append(thing)
    }
}
