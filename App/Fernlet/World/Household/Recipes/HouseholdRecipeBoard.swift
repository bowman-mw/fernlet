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
    var listing = HouseholdRecipeListing() { didSet { index = HouseholdRecipeIndex(listing) } }
    /// Every recipe of the household as this device shows it, by the id tiles, plans and lines hold; with recipes switched off
    /// here, the person's own ones that are in it.
    var shown: [UUID: HouseholdResolvedRecipe] = [:] {
        didSet {
            suppliedFoods = Dictionary(shown.values.flatMap { $0.content.foods.map { ($0.id, $0) } }, uniquingKeysWith: { first, _ in first })
        }
    }
    /// The recipe whose page has something open over it (the editor of a version, the cooking cover, a report), as it was when
    /// that opened: taken out meanwhile, its page and its foods stay until that is closed.
    var held: HouseholdHeldRecipe?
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

    /// The foods of every recipe in ``shown``, by id: the book names a line by them, worked out once.
    private(set) var suppliedFoods: [UUID: FoodItem] = [:]
    /// The listing by key, worked out once: tiles ask for every recipe while the person types a search.
    private var index = HouseholdRecipeIndex()

    /// Whether tags, the switch and other people's recipes show at all.
    var isOn: Bool { listing.isOn }

    /// The recipes nobody but the household has here: other people's, and an own one the book does not hold.
    var fromOthers: [HouseholdRecipeEntry] { listing.entries.filter { !$0.isInTheBook } }

    /// The ids whose pages stay open though the book has no such recipe: the household's, and one that went while something is
    /// open over its page, which is finished first.
    var withAPage: Set<UUID> { Set(fromOthers.map(\.recipeID) + [held?.id].compactMap { $0 }) }

    /// The foods of a recipe that is in the household, as it is shown: somebody else's brings its own, and of the person's own
    /// the book may hold an older one. Nil for every other, whose foods are in the book.
    func foods(of id: UUID) -> [FoodItem]? { resolved(id)?.content.foods }

    /// The household's recipe `id`: as it is now, or as it was when its page got something open over it.
    func resolved(_ id: UUID) -> HouseholdResolvedRecipe? { shown[id] ?? (held?.id == id ? held?.recipe : nil) }

    /// What changes when the household's photo of a recipe does, or may have arrived since; nil for one without.
    func photoVersion(_ id: UUID) -> String? {
        guard case .household(let digest)? = shown[id]?.photo else { return nil }
        return HouseholdHexText.string(digest) + "-\(refreshes)"
    }

    /// The entry of the recipe a tile or a page holds by `id`.
    func entry(_ id: UUID) -> HouseholdRecipeEntry? {
        shown[id]?.key.flatMap { index.entries[$0] }
    }

    /// Where the person's own recipe `id` stands; the standing of one that is just theirs for any other. One of theirs that
    /// only the household has ("Keep it in Maple Street only", or not answered yet) is shared.
    func standing(_ id: UUID) -> HouseholdOwnRecipeStanding {
        if let own = listing.own[id] { return own }
        var out = HouseholdOwnRecipeStanding()
        guard let entry = entry(id), entry.addedBy.isMe, !entry.isInTheBook else { return out }
        out.isShared = true
        out.needsUpdate = !entry.mayEdit
        out.versionOf = entry.versionOf
        return out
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
        key.flatMap { index.versions[$0] } ?? []
    }

    /// The group of copies `id` is in, with who added it there.
    func copy(_ id: UUID) -> (group: Int, addedBy: String?)? {
        index.copies[id].map { ($0.group, $0.addedBy) }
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

/// The listing's recipes and copies, by what the screens look them up with.
nonisolated struct HouseholdRecipeIndex: Equatable, Sendable {
    /// Where a copy kept from a household is.
    struct Copy: Equatable, Sendable {
        /// Its group, newest household first.
        let group: Int
        /// Who added the recipe there.
        let addedBy: String?
    }

    /// Every recipe of the household.
    private(set) var entries: [HouseholdRecipeKey: HouseholdRecipeEntry] = [:]
    /// The versions shared of a recipe, by name.
    private(set) var versions: [HouseholdRecipeKey: [HouseholdRecipeEntry]] = [:]
    /// The copies, by their ids in the book.
    private(set) var copies: [UUID: Copy] = [:]

    /// Of no listing.
    init() {}

    /// Works it out from `listing`.
    init(_ listing: HouseholdRecipeListing) {
        // R2: bounded by the rows one phone holds, and by the copies kept.
        for entry in listing.entries {
            entries[entry.key] = entry
            if let original = entry.versionOf?.key { versions[original, default: []].append(entry) }
        }
        for (group, kept) in listing.copyGroups.enumerated() {
            for copy in kept.copies where copies[copy.id] == nil { copies[copy.id] = Copy(group: group, addedBy: copy.addedBy) }
        }
    }
}

/// A recipe of the household that stays on this device's screen while something is open over its page.
nonisolated struct HouseholdHeldRecipe: Equatable, Sendable {
    /// The id its page holds.
    let id: UUID
    /// The recipe as it was.
    let recipe: HouseholdResolvedRecipe
}

nonisolated extension HouseholdResolvedRecipe {
    /// The same under another name: in place of one Fernlet doesn't show, wherever the recipe goes from here.
    func named(_ name: String) -> HouseholdResolvedRecipe {
        var content = content
        content.recipe.name = name
        return HouseholdResolvedRecipe(place: place, content: content, key: key, addedBy: addedBy, mayEdit: mayEdit,
                                       isPeerSupplied: isPeerSupplied, photo: photo)
    }
}

/// The editor's switch Share with Maple Street. It shows where the recipe stands NOW until the person moves it, and only a
/// switch they moved does anything at the save: the household may still have been being read when the editor opened, or their
/// other device may have shared the recipe, or taken it out, while it was open.
nonisolated struct HouseholdEditorSwitch: Equatable, Sendable {
    /// Where the person put it; nil until they touch it.
    var moved: Bool?

    /// What it shows, for the recipe being edited, or for a new one.
    func isOn(for recipe: UUID?, on board: HouseholdRecipeBoard) -> Bool {
        moved ?? recipe.map { board.standing($0).isShared } ?? board.listing.newRecipesStartShared
    }

    /// What a save has to do with it: share the recipe, take it out, or nothing.
    func change(of recipe: UUID, on board: HouseholdRecipeBoard) -> Bool? {
        guard board.isOn, let moved, board.standing(recipe).isShared != moved else { return nil }
        return moved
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
        // The names, the wait and the looks on both come from the same model.
        refreshHouseholdFoodBoard()
        refreshHouseholdGroceryBoard()
        household.mayKnowOfAnother()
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
            var shown: [UUID: HouseholdResolvedRecipe] = [:]
            for entry in board.listing.entries where !entry.isInTheBook {
                let recipe = resolver.recipe(entry.recipeID)
                shown[entry.recipeID] = entry.nameIsScreened ? recipe?.named(HouseholdRecipeBoard.name(entry)) : recipe
            }
            for id in resolver.ownInTheHousehold { shown[id] = resolver.recipe(id) }
            board.shown = shown
        }
        board.held = household.recipes.held
        for person in model.people {
            board.looks[person.member] = person.isMe ? settings.companionAppearance : person.look
        }
        household.showRecipes(board)
    }

    /// The recipe a page, a plan or a tile holds by `id`, as it is now: the person's own (as they last left it on any of
    /// their devices, with recipes switched off here too), or the household's. Without a household, today's two lists.
    func recipeOnScreen(_ id: UUID, isSaved: Bool) -> RecipeDefinition? {
        let board = household.recipes
        guard board.isOn else {
            let held = (isSaved ? savedRecipes : recipes).first { $0.id == id }
            return held != nil && board.shown[id] != nil ? household.recipeActions.recipe(id)?.recipe ?? held : held
        }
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

    /// The foods of a recipe's lines: for one that is in the household as it is shown (``HouseholdRecipeBoard/foods(of:)``),
    /// never what an id may mean elsewhere; the catalog's and the person's own for every other, and for a line it has not got.
    func foods(of recipe: RecipeDefinition) -> [FoodItem] {
        guard let held = household.recipes.foods(of: recipe.id) else { return foodCatalog.items(forRecipe: recipe) }
        let missing = Set(recipe.ingredients.map(\.foodItemId)).subtracting(held.map(\.id))
        return missing.isEmpty ? held : held + foodCatalog.items(ids: Array(missing))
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
        plannedElsewhere(in: loadDay(for: dateKey).plannedMealEntries)
    }

    /// The same of a day's plan already read.
    func plannedElsewhere(in entries: [PlannedMealEntry]) -> [PlannedDinner] {
        entries.isEmpty ? [] : plannedDinners(entries).filter { !$0.isOnThisDevice }
    }
}
