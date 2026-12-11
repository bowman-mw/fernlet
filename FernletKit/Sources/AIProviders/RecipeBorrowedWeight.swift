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
        "raisin", "berry", "strawberry", "jalapeno", "pea", "lentil", "oat", "breadcrumb", "date", "crema"
    ]
    /// Words that make a food weigh another amount by the cup than its plain kind: never borrowed across. FROZEN ENGLISH
    /// MATCHING INPUTS.
    static let otherDensities: Set<String> = ["freeze", "dried", "dehydrated", "powdered", "powder", "puffed", "popped", "instant", "dry"]
    /// Aisles whose chips are baking chips, which weigh as chocolate ones. FROZEN, compared exactly.
    static let bakingAisles: Set<String> = ["Baking Decorations & Dessert Toppings", "Baking Additives & Extracts", "Baking/Cooking Mixes/Supplies"]
    /// Ways a food is cooked or cured that do not change how many of it there are. FROZEN ENGLISH MATCHING INPUTS.
    static let keptCounts: Set<String> = ["confit", "smoked", "marinated", "rotisserie", "grilled", "roasted"]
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
        if parsed.unitReading == .bareCount || parsed.unitReading == .countWord { return counted(parsed, line: line, food: food, catalog: catalog) }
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
        let stem = FoodWordStem.of(last)
        if stem == "chip" || stem == "morsel", bakingAisles.contains(food.category) {
            return grams(of: [["chocolate", "chips"]], parsed: parsed, line: line, food: food, catalog: catalog)
        }
        // "Instant brown rice" weighs as USDA's instant rice, never as raw rice.
        if stem == "rice" { return words.contains("instant") ? grams(of: [["instant", "white", "rice"]], parsed: parsed, line: line, food: food, catalog: catalog) : nil }
        // A row's serving of half a cup weighs its cups ("Ice creams, vanilla"); ice cream is never cream.
        if let grams = servingGrams(parsed, food: food) { return grams }
        if stem == "cream", words.dropLast().last == "ice" { return nil }
        let named = kinds.contains(stem) ? words : food.category == cheeseAisle ? [last] : ownWords(of: food)
        guard !named.isEmpty else { return nil }
        return grams(of: named.indices.map { Array(named[$0...]) }.filter { otherDensities.intersection(named).isSubset(of: $0) }, parsed: parsed, line: line, food: food, catalog: catalog)
    }

    /// A serving its row states as a share of a measure ("serving 1/2 cup", 66 g of vanilla ice cream).
    static let servingPattern = #"serving\s+(\d+)(?:/(\d+))?\s+(cup|cups|tbsp|tablespoons?|tsp|teaspoons?)\b"#

    /// What a line's volume weighs by the serving its row states as a share of a measure.
    private static func servingGrams(_ parsed: ParsedIngredientLine, food: FoodItem) -> Double? {
        guard let wanted = RecipeUnit.normalized(parsed.unit)?.baseAmount(for: parsed.quantity) else { return nil }
        for portion in food.portions.prefix(FoodPortionReader.maxPortionsRead) where portion.hasValidGramMeasure {
            guard let found = RecipeLineText.groups(servingPattern, in: (portion.unit + " " + (portion.description ?? "")).lowercased()),
                  let top = found[1].flatMap(Double.init), let unit = found[3].flatMap({ RecipeUnit.normalized($0) }) else { continue }
            let share = top / (found[2].flatMap(Double.init) ?? 1)
            guard share > 0, let measure = unit.baseAmount(for: share * portion.amount), measure > 0 else { continue }
            return portion.gramWeight * wanted / measure
        }
        return nil
    }

    /// The words a row names its food by, when they are of a kind: "Clarified butter" of ghee's row, "Dates" of medjool ones.
    private static func ownWords(of food: FoodItem) -> [String] {
        guard !RecipeLineWeight.isPackaged(food) else { return [] }
        let segments = food.name.split(separator: ",").prefix(2).map { RecipeFoodMatcher.contentWords(String($0.prefix { $0 != "(" })) }
        return segments.last { $0.last.map { kinds.contains(FoodWordStem.of($0)) } ?? false } ?? []
    }

    /// What so many of a food weigh that its product does not say: as the same one not so cooked ("4 duck legs confit").
    private static func counted(_ parsed: ParsedIngredientLine, line: String, food: FoodItem, catalog: FoodCatalog) -> RecipeWeighedAmount? {
        let words = RecipeFoodMatcher.contentWords(parsed.name), kept = words.filter { !keptCounts.contains($0) }
        guard !kept.isEmpty, kept.count < words.count, RecipeLineWeight.isPackaged(food) else { return nil }
        let plain = parsed.naming(kept)
        guard let match = RecipeFoodMatcher.match(PastedRecipeReader.foodRequest(for: plain, name: plain.name, line: plain.name), catalog: catalog), match.kind != .packaged,
              let grams = RecipeLineWeight.amount(plain.counting(match.shape), line: line, on: match.item).flatMap({ RecipeLineWeight.grams($0, on: match.item) }),
              grams.isFinite, grams > 0, grams <= RecipeConversionLimits.maxGrams else { return nil }
        return RecipeWeighedAmount(quantity: (grams * 10).rounded() / 10, unit: RecipeUnit.gram.rawValue, isStated: false, isEstimate: true)
    }

    /// The aisle of cheese, whose products weigh as the cheese they are. FROZEN, compared exactly.
    static let cheeseAisle = "Cheese"

    /// So many of a food of the inches the line says, by the portion of them another row of it states: a 6 inch tortilla.
    static func inched(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem, catalog: FoodCatalog) -> RecipeWeighedAmount? {
        let stems = RecipeFoodMatcher.contentWords(parsed.name).map(FoodWordStem.of)
        guard parsed.unitReading == .bareCount || parsed.unitReading == .countWord, !stems.isEmpty, RecipeLineInches.stated(in: line) != nil else { return nil }
        if let own = RecipeLineInches.sized(parsed.quantity, line: line, on: food) { return own }
        let rows = catalog.referenceIndex().rows(sayingAll: stems).prefix(maximumSized)
        let sister = catalog.items(ids: rows.map(\.reference.id)).lazy.filter { RecipeReferenceRanking.isSameNutrition($0, food) }
            .compactMap { row in RecipeLineInches.sized(parsed.quantity, line: line, on: row).flatMap { RecipeLineWeight.grams($0, on: row) } }.first
        guard let sister, sister > 0, sister <= RecipeConversionLimits.maxGrams else { return nil }
        return RecipeWeighedAmount(quantity: (sister * 10).rounded() / 10, unit: RecipeUnit.gram.rawValue, isStated: false, isEstimate: true)
    }

    /// Most rows read for another size of a food.
    static let maximumSized = 60

    /// So many of a food of the size the line says, by the portion of that size another row of it states: USDA's jumbo egg.
    static func sized(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem, catalog: FoodCatalog) -> RecipeWeighedAmount? {
        let words = RecipeFoodMatcher.contentWords(parsed.name)
        guard parsed.unitReading != .stated, let head = words.last.map(FoodWordStem.of), let size = words.first(where: RecipeFoodWords.sizeChanging.contains),
              head == FoodWordStem.words(in: String(food.name.prefix { $0 != "," })).first.map(FoodWordStem.of) else { return nil }
        let rows = catalog.referenceIndex().rows(sayingAll: [head]).filter { $0.words.first.map(FoodWordStem.of) == head }.prefix(maximumSized)
        let sisters = catalog.items(ids: rows.map(\.reference.id)).filter { RecipeReferenceRanking.isSameNutrition($0, food) }
        let each = sisters.lazy.compactMap { row in
            RecipePortionPicker.usdaOptions(for: row).first { $0.dimension == .count && FoodItemSearch.normalized($0.label).split(separator: " ").first.map(String.init) == size }?.gramsPerOne
        }.first
        guard let each, parsed.quantity > 0, each * parsed.quantity <= RecipeConversionLimits.maxGrams else { return nil }
        return RecipeWeighedAmount(quantity: (each * parsed.quantity * 10).rounded() / 10, unit: RecipeUnit.gram.rawValue, isStated: false, isEstimate: true)
    }

    /// What a line's amount weighs of the first of `wordings` a row of another food weighs it as.
    private static func grams(of wordings: [[String]], parsed: ParsedIngredientLine, line: String, food: FoodItem, catalog: FoodCatalog) -> Double? {
        for (position, kept) in wordings.enumerated() {
            let plain = ParsedIngredientLine(quantity: parsed.quantity, unit: parsed.unit, name: kept.joined(separator: " "), unitReading: .stated)
            let request = PastedRecipeReader.foodRequest(for: plain, name: plain.name, line: plain.name)
            let found = [
                position > 0 || wordings.count == 1 ? RecipeFoodMatcher.match(request, catalog: catalog) : nil,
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
        let words = RecipeFoodMatcher.contentWords(parsed.name)
        guard let last = words.last, liquids.contains(FoodWordStem.of(last)), words.dropLast().last != "ice" else { return false }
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
