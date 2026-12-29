// FernletStore+HouseholdFridge.swift
// Fernlet
//
// The household's fridge and this device (household step 4d), beside `FernletStore+HouseholdTable.swift`: the board the fridge's
// screens read, Leftovers on a meal of the Food tray, and what a person does with a tub. The fridge has no desk of its own: it is
// the table's (`HouseholdTableDesk.fridge`), so it is there exactly where the table is, and its board is made every time the
// table's is (`refreshHouseholdTableBoard()`), after every refresh, catch-up and act.
//
// WHAT IS IN THE FRIDGE passes from phone to phone (a Mine tub only between this person's own devices); WHAT THIS PERSON HAD of
// a tub stays in their own days and their own drawer, as at the table.
//
// In a decoy, while everything is deleted, while the household is paused and with none open there is no desk: the board is off,
// Leftovers offers nothing, and every screen is as it is without a household.

import DiaryStore
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FernletUI
import FoodCatalog
import Foundation

/// What this device keeps in memory for the fridge, and nowhere else: which dish a meal of this person's was a helping of, so
/// that Leftovers on it says when that dish was cooked; and the tubs as they were last shown, so that a tub that went while its
/// Eat sheet was open can still be added. Emptied whenever the fridge is off (a decoy, no household).
@MainActor
final class HouseholdFridgeKeeping {
    /// The most of each kept; past it the oldest go. Nothing is lost: the drawer knows what was had, and the core finds the dish.
    static let most = 64

    /// A dish a meal was had of.
    struct Helping: Equatable {
        /// The dish.
        let key: HouseholdDishKey
        /// Its name.
        let name: String
        /// When it was cooked.
        let cookedAt: Date
    }

    /// The meals this person had of a dish, by the meal's id.
    private(set) var helpings: [UUID: Helping] = [:]
    /// The tubs as they were last shown, by dish.
    private(set) var tubs: [HouseholdDishKey: HouseholdRecipeContent] = [:]

    /// Notes that `meal` was had of a dish.
    func had(_ meal: UUID, of helping: Helping) {
        if helpings.count >= Self.most { helpings = [:] }
        helpings[meal] = helping
    }

    /// Notes the tubs that are shown now.
    func saw(_ shown: [HouseholdFridgeTub]) {
        if tubs.count + shown.count > Self.most { tubs = [:] }
        // R2: bounded by the tubs of one board.
        for tub in shown.prefix(Self.most) { tubs[tub.key] = tub.content }
    }

    /// Forgets everything: there is no fridge now.
    func forget() {
        (helpings, tubs) = ([:], [:])
    }
}

/// What stands in Log meal's helper row where Recent stood. Owner change 2026-12-15: in a household the Fridge takes Recent's place
/// (also with an empty fridge), and Recent is not shown; with no household, after the duress code, while paused, or with Catch up
/// in person off on this device, Recent is exactly today's.
nonisolated enum LogMealPastButton: Equatable, Sendable {
    /// The household's fridge.
    case fridge
    /// Today's Recent.
    case recent
    /// Neither: no fridge, and nothing recent.
    case none

    /// The one for this fridge board, and whether there are recent meals.
    static func pick(fridge: HouseholdFridgeBoard, hasRecentMeals: Bool) -> Self {
        if fridge.isOn, !fridge.catchUpIsOff { return .fridge }
        return hasRecentMeals ? .recent : .none
    }
}

extension FernletStore {
    // MARK: - The board

    /// Puts the fridge's board on the screens: empty where there is no table. Called wherever the table's board is put there.
    func showHouseholdFridge(_ desk: HouseholdTableDesk?, people table: HouseholdTableBoard) {
        guard let desk, table.isOn else {
            householdFridgeKeeping.forget()
            household.showFridge(HouseholdFridgeBoard())
            return
        }
        let board = householdFridgeBoard(desk.fridge, people: table)
        householdFridgeKeeping.saw(board.tubs)
        household.showFridge(board)
    }

    /// The fridge as the screens draw it: each tub with its cook as the table draws them. Never a tub of somebody who is blocked.
    func householdFridgeBoard(_ fridge: HouseholdFridge, people table: HouseholdTableBoard) -> HouseholdFridgeBoard {
        let blocked = Set(household.model.people.filter(\.isBlocked).map(\.member))
        var board = HouseholdFridgeBoard()
        board.isOn = true
        board.device = household.model.thisWord
        board.catchUpIsOff = !fridge.isOn
        // R2: bounded by the tubs a household keeps within 4 days.
        board.tubs = fridge.tubs.filter { !blocked.contains($0.cook) }.map { tub in
            var cook = table.people.first { $0.member == tub.cook } ?? table.formerCooks.first { $0.member == tub.cook }
                ?? HouseholdTablePerson(member: tub.cook, name: household.memberNames[tub.cook])
            cook.isMe = tub.isMine
            var shown = HouseholdFridgeTub(key: tub.key, cook: cook, content: tub.content, cookedAt: tub.cookedAt, yield: tub.yield)
            (shown.isPrivate, shown.hadSome, shown.fromMeal, shown.hasRecipe) = (tub.isPrivate, tub.said == .had, tub.fromMeal, tub.hasRecipe)
            (shown.canShare, shown.canKeep) = (tub.canShare, tub.canKeep)
            return shown
        }
        return board
    }

    // MARK: - Leftovers

    /// Leftovers on one of today's meals, as the tray's button asks; `nil` is no button: no fridge here, or a meal that can't be a
    /// tub. Read each time the tray draws: nothing is worked out but what the question says.
    func householdLeftoversOffer(_ meal: Meal) -> HouseholdLeftoversOffer? {
        guard household.fridge.isOn, let desk = householdTable, desk.table.isIn, !meal.shownName.isEmpty,
              let cookedAt = householdLeftoversCookedAt(meal) else { return nil }
        let model = household.model
        var offer = HouseholdLeftoversOffer(mealID: meal.id, dish: householdFridgeKeeping.helpings[meal.id]?.name ?? meal.shownName, cookedAt: cookedAt)
        offer.asks = desk.table.othersAreIn
        offer.mineFirst = model.sharing == .basics
        if !StoragePreferencesStore.currentPreferences().iCloudSyncEnabled, model.myDevices.contains(where: { !$0.isThisDevice }) {
            offer.mineStaysOn = model.thisWord
        }
        return offer
    }

    /// When the dish of a meal was cooked: the dish it was a helping of, the cook's own, or the meal itself. `nil` past its last day.
    private func householdLeftoversCookedAt(_ meal: Meal) -> Date? {
        let cookedAt = householdFridgeKeeping.helpings[meal.id]?.cookedAt ?? householdTableKeeping.cook(meal.id)?.cookedAt ?? meal.loggedAt
        return HouseholdFridgeWording.age(cookedAt, now: Date()) <= HouseholdFridgeBoard.lastDay ? cookedAt : nil
    }

    /// Leftovers, answered: the meal's dish goes in as Mine or as anyone's.
    func householdLeftovers(_ mealID: UUID, isMine: Bool) async -> HouseholdFridgePut {
        guard let desk = householdTable, let meal = day.meals.first(where: { $0.id == mealID }), let made = householdLeftoversMade(meal) else { return .notNow }
        let put = await desk.leftovers(mealID: mealID, content: made.content, cookedAt: made.cookedAt, fromMeal: made.fromMeal, mine: isMine, now: Date())
        refreshHouseholdTableBoard()
        return householdFridgePut(put)
    }

    /// What a meal's tub is made of where its dish has no row yet: the recipe as it was cooked, the book's recipe the meal names in
    /// full, or else a one-line recipe of the meal itself, which has no recipe page.
    func householdLeftoversMade(_ meal: Meal) -> (content: HouseholdRecipeContent, cookedAt: Date, fromMeal: Bool)? {
        if let cook = householdTableKeeping.cook(meal.id) { return (cook.content, cook.cookedAt ?? meal.loggedAt, false) }
        if meal.mealSource == .recipe, let pick = namedRecipePick(for: meal.name), !pick.isTied, pick.servings == 1 {
            return (householdDishContent(of: pick.recipe), meal.loggedAt, false)
        }
        return Self.householdOneLineRecipe(of: meal).map { ($0, meal.loggedAt, true) }
    }

    /// A meal as a recipe of one line: its name, and one food that is all of it, so that one serving of the tub is the meal as it
    /// was logged. `nil` for a meal without a name.
    nonisolated static func householdOneLineRecipe(of meal: Meal) -> HouseholdRecipeContent? {
        let name = meal.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let grams = 100.0
        // The category of a dish fixed as one food, whose fibre counts as the meal counted it: a meal logged before fibre was
        // 2 kcal a gram goes in with the calories it was logged with.
        let food = FoodItem(name: name, brandSource: "Custom ingredient", servingSize: grams, servingUnit: "g", macros: meal.macros,
                            micronutrients: meal.micronutrientSnapshot, category: RecipeFoodSync.frozenCategory, source: .manual, lastVerified: nil,
                            tags: ["recipe", "custom"])
        let recipe = RecipeDefinition(id: meal.id, name: name, servings: 1, ingredients: [RecipeIngredient(foodItemId: food.id, quantity: grams, unit: "g")],
                                      notes: "", source: "manual", createdAt: meal.loggedAt, updatedAt: meal.loggedAt, steps: nil)
        return HouseholdRecipeContent(recipe: recipe, foods: [food])
    }

    /// The core's answer, as the screens read it: who put it in by name.
    private func householdFridgePut(_ put: FernletHousehold.HouseholdFridgePut) -> HouseholdFridgePut {
        switch put {
        case .inFridge(let key): return .into(key)
        case .alreadyIn(by: nil): return .alreadyIn(by: nil)
        case .alreadyIn(by: let member?):
            return .alreadyIn(by: household.memberNames[member] ?? AddressedCopy.plain(HouseholdPageCopy.someone))
        case .notNow: return .notNow
        }
    }

    // MARK: - Eating

    /// Adds what this person had of a tub to their day, from what the tub carries, and notes that they had some. One log for
    /// `reporter`. A tub that went while the sheet was open is added all the same.
    func eatFromHouseholdFridge(_ helping: HouseholdTableHelping, reporter: MealLogReporter) {
        guard let desk = householdTable,
              let content = desk.fridge.tub(helping.key)?.content ?? householdFridgeKeeping.tubs[helping.key] ?? desk.table.dish(helping.key)?.content,
              var meal = householdMeal(of: content, as: helping.meal, amount: helping.amount) else { return FernletFeedback.system.play(.failed) }
        meal.loggedAt = helping.time
        let day = FernletDate.dayKey(for: helping.time)
        diary.appendMeal(meal, date: day)
        // A day's writing can fail: what isn't in a day is neither said nor marked.
        guard loadDay(for: day).meals.contains(where: { $0.id == meal.id }) else { return FernletFeedback.system.play(.failed) }
        let cookedAt = desk.fridge.tub(helping.key)?.cookedAt ?? helping.time
        householdFridgeKeeping.had(meal.id, of: HouseholdFridgeKeeping.Helping(key: helping.key, name: content.recipe.name, cookedAt: cookedAt))
        desk.had(helping.key, meal: HouseholdTableMeal(meal, dayKey: day), wasAsked: false)
        reporter(days: [MealLogDay(dayKey: day, meals: [meal])])
    }

    /// Notes which dish the meals of a helping at the table were had of, for Leftovers on them later.
    func householdHadAtTheTable(_ meal: UUID, of dish: HouseholdTableDish) {
        householdFridgeKeeping.had(meal, of: HouseholdFridgeKeeping.Helping(key: dish.key, name: dish.name, cookedAt: dish.cookedAt))
    }

    // MARK: - Its recipe

    /// Puts what a tub's recipe needs on the household's grocery list, as Add to list does for a dinner: one adding.
    func addHouseholdTubIngredients(_ key: HouseholdDishKey) {
        guard let desk = householdGroceries, let content = householdFridgeKeeping.tubs[key] ?? householdTable?.fridge.tub(key)?.content else { return }
        let id = content.recipe.id
        if recipeShown(id) != nil {
            _ = addToHouseholdGroceries([HouseholdGroceryPick(recipe: id, cookFor: nil)])
            return
        }
        let things = HouseholdGroceryThings(foods: { self.foodCatalog.items(ids: $0) }, recipe: { self.recipeShown($0)?.content })
        let needs = things.needs(of: content, yield: nil)
        guard needs.isWhole, !needs.things.isEmpty else { return }
        let dinner = HouseholdGroceryNew.Dinner(recipeBookID: id, recipeItem: HouseholdItemID(uuid: id), name: content.recipe.name, cookFor: nil, isShared: false)
        _ = desk.add(dinners: [needs.things.map { HouseholdGroceryNew(name: $0.name, amount: $0.amount, matchNames: $0.matchNames, dinner: dinner) }],
                     usesBasics: household.model.sharing == .basics)
    }

    // MARK: - Actions

    /// What the fridge's screens can do, over this store. Each asks for the desk when it is called: without one it does nothing.
    func makeHouseholdFridgeActions() -> HouseholdFridgeActions {
        var actions = HouseholdFridgeActions.inert
        actions.putAway = { [weak self] key in await self?.householdFridgeAct { await $0.putAway(key) } ?? .notNow }
        actions.leftoversOffer = { [weak self] meal in self?.householdLeftoversOffer(meal) }
        actions.leftovers = { [weak self] meal, isMine in await self?.householdLeftovers(meal, isMine: isMine) ?? .notNow }
        actions.gone = { [weak self] key in await self?.householdFridgeDid { await $0.tubGone(key) } ?? false }
        actions.undo = { [weak self] undo in await self?.undoHouseholdFridge(undo) ?? false }
        actions.makeAnyones = { [weak self] key in await self?.householdFridgeDid { await $0.makeAnyones(key) } ?? false }
        actions.makeMine = { [weak self] key in await self?.householdFridgeDid { await $0.makeMine(key) } ?? false }
        actions.eat = { [weak self] helping, reporter in self?.eatFromHouseholdFridge(helping, reporter: reporter) }
        actions.addIngredients = { [weak self] key in self?.addHouseholdTubIngredients(key) }
        actions.turnOnCatchUp = { [weak self] in await self?.setHouseholdCatchUp(isOn: true) ?? false }
        return actions
    }

    /// A strip's Undo, through the core's Undo of each.
    func undoHouseholdFridge(_ undo: HouseholdFridgeUndo) async -> Bool {
        switch undo {
        case .putAway(let key): return await householdFridgeDid { await $0.undoPutAway(key) }
        case .leftovers(let key): return await householdFridgeDid { await $0.undoLeftovers(key) }
        case .gone(let key): return await householdFridgeDid { await $0.tubBack(key) }
        }
    }

    /// Put away, or anything else that answers how it went in, and the boards made again.
    private func householdFridgeAct(_ act: (HouseholdTableDesk) async -> FernletHousehold.HouseholdFridgePut) async -> HouseholdFridgePut {
        guard let desk = householdTable else { return .notNow }
        let put = await act(desk)
        refreshHouseholdTableBoard()
        return householdFridgePut(put)
    }

    /// An act on a tub, and the boards made again.
    private func householdFridgeDid(_ act: (HouseholdTableDesk) async -> Bool) async -> Bool {
        guard let desk = householdTable else { return false }
        let done = await act(desk)
        refreshHouseholdTableBoard()
        return done
    }
}
