import Foundation
import AIContext
import AIProviders
import FernletDomainModel
import FernletFoundation
import FernletScoring
import FoodCatalog
import HealthKitGateway
import StoreCore

/// Read-side context the meal resolver needs from the app store.
///
/// Mirrors the `WorkoutSyncContext` host-protocol pattern so ``MealResolutionService`` depends on
/// this seam rather than the concrete `FernletStore` (plan §5d) — tests drive the cascade with a fake
/// host. `FernletStore` is the production conformer.
@MainActor
protocol MealResolutionContext: AnyObject {
    var settings: FernletSettings { get }
    var recipes: [RecipeDefinition] { get }
    /// The recipes saved from a web page or received from a friend (the recipe book's other half).
    /// Log meal reads them by full name too, and logs one the way the recipe book's Log does.
    var savedRecipes: [RecipeDefinition] { get }
    var foodCatalog: FoodCatalog { get }
    var todayKey: String { get }
    /// Routes the on-device meal-resolution model calls through the provider ladder (capability cap +
    /// device-local quota + audit). Rebuilt per read so a mid-session AI-toggle is reflected.
    var aiGate: FernletAIGate { get }
}

/// Ceilings above which a single quick-log is treated as an implausible resolution — almost always a
/// hallucinated multi-ingredient decomposition (the "2 burger patties" → 81,688 kcal bug) rather than
/// one real large meal.
///
/// Deliberately generous so a genuine big restaurant plate still passes. Shared by the decompose-tier
/// total guard (``MealDecompositionResolver``) and the resolution-level plausibility gate below so
/// both tiers agree on what "too big for one log" means.
enum MealPlausibility {
    /// A single quick-log whose meals sum past this many kcal is downgraded to review (gate) or
    /// rejected (decompose tier).
    static let maxSingleLogCalories = 4000
    /// A single AI decomposition summing past this many total grams (3 kg) is almost certainly bad.
    static let maxSingleLogGrams = 3000.0
}

/// The quick-log meal resolution cascade (cold whole-description catalog probe → AI dish
/// decomposition → candidate-constrained AI selection → deterministic lexicon → deterministic plan
/// → keyword-heuristic fallback) plus the catalog-grounded micronutrient fallback,
/// extracted from `FernletStore` (plan §5d).
///
/// Owns the FoundationModels meal dependencies
/// (``FoundationDishDecompositionModel``/`FoundationFoodSelectionModel`)
/// + ``MealBuilder`` + the `FoodCatalog` reads — keeping the AI providers off the
/// store/core path. Pure (no diary mutation); the store keeps the commit half.
/// `@MainActor`, holding its host `unowned` (the store owns the service). Every
/// multi-item resolution is folded to ONE meal, and every high-confidence result
/// passes the calorie plausibility gate before it may auto-commit.
@MainActor
final class MealResolutionService {
    private unowned let host: any MealResolutionContext

    init(host: any MealResolutionContext) {
        self.host = host
    }

    /// Best-effort micronutrient estimate for a manually-parsed meal, resolved from the food catalog
    /// so manual / heuristic-fallback meals no longer log an entirely empty micronutrient snapshot
    /// (Item 3). Returns empty `Micronutrients` when nothing usable matches — the gap is then left
    /// honest rather than fabricated. The estimate is the best catalog match's per-serving profile;
    /// macros on these meals are themselves estimates, so an unscaled nutrient profile is consistent.
    func fallbackMicronutrients(for description: String) -> Micronutrients {
        let normalizedName = FoodItemSearch.normalized(MealParser.mealName(from: description))
        if let exact = host.foodCatalog.exactNameMatch(forNormalized: normalizedName), exact.micronutrients.hasAnyValue {
            return exact.micronutrients
        }
        if let best = host.foodCatalog.results(
            for: description, limit: 1, context: .machineGenerated
        ).first, best.micronutrients.hasAnyValue {
            return best.micronutrients
        }
        return Micronutrients()
    }

    /// Returns `meal` with a catalog-derived micronutrient snapshot filled in when it currently has
    /// none. Leaves meals that already carry micronutrients (catalog/AI-resolved) untouched.
    func enrichingFallbackMicronutrients(_ meal: Meal, description: String) -> Meal {
        guard meal.micronutrientSnapshot.hasAnyValue == false else { return meal }
        let micros = fallbackMicronutrients(for: description)
        guard micros.hasAnyValue else { return meal }
        var enriched = meal
        enriched.micronutrientSnapshot = micros
        return enriched
    }

    /// Runs the quick-log resolution cascade WITHOUT writing anything to the diary, returning the
    /// resolved meals plus a confidence. Separating resolve from commit lets the UI review a
    /// low-confidence / fabricated result before it counts toward the day's totals.
    func resolveMeals(from rawDescription: String, type: MealType? = nil, date: String? = nil) async -> MealResolution {
        let targetDate = date ?? host.todayKey
        assert(!targetDate.isEmpty, "meal date required")
        // R5: an empty description has nothing to resolve — return the keyword fallback (always
        // reviewed) rather than dispatching, and charging, the AI gate on an empty prompt.
        guard rawDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            let empty = MealParser.parse(rawDescription, fallbackType: type)
            return MealResolution(meals: [empty], createdRecipes: [], confidence: .low, isFallback: true)
        }
        // Rewrite colloquial ingredient phrasing to the catalog's vocabulary before matching, so the
        // resolver binds the MEAT rather than an assembled fast-food dish ("burger patties" → "beef
        // patties", which the FNDDS "hamburger, on wheat bun" entries can't match).
        let description = Self.canonicalizedQuery(rawDescription)

        // The person's saved recipes are read first, by FULL name (review finding F15): all of the
        // text before anything splits it, so "chicken and waffles" is one serving of that recipe and
        // not one for each word. The name is read as typed first, then with its amount rewritten
        // ("two toast" is "2 toast"), then as fully rewritten above, so a recipe called "Toast" is
        // not lost to the toast rewrite.
        let recipes = namedRecipes
        if let whole = namedRecipePick(for: rawDescription),
           let resolution = savedRecipeResolution([whole], rest: nil, description: description, type: type) {
            return resolution
        }

        // Whole-description short-circuit (research §26 item 1.12): this must run before either AI
        // or deterministic decomposition so a catalog row that confidently represents the typed
        // food and household portion is not split into fabricated ingredients.
        if let resolution = wholeDescriptionResolution(description, type: type) { return resolution }

        // Then the parts: a split part, or a run of neighbouring parts, that is a saved recipe's full
        // name logs that recipe ("chili and a salad", "chicken and waffles and a coffee"), and only
        // the rest goes on to the catalog. One word out of a longer recipe name reads nothing, so
        // "chicken and rice" is chicken and rice. A text the catalog reads as ONE dish stays whole.
        if let reading = SavedRecipeMatch.reading(of: description, in: recipes),
           !isOneCatalogDish(description),
           let resolution = await savedRecipeResolution(reading, description: description, type: type) {
            return resolution
        }
        return await catalogResolution(description, type: type)
    }

    /// The saved recipe all of `rawDescription` names (F15's whole-text rule), read as typed, then
    /// with its amount rewritten, then fully rewritten (``canonicalizedQuery(_:)``). Nil when it names
    /// none. Log meal's typeahead asks this too, so the "Your recipe" row it shows is the recipe Save
    /// would read.
    func namedRecipePick(for rawDescription: String) -> SavedRecipeMatch.Pick? {
        let recipes = namedRecipes
        guard !recipes.isEmpty,
              !rawDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let spellings = [rawDescription, MealAmountText.canonicalized(rawDescription), Self.canonicalizedQuery(rawDescription)]
        return spellings.lazy.compactMap { SavedRecipeMatch.pick(for: $0, in: recipes) }.first
    }

    /// The resolution for one saved recipe the person picked by name (Log meal's "Your recipe" row):
    /// the same meal the whole-text rule logs, a tie and an unweighable line included, in the amount
    /// chosen under the row (the typed count when nil). Nil only for a recipe with no lines.
    func recipeResolution(for pick: SavedRecipeMatch.Pick, type: MealType?, amount: LoggedAmount? = nil) -> MealResolution? {
        guard let amount else {
            return savedRecipeResolution([pick], rest: nil, description: pick.recipe.name, type: type)
        }
        let picked = pick.at(servings: amount.servings)
        var resolution = savedRecipeResolution([picked], rest: nil, description: pick.recipe.name, type: type)
        if resolution?.meals.count == 1 { resolution?.meals[0].loggedAmount = amount }
        return resolution
    }

    /// The saved recipes ``SavedRecipeMatch`` read out of `description`, with what is left of the
    /// text resolved by the catalog cascade (its probe included, so "chili and 1 cup rice" reads the
    /// cup). Nil when a recipe cannot be built, and the text then resolves as if none were named.
    private func savedRecipeResolution(
        _ reading: SavedRecipeMatch.Reading, description: String, type: MealType?
    ) async -> MealResolution? {
        guard let remainder = reading.remainder else {
            return savedRecipeResolution(reading.picks, rest: nil, description: description, type: type)
        }
        // Built once before the cascade runs, so a recipe that cannot be built costs no model call.
        guard savedRecipeResolution(reading.picks, rest: nil, description: description, type: type) != nil else {
            return nil
        }
        let probed = wholeDescriptionResolution(remainder, type: type)
        let rest: MealResolution
        if let probed { rest = probed } else { rest = await catalogResolution(remainder, type: type) }
        return savedRecipeResolution(reading.picks, rest: rest, description: description, type: type)
    }

    /// Every recipe Log meal reads by name: the book's own and shared ones, and the ones saved from
    /// a web page that carry nutrition (the owner, 2026-11-30: "yes read web-imported recipes too").
    /// A web recipe with no nutrition is left out: by name it would log a meal of zero calories,
    /// where the catalog can answer the same words with real numbers.
    private var namedRecipes: [RecipeDefinition] {
        host.recipes + host.savedRecipes.filter(SavedRecipeService.hasMacros)
    }

    /// One meal from the saved recipes `picks`, each at its typed servings, followed by `rest` (what
    /// the cascade made of the remaining text). The confidence is the rest's, or high for recipes
    /// alone: a recipe named in full is the person's own answer. A tie between recipes is carried in
    /// `tiedRecipeNames`, which opens the review. A recipe line that cannot be weighed is left out
    /// and named in `unweighedRecipeLines`, which opens the review too (F15 re-run): the recipe used
    /// to be dropped, and its name resolved by the catalog at high confidence. Nil only when a
    /// recipe has no lines at all.
    ///
    /// A recipe from the web half logs as the recipe book logs it (`SavedRecipeService.makeMeal`:
    /// the page's nutrition for a serving, no foods of its own). Beside other foods in one meal it
    /// carries itself as one row, "<name> × servings", so the merged meal's rows add up to its total
    /// and the review can change its amount.
    private func savedRecipeResolution(
        _ picks: [SavedRecipeMatch.Pick], rest: MealResolution?, description: String, type: MealType?
    ) -> MealResolution? {
        let foodItems = host.foodCatalog.items(forRecipes: host.recipes)
        let webHalf = Set(host.savedRecipes.map(\.id))
        let mealType = type ?? MealParser.classifyMealType(description)
        let sharesTheMeal = picks.count > 1 || rest != nil
        var meals: [Meal] = []
        var unweighed: [String] = []
        for pick in picks {
            if webHalf.contains(pick.recipe.id) {
                var meal = SavedRecipeService.makeMeal(from: pick.recipe, mealType: mealType, servings: pick.servings)
                if sharesTheMeal {
                    meal.componentSnapshots = [MealComponentSnapshot(
                        name: pick.recipe.name, quantity: pick.servings, unit: RecipeUnit.serving.rawValue,
                        macros: meal.macros, micronutrients: meal.micronutrientSnapshot
                    )]
                }
                meals.append(meal)
                continue
            }
            guard let weighed = MealBuilder.weighedMealFromRecipe(
                pick.recipe, mealType: mealType, foodItems: foodItems, servings: pick.servings
            ) else { return nil }
            meals.append(weighed.meal)
            unweighed += weighed.unweighedLines
        }
        guard !meals.isEmpty else { return nil }
        let resolution = MealResolution(
            meals: meals + (rest?.meals ?? []),
            createdRecipes: [],
            confidence: rest?.confidence ?? .high,
            isFallback: rest?.isFallback ?? false,
            suggestedRecipe: rest?.suggestedRecipe,
            unmatchedItems: rest?.unmatchedItems ?? [],
            offeredRecipes: rest?.offeredRecipes ?? [],
            tiedRecipeNames: picks.filter(\.isTied).map(\.recipe.name) + (rest?.tiedRecipeNames ?? []),
            unweighedRecipeLines: unweighed + (rest?.unweighedRecipeLines ?? [])
        )
        return Self.plausibilityGated(Self.mergedIntoSingleMeal(resolution, description: description))
    }

    /// The cascade below the saved recipes and the whole-description probe: the normal path, then
    /// the models for what it did not settle, then the keyword fallback.
    private func catalogResolution(_ description: String, type: MealType?) async -> MealResolution {
        // The normal path answers first (the owner, 2026-11-30: "If it can be logged on the normal
        // path do that, if it needs more, like a from scratch recipe, then use the ai. Don't default
        // to the ai just because it's available"). It can log a description when a dish template
        // covers it, or when every typed item bound a food the catalog is sure of
        // (``foodBindsAreSettled(in:candidates:leader:)``); then no model is called, whether the
        // result commits or pauses for review. A model runs only for what is left: an item nothing
        // settled on, a dish with no template, the keyword fallback.
        // A meal typed in the app's language is read in the catalog's English for the tiers that match
        // it (``FoodQueryTranslation``); its names stay as typed. English alone changes nothing here.
        let meal = FoodQueryTranslation.meal(description)
        let read = meal.map { Self.canonicalizedQuery($0.text) } ?? description
        let resolution = await englishCatalogResolution(read, typed: description, type: type)
        return meal.map { Self.named(resolution, asTypedIn: $0) } ?? resolution
    }

    /// `resolution` with the English item names the catalog tiers matched turned back into the words
    /// typed: a one-food meal's name and the items nothing matched.
    static func named(_ resolution: MealResolution, asTypedIn meal: FoodQueryTranslation.MealReading) -> MealResolution {
        func typed(_ name: String) -> String {
            let original = meal.typed(for: name, spelling: canonicalizedQuery)
            return original == name ? name : original.capitalized
        }
        var resolution = resolution
        resolution.meals = resolution.meals.map { meal in
            var meal = meal
            meal.name = typed(meal.name)
            return meal
        }
        resolution.unmatchedItems = resolution.unmatchedItems.map(typed)
        return resolution
    }

    /// ``catalogResolution(_:type:)`` over the text in the catalog's English. `typed` is the text as the
    /// person wrote it, which names the meal and is what the models read.
    private func englishCatalogResolution(_ description: String, typed: String, type: MealType?) async -> MealResolution {
        // A text that is ONE catalog dish is read whole, joiners and all (review finding F3): "peanut
        // butter and jelly sandwich" used to split into peanut butter plus a jelly sandwich.
        let resolving = isOneCatalogDish(description) ? MealItemSplitter.markedWhole(description) : description
        let candidates = host.foodCatalog.candidates(for: resolving)
        let normal = normalPathAnswer(resolving, naming: typed, type: type, candidates: candidates)
        if let normal, normal.isSettled { return normal.resolution }
        if host.settings.aiStatus != .off,
           let modelled = await budgetedModelResolution(typed, type: type, candidates: candidates) {
            return modelled
        }
        if let normal { return normal.resolution }

        // Keyword-heuristic fallback: fabricated macros, no catalog grounding — always reviewed.
        // Still try to ground its micronutrients in the catalog so the snapshot isn't fully empty.
        var parsed = MealParser.parse(description, fallbackType: type)
        if typed != description { parsed.name = MealParser.mealName(from: typed) }
        let fallback = enrichingFallbackMicronutrients(parsed, description: description)
        return MealResolution(meals: [fallback], createdRecipes: [], confidence: .low, isFallback: true)
    }

    /// What the tiers that call no model made of a description, and whether that settles it.
    private struct NormalPathAnswer {
        /// The template or plan tier's resolution, already merged and plausibility-gated.
        let resolution: MealResolution
        /// Whether every typed item is accounted for by a catalog food that says what was typed, so
        /// no model is needed: the answer logs or opens the review sheet on its own confidence. An
        /// answer that is not settled still stands when the models are off, fail or run out of time.
        let isSettled: Bool
    }

    /// The deterministic tiers, in order: the dish template lexicon, then the candidate-constrained
    /// plan. Nil when neither builds a meal.
    /// `description` is the text the tiers split (possibly marked whole); `naming` the text as typed,
    /// which names the merged meal.
    private func normalPathAnswer(
        _ description: String, naming: String, type: MealType?, candidates: [FoodSelectionCandidate]
    ) -> NormalPathAnswer? {
        // Deterministic tier 1 (M2): dish template lexicon — handles composite dishes.
        // The confidence comes from how well the template's components actually bound to catalog rows
        // (research §26 fixes 1.1/1.2): this tier used to assert `.high` unconditionally, which is how
        // a three-ingredient pizza decomposition — one component bound at score 58 against a floor of
        // 250 — auto-committed with no review sheet.
        if let lexicon = DishTemplateLexicon.resolve(description: description, mealType: type, catalog: host.foodCatalog) {
            // The dropped components and unbuildable dishes ride out as `unmatchedItems` so the review
            // sheet's existing "Couldn't find" card names them: a burger whose patty bound to nothing
            // must not present as a two-row meal with 62% of its declared mass silently gone.
            let resolution = MealResolution(
                meals: lexicon.meals,
                createdRecipes: [],
                confidence: lexicon.confidence,
                isFallback: false,
                unmatchedItems: lexicon.unmatchedItems
            )
            return NormalPathAnswer(
                resolution: Self.plausibilityGated(Self.mergedIntoSingleMeal(resolution, description: naming)),
                isSettled: lexicon.unmatchedItems.isEmpty
            )
        }

        // Deterministic tier 2: candidate-constrained plan. Its confidence is DERIVED from the binds
        // (research §26 fix 1.8's ledger), not asserted: this rung is where everything the template
        // tier declines lands, so hardcoding `.high` here simply relocated the defect fixes 1.1/1.2
        // closed one rung down — "burger and fries" answered with a Burger King burger plus chili
        // fries at `.high` and `unmatchedItems == []`, more confident and less disclosed than the
        // partial the template tier would have produced.
        let catalog = host.foodCatalog
        let leader: (String) -> UUID? = { catalog.scoredResults(for: $0, limit: 1).first?.item.id }
        guard let plan = FoundationFoodSelectionModel.deterministicPlan(
                description: description, candidates: candidates, fallbackType: type,
                personalization: host.foodCatalog.recentIngredientPersonalization()),
              let resolution = builtResolution(
                from: plan, candidates: candidates,
                confidence: Self.bindConfidence(for: plan, candidates: candidates, leader: leader)) else { return nil }
        return NormalPathAnswer(
            resolution: Self.plausibilityGated(Self.mergedIntoSingleMeal(resolution, description: naming)),
            // No `leader` here: a bind that says the typed words at a confident score names the
            // food, even when the catalog would lead with another variety of it. That doubt is the
            // review sheet's to settle; a model picking from this same pool knows no better, and for
            // "a big mac" it replaced the McDonald's row with a from-scratch burger.
            isSettled: Self.foodBindsAreSettled(in: plan, candidates: candidates, leader: nil)
        )
    }

    /// Whether the whole text names one catalog dish although it holds a joiner: the row a search for
    /// all of it leads with is the plain answer for all of it (`FoodPlainness.isPlainAnswer`) — a bare
    /// row such as "Peanut butter and jelly sandwich, NFS" or "Biscuit with gravy", or a hand-picked
    /// dish ("macaroni and cheese"). False for a text with one item, which needs no mark.
    private func isOneCatalogDish(_ description: String) -> Bool {
        guard MealItemSplitter.items(from: description).count > 1,
              let leader = host.foodCatalog.scoredResults(for: description, limit: 1).first else { return false }
        return FoodPlainness.isPlainAnswer(leader.item, for: description)
    }

    /// ``modelResolution(_:type:candidates:)`` inside ``modelBudget``.
    private func budgetedModelResolution(
        _ description: String, type: MealType?, candidates: [FoodSelectionCandidate]
    ) async -> MealResolution? {
        await Self.withinBudget(Self.modelBudget) { [self] in
            await modelResolution(description, type: type, candidates: candidates)
        }
    }

    /// The two on-device model tiers, tried only when the normal path did not settle the description
    /// (see `resolveMeals`). Both route through the store's AI gate (`standard` tier, user-invoked):
    /// the gate applies the sleepy/resting budget and charges one call per model dispatch. Nil when
    /// neither produced a meal, and at once when the first says the text names no food; a failure is
    /// logged and the caller falls back to the normal answer.
    private func modelResolution(
        _ description: String, type: MealType?, candidates: [FoodSelectionCandidate]
    ) async -> MealResolution? {
        let gate = host.aiGate
        // Primary (M1): model decomposes the dish from world knowledge, catalog supplies macros.
        do {
            let answer = try await FoundationDishDecompositionModel.decompose(
                MealDecompositionPayload(mealDescription: description, fallbackMealType: type, promptLanguage: .forApp()),
                catalog: host.foodCatalog,
                gate: gate
            )
            switch answer {
            case .noFoodNamed:
                // A text that names no food is the normal path's to answer, at the review sheet.
                return nil
            case .nothing:
                break
            case .meal(let resolved):
                return Self.plausibilityGated(MealResolution(meals: [resolved.meal], createdRecipes: [], confidence: resolved.confidence, isFallback: false, suggestedRecipe: resolved.suggestedRecipe))
            }
        } catch {
            // Recovery: the cascade continues to the next tier; name the fall-through so a model
            // failure is not indistinguishable from "the tier had nothing to say".
            FernletAuditLog.log(
                "mealResolution.decomposeTier.failed",
                context: ["error": error.localizedDescription]
            )
        }

        // Secondary AI: candidate-constrained selection (catalog-grounded, high confidence).
        do {
            if let plan = try await FoundationFoodSelectionModel.resolve(
                FoodSelectionPayload(mealDescription: description, candidates: candidates, fallbackMealType: type, promptLanguage: .forApp()),
                gate: gate
            ), let resolution = selectionResolution(plan, description: description, candidates: candidates) {
                return Self.plausibilityGated(Self.mergedIntoSingleMeal(resolution, description: description))
            }
        } catch {
            // Recovery: the caller falls back to the normal path's answer.
            FernletAuditLog.log(
                "mealResolution.selectionTier.failed",
                context: ["error": error.localizedDescription]
            )
        }
        return nil
    }

    /// The model's selection plan as a resolution, one catalog food kept for each typed food
    /// (`OnePickPerItem`, food search review 2026-11-29, F5). A plan that lost a pick, or still holds
    /// more foods than the text names, is `.low`, so the review sheet opens; any other keeps the
    /// retrieval-gated `.high` the tier always claimed.
    private func selectionResolution(
        _ plan: FoodSelectionPlan, description: String, candidates: [FoodSelectionCandidate]
    ) -> MealResolution? {
        let checked = Self.onePickPerItem(plan, description: description, candidates: candidates)
        return builtResolution(
            from: checked.plan,
            candidates: candidates,
            confidence: checked.needsReview ? .low : Self.retrievalGatedConfidence(.high, for: checked.plan, candidates: candidates)
        )
    }

    /// `plan` with one pick kept for each typed food, and whether the person should review it.
    /// Static/pure so a test can hand it a plan no model wrote. A pick bound to no candidate is left
    /// for `builtResolution` to drop. R2: bounded by the plan's items × their ingredients.
    static func onePickPerItem(
        _ plan: FoodSelectionPlan, description: String, candidates: [FoodSelectionCandidate]
    ) -> (plan: FoodSelectionPlan, needsReview: Bool) {
        var slots: [(item: Int, ingredient: Int)] = []
        var picks: [FoodItem] = []
        for (itemIndex, item) in plan.items.enumerated() {
            for (ingredientIndex, ingredient) in item.ingredients.enumerated() {
                guard let bound = candidates.first(where: { $0.id == ingredient.candidateId }) else { continue }
                slots.append((itemIndex, ingredientIndex))
                picks.append(bound.foodItem)
            }
        }
        let outcome = OnePickPerItem.outcome(for: picks, description: description)
        guard outcome.isChanged else { return (plan, outcome.needsReview) }
        let kept = Set(outcome.keptIndexes)
        var dropped: [Int: Set<Int>] = [:]
        for (index, slot) in slots.enumerated() where !kept.contains(index) {
            dropped[slot.item, default: []].insert(slot.ingredient)
        }
        var trimmed = plan
        trimmed.items = plan.items.enumerated().compactMap { itemIndex, item in
            var item = item
            item.ingredients = item.ingredients.enumerated()
                .filter { dropped[itemIndex]?.contains($0.offset) != true }
                .map(\.element)
            return item.ingredients.isEmpty ? nil : item
        }
        return (trimmed, true)
    }

    /// How long Save waits for the on-device model before it uses the normal path's answer (food
    /// search review 2026-11-29, F6, the owner's call of 2026-11-30). Save sat on "Matching" for
    /// about 70 s on "a coffee and a muffin" while a generation ran to the end of the context window.
    static let modelBudget: Duration = .seconds(15)

    /// `operation`'s answer, or nil once `budget` has passed. The late operation is cancelled and its
    /// answer, if one ever comes, is discarded; the caller does not wait for it. Everything here runs
    /// on the main actor, so the answer never crosses an isolation boundary. `timeoutEvent` names the
    /// audit line a timeout writes (the launch's companion thought races here too).
    static func withinBudget<Answer>(
        _ budget: Duration,
        timeoutEvent: String = "mealResolution.modelTier.timedOut",
        _ operation: @escaping @MainActor () async -> Answer?
    ) async -> Answer? {
        let race = BudgetRace<Answer>()
        let (signals, signal) = AsyncStream<Void>.makeStream()
        let work = Task { @MainActor in
            let answer = await operation()
            race.finish(answer)
            signal.yield()
        }
        let timer = Task { @MainActor in
            do {
                try await Task.sleep(for: budget)
            } catch {
                return  // Cancelled: the work answered first, and has already signalled.
            }
            signal.yield()
        }
        // R2: the first signal ends the wait; one always comes, from the work or from the timer.
        for await _ in signals { break }
        timer.cancel()
        guard race.isFinished else {
            race.isAbandoned = true
            work.cancel()
            FernletAuditLog.log(timeoutEvent, context: ["seconds": "\(budget.components.seconds)"])
            return nil
        }
        return race.answer
    }

    private func wholeDescriptionResolution(_ description: String, type: MealType?) -> MealResolution? {
        let read = FoodQueryTranslation.meal(description).map { Self.canonicalizedQuery($0.text) } ?? description
        guard let probe = WholeDescriptionFoodProbe.match(
            description: read, catalog: host.foodCatalog
        ), let resolution = Self.probeResolution(probe, description: description, type: type) else { return nil }
        return Self.plausibilityGated(resolution)
    }

    /// Builds the one-row whole-description result in the food's validated nutrition basis. A
    /// stripped brand is both surfaced and stamped `.low`; an unstripped high-floor match remains a
    /// normal catalog food match. Internal so focused tests can verify synthetic basis edge cases.
    static func probeResolution(
        _ probe: WholeDescriptionFoodProbe.Match,
        description: String,
        type: MealType?
    ) -> MealResolution? {
        let confidence: MealResolutionConfidence = probe.unmatchedItems.isEmpty ? .high : .low
        let ingredient = FoodSelectionIngredient(
            candidateId: 1,
            foodName: probe.item.name,
            quantity: probe.ingredientQuantity,
            unit: probe.ingredientUnit,
            bindScore: probe.score
        )
        guard let meal = MealBuilder.mealFromIngredients(
            itemName: description,
            resolvedIngredients: [(ingredient, probe.item)],
            mealType: type ?? MealParser.classifyMealType(description),
            confidenceToken: confidence.mealConfidence.token,
            source: MealLogSource.manual
        ) else { return nil }
        return MealResolution(
            meals: [meal],
            createdRecipes: [],
            confidence: confidence,
            isFallback: false,
            unmatchedItems: probe.unmatchedItems
        )
    }

    /// Builds a resolution from a candidate-constrained selection plan, or `nil` when the plan yields
    /// no meals. Shared by the AI-secondary and deterministic tier-2 paths, which differ in how they
    /// obtain `plan` AND in what `confidence` they can honestly claim.
    ///
    /// **`confidence` is a parameter, and that is the fix.** It was hardcoded `.high` here — for both
    /// callers — which is the same defect research §26 fix 1.1 closed one rung up in the template
    /// tier. The AI-selection caller still claims `.high` (a model that picked from a constrained
    /// candidate list is claiming the pick, and re-judging that claim is not this fix's business) —
    /// but since research §26 fix 1.10 that claim passes through
    /// ``retrievalGatedConfidence(_:for:candidates:)``, which caps it at `.low` when the pick is a row
    /// a CORRECTION promoted into the pool rather than one retrieval found. The deterministic caller
    /// passes ``bindConfidence(for:candidates:leader:)``.
    private func builtResolution(
        from plan: FoodSelectionPlan,
        candidates: [FoodSelectionCandidate],
        confidence: MealResolutionConfidence
    ) -> MealResolution? {
        guard let result = MealBuilder.meals(
            from: plan,
            candidates: candidates,
            recipes: host.recipes,
            foodItems: candidates.map(\.foodItem) + host.foodCatalog.items(forRecipes: host.recipes)
        ), result.meals.isEmpty == false else { return nil }
        return Self.planResolution(result, confidence: confidence, unmatchedItems: plan.unmatchedItems)
    }

    /// The resolution a plan tier hands out: its meals, its multi-ingredient recipes as OFFERS for the
    /// review (never `createdRecipes`, which a commit mints), and the plan's unmatched split items —
    /// `MealResolution.needsReview` treats partial coverage as review-worthy, so a meal missing half of
    /// what was typed pauses instead of committing at high confidence. Static so a test can hold the
    /// offer rule without a host (bug confirmation 2026-10-15, food-ai §4).
    static func planResolution(
        _ result: MealBuilder.PlanResult,
        confidence: MealResolutionConfidence,
        unmatchedItems: [String]
    ) -> MealResolution {
        MealResolution(
            meals: result.meals,
            createdRecipes: [],
            confidence: confidence,
            isFallback: false,
            unmatchedItems: unmatchedItems,
            offeredRecipes: result.offeredRecipes,
            tiedRecipeNames: result.tiedRecipeNames,
            unweighedRecipeLines: result.unweighedRecipeLines
        )
    }

    /// The confidence a deterministic tier-2 plan's binds actually justify: `.high` only when every
    /// item bound at least one food AND every bound food cleared `FoodItemSearch.confidentBindScore`
    /// against the item it was bound for AND states every word of that item whole; `.low` otherwise.
    ///
    /// The same discipline `DishTemplateBindQuality` gives the template tier: `.high` only when every
    /// component bound, and every bind cleared the confident floor. `.medium` is deliberately never
    /// produced, for the reason `DishTemplateBindQuality.confidence` states — `needsReview` is
    /// `== .low`, so a `.medium` would still auto-commit and close nothing.
    ///
    /// **Scored against the WHOLE item name, not its sub-phrases.** `deterministicIngredients`
    /// admits a candidate on its best score over any sub-phrase of the item, which is right for
    /// admission (a composite item legitimately reaches its food through a shorter phrase) and far
    /// too generous for confidence: any row merely CONTAINING one typed word earns the +250 substring
    /// bonus for that one-word phrase, so every bind would look confident. Scoring the full item name
    /// asks the question confidence actually turns on — how well does this row match what was typed?
    ///
    /// **And every bound row must STATE each typed word whole.** A score alone cannot say so: the
    /// scorer's +500 prefix and +250 substring bonuses reward a word found INSIDE a longer one, so
    /// `apple` scores *APPLEBEE'S, chili* 749, past the confident floor, and — once the 2026-09-29
    /// round's F6 retype moved the misfiled *Apple & Cheese Tray* out of the generic tier — a quick
    /// log of "apple" auto-committed a cup of chili. `FoodItemSearch.nameStatesQueryAsWords` asks
    /// whether the name says the word (or its regular plural/singular), and a bind that only carries
    /// it inside another word pauses at review (fix round 1, finding u1-L-R1).
    ///
    /// **And a GUESSED amount must be one serving.** When the item names a food and no unit
    /// ("honey", "pineapple", "3 bananas"), the tier binds `preferredRecipeUnit` — a recipe tap's
    /// default — and after the 2026-09-29 round's F1(b) and F4a that default converts where it used
    /// to fail: "honey" auto-committed a cup (1,112 kcal), "salt" a cup of salt, "pineapple" a whole
    /// one. `FoodItem.guessedUnitIsOneServing` says whether the guess is one serving the data vouches
    /// for (a single stated volume measure, a named item within 350 g and 500 kcal); when it is not,
    /// the plan pauses for review with the bind in place (fix round 1, findings u2-C-U2-1, u2-L-M3).
    ///
    /// **The wrong VARIETY**, a bind that states every word and is still not the food
    /// (`burger and fries` once bound *Potato, french fries, with chili*), is caught by the leader
    /// check in ``foodBindsAreSettled(in:candidates:leader:)`` since the fix round's F2 (2026-11-30);
    /// `DishTemplateBindAuditTests.planTierLogsBurgerAndFriesFromPlainRows` pins the plain binds.
    ///
    /// Caps a tier's claimed confidence at `.low` when the plan bound a food that never earned its
    /// place in the candidate pool by RETRIEVAL — the correction-memory gate on the AI-selection tier
    /// (research §26 fix 1.10, review finding M5).
    ///
    /// **Why the AI tier needs one and the deterministic tiers do not.** Both draw from
    /// `FoodCatalog.candidates(for:)`, and since fix 1.10 that pool can contain one row the user's own
    /// correction PROMOTED — placed at rank 1 by id, deliberately bypassing the FTS gate and the
    /// scorer's floors. The deterministic tier re-derives every bind from an alias-free index
    /// (`FoundationFoodSelectionModel.deterministicIngredients`) and re-scores it in
    /// ``bindConfidence(for:candidates:leader:)``, so a promoted row that matches nothing typed can never
    /// bind, let alone bind confidently. The model tier had no such re-derivation: it saw the promoted
    /// row as candidate #1 of its prompt and `.high` was stamped unconditionally, so a stale or
    /// mistaken correction could auto-commit a meal with no review sheet — precisely the class of
    /// silent wrong answer fixes 1.1/1.2 closed one rung down.
    ///
    /// **Deliberately narrow.** It does not re-judge the model's pick (the doc on
    /// `builtResolution(from:candidates:confidence:)` explains why that is not this fix's business);
    /// it asks only whether the picked row could have been retrieved for that item at all — so it is
    /// **a no-op for any ingredient that clears the retrieval floor against the item it is bound to**.
    ///
    /// That is deliberately NOT the same as "a no-op on uncorrected devices", and the 2026-08-23
    /// review measured the difference: pool admission scores sub-phrases of the whole DESCRIPTION,
    /// while this scores sub-phrases of the SPLIT ITEM NAME the row was bound to, so a cross-item bind
    /// — a row admitted for "fries" and then bound to the "burger" item — demotes even with no
    /// correction in play. Measured at roughly 1 in 15 ordinary multi-item plans, and every demotion
    /// the review produced deserved a review sheet, so the asymmetry errs in the safe direction: the
    /// cost is a pause, never a silent commit.
    static func retrievalGatedConfidence(
        _ claimed: MealResolutionConfidence,
        for plan: FoodSelectionPlan,
        candidates: [FoodSelectionCandidate]
    ) -> MealResolutionConfidence {
        let foodItems = candidates.map(\.foodItem)
        guard foodItems.isEmpty == false else { return claimed }
        // R2: bounded by the plan's split items, each carrying a bounded ingredient list.
        for item in plan.items {
            let scores = FoundationFoodSelectionModel.bestSubPhraseScores(for: item.name, foodItems: foodItems)
            for ingredient in item.ingredients {
                guard let bound = candidates.first(where: { $0.id == ingredient.candidateId }) else { continue }
                guard (scores[bound.foodItem.id] ?? Int.min) >= FoodItemSearch.minimumBindScore else { return .low }
            }
        }
        return claimed
    }

    /// Static/pure so `DishTemplateBindAuditTests` can exercise it without a host.
    ///
    /// `.high` needs two things: every food bind settled (``foodBindsAreSettled(in:candidates:leader:)``)
    /// and every amount the person's own or one serving the data vouches for.
    static func bindConfidence(
        for plan: FoodSelectionPlan, candidates: [FoodSelectionCandidate], leader: ((String) -> UUID?)? = nil
    ) -> MealResolutionConfidence {
        guard foodBindsAreSettled(in: plan, candidates: candidates, leader: leader) else { return .low }
        // R2: bounded by the split items, each bound to at most one food by `deterministicIngredients`.
        for item in plan.items {
            for ingredient in item.ingredients {
                guard let bound = candidates.first(where: { $0.id == ingredient.candidateId }),
                      !isUnnamedProduct(bound.foodItem, typed: item.name),
                      guessedAmountIsOneServing(ingredient, of: bound.foodItem, itemName: item.name) else { return .low }
            }
        }
        return .high
    }

    /// Whether `foodItem` is one company's product that the typed text did not name: a branded or
    /// restaurant row none of whose brand words was typed. Such a row never logs on its own (food
    /// search review 2026-11-29, F2): "low fat greek yogurt" led with a maker's "Low-Fat Greek Yogurt,
    /// Guacamole", which says every typed word at 989 and is a dip. It opens the review sheet instead.
    /// R2: bounded by the brand's words × the typed words.
    static func isUnnamedProduct(_ foodItem: FoodItem, typed: String) -> Bool {
        guard foodItem.dataType == .branded || foodItem.dataType == .restaurant else { return false }
        let typedWords = Set(FoodItemSearch.searchTokens(in: typed))
        let brandWords = FoodItemSearch.normalized(foodItem.brandSource ?? "").split(separator: " ").map(String.init)
        return !brandWords.contains { $0.count >= 3 && typedWords.contains($0) }
            && !FoodBrandLexicon.queryContainsBrandToken(FoodItemSearch.normalized(typed))
    }

    /// Whether every typed item of `plan` bound a food the catalog is sure of — the FOOD half of
    /// ``bindConfidence(for:candidates:leader:)``, and what decides whether a model is needed at all.
    ///
    /// A bind is settled one of two ways (food search review 2026-11-29, F2, the owner's call of
    /// 2026-11-30):
    /// - **It is the plain food for the item** (`FoodPlainness.bareFloor`): the hand-picked default
    ///   or a bare row — "Milk, NFS" for "milk", white toast for "toast". Its score does not matter:
    ///   a bare row's name is short and USDA-shaped, so "Milk, whole" scores 120 for "whole milk" and
    ///   is still exactly what was typed.
    /// - **Or it clears the confident score, states every typed word, and is the row the catalog
    ///   ranks first for the item** (`leader`). The last condition is the variety check the score
    ///   could never make: "Rice, fried, meatless" states "rice" at 809, and is not what a search for
    ///   "rice" leads with. `leader` is nil in pure tests, which then check the first two alone.
    ///
    /// Static/pure so the audit suites can exercise it without a host.
    static func foodBindsAreSettled(
        in plan: FoodSelectionPlan, candidates: [FoodSelectionCandidate], leader: ((String) -> UUID?)? = nil
    ) -> Bool {
        guard plan.items.isEmpty == false, plan.unmatchedItems.isEmpty else { return false }
        let foodItems = candidates.map(\.foodItem)
        let index = FoodItemSearch.Index(foodItems: foodItems)
        // R2: bounded by the split items, each bound to at most one food by `deterministicIngredients`.
        for item in plan.items {
            guard item.ingredients.isEmpty == false else { return false }
            // The food the item names, its amount set aside (`MealAmountText.foodText`): "2 eggs" is
            // judged as "eggs". The scorer measures a phrase with its count still in it, which scored
            // a perfectly bound "2 eggs" at 58.
            let food = MealAmountText.foodText(of: item.name)
            let scores = Dictionary(
                FoodItemSearch.scoredResults(for: food, in: index, limit: foodItems.count)
                    .map { ($0.item.id, $0.score) },
                uniquingKeysWith: max
            )
            for ingredient in item.ingredients {
                guard let bound = candidates.first(where: { $0.id == ingredient.candidateId }) else { return false }
                if FoodPlainness.isPlainAnswer(bound.foodItem, for: food) { continue }
                guard let score = scores[bound.foodItem.id],
                      score >= FoodItemSearch.confidentBindScore,
                      FoodItemSearch.nameStatesQueryAsWords(bound.foodItem.name, query: food),
                      bound.isRemembered || leader.map({ $0(food) == bound.foodItem.id }) ?? true else { return false }
            }
        }
        return true
    }

    /// Whether a bind's AMOUNT is the person's or one serving the data vouches for: the item spelled
    /// out a unit, or the unit the tier guessed passes `FoodItem.guessedUnitIsOneServing`.
    private static func guessedAmountIsOneServing(
        _ ingredient: FoodSelectionIngredient, of foodItem: FoodItem, itemName: String
    ) -> Bool {
        guard let unit = RecipeUnit.normalized(ingredient.unit) else { return true }
        // A typed unit is the person's amount — unless the plan could not convert it on this food and
        // bound the food's own default instead (review finding F7): then the amount is a guess again.
        if let stated = FoundationFoodSelectionModel.statedUnit(in: itemName) { return stated == unit }
        return foodItem.guessedUnitIsOneServing(unit)
    }

    /// A single quick-log is ONE meal. The AI-selection, lexicon, and deterministic tiers each split a
    /// description into several plan items (e.g. "burger patties with cottage cheese and ketchup" → 3
    /// items) and `MealBuilder` turns each item into its OWN `Meal` — so one log fanned out into three
    /// separate diary entries. This folds a multi-meal resolution back into a single meal whose
    /// components are the UNION of the parts (macros + micronutrients summed). Single-meal resolutions
    /// (the AI decomposition tier and the keyword fallback) pass through unchanged. Static/pure so
    /// `MealBuilderTests` can exercise it directly.
    static func mergedIntoSingleMeal(_ resolution: MealResolution, description: String) -> MealResolution {
        guard resolution.meals.count > 1 else { return resolution }
        let parts = resolution.meals
        let components = parts.flatMap { $0.componentSnapshots }
        let macros = parts.reduce(Macros.zero) { $0.adding($1.macros) }
        var micronutrients = Micronutrients()
        for meal in parts { micronutrients.add(meal.micronutrientSnapshot) }
        // Name from the food components when we have them (accurate), else from the raw description.
        let name = components.isEmpty
            ? MealParser.mealName(from: description)
            : components.prefix(3).map(\.name).joined(separator: ", ")
        let merged = Meal(
            name: name,
            mealType: parts[0].mealType,
            macros: macros,
            macroSnapshot: macros,
            micronutrientSnapshot: micronutrients,
            componentSnapshots: components,
            mealSource: .manual,
            isAIFallback: parts.contains { $0.isAIFallback },
            quality: macros.protein >= Macros.goodProteinThreshold ? .good : .ok,
            confidence: Self.pessimisticConfidenceToken(of: parts),
            note: "Logged as one meal from your description.",
            source: parts[0].source
        )
        return MealResolution(
            meals: [merged],
            createdRecipes: resolution.createdRecipes,
            confidence: resolution.confidence,
            isFallback: resolution.isFallback,
            suggestedRecipe: resolution.suggestedRecipe,
            unmatchedItems: resolution.unmatchedItems,
            offeredRecipes: resolution.offeredRecipes,
            tiedRecipeNames: resolution.tiedRecipeNames,
            unweighedRecipeLines: resolution.unweighedRecipeLines
        )
    }

    /// The stamp a merged meal carries: the least-confident of its parts when they are all
    /// *estimate-grade*, and otherwise the first part's stamp exactly as before.
    ///
    /// **What this fixes.** `parts[0].confidence` made the persisted stamp depend on WORD ORDER:
    /// "smoothie and taco" wrote `foodMatch` while "taco and smoothie" wrote `roughEstimate` for the
    /// identical food. Among the three estimate-grade stamps the resolver tiers produce — `foodMatch`
    /// (matched a catalog row), `estimated`, `roughEstimate` (a low-confidence guess) — there IS an
    /// ordering, stated in their own `label` comments, and a merged row can only honestly carry the
    /// weakest one. `MealConfidence(persistedToken:)` resolves the legacy English spellings, so an
    /// older part cannot dodge the fold.
    ///
    /// **What this deliberately does NOT decide.** `MealConfidence` is documented as "the provenance
    /// stamp on a logged meal — how this row got its numbers", and most of its cases (`recipe`,
    /// `savedProduct`, `scannedLabel`, `repeated`, `corrected`…) name a SOURCE, not a rung on a
    /// confidence ladder — that ladder is `MealResolutionConfidence`. `MealBuilder.mealFromRecipe`
    /// stamps `recipe`, and those meals do reach this fold through `MealBuilder.meals(from:)` on both
    /// the AI-selection and deterministic tiers. Ranking `recipe` against `foodMatch` would be
    /// inventing an order the enum does not define, so any part carrying a stamp outside the
    /// estimate-grade set short-circuits to the pre-existing `parts[0]` behaviour: this function never
    /// relabels a recipe-backed merge, and never changes an answer this codebase gave before.
    /// `[recipe, roughEstimate]` therefore still stamps `recipe`, and `[foodMatch, recipe]` still
    /// depends on word order — an OPEN owner question, flagged rather than settled here.
    static func pessimisticConfidenceToken(of parts: [Meal]) -> String {
        guard let first = parts.first else { return MealConfidence.roughEstimate.token }
        let leastConfidentFirst: [MealConfidence] = [.roughEstimate, .estimated, .foodMatch]
        let stamps = parts.map { MealConfidence(persistedToken: $0.confidence) }
        guard stamps.allSatisfy({ stamp in stamp.map(leastConfidentFirst.contains) == true }) else {
            return first.confidence
        }
        for candidate in leastConfidentFirst where stamps.contains(candidate) {
            return candidate.token
        }
        return first.confidence
    }

    /// Rewrites colloquial ingredient phrasing to the catalog's vocabulary so the resolver matches the
    /// MEAT, not an assembled fast-food dish. The FNDDS `survey` set has entries like "Double hamburger,
    /// on wheat bun, 2 large patties" that outrank the plain `srLegacy` "Beef, ground, patty" — and since
    /// data-type is sorted ABOVE relevance score, no score bias can demote them. Rewriting "burger
    /// patty/patties" → "beef patty/patties" makes the query require the "beef" token, which the
    /// hamburger/bun entries lack, so the token gate excludes them. Only a STANDALONE "burger" (never
    /// "hamburger"/"cheeseburger") directly before "patty/patties" is rewritten, and non-beef patties
    /// (turkey/veggie/…) are left untouched. Internal/static so `MealBuilderTests` can exercise it.
    ///
    /// Then a plain "toast" becomes toasted white bread (``canonicalizedToast(_:)``).
    ///
    /// First of all, amounts and everyday short forms are rewritten into the spelling the tiers read
    /// (`MealAmountText`, review findings F7 and F8): "half a banana" is "0.5 banana", "two eggs" "2
    /// eggs", "200g" "200 g", "oj" "orange juice".
    static func canonicalizedQuery(_ description: String) -> String {
        canonicalizedToast(canonicalizedBurgerPatty(MealAmountText.canonicalized(description)))
    }

    /// The "burger patty" → "beef patty" half of ``canonicalizedQuery(_:)``.
    private static func canonicalizedBurgerPatty(_ description: String) -> String {
        let lower = description.lowercased()
        guard lower.range(of: #"\bburger\s+patt(?:y|ies)\b"#, options: .regularExpression) != nil else {
            return description
        }
        let nonBeef = ["turkey", "chicken", "veggie", "vegan", "plant", "black bean", "impossible",
                       "beyond", "salmon", "tuna", "pork", "bison", "lentil", "quinoa", "fish", "mushroom"]
        if nonBeef.contains(where: lower.contains) { return description }
        return description.replacingOccurrences(
            of: #"\bburger(\s+patt(?:y|ies))"#,
            with: "beef$1",
            options: [.regularExpression, .caseInsensitive]
        )
    }

    /// The words that may sit just before a plain "toast": none (it opens the text or follows a comma),
    /// a joiner ("eggs and toast"), or a word that says how much ("a toast", "slice of toast").
    private static let toastJoiners: Set<String> = ["and", "with", "plus"]
    private static let toastSingles: Set<String> = ["a", "an", "one", "1"]
    private static let toastAmounts: Set<String> = ["of", "slice", "slices", "piece", "pieces"]

    /// A plain "toast" read as toasted white bread, one slice unless an amount is given (owner,
    /// 2026-11-29: "2 eggs and toast" logged French toast sticks).
    ///
    /// The catalog has no row named "toast": its survey layer, sorted above every other, carries "toast"
    /// only in French toast, and the plain "Bread, white, commercially prepared, toasted" scores far below
    /// it for the bare word. "toasted white bread" binds that row with a confident score, and the order
    /// matters: "white bread toasted" put "eggs white" side by side and bound the eggs to egg whites.
    /// A word before "toast" that names another food or a kind ("French", "Texas", "avocado", "rye",
    /// "buttered") leaves it alone; only no word, a joiner, a single, a number or an amount word rewrites.
    static func canonicalizedToast(_ description: String) -> String {
        var result = ""
        var rest = Substring(description)
        // R2: each pass consumes one "toast"; a meal typed in one field names a few at most.
        for _ in 0..<8 {
            guard let match = rest.range(of: #"\btoasts?\b"#, options: [.regularExpression, .caseInsensitive]) else {
                break
            }
            result += toastRewrite(before: rest[..<match.lowerBound], toast: rest[match])
            rest = rest[match.upperBound...]
        }
        return result + rest
    }

    /// The text before one "toast" plus that "toast", rewritten by ``canonicalizedToast(_:)``'s rule. A
    /// comma or "&" just before it reads like no word at all: the pattern wants a word then only spaces.
    private static func toastRewrite(before: Substring, toast: Substring) -> String {
        let plain = "toasted white bread"
        guard let previous = before.range(of: #"[A-Za-z0-9]+\s*$"#, options: .regularExpression) else {
            return String(before) + "1 slice " + plain
        }
        let word = before[previous].trimmingCharacters(in: .whitespaces).lowercased()
        let head = before[..<previous.lowerBound]
        if toastJoiners.contains(word) { return String(before) + "1 slice " + plain }
        if toastSingles.contains(word) { return String(head) + "1 slice " + plain }
        if let count = Int(word), count > 1 { return String(head) + "\(count) slices " + plain }
        if toastAmounts.contains(word) { return String(before) + plain }
        return String(before) + String(toast)
    }

    /// Belt-and-suspenders plausibility gate applied to every high-confidence resolution before it can
    /// auto-commit — the one guard that catches EVERY tier, including the AI candidate-selection path.
    /// When a single quick-log's meals sum past `MealPlausibility.maxSingleLogCalories` the resolution
    /// is almost certainly wrong (a hallucinated multi-item decomposition — the "2 burger patties" →
    /// 81,688 kcal bug), so it is DOWNGRADED to `.low` rather than dropped: that flips `needsReview`
    /// on, pausing the flow at the pre-log review sheet instead of silently logging tens of thousands
    /// of calories. Already-low resolutions (e.g. the keyword fallback) pass through unchanged.
    /// Internal (not private) so `MealBuilderTests` can exercise it directly. Pure/static — no host state.
    static func plausibilityGated(_ resolution: MealResolution) -> MealResolution {
        guard resolution.confidence != .low else { return resolution }
        let totalCalories = resolution.meals.reduce(0) { $0 + $1.macros.calories }
        guard totalCalories > MealPlausibility.maxSingleLogCalories else { return resolution }
        return MealResolution(
            meals: resolution.meals,
            createdRecipes: resolution.createdRecipes,
            confidence: .low,
            isFallback: resolution.isFallback,
            suggestedRecipe: resolution.suggestedRecipe,
            unmatchedItems: resolution.unmatchedItems,
            offeredRecipes: resolution.offeredRecipes,
            tiedRecipeNames: resolution.tiedRecipeNames,
            unweighedRecipeLines: resolution.unweighedRecipeLines
        )
    }
}

/// The state of one ``MealResolutionService/withinBudget(_:timeoutEvent:_:)`` race: the operation's answer once it
/// has one, unless the wait was already abandoned.
@MainActor
private final class BudgetRace<Answer> {
    private(set) var answer: Answer?
    private(set) var isFinished = false
    var isAbandoned = false

    func finish(_ answer: Answer?) {
        guard !isAbandoned else { return }
        self.answer = answer
        isFinished = true
    }
}
