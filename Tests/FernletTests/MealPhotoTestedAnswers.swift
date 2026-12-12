import AIProviders
@testable import Fernlet

/// What an iPhone 17 Pro Max's own model said of the 2026-12-12 test photos, word for word: 23 plates with
/// nothing typed (the 24th was empty), then six with a name. Foods, grams, and which it called low.
enum MealPhotoTestedAnswers {
    struct Tested {
        let id: String
        let name: String?
        let answer: MealPhotoAnswer
    }

    static let all: [Tested] = [
        tested("p01", nil, "toast with eggs", [("toast", 120, false), ("egg", 40, false)]),
        tested("p02", nil, "pasta with tomato sauce", [("pasta", 150, false), ("tomato sauce", 100, false), ("broccoli", 60, false), ("peas", 30, false)]),
        tested("p03", nil, "noodles with meat", [("noodles", 150, false), ("meat", 100, false)]),
        tested("p04", nil, "sushi", [("rice", 200, false), ("salmon", 150, false), ("cucumber", 10, false), ("egg", 10, false)]),
        tested("p05", nil, "salad", [("lettuce", 150, false), ("chicken", 150, false), ("breadcrumbs", 150, false), ("cheese", 150, false), ("croutons", 150, false), ("dressing", 150, false)]),
        tested("p06", nil, "hamburger", [("bun", 100, false), ("meat", 80, false), ("tomato", 15, false), ("lettuce", 5, false), ("onion", 5, false), ("cheese", 20, false), ("fries", 120, false), ("sauce", 10, false)]),
        tested("p07", nil, "wonton noodles", [("wonton noodles", 200, false), ("tomato sauce", 10, false), ("cheese", 15, false), ("chives", 5, false)]),
        tested("p08", nil, "curry with rice", [("rice", 150, false), ("curry", 180, false), ("bread", 30, false)]),
        tested("p09", nil, "ramen with meat sauce", [("noodles", 150, false), ("meat", 100, false), ("egg", 40, false), ("corn", 50, false), ("seaweed", 30, true), ("green onions", 20, false), ("spinach", 25, false), ("broth", 120, false)]),
        tested("p10", nil, "pancakes", [("pancakes", 250, false), ("strawberries", 40, false), ("raspberries", 30, false), ("blueberries", 15, false), ("banana", 10, false), ("cream", 15, false), ("raspberry sauce", 10, false)]),
        tested("p11", nil, "spaghetti", [("spaghetti", 120, false), ("tomato sauce", 20, false)]),
        tested("p12", nil, "pizza", [("pizza crust", 120, false), ("tomato sauce", 150, false), ("cheese", 100, false), ("tomato", 100, false), ("basil", 5, false)]),
        tested("p13", nil, "Greek salad", [("feta cheese", 120, false), ("tomato", 150, false), ("red onion", 100, false), ("olives", 80, false), ("cucumber", 90, false), ("olive oil", 20, false)]),
        tested("p14", nil, "tacos", [("tortilla", 100, false), ("meat", 60, false), ("cheese", 20, false), ("lettuce", 10, true)]),
        tested("p15", nil, "seafood rice", [("rice", 200, false), ("clams", 100, false), ("shrimp", 90, false), ("red pepper", 15, false), ("green pepper", 10, false), ("onion", 15, true)]),
        tested("p16", nil, "curry with rice", [("white rice", 150, false), ("curry", 120, false), ("flatbread", 60, false)]),
        tested("p17", nil, "steak with rice", [("white rice", 150, false), ("steak", 120, false), ("carrots", 60, false), ("broccoli", 30, false), ("onion", 10, false), ("black beans", 50, false), ("tomato sauce", 5, true)]),
        tested("p18", nil, "granola with yogurt", [("granola", 100, false), ("yogurt", 100, false), ("apple", 30, false)]),
        tested("p19", nil, "fried potatoes", [("fried potatoes", 150, false), ("cream", 10, false)]),
        tested("p20", nil, "sandwich", [("bread", 120, false), ("cheese", 60, false), ("ham", 60, false)]),
        tested("p21", nil, "smoothie", [("smoothie", 200, false), ("strawberries", 100, false), ("blueberries", 90, false), ("spinach", 30, false), ("banana", 50, false)]),
        tested("p22", nil, "sandwich with fruit", [("bread", 60, false), ("strawberry", 10, false), ("grapes", 30, false), ("carrot", 10, false), ("kiwi", 15, false)]),
        tested("p23", nil, "baked potato", [("baked potato", 200, false), ("butter", 16, false)]),
        tested("p07", "pad thai", "pad thai", [("noodles", 120, false), ("fish", 60, false), ("tomato sauce", 80, false), ("chives", 10, true)]),
        tested("p08", "tikka masala", "tikka masala", [("rice", 150, false), ("chicken", 120, false), ("tomato sauce", 100, false)]),
        tested("p11", "spaghetti bolognese", "spaghetti bolognese", [("spaghetti", 120, false), ("tomato sauce", 30, false)]),
        tested("p19", "fish and chips", "fish and chips", [("fish", 100, false), ("potato", 150, false), ("white sauce", 20, false)]),
        tested("p23", "beef stew", "beef stew", [("beef", 100, false), ("mushroom", 30, false)]),
        tested("p16", "thali", "thali", [("white rice", 150, false), ("flatbread", 60, false), ("potato", 100, false), ("curry", 120, false), ("tomato sauce", 100, false), ("cucumber", 10, true), ("onion", 10, true), ("lemon", 10, true)]),
    ]

    private static func tested(_ id: String, _ name: String?, _ dish: String, _ foods: [(String, Double, Bool)]) -> Tested {
        Tested(id: id, name: name, answer: MealPhotoAnswer(showsFood: true, dish: dish, foods: foods.map {
            MealPhotoFood(name: $0.0, grams: $0.1, isUnsure: $0.2)
        }))
    }
}
