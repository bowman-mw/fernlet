import Foundation
import AIContext
import FoodCatalog
import FernletDomainModel
import FernletScoring

#if canImport(FoundationModels)
import FoundationModels
#endif

/// Namespace answering "can this device run the on-device Foundation model right now?".
///
/// App-side call sites (the launch prewarm in `LaunchPreparationService`, the workout-adjust
/// affordance in `MoveView`) consult ``isFoundationModelAvailable`` to show or hide AI affordances
/// before any payload is built. This is a raw capability probe only — actual dispatch decisions
/// (user intent, daily budget, one-call charge) go through `FernletAIGate`, which reads the same
/// signal via ``SystemLanguageModelCapabilityProvider``.
public enum FoodSelectionAvailability {
    /// `true` when the default `SystemLanguageModel` reports `.available` (iOS 26+ with
    /// FoundationModels importable); `false` on incapable hardware, with Apple Intelligence
    /// disabled, or on SDKs without the framework. Delegates to the canonical probe,
    /// `SystemLanguageModelCapabilityProvider.isOnDeviceModelAvailable`, which carries the
    /// `#if canImport` / `#available` guards.
    public static var isFoundationModelAvailable: Bool {
        SystemLanguageModelCapabilityProvider.isOnDeviceModelAvailable
    }
}

/// On-device AI stage for meal food selection: turns a free-text meal description ("grilled cheese
/// and tomato soup") into a structured `FoodSelectionPlan` bound to numbered catalog candidates.
///
/// The app's meal-resolution pipeline calls ``resolve(_:gate:)`` with a de-identified
/// `FoodSelectionPayload` (description + numbered `FoodSelectionCandidate` list built app-side).
/// The model contributes judgment only — how to split the meal and which candidate numbers fit —
/// and can never introduce a food: the `@Generable` response carries candidate NUMBERS, which
/// `FoundationMealSelection` re-binds to real catalog foods, dropping unknown numbers,
/// normalizing units, clamping quantities, and capping items/ingredients before anything persists.
///
/// Every model dispatch routes through `FernletAIGate` (standard tier, user-invoked) — capability
/// cap, sleepy/resting daily budget, exactly one call charged — and every outcome is recorded in
/// `AIAuditLog` with the payload kind and included field names, never the content. A `nil` result
/// (gate fallback, empty candidates, or an unusable response) tells the caller to run its
/// deterministic cascade; ``deterministicPlan(description:candidates:fallbackType:personalization:)`` is the
/// AI-free tier of the same contract. MainActor by the module's default isolation; the helpers are
/// pure functions. Errors thrown by the model session are audited and rethrown.
public enum FoundationFoodSelectionModel {
    /// The selection instructions — then, outside English, the line saying the description may be in
    /// the app's language: item names and units stay English, because code scores each item name
    /// against the English catalog (`bestSubPhraseScores`) and reads the unit with
    /// `RecipeUnit.normalized`; the meal name, which the person reads, is written in their language.
    nonisolated static func instructions(for payload: FoodSelectionPayload) -> String {
        AIPromptLanguage.joined(
            """
            First split a meal description into meal items, like "grilled cheese" and "tomato soup".
            Then turn each meal item into food selections from the numbered candidate list only.
            Use candidateNumber values from the list. Use quantity and unit from the person's text when clear.
            If an item is built from parts, include the parts. Example: grilled cheese on sourdough should include cheese and sourdough bread.
            If quantity is unclear, use 1 serving, except sandwiches usually use 2 bread slices and 2 cheese slices. Keep names short.
            """,
            payload.promptLanguage.inputInstruction(
                keepingEnglish: "item names, units and the meal type", writingInLanguage: "the meal name"
            )
        )
    }

    /// Meal food-selection (`standard` tier, user-invoked). Routes through `gate` right before the
    /// model dispatch: the gate caps by device capability, applies the sleepy/resting budget, and
    /// charges exactly one call. A `nil` gate result (resting / incapable / off) returns `nil` so the
    /// caller's deterministic cascade takes over — the same signal the old availability guard gave.
    public static func resolve(_ payload: FoodSelectionPayload, gate: FernletAIGate) async throws -> FoodSelectionPlan? {
        let description = payload.mealDescription
        let candidates = payload.candidates
        let fallbackType = payload.fallbackMealType
        guard candidates.isEmpty == false else { return nil }
        // The longest answer the model may write (food search review 2026-11-29, F6). The schema allows
        // six items of five picks, about 500 tokens; a generation that ran on to the end of the context
        // window held Save for 70 s. Past this the call throws and the caller's cascade continues.
        let maximumResponseTokens = 600

        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard let destination = gate.dispatch(tier: .standard, userInvoked: true) else { return nil }
            let auditKind = payload.payloadKind; let auditFields = payload.includedFieldNames
            let instructions = Self.instructions(for: payload)
            let prompt = """
            Meal: \(description)
            Preferred meal type: \(fallbackType?.rawValue ?? "Auto")

            Candidate foods:
            \(candidates.map(\.promptLine).joined(separator: "\n"))
            """
            let session = LanguageModelSession(instructions: instructions)
            do {
                let response = try await session.respond(
                    to: prompt, generating: FoundationMealSelection.self,
                    options: GenerationOptions(maximumResponseTokens: maximumResponseTokens)
                )
                let plan = response.content.plan(fallbackDescription: description, fallbackType: fallbackType, candidates: candidates)
                await AIAuditLog.shared.record(
                    payloadKind: auditKind,
                    destination: destination,
                    modelIdentifier: AIAuditEntry.onDeviceFoundationModel,
                    includedFields: auditFields,
                    outcome: plan == nil ? .fellBack : .succeeded
                )
                return plan
            } catch {
                await AIAuditLog.shared.record(
                    payloadKind: auditKind,
                    destination: destination,
                    modelIdentifier: AIAuditEntry.onDeviceFoundationModel,
                    includedFields: auditFields,
                    outcome: AIAuditOutcome.fromModelError(error)
                )
                throw error
            }
        }
        #endif

        return nil
    }

    /// The AI-free tier of meal selection: splits the description with `MealItemSplitter`, binds each
    /// split item to its single best catalog candidate, and assembles a plan — or `nil` when nothing
    /// binds, ending the cascade.
    ///
    /// Split items that bind to nothing are NOT silently dropped: they are carried out as
    /// `FoodSelectionPlan/unmatchedItems` so the caller can demote the resolution and the review
    /// sheet can name them ("2 eggs and toast" that matched only the toast).
    public static func deterministicPlan(
        description: String,
        candidates: [FoodSelectionCandidate],
        fallbackType: MealType?,
        personalization: FoodIngredientPersonalization = .empty
    ) -> FoodSelectionPlan? {
        var items: [FoodSelectionMealItem] = []
        var unmatched: [String] = []
        for itemName in MealItemSplitter.items(from: description) {
            let ingredients = deterministicIngredients(
                for: itemName, candidates: candidates, personalization: personalization
            )
            if ingredients.isEmpty {
                unmatched.append(itemName.capitalized)
            } else {
                items.append(FoodSelectionMealItem(name: itemName.capitalized, ingredients: ingredients))
            }
        }
        guard items.isEmpty == false else { return nil }
        return FoodSelectionPlan(
            mealName: MealParser.mealName(from: MealItemSplitter.unmarked(description)),
            mealType: fallbackType ?? MealParser.classifyMealType(MealItemSplitter.unmarked(description)),
            items: items,
            unmatchedItems: unmatched
        )
    }

    /// Resolves one split item to at most ONE catalog food (the bind-floor-clearing best), with a
    /// default unit and quantity — the deterministic counterpart of the model's per-item ingredient
    /// picks.
    ///
    /// **LOAD-BEARING, do not "simplify" the re-search away.** This rebuilds its own candidate set
    /// and its own `FoodItemSearch.Index` over `candidates`' foods rather than reusing the pool's
    /// ORDER, and that re-filter is what firewalls research §26 fix 1.10's correction memory out of
    /// the bind path. A correction promotes the user's chosen row to rank 1 of `FoodCatalog.results`
    /// — and therefore into the pool `MealResolutionService` hands here — WITHOUT it having passed
    /// retrieval. Everything below re-derives from the item's own text against an ALIAS-FREE index
    /// (`FoodCatalog` is not consulted), so a promoted row that carries none of the typed tokens
    /// scores nothing, fails ``candidatesClearingBindFloor(_:itemName:foodItems:)``, and is never
    /// bound. Reusing the pool order here — or scoring through the catalog — would let one correction
    /// silently bind and auto-commit a food for a query it does not match.
    /// `FoodSearchCorrectionResolverFirewallTests` pins the outcome.
    private static func deterministicIngredients(
        for itemName: String,
        candidates: [FoodSelectionCandidate],
        personalization: FoodIngredientPersonalization
    ) -> [FoodSelectionIngredient] {
        let foodItems = candidates.map(\.foodItem)
        // Pull a wider set (not just 4) so the candidate builder's prepared-dish demotion has a raw
        // ingredient to surface before we bind the single best food below — otherwise a top-4 that is
        // all FNDDS dishes leaves nothing to promote.
        let itemCandidates = FoodSelectionCandidateBuilder.candidates(
            for: itemName,
            foodItems: foodItems,
            limit: 12
        )
        // Bind-score floor: mirror the AI decompose path's `minimumBindScore` gate
        // (FoundationDishDecomposition) so a candidate that surfaced only via a category/tags match —
        // with no real name signal ("broccoli slaw" bound to "burger patties") — is dropped rather than
        // logged. With ~50k branded foods in the catalog these weak binds are common; without a floor
        // the deterministic tier commits them at high confidence.
        let bestScores = bestSubPhraseScores(for: itemName, foodItems: foodItems)
        let cleared = candidatesClearingBindFloor(itemCandidates, bestScores: bestScores)
        // One food per split item. Taking the top 3 for any "composite"-looking token (e.g. "burger
        // patties") bound unrelated look-alikes — a branded "double hamburger on wheat bun, 2 large
        // patties" — into a bogus multi-ingredient recipe. Genuine composite DISHES are handled upstream
        // by DishTemplateLexicon with real components; this deterministic fallback resolves each split
        // item to its single best food, and the caller merges the items into one meal.
        let preferredID = personalization.preferredFoodID(
            forCompletePhrase: itemName, among: cleared.map(\.foodItem)
        )
        // The row a search for the item's food leads with comes before the sub-phrase order (food
        // search review 2026-11-29, F7): "Butter, NFS" for "butter", orange juice for "a glass of orange
        // juice", where the phrase "glass orange" used to bind a lemonade in a glass bottle. It is
        // re-derived here over the pool's foods alone, alias-free like everything above, so a
        // correction-promoted row that carries none of the typed words still cannot be bound.
        let leader = FoodItemSearch.scoredResults(
            for: MealAmountText.foodText(of: itemName), in: FoodItemSearch.Index(foodItems: foodItems), limit: 1
        ).first?.item
        // The person's own correction for these words, when it clears the floor, comes before that
        // leader: they already said which food they mean.
        let rememberedIDs = Set(candidates.filter(\.isRemembered).map(\.foodItem.id))
        let remembered = cleared.first { rememberedIDs.contains($0.foodItem.id) }?.foodItem
        let chosen = cleared.first(where: { $0.foodItem.id == preferredID })?.foodItem
            ?? remembered ?? leader ?? cleared.first?.foodItem
        guard let chosen, let candidate = candidates.first(where: { $0.foodItem.id == chosen.id }) else { return [] }
        let amount = convertibleAmount(for: candidate.foodItem, itemName: itemName)
        // The persisted bind score rides along whichever row personalization settled on, so a
        // remembered pick is auditable at exactly the same confidence as a cold one.
        return [FoodSelectionIngredient(
            candidateId: candidate.id, foodName: candidate.foodItem.name, quantity: amount.quantity,
            unit: amount.unit.rawValue, bindScore: bestScores[chosen.id]
        )]
    }

    /// The unit and quantity a deterministic bind carries. When the unit the person typed does not
    /// convert on the bound food ("a glass of wine" on a row that states fluid ounces), the food's
    /// own default amount stands in (food search review 2026-11-29, F7): the whole plan used to fail
    /// there and the keyword fallback answered with made-up macros. `MealResolutionService` sees that
    /// the unit is not the typed one and pauses the meal for review.
    private static func convertibleAmount(for foodItem: FoodItem, itemName: String) -> (unit: RecipeUnit, quantity: Double) {
        let unit = defaultUnit(for: foodItem, itemName: itemName)
        let quantity = defaultQuantity(for: foodItem, itemName: itemName, unit: unit)
        let typed = RecipeIngredient(foodItemId: foodItem.id, quantity: quantity, unit: unit.rawValue)
        guard explicitUnit(in: itemName) != nil, typed.servingConversion(using: foodItem) == nil else { return (unit, quantity) }
        let fallback = foodItem.preferredRecipeUnit
        return (fallback, foodItem.defaultRecipeQuantity(for: fallback))
    }

    /// Keeps only the candidates that clear `FoodItemSearch.minimumBindScore`, preserving the builder's
    /// ordering. The builder surfaced each candidate through a sub-phrase of `itemName`
    /// (`FoodSelectionCandidateBuilder.searchPhrases`), so score each candidate against those same
    /// phrases and keep it iff its BEST phrase score clears the floor — a candidate that matched only
    /// via category/tags scores at or below the floor and is dropped, while legitimate multi-word /
    /// composite matches (found via a shorter sub-phrase) score well above it and survive.
    private static func candidatesClearingBindFloor(
        _ itemCandidates: [FoodSelectionCandidate],
        bestScores: [UUID: Int]
    ) -> [FoodSelectionCandidate] {
        guard itemCandidates.isEmpty == false else { return [] }
        return itemCandidates.filter { (bestScores[$0.foodItem.id] ?? Int.min) >= FoodItemSearch.minimumBindScore }
    }

    /// The best score each food achieves over ANY sub-phrase of `itemName`, scored against an index
    /// built here from `foodItems`.
    ///
    /// Public because the same question — "did this row reach this item on its own retrieval merit?"
    /// — is asked one layer up by `MealResolutionService`'s AI-selection tier, and two answers to it
    /// would drift. **The index is built HERE, from the plain food list**: it never runs through
    /// `FoodCatalog`, so a research §26 fix 1.10 correction alias cannot promote a row past this
    /// floor. A row absent from the map (or below `FoodItemSearch.minimumBindScore`) matched only via
    /// category/tags, or not at all.
    nonisolated public static func bestSubPhraseScores(for itemName: String, foodItems: [FoodItem]) -> [UUID: Int] {
        guard foodItems.isEmpty == false else { return [:] }
        let index = FoodItemSearch.Index(foodItems: foodItems)
        var bestScore: [UUID: Int] = [:]
        // R2: bounded by `searchPhrases`, which emits a fixed 3/2/1-word decomposition of one item name.
        for phrase in FoodSelectionCandidateBuilder.searchPhrases(from: itemName) {
            // `stripsStopwords: false` — sub-phrases from `searchPhrases`, not a typed query.
            for scored in FoodItemSearch.scoredResults(for: phrase, in: index, limit: foodItems.count, stripsStopwords: false) {
                bestScore[scored.item.id] = max(bestScore[scored.item.id] ?? Int.min, scored.score)
            }
        }
        return bestScore
    }

    /// Picks the unit for a deterministic bind: sandwich bread/cheese counts as `.each`, an explicit
    /// spelled-out unit wins, and otherwise the food's preferred recipe unit applies.
    private static func defaultUnit(for foodItem: FoodItem, itemName: String) -> RecipeUnit {
        let normalizedItem = FoodItemSearch.normalized(itemName)
        let normalizedFood = FoodItemSearch.normalized(foodItem.name)
        if normalizedItem.contains("sandwich") || normalizedItem.contains("grilled cheese") {
            if normalizedFood.contains("slice") || normalizedFood.contains("bread") || normalizedFood.contains("cheese") {
                return .each
            }
        }
        // A unit the person spelled out ("100 g", "2 cups", "3 slices") wins over the food's preferred
        // unit so their weight / volume / count is applied verbatim.
        if let explicitUnit = explicitUnit(in: itemName) {
            return explicitUnit
        }
        // A counted food with no unit means that many of it ("2 scrambled eggs" is two eggs, not two
        // cups) whenever the food says what one is (food search review 2026-11-29, F8).
        if explicitCount(in: itemName) != nil,
           RecipeIngredient(foodItemId: foodItem.id, quantity: 1, unit: RecipeUnit.each.rawValue)
            .servingConversion(using: foodItem) != nil {
            return .each
        }
        // A drink named with no amount is one drink (the owner, 2026-11-30): "beer" is a 12 fl oz can
        // and "vodka" a shot, where each logged 100 g.
        if foodItem.oneDrinkPortion != nil {
            return .each
        }
        return spoonInsteadOfAHeavyCup(foodItem.preferredRecipeUnit, of: foodItem)
    }

    /// A guessed cup of a dense food becomes a tablespoon when the food states one (food search review
    /// 2026-11-29, F8): nobody typing "butter" means a cup of it (1,664 kcal), and cream cheese on a
    /// bagel is a spoonful. Dense means the cup runs past a guessed item's calorie cap AND the food is
    /// at least `FoodItem.denseCaloriesPer100Grams`, which fats, spreads, nut butters and syrups are and
    /// a dish is not: a cup of macaroni and cheese (521 kcal, 208 per 100 g) stays a cup and pauses.
    private static func spoonInsteadOfAHeavyCup(_ unit: RecipeUnit, of foodItem: FoodItem) -> RecipeUnit {
        guard unit == .cup else { return unit }
        let cup = RecipeIngredient(foodItemId: foodItem.id, quantity: foodItem.defaultRecipeQuantity(for: unit), unit: unit.rawValue)
        guard let conversion = cup.servingConversion(using: foodItem), let grams = conversion.grams, grams > 0 else { return unit }
        let calories = Double(conversion.scaledMacros(for: foodItem).calories)
        guard calories > Double(FoodItem.guessedItemMaxCalories),
              calories / grams * 100 >= FoodItem.denseCaloriesPer100Grams,
              RecipeIngredient(foodItemId: foodItem.id, quantity: 1, unit: RecipeUnit.tablespoon.rawValue)
                .servingConversion(using: foodItem) != nil else { return unit }
        return .tablespoon
    }

    /// Derives the quantity for a deterministic bind, treating a bare count with a weight/volume unit
    /// ("2 eggs" whose unit resolves to grams) as a count of SERVINGS — see the inline note on the
    /// ~99% calorie-undercount this prevents.
    private static func defaultQuantity(for foodItem: FoodItem, itemName: String, unit: RecipeUnit) -> Double {
        let normalizedItem = FoodItemSearch.normalized(itemName)
        let normalizedFood = FoodItemSearch.normalized(foodItem.name)
        let count = explicitCount(in: itemName)
        if normalizedItem.contains("sandwich") || normalizedItem.contains("grilled cheese") {
            if unit == .each || normalizedFood.contains("slice") || normalizedFood.contains("bread") || normalizedFood.contains("cheese") {
                return count ?? 2
            }
        }
        guard let count else {
            return foodItem.defaultRecipeQuantity(for: unit)
        }
        // An explicit unit ("100 g", "2 cups") or a count-like unit (each / serving) uses the number as
        // the quantity in that unit. But a bare count with a weight / volume unit ("2 eggs", whose
        // preferred unit is grams) is a number of *servings*, not a number of grams — applying it as
        // grams scales macros by count / servingSize (~0.04 for two eggs) and silently loses ~99% of
        // the calories, so scale the count up by one serving's worth in the resolved unit instead.
        if explicitUnit(in: itemName) != nil || unit == .each || unit == .serving {
            return count
        }
        return count * foodItem.defaultRecipeQuantity(for: unit)
    }

    /// The first bare number in the item text ("2 eggs" → 2, "0.5 cup oatmeal" → 0.5), or `nil` when
    /// the person gave no count. Read from the text's own words (`MealAmountText.leadingCount`): the
    /// folded text this used to read turns "1.5" into "1 5" and "1/2" into "1 2", which both read as 1.
    private static func explicitCount(in itemName: String) -> Double? {
        MealAmountText.leadingCount(in: itemName)
    }

    /// Whether `itemName` spells out a measurement unit ("100 g", "2 cups", "3 slices"), so the unit a
    /// deterministic bind carries is the person's rather than a guess. `MealResolutionService`'s
    /// confidence stamp asks before it weighs a GUESSED amount (`FoodItem.guessedUnitIsOneServing`).
    nonisolated public static func statesUnit(in itemName: String) -> Bool {
        explicitUnit(in: itemName) != nil
    }

    /// The unit `itemName` spells out, or nil — what ``statesUnit(in:)`` asks, with the answer.
    nonisolated public static func statedUnit(in itemName: String) -> RecipeUnit? {
        explicitUnit(in: itemName)
    }

    /// The first measurement unit the person spelled out ("100 g", "2 cups", "3 slices"), mapped to a
    /// `RecipeUnit`, or nil when the text carries no unit token (a bare count like "2 eggs", or no
    /// number at all). `piece` and `slice` retain their distinct source-backed count meanings.
    nonisolated private static func explicitUnit(in itemName: String) -> RecipeUnit? {
        let normalized = FoodItemSearch.normalized(itemName)
        if normalized.contains("fl oz") || normalized.contains("fluid ounce") { return .fluidOunce }
        for token in normalized.split(separator: " ") {
            let word = String(token)
            if let unit = RecipeUnit.normalized(word) { return unit }
        }
        return nil
    }
}

#if canImport(FoundationModels)
/// The `@Generable` response schema the Foundation model fills in for a meal selection: a meal name,
/// a meal-type string, and the selected items built from candidate numbers.
///
/// Guided generation guarantees shape, never validity — ``plan(fallbackDescription:fallbackType:candidates:)``
/// is the validation pass that stands between the raw response and a `FoodSelectionPlan`, so nothing
/// the model emitted reaches the caller unchecked.
@available(iOS 26.0, *)
@Generable
private struct FoundationMealSelection {
    var mealName: String
    var mealType: String
    @Guide(description: "One entry for each food the person named", .maximumCount(6))
    var items: [FoundationMealItem]

    /// Binds the raw response to real catalog foods: unknown candidate numbers are dropped, units
    /// normalized (falling back to the food's preferred unit), quantities clamped (1500 for
    /// weight/volume units, 20 for counts), ingredients capped at 5 per item and items at 6, blank
    /// names defaulted. Returns `nil` when no item survives — the fell-back signal.
    func plan(fallbackDescription: String, fallbackType: MealType?, candidates: [FoodSelectionCandidate]) -> FoodSelectionPlan? {
        // Named, not dropped: an item whose every ingredient failed validation is food the user typed
        // that this plan does not carry, so it leaves as `unmatchedItems` (see the deterministic tier).
        var droppedItemNames: [String] = []
        let validItems = items.compactMap { item -> FoodSelectionMealItem? in
            let trimmedItemName = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let scoreText = trimmedItemName.isEmpty ? fallbackDescription : trimmedItemName
            let bindScores = FoundationFoodSelectionModel.bestSubPhraseScores(
                for: scoreText, foodItems: candidates.map(\.foodItem)
            )
            let validIngredients = item.ingredients.compactMap { ingredient -> FoodSelectionIngredient? in
                guard let candidate = candidates.first(where: { $0.id == ingredient.candidateNumber }) else { return nil }
                let normalizedUnitStr = normalizedUnit(ingredient.unit, fallback: candidate.foodItem.preferredRecipeUnit.rawValue)
                let isWeightOrVolume = RecipeUnit.normalized(normalizedUnitStr)?.dimension != nil
                    && RecipeUnit.normalized(normalizedUnitStr)?.isCount == false
                let quantityCap = isWeightOrVolume ? 1500.0 : 20.0
                return FoodSelectionIngredient(
                    candidateId: candidate.id,
                    foodName: candidate.foodItem.name,
                    quantity: min(max(ingredient.quantity, 0.01), quantityCap),
                    unit: normalizedUnitStr,
                    bindScore: bindScores[candidate.foodItem.id]
                )
            }
            guard validIngredients.isEmpty == false else {
                if !trimmedItemName.isEmpty { droppedItemNames.append(trimmedItemName) }
                return nil
            }
            return FoodSelectionMealItem(
                name: trimmedItemName.isEmpty ? "Meal item" : trimmedItemName,
                ingredients: Array(validIngredients.prefix(5))
            )
        }
        guard validItems.isEmpty == false else { return nil }

        let trimmedName = mealName.trimmingCharacters(in: .whitespacesAndNewlines)
        return FoodSelectionPlan(
            mealName: trimmedName.isEmpty ? MealParser.mealName(from: fallbackDescription) : trimmedName,
            mealType: MealType(rawValue: mealType) ?? fallbackType ?? MealParser.classifyMealType(fallbackDescription),
            items: Array(validItems.prefix(6)),
            unmatchedItems: droppedItemNames
        )
    }

    private func normalizedUnit(_ unit: String, fallback: String) -> String {
        RecipeUnit.normalized(FoodItemSearch.normalized(unit))?.rawValue ?? fallback
    }
}

/// One meal item in the model's `FoundationMealSelection` response — a display name plus its
/// candidate-number ingredient picks.
///
/// Purely a guided-generation shape; binding to real catalog foods (and every clamp/cap) happens in
/// `FoundationMealSelection.plan`.
@available(iOS 26.0, *)
@Generable
private struct FoundationMealItem {
    var name: String
    @Guide(description: "The candidate foods this item is made of, each candidate at most once", .maximumCount(5))
    var ingredients: [FoundationMealIngredient]
}

/// One ingredient pick in the model's response: a number from the prompt's numbered candidate list
/// plus the model's quantity and unit strings.
///
/// The number is re-bound to a real `FoodSelectionCandidate` during validation; a pick whose number
/// matches no candidate is silently dropped, so the model cannot invent a food.
@available(iOS 26.0, *)
@Generable
private struct FoundationMealIngredient {
    var candidateNumber: Int
    var quantity: Double
    var unit: String
}
#endif
