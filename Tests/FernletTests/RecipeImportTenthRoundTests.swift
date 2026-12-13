// RecipeImportTenthRoundTests.swift
// FernletTests
//
// What the reading check of 2026-12-13 left: a shop's aisles and the end of a page, servings said in odd places, a method
// in shorthand under its list, the foods a dish is served with, a label over foods with no amount. Every text is made up.
// The model is not run.

import AIContext
import Foundation
import Testing
import FernletDomainModel
@testable import AIProviders

@MainActor
struct RecipeImportTenthRoundTests {
    /// A quota store with nothing recorded, for a gate whose AI is off anyway.
    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    nonisolated private static let english = InputLanguages([.english])
    nonisolated private static let spanish = InputLanguages([.spanish])

    private static func draft(_ text: String, _ languages: InputLanguages = english) throws -> PastedRecipeDraft {
        try #require(PastedRecipeReader.readLineByLine(text, languages: languages), "nothing read from \(text)")
    }

    private static func caption(_ text: String) throws -> PastedRecipeDraft { try draft(RecipePostCaption.lines(fromRunOn: text, languages: english)) }

    private static func reading(_ text: String, _ languages: InputLanguages = english) async throws -> RecipePartsReading {
        let blocks = try #require(RecipePartsReader.blocks(fromText: text, languages: languages), "no parts in \(text)")
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(AIDeviceCapability(onDeviceFoundationModels: false)))
        return await RecipePartsReader.read(blocks: blocks, aiEnabled: false, gate: FernletAIGate(router: router, quotaStore: NoQuota(), intent: .off), languages: languages)
    }

    /// Each ingredient as "quantity unit food", the amount left out where none was read.
    private static func rows(_ lines: [PastedIngredientLine]) -> [String] {
        lines.map { line in [line.quantity.map { RecipeLineAmounts.text(of: $0) }, line.unit, line.food].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " ") }
    }

    /// The one line `written` is read as, in a plain list.
    private static func row(_ written: String) throws -> [String] {
        rows(try draft("Plain stew\n\nIngredients:\n500 g beans\n\(written)\n1 tsp salt\n\nMethod:\n1. Simmer everything.\n2. Serve it hot.").ingredients)
            .filter { !["500 g beans", "1 tsp salt"].contains($0) }
    }

    // MARK: - What a page prints around its recipe

    private static let aisles = """
        Skillet Gnocchi

        Ingredients

        Produce
        2 Zucchini, sliced
        1 pint Cherry tomatoes
        Dairy
        4 oz Feta
        Pasta & Grains
        1 lb Gnocchi
        Oils and Vinegars
        3 tbsp Olive oil

        Directions

        1. Brown the gnocchi in half the oil.
        2. Add the vegetables and cook 8 minutes.
        3. Crumble over the feta.
        """

    @Test func aShopsAislesAreNoFoodsAndNoParts() throws {
        #expect(RecipePartsReader.blocks(fromText: Self.aisles, languages: Self.english) == nil)
        #expect(try Self.rows(Self.draft(Self.aisles).ingredients) == ["2 serving Zucchini", "2 cup Cherry tomatoes", "4 oz Feta", "1 lb Gnocchi", "3 tbsp Olive oil"])
        // One name that could be an aisle's, over its list, stays a part's.
        #expect(RecipePageEnds.withoutAisles(["Meat", "1 lb beef", "Condiments", "1 tbsp mustard"]).count == 4)
    }

    @Test func theEndOfAPageIsNoStep() throws {
        let page = """
            Red Lentil Dal

            Serves 4
            Ingredients: 4

            UNITS: US

            1 cup red lentils
            1 onion, chopped
            2 tsp cumin seeds
            3 cups water

            Local Offers

            Method
            Rinse the lentils until the water is clear.
            Fry the onion and cumin until golden, then add the lentils and water.
            Simmer for 20 minutes.

            Goes well with
            Garlic naan
            Cucumber salad
            Previous post: Five soups for cold days
            Twitter  Pinterest  WhatsApp
            About the author
            I'm Marta and I cook for four.
            """
        let dal = try Self.draft(page)
        #expect(dal.servings == 4)
        #expect(dal.ingredients.count == 4)
        #expect(dal.steps == ["Rinse the lentils until the water is clear.", "Fry the onion and cumin until golden, then add the lentils and water.", "Simmer for 20 minutes."])
        #expect(dal.notes.contains("Garlic naan"))
        #expect(dal.notes.contains("I'm Marta"))
    }

    @Test func numberedNotesBehindAMethodWithNoNumbersStayNotes() throws {
        let stew = try Self.draft("""
            Okra Stew

            Ingredients
            1 lb okra
            1 can tomatoes

            Instructions
            Fry the okra in a little oil until it browns.
            Add the tomatoes and simmer 15 minutes.

            Notes
            1. No okra? Use green beans.
            2. Keeps for three days.
            """)
        #expect(stew.steps.count == 2)
        #expect(stew.notes.contains("No okra?"))
    }

    // MARK: - Servings

    @Test(arguments: [
        ("This serves 5 hungry people", 5), ("It's enough for 6.", 6), ("serves 3ish", 3), ("~10 servings", 10), ("Recipe serves 2", 2), ("Enough for 4 days", nil)
    ]) func servingsAreReadHoweverTheyAreSaid(line: String, count: Int?) {
        #expect(PastedRecipeReader.servingsCount(in: LanguagePack.folded(line)) == count)
    }

    @Test func aTitleSaysHowManyItMakes() throws {
        let list = "\n\n2 cups flour\n1 cup milk\n2 eggs\n\nMethod\nMix it all.\nFry in a hot pan."
        let cases: [(String, String, Int)] = [("Corn fritters - makes about 9 fritters", "Corn fritters", 9), ("Corn fritters, makes 12", "Corn fritters", 12), ("Corn fritters (serves 4ish)", "Corn fritters", 4)]
        for (title, name, servings) in cases {
            let read = try Self.draft(title + list)
            #expect(read.servings == servings, "\(title)")
            #expect(read.name.hasPrefix(name), "\(title)")
        }
        let spanish = try Self.draft("Tortitas de maíz (6 porciones)\n\n2 tazas de harina\n1 taza de leche\n2 huevos\n\nPreparación\nMezcla todo.\nFríe en una sartén.", Self.spanish)
        #expect(spanish.servings == 6)
    }

    @Test func cupsAreServingsOnlyWhenNothingElseIs() throws {
        let list = "\n\n3 cups oats\n1 cup almonds\n1/2 cup honey\n\nMethod\nMix it all.\nBake until golden."
        #expect(try Self.draft("Almond crunch\n\nMakes about 6 cups" + list).servings == 6)
        #expect(try Self.draft("Almond crunch\n\nMakes about 6 cups\nServes 10" + list).servings == 10)
        #expect(try Self.draft("Almond sauce\n\nMakes 2 cups" + list).servings == 1)
    }

    // MARK: - A method in shorthand

    @Test func aMethodInShorthandIsStepsAndNoFoods() throws {
        let curry = try Self.draft("""
            Red prawn curry

            coconut milk 400ml
            red curry paste 2 tbsp
            prawns 300g
            lime 1
            coriander

            Fry paste in a spoon of the coconut milk
            Rest of the milk in, simmer 5 mins
            Prawns 3 mins
            Lime + fish sauce, taste
            Coriander
            """)
        #expect(curry.ingredients.count == 5)
        #expect(curry.steps.count == 5)
        let dip = try Self.draft("Bean dip\n\n1 can white beans\n1 lemon\n2 tbsp olive oil\nsalt\n\nmash leave lumpy")
        #expect(dip.ingredients.count == 4)
        #expect(dip.steps == ["mash leave lumpy"])
    }

    @Test func stepsNumberedWithBareFiguresAreNoAmounts() throws {
        let chili = try Self.draft("""
            Bean chili

            2 cans pinto beans
            1 onion
            1 bottle dark beer
            2 tsp cumin

            1 Brown the onion in oil
            2 Cumin, 1 min
            3 Beer, scrape bottom
            4 Beans, simmer 40 min
            """)
        #expect(chili.ingredients.count == 4)
        #expect(chili.steps == ["Brown the onion in oil", "Cumin, 1 min", "Beer, scrape bottom", "Beans, simmer 40 min"])
        // A list that happens to count up stays a list.
        let soup = try Self.draft("Veg soup\n\n500 ml stock\n1 tsp salt\n\n1 onion, chopped\n2 carrots, sliced\n3 potatoes, peeled\n\nMethod\nSimmer until soft.")
        #expect(soup.ingredients.count == 5)
    }

    // MARK: - What a dish is served with

    @Test(arguments: [
        ("Pittas, olives and chilli sauce to serve", ["Pittas", "olives", "chilli sauce"]),
        ("Toasted pumpkin seeds and torn basil, to finish", ["pumpkin seeds", "basil"]),
        ("Cooked short-grain rice, kimchi and sliced radishes (for serving)", ["short-grain rice", "kimchi", "radishes"]),
        ("topping: burrata, pesto, pine nuts, rocket", ["burrata", "pesto", "pine nuts", "rocket"]),
        ("salt, pepper, chilli oil", ["salt", "pepper", "chilli oil"])
    ]) func eachFoodOfAServedLineIsRead(line: String, foods: [String]) throws {
        #expect(try Self.row(line) == foods)
    }

    @Test(arguments: [("Parsley, roughly chopped, to serve", 1), ("Naan or rice, to serve", 1), ("Chicken thighs, skin on", 1)]) func oneServedFoodStaysOne(line: String, count: Int) throws {
        #expect(try Self.row(line).count == count)
    }

    @Test func aLabelOverJuiceAndSugarIsAPart() async throws {
        let cake = """
            Orange Syrup Cake

            200g butter
            200g caster sugar
            3 eggs
            200g self raising flour
            Syrup: juice of 2 oranges and 80g caster sugar

            Method
            Beat everything but the syrup and bake 40 minutes.
            Warm the syrup and pour it over.
            """
        #expect(try Self.draft(cake).steps.count == 2)
        #expect(try Self.draft(cake).ingredients.count == 6)
    }

    // MARK: - What a set of unseen texts found

    @Test func aTitleThatCountsItsDipsIsNoFood() throws {
        let post = """
            4 SAUCES FOR BBQ SEASON 🔥

            1. GREEN GARLIC SAUCE
            1 cup parsley
            2 cloves garlic
            1/2 cup olive oil
            Blend until smooth

            2. SMOKY TOMATO SAUCE
            1 can tomatoes
            1 tbsp smoked paprika
            2 tbsp vinegar
            Simmer for 20 min until thick
            """
        let split = try #require(RecipeDishSplitter.split(text: post, languages: Self.english))
        #expect(split.dishes.map(\.title) == ["GREEN GARLIC SAUCE", "SMOKY TOMATO SAUCE"])
        #expect(!split.dishes[0].blocks.flatMap(\.lines).isEmpty)
    }

    @Test func theLastOfAnEachLineKeepsItsOwnAmount() throws {
        #expect(try Self.row("1 tsp each cumin, oregano, onion powder, 1/4 tsp cayenne") == ["1 tsp cumin", "1 tsp oregano", "1 tsp onion powder", "0.25 tsp cayenne"])
    }

    @Test(arguments: ["Lime crema ~ 120g sour cream, 2 tbsp lime juice", "Lime crema = 120g sour cream, 2 tbsp lime juice", "sauce - 1/2 c sour cream, 2 tbsp lime juice", "To fill: 120g sour cream, 2 tbsp lime juice"])
    func aLabelWithAnyMarkLeadsItsFoods(line: String) throws {
        #expect(RecipeLineSeveral.labelApart(line, languages: Self.english)?.count == 2)
    }

    @Test func theFoodThatGoesOverTheLastIsRead() throws {
        #expect(try Self.row("4 tbsp apricot jam, icing sugar for dusting").count == 2)
        #expect(try Self.row("300 g flour, plus more for dusting").count == 1)
    }

    @Test func aDayBeforeItsFoodsIsNoFood() throws {
        #expect(try Self.row("wed/thurs: mango + lime zest") == ["mango", "lime zest"])
    }

    @Test(arguments: ["2 x 20cm sandwich tins", "a 9 inch springform pan"]) func aTinByItsSizeIsNoFood(line: String) {
        #expect(RecipeCardLines.isFact(line))
        #expect(!RecipeCardLines.isFact("2 x 400g tins tomatoes"))
    }

    @Test func aFoodOfTheListIsNoName() throws {
        let post = """
            My weeknight goulash recipe is finally here 🍲 (you asked)

            INGREDIENTS:
            2 lbs beef chuck
            2 onions
            3 tbsp paprika
            2 bay leaves
            3 cups broth

            FOR NOODLES:
            300 g egg noodles
            2 tbsp butter

            STEPS:
            1. Brown the beef with the onions.
            2. Add the paprika, bay leaves and broth. Simmer 2 hours.
            3. Boil the noodles and toss them in butter.
            """
        let blocks = try #require(RecipePartsReader.blocks(fromText: post, languages: Self.english))
        #expect(blocks.first?.lines.first?.hasPrefix("My weeknight goulash") ?? false)
    }

    @Test func aPostsNameStandsBehindItsSeries() {
        #expect(RecipePostName.title(of: "Budget dinners pt 4: chickpea coconut stew") == "chickpea coconut stew")
        #expect(RecipePostName.title(of: "dinner tonight: lazy ramen bowls") == "lazy ramen bowls")
    }

    // MARK: - One recipe stays one dish

    @Test func aListIsNotCutIntoDishes() throws {
        let wrapped = """
            Chana Masala
            Serves: 4
            Ingredients
            Onion, 1 large
            cut into rings
            Tomatoes, peeled and
            chopped 3 medium
            Oil 3 tablespoons
            Chickpeas 2 cups
            Salt to taste
            Fresh coriander leaves,
            chopped 2 tablespoons
            Method
            1. Fry the onion in the oil.
            2. Add the rest and simmer.
            """
        #expect(RecipeDishSplitter.split(text: wrapped, languages: Self.english) == nil)
        let flan = """
            Flan de naranja

            Por Ana Soler | 3 de marzo de 2021 | 12 comentarios

            Un postre fácil. Queda mejor de un día para otro.

            INGREDIENTES
            500 ml de leche
            4 huevos
            La piel de media naranja
            100 g de azúcar

            CÓMO HACERLO PASO A PASO
            Paso 1. Calienta la leche con la piel.
            Paso 2. Bate los huevos con el azúcar y mezcla.
            """
        #expect(RecipeDishSplitter.split(text: flan, languages: Self.spanish) == nil)
        let read = try Self.draft(flan, Self.spanish)
        #expect(read.ingredients.count == 4)
        #expect(read.steps.count == 2)
    }

    @Test func aPostOfSeveralRecipesStillSplits() throws {
        let post = """
            Sunday cook-up (2 recipes)

            Recipe 1: Paprika Pork
            Ingredients: 2 lb pork loin, 2 tbsp smoked paprika, 1 tsp salt
            Method: Roast at 400F for 35 minutes.

            Recipe 2: Garlic Rice
            Ingredients: 2 cups rice, 4 cloves garlic
            Method: Fry the garlic, add the rice and simmer 15 minutes.
            """
        #expect(RecipeDishSplitter.split(text: post, languages: Self.english)?.dishes.map(\.title) == ["Paprika Pork", "Garlic Rice"])
    }

    @Test func servingsBeforeTheTimesAndColoursBehindACount() throws {
        #expect(try Self.draft("Bean salad\n\n2 cups beans\n1 onion\n1 tbsp oil\n\nToss it all together.\nSERVES 6 AS A SIDE  PREP 10 MINS").servings == 6)
        #expect(try Self.row("2 bell peppers, 1 red 1 green, diced").count == 1)
        #expect(RecipeLineKind.isNumberedTitle("4 dressings to keep in the fridge"))
        #expect(!RecipeLineKind.isNumberedTitle("2 salads to serve"))
    }
}
