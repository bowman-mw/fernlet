// FernletStore+HouseholdRecipes.swift
// Fernlet
//
// The person's recipes and the household (household step 2d; household plan section 18, "What goes up, and when").
//
// THREE DOORS, and nothing else:
//   - ``noteBookAct(_:)`` is called by every save path of the person's, after the save: only an act publishes. Each
//     writer of the book is named as an act or as background work in `HouseholdActsOnlyWallTests`.
//   - ``takeHouseholdWords(_:)`` is called by a save path before it saves: the book takes the household's copy of an
//     own recipe then, and never at a refresh.
//   - the writers at the end put copies from the household into the book, when the person said so or once they are
//     out of the household on every device.
//
// A household's recipes are never among `recipes`, `savedRecipes`, `foodItems` or `allRecipesForNesting`: screens read
// them through ``recipeShown(_:)``. With no household open here, and in a decoy, all of it does nothing. Nothing here
// is reachable before step 2e (`HouseholdBuild.isSwitchedOn`).

import CloudKitSync
import DiaryStore
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FernletPersistence
import FernletScoring
import Foundation
import StoreCore

/// Something the person did to their recipes or foods on this device.
enum HouseholdBookAct: Equatable {
    /// Recipes made here: typed, pasted, imported, forked, or kept from a meal. They start in the household when
    /// `shares` says so (the editor's switch), else as the household's setting says.
    case created([UUID], shares: Bool? = nil)
    /// A recipe saved in an editor, its Makes set, or its page read again.
    case saved(UUID)
    /// A recipe deleted here, and the recipes of the book its deletion rewrote.
    case deleted(UUID, rewritten: [UUID])
    /// A recipe's photo picked, replaced or deleted. Never a picture fetched from its page.
    case photo(UUID)
    /// Foods corrected: typed again under their name, scanned, or looked up again.
    case foodsCorrected(Set<UUID>)
}

extension FernletStore {
    // MARK: - Acts

    /// The household's recipes at work here; `nil` with none open, in a decoy, and while everything is deleted.
    var householdRecipes: HouseholdRecipeDesk? {
        duressSessionActive || deleteAllInProgress ? nil : householdRuntime?.recipes
    }

    /// Writes down something the person did, for the household. Called after a save, by save paths only.
    func noteBookAct(_ act: HouseholdBookAct) {
        guard let desk = householdRecipes else { return }
        switch act {
        case .created(let ids, let shares):
            // R2: bounded by what one import or one meal makes.
            for id in ids { desk.recipeCreated(id, shares: shares) }
        case .saved(let id): desk.recipeSaved(id)
        case .deleted(let id, let rewritten): desk.recipeDeleted(id, rewritten: rewritten)
        case .photo(let id): desk.photoChanged(id)
        case .foodsCorrected(let ids): desk.foodsCorrected(ids)
        }
    }

    /// Runs a save of the person's and notes which foods of theirs it rewrote: an ingredient typed under the name of
    /// a food rewrites that food everywhere. Looked up only with a household open.
    @discardableResult
    func notingCorrectedFoods<T>(_ save: () -> T) -> T {
        guard householdRecipes != nil else { return save() }
        let before = Dictionary(foodItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let result = save()
        // Typed again with the same numbers, only the day it was last looked at moved: nothing was corrected.
        let corrected = foodItems.filter { food in
            guard !food.isRecipeFood, var held = before[food.id] else { return false }
            held.lastVerified = food.lastVerified
            return held != food
        }
        if !corrected.isEmpty { noteBookAct(.foodsCorrected(Set(corrected.map(\.id)))) }
        return result
    }

    /// Puts the household's copy of an own recipe into the book, where that is what the person sees, as the first
    /// part of their save: a save of one field would otherwise bring an old text back. Nothing when the book is as
    /// it is shown, and with no household.
    func takeHouseholdWords(_ id: UUID) {
        guard let shown = householdRecipes?.bookBeforeSaving(id) else { return }
        writeOwnRecipe(shown)
    }

    // MARK: - Reading

    /// A recipe by its id, wherever it is: the person's book, their saved web recipes, or the household. READ ONLY
    /// for somebody else's, with its foods; an own one reads as the person last left it on any of their devices.
    func recipeShown(_ id: UUID) -> HouseholdResolvedRecipe? {
        if let resolver = householdRecipes?.resolver { return resolver.recipe(id) }
        let book = HouseholdStoreBook(self)
        return HouseholdRecipeResolver(shelf: HouseholdRecipeShelf(), ledger: HouseholdRecipeLedger(), book: book).recipe(id)
    }

    /// The household's recipes as their screens list them; empty with no household and in a decoy.
    func householdRecipeListing() -> HouseholdRecipeListing {
        let names = Dictionary(household.model.people.compactMap { person in person.name.map { (person.member, $0) } },
                               uniquingKeysWith: { first, _ in first })
        return householdRecipes?.listing(names: names) ?? HouseholdRecipeListing()
    }

    /// Logs `amount` of a recipe the household holds and the book does not, one serving when `nil`. The meal keeps its
    /// own numbers, worked out here from the recipe's own foods; it names no recipe and nothing of it goes back.
    @discardableResult
    func logHouseholdRecipe(_ resolved: HouseholdResolvedRecipe, mealType: MealType? = nil, date: String? = nil,
                            amount: LoggedAmount? = nil) -> Meal? {
        if resolved.recipe.isWebImport {
            return logSavedRecipe(resolved.recipe, mealType: mealType, date: date, amount: amount)
        }
        let slot = mealType ?? MealParser.classifyMealType(resolved.recipe.name)
        guard var meal = MealBuilder.mealFromRecipe(resolved.recipe, mealType: slot, foodItems: resolved.content.foods,
                                                    servings: amount?.servings ?? 1) else { return nil }
        if let amount { meal.loggedAmount = amount }
        diary.appendMeal(meal, date: date ?? todayKey)
        return meal
    }

    /// The steps to cook a household recipe from, the recipes it uses first.
    func cookingSteps(for resolved: HouseholdResolvedRecipe) -> [RecipeCookingStep] {
        let all = resolved.content.blocks + [resolved.recipe]
        return resolved.recipe.cookingSteps(graph: RecipeNestingGraph(recipes: all),
                                            recipesByID: Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }))
    }

    /// The licence lines of a meal logged from the household's recipes: their foods are not among the person's own.
    func householdDataAttribution(for meal: Meal) -> String? {
        guard let shelf = householdRecipes?.shelf else { return nil }
        let foods = shelf.recipes.values.flatMap(\.content.foods)
        let lines = meal.attributionLines { id in foods.first { $0.id == id }?.source }
        return lines.isEmpty ? nil : lines.joined(separator: " · ")
    }

    // MARK: - Planned dinners (rule 13)

    /// A day's dinners as this device can show them: one planned on the person's other device from a household recipe
    /// this device can't read is one plain row, and is counted. A dinner whose recipe was deleted is dropped.
    func plannedDinners(on dateKey: String) -> [PlannedDinner] {
        PlannedDinners.dinners(loadDay(for: dateKey).plannedMealEntries, isHere: { recipeShown($0) != nil },
                               deletedIDs: deletedRecipeIDsIfKnown)
    }

    /// How many dinners of a shopping list made here are not on this device: its text says so.
    func missingDinnerCount(_ recipeIDs: [UUID]) -> Int {
        PlannedDinners.missingCount(recipeIDs, isHere: { recipeShown($0) != nil }, deletedIDs: deletedRecipeIDsIfKnown)
    }

    private var deletedRecipeIDsIfKnown: Set<UUID>? {
        diary.repository.deletedRecipeAndFoodIDs.map { $0.union(savedRecipeService.deletedIDs) }
    }

    // MARK: - Writing the book, when the person said so

    /// Writes an own recipe over the one in the book or the saved recipes, with the foods it needs and the recipes it
    /// uses that are not there.
    func writeOwnRecipe(_ content: HouseholdRecipeContent) {
        let held = Set(allRecipesForNesting.map(\.id))
        addRecipesFromHousehold(content.blocks.filter { !held.contains($0.id) })
        if savedRecipes.contains(where: { $0.id == content.recipe.id }) {
            diary.storeFoods(content.foods)
            savedRecipeService.update(content.recipe)
        } else {
            diary.replaceRecipe(content.recipe, foods: content.foods)
        }
        syncRecipeFoods()
    }

    /// Writes a copy from the household into the person's own recipes: what is there under the same id is left alone.
    /// A web recipe goes to the saved recipes beside any from the same page, and replaces none.
    func writeHouseholdCopy(_ copy: HouseholdBookCopy) {
        let held = Set(allRecipesForNesting.map(\.id)), foodsHeld = Set(foodItems.map(\.id))
        diary.storeFoods(copy.foods.filter { !foodsHeld.contains($0.id) })
        addRecipesFromHousehold((copy.children + [copy.recipe]).filter { !held.contains($0.id) })
        syncRecipeFoods()
        guard let digest = copy.photoDigest, let session = householdRuntime?.session, recipePhotoData(for: copy.recipe.id) == nil else { return }
        let id = copy.recipe.id
        Task { [weak self] in
            guard let photo = await session.photo(digest: digest), let self, self.recipePhotoData(for: id) == nil else { return }
            if !self.keepFetchedRecipePhoto(data: photo, for: id) { FernletAuditLog.log("household.recipes.photoNotKept") }
        }
    }

    private func addRecipesFromHousehold(_ recipes: [RecipeDefinition]) {
        savedRecipeService.addBeside(recipes.filter(\.isWebImport))
        // R2: bounded by the recipes one copy brings.
        for recipe in recipes where !recipe.isWebImport { diary.insertRecipe(recipe) }
    }

    // MARK: - Copies when the person is out

    /// Makes the copies of the household's recipes once the person is out on every device (plan section 18, "Copies on
    /// leaving"). Asked after a leaving and after each refresh; does nothing while the person is in on any device, and
    /// waits where their other device may have made them. Returns whether any were written.
    @discardableResult
    func makeHouseholdCopiesIfOut() async -> Bool {
        guard let desk = householdRecipes else { return false }
        let synced = diary.repository as? CoreDataFernletRepository
        let syncIsOn = StoragePreferencesStore.currentPreferences().iCloudSyncEnabled
        guard await desk.copiesDecision(syncIsOn: syncIsOn, lastImportAt: synced?.lastImportFinishedAt) == .make else { return false }
        let copies = await desk.leavingCopies()
        // Asked again: a decoy or a wipe may have begun meanwhile.
        guard householdRecipes === desk else { return false }
        write(copies)
        desk.copiesWereMade(copies, isLeaving: true)
        FernletAuditLog.log("household.recipes.copied", context: ["copies": "\(copies.copies.count)", "returned": "\(copies.returned.count)"])
        return !copies.copies.isEmpty || !copies.returned.isEmpty || !copies.brought.isEmpty
    }

    /// "Copy the others' recipes to my book" (`alone`), for the one person left. Returns how many were copied.
    @discardableResult
    func copyOthersHouseholdRecipes() async -> Int {
        guard let desk = householdRecipes, household.model.isAlone else { return 0 }
        let copies = await desk.othersCopies()
        guard householdRecipes === desk else { return 0 }
        write(copies)
        desk.copiesWereMade(copies, isLeaving: false)
        return copies.copies.count
    }

    private func write(_ copies: HouseholdLeavingCopies) {
        // R2: bounded by the rows one phone holds.
        for copy in copies.copies + copies.returned { writeHouseholdCopy(copy) }
        for recipe in copies.brought { writeOwnRecipe(recipe) }
    }
}

#if DEBUG
extension FernletStore {
    /// Puts a book in place for a test: the recipes, the foods, or both. No act is noted.
    func setBookForTesting(recipes: [RecipeDefinition]? = nil, foodItems: [FoodItem]? = nil) {
        diary.setBookForTesting(recipes: recipes, foodItems: foodItems)
    }
}
#endif
