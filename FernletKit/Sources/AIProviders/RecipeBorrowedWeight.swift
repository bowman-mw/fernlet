// RecipeBorrowedWeight.swift
// AIProviders
//
// What a line's spoons or cups weigh of a food that states none (2026-12-03): the measure of the plain food of its
// kind ("1 tbsp rice vinegar" weighs as vinegar, "1/4 cup red onion" as onion), USDA's own, or a thin liquid's
// volume as its weight in water. An estimate, said to be one, and a row to check. Never a count, and never for a
// food whose kind says nothing of its weight ("hemp hearts", "corn flakes").

import Foundation
import FernletDomainModel
import FoodCatalog

/// Weighs a line by a measure its own food does not state.
nonisolated enum RecipeBorrowedWeight {
    /// Last words of a food whose plain kind weighs alike, singular. FROZEN ENGLISH MATCHING INPUTS.
    static let kinds: Set<String> = [
        "oil", "vinegar", "milk", "cheese", "yogurt", "cream", "olive", "onion", "grape", "pepper", "sugar", "syrup", "jam", "preserve", "flour",
        "bean", "broth", "stock", "mushroom", "tomato", "cabbage", "lettuce", "ham", "butter", "sauce", "dressing", "salt", "honey", "mustard",
        "raisin", "berry", "strawberry", "jalapeno", "pea", "lentil", "oat", "breadcrumb"
    ]
    /// Branded aisles of thin liquids, whose millilitre weighs about a gram, normalized. FROZEN, compared exactly.
    static let liquidAisles: Set<String> = [
        "milk", "plant based milk", "canned soup", "other soups", "cream", "vegetable cooking oils", "syrups molasses", "other cooking sauces",
        "oriental mexican ethnic sauces", "ketchup mustard bbq cheese sauce", "non alcoholic beverages ready to drink", "water", "coffee",
        "fruit vegetable juice nectars fruit drinks", "prepared pasta pizza sauces", "salad dressing mayonnaise", "cooking sauces"
    ]
    /// Words that name a thin liquid.
    static let liquids: Set<String> = ["vinegar", "broth", "stock", "milk", "sauce", "syrup", "cream", "juice", "water", "drink", "wine", "cider", "coffee", "tea"]

    /// `parsed` of `food` by its kind's measure, or as water, or nil.
    static func amount(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem, catalog: FoodCatalog) -> RecipeWeighedAmount? {
        guard parsed.unitReading == .stated, let unit = RecipeUnit.normalized(parsed.unit), parsed.quantity > 0 else { return nil }
        if unit.dimension == .mass { return served(parsed.quantity, unit, as: food) }
        guard unit.isVolume, let grams = kindsGrams(parsed, line: line, food: food, catalog: catalog) ?? waterGrams(parsed, unit: unit, food: food),
              grams.isFinite, grams > 0, grams <= RecipeConversionLimits.maxGrams else { return nil }
        if RecipeUnit.normalized(food.servingUnit)?.isVolume == true { return nil }
        return RecipeWeighedAmount(quantity: (grams * 10).rounded() / 10, unit: RecipeUnit.gram.rawValue, isStated: false, isEstimate: true)
    }

    /// What the plain food of the line's kind weighs: its name with words left out from the front.
    private static func kindsGrams(_ parsed: ParsedIngredientLine, line: String, food: FoodItem, catalog: FoodCatalog) -> Double? {
        let words = RecipeFoodMatcher.contentWords(FoodQueryTranslation.english(for: parsed.name))
        guard let last = words.last else { return nil }
        if RecipeLineWeight.isScooped(food) { return powderGrams(parsed, words: words, line: line, catalog: catalog) }
        guard kinds.contains(FoodWordStem.of(last)) else { return nil }
        for start in words.indices {
            let kept = Array(words[start...])
            let plain = ParsedIngredientLine(quantity: parsed.quantity, unit: parsed.unit, name: kept.joined(separator: " "), unitReading: .stated)
            let request = PastedRecipeReader.foodRequest(for: plain, name: plain.name, line: plain.name)
            let found = [
                start > words.startIndex ? RecipeFoodMatcher.match(request, catalog: catalog) : nil,
                RecipeReferenceRanking(words: kept, request: request, catalog: catalog, index: catalog.referenceIndex()).best()
            ].compactMap { $0 }.filter { $0.kind != .packaged && $0.item.id != food.id }
            let grams = found.lazy.compactMap { match in
                RecipeLineWeight.amount(plain, line: line, on: match.item).flatMap { RecipeLineWeight.grams($0, on: match.item) }
            }.first
            if let grams { return grams }
        }
        return nil
    }

    /// Most rows read for a powder's cup.
    static let maximumPowders = 32

    /// A powder by the cup another row of it states (USDA's whey protein powder, 32 g in a third of a cup).
    private static func powderGrams(_ parsed: ParsedIngredientLine, words: [String], line: String, catalog: FoodCatalog) -> Double? {
        let rows = catalog.referenceIndex().rows(sayingAll: words.suffix(2).map(FoodWordStem.of)).prefix(maximumPowders)
        let foods = catalog.items(ids: rows.map(\.reference.id)).filter { !RecipeLineWeight.isScooped($0) }
        return foods.lazy.compactMap { food in
            RecipeLineWeight.amount(parsed, line: line, on: food).flatMap { $0.isStated ? RecipeLineWeight.grams($0, on: food) : nil }
        }.first
    }

    /// A thin liquid's volume as its weight.
    private static func waterGrams(_ parsed: ParsedIngredientLine, unit: RecipeUnit, food: FoodItem) -> Double? {
        guard isThinLiquid(parsed, food: food) else { return nil }
        return unit.baseAmount(for: parsed.quantity)
    }

    private static func isThinLiquid(_ parsed: ParsedIngredientLine, food: FoodItem) -> Bool {
        guard let last = RecipeFoodMatcher.contentWords(parsed.name).last, liquids.contains(FoodWordStem.of(last)) else { return false }
        return food.dataType != .branded || liquidAisles.contains(FoodItemSearch.normalized(food.category))
    }

    /// A weight of a product served by volume ("50 g sugar free syrup"): its millilitres, gram for gram.
    private static func served(_ quantity: Double, _ unit: RecipeUnit, as food: FoodItem) -> RecipeWeighedAmount? {
        guard food.dataType == .branded, RecipeUnit.normalized(food.servingUnit)?.isVolume == true,
              let grams = unit.baseAmount(for: quantity) else { return nil }
        return RecipeWeighedAmount(quantity: (grams * 10).rounded() / 10, unit: RecipeUnit.milliliter.rawValue, isStated: false, isEstimate: true)
    }

    /// `amount` in millilitres when it is grams of a product served by volume ("1 can lite coconut milk").
    static func asServed(_ amount: RecipeWeighedAmount, on food: FoodItem) -> RecipeWeighedAmount {
        guard food.dataType == .branded, RecipeUnit.normalized(food.servingUnit)?.isVolume == true,
              let grams = amount.portion?.gramsPerOne.map({ $0 * amount.quantity }) else { return amount }
        return RecipeWeighedAmount(
            quantity: (grams * 10).rounded() / 10, unit: RecipeUnit.milliliter.rawValue, isStated: false, isAgreed: amount.isAgreed, isEstimate: true)
    }
}
