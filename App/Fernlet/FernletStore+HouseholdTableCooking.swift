// FernletStore+HouseholdTableCooking.swift
// Fernlet
//
// How what this person cooks gets on the household's shared table (household step 3b).
//
// - THE MEAL'S ID is settled when the cook begins, and only where there is a table (`CookingRunState.dishMealID`): the dish is
//   named after it, and the meal that is logged on All done gets that very id. A cook without one never goes on later.
// - WHEN. Sharing most meals: at the answer on All done, once All done has been up for a minute, or, for a cook that was finished
//   outside Fernlet, the next time Fernlet is in front. With the basics, and for a meal logged on a recipe's page: only when the
//   person says so. Never with nobody else in the household.
// - WHAT. The recipe as it was when the cook began, from a copy in memory; with none, because Fernlet was closed meanwhile, as it is
//   in the book now. Gone from the book too: nothing goes on.
// - A DECOY. What is cooked in one gets no id, and a cook it finds under way loses its own: neither goes on a table afterwards,
//   and the run's file is then the file of somebody with no household.

import FernletDomainModel
import FernletHousehold
import FoodCatalog
import Foundation

extension FernletStore {
    // MARK: - Cooking

    /// A cook begins: the id its meal will have, and a copy of the recipe. `nil` where there is no table for it.
    func beginHouseholdDish(_ recipe: RecipeDefinition, cookedServings: Int?) -> UUID? {
        householdTableKeeping.runEnded()
        guard householdTable != nil else { return nil }
        let id = UUID()
        householdTableKeeping.keep(HouseholdTableCook(mealID: id, recipeID: recipe.id, content: householdDishContent(of: recipe), yield: cookedServings))
        return id
    }

    /// The cook of a recipe without steps is done: it has no run, so it is kept here alone.
    func householdCookedWithoutSteps(_ recipe: RecipeDefinition, cookedServings: Int?) {
        guard householdTable != nil else { return }
        let id = UUID()
        householdTableKeeping.keep(HouseholdTableCook(mealID: id, recipeID: recipe.id, content: householdDishContent(of: recipe), yield: cookedServings, cookedAt: Date()))
        householdTableKeeping.cookWithoutSteps = id
    }

    /// `run` as a decoy leaves it: one that is still under way is written again without its dish. Every other is as it was.
    func withoutADishInADecoy(_ run: CookingRunState) -> CookingRunState {
        guard householdGateInputs.decoy, !run.isFinished, let dish = run.dishMealID else { return run }
        var run = run
        run.letGoOfDish()
        householdTableKeeping.letGo(of: dish)
        mirrorCookingRunState(run)
        return run
    }

    /// A decoy opened: a cook under way will not be told from one that was finished in it.
    func decoyFindsHouseholdCook() {
        householdTableKeeping.stopAsking()
        householdTableKeeping.notNow = nil
        guard let run = cookingRunState, run.dishMealID != nil, !run.isFinished else { return }
        reconcileCookingRunFromAppGroup()
    }

    /// The recipe with every food and every recipe inside it, as the others will read it.
    func householdDishContent(of recipe: RecipeDefinition) -> HouseholdRecipeContent {
        let others = Set(allRecipesForNesting.map(\.id)).union(household.recipes.shown.keys)
        var recipes = [recipe], foods = foods(of: recipe), held: Set<UUID> = [recipe.id], next: Set<UUID> = [recipe.id]
        // R2: bounded by how deep recipes nest; each level only reaches recipes that were not seen.
        for _ in 0 ..< RecipeNestingLimits.maxDepth where !next.isEmpty {
            var used: Set<UUID> = []
            for id in next.sorted(by: { $0.uuidString < $1.uuidString }) {
                guard let content = recipeShown(id)?.content else { continue }
                foods += content.foods
                used.formUnion(content.usedIDs)
                for block in [content.recipe] + content.blocks where held.insert(block.id).inserted { recipes.append(block) }
            }
            next = used.intersection(others).subtracting(next).filter { id in !held.contains(id) }
        }
        return HouseholdRecipeContent(gathering: recipe, recipes: recipes, foods: foods, sharedRecipes: [])
    }

    // MARK: - All done

    /// The cook of `recipe` that is finished and not answered; `nil` without one, and in a decoy, which lets go of it.
    private func finishedHouseholdCook(of recipeID: UUID) -> HouseholdTableCook? {
        let keeping = householdTableKeeping
        if let run = cookingRunState, run.recipeID == recipeID, run.isFinished, let dish = run.dishMealID {
            return keeping.cook(dish) ?? copyOfFinishedHouseholdCook(run, dish)
        }
        guard let dish = keeping.cookWithoutSteps, let cook = keeping.cook(dish), cook.recipeID == recipeID else { return nil }
        return cook
    }

    /// The finished cook of a run whose copy went with the process: the recipe as it is in the book now, or `nil` when it's gone.
    private func copyOfFinishedHouseholdCook(_ run: CookingRunState, _ dish: UUID) -> HouseholdTableCook? {
        guard let recipe = recipes.first(where: { $0.id == run.recipeID }) ?? savedRecipes.first(where: { $0.id == run.recipeID }) ?? recipeShown(run.recipeID)?.recipe else { return nil }
        let cook = HouseholdTableCook(mealID: dish, recipeID: recipe.id, content: householdDishContent(of: recipe), yield: run.cookedServings,
                                      cookedAt: run.finishedAt ?? run.updatedAt)
        householdTableKeeping.keep(cook)
        return cook
    }

    /// All done is on the screen, until this is cancelled: after a minute the dish goes on by itself, or is offered.
    func householdAllDoneIsUp(recipe: UUID) async {
        guard householdTable != nil, let id = finishedHouseholdCook(of: recipe)?.mealID else { return }
        let keeping = householdTableKeeping
        do { try await keeping.wait(HouseholdTableKeeping.minute) } catch { return }
        guard !Task.isCancelled, householdTable != nil else { return }
        _ = await settleHouseholdCook(id)
        keeping.change(id) { $0.showsLine = true }
    }

    /// Logs a finished cook: the meal `log` makes gets the id its dish goes by. What was logged is noted, and the dish goes on.
    func loggingHouseholdCook(of recipe: UUID, on dayKey: String, _ log: () -> Void) {
        guard let cook = answerableHouseholdCook(of: recipe) else { return log() }
        let id = cook.mealID
        if householdTableKeeping.logging(as: id, log), let meal = loadDay(for: dayKey).meals.first(where: { $0.id == id }) {
            let had = HouseholdTableMeal(meal, dayKey: dayKey)
            householdTableKeeping.change(id) { $0.logged = had }
            // On the table already, after a minute on All done: what the cook had of it is said now.
            if let desk = householdTable, desk.standing(of: id) != .none { desk.had(desk.key(of: id), meal: had, wasAsked: false) }
        }
        answeredHouseholdCook(id)
    }

    /// Not now, or Close, on All done: the dish goes on all the same, and says so on a strip of its own once the page has gone.
    func householdCookNotLogged(of recipe: UUID, showsStrip: Bool) {
        guard let cook = answerableHouseholdCook(of: recipe) else { return }
        if showsStrip {
            let icon = RecipeTileModel.icon(for: cook.content.recipe, foods: RecipeTileModel.foodIndex(cook.content.foods))
            householdTableKeeping.notNow = HouseholdTableNotNow(mealID: cook.mealID, dish: cook.content.recipe.name, icon: icon)
        }
        answeredHouseholdCook(cook.mealID)
    }

    /// The cook being answered; in a decoy nobody's, and then its dish never goes on.
    private func answerableHouseholdCook(of recipe: UUID) -> HouseholdTableCook? {
        guard let cook = finishedHouseholdCook(of: recipe) else { return nil }
        guard !householdGateInputs.decoy else {
            householdTableKeeping.letGo(of: cook.mealID)
            return nil
        }
        return cook
    }

    private func answeredHouseholdCook(_ id: UUID) {
        let keeping = householdTableKeeping
        if keeping.cookWithoutSteps == id { keeping.cookWithoutSteps = nil }
        keeping.change(id) { $0.isSettling = true }
        keeping.settle { [weak self] in
            _ = await self?.settleHouseholdCook(id)
            keeping.change(id) { $0.isSettling = false }
            self?.raiseHouseholdNotNowStrip()
        }
    }

    /// The strip after Not now: once the cooking screen has gone and it is known where the dish stands.
    func raiseHouseholdNotNowStrip() {
        let keeping = householdTableKeeping
        guard let dish = keeping.notNow, cookingScreens.isEmpty, keeping.cook(dish.mealID)?.isSettling != true else { return }
        keeping.notNow = nil
        if householdTableLine(meal: dish.mealID, type: nil) != nil { household.tableNotNow = dish }
    }

    // MARK: - The next opening

    /// A cook that was finished outside Fernlet goes on now that it is in front, sharing most meals; with the basics its card
    /// offers it. While a cooking screen is up it waits: All done is there, and the answer or the minute decides.
    func takeFinishedHouseholdCook(_ desk: HouseholdTableDesk) {
        let keeping = householdTableKeeping
        guard keeping.isInFront, cookingScreens.isEmpty, desk.table.othersAreIn, let run = cookingRunState ?? keeping.overdue, run.isFinished, let dish = run.dishMealID,
              !keeping.lookedAt.contains(dish),
              keeping.cook(dish) ?? copyOfFinishedHouseholdCook(run, dish) != nil else { return }
        keeping.lookedAt.insert(dish)
        keeping.settle { [weak self] in
            let isSettled = await self?.settleHouseholdCook(dish) ?? false
            keeping.change(dish) { $0.showsLine = true }
            if isSettled { self?.overdueHouseholdCookIsDone(dish) }
        }
    }

    /// The file of an abandoned run was kept for its dish alone.
    private func overdueHouseholdCookIsDone(_ dish: UUID) {
        let keeping = householdTableKeeping
        guard keeping.overdue?.dishMealID == dish, cookingRunState == nil else { return }
        keeping.overdueIsDone()
        clearCookingRunStateFile()
    }

    /// Fernlet is in front and looked for a household: with none open here, or out of it, the overdue cook's file has nothing to
    /// wait for. One that can't be read yet, or is paused, is still one.
    func letGoOfOverdueCookWithoutAHousehold() {
        guard let dish = householdTableKeeping.overdue?.dishMealID, cookingRunState == nil, householdGateInputs.mayRun else { return }
        guard let session = householdRuntime?.session else {
            if HouseholdPlace.standard?.storeExists != true { overdueHouseholdCookIsDone(dish) }
            return
        }
        Task { [weak self] in
            if await !session.replica.status.isIn { self?.overdueHouseholdCookIsDone(dish) }
        }
    }

    // MARK: - Putting it on

    /// Puts a finished cook on the table where the household shares most meals; with the basics it stays the person's own. Returns
    /// whether that is the end of it: not where there is no table now, or it couldn't be written down.
    private func settleHouseholdCook(_ id: UUID) async -> Bool {
        guard householdTable != nil, let session = householdRuntime?.session else { return false }
        let sharing = HouseholdRowReading.sharing(in: await session.replica)?.setting
        guard sharing == .mostMeals else { return true }
        if await putHouseholdDishOn(id) { return true }
        guard let cook = householdTableKeeping.cook(id), let desk = householdTable else { return true }
        // Taken off before, or too long: it stays so.
        return cook.isTooLong || desk.standing(of: id) != .none
    }

    /// Puts a cook, or what was logged on a recipe's page, on the table, and says what the cook had of it. Returns whether the
    /// dish is on it and written down.
    private func putHouseholdDishOn(_ id: UUID) async -> Bool {
        let keeping = householdTableKeeping
        guard let desk = householdTable, let cook = keeping.cook(id), let cookedAt = cook.cookedAt else { return false }
        let now = Date()
        let put = await desk.putOn(mealID: id, content: cook.content, cookedAt: cookedAt, yield: cook.yield, now: now)
        switch put {
        case .on(let key):
            if let had = keeping.cook(id)?.logged { desk.had(key, meal: had, wasAsked: false) }
            refreshHouseholdTableBoard()
            return desk.standing(of: id) == .on
        case .refused:
            // Past its 2 days, or dated ahead of this clock, there is no line at all; else it is the recipe that is too long.
            let isInTime = now < cookedAt.addingTimeInterval(HouseholdTableDish.stays) && cookedAt <= now.addingTimeInterval(24 * 60 * 60)
            if isInTime { keeping.change(id) { $0.isTooLong = true } } else { keeping.letGo(of: id) }
            return false
        case .notNow: return false
        }
    }

    /// Take off, or Put on the table: the first time, or back again.
    func turnHouseholdDish(_ line: HouseholdTableLine) async -> Bool {
        guard let desk = householdTable else { return false }
        if line.isOn { return await desk.takeOff(desk.key(of: line.mealID)) }
        if desk.standing(of: line.mealID) != .none { return await desk.putBack(desk.key(of: line.mealID)) }
        return await putHouseholdDishOn(line.mealID)
    }

    /// A meal was logged on a recipe's own page: its strip offers Put on the table, which never happens by itself.
    func mayGoOnHouseholdTable(_ meal: Meal, of recipe: RecipeDefinition) {
        guard let desk = householdTable, desk.table.othersAreIn else { return }
        var cook = HouseholdTableCook(mealID: meal.id, recipeID: recipe.id, content: householdDishContent(of: recipe), cookedAt: meal.loggedAt)
        cook.isFromCooking = false
        cook.logged = HouseholdTableMeal(meal, dayKey: todayKey)
        householdTableKeeping.keep(cook)
    }

    // MARK: - The line

    /// Where the dish of a meal stands, for its strip; `nil` for a meal that has nothing to do with the table.
    func householdTableLine(meal: UUID, type: MealType?) -> HouseholdTableLine? {
        // Read first: whoever draws this is drawn again when the table, or the cook, changes.
        let isOn = household.table.isOn
        guard let cook = householdTableKeeping.cook(meal), isOn, !cook.isSettling, let desk = householdTable, desk.table.othersAreIn else { return nil }
        return HouseholdTableLine(mealID: meal, isOn: desk.standing(of: meal) == .on, meal: type, isTooLong: cook.isTooLong)
    }

    /// The same for the finished cook of a recipe that isn't answered, on All done and on its card.
    func householdTableCookLine(recipe: UUID) -> HouseholdTableLine? {
        guard household.table.isOn else { return nil }
        let run = cookingRunState
        let dish = run?.recipeID == recipe && run?.isFinished == true ? run?.dishMealID : householdTableKeeping.cookWithoutSteps
        guard let dish, let cook = householdTableKeeping.cook(dish), cook.recipeID == recipe, cook.showsLine else { return nil }
        return householdTableLine(meal: dish, type: nil)
    }
}
