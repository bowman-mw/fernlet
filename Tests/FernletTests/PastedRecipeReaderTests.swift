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
        #expect(rows.map(\.match) == [.confident, .check, .noMatch, .noMatch])
        #expect(rows[0].input.selectedFoodItemId == ramen.id && rows[0].input.quantity == 200 && rows[0].input.unit == "g")
        #expect(rows[1].input.selectedFoodItemId == ramen.id, "a count the row cannot weigh stays bound, to check")
        #expect(rows[2].input.selectedFoodItemId == nil && rows[2].input.name == "dragonfruit sauce")
        #expect(rows[3].input.selectedFoodItemId == nil && rows[3].input.name == "salt",
                "a line with no amount is never guessed: it waits for a food and an amount")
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
        #expect(rows.map(\.match) == [.noMatch, .noMatch, .noMatch, .noMatch])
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

    @Test func aTypicalSizeBindIsBoundToThatSizeAndMarkedToCheck() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        let line = PastedIngredientLine(original: "3 cloves garlic, minced", quantity: 3, unit: "each", food: "garlic")
        let row = PastedRecipeReader.bind(line, catalog: catalog)
        #expect(row.match == .check)
        #expect(row.input.selectedFoodItemId != nil)
        if let portion = row.input.portion {
            #expect(portion.source == .typicalSize && row.input.quantity == 3)
        } else {
            #expect(row.input.unit == "g", "without a matching menu size the line keeps its typical grams")
        }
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

    @Test func spinachSpaghettiOnTheShippedCatalogIsAMatchToCheck() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        let line = PastedIngredientLine(original: "300 g spaghetti", quantity: 300, unit: "g", food: "spaghetti")
        let row = PastedRecipeReader.bind(line, catalog: catalog)
        let name = try #require(row.input.selectedFoodItemId.flatMap { catalog.items(ids: [$0]).first?.name })
        if !PastedRecipeReader.nameAddsOnlyPreparation(name, query: "spaghetti") {
            #expect(row.match == .check, "bound to \(name)")
        }
    }

    /// The owner's import of 2026-12-01: "2 tbsp flour" bound "Flour, 00", a row with no cup or spoon,
    /// so the line showed "Conversion unavailable"; "2 oz mozzarella" bound the nonfat cheese. Among
    /// the rows that are the food the shortest name led. A recipe's bare "flour" is all-purpose wheat
    /// flour and its bare "mozzarella" the whole-milk cheese.
    @Test func aBareFlourAndABareMozzarellaBindThePlainRowAndTheSpoonCanBeWeighed() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        func bound(_ original: String, _ quantity: Double, _ unit: String, _ food: String) throws -> (PastedIngredientRow, FoodItem) {
            let row = PastedRecipeReader.bind(
                PastedIngredientLine(original: original, quantity: quantity, unit: unit, food: food), catalog: catalog)
            let item = try #require(row.input.selectedFoodItemId.flatMap { catalog.items(ids: [$0]).first })
            return (row, item)
        }

        let (flour, flourItem) = try bound("2 tbsp flour", 2, "tbsp", "flour")
        #expect(flourItem.name == "Flour, wheat, all-purpose, enriched, bleached")
        let weighsOnItsOwnData = RecipeIngredient(
            foodItemId: flourItem.id, quantity: flour.input.quantity, unit: flour.input.unit
        ).servingConversion(using: flourItem) != nil
        #expect(weighsOnItsOwnData || flour.input.portion?.source == .typicalSize, "two tablespoons of flour can be weighed")

        let (mozzarella, mozzarellaItem) = try bound("2 oz mozzarella", 2, "oz", "mozzarella")
        #expect(mozzarellaItem.name == "Cheese, mozzarella, whole milk")
        #expect(mozzarella.input.quantity == 2 && mozzarella.input.unit == "oz")

        // A line that names its variety keeps it.
        #expect(try bound("1 cup almond flour", 1, "cup", "almond flour").1.name.lowercased().contains("almond"))
        #expect(try bound("1 cup bread flour", 1, "cup", "bread flour").1.name.lowercased().contains("bread"))
        #expect(try bound("2 oz part-skim mozzarella", 2, "oz", "part-skim mozzarella").1.name.lowercased().contains("part"))
    }

    // MARK: - Lines with no nutrition

    @Test func rowsAndLinesWithNoNutritionAreCounted() {
        let rows = [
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
        #expect(RecipeNutritionGaps.linesWithoutNutrition(in: recipe, foodItems: [salt, oil, water, shared]) == 2)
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
