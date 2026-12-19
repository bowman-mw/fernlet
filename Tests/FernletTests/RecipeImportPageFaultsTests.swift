// RecipeImportPageFaultsTests.swift
// FernletTests
//
// Four faults of reading a web page with no recipe data of its own (2026-12-19): a list of other recipes straight under the
// ingredients, an ingredient whose amount, unit and food stand in blocks of their own, a recipe named after the page's menu,
// and a page with no recipe read as one from its comments. Every page is made up. The model is not run: its answer is given
// where one is needed.

import AIContext
import Foundation
import Testing
import FernletDomainModel
@testable import AIProviders

@MainActor
struct RecipeImportPageFaultsTests {
    /// A quota store with nothing recorded, for a gate whose AI is off anyway.
    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    nonisolated private static let english = InputLanguages([.english])

    /// A page's text as Safari hands it over, read with AI off.
    private static func page(_ text: String, title: String? = nil) async -> PastedRecipeDraft? {
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(AIDeviceCapability(onDeviceFoundationModels: false)))
        let gate = FernletAIGate(router: router, quotaStore: NoQuota(), intent: .off)
        return await SharedRecipePageReader.read(jsonLD: [], pageText: text, title: title, sourceURL: nil, aiEnabled: false, gate: gate)?.draft
    }

    /// The model's answer, its lines quoted as given.
    private static func answer(_ lines: [String], steps: [String] = [], name: String = "Lentil Soup") throws -> PastedRecipeDraft {
        try #require(PastedRecipeReader.modelDraft(
            name: name, servings: 1, ingredients: lines.map { .init(text: $0, amount: "", unit: "", food: $0) }, steps: steps, languages: english))
    }

    nonisolated private static let menu = "Home\nRecipes\nSoups\nSearch\n5 Easy Salads\nContact\n"
    nonisolated private static let ingredients = ["2 tablespoons olive oil", "1 onion, chopped", "6 cups vegetable stock"]
    nonisolated private static let steps = ["Heat the oil and soften the onion for 8 minutes.", "Add the stock and simmer for 25 minutes."]

    // MARK: - 1. Other recipes under the list

    @Test(arguments: ["You may also like", "You might also like:", "Related recipes", "More soup recipes", "More like this", "Try these next", "Recommended for you", "También te puede gustar"])
    func otherRecipesUnderTheIngredientsAreNoneOfThem(heading: String) async throws {
        let others = "\n\(heading)\n5 Bean Chili\n10 Minute Noodles\n3 Cheese Pasta\n1. Bake the best bread\n"
        let top = "Lentil Soup\nIngredients\n" + Self.ingredients.joined(separator: "\n")
        for end in ["Method\n" + Self.steps.joined(separator: "\n"), ""] {
            let draft = try #require(await Self.page(Self.menu + top + others + end))
            #expect(draft.ingredients.map(\.original) == Self.ingredients, "\(heading): \(draft.ingredients.map(\.original))")
            #expect(draft.steps == (end.isEmpty ? [] : Self.steps), "\(heading): \(draft.steps)")
            #expect(!draft.notes.contains("Chili"), "\(heading): \(draft.notes)")
        }
        // The model quoted one of them.
        let text = top + others + "Method\n" + Self.steps.joined(separator: "\n")
        let checked = try #require(PastedRecipeReader.checked(
            Self.answer(Self.ingredients + ["5 Bean Chili"], steps: Self.steps), in: text, languages: Self.english, isPage: true))
        #expect(checked.ingredients.map(\.original) == Self.ingredients)
        // Pasted text keeps what it says, as a note.
        let pasted = try #require(PastedRecipeReader.readLineByLine(text, languages: Self.english))
        #expect(pasted.ingredients.map(\.original) == Self.ingredients && pasted.notes.contains("5 Bean Chili"), "\(pasted)")
    }

    /// The recipe goes on behind such a list: a measured food, a part, a numbered method.
    @Test func theRecipeGoesOnBehindOtherRecipes() async throws {
        let text = "Lentil Soup\nIngredients\n2 tablespoons olive oil\nYou may also like\n5 Bean Chili\n6 cups vegetable stock\nMore soup recipes\n3 Cheese Pasta\n1. Heat the oil.\n2. Add the stock."
        let draft = try #require(await Self.page(text))
        #expect(draft.ingredients.map(\.original) == ["2 tablespoons olive oil", "6 cups vegetable stock"])
        #expect(draft.steps == ["Heat the oil.", "Add the stock."], "\(draft.steps)")
        // What a dish goes with is no list of other recipes.
        let added = try #require(PastedRecipeReader.readLineByLine("Soup\nIngredients\n6 cups stock\nYou may also like to add\n1 tsp chilli flakes\nMethod\nSimmer it.", languages: Self.english))
        #expect(added.ingredients.map(\.food).contains("chilli flakes"), "\(added.ingredients.map(\.original))")
    }

    // MARK: - 2. An ingredient on three lines

    @Test(arguments: [
        "2\ntablespoons\nolive oil\n1\nonion, chopped\n6\ncups\nvegetable stock",
        "2\n\ntablespoons\n\nolive oil\n\n1\n\nonion, chopped\n\n6\n\ncups\n\nvegetable stock",
        "2 tablespoons\nolive oil\n1\nonion, chopped\n6 cups\nvegetable stock",
        "2\ntablespoons olive oil\n1\nonion, chopped\n6\ncups vegetable stock"
    ])
    func anAmountItsUnitAndItsFoodAreOneRow(list: String) async throws {
        let body = "Lentil Soup\nServes 4\nIngredients\n\(list)\nMethod\n" + Self.steps.joined(separator: "\n")
        // The site's own buttons around it make its counts look like a site's.
        for text in [body, "Home\nSearch\nSave\nShare\n" + body] {
            let draft = try #require(await Self.page(text))
            #expect(draft.ingredients.map(\.original) == Self.ingredients, "\(draft.ingredients.map(\.original))")
            #expect(draft.ingredients.map(\.quantity) == [2, 1, 6] && draft.servings == 4)
            #expect(draft.steps == Self.steps)
        }
    }

    @Test func aFractionARangeAndACountsNounAreJoinedToo() throws {
        let text = "Soup\nIngredients\n½\ntsp\nsalt\n3-4\ncups\nstock\n2\ncloves\ngarlic\nMethod\nSimmer it."
        let draft = try #require(PastedRecipeReader.readLineByLine(text, languages: Self.english))
        #expect(draft.ingredients.map(\.original) == ["½ tsp salt", "3-4 cups stock", "2 cloves garlic"], "\(draft.ingredients.map(\.original))")
        // Numbers that only count the lines are no amounts, and a list on whole lines is left alone.
        let numbered = ["Soup", "Ingredients", "1", "flour", "2", "eggs", "3", "sugar"]
        #expect(RecipeSplitAmounts.joined(numbered, languages: Self.english, isPage: true) == numbered)
        let whole = ["Soup", "Ingredients", "2 cups flour", "1 egg", "salt", "Method", "Mix for", "10", "minutes"]
        #expect(RecipeSplitAmounts.joined(whole, languages: Self.english, isPage: true) == whole)
    }

    // MARK: - 3. The recipe's name

    @Test func thePagesMenuIsNotTheName() async throws {
        let recipe = "By Dana\nServes 4\nIngredients\n2 tablespoons olive oil\n1 cup lentils\n6 cups vegetable stock\nMethod\nHeat the oil for 8 minutes."
        for top in ["Home\nRecipes\nContact\n", "The Maple Table\nSoup Recipes\nChicken Dinners\nJump to Recipe\n", "Skip to content\nDesserts\nPrint Recipe\n"] {
            let untitled = try #require(await Self.page(top + "Cosy Lentil Soup\n" + recipe))
            #expect(untitled.name == "Cosy Lentil Soup", "\(top) is named \(untitled.name)")
            // No word of the recipe is in its name: the page's own title says which line it is.
            let titled = try #require(await Self.page(top + "Mujaddara\n" + recipe, title: "Mujaddara | The Maple Table"))
            #expect(titled.name == "Mujaddara", "\(top) is named \(titled.name)")
        }
        let none = try #require(await Self.page("Home\nRecipes\n" + recipe))
        #expect(none.name.isEmpty, "a menu's word is no name: \(none.name)")
    }

    @Test func aPagesTitleIsItsOwn() {
        #expect(SharedRecipePageReader.pageTitle(in: "<html><head><title>Lentil Soup &amp; Bread</title></head></html>") == "Lentil Soup & Bread")
        #expect(SharedRecipePageReader.pageTitle(in: "<meta property=\"og:title\" content=\"Lentil Soup\"><title>Other</title>") == "Lentil Soup")
        #expect(SharedRecipePageReader.pageTitle(in: "<title> </title>") == nil)
    }

    // MARK: - 4. A page with no recipe

    nonisolated private static let story = "Home\nTen things I love about autumn\nThe leaves are lovely and the air is crisp.\n"
    nonisolated private static let remarks = "Dee\nI added 1 cup cheese and it was lovely!\nSam\nUse 2 tablespoons butter instead of the oil.\n1 cup cheese"

    @Test(arguments: ["Comments", "2 Comments", "Comments (2)", "Reviews", "Leave a comment", "Comentarios"])
    func commentsAloneMakeNoRecipe(heading: String) async throws {
        let text = Self.story + heading + "\n" + Self.remarks
        for lines in [["1 cup cheese"], ["1 cup cheese", "2 tablespoons butter"]] {
            let read = try PastedRecipeReader.checked(Self.answer(lines, steps: ["Use 2 tablespoons butter instead of the oil."]), in: text, languages: Self.english, isPage: true)
            #expect(read == nil, "\(heading): \(read?.ingredients.map(\.original) ?? [])")
        }
        let off = await Self.page(text)
        #expect(off == nil, "\(heading): \(off?.ingredients.map(\.original) ?? [])")
    }

    /// A recipe told on the page is still read, whatever its readers say below.
    @Test func aRecipeOverItsCommentsIsStillRead() throws {
        let text = "Toast\n2 slices bread\n1 tbsp butter\nToast the bread and butter it.\nComments\n" + Self.remarks
        let read = try #require(PastedRecipeReader.checked(
            Self.answer(["2 slices bread", "1 tbsp butter", "1 cup cheese"], steps: ["Toast the bread and butter it."], name: "Toast"), in: text, languages: Self.english, isPage: true))
        #expect(read.ingredients.map(\.original) == ["2 slices bread", "1 tbsp butter"])
        #expect(read.steps == ["Toast the bread and butter it."])
    }
}
