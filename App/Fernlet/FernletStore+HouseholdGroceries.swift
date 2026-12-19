// FernletStore+HouseholdGroceries.swift
// Fernlet
//
// The household's groceries and this device (household step 3c), beside `FernletStore+HouseholdFoods.swift`: the desk while
// there is one, what the person's planner and recipe book offer it, the board the screens read and the actions they call.
//
// WHAT LEAVES THE PLANNER is only what the person adds: the sheet reads their own plan, here, and what a dinner needs goes on a
// list when they tap Add. The dinner's name goes with it only where the household has that recipe; the core holds to that
// whatever is asked of it here (`HouseholdReplica.putGrocery`), and to the household's own name for it.
//
// In a decoy, while everything is deleted and with no household open here there is no desk: the board is empty, the recipe
// book's button is List and the planner's is Create shopping list, as ever. Households are switched on
// since 2026-12-17 (`HouseholdBuild.isSwitchedOn`).

import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FoodCatalog
import Foundation

extension FernletStore {
    /// The grocery lists at work here; `nil` with no household open, in a decoy, and while everything is deleted.
    var householdGroceries: HouseholdGroceryDesk? {
        duressSessionActive || deleteAllInProgress ? nil : householdRuntime?.groceries
    }

    // MARK: - The board

    /// Works the groceries' board out again. Nothing in a decoy, and not over a test scene.
    func refreshHouseholdGroceryBoard() {
        guard !household.isStaged else { return }
        guard let desk = householdGroceries, desk.shelf.isIn else {
            household.showGroceries(HouseholdGroceryBoard())
            return
        }
        let model = household.model
        var board = HouseholdGroceryBoard()
        board.shelf = desk.shelf
        board.carried = desk.carried
        board.lastCarried = desk.lastCarried
        board.sharing = model.sharing
        board.household = model.householdWord
        board.device = model.thisWord
        board.otherDevice = model.myDevices.first { !$0.isThisDevice }.map { HouseholdPageCopy.deviceWord($0.kind) }
        board.syncIsOff = !StoragePreferencesStore.currentPreferences().iCloudSyncEnabled
        board.syncNoteWasRead = household.marks.isClosed(HouseholdLineMarks.groceriesSyncNoteID)
        board.notice = HouseholdGroceryBoard.notice(of: model.notices, shelf: desk.shelf)
        board.isPaused = model.recipeWait == .paused
        household.showGroceries(board)
    }

    /// The lines of the person's own list for their data export, or `nil` for none. There is no desk in a decoy and while everything
    /// is deleted, so neither can write one; ``FernletDataExport/justYouList`` says what is in it.
    func justYouLinesToExport() -> [String]? {
        guard let shelf = householdGroceries?.shelf else { return nil }
        let lines = HouseholdGroceryWording.justYouLines(shelf)
        return lines.isEmpty ? nil : lines.map { HouseholdGroceryWording.asText($0) }
    }

    // MARK: - Dinners

    /// What the person has planned in the planner's week with `shown` in it, every meal of it, and how many dinners are left out
    /// because their recipe, or one that it uses, isn't on this device. This week, also with `nil`, is from today on; any other
    /// is whole. It is a day and not a count of weeks: the planner may have been open since before the week turned.
    func householdGroceryWeek(_ shown: Date? = nil, now: Date = Date(), calendar: Calendar = .current) -> HouseholdGroceryWeek {
        let today = calendar.startOfDay(for: now)
        guard householdGroceries != nil, let days = HouseholdGroceryWeek.interval(of: shown ?? now, calendar: calendar) else { return HouseholdGroceryWeek() }
        let first = days.start <= today && today < days.end ? today : days.start
        let recipes = Dictionary(recipesToPlan.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var week = HouseholdGroceryWeek(), keys: [String] = []
        // R2: bounded by the days of one week.
        for later in 0 ..< 7 {
            guard let day = calendar.date(byAdding: .day, value: later, to: first), day < days.end else { break }
            let key = FernletDate.dayKey(for: day)
            keys.append(key)
            // R2: bounded by the meals of one day.
            for dinner in plannedDinners(on: key) where dinner.isOnThisDevice {
                guard let recipe = recipes[dinner.id] else { continue }
                if householdGroceryNeeds(recipe.id)?.isWhole == true {
                    week.dinners.append(householdGroceryChoice(recipe, id: "\(key)/\(dinner.id.uuidString)", things: householdGroceryCount(recipe, known: Set(recipes.keys)),
                                                               day: day, meal: dinner.entry.mealType))
                } else {
                    week.missing += 1
                }
            }
        }
        week.missing += missingDinnerCount(on: keys)
        return week
    }

    /// Every recipe of the person's book and of the household, by name: Pick another recipe.
    func householdGroceryRecipes() -> [HouseholdGroceryChoice] {
        guard householdGroceries != nil else { return [] }
        let recipes = recipesToPlan, known = Set(recipes.map(\.id))
        return recipes.map { householdGroceryChoice($0, id: "book/\($0.id.uuidString)", things: householdGroceryCount($0, known: known)) }
    }

    /// How many things a recipe of the book needs. Only one that uses another is worked out for it: the list is made of every
    /// recipe there is.
    private func householdGroceryCount(_ recipe: RecipeDefinition, known: Set<UUID>) -> Int {
        if let lines = recipe.webImport?.ingredientLines, !lines.isEmpty { return lines.count }
        let used = Set(recipe.ingredients.map(\.foodItemId))
        let usesAnother = !used.isDisjoint(with: known) || recipe.ingredients.contains { $0.householdRecipeName != nil }
            || household.recipes.resolved(recipe.id)?.content.blocks.isEmpty == false
        return usesAnother ? householdGroceryNeeds(recipe.id)?.things.count ?? used.count : used.count
    }

    private func householdGroceryChoice(_ recipe: RecipeDefinition, id: String, things: Int, day: Date? = nil, meal: MealType? = nil) -> HouseholdGroceryChoice {
        HouseholdGroceryChoice(id: id, recipe: recipe.id, name: recipe.name, day: day, meal: meal, things: things,
                               cookFor: RecipeScaling.isScalable(recipe) ? RecipeScaling.clampedYield(recipe.servings) : nil,
                               alreadyOn: householdGroceries?.shelf.dinner(householdRecipeItem(recipe.id).item))
    }

    /// The item a recipe has in the household, or would have, and whether it is in it.
    private func householdRecipeItem(_ id: UUID) -> (item: HouseholdItemID, isShared: Bool) {
        guard let desk = householdRecipes else { return (HouseholdItemID(uuid: id), false) }
        if let shown = desk.resolver?.recipe(id), let key = shown.key, key.author != desk.shelf.me { return (key.item, true) }
        return (desk.shelf.item(ofBook: id), desk.isShared(id))
    }

    /// What a recipe needs, cooked for `yield`, with what the recipes it uses need; `nil` for one that isn't on this device.
    private func householdGroceryNeeds(_ id: UUID, yield: Int? = nil) -> HouseholdGroceryThings.Needs? {
        let things = HouseholdGroceryThings(foods: { self.foodCatalog.items(ids: $0) }, recipe: { self.recipeShown($0)?.content })
        return recipeShown(id).map { things.needs(of: $0.content, yield: yield) }
    }

    /// Puts what these dinners need on the lists, each an adding of its own, as the household's setting says: all of them, or none.
    /// Refused too where one can't be worked out whole any more: the household may have changed while the sheet was open.
    func addToHouseholdGroceries(_ picks: [HouseholdGroceryPick]) -> HouseholdGroceryChange {
        guard let desk = householdGroceries else { return .done }
        var dinners: [[HouseholdGroceryNew]] = []
        // R2: bounded by the cards of one sheet.
        for pick in picks {
            guard let recipe = recipeShown(pick.recipe)?.recipe, let needs = householdGroceryNeeds(pick.recipe, yield: pick.cookFor), needs.isWhole else { return .refused }
            let (item, isShared) = householdRecipeItem(pick.recipe)
            let cookFor = RecipeScaling.isScalable(recipe) ? RecipeScaling.clampedYield(pick.cookFor ?? recipe.servings) : nil
            let dinner = HouseholdGroceryNew.Dinner(recipeBookID: pick.recipe, recipeItem: item, name: recipe.name, cookFor: cookFor, isShared: isShared)
            dinners.append(needs.things.map { HouseholdGroceryNew(name: $0.name, amount: $0.amount, matchNames: $0.matchNames, dinner: dinner) })
        }
        return desk.add(dinners: dinners, usesBasics: household.model.sharing == .basics)
    }

    // MARK: - Actions

    /// What the groceries screens can do, over this store. Each asks for the desk when it is called: without one it does nothing.
    func makeHouseholdGroceryActions() -> HouseholdGroceryActions {
        var actions = HouseholdGroceryActions.inert
        actions.pageOpened = { [weak self] in
            self?.householdGroceries?.pageOpened()
            self?.householdScreenOpened()
        }
        actions.pageClosed = { [weak self] in
            self?.householdRuntime?.groceries?.leftPage()
            self?.householdScreenClosed()
        }
        actions.refresh = { [weak self] in await self?.householdPulledDown() }
        actions.week = { [weak self] in self?.householdGroceryWeek($0) ?? HouseholdGroceryWeek() }
        actions.recipes = { [weak self] in self?.householdGroceryRecipes() ?? [] }
        actions.add = { [weak self] in self?.addToHouseholdGroceries($0) ?? .done }
        actions.isWhole = { [weak self] id in self.map { $0.householdGroceryNeeds(id)?.isWhole == true } ?? true }
        actions.addTyped = { [weak self] thing, list in self?.householdGroceries?.addTyped(thing.name, amount: thing.amount, to: list) ?? .done }
        actions.isBasic = { [weak self] names in self?.householdGroceries?.matchesBasic(names) ?? false }
        wireHouseholdGroceryLines(&actions)
        return actions
    }

    private func wireHouseholdGroceryLines(_ actions: inout HouseholdGroceryActions) {
        actions.tick = { [weak self] in self?.householdGroceries?.setTicked($0, true) }
        actions.putBack = { [weak self] in self?.householdGroceries?.putBack($0) }
        actions.move = { [weak self] in self?.householdGroceries?.move($0) ?? .done }
        actions.remove = { [weak self] in self?.householdGroceries?.remove($0) }
        actions.save = { [weak self] line, edit in self?.householdGroceries?.change(line, to: edit) ?? .done }
        actions.putBackWithChange = { [weak self] line, edit in self?.householdGroceries?.putBack(line, with: edit) ?? .done }
        actions.carryIn = { [weak self] list, lines in self?.householdGroceries?.carryIn(list, lines) }
        actions.addBasic = { [weak self] in self?.householdGroceries?.addBasic($0) }
        actions.removeBasic = { [weak self] in self?.householdGroceries?.removeBasic($0.id) }
        actions.readSyncNote = { [weak self] in
            guard let self, self.householdGroceries != nil else { return }
            self.household.closeLine(HouseholdLineMarks.groceriesSyncNoteID)
            self.refreshHouseholdGroceryBoard()
        }
    }
}
