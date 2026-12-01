import Foundation

// Recipe step tags (owner 2026-11-30, design `cooked-alcohol-steps-design-2026-11-30.md` section 3,
// "Recipes already saved"): the steps of every recipe a person saved before tags existed are read once,
// when the update first runs on a device. Logged meals are never touched.

/// The one-time read of saved recipes' steps: each recipe's steps through ``RecipeStepReader/filled(_:)``
/// (which fills only the tags a step lacks, so a person's own timer or method is kept), and only the
/// recipes whose steps that changes are handed back to be saved. The app runs it once per device,
/// behind a latch, over the recipe book and the saved web recipes.
public nonisolated enum RecipeStepTagsMigration {
    /// What one pass produced: every recipe, read, in the order given, and the ones whose steps
    /// changed (the only ones to save).
    public struct Result: Equatable {
        /// Every recipe given, in order, each with its steps read.
        public var recipes: [RecipeDefinition]
        /// The recipes whose steps the read changed, in order.
        public var changed: [RecipeDefinition]
    }

    /// `recipes` with their steps read by `reading` (the step reader; a test may pass another).
    /// A recipe without steps, or whose steps already carry every tag the reader finds, is returned as
    /// it is and is not in ``Result/changed``. Nothing but `steps` changes, `updatedAt` included: the
    /// read is not the person's edit.
    public static func migrated(
        _ recipes: [RecipeDefinition],
        reading: ([RecipeStep]) -> [RecipeStep] = RecipeStepReader.filled
    ) -> Result {
        var result = Result(recipes: [], changed: [])
        result.recipes.reserveCapacity(recipes.count)
        for recipe in recipes {
            guard let read = readSteps(of: recipe, reading: reading) else {
                result.recipes.append(recipe)
                continue
            }
            result.recipes.append(read)
            result.changed.append(read)
        }
        return result
    }

    /// `recipe` with its steps read, or nil when it has none or the read changes nothing. A read that
    /// is not the same steps (another count, id or wording) is not kept: a part's `stepIDs` and the
    /// person's words depend on them.
    private static func readSteps(
        of recipe: RecipeDefinition, reading: ([RecipeStep]) -> [RecipeStep]
    ) -> RecipeDefinition? {
        guard let steps = recipe.steps, !steps.isEmpty else { return nil }
        let read = reading(steps)
        guard read != steps, read.count == steps.count,
              zip(read, steps).allSatisfy({ $0.id == $1.id && $0.text == $1.text }) else { return nil }
        var updated = recipe
        updated.steps = read
        return updated
    }
}
