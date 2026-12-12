// RecipeDishesReviewTests.swift
// FernletTests
//
// Several recipes in one share (owner picks 2026-12-02): the decisions of the list of recipes
// (``RecipeDishesReviewModel``). Whether the list opens at once or one question comes first, what
// each row shows, what a tick changes, which recipe Continue checks next and in what order, what a
// check's end means (saved: on to the next, and over after the last; cancelled or stopped partway:
// back to the list, with what was saved untouched), what stopping partway locks (the recipe is never
// checked again and no longer counts among the ticked), when "These are parts of one dish" is
// offered, the note for recipes left out, the photo each recipe's check opens with, and whether its
// parts screen may still say "Nothing is saved yet."
//
// The slides are the look-alikes of `RecipeDishesFixture` (a miso aubergine, a coconut dal), never a
// creator's own text, read through the app's reader with made-up lines; AI is off.

import Foundation
import Testing
import AIContext
import FernletDomainModel
@testable import AIProviders
@testable import Fernlet

@MainActor
struct RecipeDishesReviewTests {
    private typealias Fixture = RecipeDishesFixture

    /// Two recipes, each after its plate, then a picture no recipe claims.
    private static let platedSlides = [
        Fixture.auberginePlate, Fixture.aubergine, Fixture.dalPlate, Fixture.dal, Fixture.portrait
    ]
    /// Three recipes and no other picture.
    private static let threeSlides = [Fixture.aubergine, Fixture.dal, Fixture.recipe("Saffron pilaf")]

    private static func model(
        _ store: FernletStore, slides: [[RecognizedTextLine]], source: SharedRecipeSource? = nil
    ) async throws -> RecipeDishesReviewModel {
        RecipeDishesReviewModel(seed: try await Fixture.seed(store, slides: slides, source: source))
    }

    /// Saves the recipe being checked the way its editor does, from the seed the list's own editor
    /// opens with, and tells the model.
    @discardableResult
    private static func saveDueCheck(
        _ model: inout RecipeDishesReviewModel, store: FernletStore
    ) throws -> RecipeDefinition {
        let check = try #require(model.check)
        let seed = try #require(store.flatRecipeSeed(for: check.parts))
        let recipe = store.addRecipe(
            name: seed.name, servings: seed.servings, notes: seed.notes, ingredients: seed.ingredients,
            steps: seed.steps)
        model.recordSaved()
        return recipe
    }

    // MARK: - The question and the list

    @Test func aSureSeedOpensOnTheListWithEveryRecipeTicked() async throws {
        let store = Fixture.store()
        let model = try await Self.model(store, slides: Self.platedSlides)
        #expect(model.stage == .list && model.canContinue && model.offersOneDish)
        #expect(model.savedCount == 0 && model.leftOutCount == 0 && model.nextDishID == 0)
        #expect(model.check == nil, "no check before Continue")
        let allTickedNoneSaved = model.rows.allSatisfy { $0.isTicked && !$0.isSaved && !$0.isPartlySaved && !$0.isLocked }
        #expect(allTickedNoneSaved && !model.isAnythingSaved)
    }

    @Test func anUnsureSeedAsksFirstAndEachAnswerLeadsWhereItShould() async throws {
        let store = Fixture.store()
        let asked = try await Self.model(store, slides: [Fixture.greenSauce, Fixture.honeyCarrots])
        #expect(asked.stage == .asking && !asked.canContinue && asked.offersOneDish)
        #expect(asked.rows.map(\.name) == ["Green sauce", "Honey carrots"])

        // Ticks and Continue wait for the list.
        var early = asked
        early.setTicked(false, dish: 0)
        let didContinue = early.continueToChecks()
        #expect(!didContinue && early.stage == .asking && early.rows[0].isTicked)

        // "2 separate recipes": the list.
        var separate = asked
        separate.answerSeparate()
        #expect(separate.stage == .list && separate.canContinue && separate.offersOneDish)
        separate.answerSeparate()
        #expect(separate.stage == .list, "the answer does nothing off the question")

        // "One dish": the pictures are read again as one dish, exactly as from the list.
        var oneDish = asked
        let didAsk = oneDish.requestOneDish()
        #expect(didAsk && oneDish.stage == .readingAsOneDish && !oneDish.offersOneDish)
        var fromList = separate
        let didAskFromList = fromList.requestOneDish()
        #expect(didAskFromList && fromList.stage == .readingAsOneDish)
        let askedTwice = fromList.requestOneDish()
        #expect(!askedTwice, "asked once")

        // Cancel ends the review from the question too.
        var cancelled = asked
        cancelled.cancel()
        #expect(cancelled.stage == .finished(.cancelled))
    }

    @Test func eachRowShowsItsRecipesFacts() async throws {
        let store = Fixture.store()
        let model = try await Self.model(store, slides: Self.platedSlides)
        let rows = model.rows
        #expect(rows.map(\.id) == [0, 1] && rows.map(\.number) == [1, 2])
        #expect(rows.map(\.name) == ["Miso aubergine", "Coconut dal"])
        #expect(rows.map(\.servings) == [2, 4])
        #expect(rows.map(\.ingredientCount) == [3, 2] && rows.map(\.stepCount) == [1, 1])
        #expect(rows.map(\.thumbnail) == [0, 2], "the photo proposed for it")
        #expect(rows.map(\.showsSteps) == [true, true])
        #expect(RecipeDishNames.names(rows) == [0: "Miso aubergine", 1: "Coconut dal"])
        #expect(RecipeDishNames.quotedList(rows) == ["“Miso aubergine”", "“Coconut dal”"].formatted(.list(type: .and)))

        // With no photo proposed, the recipe's own first slide stands beside it.
        let plain = try await Self.model(store, slides: Self.threeSlides)
        #expect(plain.rows.map(\.thumbnail) == [0, 1, 2])
    }

    @Test func aRowCountsOnlyThePartsKeptAndNamesANamelessRecipeByItsPlace() {
        func line(_ id: Int, _ text: String) -> RecipePartLine {
            RecipePartLine(id: id, line: SharedRecipePageReader.ingredientLine(text, languages: InputLanguages([.english])))
        }
        let reading = RecipePartsReading(
            parts: [
                RecipePart(id: 0, title: nil, lines: [line(0, "200 g rice"), line(1, "1 tbsp oil")], steps: ["Boil the rice."],
                           pictureIndexes: [9, 1]),
                RecipePart(id: 1, title: "Garnish", lines: [line(2, "1 lemon")], steps: ["Squeeze it over."], isLeftOut: true)
            ],
            dishServings: 6, dishSteps: ["Serve it warm.", "Eat."])
        let pictures = [Data([0]), Data([1])]
        let nameless = SharedRecipeDish(
            id: 0, parts: SharedRecipePartsSeed(reading: reading, pictures: pictures, source: nil), proposedPhoto: 7)
        let stepless = SharedRecipeDish(
            id: 1, parts: SharedRecipePartsSeed(
                reading: RecipePartsReading(parts: [RecipePart(id: 0, title: " Plain rice ", lines: [line(0, "200 g rice")])]),
                pictures: pictures, source: nil),
            proposedPhoto: nil)
        let model = RecipeDishesReviewModel(seed: SharedRecipeDishesSeed(
            dishes: [nameless, stepless], isSure: true, pictures: pictures, lines: [], source: SharedRecipeSource()))
        let rows = model.rows
        #expect(rows[0].name.isEmpty && rows[0].servings == 6)
        #expect(rows[0].ingredientCount == 2 && rows[0].stepCount == 3, "the part left out is not counted; the dish's own steps are")
        #expect(rows[0].thumbnail == 1, "a picture that is not among the shared ones is passed over")
        #expect(rows[1].name == "Plain rice" && rows[1].servings == 1 && rows[1].thumbnail == nil)
        #expect(rows[1].stepCount == 0 && !rows[1].showsSteps, "a count of none is left off the row")
        #expect(RecipeDishNames.names(rows) == [0: "Recipe 1", 1: "Plain rice"])
    }

    @Test func untickingARecipeKeepsItOutOfContinue() async throws {
        let store = Fixture.store()
        var model = try await Self.model(store, slides: Self.threeSlides)
        model.setTicked(false, dish: 0)
        #expect(model.rows.map(\.isTicked) == [false, true, true] && model.nextDishID == 1 && model.canContinue)
        model.setTicked(false, dish: 1)
        model.setTicked(false, dish: 2)
        #expect(!model.canContinue && model.nextDishID == nil, "nothing ticked: Continue is off")
        let didContinue = model.continueToChecks()
        #expect(!didContinue && model.stage == .list)
        model.setTicked(true, dish: 2)
        model.setTicked(false, dish: 99)
        #expect(model.rows.map(\.isTicked) == [false, false, true] && model.canContinue)
    }

    // MARK: - One recipe at a time

    @Test func continueChecksTheTickedRecipesInOrderAndEndsAfterTheLast() async throws {
        let store = Fixture.store()
        var model = try await Self.model(store, slides: Self.threeSlides)
        model.setTicked(false, dish: 1)
        let didContinue = model.continueToChecks()
        #expect(didContinue && model.stage == .checking(0) && !model.canContinue && !model.offersOneDish)

        let first = try #require(model.check)
        #expect(first.dishID == 0 && first.position == 1 && first.count == 2 && first.showsPosition)
        #expect(first.parts.reading.dishName == "Miso aubergine")
        // Nothing changes on the list while a recipe is being checked.
        model.setTicked(true, dish: 1)
        model.cancel()
        #expect(model.stage == .checking(0) && model.rows[1].isTicked == false)

        let aubergine = try Self.saveDueCheck(&model, store: store)
        #expect(model.savedCount == 1 && model.rows[0].isSaved && model.rows[0].isTicked)
        model.checkClosed()
        #expect(model.stage == .checking(2), "the unticked recipe is passed over")
        let second = try #require(model.check)
        #expect(second.dishID == 2 && second.position == 2 && second.count == 2)
        #expect(second.id != first.id)

        let pilaf = try Self.saveDueCheck(&model, store: store)
        model.checkClosed()
        #expect(model.stage == .finished(.saved) && model.check == nil)
        #expect(Set(store.recipes.map(\.id)) == [aubergine.id, pilaf.id])
        #expect(store.recipes.map(\.name).sorted() == ["Miso aubergine", "Saffron pilaf"])
    }

    @Test func aPartsFlowThatSavesMovesOnAndOneRecipeTickedHasNoPosition() async throws {
        let store = Fixture.store()
        var model = try await Self.model(store, slides: Self.threeSlides)
        model.setTicked(false, dish: 0)
        model.setTicked(false, dish: 2)
        model.continueToChecks()
        let only = try #require(model.check)
        #expect(only.dishID == 1 && only.count == 1 && !only.showsPosition)
        model.checkFinished(.saved(dishName: "Coconut dal"))
        #expect(model.stage == .finished(.saved) && model.savedCount == 1)
        // Nothing more happens once the review is over.
        model.checkFinished(.cancelled)
        model.recordSaved()
        model.cancel()
        #expect(model.stage == .finished(.saved) && model.savedCount == 1)
    }

    @Test func aCancelledCheckReturnsToTheListWithEarlierSavesUntouched() async throws {
        let store = Fixture.store()
        var model = try await Self.model(store, slides: Self.threeSlides)
        model.continueToChecks()
        let aubergine = try Self.saveDueCheck(&model, store: store)
        model.checkClosed()
        #expect(model.stage == .checking(1))

        // The second recipe's check is cancelled: the list is back, and the first stays saved.
        var cancelled = model
        cancelled.checkFinished(.cancelled)
        #expect(cancelled.stage == .list && cancelled.savedCount == 1 && cancelled.canContinue)
        #expect(cancelled.rows.map(\.isSaved) == [true, false, false] && cancelled.rows.map(\.isTicked) == [true, true, true])
        #expect(store.recipes.map(\.id) == [aubergine.id], "nothing the list does removes a saved recipe")

        // A direct editor that closed without saving: the same.
        model.checkClosed()
        #expect(model.stage == .list && model.rows.map(\.isSaved) == [true, false, false])
        #expect(model.rows.map(\.isLocked) == [true, false, false] && model.isAnythingSaved)
        #expect(store.recipes.map(\.id) == [aubergine.id])

        // A saved recipe's tick is locked, and Continue goes on with the next unsaved one.
        model.setTicked(false, dish: 0)
        #expect(model.rows[0].isTicked && model.nextDishID == 1)
        model.setTicked(false, dish: 1)
        model.continueToChecks()
        let third = try #require(model.check)
        #expect(third.dishID == 2 && third.position == 2 && third.count == 2, "the saved recipe still counts among the ticked")

        // Cancel on the list ends the review; the saved recipe stays.
        var done = cancelled
        done.cancel()
        #expect(done.stage == .finished(.cancelled) && done.savedCount == 1)
        #expect(store.recipes.map(\.id) == [aubergine.id])
    }

    @Test func aRecipeStoppedPartwayIsLockedAndNeverCheckedAgain() async throws {
        let store = Fixture.store()
        var model = try await Self.model(store, slides: Self.threeSlides)
        model.continueToChecks()
        let first = try #require(model.check)
        #expect(first.dishID == 0 && first.count == 3 && first.nothingSavedYet)

        // "Keep what's saved" partway through the first recipe's own recipes.
        model.checkFinished(.keptPartway)
        #expect(model.stage == .list, "two recipes are still to check")
        let row = model.rows[0]
        #expect(row.isPartlySaved && row.isLocked && !row.isSaved && !row.isTicked)
        #expect(model.rows.map(\.isPartlySaved) == [true, false, false])
        #expect(model.savedCount == 0 && model.isAnythingSaved, "its own recipes are saved, the dish is not")

        // Its row is locked: no tick brings it back, and Continue passes it over.
        model.setTicked(true, dish: 0)
        model.setTicked(false, dish: 0)
        #expect(model.rows[0].isPartlySaved && !model.rows[0].isTicked)
        #expect(model.nextDishID == 1 && model.canContinue)
        // Reading the pictures again as one dish would save what is kept a second time.
        let didAsk = model.requestOneDish()
        #expect(!didAsk && !model.offersOneDish && model.stage == .list)

        // It no longer counts among the ticked recipes, and the next check knows something is saved.
        model.continueToChecks()
        let second = try #require(model.check)
        #expect(second.dishID == 1 && second.position == 1 && second.count == 2)
        #expect(!second.nothingSavedYet, "the parts screen must not say that nothing is saved yet")

        // The review still closes after the last remaining ticked recipe.
        try Self.saveDueCheck(&model, store: store)
        model.checkClosed()
        let third = try #require(model.check)
        #expect(third.dishID == 2 && third.position == 2 && third.count == 2 && !third.nothingSavedYet)
        try Self.saveDueCheck(&model, store: store)
        model.checkClosed()
        #expect(model.stage == .finished(.saved) && model.savedCount == 2)
        #expect(model.rows.map(\.isSaved) == [false, true, true] && model.rows.map(\.isPartlySaved) == [true, false, false])
        #expect(store.recipes.map(\.name).sorted() == ["Coconut dal", "Saffron pilaf"])
    }

    @Test func stoppingTheLastRecipePartwayEndsTheReviewOnlyWhenNothingIsLeftToTick() async throws {
        let store = Fixture.store()
        // Every other recipe saved: the list would have nothing left to tick or check.
        var model = try await Self.model(store, slides: [Fixture.aubergine, Fixture.dal])
        model.continueToChecks()
        try Self.saveDueCheck(&model, store: store)
        model.checkClosed()
        #expect(model.stage == .checking(1))
        model.checkFinished(.keptPartway)
        #expect(model.stage == .finished(.keptPartway) && model.rows.map(\.isLocked) == [true, true])
        #expect(store.recipes.count == 1, "the recipe saved earlier stays")

        // An unticked recipe is left: the list comes back, so the person can still tick it.
        var withOneLeft = try await Self.model(store, slides: Self.threeSlides)
        withOneLeft.setTicked(false, dish: 2)
        withOneLeft.continueToChecks()
        withOneLeft.checkFinished(.keptPartway)
        #expect(withOneLeft.stage == .list && withOneLeft.nextDishID == 1)
        withOneLeft.continueToChecks()
        withOneLeft.checkFinished(.keptPartway)
        #expect(withOneLeft.stage == .list && !withOneLeft.canContinue, "nothing ticked is left to check")
        #expect(withOneLeft.rows.map(\.isLocked) == [true, true, false])
        withOneLeft.setTicked(true, dish: 2)
        #expect(withOneLeft.canContinue && withOneLeft.nextDishID == 2)
        withOneLeft.continueToChecks()
        let last = try #require(withOneLeft.check)
        #expect(last.position == 1 && last.count == 1 && !last.showsPosition && !last.nothingSavedYet)

        // A recipe already saved is never marked partly saved, and nothing is marked off a check.
        var saved = try await Self.model(store, slides: Self.threeSlides)
        saved.recordPartlySaved()
        #expect(!saved.isAnythingSaved)
        saved.continueToChecks()
        saved.recordSaved()
        saved.recordPartlySaved()
        #expect(saved.rows[0].isSaved && !saved.rows[0].isPartlySaved)
    }

    @Test func partsOfOneDishIsNotOfferedOnceARecipeIsSaved() async throws {
        let store = Fixture.store()
        var model = try await Self.model(store, slides: Self.threeSlides)
        #expect(model.offersOneDish)
        model.continueToChecks()
        try Self.saveDueCheck(&model, store: store)
        model.checkClosed()
        model.checkFinished(.cancelled)
        #expect(model.stage == .list && !model.offersOneDish)
        let didAsk = model.requestOneDish()
        #expect(!didAsk && model.stage == .list, "reading the pictures as one dish would make the saved one again")
    }

    @Test func fiveRecipesAreListedAndTheRestAreCounted() async throws {
        let store = Fixture.store()
        let names = ["Saffron pilaf", "Coconut dal", "Miso aubergine", "Charred leeks", "Braised fennel", "Sesame noodles", "Pea fritters"]
        var model = try await Self.model(store, slides: names.map(Fixture.recipe))
        #expect(model.rows.count == 5 && model.rows.map(\.name) == Array(names.prefix(5)))
        #expect(model.leftOutCount == 2, "the list's note says two more recipes")
        model.continueToChecks()
        let first = try #require(model.check)
        #expect(first.position == 1 && first.count == 5)

        // A seed with more dishes than the list shows still lists five.
        let seed = try await Fixture.seed(store, slides: names.map(Fixture.recipe))
        let extra = SharedRecipeDish(id: 5, parts: seed.dishes[0].parts, proposedPhoto: nil)
        let padded = SharedRecipeDishesSeed(
            dishes: seed.dishes + [extra], isSure: true, pictures: seed.pictures, lines: seed.lines, source: seed.source,
            leftOutCount: -3)
        let bounded = RecipeDishesReviewModel(seed: padded)
        #expect(bounded.rows.count == RecipeDishSplitter.maxDishes && bounded.leftOutCount == 0)
    }

    // MARK: - The photo chosen for each recipe

    @Test func eachRecipesCheckOpensWithItsProposedPhotoChosenAndChangeable() async throws {
        let store = Fixture.store()
        let link = try #require(URL(string: "https://www.instagram.com/p/AbCdEf12345/"))
        let cover = try #require(URL(string: "https://example.com/cover.jpg"))
        var model = try await Self.model(
            store, slides: Self.platedSlides, source: SharedRecipeSource(url: link, imageURL: cover))
        #expect(model.isFromPost)
        model.continueToChecks()
        let first = try #require(model.check)
        #expect(first.initialPhoto == 0 && !first.opensEditorDirectly, "one part with a photo to offer: the parts screen")
        #expect(first.nothingSavedYet)
        #expect(first.parts.source?.url == link && first.parts.source?.imageURL == nil,
                "the post's own picture is no recipe's photo by default")

        // The parts screen opens with the proposal chosen, lists it first, and a tap clears it.
        var parts = RecipePartsReviewModel(parts: first.parts, initialPhoto: first.initialPhoto)
        #expect(parts.isSinglePart && parts.photoCandidates == [0, 4] && parts.photoIndex == 0)
        #expect(parts.dishPhoto == .fromThePost(Data([0])))
        parts.choosePhoto(0)
        #expect(parts.photoIndex == nil && parts.dishPhoto == .noPhoto)
        parts.choosePhoto(4)
        #expect(parts.dishPhoto == .fromThePost(Data([4])))
        // The one recipe goes through the parts flow to its editor, and its save ends that flow.
        let didContinue = parts.continueToEditors()
        #expect(didContinue)
        let step = try #require(parts.editorStep(in: store))
        #expect(step.seed.name == "Miso aubergine" && step.seed.servings == 2 && step.seed.ingredients.count == 3)
        #expect(!step.showsPosition)
        let recipe = store.addRecipe(
            name: step.seed.name, servings: step.seed.servings, notes: step.seed.notes,
            ingredients: step.seed.ingredients, steps: step.seed.steps)
        #expect(parts.recordSaved(recipe) == .fromThePost(Data([4])))
        parts.editorClosed()
        #expect(parts.stage == .finished(.saved(dishName: "Miso aubergine")))

        model.checkFinished(.saved(dishName: recipe.name))
        let second = try #require(model.check)
        #expect(second.dishID == 1 && second.initialPhoto == 2)
        #expect(!second.nothingSavedYet, "the first recipe is saved by now")
        let dal = RecipePartsReviewModel(parts: second.parts, initialPhoto: second.initialPhoto)
        #expect(dal.photoCandidates == [2, 4] && dal.dishPhoto == .fromThePost(Data([2])), "never the other recipe's plate")
    }

    @Test func anInitialPhotoMustBeOneThePhotoOfferLists() async throws {
        let store = Fixture.store()
        let seed = try await Fixture.seed(store, slides: Self.platedSlides)
        let parts = seed.dishes[0].parts
        #expect(RecipePartsReviewModel(parts: parts).photoIndex == nil, "every other caller opens with none chosen")
        #expect(RecipePartsReviewModel(parts: parts, initialPhoto: 1).photoIndex == nil, "a slide with recipe text")
        #expect(RecipePartsReviewModel(parts: parts, initialPhoto: 2).photoIndex == nil, "the other recipe's plate")
        #expect(RecipePartsReviewModel(parts: parts, initialPhoto: 40).photoIndex == nil)
        #expect(RecipePartsReviewModel(parts: parts, initialPhoto: 4).photoIndex == 4)
    }

    @Test func aRecipeInOnePartWithNoPhotoToOfferOpensTheEditorAlone() async throws {
        let store = Fixture.store()
        var model = try await Self.model(store, slides: Self.threeSlides)
        model.continueToChecks()
        let check = try #require(model.check)
        #expect(check.initialPhoto == nil && check.opensEditorDirectly, "the parts screen would have nothing to ask")
        let seed = try #require(store.flatRecipeSeed(for: check.parts))
        #expect(seed.name == "Miso aubergine" && seed.servings == 2)
        #expect(seed.ingredients.count == 3 && seed.steps.count == 1 && seed.makes == nil)

        // A recipe in two parts shows its parts screen even with no photo to offer.
        var reading = check.parts.reading
        reading.parts.append(RecipePart(id: 77, title: "To serve", lines: []))
        let twoParts = RecipeDishCheck(
            dishID: 0, parts: SharedRecipePartsSeed(reading: reading, pictures: check.parts.pictures, source: nil),
            initialPhoto: nil, position: 1, count: 1, nothingSavedYet: true)
        #expect(!twoParts.opensEditorDirectly)
    }
}
