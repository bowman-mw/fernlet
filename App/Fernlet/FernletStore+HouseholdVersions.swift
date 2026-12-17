// FernletStore+HouseholdVersions.swift
// Fernlet
//
// My version of somebody else's recipe, in today's full editor (household step 2d, spec section 16): what the editor opens
// with, and what is written once the person saved it. Nothing is made before that, so backing out leaves nothing behind.
//
// A saved web recipe keeps its ingredients as the page's lines. For a version, and to say what changed in an original,
// they are read into amounts the way a shared page's own recipe data is: in code, against this device's food catalog, with
// no model, no network and no contact with the page's site.

import AIProviders
import FernletDomainModel
import FernletHousehold
import FoodCatalog
import Foundation

/// What the editor opens with for My version.
struct HouseholdVersionDraft: Identifiable {
    /// Which recipe it is a version of: one editor at a time.
    var id: HouseholdRecipeKey { original }
    /// Whose recipe it is a version of ("From Rae's Turkey chili").
    let original: HouseholdRecipeKey
    /// What that recipe is called and whose it is.
    let source: HouseholdOriginal
    /// The link the saved version gets: the original as it was when the editor opened.
    let link: HouseholdVersionLink
    /// The editor's contents, as a pasted recipe's.
    let seed: PastedRecipeSeed
    /// Whether the lines were read from a web page: "Check the amounts before you save."
    let isReadFromAPage: Bool
}

extension FernletStore {
    /// The editable draft of somebody else's recipe: its lines as editor rows, bound to foods, its steps and what it makes,
    /// no notes. `nil` when it is not there any more.
    func householdVersionDraft(of key: HouseholdRecipeKey) -> HouseholdVersionDraft? {
        guard let desk = householdRecipes, let content = desk.resolver?.recipe(key)?.content,
              let link = desk.newLink(to: key) else { return nil }
        let recipe = content.recipe
        let isPage = recipe.ingredients.isEmpty && recipe.isWebImport
        // A name Fernlet doesn't show is not handed on: the person names their version.
        let name = ItemNameModeration.containsBlockedTerm(recipe.name) ? "" : recipe.name
        var draft = PastedRecipeDraft(name: name, servings: recipe.servings, ingredients: [],
                                      steps: (recipe.steps ?? []).map(\.text), reader: .pageData)
        let rows: [PastedIngredientRow]
        if isPage {
            draft.ingredients = SharedRecipePageReader.ingredientLines(recipe.webImport?.ingredientLines ?? [])
            rows = PastedRecipeReader.rows(for: draft, catalog: foodCatalog)
        } else {
            // Their foods are saved for amounts of their own: 200 g of a food saved per 100 g is twice its numbers.
            rows = RecipeEditorInputs.inputs(for: recipe.ingredients, foodItems: content.foods, scalesTyped: true)
                .map { PastedIngredientRow(input: $0, match: .confident, original: $0.name) }
        }
        var seed = PastedRecipeSeed(draft: draft, rows: rows)
        seed.makes = recipe.makes?.validated
        seed.keepSteps(recipe.steps ?? [])
        return HouseholdVersionDraft(original: key, source: householdOriginal(link.original ?? key, fallback: recipe.name), link: link, seed: seed, isReadFromAPage: isPage)
    }

    /// The name and the person of the recipe a version comes from.
    private func householdOriginal(_ key: HouseholdRecipeKey, fallback: String) -> HouseholdOriginal {
        let board = household.recipes
        let entry = board.listing.entries.first { $0.key == key }
        let person = entry?.addedBy ?? board.listing.entries.first { $0.versionOf?.key == key }?.versionOf?.addedBy
        let name = entry?.name ?? fallback
        return HouseholdOriginal(key: key, name: name, nameIsScreened: person?.isMe != true && ItemNameModeration.containsBlockedTerm(name),
                                 addedBy: person ?? HouseholdAddedBy(member: key.author, name: nil, isMe: false, hasLeft: false),
                                 isThere: entry != nil)
    }

    /// The person saved their version: `recipe` is what the editor made (`addRecipe`, with its switch, its words marked as
    /// somebody else's). It gets the link to
    /// the original. The photo isn't copied: want your own, take one.
    func householdVersionSaved(_ recipe: RecipeDefinition, from draft: HouseholdVersionDraft) {
        householdRecipes?.versionSaved(recipe.id, link: draft.link)
    }

    /// `content` with its page's lines as amounts, when it is a web recipe whose lines are words: for comparing an original
    /// then and now, and for taking a change into a version. A line no food matched keeps its words and counts nothing.
    func readingPageLines(of content: HouseholdRecipeContent) -> HouseholdRecipeContent {
        guard content.recipe.ingredients.isEmpty, let page = content.recipe.webImport else { return content }
        let draft = PastedRecipeDraft(name: content.recipe.name, servings: content.recipe.servings,
                                      ingredients: SharedRecipePageReader.ingredientLines(page.ingredientLines),
                                      steps: (content.recipe.steps ?? []).map(\.text), reader: .pageData)
        let rows = PastedRecipeReader.rows(for: draft, catalog: foodCatalog).map(\.input)
        let bound = foodCatalog.items(ids: rows.compactMap(\.selectedFoodItemId))
        var typed: [FoodItem] = []
        var out = content
        out.recipe.ingredients = CustomIngredientUpsert.recipeIngredients(from: rows, selectionCatalog: bound, in: &typed, verifiedAt: Date())
        out.recipe.webImport = nil
        out.foods = bound + typed
        return out
    }
}
