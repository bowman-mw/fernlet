// FernletExchange.swift
// FernletExchange
//
// The half of the exchange core that reads the domain model: building a packet from a saved recipe, a
// planned workout or a finished one, and the two questions a shared workout's lines ask the exercise
// catalogue. The packets themselves, the Messages envelope and the App Group stores are in
// FernletExchangeWire, which this module re-exports, so `import FernletExchange` names everything it
// always did. The split (2027-01-01) is what lets the Messages extension link the wire half without the
// domain model.

import FernletDomainModel
@_exported import FernletExchangeWire
import Foundation

/// Builds the portable recipe arm without importing the app's Proximity or private-media code.
///
/// Two forms, one per reader population (multipart recipes, 2026-09-24):
/// - ``payload(for:foodItems:)`` is the form EVERY build reads. It is byte-identical to earlier builds
///   for a one-part recipe; a multipart recipe comes out flattened, with section-labelled steps and no
///   `components` key — what an older reader makes of a multipart share. No shipping wire sends it
///   any more: the hash-covered ``RecipeExchangePacket`` carried it until its version 2 existed.
/// - ``componentPayload(for:foodItems:subRecipeIndex:)`` is the same payload plus the `components` partition, for the
///   wires where an unknown key is ignored (pasted share text, the mesh `.local` arm) and for the
///   exchange packet, which versions its own hash (version 2 for a recipe in parts).
///
/// An ingredient whose food carries fractional grams (`FoodItem/preciseMacros`) also carries them as
/// `SharedRecipeIngredient/preciseMacros` in ``componentPayload(for:foodItems:subRecipeIndex:)`` — another key an
/// older paste/mesh reader ignores. The old-reader form and the hash-covered packet strip it.
///
/// An ingredient with alcohol in it (wine, a spirit; `Macros/alcohol`) carries those whole grams as
/// `SharedRecipeIngredient/alcohol` in every form (2026-11-30), so the friend's copy counts the same
/// calories. The key is absent from a line with none, which leaves every recipe without alcohol
/// byte for byte as it was; ``RecipeExchangePacket`` gives a recipe that has some a version of its own.
public nonisolated enum ExchangeRecipePayloadBuilder {
    public static func payload(for recipe: RecipeDefinition, foodItems: [FoodItem]) -> SharedRecipePayload {
        componentPayload(for: recipe, foodItems: foodItems).droppingComponents().droppingPreciseMacros()
    }

    /// The payload with the multipart partition. A one-part recipe (or one whose parts resolve to fewer
    /// than two non-empty groups) takes the original path unchanged: flat ingredients in stored order,
    /// `steps` passed through verbatim. A multipart recipe resolves each part's ingredients on its own,
    /// so an ingredient dropped as unresolvable shrinks only its own part's count.
    ///
    /// The name is cut to `SharedRecipeLimits/maxNameCharacters`, at a character boundary: every build
    /// refuses a recipe whose name is longer, and the editor lets a person write one. Cut here, it opens
    /// on the builds already out there too. The saved recipe keeps its whole name.
    public static func componentPayload(
        for recipe: RecipeDefinition, foodItems: [FoodItem], subRecipeIndex: [UUID: Int] = [:]
    ) -> SharedRecipePayload {
        let name = String(recipe.name.prefix(SharedRecipeLimits.maxNameCharacters))
        let parts = recipe.resolvedComponents
        guard parts.count >= RecipeComponentLimits.minComponents else {
            return SharedRecipePayload(
                name: name,
                servings: recipe.servings,
                notes: recipe.notes,
                ingredients: sharedIngredients(for: recipe.ingredients, foodItems: foodItems, subRecipeIndex: subRecipeIndex),
                steps: recipe.steps
            )
        }
        let contents = parts.map { part in
            SharedRecipeComponentContent(name: part.name ?? "",
                                         ingredients: sharedIngredients(for: part.ingredients, foodItems: foodItems,
                                                                        subRecipeIndex: subRecipeIndex),
                                         steps: part.steps)
        }
        return SharedRecipePayload.assembled(name: name, servings: recipe.servings, notes: recipe.notes,
                                             parts: contents)
    }

    /// A recipe that uses other saved recipes, with them (recipes as building blocks, pick P09a): the
    /// recipe flattened so every reader sees its sub-recipes' steps as labelled leading parts
    /// (`RecipeDefinition/flattenedForSharing(graph:recipesByID:)`), plus `SharedRecipePayload/subRecipes`,
    /// deepest first, each line that uses one naming it. `recipes` is every recipe that may be used;
    /// `foodItems` must hold the foods of the recipe and of every sub-recipe. A recipe that uses none
    /// is exactly ``componentPayload(for:foodItems:subRecipeIndex:)``. Web-imported sub-recipes stay
    /// fixed ingredients, and at most `SharedRecipeLimits/maxSubRecipes` are sent.
    public static func nestedPayload(
        for recipe: RecipeDefinition, foodItems: [FoodItem], recipes: [RecipeDefinition]
    ) -> SharedRecipePayload {
        let graph = RecipeNestingGraph(recipes: recipes)
        let byID = Dictionary(recipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let children = graph.makingOrder(below: recipe.id).compactMap { byID[$0] }
            .filter { $0.webImport == nil && !$0.ingredients.isEmpty }
            .prefix(SharedRecipeLimits.maxSubRecipes)
        guard !children.isEmpty else { return componentPayload(for: recipe, foodItems: foodItems) }
        var index: [UUID: Int] = [:]
        var subPayloads: [SharedRecipePayload] = []
        for child in children {
            // A sub-recipe's lines may name only the sub-recipes before it (deepest first).
            subPayloads.append(componentPayload(for: child, foodItems: foodItems, subRecipeIndex: index).droppingComponents())
            index[child.id] = subPayloads.count - 1
        }
        var payload = componentPayload(for: recipe.flattenedForSharing(graph: graph, recipesByID: byID),
                                       foodItems: foodItems, subRecipeIndex: index)
        payload.subRecipes = subPayloads
        return payload
    }

    /// Each line as the wire carries it. A line whose food cannot weigh its amount is sent with no
    /// nutrition rather than left out (2026-12-02): the friend's copy keeps the ingredient, and counts
    /// it as one without nutrition (`RecipeNutritionGaps`). Left out only when its food is gone, so it
    /// has no name, or its amount is one the wire refuses (``canTravel(_:)``).
    private static func sharedIngredients(
        for ingredients: [RecipeIngredient],
        foodItems: [FoodItem],
        subRecipeIndex: [UUID: Int] = [:]
    ) -> [SharedRecipeIngredient] {
        ingredients.compactMap { ingredient in
            guard let foodItem = foodItems.first(where: { $0.id == ingredient.foodItemId }) else { return nil }
            guard let conversion = ingredient.servingConversion(using: foodItem) else {
                guard canTravel(ingredient) else { return nil }
                return SharedRecipeIngredient(name: foodItem.name, quantity: ingredient.quantity, unit: ingredient.unit,
                                              protein: 0, carbs: 0, fat: 0,
                                              subRecipeIndex: subRecipeIndex[ingredient.foodItemId])
            }
            let macros = conversion.scaledMacros(for: foodItem)
            return SharedRecipeIngredient(name: foodItem.name, quantity: ingredient.quantity, unit: ingredient.unit,
                                          protein: macros.protein, carbs: macros.carbs, fat: macros.fat,
                                          preciseMacros: wirePreciseMacros(for: foodItem, conversion: conversion),
                                          subRecipeIndex: subRecipeIndex[ingredient.foodItemId],
                                          alcohol: macros.alcohol > 0 ? macros.alcohol : nil,
                                          fiber: macros.fiber > 0 ? macros.fiber : nil)
        }
    }

    /// Whether an unweighed line's amount is one every receiver accepts.
    private static func canTravel(_ ingredient: RecipeIngredient) -> Bool {
        ingredient.quantity.isFinite && ingredient.quantity > 0
            && ingredient.quantity <= SharedRecipeLimits.maxQuantity
            && ingredient.unit.count <= SharedRecipeLimits.maxUnitCharacters
    }

    /// The grams to send for one ingredient, at tenths of a gram: only when its food carries a fraction
    /// and the scaled value still has one there, so a whole-gram ingredient's bytes are identical to
    /// earlier builds. Its rounding is the ingredient's whole-gram fields by construction (both come
    /// from ``RecipeServingConversion/scaledPreciseMacros(for:)``).
    ///
    /// The alcohol that rides the scaled value in memory is set down here: these grams never encode
    /// it (`PreciseMacros/alcohol` is not a wire key), the line states it itself
    /// (`SharedRecipeIngredient/alcohol`), and without it the payload built here equals the payload a
    /// friend decodes.
    private static func wirePreciseMacros(for foodItem: FoodItem, conversion: RecipeServingConversion) -> PreciseMacros? {
        guard foodItem.hasFractionalMacros else { return nil }
        let precise = conversion.scaledPreciseMacros(for: foodItem)
        guard precise.hasFractionalPart, precise.isValid else { return nil }
        return precise.carrying(alcohol: 0, fiber: 0)
    }
}

/// The two plans ``ExchangeWorkoutPlanBuilder`` builds from the app's own workouts. Both are one day, one
/// session and lines of text, the shape every build since the first reads.
extension ExchangeWorkoutPlanBuilder {
    /// A finished workout to share, as a plan with no day. It takes only a name, a kind and the lines,
    /// so notes, effort, calories, heart rate and the date have no way in.
    ///
    /// - Parameters:
    ///   - id: The shared item's id, kept across sends of the same workout.
    ///   - name: The workout's name, cut to the length every build accepts.
    ///   - isActivity: Whether it is an activity rather than strength training.
    ///   - lines: The exercises, sets and reps. Any weight written in a line is removed.
    public static func finishedPlan(id: UUID, name: String, isActivity: Bool, lines: [String]) -> CoachPlan {
        let title = String(name.prefix(CoachPlanLimits.maxNameCharacters))
        let session = CoachSession(
            title: title,
            kind: isActivity ? SessionKind.cardio.rawValue : SessionKind.strength.rawValue,
            notes: nil,
            conditioning: lines.map { ExchangeWorkoutLine.withoutWeights($0) }.joined(separator: "\n"),
            exercises: []
        )
        return CoachPlan(planID: id, title: title, coachDisplayName: senderLabel, startPolicy: .onAccept,
                         days: [CoachPlanDay(dayIndex: 1, title: title, sessions: [session])])
    }

    /// A planned workout as a plan for its day: its lines without weights, and its notes as written. With no
    /// exercises the notes are its lines too, and only the lines lose their weights: the notes are the sender's words.
    public static func oneDayPlan(from workout: PlannedWorkout, dayKey: String) -> CoachPlan {
        let kind = workout.mode == .activity ? SessionKind.cardio.rawValue : SessionKind.strength.rawValue
        let conditioning = ExchangeWorkoutLine.withoutWeights(
            inText: workout.exercises.isEmpty ? workout.notes : workout.exercises)
        let session = CoachSession(
            title: workout.name,
            kind: kind,
            notes: workout.notes.isEmpty ? nil : workout.notes,
            conditioning: conditioning,
            exercises: []
        )
        let day = CoachPlanDay(dayIndex: 1, title: workout.name, sessions: [session])
        return CoachPlan(
            planID: workout.id,
            title: workout.name,
            coachDisplayName: senderLabel,
            startPolicy: .fixedDate(dayKey: dayKey),
            days: [day]
        )
    }
}

extension RecipeExchangePacket {
    /// A packet for `definition`.
    ///
    /// - Parameters:
    ///   - definition: The recipe, its used recipes' steps already in leading parts or not.
    ///   - foodItems: The foods of the recipe and of every recipe in `recipes`.
    ///   - includesNotes: False empties the notes, the used recipes' too.
    ///   - recipes: The recipe itself and every saved recipe it may use. Empty sends it alone.
    public init(recipe definition: RecipeDefinition, foodItems: [FoodItem], includesNotes: Bool,
                recipes: [RecipeDefinition] = []) throws {
        let nested = ExchangeRecipePayloadBuilder.nestedPayload(for: definition, foodItems: foodItems, recipes: recipes)
        try self.init(nestedPayload: nested, id: definition.id, includesNotes: includesNotes)
    }
}

extension ExchangeWorkoutLine {
    /// Whether `name` is an exercise the catalogue knows, so a number after it is part of its name.
    static func isExerciseName(_ name: String) -> Bool {
        WorkoutExerciseCatalog.exercise(named: name) != nil
    }

    /// `line` with its weights, and the punctuation that only held them, taken out.
    public static func withoutWeights(_ written: String) -> String {
        withoutWeights(written, isExerciseName: isExerciseName)
    }

    /// `text` with the weights taken out of every line. A line that was only a weight goes.
    public static func withoutWeights(inText text: String) -> String {
        lines(in: text).map { withoutWeights($0) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

extension WorkoutPlanExchangePacket {
    /// The shared workout inside, or nil for a trainer's plan (several days or sessions, structured
    /// exercises, changes to planned workouts), which keeps the plan review.
    public var sharedWorkout: SharedWorkout? {
        sharedWorkout(isExerciseName: ExchangeWorkoutLine.isExerciseName)
    }

    /// ``plan``, with the weights an older build left in a shared workout's lines taken out, so an import
    /// that skips the review (a Shortcut) doesn't hand the sender's weights over either. A trainer's
    /// plan is unchanged.
    public var planWithoutLineWeights: CoachPlan {
        guard let shared = sharedWorkout else { return plan }
        var cleaned = plan
        cleaned.days[0].sessions[0].conditioning = shared.lines.filter { !$0.isEmpty }.joined(separator: "\n")
        return cleaned
    }
}
