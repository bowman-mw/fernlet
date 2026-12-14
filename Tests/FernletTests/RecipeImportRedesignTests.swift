// RecipeImportRedesignTests.swift
// FernletTests
//
// The two readers redesigned on 2026-12-13: the wrapped lines of a printed column put back whole
// (`RecipeWrappedLines`), and a recipe told in sentences (`RecipeToldText`). Every text is made up. The model is not run.

import Foundation
import Testing
import FernletDomainModel
@testable import AIProviders

@MainActor
struct RecipeImportRedesignTests {
    nonisolated private static let english = InputLanguages([.english])
    nonisolated private static let spanish = InputLanguages([.spanish])

    private static func draft(_ text: String, _ languages: InputLanguages = english) throws -> PastedRecipeDraft {
        try #require(PastedRecipeReader.readLineByLine(text, languages: languages), "nothing read from \(text)")
    }

    private static func foods(_ draft: PastedRecipeDraft) -> [String] { draft.ingredients.map(\.food) }

    /// `text` set to a column of `width` characters, as a page prints it.
    private static func wrapped(_ text: String, at width: Int) -> String {
        text.components(separatedBy: "\n").map { line in
            var rows: [String] = []
            for word in line.split(separator: " ") {
                if let last = rows.last, last.count + 1 + word.count <= width { rows[rows.count - 1] = last + " " + word } else { rows.append(String(word)) }
            }
            return rows.joined(separator: "\n")
        }.joined(separator: "\n")
    }

    private static let card = """
        Smoky bean stew

        800g tinned plum tomatoes, drained
        2 red onions, finely sliced into half moons
        100g Greek yoghurt, to serve alongside
        1 tbsp sweet smoked paprika from a fresh tin
        400g tin of butter beans, rinsed

        Method
        1. Fry the onions in a little oil over a medium heat for 10 minutes until they are soft.
        2. Add the paprika and the tomatoes and simmer for 20 minutes, stirring from time to time.
        3. Stir in the beans, warm them through and serve with the yoghurt spooned on top.
        """

    // MARK: - Wrapped lines

    @Test(arguments: [26, 30, 34, 40, 48])
    func aPrintedCardReadsAsItWasWritten(width: Int) throws {
        let whole = try Self.draft(Self.card), printed = try Self.draft(Self.wrapped(Self.card, at: width))
        #expect(printed.name == whole.name)
        #expect(printed.ingredients.map(\.original) == whole.ingredients.map(\.original))
        #expect(printed.steps == whole.steps)
        #expect(Self.foods(whole).count == 5)
    }

    @Test func aListInLowerCaseIsNoColumn() {
        let list = ["fish tacos", "", "1 mango, diced", "1/4 red onion, diced", "1 jalapeño, minced", "juice of 1 lime", "cilantro", "8 corn tortillas"]
        #expect(RecipeWrappedLines.joined(list) == list)
    }

    @Test func shortItemsAndLabelsInLowerCaseAreNoColumn() {
        for list in [["Rice rolls", "", "2 cups rice", "1 tbsp vinegar", "", "TOPPINGS", "cucumber", "avocado", "", "1. Roll it all."],
                     ["Pancakes", "", "dry: 2 cups flour, 2 tsp baking powder", "wet: 1 cup milk, 2 eggs", "toppings: berries, maple syrup", "", "Mix dry. Mix wet."]] {
            #expect(RecipeWrappedLines.joined(list) == list)
        }
    }

    @Test func aPageThatNumbersItsStepsWithNoMarkKeepsThem() {
        let page = ["1 Large onion, finely sliced", "1 Mix the flour and the salt in a bowl.", "2 For the filling, heat the oil in a pan.", "3 Fry the onion until it is soft."]
        #expect(RecipeWrappedLines.stepsNumbered(page) == [page[0], "1. Mix the flour and the salt in a bowl.", "2. For the filling, heat the oil in a pan.", "3. Fry the onion until it is soft."])
    }

    @Test func stepsWithNoStopsAreNoColumn() {
        let steps = ["brown the sausage with the onion and garlic", "marinara and broth go in, bring to a boil", "noodles in until al dente", "stir in the cream"]
        #expect(RecipeWrappedLines.joined(steps) == steps)
    }

    @Test func aBrokenWordLosesItsHyphenAndAnOwnOneKeepsIt() {
        #expect(RecipeWrappedLines.together("400g cherry toma-", "toes") == "400g cherry tomatoes")
        #expect(RecipeWrappedLines.together("200g long-", "grain rice") == "200g long-grain rice")
    }

    @Test func whatOpensALineOfItsOwnIsNeverJoined() {
        let full = (loose: true, strict: true)
        #expect(RecipeWrappedLines.joined("2 large onions,", "1 carrot, diced", isFull: full, isMethod: false) == nil)
        #expect(RecipeWrappedLines.joined("50g rolled oats", "CUSTARD: 300ml milk", isFull: full, isMethod: false) == nil)
        #expect(RecipeWrappedLines.joined("Simmer the sauce gently", "2. Add the beans", isFull: full, isMethod: true) == nil)
        #expect(RecipeWrappedLines.joined("Olive oil", "Salt", isFull: full, isMethod: false) == nil)
        #expect(RecipeWrappedLines.joined("Roast in the oven for", "20 minutes", isFull: full, isMethod: true) == "Roast in the oven for 20 minutes")
        #expect(RecipeWrappedLines.joined("1 can crushed tomatoes,", "400 g", isFull: full, isMethod: false) == "1 can crushed tomatoes, 400 g")
    }

    @Test func aPictureJoinsATimeBehindItsInstruction() {
        func line(_ text: String, _ row: Int, _ width: Double) -> RecognizedTextLine { RecognizedTextLine(text: text, minX: 0.1, minY: 0.1 + Double(row) * 0.05, width: width, height: 0.04) }
        let lines = PictureRecipeText.lines(from: [
            line("200 g rice", 0, 0.3), line("Roast it all in the oven for", 1, 0.8), line("20 minutes until it is golden", 2, 0.8), line("and crisp at the edges.", 3, 0.6)
        ])
        #expect(lines == ["200 g rice", "Roast it all in the oven for 20 minutes until it is golden and crisp at the edges."])
    }

    // MARK: - Told in sentences

    @Test func aMessageToAFriendIsItsFoodsAndItsSentences() throws {
        let draft = try Self.draft("so for the marinade you need 4 tbsp soy sauce, 2 tbsp honey, a thumb of ginger and 3 cloves of garlic. whisk it all and pour it over 8 chicken thighs. leave overnight. roast at 200C for 40 minutes.")
        #expect(Self.foods(draft).count == 5)
        #expect(Self.foods(draft).contains("soy sauce") && Self.foods(draft).contains("chicken thighs"))
        #expect(draft.steps.first?.hasPrefix("whisk it all") ?? false)
        #expect(!draft.name.contains("soy"))
    }

    @Test func aLetterKeepsItsFirstFoodsAndSaysItsName() throws {
        let draft = try Self.draft("Hi Jan,\n\nHere's the banana bread you asked about. Mash 3 ripe bananas with 75 g melted butter. Stir in 150 g sugar, one beaten egg and a teaspoon of vanilla. Add 190 g plain flour and bake at 175C for an hour.")
        #expect(draft.name == "Banana bread")
        #expect(Self.foods(draft).count == 6)
        #expect(draft.steps.contains { $0.contains("3 ripe bananas") })
    }

    @Test func aTextThatOpensOnItsFirstInstructionLosesNoFood() throws {
        let draft = try Self.draft("Start by soaking 250 g dried chickpeas overnight. Drain them and put them in a pan with one onion and 2 bay leaves. Cook for an hour. Add 200 g spinach and 1 tsp cumin.")
        #expect(Self.foods(draft).count == 5)
        #expect(draft.steps.count == 4)
    }

    @Test func aRecipeToldInSpanish() throws {
        let draft = try Self.draft("Arroz con leche: pon a hervir 1 litro de leche con una rama de canela. Añade 120 g de arroz redondo y cuece 45 minutos. Echa 100 g de azúcar y reparte en cuencos.", Self.spanish)
        #expect(draft.name == "Arroz con leche")
        #expect(draft.ingredients.count >= 3)
    }

    @Test func aListRunTogetherIsNotTold() {
        for text in [
            "Tuna melt — 1 can tuna, 2 tbsp mayo, black pepper. Mix. Pile on 2 slices of bread and grill until bubbling.",
            "Sticky pudding\nsponge: 175g dates, 1 tsp bicarb, 85g butter\nsauce: 100g butter, 150g brown sugar\nBake the sponge and pour over the sauce.",
            "Garlic pasta 200 g pasta 3 cloves garlic 1 tbsp oil. Boil the pasta and toss."
        ] { #expect(RecipeToldText.lines(of: text, languages: Self.english) == nil, "\(text)") }
    }

    @Test func somethingOfWhatStandsIsNoNewFood() throws {
        let draft = try Self.draft("Melt 100 g butter with 200 g sugar in a pan. Pour in 100 ml cream and whisk. Drizzle 2 tbsp of the cream over the top.")
        #expect(Self.foods(draft).count == 3)
    }
}
