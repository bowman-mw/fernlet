import FernletDomainModel
import FernletLook
import Foundation
import Testing
@testable import Fernlet

/// The dish-icon list the owner approved for the recipe book's tiles and today's tray (game-feel items
/// 5 and 6, 2026-12-02), checked against the examples drawn on the review page, plus the three macro
/// squares' quarter-of-the-energy rule.
struct DishArtTests {
    /// The review page's examples: each name (and main ingredient) draws the icon the page showed.
    @Test(arguments: [
        ("Margherita pizza", "flour", DishArt.Icon.pizza),
        ("Tonkotsu ramen", "noodles", .noodles),
        ("Classic lasagna", "beef", .noodles),
        ("Lemon chicken orzo", "chicken", .noodles),
        ("Fruit salad", "mango", .fruitSalad),
        ("Black bean soup", "black beans", .soup),
        ("Thai green curry", "chicken", .soup),
        ("Caesar salad", "chicken", .salad),
        ("Berry smoothie", "banana", .drink),
        ("Cold brew coffee", nil, .drink),
        ("Best banana pancakes", "flour", .bakery),
        ("Peanut butter toast", "bread", .bakery),
        ("Chocolate chip cookies", "flour", .cookie),
        ("Frozen yogurt bark", "yogurt", .iceCream),
        ("Margarita", "tequila", .cocktail),
        ("Chicken rice bowl", "rice", .rice),
        ("Egg fried rice", "rice", .rice),
        ("Huevos rancheros", "eggs", .egg),
        ("Overnight oats", "oats", .oats),
        ("Yogurt parfait", "yogurt", .yogurt),
        ("Frozen berries", nil, .berries),
        ("Chicken tikka masala", "chicken", .meat),
        ("Shakshuka", "eggs", .egg),
        ("Burrito bowl", "rice", .grain),
        ("Almond butter", nil, .fat),
        ("Salmon and greens", "salmon", .greens),
        ("Granola bar", "oats", .oats),
    ] as [(String, String?, DishArt.Icon)])
    func pageExamplesDrawTheirIcon(name: String, main: String?, expected: DishArt.Icon) {
        #expect(DishArt.icon(forDishNamed: name, mainIngredient: main) == expected)
    }

    /// "pan" is not a dish word: Sheet pan chicken falls through to its chicken, not to a loaf.
    @Test func sheetPanIsNotBread() {
        #expect(DishArt.icon(forDishNamed: "Sheet pan chicken and vegetables", mainIngredient: "chicken") == .meat)
        #expect(DishArt.icon(forDishNamed: "Sheet pan chicken and vegetables", mainIngredient: nil) == .meat)
    }

    /// No art for a dish's words or its main ingredient draws the plain dish.
    @Test func noMatchDrawsThePlainDish() {
        #expect(DishArt.icon(forDishNamed: "Hummus wrap", mainIngredient: "chickpeas") == .dish)
        #expect(DishArt.icon(forDishNamed: "Apple and almonds", mainIngredient: nil) == .dish)
        #expect(DishArt.icon(forDishNamed: "", mainIngredient: nil) == .dish)
    }

    /// Words match at the start of a word only: "steak" is not "tea", "goat" is not "oat".
    @Test func wordsMatchFromTheirStart() {
        #expect(DishArt.icon(forDishNamed: "Steak and potatoes", mainIngredient: "steak") == .meat)
        #expect(DishArt.icon(forDishNamed: "Goat cheese tart", mainIngredient: nil) == .dish)  // "oat" never "goat"
    }

    /// The main ingredient is the line with the most energy; a tie keeps the earlier line.
    @Test func mainIngredientIsTheMostEnergy() {
        let oats = Macros(protein: 10, carbs: 60, fat: 6, alcohol: 0)
        let milk = Macros(protein: 8, carbs: 12, fat: 8, alcohol: 0)
        #expect(DishArt.mainIngredient(of: [("Milk", milk), ("Rolled oats", oats)]) == "Rolled oats")
        #expect(DishArt.mainIngredient(of: [("A", milk), ("B", milk)]) == "A")
        #expect(DishArt.mainIngredient(of: []) == nil)
    }

    /// Every icon has art and a tile colour; one-colour roof signs stay ink so they turn cream on dark.
    @MainActor @Test func everyIconHasArt() {
        for icon in DishArt.Icon.allCases {
            #expect(icon.sprite.rows.isEmpty == false, "\(icon) has no art")
            #expect(icon.tint.light != icon.tint.dark)
        }
        #expect(DishArt.Icon.noodles.sprite.isMonoInk)
        #expect(DishArt.Icon.dish.sprite.isMonoInk == false)
    }

    /// The squares: a macro lights at a quarter or more of the energy (the page's examples).
    @Test func macroSquaresLightAtAQuarter() {
        let chicken = DishMacroLead(Macros(protein: 26, carbs: 16, fat: 17, alcohol: 0))
        #expect(chicken == DishMacroLead(protein: true, carbs: false, fat: true))
        let oats = DishMacroLead(Macros(protein: 16, carbs: 37, fat: 5, alcohol: 0))
        #expect(oats == DishMacroLead(protein: false, carbs: true, fat: false))
        let nothing = DishMacroLead(Macros(protein: 0, carbs: 0, fat: 0, alcohol: 0))
        #expect(nothing == DishMacroLead(protein: false, carbs: false, fat: false))
    }
}
