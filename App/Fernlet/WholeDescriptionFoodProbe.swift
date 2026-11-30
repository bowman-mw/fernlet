import Foundation
import FernletDomainModel
import FoodCatalog

/// A cold, catalog-grounded single-row probe run before any meal decomposition tier.
///
/// The typed household unit is routed to `FoodPortion` rather than discarded as a search stopword.
/// A row may short-circuit only when the existing resolver confidence floor and a compatible,
/// positive portion mapping both hold. Search is deliberately through `scoredResults`: that seam has
/// no history/correction input and preserves the position stopwords, guarded dish demotion, and both
/// search floors shipped by research items 1.6–1.9.
@MainActor
enum WholeDescriptionFoodProbe {
    /// One accepted probe result: the catalog row, the grams it resolves to, and the audit trail.
    ///
    /// `unmatchedItems` carries the description words the probe could not account for, so the
    /// composer can hold the row for review instead of silently under-counting them.
    struct Match {
        let item: FoodItem
        let grams: Double
        let score: Int
        let portion: FoodPortion
        let ingredientQuantity: Double
        let ingredientUnit: String
        let unmatchedItems: [String]
    }

    /// A single positive, finite serving basis read off a catalog row, in its own typed unit.
    ///
    /// Kept separate from `Match` because a row can yield a basis that is real but incompatible
    /// with the typed household unit; that case aborts the probe rather than scaling anyway.
    struct ServingBasis: Equatable {
        let quantity: Double
        let unit: String
        let grams: Double
    }

    /// A whole description split into the text that goes to search and the typed household amount.
    ///
    /// The unit is deliberately preserved rather than dropped as a search stopword; routing it to
    /// `FoodPortion` is the whole point of this probe.
    private struct ParsedDescription {
        let searchText: String
        let quantity: Double
        let unit: String
    }

    /// Keeps an unsafe first compatible row distinct from a genuine miss. Only a genuine miss may
    /// retry after removing a retailer chip; an unsafe row aborts the entire probe.
    private enum CandidateOutcome {
        case noCompatibleCandidate
        case unsafeBasis
        case match(Match)
    }

    private static let maximumTokens = 60
    private static let maximumDescriptionCharacters = 512
    private static let maximumPortionsPerFood = 60

    /// Corpus-calibrated high floor for this more powerful pre-decomposition short-circuit.
    ///
    /// The shared 368 floor matches this narrower gate: the owning 57-query corpus and 32-query
    /// resolver bank contain portion-compatible wrong answers at 308–309 (`piece of chicken`, `slice
    /// of toast`, `cup of coffee`). The prescribed pizza target's first compatible row also scores
    /// 368, so this accepts the target while excluding all three measured wrong portions.
    /// (Those three were measured while the probe walked down the list to the first compatible row.
    /// Since the fix round's F2, 2026-11-30, it takes the leading row or nothing, and the floor guards
    /// a leader that is not the plain food for the words;
    /// `WholeDescriptionFoodProbeTests.theProbeTakesTheLeadingRowOrNothing` holds the current rows.)
    static let acceptanceScore = 368

    /// Count words are frozen English matching inputs, not display text. Numeric counts use the
    /// existing locale-tolerant decimal parser; item 12 still owns any new household-unit cases.
    private static let countWords: [String: Double] = [
        "half": 0.5, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
        "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "dozen": 12
    ]

    static func match(description: String, catalog: FoodCatalog) -> Match? {
        compatibleMatch(
            description: description,
            catalog: catalog,
            minimumScore: max(FoodItemSearch.confidentBindScore, acceptanceScore)
        )
    }

    /// Testable calibration seam: the same cold compatible-row walk with an injected score floor.
    /// Production always calls it with `acceptanceScore`; audit tests use 250 to pin the unsafe rows
    /// that justify the narrower gate.
    static func compatibleMatch(
        description: String,
        catalog: FoodCatalog,
        minimumScore: Int
    ) -> Match? {
        guard let parsed = parsedDescription(description) else { return nil }
        switch firstMatch(
            parsed: parsed, query: parsed.searchText, catalog: catalog, minimumScore: minimumScore
        ) {
        case .match(let direct): return direct
        case .unsafeBasis: return nil
        case .noCompatibleCandidate: break
        }

        let chips = DishTemplateLexicon.unaccountedBrandChips(itemName: description, matchedKey: "")
        guard !chips.isEmpty else { return nil }
        let stripped = brandStrippedQuery(parsed.searchText, chips: chips)
        guard stripped != parsed.searchText else { return nil }
        let outcome = firstMatch(
            parsed: parsed, query: stripped, catalog: catalog, minimumScore: minimumScore
        )
        guard case .match(let matched) = outcome else { return nil }
        return Match(
            item: matched.item,
            grams: matched.grams,
            score: matched.score,
            portion: matched.portion,
            ingredientQuantity: matched.ingredientQuantity,
            ingredientUnit: matched.ingredientUnit,
            unmatchedItems: chips
        )
    }

    private static func firstMatch(
        parsed: ParsedDescription,
        query: String,
        catalog: FoodCatalog,
        minimumScore: Int
    ) -> CandidateOutcome {
        guard !query.isEmpty else { return .noCompatibleCandidate }
        // The LEADING row or nothing (food search review 2026-11-29, F2, the owner's call of
        // 2026-11-30). This used to walk the ranked rows and take the first one that cleared the floor
        // AND stated the unit, which let a lower-ranked look-alike answer for the row the search led
        // with: "slice of toast" passed white toast for French toast, "1 cup rice" passed plain rice
        // for fried. The leader answers when it is the plain food for the text or clears the floor,
        // and states the typed unit; otherwise the later tiers take the description.
        guard let row = catalog.scoredResults(for: query, limit: 1).first,
              row.score >= minimumScore || FoodPlainness.isPlainAnswer(row.item, for: query) else { return .noCompatibleCandidate }
        let portions = matchingPortions(in: row.item, unit: parsed.unit)
        guard !portions.isEmpty else { return .noCompatibleCandidate }
        // A compatible row whose food basis cannot be represented safely terminates the probe:
        // choosing a later row would mask the unsafe top answer rather than fail closed.
        for portion in portions {
            if let match = safeMatch(item: row.item, score: row.score, portion: portion, quantity: parsed.quantity) {
                return .match(match)
            }
        }
        return .unsafeBasis
    }

    static func safeMatch(
        item: FoodItem,
        score: Int,
        portion: FoodPortion,
        quantity: Double,
        unmatchedItems: [String] = []
    ) -> Match? {
        guard let basis = servingBasis(item: item, portion: portion, quantity: quantity) else { return nil }
        return Match(
            item: item,
            grams: basis.grams,
            score: score,
            portion: portion,
            ingredientQuantity: basis.quantity,
            ingredientUnit: basis.unit,
            unmatchedItems: unmatchedItems
        )
    }

    /// Expresses the typed portion in the food's TRUE nutrition basis. Raw `slice`/`piece` bases are
    /// safe only when they are the food's own basis; otherwise an existing convertible RecipeUnit is
    /// required. Unsupported bases return nil so later resolution tiers can act.
    static func servingBasis(item: FoodItem, portion: FoodPortion, quantity: Double) -> ServingBasis? {
        guard portion.hasValidGramMeasure, let unit = portion.recipeUnit,
              let conversion = RecipeIngredient(
                foodItemId: item.id, quantity: quantity, unit: unit.rawValue
              ).servingConversion(using: item),
              conversion.sourcePortion == portion,
              let grams = conversion.grams else { return nil }
        return ServingBasis(
            quantity: conversion.componentQuantity,
            unit: conversion.componentUnit,
            grams: grams
        )
    }

    private static func parsedDescription(_ description: String) -> ParsedDescription? {
        guard description.count <= maximumDescriptionCharacters else { return nil }
        let tokens = description.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty, tokens.count <= maximumTokens else { return nil }
        var unitIndex: Int?
        var unitLength = 0
        var unit: String?
        for (index, token) in tokens.enumerated() {
            if let start = unitIndex, index < start + unitLength { continue }
            let normalized = FoodItemSearch.normalized(token)
            let next = index + 1 < tokens.count ? FoodItemSearch.normalized(tokens[index + 1]) : ""
            let candidate: String?
            let candidateLength: Int
            if (normalized == "fl" && next == "oz") || (normalized == "fluid" && next.hasPrefix("ounce")) {
                candidate = RecipeUnit.fluidOunce.rawValue
                candidateLength = 2
            } else {
                candidate = normalizedUnit(normalized)
                candidateLength = candidate == nil ? 0 : 1
            }
            guard let candidate else { continue }
            guard unitIndex == nil else { return nil }
            unitIndex = index
            unitLength = candidateLength
            unit = candidate
        }
        guard let index = unitIndex, let unit else { return nil }
        let countIndex = index > 0 ? index - 1 : nil
        let explicitCount = countIndex.flatMap { quantity(tokens[$0]) }
        let count = explicitCount ?? 1
        guard count.isFinite, count > 0, count <= 100 else { return nil }
        let unitTokens = (index..<(index + unitLength)).filter { $0 < tokens.count }
        let removed = Set(unitTokens + [explicitCount == nil ? nil : countIndex].compactMap { $0 })
        let search = tokens.enumerated().filter { !removed.contains($0.offset) }.map(\.element)
        guard !search.isEmpty else { return nil }
        let searchText = FoodItemSearch.normalized(search.joined(separator: " "))
        guard !searchText.isEmpty else { return nil }
        return ParsedDescription(searchText: searchText, quantity: count, unit: unit)
    }

    private static func normalizedUnit(_ token: String) -> String? {
        RecipeUnit.normalized(token)?.rawValue
    }

    private static func quantity(_ token: String) -> Double? {
        countWords[FoodItemSearch.normalized(token)] ?? LocaleTolerantNumber.double(from: token)
    }

    /// The portions that state the typed unit, best first: one stated EXACTLY (ingredient-search
    /// round, F4a), then those the tolerant reader reads as that unit ("cup (8 fl oz)", "cup,
    /// cooked"), then — for a typed slice or piece — those stated as the other ("piece, NFS" for a slice
    /// of pizza; food search review 2026-11-29, F2). A tolerant pick is safe because `servingBasis`
    /// still fails closed unless the food's own conversion lands on that very portion; the caller
    /// takes the first one it does. R2: bounded by `maximumPortionsPerFood`.
    private static func matchingPortions(in item: FoodItem, unit: String) -> [FoodPortion] {
        guard let target = RecipeUnit.normalized(unit) else { return [] }
        let portions = Array(item.portions.prefix(maximumPortionsPerFood))
        var found = portions.filter { $0.exactRecipeUnit == target }
        found += portions.filter { $0.exactRecipeUnit != target && $0.recipeUnit == target }
        if let twin = sliceOrPieceTwin(of: target) {
            found += portions.filter { $0.exactRecipeUnit == twin }
            found += portions.filter { $0.exactRecipeUnit != twin && $0.recipeUnit == twin }
        }
        return found
    }

    /// A slice of something is a piece of it, and the reverse: USDA states pizza in pieces.
    private static func sliceOrPieceTwin(of unit: RecipeUnit) -> RecipeUnit? {
        switch unit {
        case .slice: .piece
        case .piece: .slice
        default: nil
        }
    }

    private static func brandStrippedQuery(_ query: String, chips: [String]) -> String {
        var padded = " \(FoodItemSearch.normalized(query)) "
        for chip in chips.prefix(maximumTokens) {
            let term = FoodItemSearch.normalized(chip)
            guard !term.isEmpty else { continue }
            padded = padded.replacingOccurrences(of: " \(term) ", with: " ")
        }
        return padded.split(separator: " ").joined(separator: " ")
    }
}
