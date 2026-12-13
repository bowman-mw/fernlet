// SharedRecipePageLinesTests.swift
// FernletTests
//
// A page shared to Fernlet with no recipe data of its own is read line by line (2026-12-12): its menu,
// buttons, comments and other recipes join neither the ingredients, the steps nor the notes. The pages are
// made up. The model is not run: its answer is given where one is needed, and AI is off in every read.

import Foundation
import Testing
import AIContext
import FernletDomainModel
import WebScrapingKit
@testable import AIProviders

@MainActor
struct SharedRecipePageLinesTests {
    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    /// Italian lines and their English, for a translator that is always ready.
    private struct TableTranslator: RecipeTranslating {
        var english: [String: String] = [:]
        nonisolated var destination: AIDestination { .onDeviceFoundationModels }
        nonisolated func standing(from source: String, to target: String) async -> RecipeTranslatorStanding { .ready }
        nonisolated func translate(_ lines: [String], from source: String, to target: String) async throws -> [String] {
            lines.map { english[$0] ?? $0 }
        }
    }

    private nonisolated static let english = InputLanguages([.english])
    private nonisolated static let address = URL(string: "https://recipes.example.com/soup")!

    private static func read(_ body: String, translation: RecipeTextTranslation? = nil) async -> PastedRecipeDraft? {
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(
            AIDeviceCapability(onDeviceFoundationModels: false)))
        let gate = FernletAIGate(router: router, quotaStore: NoQuota(), intent: .off)
        return await SharedRecipePageReader.read(
            fetchedHTML: "<html><body>\(menu)\(body)\(after)</body></html>", sourceURL: address,
            aiEnabled: false, gate: gate, translation: translation)?.draft
    }

    private static func text(_ body: String) throws -> String {
        try #require(HTMLScraper.cleanedBodyText(
            from: "<html><body>\(menu)\(body)\(after)</body></html>", decodingNumericEntities: true, keepingLines: true))
    }

    /// The model's answer, its lines quoted as given.
    private static func answer(_ lines: [String], steps: [String]) throws -> PastedRecipeDraft {
        try #require(PastedRecipeReader.modelDraft(
            name: "Lentil Soup", servings: 1, ingredients: lines.map { .init(text: $0, amount: "", unit: "", food: $0) },
            steps: steps, languages: english))
    }

    private nonisolated static let menu = "<div><a>Home</a> <a>Recipes</a> <button>Subscribe</button></div><ul><li>5 Easy Salads</li><li>Contact</li></ul>"
    private nonisolated static let after = """
        <h3>Comments</h3><div><b>Dee</b><p>I added 1 cup cheese and it was lovely!</p></div>
        <div><b>Sam R.</b><p>Use 2 tablespoons butter instead of the oil. Bake it 10 minutes longer.</p></div>
        <button>Post comment</button><h3>More recipes</h3><ul><li>3 Bean Chili</li><li>Bake the best bread</li></ul>
        """
    private nonisolated static let ingredients = ["2 tablespoons olive oil", "1 onion, chopped", "6 cups vegetable stock"]
    private nonisolated static let steps = ["Heat the oil and soften the onion for 8 minutes.", "Add the stock and simmer for 25 minutes."]

    /// One recipe on four shapes of page, its title straight above its list.
    private nonisolated static let shapes: [String: String] = [
        "lists": "<h1>Lentil Soup</h1><h2>INGREDIENTS</h2><ul><li>" + ingredients.joined(separator: "</li><li>")
            + "</li></ul><h2>Directions</h2><ol><li>" + steps.joined(separator: "</li><li>") + "</li></ol>",
        "br": "<h1>Lentil Soup</h1><p><b>Ingredients</b><br>" + ingredients.joined(separator: "<br>")
            + "</p><p><b>Method</b><br/>" + steps.joined(separator: "<br/>") + "</p>",
        "divs": "<div>Lentil Soup</div><div>Ingredients</div><div>" + ingredients.joined(separator: "</div><div>")
            + "</div><div>Instructions</div><div>" + steps.joined(separator: "</div><div>") + "</div>",
        "buttons": "<h1>Lentil Soup</h1><div>6 bowls</div><button>Save</button> <button>Pin</button> <button>Print</button><h2>Ingredients</h2>"
            + "<table><tr><td>2 tablespoons</td><td>olive oil</td></tr><tr><td>1</td><td>onion, chopped</td></tr>"
            + "<tr><td>6 cups</td><td>vegetable stock</td></tr></table><h2>Method</h2><p>" + steps.joined(separator: "</p><p>") + "</p>"
    ]

    @Test(arguments: shapes.keys.sorted())
    func onlyTheRecipeIsReadWithAIOff(shape: String) async throws {
        let body = try #require(Self.shapes[shape])
        let draft = try #require(await Self.read(body))
        #expect(draft.reader == .lineByLine)
        #expect(draft.ingredients.map(\.original) == Self.ingredients)
        #expect(draft.steps == Self.steps)
        #expect(draft.notes.isEmpty, "a page's comments are no notes: \(draft.notes)")
    }

    /// The model left the stock and a step out: they come back, and none of the menu or the comments does.
    @Test(arguments: shapes.keys.sorted())
    func theModelsAnswerTakesNothingOfThePageAroundIt(shape: String) throws {
        let body = try #require(Self.shapes[shape])
        let text = try Self.text(body)
        let answer = try Self.answer(Array(Self.ingredients.prefix(2)), steps: Self.steps)
        let draft = try #require(PastedRecipeReader.checked(answer, in: text, languages: Self.english, isPage: true))
        #expect(draft.ingredients.map(\.original) == Self.ingredients)
        #expect(draft.steps == Self.steps)
        #expect(draft.notes.isEmpty)
    }

    /// The model quoted a comment as an ingredient, as it did on this Mac's model: the line and the comment go.
    @Test func anIngredientQuotedFromACommentIsDropped() throws {
        let body = try #require(Self.shapes["lists"])
        let text = try Self.text(body)
        let answer = try Self.answer(Self.ingredients + ["1 cup cheese", "butter"], steps: Self.steps)
        let draft = try #require(PastedRecipeReader.checked(answer, in: text, languages: Self.english, isPage: true))
        #expect(draft.ingredients.map(\.original) == Self.ingredients)
        #expect(draft.notes.isEmpty)
        // A list below the method is the recipe's.
        let below = "Salad\nMethod\nToss everything together.\nFor the dressing\n2 tbsp oil\n1 tbsp vinegar"
        let dressing = try Self.answer(["2 tbsp oil", "1 tbsp vinegar"], steps: ["Toss everything together."])
        let dressed = try #require(PastedRecipeReader.checked(dressing, in: below, languages: Self.english, isPage: true))
        #expect(dressed.ingredients.count == 2)
    }

    /// The same text pasted is all the recipe's, as before: nothing of it is left out.
    @Test func pastedTextIsCheckedAsBefore() throws {
        let body = try #require(Self.shapes["lists"])
        let text = try Self.text(body)
        let answer = try Self.answer(Self.ingredients, steps: Self.steps)
        let pasted = try #require(PastedRecipeReader.checked(answer, in: text, languages: Self.english, isPage: false))
        let grounded = try #require(PastedRecipeReader.grounded(answer, in: text, languages: Self.english))
        #expect(pasted == PastedRecipeReader.keepingReadSteps(grounded, from: text, languages: Self.english))
        #expect(pasted.ingredients.contains { $0.original == "5 Easy Salads" })
    }

    @Test func aSauceInItsOwnListAndTheRecipesNotesStay() async throws {
        let body = "<h1>Chicken Bowls</h1><h2>Ingredients</h2><h3>For the bowls</h3><ul><li>1 lb chicken thighs</li><li>2 cups cooked rice</li></ul>"
            + "<h3>For the peanut sauce</h3><ul><li>1/4 cup peanut butter</li><li>2 tablespoons soy sauce</li></ul>"
            + "<h2>Method</h2><ol><li>Grill the chicken for 12 minutes.</li><li>Whisk the peanut butter and soy sauce.</li></ol>"
            + "<h3>Notes</h3><p>Keeps 3 days in the fridge.</p>"
        let lines = ["1 lb chicken thighs", "2 cups cooked rice", "1/4 cup peanut butter", "2 tablespoons soy sauce"]
        let steps = ["Grill the chicken for 12 minutes.", "Whisk the peanut butter and soy sauce."]
        let off = try #require(await Self.read(body))
        let answer = try Self.answer(lines, steps: steps)
        let text = try Self.text(body)
        let read = try #require(PastedRecipeReader.checked(answer, in: text, languages: Self.english, isPage: true))
        for draft in [off, read] {
            #expect(draft.ingredients.map(\.original) == lines)
            #expect(draft.steps == steps)
            #expect(draft.notes.contains("Keeps 3 days in the fridge."))
            #expect(draft.notes.contains("Peanut sauce: 1/4 cup peanut butter, 2 tablespoons soy sauce"))
            #expect(!draft.notes.contains("cheese") && !draft.notes.contains("Chili"))
        }
    }

    /// Menus and other recipes open with a number too; a page of them alone is no recipe.
    @Test func aPageWithNoRecipeGivesNothing() async {
        #expect(await Self.read("<h1>Ten things I love about autumn</h1><p>The leaves. Soup.</p>") == nil)
    }

    /// A page without an ingredients heading is still read when it states a measure.
    @Test func aPageWithNoHeadingIsReadByItsMeasures() async throws {
        let draft = try #require(await Self.read("<h1>Toast</h1><p>2 slices bread</p><p>1 tbsp butter</p><p>Toast the bread and butter it.</p>"))
        #expect(Set(draft.ingredients.map(\.original)).isSuperset(of: ["2 slices bread", "1 tbsp butter"]))
    }

    /// Each line is translated by itself, so each keeps the words it was written in.
    @Test func aPageInAnotherLanguageIsTranslatedLineByLine() async throws {
        let body = "<h1>Pasta con salsiccia e noci</h1><h2>Ingredienti</h2><ul><li>400 g tagliatelle fresche</li><li>30 g parmigiano</li></ul>"
            + "<h2>Procedimento</h2><p>Tostiamo le noci per 5 minuti in padella.</p>"
        let translator = TableTranslator(english: [
            "400 g tagliatelle fresche": "400 g fresh tagliatelle", "30 g parmigiano": "30 g parmesan cheese",
            "Tostiamo le noci per 5 minuti in padella.": "Toast the walnuts for 5 minutes in a pan."
        ])
        let page = "<html><body>\(body)</body></html>"
        let text = try #require(HTMLScraper.cleanedBodyText(from: page, decodingNumericEntities: true, keepingLines: true))
        let translation = RecipeTextTranslation(aiEnabled: true, translator: translator, localizations: ["en"], log: AIAuditLog())
        guard case .translated(let translated) = await translation.text(SharedRecipePageReader.recipeWindow(of: text)) else {
            Issue.record("not translated")
            return
        }
        #expect(translated.lines.contains { $0.original == "30 g parmigiano" && $0.isIngredient })
        #expect(translated.lines.contains { $0.original == "Tostiamo le noci per 5 minuti in padella." && !$0.isIngredient })
    }
}
