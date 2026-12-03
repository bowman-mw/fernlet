// PastedRecipeReader+Binding.swift
// AIProviders
//
// The binding half of the pasted-recipe reader (see `PastedRecipeReader.swift`): one ingredient line to
// one editor row, on the catalog's own data, with how sure the match is.

import Foundation
import FernletDomainModel
import FoodCatalog

extension PastedRecipeReader {
    // MARK: - Binding

    /// Binds every line in `draft` to an editor row (one catalog search per line; the draft is capped at
    /// `RecipeWebImporter.maxImportedIngredients` lines).
    nonisolated public static func rows(for draft: PastedRecipeDraft, catalog: FoodCatalog) -> [PastedIngredientRow] {
        draft.ingredients.prefix(RecipeWebImporter.maxImportedIngredients).map { quotingWritten($0, bind($0, catalog: catalog)) }
    }

    /// `row` quoting the line as written when it was translated first, and one to check when the
    /// translation failed a check.
    nonisolated static func quotingWritten(_ line: PastedIngredientLine, _ row: PastedIngredientRow) -> PastedIngredientRow {
        guard line.written != nil || line.isDoubted else { return row }
        let match = line.isDoubted && row.match == .confident ? .check : row.match
        return PastedIngredientRow(
            input: row.input, match: match, original: line.shown, isEstimatedAmount: row.isEstimatedAmount,
            isTranslated: line.written != nil)
    }

    /// One line's editor row.
    ///
    /// The amount is read by the importer's own line parser (``RecipeWebImporter/parseIngredientLine(_:languages:)``)
    /// so a count word, a bare count and a stated unit mean what they mean on a web import. The food
    /// binds the catalog's first `.machineGenerated` row in the recipe editor's ingredient-identity order
    /// — the row the editor's own search would show first for those words (so a bare "flour" binds
    /// all-purpose wheat flour, `FoodPlainness.recipeDefaults`). Confident only when the
    /// amount converts on that row's own data AND the row clears the meal-review rule
    /// (`FoodItemSearch.confidentBindScore`, and its name states the food as words); a typical size or
    /// an amount the row cannot weigh is a row to check, and a line with no amount is left unbound.
    /// A line nothing matched keeps the amount and unit it states (``unboundInput(named:amount:)``).
    nonisolated static func bind(_ line: PastedIngredientLine, catalog: FoodCatalog) -> PastedIngredientRow {
        let food = String(line.food.trimmingCharacters(in: .whitespacesAndNewlines).prefix(RecipeWebImporter.maxImportedIngredientLineCharacters))
        let stated = parsedLine(line)
        let unbound = PastedIngredientRow(
            input: unboundInput(named: food.isEmpty ? line.original : food, amount: stated),
            match: .noMatch, original: line.original)
        guard let parsed = stated, parsed.name.count >= FoodItemSearch.minimumQueryLength else { return unbound }
        let choice = RecipeFoodWording.openChoice(parsed.name)
        let named = choice ?? parsed.name
        guard let match = catalog.results(
            for: RecipeFoodWording.plainQuery(for: named) ?? named, limit: 1, context: .machineGenerated, ranking: .ingredientIdentity).first
        else { return unbound }
        if case .byEye(let measure) = parsed.unitReading {
            return byEyeRow(measure, count: parsed.quantity, match: match, unbound: unbound)
        }
        let mustCheck = choice != nil || RecipeAmountRange.lowEnd(of: RecipeWebImporter.foldingVulgarFractions(line.original)) != nil

        let grams = match.exactMacros
        func row(quantity: Double, unit: String, portion: RecipePortionOption?, _ result: PastedIngredientMatch) -> PastedIngredientRow {
            PastedIngredientRow(
                input: ManualRecipeIngredientInput(
                    name: match.name, selectedFoodItemId: match.id, quantity: quantity, unit: unit,
                    protein: grams.protein, carbs: grams.carbs, fat: grams.fat, portion: portion),
                match: result, original: line.original)
        }

        if parsed.unitReading == .bottle {
            // A bottle is weighed by the bottle the row states and entered in grams, to check; a row
            // that states none keeps the count, and the editor asks what one weighs.
            if let grams = RecipeWebImporter.bottleGrams(of: parsed, on: match) {
                return row(quantity: grams, unit: RecipeUnit.gram.rawValue, portion: nil, .check)
            }
            return row(quantity: parsed.quantity, unit: RecipeUnit.each.rawValue, portion: nil, .check)
        }
        let units = triedUnits(for: parsed, on: match, original: line.original)
        for unit in units where RecipeIngredient(foodItemId: match.id, quantity: parsed.quantity, unit: unit)
            .servingConversion(using: match) != nil {
            return row(quantity: parsed.quantity, unit: unit, portion: nil,
                       !mustCheck && isConfident(match, query: named, catalog: catalog) ? .confident : .check)
        }
        for unit in units {
            guard let recipeUnit = RecipeUnit.normalized(unit),
                  let assumed = RecipeAssumedAmount.reading(
                    quantity: parsed.quantity, unit: recipeUnit, line: line.original, food: match) else { continue }
            switch assumed {
            case .portion(let option, let quantity): return row(quantity: quantity, unit: unit, portion: option, .check)
            case .grams(let grams): return row(quantity: grams, unit: RecipeUnit.gram.rawValue, portion: nil, .check)
            case .unit(let one, let quantity): return row(quantity: quantity, unit: one.rawValue, portion: nil, .check)
            case .servings(let count): return row(quantity: count, unit: RecipeUnit.serving.rawValue, portion: nil, .check)
            }
        }
        for unit in units {
            guard let recipeUnit = RecipeUnit.normalized(unit),
                  let total = TypicalPortionTable.grams(quantity: parsed.quantity, unit: recipeUnit, for: match),
                  parsed.quantity > 0 else { continue }
            let perOne = total / parsed.quantity
            let option = RecipePortionPicker.choices(for: match).options.first {
                $0.source == .typicalSize && abs(($0.gramsPerOne ?? -1) - perOne) <= 0.05
            }
            if let option {
                return row(quantity: parsed.quantity, unit: unit, portion: option, .check)
            }
            return row(quantity: total, unit: RecipeUnit.gram.rawValue, portion: nil, .check)
        }
        // The food bound but cannot weigh this amount: the editor asks what one weighs (Rung E).
        return row(quantity: parsed.quantity, unit: parsed.unit, portion: nil, .check)
    }

    /// The units a line is tried in on `match`. "2 american cheese slices" counts slices before anything
    /// else one of the food may be.
    private nonisolated static func triedUnits(for parsed: ParsedIngredientLine, on match: FoodItem, original: String) -> [String] {
        let slices = parsed.unitReading == .bareCount && RecipeAssumedAmount.countsSlices(original)
        return (slices ? [RecipeUnit.slice.rawValue] : []) + parsed.candidateUnits(on: match)
    }

    /// The editor row for a line nothing matched: unbound, its food typed into the search, and the
    /// amount and unit the line states when it states them ("1 cup dragonfruit sauce" stays 1 cup), so
    /// "Make a recipe for it" opens with that amount as the new recipe's Makes and a food picked later
    /// keeps it. A line with no amount, or one out of range, keeps the editor's own default (1 serving).
    nonisolated static func unboundInput(named name: String, amount: ParsedIngredientLine?) -> ManualRecipeIngredientInput {
        if let amount, case .byEye = amount.unitReading { return ManualRecipeIngredientInput(name: amount.name) }
        guard let amount, amount.quantity.isFinite, amount.quantity > 0,
              amount.quantity <= SharedRecipeLimits.maxQuantity else {
            return ManualRecipeIngredientInput(name: name)
        }
        return ManualRecipeIngredientInput(name: name, quantity: amount.quantity, unit: amount.unit)
    }

    /// `line` as the importer's parser reads it: the model's amount, unit and food recomposed, else the
    /// original line. Nil when neither states an amount.
    nonisolated static func parsedLine(_ line: PastedIngredientLine) -> ParsedIngredientLine? {
        // A bare count ("2 american cheese slices", "2 eggs") travels as "serving": read back from its
        // parts it would be servings of 100 g, so the line itself says what it is (2026-12-02).
        if line.unit == RecipeUnit.serving.rawValue, let own = RecipeWebImporter.parseIngredientLine(line.original),
           own.unitReading == .bareCount, own.quantity == line.quantity {
            return own
        }
        if let quantity = line.quantity, quantity.isFinite, quantity > 0 {
            let amount = quantity == quantity.rounded() ? String(Int(quantity)) : String(quantity)
            let composed = [amount, line.unit ?? "", line.food].filter { !$0.isEmpty }.joined(separator: " ")
            if let parsed = RecipeWebImporter.parseIngredientLine(composed) { return parsed }
        }
        if let parsed = RecipeWebImporter.parseIngredientLine(line.original) { return parsed }
        return SubjectiveMeasure.reading(of: line.original)
            .flatMap { RecipeWebImporter.byEyeLine($0, languages: .current) }
    }

    /// The row of a measure by eye ("a drizzle of oil"): the food bound, its amount the agreed estimate
    /// and marked as one, always a row to check. A spoon the food cannot weigh keeps the estimate in
    /// spoons; a measure with no estimate for this food ("a bunch of cilantro" on a row with no bunch)
    /// leaves the line unbound, with no amount, as "salt to taste" is.
    nonisolated static func byEyeRow(
        _ measure: SubjectiveMeasure, count: Double, match: FoodItem, unbound: PastedIngredientRow
    ) -> PastedIngredientRow {
        func row(quantity: Double, unit: RecipeUnit, portion: RecipePortionOption?) -> PastedIngredientRow {
            let grams = match.exactMacros
            return PastedIngredientRow(
                input: ManualRecipeIngredientInput(
                    name: match.name, selectedFoodItemId: match.id, quantity: quantity, unit: unit.rawValue,
                    protein: grams.protein, carbs: grams.carbs, fat: grams.fat, portion: portion),
                match: .check, original: unbound.original, isEstimatedAmount: true)
        }
        switch measure.weight {
        case .volume(let each, let unit):
            return spoonRow(quantity: each * count, unit: unit, match: match, row: row)
        case .cupOfGreens:
            guard greensCategories.contains(match.category) else { return unbound }
            return spoonRow(quantity: count, unit: .cup, match: match, row: row)
        case .ownPortion:
            let own = RecipePortionPicker.usdaOptions(for: match).first {
                $0.dimension == .count && FoodItemSearch.normalized($0.label).split(separator: " ").first.map(String.init) == measure.rawValue
            }
            guard let own else { return unbound }
            return row(quantity: count, unit: .each, portion: own)
        }
    }

    /// The categories whose handful is a cup: vegetables and fresh herbs. FROZEN, compared exactly.
    nonisolated static let greensCategories: Set<String> = [
        "Pre-Packaged Fruit & Vegetables", "Spices and Herbs", "Vegetables and Vegetable Products"
    ]

    /// `quantity` `unit` of `match`: on its own data, else as an assumed or typical size, else as it is.
    private nonisolated static func spoonRow(
        quantity: Double, unit: RecipeUnit, match: FoodItem,
        row: (Double, RecipeUnit, RecipePortionOption?) -> PastedIngredientRow
    ) -> PastedIngredientRow {
        if RecipeIngredient(foodItemId: match.id, quantity: quantity, unit: unit.rawValue).servingConversion(using: match) != nil {
            return row(quantity, unit, nil)
        }
        switch RecipeAssumedAmount.reading(quantity: quantity, unit: unit, line: match.name, food: match) {
        case .portion(let option, let amount)?: return row(amount, unit, option)
        case .grams(let grams)?: return row(grams, .gram, nil)
        case .unit?, .servings?, nil: break
        }
        if let grams = TypicalPortionTable.grams(quantity: quantity, unit: unit, for: match) { return row(grams, .gram, nil) }
        return row(quantity, unit, nil)
    }

    /// The meal-review confidence rule on one bind: the row's cold score for `query` reaches
    /// `FoodItemSearch.confidentBindScore` and its name states `query` as words. Pasted recipes add one
    /// more (owner decision 2026-11-15): the name says nothing BUT the query and how it is prepared
    /// (``nameAddsOnlyPreparation(_:query:)``), so "300 g spaghetti" bound to "Spaghetti, spinach,
    /// cooked" is a row to check, not a quiet match. The row a hand-picked recipe default names for a
    /// food that is exactly its word (`FoodPlainness.recipeDefaults`: a bare "milk" is whole cow's
    /// milk) is confident whatever else its USDA name says ("Milk, whole, 3.25% milkfat, with added
    /// vitamin D"): it is the owner's plain food for exactly what was typed (2026-12-02), not a
    /// variety the line never named. The amount must still convert on the row's own data.
    nonisolated static func isConfident(_ item: FoodItem, query typed: String, catalog: FoodCatalog) -> Bool {
        // A line in the app's language is judged by the catalog's words for it, as it was bound.
        let query = FoodQueryTranslation.english(for: typed)
        if FoodPlainness.recipeDefaultID(for: FoodItemSearch.searchTokens(in: query)) == item.id { return true }
        guard FoodItemSearch.nameStatesQueryAsWords(item.name, query: query),
              nameAddsOnlyPreparation(item.name, query: query),
              let score = catalog.scoredResults(for: query, limit: 25).first(where: { $0.item.id == item.id })?.score
        else { return false }
        return score >= FoodItemSearch.confidentBindScore
    }

    /// Words a catalog name may add to the pasted food and still name the same food: how it is cooked,
    /// cut, kept or salted, a plain/regular marker, and the USDA class a name opens with ("Cheese,
    /// parmesan"). Anything else — a variety (spinach, whole-wheat), an add-in, a brand — is a
    /// different food the person should look at.
    nonisolated static let preparationWords: Set<String> = [
        "cooked", "uncooked", "raw", "dry", "dried", "boiled", "drained", "steamed", "baked", "roasted",
        "grilled", "fried", "broiled", "braised", "stewed", "poached", "sauteed", "toasted", "fresh",
        "frozen", "canned", "chopped", "minced", "sliced", "diced", "grated", "shredded", "ground",
        "crushed", "peeled", "whole", "plain", "regular", "original", "natural", "salted", "unsalted",
        "sweetened", "unsweetened", "enriched", "unenriched", "prepared", "unprepared", "boneless",
        "skinless", "skin", "meat", "only", "mature", "ripe", "with", "without", "added", "salt", "no",
        "and", "or", "of", "all", "purpose",
        "cheese", "chicken", "beef", "pork", "turkey", "lamb", "veal", "duck", "fish", "egg", "eggs",
        "spices", "nuts", "seeds", "beverages", "cereals", "peppers", "onions", "mushrooms", "squash",
        "lettuce", "cabbage"
    ]

    /// Longest catalog name read, in characters (R2: the word walk is bounded by it).
    nonisolated static let maxNameCharacters = 200

    /// True when every word of `name` is a word of `query` (any plural or singular form) or a
    /// ``preparationWords`` word.
    nonisolated static func nameAddsOnlyPreparation(_ name: String, query: String) -> Bool {
        func words(_ text: String) -> [String] {
            String(text.lowercased().prefix(maxNameCharacters))
                .split { !$0.isLetter }
                .map(String.init)
        }
        var queryForms: Set<String> = []
        for word in words(query) {
            queryForms.formUnion(FoodIngredientIdentity.forms(of: word))
        }
        // Both sides singularized: "tomato" names "Tomatoes, raw", "chicken breasts" names "Chicken breast".
        return words(name).allSatisfy {
            preparationWords.contains($0) || !FoodIngredientIdentity.forms(of: $0).isDisjoint(with: queryForms)
        }
    }
}
