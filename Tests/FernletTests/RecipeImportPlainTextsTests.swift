// RecipeImportPlainTextsTests.swift
// FernletTests
//
// Ordinary recipes that must read as they are written (2026-12-03): a rule that cannot tell leaves a line as it stands, an
// ingredient an ingredient, a step a step, a note a note, in the order they are in. Every text is made up. The model is not
// run.

import Foundation
import Testing
import AIContext
import FernletDomainModel
@testable import AIProviders

@MainActor
struct RecipeImportPlainTextsTests {
    /// A quota store with nothing recorded, for a gate whose AI is off anyway.
    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    nonisolated private static let english = InputLanguages([.english])
    nonisolated private static let spanish = InputLanguages([.english, .spanish])

    private static func draft(_ text: String, languages: InputLanguages = english) throws -> PastedRecipeDraft {
        try #require(PastedRecipeReader.readLineByLine(text, languages: languages), "nothing read from \(text)")
    }

    private static func originals(_ draft: PastedRecipeDraft) -> [String] { draft.ingredients.map(\.original) }

    private static func reading(_ text: String) async throws -> RecipePartsReading {
        let blocks = try #require(RecipePartsReader.blocks(fromText: text, languages: english), "no parts in \(text)")
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(AIDeviceCapability(onDeviceFoundationModels: false)))
        return await RecipePartsReader.read(blocks: blocks, aiEnabled: false, gate: FernletAIGate(router: router, quotaStore: NoQuota(), intent: .off), languages: english)
    }

    /// The whole method in the order it is saved in.
    private static func method(_ reading: RecipePartsReading) -> [String] { reading.parts.flatMap(\.steps) + reading.dishSteps }

    /// One line of a plain list, read.
    private static func line(_ text: String, languages: InputLanguages = english) throws -> [PastedIngredientLine] {
        try draft("Plain loaf\n\nIngredients:\n500 g flour\n\(text)\n1 tsp salt\n\nMethod:\n1. Mix everything well.\n2. Bake for 40 minutes.", languages: languages)
            .ingredients.filter { !["500 g flour", "1 tsp salt"].contains($0.original) }
    }

    // MARK: - 1. A label and its amounts

    @Test(arguments: ["Serves: 4 adults, 6 children", "Yield: 4 large bowls, 6 small"])
    func aServingsLineHoldsNoList(_ line: String) throws {
        let draft = try Self.draft("Bean stew\n\(line)\n\nIngredients:\n2 cups beans\n1 onion\n\nMethod:\n1. Simmer it all for an hour.")
        #expect(draft.servings == 4, "\(line): \(draft.servings)")
        #expect(Self.originals(draft) == ["2 cups beans", "1 onion"], "\(Self.originals(draft))")
    }

    @Test func whatANoteOffersIsNoIngredient() throws {
        let draft = try Self.draft("""
            Flatbreads

            Ingredients
            300 g flour
            150 ml water
            1 tsp salt

            Method
            1. Knead the dough for five minutes.
            2. Fry each one in a dry pan.

            Topping ideas
            Harvest: 1/2 cup roast squash, 2 tbsp feta
            Garden: 1/4 cup peas, 1 tbsp mint

            Substitutions
            Buttermilk: 1 cup milk, 1 tbsp vinegar
            """)
        #expect(Self.originals(draft) == ["300 g flour", "150 ml water", "1 tsp salt"], "\(Self.originals(draft))")
        #expect(draft.steps == ["Knead the dough for five minutes.", "Fry each one in a dry pan."], "\(draft.steps)")
        for kept in ["Harvest: 1/2 cup roast squash, 2 tbsp feta", "Garden: 1/4 cup peas", "Buttermilk: 1 cup milk, 1 tbsp vinegar"] { #expect(draft.notes.contains(kept), "\(kept): \(draft.notes)") }
    }

    @Test func aVariationBehindTheMethodStaysBehindIt() throws {
        let draft = try Self.draft("Oat bars\n\nIngredients:\n2 cups oats\n1/2 cup honey\n\nMethod:\n1. Stir it all together.\n2. Bake for 20 minutes.\n\nVariation: 1/4 cup raisins, 2 tbsp seeds")
        #expect(Self.originals(draft) == ["2 cups oats", "1/2 cup honey"], "\(Self.originals(draft))")
        #expect(draft.notes.contains("raisins") || draft.steps.contains { $0.contains("Variation: 1/4 cup raisins, 2 tbsp seeds") }, "\(draft.notes) \(draft.steps)")
    }

    // MARK: - 2. Plus, minus

    @Test(arguments: [
        "2 tbsp olive oil, plus 1 tbsp for brushing", "1 cup minus 2 tbsp flour", "1/2 cup less 1 tbsp sugar", "3 tbsp butter plus 1 tsp for greasing"
    ])
    func anAmountForAPurposeStaysWithItsFood(_ written: String) throws {
        let lines = try Self.line(written)
        #expect(!lines.contains { ["brushing", "greasing", "for brushing", "minus", "1 cup minus"].contains($0.food.lowercased()) }, "\(lines.map(\.food))")
        for word in ["olive oil", "flour", "sugar", "butter"] where written.contains(word) { #expect(lines.allSatisfy { $0.food.lowercased().contains(word) }, "\(lines.map(\.food))") }
    }

    // MARK: - 3. A card's method

    @Test func aCardsMethodTagIsNoMethod() throws {
        let draft = try Self.draft("""
            Lentil bake

            Category: Dinner
            Method: Oven
            Cuisine: Mediterranean

            Ingredients
            2 cups lentils
            1 onion

            Instructions
            1. Boil the lentils.
            2. Bake for half an hour.
            """)
        #expect(draft.steps == ["Boil the lentils.", "Bake for half an hour."], "\(draft.steps)")
        #expect(Self.originals(draft) == ["2 cups lentils", "1 onion"], "\(Self.originals(draft))")
        let inline = try Self.draft("Lentil salad\n2 cups lentils\n1 onion\nMethod: Boil the lentils and toss with the onion.")
        #expect(inline.steps == ["Boil the lentils and toss with the onion."], "\(inline.steps)")
    }

    // MARK: - 4. A heading over the second list

    @Test(arguments: ["TOPPING", "For the topping", "Topping:", "For the glaze:"])
    func aHeadingOverTheSecondListMakesItAPart(_ heading: String) async throws {
        let reading = try await Self.reading("""
            Plum crisp

            4 cups plums
            1/2 cup sugar
            2 tbsp flour

            \(heading)
            1 cup oats
            1/3 cup butter

            Toss the plums with the sugar and flour.
            Rub the oats into the butter and scatter over.
            Bake for 40 minutes.
            """)
        #expect(reading.parts.map(\.lines.count) == [3, 2], "\(reading.parts)")
        #expect(reading.parts.last?.title == (heading.lowercased().contains("glaze") ? "Glaze" : heading == "TOPPING" ? "TOPPING" : "Topping"), "\(reading.parts.last?.title ?? "nil")")
        #expect(Self.method(reading) == ["Toss the plums with the sugar and flour.", "Rub the oats into the butter and scatter over.", "Bake for 40 minutes."], "\(Self.method(reading))")
    }

    // MARK: - 5. Foods that are verbs too

    @Test func aFoodWhoseNameIsAVerbStaysInItsList() throws {
        let text = "Plum tart\n\nIngredients:\n4 plums\nCream, to serve\nToast to taste\nIce, to serve\nRaspberries\nSeason salt\n2 tbsp sugar\n\nMethod:\n1. Slice the plums.\n2. Bake with the sugar."
        #expect(RecipeDishSplitter.split(text: text, languages: Self.english) == nil)
        let draft = try Self.draft(text)
        #expect(Self.originals(draft) == ["4 plums", "Cream, to serve", "Toast to taste", "Ice, to serve", "Raspberries", "Season salt", "2 tbsp sugar"], "\(Self.originals(draft))")
        #expect(draft.steps == ["Slice the plums.", "Bake with the sugar."], "\(draft.steps)")
    }

    @Test func aLongLineOfZestAndJuiceIsAnIngredient() throws {
        let text = "Citrus salad\n\nServes 4\n\nIngredients\nZest of 1 lemon and juice of 2 lemons\n1 lemon, juiced\nFinely grated zest and juice of 1 lime\n200 g rocket\n\nMethod\n1. Toss it all together."
        #expect(RecipeDishSplitter.split(text: RecipePostCaption.lines(fromRunOn: text, languages: Self.english), languages: Self.english) == nil)
        let draft = try Self.draft(text)
        #expect(draft.servings == 4 && draft.steps == ["Toss it all together."], "\(draft)")
    }

    // MARK: - 6. A weight in brackets behind a count

    @Test(arguments: [
        ("12 (about 500 g) new potatoes", 500.0), ("3 bags (600 g total) spinach", 600), ("4 (300 g) carrots", 300), ("2 (400 g) cans tomatoes", 800), ("4 (6 oz) salmon fillets", 24), ("2 (8-oz) steaks", 16), ("2 (150 g each) aubergines", 300)
    ])
    func aBracketIsTheWeightOfTheLotUnlessItIsOfEach(_ written: String, total: Double) throws {
        let package = try #require(RecipeLineMeasures.package(written), "\(written)")
        #expect(package.quantity == total, "\(written): \(package)")
    }

    // MARK: - 7. The method's order

    private static let bowls = """
        Beef bowls

        For the rice
        2 cups rice
        1 lime

        For the beef
        1 lb ground beef
        1 tsp cumin

        For the salsa
        1 cup corn
        1 red onion

        Method

        """

    @Test func stepsStayInOrderWhenAHeadingIsNoPart() async throws {
        let reading = try await Self.reading(Self.bowls + "Start the salsa\nMix the corn and onion.\nRice\nCook the rice.\nBeef\nBrown the beef with the cumin.\nBuild the bowls\nDivide everything between 4 bowls.")
        #expect(reading.parts.allSatisfy { $0.steps.isEmpty }, "\(reading.parts)")
        #expect(reading.dishSteps == ["Start the salsa: Mix the corn and onion.", "Rice: Cook the rice.", "Beef: Brown the beef with the cumin.", "Build the bowls: Divide everything between 4 bowls."], "\(reading.dishSteps)")
    }

    @Test func aStepBeforeTheFirstHeadingStaysFirst() async throws {
        let reading = try await Self.reading(Self.bowls + "Put a large pan of water on to boil.\nRice\nCook the rice.\nBeef\nBrown the beef with the cumin.")
        #expect(Self.method(reading).first == "Put a large pan of water on to boil.", "\(Self.method(reading))")
        #expect(Self.method(reading).count == 3, "\(Self.method(reading))")
    }

    @Test func stepsUnderEveryPartsOwnNameAreThatParts() async throws {
        let reading = try await Self.reading(Self.bowls + "Rice\nCook the rice.\nBeef\nBrown the beef with the cumin.\nSalsa\nMix the corn and onion.\nTo serve\nDivide everything between 4 bowls.")
        #expect(reading.parts.map(\.steps) == [["Cook the rice."], ["Brown the beef with the cumin."], ["Mix the corn and onion."]], "\(reading.parts.map(\.steps))")
        #expect(reading.dishSteps == ["To serve: Divide everything between 4 bowls."], "\(reading.dishSteps)")
    }

    @Test func aMethodHeadedOnlyByNamesIsAMethod() async throws {
        let reading = try await Self.reading("""
            Cherry pudding

            Chocolate sponge
            175 g butter
            3 eggs

            Cherry layer
            400 g cherries
            2 tbsp jam

            Sponge
            Heat the oven to 180C and beat the butter with the eggs.

            Cherry layer
            Drain the cherries and stir in the jam.

            To assemble
            Layer it all in a bowl.
            """)
        #expect(reading.parts.map(\.lines.count) == [2, 2], "\(reading.parts)")
        #expect(Self.method(reading) == ["Sponge: Heat the oven to 180C and beat the butter with the eggs.", "Cherry layer: Drain the cherries and stir in the jam.", "To assemble: Layer it all in a bowl."], "\(Self.method(reading))")
    }

    // MARK: - 8. A sign-off in the method

    @Test func whatLooksLikeASignOffCutsNothing() throws {
        let draft = try Self.draft("Broth noodles\n\nIngredients:\n1 l stock\n200 g noodles\n\nMethod:\n1. Soak the noodles and drain them. Save this liquid, you'll need it later. Heat the stock.\n2. Tip in the noodles.")
        #expect(draft.steps.joined(separator: " ").contains("Save this liquid, you'll need it later."), "\(draft.steps)")
        #expect(draft.steps.joined(separator: " ").contains("Heat the stock."), "\(draft.steps)")
        #expect(draft.steps.last == "Tip in the noodles.", "\(draft.steps)")
    }

    // MARK: - 9. Two measures of one amount

    @Test(arguments: ["8 c 2 l chicken stock", "2 T 30 ml soy sauce", "1 t 5 ml vanilla", "8 fl. oz. 240 ml milk"])
    func twoMeasuresOfOneAmountAreNotAdded(_ written: String) throws {
        let line = try #require(try Self.line(written).first)
        let whole: [String: (Double, String)] = ["8 c 2 l chicken stock": (8, "cup"), "2 T 30 ml soy sauce": (2, "tbsp"), "1 t 5 ml vanilla": (1, "tsp"), "8 fl. oz. 240 ml milk": (8, "fl oz")]
        #expect(line.quantity == whole[written]?.0, "\(line)")
    }

    // MARK: - 10. Where a sentence ends

    @Test(arguments: ["Fry over med. heat for 4 minutes.", "Beat on med. speed until pale.", "Spread in an 8x8-in. pan and chill.", "Layer in a 2-qt. dish and bake.", "Tip onto an 18x13-in. sheet and roast."])
    func anAbbreviationEndsNoSentence(_ step: String) throws {
        let draft = try Self.draft("Bake\n\nIngredients:\n2 cups oats\n1 egg\n\nMethod:\n\(step) Let it stand for a moment. Serve it warm with yogurt.")
        #expect(draft.steps.first == step, "\(draft.steps)")
    }

    // MARK: - 11. The first step of a method with no heading

    @Test(arguments: ["Cream butter & sugar.", "Cream butter + sugar.", "Flour, then butter, then egg.", "Egg in, then flour.", "Flour, sugar, butter, eggs.", "Fill 3 tins.", "225 deg til 195 internal, abt 12 hrs"])
    func theFirstStepOfAMethodWithNoHeadingIsAStep(_ step: String) throws {
        let draft = try Self.draft("Nan's cake\n\n2 cups flour\n1 cup sugar\n1/2 cup butter\n2 eggs\n\n\(step)\nBake 350 for 30 min.")
        #expect(Self.originals(draft) == ["2 cups flour", "1 cup sugar", "1/2 cup butter", "2 eggs"], "\(Self.originals(draft))")
        #expect(draft.steps.first == step, "\(draft.steps)")
    }

    // MARK: - 12. Captions

    @Test(arguments: [
        ("Silky hummus 🤍 no peeling, promise", "Silky hummus"), ("Soft dinner rolls 🧈 brushed with garlic butter", "Soft dinner rolls"), ("Lunch idea no. 9 🍱 Pesto pasta salad", "Pesto pasta salad"),
        ("Tomato soup 🍅 ready in ten minutes", "Tomato soup")
    ])
    func whatIsSaidBehindATitlesEmojiIsNoName(_ title: String, name: String) {
        let body = ["1 can chickpeas", "2 tbsp tahini", "Blend the hummus.", "2 cups flour", "Shape the rolls.", "Brush with garlic butter.", "200 g pasta", "3 tbsp pesto", "Toss the salad.", "4 tomatoes", "Simmer the soup for ten minutes."]
        #expect(RecipeNameLine.dishTitle(title, saidIn: body) == name, "\(RecipeNameLine.dishTitle(title, saidIn: body) ?? "nil")")
    }

    @Test(arguments: ["Hey! Here's that ricotta bake I made last night", "Hey guys! Here's that bean stew you all wanted", "Hello friends! Here is a stew that takes 10 minutes"])
    func aGreetingIsNoName(_ opening: String) {
        let caption = opening + "\n\n2 cups beans\n1 onion\n\nSimmer the beans with the onion."
        let read = RecipeNameLine.name(opening)
        let name = SpokenStepText.postName(read: read, isHelper: false, lines: ["2 cups beans", "1 onion"], steps: ["Simmer the beans with the onion."], caption: caption, spokenWords: "")
        #expect(name.map { !RecipeNameLine.isGreeting($0) } ?? true, "\(name ?? "nil")")
        #expect(!RecipeNameLine.isGreeting(read) && !RecipeNameLine.isGreeting("Hello Dolly bars"), "\(read)")
    }

    @Test func cupsOfADishServedInThemAreServings() async throws {
        let cups = try Self.draft("Berry Trifle Cups\nMakes 6 cups\n\nIngredients:\n2 cups berries\n1 cup custard\n\nMethod:\n1. Layer the cups.")
        #expect(cups.servings == 6 && cups.notes.contains("Makes 6 cups"), "\(cups)")
        let sauce = try Self.draft("Red sauce\nMakes 6 cups\n\nIngredients:\n2 cans tomatoes\n1 onion\n\nMethod:\n1. Simmer it.")
        #expect(sauce.servings == 1 && sauce.notes.contains("Makes 6 cups"), "\(sauce)")
        let parts = try await Self.reading("Red lasagne\nMakes 6 cups\n\nSauce:\n2 cans tomatoes\n1 onion\n\nTopping:\n1 cup cheese\n2 tbsp basil\n\nMethod:\n1. Simmer it.")
        #expect(parts.dishNotes.contains("Makes 6 cups"), "\(parts.dishNotes)")
    }

    @Test func aPagesRatingsAreNoIngredients() throws {
        let draft = try Self.draft("Rice salad\n\nIngredients\n2 cups rice\n1 cucumber\n\nMethod\n1. Toss the rice with the cucumber.\n\nRatings\n4.5 out of 5\n1,512 user ratings")
        #expect(Self.originals(draft) == ["2 cups rice", "1 cucumber"], "\(Self.originals(draft))")
        #expect(draft.steps == ["Toss the rice with the cucumber."], "\(draft.steps)")
    }

    @Test func aYieldOnTwoLinesIsKept() throws {
        let draft = try Self.draft("Granola\n\nYield\nAbout 8 cups\n\nIngredients\n4 cups oats\n1/2 cup honey\n\nMethod\n1. Bake it all for 30 minutes.")
        #expect(draft.notes.contains("About 8 cups"), "\(draft.notes)")
    }

    // MARK: - 13. Forms

    @Test(arguments: [
        ("200 g #flour", 200.0, "g", "flour"), ("2 tbsp #greekYogurt", 2, "tbsp", "greek yogurt"), ("1 cup of #oats", 1, "cup", "oats"), ("200 g plain #flour", 200, "g", "flour"), ("− 250 g sugar", 250, "g", "sugar"), ("° 2 cups oats", 2, "cup", "oats"),
        ("・ 3 tbsp oil", 3, "tbsp", "oil"), ("Sugar ....... 90 g", 90, "g", "sugar"), ("90 g [sugar](https://pantry.example/sugar)", 90, "g", "sugar"), ("[Honey](https://pantry.example/honey) 50 g", 50, "g", "honey"),
        ("Water (30°C) 350 g", 350, "g", "water"), ("T55 flour 400 g", 400, "g", "flour"), ("Chocolate 70% 100 g", 100, "g", "chocolate"), ("Milk 2% 200 ml", 200, "ml", "milk"), ("Tipo 00 flour 450 g", 450, "g", "flour")
    ])
    func aFormIsReadAsItIsMeant(_ written: String, quantity: Double, unit: String, food: String) throws {
        let lines = try Self.line(written)
        let line = try #require(lines.first)
        #expect(lines.count == 1 && line.quantity == quantity && line.unit == unit && line.food.lowercased().contains(food), "\(written): \(lines)")
    }

    @Test func anEmojiThatIsTheFoodStaysWithItsAmount() throws {
        let draft = try Self.draft("Loaf\n\nIngredients:\n200 g flour\n🧈 50g\nHoney to drizzle\n🥚 x2\n🧂 pinch\n\nMethod:\n1. Mix it all.")
        #expect(Self.originals(draft) == ["200 g flour", "50 g 🧈", "Honey to drizzle", "2 🥚", "pinch 🧂"], "\(Self.originals(draft))")
        #expect(draft.ingredients.first { $0.original.hasPrefix("Honey") }?.quantity == nil)
    }

    @Test func aTagBehindAFoodIsATag() {
        #expect(RecipeLineForms.read("2 cups flour #baking") == "2 cups flour #baking")
        #expect(RecipeLineForms.read("Stir in the #oats") == "Stir in the oats")
        #expect(RecipeLineForms.read("80 g #blueberries #yum") == "80 g blueberries #yum")
        #expect(RecipeLineForms.read("Dinner tonight #family") == "Dinner tonight #family")
    }

    @Test func foodsOverTheirAmountsAreReadFoodFirst() throws {
        let draft = try Self.draft("Banana loaf\n\nIngredients\nFlour\n2 cups\nButter\n1/2 cup\nBananas\n3\nEggs\n2\n\nMethod\n1. Mash the bananas.\n2. Bake for an hour.")
        #expect(Self.originals(draft) == ["2 cups Flour", "1/2 cup Butter", "3 Bananas", "2 Eggs"], "\(Self.originals(draft))")
        let salted = try Self.draft("Focaccia\n\nIngredients\nFlour\n500 g\nWater\n400 ml\nFlaky salt\n\nMethod\n1. Mix the flour and water.\n2. Bake for half an hour.")
        #expect(Self.originals(salted) == ["500 g Flour", "400 ml Water", "Flaky salt"], "\(Self.originals(salted))")
    }

    @Test func aNumberGluedToItsStepIsItsNumber() throws {
        let along = try Self.draft("Loaf\n\nIngredients\n500 g flour\n350 g water\n\nMethod\n1.Mix 2.Knead 3.Bake for 35 minutes")
        #expect(along.steps == ["Mix", "Knead", "Bake for 35 minutes"], "\(along.steps)")
        let lined = try Self.draft("Pasta\n\nIngredients\n200 g pasta\n2 cloves garlic\n\nMethod\n1.Boil the pasta\n2.Fry the garlic\n3.Toss together")
        #expect(lined.steps == ["Boil the pasta", "Fry the garlic", "Toss together"], "\(lined.steps)")
        #expect(PastedRecipeReader.numberedStep("2.cups flour") == nil)
    }

    // MARK: - 14. Spanish

    @Test func latasOfAWeightAreOneIngredient() throws {
        let draft = try Self.draft("Ensalada\n\nIngredientes\n2 latas de 400 g de garbanzos\n1 cebolla\n\nPreparación\n1. Mezclar todo.", languages: Self.spanish)
        #expect(Self.originals(draft) == ["2 latas de 400 g de garbanzos", "1 cebolla"], "\(Self.originals(draft))")
    }

    @Test(arguments: [("2 cs de azúcar", "tbsp"), ("1 cc de sal", "tsp"), ("3 c.s. de aceite", "tbsp"), ("1 c/c de pimienta", "tsp")])
    func cucharasWrittenInLettersAreSpoons(_ written: String, unit: String) throws {
        let draft = try Self.draft("Ensalada\n\nIngredientes\n\(written)\n1 cebolla\n\nPreparación\n1. Mezclar todo.", languages: Self.spanish)
        #expect(draft.ingredients.first.flatMap { $0.unit.flatMap { RecipeUnit.normalized($0)?.rawValue } } == unit, "\(draft.ingredients)")
    }

    @Test func englishCsIsNoCup() throws {
        let line = try #require(try Self.line("2 cs flour").first)
        #expect(line.unit.flatMap { RecipeUnit.normalized($0)?.rawValue } != "cup", "\(line)")
    }
}
