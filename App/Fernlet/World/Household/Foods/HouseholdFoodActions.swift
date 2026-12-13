// HouseholdFoodActions.swift
// Fernlet
//
// What the products and foods screens of step 2e can do, as one value of closures the store makes and hands them
// (`household.foodActions`), like `HouseholdRecipeActions` for the recipes. Every closure is safe to call at any moment: in a
// decoy, with no household, or for a food that is not there, it does nothing and answers `nil` or no. A food is named by the
// id its entry shows (`HouseholdFoodEntry.food.id`), somebody else's by its key.

import FernletDomainModel
import FernletHousehold
import Foundation

/// Everything the products and foods screens can do with the household. Made by the store; ``inert`` does nothing.
struct HouseholdFoodActions {
    /// The share switch of one of the person's own. Off takes it out for everyone: the screen says so first.
    var setShared: @MainActor (_ food: UUID, _ isShared: Bool) -> Void
    /// Puts several of the person's own in, chosen one by one.
    var putIn: @MainActor (_ foods: [UUID]) -> Void
    /// The two switches of the put-in screen: every one of these kinds that is just the person's.
    var putInAll: @MainActor (_ kinds: Set<HouseholdFoodKind>) -> Void
    /// Edit: what the editor opens with, for one of the person's own that may be changed here; `nil` for any other.
    var editDraft: @MainActor (_ food: UUID) -> HouseholdFoodDraft?
    /// Saves the editor over the person's own food. `shares` is the switch when the person moved it, else `nil`. Answers with
    /// the food as saved, whose id may be another where only the household had it.
    var save: @MainActor (_ draft: HouseholdFoodDraft, _ shares: Bool?) -> FoodItem?
    /// The label looks different, or My version, of somebody else's: what the editor opens with. Nothing is made yet.
    var versionDraft: @MainActor (_ of: HouseholdFoodKey) -> HouseholdFoodVersionDraft?
    /// Saves the version: a new food of the person's own. `shares` is its switch; `nil` starts it shared.
    var saveVersion: @MainActor (_ version: HouseholdFoodVersionDraft, _ shares: Bool?) -> FoodItem?
    /// Deletes one of the person's own, for everyone where it is shared. The screen asks first. Whether there was one.
    var delete: @MainActor (_ food: UUID) -> Bool
    /// Removes a food of someone who no longer lives there, for everyone.
    var removeDeparted: @MainActor (HouseholdFoodKey) async -> Bool
    /// Keep mine: this state of the original is not offered again.
    var keepMine: @MainActor (_ version: UUID) -> Void
    /// Use it here too: the version takes what the original changed; what the person changed themself stays.
    var useItHereToo: @MainActor (_ version: UUID) -> Bool
    /// Share the change: one made on the person's other device.
    var shareChange: @MainActor (HouseholdFoodQuestion) -> Void
    /// Leave it as it is.
    var leaveChange: @MainActor (HouseholdFoodQuestion) async -> Void
    /// Reports the person who shared a food, for that food: they are blocked, here and in the household.
    var report: @MainActor (_ food: HouseholdFoodKey, _ reason: ReportReason) -> Void

    /// Actions that do nothing.
    static var inert: HouseholdFoodActions {
        HouseholdFoodActions(
            setShared: { _, _ in }, putIn: { _ in }, putInAll: { _ in }, editDraft: { _ in nil }, save: { _, _ in nil },
            versionDraft: { _ in nil }, saveVersion: { _, _ in nil }, delete: { _ in false }, removeDeparted: { _ in false },
            keepMine: { _ in }, useItHereToo: { _ in false }, shareChange: { _ in }, leaveChange: { _ in }, report: { _, _ in })
    }
}

extension FernletStore {
    /// The products and foods screens' actions over this store.
    func makeHouseholdFoodActions() -> HouseholdFoodActions {
        var actions = HouseholdFoodActions.inert
        actions.setShared = { [weak self] id, isShared in self?.actOnHouseholdFoods { $0.setFoodShared(id, isShared) } }
        actions.putIn = { [weak self] ids in self?.actOnHouseholdFoods { $0.householdFoods?.share(ids) } }
        actions.putInAll = { [weak self] kinds in self?.actOnHouseholdFoods { $0.putInAllFoods(of: kinds) } }
        actions.delete = { [weak self] id in self?.actOnHouseholdFoods { $0.deleteHouseholdFood(id) } ?? false }
        actions.removeDeparted = { [weak self] key in await self?.removeDepartedFood(key) ?? false }
        actions.report = { [weak self] key, reason in
            guard let self else { return }
            Task { _ = await self.household.actions.report(key.author, reason) }
        }
        wireHouseholdFoodEditing(&actions)
        wireHouseholdFoodAnswers(&actions)
        return actions
    }

    /// Does something to the household's foods, and shows it at once: a switch never jumps back under the finger.
    @discardableResult
    private func actOnHouseholdFoods<Answer>(_ act: (FernletStore) -> Answer) -> Answer {
        asOneFoodAct {
            // Also where nothing of it notes anything.
            refreshHouseholdFoodBoard()
            return act(self)
        }
    }

    private func wireHouseholdFoodEditing(_ actions: inout HouseholdFoodActions) {
        actions.editDraft = { [weak self] id in
            guard let self, self.householdFoods != nil, let entry = self.household.foods.entry(id), entry.isMine, entry.mayEdit else { return nil }
            return HouseholdFoodDraft(entry.food)
        }
        actions.save = { [weak self] draft, shares in
            guard let food = draft.food, self?.householdFoods != nil else { return nil }
            return self?.actOnHouseholdFoods { $0.saveEditedFood(food, shares: shares) }
        }
        actions.versionDraft = { [weak self] key in self?.householdFoodVersionDraft(of: key) }
        actions.saveVersion = { [weak self] version, shares in
            guard let food = version.draft.food else { return nil }
            return self?.actOnHouseholdFoods { $0.saveFoodVersion(food, link: version.link, shares: shares) }
        }
    }

    private func wireHouseholdFoodAnswers(_ actions: inout HouseholdFoodActions) {
        actions.keepMine = { [weak self] id in self?.actOnHouseholdFoods { $0.householdFoods?.keepMine(id) } }
        actions.useItHereToo = { [weak self] id in self?.actOnHouseholdFoods { $0.takeFoodOriginal(id) } ?? false }
        actions.shareChange = { [weak self] question in self?.actOnHouseholdFoods { $0.householdFoods?.shareChange(question) } }
        actions.leaveChange = { [weak self] question in
            await self?.householdFoods?.leaveChange(question)
            self?.refreshHouseholdFoodBoard()
        }
    }

    /// Puts in every food of these kinds that is just the person's, as the page lists them.
    private func putInAllFoods(of kinds: Set<HouseholdFoodKind>) {
        guard let desk = householdFoods else { return }
        let listing = household.foods.listing
        desk.share(HouseholdFoodKind.allCases.filter(kinds.contains).flatMap(listing.justMine))
    }

    /// The editable start of a version of somebody else's food; `nil` when it is not there any more, and for one's own.
    func householdFoodVersionDraft(of key: HouseholdFoodKey) -> HouseholdFoodVersionDraft? {
        guard let desk = householdFoods, key.author != desk.shelf.me, let start = desk.version(of: key) else { return nil }
        let source = household.foods.entry(key)
        var draft = HouseholdFoodDraft(start.food)
        // A name Fernlet doesn't show is not handed on: the person names their version.
        if source?.nameIsScreened == true { draft.name = "" }
        return HouseholdFoodVersionDraft(original: key, source: source, link: start.link, draft: draft)
    }

    /// Deletes one of the person's own: from their foods, and for everyone where it is shared. One that only the household has
    /// goes from there.
    private func deleteHouseholdFood(_ id: UUID) -> Bool {
        guard let desk = householdFoods else { return false }
        if foodItems.contains(where: { $0.id == id }) { return deleteFood(id) }
        guard desk.food(withID: id)?.isMine == true else { return false }
        setFoodShared(id, false)
        return true
    }

    /// Removes a food of someone who no longer lives there, for everyone.
    func removeDepartedFood(_ key: HouseholdFoodKey) async -> Bool {
        guard let shared = householdFoods?.shelf.foods[key], shared.authorHasLeft else { return false }
        let name = shared.recordName
        return await editHousehold("removeDepartedFood") { session in
            try await session.edit { try $0.removeDeparted(rowNamed: name, now: Date()) }
        }
    }
}
