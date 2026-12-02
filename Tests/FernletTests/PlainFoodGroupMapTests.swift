// PlainFoodGroupMapTests.swift
// FernletTests
//
// Richer scoring, the food score's variety part: the map from a catalog food's category to one of
// the six plain food groups (`PlainFoodGroupMap`), and the stamp it leaves on each food of a logged
// meal (`MealComponentSnapshot.foodGroup`). The expected groups below are written out by hand from
// the owner's rules (2026-12-01), never read back from the map.

import Foundation
import Testing
import FernletDomainModel
@testable import FoodCatalog
@testable import Fernlet

@MainActor
struct PlainFoodGroupMapTests {

    /// One category and the group it must have, nil for none.
    typealias Row = (category: String, group: PlainFoodGroup?)

    /// The group of a plainly named food in `category`.
    private func group(_ category: String, name: String = "Test food") -> PlainFoodGroup? {
        PlainFoodGroupMap.group(forCategory: category, name: name)
    }

    private func expectRows(_ rows: [Row]) {
        for row in rows {
            #expect(group(row.category) == row.group, "\(row.category)")
        }
    }

    // MARK: - The tokens

    @Test func theSixTokensAreFrozen() {
        #expect(PlainFoodGroup.allCases.map(\.rawValue)
            == ["vegetables", "fruit", "grains", "proteinFoods", "dairy", "beansAndNuts"])
    }

    // MARK: - SR Legacy's 25 food groups

    /// Every SR Legacy food group. "Dairy and Egg Products" is read here with a name that is not an
    /// egg; the egg rule has its own test.
    static let srLegacyRows: [Row] = [
        ("American Indian/Alaska Native Foods", nil),
        ("Baby Foods", nil),
        ("Baked Products", .grains),
        ("Beef Products", .proteinFoods),
        ("Beverages", nil),
        ("Breakfast Cereals", .grains),
        ("Cereal Grains and Pasta", .grains),
        ("Dairy and Egg Products", .dairy),
        ("Fast Foods", nil),
        ("Fats and Oils", nil),
        ("Finfish and Shellfish Products", .proteinFoods),
        ("Fruits and Fruit Juices", .fruit),
        ("Lamb, Veal, and Game Products", .proteinFoods),
        ("Legumes and Legume Products", .beansAndNuts),
        ("Meals, Entrees, and Side Dishes", nil),
        ("Nut and Seed Products", .beansAndNuts),
        ("Pork Products", .proteinFoods),
        ("Poultry Products", .proteinFoods),
        ("Restaurant Foods", nil),
        ("Sausages and Luncheon Meats", .proteinFoods),
        ("Snacks", nil),
        ("Soups, Sauces, and Gravies", nil),
        ("Spices and Herbs", nil),
        ("Sweets", nil),
        ("Vegetables and Vegetable Products", .vegetables)
    ]

    @Test func everySRLegacyFoodGroupHasItsGroup() {
        #expect(Self.srLegacyRows.count == 25)
        #expect(Set(Self.srLegacyRows.map(\.category)) == BundledRowCorrection.srLegacyFoodGroups)
        expectRows(Self.srLegacyRows)
    }

    // MARK: - Branded aisles, survey categories, Canadian groups

    @Test func brandedAislesHaveTheirGroups() {
        expectRows([
            ("Canned Vegetables", .vegetables),
            ("Frozen Vegetables", .vegetables),
            ("Tomatoes", .vegetables),
            ("Vegetables - Prepared/Processed", .vegetables),
            ("Canned Fruit", .fruit),
            ("Frozen Fruit & Fruit Juice Concentrates", .fruit),
            ("Fruit - Prepared/Processed (Shelf Stable)", .fruit),
            ("Breads & Buns", .grains),
            ("Cereal", .grains),
            ("Rice", .grains),
            ("Pasta by Shape & Type", .grains),
            ("Crackers & Biscotti", .grains),
            ("Flours & Corn Meal", .grains),
            ("Canned Tuna", .proteinFoods),
            ("Eggs & Egg Substitutes", .proteinFoods),
            ("Poultry, Chicken & Turkey", .proteinFoods),
            ("Sausages, Hotdogs & Brats", .proteinFoods),
            ("Pepperoni, Salami & Cold Cuts", .proteinFoods),
            ("Frozen Fish & Seafood", .proteinFoods),
            ("Vegetarian Frozen Meats", .proteinFoods),
            ("Cheese", .dairy),
            ("Milk", .dairy),
            ("Yogurt", .dairy),
            ("Plant Based Milk", .dairy),
            ("Yogurt/Yogurt Substitutes (Perishable)", .dairy),
            ("Canned & Bottled Beans", .beansAndNuts),
            ("Nut & Seed Butters", .beansAndNuts),
            ("Vegetable and Lentil Mixes", .beansAndNuts),
            ("Nuts/Seeds - Unprepared/Unprocessed (In Shell)", .beansAndNuts)
        ])
    }

    @Test func brandedAislesWithNoGroup() {
        expectRows([
            ("Chips, Pretzels & Snacks", nil),
            ("French Fries, Potatoes & Onion Rings", nil),
            ("Candy", nil),
            ("Chocolate", nil),
            ("Cookies & Biscuits", nil),
            ("Cakes, Cupcakes, Snack Cakes", nil),
            ("Croissants, Sweet Rolls, Muffins & Other Pastries", nil),
            ("Ice Cream & Frozen Yogurt", nil),
            ("Jam, Jelly & Fruit Spreads", nil),
            ("Soda", nil),
            ("Water", nil),
            ("Plant Based Water", nil),
            ("Coffee", nil),
            ("Alcohol", nil),
            ("Butter & Spread", nil),
            ("Cream", nil),
            ("Vegetable & Cooking Oils", nil),
            ("Canned Soup", nil),
            ("Dips & Salsa", nil),
            ("Prepared Pasta & Pizza Sauces", nil),
            ("Ketchup, Mustard, BBQ & Cheese Sauce", nil),
            ("Herbs & Spices", nil),
            ("Snack, Energy & Granola Bars", nil),
            ("Popcorn (Shelf Stable)", nil),
            ("Baby/Infant - Foods/Beverages", nil),
            ("Vitamins", nil),
            ("Branded", nil),
            ("Other", nil)
        ])
    }

    @Test func surveyCategoriesHaveTheirGroups() {
        expectRows([
            ("Survey (FNDDS) - Broccoli", .vegetables),
            ("Survey (FNDDS) - Other dark green vegetables", .vegetables),
            ("Survey (FNDDS) - White potatoes, baked or boiled", .vegetables),
            ("Survey (FNDDS) - Tomatoes", .vegetables),
            ("Survey (FNDDS) - Vegetable juice", .vegetables),
            ("Survey (FNDDS) - Apples", .fruit),
            ("Survey (FNDDS) - Citrus juice", .fruit),
            ("Survey (FNDDS) - Dried fruits", .fruit),
            ("Survey (FNDDS) - Rice", .grains),
            ("Survey (FNDDS) - Yeast breads", .grains),
            ("Survey (FNDDS) - Oatmeal", .grains),
            ("Survey (FNDDS) - Tortillas", .grains),
            ("Survey (FNDDS) - Ready-to-eat cereal, lower sugar (=<21.2g/100g)", .grains),
            ("Survey (FNDDS) - Ready-to-eat cereal, higher sugar (>21.2g/100g)", .grains),
            ("Survey (FNDDS) - Eggs and omelets", .proteinFoods),
            ("Survey (FNDDS) - Chicken, whole pieces", .proteinFoods),
            ("Survey (FNDDS) - Fish", .proteinFoods),
            ("Survey (FNDDS) - Ground beef", .proteinFoods),
            ("Survey (FNDDS) - Milk, whole", .dairy),
            ("Survey (FNDDS) - Flavored milk, lowfat", .dairy),
            ("Survey (FNDDS) - Cheese", .dairy),
            ("Survey (FNDDS) - Yogurt, Greek", .dairy),
            ("Survey (FNDDS) - Plant-based milk", .dairy),
            ("Survey (FNDDS) - Beans, peas, legumes", .beansAndNuts),
            ("Survey (FNDDS) - Nuts and seeds", .beansAndNuts),
            ("Survey (FNDDS) - Peanut butter", .beansAndNuts),
            ("Survey (FNDDS) - Soy and meat-alternative products", .beansAndNuts)
        ])
    }

    @Test func surveyCategoriesWithNoGroup() {
        expectRows([
            ("Survey (FNDDS) - French fries and other fried white potatoes", nil),
            ("Survey (FNDDS) - Fried vegetables", nil),
            ("Survey (FNDDS) - Potato chips", nil),
            ("Survey (FNDDS) - Popcorn", nil),
            ("Survey (FNDDS) - Fruit drinks", nil),
            ("Survey (FNDDS) - Soft drinks", nil),
            ("Survey (FNDDS) - Coffee", nil),
            ("Survey (FNDDS) - Wine", nil),
            ("Survey (FNDDS) - Cookies and brownies", nil),
            ("Survey (FNDDS) - Ice cream and frozen dairy desserts", nil),
            ("Survey (FNDDS) - Milk shakes and other dairy drinks", nil),
            ("Survey (FNDDS) - Cream cheese, sour cream, whipped cream", nil),
            ("Survey (FNDDS) - Butter and animal fats", nil),
            ("Survey (FNDDS) - Pasta sauces, tomato-based", nil),
            ("Survey (FNDDS) - Baby food: fruit", nil),
            ("Survey (FNDDS) - Baby juice", nil),
            ("Survey (FNDDS) - Human milk", nil),
            ("Survey (FNDDS) - Not included in a food category", nil)
        ])
    }

    @Test func canadianGroupsHaveTheirGroups() {
        expectRows([
            ("Babyfoods", nil),
            ("Baked Products", .grains),
            ("Beef Products", .proteinFoods),
            ("Beverages", nil),
            ("Breakfast cereals", .grains),
            ("Cereals, Grains and Pasta", .grains),
            ("Dairy and Egg Products", .dairy),
            ("Fast Foods", nil),
            ("Fats and Oils", nil),
            ("Finfish and Shellfish Products", .proteinFoods),
            ("Fruits and fruit juices", .fruit),
            ("Lamb, Veal and Game", .proteinFoods),
            ("Legumes and Legume Products", .beansAndNuts),
            ("Mixed Dishes", nil),
            ("Nuts and Seeds", .beansAndNuts),
            ("Pork Products", .proteinFoods),
            ("Poultry Products", .proteinFoods),
            ("Sausages and Luncheon meats", .proteinFoods),
            ("Snacks", nil),
            ("Soups, Sauces and Gravies", nil),
            ("Spices and Herbs", nil),
            ("Sweets", nil),
            ("Vegetables and Vegetable Products", .vegetables)
        ])
    }

    // MARK: - No group

    @Test func aMixedDishHasNoGroup() {
        expectRows([
            ("Mixed Dishes", nil),
            ("Fast Foods", nil),
            ("Restaurant Foods", nil),
            ("Meals, Entrees, and Side Dishes", nil),
            ("Pizza", nil),
            ("Frozen Dinners & Entrees", nil),
            ("Prepared Subs & Sandwiches", nil),
            ("Pasta Dinners", nil),
            ("Flavored Rice Dishes", nil),
            ("Chili & Stew", nil),
            ("Sushi", nil),
            ("Vegetable Based Products / Meals", nil),
            ("Survey (FNDDS) - Burgers", nil),
            ("Survey (FNDDS) - Pizza", nil),
            ("Survey (FNDDS) - Meat mixed dishes", nil),
            ("Survey (FNDDS) - Rice mixed dishes", nil),
            ("Survey (FNDDS) - Vegetable dishes", nil),
            ("Survey (FNDDS) - Bean, pea, legume dishes", nil),
            ("Survey (FNDDS) - Macaroni and cheese", nil),
            ("Survey (FNDDS) - Peanut butter and jelly sandwiches", nil),
            ("Survey (FNDDS) - Egg/breakfast sandwiches", nil),
            ("Survey (FNDDS) - Burritos and tacos", nil),
            ("Survey (FNDDS) - Soups, broth-based", nil)
        ])
    }

    @Test func aFoodThatIsNotFromACatalogHasNoGroup() {
        expectRows([
            ("custom ingredient", nil),
            ("packaged product", nil),
            ("web product", nil),
            ("recipe ingredient", nil),
            ("", nil),
            ("   ", nil),
            ("Survey (FNDDS)", nil),
            ("A category no catalog has", nil)
        ])
        // The made-up categories keep no group whatever the food is called.
        #expect(group("custom ingredient", name: "Milk, whole") == nil)
        #expect(group("web product", name: "Egg, whole, raw") == nil)
    }

    // MARK: - Categories decided by the food's name

    @Test func anEggInDairyAndEggProductsIsAProteinFood() {
        let category = "Dairy and Egg Products"
        #expect(group(category, name: "Egg, whole, raw, fresh") == .proteinFoods)
        #expect(group(category, name: "egg, white, dried") == .proteinFoods)
        #expect(group(category, name: "EGG SUBSTITUTE, POWDER") == .proteinFoods)
        #expect(group(category, name: "Eggs, Grade A, Large, egg whole") == .proteinFoods)
        #expect(group(category, name: "Egg, chicken, whole, cooked, fried") == .proteinFoods)
        #expect(group(category, name: "Milk, whole, 3.25% milkfat") == .dairy)
        #expect(group(category, name: "Cheese, cheddar") == .dairy)
        #expect(group(category, name: "Yogurt, plain, whole milk") == .dairy)
        #expect(group(category, name: "Butter, salted") == .dairy)
        #expect(group(category, name: "Eggnog") == .dairy)
        #expect(group(category, name: "") == .dairy)
        #expect(group("dairy and egg products", name: "Egg, yolk, raw, fresh") == .proteinFoods)
        // The rule belongs to this one category: an egg word elsewhere changes nothing.
        #expect(group("Vegetables and Vegetable Products", name: "Eggplant, raw") == .vegetables)
        #expect(group("Baked Products", name: "Egg bread") == .grains)
    }

    @Test func theProduceAisleIsReadByName() {
        let category = "Pre-Packaged Fruit & Vegetables"
        #expect(group(category, name: "Gala Apples") == .fruit)
        #expect(group(category, name: "Watermelon Chunks") == .fruit)
        #expect(group(category, name: "Organic Blueberries") == .fruit)
        #expect(group(category, name: "Fruit Salad") == .fruit)
        #expect(group(category, name: "Russet Potatoes") == .vegetables)
        #expect(group(category, name: "Cherry Tomatoes") == .vegetables)
        #expect(group(category, name: "Orange Bell Peppers") == .vegetables)
        #expect(group(category, name: "Asparagus Spears") == .vegetables)
        #expect(group(category, name: "Baby Bok Choy") == .vegetables)
    }

    @Test func theNutAndPopcornAisleIsReadByName() {
        let category = "Popcorn, Peanuts, Seeds & Related Snacks"
        #expect(group(category, name: "Roasted & Salted Almonds") == .beansAndNuts)
        #expect(group(category, name: "Sunflower Seeds") == .beansAndNuts)
        #expect(group(category, name: "Mixed Nuts") == .beansAndNuts)
        #expect(group(category, name: "Kettle Corn, Sweet & Salty") == nil)
        #expect(group(category, name: "Movie Theater Popcorn, Butter") == nil)
        #expect(group(category, name: "Peanut Caramel Popcorn") == nil)
        #expect(group(category, name: "Yogurt Pretzels") == nil)
    }

    @Test func theJuiceAisleIsReadByName() {
        let category = "Fruit & Vegetable Juice, Nectars & Fruit Drinks"
        #expect(group(category, name: "100% Orange Juice") == .fruit)
        #expect(group(category, name: "Apple Juice From Concentrate") == .fruit)
        #expect(group(category, name: "100% Juice, Tomato") == .vegetables)
        #expect(group(category, name: "Carrot Juice") == .vegetables)
        #expect(group(category, name: "Juice Drink Blend, Fruit Punch") == nil)
        #expect(group(category, name: "Cranberry Juice Cocktail") == nil)
        #expect(group(category, name: "Lemonade") == nil)
        #expect(group(category, name: "Aloe Vera Drink") == nil)
    }

    // MARK: - Matching

    @Test func theCategoryIsMatchedWhateverItsCaseAndSpacing() {
        #expect(group("  VEGETABLES AND VEGETABLE PRODUCTS  ") == .vegetables)
        #expect(group("vegetables and vegetable products") == .vegetables)
        #expect(group("Fruits  and\tFruit Juices\n") == .fruit)
        #expect(group("survey (fndds) - milk, whole") == .dairy)
        #expect(group(" Survey (FNDDS) -  Milk, whole ") == .dairy)
        #expect(group("SURVEY (FNDDS) - EGGS AND OMELETS") == .proteinFoods)
        // The source spells one aisle with a hyphen and with two spaces.
        #expect(group("Fish - Prepared/Processed") == .proteinFoods)
        #expect(group("Fish  Prepared/Processed") == .proteinFoods)
        #expect(group("Vegetables  Unprepared/Unprocessed (Frozen)") == .vegetables)
        #expect(group("Vegetables - Unprepared/Unprocessed (Shelf Stable)") == .vegetables)
        #expect(group("DAIRY AND EGG PRODUCTS ", name: "  Egg, whole, raw") == .proteinFoods)
    }

    @Test func noCategoryIsListedTwice() {
        let lists = [
            PlainFoodGroupMap.vegetableCategories, PlainFoodGroupMap.fruitCategories,
            PlainFoodGroupMap.grainCategories, PlainFoodGroupMap.proteinCategories,
            PlainFoodGroupMap.dairyCategories, PlainFoodGroupMap.beanAndNutCategories
        ]
        let keys = lists.flatMap { $0.map(PlainFoodGroupMap.normalized) }
        #expect(Set(keys).count == keys.count)
        #expect(PlainFoodGroupMap.groupByCategory.count == keys.count)
        #expect(Set(keys).isDisjoint(with: PlainFoodGroupMap.nameRules.keys))
        // A name rule's key is already in the form a category is matched in.
        for key in PlainFoodGroupMap.nameRules.keys {
            #expect(PlainFoodGroupMap.normalized(key) == key, "\(key)")
        }
    }

    // MARK: - A catalog food

    private func food(_ name: String, category: String) -> FoodItem {
        FoodItem(
            name: name,
            brandSource: nil,
            servingSize: 100,
            servingUnit: RecipeUnit.gram.rawValue,
            macros: Macros(protein: 8, carbs: 12, fat: 4),
            micronutrients: Micronutrients(),
            category: category,
            source: .usda,
            tags: []
        )
    }

    @Test func aFoodIsReadByItsCategoryAndItsName() {
        #expect(PlainFoodGroupMap.group(for: food("Egg, whole, raw", category: "Dairy and Egg Products")) == .proteinFoods)
        #expect(PlainFoodGroupMap.group(for: food("Milk, whole", category: "Dairy and Egg Products")) == .dairy)
        #expect(PlainFoodGroupMap.group(for: food("Lentils, raw", category: "Legumes and Legume Products")) == .beansAndNuts)
        #expect(PlainFoodGroupMap.group(for: food("Cheeseburger", category: "Survey (FNDDS) - Burgers")) == nil)
        #expect(PlainFoodGroupMap.group(for: food("My granola", category: "custom ingredient")) == nil)
    }

    // MARK: - The stamp on a logged food

    private func snapshot(group: PlainFoodGroup?) -> MealComponentSnapshot {
        MealComponentSnapshot(
            name: "Yogurt, plain",
            quantity: 1,
            unit: RecipeUnit.serving.rawValue,
            macros: Macros(protein: 9, carbs: 12, fat: 8),
            micronutrients: Micronutrients(),
            foodGroup: group
        )
    }

    /// The snapshot's stored JSON as a dictionary, so one key can be read or replaced.
    private func json(_ snapshot: MealComponentSnapshot) throws -> [String: Any] {
        let data = try JSONEncoder().encode(snapshot)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func decoded(_ json: [String: Any]) throws -> MealComponentSnapshot {
        let data = try JSONSerialization.data(withJSONObject: json)
        return try JSONDecoder().decode(MealComponentSnapshot.self, from: data)
    }

    @Test func theGroupRoundTripsUnderItsFrozenKey() throws {
        let stamped = snapshot(group: .dairy)
        #expect(stamped.foodGroupToken == "dairy")
        let stored = try json(stamped)
        #expect(stored["foodGroup"] as? String == "dairy")
        #expect(stored["foodGroupToken"] == nil)
        let back = try decoded(stored)
        #expect(back.foodGroup == .dairy)
        #expect(back == stamped)
        for group in PlainFoodGroup.allCases {
            let again = try decoded(json(snapshot(group: group)))
            #expect(again.foodGroup == group)
        }
    }

    @Test func anOldRowWithNoGroupDecodesAsNone() throws {
        let unstamped = snapshot(group: nil)
        let stored = try json(unstamped)
        #expect(stored["foodGroup"] == nil)
        let back = try decoded(stored)
        #expect(back.foodGroupToken == nil)
        #expect(back.foodGroup == nil)
        let saved = try json(back)
        #expect(saved["foodGroup"] == nil)
    }

    @Test func aTokenANewerBuildWroteSurvivesASave() throws {
        var stored = try json(snapshot(group: .dairy))
        stored["foodGroup"] = "seaVegetables"
        let back = try decoded(stored)
        #expect(back.foodGroup == nil)
        #expect(back.foodGroupToken == "seaVegetables")
        let saved = try json(back)
        #expect(saved["foodGroup"] as? String == "seaVegetables")
    }

    @Test func aGroupOfTheWrongTypeReadsAsNone() throws {
        var stored = try json(snapshot(group: .dairy))
        stored["foodGroup"] = 7
        let numbered = try decoded(stored)
        #expect(numbered.foodGroupToken == nil)
        #expect(numbered.foodGroup == nil)
        #expect(numbered.name == "Yogurt, plain")
        stored["foodGroup"] = ["dairy"]
        let listed = try decoded(stored)
        #expect(listed.foodGroupToken == nil)
        stored["foodGroup"] = NSNull()
        let nulled = try decoded(stored)
        #expect(nulled.foodGroupToken == nil)
    }

    // MARK: - Stamped when the meal is built

    @Test func mealBuilderStampsEachFoodsGroup() throws {
        let yogurt = food("Yogurt, plain, whole milk", category: "Dairy and Egg Products")
        let lentils = food("Lentils, cooked", category: "Legumes and Legume Products")
        let stew = food("Beef stew", category: "Survey (FNDDS) - Meat mixed dishes")
        let mine = food("My granola", category: "custom ingredient")
        let resolved: [(FoodSelectionIngredient, FoodItem)] = [yogurt, lentils, stew, mine].enumerated().map { index, item in
            (FoodSelectionIngredient(candidateId: index, foodName: item.name, quantity: 150,
                                     unit: RecipeUnit.gram.rawValue), item)
        }
        let snapshots = try #require(MealBuilder.componentSnapshots(for: resolved))
        #expect(snapshots.map(\.foodGroup) == [.dairy, .beansAndNuts, nil, nil])
        #expect(snapshots.map(\.foodGroupToken) == ["dairy", "beansAndNuts", nil, nil])
    }

    @Test func adjustingAMealKeepsTheStamp() throws {
        let yogurt = food("Yogurt, plain, whole milk", category: "Dairy and Egg Products")
        var added = try #require(MealComponentCorrectionInput.fresh(from: yogurt))
        #expect(added.snapshot.foodGroup == .dairy)
        added.quantity *= 2
        #expect(added.snapshot.foodGroup == .dairy)

        // A stored row keeps its token through the editor, a newer build's token included.
        var newer = snapshot(group: .dairy)
        newer.foodGroupToken = "seaVegetables"
        var edited = MealComponentCorrectionInput(snapshot: newer)
        edited.quantity = 3
        #expect(edited.snapshot.foodGroupToken == "seaVegetables")
        #expect(MealComponentCorrectionInput(snapshot: snapshot(group: nil)).snapshot.foodGroupToken == nil)

        // A row swapped for another food takes the new food's group, as Replace does.
        let lentils = food("Lentils, cooked", category: "Legumes and Legume Products")
        let swapped = try #require(MealComponentCorrectionInput.fresh(from: lentils))
        #expect(swapped.snapshot.foodGroup == .beansAndNuts)
        let custom = try #require(MealComponentCorrectionInput.fresh(from: food("My granola", category: "custom ingredient")))
        #expect(custom.snapshot.foodGroupToken == nil)
    }
}
