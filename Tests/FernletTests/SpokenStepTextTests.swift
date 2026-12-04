// SpokenStepTextTests.swift
// FernletTests
//
// Cleaner steps and names from a shared video (owner picks 2026-12-02, page JJMiBJCRJcq9zReQnQoGGo):
// which spoken sentences are steps, the talk taken off their fronts, the check on a step the
// on-device model wrote, the dish's name from a caption's tags, and the check that drops steps the
// model made up for a caption that has none.
//
// Every sentence and caption here is MADE UP in the manner of a cooking video. No creator's words
// are in this file: the real posts the rules were worked out on stay outside the repository.

import Foundation
import Testing
import AIContext
import FernletDomainModel
@testable import AIProviders
@testable import Fernlet

@MainActor
struct SpokenStepTextTests {
    // MARK: - Fixtures (made up)

    /// The method's stretch of a made-up video about tomato soup, chat and all.
    static let said = [
        "Now, over at the stove, we're gonna go ahead and start melting our butter.",
        "Trust me, this smells unreal.",
        "Once the butter is foamy, we're gonna add in two tablespoons of flour.",
        "And honestly my grandmother would be so proud right now.",
        "So let that simmer for about twenty minutes on low.",
        "And to make it extra rich, a nice splash of cream.",
        "It is just for the colour.",
        "Garnish it up with, you guessed it, even more basil."
    ]

    // MARK: - Which sentences are steps

    @Test func aSentenceWithAnActionAnAmountATimeOrAHeatIsAStep() {
        #expect(SpokenStepText.isStep("We're gonna start melting our butter."))
        #expect(SpokenStepText.isStep("And to finish, a nice splash of cream."), "an amount with no verb")
        #expect(SpokenStepText.isStep("Starting with just two slices of the yellow one."))
        #expect(SpokenStepText.isStep("About ten minutes should do it."))
        #expect(SpokenStepText.isStep("Keep it on medium the whole time."))
        #expect(SpokenStepText.isStep("By now the noodles are done and ready to go into the sauce."), "something goes in")
        #expect(SpokenStepText.isStep("Añadimos la cebolla."), "a Spanish cooking verb")
    }

    @Test func chatIsNotAStep() {
        #expect(!SpokenStepText.isStep("Trust me, this smells unreal."))
        #expect(!SpokenStepText.isStep("It is just for the colour."))
        #expect(!SpokenStepText.isStep("And you cannot tell me that is not beautiful."))
        #expect(!SpokenStepText.isStep("And our sauce is done."))
        #expect(!SpokenStepText.isStep("It can be hard to find because there is only one per animal."), "a number word alone states no amount")
    }

    // MARK: - The talk taken off the front

    @Test func theTalkComesOffTheFrontAndTheRestIsAsSpoken() {
        #expect(SpokenStepText.trimmed(Self.said[0]) == "Over at the stove, start melting our butter.")
        #expect(SpokenStepText.trimmed(Self.said[2]) == "Once the butter is foamy, add in two tablespoons of flour.")
        #expect(SpokenStepText.trimmed(Self.said[4]) == "Let that simmer for about twenty minutes on low.")
        #expect(SpokenStepText.trimmed("First we are going to boil the noodles for four minutes.") == "Boil the noodles for four minutes.")
        #expect(SpokenStepText.trimmed("Let the flour cook, and it's time to start adding the milk.") == "Let the flour cook, and start adding the milk.")
        #expect(SpokenStepText.trimmed("Then you wanna flip it.") == "Flip it.")
        #expect(SpokenStepText.trimmed("Stir it well.") == "Stir it well.", "nothing to take off")
        #expect(SpokenStepText.trimmed("Okay.") == "Okay.", "a sentence is never trimmed to nothing")
    }

    @Test func theKeptSentencesAreTheStepsInOrderWithWhatWasSaidBefore() {
        let kept = SpokenStepText.kept(in: Self.said)
        #expect(kept.map(\.index) == [0, 2, 4, 5, 7], "the three lines of chat are dropped")
        #expect(kept[1].context == Self.said[0] + " " + Self.said[1])
        #expect(kept[0].context.isEmpty)
        #expect(kept[3].trimmed == "To make it extra rich, a nice splash of cream.")
    }

    @Test func speechTheRuleKnowsTooFewWordsOfIsKeptWhole() {
        let unknown = ["Ensuite on fait revenir les oignons.", "Puis on ajoute la creme.", "Et voila."]
        #expect(SpokenStepText.kept(in: unknown).count == 3, "never one step because the word lists are short")
    }

    // MARK: - The check on a step the model wrote

    @Test func aStepInTheSentencesOwnWordsPasses() {
        #expect(SpokenStepText.refusal(of: "Start melting our butter on the stove.", for: Self.said[0], context: "") == nil)
        #expect(SpokenStepText.refusal(
            of: "Once the butter is foamy, add in two tablespoons of flour", for: Self.said[2], context: Self.said[0]) == nil)
        #expect(SpokenStepText.refusal(of: "Simmer for about twenty minutes on low.", for: Self.said[4], context: "") == nil)
        #expect(SpokenStepText.refusal(of: "Add a splash of cream.", for: Self.said[5], context: "") == nil,
                "a sentence with no action of its own may open on Add")
        #expect(SpokenStepText.refusal(of: "Garnish with basil.", for: Self.said[7], context: "") == nil)
    }

    @Test func aFoodNamedJustBeforeMayBeUsedButNeverANumberFromThere() {
        let before = "We're gonna prep three potatoes."
        let sentence = "Drop those into salted water to get them boiling."
        #expect(SpokenStepText.refusal(of: "Drop potatoes into salted water to boil.", for: sentence, context: before) == nil)
        #expect(SpokenStepText.refusal(of: "Drop three potatoes into salted water", for: sentence, context: before) == .numberNotSpoken("three"))
    }

    @Test func aStepThatAddsChangesOrLosesSomethingIsRefused() {
        #expect(SpokenStepText.refusal(of: "", for: Self.said[0], context: "") == .emptyOrLong)
        #expect(SpokenStepText.refusal(of: "Stir it well and then stir it well again.", for: "Stir it well.", context: "") == .longerThanSpoken)
        #expect(SpokenStepText.refusal(of: "Melt butter in a saucepan.", for: Self.said[0], context: "") == .wordNotSpoken("saucepan"))
        #expect(SpokenStepText.refusal(of: "Whisk the butter on the stove.", for: Self.said[0], context: "") == .actionNotSpoken("whisk"))
        #expect(SpokenStepText.refusal(of: "Add in flour once the butter is foamy.", for: Self.said[2], context: "") == .lostFact("tablespoons"))
        #expect(SpokenStepText.refusal(of: "Add in two tablespoons of flour.", for: Self.said[2], context: "") == .lostCue("once"))
        #expect(SpokenStepText.refusal(of: "Simmer for about 20 minutes on low.", for: Self.said[4], context: "") == .numberNotSpoken("20"))
        #expect(SpokenStepText.refusal(of: "Let that sit for about twenty minutes on low.", for: Self.said[4], context: "") == .wordNotSpoken("sit"))
        #expect(SpokenStepText.refusal(of: "Add a splash of cream.", for: "Stir in a splash of cream.", context: "") == .actionNotSpoken("add"),
                "Add stands in only when the sentence names no action")
        let two = "Pour it into a dish, then top it with cheese."
        #expect(SpokenStepText.refusal(of: "Pour it into a dish.", for: two, context: "") == .lostAction("top"))
    }

    @Test func aWrittenStepIsShownWithACapitalAndAFullStop() {
        #expect(SpokenStepText.written("\"garnish with basil\"") == "Garnish with basil.")
        #expect(SpokenStepText.written("Stir well!") == "Stir well!")
    }

    // MARK: - The writer

    @Test func withNoHelperEveryStepIsTheTrimmedSentence() async {
        let written = await SpokenStepWriter.steps(for: SpokenStepText.kept(in: Self.said), rewrite: nil)
        #expect(written.writtenByHelper == 0)
        #expect(written.steps == [
            "Over at the stove, start melting our butter.",
            "Once the butter is foamy, add in two tablespoons of flour.",
            "Let that simmer for about twenty minutes on low.",
            "To make it extra rich, a nice splash of cream.",
            "Garnish it up with, you guessed it, even more basil."
        ])
    }

    @Test func theHelpersStepIsUsedOnlyWhenItPassesTheCheck() async {
        let answers = [
            0: "Start melting our butter on the stove",       // passes
            2: "Add two tablespoons of flour and whisk well",  // "whisk" was never said
            5: "Add a splash of cream.",                       // passes
            7: "Garnish with basil."                           // passes
        ]                                                      // 4: the helper has nothing (an error, the time limit)
        let written = await SpokenStepWriter.steps(for: SpokenStepText.kept(in: Self.said)) { answers[$0.index] }
        #expect(written.writtenByHelper == 3)
        #expect(written.steps == [
            "Start melting our butter on the stove.",
            "Once the butter is foamy, add in two tablespoons of flour.",
            "Let that simmer for about twenty minutes on low.",
            "Add a splash of cream.",
            "Garnish with basil."
        ], "five steps in the order spoken, whoever wrote each")
    }

    @Test func withTheHelperOffTheWriterNeverAsksTheGate() async {
        let quota = CountingQuota()
        let gate = FernletAIGate(
            router: FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(AIDeviceCapability(onDeviceFoundationModels: false))), quotaStore: quota, intent: .off)
        let written = await SpokenStepWriter.steps(from: Self.said, aiEnabled: false, gate: gate)
        #expect(written.writtenByHelper == 0 && written.steps.count == 5)
        #expect(quota.calls == 0)
    }

    private final class CountingQuota: AICallQuotaStore, @unchecked Sendable {
        var calls = 0
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota {
            calls += 1
            return AICallQuota()
        }
        func reset() {}
    }

    // MARK: - The dish's name

    @Test func theCreatorsTagNamesTheDish() {
        let caption = "Do you all think this counts as breakfast or not?  Ingredients:  2 eggs  1 potato  #eggs #hashandeggs #breakfast #easyrecipe"
        let speech = "Do you ever want breakfast at night?\nWe start with a potato.\nCrack two eggs on top.\nAnd just like that we get to enjoy our hash and eggs."
        #expect(SpokenStepText.dishName(caption: caption, spokenWords: speech) == "Hash and Eggs")
        #expect(SpokenStepText.dishName(caption: "All my friends love Smoky Bean Dip  Ingredients: 1 can beans #beans #smokybeandip", spokenWords: "")
                == "Smoky Bean Dip")
    }

    @Test func aTagThatOnlyDescribesThePostIsNotAName() {
        let caption = "This easy recipe is the only meal prep you need this week #easyrecipe #mealprep #onepot"
        #expect(SpokenStepText.dishName(caption: caption, spokenWords: "It all happens in one pot.\nThat is your meal prep done.") == nil)
    }

    @Test func aShortFirstLineIsTheNameAndASentenceIsNot() {
        #expect(SpokenStepText.dishName(caption: "Garlic Ramen\n\nIngredients:\n200 g ramen #ramen #dinner", spokenWords: "") == "Garlic Ramen")
        #expect(SpokenStepText.dishName(caption: "Creamy tomato soup 😋 #soup", spokenWords: "") == "Creamy tomato soup")
        #expect(SpokenStepText.dishName(caption: "Please don't hate me for this…  Ingredients: 1 cup milk", spokenWords: "") == nil)
        #expect(SpokenStepText.dishName(caption: "The creamiest ramen you will ever make, recipe in the comments! #ramen", spokenWords: "") == nil)
    }

    @Test func aCapitalisedDishInALongFirstLineIsTheName() {
        let caption = "This Creamy Lemon Chicken Pasta was soooo good and it will please even the pickiest eaters! #chicken #pasta"
        #expect(SpokenStepText.dishName(caption: caption, spokenWords: "") == "Creamy Lemon Chicken Pasta")
        #expect(SpokenStepText.dishName(caption: "Mac and Cheese is a must on a cold night, here is how I make mine  Ingredients: 1 cup milk  2 cups cheese", spokenWords: "")
                == "Mac and Cheese")
        #expect(SpokenStepText.dishName(caption: "EASY top five way to cook rice for a crowd on a weeknight", spokenWords: "") == nil, "shouting is not a name")
    }

    // The order of the name's sources (owner pick 2026-12-02, after captions that open with a title).

    @Test func aTitleTheCaptionOpensWithBeatsAShorterTag() {
        let runOn = "One Pot Smoky Bean and Corn Chili Looking for a cosy dinner that is packed with beans and corn?  Ingredients: 1 can beans #beansandcorn #chili"
        #expect(SpokenStepText.dishName(caption: runOn, spokenWords: "") == "One Pot Smoky Bean and Corn Chili",
                "not the tag's \"Beans and Corn\", and the title stops before the next sentence")
        #expect(SpokenStepText.dishName(caption: "✨ One-Pan Lemon & Herb Chicken by a friend of mine ✨ #chicken", spokenWords: "")
                == "One-Pan Lemon & Herb Chicken", "the marks before it are passed over; the hyphen and the & stay")
        #expect(SpokenStepText.dishName(caption: "Garlic Butter Prawns, the easiest dinner you will make #prawns", spokenWords: "") == "Garlic Butter Prawns")
        #expect(SpokenStepText.dishName(caption: "Happy Friday everyone, today we cook  Ingredients: 1 cup rice", spokenWords: "") == nil, "a greeting is not a title")
    }

    @Test func aTitleInCapitalsIsATitleAndNamesAreNot() {
        let shouted = "PAPPARDELLE FUNGHI E CREMA DI NOCI 😍 Ti ricordi le pappardelle della nonna? Queste sono ancora più buone  Ingredienti: 300 g pappardelle"
        #expect(SpokenStepText.dishName(caption: shouted, spokenWords: "") == "Pappardelle Funghi e Crema di Noci")
        #expect(SpokenStepText.dishName(caption: "You NEED to try this one  Ingredients: 1 cup rice", spokenWords: "") == nil, "shouting inside a sentence")
        let people = "Anna and Marco's quick one 🥗 A simple chopped salad: 1 red onion  1 pepper"
        #expect(SpokenStepText.dishName(caption: people, spokenWords: "") == nil, "two names nobody writes again are not a dish")
        #expect(SpokenStepText.dishName(caption: "Zutaten für den Teig:  - 90 g Mehl  - 2 Eier", spokenWords: "") == nil, "a heading is not a title")
        #expect(SpokenStepText.dishName(caption: "Perché? Perché ho fatto questo piatto  Ingredienti: 1 uovo", spokenWords: "") == nil,
                "a title does not run across a sentence end")
    }

    @Test func aCapitalisedRunInsideTheCaptionIsNeverTheName() {
        // Made up: a sponsored caption whose dish is in lower case and whose only capitalised run is the product.
        let sponsored = "You NEED to try my one pan creamy bean bake, I used the new Sunny Farm Roasted Tomato Sauce and it is so good  Ingredients: 1 can beans"
        #expect(SpokenStepText.dishName(caption: sponsored, spokenWords: "") == nil, "with no helper the review asks for a name")
        #expect(SpokenStepText.dishName(caption: sponsored, spokenWords: "", helperName: "One Pan Creamy Bean Bake") == "One Pan Creamy Bean Bake",
                "the helper's name, every word of it in the caption")
        #expect(SpokenStepText.dishName(caption: sponsored, spokenWords: "", helperName: "Tuscan Bean Bake") == nil, "a word nobody wrote")
    }

    @Test func aTagIsTrustedBeforeTheHelpersName() {
        // On a caption with no title the model names the dish from its ingredients; the creator's tag knows better.
        let caption = "If you do not like this one we cannot be friends  Ingredients: 1 loaf bread  2 heads garlic  1 cup cheese #garlicbread #bread"
        let speech = "Today we are making the best garlic bread of your life.\nRoast the garlic.\nSpread it on the bread."
        #expect(SpokenStepText.dishName(caption: caption, spokenWords: speech, helperName: "Bread and Garlic Cheese") == "Garlic Bread")
    }

    @Test func aNameTheModelGaveIsKeptOnlyWhenItsWordsAreInTheSource() {
        #expect(SpokenStepText.isNamed("Hash and Eggs", in: "our hash and eggs"))
        #expect(!SpokenStepText.isNamed("Classic Hash and Eggs", in: "our hash and eggs"))
        #expect(!SpokenStepText.isNamed("", in: "our hash and eggs"))
    }

    // MARK: - Steps the model made up

    static let ingredientsOnly = "Tomato soup for a cold night\nIngredients:\n2 tbsp butter\n2 tbsp flour\n3 cups milk\n1 can tomatoes"

    @Test func stepsTheModelMadeUpForACaptionWithNoneAreDropped() {
        let invented = [
            "Melt the butter in a large saucepan over medium heat.",
            "Whisk in the flour and cook for 1-2 minutes.",
            "Gradually pour in the milk and simmer for 5-7 minutes."
        ]
        #expect(!SpokenStepText.areRead(invented, from: Self.ingredientsOnly))
        let draft = PastedRecipeDraft(
            name: "Tomato Soup", servings: 4, ingredients: [PastedIngredientLine(original: "2 tbsp butter", quantity: 2, unit: "tbsp", food: "butter")],
            steps: invented, reader: .model)
        #expect(PastedRecipeReader.keepingReadSteps(draft, from: Self.ingredientsOnly, languages: .current).steps.isEmpty,
                "no steps, so a post's reading goes on to the spoken words")
    }

    @Test func stepsTheModelReadFromTheTextAreKept() {
        let text = Self.ingredientsOnly + "\nMethod:\n1. Melt the butter, then whisk in the flour.\n2. Pour in the milk and simmer for 20 minutes."
        let read = ["Melt the butter, then whisk in the flour.", "Pour in the milk and simmer for 20 minutes."]
        #expect(SpokenStepText.areRead(read, from: text))
        let draft = PastedRecipeDraft(name: "Tomato Soup", servings: 1, ingredients: [], steps: read, reader: .model)
        #expect(PastedRecipeReader.keepingReadSteps(draft, from: text, languages: .current).steps == read)
        let partly = read + ["Bake at 400 degrees for 15 minutes."]
        let mixed = PastedRecipeDraft(name: "Tomato Soup", servings: 1, ingredients: [], steps: partly, reader: .model)
        #expect(PastedRecipeReader.keepingReadSteps(mixed, from: text, languages: .current).steps == read,
                "one made-up step sends the steps back to the line-by-line reader's")
    }

    /// The model changes a figure's marks and leaves a step or a note out; the text's own come back (2026-12-03).
    @Test func stepsTheModelReadKeepTheTextsOwnWords() {
        let text = Self.ingredientsOnly + "\nMethod:\n1. Melt the butter, then whisk in the flour.\n2. Pour in the milk and simmer for 20-25 minutes.\n3. Serve hot."
        let model = ["Melt the butter, then whisk in the flour.", "Pour in the milk and simmer for 20--25 minutes."]
        let draft = PastedRecipeDraft(name: "Tomato Soup", servings: 1, ingredients: [], steps: model, reader: .model)
        let kept = PastedRecipeReader.keepingReadSteps(draft, from: text, languages: .current)
        #expect(kept.steps == ["Melt the butter, then whisk in the flour.", "Pour in the milk and simmer for 20-25 minutes.", "Serve hot."])
        var noted = draft
        noted.notes = "Freezes well."
        #expect(PastedRecipeReader.keepingReadSteps(noted, from: text, languages: .current).notes == "Freezes well.")
    }

    // MARK: - Why the helper did not read, and the review's sentences

    @Test func theGatesReasonBecomesTheReadersReason() {
        #expect(PastedRecipeReader.miss(for: .aiOff, availability: .available) == .off)
        #expect(PastedRecipeReader.miss(for: .resting, availability: .available) == .resting)
        #expect(PastedRecipeReader.miss(for: .deviceIncapable, availability: .modelNotReady) == .notAvailable(.modelNotReady))
        #expect(PastedRecipeReader.miss(for: .allRungsExhausted, availability: .available) == .couldNotRead)
    }

    @Test func aTextReadWithTheHelperOffSaysSo() async {
        let quota = CountingQuota()
        let gate = FernletAIGate(
            router: FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(AIDeviceCapability(onDeviceFoundationModels: false))), quotaStore: quota, intent: .off)
        let draft = await PastedRecipeReader.read(Self.ingredientsOnly, aiEnabled: false, gate: gate)
        #expect(draft?.reader == .lineByLine && draft?.helperMiss == .off)
    }

    private static func seed(miss: PastedRecipeDraft.HelperMiss?, shortened: Bool = false) -> PastedRecipeSeed {
        PastedRecipeSeed(
            draft: PastedRecipeDraft(
                name: "Soup", servings: 1, ingredients: [], steps: [], reader: .lineByLine, wasShortened: shortened, helperMiss: miss),
            rows: [])
    }

    @Test func theNoteNamesTheReasonTheHelperDidNotRead() throws {
        let off = try #require(PastedReadNote(seed: Self.seed(miss: .off)))
        #expect(off.sentences == ["The quiet helper is off.", "So I read this line by line. Check the name, ingredients and steps."])
        let resting = try #require(PastedReadNote(seed: Self.seed(miss: .resting, shortened: true)))
        #expect(resting.sentences.first == "The quiet helper is resting until tomorrow.")
        #expect(resting.sentences.last?.contains("only its first part") == true)
        let reasons: [PastedRecipeDraft.HelperMiss] = [
            .off, .resting, .couldNotRead, .notAvailable(.appleIntelligenceNotEnabled), .notAvailable(.modelNotReady),
            .notAvailable(.deviceNotEligible), .notAvailable(.languageNotSupported), .notAvailable(.unavailable)
        ]
        #expect(Set(reasons.compactMap(PastedReadNote.missSentence)).count == reasons.count, "one sentence per reason")
        let unknown = try #require(PastedReadNote(seed: Self.seed(miss: nil)))
        #expect(unknown.sentences == ["The quiet helper is off or resting, so I read this line by line. Check the name, ingredients and steps."],
                "a reading that gives no reason keeps the older sentence")
    }

    @Test func theNoteSaysWhoWroteTheSpokenStepsAndKeepsWhatWasSaid() throws {
        var took = Self.seed(miss: nil)
        took.setSpokenSteps(SpokenSteps(steps: ["Stir it."], writtenByHelper: 0), said: ["So you wanna stir it."])
        let tookNote = try #require(PastedReadNote(seed: took))
        #expect(tookNote.sentences.contains { $0.contains("so I took them from the words spoken in the video and left out the chat") })
        #expect(tookNote.spokenWords == ["So you wanna stir it."])
        var wrote = Self.seed(miss: nil)
        wrote.setSpokenSteps(SpokenSteps(steps: ["Stir it."], writtenByHelper: 1), said: ["So you wanna stir it."])
        #expect(try #require(PastedReadNote(seed: wrote)).sentences.contains { $0.contains("so I wrote them from the words spoken") })
        #expect(wrote.steps.map(\.text) == ["Stir it."])
    }

    // MARK: - The reading named after its dish

    @Test func aReadingIsNamedAfterItsDishOrAsksForAName() {
        func named(_ name: String, reader: PastedRecipeDraft.Reader, caption: String) -> String? {
            let seed = PastedRecipeSeed(
                draft: PastedRecipeDraft(name: name, servings: 1, ingredients: [], steps: [], reader: reader), rows: [])
            guard case .recipe(let result) = SharedRecipeReading.recipe(seed).namedAsDish(caption: caption, spokenWords: "") else { return nil }
            return result.name
        }
        let tagged = "All my friends love Smoky Bean Dip, and I make it every single week  Ingredients: 1 can beans #smokybeandip"
        #expect(named("All my friends love Smoky Bean Dip, and I make it every single week", reader: .lineByLine, caption: tagged) == "Smoky Bean Dip")
        let untitled = "you are not ready for how good this one is going to be  Ingredients: 1 can beans"
        #expect(named("you are not ready for how good this one is going to be", reader: .lineByLine, caption: untitled) == "",
                "a sentence about the dish is not its name: the review asks for one")
        #expect(named("bean dip", reader: .model, caption: untitled + " for the bean dip") == "bean dip", "the model's name, every word in the caption")
        #expect(named("Classic Bean Dip", reader: .model, caption: untitled) == "", "the model's name with a word nobody wrote")
    }

    /// A title on a line under the caption's first words is the dish's name, not the hook it opens on
    /// (2026-12-03); what the caption opens with still goes through the order the owner picked.
    @Test func aTitleUnderAHookIsTheDishsName() {
        let lines = ["1 cup cooked rice", "2 eggs", "1 tbsp soy sauce"]
        #expect(RecipeNameLine.dishTitle("Ten Minute Egg Fried Rice 🍳", saidIn: lines) == "Ten Minute Egg Fried Rice")
        #expect(RecipeNameLine.dishTitle("EGG FRIED RICE", saidIn: lines) == "Egg Fried Rice")
        #expect(RecipeNameLine.dishTitle("Late night snacks, part 3. Egg Fried Rice for Two.", saidIn: lines) == "Egg Fried Rice for Two")
        #expect(RecipeNameLine.dishTitle("Who else is hungry at midnight?", saidIn: lines) == nil, "a question")
        #expect(RecipeNameLine.dishTitle("Stop scrolling", saidIn: lines) == nil, "no word of the recipe")
        let caption = "STOP or SCROLL\nTen Minute Egg Fried Rice\nIngredients:\n1 cup cooked rice\n2 eggs"
        #expect(SpokenStepText.opens(caption, with: "STOP or SCROLL") && !SpokenStepText.opens(caption, with: "Ten Minute Egg Fried Rice"))
        var seed = PastedRecipeSeed(
            draft: PastedRecipeDraft(
                name: "Ten Minute Egg Fried Rice", servings: 1,
                ingredients: [PastedIngredientLine(original: "2 eggs", quantity: 2, unit: "serving", food: "eggs")],
                steps: ["Fry the rice."], reader: .lineByLine), rows: [])
        seed.ingredients = [ManualRecipeIngredientInput(name: "Eggs")]
        #expect(SpokenStepText.postName(read: "Ten Minute Egg Fried Rice", isHelper: false, lines: lines, steps: [], caption: caption, spokenWords: "") == "Ten Minute Egg Fried Rice")
        guard case .recipe(let result) = SharedRecipeReading.recipe(seed).namedAsDish(caption: caption, spokenWords: "") else {
            Issue.record("a recipe's reading stays one")
            return
        }
        #expect(result.name == "Ten Minute Egg Fried Rice")
    }
}
