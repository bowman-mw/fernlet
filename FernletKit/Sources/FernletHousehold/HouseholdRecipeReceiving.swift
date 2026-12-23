// HouseholdRecipeReceiving.swift
// FernletHousehold
//
// What is taken off a recipe before it is put on the shelf, and what is checked when another member's is read
// (household step 2d, plan section 7: "Received text is marked peer-supplied ... and no phone ever fetches a
// picture from a link another member supplied").

import FernletDomainModel
import Foundation

/// A recipe as it leaves this device.
nonisolated enum HouseholdRecipeSending {
    /// `content` without what is not carried (the head of `HouseholdRecipeBody.swift`). The recipe's own
    /// "updated" date is the act's, so that writing a private note says nothing to anyone.
    static func outgoing(_ content: HouseholdRecipeContent, at: Date) -> HouseholdRecipeContent {
        var out = content
        out.recipe = outgoing(content.recipe, at: at)
        out.blocks = content.blocks.map { outgoing($0, at: at) }
        out.foods = content.foods.map(outgoing)
        return out
    }

    /// A food as it leaves this device, in a recipe or by itself: without what was searched for, the mark of a copy only this
    /// person's own devices read, and when its label was last looked at. Its link says which page it came from and no more
    /// (``HouseholdLinkCleaning``): a shop's link can hold the words searched for.
    static func outgoing(_ food: FoodItem) -> FoodItem {
        var food = food.withoutHouseholdCopyMark()
        food.tags.removeAll(where: isPrivate)
        // To the second, when the person stood with it in their hand.
        food.lastVerified = nil
        food.sourceURL = food.sourceURL.map { HouseholdLinkCleaning.cleaned($0) }
        return food
    }

    /// Whether a food's tag is the person's own business: never sent, and never taken from anybody else.
    static func isPrivate(_ tag: String) -> Bool {
        tag.hasPrefix(HouseholdRecipePolicy.privateFoodTagPrefix) || FoodItem.isHouseholdCopyMark(tag)
    }

    private static func outgoing(_ recipe: RecipeDefinition, at: Date) -> RecipeDefinition {
        var recipe = recipe
        recipe.notes = ""
        recipe.parentRecipeID = nil
        // As this build reads them: a later one may read a step's words otherwise, and the row says what was meant.
        recipe.steps = recipe.steps.map(RecipeStepReader.filled)
        recipe.createdAt = Date(timeIntervalSince1970: max(0, recipe.createdAt.timeIntervalSince1970.rounded(.down)))
        recipe.updatedAt = Date(timeIntervalSince1970: max(0, at.timeIntervalSince1970.rounded(.down)))
        recipe.webImport?.imageURLString = nil
        recipe.webImport?.webImageSuppressed = nil
        // Who shared the link with them, and what was searched for, is not the household's.
        if let link = recipe.webImport?.sourceURLString { recipe.webImport?.sourceURLString = HouseholdLinkCleaning.cleaned(link) }
        return recipe
    }
}

nonisolated extension FoodItem {
    /// The link this food of the person's own goes on with once the household's `theirs` is taken into it: as they saved it
    /// where it is the same page, since theirs came without what may not travel.
    func ownLink(whereSameAs theirs: FoodItem) -> URL? { isFromSamePage(as: theirs) ? sourceURL : theirs.sourceURL }

    /// Whether the two came from one page, as far as a household is told of it; or neither from any.
    func isFromSamePage(as other: FoodItem) -> Bool {
        sourceURL.map(HouseholdLinkCleaning.cleaned) == other.sourceURL.map(HouseholdLinkCleaning.cleaned)
    }
}

/// Another member's recipe, checked as it is read. A member's app can be changed, so every number and every
/// length is bounded again here, as a recipe shared nearby is.
nonisolated enum HouseholdRecipeReceiving {
    /// The most lines one recipe is read with.
    static let maxLines = SharedRecipeLimits.maxIngredients
    /// The largest amount a line is read with.
    static let maxQuantity = 100_000.0

    /// `content` as this device shows it, or ``HouseholdRecipeBodyError/malformed`` when it is out of every bound.
    static func checked(_ content: HouseholdRecipeContent) throws(HouseholdRecipeBodyError) -> HouseholdRecipeContent {
        var out = content
        out.recipe = try checked(content.recipe)
        var blocks: [RecipeDefinition] = []
        for block in content.blocks { blocks.append(try checked(block)) }
        out.blocks = blocks
        out.foods = content.foods.compactMap(checked)
        return out
    }

    private static func checked(_ recipe: RecipeDefinition) throws(HouseholdRecipeBodyError) -> RecipeDefinition {
        guard recipe.ingredients.count <= maxLines, (recipe.steps?.count ?? 0) <= SharedRecipeLimits.maxSavedSteps,
              recipe.ingredients.allSatisfy({ $0.quantity.isFinite && $0.quantity >= 0 && $0.quantity <= maxQuantity }) else {
            throw .malformed
        }
        var out = recipe
        out.name = line(recipe.name, SharedRecipeLimits.maxNameCharacters)
        out.notes = String(recipe.notes.prefix(SharedRecipeLimits.maxSummaryCharacters))
        out.servings = min(max(recipe.servings, 1), SharedRecipeLimits.maxServings)
        out.parentRecipeID = nil
        out.makes = recipe.makes?.validated
        out.ingredients = recipe.ingredients.map { ingredient in
            var ingredient = ingredient
            ingredient.unit = line(ingredient.unit, SharedRecipeLimits.maxUnitCharacters)
            if ingredient.householdMeasure?.isValid != true { ingredient.householdMeasure = nil }
            return ingredient
        }
        out.steps = RecipeStepSanitizer.sanitized(recipe.steps)?.map(checked)
        out.webImport = recipe.webImport.map(checked)
        // Read off the row's author, never off what they wrote here: their words, for AI and for screening.
        out.markFromAHousehold()
        return out
    }

    private static func checked(_ step: RecipeStep) -> RecipeStep {
        let timer = step.durationSeconds.flatMap { $0 > 0 && $0 <= RecipeStep.maxDurationSeconds ? $0 : nil }
        return RecipeStep(id: step.id, text: String(step.text.prefix(SharedRecipeLimits.maxStepTextCharacters)),
                          durationSeconds: timer, durationUpToSeconds: step.durationUpToSeconds, method: step.method, heat: step.heat)
    }

    /// A page somebody else read: its link is theirs to have chosen, so nothing is fetched from it by itself, and
    /// no picture ever.
    private static func checked(_ page: RecipeWebImport) -> RecipeWebImport {
        RecipeWebImport(
            sourceURLString: webLink(page.sourceURLString) ?? "",
            ingredientLines: page.ingredientLines.prefix(maxLines).map {
                String($0.prefix(SharedRecipeLimits.maxIngredientLineCharacters))
            },
            macros: checked(page.macros), micronutrients: page.micronutrients.sanitizedForImport(),
            imageURLString: nil, webImageSuppressed: true, sourceIsPeerSupplied: true,
            uncountedIngredientLines: count(page.uncountedIngredientLines),
            estimatedIngredientLines: count(page.estimatedIngredientLines))
    }

    /// One food, in a recipe or by itself: `nil` for one whose serving is no amount.
    static func checked(_ food: FoodItem) -> FoodItem? {
        guard food.servingSize.isFinite, food.servingSize > 0 else { return nil }
        return FoodItem(
            id: food.id, name: line(food.name, SharedRecipeLimits.maxIngredientNameCharacters),
            brandSource: food.brandSource.map { line($0, SharedRecipeLimits.maxNameCharacters) },
            servingSize: food.servingSize, servingUnit: line(food.servingUnit, SharedRecipeLimits.maxUnitCharacters),
            macros: checked(food.macros), micronutrients: food.micronutrients.sanitizedForImport(),
            category: line(food.category, SharedRecipeLimits.maxNameCharacters), source: food.source, dataType: food.dataType,
            sourceURL: food.sourceURL.flatMap { webLink($0.absoluteString) }.flatMap { URL(string: $0) },
            servingDescription: food.servingDescription.map { line($0, SharedRecipeLimits.maxNameCharacters) },
            verificationPolicyDays: food.verificationPolicyDays, lastVerified: food.lastVerified,
            tags: tags(food.tags),
            portions: food.portions.prefix(maxPortions).compactMap(checked), barcode: FoodBarcode.normalized(food.barcode),
            preciseMacros: food.preciseMacros)
    }

    /// Somebody else's marks. Cleaned first, and told apart after that: one with an invisible character in front would pass for
    /// another and then be the private one it hid.
    private static func tags(_ tags: [String]) -> [String] {
        tags.prefix(maxTags).map { line($0, SharedRecipeLimits.maxNameCharacters) }.filter { !$0.isEmpty && !HouseholdRecipeSending.isPrivate($0) }
    }

    /// The most marks and portions one food is read with.
    static let maxTags = 32, maxPortions = 64

    private static func checked(_ portion: FoodPortion) -> FoodPortion? {
        guard portion.amount.isFinite, portion.amount > 0, portion.gramWeight.isFinite, portion.gramWeight > 0 else { return nil }
        return FoodPortion(amount: portion.amount, unit: line(portion.unit, SharedRecipeLimits.maxUnitCharacters),
                           gramWeight: portion.gramWeight,
                           description: portion.description.map { line($0, SharedRecipeLimits.maxNameCharacters) })
    }

    private static func checked(_ macros: Macros) -> Macros {
        func bounded(_ grams: Int) -> Int { min(max(grams, 0), SharedRecipeLimits.maxMacroGrams) }
        return Macros(protein: bounded(macros.protein), carbs: bounded(macros.carbs), fat: bounded(macros.fat),
                      alcohol: bounded(macros.alcohol), fiber: bounded(macros.fiber))
    }

    private static func count(_ value: Int?) -> Int? { value.map { min(max($0, 0), maxLines) } }

    /// One line of text: no control or invisible characters, no line breaks, at most `limit` characters.
    private static func line(_ text: String, _ limit: Int) -> String {
        ItemNameModeration.sanitizedName(text, maxLength: limit)
    }

    /// An ordinary web address with no more in it than goes out of this device, or `nil`.
    private static func webLink(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= SharedRecipeLimits.maxSourceURLCharacters, let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http", url.host() != nil else { return nil }
        return HouseholdLinkCleaning.cleaned(trimmed)
    }
}
