// RecipeSeasoningTests.swift
// FernletTests
//
// Herbs, spices, salt and pepper never leave a recipe's totals low (owner, 2026-12-02).

import Foundation
import Testing
@testable import FernletDomainModel
@testable import Fernlet

@MainActor
struct RecipeSeasoningTests {
    nonisolated private static func food(_ name: String, category: String, portions: [FoodPortion] = []) -> FoodItem {
        FoodItem(name: name, servingSize: 100, servingUnit: "g", macros: Macros(protein: 14, carbs: 54, fat: 13),
                 micronutrients: Micronutrients(), category: category, source: .usda, tags: [], portions: portions)
    }

    @Test func namesThatAreOnlySeasonings() {
        for name in [
            "Salt and pepper", "salt and pepper to taste", "Chives to garnish", "fresh parsley", "Smoked Paprika",
            "Spices, oregano, dried", "Spices, garlic powder", "red pepper flakes", "a pinch of salt", "Parsley, fresh",
            "Coriander (cilantro) leaves, raw", "Chives, freeze-dried", "bay leaves", "Salt, table",
            "sal y pimienta al gusto", "perejil picado", "cilantro fresco", "pimentón dulce", "ajo en polvo", "nuez moscada",
            "Old Bay seasoning", "cajun seasoning", "five spice powder", "tajin", "monk fruit sweetener", "stevia", "sugar substitute",
            "Swerve brown sugar", "Lakanto monkfruit sweetener", "Tony Chachere's"
        ] {
            #expect(RecipeSeasonings.isSeasoning(named: name), "\(name) is a seasoning")
        }
    }

    @Test func foodsThatAreNot() {
        for name in [
            "bell pepper", "red pepper", "sweet pepper", "garlic", "Cheese, gouda", "dill pickles", "mint ice cream",
            "herb butter", "your pasta of choice", "celery", "fennel", "Mystery spice", "to taste", "fresh", "",
            "curry", "salted butter", "pimiento", "ajo", "onion", "protein powder", "baking powder", "sugar", "fruit", "lemon", "cinnamon sugar", "salt and sugar", "brown sugar"
        ] {
            #expect(!RecipeSeasonings.isSeasoning(named: name), "\(name) is not a seasoning")
        }
    }

    /// The catalog files a spice by its aisle, whatever its brand calls it; a breading is not in one.
    @Test func theCatalogsHerbAndSpiceAisles() {
        #expect(RecipeSeasonings.isSeasoning(Self.food("Perfect Blend", category: "Herbs & Spices")))
        #expect(RecipeSeasonings.isSeasoning(Self.food("Spices, poultry seasoning", category: "Spices and Herbs")))
        #expect(!RecipeSeasonings.isSeasoning(Self.food("Crispy Breading", category: "Seasoning Mixes, Salts, Marinades & Tenderizers")))
        #expect(RecipeSeasonings.categories == ["Spices and Herbs", "Herbs & Spices", "Herbs/Spices/Extracts"],
                "frozen: compared with a catalog row's category exactly")
    }

    /// The word lists are frozen matching tokens, folded and never localized.
    @Test func theTokensAreFoldedAndDisjoint() {
        let words = RecipeSeasonings.seasoningWords.union(RecipeSeasonings.companionWords)
            .union(RecipeSeasonings.seasoningPhrases.flatMap { $0 })
        #expect(words.allSatisfy { $0 == LanguagePack.folded($0) && $0.allSatisfy(\.isLetter) })
        #expect(RecipeSeasonings.seasoningWords.isDisjoint(with: RecipeSeasonings.companionWords))
    }

    /// Every list, whole: a word added or left out changes which lines count nothing, and is a reading decision.
    @Test func theListsArePinned() {
        #expect(RecipeSeasonings.seasoningWords.sorted() == [
            "achiote", "albahaca", "allspice", "anise", "asafoetida", "azafran", "basil", "canela", "caraway", "cardamom", "cardamomo",
            "cayenne", "cebollin", "cebollino", "chervil", "chive", "chives", "cilantro", "cinnamon", "comino", "coriander", "cumin",
            "curcuma", "dill", "eneldo", "epazote", "especias", "estragon", "fenugreek", "herbs", "hierbabuena", "hierbas", "laurel",
            "marjoram", "mejorana", "menta", "mint", "msg", "nutmeg", "oregano", "paprika", "parsley", "pepper", "peppercorn", "peppercorns",
            "peppermint", "perejil", "pimenton", "pimienta", "romero", "rosemary", "saffron", "sage", "sal", "salt", "salvia", "sazon",
            "spearmint", "spices", "sumac", "tajin", "tarragon", "thyme", "tomillo", "turmeric", "zaatar"
        ])
        #expect(RecipeSeasonings.companionWords.sorted() == [
            "a", "adornar", "al", "an", "and", "as", "black", "blanca", "blend", "bunch", "chopped", "coarse", "cracked", "crushed", "dash",
            "de", "decorar", "del", "dried", "dry", "el", "en", "extra", "favorite", "favourite", "few", "fina", "fine", "finely", "flaky",
            "for", "freeze", "fresca", "frescas", "fresco", "frescos", "fresh", "freshly", "garnish", "ground", "gruesa", "gusto", "handful",
            "hoja", "hojas", "in", "iodized", "kosher", "la", "leaf", "leaves", "marina", "minced", "molida", "molido", "more", "needed",
            "negra", "o", "of", "optional", "or", "para", "picada", "picado", "pinch", "pizca", "pizcas", "poco", "polvo", "powder",
            "punado", "ramita", "ramitas", "raw", "sea", "seasoning", "seca", "seco", "seed", "seeds", "serve", "serving", "servir", "some",
            "spice", "sprig", "sprigs", "sprinkle", "table", "taste", "the", "to", "topping", "un", "una", "unas", "unos", "weed", "white",
            "with", "y", "your"
        ])
        #expect(RecipeCountsNothing.blends == [
            "cajun seasoning", "creole seasoning", "old bay", "tony chachere", "lemon pepper", "steak seasoning", "jerk seasoning",
            "blackening seasoning", "adobo seasoning", "sazon", "tajin", "zaatar", "sumac", "msg", "five spice", "star anise", "asafoetida",
            "curry leaf",
            "italian seasoning", "mixed herb", "dried mixed herb", "italian herb", "herbes de provence", "herb de provence",
            "garam masala", "chaat masala", "tandoori masala", "curry masala", "all purpose seasoning", "mixed spice",
            "herb and garlic seasoning", "garlic and herb seasoning", "greek seasoning", "bbq seasoning", "bbq rub", "dry rub",
            "burger seasoning", "montreal steak seasoning", "fajita spice", "taco spice", "jerk spice", "cajun", "cajun spice",
            "shawarma spice", "shawarma seasoning", "piri piri seasoning", "peri peri seasoning", "ras el hanout", "baharat",
            "togarashi", "shichimi togarashi", "adobo", "mrs dash", "chinese 5 spice", "chinese five spice", "5 spice",
            "za'atar"
        ])
        #expect(RecipeCountsNothing.sweeteners == [
            "erythritol", "monk fruit", "monk fruit sweetener", "swerve", "allulose", "stevia", "truvia", "zero calorie sweetener",
            "sugar substitute", "splenda",
            "monkfruit", "monkfruit sweetener", "monk fruit sweetener with erythritol", "lakanto",
            "lakanto monkfruit sweetener", "brown sugar swerve", "swerve brown sugar", "brown swerve", "brown sugar substitute",
            "brown sugar erythritol", "powdered erythritol", "powdered swerve", "powdered sweetener", "confectioners swerve",
            "sweetener", "granulated sweetener", "sweetener of choice", "stevia drop", "liquid stevia",
            "zero calorie brown sugar", "sugar free sweetener", "golden monk fruit sweetener", "brown monk fruit sweetener"
        ])
        #expect(RecipeCountsNothing.blendEndings.sorted() == [
            "blend", "powder", "seasoning"
        ])
        #expect(RecipeCountsNothing.sweetenerForms.sorted() == [
            "confectioner", "drop", "golden", "granulated", "icing", "lakanto", "liquid", "packet", "powder", "powdered", "pure"
        ])
        #expect(RecipeCountsNothing.sweetenerWords.sorted() == ["sweetener"])
        #expect(RecipeCountsNothing.seasoningJoints == #"\s+(?:with|and|plus)\s+|\s*[&+]\s*"#)
        #expect(RecipeCountsNothing.signs == "&+/,;()")
        #expect(RecipeCountsNothing.joints.sorted() == [
            "and", "con", "in", "o", "or", "plus", "with", "y"
        ])
        #expect(RecipeCountsNothing.fillers.sorted() == [
            "a", "adornar", "al", "an", "as", "decorar", "extra", "favorite", "favourite", "for", "garnish", "gusto", "more", "needed", "of", "optional", "para", "serve",
            "serving", "servir", "some", "taste", "the", "to", "topping", "your"
        ])
        #expect(RecipeSeasonings.seasoningPhrases.map { $0.sorted().joined(separator: " ") } == [
            "flakes pepper red", "chili flakes", "chile flakes", "chilli flakes", "garlic powder", "onion powder", "chili powder",
            "chile powder", "chilli powder", "curry powder", "garlic salt", "onion salt", "celery salt", "celery seed", "mustard seed",
            "mustard seeds", "fennel seed", "fennel seeds", "bay leaf", "bay leaves", "paprika smoked", "paprika sweet", "hot paprika",
            "garam masala", "italian seasoning", "poultry seasoning", "cajun seasoning", "cloves ground", "bay old", "five spice",
            "anise star", "curry leaf", "curry leaves", "ajo polvo", "cebolla polvo", "chile polvo", "moscada nuez", "clavo olor",
            "dulce pimenton", "ahumado pimenton", "picante pimenton", "hojas laurel"
        ])
        #expect(RecipeCountsNothing.blendWord == "blend")
    }

    @Test func aSeasoningIsNeverALineWithoutNutritionAndStillCountsWhenItWeighs() {
        let paprika = Self.food("Smoked Paprika", category: "Herbs & Spices")
        let weighed = Self.food("Spices, paprika", category: "Spices and Herbs",
                                portions: [FoodPortion(amount: 1, unit: "tbsp", gramWeight: 6.8)])
        func recipe(_ food: FoodItem) -> RecipeDefinition {
            RecipeDefinition(name: "Mac", servings: 1,
                             ingredients: [RecipeIngredient(foodItemId: food.id, quantity: 2, unit: "tbsp")],
                             source: "manual", createdAt: .now, updatedAt: .now)
        }
        #expect(RecipeNutritionGaps.linesWithoutNutrition(in: recipe(paprika), foodItems: [paprika]) == 0)
        #expect(MealBuilder.macroTotals(for: recipe(paprika), foodItems: [paprika]) == MacroTotals())
        #expect(RecipeNutritionGaps.linesWithoutNutrition(in: recipe(weighed), foodItems: [weighed]) == 0)
        #expect(MealBuilder.macroTotals(for: recipe(weighed), foodItems: [weighed]).carbs == 7, "13.6 g of it")

        let rows = [ManualRecipeIngredientInput(name: "Salt and pepper"),
                    ManualRecipeIngredientInput(name: "Smoked Paprika", selectedFoodItemId: paprika.id, quantity: 2, unit: "tbsp"),
                    ManualRecipeIngredientInput(name: "your pasta of choice", quantity: 2, unit: "lb")]
        #expect(RecipeNutritionGaps.rowsWithoutNutrition(rows, foodItems: [paprika]) == 1, "only the pasta")
    }
}
