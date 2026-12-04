// RecipeImportRoundEightTests.swift
// FernletTests
//
// What an independent check of ordinary texts found the readers did worse (2026-12-04): a weight of each, the first of
// two choices, a score, a plan of meals, ratios and cut sizes, keycaps and circled numbers, macros and credits kept as
// notes, headings that number or name what they head. Every text is made up. The model is not run.

import AIContext
import Foundation
import Testing
import FernletDomainModel
@testable import AIProviders

@MainActor
struct RecipeImportRoundEightTests {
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

    /// The food words a line is read as.
    private static func food(_ written: String) throws -> String? { try lines(written).first?.food }

    // MARK: - Amounts

    @Test func aWeightThatSaysEachIsOfOne() throws {
        #expect(RecipeTwoAmounts.canonical("4 pork chops, 150g each", languages: Self.english) == "4 pork chops (150g each)")
        #expect(RecipeTwoAmounts.canonical("2 mangoes, about 200 g apiece", languages: Self.english) == "2 mangoes (about 200 g each)")
        #expect(RecipeTwoAmounts.canonical("3 leeks, 450g, sliced thin", languages: Self.english) == "3 leeks (450g), sliced thin")
    }

    @Test func numbersInWordsCountTheirHundreds() throws {
        #expect(try Self.lines("three hundred ml stock").first.map { ($0.quantity, $0.unit) }.map { "\($0.0 ?? 0) \($0.1 ?? "")" } == "300.0 ml")
        #expect(RecipeLineAmounts.wordsAsDigits("two hundred and fifty grams oats", languages: Self.english) == "250 grams oats")
    }

    @Test func aRatioAndACutSizeAreNoSecondFood() throws {
        #expect(try Self.lines("1 tsp mustard per 1/4 cup vinegar").count == 1)
        #expect(try Self.lines("1 lb pork shoulder, 1\" dice").count == 1)
        #expect(try Self.lines("2 carrots, 1/2 inch pieces").count == 1)
    }

    @Test func aKeycapBeforeAUnitOrARunOfThemIsTheAmount() throws {
        #expect(RecipeLineText.withoutBullet("2️⃣ cups rice") == "2 cups rice")
        #expect(RecipeLineText.withoutBullet("1️⃣2️⃣ clams") == "12 clams")
        #expect(RecipeLineText.withoutBullet("🔟 shrimp") == "10 shrimp")
        #expect(RecipeLineText.withoutBullet("1️⃣ Fry the onion.") == "1. Fry the onion.")
        #expect(RecipeLineText.withoutBullet("② Stir in the rice.") == "2. Stir in the rice.")
    }

    // MARK: - Choices

    @Test func theFirstOfTwoChoicesIsAFoodOrSharesWhatOnlySaysWhich() {
        for (name, first) in [("raisins or chocolate chips", "raisins"), ("silken or medium tofu", "silken tofu"), ("almond butter or peanut butter", "almond butter"),
                              ("tahini or sunflower butter", "tahini"), ("farro or brown rice", "farro"), ("miso or soy sauce", "miso"), ("lentils or white beans", "lentils"),
                              ("red or green grapes", "red grapes"), ("olive or vegetable oil", "olive oil"), ("milk or dark chocolate chips", "milk chocolate chips"),
                              ("red or white wine vinegar", "red wine vinegar"), ("white wine or chicken stock", "white wine"), ("light or dark brown sugar", "light sugar")] {
            #expect(RecipeLineFoods.firstChoice(name) == first, "\(name)")
        }
    }

    // MARK: - What is no recipe, and what is kept

    @Test func aScoreIsNoAmount() throws {
        #expect(PastedRecipeReader.readLineByLine("My new blender, honestly\n\nVerdict: 8/10. Loud but quick.\nPros: easy to clean\nCons: heavy", languages: Self.english) == nil)
        let soup = try Self.draft("Leek soup\n\nIngredients:\n2 leeks\n1 l stock\n\nMethod:\nSimmer the leeks in the stock.\n\nTaste: 9/10. So silky.")
        #expect(soup.ingredients.map(\.food) == ["leeks", "stock"], "\(soup.ingredients)")
    }

    @Test func macrosAndCreditsAreNotes() throws {
        let bowl = try Self.draft("Tofu bowl\nrecipe inspired by @a.made.up.cook\n\n200 g tofu\n1 cup rice\n\nFry the tofu.\n\nMACROS (per bowl)\nCalories: 480\nProtein: 30g")
        #expect(bowl.ingredients.map(\.food) == ["tofu", "rice"])
        #expect(bowl.notes.contains("inspired by @a.made.up.cook") && bowl.notes.contains("Calories: 480"), "\(bowl.notes)")
    }

    @Test func aFoodSaidWithAnExclamationIsAFood() throws {
        let pasta = try Self.draft("Pasta\n\n200 g penne\nparmesan!\n2 eggs\n\nCook the penne.")
        #expect(pasta.ingredients.map(\.food).contains("parmesan") && pasta.steps == ["Cook the penne."], "\(pasta)")
    }

    @Test func aListOfHerbsKeepsEveryOneAndPrepWordsLeaveTheFood() throws {
        #expect(try Self.lines("Lettuce, mint, shiso, Thai basil and coriander").count == 5)
        #expect(try Self.food("1 big onion chopped fine") == "big onion")
        #expect(try Self.food("2 green chillies slit") == "green chillies")
    }

    @Test func aFoodBehindItsTillIsItsOwn() throws {
        let hummus = try Self.draft("Hummus\n\nCook 1 cup dried chickpeas with 2 tsp of baking soda till they fall apart, 1 hr. Blend with 1/4 cup tahini and the juice of 1 lemon.")
        #expect(hummus.ingredients.contains { $0.food.contains("baking soda") }, "\(hummus.ingredients.map(\.original))")
    }

    // MARK: - Titles and headings

    @Test func daysWithAMethodOfTheirOwnAreDishesStill() throws {
        let text = "Weeknight dinners\n\nMonday: Pork Chops\n2 pork chops\n1 tbsp oil\nFry 4 minutes a side.\n\nTuesday: Bean Soup\n1 can beans\n2 cups stock\nSimmer 10 minutes."
        #expect(RecipeDishSplitter.split(text: text, languages: Self.english)?.dishes.count == 2)
    }

    @Test func aPlanOfMealsIsATitleAndItsDaysHeadParts() async throws {
        let text = "Weekday prep: 3 dinners for the week (2 portions each)\n\nTUESDAY – Pork & pepper stir fry\n300 g pork loin\n1 red pepper\n\nWEDNESDAY – Lentil soup\n1 cup lentils\n1 l stock\n\n"
            + "THURSDAY – Fish tacos\n2 cod fillets\n8 tortillas\n\nGame plan:\n1. Simmer the soup.\n2. Fry the pork.\n3. Bake the fish."
        let week = try await Self.reading(text)
        #expect(week.parts.map { $0.title ?? "" } == ["Pork & pepper stir fry", "Lentil soup", "Fish tacos"], "\(week.parts.map(\.title))")
        #expect(week.parts.allSatisfy { $0.steps.isEmpty } && week.dishSteps.count == 3, "\(week)")
        #expect(!week.parts.flatMap(\.lines).contains { $0.line.original.contains("dinners") })
    }

    @Test func aTitleThatStatesWhatItMakesIsTheName() throws {
        let loaf = try Self.draft("Rye loaf — 2 loaves\n\nRye flour 60% — 600g\nWater 80% — 800g\nSalt 2% — 20g\n\nMix and rest.")
        #expect(loaf.name == "Rye loaf — 2 loaves" && loaf.ingredients.count == 3, "\(loaf)")
        let party = try Self.caption("Garden Lemonade (fills a big jug) 1 cup lemon juice, 1 cup sugar, 6 cups water. Stir it all with ice.")
        #expect(party.name == "Garden Lemonade (fills a big jug)", "\(party.name)")
        let rice = try Self.caption("Coconut Rice 🥥 | Serves 4\n1 cup rice\n1 can coconut milk\nSimmer 20 minutes.")
        #expect(rice.servings == 4)
    }

    @Test func numberedLayersHeadTheirLists() async throws {
        let text = "Berry trifle\nServes 8\n\nLayer 1 – Sponge\n1 sponge cake\n4 tbsp sherry\n\nLayer 2 – Cream\n300 ml whipping cream\n2 tbsp sugar\n\nLine a bowl with the cake and pour over the sherry.\nWhip the cream and spoon it on top."
        let trifle = try await Self.reading(text)
        #expect(!RecipeLineText.has(PastedRecipeReader.numberedHeading, in: "a 2-inch piece of ginger"))
        #expect(trifle.parts.map { $0.title ?? "" } == ["Layer 1 – Sponge", "Layer 2 – Cream"] && trifle.dishSteps.first == "Line a bowl with the cake and pour over the sherry.", "\(trifle)")
    }

    @Test func aGarnishOfSeveralWordsAndJuiceToFinishAreFoods() async throws {
        let curry = try await Self.reading("Dal\n\n1 cup red lentils\n1 onion\n\nTo finish\njuice of half a lime\n2 tbsp ghee\n\nGarnish\nFresh mint leaves\n1 tbsp yogurt\n\nSimmer the lentils.")
        let foods = curry.parts.flatMap(\.lines).map(\.line.original)
        #expect(foods.contains("juice of half a lime") && foods.contains("Fresh mint leaves"), "\(curry.parts)")
    }

    @Test func aHeadingWithAnAsideIsAHeading() throws {
        #expect(RecipeSectionHeadings.reading(of: "Ingredients (the short list)")?.kind == .ingredients)
        #expect(RecipeSectionHeadings.reading(of: "Method (for two pans)")?.kind == .steps)
    }

    @Test func servingsBesideTheirWords() throws {
        #expect(try Self.draft("Mapo tofu\n2-3 people with rice\n\n400 g tofu\n100 g pork\n\nFry it all.").servings == 2)
        #expect(try Self.draft("Gazpacho\nYield: about 2 quarts (8 servings)\n\n1 kg tomatoes\n1 cucumber\n\nBlend it all.").servings == 8)
        #expect(try Self.draft("Bone broth (big pot, 8 servings)\n\n1 kg beef bones\n2 onions\n\nSimmer 6 hours.").servings == 8)
        #expect(try Self.draft("Leek soup\nPortions: 4\n\n2 leeks\n1 l stock\n\nSimmer the leeks.").servings == 4)
    }

    @Test func aTranslatedParagraphIsShownOnce() {
        #expect(TranslatedRecipeText.once(["Hervir todo 10 min. Licuar.", "Hervir todo 10 min. Licuar.", "Sal."]) == ["Hervir todo 10 min. Licuar.", "Sal."])
    }
}
