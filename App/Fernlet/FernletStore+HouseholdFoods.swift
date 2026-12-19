// FernletStore+HouseholdFoods.swift
// Fernlet
//
// The person's products and foods and the household (household step 2e; household plan section 18 and the owner's picks of
// 2026-12-12), the sibling of `FernletStore+HouseholdRecipes.swift`.
//
// THREE DOORS, and nothing else:
//   - ``noteFoodAct(_:)`` is called after a save of the person's: only an act publishes. Each writer of the foods is named
//     as an act or as background work in `HouseholdActsOnlyWallTests`. A new food goes through ``notingNewFood(_:_:)``,
//     which its saver tells whether it starts shared: a scan, a web product and a food added by hand do; an ingredient
//     typed into a recipe or a meal, and what an import brought, do not.
//   - ``takeHouseholdFoods()`` is the first part of every save (`takeHouseholdWords()`): the household's newer copy of an
//     own food goes into the foods then, as something brought and not as an edit, and never at a refresh.
//   - ``publishHouseholdFoods()`` hands the food catalog what a scan and a typed search may find.
//
// Somebody else's products are never among `foodItems`: one that is logged leaves its numbers in the meal and nothing in the
// foods, and one used in a recipe leaves a marked copy there (`adoptingHouseholdFoods(_:)`). With no household open here, in
// a decoy and while everything is deleted, all of it does nothing. Households are switched on
// since 2026-12-17 (`HouseholdBuild.isSwitchedOn`).

import CloudKitSync
import DiaryStore
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FernletPersistence
import FoodCatalog
import Foundation
import StoreCore

/// Something the person did to their products and foods on this device.
enum HouseholdFoodAct: Equatable {
    /// A food saved here for the first time: scanned, read from a web page, added by hand, or a version of somebody's. It
    /// starts in the household when `shares` says so (the switch under its name); with `nil`, where products and foods are
    /// on here. `link` is a version's.
    case added(UUID, shares: Bool? = nil, link: HouseholdFoodLink? = nil)
    /// Foods saved again with something else in them: edited, their label scanned again, or looked up again.
    case corrected(Set<UUID>)
    /// A food deleted here.
    case deleted(UUID)
}

/// How a food that is saved for the first time starts in a household. Without one it changes nothing.
enum HouseholdFoodStart: Equatable {
    /// Just the person's: an ingredient typed into a recipe or a meal goes along with that.
    case justMine
    /// Shared, whatever the household's setting says: scanned, read from a web page, or added by hand as a food of its own.
    /// The value is the switch under its name, `nil` where none was shown.
    case shared(_ isOn: Bool? = nil)
}

extension FernletStore {
    // MARK: - Acts

    /// The household's products and foods at work here; `nil` with none open, in a decoy, and while everything is deleted.
    var householdFoods: HouseholdFoodDesk? {
        duressSessionActive || deleteAllInProgress ? nil : householdRuntime?.foods
    }

    /// Writes down something the person did to their foods, for the household. Called after a save, by save paths only.
    func noteFoodAct(_ act: HouseholdFoodAct) {
        guard let desk = householdFoods else { return }
        switch act {
        case .added(let id, let shares, let link): desk.foodCreated(id, shares: shares, link: link)
        case .corrected(let ids):
            // R2: bounded by the foods one save corrects.
            for id in ids { desk.foodSaved(id) }
        case .deleted(let id): desk.foodDeleted(id)
        }
        refreshHouseholdFoodBoard()
    }

    /// Runs the save of one food and, where it is new among the person's products and foods, starts it as `start` says. New
    /// is one that was not there, and one that had no barcode before this scan.
    /// Saved again it stays where it is, unless the person moved the switch to on.
    @discardableResult
    func notingNewFood(_ start: HouseholdFoodStart, _ save: () -> FoodItem?) -> FoodItem? {
        guard let desk = householdFoods, case .shared(let isOn) = start else { return save() }
        return asOneFoodAct {
            let before = Dictionary(foodItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            guard let saved = save() else { return nil }
            let isNew = before[saved.id].map { $0.barcode == nil && saved.barcode != nil } ?? true
            if isNew || isOn == true, !desk.isShared(saved.id) { noteFoodAct(.added(saved.id, shares: isOn)) }
            return saved
        }
    }

    /// Puts the household's newer copy of each own food into the foods, as the first part of ANY save of the person's
    /// (`takeHouseholdWords()`): a save of one field would otherwise bring an old number back for everyone. Nobody typed
    /// these here, so the person's own sync takes them for no edit.
    func takeHouseholdFoods() {
        let foods = householdFoods?.foodsBeforeAnySave() ?? []
        guard !foods.isEmpty else { return }
        (diary.repository as? CoreDataFernletRepository)?.itemsAreBrought(recipes: [], foods: foods)
        diary.storeFoods(foods)
        syncRecipeFoods()
    }

    /// The foods a recipe save must not rewrite when a row is typed under their name: those the person's shared recipes use,
    /// and those that are shared themselves.
    func householdFoodsKeptApart(editing recipe: UUID?) -> HouseholdSharedFoods {
        let used = householdRecipes?.resolver?.foodsInSharedRecipes(except: recipe) ?? .none
        let shared = householdFoods?.sharedFoodIDs ?? []
        return shared.isEmpty ? used : HouseholdSharedFoods(keptApart: used.keptApart.union(shared), all: used.all)
    }

    /// The person's own foods changed, whoever changed them: what a scan and a search find beside them, and what the page
    /// lists, are worked out again. Writes nothing.
    func ownFoodsChanged() {
        guard householdFoods != nil else {
            // No household here: a copy of one's recipe may have come with the person's own sync.
            if foodItems.contains(where: \.isCopyOfAHouseholdRecipe) { publishHouseholdFoods() }
            return
        }
        publishHouseholdFoods()
        refreshHouseholdFoodBoard()
    }

    // MARK: - Saves of the page

    /// Saves one of the person's foods as the editor left it, under its own id, and shares it or takes it out where the
    /// switch was moved. One that only the household has is put back first. Their recipes that use it change with it; meals
    /// already logged do not. `nil` for one that is not theirs.
    func saveEditedFood(_ edited: FoodItem, shares: Bool? = nil) -> FoodItem? {
        guard !edited.isRecipeFood, !edited.source.isBundledReference else { return nil }
        takeHouseholdWords()
        var food = edited
        if !foodItems.contains(where: { $0.id == edited.id }) {
            guard let id = putHouseholdFoodBack(edited.id) else { return nil }
            food.id = id
        }
        food.lastVerified = Date()
        notingCorrectedFoods { diary.storeFoods([food]) }
        syncRecipeFoods()
        if let shares, let desk = householdFoods, desk.isShared(food.id) != shares { setFoodShared(food.id, shares) }
        return food
    }

    /// Saves the person's own version of somebody else's food: a new food of theirs, linked to the first one. The other's
    /// stays as it is.
    func saveFoodVersion(_ version: FoodItem, link: HouseholdFoodLink, shares: Bool? = nil) -> FoodItem? {
        guard householdFoods != nil, !foodItems.contains(where: { $0.id == version.id }) else { return nil }
        takeHouseholdWords()
        var food = version.withoutHouseholdCopyMark()
        food.lastVerified = Date()
        diary.storeFoods([food])
        noteFoodAct(.added(food.id, shares: shares, link: link))
        return food
    }

    /// The share switch of one of the person's foods. Off takes it out for everyone: the screen says so first.
    func setFoodShared(_ id: UUID, _ isShared: Bool) {
        if isShared {
            householdFoods?.share([id])
        } else {
            takeHouseholdWords()
            householdFoods?.stopSharing(id)
        }
    }

    /// Puts an own shared food that this device's foods do not hold back among them, and answers with the id it has there:
    /// its own, or another where that one was deleted.
    func putHouseholdFoodBack(_ id: UUID) -> UUID? {
        guard let desk = householdFoods, let key = desk.food(withID: id)?.key, let food = desk.foodToPutBack(key) else { return nil }
        diary.storeFoods([food])
        desk.wasPutBack(key, as: food.id)
        return food.id
    }

    /// Use it here too: what the original changed, brought into the version as the person's own new edit.
    func takeFoodOriginal(_ id: UUID) -> Bool {
        takeHouseholdWords()
        guard let desk = householdFoods, let food = desk.originalForVersion(id) else { return false }
        notingCorrectedFoods { diary.storeFoods([food]) }
        syncRecipeFoods()
        desk.tookOriginal(id)
        return true
    }

    // MARK: - Deleting

    /// Deletes a food of the person's own. One that is in the household goes for everyone: the screen says so first. Recipes
    /// that use it keep its numbers: their lines point at a copy that counts as nothing the person saved. A deletion mark
    /// keeps it deleted on the person's other devices, as a recipe's does. Returns whether there was one to delete.
    @discardableResult
    func deleteFood(_ id: UUID) -> Bool {
        takeHouseholdWords()
        guard let food = foodItems.first(where: { $0.id == id }), !food.isRecipeFood else { return false }
        let users = allRecipesForNesting.filter { $0.uses(food: id) }
        if !users.isEmpty {
            let copy = food.householdCopy()
            diary.storeFoods([copy])
            pointLines(of: users, from: [id: copy.id])
        }
        diary.deleteFood(id)
        syncRecipeFoods()
        // R2: bounded by the person's own recipes.
        for recipe in users { noteBookAct(.saved(recipe.id)) }
        noteFoodAct(.deleted(id))
        return true
    }

    /// Points the lines of these recipes of the book, and of the saved ones, at other foods. Their dates stay: nobody edited
    /// them, and a later date would put this device's copy over an edit made on another one.
    private func pointLines(of recipes: [RecipeDefinition], from ids: [UUID: UUID]) {
        let moved = recipes.map { $0.pointingLines(from: ids) }, saved = Set(savedRecipeService.savedRecipes.map(\.id))
        diary.rewriteRecipes(moved.filter { !saved.contains($0.id) })
        // R2: bounded by the saved recipes.
        for recipe in moved where saved.contains(recipe.id) { savedRecipeService.update(recipe) }
    }

    /// After a sync: a recipe line that came pointing at a food the person deleted (a recipe changed on another device before
    /// it heard of the deletion) points at the copy that was kept for recipes, where there is one. No act.
    func followDeletedFoods() {
        let copies = foodItems.filter(\.isHouseholdCopy).sorted { $0.id.uuidString < $1.id.uuidString }
        guard !copies.isEmpty, let deleted = diary.repository.deletedRecipeAndFoodIDs, !deleted.isEmpty else { return }
        let held = Set(foodItems.map(\.id))
        let kept = Dictionary(copies.compactMap { copy in copy.householdCopyOriginal.map { ($0, copy.id) } }, uniquingKeysWith: { first, _ in first })
            .filter { deleted.contains($0.key) && !held.contains($0.key) }
        let users = allRecipesForNesting.filter { recipe in kept.keys.contains { recipe.uses(food: $0) } }
        guard !users.isEmpty else { return }
        pointLines(of: users, from: kept)
        syncRecipeFoods()
    }
}

private extension RecipeDefinition {
    /// Whether one of its lines is this food.
    func uses(food id: UUID) -> Bool { ingredients.contains { $0.foodItemId == id } }

    /// The same recipe with the lines of some foods pointing at others.
    func pointingLines(from ids: [UUID: UUID]) -> RecipeDefinition {
        var out = self
        // R2: bounded by the lines of one recipe.
        for index in out.ingredients.indices {
            out.ingredients[index].foodItemId = ids[out.ingredients[index].foodItemId] ?? out.ingredients[index].foodItemId
        }
        return out
    }
}
