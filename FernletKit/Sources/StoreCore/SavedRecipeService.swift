import Foundation
import Observation
import FernletPersistence
import FernletDomainModel
import FernletScoring

/// Owns saved recipes in memory and persists them to their own per-row store. Mirrors ``CustomItemService``:
/// mutations are queued per-row and flushed via an APPEND/UPSERT-ONLY repository, so flushing a stale set
/// can't delete rows synced in from another device.
///
/// Collaborators: the injected `SavedRecipeRepositoring` store (concretely CloudKitSync's
/// `SavedRecipeRepository` — this protocol inversion is what keeps StoreCore free of any CloudKitSync
/// dependency) and `FernletStore`, which owns the instance, routes web imports, mesh recipe shares, and
/// manual saves through ``add(_:)``, and calls ``reloadFromStore()`` on remote CloudKit changes. Beyond
/// storage, the type also hosts one pure recipe convenience, ``makeMeal(from:mealType:servings:)`` (recipe →
/// loggable meal). The share-sheet text it used to render moved to the app's `RecipeShareText` on
/// 2026-09-30, which renders both recipe halves in the sender's language.
///
/// Invariants: the buffer's pending queues are the sole un-persisted copy of a mutation —
/// ``flushPendingSave()`` clears each queue only after its confirmed write, and ``reloadFromStore()``
/// re-applies still-pending mutations after a failed flush, so a just-saved recipe is never silently
/// lost (the shared contract lives on ``DebouncedRowBuffer``). `@MainActor` and `@Observable`.
@MainActor
@Observable
public final class SavedRecipeService {
    /// The in-memory recipe list, newest-first for new saves, union-merged (deduplicated by id) on load.
    public private(set) var savedRecipes: [RecipeDefinition] = []

    @ObservationIgnored private let repository: any SavedRecipeRepositoring
    /// The shared debounced per-row queue — the sole un-persisted copy of local mutations (see
    /// ``DebouncedRowBuffer``). Its write closures capture `repository`, never `self`.
    @ObservationIgnored private let buffer: DebouncedRowBuffer<RecipeDefinition>

    /// Creates the service over its per-row store; `initialRecipes` seeds the list before the first load.
    public init(repository: any SavedRecipeRepositoring, initialRecipes: [RecipeDefinition] = []) {
        self.repository = repository
        self.buffer = DebouncedRowBuffer(
            upsert: { repository.upsert($0) },
            delete: { repository.delete(ids: $0) }
        )
        self.savedRecipes = initialRecipes.deduplicatedByID()
    }

    /// Async variant of ``loadSync()`` for the off-main initial load.
    public func loadAsync() async {
        savedRecipes = await repository.loadAsync().deduplicatedByID()
    }

    /// Replaces the in-memory list with the store's rows, union-merged by id.
    public func loadSync() {
        savedRecipes = repository.load().deduplicatedByID()
    }

    /// Re-reads the store (flushing any unsaved rows first), picking up recipe rows that synced in from
    /// another device. Call when a remote CloudKit change lands.
    public func reloadFromStore() {
        flushPendingSave()
        loadSync()
        // If the flush FAILED, its mutations survive only in the pending queues (the write rolled back), and
        // `loadSync()` just replaced `savedRecipes` with store contents that LACK them — dropping a just-saved
        // recipe from the list. Re-apply the still-pending mutations on top of the freshly loaded set (pending
        // upserts win by id via the same dedup used everywhere; pending deletes are removed), keeping the
        // queues intact so the next scheduled save retries. On a SUCCESSFUL flush both queues are empty, so
        // this is a no-op and `loadSync()` stays authoritative.
        guard buffer.hasPending else { return }
        let merged = (Array(buffer.pendingUpserts.values) + savedRecipes).deduplicatedByID()
        savedRecipes = merged.filter { !buffer.pendingDeletes.contains($0.id) }
    }

    /// Inserts a recipe at the top of the list, routing to ``update(_:)`` when its id already exists.
    /// A web-imported recipe replaces any prior recipe from the same source URL (matched under
    /// `RecipeSourceURLMatcher` normalization, the same rule ``recipe(matchingSourceURL:)`` uses) —
    /// the superseded rows are explicitly enqueue-deleted so the append-only store drops them too.
    public func add(_ recipe: RecipeDefinition) {
        // Id-guard: re-adding an already-present recipe (e.g. a double-tapped save routing the same fixed-id
        // fork through here) must not create a duplicate-identity row in this append-only store — route it
        // to the by-id update instead. `add` remains insert-at-top for genuinely new ids.
        if savedRecipes.contains(where: { $0.id == recipe.id }) {
            update(recipe)
            return
        }
        if let sourceURLString = recipe.webImport?.sourceURLString, !sourceURLString.isEmpty {
            // Replacing a same-source recipe means its old row must be explicitly deleted from the
            // append-only store (a full-replace save used to drop it implicitly). "Same source" is the
            // normalized match — a re-import whose URL differs only in host case or a fragment still
            // supersedes. FernletStore.addSavedRecipe mirrors this match for the sealed-photo cleanup;
            // the two must stay in agreement or re-imports strand photos.
            let supersededIDs = savedRecipes
                .filter { supersedes($0, sourceURLString: sourceURLString) && $0.id != recipe.id }
                .map { $0.id }
            savedRecipes.removeAll { supersedes($0, sourceURLString: sourceURLString) }
            for id in supersededIDs { buffer.enqueueDelete(id) }
        }
        savedRecipes.insert(recipe, at: 0)
        buffer.enqueueUpsert(recipe)
    }

    /// Inserts recipes at the top of the list and replaces nothing: copies from a household (step 2d), one of which
    /// may come from the same page as a recipe the person saved themself. An id that is there already, or that the
    /// person deleted, is left alone.
    public func addBeside(_ recipes: [RecipeDefinition]) {
        let deleted = deletedIDs
        // R2: bounded by the recipes handed in.
        for recipe in recipes where !savedRecipes.contains(where: { $0.id == recipe.id }) && !deleted.contains(recipe.id) {
            savedRecipes.insert(recipe, at: 0)
            buffer.enqueueUpsert(recipe)
        }
    }

    /// The ids the person deleted on any device, the ones not written yet among them.
    public var deletedIDs: Set<UUID> { repository.deletedIDs().union(buffer.pendingDeletes) }

    /// Whether `candidate` is an existing row that a new import from `sourceURLString` replaces.
    private func supersedes(_ candidate: RecipeDefinition, sourceURLString: String) -> Bool {
        guard let existing = candidate.webImport?.sourceURLString else { return false }
        return RecipeSourceURLMatcher.urlsMatch(existing, sourceURLString)
    }

    /// The saved recipe whose web-import source matches `urlString` under `RecipeSourceURLMatcher`
    /// normalization, or `nil`. This is the zero-network duplicate check: import paths call it BEFORE
    /// fetching, and on a hit they surface the existing recipe instead of touching the network
    /// (owner decision 2026-08-09).
    public func recipe(matchingSourceURL urlString: String) -> RecipeDefinition? {
        savedRecipes.first { candidate in
            guard let source = candidate.webImport?.sourceURLString else { return false }
            return RecipeSourceURLMatcher.urlsMatch(source, urlString)
        }
    }

    /// Replaces the stored recipe with the same id in place; unknown ids are ignored.
    public func update(_ recipe: RecipeDefinition) {
        guard let index = savedRecipes.firstIndex(where: { $0.id == recipe.id }) else { return }
        savedRecipes[index] = recipe
        buffer.enqueueUpsert(recipe)
    }

    /// Removes the recipe from the list and enqueues its per-row delete.
    public func delete(_ recipe: RecipeDefinition) {
        savedRecipes.removeAll { $0.id == recipe.id }
        buffer.enqueueDelete(recipe.id)
    }

    /// Returns whether the persisted rows were actually deleted. Threaded back so "delete everything" can
    /// report a failed per-row CloudKit delete (recipes left on disk to re-sync) instead of the funnel
    /// discarding it and claiming a complete wipe.
    public func reset() -> Bool {
        savedRecipes = []
        buffer.clear()
        return repository.deleteAll()
    }

    /// Writes any pending upserts/deletes to the store now; a failed write keeps that queue for
    /// retry (the full durability contract lives on ``DebouncedRowBuffer/flush()``).
    public func flushPendingSave() {
        buffer.flush()
    }

    /// Whether every change is in the store: false while one waits, or its write failed and is kept for another try.
    public var isSaved: Bool { !buffer.hasPending }

    /// Whether a saved recipe carries nutrition to log: any protein, carbs or fat from its web page
    /// or the importer's estimate. One without it logs as "Macros not available".
    public static func hasMacros(_ recipe: RecipeDefinition) -> Bool {
        guard let macros = recipe.webImport?.macros else { return false }
        return macros.protein > 0 || macros.carbs > 0 || macros.fat > 0
    }

    /// Builds a loggable `Meal` from a saved recipe, snapshotting its macros/micronutrients and
    /// classifying the meal type from the recipe name when the caller passes none. `servings` scales
    /// the snapshot: one from the recipe book's Log, the typed count from Log meal ("2 lasagna").
    public static func makeMeal(from recipe: RecipeDefinition, mealType: MealType?, servings: Double = 1) -> Meal {
        let scale = servings.isFinite && servings > 0 ? servings : 1
        let logsMacros = hasMacros(recipe)
        let macros = (recipe.webImport?.macros ?? Macros(protein: 0, carbs: 0, fat: 0)).scaled(by: scale)
        return Meal(
            name: recipe.name,
            mealType: mealType ?? MealParser.classifyMealType(recipe.name),
            macros: macros,
            macroSnapshot: macros,
            micronutrientSnapshot: (recipe.webImport?.micronutrients ?? Micronutrients()).scaled(by: scale),
            mealSource: .recipe,
            isAIFallback: false,
            quality: macros.protein >= Macros.goodProteinThreshold ? .good : .ok,
            confidence: logsMacros ? MealConfidence.recipe.token : MealConfidence.recipeNoMacros.token,
            note: logsMacros ? "Logged from URL recipe." : "Logged from URL recipe. Macros not available.",
            source: MealLogSource.webImport,
            loggedAmount: LoggedAmount(ChosenAmount(quantity: scale, unit: .servings), of: AmountSubject(recipe: recipe))
        )
    }
}
