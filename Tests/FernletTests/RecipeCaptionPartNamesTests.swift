// RecipeCaptionPartNamesTests.swift
// FernletTests
//
// A shared TikTok caption whose parts are named without a colon (owner bug 2026-12-01: "stuck parsing
// the headers"). The post's phone page gives its caption on one line. Its two parts were named
// "~caramelized onions~" (tildes round the name) and "Mac 'n Cheese" (a bare line that repeats the
// dish's own name), and the reader knew only "Sauce:" and "For the sauce". So both names opened in
// the recipe editor as ingredients to pick a food for. The same import also turned an ingredient with
// a long aside in brackets into step 1, cut a numbered step in two at a fraction, read "1 and 1/2 cup"
// as 1 serving, and left the row of dots and the hashtags on the last step.
//
// The caption below is a made-up look-alike with the same shape, mark for mark (one line, a double
// space where some line breaks were, the same bullets, tildes, brackets, numbering, dots and tags).
// Its words and its dish are its own: never the creator's text. Nothing here touches a network, and
// the model is not run: AI is off in every read, as it was on the owner's phone.

import Foundation
import Testing
import AIContext
import AppServices
import FernletDomainModel
import FoodCatalog
@testable import AIProviders
@testable import Fernlet

@MainActor
struct RecipeCaptionPartNamesTests {
    // MARK: - Fixtures (made up)

    /// A quota store with nothing recorded, for a gate whose AI is off anyway.
    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    private static let english = InputLanguages([.english])

    /// The look-alike: one line, as TikTok's phone page gives a caption.
    static let caption = "Buttered Leek/ Smoky Leek Soup Mac ‘n Cheese 🎄❄️🧸❤️ Ingredients: ~buttered leeks~ "
        + "•4 large leeks, thinly sliced •2 tbsp butter  •glug of olive oil  •salt, pepper, dried thyme  "
        + "•splash of veg stock to loosen the pan  Mac ‘n Cheese  •16 oz macaroni (or any short pasta) "
        + "•2 tbsp butter  •2 tbsp flour  •1 and 1/2 cup milk  •1 cup heavy cream  "
        + "•8oz Corner Shop buttered leek cheddar cheese  •6 oz Gruyère or Gouda cheese  •2 oz mozzarella  "
        + "•salt, pepper (I never measure these, go VERY slowly because the cheese is already salty enough on its own)  "
        + "Instructions: 1. Soften the leeks in the butter and olive oil over medium heat. Add the seasonings and a "
        + "splash of stock when they catch. This will take about half an hour. Meanwhile, boil the pasta and set it aside.  "
        + "2. Lift the leeks out of the pot. In the same pot, cook butter and flour into a roux. Pour in the milk and "
        + "cream. Stir until smooth.  3. Add the grated cheese a little at a time (keep about 1/4 for the top), stirring "
        + "after each handful. Fold 3/4 of your leeks into the cheese sauce.  4. Stir the pasta into the sauce and tip it "
        + "into a baking dish.  5. Scatter over the rest of the cheese, and the leeks. Broil on Lo until the top is golden "
        + "(about 5 minutes , watch it closely) . . . . . . . . . . . #Recipe #EasyRecipe #comfortfood #macncheese "

    static let tiktokVideo = "https://www.tiktok.com/@made.up.cook/video/7700000000000000002"

    private static func offGate() -> FernletAIGate {
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(
            AIDeviceCapability(onDeviceFoundationModels: false)))
        return FernletAIGate(router: router, quotaStore: NoQuota(), intent: .off)
    }

    /// The caption with its lines put back, as the post reader hands it to the recipe readers.
    private static func lined() -> String {
        RecipePostCaption.lines(fromRunOn: caption, languages: english)
    }

    private static func reading() async throws -> RecipePartsReading {
        let blocks = try #require(RecipePartsReader.blocks(fromText: lined(), languages: english),
                                  "the caption names two parts")
        return await RecipePartsReader.read(blocks: blocks, aiEnabled: false, gate: offGate(), languages: english)
    }

    // MARK: - The caption's lines

    @Test func eachPartNameAndEachStepIsOneLineAndTheTagsAreGone() {
        let lines = Self.lined().components(separatedBy: "\n")
        for expected in ["Ingredients:", "~buttered leeks~", "4 large leeks, thinly sliced", "Mac ‘n Cheese",
                         "16 oz macaroni (or any short pasta)", "1 and 1/2 cup milk", "Instructions:"] {
            #expect(lines.contains(expected), "missing line: \(expected) in \(lines)")
        }
        #expect(lines.contains { $0.hasPrefix("salt, pepper (I never measure these") && $0.hasSuffix("on its own)") },
                "the aside in brackets stays with its ingredient")
        let steps = lines.filter { $0.range(of: #"^\d\.\s"#, options: .regularExpression) != nil }
        #expect(steps.count == 5, "five numbered steps, none cut in two: \(steps)")
        #expect(steps.contains { $0.hasPrefix("3. Add the grated cheese") && $0.hasSuffix("into the cheese sauce.") },
                "a fraction inside a numbered step is not a new ingredient")
        #expect(lines.last == "5. Scatter over the rest of the cheese, and the leeks. Broil on Lo until the top is golden "
                + "(about 5 minutes , watch it closely)", "the dots and the tags are not part of the last step")
        #expect(!Self.lined().contains("#"))
    }

    @Test func aTagInsideTheWordsAndASentenceEndAreKept() {
        func lines(_ text: String) -> [String] {
            RecipePostCaption.lines(fromRunOn: text, languages: Self.english).components(separatedBy: "\n")
        }
        #expect(lines("Toss it all together. Enjoy. #ramen #dinner") == ["Toss it all together. Enjoy."])
        #expect(lines("My #1 weeknight dinner, done in ten minutes") == ["My #1 weeknight dinner, done in ten minutes"],
                "only a run of tags at the very end is cut")
        #expect(lines("Garlic ramen\n200 g ramen\n\n#ramen #easydinner") == ["Garlic ramen", "200 g ramen"])
        #expect(lines("1. Mix 2 cups flour with 1 tsp salt. 2. Bake it.") == ["1. Mix 2 cups flour with 1 tsp salt.", "2. Bake it."],
                "a numbered step is never cut at its amounts")
    }

    // MARK: - The part names

    @Test func aNameInDecorationMarksIsAHeading() {
        #expect(RecipePartsReader.decoratedHeading("~buttered leeks~") == "buttered leeks")
        #expect(RecipePartsReader.decoratedHeading("**Cheese sauce**") == "Cheese sauce")
        #expect(RecipePartsReader.decoratedHeading("— For the crumb —") == "For the crumb")
        #expect(RecipePartsReader.decoratedHeading("~ Sauce ~:") == "Sauce")
        for line in ["- 2 cups flour", "- olive oil", "~2 cups flour~", "buttered leeks", "~~", "* salt, to taste *",
                     "~Whisk it all together until it is smooth and glossy and thick~", "1 - 2 tbsp oil -"] {
            #expect(RecipePartsReader.decoratedHeading(line) == nil, "\(line) is not a decorated heading")
        }
        func title(_ line: String) -> String? {
            RecipePartsReader.partHeadingTitle(line, kind: RecipeLineKind(line, languages: Self.english))
        }
        #expect(title("~buttered leeks~") == "Buttered leeks")
        #expect(title("**For the cheese sauce**") == "Cheese sauce")
        #expect(title("~Ingredients~") == nil && title("*Method*") == nil && title("~Notes~") == nil,
                "a decorated section heading names no part")
        #expect(RecipeLineKind("~Ingredients~", languages: Self.english) == .ingredientsHeading)
    }

    @Test func aBareLineThatRepeatsTheDishsNameIsAHeadingOnlyAmongTheIngredients() {
        let dish = "Buttered Leek/ Smoky Leek Soup Mac ‘n Cheese 🎄❄️🧸❤️"
        #expect(RecipePartsReader.echoesDishName("Mac ‘n Cheese", dishName: dish))
        #expect(RecipePartsReader.echoesDishName("buttered leeks", dishName: dish), "plurals folded")
        for line in ["Cheese", "salt, pepper, dried thyme", "glug of olive oil", "Smoky leek soup, to serve",
                     "Mac ‘n Cheese is the best.", "leek and potato"] {
            #expect(!RecipePartsReader.echoesDishName(line, dishName: dish), "\(line) is not the dish's own words")
        }
        #expect(!RecipePartsReader.echoesDishName("Mac ‘n Cheese", dishName: nil))

        // A line with no amount between two ingredients is an ingredient, whatever follows it.
        let plain = "Leek soup\nIngredients:\n2 leeks\nsea salt\n1 tbsp butter\nblack pepper\n1 l stock\nMethod:\nSimmer."
        #expect(RecipePartsReader.blocks(fromText: plain, languages: Self.english) == nil)
        // The dish's own words before any ingredient are a subtitle, not a part.
        let subtitle = "Garlic butter noodles\nGarlic butter\n200 g noodles\nNoodles garlic\n3 cloves garlic"
        #expect(RecipePartsReader.blocks(fromText: subtitle, languages: Self.english) == nil)
    }

    @Test func theCaptionSplitsIntoItsTwoNamedParts() throws {
        let blocks = try #require(RecipePartsReader.blocks(fromText: Self.lined(), languages: Self.english))
        #expect(blocks.map(\.heading) == [nil, "Buttered leeks", "Mac ‘n Cheese", nil])
        #expect(blocks.map(\.isDishText) == [true, false, false, true])
        #expect(blocks[1].lines.count == 5 && blocks[2].lines.count == 9, "\(blocks.map(\.lines))")
        #expect(blocks[3].lines.first == "Instructions:" && blocks[3].lines.count == 6)
    }

    // MARK: - The reading

    @Test func theTwoPartsHoldTheirIngredientsAndNoPartNameIsOne() async throws {
        let reading = try await Self.reading()
        #expect(reading.parts.map(\.title) == ["Buttered leeks", "Mac ‘n Cheese"])
        #expect(reading.dishName == "Buttered Leek/ Smoky Leek Soup Mac ‘n Cheese 🎄❄️🧸❤️")
        let leeks = reading.parts[0].lines.map(\.line)
        let mac = reading.parts[1].lines.map(\.line)
        // A line that names several seasonings is each of them (2026-12-03).
        #expect(leeks.map(\.original) == [
            "4 large leeks, thinly sliced", "2 tbsp butter", "glug of olive oil", "salt", "pepper", "dried thyme",
            "splash of veg stock to loosen the pan"
        ])
        #expect(mac.count == 10, "read \(mac.map(\.original))")
        let everyLine = (leeks + mac).map { $0.original.lowercased() }
        #expect(!everyLine.contains { $0.contains("~") || $0 == "mac ‘n cheese" || $0 == "buttered leeks" },
                "a part's name is never an ingredient")
        let milk = try #require(mac.first { $0.original == "1 and 1/2 cup milk" })
        #expect(milk.quantity == 1.5 && milk.unit == RecipeUnit.cup.rawValue && milk.food == "milk")
        let seasoning = try #require(mac.last)
        #expect(seasoning.original.hasPrefix("pepper (I never measure these") && seasoning.food == "pepper" && mac[8].food == "salt",
                "an ingredient with an aside in brackets is an ingredient, not a step")
        #expect(reading.links.isEmpty, "a shop cheese named after the leeks does not use the leeks part")
    }

    @Test func theStepsAreTheDishsFiveAndThePlanIsOneRecipe() async throws {
        let reading = try await Self.reading()
        #expect(reading.parts.allSatisfy { $0.steps.isEmpty })
        #expect(reading.dishSteps.count == 5, "read \(reading.dishSteps)")
        #expect(reading.dishSteps.first?.hasPrefix("Soften the leeks") == true)
        #expect(reading.dishSteps[2].hasSuffix("Fold 3/4 of your leeks into the cheese sauce."))
        #expect(reading.dishSteps.last?.hasSuffix("(about 5 minutes , watch it closely)") == true)
        let plan = reading.plan()
        #expect(plan.recipes.count == 1 && plan.subRecipes.isEmpty, "both parts are the dish")
        #expect(plan.dish?.draft.ingredients.count == 17 && plan.dish?.draft.steps.count == 5)
    }

    // MARK: - One recipe, read line by line

    @Test func theLineReaderSkipsADecoratedNameAndKeepsTheBracketedIngredient() throws {
        // One named part only, so the text is one recipe: the name is still not an ingredient.
        let text = "Leek gratin\nIngredients:\n~buttered leeks~\n4 leeks\n2 tbsp butter\n"
            + "salt, pepper (I never measure these, go slowly because the cheese is already salty enough)\n"
            + "Instructions:\n1. Soften the leeks.\n2. Bake until golden."
        #expect(RecipePartsReader.blocks(fromText: text, languages: Self.english) == nil)
        let draft = try #require(PastedRecipeReader.readLineByLine(text, languages: Self.english))
        #expect(draft.name == "Leek gratin")
        #expect(draft.ingredients.map(\.food) == ["leeks", "butter", "salt", "pepper"], "read \(draft.ingredients.map(\.original))")
        #expect(draft.steps == ["Soften the leeks.", "Bake until golden."])
        let named = try #require(PastedRecipeReader.readLineByLine("~ Leek gratin ~\n4 leeks\nBake.", languages: Self.english))
        #expect(named.name == "Leek gratin", "a decorated first line is still the recipe's name")
    }

    @Test func anAmountWithAndBeforeItsFractionIsOneAmount() throws {
        func parsed(_ line: String) throws -> ParsedIngredientLine {
            try #require(RecipeWebImporter.parseIngredientLine(line, languages: Self.english))
        }
        let milk = try parsed("1 and 1/2 cup milk")
        #expect(milk.quantity == 1.5 && milk.unit == RecipeUnit.cup.rawValue && milk.name == "milk")
        let flour = try parsed("2 & ½ cups flour")
        #expect(flour.quantity == 2.5 && flour.name == "flour")
        let plain = try parsed("1 1/2 cups milk")
        #expect(plain.quantity == 1.5)
        let onion = try parsed("1 onion and 1/2 a leek")
        #expect(onion.quantity == 1, "\"and\" after the food joins nothing")
    }

    // MARK: - End to end: the shared link

    @Test func theSharedPostOpensAsPartsNotAsOneRecipeWithItsHeadingsAsIngredients() async throws {
        let root: [String: Any] = ["__DEFAULT_SCOPE__": ["webapp.reflow.video.detail": [
            "statusCode": 0, "itemInfo": ["itemStruct": ["desc": Self.caption, "video": [String: Any]()]]
        ]]]
        let json = try #require(String(data: try JSONSerialization.data(withJSONObject: root), encoding: .utf8))
        let page = "<html><head><script id=\"__UNIVERSAL_DATA_FOR_REHYDRATION__\" type=\"application/json\">\(json)</script></head></html>"
        let transport = CannedRecipePostTransport([Self.tiktokVideo: CannedRecipePostTransport.page(page, at: Self.tiktokVideo)])
        let defaults = try #require(UserDefaults(suiteName: "RecipeCaptionPartNamesTests.\(UUID().uuidString)"))
        let reader = SharedRecipeReader(
            catalog: FoodCatalog(source: InMemoryBundledFoodSource([])), aiEnabled: false, gate: Self.offGate(),
            fetchPage: { _ in throw RecipeWebImportError.fetchFailed },
            recognizeLines: { _ in [] },
            postReader: RecipePostReader(transport: transport, defaults: defaults, now: { Date(timeIntervalSince1970: 1_800_000_000) }))
        let shared = await reader.read(
            SharedRecipeInboxRecord(urlString: Self.tiktokVideo + "?_r=1&_t=ZT-made-up", text: nil), photos: [])
        guard case .parts(let seed) = shared else {
            Issue.record("the post reads as a recipe in two named parts, got \(shared)")
            return
        }
        #expect(transport.addresses == [Self.tiktokVideo])
        #expect(seed.reading.parts.map(\.title) == ["Buttered leeks", "Mac ‘n Cheese"])
        #expect(seed.reading.parts.map(\.lines.count) == [7, 10] && seed.reading.dishSteps.count == 5)
        #expect(seed.source?.url?.absoluteString == Self.tiktokVideo)
    }
}
