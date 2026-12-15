// HouseholdFridgeTestFixtures.swift
// Fernlet
//
// The tubs and people behind the fridge's DEBUG test scenes (`HouseholdFridgeTestScenes`): the approved drawings' samples (part
// 4d). Maple Street: Mike, Rae and Sam, and the person holding the device, whom the drawings call "You". It is twenty to one,
// lunch. And the kitchen that plays the store's part in a scene: Put away, Leftovers, Eat, Gone and Undo change the staged
// boards, in memory. DEBUG only.

#if DEBUG
import FernletDomainModel
import FernletHousehold
import Foundation

/// The drawings' fridge.
enum HouseholdFridgeFixtures {
    typealias Table = HouseholdTableFixtures

    /// The person holding the device, "You" in the drawings.
    static let me = HouseholdMemberID(unchecked: Data(repeating: 9, count: HouseholdMemberID.byteCount))

    /// Twenty to one today: lunch.
    static let now = Table.moment(daysAgo: 0, hour: 12, minute: 40)

    // MARK: - People

    private static func look(_ hex: String) -> CompanionAppearance {
        var look = CompanionAppearance.standard
        look.bodyCustomColorHex = hex
        return look
    }

    static let you = HouseholdTablePerson(member: me, name: "You", look: .standard, isMe: true)
    static let mike = HouseholdTablePerson(member: Table.mike, name: "Mike", look: .standard)
    static let rae = HouseholdTablePerson(member: Table.rae, name: "Rae", look: look("#C9808A"))
    static let sam = HouseholdTablePerson(member: Table.sam, name: "Sam", look: look("#EBB551"))

    // MARK: - Dishes

    /// A food whose macros are those of `grams`.
    private static func food(_ name: String, grams: Double, _ macros: (protein: Int, carbs: Int, fat: Int)) -> FoodItem {
        FoodItem(name: name, brandSource: "Custom ingredient", servingSize: grams, servingUnit: "g", macros: Macros(protein: macros.protein, carbs: macros.carbs, fat: macros.fat),
                 micronutrients: Micronutrients(), category: "custom ingredient", source: .manual, lastVerified: nil, tags: ["recipe", "custom"],
                 portions: [FoodPortion(amount: 1, unit: "each", gramWeight: grams)])
    }

    /// A recipe for four, one line of each food.
    private static func content(_ name: String, _ foods: [FoodItem], steps: [String] = []) -> HouseholdRecipeContent {
        let recipe = RecipeDefinition(name: name, servings: 4, ingredients: foods.map { RecipeIngredient(foodItemId: $0.id, quantity: 1, unit: "each") },
                                      notes: "", source: "manual", createdAt: now, updatedAt: now, steps: steps.isEmpty ? nil : steps.map { RecipeStep(text: $0) })
        return HouseholdRecipeContent(recipe: recipe, foods: foods)
    }

    static let stew = content("Beef stew", [food("Beef chuck", grams: 680, (180, 0, 60)), food("Carrots", grams: 300, (3, 30, 0))], steps: ["Brown the beef.", "Simmer for two hours."])
    static let rice = content("Fried rice", [food("Rice", grams: 600, (16, 170, 2)), food("Peas", grams: 150, (8, 20, 0))])
    static let milder = content("Turkey chili, milder", [food("Ground turkey", grams: 453, (88, 0, 40)), food("Kidney beans", grams: 425, (24, 80, 0))])
    /// A meal logged with no recipe: its name and one food.
    static let stirFry = content("Stir-fry", [food("Stir-fry", grams: 400, (30, 40, 12))])

    /// A tub of `cook`'s, cooked `daysAgo` at ten past six.
    static func tub(_ content: HouseholdRecipeContent, by cook: HouseholdTablePerson, daysAgo: Int, hour: Int = 18, minute: Int = 10) -> HouseholdFridgeTub {
        let key = HouseholdDishKey(owner: cook.member, item: HouseholdItemID(uuid: content.recipe.id))
        return HouseholdFridgeTub(key: key, cook: cook, content: content, cookedAt: Table.moment(daysAgo: daysAgo, hour: hour, minute: minute), yield: 4)
    }

    static let chili = tub(Table.chili, by: mike, daysAgo: 1)
    static let pesto = tub(Table.pesto, by: rae, daysAgo: 2, hour: 19, minute: 0)
    static let beef = tub(stew, by: rae, daysAgo: 3)
    static let soup = tub(Table.lentil, by: sam, daysAgo: 4, hour: 18, minute: 50)
    /// Your fried rice, kept as Mine.
    static let myRice: HouseholdFridgeTub = {
        var made = tub(rice, by: you, daysAgo: 0, hour: 11, minute: 50)
        (made.isPrivate, made.canShare) = (true, true)
        return made
    }()
    /// Rae's stir-fry from a meal with no recipe.
    static let raesStirFry: HouseholdFridgeTub = {
        var made = tub(stirFry, by: rae, daysAgo: 2)
        made.fromMeal = true
        return made
    }()

    // MARK: - The board

    /// Maple Street's fridge with these tubs in it.
    static func board(_ tubs: [HouseholdFridgeTub], catchUpIsOff: Bool = false) -> HouseholdFridgeBoard {
        HouseholdFridgeBoard(isOn: true, tubs: tubs, device: "iPhone", catchUpIsOff: catchUpIsOff)
    }

    /// The four of the drawing `f1`.
    static let four = [chili, pesto, beef, soup]

    /// Leftovers on your turkey chili, cooked today at ten past six.
    static func offer(asks: Bool = true, mineFirst: Bool = false, mineStaysOn: String? = nil) -> HouseholdLeftoversOffer {
        HouseholdLeftoversOffer(mealID: Table.chiliMeal, dish: "Turkey chili", cookedAt: Table.tenPastSix, asks: asks, mineFirst: mineFirst, mineStaysOn: mineStaysOn)
    }

    /// A serving of a tub's recipe, logged as `type`.
    static func meal(_ content: HouseholdRecipeContent, type: MealType) -> Meal? {
        var meal = MealBuilder.mealFromRecipe(content.recipe, mealType: type, foodItems: content.foods, servings: 1)
        meal?.loggedAmount = LoggedAmount(ChosenAmount.oneServing, of: AmountSubject(recipe: content.recipe))
        return meal
    }
}

/// Plays the store's part in a scene: every act changes the staged boards, as the household's desk would.
@MainActor
final class HouseholdFridgeSceneKitchen {
    private unowned let household: HouseholdState
    private var board: HouseholdFridgeBoard
    /// What Put away answers where the dish is in already; `nil`: it goes in.
    var alreadyBy: String?
    /// What Leftovers offers on every meal; `nil`: no button.
    var offer: HouseholdLeftoversOffer?
    /// What was done last, for a UI test to read.
    var said: (String) -> Void = { _ in }
    private var gone: [HouseholdDishKey: HouseholdFridgeTub] = [:]

    init(_ household: HouseholdState, board: HouseholdFridgeBoard) {
        self.household = household
        self.board = board
    }

    private func show() { household.showFridge(board) }

    /// Somebody else says a tub is gone while the person has it open.
    func take(_ key: HouseholdDishKey) {
        board.tubs.removeAll { $0.key == key }
        show()
    }

    /// The scene's actions.
    func actions() -> HouseholdFridgeActions {
        var actions = HouseholdFridgeActions.inert
        actions.putAway = { [self] key in
            if let alreadyBy { return .alreadyIn(by: alreadyBy) }
            guard let dish = household.table.table.dish(key) else { return .notNow }
            board.tubs.append(HouseholdFridgeTub(key: key, cook: HouseholdFridgeFixtures.you, content: dish.content, cookedAt: dish.cookedAt, yield: dish.yield))
            var table = household.table
            table.table.dishes.removeAll { $0.key == key }
            household.showTable(table)
            said("put away")
            show()
            return .into(key)
        }
        actions.leftoversOffer = { [self] _ in offer }
        actions.leftovers = { [self] _, isMine in
            said(isMine ? "mine" : "anyone's")
            return .into(HouseholdFridgeFixtures.chili.key)
        }
        actions.gone = { [self] key in
            guard let tub = board.tub(key) else { return false }
            gone[key] = tub
            take(key)
            said("gone")
            return true
        }
        actions.undo = { [self] undo in
            guard case .gone(let key) = undo, let tub = gone.removeValue(forKey: key) else {
                said("undone")
                return true
            }
            board.tubs.append(tub)
            said("back")
            show()
            return true
        }
        wireTubs(&actions)
        return actions
    }

    private func wireTubs(_ actions: inout HouseholdFridgeActions) {
        actions.makeAnyones = { [self] key in change(key) { ($0.isPrivate, $0.canShare, $0.canKeep) = (false, false, true) } }
        actions.makeMine = { [self] key in change(key) { ($0.isPrivate, $0.canShare, $0.canKeep) = (true, true, false) } }
        actions.eat = { [self] helping, _ in
            said("ate \(AmountText.text(helping.amount.choice)) \(helping.meal.rawValue)")
            _ = change(helping.key) { $0.hadSome = true }
        }
        actions.addIngredients = { [self] _ in said("added to the list") }
        actions.turnOnCatchUp = { [self] in
            board.catchUpIsOff = false
            show()
            return true
        }
    }

    private func change(_ key: HouseholdDishKey, _ edit: (inout HouseholdFridgeTub) -> Void) -> Bool {
        guard let index = board.tubs.firstIndex(where: { $0.key == key }) else { return false }
        edit(&board.tubs[index])
        show()
        return true
    }
}
#endif
