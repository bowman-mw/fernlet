import Foundation
import AIContext
import AIProviders
import FoodCatalog

#if canImport(FoundationModels)
import FoundationModels
import FernletDomainModel
import FernletScoring
#endif

// MARK: - M1: AI dish decomposition model

/// The primary (M1) AI tier of the quick-log cascade: on-device Foundation Models break a free-text
/// dish into ingredient components from world knowledge, then ``MealDecompositionResolver`` binds
/// each component to the food catalog so every macro comes from catalog data, never the model.
///
/// Called first by ``MealResolutionService/resolveMeals(from:type:date:)`` when AI is on; ``Answer/nothing``
/// (model unavailable, gate resting, or an implausible result) falls through to the
/// candidate-selection and deterministic tiers, and ``Answer/noFoodNamed`` to the deterministic ones alone. Every dispatch routes through `FernletAIGate` and is
/// recorded in `AIAuditLog` with its real outcome.
///
/// **Two wordings, one per model (2026-12-12).** iOS 27 brought a new on-device model, and a wording was
/// measured on both: on the new one it keeps more of the named foods and leaves vague text empty; on the
/// old one every rewording made up more foods. So iOS 27 and later read ``Wording/namedFoods`` and
/// earlier systems keep the first wording byte for byte. Never put a list of sample foods in either: the
/// model logs the samples.
enum FoundationDishDecompositionModel {
    /// Which wording a call uses, decided by the system's on-device model.
    nonisolated enum Wording: Sendable {
        /// Up to iOS 26: the 2 to 6 main foods.
        case mainFoods
        /// iOS 27 and later: every food the person named, and none for a text that names no food.
        case namedFoods

        /// The wording for the model this system runs.
        static var current: Wording {
            if #available(iOS 27.0, *) { return .namedFoods }
            return .mainFoods
        }
    }

    /// What asking the model came to.
    enum Answer {
        /// A meal built from catalog foods.
        case meal(ResolvedMeal)
        /// The model says the text names no food ("leftovers"). The candidate-selection model is not asked
        /// next: it must pick from whatever rows the words reached, and for "lunch" it logged "School Lunch,
        /// chicken patty" and for "dinner out" an ostrich (2026-12-12).
        case noFoodNamed
        /// No usable answer: the model did not run, or nothing it said could be bound or believed.
        case nothing

        /// The answer `decomposition` came to, once resolved. Only the iOS 27 wording asks for an empty list,
        /// so only there does one mean that no food was named.
        @available(iOS 26.0, *)
        init(_ decomposition: FoundationDishDecomposition, resolved: ResolvedMeal?, wording: Wording) {
            if let resolved {
                self = .meal(resolved)
            } else {
                self = wording == .namedFoods && decomposition.components.isEmpty ? .noFoodNamed : .nothing
            }
        }
    }

    /// The decomposition instructions for `wording` — then, outside English, the line saying the description may
    /// be in the app's language: ingredient names, preparations, meal types and confidence words
    /// stay English, because `MealDecompositionResolver` binds each ingredient against the English
    /// catalog and reads the rest as frozen tokens (this is how a Spanish dish reaches the English
    /// catalog before regional food data exists); the dish name, which the person reads, is written
    /// in their language.
    nonisolated static func instructions(for payload: MealDecompositionPayload, wording: Wording) -> String {
        AIPromptLanguage.joined(
            """
            You are a nutrition assistant. Break a meal description into the foods that were actually eaten.
            Return each food as ONE component with: the ingredient (a simple, common name, e.g. "egg", \
            "sushi rice", "avocado"), the preparation state (raw, grilled, baked, fried, steamed, canned, \
            or "none"), and your best estimate of the edible grams of that food across the whole dish.
            Treat a plainly named whole food as a SINGLE component — "2 eggs" is one "egg" component (~100 g), \
            NOT separate yolk and white. Only split a food into parts when the person explicitly names the part.
            Include implied staples: rice in a bowl, bread in a sandwich, tortilla in a taco, beans in a burrito.
            Honor explicit counts, including spelled-out numbers: "two eggs" ≈ 2 × 50 g = 100 g; \
            "6 pieces nigiri" ≈ 6 × 35 g across fish and rice.
            \(whichFoods(wording))
            For each component set confidence (high/medium/low) and whether the person explicitly stated it. \
            Set overallConfidence for how well the whole breakdown matches what was eaten.
            """,
            payload.promptLanguage.inputInstruction(
                keepingEnglish: "ingredient names, preparations, meal types and confidence words",
                writingInLanguage: "the dish name"
            )
        )
    }

    /// The lines the two wordings differ in: which foods to return, and what a vague text gives.
    private nonisolated static func whichFoods(_ wording: Wording) -> String {
        switch wording {
        case .mainFoods:
            """
            Keep to 2–6 primary ingredients. Skip sauces, condiments, and garnishes unless they add meaningful \
            macros (e.g. cheese, cooking oil).
            Do NOT invent specific ingredients for a vague description. If the dish is generic ("a healthy bowl", \
            "lunch", "leftovers"), return few low-confidence components or none rather than guessing a detailed recipe.
            """
        case .namedFoods:
            """
            Include every food and drink the person named, however small. Keep to 8 components. \
            Do not add a sauce, condiment or garnish they did not name.
            Do NOT invent foods for a vague description. If the text names no food or dish, \
            return an empty components list.
            """
        }
    }

    /// Decomposes `payload.mealDescription` into primary components using on-device Foundation Models,
    /// resolves each component against the food catalog `index`, and returns a fully scaled `Meal`
    /// together with a confidence in how well it matches what was eaten.
    /// Returns ``Answer/nothing`` when the model is unavailable, the result fails plausibility checks, or
    /// no components can be resolved to catalog entries, and ``Answer/noFoodNamed`` when the text named none.
    /// Meal dish decomposition (`standard` tier, user-invoked — part of the quick-log resolve the user
    /// initiated). Routes through `gate` at the model-dispatch point: capability cap + sleepy/resting
    /// budget + one-call charge. ``Answer/nothing`` (resting / incapable / off) falls through to the cascade's
    /// deterministic tiers, exactly as the old availability guard did.
    static func decompose(_ payload: MealDecompositionPayload, catalog: FoodCatalog, gate: FernletAIGate) async throws -> Answer {
        // The longest answer the model may write (food search review 2026-11-29, F6): eight components
        // are about 350 tokens. A generation that ran on to the end of the context window held Save
        // for 70 s; past this the call throws and the cascade continues.
        let maximumResponseTokens = 600
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard let destination = gate.dispatch(tier: .standard, userInvoked: true) else { return .nothing }
            let auditKind = payload.payloadKind
            let auditFields = payload.includedFieldNames
            let wording = Wording.current
            let instructions = Self.instructions(for: payload, wording: wording)
            let prompt = """
            Dish: \(payload.mealDescription)
            Preferred meal type: \(payload.fallbackMealType?.rawValue ?? "Auto")
            """
            let session = LanguageModelSession(instructions: instructions)
            do {
                let decomposition = try await answer(
                    to: prompt, in: session, wording: wording,
                    options: GenerationOptions(maximumResponseTokens: maximumResponseTokens)
                )
                let resolved = MealDecompositionResolver.resolve(from: decomposition, payload: payload, catalog: catalog)
                await AIAuditLog.shared.record(
                    payloadKind: auditKind,
                    destination: destination,
                    modelIdentifier: AIAuditEntry.onDeviceFoundationModel,
                    includedFields: auditFields,
                    outcome: resolved == nil ? .fellBack : .succeeded
                )
                return Answer(decomposition, resolved: resolved, wording: wording)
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
        return .nothing
    }

    #if canImport(FoundationModels)
    /// The session's answer in the schema `wording` was measured with.
    @available(iOS 26.0, *)
    private static func answer(
        to prompt: String, in session: LanguageModelSession, wording: Wording, options: GenerationOptions
    ) async throws -> FoundationDishDecomposition {
        switch wording {
        case .mainFoods:
            try await session.respond(to: prompt, generating: FoundationDishDecomposition.self, options: options).content
        case .namedFoods:
            try await session.respond(to: prompt, generating: FoundationDishDecomposition27.self, options: options).content.decomposition
        }
    }
    #endif
}

// MARK: - @Generable schema

#if canImport(FoundationModels)
/// The `@Generable` schema the on-device model fills in when decomposing a dish description.
///
/// Pure model output — names, gram estimates, and confidence words only. It is never trusted for
/// nutrition data: ``MealDecompositionResolver`` re-grounds every component against the food catalog
/// before anything reaches a `Meal`.
@available(iOS 26.0, *)
@Generable
struct FoundationDishDecomposition {
    @Guide(description: "Short dish name, e.g. 'Salmon nigiri'")
    var name: String
    @Guide(description: "Meal type if clear from context, else 'Auto'")
    var mealType: String
    @Guide(description: "The 2 to 6 primary components", .maximumCount(8))
    var components: [FoundationDishComponent]
    @Guide(description: "Overall confidence the breakdown matches what was eaten: high, medium, or low")
    var overallConfidence: String
}

/// ``FoundationDishDecomposition`` as the iOS 27 wording asks for it
/// (``FoundationDishDecompositionModel/Wording/namedFoods``): the same fields, with a components guide that
/// does not ask for "the 2 to 6 primary" ones. Read at once into the shared type (``decomposition``).
@available(iOS 26.0, *)
@Generable
struct FoundationDishDecomposition27 {
    @Guide(description: "Short dish name, e.g. 'Salmon nigiri'")
    var name: String
    @Guide(description: "Meal type if clear from context, else 'Auto'")
    var mealType: String
    @Guide(description: "Each food or drink, up to 8", .maximumCount(8))
    var components: [FoundationDishComponent]
    @Guide(description: "Overall confidence the breakdown matches what was eaten: high, medium, or low")
    var overallConfidence: String

    /// The same answer as the type the resolver reads.
    var decomposition: FoundationDishDecomposition {
        FoundationDishDecomposition(
            name: name, mealType: mealType, components: components, overallConfidence: overallConfidence)
    }
}

/// One model-emitted ingredient in a ``FoundationDishDecomposition``: a simple ingredient name, its
/// preparation, an edible-gram estimate, and how confident the model is it belongs in the dish.
///
/// The grams are bounded and clamped by the resolver (template gram bounds, then 1–1500 g) before
/// they are believed.
@available(iOS 26.0, *)
@Generable
struct FoundationDishComponent {
    @Guide(description: "One primary edible ingredient, e.g. 'salmon', 'sushi rice', 'avocado'")
    var ingredient: String
    @Guide(description: "Preparation or state: raw, grilled, baked, fried, steamed, canned, or none")
    var preparation: String
    @Guide(description: "Best estimate of edible grams of THIS component for the whole dish as described")
    var grams: Double
    @Guide(description: "How sure you are this exact ingredient is in the dish: high, medium, or low")
    var confidence: String
    @Guide(description: "True only if the person's text explicitly named this ingredient or its amount")
    var explicitlyStated: Bool
}
#endif

// MARK: - Resolver

/// Grounds a model-emitted ``FoundationDishDecomposition`` in the food catalog and turns it into a
/// fully snapshotted `Meal` (plus an optional suggested recipe) — or rejects it.
///
/// The trust boundary between model output and the diary: components bind to catalog items only
/// above `FoodItemSearch.minimumBindScore`, grams are bounded by ``DishTemplateLexicon`` template
/// ranges and clamped to 1–1500 g, duplicate bindings collapse to one row, and the whole result must
/// pass a caloric-density check (0.3–9 kcal/g) and the ``MealPlausibility`` total caps before a meal
/// is built via ``MealBuilder``. Confidence combines the model's self-report with bind strength and
/// any dropped/weak components.
enum MealDecompositionResolver {
    #if canImport(FoundationModels)
    /// Resolves `decomposition` against `catalog` into a `ResolvedMeal` — the meal, a combined
    /// confidence, and (for genuine multi-ingredient dishes) a review-offered recipe built from the
    /// same deduped, catalog-bound pairs.
    /// - Returns: `nil` when no component binds acceptably or the total fails a plausibility check,
    ///   letting the cascade fall through to a saner tier.
    @available(iOS 26.0, *)
    static func resolve(
        from decomposition: FoundationDishDecomposition,
        payload: MealDecompositionPayload,
        catalog: FoodCatalog
    ) -> ResolvedMeal? {
        let gramBounds = DishTemplateLexicon.componentGramBounds(description: payload.mealDescription)
        let binding = bindComponents(decomposition.components, catalog: catalog, gramBounds: gramBounds)

        // Collapse components that bound to the same catalog item (defends against the model
        // emitting e.g. yolk + white + whole that all resolve to one egg row).
        let bound = dedupedByFoodItem(binding.pairs)
        // One catalog food per typed food (food search review 2026-11-29, F5): two chains' fries for
        // "burger with fries" keep the better one, and the meal pauses for review.
        let single = OnePickPerItem.outcome(for: bound.map(\.1), description: payload.mealDescription)
        let deduped = single.keptIndexes.map { bound[$0] }
        guard !deduped.isEmpty else { return nil }
        guard passesTotalPlausibility(deduped) else { return nil }

        let confidence = single.isChanged ? MealResolutionConfidence.low : resolutionConfidence(
            model: decomposition.overallConfidence,
            minBindScore: binding.minBindScore == Int.max ? 0 : binding.minBindScore,
            droppedComponents: binding.dropped,
            weakComponents: binding.weak
        )

        let dishName = decomposition.name.trimmingCharacters(in: .whitespaces).isEmpty
            ? MealParser.mealName(from: payload.mealDescription)
            : decomposition.name
        let mealType = MealType(rawValue: decomposition.mealType)
            ?? payload.fallbackMealType
            ?? MealParser.classifyMealType(payload.mealDescription)

        guard let meal = MealBuilder.mealFromIngredients(
            itemName: dishName,
            resolvedIngredients: deduped,
            mealType: mealType,
            confidenceToken: confidence.mealConfidence.token
        ) else { return nil }
        // F1(a) wire: the decomposition already computed the deduped, catalog-bound ingredient pairs a
        // recipe needs — build one from the SAME pairs (macros stay catalog-bound, never model-emitted)
        // and carry it out for review. Only a genuine multi-ingredient dish becomes a recipe; a single
        // bound food is just a meal. The recipe is offered in the review sheet, minted only on confirm.
        let suggestedRecipe = deduped.count > 1
            ? MealBuilder.createRecipe(
                for: dishName,
                resolvedIngredients: deduped,
                servings: MealBuilder.defaultRecipeServings(description: payload.mealDescription)
            )
            : nil
        return ResolvedMeal(meal: meal, confidence: confidence, suggestedRecipe: suggestedRecipe)
    }

    /// R3: the prompt asks for at most 6 or 8 components (``FoundationDishDecompositionModel/Wording``); this is the cap the resolver actually enforces on the
    /// model-emitted array, since each extra component costs a catalog search and a resolved row.
    private static let maxModelComponents = 8

    /// The outcome of binding model components to catalog items: the resolved pairs plus the bind
    /// signals (weakest score, how many were dropped or weak) the confidence blend needs.
    private struct ComponentBinding {
        var pairs: [(FoodSelectionIngredient, FoodItem)] = []
        var minBindScore = Int.max
        var dropped = 0
        var weak = 0
    }

    /// A model component that is plain toast: its catalog query is toasted white bread, because the bare
    /// words bind French toast or egg bread (``MealResolutionService/canonicalizedToast(_:)``, owner
    /// 2026-11-29). The component's grams come from the model, so no amount rides along.
    private static let plainToastQueries: Set<String> = ["toast", "toasts", "toasted bread", "bread toasted"]

    /// The catalog query for one model component: its preparation before its ingredient, with plain
    /// toast read as toasted white bread (`plainToastQueries`).
    static func componentQuery(ingredient: String, preparation: String) -> String {
        let hasPreparation = !preparation.isEmpty && preparation.caseInsensitiveCompare("none") != .orderedSame
        let query = hasPreparation ? "\(preparation) \(ingredient)" : ingredient
        return plainToastQueries.contains(query.lowercased()) ? "toasted white bread" : query
    }

    /// Binds each model-emitted component to its best catalog hit (dropping junk matches) and clamps
    /// its grams into the dish-template bounds, then 1–1500 g. Capped at ``maxModelComponents``.
    @available(iOS 26.0, *)
    private static func bindComponents(
        _ components: [FoundationDishComponent],
        catalog: FoodCatalog,
        gramBounds: [String: ClosedRange<Double>]
    ) -> ComponentBinding {
        var binding = ComponentBinding()
        for component in components.prefix(maxModelComponents) {
            let ing = component.ingredient.trimmingCharacters(in: .whitespaces)
            guard !ing.isEmpty else { continue }
            let prep = component.preparation.trimmingCharacters(in: .whitespaces)
            let query = componentQuery(ingredient: ing, preparation: prep)
            // Bind to the best catalog hit, but drop the component when even the top match is junk
            // (matched only via category/tags with no real name signal).
            guard let match = catalog.scoredResults(for: query, limit: 1).first,
                  match.score >= FoodItemSearch.minimumBindScore else {
                binding.dropped += 1
                continue
            }
            binding.minBindScore = min(binding.minBindScore, match.score)
            if match.score < FoodItemSearch.confidentBindScore { binding.weak += 1 }
            if MealResolutionConfidence.fromModelWord(component.confidence) == .low { binding.weak += 1 }
            let foodItem = match.item
            let boundedGrams = boundedComponentGrams(component.grams, query: query, gramBounds: gramBounds)
            let clampedGrams = max(1, min(1500, boundedGrams))
            let ingredient = FoodSelectionIngredient(
                candidateId: 0,
                foodName: foodItem.name,
                quantity: clampedGrams,
                unit: RecipeUnit.gram.rawValue,
                bindScore: match.score
            )
            binding.pairs.append((ingredient, foodItem))
        }
        return binding
    }

    /// Whether the deduped totals are plausible for ONE logged dish: caloric density 0.3–9 kcal/g plus
    /// the shared `MealPlausibility` single-log caps.
    ///
    /// The per-ingredient gram cap (1500) and the density check can BOTH pass while the summed
    /// decomposition still runs to tens of thousands of calories (the "2 burger patties" → 81,688 kcal
    /// bug), so a dish above ~4000 kcal / 3 kg is rejected and the cascade falls to a saner tier.
    @available(iOS 26.0, *)
    private static func passesTotalPlausibility(_ deduped: [(FoodSelectionIngredient, FoodItem)]) -> Bool {
        let totalGrams = deduped.reduce(0.0) { $0 + $1.0.quantity }
        var totalCalories = 0.0
        for pair in deduped {
            let ri = RecipeIngredient(foodItemId: pair.1.id, quantity: pair.0.quantity, unit: pair.0.unit)
            guard let conversion = ri.servingConversion(using: pair.1) else { return false }
            totalCalories += Double(conversion.scaledMacros(for: pair.1).calories)
        }
        let caloriesPerGram = totalCalories / max(totalGrams, 1)
        guard caloriesPerGram >= 0.3, caloriesPerGram <= 9 else { return false }
        return totalCalories <= Double(MealPlausibility.maxSingleLogCalories)
            && totalGrams <= MealPlausibility.maxSingleLogGrams
    }

    /// Merges resolved components that point at the same catalog item, summing their grams.
    @available(iOS 26.0, *)
    private static func dedupedByFoodItem(
        _ pairs: [(FoodSelectionIngredient, FoodItem)]
    ) -> [(FoodSelectionIngredient, FoodItem)] {
        var order: [UUID] = []
        var merged: [UUID: (FoodSelectionIngredient, FoodItem)] = [:]
        for (ingredient, foodItem) in pairs {
            if let existing = merged[foodItem.id] {
                var combined = existing.0
                combined.quantity = min(1500, existing.0.quantity + ingredient.quantity)
                combined.bindScore = combinedBindScore(existing.0.bindScore, ingredient.bindScore)
                merged[foodItem.id] = (combined, existing.1)
            } else {
                merged[foodItem.id] = (ingredient, foodItem)
                order.append(foodItem.id)
            }
        }
        return order.compactMap { merged[$0] }
    }

    /// A merged component is only as verified as every source component. Losing either score must
    /// remain `nil`; otherwise a later confident match could hide an older unknown bind.
    @available(iOS 26.0, *)
    private static func combinedBindScore(_ first: Int?, _ second: Int?) -> Int? {
        guard let first, let second else { return nil }
        return min(first, second)
    }

    /// Combines the model's self-reported confidence with how strongly each ingredient bound to the
    /// catalog and whether any components were dropped/weak, into a single resolution confidence.
    @available(iOS 26.0, *)
    private static func resolutionConfidence(
        model: String,
        minBindScore: Int,
        droppedComponents: Int,
        weakComponents: Int
    ) -> MealResolutionConfidence {
        let modelLevel = MealResolutionConfidence.fromModelWord(model)
        let bindLevel: MealResolutionConfidence
        if minBindScore >= FoodItemSearch.confidentBindScore { bindLevel = .high }
        else if minBindScore >= 60 { bindLevel = .medium }
        else { bindLevel = .low }
        var level = MealResolutionConfidence.combine(modelLevel, bindLevel)
        if droppedComponents > 0 || weakComponents > 0 { level = level.lowered }
        return level
    }

    /// Clamps a model gram estimate into the dish-template bounds whose key matches the component's
    /// query (by containment or token overlap); returns the estimate unchanged when no bound applies.
    private static func boundedComponentGrams(
        _ grams: Double,
        query: String,
        gramBounds: [String: ClosedRange<Double>]
    ) -> Double {
        guard gramBounds.isEmpty == false else { return grams }
        let normalizedQuery = FoodItemSearch.normalized(query)
        let queryTokens = Set(normalizedQuery.split(separator: " ").map(String.init))
        let matchingBounds = gramBounds.compactMap { key, bounds -> ClosedRange<Double>? in
            if normalizedQuery == key || normalizedQuery.contains(key) || key.contains(normalizedQuery) {
                return bounds
            }
            let keyTokens = Set(key.split(separator: " ").map(String.init))
            return queryTokens.intersection(keyTokens).isEmpty ? nil : bounds
        }
        guard matchingBounds.isEmpty == false else { return grams }
        let lower = matchingBounds.map(\.lowerBound).min() ?? grams
        let upper = matchingBounds.map(\.upperBound).max() ?? grams
        return min(max(grams, lower), upper)
    }
    #endif
}
