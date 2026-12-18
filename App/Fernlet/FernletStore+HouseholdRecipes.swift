// FernletStore+HouseholdRecipes.swift
// Fernlet
//
// The person's recipes and the household (household step 2d; household plan section 18, "What goes up, and when").
//
// THREE DOORS, and nothing else:
//   - ``noteBookAct(_:)`` is called by every save path of the person's, after the save: only an act publishes. Each
//     writer of the book is named as an act or as background work in `HouseholdActsOnlyWallTests`.
//   - ``takeHouseholdWords()`` is called by every save path before it saves: the book takes the household's copy of an
//     own recipe then, and never at a refresh.
//   - the writers at the end put copies from the household into the book, when the person said so or once they are
//     out of the household on every device.
//
// A household's recipes are never among `recipes`, `savedRecipes`, `foodItems` or `allRecipesForNesting`: screens read
// them through ``recipeShown(_:)``. With no household open here, and in a decoy, all of it does nothing. Households
// are switched on since 2026-12-17 (`HouseholdBuild.isSwitchedOn`).

import CloudKitSync
import DiaryStore
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FernletPersistence
import FernletScoring
import FoodCatalog
import Foundation
import StoreCore

/// Something the person did to their recipes or foods on this device.
enum HouseholdBookAct: Equatable {
    /// Recipes made here: typed, pasted, imported, forked, or kept from a meal. They start in the household when
    /// `shares` says so (the editor's switch), else as the household's setting says.
    case created([UUID], shares: Bool? = nil)
    /// A recipe that came in without the editor (a web page, a picture, the Share sheet, a friend): it follows the
    /// household's setting, and its "added" line says which, with Keep it just mine.
    case cameIn(UUID)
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
        // A recipe saved in parts waits in the book for the next launch. The household has it in one piece at once, and its page and
        // its editor read it there: the book follows now, or the next save would leave a part behind.
        if recipes.contains(where: { $0.components != nil }) { migrateRecipePartsAndSync() }
        switch act {
        case .created(let ids, let shares):
            // R2: bounded by what one import or one meal makes.
            for id in ids { desk.recipeCreated(id, shares: shares) }
        case .cameIn(let id): desk.recipeCameIn(id)
        case .saved(let id): desk.recipeSaved(id)
        case .deleted(let id, let rewritten): desk.recipeDeleted(id, rewritten: rewritten)
        case .photo(let id): desk.photoChanged(id)
        case .foodsCorrected(let ids): desk.foodsCorrected(ids)
        }
        refreshHouseholdRecipeBoard()
    }

    /// Runs a save of the person's and notes which foods of theirs it rewrote: an ingredient typed under the name of
    /// a food rewrites that food everywhere. An act on the shared recipes that use them, and on those of them that are shared
    /// themselves. Looked up only with a household open.
    @discardableResult
    func notingCorrectedFoods<T>(_ save: () -> T) -> T {
        guard householdRecipes != nil else { return save() }
        return asOneFoodAct {
            takeHouseholdWords()
            let before = Dictionary(foodItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let result = save()
            // Typed again with the same numbers, only the day it was last looked at moved: nothing was corrected.
            let corrected = foodItems.filter { food in
                guard !food.isRecipeFood, var held = before[food.id] else { return false }
                held.lastVerified = food.lastVerified
                return held != food
            }
            guard !corrected.isEmpty else { return result }
            noteBookAct(.foodsCorrected(Set(corrected.map(\.id))))
            noteFoodAct(.corrected(Set(corrected.map(\.id))))
            return result
        }
    }

    /// Puts the household's copy of each own recipe into the book, where that is what the person sees, as the first part
    /// of ANY save of theirs: a save of one field would otherwise bring an old text back, and so would a corrected food, a
    /// recipe saved or deleted inside another, and a switch turned off, each of which is an act on recipes nobody opened.
    /// Nothing, as a rule: the book is then as it is shown. Nothing with no household. The foods first: a recipe is read with
    /// its foods as they are now.
    func takeHouseholdWords() {
        takeHouseholdFoods()
        for shown in householdRecipes?.bookBeforeAnySave() ?? [] { bringHouseholdWords(shown) }
    }

    /// Writes the household's words of an own recipe into the book. Nobody typed them here, so the person's own sync takes them
    /// for no edit: one made on another device of theirs, that has not come here yet, stands over them.
    private func bringHouseholdWords(_ content: HouseholdRecipeContent) {
        (diary.repository as? CoreDataFernletRepository)?
            .itemsAreBrought(recipes: content.blocks + [content.recipe], foods: content.foods)
        writeOwnRecipe(content)
    }

    /// Takes a recipe of the person's out of the household, for everyone. The screen said so first.
    func stopSharingRecipe(_ id: UUID) {
        takeHouseholdWords()
        householdRecipes?.stopSharing(id)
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
        var listing = householdRecipes?.listing(names: names, wait: household.model.recipeWait) ?? HouseholdRecipeListing()
        // The group of copies outlives the household; a decoy has none of it.
        if !duressSessionActive { listing.copyGroups = HouseholdCopyGroups.standard?.load() ?? [] }
        return listing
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

    /// What a recipe's steps and gaps are read against: the person's own recipes, or, for somebody else's, the recipes that
    /// came with it. The household's never join ``allRecipesForNesting`` (rule 11).
    func recipesForNesting(of recipe: RecipeDefinition) -> [RecipeDefinition] {
        guard let resolved = household.recipes.resolved(recipe.id), resolved.place == .household else { return allRecipesForNesting }
        return resolved.content.blocks + [recipe]
    }

    /// The photo of a recipe a tile or a page shows: the household's where that is the one to show (the person's other device may
    /// have put a newer one in), else this device's own of it, also until the household's has arrived.
    func recipePhotoOnScreen(_ id: UUID) async -> Data? {
        let shown = household.recipes.resolved(id)?.photo
        if case .household(let digest)? = shown, let photo = await household.recipeActions.photo(digest) { return photo }
        // Taken off on the person's other device: the picture this one still has is the old one.
        return shown == HouseholdRecipePhoto.none ? nil : recipePhotoData(for: id)
    }

    /// The steps to cook a household recipe from, the recipes it uses first.
    func cookingSteps(for resolved: HouseholdResolvedRecipe) -> [RecipeCookingStep] {
        let all = resolved.content.blocks + [resolved.recipe]
        return resolved.recipe.cookingSteps(graph: RecipeNestingGraph(recipes: all),
                                            recipesByID: Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }))
    }

    /// The licence lines of a meal logged from the household's recipes or products: their foods are not among the person's own.
    func householdDataAttribution(for meal: Meal) -> String? {
        guard let shelf = householdRecipes?.shelf else { return nil }
        // Of a dish on the table, or all eaten and still here.
        let dishes = household.table.table.dishes + household.table.table.cleared
        let foods = shelf.recipes.values.flatMap(\.content.foods) + dishes.flatMap(\.content.foods)
        let shared = household.foods
        let lines = meal.attributionLines { id in foods.first { $0.id == id }?.source ?? shared.entry(id)?.food.source }
        return lines.isEmpty ? nil : lines.joined(separator: " · ")
    }

    // MARK: - Planned dinners (rule 13)

    /// A day's dinners as this device can show them. One planned from a household recipe this device can't read is one
    /// plain row with its name, and is counted; a dinner whose recipe was deleted is dropped. In a decoy only its name is
    /// there, and nothing says where the recipe is.
    func plannedDinners(on dateKey: String) -> [PlannedDinner] { plannedDinners(loadDay(for: dateKey).plannedMealEntries) }

    /// The same of a day's plan already read.
    func plannedDinners(_ entries: [PlannedMealEntry]) -> [PlannedDinner] {
        let dinners = planReading.dinners(entries)
        // While the household's recipes are still being read, nothing is said to be missing.
        return householdIsBeingRead ? dinners.filter(\.isOnThisDevice) : dinners
    }

    /// How many dinners planned on these days are not on this device: the shopping list says they aren't counted. None in a decoy:
    /// the list would say that there is a household.
    func missingDinnerCount(on dateKeys: [String]) -> Int {
        duressSessionActive || householdIsBeingRead ? 0 : planReading.missingCount(dateKeys.flatMap { loadDay(for: $0).plannedMealEntries })
    }

    private var householdIsBeingRead: Bool { householdRecipes.map { !$0.shelf.isRead } ?? false }

    /// Reads a plan. A dinner in the two lists of the book costs nothing more; the deletion marks, and whether there ever was a
    /// household here, are looked up only for one that nothing answers to.
    private var planReading: PlannedDinners {
        let elsewhere: PlannedDinner.Place = duressSessionActive ? .unsaid
            : householdRecipes?.shelf.isOn == true ? .notSharedAnymore : .householdElsewhere
        return PlannedDinners(isHere: { self.planHasRecipe($0) }, deletedIDs: self.deletionMarks, elsewhere: elsewhere,
                              knowsAHousehold: self.knowsAHousehold)
    }

    private func planHasRecipe(_ id: UUID) -> Bool {
        recipes.contains { $0.id == id } || savedRecipes.contains { $0.id == id } || householdRecipes?.resolver?.recipe(id) != nil
    }

    private var deletionMarks: Set<UUID>? {
        diary.repository.deletedRecipeAndFoodIDs.map { $0.union(savedRecipeService.deletedIDs) }
    }

    /// Whether this device knows of a household the person is or was in: it is open here, its folder is, or copies from one
    /// are in the book. Never said in a decoy. Looked up on disk once, until something about a household changes.
    private var knowsAHousehold: Bool {
        guard !duressSessionActive else { return false }
        if householdRuntime != nil { return true }
        return household.knowsOfOne {
            HouseholdPlace.standard?.storeExists == true || HouseholdCopyGroups.standard?.load().isEmpty == false
        }
    }

    /// The name a plan keeps of a household recipe that is not the person's own; `nil` for every other.
    func householdNameForPlan(_ recipeID: UUID) -> String? {
        householdRecipes?.resolver?.householdNames([recipeID])[recipeID]
    }

    // MARK: - Foods the household supplies

    /// Hands the food catalog what the household's recipes bring, so a line that uses one adds up here like a catalog
    /// row; takes it all away with no household, and in a decoy. Found by id only: never searched, never stored. Its products
    /// and foods are handed over too (``HouseholdFoodIndex``), and those are also found by a scan and a typed search. By id
    /// one comes before a recipe's own copy of it only where the same person wrote both
    /// (`HouseholdRecipeResolver.suppliedFoods(beside:open:)`).
    func publishHouseholdFoods() {
        let desk = householdRecipes, shared = householdFoods?.index ?? HouseholdFoodIndex()
        foodCatalog.setHouseholdFoods(shared.foods, ownAsShown: shared.ownAsShown)
        let foods = desk?.resolver?.suppliedFoods(beside: shared, open: household.recipes.held?.recipe) ?? shared.foods
        foodCatalog.setSuppliedItems(foods + keptHouseholdRecipeFoods())
        desk?.foodsWereSupplied(foods)
    }

    /// The household's recipes that the person's own recipes use, as they were when those were saved, each under the id its line
    /// points at. A source of last resort: where the household still has the recipe, or another food has the id, that one
    /// answers. So a line keeps its numbers after somebody took their recipe out or the person left, and on a device of
    /// theirs that is in no household. The newest copy of each; none in a decoy.
    private func keptHouseholdRecipeFoods() -> [FoodItem] {
        guard !duressSessionActive else { return [] }
        // R2: bounded by the person's own foods.
        let copies = foodItems.reversed().filter(\.isCopyOfAHouseholdRecipe)
        return copies.compactMap { copy in
            guard let original = copy.householdCopyOriginal else { return nil }
            var food = copy
            food.id = original
            return food
        }
    }

    /// Something opened over the page of a household recipe (`HouseholdState.holdRecipe(_:)`): from now until the catalog is
    /// handed the household's foods again, its lines mean its own foods, whoever else used their ids.
    func holdHouseholdRecipe(_ id: UUID) {
        household.holdRecipe(id)
        if householdRecipes != nil, household.recipes.held?.id == id { publishHouseholdFoods() }
    }

    /// Says which foods a recipe save must not rewrite, and which lines use a household recipe. Once, at wiring.
    func wireHouseholdFoods() {
        diary.foodsKeptApart = { [weak self] editing in self?.householdFoodsKeptApart(editing: editing) ?? .none }
        diary.foodItemsChanged = { [weak self] in self?.ownFoodsChanged() }
        diary.householdRecipeNames = { [weak self] ids in self?.householdRecipes?.resolver?.householdNames(ids) ?? [:] }
    }

    /// Editor rows bound to a food only the household supplies (somebody's product found by a search or a scan, or My version
    /// of a recipe with a scanned product), each bound to a copy of the person's own instead: the household's may go or change
    /// at any time, and the recipe keeps the numbers it had. The copy is marked (`FoodItem.householdCopy(id:)`), so it counts
    /// as nothing the person saved; one that says the same already is used again.
    ///
    /// A household recipe used as an ingredient stays what it is, with a copy kept beside it for the day it goes
    /// (``keptHouseholdRecipeFoods()``). A recipe that only travels inside another one (a dish's sauce) has nothing to stay
    /// linked to: nobody supplies it once that dish's page is closed, so its line is bound to the copy.
    func adoptingHouseholdFoods(_ rows: [ManualRecipeIngredientInput]) -> [ManualRecipeIngredientInput] {
        guard householdRecipes != nil else { return rows }
        var own: [UUID: UUID] = [:]
        return rows.map { row in
            guard let id = row.selectedFoodItemId, let found = householdFood(of: row, id: id) else { return row }
            let food = found.isRecipeFood ? RecipeFoodSync.frozen(found) : found
            let adopted = own[id] ?? heldCopy(of: food)?.id ?? UUID()
            if own[id] == nil {
                if heldCopy(of: food) == nil { diary.storeFoods([food.householdCopy(id: adopted)]) }
                own[id] = adopted
            }
            if found.isRecipeFood, householdRecipes?.resolver?.recipe(id)?.key != nil { return row }
            var row = row
            row.selectedFoodItemId = adopted
            return row
        }
    }

    /// The food only the household supplies that a row is bound to by `id`; `nil` for one the person or Fernlet's list has.
    /// Where somebody put a product in under the id of a food inside another person's recipe, the id alone does not say which
    /// of the two was picked: the name and the grams the row took from it do.
    private func householdFood(of row: ManualRecipeIngredientInput, id: UUID) -> FoodItem? {
        let held = foodCatalog.items(ids: [id]).first
        guard held == nil || foodCatalog.isOnlySupplied(id) else { return nil }
        guard let product = householdFoods?.food(withID: id)?.shown, product != held else { return held }
        guard let held else { return product }
        func isPicked(_ food: FoodItem) -> Bool {
            let grams = food.exactMacros
            return row.name == food.name && row.protein == grams.protein && row.carbs == grams.carbs && row.fat == grams.fat
        }
        return isPicked(product) && !isPicked(held) ? product : held
    }

    /// The copy of a household food that a recipe of the person's took before, while it says what the food says now.
    private func heldCopy(of food: FoodItem) -> FoodItem? {
        foodItems.first { held in
            held.householdCopyOriginal == food.id && held.name == food.name && held.hasSameNumbers(as: food) && held.macros == food.macros
                && FoodBarcode.normalized(held.barcode) == FoodBarcode.normalized(food.barcode)
        }
    }

    /// A recipe whose lines use foods only the household supplies, with each of them made a food of the person's own.
    func adoptingHouseholdFoods(in recipe: RecipeDefinition) -> RecipeDefinition {
        let rows = recipe.ingredients.map { ManualRecipeIngredientInput(name: "", selectedFoodItemId: $0.foodItemId) }
        let adopted = adoptingHouseholdFoods(rows)
        var out = recipe
        for index in out.ingredients.indices where adopted.indices.contains(index) {
            out.ingredients[index].foodItemId = adopted[index].selectedFoodItemId ?? out.ingredients[index].foodItemId
        }
        return out
    }

    /// The same for a recipe in parts.
    func adoptingHouseholdFoods(_ parts: [RecipeComponentInput]) -> [RecipeComponentInput] {
        guard householdRecipes != nil else { return parts }
        return parts.map { part in
            var part = part
            part.ingredients = adoptingHouseholdFoods(part.ingredients)
            return part
        }
    }

    // MARK: - Writing the book, when the person said so

    /// The recipe the editor was opened on, as it is in the book: one of the person's that only the household has ("Keep it in
    /// Maple Street only", or a question not answered yet) is put back there first, or what they typed would go nowhere.
    func puttingBackBeforeAnEdit(_ recipe: RecipeDefinition) -> RecipeDefinition {
        guard let desk = householdRecipes, !allRecipesForNesting.contains(where: { $0.id == recipe.id }) else { return recipe }
        guard let key = desk.resolver?.recipe(recipe.id)?.key, let copy = desk.recipeToPutBack(key.item) else {
            // Removed on another device while it was open here: what was typed is a new recipe of the person's own.
            var held = recipe
            held.id = UUID()
            diary.insertRecipe(held)
            return held
        }
        writeHouseholdCopy(copy)
        desk.putBackIsWritten(key.item, as: copy.recipe.id)
        var held = recipe
        held.id = copy.recipe.id
        return held
    }

    /// The rows the editor opens `recipe` with, one blank one for none. `foods` are ``foods(of:)`` of it.
    func editorRows(for recipe: RecipeDefinition, foods: [FoodItem]) -> [ManualRecipeIngredientInput] {
        let isInTheHousehold = household.recipes.shown[recipe.id] != nil
        let rows = RecipeEditorInputs.inputs(for: recipe.ingredients, foodItems: foods, keepsAll: isInTheHousehold, scalesTyped: isInTheHousehold)
        return rows.isEmpty ? [ManualRecipeIngredientInput()] : rows
    }

    /// What the editor would open `recipe` with now: the household may have changed it since it was `opened`. `nil` with no
    /// household, and for one that is not in it.
    func editorValuesNow(of recipe: RecipeDefinition, opened: RecipeEditorValues) -> RecipeEditorValues? {
        guard household.recipes.shown[recipe.id] != nil, let now = recipeShown(recipe.id)?.recipe else { return nil }
        var rows = editorRows(for: now, foods: foods(of: now))
        // The rows that say the same are the same rows.
        for index in rows.indices {
            guard let same = opened.ingredients.first(where: { before in
                var row = rows[index]
                row.id = before.id
                return row == before
            }) else { continue }
            rows[index].id = same.id
        }
        return RecipeEditorValues(name: now.name, servings: now.servings, ingredients: rows, steps: now.steps ?? [], makes: now.makes?.validated)
    }

    /// The person's own sync brought recipes or foods into the book: what the screens hold of the household is worked out
    /// again. No act, and nothing is written.
    func householdBookWasSynced() {
        guard householdRecipes != nil else { return }
        refreshHouseholdRecipeBoard()
    }

    /// Writes an own recipe over the one in the book or the saved recipes, with the foods it needs and the recipes it
    /// uses that are not there.
    func writeOwnRecipe(_ content: HouseholdRecipeContent) {
        let held = Set(allRecipesForNesting.map(\.id))
        addRecipesFromHousehold(content.blocks.filter { !held.contains($0.id) })
        // A recipe inside that the book holds an older text of (`HouseholdRecipeDesk.bookBeforeSaving`).
        for block in content.blocks where held.contains(block.id) { diary.replaceRecipe(block, foods: []) }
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
        keepHouseholdPhoto(copy.photoDigest, for: copy.recipe.id)
    }

    /// Keeps the household's photo for a recipe of the person's own that has none, once it was read. The answer is that work,
    /// for whoever has to wait for it.
    @discardableResult
    func keepHouseholdPhoto(_ digest: Data?, for id: UUID) -> Task<Void, Never>? {
        guard let digest, let session = householdRuntime?.session, recipePhotoData(for: id) == nil else { return nil }
        return Task { [weak self] in
            // The recipe may have been deleted meanwhile, or everything be about to be.
            guard let photo = await session.photo(digest: digest), let self, !self.deleteAllInProgress,
                  self.allRecipesForNesting.contains(where: { $0.id == id }), self.recipePhotoData(for: id) == nil else { return }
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
        desk.leavingCopiesAreBegun()
        write(copies)
        // The household's folder goes once these are made: so not before the book says they are saved. Stopped or failed
        // here, they are made again at the next chance, under the same ids.
        guard bookIsSaved() else {
            FernletAuditLog.log("household.recipes.copiesNotSaved")
            return false
        }
        desk.leavingCopiesWereMade()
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
        return copies.copies.count
    }

    /// Saves what waits and answers whether the recipes, the foods and the saved web recipes are all in the store.
    private func bookIsSaved() -> Bool {
        flushPendingSnapshotSave() && savedRecipeService.isSaved
    }

    private func write(_ copies: HouseholdLeavingCopies) {
        // R2: bounded by the rows one phone holds.
        for copy in copies.copies + copies.returned { writeHouseholdCopy(copy) }
        for recipe in copies.brought { bringHouseholdWords(recipe) }
        // What of the person's own pointed at the household's recipes points at the copies, in the same save.
        let used = Set(recipes.flatMap { $0.ingredients.map(\.foodItemId) })
        diary.storeFoods(copies.standIns.filter { used.contains($0.key) }.map(\.value))
        if !diary.repointRecipes(copies.following, plans: copies.renames) { FernletAuditLog.log("household.recipes.planNotRepointed") }
        syncRecipeFoods()
        guard !copies.tags.isEmpty else { return }
        let names = Dictionary(household.model.people.compactMap { person in person.name.map { (person.member, $0) } },
                               uniquingKeysWith: { first, _ in first }).merging(householdNamesOfGone) { now, _ in now }
        var title: String?
        if case .named(let name) = household.model.title { title = name }
        let group = HouseholdCopyGroup(household: title, madeAt: Date(), copies: copies.copies.map { copy in
            HouseholdCopyGroup.Copy(id: copy.recipe.id, addedBy: copies.tags[copy.recipe.id].flatMap { names[$0] })
        })
        HouseholdCopyGroups.standard?.add(group)
        refreshHouseholdRecipeBoard()
    }

    /// The names of everyone who was ever in, as they wrote them: the tag on a copy stays after they or the person went.
    private var householdNamesOfGone: [HouseholdMemberID: String] { householdRecipes?.memberNames ?? [:] }
}

#if DEBUG
extension FernletStore {
    /// Puts a book in place for a test: the recipes, the foods, or both. No act is noted.
    func setBookForTesting(recipes: [RecipeDefinition]? = nil, foodItems: [FoodItem]? = nil) {
        diary.setBookForTesting(recipes: recipes, foodItems: foodItems)
    }
}
#endif
