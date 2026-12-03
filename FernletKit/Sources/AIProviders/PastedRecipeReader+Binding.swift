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
    /// is the row ``RecipeFoodMatcher`` says the words name; a line it finds none for stays unbound, with
    /// the amount and unit it states (``unboundInput(named:amount:)``), and so does a line with no amount.
    /// The amount is weighed by ``RecipeLineWeight``. Confident only when the food is the plain one the
    /// words name and the amount weighs on its own data as the line states it; a respelled or shortened
    /// wording, a typical size, or an amount nothing weighs is a row to check.
    nonisolated static func bind(_ line: PastedIngredientLine, catalog: FoodCatalog) -> PastedIngredientRow {
        bind(line, readAs: parsedLine(line), catalog: catalog)
    }

    /// ``bind(_:catalog:)`` of a line already read; nil when it states no amount.
    nonisolated static func bind(_ line: PastedIngredientLine, readAs stated: ParsedIngredientLine?, catalog: FoodCatalog) -> PastedIngredientRow {
        let food = String(line.food.trimmingCharacters(in: .whitespacesAndNewlines).prefix(RecipeWebImporter.maxImportedIngredientLineCharacters))
        let unbound = PastedIngredientRow(
            input: unboundInput(named: food.isEmpty ? line.original : food, amount: stated),
            match: .noMatch, original: line.original)
        if RecipeFoodWording.countsNothing(stated?.name ?? food) {
            return PastedIngredientRow(input: unbound.input, match: .confident, original: line.original)
        }
        guard let parsed = stated, parsed.name.count >= FoodItemSearch.minimumQueryLength,
              let found = foodMatch(for: parsed, line: line, catalog: catalog) else { return unbound }
        if case .byEye(let measure) = parsed.unitReading {
            return byEyeRow(measure, count: parsed.quantity, name: parsed.name, match: found.match.item, unbound: unbound)
        }
        let isRange = RecipeAmountRange.lowEnd(of: RecipeWebImporter.foldingVulgarFractions(line.original)) != nil
        let counted = parsed.counting(found.match.shape)
        let amount = found.match.isAnotherSize && parsed.unitReading != .stated
            ? RecipeLineWeight.unweighed(counted, on: found.match.item) : weighedAmount(counted, line: line.original, on: found.match.item)
        let isSure = found.match.isSure && !found.isToCheck && !isRange && amount.isStated
            && !offersAChoice(line.original) && isSaid(parsed.name, in: line.original)
            && !weighsItsLiquid(line.original, states: parsed.states, food: found.match.item)
            && !(parsed.unitReading != .stated && countsAnotherSize(line.original, food: found.match.item))
        return boundRow(found.match.item, amount: amount, match: isSure ? .confident : .check, original: line.original)
    }

    /// Whether a line offers a choice of foods ("butter or oil"), outside a note in brackets.
    private nonisolated static func offersAChoice(_ line: String) -> Bool {
        let plain = line.replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
        return LanguagePack.folded(plain).split { !$0.isLetter }.contains("or")
    }

    /// Whether a can's own size was weighed as food that is drained, which the line does not say: the size
    /// counts the liquid too.
    private nonisolated static func weighsItsLiquid(_ line: String, states: Set<RecipeFoodState>, food: FoodItem) -> Bool {
        guard !states.contains(.drained), RecipeRowState(name: food.name, category: food.category).isDrained else { return false }
        return !RecipeFoodWords.liquidContainers.isDisjoint(with: LanguagePack.folded(line).split { !$0.isLetter }.map(String.init))
    }

    /// Whether the line counts a size the row's one is not ("12 jumbo shrimp").
    private nonisolated static func countsAnotherSize(_ line: String, food: FoodItem) -> Bool {
        let said = LanguagePack.folded(line).split { !$0.isLetter }.prefix(4).map(String.init)
        let named = Set(FoodItemSearch.normalized(food.name).split(separator: " ").map(String.init))
        return said.contains { RecipeFoodWords.sizeChanging.contains($0) && !named.contains($0) }
    }

    /// Whether the line says every word of its food's name: a name read as another word ("flower" as
    /// flour) is one to check. A longer form of a word counts ("1 lemon, juiced" is lemon juice).
    private nonisolated static func isSaid(_ name: String, in line: String) -> Bool {
        let said = FoodItemSearch.normalized(line).split(separator: " ").map { FoodWordStem.of(String($0)) }
        return RecipeFoodMatcher.contentWords(name).allSatisfy { word in
            let stem = FoodWordStem.of(word)
            return said.contains { $0.hasPrefix(stem) || stem.hasPrefix($0) && $0.count > 2 }
        }
    }

    /// The editor row of `food` holding `amount`.
    private nonisolated static func boundRow(
        _ food: FoodItem, amount: RecipeWeighedAmount, match: PastedIngredientMatch, original: String
    ) -> PastedIngredientRow {
        let grams = food.exactMacros
        return PastedIngredientRow(
            input: ManualRecipeIngredientInput(
                name: food.name, selectedFoodItemId: food.id, quantity: amount.quantity, unit: amount.unit,
                protein: grams.protein, carbs: grams.carbs, fat: grams.fat, portion: amount.portion),
            match: match, original: original)
    }

    /// The row the line's food names, and whether it is one to check whatever it matched: the line leaves
    /// the food to the cook ("your pasta of choice"), or only the model's word for the food is one the
    /// catalog has. The line's own words come first even when they were respelled or shortened, because
    /// the model's are often wider ("chicken" for "chicken breats").
    private nonisolated static func foodMatch(
        for parsed: ParsedIngredientLine, line: PastedIngredientLine, catalog: FoodCatalog
    ) -> (match: RecipeFoodMatch, isToCheck: Bool)? {
        let choice = RecipeFoodWording.openChoice(parsed.name)
        let read = RecipeFoodMatcher.match(foodRequest(for: parsed, name: choice ?? parsed.name, line: line.original), catalog: catalog)
        if let read { return (read, choice != nil) }
        guard let suggested = line.suggestedFood, suggested.count >= FoodItemSearch.minimumQueryLength else { return nil }
        return RecipeFoodMatcher.match(foodRequest(for: parsed, name: suggested, line: line.original), catalog: catalog).map { ($0, true) }
    }

    /// What `parsed` says of a food named `name`.
    nonisolated static func foodRequest(for parsed: ParsedIngredientLine, name: String, line: String) -> RecipeFoodRequest {
        var states = parsed.states
        // A can holds the canned food; a cube of broth is dry.
        if case .countNoun(let noun) = parsed.unitReading, noun == .can { states.insert(.canned) }
        let words = Set(RecipeFoodMatcher.contentWords(name).map(FoodWordStem.of))
        if !words.isDisjoint(with: RecipeFoodWords.broths), words.contains("cube") || parsed.unit == RecipeCountNoun.cube.rawValue { states.insert(.dry) }
        let lineWords = Set(LanguagePack.folded(line).split { !$0.isLetter }.map(String.init))
        return RecipeFoodRequest(
            name: name, states: states, lean: RecipeLeanRatio.stated(in: line),
            impliesFresh: parsed.unit == RecipeUnit.cup.rawValue || !lineWords.isDisjoint(with: RecipeFoodWords.freshSigns),
            isSpoonful: parsed.unit == RecipeUnit.teaspoon.rawValue || parsed.isPinched,
            isBySpoon: [RecipeUnit.teaspoon.rawValue, RecipeUnit.tablespoon.rawValue].contains(parsed.unit) || parsed.isPinched,
            isBottle: parsed.unitReading == .bottle,
            saysSkin: lineWords.isSuperset(of: ["skin", "on"]) || lineWords.isSuperset(of: ["bone", "in"]),
            phrases: phrases(around: name, in: line),
            isSkinless: !lineWords.isDisjoint(with: RecipeFoodWords.skinlessWords),
            weighs: { food, shape in RecipeLineWeight.weighing(of: parsed.counting(shape), line: line, on: food) })
    }

    /// Most words before a food's name that are read with it.
    nonisolated static let maxLeadingWords = 3

    /// `name` with the words the line writes straight before it, the longest first: "shredded chicken" of
    /// "2 cups shredded chicken", whose food reads as chicken.
    private nonisolated static func phrases(around name: String, in line: String) -> [String] {
        let words = LanguagePack.folded(line).split { !$0.isLetter && !$0.isNumber && $0 != "%" }.map(String.init)
        let named = LanguagePack.folded(name).split { !$0.isLetter && !$0.isNumber && $0 != "%" }.map(String.init)
        guard !named.isEmpty, named.count <= words.count,
              let start = (0...(words.count - named.count)).first(where: { Array(words[$0..<($0 + named.count)]) == named }) else { return [] }
        return (1...maxLeadingWords).reversed().compactMap { count in
            start >= count ? words[(start - count)..<(start + named.count)].joined(separator: " ") : nil
        }
    }

    /// What the line's amount weighs on `food`: its first amount, else the second one it states, which
    /// also answers when the first is a weight the second contradicts by more than
    /// ``alternateTolerance``; else the amount as it stands.
    nonisolated static func weighedAmount(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> RecipeWeighedAmount {
        let first = RecipeLineWeight.amount(parsed, line: line, on: food)
        guard let alternate = parsed.alternate else { return first ?? RecipeLineWeight.unweighed(parsed, on: food) }
        let second = RecipeLineWeight.amount(
            ParsedIngredientLine(quantity: alternate.quantity, unit: alternate.unit, name: parsed.name, unitReading: .stated),
            line: line, on: food)
        guard let first else { return second ?? RecipeLineWeight.unweighed(parsed, on: food) }
        // A size written on the line comes before an agreed one ("1 can (15 oz) beans").
        if first.isAgreed, let second { return second }
        guard let second, let one = RecipeLineWeight.grams(first, on: food), let other = RecipeLineWeight.grams(second, on: food),
              RecipeUnit.normalized(alternate.unit)?.dimension == .mass,
              abs(one - other) > alternateTolerance * max(one, other) else { return first }
        return RecipeWeighedAmount(quantity: second.quantity, unit: second.unit, portion: second.portion, isStated: false)
    }

    /// How far a line's two amounts may differ, as a share of the larger, before its stated weight is
    /// taken over its count or its cup.
    nonisolated static let alternateTolerance = 1.0 / 3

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

    /// `line` as the importer's parser reads it: the line as written when it states the amount the line
    /// carries, else the amount, unit and food recomposed, else the written line. Nil when none states an
    /// amount. The written line is read first because only it says the food's state, its second amount
    /// and what a bare count counts ("2 eggs" travels as 2 servings).
    nonisolated static func parsedLine(_ line: PastedIngredientLine) -> ParsedIngredientLine? {
        let written = RecipeWebImporter.parseIngredientLine(line.original)
        if let written, line.quantity == nil || agrees(written, with: line) { return written }
        if let quantity = line.quantity, quantity.isFinite, quantity > 0 {
            let amount = quantity == quantity.rounded() ? String(Int(quantity)) : String(quantity)
            let composed = [amount, line.unit ?? "", line.food].filter { !$0.isEmpty }.joined(separator: " ")
            if let parsed = RecipeWebImporter.parseIngredientLine(composed) { return parsed }
        }
        if let written { return written }
        return SubjectiveMeasure.reading(of: line.original)
            .flatMap { RecipeWebImporter.byEyeLine($0, languages: .current) }
    }

    /// Whether the written line reads as the amount and food `line` carries. A line split off a longer one
    /// ("1 tsp each salt and pepper") carries a food the written line does not read as.
    private nonisolated static func agrees(_ written: ParsedIngredientLine, with line: PastedIngredientLine) -> Bool {
        guard written.quantity == line.quantity, written.unit == line.unit else { return false }
        return LanguagePack.folded(written.name) == LanguagePack.folded(line.food)
    }

    /// The row of a measure by eye ("a drizzle of oil"): the food bound, its amount the agreed estimate
    /// and marked as one, always a row to check. A spoon the food cannot weigh keeps the estimate in
    /// spoons; a measure with no estimate for this food ("a bunch of cilantro" on a row with no bunch)
    /// leaves the line unbound, with no amount, as "salt to taste" is.
    nonisolated static func byEyeRow(
        _ measure: SubjectiveMeasure, count: Double, name: String = "", match: FoodItem, unbound: PastedIngredientRow
    ) -> PastedIngredientRow {
        func row(quantity: Double, unit: RecipeUnit, portion: RecipePortionOption?) -> PastedIngredientRow {
            let grams = match.exactMacros
            return PastedIngredientRow(
                input: ManualRecipeIngredientInput(
                    name: match.name, selectedFoodItemId: match.id, quantity: quantity, unit: unit.rawValue,
                    protein: grams.protein, carbs: grams.carbs, fat: grams.fat, portion: portion),
                match: .check, original: unbound.original, isEstimatedAmount: true)
        }
        let agreed = RecipeAgreedWeight.grams(of: measure, name: name, on: match).map {
            RecipePortionOption(source: .typicalSize, label: measure.rawValue, gramsPerOne: $0, dimension: .count)
        }
        switch measure.weight {
        case .volume(let each, let unit):
            // A knob of ginger is agreed; a knob of butter is a spoon.
            if let agreed { return row(quantity: count, unit: .each, portion: agreed) }
            return spoonRow(quantity: each * count, unit: unit, match: match, row: row)
        case .cupOfGreens:
            guard greensCategories.contains(match.category) else { return unbound }
            return spoonRow(quantity: count, unit: .cup, match: match, row: row)
        case .ownPortion:
            let own = FoodPortionReader.one(of: [measure.rawValue, measure.rawValue + "s"], size: nil, in: match.portions)
            return row(quantity: count, unit: .each, portion: own?.option ?? agreed)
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

nonisolated extension ParsedIngredientLine {
    /// The line measures by eye.
    var isByEye: Bool {
        if case .byEye = unitReading { return true }
        return false
    }

    /// The line measures by the pinch or dash.
    var isPinched: Bool {
        if case .byEye(let measure) = unitReading { return measure == .pinch || measure == .dash }
        return false
    }

    /// The line counting the food by `noun` when its count is bare: "3 celery stalks" counts stalks.
    func counting(_ noun: RecipeCountNoun?) -> ParsedIngredientLine {
        guard let noun, unitReading == .bareCount || unitReading == .countWord else { return self }
        var line = ParsedIngredientLine(quantity: quantity, unit: noun.rawValue, name: name, unitReading: .countNoun(noun))
        line.alternate = alternate
        line.states = states
        return line
    }
}
