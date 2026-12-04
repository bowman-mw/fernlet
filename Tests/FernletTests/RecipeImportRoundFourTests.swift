// RecipeImportRoundFourTests.swift
// FernletTests
//
// What the owner found in one more post (2026-12-03): "there are two units of measurement and it causes the parser to
// think the second one is part of the ingredient name", and a method in one paragraph that was one step. Every text
// is made up. The model is not run.

import Foundation
import Testing
import FernletDomainModel
import FoodCatalog
@testable import AIProviders

struct RecipeImportRoundFourTests {
    private static let english = InputLanguages([.english])

    private static func draft(_ text: String) throws -> PastedRecipeDraft {
        try #require(PastedRecipeReader.readLineByLine(text, languages: english), "nothing read from \(text)")
    }

    private static func runOn(_ caption: String) -> String {
        RecipePostCaption.lines(fromRunOn: caption.split(whereSeparator: \.isNewline).joined(separator: " "), languages: english)
    }

    /// One line as its amount, food and second amount: "1 cup|sugar|200 g".
    private static func reading(_ line: String) throws -> String {
        let read = try #require(PastedRecipeReader.readLineByLine("Cake\nIngredients:\n" + line, languages: english)?.ingredients, "\(line)")
        let first = try #require(read.first)
        let parsed = RecipeWebImporter.parseIngredientLine(first.original, languages: english)
        let alternate = parsed?.alternate.map { "|\(RecipeLineAmounts.text(of: $0.quantity)) \($0.unit)" } ?? ""
        return (read.count == 1 ? "" : "\(read.count) lines: ") + "\(first.quantity.map { RecipeLineAmounts.text(of: $0) } ?? "-") \(first.unit ?? "-")|\(first.food)" + alternate
    }

    // MARK: - Two amounts of one food

    @Test func twoAmountsOfOneFoodAreOneAmountAndAnother() throws {
        let cases: [(line: String, read: String)] = [
            ("1 cup | 200 g sugar", "1 cup|sugar|200 g"), ("1 cup – 200g sugar", "1 cup|sugar|200 g"), ("200 g, 1 cup sugar", "200 g|sugar|1 cup"), ("2 cups; 250 g flour", "2 cup|flour|250 g"),
            ("2 cups 250 grams flour", "2 cup|flour|250 g"), ("2 cups [250g] flour", "2 cup|flour|250 g"), ("4 cups ≈ 500g flour", "4 cup|flour|500 g"), ("4 cups approx. 500g flour", "4 cup|flour|500 g"),
            ("4 cups aka 500g flour", "4 cup|flour|500 g"), ("4 cups equals 500g flour", "4 cup|flour|500 g"), ("1 cup/240ml/8oz milk", "1 cup|milk|240 ml"), ("250g/9oz/1 cup yogurt", "250 g|yogurt|9 oz"),
            ("½ cup 120ml cream", "0.5 cup|cream|120 ml"), ("1 1/2 lbs / 680g chicken thighs", "1.5 lb|chicken thighs|680 g"), ("10 oz 283g spinach", "10 oz|spinach|283 g"), ("1 pint 500 ml stock", "2 cup|stock|500 ml"),
            // The amount behind its food, in one unit or two.
            ("flour 250g (2 cups)", "250 g|flour|2 cup"), ("flour: 250 g or 2 cups", "250 g|flour|2 cup"), ("flour - 2 cups / 250g", "2 cup|flour|250 g"), ("butter 113g / 1/2 cup", "113 g|butter|0.5 cup"),
            ("olive oil 2 tbsp / 30 ml", "2 tbsp|olive oil|30 ml"), ("1 cup flour = 125 g", "1 cup|flour|125 g"), ("1 cup flour 125g", "1 cup|flour|125 g"),
            // A count and a weight: so many that weigh that much.
            ("3 bananas / 350 g", "350 g|bananas"), ("2 eggs 100g", "100 g|eggs"), ("1 onion | 150g", "150 g|onion"), ("4 cloves/12g garlic", "12 g|garlic"), ("1 stick (113g) butter", "113 g|butter"),
            ("113g/1 stick butter", "113 g|butter"), ("1 stick / 113 g butter", "113 g|butter"), ("2 sticks (1 cup/226g) butter", "226 g|butter"), ("1 bunch / 30g parsley", "30 g|parsley"), ("1 packet / 7g yeast", "7 g|yeast")
        ]
        for (line, expected) in cases { #expect(try Self.reading(line) == expected, "\(line)") }
    }

    @Test func amountsSideBySideAddUpOnlyInOneSystem() throws {
        let cases: [(line: String, read: String)] = [
            ("1 lb 450g ground turkey", "1 lb|ground turkey|450 g"), ("1 tbsp 15ml sesame oil", "1 tbsp|sesame oil|15 ml"), ("1/2 cup 120ml milk", "0.5 cup|milk|120 ml"), ("240 ml 1 cup milk", "240 ml|milk|1 cup"),
            ("1 cup 2 tbsp flour", "1.125 cup|flour"), ("1 lb 4 oz pork", "1.25 lb|pork"), ("1 kg 200 g potatoes", "1.2 kg|potatoes"), ("1 tbsp 1 tsp vinegar", "1.3333 tbsp|vinegar"),
            ("1 cup + 2 tbsp (150g) flour", "1.125 cup|flour|150 g"), ("1 1/4 cups plus 1 tbsp flour", "1.3125 cup|flour"), ("1 cup or 2 cups flour", "1 cup|flour|2 cup")
        ]
        for (line, expected) in cases { #expect(try Self.reading(line) == expected, "\(line)") }
        // A package's own size stays its size.
        for (line, expected) in [("1 can (400g/14oz) tomatoes", "400 g|tomatoes"), ("14 oz / 400 g can chickpeas", "14 oz|chickpeas"), ("2 x 400g / 14oz cans beans", "800 g|beans"), ("1 can 400g tomatoes", "400 g|tomatoes")] {
            #expect(try Self.reading(line) == expected, "\(line)")
        }
    }

    @Test func aRunOnListWithTwoUnitsKeepsItsItems() throws {
        let draft = try Self.draft(Self.runOn("Oat bars for the week Ingredients: 1 lb 450g oats 1 stick / 115 g butter 90g (1/2 cup, packed) muscovado sugar 2 eggs 90g 1/4 tsp salt Method: 1. Mix it all. 2. Bake until golden."))
        #expect(draft.ingredients.map(\.food) == ["oats", "butter", "muscovado sugar", "eggs", "salt"], "\(draft.ingredients.map(\.original))")
    }

    // MARK: - A method in one paragraph

    @Test func aParagraphIsOneStepForEachInstruction() throws {
        let method = "Whisk the honey with the butter till glossy. Add the egg and the cinnamon. In a second pan, toast the oats with the salt (no lumps. really!). Fold it all together, in three turns. Be careful not to tear it! "
            + "shape into 3 oz rounds (my aunt makes hers huge, so can you.). It should feel tacky. Rest for approx. 45 min. or until doubled. Bake at 400F for 18-20 minutes. Cool well. ENJOY, EVERYONE❤️"
        let steps = [
            "Whisk the honey with the butter till glossy.", "Add the egg and the cinnamon.", "In a second pan, toast the oats with the salt (no lumps. really!).", "Fold it all together, in three turns. Be careful not to tear it!",
            "shape into 3 oz rounds (my aunt makes hers huge, so can you.). It should feel tacky.", "Rest for approx. 45 min. or until doubled.", "Bake at 400F for 18-20 minutes. Cool well."
        ]
        let list = "Oat bars\n\n200 g oats\n113 g butter\n1 egg\n\n"
        #expect(try Self.draft(list + method).steps == steps)
        #expect(try Self.draft(RecipePostCaption.lines(fromRunOn: list + method, languages: Self.english)).steps == steps)
        let runOn = try Self.draft(Self.runOn(list + method))
        #expect(runOn.steps == steps, "\(runOn.steps)")
        #expect(runOn.ingredients.map(\.original) == ["200 g oats", "113 g butter", "1 egg"], "an amount said in a sentence opens no ingredient: \(runOn.ingredients.map(\.original))")
        // A page's whole method as one text, and the same given as its own lines.
        #expect(RecipeWebImporter.orderedSteps(from: method).map(\.text) == steps)
        #expect(RecipeWebImporter.orderedSteps(from: [["@type": "HowToStep", "text": method]]).map(\.text) == steps)
        #expect(RecipeWebImporter.orderedSteps(from: "1. Mix it. Rest it. Roll it out.\n2. Bake it.").map(\.text) == ["Mix it. Rest it. Roll it out.", "Bake it."])
        #expect(RecipeWebImporter.orderedSteps(from: ["Mix it. Rest it. Roll it out.", "Bake it."]).map(\.text) == ["Mix it. Rest it. Roll it out.", "Bake it."], "a page's own steps stay")
    }

    @Test func stepsTheWriterMadeStayAsWritten() throws {
        let list = "Oat bars\nIngredients:\n200 g oats\n113 g butter\nMethod:\n"
        let cases: [(method: String, steps: [String])] = [
            ("1. Mix the oats. Add the butter. Press it down.\n2. Bake it.", ["Mix the oats. Add the butter. Press it down.", "Bake it."]), ("Mix the oats. Add the butter.", ["Mix the oats. Add the butter."]),
            ("Mix the oats. Add the butter. Press it down.\nBake it. Cool it. Cut it.", ["Mix the oats. Add the butter. Press it down.", "Bake it. Cool it. Cut it."]),
            ("Mix the oats. Add the butter. Press it down.", ["Mix the oats.", "Add the butter.", "Press it down."]), ("Heat the oven to 180C. Mix it all. Bake for 1.5 hours.", ["Heat the oven to 180C.", "Mix it all.", "Bake for 1.5 hours."]),
            ("Heat to 375°F. for an hour... then wait. Mix the oats. Serve e.g. with jam.", ["Heat to 375°F. for an hour... then wait.", "Mix the oats.", "Serve e.g. with jam."]),
            ("Rest it.\nMix the oats. Add the butter. Press it down. Bake it. Cool it. Cut it up.", ["Rest it.", "Mix the oats.", "Add the butter.", "Press it down. Bake it. Cool it.", "Cut it up."])
        ]
        for (method, steps) in cases { #expect(try Self.draft(list + method).steps == steps, "\(method)") }
        // Spanish, and a part's own method.
        let parts = "Tarta\n\nFor the base:\n200 g oats\n113 g butter\nMix the oats with the butter. Press it into a tin. Bake until golden.\n\nFor the top:\n3 apples\n1 tbsp sugar\nSlice the apples."
        let blocks = try #require(RecipePartsReader.blocks(fromText: parts, languages: Self.english))
        var builder = RecipePartsBuilder()
        for block in blocks {
            let outline = RecipeBlockOutline(block: block, languages: Self.english)
            builder.add(block, outline: outline, draft: outline.hasIngredients ? PastedRecipeReader.readLineByLine(outline.body.joined(separator: "\n"), languages: Self.english) : nil)
        }
        #expect(builder.reading().parts.first?.steps == ["Mix the oats with the butter.", "Press it into a tin.", "Bake until golden."])
        #expect(RecipeMethodSteps.paragraph("Mezcla la harina. Añade el agua. Debe quedar lisa. Hornea 20 minutos.") == ["Mezcla la harina.", "Añade el agua. Debe quedar lisa.", "Hornea 20 minutos."])
    }

    @Test func aModelsOneStepIsTheTextsOwn() {
        let read = ["Mix the oats.", "Add the butter.", "Bake."]
        #expect(RecipeStepWords.restored(["Mix the oats, add the butter. Bake"], from: read) == read)
        #expect(RecipeStepWords.restored(["Mix the oats. Add the butter.", "Bake."], from: read) == read)
        #expect(RecipeStepWords.restored(["Mix the oats and something else."], from: read) == ["Mix the oats and something else."])
    }

    @Test func aTranslatedParagraphsStepsFindTheirOwnWords() {
        let pieces = [("Mezcla la avena.", "Mix the oats."), ("Hornea.", "Bake it."), ("Enfría bien la bandeja.", "Cool the tray well.")]
            .map { TranslatedRecipeLine(original: $0.0, english: $0.1, display: $0.1, isToCheck: false, isIngredient: false) }
        var line = TranslatedRecipeLine.joined(pieces)
        line.pieces = pieces
        let text = TranslatedRecipeText(plan: RecipeTranslationPlan(source: "es", display: "en"), lines: [line])
        #expect(text.line(readAs: "Mix the oats. Bake it.")?.original == "Mezcla la avena. Hornea.")
        #expect(text.line(forDisplay: "Cool the tray well.")?.original == "Enfría bien la bandeja.")
    }

    // MARK: - Wishes, talk and names

    @Test func aWishIsNoStepAndNoFood() throws {
        for line in ["HAPPY COOKING EVERYONE❤️", "ENJOY!!!", "Enjoy your bars! 😍", "Bon appétit ❤️", "¡Buen provecho!"] { #expect(RecipeLineNoise.isSignOff(line), "\(line) is a wish") }
        for line in ["Enjoy warm with ice cream.", "Enjoy cold", "Enjoy with 2 tbsp honey", "Happy hour punch", "Bake and enjoy!"] { #expect(!RecipeLineNoise.isSignOff(line), "\(line) is the recipe's") }
        let text = "Oat bars\n200 g oats\n113 g butter\nMix it all and bake.\nHAPPY COOKING EVERYONE❤️\n#oats #bars"
        for read in [try Self.draft(text), try Self.draft(RecipePostCaption.lines(fromRunOn: text, languages: Self.english)), try Self.draft(Self.runOn(text))] {
            #expect(read.ingredients.count == 2 && !read.steps.contains { $0.contains("HAPPY") }, "\(read.ingredients.map(\.original)) \(read.steps)")
        }
        let talk = try Self.draft("Oat bars\nRECIPE (below, and saved in my highlights)\n200 g oats\n113 g butter\nMix it all and bake.")
        #expect(!talk.notes.contains("RECIPE") && talk.ingredients.count == 2, "\(talk.notes)")
        #expect(!RecipeLineNoise.isTalk("3 oz rounds (my aunt makes hers huge)."), "a method's words that open with an amount are never talk")
    }

    @Test func aHookLosesToTheDishATagSays() {
        let caption = "YOU WERE RIGHT ABOUT THESE!👀\n\nsticky, oaty and done by supper\n\nMeet my Harvest bars, they travel well. Pack two.\n\n200 g oats\n113 g butter\n\nMix it all.\n\n#harvestbars #oats"
        let name = SpokenStepText.postName(read: "YOU WERE RIGHT ABOUT THESE!👀", isHelper: false, lines: ["200 g oats", "113 g butter"], steps: ["Mix it all."], caption: caption, spokenWords: "")
        #expect(name == "Harvest Bars", "\(name ?? "nil")")
        // A title that is the dish stays, whatever else a tag says.
        let titled = SpokenStepText.postName(read: "Salted Oat Bars", isHelper: false, lines: ["200 g oats"], steps: [], caption: "Salted Oat Bars\nperfect after a Sunday roast\n#sundayroast #oatbars", spokenWords: "")
        #expect(titled == "Salted Oat Bars", "\(titled ?? "nil")")
    }
}
