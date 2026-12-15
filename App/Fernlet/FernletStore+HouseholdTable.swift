// FernletStore+HouseholdTable.swift
// Fernlet
//
// The household's shared table and this device (household step 3b), beside `FernletStore+HouseholdGroceries.swift`: the desk while
// there is one, the board the screens read, when the question "have some?" may show, and what a person does at the table. The
// cook's side, how a dish gets there, is `FernletStore+HouseholdTableCooking.swift`.
//
// WHAT IS ON THE TABLE passes from phone to phone; WHAT THIS PERSON HAD stays in their own days and their own drawer. The two
// meet only here, and only in this direction: a dish becomes a meal of this person's, and nothing is told to the cook.
//
// In a decoy, while everything is deleted, while the household is paused (age, another Apple Account) and with none open there is
// no desk: the board is off and every screen is as it is without a household. The same in a build that does not catch up in
// person (`FernletStore.householdCatchesUpInPerson`): the desk is made over the radio's, and there is none.

import DiaryStore
import FernletConnections
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FernletSocial
import FernletUI
import Foundation
import ProximityKit
import StoreCore

extension FernletStore {
    /// The table at work here; `nil` wherever there is none (see the head of this file).
    var householdTable: HouseholdTableDesk? {
        guard householdGateInputs.mayRun, !household.carrierSaysAnotherAccount else { return nil }
        return householdRuntime?.table
    }

    // MARK: - Opening

    /// Makes the table's desk over what passes in person, once that is there.
    func openHouseholdTable(for runtime: HouseholdRuntime, over catchUp: HouseholdCatchUp) {
        guard let desk = runtime.openTable({ HouseholdTableDesk(today: catchUp.desk, session: $0, drawer: $1) }) else { return }
        desk.onChanged = { [weak self] in self?.refreshHouseholdTableBoard() }
        desk.onWrote = { [weak catchUp] in catchUp?.radio.changedHere() }
        catchUp.onTended = { [weak self] in
            self?.householdRuntime?.table?.householdChanged()
            self?.refreshHouseholdTableBoard()
        }
        catchUp.radio.onTroubleChanged = { [weak self] in self?.refreshHouseholdTableBoard() }
        householdTableKeeping.onAsked = { [weak self] in self?.refreshHouseholdTableBoard() }
    }

    // MARK: - The board

    /// Works the table's board out again, and does what waited for the table to be there. Nothing over a test scene.
    func refreshHouseholdTableBoard() {
        guard !household.isStaged else { return }
        guard let desk = householdTable, desk.table.isIn else {
            householdTableKeeping.stopAsking()
            household.showTable(HouseholdTableBoard())
            showHouseholdFridge(nil, people: household.table)
            return
        }
        tellTableOfMealsGone(desk)
        takeFinishedHouseholdCook(desk)
        followHouseholdAsking(desk)
        household.showTable(householdTableBoard(desk))
        showHouseholdFridge(desk, people: household.table)
    }

    private func householdTableBoard(_ desk: HouseholdTableDesk) -> HouseholdTableBoard {
        let model = household.model
        var board = HouseholdTableBoard()
        board.table = withTwiceWhereBothAreHere(desk.table)
        board.isOn = true
        board.household = model.householdWord
        // In one order on every device: the picture is everybody's.
        board.people = model.people.filter { !$0.isBlocked }.sorted { $0.member < $1.member }.map { person in
            HouseholdTablePerson(member: person.member, name: person.name, look: householdTableLook(person), isMe: person.isMe)
        }
        board.formerCooks = formerCooks(of: board.table, besides: model.people)
        board.device = model.thisWord
        board.sharing = model.sharing
        board.lineNotice = desk.table.isOn ? nil : .switchIsOff
        board.notice = householdTableNotice(desk)
        board.isAsking = householdTableKeeping.asking == .up
        board.hereNames = householdTableKeeping.here.compactMap { member in householdHousemates.first { $0.member == member }?.name }
        if !StoragePreferencesStore.currentPreferences().iCloudSyncEnabled {
            board.alsoAsking = model.myDevices.first { !$0.isThisDevice }.map { HouseholdPageCopy.deviceWord($0.kind) }
        }
        return board
    }

    /// The companion somebody is drawn as: one's own as it is, and a housemate's as the household page or their friend's card has it.
    private func householdTableLook(_ person: HouseholdPerson) -> CompanionAppearance? {
        if person.isMe { return settings.companionAppearance.forFriends }
        if let look = person.look { return look }
        // R2: bounded by the devices the roster ever held.
        for (key, member) in household.deviceOwners where member == person.member {
            if let look = cachedFriendState(fingerprint: IdentityService.fingerprint(of: key))?.appearance { return look }
        }
        return nil
    }

    /// The cooks of dishes that are still here who live here no more.
    private func formerCooks(of table: HouseholdTable, besides people: [HouseholdPerson]) -> [HouseholdTablePerson] {
        let known = Set(people.map(\.member))
        let gone = Set((table.dishes + table.cleared + table.toAsk).map(\.cook)).subtracting(known)
        return gone.sorted().map { HouseholdTablePerson(member: $0, name: household.memberNames[$0]) }
    }

    /// The one notice on the page: the switch first, since with it off nothing else is tried; then somebody near whom three
    /// catch-ups in a row failed with. Wi-Fi and the Local Network question are drawn and not told of: nothing says reliably how
    /// either stands.
    private func householdTableNotice(_ desk: HouseholdTableDesk) -> HouseholdTableNotice? {
        guard desk.table.isOn else { return .switchIsOff }
        let failing = (householdCatchUp?.radio.failedTalks ?? [:]).filter { $0.value >= 3 }.compactMap { household.deviceOwners[$0.key] }
        let blocked = Set(household.model.people.filter { $0.isBlocked || $0.isMe }.map(\.member))
        guard let person = failing.sorted().first(where: { !blocked.contains($0) }) else { return nil }
        return .cantCatchUp(household.memberNames[person] ?? AddressedCopy.plain(HouseholdPageCopy.someone))
    }

    /// The table with the question about two helpings only where both are in this device's days: until the other device's has
    /// arrived, or after either was deleted, "This is in your day twice" would not be true.
    private func withTwiceWhereBothAreHere(_ table: HouseholdTable) -> HouseholdTable {
        guard (table.dishes + table.cleared).contains(where: { $0.twice != nil }) else { return table }
        var table = table
        func checked(_ dish: HouseholdTableDish) -> HouseholdTableDish {
            guard let twice = dish.twice, !twice.meals.allSatisfy({ householdMealInDay($0) != nil }) else { return dish }
            return HouseholdTableDish(key: dish.key, isMine: dish.isMine, content: dish.content, cookedAt: dish.cookedAt, yield: dish.yield, said: dish.said)
        }
        table.dishes = table.dishes.map { checked($0) }
        // One that waits there only for that question waits for nothing now.
        table.cleared = table.cleared.map { checked($0) }.filter { $0.twice != nil || $0.said != .had }
        return table
    }

    private func householdMealInDay(_ meal: HouseholdTableMeal) -> Meal? {
        meal.dayKey.isEmpty ? nil : loadDay(for: meal.dayKey).meals.first { $0.id == meal.id }
    }

    // MARK: - Asking

    /// Whether the card that asks is up: there is something to ask, Fernlet is in front, nobody is cooking on it, and what this
    /// person's other devices know was read just before.
    private func followHouseholdAsking(_ desk: HouseholdTableDesk) {
        let keeping = householdTableKeeping
        guard !desk.table.toAsk.isEmpty, keeping.isInFront, cookingScreens.isEmpty else { return keeping.stopAsking() }
        switch keeping.asking {
        case .reading: return
        case .up: keeping.isAsking(about: desk.table.toAsk.map(\.key), here: householdMembersHere())
        case .no:
            keeping.beginAsking { [weak self] in
                await desk.readAnswersAgain()
                await desk.settled()
                guard let self, !desk.table.toAsk.isEmpty else { return false }
                // The dish comes a moment before the end of the catch-up that says who brought it.
                if self.householdMembersHere().isEmpty, self.householdCatchUp?.radio.isListening == true {
                    do { try await keeping.wait(1) } catch { return false }
                }
                return self.householdTable === desk && !desk.table.toAsk.isEmpty
            }
        }
    }

    /// Who may be named as here: people a catch-up was finished with who are still near, by an iPhone of theirs. An iPad often stays
    /// home without its person, and of a device that didn't say what it is nothing is known.
    private func householdMembersHere() -> [HouseholdMemberID] {
        guard let radio = householdCatchUp?.radio else { return [] }
        let named = Set(householdHousemates.filter { $0.name != nil }.map(\.member))
        return householdTableKeeping.metAndNear(radio.iPhonesHere).map(\.person).filter { named.contains($0) }
    }

    /// Whoever else lives here and isn't blocked: whom the card may name, also while it is up.
    private var householdHousemates: [HouseholdPerson] { household.model.people.filter { !$0.isMe && !$0.isBlocked } }

    /// Not now: none of what the card asked about is asked again, and all of it stays on the table's page.
    private func householdTableNotNow() {
        guard let desk = householdTable else { return }
        let asked = desk.table.toAsk.map(\.key)
        householdTableKeeping.stopAsking()
        desk.answer(asked, as: .later)
        household.showTable(householdTableBoard(desk))
        showHouseholdFridge(desk, people: household.table)
    }

    // MARK: - Having some

    /// Puts what this person had of these dishes into their days, from what the dishes themselves carry, and notes it for their
    /// other device. One log for `reporter`, whichever days it went to.
    func haveHouseholdDishes(_ helpings: [HouseholdTableHelping], reporter: MealLogReporter) {
        guard let desk = householdTable else { return }
        var days: [MealLogDay] = []
        // R2: bounded by the dishes of one sheet.
        for helping in helpings {
            guard let dish = desk.table.dish(helping.key), var meal = householdMeal(of: dish.content, as: helping.meal, amount: helping.amount) else { continue }
            meal.loggedAt = helping.time
            let day = FernletDate.dayKey(for: helping.time)
            diary.appendMeal(meal, date: day)
            // A past day's writing can fail: what isn't in a day is neither said nor marked.
            guard loadDay(for: day).meals.contains(where: { $0.id == meal.id }) else { continue }
            desk.had(helping.key, meal: HouseholdTableMeal(meal, dayKey: day), wasAsked: householdTableKeeping.askedAbout.contains(helping.key))
            householdHadAtTheTable(meal.id, of: dish)
            if let index = days.firstIndex(where: { $0.dayKey == day }) {
                days[index] = MealLogDay(dayKey: day, meals: days[index].meals + [meal])
            } else {
                days.append(MealLogDay(dayKey: day, meals: [meal]))
            }
        }
        reporter(days: days)
    }

    /// A meal from a recipe that isn't in the book, worked out from the foods that came with it. It names no cook and no recipe.
    func householdMeal(of content: HouseholdRecipeContent, as type: MealType, amount: LoggedAmount) -> Meal? {
        var meal = content.recipe.isWebImport
            ? SavedRecipeService.makeMeal(from: content.recipe, mealType: type, servings: amount.servings)
            : MealBuilder.mealFromRecipe(content.recipe, mealType: type, foodItems: content.foods, servings: amount.servings)
        meal?.loggedAmount = amount
        return meal
    }

    /// A meal went from this person's days, undone or deleted: the table hears of it, now or when there is one again. Any meal may
    /// be named; one from no dish is nothing to the table.
    func householdMealGone(_ id: UUID) {
        guard householdRuntime?.table != nil else { return }
        householdTableKeeping.change(id) { $0.logged = nil }
        guard let desk = householdTable else {
            householdTableKeeping.goneUnheard.insert(id)
            return
        }
        desk.mealUndone(id)
    }

    private func tellTableOfMealsGone(_ desk: HouseholdTableDesk) {
        let gone = householdTableKeeping.goneUnheard
        guard !gone.isEmpty else { return }
        householdTableKeeping.goneUnheard = []
        for id in gone.sorted(by: { $0.uuidString < $1.uuidString }) { desk.mealUndone(id) }
    }

    /// A meal of this person's got another amount: what they said of its dish says so too.
    func householdMealAdjusted(_ id: UUID, on dayKey: String) {
        guard let desk = householdTable, let meal = loadDay(for: dayKey).meals.first(where: { $0.id == id }) else { return }
        let had = HouseholdTableMeal(meal, dayKey: dayKey)
        householdTableKeeping.change(id) { if $0.logged != nil { $0.logged = had } }
        desk.mealAdjusted(had)
    }

    /// Takes one of two helpings out of the person's day; the other stays.
    private func removeHouseholdHelping(_ helping: HouseholdTableMeal) {
        guard householdTable != nil, let meal = householdMealInDay(helping), deleteMeal(meal, loggedTo: helping.dayKey) else { return FernletFeedback.system.play(.failed) }
    }

    /// Reports a dish: nothing is sent. Its cook is blocked as for every report of the household's, and so it stops showing.
    private func reportHouseholdDish(_ key: HouseholdDishKey) async -> Bool {
        guard householdTable != nil, await reportHouseholdMember(key.owner, reason: .other) else { return false }
        householdRuntime?.table?.householdChanged()
        await householdRuntime?.table?.settled()
        return true
    }

    // MARK: - Actions

    /// What the table's screens can do, over this store. Each asks for the desk when it is called: without one it does nothing.
    func makeHouseholdTableActions() -> HouseholdTableActions {
        var actions = HouseholdTableActions.inert
        actions.line = { [weak self] meal, type in self?.householdTableLine(meal: meal, type: type) }
        actions.cookLine = { [weak self] recipe in self?.householdTableCookLine(recipe: recipe) }
        actions.turn = { [weak self] line in await self?.turnHouseholdDish(line) ?? false }
        actions.takeOff = { [weak self] key in await self?.householdTable?.takeOff(key) ?? false }
        actions.allEaten = { [weak self] key in await self?.householdTable?.allEaten(key) ?? false }
        actions.putBack = { [weak self] key in await self?.householdTable?.putBack(key) ?? false }
        actions.keepBoth = { [weak self] key in self?.householdTable?.keepBoth(key) }
        actions.removeMeal = { [weak self] meal in self?.removeHouseholdHelping(meal) }
        actions.report = { [weak self] key in await self?.reportHouseholdDish(key) ?? false }
        actions.add = { [weak self] helpings, reporter in self?.haveHouseholdDishes(helpings, reporter: reporter) }
        actions.hadNone = { [weak self] keys in self?.householdTable?.answer(keys, as: .none) }
        actions.notNow = { [weak self] in self?.householdTableNotNow() }
        actions.pageOpened = { [weak self] in
            self?.refreshHouseholdTableBoard()
            self?.householdScreenOpened()
        }
        actions.turnOnCatchUp = { [weak self] in await self?.setHouseholdCatchUp(isOn: true) ?? false }
        return actions
    }
}

extension HouseholdTableMeal {
    /// What the drawer notes of a meal that was logged from a dish: how much, by servings or in words.
    init(_ meal: Meal, dayKey: String) {
        guard let amount = meal.loggedAmount else {
            self.init(id: meal.id, dayKey: dayKey, servings: 1)
            return
        }
        let isByServings = amount.unit == LoggedAmount.servingToken
        self.init(id: meal.id, dayKey: dayKey, servings: isByServings ? amount.quantity : nil, amount: isByServings ? nil : AmountText.text(amount.choice))
    }
}
