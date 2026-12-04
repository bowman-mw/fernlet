// RecipeImportRoundSevenTests.swift
// FernletTests
//
// An amount stays with its own food, what stands around a title is no food, and a heading is neither a step nor the name
// (2026-12-03). Every text is made up. The model is not run.

import AIContext
import Foundation
import Testing
import FernletDomainModel
@testable import AIProviders

@MainActor
struct RecipeImportRoundSevenTests {
    /// A quota store with nothing recorded, for a gate whose AI is off anyway.
    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    nonisolated private static let english = InputLanguages([.english])

    private static func draft(_ text: String) throws -> PastedRecipeDraft {
        try #require(PastedRecipeReader.readLineByLine(text, languages: english), "nothing read from \(text)")
    }

    private static func caption(_ text: String) throws -> PastedRecipeDraft { try draft(RecipePostCaption.lines(fromRunOn: text, languages: english)) }

    private static func originals(_ draft: PastedRecipeDraft) -> [String] { draft.ingredients.map(\.original) }

    private static func reading(_ text: String) async throws -> RecipePartsReading {
        let blocks = try #require(RecipePartsReader.blocks(fromText: text, languages: english), "no parts in \(text)")
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(AIDeviceCapability(onDeviceFoundationModels: false)))
        return await RecipePartsReader.read(blocks: blocks, aiEnabled: false, gate: FernletAIGate(router: router, quotaStore: NoQuota(), intent: .off), languages: english)
    }

    /// The lines of a plain list that hold `written`.
    private static func lines(_ written: String) throws -> [PastedIngredientLine] {
        try draft("Plain stew\n\nIngredients:\n500 g beans\n\(written)\n1 tsp salt\n\nMethod:\n1. Simmer everything.\n2. Serve it hot.")
            .ingredients.filter { !["500 g beans", "1 tsp salt"].contains($0.original) }
    }

    // MARK: - 1. An amount and its own food

    @Test(arguments: [
        "Herby vinaigrette: 4 tbsp oil, 2 tbsp vinegar, 1 tsp honey, enough for 2", "Salad bowl: 4 tbsp oil, 2 tbsp vinegar, 1 tsp honey, done in 5 #easy", "Sunday dressing 4 tbsp oil 2 tbsp vinegar 1 tsp honey 1 cup",
        "Quick tray bake: 4 tbsp oil, 2 tbsp vinegar, 1 tsp honey, bake 30 min at 200", "Protein pot: 4 tbsp oil, 2 tbsp vinegar, 1 tsp honey, protein 25g", "Glaze with 4 tbsp oil, 2 tbsp vinegar and 1 tsp honey, makes 12", "Family glaze 4 tbsp oil, 2 tbsp vinegar, 1 tsp honey since 1985"
    ])
    func aListThatEndsOnAFigureKeepsItsAmounts(_ text: String) throws {
        let read = try Self.caption(text).ingredients
        for (food, quantity, unit) in [("oil", 4.0, "tbsp"), ("vinegar", 2, "tbsp"), ("honey", 1, "tsp")] {
            #expect(read.contains { $0.food.lowercased().hasPrefix(food) && $0.quantity == quantity && $0.unit == unit }, "\(food): \(read.map { "\($0.quantity ?? 0) \($0.unit ?? "") \($0.food)" })")
        }
    }

    @Test(arguments: [
        "Chicken breast 500g Garlic 4 cloves Soy sauce 3 tbsp Mix it all and bake.", "Chicken breast - 500g Garlic - 4 cloves Soy sauce - 3 tbsp", "Ingredients: chicken breast 500g garlic 4 cloves soy sauce 3 tbsp Method: Mix it all and bake."
    ])
    func aListWrittenFoodFirstIsStillRead(_ text: String) throws {
        let read = try Self.caption(text).ingredients
        #expect(read.contains { $0.food.lowercased().contains("chicken") && $0.quantity == 500 } && read.contains { $0.food.lowercased().contains("soy") && $0.quantity == 3 }, "\(read.map { "\($0.quantity ?? 0) \($0.unit ?? "") \($0.food)" })")
    }

    // MARK: - 2. A count, a weight and what is done

    @Test(arguments: ["3 onions, 450g, diced fine", "2 carrots, 200g, cut in coins", "1 swede, 400 g, in small dice", "2 leeks, 300g, white part only", "4 shallots 120 g, sliced"])
    func aWeightBehindACountIsTheFoodsOwn(_ written: String) throws {
        let lines = try Self.lines(written)
        #expect(lines.count == 1 && ["onions", "carrots", "swede", "leeks", "shallots"].contains(lines[0].food.lowercased()), "\(written): \(lines.map(\.food))")
    }

    @Test func twoFoodsOnALineAreTwoThoughTheSecondIsPrepared() throws {
        #expect(try Self.lines("1 box pasta, 1 lb shredded mozzarella").map(\.food) == ["pasta", "mozzarella"])
        #expect(try Self.caption("Sheet pan chicken 🍋 (43g protein!) 2 chicken breasts 1 lb potatoes 2 tbsp oil 1 tsp oregano Roast it all for 30 minutes.").ingredients.first?.food == "chicken breasts")
        #expect(try Self.lines("sesame seeds + spring onion to garnish").count == 2)
        #expect(try Self.lines("dill + lime to finish").count == 2)
        #expect(try Self.caption("Oat mug: 1 egg, 30 g oats, 100 ml milk. Protein 25g").ingredients.map(\.food) == ["egg", "oats", "milk"])
        #expect(try Self.lines("1 tsp paprika, black pepper to taste").map(\.quantity) == [1, nil])
        #expect(try Self.caption("Save this one! Herby yogurt: 1/2 cup yogurt, 2 tbsp dill, 1 tbsp lemon juice, 1 tsp paprika").ingredients.map(\.food) == ["yogurt", "dill", "lemon juice", "paprika"])
    }

    @Test func aCountOfPeopleAndAHeadingInEverydayWordsAreWhatTheySay() async throws {
        let reading = try Self.draft("Lemon chicken\n4 ppl\n\n8 chicken thighs\n2 onions, grated\n\nDo this\nBrown the chicken well.\nLid on, low, 45 min.")
        #expect(reading.ingredients.map(\.food) == ["chicken thighs", "onions"])
        #expect(reading.servings == 4)
        let bowl = try await Self.reading("Fish Plates\n\nThe fish — 1 lb cod, cubed\nThe crunch — 1 red onion, 1 cucumber\nThe green — a fistful of dill\n\nSoak the onion in ice water.\nToss it all.")
        #expect(bowl.parts.map { $0.title ?? "" }.contains("Green"))
        let plate = try await Self.reading("Grain plate\n\nGrain - 2 cups brown rice\nProtein - 1 lb ground turkey\nVeggie - 1 bag frozen peas\n\nCook the rice.\nBrown the turkey.")
        #expect(plate.parts.flatMap(\.lines).map(\.line.original) == ["2 cups brown rice", "1 lb ground turkey", "1 bag frozen peas"], "\(plate)")
        #expect(try Self.draft("Fajitas\n\nChicken: 2 lbs, sliced thin\nPeppers: 3, any color\nTortillas: 8 small\n\nMethod\nBake at 425.").ingredients.map(\.food) == ["Chicken", "Peppers", "Tortillas"])
        let pitas = try await Self.reading("Greek pitas\n\nIngredients\nThe marinade — 1 cup yogurt, 2 tbsp lemon juice\nVeg — 1 cucumber, 2 tomatoes\nBread — 4 pitas\n\nMethod\nGrill it all.")
        #expect(pitas.parts.map(\.lines.count) == [2, 2, 1], "\(pitas.parts)")
        let stack = try await Self.reading("Pancakes\n\ndry: 2 cups flour, 2 tsp baking powder\nwet: 1 cup milk, 2 eggs\ntoppings: berries, maple syrup\n\nMix dry. Mix wet. Cook on a griddle.")
        #expect(stack.parts.map(\.lines.count) == [2, 2, 2], "\(stack.parts)")
        let roast = try await Self.reading("ROAST DUCK\n\nbrine\n- 1 gal water\n- 1 cup coarse salt\n\nduck\n- one 4 to 5 lb duck\n- 2 tbsp butter\n\n1/ Heat the water with the salt.\n2/ Soak the duck in it overnight.\n3/ Roast at 400 for an hour.")
        #expect(roast.parts.count == 2)
    }

    // MARK: - 3. Around the title

    @Test(arguments: [
        "Vegan · 1 pot · 50 minutes", "Vegetarian | 1 pan | 30 min", "Rated 4.6 out of 5 stars | 88 ratings", "Hands-on time 15 min  Oven time 40 min", "* Print * Rate * Save", "BY ODALYS", "JUMP TO RECIPE", "Recipe details",
        "Prep 20 / Cook 1hr", "3 reviews | Write a review", "Save to My Recipes", "Units: US  M"
    ])
    func whatStandsUnderATitleIsNoFood(_ line: String) throws {
        let text = "Barley Risotto\n\(line)\n\nIngredients\n300 g barley\n1 onion\n\nMethod\n1. Fry the onion.\n2. Stir in the barley."
        #expect(RecipeDishSplitter.split(text: text, languages: Self.english) == nil)
        let draft = try Self.draft(text)
        #expect(draft.name == "Barley Risotto" && Self.originals(draft) == ["300 g barley", "1 onion"] && draft.steps == ["Fry the onion.", "Stir in the barley."], "\(draft)")
    }

    @Test(arguments: ["Two dips for the party", "A small weeknight spread"])
    func aTitleOverSeveralDishesIsNoFood(_ title: String) async throws {
        let text = title + "\n\nBeet Hummus\n\n2 beets\n1 cup chickpeas\nBlend the beets with the chickpeas.\n\nHerb Yogurt\n\n1 cup yogurt\n2 tbsp dill\nStir the dill into the yogurt."
        let split = try #require(RecipeDishSplitter.split(text: text, languages: Self.english), "no dishes")
        for dish in split.dishes {
            let foods = dish.blocks.flatMap(\.lines).flatMap { [$0] }
            let draft = PastedRecipeReader.readLineByLine(([dish.title] + foods).joined(separator: "\n"), languages: Self.english)
            #expect(draft.map { !$0.ingredients.contains { $0.original == title } } ?? true, "\(dish)")
        }
    }

    // MARK: - 4. Served with, topped with

    @Test func whatADishIsServedWithIsAListAndNoSteps() async throws {
        let reading = try await Self.reading("Larb Plates\n\nLARB\n500 g pork\n2 tbsp rice powder\n\nDRESSING\n3 tbsp lime juice\n1 tbsp fish sauce\n\nSERVE WITH\nCabbage wedges\nCucumber\nSticky rice\n\nInstructions:\n1. Fry the pork.\n2. Stir in the dressing.")
        #expect(reading.parts.last?.lines.map(\.line.original) == ["Cabbage wedges", "Cucumber", "Sticky rice"], "\(reading.parts)")
        #expect(reading.parts.allSatisfy { $0.steps.isEmpty } && reading.dishSteps == ["Fry the pork.", "Stir in the dressing."], "\(reading)")
    }

    @Test(arguments: ["Ice and mint sprigs, to serve", "Ice and lemon slices", "Cream and berries, to serve", "Toast and salted butter, to serve"])
    func twoFoodsWithAVerbsWordFirstAreFoods(_ written: String) throws {
        let draft = try Self.draft("Iced tea\n\n2 cups tea\n3 tbsp sugar\n\(written)\n\nStir the sugar into the tea. Chill well. Pour it out cold.")
        #expect(draft.ingredients.contains { $0.original.hasPrefix(String(written.prefix(3))) } && !draft.steps.contains(written), "\(Self.originals(draft)) \(draft.steps)")
    }

    @Test func theLastFoodOfADrinkIsAFood() throws {
        let draft = try Self.draft("Garden Mule\n2 oz vodka\n1/2 oz lime juice\nTop with ginger beer\nShake the vodka with the lime, strain over ice and top up.")
        #expect(Self.originals(draft) == ["2 oz vodka", "1/2 oz lime juice", "Top with ginger beer"] && draft.ingredients.last?.food == "ginger beer", "\(draft)")
        #expect(draft.steps == ["Shake the vodka with the lime, strain over ice and top up."], "\(draft.steps)")
        let steps = try Self.draft("Rice bowl\n\n2 cups rice\n1 can beans\n\nBoil the rice\nAdd the beans\nTop with sour cream")
        #expect(steps.steps.last == "Top with sour cream", "\(steps.steps)")
    }

    // MARK: - 5. Steps as written

    @Test func aLayeringStepStaysAsItIs() throws {
        let step = "Third of the meat, 3 sheets, third of the sauce, 3 sheets, rest of it all."
        let draft = try Self.draft("Lasagne\n\n1 lb meat\n9 sheets pasta\n2 cups sauce\n\nBrown the meat.\n\(step)\nBake 40 min.")
        #expect(draft.steps == ["Brown the meat.", step, "Bake 40 min."], "\(draft.steps)")
        #expect(Self.originals(draft) == ["1 lb meat", "9 sheets pasta", "2 cups sauce"], "\(Self.originals(draft))")
    }

    @Test(arguments: ["/ ", "- ", ".- ", ": "])
    func stepsNumberedWithAnotherMarkAreSteps(_ mark: String) throws {
        let draft = try Self.draft("Roast bird\n- 1 gal water\n- 1/2 cup salt\n- 1 chicken\n\n1\(mark)Heat 1 quart of the water with the salt.\n2\(mark)Add the chicken and chill.\n3\(mark)Roast at 425 for 20 min, then 375 for 50 min.")
        #expect(Self.originals(draft) == ["1 gal water", "1/2 cup salt", "1 chicken"], "\(Self.originals(draft))")
        #expect(draft.steps == ["Heat 1 quart of the water with the salt.", "Add the chicken and chill.", "Roast at 425 for 20 min, then 375 for 50 min."], "\(draft.steps)")
    }

    @Test func aTerseStepThatEndsOnAFigureIsNoFood() throws {
        let text = "Lamb stew\nPrep 15 / Cook 2hr\n\n1 kg lamb\n3 carrots\n1 l stock\n\nbrown the lamb well\nstock in, lid on, 2 hrs\ncarrots last 30\ntake the lid off and reduce the sauce"
        #expect(RecipeDishSplitter.split(text: text, languages: Self.english) == nil)
        let draft = try Self.draft(text)
        #expect(draft.name == "Lamb stew" && draft.ingredients.filter { $0.quantity != nil }.count == 3, "\(draft)")
    }

    // MARK: - 6. Headings and names

    @Test(arguments: ["Spice blend:", "Dry mix:", "Spice Mix"])
    func aMixIsAPartAndNoStep(_ heading: String) async throws {
        let reading = try await Self.reading("Taco evening\n\n\(heading)\n1 tbsp chili powder\n2 tsp cumin\n\nTacos:\n1 lb beef\n8 shells\n\nMethod:\nBrown the beef with the spices.")
        #expect(reading.dishTitle == "Taco evening" && reading.parts.map(\.lines.count) == [2, 2], "\(reading)")
        #expect(reading.parts.allSatisfy { $0.steps.isEmpty } && reading.dishSteps == ["Brown the beef with the spices."], "\(reading)")
    }

    @Test func aHeadingOfTwoFoodsIsNotTheName() async throws {
        let reading = try await Self.reading("Moussaka Supreme\nServes 6\n\nLAMB & AUBERGINE\n500 g lamb\n2 aubergines\n\nWHITE SAUCE\n50 g butter\n500 ml milk\n\nMethod\nBrown the lamb. Layer it with the aubergines. Bake for an hour.")
        #expect(reading.dishTitle == "Moussaka Supreme" && reading.dishServings == 6, "\(reading.dishTitle ?? "nil")")
        #expect(reading.parts.map(\.lines.count) == [2, 2], "\(reading.parts)")
    }

    @Test func labelsInLowerCaseOrWithADashHeadTheirLists() async throws {
        for text in ["fish tacos\n\nfish: 1 lb cod, 2 tsp chili powder\nslaw: 2 cups cabbage, 1 carrot, 2 tbsp lime juice\ncrema: 1/2 cup sour cream, 1 tsp hot sauce",
                     "Fish tacos\n\nThe fish — 1 lb cod, 2 tsp chili powder\nThe slaw — 2 cups cabbage, 1 carrot, 2 tbsp lime juice\nThe crema — 1/2 cup sour cream, 1 tsp hot sauce"] {
            for written in [text, RecipePostCaption.lines(fromRunOn: text, languages: Self.english)] {
                let reading = try await Self.reading(written)
                #expect(reading.parts.map(\.lines.count) == [2, 3, 2], "\(reading.parts)")
            }
        }
        // A food and its amount is no label.
        let list = try Self.draft("Loaf\n\nIngredients\nFlour — 2 cups\nButter - 2 tbsp\nEggs: 2\n\nMethod\n1. Mix it all.\n2. Bake it.")
        #expect(list.ingredients.map(\.quantity) == [2, 2, 2], "\(Self.originals(list))")
    }

    @Test func aPartsNameHasNoDash() async throws {
        let text = RecipePostCaption.lines(fromRunOn: "Pavlova\n\nFor the meringue —\n6 egg whites\n330 g sugar\n\nFor the curd —\n4 egg yolks\n2 lemons", languages: Self.english)
        let reading = try await Self.reading(text)
        #expect(reading.parts.map(\.title) == ["Meringue", "Curd"], "\(reading.parts.map(\.title))")
    }

    @Test func aLongTitleIsATitle() {
        #expect(SpokenStepText.isTitleLong("Crispy chicken thighs with lemon orzo and whipped feta on top"))
        #expect(!SpokenStepText.isTitleLong("This is the one I make every single week and you need to try it"))
        #expect(!SpokenStepText.isTitleLong("Who else could eat this every day of the whole week?"))
    }

    // MARK: - 7. What a recipe makes

    @Test func whatAPartsRecipeMakesAtItsEndIsTheDishs() async throws {
        let reading = try await Self.reading("Baklava rolls\n\nFor the filling\n300 g pistachios\n1 tsp cardamom\n\nFor the syrup\n1 cup sugar\n1/2 cup water\n\nRoll the nuts up tightly.\nBake 35 min.\n\nMakes 24 pieces")
        #expect(reading.dishServings == 24, "\(reading)")
    }

    @Test func aboutSoManyDozenIsDozens() throws {
        let draft = try Self.draft("Pierogi\n\n3 cups flour\n1 cup water\n\nKnead the dough. Fill and pinch them.\nMakes about 4 doz. Freeze uncooked on a tray.")
        #expect(draft.servings == 48, "\(draft.servings)")
        #expect((draft.steps + [draft.notes]).joined().contains("Freeze uncooked on a tray."))
    }

    @Test(arguments: ["Serves 2. Tag a noodle lover 👇", "Serves 2. Perfect for date night!"])
    func whatIsSaidBehindServingsIsNoStep(_ line: String) throws {
        let draft = try Self.draft("Noodles\n\n200 g noodles\n2 tbsp miso\n\n1. Boil the noodles.\n2. Stir in the miso.\n\n\(line)")
        #expect(draft.servings == 2 && draft.steps == ["Boil the noodles.", "Stir in the miso."], "\(draft)")
    }

    // MARK: - 8. Lines

    @Test func aSecondAmountThatDoesNotAddIsNoFoodsName() throws {
        let line = try #require(try Self.lines("75g caster sugar, plus 2 tbsp").first)
        #expect(line.quantity == 75 && line.food == "caster sugar", "\(line)")
        #expect(try Self.lines("2 tbsp olive oil, plus 1 tsp").first?.quantity.map { abs($0 - 2.333) < 0.01 } == true)
    }

    @Test(arguments: [("3 blocks (60 g) curry roux", 60.0), ("10 sheets (270 g) filo pastry", 270), ("2 cans (400 g) chickpeas", 800), ("2 blocks (14 oz) tofu", 28)])
    func aShapeWithNoLabelWeighsTheLot(_ written: String, total: Double) throws {
        #expect(RecipeLineMeasures.package(written)?.quantity == total, "\(written): \(String(describing: RecipeLineMeasures.package(written)))")
    }

    @Test func anOrangeIsAFruitAndNoColour() throws {
        #expect(try Self.lines("1 orange, 2 strips of peel").map(\.original) == ["1 orange, 2 strips of peel"])
        #expect(try Self.lines("1 orange and 1 lemon").map(\.food) == ["orange", "lemon"])
        #expect(try Self.lines("1 red and 1 green bell pepper").map(\.food) == ["red bell pepper", "green bell pepper"])
    }

    @Test func aPairWithAPlusIsOneLine() throws {
        #expect(try Self.lines("Banana + peanut butter").map(\.original) == ["Banana + peanut butter"])
        #expect(try Self.lines("garlic powder + onion powder").count == 2)
    }

    @Test func aCardsFieldsStandApart() throws {
        let text = "Peach Cobbler          From the kitchen of: Dot Hale\nServes: 8       Oven: 375\n\n4 cups peaches\n1 cup sugar\n\nMix it all. Bake 45 minutes."
        for written in [text, RecipePostCaption.lines(fromRunOn: text, languages: Self.english)] {
            let draft = try Self.draft(written)
            #expect(draft.name == "Peach Cobbler" && draft.servings == 8 && draft.notes.contains("Dot Hale") && draft.notes.contains("Oven: 375"), "\(draft)")
        }
    }

    @Test func aNoteBehindTheMethodIsNoPart() throws {
        let text = "Pitcher\n\n2 cups tequila\n8 oz lime juice\n\nStir everything in a jug. Chill 2 hours.\n\nNote to self: 12 limes = 8 oz\nSmaller batch: 4 oz tequila and 2 oz lime juice"
        for written in [text, RecipePostCaption.lines(fromRunOn: text, languages: Self.english)] {
            #expect(RecipePartsReader.blocks(fromText: written, languages: Self.english) == nil)
            let draft = try Self.draft(written)
            #expect(Self.originals(draft) == ["2 cups tequila", "8 oz lime juice"], "\(Self.originals(draft))")
            #expect((draft.steps + [draft.notes]).joined(separator: "\n").contains("Note to self: 12 limes = 8 oz"))
        }
    }

    @Test func aFigureWithADigitLostStatesNoAmount() throws {
        let line = try #require(try Self.lines("/2 cup oil").first)
        #expect(line.quantity == nil && line.original == "/2 cup oil", "\(line)")
        #expect(try Self.lines(",5 l milk").first?.quantity == 0.5)
    }
}
