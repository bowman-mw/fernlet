// PastedRecipeReaderTests.swift
// FernletTests
//
// AI recipe paste-and-parse (roadmap G1, Phase P4a; owner-approved design 2026-11-13): the
// line-by-line reader, the model answer's conversion, how each line binds (confident / check / no
// match), the editor seed's row notes, and the audit payload. The model itself is not run here.

import Foundation
import Testing
import AIContext
import FernletDomainModel
import FoodCatalog
@testable import AIProviders
@testable import Fernlet

@MainActor
struct PastedRecipeReaderTests {
    private static let english = InputLanguages([.english])
    private static let spanish = InputLanguages([.spanish])

    private static func ramenCatalog() -> (FoodCatalog, FoodItem) {
        let ramen = FoodItem(name: "Ramen", servingSize: 100, servingUnit: "g",
                             macros: Macros(protein: 5, carbs: 10, fat: 2), micronutrients: Micronutrients(),
                             category: "Fixtures", source: .usda, tags: [])
        return (FoodCatalog(source: InMemoryBundledFoodSource([ramen])), ramen)
    }

    // MARK: - Line-by-line reader

    @Test func aPlainRecipeReadsIntoNameServingsIngredientsAndSteps() throws {
        let text = """
        Garlic Ramen Bowls
        A quick weeknight bowl.
        Serves 4
        Ingredients:
        - 200 g ramen
        • 3 cloves garlic, minced
        salt to taste
        Instructions
        1. Boil the ramen.
        2) Fry the garlic and toss.
        """
        let draft = try #require(PastedRecipeReader.readLineByLine(text, languages: Self.english))
        #expect(draft.name == "Garlic Ramen Bowls")
        #expect(draft.notes == "A quick weeknight bowl.")
        #expect(draft.servings == 4)
        #expect(draft.reader == .lineByLine)
        #expect(draft.ingredients.map(\.original) == ["200 g ramen", "3 cloves garlic, minced", "salt to taste"])
        #expect(draft.ingredients[0].quantity == 200 && draft.ingredients[0].unit == "g" && draft.ingredients[0].food == "ramen")
        #expect(draft.ingredients[2].quantity == nil && draft.ingredients[2].food == "salt")
        #expect(draft.steps == ["Boil the ramen.", "Fry the garlic and toss."])
    }

    @Test func withoutHeadingsAmountLinesAreIngredientsAndTheRestAreSteps() throws {
        let text = "Pancakes\n2 cups flour\n2 large eggs\nWhisk everything together until smooth and cook on a hot pan."
        let draft = try #require(PastedRecipeReader.readLineByLine(text, languages: Self.english))
        #expect(draft.name == "Pancakes")
        #expect(draft.ingredients.count == 2)
        #expect(draft.steps == ["Whisk everything together until smooth and cook on a hot pan."])
        #expect(draft.servings == 1)
    }

    @Test func spanishHeadingsAndConnectorsRead() throws {
        let text = "Tortitas\nPara 2 personas\nIngredientes\n2 tazas de harina\nPreparación\nMezclar todo."
        let draft = try #require(PastedRecipeReader.readLineByLine(text, languages: Self.spanish))
        #expect(draft.servings == 2)
        #expect(draft.ingredients.first?.food == "harina")
        #expect(draft.steps == ["Mezclar todo."])
    }

    @Test func textWithNoIngredientLineReadsAsNothing() {
        #expect(PastedRecipeReader.readLineByLine("Just a note about dinner.\nNothing to cook.", languages: Self.english) == nil)
    }

    @Test func longTextIsCutAtTheLimitAndSaysSo() {
        let (cut, wasCut) = PastedRecipeReader.boundedText(String(repeating: "a", count: 4_100))
        #expect(cut.count == PastedRecipeReader.maxPastedCharacters && wasCut)
        let (kept, keptCut) = PastedRecipeReader.boundedText("2 cups flour")
        #expect(kept == "2 cups flour" && !keptCut)
    }

    // MARK: - The model's answer

    @Test func theModelsAnswerIsTrimmedCappedAndReadByTheLineParser() throws {
        let draft = try #require(PastedRecipeReader.modelDraft(
            name: "  Soup  ", servings: 900,
            ingredients: [
                .init(text: "1 1/2 cups broth", amount: "1 1/2", unit: "cups", food: "broth"),
                .init(text: "a pinch of salt", amount: "", unit: "", food: "salt"),
                .init(text: "garnish", amount: "", unit: "", food: "  ")
            ],
            steps: ["Simmer.", "  "], languages: Self.english))
        #expect(draft.name == "Soup")
        #expect(draft.servings == RecipeWebImporter.maxImportedServings)
        #expect(draft.reader == .model)
        #expect(draft.ingredients.count == 2, "a line with no food is dropped")
        #expect(draft.ingredients[0].quantity == 1.5 && draft.ingredients[0].unit == "cup")
        #expect(draft.ingredients[1].quantity == nil && draft.ingredients[1].food == "salt")
        #expect(draft.steps == ["Simmer."])
        #expect(PastedRecipeReader.modelDraft(name: "x", servings: 1, ingredients: [], steps: [], languages: Self.english) == nil)
    }

    @Test func theInstructionsAskForWordsOnlyAndKeepFoodNamesEnglish() {
        let english = PastedRecipeReader.instructions(for: .english)
        #expect(english.contains("Do not output nutrition"))
        #expect(!english.contains("Spanish"))
        let spanish = PastedRecipeReader.instructions(for: AIPromptLanguage(language: .spanish))
        #expect(spanish.contains("Always write each food name in English"))
    }

    // MARK: - Binding

    @Test func eachLineBindsConfidentForCheckOrNotAtAll() {
        let (catalog, ramen) = Self.ramenCatalog()
        let draft = PastedRecipeDraft(name: "Bowl", servings: 1, ingredients: [
            PastedIngredientLine(original: "200 g ramen", quantity: 200, unit: "g", food: "ramen"),
            PastedIngredientLine(original: "2 large ramen", quantity: 2, unit: "each", food: "ramen"),
            PastedIngredientLine(original: "1 cup dragonfruit sauce", quantity: 1, unit: "cup", food: "dragonfruit sauce"),
            PastedIngredientLine(original: "salt to taste", quantity: nil, unit: nil, food: "salt")
        ], steps: [], reader: .model)
        let rows = PastedRecipeReader.rows(for: draft, catalog: catalog)
        #expect(rows.map(\.match) == [.confident, .check, .noMatch, .confident])
        #expect(rows[0].input.selectedFoodItemId == ramen.id && rows[0].input.quantity == 200 && rows[0].input.unit == "g")
        #expect(rows[1].input.selectedFoodItemId == ramen.id, "a count the row cannot weigh stays bound, to check")
        #expect(rows[2].input.selectedFoodItemId == nil && rows[2].input.name == "dragonfruit sauce")
        #expect(rows[3].input.selectedFoodItemId == nil && rows[3].input.name == "salt",
                "a seasoning with no amount counts nothing and needs no look; it is never guessed")
        #expect(rows[3].original == "salt to taste")
    }

    /// Found 2026-11-30: an unmatched row was built from its name alone, so "Make a recipe for it"
    /// opened with no Makes. The amount and unit the line states now ride on the unbound row.
    @Test func anUnmatchedLineKeepsItsAmountAndUnit() throws {
        let (catalog, _) = Self.ramenCatalog()
        let draft = PastedRecipeDraft(name: "Bowl", servings: 1, ingredients: [
            PastedIngredientLine(original: "1 cup dragonfruit sauce", quantity: 1, unit: "cup", food: "dragonfruit sauce"),
            PastedIngredientLine(original: "450 ml prepared plum dressing", quantity: 450, unit: "ml", food: "prepared plum dressing"),
            PastedIngredientLine(original: "2 quince", quantity: 2, unit: "serving", food: "quince"),
            PastedIngredientLine(original: "salt to taste", quantity: nil, unit: nil, food: "salt")
        ], steps: [], reader: .lineByLine)
        let rows = PastedRecipeReader.rows(for: draft, catalog: catalog)
        #expect(rows.map(\.match) == [.noMatch, .noMatch, .noMatch, .confident], "salt with no amount is a seasoning that counts nothing")
        #expect(rows[0].input.quantity == 1 && rows[0].input.unit == "cup" && rows[0].input.name == "dragonfruit sauce")
        #expect(rows[1].input.quantity == 450 && rows[1].input.unit == "ml")
        #expect(rows[2].input.quantity == 2 && rows[2].input.unit == "serving", "a bare count stays a count")
        #expect(rows[3].input.quantity == 1 && rows[3].input.unit == "serving", "no amount: the editor's own default")
        #expect(rows[0].input.selectedFoodItemId == nil && rows[0].input.protein == 0)
        // What "Make a recipe for it" opens with for those rows (design §12, pick P12a).
        #expect(NewRecipeSeed(row: rows[0].input).makes == RecipeYield(quantity: 1, unit: "cup"))
        #expect(NewRecipeSeed(row: rows[1].input).makes == RecipeYield(quantity: 450, unit: "ml"))
        #expect(NewRecipeSeed(row: rows[2].input).makes == nil)
        // An amount out of range is not carried.
        let huge = PastedIngredientLine(original: "90000 g gravel", quantity: 90_000, unit: "g", food: "gravel")
        let hugeRow = PastedRecipeReader.bind(huge, catalog: catalog)
        #expect(hugeRow.input.quantity == 1 && hugeRow.input.unit == "serving")
    }

    /// Until 2026-12-02 garlic by the clove bound the thin "Garlic, raw" row, weighed it by the typical
    /// clove and was one to check; USDA's other row of raw garlic states the clove itself.
    @Test func aTypicalSizeBindIsBoundToThatSizeAndMarkedToCheck() throws {
        let line = PastedIngredientLine(original: "3 cloves garlic, minced", quantity: 3, unit: "each", food: "garlic")
        let shipped = FoodCatalog.bundled()
        try #require(shipped.bundledCount > 100_000, "the shipped catalog must be loaded")
        let own = PastedRecipeReader.bind(line, catalog: shipped)
        #expect(own.match == .confident && own.input.quantity == 3 && own.input.unit == "each" && own.input.portion == nil)
        // A row that states no clove is still weighed by the typical one, and is one to check.
        let thin = FoodItem(name: "Garlic, raw", servingSize: 100, servingUnit: "g",
                            macros: Macros(protein: 6, carbs: 33, fat: 1), micronutrients: Micronutrients(),
                            category: "Vegetables and Vegetable Products", source: .usda, dataType: .srLegacy, tags: [])
        let row = PastedRecipeReader.bind(line, catalog: FoodCatalog(source: InMemoryBundledFoodSource([thin])))
        #expect(row.match == .check && row.input.selectedFoodItemId == thin.id && row.input.quantity == 3)
        #expect(row.input.portion?.source == .typicalSize)
    }

    @Test func aMatchThatAddsAVarietyIsToCheckButPreparationWordsAreNot() {
        // Owner decision 2026-11-15: "300 g spaghetti" quietly bound to spinach spaghetti.
        #expect(!PastedRecipeReader.nameAddsOnlyPreparation("Spaghetti, spinach, cooked", query: "spaghetti"))
        #expect(!PastedRecipeReader.nameAddsOnlyPreparation("Spaghetti, protein-fortified, dry", query: "spaghetti"))
        #expect(PastedRecipeReader.nameAddsOnlyPreparation("Garlic, raw", query: "garlic"))
        #expect(PastedRecipeReader.nameAddsOnlyPreparation("Tomatoes, raw", query: "tomato"))
        #expect(PastedRecipeReader.nameAddsOnlyPreparation("Chicken breast, roasted", query: "chicken breasts"))
        #expect(PastedRecipeReader.nameAddsOnlyPreparation("Cheese, parmesan, grated", query: "grated parmesan"))
        #expect(PastedRecipeReader.nameAddsOnlyPreparation("Butter, salted", query: "butter"))
    }

    /// Bound to spinach spaghetti and marked to check until the owner picked the dry pasta (2026-12-03).
    @Test func spaghettiOnTheShippedCatalogIsTheDryPasta() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        let line = PastedIngredientLine(original: "300 g spaghetti", quantity: 300, unit: "g", food: "spaghetti")
        let row = PastedRecipeReader.bind(line, catalog: catalog)
        #expect(row.input.name == "Pasta, dry, enriched" && row.match == .confident, "bound to \(row.input.name)")
    }

    /// The owner's import of 2026-12-01: "2 tbsp flour" bound "Flour, 00", a row with no cup or spoon,
    /// so the line showed "Conversion unavailable"; "2 oz mozzarella" bound the nonfat cheese. Among
    /// the rows that are the food the shortest name led. A recipe's bare "flour" is all-purpose wheat
    /// flour and its bare "mozzarella" the whole-milk cheese, and both weigh on the row's own data:
    /// the first flour default stated only a 30 g reference amount, so its spoon was a typical size
    /// and a row to check (2026-12-02).
    @Test func aBareFlourAndABareMozzarellaBindThePlainRowAndTheSpoonCanBeWeighed() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        let (flour, flourItem) = try Self.bound("2 tbsp flour", 2, "tbsp", "flour", catalog)
        #expect(flourItem.name == "Wheat flour, white, all-purpose, enriched, bleached")
        #expect(flour.match == .confident && flour.input.portion == nil, "two tablespoons of flour weigh on the row's own cup")
        let grams = RecipeIngredient(foodItemId: flourItem.id, quantity: flour.input.quantity, unit: flour.input.unit)
            .servingConversion(using: flourItem)?.grams
        #expect(grams.map { abs($0 - 125.0 / 8) < 0.5 } == true, "2 tbsp = 1/8 of USDA's 125 g cup, not \(grams ?? -1)")

        let (mozzarella, mozzarellaItem) = try Self.bound("2 oz mozzarella", 2, "oz", "mozzarella", catalog)
        #expect(mozzarellaItem.name == "Cheese, mozzarella, whole milk")
        #expect(mozzarella.input.quantity == 2 && mozzarella.input.unit == "oz")
        #expect(mozzarella.match == .confident, "the hand-picked row for exactly what was typed")

        // A line that names its variety keeps it.
        #expect(try Self.bound("1 cup almond flour", 1, "cup", "almond flour", catalog).1.name.lowercased().contains("almond"))
        #expect(try Self.bound("1 cup bread flour", 1, "cup", "bread flour", catalog).1.name.lowercased().contains("bread"))
        #expect(try Self.bound("2 oz part-skim mozzarella", 2, "oz", "part-skim mozzarella", catalog).1.name.lowercased().contains("part"))
    }

    /// The owner's plain defaults of 2026-12-02. Before, each bare word bound the shortest name among
    /// the rows that are the food: sheep's milk, turbinado sugar, tofu mayonnaise, light sour cream,
    /// low-fat yogurt and part-skim ricotta. Each now binds USDA's regular row, as a confident bind,
    /// and its usual recipe amount weighs on the row's own cup or spoon (never a typical size).
    @Test func theOwnersPlainDefaultsBindTheRegularRowAndWeighTheirAmounts() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        let lines: [(original: String, quantity: Double, unit: String, food: String, name: String, grams: Double)] = [
            ("1 cup milk", 1, "cup", "milk", "Milk, whole, 3.25% milkfat, with added vitamin D", 244),
            ("2 tbsp milk", 2, "tbsp", "milk", "Milk, whole, 3.25% milkfat, with added vitamin D", 30),
            ("1 cup sugar", 1, "cup", "sugar", "Sugars, granulated", 200),
            ("2 tbsp sugar", 2, "tbsp", "sugar", "Sugars, granulated", 25.2),
            ("1/4 cup mayonnaise", 0.25, "cup", "mayonnaise", "Mayonnaise, regular", 55),
            ("2 tbsp mayonnaise", 2, "tbsp", "mayonnaise", "Mayonnaise, regular", 27.6),
            ("1/2 cup sour cream", 0.5, "cup", "sour cream", "Cream, sour, cultured", 115),
            ("1 cup yogurt", 1, "cup", "yogurt", "Yogurt, plain, whole milk", 245),
            ("1 cup ricotta", 1, "cup", "ricotta", "Cheese, ricotta, whole milk", 246),
            ("1 cup ricotta cheese", 1, "cup", "ricotta cheese", "Cheese, ricotta, whole milk", 246)
        ]
        for line in lines {
            let (row, item) = try Self.bound(line.original, line.quantity, line.unit, line.food, catalog)
            #expect(item.name == line.name, "\(line.original) binds \(line.name), not \(item.name)")
            #expect(row.match == .confident, "\(line.original) is a confident bind")
            #expect(row.input.portion == nil, "\(line.original) weighs on the row's own data, not a typical size")
            let grams = RecipeIngredient(foodItemId: item.id, quantity: row.input.quantity, unit: row.input.unit)
                .servingConversion(using: item)?.grams
            #expect(grams.map { abs($0 - line.grams) <= line.grams * 0.02 } == true,
                    "\(line.original) weighs about \(line.grams) g, not \(grams ?? -1)")
        }

        // A line that names its variety keeps it, and is not lifted to a confident bind by the list.
        for (original, food, word) in [
            ("1 cup oat milk", "oat milk", "oat"), ("1 cup brown sugar", "brown sugar", "brown"),
            ("1/2 cup light sour cream", "light sour cream", "light"), ("1 cup greek yogurt", "greek yogurt", "greek")
        ] {
            #expect(try Self.bound(original, 1, "cup", food, catalog).1.name.lowercased().contains(word), "\(original) keeps its variety")
        }
    }

    /// A recipe's bare egg is a hen's (the owner, 2026-12-02): "1 egg" bound a duck's egg of 70 g as a
    /// confident match. One egg, and each of several, weighs the row's own 50.3 g egg; a line that names
    /// another egg or a part of one keeps it.
    @Test func aBareEggIsAHensEggOfItsOwnWeight() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        for (original, quantity, food) in [
            ("1 egg", 1.0, "egg"), ("1 egg, beaten", 1, "egg, beaten"), ("3 eggs", 3, "eggs"), ("2 large eggs", 2, "eggs")
        ] {
            let (row, item) = try Self.bound(original, quantity, "each", food, catalog)
            #expect(item.name == "Eggs, Grade A, Large, egg whole", "\(original) binds \(item.name)")
            #expect(row.match == .confident && row.input.portion == nil, "\(original)")
            let grams = RecipeIngredient(foodItemId: item.id, quantity: row.input.quantity, unit: row.input.unit)
                .servingConversion(using: item)?.grams
            #expect(grams.map { abs($0 - quantity * 50.3) < 0.1 } == true, "\(original) weighs \(grams ?? -1) g")
        }
        #expect(try Self.bound("1 duck egg", 1, "each", "duck egg", catalog).1.name.contains("duck"))
        #expect(try Self.bound("1 egg yolk", 1, "each", "egg yolk", catalog).1.name.contains("yolk"))
    }

    /// Binds one pasted line and fetches the row it bound.
    private static func bound(
        _ original: String, _ quantity: Double, _ unit: String, _ food: String, _ catalog: FoodCatalog
    ) throws -> (PastedIngredientRow, FoodItem) {
        let row = PastedRecipeReader.bind(
            PastedIngredientLine(original: original, quantity: quantity, unit: unit, food: food), catalog: catalog)
        let item = try #require(row.input.selectedFoodItemId.flatMap { catalog.items(ids: [$0]).first }, "\(original) binds a food")
        return (row, item)
    }

    // MARK: - Lines with no nutrition

    @Test func rowsAndLinesWithNoNutritionAreCounted() {
        let rows = [
            ManualRecipeIngredientInput(name: "dragonfruit sauce"),
            ManualRecipeIngredientInput(name: "salt and pepper to taste"),
            ManualRecipeIngredientInput(name: "olive oil", fat: 14),
            ManualRecipeIngredientInput(name: ""),
            ManualRecipeIngredientInput(name: "Ramen", selectedFoodItemId: UUID())
        ]
        #expect(RecipeNutritionGaps.rowsWithoutNutrition(rows) == 1)

        func food(_ name: String, fat: Int, category: String, source: FoodItemSource) -> FoodItem {
            FoodItem(name: name, servingSize: 1, servingUnit: "serving",
                     macros: Macros(protein: 0, carbs: 0, fat: fat), micronutrients: Micronutrients(),
                     category: category, source: source, tags: [])
        }
        let salt = food("salt and pepper", fat: 0, category: "custom ingredient", source: .manual)
        let shared = food("sauce", fat: 0, category: "recipe ingredient", source: .manual)
        let oil = food("olive oil", fat: 14, category: "custom ingredient", source: .manual)
        let water = food("Water", fat: 0, category: "Beverages", source: .usda)
        #expect(salt.isCustomIngredientWithoutNutrition && shared.isCustomIngredientWithoutNutrition)
        #expect(!oil.isCustomIngredientWithoutNutrition && !water.isCustomIngredientWithoutNutrition)

        let recipe = RecipeDefinition(
            name: "Bowl", servings: 2,
            ingredients: [salt, oil, water, shared].map { RecipeIngredient(foodItemId: $0.id, quantity: 1, unit: "serving") },
            source: "manual", createdAt: .now, updatedAt: .now)
        #expect(RecipeNutritionGaps.linesWithoutNutrition(in: recipe, foodItems: [salt, oil, water, shared]) == 1,
                "the shared sauce; salt and pepper never leave a recipe's totals low (owner 2026-12-02)")
    }

    // MARK: - Editor seed

    @Test func theSeedNotesOnlyRowsToLookAtAndANotePassesOnceAnotherFoodIsPicked() throws {
        let (catalog, ramen) = Self.ramenCatalog()
        let draft = PastedRecipeDraft(name: "Bowl", servings: 2, ingredients: [
            PastedIngredientLine(original: "200 g ramen", quantity: 200, unit: "g", food: "ramen"),
            PastedIngredientLine(original: "1 cup dragonfruit sauce", quantity: 1, unit: "cup", food: "dragonfruit sauce")
        ], steps: ["Cook."], reader: .lineByLine, wasShortened: true)
        let seed = PastedRecipeSeed(draft: draft, rows: PastedRecipeReader.rows(for: draft, catalog: catalog))
        #expect(seed.rowNotes.count == 1)
        let unmatched = try #require(seed.firstUnmatchedRowID)
        let note = try #require(seed.rowNotes[unmatched])
        #expect(note.match == .noMatch && note.original == "1 cup dragonfruit sauce")
        var row = try #require(seed.ingredients.first { $0.id == unmatched })
        #expect(note.applies(to: row))
        row.selectedFoodItemId = ramen.id
        #expect(!note.applies(to: row))
        #expect(seed.steps.map(\.text) == ["Cook."])
        let readNote = try #require(PastedReadNote(seed: seed))
        #expect(readNote.readLineByLine && readNote.wasShortened)
    }

    @Test func aModelReadWithinTheLimitOpensWithNoReadNote() {
        let draft = PastedRecipeDraft(name: "Bowl", servings: 1, ingredients: [], steps: [], reader: .model)
        #expect(PastedReadNote(seed: PastedRecipeSeed(draft: draft, rows: [])) == nil)
    }

    // MARK: - Audit payload

    @Test func thePayloadRecordsOnlyTheTextsLength() {
        let payload = RecipeTextParsePayload(pastedTextCharCount: 1_234)
        #expect(payload.payloadKind == "recipe-text-parse")
        #expect(payload.includedFieldNames == ["pastedTextCharCount"])
        let spanish = RecipeTextParsePayload(pastedTextCharCount: 10, promptLanguage: AIPromptLanguage(language: .spanish))
        #expect(spanish.includedFieldNames == ["pastedTextCharCount", "promptLanguage"])
        #expect(!MemoryAgent.allowedPayloadKinds.contains("recipe-text-parse"))
    }
}
