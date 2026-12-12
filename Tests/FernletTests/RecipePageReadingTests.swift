import Foundation
import Testing
import AIContext
import FernletDomainModel
import FoodCatalog
import WebScrapingKit
@testable import AIProviders
@testable import Fernlet

/// A web page with no recipe data of its own, read as pasted recipe text is (2026-12-12): its servings, its
/// steps and a serving's nutrition, and nothing of what a page puts around its recipe.
@MainActor
struct RecipePageReadingTests {
    private static let english = InputLanguages([.english])

    private static let page = """
    <html><body><ul><li>5 Easy Salads</li><li>Contact</li></ul><h1>Crispy Potatoes</h1>
    <p>I grew up eating these.</p><div>Serves 4</div><h2>Ingredients</h2>
    <ul><li><div>2</div> <div>lb</div>
    <div>potatoes</div></li><li>3 tablespoons olive oil</li><li>1 teaspoon salt</li></ul>
    <h2>Method</h2><ol><li>Boil the potatoes 10 minutes and drain.</li><li>Toss with the oil and salt.</li>
    <li>Roast 40 minutes, turning once.</li></ol><h3>Comments</h3><p>Dee: I added 1 cup cheese!</p>
    <h3>More</h3><ul><li>3 Bean Chili</li><li>Bake the best bread</li></ul></body></html>
    """

    private static func text() throws -> String {
        try #require(HTMLScraper.cleanedBodyText(from: page, decodingNumericEntities: true, keepingLines: true))
    }

    private static func reading(_ lines: [String], servings: Int = 4, steps: [String], name: String = "Crispy Potatoes") -> PastedRecipeDraft? {
        PastedRecipeReader.modelDraft(
            name: name, servings: servings,
            ingredients: lines.map { .init(text: $0, amount: "", unit: "", food: $0) }, steps: steps, languages: english)
    }

    private static let steps = ["Boil the potatoes 10 minutes and drain.", "Toss with the oil and salt.", "Roast 40 minutes, turning once."]

    @Test func theInstructionsAreThePastedOnesWithAPagesOpening() {
        let page = RecipeWebImporter.pageInstructions(for: .english)
        #expect(page.hasPrefix("You read the one main cooking recipe from the text of a web page. Skip menus, comments, ratings, adverts and links to other recipes.\nGive the recipe's name, how many servings it makes"))
        let pasted = PastedRecipeReader.instructions(for: .english)
        #expect(pasted.hasPrefix("You read one cooking recipe that a person pasted as plain text.\n"))
        #expect(page.split(separator: "\n").dropFirst() == pasted.split(separator: "\n").dropFirst())
        #expect(RecipeWebImporter.pageInstructions(for: AIPromptLanguage(language: .spanish)).contains("Always write each food name in English"))
    }

    @Test func thePagesLinesAreKept() throws {
        let lines = try Self.text().components(separatedBy: "\n")
        #expect(lines.contains("2 lb potatoes"), "a list item's parts are one line")
        #expect(lines.contains("Serves 4") && lines.contains("3 tablespoons olive oil"))
        let flat = HTMLScraper.cleanedBodyText(from: Self.page, decodingNumericEntities: true)
        #expect(flat?.contains("\n") == false, "the other callers still get one line")
        #expect(flat == lines.joined(separator: " "))
        #expect(HTMLScraper.cleanedBodyText(from: "<p>1 egg<br>2 < 3<b", decodingNumericEntities: true, keepingLines: true) == "1 egg\n2 < 3<b")
    }

    @Test func servingsStepsAndAServingsNutritionAreThePages() throws {
        let text = try Self.text()
        let draft = try RecipeWebImporter.groundedDraft(
            Self.reading(["2 lb potatoes", "3 tablespoons olive oil", "1 teaspoon salt"], steps: Self.steps), in: text, languages: Self.english)
        let catalog = FoodCatalog.bundled()
        let address = try #require(URL(string: "https://example.com/potatoes"))
        let recipe = try RecipeWebImporter.pageRecipe(from: draft, sourceURL: address, catalog: catalog)
        #expect(recipe.servings == 4)
        #expect(recipe.steps?.map(\.text) == Self.steps)
        #expect(recipe.ingredients == ["2 lb potatoes", "3 tablespoons olive oil", "1 teaspoon salt"])
        #expect(recipe.summary.hasPrefix("Boil the potatoes"))
        var whole = draft
        whole.servings = 1
        let batch = try RecipeWebImporter.pageRecipe(from: whole, sourceURL: address, catalog: catalog)
        #expect(batch.fat > 30 && abs(batch.fat - recipe.fat * 4) <= 4, "a serving's, not the batch's: \(batch.fat) and \(recipe.fat)")
    }

    /// The model left the oil and a step out: both come back, and nothing else of the page does.
    @Test func whatTheModelLeftOutComesBackFromTheRecipeOnly() throws {
        let draft = try RecipeWebImporter.groundedDraft(
            Self.reading(["2 lb potatoes", "1 teaspoon salt"], steps: [Self.steps[0], Self.steps[2]]), in: Self.text(), languages: Self.english)
        #expect(draft.ingredients.map(\.original) == ["2 lb potatoes", "3 tablespoons olive oil", "1 teaspoon salt"])
        #expect(draft.steps == Self.steps)
    }

    @Test func whatIsNotOnThePageIsDropped() throws {
        let draft = try RecipeWebImporter.groundedDraft(
            Self.reading(["2 lb potatoes", "2 cups cream"], servings: 12, steps: [Self.steps[0], "Bake at 400F for 25 minutes with the cream."]),
            in: Self.text(), languages: Self.english)
        #expect(!draft.ingredients.contains { $0.original.contains("cream") })
        #expect(draft.servings == 4, "the page says four")
        #expect(draft.steps == [Self.steps[0]])
    }

    @Test func aReadingWithNothingOfThePageIsIncomplete() throws {
        let text = try Self.text()
        for reading in [nil, Self.reading(["2 cups cream"], steps: []), Self.reading(["2 lb potatoes"], steps: [], name: " ")] {
            #expect(throws: RecipeWebImportError.self) {
                let draft = try RecipeWebImporter.groundedDraft(reading, in: "Nothing here", languages: Self.english)
                Issue.record("read \(draft)")
            }
        }
        #expect(throws: RecipeWebImportError.self) {
            _ = try RecipeWebImporter.groundedDraft(Self.reading(["2 lb potatoes"], steps: [], name: " "), in: text, languages: Self.english)
        }
    }

    @Test func servingsInWordsCount() throws {
        let text = "Toast\nReady in 5 minutes! Serves two.\n2 slices bread\n1 tbsp butter"
        #expect(try RecipeWebImporter.groundedDraft(
            Self.reading(["2 slices bread"], servings: 2, steps: [], name: "Toast"), in: text, languages: Self.english).servings == 2)
    }

    /// A page with no servings on it is one serving, as before.
    @Test func noStatedServingsIsOne() throws {
        let text = "Toast\n2 slices bread\n1 tbsp butter\nToast the bread and butter it."
        let draft = try RecipeWebImporter.groundedDraft(
            Self.reading(["2 slices bread", "1 tbsp butter"], servings: 2, steps: ["Toast the bread and butter it."], name: "Toast"), in: text, languages: Self.english)
        #expect(draft.servings == 1)
    }
}
