// PlainFoodGroupMap.swift
// FoodCatalog
//
// The map from a catalog food's category to one of the six plain food groups (owner's pick
// 2026-12-01, "variety by food groups"). The group is stamped on each food of a meal when the meal
// is logged (`MealComponentSnapshot.foodGroup`), so the food score never needs the catalog.

import Foundation
import FernletDomainModel

/// Decides which of the six plain food groups a catalog food belongs to, from its category.
///
/// `FoodItem.category` holds free English text from four sources: USDA SR Legacy's 25 food groups,
/// the branded aisles (FDC's `brandedFoodCategory`), the survey categories
/// ("Survey (FNDDS) - Milk, whole") and the Canadian Nutrient File's groups. Every category that has
/// a group is written out in one of the six lists below; a category in none of them has no group.
/// That covers drinks, sweets, snacks, fats and oils, soups, sauces, spices, alcohol, baby foods,
/// supplements, the made-up categories of foods that are not from a catalog ("custom ingredient",
/// "packaged product", "web product", "recipe ingredient"), any category this build has never seen,
/// and every mixed dish, meal, sandwich, burger and pizza: a mixed dish adds nothing, and its group
/// is never guessed.
///
/// A few categories hold foods of more than one group, so the food's name decides (`NameRule`):
/// eggs in "Dairy and Egg Products", fruit and vegetables in "Pre-Packaged Fruit & Vegetables",
/// nuts beside popcorn in "Popcorn, Peanuts, Seeds & Related Snacks", and juice beside sweetened
/// drinks in "Fruit & Vegetable Juice, Nectars & Fruit Drinks".
///
/// A pure function of two strings: no file is read and nothing is stored. Every string here is a
/// FROZEN matching input (localization wall): it is compared with the English text stored in the
/// catalog files and is never drawn.
public nonisolated enum PlainFoodGroupMap {
    /// The plain food group of a catalog food, read from its category and its name.
    ///
    /// nil for a food that fits none of the six groups.
    public static func group(for food: FoodItem) -> PlainFoodGroup? {
        group(forCategory: food.category, name: food.name)
    }

    /// The plain food group of a food with this category and this name.
    ///
    /// The category is matched without regard to case, extra spaces, the "Survey (FNDDS) - " prefix
    /// or a trailing note in brackets such as "(Shelf Stable)". nil for a food that fits none of the
    /// six groups, and for a category this build does not know.
    public static func group(forCategory category: String, name: String) -> PlainFoodGroup? {
        let key = normalized(category)
        guard !key.isEmpty else { return nil }
        if let rule = nameRules[key] {
            return group(by: rule, name: name)
        }
        return groupByCategory[key]
    }

    // MARK: - Matching a category

    /// The prefix the survey layer puts in front of each survey category, in lowercase.
    static let surveyPrefix = "survey (fndds) - "

    /// A category as the tables key it: lowercase, single spaces, no survey prefix, no trailing note
    /// in brackets, and no lone hyphen (the source spells "Fish - Prepared/Processed" and
    /// "Fish  Prepared/Processed" for one aisle).
    static func normalized(_ category: String) -> String {
        var text = category.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty else { return "" }
        if text.hasPrefix(surveyPrefix) {
            text = String(text.dropFirst(surveyPrefix.count))
        }
        if text.hasSuffix(")"), let open = text.lastIndex(of: "("), open > text.startIndex {
            text = String(text[..<open])
        }
        return text.split(separator: " ").filter { $0 != "-" }.joined(separator: " ")
    }

    /// Every known category that has a group, keyed by its normalized form.
    static let groupByCategory: [String: PlainFoodGroup] = buildTable()

    /// The six lists folded into one dictionary.
    private static func buildTable() -> [String: PlainFoodGroup] {
        let lists: [(PlainFoodGroup, [String])] = [
            (.vegetables, vegetableCategories), (.fruit, fruitCategories), (.grains, grainCategories),
            (.proteinFoods, proteinCategories), (.dairy, dairyCategories),
            (.beansAndNuts, beanAndNutCategories)
        ]
        var table: [String: PlainFoodGroup] = [:]
        for (group, categories) in lists {
            for category in categories {
                table[normalized(category)] = group
            }
        }
        return table
    }

    // MARK: - The six lists

    /// Categories of vegetables: fresh, frozen, canned and pickled, potatoes that are not fried, and
    /// plain tomato products. Chips, fries and fried vegetables are left out.
    static let vegetableCategories: [String] = [
        // SR Legacy and the Canadian Nutrient File
        "Vegetables and Vegetable Products",
        // Branded aisles
        "Canned Vegetables", "Frozen Vegetables", "Tomatoes", "Pickles, Olives, Peppers & Relishes",
        "Pickles/Relishes/Chutneys/Olives", "Vegetables - Prepared/Processed",
        "Vegetables - Unprepared/Unprocessed",
        // Survey categories
        "Broccoli", "Cabbage", "Carrots", "Coleslaw, non-lettuce salads", "Corn",
        "Lettuce and lettuce salads", "Mashed potatoes and white potato mixtures",
        "Olives, pickles, pickled vegetables", "Onions", "Other dark green vegetables",
        "Other red and orange vegetables", "Other starchy vegetables",
        "Other vegetables and combinations", "Spinach", "String beans", "Vegetable juice",
        "Vegetables on a sandwich", "White potatoes, baked or boiled"
    ]

    /// Categories of fruit, dried fruit and 100% fruit juice. Fruit drinks, jams and sweets are left out.
    static let fruitCategories: [String] = [
        // SR Legacy and the Canadian Nutrient File
        "Fruits and Fruit Juices",
        // Branded aisles
        "Berries/Small Fruit", "Canned Fruit", "Frozen Fruit & Fruit Juice Concentrates",
        "Fruit - Prepared/Processed", "Fruits - Unprepared/Unprocessed", "Wholesome Snacks",
        // Survey categories
        "Apple juice", "Apples", "Bananas", "Blueberries and other berries", "Citrus fruits",
        "Citrus juice", "Dried fruits", "Grapes", "Mango and papaya", "Melons", "Other fruit juice",
        "Other fruits and fruit salads", "Peaches and nectarines", "Pears", "Pineapple", "Strawberries"
    ]

    /// Categories of grains: bread, rice, pasta, cereal, flour, tortillas, crackers and plain baked
    /// goods. Categories that name cakes, cookies, pastries or desserts are left out.
    static let grainCategories: [String] = [
        // SR Legacy and the Canadian Nutrient File
        "Baked Products", "Breakfast Cereals", "Cereal Grains and Pasta", "Cereals, Grains and Pasta",
        // Branded aisles
        "All Noodles", "Bread", "Bread & Muffin Mixes", "Bread/Bakery Products Variety Packs",
        "Breads & Buns", "Cereal", "Cereals Products - Not Ready to Eat",
        "Cereals Products - Ready to Eat", "Crackers & Biscotti", "Crusts & Dough",
        "Flavored Snack Crackers", "Flour - Cereal/Pulse", "Flours & Corn Meal", "Frozen Bread & Dough",
        "Frozen Pancakes, Waffles, French Toast & Crepes", "Grains/Flour", "Mexican Dinner Mixes",
        "Other Grains & Seeds", "Pancakes, Waffles, French Toast & Crepes", "Pasta by Shape & Type",
        "Pasta/Noodles", "Processed Cereal Products", "Rice", "Stuffing",
        // Survey categories
        "Bagels and English muffins", "Biscuits, muffins, quick breads", "Crackers, excludes saltines",
        "Grits and other cooked cereals", "Oatmeal", "Pancakes, waffles, French toast",
        "Pasta, noodles, cooked grains", "Ready-to-eat cereal, higher sugar",
        "Ready-to-eat cereal, lower sugar", "Rolls and buns", "Saltine crackers", "Tortillas",
        "Yeast breads"
    ]

    /// Categories of protein foods: meat, poultry, fish, shellfish, eggs, sausages, cold cuts and
    /// plain meat substitutes.
    static let proteinCategories: [String] = [
        // SR Legacy and the Canadian Nutrient File
        "Beef Products", "Finfish and Shellfish Products", "Lamb, Veal, and Game Products",
        "Lamb, Veal and Game", "Pork Products", "Poultry Products", "Sausages and Luncheon Meats",
        // Branded aisles
        "Aquatic Invertebrates/Fish/Shellfish/Seafood Combination", "Bacon, Sausages & Ribs",
        "Beef - Prepared/Processed", "Canned Meat", "Canned Seafood", "Canned Tuna",
        "Eggs & Egg Substitutes", "Eggs/Eggs Substitutes", "Fish & Seafood",
        "Fish - Prepared/Processed", "Fish - Unprepared/Unprocessed", "Fish Substitutes",
        "Frozen Bacon, Sausages & Ribs", "Frozen Fish & Seafood", "Frozen Patties and Burgers",
        "Frozen Poultry, Chicken & Turkey", "Frozen Sausages, Hotdogs & Brats",
        "Meat/Poultry/Other Animals - Prepared/Processed",
        "Meat/Poultry/Other Animals - Unprepared/Unprocessed",
        "Meat/Poultry/Other Animals Sausages - Prepared/Processed", "Other Frozen Meats",
        "Other Meats", "Pepperoni, Salami & Cold Cuts", "Pork - Prepared/Processed",
        "Pork - Unprepared/Unprocessed", "Pork Sausages - Prepared/Processed",
        "Poultry, Chicken & Turkey", "Sausages, Hotdogs & Brats", "Shellfish Prepared/Processed",
        "Shellfish Unprepared/Unprocessed", "Turkey - Unprepared/Unprocessed",
        "Vegetarian Frozen Meats",
        // Survey categories
        "Bacon", "Beef, excludes ground", "Chicken patties, nuggets and tenders",
        "Chicken, whole pieces", "Cold cuts and cured meats", "Eggs and omelets", "Fish",
        "Frankfurters", "Ground beef", "Lamb, goat, game", "Liver and organ meats", "Pork",
        "Sausages", "Shellfish", "Turkey, duck, other poultry"
    ]

    /// Categories of dairy and its alternatives: milk, cheese, yogurt, plant milks and plant yogurts.
    /// Cream, butter, ice cream and milk shakes are left out. "Dairy and Egg Products" is decided by
    /// name (`nameRules`).
    static let dairyCategories: [String] = [
        // Branded aisles
        "Cheese", "Cheese/Cheese Substitutes", "Milk", "Milk/Milk Substitutes", "Plant Based Milk",
        "Processed Cheese & Cheese Novelties", "Yogurt", "Yogurt/Yogurt Substitutes",
        // Survey categories ("Cheese" is spelled as the branded aisle is)
        "Cottage/ricotta cheese", "Flavored milk, lowfat", "Flavored milk, nonfat",
        "Flavored milk, reduced fat", "Flavored milk, whole", "Milk, lowfat", "Milk, nonfat",
        "Milk, reduced fat", "Milk, whole", "Plant-based milk", "Plant-based yogurt", "Yogurt, Greek",
        "Yogurt, regular"
    ]

    /// Categories of beans, peas, lentils, soy foods, nuts, seeds and nut butters.
    static let beanAndNutCategories: [String] = [
        // SR Legacy and the Canadian Nutrient File
        "Legumes and Legume Products", "Nut and Seed Products", "Nuts and Seeds",
        // Branded aisles
        "Canned & Bottled Beans", "Chickpeas", "Nut & Seed Butters", "Nuts/Seeds - Prepared/Processed",
        "Nuts/Seeds - Unprepared/Unprocessed", "Vegetable and Lentil Mixes",
        // Survey categories ("Nuts and seeds" is spelled as the Canadian group is)
        "Beans, peas, legumes", "Peanut butter", "Soy and meat-alternative products"
    ]

    // MARK: - Categories decided by the food's name

    /// How a category that holds foods of more than one group is decided from the food's name.
    nonisolated enum NameRule {
        /// Eggs are a protein food, everything else in the category is dairy.
        case dairyOrEgg
        /// A fruit or a vegetable, by the words in the name.
        case fruitOrVegetable
        /// Nuts and seeds have a group, popcorn and other snacks in the category have none.
        case nutsNotPopcorn
        /// Juice has a group, a sweetened drink has none.
        case juiceNotDrink
    }

    /// The categories decided by name, keyed by their normalized form (`normalized(_:)`).
    static let nameRules: [String: NameRule] = [
        "dairy and egg products": .dairyOrEgg,
        "pre-packaged fruit & vegetables": .fruitOrVegetable,
        "popcorn, peanuts, seeds & related snacks": .nutsNotPopcorn,
        "fruit & vegetable juice, nectars & fruit drinks": .juiceNotDrink
    ]

    /// The group one name rule gives a food with this name.
    private static func group(by rule: NameRule, name: String) -> PlainFoodGroup? {
        let words = nameWords(name)
        switch rule {
        case .dairyOrEgg: return eggWords.contains(words.first ?? "") ? .proteinFoods : .dairy
        case .fruitOrVegetable: return produceGroup(words: Set(words))
        case .nutsNotPopcorn: return nutGroup(words: Set(words))
        case .juiceNotDrink: return juiceGroup(words: Set(words))
        }
    }

    /// The lowercase words of a food name, split at anything that is not a letter.
    static func nameWords(_ name: String) -> [String] {
        name.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
    }

    /// The first word of an egg's name in "Dairy and Egg Products" ("Egg, whole, raw", "Eggs, Grade
    /// A, Large"). "Eggnog" is a different word, so it stays dairy.
    static let eggWords: Set<String> = ["egg", "eggs"]

    /// Fruit or vegetable for a food of the mixed produce aisle. A name that says "fruit" is fruit;
    /// a name with a vegetable word is a vegetable ("Cherry Tomatoes", "Apple Harvest Salad Kit");
    /// a name with a fruit word is fruit; anything else in the aisle is a vegetable.
    private static func produceGroup(words: Set<String>) -> PlainFoodGroup {
        guard words.isDisjoint(with: ["fruit", "fruits"]) else { return .fruit }
        guard words.isDisjoint(with: vegetableNameWords) else { return .vegetables }
        let namesFruit = !words.isDisjoint(with: fruitNameWords)
            || words.contains { $0.hasSuffix("berry") || $0.hasSuffix("berries") }
        return namesFruit ? .fruit : .vegetables
    }

    /// Nuts and seeds for a food of the mixed nut and popcorn aisle: the name has to say a nut or a
    /// seed, and must not say popcorn.
    private static func nutGroup(words: Set<String>) -> PlainFoodGroup? {
        guard words.isDisjoint(with: popcornNameWords) else { return nil }
        return words.isDisjoint(with: nutNameWords) ? nil : .beansAndNuts
    }

    /// Fruit (or vegetables, for a vegetable juice) for a food of the mixed juice aisle: the name has
    /// to say "juice" and must not say it is a sweetened drink.
    private static func juiceGroup(words: Set<String>) -> PlainFoodGroup? {
        guard words.contains("juice") || words.contains("juices"),
              words.isDisjoint(with: sweetenedDrinkNameWords) else { return nil }
        return words.isDisjoint(with: vegetableJuiceNameWords) ? .fruit : .vegetables
    }

    /// Words that mark a food of the produce aisle as a vegetable, even beside a fruit word.
    static let vegetableNameWords: Set<String> = [
        "artichoke", "artichokes", "arugula", "asparagus", "avocado", "avocados", "bean", "beans",
        "beet", "beets", "broccoli", "cabbage", "carrot", "carrots", "cauliflower", "celery",
        "coleslaw", "corn", "cucumber", "cucumbers", "eggplant", "garlic", "greens", "kale", "lettuce",
        "mushroom", "mushrooms", "onion", "onions", "pea", "peas", "pepper", "peppers", "potato",
        "potatoes", "radish", "radishes", "romaine", "salad", "salads", "slaw", "spinach", "sprouts",
        "squash", "tomato", "tomatoes", "vegetable", "vegetables", "veggie", "veggies", "yam", "yams",
        "zucchini"
    ]

    /// Words that mark a food of the produce aisle as a fruit.
    static let fruitNameWords: Set<String> = [
        "apple", "apples", "applesauce", "apricot", "apricots", "banana", "bananas", "cantaloupe",
        "cherries", "cherry", "citrus", "clementine", "clementines", "coconut", "coconuts", "date",
        "dates", "fig", "figs", "grape", "grapefruit", "grapefruits", "grapes", "guava", "honeydew",
        "kiwi", "kiwifruit", "kiwis", "lemon", "lemons", "lime", "limes", "mandarin", "mandarins",
        "mango", "mangoes", "mangos", "melon", "melons", "nectarine", "nectarines", "orange",
        "oranges", "papaya", "papayas", "peach", "peaches", "pear", "pears", "persimmon",
        "persimmons", "pineapple", "pineapples", "plum", "plums", "pluot", "pluots", "pomegranate",
        "pomegranates", "raisin", "raisins", "tamarind", "tangerine", "tangerines", "watermelon",
        "watermelons"
    ]

    /// Words that mark a food of the nut and popcorn aisle as popcorn.
    static let popcornNameWords: Set<String> = ["popcorn", "pop", "popped", "popping", "puffcorn", "corn"]

    /// Words that mark a food of the nut and popcorn aisle as nuts or seeds.
    static let nutNameWords: Set<String> = [
        "almond", "almonds", "cashew", "cashews", "hazelnut", "hazelnuts", "kernels", "macadamia",
        "macadamias", "nut", "nuts", "peanut", "peanuts", "pecan", "pecans", "pepitas", "pistachio",
        "pistachios", "seed", "seeds", "trail", "walnut", "walnuts"
    ]

    /// Words that mark a food of the juice aisle as a sweetened drink, not juice.
    static let sweetenedDrinkNameWords: Set<String> = [
        "ade", "beverage", "beverages", "cocktail", "cocktails", "drink", "drinks", "flavored",
        "flavoured", "lemonade", "limeade", "nectar", "nectars", "punch", "soda", "sparkling",
        "sweetened", "tea", "water"
    ]

    /// Words that mark a juice as a vegetable juice.
    static let vegetableJuiceNameWords: Set<String> = [
        "beet", "carrot", "celery", "tomato", "vegetable", "vegetables", "veggie"
    ]
}
