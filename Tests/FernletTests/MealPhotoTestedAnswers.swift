import AIProviders
@testable import Fernlet

/// What an iPhone 17 Pro Max's own model said of the 2026-12-12 test photos with the shipped wording, word
/// for word: 23 plates with nothing typed (the 24th was empty), six with a name, and five whose name has a
/// drink. Foods, grams, and which it called low.
enum MealPhotoTestedAnswers {
    struct Tested {
        let id: String
        let name: String?
        let answer: MealPhotoAnswer
    }

    static let all: [Tested] = [
        tested("p01", nil, "toast with eggs", [("toast", 120, false), ("egg", 60, false)]),
        tested("p02", nil, "pasta with tomato sauce", [("pasta", 150, false), ("tomato sauce", 100, false), ("broccoli", 50, false), ("peas", 30, false)]),
        tested("p03", nil, "noodles with lettuce", [("noodles", 150, false), ("lettuce", 100, false)]),
        tested("p04", nil, "sushi", [("rice", 150, false), ("salmon", 120, false), ("cucumber", 10, false), ("avocado", 15, false)]),
        tested("p05", nil, "salad", [("lettuce", 150, false), ("chicken", 150, false), ("breadcrumbs", 150, false), ("cheese", 150, false), ("croutons", 150, false), ("dressing", 150, false)]),
        tested("p06", nil, "hamburger", [("bun", 100, false), ("meat", 80, false), ("tomato", 15, false), ("lettuce", 5, false), ("onion", 5, false), ("cheese", 20, false), ("fries", 120, false), ("sauce", 10, true)]),
        tested("p07", nil, "squid noodles", [("squid noodles", 200, false), ("tomato sauce", 30, false), ("cheese", 20, false), ("chives", 10, false)]),
        tested("p08", nil, "curry with rice", [("rice", 150, false), ("curry", 120, false), ("bread", 30, false)]),
        tested("p09", nil, "ramen with meat sauce", [("noodles", 200, false), ("meat", 100, false), ("corn", 50, false), ("seaweed", 10, true), ("green onions", 20, false), ("spinach", 15, false), ("egg", 40, false), ("broth", 250, false)]),
        tested("p10", nil, "pancakes", [("pancakes", 150, false), ("strawberries", 60, false), ("raspberries", 40, false), ("blueberries", 90, false), ("banana", 50, false), ("cream", 90, false)]),
        tested("p11", nil, "spaghetti", [("spaghetti", 150, false), ("tomato sauce", 30, false)]),
        tested("p12", nil, "pizza", [("pizza crust", 120, false), ("tomato sauce", 150, false), ("cheese", 100, false), ("tomato", 100, false), ("basil", 5, false)]),
        tested("p13", nil, "Greek salad", [("tomato", 150, false), ("cucumber", 100, false), ("onion", 80, false), ("feta cheese", 120, false), ("olives", 70, false), ("olive oil", 10, false)]),
        tested("p14", nil, "tacos", [("tortilla", 120, false), ("meat", 100, false), ("cheese", 50, false), ("lettuce", 20, true), ("tomato", 15, true)]),
        tested("p15", nil, "seafood rice", [("rice", 200, false), ("clams", 100, false), ("shrimp", 90, false), ("red pepper", 15, false), ("green pepper", 15, false)]),
        tested("p16", nil, "curry with rice", [("white rice", 150, false), ("curry", 120, false), ("flatbread", 60, false)]),
        tested("p17", nil, "steak with rice", [("rice", 150, false), ("steak", 120, false), ("carrots", 40, false), ("broccoli", 30, false), ("onion", 20, true), ("black beans", 30, false)]),
        tested("p18", nil, "granola with yogurt", [("granola", 200, false), ("yogurt", 200, false), ("apple", 60, false)]),
        tested("p19", nil, "fried potatoes", [("fried potatoes", 150, false), ("cream", 10, false)]),
        tested("p20", nil, "sandwich", [("bread", 120, false), ("ham", 60, false), ("cheese", 40, false)]),
        tested("p21", nil, "smoothie", [("smoothie", 200, false), ("strawberries", 100, false), ("blueberries", 90, false), ("spinach", 30, true), ("banana", 60, true)]),
        tested("p22", nil, "lunchbox meal", [("bread", 60, false), ("strawberries", 30, false), ("grapes", 150, false), ("carrots", 60, false), ("kiwi", 40, false), ("crackers", 100, false), ("cookies", 90, false)]),
        tested("p23", nil, "baked potato", [("baked potato", 250, false), ("butter", 5, false)]),
        tested("p07", "pad thai", "pad thai", [("noodles", 150, false), ("fish", 60, false), ("tomato sauce", 100, false), ("chives", 10, false)]),
        tested("p08", "tikka masala", "tikka masala", [("rice", 150, false), ("chicken", 100, false), ("tomato sauce", 120, false)]),
        tested("p11", "spaghetti bolognese", "spaghetti bolognese", [("spaghetti", 120, false), ("tomato sauce", 30, false)]),
        tested("p19", "fish and chips", "fish and chips", [("fish", 100, true), ("chips", 150, false)]),
        tested("p23", "beef stew", "beef stew", [("beef", 100, false), ("mushrooms", 50, false), ("sauce", 40, false)]),
        tested("p16", "thali", "thali", [("white rice", 150, false), ("flatbread", 60, false), ("potato", 100, false), ("curry", 120, false), ("tomato sauce", 100, false), ("onion", 15, false), ("cucumber", 10, false), ("tomato", 15, false)]),
        tested("p14", "tacos and a coke", "tacos", [("tortilla", 120, false), ("meat", 60, false), ("cheese", 30, false), ("lettuce", 20, true)]),
        tested("p21", "berry smoothie", "berry smoothie", [("berry smoothie", 200, false), ("strawberry", 30, false), ("blueberry", 20, false), ("spinach", 10, false)]),
        tested("p23", "beef stew and a coffee", "beef stew", [("beef", 200, false), ("mushroom", 50, false)]),
        tested("p06", "cheeseburger, fries and a beer", "cheeseburger with fries", [("bun", 100, false), ("meat", 80, false), ("tomato", 15, false), ("onion", 10, false), ("cheese", 20, false), ("lettuce", 5, false), ("fries", 60, false)]),
        tested("p02", "spaghetti and a glass of red wine", "spaghetti with tomato sauce", [("spaghetti", 150, false), ("tomato sauce", 100, false), ("broccoli", 50, false), ("peas", 30, false)])
    ]

    private static func tested(_ id: String, _ name: String?, _ dish: String, _ foods: [(String, Double, Bool)]) -> Tested {
        Tested(id: id, name: name, answer: MealPhotoAnswer(showsFood: true, dish: dish, foods: foods.map {
            MealPhotoFood(name: $0.0, grams: $0.1, isUnsure: $0.2)
        }))
    }
}
