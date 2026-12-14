// HouseholdTableTestFixtures.swift
// Fernlet
//
// The dishes and people behind the shared table's DEBUG test scenes (`HouseholdTableTestScenes`): the approved drawings'
// samples. Maple Street: Mike, Rae and Sam; Mike holds the device but where the drawing says it is Rae's. It is a quarter to
// seven in the evening. And the kitchen that plays the store's part in a scene: it takes dishes off, clears and brings them
// back on the staged board, in memory. DEBUG only.

#if DEBUG
import FernletDomainModel
import FernletHousehold
import Foundation

/// The drawings' table.
enum HouseholdTableFixtures {
    static let mike = HouseholdTestScenes.mike, rae = HouseholdTestScenes.rae, sam = HouseholdTestScenes.sam

    /// A quarter to seven today: after both dishes were cooked.
    static let now = moment(daysAgo: 0, hour: 18, minute: 45)

    /// `hour`:`minute`, that many days ago.
    static func moment(daysAgo: Int, hour: Int, minute: Int) -> Date {
        let day = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    // MARK: - Dishes

    private static func food(_ name: String, _ unit: String, _ protein: Int, _ carbs: Int, _ fat: Int) -> FoodItem {
        FoodItem(name: name, brandSource: "Custom ingredient", servingSize: 1, servingUnit: unit, macros: Macros(protein: protein, carbs: carbs, fat: fat),
                 micronutrients: Micronutrients(), category: "custom ingredient", source: .manual, lastVerified: nil, tags: ["recipe", "custom"])
    }

    /// A recipe for four with its foods.
    private static func content(_ name: String, _ lines: [(food: FoodItem, quantity: Double)], steps: [String] = []) -> HouseholdRecipeContent {
        let recipe = RecipeDefinition(name: name, servings: 4, ingredients: lines.map { RecipeIngredient(foodItemId: $0.food.id, quantity: $0.quantity, unit: $0.food.servingUnit) },
                                      notes: "", source: "manual", createdAt: now, updatedAt: now, steps: steps.isEmpty ? nil : steps.map { RecipeStep(text: $0) })
        return HouseholdRecipeContent(recipe: recipe, foods: lines.map(\.food))
    }

    static let chili = content("Turkey chili", [(food("Ground turkey", "lb", 90, 0, 38), 1), (food("Kidney beans", "can", 22, 80, 2), 1), (food("Crushed tomatoes", "cup", 4, 16, 0), 2)],
                               steps: ["Brown the turkey, then add the beans and tomatoes.", "Simmer until thick."])
    static let bread = content("Garlic bread", [(food("Bread", "each", 40, 220, 10), 1), (food("Garlic", "each", 0, 1, 0), 3), (food("Butter", "tbsp", 0, 0, 12), 2)])
    static let pesto = content("Pesto pasta", [(food("Pasta", "g", 1, 4, 0), 40)]), lentil = content("Lentil soup", [(food("Lentils", "jar", 60, 120, 4), 1)])

    /// The meal the chili was cooked as.
    static let chiliMeal = UUID()

    /// A dish of `cook`'s.
    static func dish(_ content: HouseholdRecipeContent, by cook: HouseholdMemberID, at time: Date, on me: HouseholdMemberID = mike, said: HouseholdTableSaid = .nothing,
                     twice: HouseholdTableTwice? = nil) -> HouseholdTableDish {
        let item = HouseholdItemID(uuid: content.recipe.id)
        return HouseholdTableDish(key: HouseholdDishKey(owner: cook, item: item), isMine: cook == me, content: content, cookedAt: time, yield: 4, said: said, twice: twice)
    }

    static let tenPastSix = moment(daysAgo: 0, hour: 18, minute: 10), twentyPastSix = moment(daysAgo: 0, hour: 18, minute: 20)
    /// Mike's chili and Sam's bread, as Mike sees them: he had some of his own.
    static let myChili = dish(chili, by: mike, at: tenPastSix, said: .had), samsBread = dish(bread, by: sam, at: twentyPastSix)
    /// The same two, as Rae does.
    static let mikesChili = dish(chili, by: mike, at: tenPastSix, on: rae), breadToRae = dish(bread, by: sam, at: twentyPastSix, on: rae)
    /// Sam's bread in Mike's day from his iPhone and from his iPad.
    static let breadTwice = dish(bread, by: sam, at: twentyPastSix, said: .had, twice: HouseholdTableTwice(meals: [
        HouseholdTableMeal(id: UUID(), dayKey: "", servings: 1), HouseholdTableMeal(id: UUID(), dayKey: "", servings: 2)
    ]))

    // MARK: - The board

    private static func look(_ hex: String) -> CompanionAppearance {
        var look = CompanionAppearance.standard
        look.bodyCustomColorHex = hex
        return look
    }

    /// Everyone in Maple Street; `me` holds the device.
    static func people(_ me: HouseholdMemberID = mike) -> [HouseholdTablePerson] {
        [HouseholdTablePerson(member: rae, name: "Rae", look: look("#C9808A"), isMe: me == rae),
         HouseholdTablePerson(member: mike, name: "Mike", look: .standard, isMe: me == mike),
         HouseholdTablePerson(member: sam, name: "Sam", look: look("#EBB551"), isMe: me == sam)]
    }

    /// Maple Street's table with these dishes on it.
    static func board(_ dishes: [HouseholdTableDish], cleared: [HouseholdTableDish] = [], toAsk: [HouseholdTableDish] = [], me: HouseholdMemberID = mike,
                      sharing: HouseholdSharing = .mostMeals) -> HouseholdTableBoard {
        var board = HouseholdTableBoard()
        board.table = HouseholdTable(isIn: true, othersAreIn: true, isOn: true, dishes: dishes, cleared: cleared, toAsk: toAsk)
        board.isOn = true
        board.household = "Maple Street"
        board.people = people(me)
        board.device = "iPhone"
        board.sharing = sharing
        return board
    }

    /// Rae's table, which asks: Mike is here.
    static func asking(_ here: [String] = ["Mike"]) -> HouseholdTableBoard {
        var board = board([mikesChili, breadToRae], toAsk: [mikesChili, breadToRae], me: rae)
        board.isAsking = true
        board.hereNames = here
        return board
    }

    /// One serving of chili, logged for dinner.
    static func meal(servings: Double = 1) -> Meal? {
        var meal = MealBuilder.mealFromRecipe(chili.recipe, mealType: .dinner, foodItems: chili.foods, servings: servings)
        meal?.loggedAmount = LoggedAmount(ChosenAmount(quantity: servings, unit: .servings), of: AmountSubject(recipe: chili.recipe))
        return meal
    }
}

/// Plays the store's part in a scene: every act changes the staged board, as the household's desk would.
@MainActor
final class HouseholdTableSceneKitchen {
    private unowned let household: HouseholdState
    private var board: HouseholdTableBoard
    /// The dish the line is about; one that isn't on the table can be put on it.
    var lineDish: HouseholdTableDish?
    /// Whether All done has been up for a minute, or the card on Food may show its line.
    var showsCookLine = true
    /// What was done last, for a UI test to read.
    var said: (String) -> Void = { _ in }
    private var taken: [HouseholdDishKey: HouseholdTableDish] = [:]

    init(_ household: HouseholdState, board: HouseholdTableBoard) {
        self.household = household
        self.board = board
    }

    private func show() { household.showTable(board) }

    private func take(_ key: HouseholdDishKey, isEaten: Bool) -> Bool {
        guard let dish = board.table.dish(key) else { return false }
        taken[key] = dish
        board.table.dishes.removeAll { $0.key == key }
        if isEaten, !dish.isMine, dish.said == .nothing || dish.said == .later { board.table.cleared.append(dish) }
        said(isEaten ? "all eaten" : "taken off")
        show()
        return true
    }

    private func putBack(_ key: HouseholdDishKey) -> Bool {
        guard let dish = taken[key] ?? (lineDish?.key == key ? lineDish : nil) else { return false }
        board.table.cleared.removeAll { $0.key == key }
        board.table.dishes = (board.table.dishes + [dish]).sorted { $0.cookedAt < $1.cookedAt }
        said("put back")
        show()
        return true
    }

    /// Somebody else says a dish is all eaten while the person has it open.
    func clear(_ key: HouseholdDishKey) { _ = take(key, isEaten: true) }

    /// The scene's actions.
    func actions() -> HouseholdTableActions {
        var actions = HouseholdTableActions.inert
        // They hold on to the kitchen: nothing else does in a scene that stages the app itself.
        let household = household
        actions.line = { [self] meal, type in
            guard let lineDish else { return nil }
            return HouseholdTableLine(mealID: meal, isOn: household.table.table.dishes.contains { $0.key == lineDish.key }, meal: type)
        }
        actions.cookLine = { [self] _ in
            guard showsCookLine, let lineDish else { return nil }
            return HouseholdTableLine(mealID: HouseholdTableFixtures.chiliMeal, isOn: household.table.table.dishes.contains { $0.key == lineDish.key }, meal: nil)
        }
        actions.turn = { [self] line in
            guard let key = lineDish?.key else { return false }
            return line.isOn ? take(key, isEaten: false) : putBack(key)
        }
        actions.takeOff = { [self] in take($0, isEaten: false) }
        actions.allEaten = { [self] in take($0, isEaten: true) }
        actions.putBack = { [self] in putBack($0) }
        actions.report = { [self] in take($0, isEaten: false) }
        wireAnswers(&actions)
        return actions
    }

    private func wireAnswers(_ actions: inout HouseholdTableActions) {
        actions.keepBoth = { [self] key in replace(key, said: .had) }
        actions.removeMeal = { [self] meal in
            said("removed \(HouseholdTableWording.amount(meal))")
            for dish in board.table.dishes where dish.twice?.meals.contains(meal) == true { replace(dish.key, said: .had) }
        }
        actions.add = { [self] helpings, _ in
            said("added " + helpings.map { "\(AmountText.text($0.amount.choice)) \($0.meal.rawValue)" }.joined(separator: ", "))
            for helping in helpings { replace(helping.key, said: .had) }
        }
        actions.hadNone = { [self] keys in
            for key in keys { replace(key, said: .none) }
            said("none of \(keys.count)")
        }
        actions.notNow = { [self] in
            board.table.toAsk = []
            board.isAsking = false
            said("not now")
            show()
        }
        actions.turnOnCatchUp = { [self] in
            board.notice = nil
            show()
            return true
        }
    }

    /// The dish with an answer, and nothing left to ask of it.
    private func replace(_ key: HouseholdDishKey, said: HouseholdTableSaid) {
        func answered(_ dish: HouseholdTableDish) -> HouseholdTableDish {
            guard dish.key == key else { return dish }
            return HouseholdTableDish(key: key, isMine: dish.isMine, content: dish.content, cookedAt: dish.cookedAt, yield: dish.yield, said: said)
        }
        board.table.dishes = board.table.dishes.map { answered($0) }
        board.table.cleared.removeAll { $0.key == key }
        board.table.toAsk.removeAll { $0.key == key }
        if board.table.toAsk.isEmpty { board.isAsking = false }
        show()
    }
}
#endif
