// RecipeImportRoundThreeTests.swift
// FernletTests
//
// What the review of the import round found in ordinary recipes (2026-12-03): a card's times taken for the method,
// a note ending the recipe, foods that are also the words parts are headed by, and texts a pattern never came back
// from. Every text is made up. The model is not run.

import Foundation
import Testing
import FernletDomainModel
import FoodCatalog
@testable import AIProviders

struct RecipeImportRoundThreeTests {
    private static let english = InputLanguages([.english])

    // MARK: - Helpers

    private static func draft(_ text: String) throws -> PastedRecipeDraft {
        try #require(PastedRecipeReader.readLineByLine(text, languages: english), "nothing read from \(text)")
    }

    /// `text` as it is pasted, and as a caption's lines, which read the same.
    private static func bothWays(_ text: String) -> [String] {
        [text, RecipePostCaption.lines(fromRunOn: text, languages: english)]
    }

    private static func parts(_ text: String) -> [String] {
        (RecipePartsReader.blocks(fromText: text, languages: english) ?? []).compactMap(\.heading)
    }

    private static func originals(_ draft: PastedRecipeDraft) -> [String] { draft.ingredients.map(\.original) }

    /// A recipe with `lines` between its name and its list.
    private static func card(_ lines: String...) -> String {
        "Lentil Pot\n" + lines.joined(separator: "\n") + "\nIngredients\n1 cup lentils\n2 carrots\n1 tbsp oil\nMethod\nFry the carrots in the oil.\nSimmer with the lentils."
    }

    // MARK: - A card's times

    @Test func aCardsTimesAreNoMethodsHeading() throws {
        let cards: [(text: String, servings: Int?)] = [
            (Self.card("Prep: 10 min", "Cook: 25 min"), nil), (Self.card("Prep: 10 min | Cook: 25 min | Serves 3"), 3), (Self.card("Prep 10 mins", "Cooking 25 mins"), nil),
            (Self.card("Preparation: 10 minutes", "Cooking: 25 minutes", "Serves: 3"), 3), (Self.card("Prep", "10 mins", "Cook", "25 mins"), nil), (Self.card("Prep Time:", "10 min", "Cooking time", "1 hr 20 min"), nil),
            (Self.card("Prep: 10 mins   Cook: 25 mins"), nil), (Self.card("Prep: 20 min, plus rising", "Bake: 25 min"), nil), (Self.card("Cook: 25 min • Difficulty: Easy • Serves 3"), 3), (Self.card("SERVINGS", "3"), 3),
            (Self.card("Tiempo de preparación: 10 minutos", "Tiempo de cocción: 1 hora"), nil), (Self.card("Preparación: 10 minutos", "Cocción: 25 minutos"), nil)
        ]
        for (text, servings) in cards {
            for written in Self.bothWays(text) {
                let draft = try Self.draft(written)
                #expect(draft.name == "Lentil Pot", "\(written)")
                #expect(draft.ingredients.map(\.food) == ["lentils", "carrots", "oil"], "\(written): \(Self.originals(draft))")
                #expect(draft.steps == ["Fry the carrots in the oil.", "Simmer with the lentils."], "\(written): \(draft.steps)")
                #expect(servings == nil || draft.servings == servings, "\(written): \(draft.servings)")
            }
        }
        // Times under the list are no method either, and a step that only waits is a step.
        let under = try Self.draft("Bean dip\nIngredients\n1 can beans\n2 tbsp oil\nPrep: 5 min\nInstructions\nBlend the beans with the oil.\nRest overnight.\nChill 2 hours.")
        #expect(under.ingredients.count == 2 && under.steps == ["Blend the beans with the oil.", "Rest overnight.", "Chill 2 hours."], "\(under.steps)")
        // The same words over a method still head it.
        for heading in ["Preparation", "Preparation:", "Cooking:", "Preparación:", "Method (25 mins):"] {
            let method = try Self.draft("Bean dip\nIngredients\n1 can beans\n\(heading)\nBlend the beans.")
            #expect(method.steps == ["Blend the beans."], "\(heading): \(method.steps)")
        }
        for line in ["Prep: 15 min", "Prep: 15 min | Cook: 20 min | Serves 4", "Cook time 20 minutes", "Total: 1 hr 5 min", "Rest: overnight", "Prep 10 mins, cook 25 mins"] { #expect(RecipeTimesCard.pieces(of: line) != nil, "\(line) is a card's") }
        for line in ["Cook 20 minutes", "Bake 22-25 minutes, chill 4 hours", "Rest overnight.", "Prep the leeks", "Bake: 350F", "1 cup rice", "Chill for 2 hours and serve"] { #expect(RecipeTimesCard.pieces(of: line) == nil, "\(line) is no card's") }
    }

    // MARK: - Notes

    @Test func aNoteOnItsOwnLineIsThatLineOnly() throws {
        let among = "Bean stew\nIngredients\n1 can beans\nNote: tinned is fine\n2 leeks\nTip: use the green tops too\n1 tsp cumin\nMethod\n1. Soften the leeks.\nTip: keep the heat low.\n2. Add the beans and cumin.\nEquipment: a heavy pot\n3. Simmer for 10 minutes."
        for text in Self.bothWays(among) {
            let draft = try Self.draft(text)
            #expect(draft.ingredients.map(\.food) == ["beans", "leeks", "cumin"], "\(Self.originals(draft))")
            #expect(draft.steps == ["Soften the leeks.", "Add the beans and cumin.", "Simmer for 10 minutes."], "\(draft.steps)")
            for note in ["tinned is fine", "keep the heat low"] { #expect(draft.notes.contains(note), "\(draft.notes)") }
        }
        // Above the list a note takes nothing with it.
        let above = try Self.draft("Bean stew\nNote: this one is vegan!\nIngredients\n1 can beans\n2 leeks\nMethod\nSimmer it all.")
        #expect(above.ingredients.count == 2 && above.steps == ["Simmer it all."] && above.notes.contains("this one is vegan"))
        let runOn = try Self.draft(RecipePostCaption.lines(fromRunOn: "Bean stew for a cold night at home Ingredients: 1 can beans 2 leeks 1 tsp cumin Tip: tinned beans are fine here. Method: 1. Soften the leeks. 2. Add the beans and cumin. 3. Simmer for ten minutes.", languages: Self.english))
        #expect(runOn.ingredients.count == 3 && runOn.steps.count == 3, "\(runOn.steps)")
    }

    @Test func aBlockOfNotesEndsWhereTheRecipeGoesOn() throws {
        let tools = try Self.draft("Loaf\nEquipment\nA loaf tin\nA sieve\nIngredients\n2 cups flour\n1 tsp salt\nMethod\nMix and bake.")
        #expect(tools.ingredients.count == 2 && tools.steps == ["Mix and bake."])
        let amounts = try Self.draft("Loaf\nNotes\nMakes a small one\n2 cups flour\n1 tsp salt\nStir and bake.")
        #expect(amounts.ingredients.map(\.food) == ["flour", "salt"], "\(Self.originals(amounts))")
        let numbered = try Self.draft("Loaf\nIngredients\n2 cups flour\n1 tsp salt\nMethod\n1. Mix it all.\nTips\nKeep the dough wet.\n2. Bake it.")
        #expect(numbered.steps == ["Mix it all.", "Bake it."], "\(numbered.steps)")
        // After the steps nothing follows a block of notes, whatever it says.
        let after = try Self.draft("Loaf\nIngredients\n2 cups flour\n1 tsp salt\nMethod\n1. Mix it all.\n2. Bake it.\nNotes\n2 cups of rye work too.")
        #expect(after.ingredients.count == 2 && after.steps.count == 2, "\(after.steps)")
        #expect(Self.parts("Pie\nFor the crust:\n2 cups flour\n100 g butter\nNotes\nKeep it cold.\nFor the filling:\n3 apples\n1 tbsp sugar\nMethod\nBake.") == ["Crust", "Filling"])
    }

    // MARK: - A listed recipe

    @Test func aListedRecipeIsNeverRetold() throws {
        let plain = try Self.draft("Turkey with 30 Shallots\n6 turkey thighs\n30 shallots\n1 cup cider\n1 tbsp oil\nBrown the turkey in the oil.\nAdd the shallots and 1 cup cider.\nBraise for 50 minutes.")
        #expect(plain.name == "Turkey with 30 Shallots")
        #expect(Self.originals(plain) == ["6 turkey thighs", "30 shallots", "1 cup cider", "1 tbsp oil"], "\(Self.originals(plain))")
        #expect(plain.steps.count == 3)
        let headed = try Self.draft("My grandmother's 20 minute soup, with 1 cup of love in it.\nStir it on a cold night and add 2 friends.\nIngredients\n1 l stock\n2 carrots\n100 g noodles\nMethod\nSimmer the stock with the carrots.\nAdd 100 g noodles and cook 6 minutes.")
        #expect(headed.ingredients.map(\.food) == ["stock", "carrots", "noodles"], "\(Self.originals(headed))")
    }

    // MARK: - Foods that are also the words parts are headed by

    @Test func aFoodIsNoPartBecauseAnotherLineHeadsOne() throws {
        let bowls = "Corn bowls\nIngredients\nDressing\n3 tbsp lemon juice\n1 tsp oil\nEverything else\n1 cup corn\nSalsa\n1 can beans\nHot sauce\n1 avocado\nMethod\nMix it."
        #expect(!Self.parts(bowls).contains { ["Salsa", "Hot sauce"].contains($0) }, "\(Self.parts(bowls))")
        let bulleted = "Pulled jackfruit buns\nIngredients\nSauce\n- 1 cup ketchup\n- 2 tbsp vinegar\nEverything else\n- 2 cans jackfruit\n- Slaw\n- 4 buns\n- Pickles\nMethod\n1. Simmer.\n2. Fill the buns."
        #expect(!Self.parts(bulleted).contains { ["Slaw", "Pickles"].contains($0) }, "\(Self.parts(bulleted))")
    }

    @Test func aBareFoodThatIsASectionsWordIsNeverLost() throws {
        for food in ["Salsa", "Gravy", "Slaw", "Salad", "Salsa verde", "Dressing", "Pickles"] {
            for text in ["Rice bowls\nIngredients\n1 cup rice\n\(food)\n1 can beans\n1 avocado\nMethod\n1. Cook the rice.\n2. Top it.", "Rice bowls\nIngredients\n- 1 cup rice\n- \(food)\n- 1 can beans\n- 1 avocado\nMethod\n1. Cook the rice.\n2. Top it.",
                         "Rice bowls\n\n1 cup rice\n4 slices ham\n\(food)\n2 eggs\n1 avocado"] {
                for written in Self.bothWays(text) {
                    let foods = Self.originals(try Self.draft(written))
                    #expect(Self.parts(written).contains(food) || foods.contains(food), "\(food) is lost from \(written)")
                }
            }
        }
        // Two names straight over their lists are parts.
        let tacos = "Taco night\n\nMarinade\n1 lb chicken\n2 tbsp oil\n\nSalsa\n2 tomatoes\n1 lime\n\nMethod\nGrill it."
        #expect(Self.parts(tacos) == ["Marinade", "Salsa"], "\(Self.parts(tacos))")
    }

    @Test func aPointingHandAndAPairOfTildesNameAPart() {
        let runOn = "Corn tacos for a crowd tonight 🌮 MARINADE 1 lb jackfruit 1/4 cup soy sauce 1 tbsp oil Slaw 👇 2 cups cabbage 1 carrot ~ Lime Cream ~ 1/2 cup yogurt 1 lime Steps: 1. Marinate the jackfruit for an hour 2. Fry it and fill the tacos"
        #expect(Self.parts(RecipePostCaption.lines(fromRunOn: runOn, languages: Self.english)) == ["MARINADE", "Slaw", "Lime Cream"])
    }

    @Test func aFoodNamedAfterNutritionIsAFood() throws {
        let draft = try Self.draft("Vegan queso\nIngredients\n1 cup cashews\nNutritional yeast, 1/4 cup\n1 tsp paprika\nMethod\nBlend it.\nNutritional info per serving: 120 calories, 4g protein")
        #expect(draft.ingredients.map(\.food) == ["cashews", "Nutritional yeast", "paprika"], "\(Self.originals(draft))")
        for line in ["Nutrition", "Nutritional info", "Nutrition per serving:", "Macros:", "Macros for the whole recipe"] { #expect(RecipeLineNoise.isNutritionHeading(line), "\(line) heads macros") }
        for line in ["Nutritional yeast", "Macro friendly burrito bowl"] { #expect(!RecipeLineNoise.isNutritionHeading(line), "\(line) heads nothing") }
    }

    @Test func aMeasuredFatIsAFoodAndAMacrosLineIsNot() throws {
        let cases: [(text: String, foods: [String])] = [
            ("Shortcrust\n250 g flour\n120 g fat\n3 tbsp water\nRub the fat into the flour.", ["flour", "fat", "water"]),
            ("Protein pancakes\nIngredients\n2 egg whites\n30g protein\n1 tsp baking powder\nMethod\nFry.", ["egg whites", "protein", "baking powder"]),
            ("Potted duck\nIngredients\n1 kg duck legs\n200g fat\n1 sprig thyme\nMethod\nCook slowly.", ["duck legs", "fat", "thyme"])
        ]
        for (text, foods) in cases {
            let draft = try Self.draft(text)
            #expect(draft.ingredients.map(\.food) == foods, "\(Self.originals(draft))")
        }
        let after = try Self.draft("Shortcrust\nIngredients\n250 g flour\nFat 120g\n3 tbsp water\nMethod\nRub it in.")
        #expect(after.ingredients.count == 3, "\(Self.originals(after))")
        // Macros beside macros stay out, above the list, in it and below it.
        for text in ["Wraps\n30g protein\n12g fat\nIngredients\n2 eggs\n1 wrap\nMethod\nFry.", "Wraps\nIngredients\n2 eggs\n1 wrap\nMethod\nFry.\nProtein 30g\nFat 12g", "Wraps\nIngredients\n2 eggs\n1 wrap\nMacros\n30g protein\n12g fat\nMethod\nFry."] {
            let draft = try Self.draft(text)
            #expect(draft.ingredients.map(\.food) == ["eggs", "wrap"], "\(text): \(Self.originals(draft))")
        }
    }

    @Test func aLowCIsCupsAndAnOvensHeatIsNot() throws {
        let draft = try Self.draft("Caramel corn\n12 c popped corn\n1 c butter\n2 c brown sugar\n10 C water\nBake at 250F for an hour.")
        #expect(draft.ingredients.map { "\($0.quantity ?? 0) \($0.unit ?? "")" } == ["12.0 cup", "1.0 cup", "2.0 cup", "10.0 cup"], "\(Self.originals(draft))")
        for line in ["160C for 35 mins", "180 c fan, 20 minutes", "Oven 90C", "75°C for 2 hours"] { #expect(RecipeLineNoise.isHeat(line), "\(line) is a heat") }
        for line in ["12 c water", "12c water", "16 c stock"] { #expect(!RecipeLineNoise.isHeat(line), "\(line) is cups") }
    }

    @Test func theDishsNameIsNoIngredientOfItsFirstPart() throws {
        let rice = "Prawn Fried Rice\n\nPrawns\n1 lb prawns\n1 tbsp oil\nSear the prawns for 2 minutes.\n\nRice\n3 cups cooked rice\n2 eggs\nFry the rice with the eggs."
        let split = try #require(RecipeDishSplitter.split(text: rice, languages: Self.english))
        let first = try #require(split.dishes.first?.blocks.first)
        let draft = try Self.draft(RecipeBlockOutline(block: first, languages: Self.english).body.joined(separator: "\n"))
        #expect(Self.originals(draft) == ["1 lb prawns", "1 tbsp oil"], "\(Self.originals(draft))")
    }

    @Test func servingsInWordsReadPastTen() throws {
        for (line, count) in [("Serves eleven", 11), ("Feeds twelve", 12), ("Serves: four", 4)] {
            #expect(try Self.draft("Punch\n\(line)\nIngredients\n2 lemons\n1 l soda").servings == count, "\(line)")
        }
        #expect(try Self.draft("Punch for twelve\nIngredients\n2 lemons\n1 l soda").servings == 12)
    }

    // MARK: - Tags at the end

    @Test func theTagsAtTheEndGoWithTheirRowOfDots() {
        for (text, kept) in [("Bake it. #bread #loaf", "Bake it."), ("Bake it . . . . #bread", "Bake it"), ("Bake it...\n.\n.\n#bread#loaf\n", "Bake it"), ("My #1 loaf", "My #1 loaf"), ("Bake it. #", "Bake it. #"), ("#bread", ""),
                             ("Horno.\n#pan_casero #ñoquis2", "Horno."), ("Bake it. #bread!", "Bake it. #bread!")] {
            #expect(RecipePostCaption.withoutTrailingTags(text) == kept, "\(text)")
        }
    }

    // MARK: - Bounds

    /// Texts a pattern or a walk may go round in: each piece, repeated to a caption's length.
    private static let hostilePieces = [
        "🌮", "👩‍🍳", "A ", " ", "\u{00A0}", "\n", ", ", "the ", "#tag ", ". ", " - ", "(1 ", "1 cup flour ", "a or b, ", "For The Sauce ", "1. A ", "Ab: 1 ", "Stir 1 cup flour. ", "a - b\n", "1 (15 oz) can "
    ]
    /// How long each text is: a length's square shows, and an unoptimised build is still quick.
    private static let hostileLength = 1_000

    /// The seconds `work` keeps its thread busy: what else the machine does at the time is no part of it.
    private static func seconds(_ work: () -> Void) -> Double {
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        work()
        return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e9
    }

    @Test func noTextKeepsTheReadersLong() {
        var slowest = (seconds: 0.0, text: "")
        for piece in Self.hostilePieces {
            for opening in ["", "Soup Ingredients: 1 cup flour "] {
                let whole = opening + String(repeating: piece, count: Self.hostileLength / piece.unicodeScalars.count + 1)
                let seconds = Self.seconds {
                    _ = PastedRecipeReader.readLineByLine(RecipePostCaption.lines(fromRunOn: String(whole.unicodeScalars.prefix(Self.hostileLength)), languages: Self.english), languages: Self.english)
                }
                if seconds > slowest.seconds { slowest = (seconds, opening + piece) }
            }
        }
        // Each takes a fraction of a second on its own; the room is for an unoptimised build.
        #expect(slowest.seconds < 5, "\(slowest)")
    }

    @Test func noLineKeepsItsReadersLong() {
        var slowest = (seconds: 0.0, text: "")
        for piece in Self.hostilePieces {
            let line = String(String(repeating: piece, count: RecipeLineText.maxLineCharacters).unicodeScalars.prefix(RecipeLineText.maxLineCharacters - 1))
            for opening in ["", "1 cup ", "Salt "] {
                let seconds = Self.seconds {
                    _ = RecipeSectionHeadings.reading(of: opening + line)
                    _ = RecipeTimesCard.pieces(of: opening + line)
                    _ = RecipeLineNoise.isRequest(opening + line)
                    _ = RecipeLineNoise.isTime(opening + line)
                    _ = RecipeLineSeveral.amountPieces(opening + line, languages: Self.english)
                    _ = RecipeLineKind(opening + line, languages: Self.english)
                    _ = RecipeWebImporter.parseIngredientLine(opening + line, languages: Self.english)
                }
                if seconds > slowest.seconds { slowest = (seconds, opening + piece) }
            }
        }
        #expect(slowest.seconds < 2, "\(slowest)")
    }

    @Test func aLineLongerThanALineIsProse() {
        let long = "1 cup " + String(repeating: "very ", count: 100) + "fine flour"
        #expect(RecipeLineText.isProse(long) && RecipeLineKind("Marinade Salsa " + long, languages: Self.english) == .step && RecipeTimesCard.pieces(of: long) == nil)
        #expect(RecipeWebImporter.parseIngredientLine("1   cup \t of\u{00A0}\u{00A0}flour", languages: Self.english)?.name == "flour", "odd spaces are ordinary ones")
        #expect(RecipeLineText.withoutLongGaps("a" + String(repeating: " ", count: 40) + "b" + String(repeating: "\n", count: 40) + "c  d") == "a  b\nc  d")
    }

    @Test func aHugeNumberIsNoAmount() {
        for number in [String(repeating: "9", count: 300), "1e400", "1/0", "0/0", "99999999999999999999"] {
            let draft = PastedRecipeReader.readLineByLine("Soup\nIngredients:\n\(number) cups salt\n1 cup flour", languages: Self.english)
            #expect(draft?.ingredients.last?.food == "flour", "\(number)")
            for line in draft?.ingredients ?? [] { #expect(line.quantity?.isFinite ?? true) }
        }
        // Out of range as whole millilitres, which no amount is.
        for line in ["99999999999999999999 cl water", "92233720368547758 dl water"] {
            #expect(RecipeWebImporter.parseIngredientLine(line, languages: Self.english)?.unit != RecipeUnit.milliliter.rawValue, "\(line)")
        }
    }
}
