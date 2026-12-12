// HouseholdRecipeActions.swift
// Fernlet
//
// What the recipe screens of step 2d can do with the household, as one value of closures the store makes and hands them
// (`household.recipeActions`), like `HouseholdActions` for the household page. Every closure is safe to call at any
// moment: in a decoy, with no household, or for a recipe that is not there, it does nothing and answers `nil` or no.

import FernletDomainModel
import FernletHousehold
import Foundation

/// Everything the recipe screens can do with the household. Made by the store; ``inert`` does nothing.
struct HouseholdRecipeActions {
    /// What the screens read: whose each recipe is, where one's own stand, what to ask, what can be put in.
    var listing: @MainActor () -> HouseholdRecipeListing
    /// A recipe to show, by the id a tile, a plan or a cooking run holds.
    var recipe: @MainActor (UUID) -> HouseholdResolvedRecipe?
    /// The household's photo kept under a digest.
    var photo: @MainActor (Data) async -> Data?
    /// The share switch of one own recipe. Off removes it for everyone: the screen says so first.
    var setShared: @MainActor (_ recipe: UUID, _ isShared: Bool) -> Void
    /// The put-in screen's "Put in": the recipes ticked.
    var putIn: @MainActor (_ recipes: [UUID]) -> Void
    /// My version of somebody else's recipe: what the full editor opens with, its lines as amounts. Nothing is made yet.
    var versionDraft: @MainActor (_ of: HouseholdRecipeKey) -> HouseholdVersionDraft?
    /// The person saved their version in the editor: gives it its link to the original.
    var versionSaved: @MainActor (RecipeDefinition, HouseholdVersionDraft) -> Void
    /// The "added" line of a recipe that came in was read.
    var arrivalWasRead: @MainActor (_ recipe: UUID) -> Void
    /// Its "Keep it just mine".
    var keepJustMine: @MainActor (_ recipe: UUID) -> Void
    /// The line "15 recipes from Maple Street are in your book" was closed.
    var copiesWereRead: @MainActor () -> Void
    /// Reports the person who shared a recipe, for that recipe: they are blocked, here and in the household.
    var report: @MainActor (_ recipe: HouseholdRecipeKey, _ reason: ReportReason) -> Void
    /// Keep mine: this state of the original is not offered again.
    var keepMine: @MainActor (_ version: UUID) -> Void
    /// Use it here too: the version takes what the original changed; what the person changed themself stays, with the notes
    /// and the photo.
    var useItHereToo: @MainActor (_ version: UUID) -> Bool
    /// Edit an own recipe the book does not hold, or "Put it back in my book": writes it there and answers with the id
    /// it has in the book.
    var putBack: @MainActor (_ item: HouseholdItemID) async -> UUID?
    /// "Share it": a change made on the person's other device.
    var shareChange: @MainActor (HouseholdRecipeQuestion) -> Void
    /// "Keep it in my book only".
    var leaveChange: @MainActor (HouseholdRecipeQuestion) async -> Void
    /// "Keep sharing" a recipe the book no longer holds.
    var keepSharing: @MainActor (HouseholdRecipeQuestion) async -> Void
    /// "Remove for everyone", of a recipe the book no longer holds.
    var removeForEveryone: @MainActor (HouseholdRecipeQuestion) -> Void
    /// Remove a recipe of someone who no longer lives there, for everyone.
    var removeDeparted: @MainActor (HouseholdRecipeKey) async -> Bool
    /// "Copy their recipes to my book" for the one person left; answers with how many were copied.
    var copyOthers: @MainActor () async -> Int

    /// Actions that do nothing.
    static var inert: HouseholdRecipeActions {
        HouseholdRecipeActions(
            listing: { HouseholdRecipeListing() }, recipe: { _ in nil }, photo: { _ in nil }, setShared: { _, _ in }, putIn: { _ in },
            versionDraft: { _ in nil }, versionSaved: { _, _ in }, arrivalWasRead: { _ in }, keepJustMine: { _ in }, copiesWereRead: {}, report: { _, _ in },
            keepMine: { _ in }, useItHereToo: { _ in false }, putBack: { _ in nil }, shareChange: { _ in },
            leaveChange: { _ in }, keepSharing: { _ in }, removeForEveryone: { _ in }, removeDeparted: { _ in false },
            copyOthers: { 0 })
    }
}

extension FernletStore {
    /// The recipe screens' actions over this store.
    func makeHouseholdRecipeActions() -> HouseholdRecipeActions {
        var actions = HouseholdRecipeActions.inert
        actions.listing = { [weak self] in self?.householdRecipeListing() ?? HouseholdRecipeListing() }
        actions.recipe = { [weak self] id in self?.recipeShown(id) }
        actions.photo = { [weak self] digest in
            guard let self, self.householdRecipes != nil else { return nil }
            return await self.householdRuntime?.session.photo(digest: digest)
        }
        actions.setShared = { [weak self] id, isShared in
            self?.actOnHouseholdRecipes { if isShared { $0.householdRecipes?.share([id]) } else { $0.stopSharingRecipe(id) } }
        }
        actions.putIn = { [weak self] ids in self?.actOnHouseholdRecipes { $0.householdRecipes?.share(ids) } }
        actions.removeDeparted = { [weak self] key in await self?.removeDepartedRecipe(key) ?? false }
        actions.copyOthers = { [weak self] in await self?.copyOthersHouseholdRecipes() ?? 0 }
        actions.copiesWereRead = { [weak self] in self?.actOnHouseholdRecipes { _ in HouseholdCopyGroups.standard?.markRead() } }
        actions.report = { [weak self] key, reason in
            guard let self else { return }
            Task { _ = await self.household.actions.report(key.author, reason) }
        }
        wireHouseholdVersionActions(&actions)
        wireHouseholdAnswerActions(&actions)
        return actions
    }

    /// Does something to the household's recipes, and shows it at once: a switch never jumps back under the finger.
    @discardableResult
    private func actOnHouseholdRecipes<Answer>(_ act: (FernletStore) -> Answer) -> Answer {
        defer { refreshHouseholdRecipeBoard() }
        return act(self)
    }

    private func wireHouseholdVersionActions(_ actions: inout HouseholdRecipeActions) {
        actions.versionDraft = { [weak self] key in self?.householdVersionDraft(of: key) }
        actions.versionSaved = { [weak self] recipe, draft in self?.actOnHouseholdRecipes { $0.householdVersionSaved(recipe, from: draft) } }
        actions.arrivalWasRead = { [weak self] id in self?.actOnHouseholdRecipes { $0.householdRecipes?.arrivalWasRead(id) } }
        actions.keepJustMine = { [weak self] id in
            self?.actOnHouseholdRecipes { store in
                store.stopSharingRecipe(id)
                store.householdRecipes?.arrivalWasRead(id)
            }
        }
        actions.keepMine = { [weak self] id in self?.actOnHouseholdRecipes { $0.householdRecipes?.keepMine(id) } }
        actions.useItHereToo = { [weak self] id in self?.actOnHouseholdRecipes { $0.takeHouseholdOriginal(id) } ?? false }
        actions.putBack = { [weak self] item in
            defer { self?.refreshHouseholdRecipeBoard() }
            return await self?.putHouseholdRecipeBack(item)
        }
    }

    private func wireHouseholdAnswerActions(_ actions: inout HouseholdRecipeActions) {
        actions.shareChange = { [weak self] question in self?.actOnHouseholdRecipes { $0.householdRecipes?.shareChange(question) } }
        actions.leaveChange = { [weak self] question in
            await self?.householdRecipes?.leaveChange(question)
            self?.refreshHouseholdRecipeBoard()
        }
        actions.keepSharing = { [weak self] question in
            await self?.householdRecipes?.keepSharing(question)
            self?.refreshHouseholdRecipeBoard()
        }
        actions.removeForEveryone = { [weak self] question in self?.actOnHouseholdRecipes { $0.householdRecipes?.removeForEveryone(question) } }
    }

    /// Use it here too: what the original changed, brought into the version as the person's own new edit.
    func takeHouseholdOriginal(_ id: UUID) -> Bool {
        takeHouseholdWords()
        guard let desk = householdRecipes, let copy = desk.originalForVersion(id) else { return false }
        writeOwnRecipe(HouseholdRecipeContent(recipe: copy.recipe, foods: copy.foods, blocks: copy.children))
        desk.tookOriginal(id)
        return true
    }

    /// Puts an own shared recipe the book does not hold back in it, and answers with the id it has there.
    func putHouseholdRecipeBack(_ item: HouseholdItemID) async -> UUID? {
        guard let desk = householdRecipes, let copy = desk.recipeToPutBack(item) else { return nil }
        writeHouseholdCopy(copy)
        await desk.wasPutBack(item, as: copy.recipe.id)
        return copy.recipe.id
    }

    /// Removes a recipe of someone who no longer lives there, for everyone.
    func removeDepartedRecipe(_ key: HouseholdRecipeKey) async -> Bool {
        guard let shared = householdRecipes?.shelf.recipes[key], shared.authorHasLeft else { return false }
        let name = shared.recordName
        return await editHousehold("removeDepartedRecipe") { session in
            try await session.edit { try $0.removeDeparted(rowNamed: name, now: Date()) }
        }
    }
}
