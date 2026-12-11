// RecipeImportRoundSixTests.swift
// FernletTests
//
// A post with its credits first, its prep apart from its method and sentences that lost their full stops (2026-12-03), and
// the food an ingredient is made of (owner, 2026-12-03). Every text is made up. The model is not run.

import Foundation
import Testing
import FernletDomainModel
import FoodCatalog
@testable import AIProviders

struct RecipeImportRoundSixTests {
    private static let english = InputLanguages([.english])

    private static func draft(_ text: String) throws -> PastedRecipeDraft {
        try #require(PastedRecipeReader.readLineByLine(text, languages: english), "nothing read from \(text)")
    }

    private static func originals(_ draft: PastedRecipeDraft) -> [String] { draft.ingredients.map(\.original) }

    private static let post = """
        When you try these, tell me how they went.

        Sources I Used:

        An evening class in my town gave me the idea, and I would send anybody there who wants to learn about nuts

        These accounts had lovely videos that taught me the crumb:
        - Crumb School (short videos)
        - The Slow Oven

        Ingredients:
        120g praline paste
        200g flour
        2 eggs
        4g salt

        Prep Work:
        Blend some roasted hazelnuts into a smooth praline paste. Look in every 5-10min so that it stays cool.

        Recipe:
        Whisk the eggs with the praline paste
        Fold in the flour
        Bake in a 170º oven for 25 minutes. The middle should be 92º C.

        #baking #muffins #dessert
        """

    @Test func creditsAreNotesAndNoName() throws {
        let draft = try Self.draft(RecipePostCaption.lines(fromRunOn: Self.post, languages: Self.english))
        #expect(Self.originals(draft) == ["120g praline paste", "200g flour", "2 eggs", "4g salt"], "\(Self.originals(draft))")
        #expect(draft.name.isEmpty, "\(draft.name)")
        for kept in ["Sources I Used", "An evening class", "These accounts had lovely videos", "Crumb School", "The Slow Oven"] { #expect(draft.notes.contains(kept), "\(kept): \(draft.notes)") }
        #expect(draft.steps == [
            "Prep Work: Blend some roasted hazelnuts into a smooth praline paste. Look in every 5-10min so that it stays cool.",
            "Whisk the eggs with the praline paste", "Fold in the flour", "Bake in a 170º oven for 25 minutes. The middle should be 92º C."
        ], "\(draft.steps)")
        let name = SpokenStepText.postName(read: draft.name, isHelper: false, lines: Self.originals(draft), steps: draft.steps, caption: Self.post, spokenWords: "")
        #expect(name == "Muffins", "\(name ?? "nil")")
        #expect(SpokenStepText.postName(read: "", isHelper: false, lines: ["2 eggs"], steps: ["Whisk."], caption: "When you try these, tell me how.\n#muffins #cookies", spokenWords: "") == nil, "two dishes name none")
    }

    @Test func aRunOnPostWithItsPrepApartIsReadWhole() throws {
        let runOn = Self.post.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        let draft = try Self.draft(RecipePostCaption.lines(fromRunOn: runOn, languages: Self.english))
        #expect(Self.originals(draft) == ["120g praline paste", "200g flour", "2 eggs", "4g salt"], "\(Self.originals(draft))")
        #expect(draft.steps.first?.hasPrefix("Prep Work: Blend some roasted hazelnuts into a smooth praline paste.") == true, "\(draft.steps)")
        #expect(draft.steps.contains("Whisk the eggs with the praline paste") && draft.steps.contains("Fold in the flour"), "\(draft.steps)")
        #expect(!draft.steps.contains { $0.contains("Recipe:") } && draft.steps.joined(separator: " ").contains("The middle should be 92º C."), "\(draft.steps)")
    }

    @Test func aTimeOrAHeatOpensNoIngredient() throws {
        for step in ["Look in every 5-10min so that the syrup covers it.", "Look in after 5 to 10 minutes.", "The middle should read 92º C.", "Keep it at 60˚ for an hour."] {
            let text = "Praline\nIngredients:\n200 g hazelnuts\n100 g sugar\n" + "Method:\nMelt the sugar.\n" + step
            for written in [text, RecipePostCaption.lines(fromRunOn: text.replacingOccurrences(of: "\n", with: " "), languages: Self.english)] {
                let draft = try Self.draft(written)
                #expect(Self.originals(draft) == ["200 g hazelnuts", "100 g sugar"] && draft.steps.joined(separator: " ").contains(step), "\(step): \(Self.originals(draft)) \(draft.steps)")
            }
            #expect(RecipeTrailingAmount.first(step, languages: Self.english) == nil)
        }
    }

    @Test func aSentenceThatLostItsMarkEndsWhereTheNextClearlyBegins() {
        let cases: [(text: String, pieces: [String])] = [
            ("Melt the honey in a wide pan Into the warm honey, stir the nuts until coated", ["Melt the honey in a wide pan", "Into the warm honey, stir the nuts until coated"]),
            ("Mix in the flour and salt Transfer the batter to a tin Optionally, scatter some nuts on top", ["Mix in the flour and salt", "Transfer the batter to a tin", "Optionally, scatter some nuts on top"]),
            ("Whisk it all until smooth At this point you may chill it for a day", ["Whisk it all until smooth", "At this point you may chill it for a day"]),
            ("Stir in the Greek yogurt and the Worcestershire sauce with care", ["Stir in the Greek yogurt and the Worcestershire sauce with care"]),
            ("Serve it with the Roast Potatoes and a Green Salad", ["Serve it with the Roast Potatoes and a Green Salad"]),
            ("Use the paste (Mix in the rest later on) when you bake the loaf", ["Use the paste (Mix in the rest later on) when you bake the loaf"])
        ]
        for (text, pieces) in cases { #expect(RecipeMethodSteps.unmarked(text) == pieces, "\(text): \(RecipeMethodSteps.unmarked(text))") }
    }

    // MARK: - The food an ingredient is made of

    @Test func anIngredientIsWeighedAsTheOneFoodItIsMadeOf() {
        let made: [(food: String, step: String, base: String)] = [
            ("amber flakes", "To make the amber flakes, crumble one good milk chocolate bar and chill it.", "milk chocolate"),
            ("praline paste", "To make the praline paste, blend some roasted hazelnuts until smooth.", "roasted hazelnuts"),
            ("oat dust", "For the oat dust, blend 2 cups of rolled oats in a blender.", "rolled oats"),
            ("plantain crisps", "Make the plantain crisps: slice one large plantain and fry it.", "plantain"),
            ("burnt honey", "Next, to prepare the burnt honey, heat the honeycomb with a spoon.", "honeycomb"),
            ("migas crujientes", "Para hacer las migas crujientes, tuesta el pan duro hasta que esté dorado.", "pan duro")
        ]
        for (food, step, base) in made { #expect(RecipeMadeFoods.base(of: food, in: ["Preheat the oven.", step]) == base, "\(food): \(RecipeMadeFoods.base(of: food, in: [step]) ?? "nil")") }
        #expect(RecipeMadeFoods.base(of: "caramel spread", line: "100 g caramel spread (made from condensed milk)", in: []) == "condensed milk")
    }

    @Test func aFoodOfTwoOrOfNothingIsMadeOfNone() {
        let none: [(food: String, steps: [String])] = [
            ("house sauce", ["To make the house sauce, melt the butter and stir in the flour."]), ("house sauce", ["To make the house sauce, melt the butter. Whisk in the flour and milk."]), ("house sauce", ["For the house sauce, blend tomatoes, garlic and oil."]),
            ("house sauce", ["For the house sauce, blend tomatoes and garlic."]), ("house sauce", ["For the house sauce, melt the butter with the honey."]), ("house sauce", ["For the house sauce, blend everything until smooth."]),
            ("spread", ["To make the spread, fill a tall pan with water and lower in the tin."]), ("spread", ["To make the spread, heat a wide pan."]), ("spread", ["To make the spread, bring the milk to a boil."]),
            ("toasted oats", ["To make the toasted oats, toast the oats."]), ("soy sauce", ["To make the sauce, melt the butter."]), ("amber flakes", ["To make the crumbs, blend the bread."]), ("amber flakes", []), ("amber flakes", ["Crumble a chocolate bar."])
        ]
        for (food, steps) in none { #expect(RecipeMadeFoods.base(of: food, in: steps) == nil, "\(food) \(steps): \(RecipeMadeFoods.base(of: food, in: steps) ?? "nil")") }
        let chain = ["To make the first paste, blend the second paste until smooth.", "To make the second paste, blend the dates until smooth."]
        #expect(RecipeMadeFoods.base(of: "first paste", in: chain) == "second paste", "one step back, and no further")
        let long = String(repeating: "To make the paste, blend the ", count: 4_000)
        #expect(RecipeMadeFoods.base(of: "paste", in: Array(repeating: long, count: 200)) == nil)
    }

    @Test func theMadeFoodsRowIsOneToCheckAndTheLineStaysAsWritten() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        func rows(_ foods: [String], _ steps: [String]) -> [PastedIngredientRow] {
            var draft = PastedRecipeDraft(name: "", servings: 1, ingredients: foods.compactMap { PastedRecipeReader.ingredientLine($0, inList: true, languages: Self.english) }, steps: steps, reader: .lineByLine)
            draft.notes = ""
            return PastedRecipeReader.rows(for: draft, catalog: catalog)
        }
        let step = "To make the zibble flakes, crumble one white chocolate bar, then chill it."
        let made = try #require(rows(["80 g zibble flakes"], [step]).first)
        let plain = try #require(rows(["80 g white chocolate"], []).first)
        #expect(made.match == .check && made.original == "80 g zibble flakes" && made.input.selectedFoodItemId == plain.input.selectedFoodItemId, "\(made.input.name)")
        #expect(made.input.quantity == 80 && made.input.unit == plain.input.unit)
        #expect(rows(["80 g zibble flakes"], ["Scatter the zibble flakes."]).first?.match == .noMatch)
        #expect(rows(["80 g zibble flakes"], ["To make the zibble flakes, chop up the quorble wumps and bake them."]).first?.match == .noMatch, "a base that is no food changes nothing")
        // A sure match of its own stays, whatever the recipe makes it of.
        let sure = try #require(rows(["200 g honey"], []).first)
        #expect(sure.match == .confident)
        let kept = try #require(rows(["200 g honey"], ["To make the honey, melt the brown sugar until golden."]).first)
        #expect(kept.input.selectedFoodItemId == sure.input.selectedFoodItemId && kept.match == .confident)
    }
}
