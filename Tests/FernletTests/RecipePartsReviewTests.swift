// RecipePartsReviewTests.swift
// FernletTests
//
// A recipe in several pictures (owner picks 2026-11-30, build spec lane 3b): the decisions of the
// parts flow (``RecipePartsReviewModel``). What the parts screen shows for each part as the plan
// stands, what each edit changes, which editor opens next, what closing an editor means (saved,
// cancelled with nothing saved, cancelled after a save: one question, asked over the open editor),
// and which picture the dish keeps.
//
// The slides here are a look-alike written for these tests (noodle bowls with a chilli oil and a
// sesame sauce), never a creator's own text. The photo reading is injected as made-up lines, so
// nothing touches Vision or a network; AI is off.

import Foundation
import Testing
import UIKit
import AIContext
import AppServices
import FernletDomainModel
import FoodCatalog
@testable import AIProviders
@testable import Fernlet

@MainActor
struct RecipePartsReviewTests {
    /// A quota store with nothing recorded, for a gate whose AI is off anyway.
    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    /// The fixture did not read the way the test needs.
    private enum FixtureError: Error { case notParts, noPicture }

    // MARK: - Fixtures

    private static func food(_ name: String, protein: Int = 0, carbs: Int = 0, fat: Int = 0) -> FoodItem {
        FoodItem(name: name, servingSize: 100, servingUnit: "g",
                 macros: Macros(protein: protein, carbs: carbs, fat: fat), micronutrients: Micronutrients(),
                 category: "Fixtures", source: .usda, tags: [])
    }

    private static let pantry: [FoodItem] = [
        food("Chilli flakes", protein: 12, carbs: 30, fat: 14), food("Sunflower oil", fat: 100),
        food("Tahini", protein: 17, carbs: 21, fat: 54), food("Soy sauce", protein: 8, carbs: 5),
        food("Noodles", protein: 12, carbs: 70, fat: 2)
    ]

    private static func store() -> FernletStore {
        let store = makeTestStore(bundledFoodItems: pantry)
        store.settings.aiStatus = .off
        return store
    }

    /// Four pictures: the plated bowl (no text), a chilli oil that makes half a litre, a sesame
    /// sauce, and the bowls that use 60 ml of the oil and all of the sauce.
    private static let slides: [[RecognizedTextLine]] = [
        [],
        RecognizedLinesFixture.stacked("""
        Chilli oil
        Makes about 500 ml
        100 g chilli flakes
        400 g sunflower oil
        Warm the oil and pour it over the flakes.
        """),
        RecognizedLinesFixture.stacked("""
        Sesame sauce
        200 g tahini
        50 g soy sauce
        Whisk the two until smooth.
        """),
        RecognizedLinesFixture.stacked("""
        Noodle bowls
        Serves 2
        300 g noodles
        60 ml chilli oil
        250 g sesame sauce
        Toss the noodles with the sauce and spoon the oil over.
        """)
    ]

    private static let link = URL(string: "https://www.instagram.com/p/Cxyz/")
    private static let pagePicture = URL(string: "https://example.com/bowls.jpg")

    /// `slides` read through the share reader with AI off: the parts screen's seed. Each picture is
    /// one byte, its index.
    private static func partsSeed(
        _ store: FernletStore, slides given: [[RecognizedTextLine]]? = nil, source: SharedRecipeSource? = nil
    ) async throws -> SharedRecipePartsSeed {
        let slides = given ?? Self.slides
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(
            AIDeviceCapability(onDeviceFoundationModels: false)))
        let reader = SharedRecipeReader(
            catalog: store.foodCatalog, aiEnabled: false,
            gate: FernletAIGate(router: router, quotaStore: NoQuota(), intent: .off),
            fetchPage: { _ in throw RecipeWebImportError.fetchFailed },
            recognizeLines: { data in
                guard let index = data.first.map(Int.init), slides.indices.contains(index) else { return [] }
                return slides[index]
            },
            postReader: .offline())
        let photos = (0..<slides.count).map { Data([UInt8($0)]) }
        let reading = await reader.read(photos: photos, source: source ?? SharedRecipeSource(url: link))
        guard case .parts(let seed) = reading else { throw FixtureError.notParts }
        return seed
    }

    private static func model(_ store: FernletStore) async throws -> RecipePartsReviewModel {
        RecipePartsReviewModel(parts: try await partsSeed(store))
    }

    /// Saves the recipe of the editor that is due, the way its editor does (add the seed's rows, then
    /// its Makes, then `onCreated`), and returns the step and the photo the model says to keep.
    @discardableResult
    private static func saveDueEditor(
        _ model: inout RecipePartsReviewModel, store: FernletStore
    ) throws -> (step: RecipePartsEditorStep, recipe: RecipeDefinition, photo: RecipePartsReviewModel.DishPhoto) {
        let step = try #require(model.editorStep(in: store))
        let recipe = store.addRecipe(
            name: step.seed.name, servings: step.seed.servings, notes: step.seed.notes,
            ingredients: step.seed.ingredients, steps: step.seed.steps)
        store.setRecipeMakes(step.seed.makes, forRecipeID: recipe.id)
        let photo = model.recordSaved(recipe)
        return (step, recipe, photo)
    }

    private static func tinyJPEG() throws -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24))
        let image = renderer.image { context in
            UIColor.systemOrange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        }
        return try #require(image.jpegData(compressionQuality: 0.8))
    }

    private static func line(_ text: String, in model: RecipePartsReviewModel) -> RecipePartsReviewModel.LinkRow? {
        model.partRows.flatMap(\.links).first { $0.text == text }
    }

    // MARK: - What the parts screen shows

    @Test func eachPartShowsWhatThePlanMakesOfIt() async throws {
        let store = Self.store()
        let model = try await Self.model(store)
        let rows = model.partRows
        #expect(rows.map(\.title) == ["Chilli oil", "Sesame sauce", "Noodle bowls"])
        #expect(rows.map(\.number) == [1, 2, 3])
        #expect(rows.map(\.ingredientCount) == [2, 2, 3] && rows.map(\.stepCount) == [1, 1, 1])
        #expect(rows.map(\.pictureIndexes) == [[1], [2], [3]])
        #expect(rows.map(\.isOwnRecipe) == [true, true, false], "a part a later line uses is its own recipe")
        #expect(rows.map(\.canBeOwnRecipe) == [true, true, true])
        #expect(rows.map(\.canJoinWithPartAbove) == [false, true, true])
        #expect(rows[0].links.isEmpty && rows[1].links.isEmpty)

        let oil = try #require(Self.line("60 ml chilli oil", in: model))
        #expect(oil.chosenPartID == 0 && !oil.needsCheck, "the line says the part's own name")
        #expect(oil.choices == [0, 1])
        let sauce = try #require(Self.line("250 g sesame sauce", in: model))
        #expect(sauce.chosenPartID == 1)

        #expect(model.photoCandidates == [0] && model.photoIndex == nil, "the plate is offered, not picked")
        #expect(model.plannedCount == 3 && model.canContinue && !model.isSinglePart)
        #expect(model.stage == .parts && model.savedCount == 0 && model.savingCount == 0)
        #expect(RecipePartsScreen.names(rows) == [0: "Chilli oil", 1: "Sesame sauce", 2: "Noodle bowls"])
    }

    @Test func aCountOfNoneIsLeftOffThePartsCard() async throws {
        let store = Self.store()
        // A caption's parts carry no steps of their own, as the owner's simulator check showed
        // ("3 ingredients · 0 steps").
        let listOnly = RecognizedLinesFixture.stacked("""
        Chilli oil
        250 ml sunflower oil
        30 g chilli flakes
        """)
        let seed = try await Self.partsSeed(store, slides: [listOnly, Self.slides[3]])
        let rows = RecipePartsReviewModel(parts: seed).partRows
        #expect(rows.map(\.stepCount) == [0, 1] && rows.map(\.counts) == [.ingredients, .both])

        func counts(ingredients: Int, steps: Int) -> RecipePartsReviewModel.Counts {
            RecipePartsReviewModel.PartRow(
                id: 0, number: 1, title: nil, ingredientCount: ingredients, stepCount: steps, pictureIndexes: [],
                isLeftOut: false, isOwnRecipe: false, canBeOwnRecipe: false, canJoinWithPartAbove: false, links: []
            ).counts
        }
        #expect(counts(ingredients: 3, steps: 2) == .both)
        #expect(counts(ingredients: 3, steps: 0) == .ingredients)
        #expect(counts(ingredients: 0, steps: 2) == .steps)
        #expect(counts(ingredients: 0, steps: 0) == .ingredients, "nothing at all still says something")
    }

    @Test func theSwitchAndTheLinkMenuChangeThePlan() async throws {
        let store = Self.store()
        var model = try await Self.model(store)
        let oilLine = try #require(Self.line("60 ml chilli oil", in: model)).id

        // "Its own recipe" off: the oil joins the dish, and the line that used it is an ordinary line.
        model.setOwnRecipe(false, part: 0)
        #expect(model.partRows[0].isOwnRecipe == false && model.plannedCount == 2)
        #expect(Self.line("60 ml chilli oil", in: model)?.chosenPartID == nil, "shown as Not linked")

        // Picking the part again in the line's menu makes it its own recipe again.
        model.pointLink(line: oilLine, at: 0)
        #expect(model.partRows[0].isOwnRecipe && model.plannedCount == 3)
        #expect(Self.line("60 ml chilli oil", in: model)?.chosenPartID == 0)

        // "Not linked": with no line using it, the oil is part of the dish again.
        model.pointLink(line: oilLine, at: nil)
        #expect(Self.line("60 ml chilli oil", in: model)?.chosenPartID == nil)
        #expect(model.partRows[0].isOwnRecipe == false && model.plannedCount == 2)

        // Pointed at the other part.
        model.pointLink(line: oilLine, at: 1)
        #expect(Self.line("60 ml chilli oil", in: model)?.chosenPartID == 1)

        // The switch on with no line using the part: still its own recipe (the dish uses it whole).
        model.setOwnRecipe(true, part: 0)
        #expect(model.partRows[0].isOwnRecipe && model.plannedCount == 3)
    }

    @Test func leavingOutJoiningAndRenamingAParts() async throws {
        let store = Self.store()
        var model = try await Self.model(store)

        model.setLeftOut(true, part: 1)
        var rows = model.partRows
        #expect(rows.count == 3 && rows[1].isLeftOut, "a part left out stays listed")
        #expect(rows[1].links.isEmpty && !rows[1].canBeOwnRecipe && !rows[1].isOwnRecipe)
        let sauce = try #require(Self.line("250 g sesame sauce", in: model))
        #expect(sauce.chosenPartID == nil && sauce.choices == [0], "nothing can use a part left out")
        #expect(model.plannedCount == 2)

        model.setLeftOut(false, part: 1)
        #expect(Self.line("250 g sesame sauce", in: model)?.chosenPartID == 1, "put back, its link is back")
        #expect(model.plannedCount == 3)

        model.rename(0, to: "  Hot oil ")
        #expect(model.partRows[0].title == "Hot oil")
        model.rename(0, to: "   ")
        rows = model.partRows
        #expect(rows[0].title == nil)
        #expect(RecipePartsScreen.names(rows)[0] == "Part 1", "a part with no title is named by its place")

        model.joinWithPartAbove(1)
        rows = model.partRows
        #expect(rows.count == 2 && rows[0].title == "Sesame sauce", "the upper part takes the lower one's title")
        #expect(rows[0].ingredientCount == 4 && rows[0].stepCount == 2 && rows[0].pictureIndexes == [1, 2])

        // With every part left out there is nothing to continue with.
        for row in model.partRows { model.setLeftOut(true, part: row.id) }
        #expect(!model.canContinue && model.plannedCount == 0)
        let didContinue = model.continueToEditors()
        #expect(!didContinue && model.stage == .parts)
    }

    // MARK: - The recipe's photo

    @Test func thePersonsPickIsTheDishPhotoAndAPagePictureNeverReplacesIt() async throws {
        let store = Self.store()
        let source = SharedRecipeSource(url: Self.link, imageURL: Self.pagePicture)
        var model = RecipePartsReviewModel(parts: try await Self.partsSeed(store, source: source))
        let page = try #require(Self.pagePicture)
        #expect(model.dishPhoto == .page(page), "nothing picked: the page's own picture")

        model.choosePhoto(2)
        #expect(model.photoIndex == nil, "a picture with recipe text is not a candidate")
        model.choosePhoto(0)
        #expect(model.photoIndex == 0 && model.dishPhoto == .fromThePost(Data([0])), "a post's picture stays on this device")
        model.choosePhoto(0)
        #expect(model.photoIndex == nil, "picking the chosen one again picks none")
        model.choosePhoto(0)
        model.choosePhoto(nil)
        #expect(model.photoIndex == nil)

        // Pasted inside the app: no pictures, no page, no photo.
        var reading = try await Self.partsSeed(store).reading
        reading.textlessPictures = []
        let pasted = RecipePartsReviewModel(parts: SharedRecipePartsSeed(reading: reading, pictures: [], source: nil))
        #expect(pasted.photoCandidates.isEmpty && pasted.dishPhoto == .noPhoto)
    }

    @Test func aPickedPhotoIsSavedForTheDishAtOnce() async throws {
        let store = Self.store()
        let recipe = store.addRecipe(name: "Noodle bowls", servings: 2, ingredients: [
            ManualRecipeIngredientInput(name: "Noodles", quantity: 300, unit: "g", protein: 36, carbs: 210, fat: 6)])
        #expect(store.recipePhotoData(for: recipe.id) == nil)
        store.keepDishPhoto(.noPhoto, for: recipe.id)
        #expect(store.recipePhotoData(for: recipe.id) == nil)
        let picked = try Self.tinyJPEG()
        store.keepDishPhoto(.picked(picked), for: recipe.id)
        let kept = try #require(store.recipePhotoData(for: recipe.id))
        // A page's picture never replaces it: the download is not even started.
        await store.keepSharedRecipePicture(from: Self.pagePicture, for: recipe.id)
        #expect(store.recipePhotoData(for: recipe.id) == kept)
    }

    // MARK: - The editor sequence

    @Test func theEditorsOpenInOrderAndTheFlowEndsAfterTheDish() async throws {
        let store = Self.store()
        var model = try await Self.model(store)
        #expect(model.editorStep(in: store) == nil, "no editor before Continue")
        model.choosePhoto(0)
        let didContinue = model.continueToEditors()
        #expect(didContinue && model.stage == .editing(0) && model.savingCount == 3)

        // Once an editor has opened, the parts are as they were planned.
        model.rename(0, to: "Changed")
        model.setLeftOut(true, part: 1)
        model.choosePhoto(nil)
        #expect(model.partRows[0].title == "Chilli oil" && !model.partRows[1].isLeftOut && model.photoIndex == 0)

        let first = try Self.saveDueEditor(&model, store: store)
        #expect(first.step.position == 1 && first.step.count == 3 && first.step.showsPosition)
        #expect(first.step.seed.name == "Chilli oil" && first.step.seed.makes == RecipeYield(quantity: 500, unit: "ml"))
        #expect(first.photo == .noPhoto, "a sub-recipe keeps no photo")
        model.editorClosed()
        #expect(model.stage == .editing(1) && model.savedCount == 1)

        let second = try Self.saveDueEditor(&model, store: store)
        #expect(second.step.position == 2 && second.step.seed.name == "Sesame sauce")
        model.editorClosed()
        #expect(model.stage == .editing(RecipeLinkPlan.dishID))

        let dish = try Self.saveDueEditor(&model, store: store)
        #expect(dish.step.position == 3 && dish.step.planned.isDish && dish.step.seed.name == "Noodle bowls")
        let bound = dish.step.seed.ingredients.compactMap(\.selectedFoodItemId)
        #expect(bound.contains(first.recipe.id) && bound.contains(second.recipe.id), "rows bound to the recipes saved a moment ago")
        #expect(dish.photo == .fromThePost(Data([0])), "the dish keeps the picked picture")
        model.editorClosed()
        #expect(model.stage == .finished(.saved(dishName: "Noodle bowls")))
        #expect(model.editorStep(in: store) == nil && store.recipes.count == 3)
    }

    @Test func cancellingTheFirstEditorReturnsToThePartsScreen() async throws {
        let store = Self.store()
        var model = try await Self.model(store)
        model.continueToEditors()
        #expect(model.editorStep(in: store)?.position == 1)
        model.editorClosed()
        #expect(model.stage == .parts && model.savingCount == 0 && store.recipes.isEmpty)
        // The parts can be edited again, and Continue plans afresh.
        model.setOwnRecipe(false, part: 0)
        #expect(model.plannedCount == 2)
        model.continueToEditors()
        #expect(model.stage == .editing(1) && model.editorStep(in: store)?.count == 2)
        // Cancel does nothing while an editor is due.
        model.cancel()
        #expect(model.stage == .editing(1))
        model.editorClosed()
        model.cancel()
        #expect(model.stage == .finished(.cancelled))
    }

    @Test func cancellingAfterASaveAsksAndEachAnswerIsHonoured() async throws {
        let store = Self.store()
        let mine = store.addRecipe(name: "Mine", servings: 1, ingredients: [
            ManualRecipeIngredientInput(name: "Stock", quantity: 100, unit: "g", protein: 1, carbs: 1, fat: 1)])
        var model = try await Self.model(store)
        model.continueToEditors()
        try Self.saveDueEditor(&model, store: store)
        model.editorClosed()
        // The second editor is cancelled.
        model.editorClosed()
        #expect(model.stage == .askingAboutSaved && model.savedCount == 1 && model.savingCount == 3)
        #expect(model.editorStep(in: store) == nil)

        // "Back to the recipe": the same editor again.
        var back = model
        back.returnToEditor()
        #expect(back.stage == .editing(1) && back.editorStep(in: store)?.position == 2)

        // "Keep what's saved": the flow ends, the saved recipe stays.
        var keep = model
        keep.keepSaved()
        #expect(keep.stage == .finished(.keptPartway) && store.recipes.count == 2)

        // "Remove what's saved": only this flow's recipes go, and the parts screen is back.
        model.removeSaved(from: store)
        #expect(model.stage == .parts && model.savedCount == 0 && model.canContinue)
        #expect(store.recipes.map(\.id) == [mine.id])
        // The answers do nothing outside the question.
        model.keepSaved()
        model.returnToEditor()
        model.removeSaved(from: store)
        #expect(model.stage == .parts && store.recipes.map(\.id) == [mine.id])
    }

    @Test func cancelInAnEditorAfterASaveAsksOneQuestionOverTheOpenEditor() async throws {
        let store = Self.store()
        var model = try await Self.model(store)
        model.continueToEditors()

        // Nothing saved yet: the editor asks its own "Discard your changes?", and the flow asks nothing.
        let first = try #require(model.editorStep(in: store))
        #expect(!first.asksBeforeStopping)
        model.editorCancelRequested()
        #expect(model.stage == .editing(0), "ignored while nothing is saved")

        try Self.saveDueEditor(&model, store: store)
        model.editorCancelRequested()
        #expect(model.stage == .editing(0), "ignored once the open editor has saved its recipe")
        model.editorClosed()

        // One recipe saved: the second editor hands its Cancel to the flow, and stays open.
        let second = try #require(model.editorStep(in: store))
        #expect(second.asksBeforeStopping && second.position == 2)
        model.editorCancelRequested()
        #expect(model.stage == .askingAboutSaved && model.savedCount == 1)

        // "Back to the recipe": the same recipe is being edited, with nothing closed or reopened.
        var back = model
        back.returnToEditor()
        #expect(back.stage == .editing(1))

        // "Keep what's saved": the flow closes the editor, and its closing changes nothing more.
        var keep = model
        keep.keepSaved()
        keep.editorClosed()
        #expect(keep.stage == .finished(.keptPartway) && store.recipes.count == 1)

        // "Remove what's saved": the parts screen is back, and the editor's closing leaves it there.
        model.removeSaved(from: store)
        model.editorClosed()
        #expect(model.stage == .parts && model.savedCount == 0 && store.recipes.isEmpty)
        model.editorCancelRequested()
        #expect(model.stage == .parts)
    }

    @Test func aPlanOfOnlyTheDishOpensOneEditorWithNoPosition() async throws {
        let store = Self.store()
        var model = try await Self.model(store)
        model.setOwnRecipe(false, part: 0)
        model.setOwnRecipe(false, part: 1)
        #expect(model.plannedCount == 1)
        model.continueToEditors()
        let only = try Self.saveDueEditor(&model, store: store)
        #expect(only.step.count == 1 && !only.step.showsPosition && only.step.planned.isDish)
        // With every part in the dish, the dish is named after its first part; the editor is where
        // the person renames it.
        #expect(only.step.seed.name == "Chilli oil" && only.step.seed.ingredients.count == 7)
        model.editorClosed()
        #expect(model.stage == .finished(.saved(dishName: "Chilli oil")))
    }

    @Test func onePartAndAPictureWithNoTextStillOfferThePhoto() async throws {
        let store = Self.store()
        // Two pictures: the plate and one recipe slide (owner pick 6A).
        let seed = try await Self.partsSeed(store, slides: [Self.slides[0], Self.slides[2]])
        var model = RecipePartsReviewModel(parts: seed)
        #expect(model.isSinglePart && model.photoCandidates == [0] && model.plannedCount == 1)
        let row = try #require(model.partRows.first)
        #expect(row.title == "Sesame sauce" && !row.canBeOwnRecipe && !row.canJoinWithPartAbove && !row.isOwnRecipe)
        model.choosePhoto(0)
        model.continueToEditors()
        let only = try Self.saveDueEditor(&model, store: store)
        #expect(!only.step.showsPosition && only.step.seed.ingredients.count == 2)
        #expect(only.photo == .fromThePost(Data([0])))
        model.editorClosed()
        #expect(model.stage == .finished(.saved(dishName: "Sesame sauce")))
    }

    @Test func aLinkedRowsRecipeFoodIsMadeAgainAfterItWasDropped() async throws {
        let store = Self.store()
        var model = try await Self.model(store)
        model.continueToEditors()
        let oil = try Self.saveDueEditor(&model, store: store).recipe
        model.editorClosed()
        try Self.saveDueEditor(&model, store: store)
        model.editorClosed()
        let dish = try #require(model.editorStep(in: store))
        let oilRow = try #require(dish.seed.ingredients.first { $0.selectedFoodItemId == oil.id })
        #expect(oilRow.hasResolvedMacros(foodItems: store.foodCatalog.items(ids: [oil.id])))

        // An editor going away brings recipe foods up to date: one no saved recipe uses yet is dropped.
        store.syncRecipeFoods()
        let droppedResolves = oilRow.hasResolvedMacros(foodItems: store.foodCatalog.items(ids: [oil.id]))
        #expect(!droppedResolves, "precondition: the dish is not saved, so nothing uses the oil yet")
        #expect(store.isMissingLinkedRecipeFoods(for: dish.seed))

        store.prepareLinkedRecipeFoods(for: dish.seed)
        #expect(oilRow.hasResolvedMacros(foodItems: store.foodCatalog.items(ids: [oil.id])))
        #expect(!store.isMissingLinkedRecipeFoods(for: dish.seed))
        // A seed with no linked row asks for nothing.
        let plain = try #require(model.save?.plan.recipe(0))
        let unlinked = PastedRecipeSeed(draft: plain.draft, rows: [])
        store.prepareLinkedRecipeFoods(for: unlinked)
        #expect(!store.isMissingLinkedRecipeFoods(for: unlinked))
    }

    // MARK: - Pictures

    @Test func aPickedScreenshotIsReducedAndAPictureDecodesAtABoundedSize() async throws {
        let jpeg = try Self.tinyJPEG()
        let reduced = try #require(SharedRecipePickedPicture.jpeg(from: jpeg))
        #expect(!reduced.isEmpty)
        #expect(await SharedRecipePickedPicture.reduced(Data("not a picture".utf8)) == nil)
        #expect(SharedRecipePickedPicture.jpeg(from: Data()) == nil)

        let image = try #require(RecipePartPicture.decode(reduced, maxPixelSize: RecipePartPicture.thumbnailPixelSize))
        #expect(image.size.width > 0 && image.size.width <= CGFloat(RecipePartPicture.thumbnailPixelSize))
        let none = await RecipePartPicture.image(from: Data([1, 2, 3]), maxPixelSize: 64)
        #expect(none == nil)
    }
}
