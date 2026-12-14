import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// What two names have in common: the fold and the id of a basic, which are frozen, and the matching of what a dinner needs with
/// the basics.
@Suite struct HouseholdGroceryNameTests {
    /// FROZEN: the ids are in rows. Worked out beside the code (SHA-256 over the label behind its 64-bit length, the tag and the
    /// folded name each behind a 32-bit length; the first sixteen bytes).
    @Test func theIDOfABasicIsFrozen() {
        #expect(HouseholdGroceryNames.basicID("Milk").hex == "fe28d69cddcb1b0f3ede09081ab645ab")
        #expect(HouseholdGroceryNames.basicID("  OLIVE \n  oil ").hex == "42f4b6e0c0258f11d3249bb22b9f0964")
        #expect(HouseholdGroceryNames.basicID("Café").hex == "c6437d6f7c73477cde0355f629204b36")
        #expect(HouseholdGroceryNames.basicID("Cafe\u{301}") == HouseholdGroceryNames.basicID("CAFE"))
        #expect(HouseholdGroceryNames.basicID("Milk") != HouseholdGroceryNames.basicID("Milks"))
    }

    @Test func theFoldIsFrozen() {
        #expect(HouseholdGroceryNames.folded("  Jalapeño   Peppers ") == "jalapeno peppers")
        #expect(HouseholdGroceryNames.folded("ISTANBUL İ") == "istanbul i")
        #expect(HouseholdGroceryNames.folded(" \t\n") == "")
    }

    @Test(arguments: [
        ("Olive oil, extra virgin", "Olive oil"), ("Extra virgin olive oil", "Olive oil"), ("Oil, olive, salad or cooking", "Olive oil"),
        ("Milk, whole, 3.25% milkfat, with added vitamin D", "Milk"), ("Whole milk", "Milk"), ("2% milk", "Milk"), ("Milk, reduced fat, fluid", "Milk"),
        ("Milk, whole", "Whole milk"), ("Eggs, Grade A, Large, egg whole", "Eggs"), ("Egg, whole, raw, fresh", "Eggs"), ("2 large eggs, beaten", "Eggs"),
        ("Butter, unsalted", "Butter"), ("Unsalted butter", "butter"), ("3 tbsp butter, melted", "Butter"), ("Spices, pepper, black", "Pepper"),
        ("freshly ground black pepper", "Black pepper"), ("Ground pepper", "Pepper"), ("Salt, table", "Salt"), ("Kosher salt", "Salt"), ("a pinch of salt", "Salt"), ("Salt to taste", "Salt"),
        ("Flour, wheat, all-purpose, enriched", "Flour"), ("2 1/2 cups all-purpose flour", "Flour"), ("Wheat flour, white", "Flour"), ("Sugars, granulated", "Sugar"),
        ("Onions, raw", "Onions"), ("1 onion", "Onions"), ("Garlic, raw", "Garlic"), ("2 cloves garlic, minced", "Garlic"), ("3 garlic cloves", "Garlic"),
        ("Rice, white, long-grain", "Rice"), ("½ cup of milk", "Milk"), ("1 (14 oz) can black beans, drained", "Black beans"), ("Paper towels", "paper towel"),
        ("Tomatoes, red, ripe", "Tomato"),
        ("Aceite de oliva virgen extra", "Aceite de oliva"), ("2 cucharadas de aceite de oliva", "Aceite de oliva"), ("Aceite, oliva", "Aceite de oliva"),
        ("Leche entera", "Leche"), ("1 taza de leche", "Leche"), ("Huevos grandes", "Huevo"), ("Mantequilla sin sal", "Mantequilla"),
        ("Una pizca de sal", "Sal"), ("2 dientes de ajo picados", "Ajo"), ("Pimienta negra molida", "Pimienta"), ("Harina de trigo", "Harina"),
        ("Arroz blanco", "Arroz"), ("Cebollas", "Cebolla"), ("Azúcar", "azucar"), ("Limones", "Limón")
    ]) func isABasic(_ name: String, _ basic: String) {
        #expect(HouseholdGroceryNames.matches([name], basics: ["Dish soap", basic]), "\(name) is \(basic)")
    }

    @Test(arguments: [
        ("Milk chocolate", "Milk"), ("Milk, chocolate, fluid", "Milk"), ("Coconut milk", "Milk"), ("Milk, canned, condensed, sweetened", "Milk"),
        ("Peanut butter", "Butter"), ("Butter lettuce", "Butter"), ("Butter beans", "Butter"), ("Peppers, sweet, red, raw", "Pepper"), ("Bell pepper", "Pepper"),
        ("Egg whites", "Eggs"), ("Egg, white, raw, fresh", "Eggs"), ("Egg noodles", "Eggs"), ("Rice vinegar", "Rice"), ("Rice flour", "Flour"),
        ("Flour, almond", "Flour"), ("Onion powder", "Onions"), ("Garlic bread", "Bread"), ("Garlic powder", "Garlic"), ("Bread crumbs", "Bread"),
        ("White beans", "Black beans"), ("Milk", "Whole milk"), ("Ground turkey", "Turkey"), ("Sweet potatoes", "Potatoes"), ("Salt and pepper", "Salt"), ("Oil, coconut", "Olive oil"),
        ("Leche condensada", "Leche"), ("Leche de coco", "Leche"), ("Pan rallado", "Pan"), ("Clara de huevo", "Huevos"), ("Vinagre de arroz", "Arroz"),
        ("Mantequilla de cacahuete", "Mantequilla"), ("", "Milk"), ("2 cups", "Milk")
    ]) func isNone(_ name: String, _ basic: String) {
        #expect(!HouseholdGroceryNames.matches([name], basics: [basic]), "\(name) is not \(basic)")
    }

    @Test func eitherNameIsEnoughAndNoBasicMatchesNothing() {
        #expect(HouseholdGroceryNames.matches(["Leche entera", "Milk, whole"], basics: ["Milk"]))
        #expect(!HouseholdGroceryNames.matches(["Milk"], basics: []))
        #expect(!HouseholdGroceryNames.matches([], basics: ["Milk"]))
        #expect(!HouseholdGroceryNames.matches(["Milk"], basics: ["", " , "]))
    }
}
