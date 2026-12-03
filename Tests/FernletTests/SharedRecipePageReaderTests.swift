// SharedRecipePageReaderTests.swift
// FernletTests
//
// Share a recipe into Fernlet (owner picks 2026-11-30): a shared page's own recipe data becomes the
// editor draft in code, a long page's text is cut to the part around its ingredients, and a page's or
// caption's own nutrition is read for the line shown beside Fernlet's totals. Captions here are
// look-alikes written for these tests, shaped like the owner's examples, never a creator's own text.
// The model is not run (AI is off in every read below).

import Foundation
import Testing
import AIContext
import FernletDomainModel
@testable import AIProviders

@MainActor
struct SharedRecipePageReaderTests {
    /// A quota store with nothing recorded, for a gate whose AI is off anyway.
    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    private static func offGate() -> FernletAIGate {
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(
            AIDeviceCapability(onDeviceFoundationModels: false)))
        return FernletAIGate(router: router, quotaStore: NoQuota(), intent: .off)
    }

    private static let page = URL(string: "https://recipes.example.com/soup")!

    private static let soupJSONLD = """
    {"@context":"https://schema.org","@graph":[{"@type":"WebPage","name":"Soup page"},
     {"@type":"Recipe","name":"Green Soup","recipeYield":["4","4 servings"],
      "image":{"@type":"ImageObject","url":"/img/soup.jpg"},
      "recipeIngredient":["2 cups vegetable stock","1 large head broccoli","Olive oil, to taste"],
      "recipeInstructions":[{"@type":"HowToStep","text":"Soften the shallots."},{"@type":"HowToStep","text":"Blend and serve."}],
      "nutrition":{"@type":"NutritionInformation","calories":"420 kcal","proteinContent":"31 g"}}]}
    """

    // MARK: - The page's own recipe data

    @Test func aPagesRecipeDataBecomesTheDraftWithoutTheModel() throws {
        let read = try #require(SharedRecipePageReader.structuredRecipe(fromJSONLD: [Self.soupJSONLD], sourceURL: Self.page))
        #expect(read.draft.name == "Green Soup")
        #expect(read.draft.servings == 4)
        #expect(read.draft.reader == .pageData)
        #expect(read.draft.ingredients.map(\.original) == ["2 cups vegetable stock", "1 large head broccoli", "Olive oil, to taste"])
        #expect(read.draft.ingredients[0].quantity == 2 && read.draft.ingredients[0].unit == "cup")
        #expect(read.draft.ingredients[2].quantity == nil && read.draft.ingredients[2].food == "Olive oil")
        // Seen on the first real page shared in the simulator (2026-11-30): "caster sugar to serve".
        #expect(SharedRecipePageReader.ingredientLine("caster sugar to serve").food == "caster sugar")
        #expect(SharedRecipePageReader.ingredientLine("sunflower oil for frying").food == "sunflower oil")
        #expect(read.draft.steps == ["Soften the shallots.", "Blend and serve."])
        #expect(read.imageURL?.absoluteString == "https://recipes.example.com/img/soup.jpg")
    }

    @Test func thePagesOwnNutritionIsReadAsTheLabelNotTheTotals() throws {
        let read = try #require(SharedRecipePageReader.structuredRecipe(fromJSONLD: [Self.soupJSONLD], sourceURL: Self.page))
        #expect(read.label == SharedPageLabel(calories: 420, protein: 31, origin: .page))
    }

    @Test func aPageWithoutARecipeOrWithoutLinesGivesNothing() {
        let article = #"{"@type":"Article","name":"Ten soups"}"#
        let noLines = #"{"@type":"Recipe","name":"Air","recipeIngredient":[]}"#
        #expect(SharedRecipePageReader.structuredRecipe(fromJSONLD: [article, noLines, "{not json"], sourceURL: Self.page) == nil)
    }

    @Test func anImplausibleOrMissingFigureIsLeftOut() {
        let recipe: [String: Any] = ["nutrition": ["calories": "9999999", "proteinContent": "12 g"]]
        #expect(SharedRecipePageReader.pageLabel(from: recipe) == SharedPageLabel(calories: nil, protein: 12, origin: .page))
        #expect(SharedRecipePageReader.pageLabel(from: ["nutrition": ["sodiumContent": "200 mg"]]) == nil)
    }

    // MARK: - Page text

    @Test func aLongPageIsReadFromItsIngredientsNotItsStory() {
        let story = String(repeating: "We went to the market and the light was lovely. ", count: 120)
        let card = "Green Soup\nIngredients\n2 cups vegetable stock\n1 head broccoli\nMethod\n1. Simmer."
        let comments = "\nComments\nI swapped the ingredients around and loved it!"
        let window = SharedRecipePageReader.recipeWindow(of: story + card + comments)
        #expect(window.count <= PastedRecipeReader.maxPastedCharacters)
        #expect(window.contains("2 cups vegetable stock"))
        #expect(window.contains("Green Soup"))
    }

    @Test func aShortPageIsReadWhole() {
        #expect(SharedRecipePageReader.recipeWindow(of: "Toast\n2 slices bread") == "Toast\n2 slices bread")
    }

    @Test func pageTextWithoutRecipeDataIsReadLineByLineWhenAIIsOff() async throws {
        let text = "Green Soup\nServes 2\nIngredients\n2 cups vegetable stock\n1 head broccoli\nMethod\n1. Simmer everything."
        let read = try #require(await SharedRecipePageReader.read(
            jsonLD: [], pageText: text, sourceURL: Self.page, aiEnabled: false, gate: Self.offGate()))
        #expect(read.draft.reader == .lineByLine)
        #expect(read.draft.name == "Green Soup")
        #expect(read.draft.servings == 2)
        #expect(read.draft.ingredients.count == 2)
        #expect(read.label == nil)
    }

    @Test func recipeDataWinsOverThePagesText() async throws {
        let read = try #require(await SharedRecipePageReader.read(
            jsonLD: [Self.soupJSONLD], pageText: "Other\n9 cups nothing", sourceURL: Self.page,
            aiEnabled: false, gate: Self.offGate()))
        #expect(read.draft.name == "Green Soup")
    }

    @Test func aPageWithNeitherGivesNothing() async {
        let read = await SharedRecipePageReader.read(
            jsonLD: [], pageText: "Just a story about soup.", sourceURL: nil, aiEnabled: false, gate: Self.offGate())
        #expect(read == nil)
    }

    // MARK: - Captions (look-alikes of the owner's examples)

    @Test func aCaptionsOwnMacrosAreReadAsItsLabel() {
        let caption = "Hot Honey Pasta Bake\n(Macros: Per Serving - 4 Total)\n650 Calories\n80gC | 10gF | 60gP\nIngredients:\n700g chicken breast"
        #expect(SharedRecipePageReader.statedLabel(in: caption) == SharedPageLabel(calories: 650, protein: 60, origin: .caption))
        #expect(SharedRecipePageReader.statedLabel(in: "Each bowl has 45 g protein") == SharedPageLabel(calories: nil, protein: 45, origin: .caption))
        #expect(SharedRecipePageReader.statedLabel(in: "300g pasta\n2 tbsp pesto") == nil)
    }

    @Test func aCaptionWithPartHeadingsKeepsEveryPartsLines() throws {
        let caption = """
        Squash Dumplings with Sage Butter
        For the dumplings:
        1 cup (245 g) ricotta
        3/4 cup (95 g) flour
        For the sauce:
        6 tbsp butter
        10 sage leaves
        """
        let draft = try #require(PastedRecipeReader.readLineByLine(caption, languages: InputLanguages([.english])))
        #expect(draft.name == "Squash Dumplings with Sage Butter")
        #expect(draft.ingredients.map(\.original) == ["1 cup (245 g) ricotta", "3/4 cup (95 g) flour", "6 tbsp butter", "10 sage leaves"])
        #expect(draft.ingredients[0].quantity == 1 && draft.ingredients[0].unit == "cup")
    }

    @Test func aFoodThenAmountLineStaysAnIngredientToFinish() throws {
        let caption = "Spinach Tortelloni\nPasta dough:\n- Flour (250g)\n- Eggs (2 medium)\n- Nutmeg (a dusting)\nSauce:\n- Butter (40g)"
        let draft = try #require(PastedRecipeReader.readLineByLine(caption, languages: InputLanguages([.english])))
        #expect(draft.name == "Spinach Tortelloni")
        #expect(draft.ingredients.map(\.quantity) == [250, 2, nil, 40])
        #expect(draft.ingredients[0].food == "Flour" && draft.ingredients[0].unit == "g")
        #expect(draft.ingredients[2].food == "Nutmeg")
        #expect(draft.ingredients[3].food == "Butter")
        // A line that already leads with its amount, and a sentence with a number in brackets, are left alone.
        let english = InputLanguages([.english])
        #expect(PastedRecipeReader.amountFirst("2 cups flour (sifted)", languages: english) == "2 cups flour (sifted)")
        #expect(PastedRecipeReader.amountFirst("Bake until golden and crisp all over the top (20 minutes)", languages: english)
                == "Bake until golden and crisp all over the top (20 minutes)")
    }

    // MARK: - A page with several recipes (owner, 2026-12-02)

    /// A made-up `Recipe` object.
    private static func recipeObject(_ name: String, lines: [String], steps: [String] = ["Cook until done."]) -> String {
        let quoted = { (texts: [String]) in texts.map { "\"\($0)\"" }.joined(separator: ",") }
        return "{\"@type\":\"Recipe\",\"name\":\"\(name)\",\"recipeYield\":\"2\",\"image\":\"/img/\(name.count).jpg\","
            + "\"recipeIngredient\":[\(quoted(lines))],\"recipeInstructions\":[\(quoted(steps))]}"
    }

    @Test func aPageThatStatesSeveralRecipesGivesThemAllInOrder() {
        let soup = Self.recipeObject("Green soup", lines: ["1 broccoli", "500 ml stock"])
        let dal = Self.recipeObject("Coconut dal", lines: ["250 g red lentils", "400 ml coconut milk"])
        let graph = "{\"@graph\":[{\"@type\":\"WebPage\"},\(soup),\(dal)]}"
        let pages = [[graph], [soup, dal], ["{\"@type\":\"ItemList\",\"itemListElement\":[\(soup),\(dal)]}"]]
        for scripts in pages {
            let read = SharedRecipePageReader.structuredRecipes(fromJSONLD: scripts, sourceURL: Self.page)
            #expect(read.map(\.draft.name) == ["Green soup", "Coconut dal"])
            #expect(read.allSatisfy { $0.draft.reader == .pageData && $0.imageURL != nil })
        }
    }

    @Test func oneRecipeStatedTwiceOrADishAndItsSauceIsNotSeveral() {
        let soup = Self.recipeObject("Green soup", lines: ["1 broccoli", "500 ml stock", "1 onion"])
        let again = Self.recipeObject("The best green soup", lines: ["1 broccoli", "500 ml stock", "1 shallot"])
        let sauce = Self.recipeObject("Herb oil", lines: ["100 g dill", "200 ml oil"])
        let crudo = Self.recipeObject("Trout crudo", lines: ["300 g trout", "90 ml herb oil"])
        let stepless = Self.recipeObject("Coconut dal", lines: ["250 g red lentils"], steps: [])
        for scripts in [[soup], [soup, soup], [soup, again], [sauce, crudo], [soup, stepless], []] {
            #expect(SharedRecipePageReader.structuredRecipes(fromJSONLD: scripts, sourceURL: Self.page).isEmpty)
        }
    }
}
