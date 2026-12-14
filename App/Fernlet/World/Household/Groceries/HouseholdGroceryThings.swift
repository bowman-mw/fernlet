// HouseholdGroceryThings.swift
// Fernlet
//
// What a dinner needs, as it goes on a grocery list (household step 3c). Pure: the recipe, its foods and the recipes it uses are
// handed in.
//
// A recipe with structured lines is scaled by Cook for, each food once, named and measured as the recipe page does it; the
// food's FROZEN name is kept and each device shows its own. A web recipe goes on line by line as the page wrote it.
//
// A RECIPE INSIDE A RECIPE is one line on the recipe page ("Pesto, 1 serving"), and nobody can buy that: what it needs goes on
// instead, as much of it as the dinner uses (the owner, 2026-12-13). So no line names a recipe somebody keeps to themself. (A
// recipe that was deleted is an ordinary food by now in those that used it, `RecipeFoodSync.frozen`, and goes on as one.) One that isn't on this device, or lies too deep, can't be worked out: ``Needs/isWhole`` says so, and the sheet counts such a dinner
// as it counts one whose own recipe isn't here.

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

    /// Foods by their ids, for a line whose food its recipe did not bring along.
    let foods: ([UUID]) -> [FoodItem]
    /// A recipe another one uses, by its id, with its foods and the recipes it uses.
    let recipe: (UUID) -> HouseholdRecipeContent?

    /// A recipe that is still to be gone through.
    private struct Waiting {
        /// The recipe.
        var recipe: RecipeDefinition
        /// What it came with: the foods of its lines, and recipes it uses that only its author has.
        var content: HouseholdRecipeContent
        /// How many times over it is made.
        var factor: Double
        /// How many recipes it lies inside.
        var depth: Int
    }

    /// The things of `dinner`, cooked for `yield` (as the recipe has it, with `nil`).
    func needs(of dinner: HouseholdRecipeContent, yield: Int?) -> Needs {
        var out: [Thing] = [], isWhole = true, turns = 0
        var waiting = [Waiting(recipe: dinner.recipe, content: dinner, factor: Self.factor(dinner.recipe, yield: yield), depth: 0)]
        // R2: bounded: each turn takes one recipe, and no more than `maxRecipes` are ever put in line.
        while !waiting.isEmpty, out.count <= Self.maxThings {
            let next = waiting.removeFirst()
            turns += 1
            if let page = next.recipe.webImport, !page.ingredientLines.isEmpty {
                out += page.ingredientLines.map { Self.thing(written: $0, factor: next.factor) }
                continue
            }
            // A recipe inside this dinner that says nothing of what it is made of: something would be missing, and no word about it.
            if next.recipe.ingredients.isEmpty, next.depth > 0 { isWhole = false }
            let byID = foodsByID(of: next)
            // R2: bounded by the lines of one recipe.
            for line in next.recipe.ingredients {
                guard Self.isARecipe(line, food: byID[line.foodItemId], in: next.content) else {
                    Self.add(Self.thing(line, food: byID[line.foodItemId], factor: next.factor), to: &out)
                    continue
                }
                // Once it isn't whole there is nothing more to look up: such a dinner doesn't go on.
                guard isWhole, turns + waiting.count < Self.maxRecipes, let used = self.used(by: line, of: next) else {
                    isWhole = false
                    continue
                }
                waiting.append(used)
            }
        }
        return Needs(things: Array(out.prefix(Self.maxThings)), isWhole: isWhole && waiting.isEmpty && out.count <= Self.maxThings)
    }

    /// The foods of one recipe's lines, by id: what it came with, then this device's.
    private func foodsByID(of next: Waiting) -> [UUID: FoodItem] {
        let brought = Dictionary(next.content.foods.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let missing = Set(next.recipe.ingredients.map(\.foodItemId)).subtracting(brought.keys)
        return missing.isEmpty ? brought : brought.merging(foods(Array(missing)).map { ($0.id, $0) }) { first, _ in first }
    }

    /// Whether a line uses another recipe.
    private static func isARecipe(_ line: RecipeIngredient, food: FoodItem?, in content: HouseholdRecipeContent) -> Bool {
        food?.isRecipeFood == true || line.householdRecipeName != nil || content.blocks.contains { $0.id == line.foodItemId }
    }

    /// The recipe `line` uses, as much of it as it says; `nil` where it isn't here or lies too deep, and where the amount is not in
    /// servings, as every such line is saved (`RecipeFood`): how much of the recipe it is can't be told then.
    private func used(by line: RecipeIngredient, of outer: Waiting) -> Waiting? {
        guard outer.depth < RecipeNestingLimits.maxDepth, RecipeUnit.normalized(line.unit) == .serving else { return nil }
        func made(_ recipe: RecipeDefinition, _ content: HouseholdRecipeContent) -> Waiting {
            Waiting(recipe: recipe, content: content, factor: outer.factor * line.quantity / Double(max(recipe.servings, 1)), depth: outer.depth + 1)
        }
        if let block = outer.content.blocks.first(where: { $0.id == line.foodItemId }) { return made(block, outer.content) }
        return recipe(line.foodItemId).map { made($0.recipe, $0) }
    }

    /// The most things one dinner puts on a list.
    static let maxThings = SharedRecipeLimits.maxIngredients * 2
    /// The most recipes one dinner is made of, each as often as it is used.
    static let maxRecipes = 64

    private static func factor(_ recipe: RecipeDefinition, yield: Int?) -> Double {
        guard let yield, RecipeScaling.isScalable(recipe) else { return 1 }
        return RecipeScaling.scaleFactor(baseServings: recipe.servings, targetYield: yield)
    }

    /// A line as a web page wrote it. The page's own amount is in its words, in figures or not ("one onion"): where more or less than
    /// one batch is made, how many stands beside every line ("2 cups flour, × 2").
    private static func thing(written line: String, factor: Double) -> Thing {
        let isOneBatch = !factor.isFinite || factor < 0.005 || abs(factor - 1) < 0.005
        return Thing(name: line, amount: isOneBatch ? .none : .text("\u{00D7} " + AmountNumber.display(factor)), matchNames: [line])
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
