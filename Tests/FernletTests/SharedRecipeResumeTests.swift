// SharedRecipeResumeTests.swift
// FernletTests
//
// A share's review stopped partway and opened again (owner pick 2026-12-03): the share is kept, and
// the recipes saved before are not offered again. Reproduced before the fix: a share of several
// recipes whose review was closed by the system after some were saved was read afresh when it was
// opened again, and every recipe was offered again, so the ones saved before were saved twice.
//
// The lists are the look-alikes of `RecipeDishesFixture` (a miso aubergine, a coconut dal, a saffron
// pilaf); the dish in parts is a made-up trout bowl with a dill salt and a lime dressing. Nothing
// here is a creator's own text; AI is off and nothing touches Vision or a network. The share's note
// is a value in memory that also records the order of its calls, and one test keeps it in a real
// inbox in a temporary directory.

import Foundation
import Testing
import AIContext
import AppServices
import FernletDomainModel
@testable import AIProviders
@testable import Fernlet

/// Pins what a share's review starts from when it is opened again after being stopped partway
/// (`SharedRecipeResume`, `SharedRecipeReviewNote`): which rows of a list of recipes open already
/// saved or partly saved and locked, when a noted recipe marks no row, when the opening question is
/// skipped, that a list with nothing left can still be cancelled, which recipes of a dish in parts
/// Continue passes over and how the next editor's rows are bound to them, that a recipe deleted since
/// is offered again, that "Remove what's saved" clears the note, that one list recipe's own recipes
/// are never taken for another's, and the order "write the recipe to disk, then note it".
@MainActor
struct SharedRecipeResumeTests {
    private typealias Fixture = RecipeDishesFixture
    private typealias SavedDish = SharedRecipeReviewNote.SavedDish
    private typealias SavedPart = SharedRecipeReviewNote.SavedPart

    // MARK: - Fixtures

    /// One call a flow made on the share's resume.
    private enum Call: Equatable {
        /// Pending saves were written to disk; with how many recipes the note listed and the recipe
        /// book held at that moment.
        case flush(noted: Int, recipes: Int)
        /// The note was changed.
        case note
    }

    /// A share's note kept in memory, with the calls made on it in order.
    @MainActor
    private final class NoteBook {
        var note = SharedRecipeReviewNote()
        var calls: [Call] = []
        /// The store whose recipe book a flush counts; nil counts none.
        var store: FernletStore?

        init(_ note: SharedRecipeReviewNote = SharedRecipeReviewNote(), store: FernletStore? = nil) {
            self.note = note
            self.store = store
        }

        /// The resume a flow is handed for this note.
        var resume: SharedRecipeResume {
            SharedRecipeResume(
                note: { self.note },
                update: { change in
                    self.calls.append(.note)
                    change(&self.note)
                },
                flush: {
                    let noted = self.note.savedDishes.count + self.note.savedParts.count
                    self.calls.append(.flush(noted: noted, recipes: self.store?.recipes.count ?? 0))
                })
        }
    }

    /// Three recipes and no other picture: each opens the editor alone.
    private static let threeSlides = [Fixture.aubergine, Fixture.dal, Fixture.recipe("Saffron pilaf")]
    /// Two recipes, each after its plate, then a picture no recipe claims: each opens its parts screen.
    private static let platedSlides = [
        Fixture.auberginePlate, Fixture.aubergine, Fixture.dalPlate, Fixture.dal, Fixture.portrait
    ]

    private static func food(_ name: String, protein: Int = 0, carbs: Int = 0, fat: Int = 0) -> FoodItem {
        FoodItem(name: name, servingSize: 100, servingUnit: "g",
                 macros: Macros(protein: protein, carbs: carbs, fat: fat), micronutrients: Micronutrients(),
                 category: "Fixtures", source: .usda, tags: [])
    }

    /// A store whose catalog binds the trout bowl's lines, with AI off.
    private static func partsStore() -> FernletStore {
        let store = makeTestStore(bundledFoodItems: [
            food("Dill", protein: 3, carbs: 7, fat: 1), food("Buttermilk", protein: 3, carbs: 5, fat: 1),
            food("Trout", protein: 20, fat: 6)
        ])
        store.settings.aiStatus = .off
        return store
    }

    /// One part from made-up lines, read by the page reader's line parser.
    private static func part(_ id: Int, _ title: String?, _ lines: [String]) -> RecipePart {
        RecipePart(id: id, title: title, lines: lines.enumerated().map { offset, text in
            RecipePartLine(
                id: id * 100 + offset,
                line: SharedRecipePageReader.ingredientLine(text, languages: InputLanguages([.english])))
        })
    }

    /// A dish in three parts as a share is read: a dill salt, a lime dressing that uses it, and the
    /// trout bowls that use the dressing. Its plan is the salt, the dressing, then the dish.
    private static func partsSeed() -> SharedRecipePartsSeed {
        var reading = RecipePartsReading(parts: [
            part(0, "Dill salt", ["100 g dill"]),
            part(1, "Lime dressing", ["200 g buttermilk", "20 g dill salt"]),
            part(2, "Trout bowls", ["600 g trout", "150 g lime dressing"])
        ])
        reading.links = RecipePartsReader.proposedLinks(for: reading.parts)
        return SharedRecipePartsSeed(reading: reading, pictures: [], source: nil)
    }

    /// Saves the recipe the open editor is on the way the parts flow does: the editor adds it, the
    /// model records it, the share's note is told, and the editor closes.
    @discardableResult
    private static func saveOpenEditor(
        _ model: inout RecipePartsReviewModel, store: FernletStore, resume: SharedRecipeResume?
    ) throws -> RecipeDefinition {
        let step = try #require(model.editorStep(in: store))
        let recipe = store.addRecipe(
            name: step.seed.name, servings: step.seed.servings, notes: step.seed.notes,
            ingredients: step.seed.ingredients, steps: step.seed.steps)
        store.setRecipeMakes(step.seed.makes, forRecipeID: recipe.id)
        model.recordSaved(recipe)
        if let resume, let saved = model.notedPart(for: recipe) { resume.noteSavedPart(saved) }
        model.editorClosed()
        return recipe
    }

    /// Continue on the parts screen, as the parts flow taps it: with what the share's note says was
    /// saved before and the recipe book as it stands.
    @discardableResult
    private static func tapContinue(
        _ model: inout RecipePartsReviewModel, store: FernletStore, resume: SharedRecipeResume
    ) -> Bool {
        model.continueToEditors(savedBefore: resume.savedParts, recipeBook: store.recipes)
    }

    private static func row(_ seed: PastedRecipeSeed, saying original: String) -> ManualRecipeIngredientInput? {
        seed.ingredients.first { seed.rowNotes[$0.id]?.original == original }
    }

    // MARK: - A list of recipes opened again

    @Test func aListReopenedWithOneRecipeSavedBeforeShowsItSavedAndContinueStartsAtTheNext() async throws {
        let store = Fixture.store()
        let seed = try await Fixture.seed(store, slides: Self.threeSlides)
        let note = SharedRecipeReviewNote(savedDishes: [SavedDish(id: 0, name: " miso AUBERGINE ")])
        var model = RecipeDishesReviewModel(seed: seed, savedBefore: note)
        #expect(model.stage == .list && model.savedCount == 1 && model.wasSavedBefore)
        #expect(model.rows.map(\.isSaved) == [true, false, false] && model.rows.map(\.isLocked) == [true, false, false])
        #expect(model.rows.map(\.isTicked) == [true, true, true], "a saved recipe stays ticked, as one saved in this review")
        #expect(model.isAnythingSaved && !model.offersOneDish, "one dish would save the aubergine a second time")
        let didAsk = model.requestOneDish()
        #expect(!didAsk && model.stage == .list)

        // Its row is locked, and Continue passes it over.
        model.setTicked(false, dish: 0)
        #expect(model.rows[0].isTicked && model.nextDishID == 1 && model.canContinue)
        model.continueToChecks()
        let check = try #require(model.check)
        #expect(check.dishID == 1 && check.position == 2 && check.count == 3, "the saved recipe still counts among the ticked")
        #expect(!check.nothingSavedYet, "the next recipe's parts screen must not say that nothing is saved yet")

        // What is saved now is what the note is told: the recipe's place and its name as read.
        #expect(model.savedNote(for: 1) == nil, "not saved yet")
        model.checkFinished(.saved(dishName: "Dal, my way"))
        #expect(model.savedNote(for: 1) == SavedDish(id: 1, name: "Coconut dal"))
        #expect(model.stage == .checking(2))
        model.checkFinished(.saved(dishName: "Saffron pilaf"))
        #expect(model.stage == .finished(.saved) && model.savedCount == 3)

        // Every review opened the first time starts as it always did.
        let fresh = RecipeDishesReviewModel(seed: seed)
        #expect(fresh.savedCount == 0 && !fresh.wasSavedBefore && !fresh.isAnythingSaved && fresh.offersOneDish)
        #expect(fresh.rows.allSatisfy { !$0.isLocked } && fresh.nextDishID == 0)
    }

    @Test func aNotedNameThatDoesNotMatchIsNotMarked() async throws {
        let store = Fixture.store()
        let seed = try await Fixture.seed(store, slides: Self.threeSlides)
        func locked(_ noted: [SavedDish], in seed: SharedRecipeDishesSeed) -> [Bool] {
            RecipeDishesReviewModel(seed: seed, savedBefore: SharedRecipeReviewNote(savedDishes: noted)).rows.map(\.isLocked)
        }

        // The same place under another name is another reading of the share: no row is locked.
        let other = RecipeDishesReviewModel(
            seed: seed, savedBefore: SharedRecipeReviewNote(savedDishes: [SavedDish(id: 0, name: "Charred leeks")]))
        #expect(other.rows.allSatisfy { !$0.isLocked } && other.savedCount == 0 && other.nextDishID == 0)
        #expect(other.isAnythingSaved && !other.offersOneDish, "something of the share is saved all the same")

        // The name at another place, or at a place the list does not have: the one recipe so named.
        #expect(locked([SavedDish(id: 2, name: "Miso aubergine")], in: seed) == [true, false, false])
        #expect(locked([SavedDish(id: 9, name: "coconut dal")], in: seed) == [false, true, false])

        // A name two recipes share marks neither, unless the place says which one.
        let twins = SharedRecipeDishesSeed(
            dishes: [
                SharedRecipeDish(id: 0, parts: seed.dishes[0].parts, proposedPhoto: nil),
                SharedRecipeDish(id: 1, parts: seed.dishes[0].parts, proposedPhoto: nil),
                SharedRecipeDish(id: 2, parts: seed.dishes[1].parts, proposedPhoto: nil)
            ],
            isSure: true, pictures: seed.pictures, lines: seed.lines, source: seed.source)
        #expect(locked([SavedDish(id: 7, name: "Miso aubergine")], in: twins) == [false, false, false])
        #expect(locked([SavedDish(id: 2, name: "Miso aubergine")], in: twins) == [false, false, false])
        #expect(locked([SavedDish(id: 1, name: "Miso aubergine")], in: twins) == [false, true, false])

        // A recipe with no name is known by its place alone, never by having no name.
        let nameless = SharedRecipeDish(
            id: 0, parts: SharedRecipePartsSeed(
                reading: RecipePartsReading(parts: [Self.part(0, nil, ["200 g rice"])]), pictures: [], source: nil),
            proposedPhoto: nil)
        #expect(nameless.name.isEmpty)
        let dishes = [nameless, seed.dishes[1]]
        #expect(RecipeDishesReviewModel.marks(for: [SavedDish(id: 0, name: "")], among: dishes).saved == [0])
        #expect(RecipeDishesReviewModel.marks(for: [SavedDish(id: 5, name: " ")], among: dishes).saved.isEmpty)

        // Names are compared trimmed, without case, and no longer than a note keeps them.
        #expect(SharedRecipeResume.nameKey("  Miso AUBERGINE \n") == "miso aubergine")
        let long = String(repeating: "Rice ", count: 100)
        #expect(SharedRecipeResume.notedName(long).count <= SharedRecipeInbox.maxNotedNameCharacters)
        #expect(SharedRecipeResume.nameKey(SharedRecipeResume.notedName(long)) == SharedRecipeResume.nameKey(long))
    }

    @Test func aPartlySavedRecipeIsLockedAsPartlySaved() async throws {
        let store = Fixture.store()
        let seed = try await Fixture.seed(store, slides: Self.threeSlides)
        let note = SharedRecipeReviewNote(savedDishes: [SavedDish(id: 1, name: "Coconut dal", isPartly: true)])
        var model = RecipeDishesReviewModel(seed: seed, savedBefore: note)
        let row = model.rows[1]
        #expect(row.isPartlySaved && row.isLocked && !row.isSaved && !row.isTicked)
        #expect(model.savedCount == 0 && model.isAnythingSaved && !model.offersOneDish)
        #expect(model.savedNote(for: 1) == SavedDish(id: 1, name: "Coconut dal", isPartly: true))

        // No tick brings it back, and it does not count among the ticked recipes.
        model.setTicked(true, dish: 1)
        #expect(!model.rows[1].isTicked && model.nextDishID == 0)
        model.continueToChecks()
        let first = try #require(model.check)
        #expect(first.dishID == 0 && first.position == 1 && first.count == 2 && !first.nothingSavedYet)
        model.checkFinished(.saved(dishName: "Miso aubergine"))
        #expect(model.stage == .checking(2), "the recipe stopped partway is never checked again")
        model.checkFinished(.saved(dishName: "Saffron pilaf"))
        #expect(model.stage == .finished(.saved))
        #expect(model.rows.map(\.isSaved) == [true, false, true] && model.rows.map(\.isPartlySaved) == [false, true, false])

        // Noted both ways, a recipe is saved.
        let both = RecipeDishesReviewModel(seed: seed, savedBefore: SharedRecipeReviewNote(savedDishes: [
            SavedDish(id: 1, name: "Coconut dal", isPartly: true), SavedDish(id: 1, name: "Coconut dal")
        ]))
        #expect(both.rows[1].isSaved && !both.rows[1].isPartlySaved)
    }

    @Test func theQuestionIsSkippedWhenSomethingWasSavedBefore() async throws {
        let store = Fixture.store()
        let seed = try await Fixture.seed(store, slides: [Fixture.greenSauce, Fixture.honeyCarrots])
        #expect(!seed.isSure)
        #expect(RecipeDishesReviewModel(seed: seed).stage == .asking, "asked the first time")

        // A recipe of the list was saved: "One dish" would read as one dish what is saved as several.
        var saved = RecipeDishesReviewModel(
            seed: seed, savedBefore: SharedRecipeReviewNote(savedDishes: [SavedDish(id: 0, name: "Green sauce")]))
        #expect(saved.stage == .list && !saved.offersOneDish && saved.rows.map(\.isLocked) == [true, false])
        let didAsk = saved.requestOneDish()
        #expect(!didAsk && saved.stage == .list && saved.canContinue)

        // Only a recipe's own recipe was saved (its check was open when the app was closed): the list,
        // with no row locked, so that recipe can be finished.
        var begun = RecipeDishesReviewModel(seed: seed, savedBefore: SharedRecipeReviewNote(savedParts: [
            SavedPart(dish: 1, plannedID: 0, recipeID: UUID(), name: "Glaze")
        ]))
        #expect(begun.stage == .list && begun.isAnythingSaved && !begun.offersOneDish)
        #expect(begun.rows.allSatisfy { !$0.isLocked } && begun.savedCount == 0)
        begun.continueToChecks()
        let begunCheck = try #require(begun.check)
        #expect(!begunCheck.nothingSavedYet, "its parts screen must not say that nothing is saved yet")

        // What was saved while the share was reviewed as ONE dish is not the list's: asked as before.
        let asOneDish = RecipeDishesReviewModel(seed: seed, savedBefore: SharedRecipeReviewNote(savedParts: [
            SavedPart(plannedID: 0, recipeID: UUID(), name: "Green sauce")
        ]))
        #expect(asOneDish.stage == .asking && asOneDish.offersOneDish && !asOneDish.wasSavedBefore)
    }

    @Test func aListWithEveryRecipeSavedBeforeCanOnlyBeCancelled() async throws {
        let store = Fixture.store()
        let seed = try await Fixture.seed(store, slides: Self.threeSlides)
        let note = SharedRecipeReviewNote(savedDishes: [
            SavedDish(id: 0, name: "Miso aubergine"), SavedDish(id: 1, name: "Coconut dal", isPartly: true),
            SavedDish(id: 2, name: "Saffron pilaf")
        ])
        var model = RecipeDishesReviewModel(seed: seed, savedBefore: note)
        #expect(model.stage == .list, "the list still shows")
        #expect(model.rows.count == 3 && model.rows.allSatisfy(\.isLocked) && model.savedCount == 2)
        #expect(!model.canContinue && model.nextDishID == nil && model.check == nil)
        let didContinue = model.continueToChecks()
        #expect(!didContinue && model.stage == .list && model.check == nil, "no check opens on nothing")
        model.setTicked(false, dish: 0)
        model.checkClosed()
        #expect(model.stage == .list && model.rows.allSatisfy(\.isLocked))
        model.cancel()
        #expect(model.stage == .finished(.cancelled))
        #expect(store.recipes.isEmpty, "opening the list again saves nothing")
    }

    // MARK: - A dish in parts opened again

    @Test func aDishReopenedWithItsSauceSavedBeforeOpensTheEditorOnTheDishBoundToTheSauce() throws {
        let store = Self.partsStore()
        let book = NoteBook(store: store)

        // The first review: the salt and the dressing are saved, and the app is closed on the dish.
        var first = RecipePartsReviewModel(parts: Self.partsSeed())
        let didContinue = Self.tapContinue(&first, store: store, resume: book.resume)
        #expect(didContinue && first.stage == .editing(0) && first.savingCount == 3)
        let salt = try Self.saveOpenEditor(&first, store: store, resume: book.resume)
        let dressing = try Self.saveOpenEditor(&first, store: store, resume: book.resume)
        #expect(first.stage == .editing(RecipeLinkPlan.dishID))
        #expect(book.note.savedParts == [
            SavedPart(plannedID: 0, recipeID: salt.id, name: "Dill salt"),
            SavedPart(plannedID: 1, recipeID: dressing.id, name: "Lime dressing")
        ])

        // Opened again, the share is read afresh: Continue goes straight to the dish.
        var again = RecipePartsReviewModel(parts: Self.partsSeed())
        #expect(again.stage == .parts && again.savedCount == 0, "nothing is passed over before Continue")
        let didContinueAgain = Self.tapContinue(&again, store: store, resume: book.resume)
        #expect(didContinueAgain && again.stage == .editing(RecipeLinkPlan.dishID))
        #expect(again.savedCount == 2 && again.savingCount == 3)
        let step = try #require(again.editorStep(in: store))
        #expect(step.planned.isDish && step.position == 3 && step.count == 3 && step.showsPosition)
        #expect(step.asksBeforeStopping, "Cancel asks about the recipes saved before, as about ones saved a moment ago")
        let dressingRow = try #require(Self.row(step.seed, saying: "150 g lime dressing"))
        #expect(dressingRow.selectedFoodItemId == dressing.id && dressingRow.unit == "serving")
        #expect(step.seed.rowNotes[dressingRow.id]?.linkedRecipeName == "Lime dressing")

        // The dish is saved once, and nothing saved before is saved again.
        let dish = try Self.saveOpenEditor(&again, store: store, resume: book.resume)
        #expect(again.stage == .finished(.saved(dishName: "Trout bowls")))
        #expect(Set(store.recipes.map(\.id)) == [salt.id, dressing.id, dish.id])
        #expect(store.recipesUsing(dressing).map(\.id) == [dish.id])
        #expect(book.note.savedParts.map(\.plannedID) == [0, 1, RecipeLinkPlan.dishID])

        // With only the salt saved before, the dressing's editor opens with its salt row bound.
        let other = Self.partsStore()
        let otherBook = NoteBook(store: other)
        var begun = RecipePartsReviewModel(parts: Self.partsSeed())
        Self.tapContinue(&begun, store: other, resume: otherBook.resume)
        let otherSalt = try Self.saveOpenEditor(&begun, store: other, resume: otherBook.resume)
        var resumed = RecipePartsReviewModel(parts: Self.partsSeed())
        Self.tapContinue(&resumed, store: other, resume: otherBook.resume)
        #expect(resumed.stage == .editing(1) && resumed.savedCount == 1)
        let dressingStep = try #require(resumed.editorStep(in: other))
        #expect(dressingStep.position == 2 && dressingStep.count == 3 && dressingStep.asksBeforeStopping)
        let saltRow = try #require(Self.row(dressingStep.seed, saying: "20 g dill salt"))
        #expect(saltRow.selectedFoodItemId == otherSalt.id)

        // Every other caller plans as before: nothing noted, nothing passed over.
        var pasted = RecipePartsReviewModel(parts: Self.partsSeed())
        pasted.continueToEditors()
        #expect(pasted.stage == .editing(0) && pasted.savedCount == 0)
        let pastedStep = try #require(pasted.editorStep(in: other))
        #expect(!pastedStep.asksBeforeStopping)
    }

    @Test func aNotedPartWhoseRecipeWasDeletedIsOfferedAgain() throws {
        let store = Self.partsStore()
        let book = NoteBook(store: store)
        var first = RecipePartsReviewModel(parts: Self.partsSeed())
        Self.tapContinue(&first, store: store, resume: book.resume)
        let salt = try Self.saveOpenEditor(&first, store: store, resume: book.resume)
        #expect(book.note.savedParts.map(\.recipeID) == [salt.id])

        // The person deleted the salt from the recipe book before opening the share again.
        store.deleteRecipe(salt)
        var again = RecipePartsReviewModel(parts: Self.partsSeed())
        Self.tapContinue(&again, store: store, resume: book.resume)
        #expect(again.stage == .editing(0) && again.savedCount == 0, "the salt is offered again")
        let offeredAgain = try #require(again.editorStep(in: store))
        #expect(offeredAgain.planned.id == 0 && !offeredAgain.asksBeforeStopping)
        let saltAgain = try Self.saveOpenEditor(&again, store: store, resume: book.resume)
        #expect(saltAgain.id != salt.id)
        #expect(book.note.savedParts == [SavedPart(plannedID: 0, recipeID: saltAgain.id, name: "Dill salt")],
                "the new save takes the old entry's place")

        // An entry under another name, or for another planned recipe, passes nothing over.
        func firstEditor(noted: [SavedPart]) -> RecipePartsReviewModel.Stage {
            var model = RecipePartsReviewModel(parts: Self.partsSeed())
            model.continueToEditors(savedBefore: noted, recipeBook: store.recipes)
            return model.stage
        }
        #expect(firstEditor(noted: [SavedPart(plannedID: 0, recipeID: saltAgain.id, name: "Chilli salt")]) == .editing(0))
        #expect(firstEditor(noted: [SavedPart(plannedID: 1, recipeID: saltAgain.id, name: "Dill salt")]) == .editing(0))
        #expect(firstEditor(noted: [SavedPart(plannedID: 0, recipeID: UUID(), name: "Dill salt")]) == .editing(0))
        #expect(firstEditor(noted: [SavedPart(plannedID: 0, recipeID: saltAgain.id, name: " dill SALT ")]) == .editing(1))

        // The parts screen's edits change the plan: a part no longer its own recipe is not passed over.
        var rearranged = RecipePartsReviewModel(parts: Self.partsSeed())
        rearranged.setOwnRecipe(false, part: 0)
        #expect(rearranged.plannedCount == 2)
        Self.tapContinue(&rearranged, store: store, resume: book.resume)
        #expect(rearranged.stage == .editing(1) && rearranged.savedCount == 0)
    }

    @Test func aPartRenamedBeforeItWasSavedIsStillKnownWhenTheShareIsReadAfresh() throws {
        let store = Self.partsStore()
        let book = NoteBook(store: store)
        var first = RecipePartsReviewModel(parts: Self.partsSeed())
        first.rename(0, to: "Herb salt")
        Self.tapContinue(&first, store: store, resume: book.resume)
        let salt = try Self.saveOpenEditor(&first, store: store, resume: book.resume)
        #expect(salt.name == "Herb salt")
        #expect(book.note.savedParts.map(\.name) == ["Dill salt"], "the note keeps the name as the share was read")

        // The fresh reading says "Dill salt" again: it is still the recipe saved before.
        var again = RecipePartsReviewModel(parts: Self.partsSeed())
        Self.tapContinue(&again, store: store, resume: book.resume)
        #expect(again.stage == .editing(1) && again.savedCount == 1)
        #expect(store.recipes.count == 1)
    }

    @Test func aDishWithEveryRecipeSavedBeforeFinishesAsSavedWithoutAnEditor() throws {
        let store = Self.partsStore()
        let book = NoteBook(store: store)
        var first = RecipePartsReviewModel(parts: Self.partsSeed())
        Self.tapContinue(&first, store: store, resume: book.resume)
        for _ in 0..<3 { try Self.saveOpenEditor(&first, store: store, resume: book.resume) }
        #expect(first.stage == .finished(.saved(dishName: "Trout bowls")) && store.recipes.count == 3)

        // The app was closed before the share left the inbox: opened again, Continue ends the flow.
        var again = RecipePartsReviewModel(parts: Self.partsSeed())
        let didContinue = Self.tapContinue(&again, store: store, resume: book.resume)
        #expect(didContinue && again.stage == .finished(.saved(dishName: "Trout bowls")))
        #expect(again.editorStep(in: store) == nil, "no editor opens on nothing")
        #expect(again.savedCount == 3 && store.recipes.count == 3)
    }

    @Test func removeWhatIsSavedClearsTheNote() throws {
        let store = Self.partsStore()
        let kept = SavedPart(dish: 4, plannedID: 0, recipeID: UUID(), name: "Another recipe's sauce")
        let book = NoteBook(SharedRecipeReviewNote(savedParts: [kept]), store: store)
        var first = RecipePartsReviewModel(parts: Self.partsSeed())
        Self.tapContinue(&first, store: store, resume: book.resume)
        try Self.saveOpenEditor(&first, store: store, resume: book.resume)
        #expect(book.note.savedParts.count == 2 && store.recipes.count == 1)

        // Opened again: the salt counts as saved, the dressing is saved now, the dish is cancelled.
        var again = RecipePartsReviewModel(parts: Self.partsSeed())
        Self.tapContinue(&again, store: store, resume: book.resume)
        try Self.saveOpenEditor(&again, store: store, resume: book.resume)
        #expect(again.stage == .editing(RecipeLinkPlan.dishID) && store.recipes.count == 2)
        #expect(book.note.savedParts.count == 3)
        again.editorCancelRequested()
        #expect(again.stage == .askingAboutSaved && again.savedCount == 2)

        // "Remove what's saved": both leave the book, and the note, once the removal is on disk.
        book.calls = []
        again.removeSaved(from: store, resume: book.resume)
        #expect(again.stage == .parts && again.savedCount == 0 && store.recipes.isEmpty)
        #expect(book.note.savedParts == [kept], "another list recipe's own recipe is untouched")
        #expect(book.calls == [.flush(noted: 3, recipes: 0), .note], "the recipes are gone before the note forgets them")

        // Continue then offers everything again.
        Self.tapContinue(&again, store: store, resume: book.resume)
        #expect(again.stage == .editing(0) && again.savedCount == 0)

        // With no share, removing is what it always was.
        var pasted = RecipePartsReviewModel(parts: Self.partsSeed())
        pasted.continueToEditors()
        try Self.saveOpenEditor(&pasted, store: store, resume: nil)
        pasted.editorCancelRequested()
        pasted.removeSaved(from: store)
        #expect(pasted.stage == .parts && store.recipes.isEmpty)
    }

    // MARK: - One recipe of a list, in parts

    @Test func aListRecipeKeepsItsOwnSavedRecipesApartFromTheOthers() async throws {
        let store = Fixture.store()
        let seed = try await Fixture.seed(store, slides: Self.platedSlides)
        let book = NoteBook(store: store)

        // The first recipe's parts flow saves its dish, and the app is closed before the list hears.
        var list = RecipeDishesReviewModel(seed: seed, savedBefore: book.note)
        list.continueToChecks()
        let check = try #require(list.check)
        #expect(check.dishID == 0 && !check.opensEditorDirectly && check.nothingSavedYet)
        let scoped = book.resume.scoped(toDish: check.dishID)
        var parts = RecipePartsReviewModel(parts: check.parts, initialPhoto: check.initialPhoto)
        Self.tapContinue(&parts, store: store, resume: scoped)
        let aubergine = try Self.saveOpenEditor(&parts, store: store, resume: scoped)
        #expect(book.note.savedParts == [
            SavedPart(dish: 0, plannedID: RecipeLinkPlan.dishID, recipeID: aubergine.id, name: "Miso aubergine")
        ])
        #expect(book.note.savedDishes.isEmpty)
        #expect(book.resume.savedParts.isEmpty && book.resume.scoped(toDish: 1).savedParts.isEmpty,
                "neither a share that is one dish nor the second recipe takes it for its own")

        // Opened again: the list shows, with no row locked yet, and says something is saved.
        var again = RecipeDishesReviewModel(seed: seed, savedBefore: book.note)
        #expect(again.stage == .list && again.isAnythingSaved && !again.offersOneDish)
        #expect(again.rows.allSatisfy { !$0.isLocked })
        again.continueToChecks()
        let recheck = try #require(again.check)
        #expect(recheck.dishID == 0 && !recheck.nothingSavedYet)

        // The recipe's own flow finds its dish saved and ends as saved; the list notes the recipe.
        let rescoped = book.resume.scoped(toDish: recheck.dishID)
        var reparts = RecipePartsReviewModel(parts: recheck.parts, initialPhoto: recheck.initialPhoto)
        Self.tapContinue(&reparts, store: store, resume: rescoped)
        #expect(reparts.stage == .finished(.saved(dishName: "Miso aubergine")))
        again.checkFinished(.saved(dishName: "Miso aubergine"))
        book.resume.noteSavedDish(try #require(again.savedNote(for: 0)))
        #expect(book.note.savedDishes == [SavedDish(id: 0, name: "Miso aubergine")])
        #expect(book.note.savedParts.isEmpty, "a recipe saved wholly needs its own recipes noted no longer")
        #expect(store.recipes.map(\.id) == [aubergine.id], "saved once")
        #expect(again.stage == .checking(1))

        // The second recipe starts with nothing of its own passed over.
        let second = try #require(again.check)
        var dal = RecipePartsReviewModel(parts: second.parts, initialPhoto: second.initialPhoto)
        Self.tapContinue(&dal, store: store, resume: book.resume.scoped(toDish: second.dishID))
        #expect(dal.stage == .editing(RecipeLinkPlan.dishID) && dal.savedCount == 0)

        // A recipe stopped partway keeps its own recipes in the note, under its place.
        let partly = NoteBook()
        partly.resume.scoped(toDish: 1).noteSavedPart(SavedPart(plannedID: 0, recipeID: UUID(), name: "Glaze"))
        partly.resume.scoped(toDish: 2).noteSavedPart(SavedPart(dish: 9, plannedID: 0, recipeID: UUID(), name: "Crumb"))
        partly.resume.noteSavedDish(SavedDish(id: 1, name: "Honey carrots", isPartly: true))
        #expect(partly.note.savedParts.map(\.dish) == [1, 2], "filed under the resume's recipe, whatever the entry said")
        #expect(partly.note.savedDishes == [SavedDish(id: 1, name: "Honey carrots", isPartly: true)])
        partly.resume.noteSavedDish(SavedDish(id: 1, name: " honey CARROTS "))
        #expect(partly.note.savedDishes == [SavedDish(id: 1, name: "honey CARROTS")], "one entry per place and name")
        #expect(partly.note.savedParts.map(\.dish) == [2])
    }

    // MARK: - Flush, then note

    @Test func aSaveIsWrittenToDiskBeforeTheNoteSaysSo() throws {
        // Each kind of note: the flush comes first, and sees the note as it was.
        let plain = NoteBook()
        plain.resume.noteSavedDish(SavedDish(id: 0, name: "Miso aubergine"))
        #expect(plain.calls == [.flush(noted: 0, recipes: 0), .note])
        plain.resume.noteSavedPart(SavedPart(plannedID: 0, recipeID: UUID(), name: "Glaze"))
        #expect(plain.calls == [.flush(noted: 0, recipes: 0), .note, .flush(noted: 1, recipes: 0), .note])
        let glaze = try #require(plain.note.savedParts.first)
        plain.calls = []
        plain.resume.forgetParts(savedAs: [])
        #expect(plain.calls.isEmpty, "nothing to forget: nothing is written")
        plain.resume.forgetParts(savedAs: [glaze.recipeID])
        #expect(plain.calls == [.flush(noted: 2, recipes: 0), .note] && plain.note.savedParts.isEmpty)
        #expect(plain.note.savedDishes.count == 1, "forgetting a recipe saved from parts leaves the list's recipes")

        // Through the parts flow's steps: each recipe is in the book when its flush runs, and not yet
        // in the note.
        let store = Self.partsStore()
        let book = NoteBook(store: store)
        var model = RecipePartsReviewModel(parts: Self.partsSeed())
        Self.tapContinue(&model, store: store, resume: book.resume)
        #expect(book.calls.isEmpty, "Continue reads the note and writes nothing")
        try Self.saveOpenEditor(&model, store: store, resume: book.resume)
        try Self.saveOpenEditor(&model, store: store, resume: book.resume)
        #expect(book.calls == [
            .flush(noted: 0, recipes: 1), .note, .flush(noted: 1, recipes: 2), .note
        ])

        // The note never grows past its limit: the oldest entry makes room for the newest.
        let full = NoteBook()
        for place in 0...SharedRecipeInbox.maxNotedRecipes {
            full.resume.noteSavedDish(SavedDish(id: place, name: "Recipe \(place)"))
        }
        #expect(full.note.savedDishes.count == SharedRecipeInbox.maxNotedRecipes)
        #expect(full.note.savedDishes.first?.id == 1 && full.note.savedDishes.last?.id == SharedRecipeInbox.maxNotedRecipes)
    }

    @Test func theInboxResumeKeepsTheNoteBesideItsShare() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SharedRecipeResumeTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = SharedRecipeInbox(directory: directory)
        let record = SharedRecipeInboxRecord(urlString: "https://recipes.example.com/two-dinners")
        try inbox.save(record)
        let store = Fixture.store()
        let resume = SharedRecipeResume.inbox(inbox, id: record.id, store: store)
        #expect(resume.dish == nil && resume.note() == SharedRecipeReviewNote())

        let sauce = UUID()
        resume.noteSavedDish(SavedDish(id: 0, name: "Miso aubergine"))
        resume.scoped(toDish: 1).noteSavedPart(SavedPart(plannedID: 0, recipeID: sauce, name: "Glaze"))
        let kept = inbox.reviewNote(for: record.id)
        #expect(kept.savedDishes == [SavedDish(id: 0, name: "Miso aubergine")])
        #expect(kept.savedParts == [SavedPart(dish: 1, plannedID: 0, recipeID: sauce, name: "Glaze")])
        #expect(resume.note() == kept && resume.scoped(toDish: 1).savedParts == kept.savedParts)
        #expect(resume.savedParts.isEmpty)

        // The note leaves with the share, and nothing is noted for a share that is gone.
        inbox.remove(record.id)
        resume.noteSavedDish(SavedDish(id: 1, name: "Coconut dal"))
        #expect(resume.note() == SharedRecipeReviewNote())
        #expect(((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).isEmpty)
    }
}
