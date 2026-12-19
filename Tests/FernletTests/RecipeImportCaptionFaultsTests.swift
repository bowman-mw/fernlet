// RecipeImportCaptionFaultsTests.swift
// FernletTests
//
// Three faults of reading a post's caption or pasted text (2026-12-19): a lone "~" before an amount read as a food, a recipe
// named with the caption's whole first sentence, and "Chives to garnish". Every caption is made up.

import Foundation
import Testing
import FernletDomainModel
import FoodCatalog
@testable import AIProviders

@MainActor
struct RecipeImportCaptionFaultsTests {
    nonisolated private static let english = InputLanguages([.english])

    /// A caption read as a post's is, line by line.
    private static func draft(_ caption: String) -> PastedRecipeDraft? {
        PastedRecipeReader.readLineByLine(RecipePostCaption.lines(fromRunOn: caption, languages: english), languages: english)
    }

    // MARK: - 5. A lone "~"

    /// The on-device model sometimes hands the mark over as a food of its own, or as an amount's food.
    @Test func aLoneTildeIsNoFood() throws {
        let model = try #require(PastedRecipeReader.modelDraft(name: "Mac", servings: 1, ingredients: [
            .init(text: "1 lb pasta", amount: "1", unit: "lb", food: "pasta"), .init(text: "~", amount: "", unit: "", food: "~"),
            .init(text: "~ 3-4 cups whole milk", amount: "3-4", unit: "cups", food: "~"), .init(text: "", amount: "~", unit: "", food: "~")
        ], steps: [], languages: Self.english))
        #expect(model.ingredients.map(\.food) == ["pasta", "whole milk"], "\(model.ingredients)")
        #expect(model.ingredients.last?.quantity == 3 && model.ingredients.last?.unit == "cup" && model.ingredients.last?.suggestedFood == nil)
    }

    @Test(arguments: ["\n~ 3-4 cups whole milk\n", "\n~\n3-4 cups whole milk\n", "\n- ~ 3-4 cups whole milk\n", "\n~3-4 cups whole milk\n", " ~ 3-4 cups whole milk ~ "])
    func aTildeBeforeAnAmountIsIgnored(line: String) throws {
        let draft = try #require(Self.draft("Mac and cheese\nIngredients:\n1 lb pasta" + line + "2 tbsp butter\nMethod:\nBoil the pasta."))
        #expect(draft.ingredients.map(\.food) == ["pasta", "whole milk", "butter"], "\(line.debugDescription): \(draft.ingredients.map(\.original))")
        #expect(draft.ingredients.map(\.quantity) == [1, 3, 2])
    }

    // MARK: - 6. The recipe's name

    nonisolated private static let list = ["1 lb pasta", "2 cups cheddar cheese"]

    /// A caption that opens with a sentence about the dish, and the dish it names.
    nonisolated private static let sentences: [(String, String)] = [
        ("This is the creamiest mac and cheese you will ever make and my family begs for it every single week.", "Mac and cheese"),
        ("The best Mac and Cheese I have made in my whole life, baked until golden.", "Mac and Cheese"),
        ("Mac and cheese is a must on our holiday table and this one never lets me down.", "Mac and cheese"),
        ("I have been making this baked mac and cheese for twenty years and it is still the one everyone asks for", "Baked mac and cheese")
    ]

    @Test(arguments: sentences)
    func aSentenceAboutTheDishIsCutToItsName(sentence: String, name: String) async throws {
        let caption = sentence + "\n" + Self.list.joined(separator: "\n")
        let read = try #require(Self.draft(caption))
        let post = SpokenStepText.postName(read: read.name, isHelper: false, lines: Self.list, steps: [], caption: caption, spokenWords: "")
        #expect(post.map { $0.lowercased() } == name.lowercased(), "\(sentence) is named \(post ?? "nothing")")
        // Pasted, with no caption to settle the name against.
        #expect(RecipePostName.shortened(sentence, lines: Self.list).lowercased() == name.lowercased())
    }

    /// The owner's order stands: the title at the start, the tag, the helper's name, and only then the sentence.
    @Test func theSentenceComesLast() {
        func named(_ caption: String, helper: String? = nil) -> String? {
            SpokenStepText.postName(
                read: helper ?? RecipePostName.shortened(caption, lines: Self.list), isHelper: helper != nil, lines: Self.list, steps: [], caption: caption, spokenWords: "")
        }
        let sentence = "I have been making this baked mac and cheese for twenty years and everyone asks for it"
        #expect(named(sentence + " #macandcheese") == "Mac and Cheese", "the tag")
        #expect(named(sentence, helper: "mac and cheese") == "mac and cheese", "the helper's")
        #expect(named("Smoky Cheddar Pasta Bake is the one thing I make every week. Cheddar!", helper: "pasta") == "Smoky Cheddar Pasta Bake", "the title")
    }

    /// A sentence that names no dish is not cut to one, and a short or a long title stays whole.
    @Test func nothingElseIsShortened() {
        for line in [
            "you are not ready for how good this one is going to be tonight", "I bought this cheddar cheese and had no idea what to do with it all week",
            "and then you grab a handful of cheddar cheese and mix it all in with your hands", "so you take a teaspoon of cheddar cheese powder and salt and you stir it all in", "Crispy chicken thighs with lemon orzo and whipped feta on top", "Sticky orange sesame tofu!!", "Mac and cheese"
        ] {
            #expect(RecipePostName.shortened(line, lines: Self.list + ["400 g tofu"]) == line)
        }
    }

    // MARK: - 7. "Chives to garnish"

    /// A herb with no amount is named and needs no look, and counts nothing (owner 2026-12-03); with an amount it is bound.
    @Test(arguments: ["Chives to garnish", "Chives, to garnish", "fresh chives to garnish", "chopped chives for garnish"])
    func aGarnishIsItsHerb(line: String) throws {
        let catalog = FoodCatalog.bundled(homeRegion: "US")
        let draft = try #require(PastedRecipeReader.readLineByLine("Soup\nIngredients:\n1 lb potatoes\n\(line)\n2 tbsp chives\nMethod:\nBoil it.", languages: Self.english))
        let rows = PastedRecipeReader.rows(for: draft, catalog: catalog)
        try #require(rows.count == 3)
        #expect(rows[1].match == .confident && rows[1].input.name.lowercased() == "chives", "\(rows[1].match) \(rows[1].input.name)")
        let bound = try #require(rows[2].input.selectedFoodItemId)
        #expect(catalog.items(ids: [bound]).first?.name.lowercased().contains("chives") == true)
    }
}
