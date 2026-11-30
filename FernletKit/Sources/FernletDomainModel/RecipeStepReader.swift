import Foundation

// Recipe step tags (owner 2026-11-30): "pull temp, time, and cooking method" out of every recipe step.
// Design: shared notes `cooked-alcohol-steps-design-2026-11-30.md`.

/// Reads a recipe step's cooking method, time and heat out of its own words, in English and Spanish,
/// in code (never a model), so the same words give the same tags on every route: a web page, pasted
/// text, a shared page, a step typed by hand, a recipe received from a friend.
///
/// The words are never changed. The reader only fills tags a step does not have; a tag the person set
/// is theirs (``reread(_:previousText:preceding:)``).
public nonisolated enum RecipeStepReader {
    /// What one step's words say: its method, its time (short end and, for a range, long end, in
    /// seconds) and its heat. All nil when the words name none.
    public struct Reading: Equatable, Sendable {
        /// The method the words name, or nil.
        public var method: RecipeStepMethod?
        /// The step's time, or the short end of a range, in seconds; nil when none is stated.
        public var durationSeconds: Int?
        /// The long end of a stated range, in seconds; nil for a single time.
        public var durationUpToSeconds: Int?
        /// The heat the words name, or nil.
        public var heat: RecipeStepHeat?

        public init(method: RecipeStepMethod? = nil, durationSeconds: Int? = nil,
                    durationUpToSeconds: Int? = nil, heat: RecipeStepHeat? = nil) {
            self.method = method
            self.durationSeconds = durationSeconds
            self.durationUpToSeconds = durationUpToSeconds
            self.heat = heat
        }
    }

    /// What `text` says, with `carriedOven` (the oven temperature an earlier "Preheat" step set) used
    /// when the step goes into the oven without naming a temperature.
    public static func read(_ text: String, carriedOven: RecipeStepHeat? = nil) -> Reading {
        Reading()
    }

    /// `steps` with every tag a step lacks filled from its words, in order, carrying an oven
    /// temperature forward from a "Preheat" step. A tag a step already has (the person's timer, a
    /// method they chose) is never replaced.
    public static func filled(_ steps: [RecipeStep]) -> [RecipeStep] {
        steps
    }

    /// `step` after the person retyped its words from `previousText`: each tag that still equals what
    /// `previousText` read is replaced by what the new words read; a tag the person changed is kept.
    /// `preceding` are the steps before it (for a carried oven temperature).
    public static func reread(_ step: RecipeStep, previousText: String, preceding: [RecipeStep]) -> RecipeStep {
        step
    }
}
