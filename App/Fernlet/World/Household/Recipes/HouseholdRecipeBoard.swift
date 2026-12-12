// HouseholdRecipeBoard.swift
// Fernlet
//
// What the recipe book, the recipe page, the editor and the Food panel read of a household (step 2d, spec section 16), as
// one plain value kept in `HouseholdState`: the listing, the recipes others shared, and the words a sentence needs (the
// household's name, "iPhone"). Made again after every refresh and every act, never while a view draws. EMPTY with no
// household, in a decoy and with recipes switched off here: every screen then draws exactly today's book.

import FernletDomainModel
import FernletHousehold
import FoodCatalog
import Foundation
import SwiftUI

/// The household's recipes as the screens read them.
nonisolated struct HouseholdRecipeBoard: Equatable, Sendable {
    /// Whose each recipe is, where one's own stand, what to ask, and the copies kept from a household.
    var listing = HouseholdRecipeListing()
    /// Every recipe of the household as this device shows it, by the id tiles, plans and lines hold.
    var shown: [UUID: HouseholdResolvedRecipe] = [:]
    /// The household's name as a sentence says it.
    var household = ""
    /// This device's word in a sentence ("iPhone").
    var device = ""
    /// Whether the household is paused on this device: what is here stays to read and cook.
    var isPaused = false
    /// The companions this device knows, the person's own among them.
    var looks: [HouseholdMemberID: CompanionAppearance] = [:]
    /// How many refreshes there were: a photo that had not arrived is looked for again.
    var refreshes = 0

    /// Whether tags, the switch and other people's recipes show at all.
    var isOn: Bool { listing.isOn }

    /// The recipes nobody but the household has here: other people's, and an own one the book does not hold.
    var fromOthers: [HouseholdRecipeEntry] { listing.entries.filter { !$0.isInTheBook } }

    /// The foods somebody else's recipe brings with it; nil for the person's own, whose foods are in their book.
    func ownFoods(of id: UUID) -> [FoodItem]? {
        shown[id].flatMap { $0.place == .household ? $0.content.foods : nil }
    }

    /// What changes when the household's photo of a recipe does, or may have arrived since; nil for one without.
    func photoVersion(_ id: UUID) -> String? {
        guard case .household(let digest)? = shown[id]?.photo else { return nil }
        return HouseholdHexText.string(digest) + "-\(refreshes)"
    }

    /// The entry of the recipe a tile or a page holds by `id`.
    func entry(_ id: UUID) -> HouseholdRecipeEntry? {
        guard let key = shown[id]?.key else { return nil }
        return listing.entries.first { $0.key == key }
    }

    /// Where the person's own recipe `id` stands; the standing of one that is just theirs for any other.
    func standing(_ id: UUID) -> HouseholdOwnRecipeStanding {
        listing.own[id] ?? HouseholdOwnRecipeStanding()
    }

    /// Whose tag the recipe `id` carries: everyone's for what is shared, `nil` for one that is just the person's.
    func tag(_ id: UUID) -> HouseholdAddedBy? {
        guard isOn else { return nil }
        if let own = listing.own[id] {
            return own.isShared ? listing.me : nil
        }
        return entry(id)?.addedBy
    }

    /// The versions people shared of the recipe `key`, by name.
    func versions(of key: HouseholdRecipeKey?) -> [HouseholdRecipeEntry] {
        guard let key else { return [] }
        return listing.entries.filter { $0.versionOf?.key == key }
    }

    /// The group of copies `id` is in, with who added it there.
    func copy(_ id: UUID) -> (group: Int, addedBy: String?)? {
        for (index, group) in listing.copyGroups.enumerated() {
            if let copy = group.copies.first(where: { $0.id == id }) { return (index, copy.addedBy) }
        }
        return nil
    }

    /// A person's name as a tag or a sentence says it: as they wrote it, or "Someone" until it has arrived.
    static func name(_ person: HouseholdAddedBy) -> String {
        person.name ?? AddressedCopy.plain(HouseholdPageCopy.someone)
    }

    /// The name of a recipe as this device shows it: one of somebody else's that holds a word Fernlet doesn't show is
    /// hidden.
    static func name(_ entry: HouseholdRecipeEntry) -> String {
        entry.nameIsScreened ? AddressedCopy.plain(HouseholdRecipeCopy.hiddenName) : entry.name
    }
}

nonisolated extension HouseholdRecipeListing {
    /// The person's own recipes that are in the household, by name: Put in more lists them under the others.
    var sharedOnes: [HouseholdPutInCandidate] {
        entries.filter { $0.addedBy.isMe && $0.isInTheBook }
            .map { HouseholdPutInCandidate(id: $0.recipeID, name: $0.name, isSavedWebRecipe: false) }
    }
}

extension FernletStore {
    /// Works the recipes' board out again, from what the household, the book and the copies say now. Nothing in a decoy,
    /// and not over a test scene. `afterARefresh` looks for photos that had not arrived.
    func refreshHouseholdRecipeBoard(afterARefresh: Bool = false) {
        guard !household.isStaged else { return }
        guard !duressSessionActive else {
            household.showRecipes(HouseholdRecipeBoard())
            return
        }
        let model = household.model
        var board = HouseholdRecipeBoard()
        board.listing = householdRecipeListing()
        board.refreshes = household.recipes.refreshes + (afterARefresh ? 1 : 0)
        board.household = model.householdWord
        board.device = model.thisWord
        board.isPaused = model.recipeWait == .paused
        if let resolver = householdRecipes?.resolver {
            // R2: bounded by the rows one phone holds, and by the person's own recipes that are shared.
            for entry in board.listing.entries where !entry.isInTheBook { board.shown[entry.recipeID] = resolver.recipe(entry.recipeID) }
            for (id, standing) in board.listing.own where standing.isShared { board.shown[id] = resolver.recipe(id) }
        }
        for person in model.people {
            board.looks[person.member] = person.isMe ? settings.companionAppearance : person.look
        }
        household.showRecipes(board)
    }

    /// The recipe a page, a plan or a tile holds by `id`, as it is now: the person's own (as they last left it on any of
    /// their devices), or the household's. Without a household, today's two lists.
    func recipeOnScreen(_ id: UUID, isSaved: Bool) -> RecipeDefinition? {
        let board = household.recipes
        guard board.isOn else { return (isSaved ? savedRecipes : recipes).first { $0.id == id } }
        guard let recipe = household.recipeActions.recipe(id)?.recipe else { return nil }
        guard let entry = board.entry(id), entry.nameIsScreened else { return recipe }
        var hidden = recipe
        hidden.name = HouseholdRecipeBoard.name(entry)
        return hidden
    }

    /// Whether a recipe is logged as a saved web one: from the saved half of the book, or the household's own kind of it.
    func isSavedKind(_ recipe: RecipeDefinition) -> Bool {
        if recipes.contains(where: { $0.id == recipe.id }) { return false }
        return recipe.isWebImport || savedRecipes.contains { $0.id == recipe.id }
    }

    /// The foods of a recipe's lines: what somebody else's brought with it, never what an id may mean elsewhere; the
    /// catalog's and the person's own for every other.
    func foods(of recipe: RecipeDefinition) -> [FoodItem] {
        household.recipes.ownFoods(of: recipe.id) ?? foodCatalog.items(forRecipe: recipe)
    }

    /// Whether another shared recipe of the person's uses this one as an ingredient: it keeps a copy once this one is out.
    func sharedRecipeUses(_ id: UUID) -> Bool {
        let board = household.recipes
        guard board.isOn, board.standing(id).isShared else { return false }
        return recipesUsing(id).contains { board.standing($0).isShared }
    }

    private func recipesUsing(_ id: UUID) -> [UUID] {
        allRecipesForNesting.filter { $0.ingredients.contains { $0.foodItemId == id } }.map(\.id)
    }

    /// The question before deleting a recipe somebody else sees too; nil for every other, and in a decoy, where today's is asked.
    func householdDeletion(of recipe: RecipeDefinition, perform: @escaping () -> Void) -> DestructiveConfirmation? {
        guard let asked = household.recipes.deletion(recipe.id, isUsedByAnother: sharedRecipeUses(recipe.id)) else { return nil }
        return DestructiveConfirmation(title: "Delete \u{201C}\(recipe.name)\u{201D}?", verbatimMessage: asked.message,
                                       confirmLabel: "\(AddressedCopy.plain(asked.button))", auditEvent: "recipe.household.deleteConfirmed",
                                       perform: { perform() })
    }

    /// Every recipe a planner or a shopping list may pick: the person's own, then what the household shared, by name.
    var recipesToPlan: [RecipeDefinition] {
        let board = household.recipes
        let others = board.fromOthers.compactMap { recipeOnScreen($0.recipeID, isSaved: false) }
        return (recipes + savedRecipes + others)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// The planned dinners of a day that this device has no recipe for, for their plain rows. One with no name only where this
    /// person is or was in a household (`PlannedDinners.knowsAHousehold`).
    func plannedElsewhere(on dateKey: String) -> [PlannedDinner] {
        plannedDinners(on: dateKey).filter { !$0.isOnThisDevice }
    }
}
