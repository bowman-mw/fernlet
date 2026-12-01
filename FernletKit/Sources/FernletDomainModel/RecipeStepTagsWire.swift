import Foundation

// Recipe step tags on the friend wires (owner 2026-11-30, design `cooked-alcohol-steps-design-2026-11-30.md`
// section 3). A step's method, time range and heat are optional keys an older build's `RecipeStep`
// ignores, so they cost nothing where nothing is hashed. Two things still decide what a route sends:
//
// - The hash-covered exchange packet (a file, a Shortcut, a Messages card): an older reader re-hashes
//   the steps it decoded, without the keys it does not know, so a packet with tags would read as
//   corrupt. Schemes 1 and 2 carry no tags (``SharedRecipePayload/droppingStepTags()``), so those
//   packets' bytes and hash are what they were before tags and the receiver reads them again from the
//   words. Scheme 3 (a recipe with alcohol, never sent by a build before tags) carries them, timers of
//   up to two days included, so the friend's copy cooks its alcohol off as the sender's does.
// - A build before tags refuses a whole `.local` recipe (nearby share, pasted share text) with any step
//   timer over four hours (`ExchangeRecipePayloadValidator`, reached through its import), and a step's
//   time can now be up to two days. That route sends every tag but drops such a timer
//   (``SharedRecipePayload/withLegacyStepTimers()``); the receiver reads it again from the words.

extension RecipeStep {
    /// This step with every tag kept, except a timer a build before step tags refuses (over
    /// ``legacyMaxTimerSeconds``), which is dropped with the long end of its range. A newer receiver
    /// reads that time again from the step's words; the step is otherwise unchanged.
    public var withLegacyTimer: RecipeStep {
        guard let timer = durationSeconds, timer > Self.legacyMaxTimerSeconds else { return self }
        var copy = self
        copy.durationSeconds = nil
        copy.durationUpToSeconds = nil
        return copy
    }
}

extension SharedRecipePayload {
    /// True when any step, here or in a sub-recipe sent along, carries a tag or a timer only a build
    /// that reads tags accepts (over four hours).
    public var carriesStepTags: Bool {
        (steps ?? []).contains { $0.hasTags || ($0.durationSeconds ?? 0) > RecipeStep.legacyMaxTimerSeconds }
            || (subRecipes ?? []).contains { $0.carriesStepTags }
    }

    /// This payload with every step, here and in its sub-recipes, as a build before step tags sends it
    /// (``RecipeStep/strippedOfTags``): text and timer only, a timer over four hours dropped. The form
    /// the hash-covered exchange packet carries under every scheme, so its bytes and hash stay those
    /// of a build before tags. For steps without tags and timers within four hours it is the identity.
    public func droppingStepTags() -> SharedRecipePayload {
        var copy = self
        copy.steps = steps?.map(\.strippedOfTags)
        copy.subRecipes = subRecipes?.map { $0.droppingStepTags() }
        return copy
    }

    /// This payload with every step's tags kept but each timer an older receiver refuses dropped
    /// (``RecipeStep/withLegacyTimer``), here and in its sub-recipes: the nearby `.local` share, which
    /// a build before tags validates like pasted share text and would otherwise refuse whole.
    public func withLegacyStepTimers() -> SharedRecipePayload {
        var copy = self
        copy.steps = steps?.map(\.withLegacyTimer)
        copy.subRecipes = subRecipes?.map { $0.withLegacyStepTimers() }
        return copy
    }
}
