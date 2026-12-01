// SharedRecipePartsTests.swift
// FernletTests
//
// A recipe in several pictures (owner picks 2026-11-30, build spec lane 3a): what the app does below
// the screens. Several pictures, or text with part headings, read as parts; one picture still reads
// as one recipe, now cleaned of screen clutter with its wrapped lines joined (one recipe that came
// with a picture holding no text opens the parts screen, which offers that picture as its photo); and the linked save
// builds one editor seed per planned recipe, with the rows that use a sub-recipe saved a moment ago
// bound to it by the right share of what it makes.
//
// Every slide and caption here is a look-alike written for these tests (a trout bowl with a herb oil
// and a lime buttermilk), never a creator's own text. The photo reading is injected as made-up lines
// on made-up boxes, so nothing touches Vision or a network; AI is off.

import CoreGraphics
import Foundation
import Testing
import AIContext
import AppServices
import FernletDomainModel
import FoodCatalog
@testable import AIProviders
@testable import Fernlet

/// Made-up recognized lines for tests that stand in for the photo reading.
enum RecognizedLinesFixture {
    /// `text`'s lines stacked top to bottom at one size, far enough apart that none reads as a
    /// wrapped continuation of the one above: a picture whose text is exactly these lines.
    static func stacked(_ text: String) -> [RecognizedTextLine] {
        text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().map { index, line in
            RecognizedTextLine(
                text: String(line), minX: 0.08, minY: 0.05 + Double(index) * 0.045,
                width: min(Double(max(line.count, 1)) * 0.012, 0.84), height: 0.02)
        }
    }
}

@MainActor
struct SharedRecipePartsTests {
    /// A quota store with nothing recorded, for a gate whose AI is off anyway.
    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    /// Collects the progress a reading reports.
    private final class ProgressLog {
        var seen: [SharedRecipeReadProgress] = []
    }

    // MARK: - Fixtures

    private static func food(_ name: String, protein: Int = 0, carbs: Int = 0, fat: Int = 0) -> FoodItem {
        FoodItem(name: name, servingSize: 100, servingUnit: "g",
                 macros: Macros(protein: protein, carbs: carbs, fat: fat), micronutrients: Micronutrients(),
                 category: "Fixtures", source: .usda, tags: [])
    }

    /// The foods the look-alike's lines bind, each per 100 g.
    private static let pantry: [FoodItem] = [
        food("Dill", protein: 3, carbs: 7, fat: 1), food("Rapeseed oil", fat: 100),
        food("Buttermilk", protein: 3, carbs: 5, fat: 1), food("Lime", carbs: 10),
        food("Trout", protein: 20, fat: 6)
    ]

    private static func store() -> FernletStore {
        let store = makeTestStore(bundledFoodItems: pantry)
        store.settings.aiStatus = .off
        return store
    }

    /// A reader on `store`'s catalog with AI off, whose photo reading answers each picture (one byte:
    /// its index) with that picture's lines.
    private static func reader(_ store: FernletStore, pictures: [[RecognizedTextLine]] = []) -> SharedRecipeReader {
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(
            AIDeviceCapability(onDeviceFoundationModels: false)))
        return SharedRecipeReader(
            catalog: store.foodCatalog, aiEnabled: false,
            gate: FernletAIGate(router: router, quotaStore: NoQuota(), intent: .off),
            fetchPage: { _ in throw RecipeWebImportError.fetchFailed },
            recognizeLines: { data in
                guard let index = data.first.map(Int.init), pictures.indices.contains(index) else { return [] }
                return pictures[index]
            },
            postReader: .offline())
    }

    private static func photos(_ count: Int) -> [Data] {
        (0..<count).map { Data([UInt8($0)]) }
    }

    /// Four pictures: the plated dish (no text), a herb oil that makes a litre, a lime buttermilk, and
    /// the bowl that uses 90 ml of the oil and nearly all of the buttermilk.
    private static let slides: [[RecognizedTextLine]] = [
        [],
        RecognizedLinesFixture.stacked("""
        Herb oil
        Makes about 1 litre
        300 g dill
        700 g rapeseed oil
        Blitz the dill with the oil, then strain it.
        """),
        RecognizedLinesFixture.stacked("""
        Lime buttermilk
        480 g buttermilk
        20 g lime
        Whisk the two together and keep it cold.
        """),
        RecognizedLinesFixture.stacked("""
        Trout bowls
        Serves 4
        600 g trout
        450 g prepared buttermilk sauce
        90 ml dill oil
        Dice the trout and dress it at the table.
        """)
    ]

    private static let link = URL(string: "https://www.instagram.com/p/Cabc/")

    /// The look-alike read through the reader: the parts screen's seed.
    private static func partsSeed(_ store: FernletStore) async throws -> SharedRecipePartsSeed {
        let reading = await reader(store, pictures: slides)
            .read(photos: photos(slides.count), source: SharedRecipeSource(url: link))
        guard case .parts(let seed) = reading else {
            throw FixtureError.notParts
        }
        return seed
    }

    /// The fixture did not read as parts.
    private enum FixtureError: Error { case notParts }

    /// Saves one planned recipe the way its editor does: add the seed's rows, then its Makes.
    @discardableResult
    private static func saveAsTheEditorDoes(
        _ planned: PlannedRecipe, in save: inout LinkedRecipeSave, store: FernletStore,
        servings: Int? = nil, makes: RecipeYield? = nil, extraRows: [ManualRecipeIngredientInput] = []
    ) -> (seed: PastedRecipeSeed, recipe: RecipeDefinition) {
        let seed = store.recipeSeed(for: planned, in: save)
        let recipe = store.addRecipe(
            name: seed.name, servings: servings ?? seed.servings, notes: seed.notes,
            ingredients: seed.ingredients + extraRows, steps: seed.steps)
        store.setRecipeMakes(makes ?? seed.makes, forRecipeID: recipe.id)
        save.recordSaved(recipe, for: planned.id)
        return (seed, recipe)
    }

    private static func row(_ seed: PastedRecipeSeed, saying original: String) -> ManualRecipeIngredientInput? {
        seed.ingredients.first { seed.rowNotes[$0.id]?.original == original }
    }

    // MARK: - What pictures and text read as

    @Test func severalPicturesReadAsPartsWithTheirPicturesAndProgress() async throws {
        let store = Self.store()
        let log = ProgressLog()
        let reading = await Self.reader(store, pictures: Self.slides).read(
            photos: Self.photos(4), source: SharedRecipeSource(url: Self.link),
            progress: { log.seen.append($0) })
        guard case .parts(let seed) = reading else {
            Issue.record("four pictures with three recipes among them read as parts")
            return
        }
        #expect(seed.pictures == Self.photos(4))
        #expect(seed.source?.url == Self.link)
        #expect(seed.reading.parts.map(\.title) == ["Herb oil", "Lime buttermilk", "Trout bowls"])
        #expect(seed.reading.parts.map(\.pictureIndexes) == [[1], [2], [3]])
        #expect(seed.reading.textlessPictures == [0], "the plated dish is offered as the recipe's photo")
        #expect(seed.reading.links.count == 2)
        #expect(seed.reading.dishName == "Trout bowls" && seed.reading.servings == 4)
        #expect(log.seen.filter { $0.stage == .recognizingText }.map(\.picture) == [1, 2, 3, 4])
        #expect(log.seen.filter { $0.stage == .readingRecipe }.map(\.picture) == [1, 2, 3, 4])
        let everyCountIsFour = log.seen.filter { $0.count != 4 }.isEmpty
        #expect(everyCountIsFour)
    }

    @Test func aRecordsPicturesAreAllRead() async {
        let store = Self.store()
        let record = SharedRecipeInboxRecord(urlString: "https://www.instagram.com/p/Cabc/?igsh=x", photoFileName: "x.jpg")
        let reading = await Self.reader(store, pictures: Self.slides).read(record, photos: Self.photos(4))
        guard case .parts(let seed) = reading else {
            Issue.record("a record's four pictures read as parts")
            return
        }
        #expect(seed.reading.parts.count == 3)
        #expect(seed.source?.url?.absoluteString == "https://www.instagram.com/p/Cabc/", "the link is kept, cleaned")
    }

    @Test func onePictureOrOnePartStillReadsAsOneRecipe() async throws {
        let store = Self.store()
        let source = SharedRecipeSource()
        // One picture: the editor's seed, as before.
        let one = await Self.reader(store, pictures: [Self.slides[2]]).read(photos: Self.photos(1), source: source)
        guard case .recipe(let seed) = one else {
            Issue.record("one picture reads as one recipe")
            return
        }
        #expect(seed.name == "Lime buttermilk" && seed.ingredients.count == 2 && seed.steps.count == 1)
        #expect(seed.makes == nil && !seed.makesIsProposed)

        // Two pictures that both hold recipe text, the second only steps: one part, so one recipe.
        let steps = RecognizedLinesFixture.stacked("""
        Whisk it again once it has rested.
        Chill it for an hour before you serve it.
        """)
        let two = await Self.reader(store, pictures: [Self.slides[2], steps])
            .read(photos: Self.photos(2), source: source)
        guard case .recipe(let onePart) = two else {
            Issue.record("a recipe slide and its steps slide read as one recipe")
            return
        }
        #expect(onePart.name == "Lime buttermilk" && onePart.ingredients.count == 2)
        #expect(onePart.steps.count >= 2, "the second picture's steps follow the first's")
    }

    /// Owner pick 6A holds for one recipe too: the plate that came with it is still offered as its
    /// photo, so the reading opens the parts screen on its one part.
    @Test func onePartWithAPictureThatHasNoTextOpensThePartsScreenForItsPhoto() async throws {
        let store = Self.store()
        let reading = await Self.reader(store, pictures: [Self.slides[0], Self.slides[2]])
            .read(photos: Self.photos(2), source: SharedRecipeSource(url: Self.link))
        guard case .parts(let seed) = reading else {
            Issue.record("a photo and one recipe slide read as one part with a photo to offer")
            return
        }
        #expect(seed.reading.parts.map(\.title) == ["Lime buttermilk"])
        #expect(seed.reading.textlessPictures == [0] && seed.pictures == Self.photos(2))
        #expect(seed.reading.links.isEmpty && seed.source?.url == Self.link)
        // Nothing is its own recipe: the plan is the one dish, the recipe as one picture reads it.
        let save = LinkedRecipeSave(parts: seed)
        #expect(save.count == 1 && save.next?.isDish == true)
        let flat = try #require(store.flatRecipeSeed(for: seed))
        #expect(flat.name == "Lime buttermilk" && flat.ingredients.count == 2 && flat.makes == nil)
    }

    @Test func picturesWithNothingToReadSayWhy() async {
        let store = Self.store()
        let source = SharedRecipeSource()
        func gap(_ pictures: [[RecognizedTextLine]]) async -> SharedRecipeGap? {
            let reading = await Self.reader(store, pictures: pictures)
                .read(photos: Self.photos(pictures.count), source: source)
            if case .gap(let gap, _) = reading { return gap }
            return nil
        }
        #expect(await gap([[], []]) == .noTextInPhoto)
        #expect(await gap([]) == .noTextInPhoto)
        #expect(await gap([[]]) == .noTextInPhoto)
        let chatter = RecognizedLinesFixture.stacked("What a week\nDinner was lovely")
        #expect(await gap([chatter, chatter]) == .noIngredients, "text, but no ingredient in it")
    }

    /// A screenshot with phone and app furniture around a recipe whose first ingredient wraps.
    private static let screenshot: [RecognizedTextLine] = {
        func line(_ text: String, y: Double, x: Double = 0.08, height: Double = 0.03) -> RecognizedTextLine {
            RecognizedTextLine(text: text, minX: x, minY: y, width: Double(text.count) * 0.021 * (height / 0.03), height: height)
        }
        return [
            line("9:41", y: 0.02, x: 0.06, height: 0.018),
            line("@fennel.and.salt", y: 0.09, height: 0.02),
            line("2/5", y: 0.14, x: 0.86, height: 0.02),
            line("Trout bowls", y: 0.20, height: 0.05),
            line("600g skinless, boneless trout fillet", y: 0.30),
            line("suitable for eating raw", y: 0.34),
            line("20 g lime", y: 0.38),
            line("Dice the trout and dress it with the lime", y: 0.46),
            line("just before it goes to the table.", y: 0.50),
            line("3,018 likes", y: 0.90, height: 0.02),
            line("Add a comment...", y: 0.96, height: 0.02)
        ]
    }()

    @Test func oneScreenshotLosesItsClutterAndJoinsItsWrappedLines() async throws {
        let store = Self.store()
        let reading = await Self.reader(store, pictures: [Self.screenshot])
            .read(photos: Self.photos(1), source: SharedRecipeSource())
        guard case .recipe(let seed) = reading else {
            Issue.record("a screenshot of one recipe reads as one recipe")
            return
        }
        #expect(seed.name == "Trout bowls")
        #expect(seed.ingredients.count == 2, "the wrapped line is one ingredient; the furniture is none")
        #expect(seed.steps.map(\.text) == ["Dice the trout and dress it with the lime just before it goes to the table."])
        // The food is the trout: not the descriptor before the first comma, and not what it suits.
        let trout = try #require(seed.ingredients.first)
        let name = trout.name.lowercased()
        #expect(name.contains("trout") && !name.contains("skinless") && !name.contains("suitable"), "the first row is \(trout.name)")
        #expect(trout.quantity == 600 && trout.unit == "g")
    }

    @Test func visionsBottomLeftBoxBecomesATopLeftLine() async {
        let line = SharedRecipeTextRecognizer.line("2 tbsp capers", visionBox: CGRect(x: 0.1, y: 0.7, width: 0.5, height: 0.05))
        #expect(line.text == "2 tbsp capers")
        #expect(abs(line.minX - 0.1) < 1e-9 && abs(line.minY - 0.25) < 1e-9, "a box near Vision's top sits near the picture's top")
        #expect(abs(line.width - 0.5) < 1e-9 && abs(line.height - 0.05) < 1e-9)
        #expect(await SharedRecipeTextRecognizer.lines(in: Data("not a picture".utf8)).isEmpty)
    }

    private static let headedCaption = """
    Trout bowls
    Serves 4

    For the herb oil:
    300 g dill
    700 g rapeseed oil

    For the bowls:
    600 g trout
    90 g of the herb oil

    Method:
    1. Blitz and strain the oil.
    2. Dice the trout and dress it.
    """

    @Test func textWithPartHeadingsReadsAsPartsAndPlainTextDoesNot() async throws {
        let store = Self.store()
        let source = SharedRecipeSource(url: Self.link)
        let shared = await Self.reader(store).read(text: Self.headedCaption, source: source)
        guard case .parts(let seed) = shared else {
            Issue.record("a caption with part headings reads as parts")
            return
        }
        #expect(seed.pictures.isEmpty && seed.source?.url == Self.link)
        #expect(seed.reading.parts.map(\.title) == ["Herb oil", "Bowls"])
        #expect(seed.reading.dishName == "Trout bowls" && seed.reading.links.count == 1)

        // The same text as a share's caption, through the record.
        let record = SharedRecipeInboxRecord(urlString: "https://www.instagram.com/p/Cabc/", text: Self.headedCaption)
        #expect(Self.isParts(await Self.reader(store).read(record, photos: [])))

        // Pasted inside the app (Import recipe): the same parts, with no source.
        guard case .parts(let pasted) = await store.pastedRecipeReading(from: Self.headedCaption) else {
            Issue.record("pasted text with part headings reads as parts")
            return
        }
        #expect(pasted.source == nil && pasted.pictures.isEmpty && pasted.reading.parts.count == 2)

        // Text with no part headings is one recipe, and text with no ingredient is nothing.
        let plain = "Lime buttermilk\n480 g buttermilk\n20 g lime\nWhisk."
        guard case .recipe(let one) = await store.pastedRecipeReading(from: plain) else {
            Issue.record("plain pasted text reads as one recipe")
            return
        }
        #expect(one.name == "Lime buttermilk" && one.shared == nil)
        let nothing = await store.pastedRecipeReading(from: "Just a nice bowl")
        #expect(nothing == nil)
        #expect(!Self.isParts(await Self.reader(store).read(text: plain, source: source)))
    }

    private static func isParts(_ reading: SharedRecipeReading) -> Bool {
        if case .parts = reading { return true }
        return false
    }

    // MARK: - The linked save

    @Test func theSaveWalksThePlanSubRecipesFirst() async throws {
        let store = Self.store()
        var save = LinkedRecipeSave(parts: try await Self.partsSeed(store))
        #expect(save.count == 3 && save.nextPosition == 1 && !save.isFinished)
        #expect(save.plan.recipes.map(\.draft.name) == ["Herb oil", "Lime buttermilk", "Trout bowls"])
        #expect(save.plan.recipes.map { save.plan.levelsAbove($0.id) } == [1, 1, 0])
        var opened: [String] = []
        for _ in 0..<save.count {
            let next = try #require(save.next)
            opened.append(next.draft.name)
            Self.saveAsTheEditorDoes(next, in: &save, store: store)
        }
        #expect(opened == ["Herb oil", "Lime buttermilk", "Trout bowls"])
        #expect(save.isFinished && save.next == nil && save.nextPosition == nil)
        #expect(store.recipes.count == 3)
        // A recipe the plan does not hold is not recorded.
        save.recordSaved(try #require(store.recipes.first), for: 99)
        #expect(save.saved.count == 3)
    }

    @Test func theDishRowsAreBoundToTheSavedSubRecipesByTheRightShare() async throws {
        let store = Self.store()
        var save = LinkedRecipeSave(parts: try await Self.partsSeed(store))
        let oilPlanned = try #require(save.plan.recipe(0))
        let saucePlanned = try #require(save.plan.recipe(1))
        let (oilSeed, oil) = Self.saveAsTheEditorDoes(oilPlanned, in: &save, store: store)
        let (sauceSeed, sauce) = Self.saveAsTheEditorDoes(saucePlanned, in: &save, store: store)

        // The Makes a seed carries reaches the saved recipe, marked to check on the way.
        #expect(oilSeed.makes == RecipeYield(quantity: 1, unit: "l") && oilSeed.makesIsProposed)
        #expect(sauceSeed.makes == RecipeYield(quantity: 450, unit: "g") && sauceSeed.makesIsProposed)
        #expect(store.recipes.first { $0.id == oil.id }?.makes == RecipeYield(quantity: 1, unit: "l"))
        #expect(store.recipes.first { $0.id == sauce.id }?.makes == RecipeYield(quantity: 450, unit: "g"))

        let dishPlanned = try #require(save.next)
        #expect(dishPlanned.isDish)
        let dishSeed = store.recipeSeed(for: dishPlanned, in: save)
        #expect(dishSeed.makes == nil && !dishSeed.makesIsProposed)
        #expect(dishSeed.ingredients.count == 3)

        // 90 ml of a recipe that makes a litre in one serving: 0.09 of its servings.
        let oilRow = try #require(Self.row(dishSeed, saying: "90 ml dill oil"))
        #expect(oilRow.selectedFoodItemId == oil.id && oilRow.name == "Herb oil" && oilRow.unit == "serving")
        #expect(abs(oilRow.quantity - 0.09) < 1e-9)
        let oilNote = try #require(dishSeed.rowNotes[oilRow.id])
        #expect(oilNote.linkedRecipeName == "Herb oil" && oilNote.isLinkToCheck, "named differently: a link to check")
        #expect(oilNote.applies(to: oilRow) && oilNote.isShared && !oilNote.isUnmatched)

        // About all of the buttermilk: the whole batch, every serving of it.
        let sauceRow = try #require(Self.row(dishSeed, saying: "450 g prepared buttermilk sauce"))
        #expect(sauceRow.selectedFoodItemId == sauce.id && sauceRow.quantity == Double(sauce.servings))
        let sauceNote = try #require(dishSeed.rowNotes[sauceRow.id])
        #expect(sauceNote.linkedRecipeName == "Lime buttermilk" && !sauceNote.isLinkToCheck && sauceNote.match == .confident)

        // The saved dish counts that share of the oil, not the whole batch.
        let dish = store.addRecipe(name: dishSeed.name, servings: dishSeed.servings, notes: dishSeed.notes,
                                   ingredients: dishSeed.ingredients, steps: dishSeed.steps)
        let oilFat = Double(store.macroTotals(for: oil).fat)
        let sauceFat = Double(store.macroTotals(for: sauce).fat)
        #expect(oilFat > 690, "precondition: the oil's whole batch is nearly all fat")
        let dishFat = Double(store.macroTotals(for: dish).fat)
        #expect(abs(dishFat - (36 + sauceFat + 0.09 * oilFat)) <= 2, "the dish's fat is \(dishFat)")
        #expect(store.linesWithoutNutrition(in: dish) == 0)
        #expect(store.recipesUsing(oil).map(\.id) == [dish.id])
    }

    @Test func theSavedRecipesOwnServingsAndMakesDecideTheShare() async throws {
        let store = Self.store()
        var save = LinkedRecipeSave(parts: try await Self.partsSeed(store))
        // In the oil's editor the person said it serves 4 and makes 900 ml.
        Self.saveAsTheEditorDoes(try #require(save.plan.recipe(0)), in: &save, store: store,
                                 servings: 4, makes: RecipeYield(quantity: 900, unit: "ml"))
        // In the sauce's editor they said it serves 2.
        Self.saveAsTheEditorDoes(try #require(save.plan.recipe(1)), in: &save, store: store, servings: 2)
        let dishSeed = store.recipeSeed(for: try #require(save.next), in: save)
        let oilRow = try #require(Self.row(dishSeed, saying: "90 ml dill oil"))
        #expect(abs(oilRow.quantity - 0.4) < 1e-9, "4 servings × 90 ml ÷ 900 ml")
        let sauceRow = try #require(Self.row(dishSeed, saying: "450 g prepared buttermilk sauce"))
        #expect(sauceRow.quantity == 2, "the whole batch is all of its servings as saved")

        // An amount that cannot be measured against what the recipe makes falls back to the whole
        // batch, and says to check.
        #expect(FernletStore.measures(nil, against: nil))
        #expect(FernletStore.measures(RecipeYield(quantity: 90, unit: "ml"), against: RecipeYield(quantity: 1, unit: "l")))
        #expect(!FernletStore.measures(RecipeYield(quantity: 90, unit: "ml"), against: RecipeYield(quantity: 900, unit: "g")))
        #expect(!FernletStore.measures(RecipeYield(quantity: 90, unit: "ml"), against: nil))
    }

    @Test func aLineInSpoonfulsTakesItsShareOfARecipeWrittenInMillilitres() async throws {
        // The owner's simulator check, 2026-11-30: the oil is written in millilitres and the dish
        // takes two tablespoons of it. Makes opened as "16.91 Tablespoons".
        let oilFood = FoodItem(name: "Sunflower oil", servingSize: 100, servingUnit: "ml",
                               macros: Macros(protein: 0, carbs: 0, fat: 92), micronutrients: Micronutrients(),
                               category: "Fixtures", source: .usda, tags: [])
        let store = makeTestStore(bundledFoodItems: Self.pantry + [oilFood])
        store.settings.aiStatus = .off
        let caption = """
        Trout bowls

        For the chilli oil:
        250 ml sunflower oil
        30 g dill

        For the bowls:
        600 g trout
        2 tbsp chilli oil
        """
        guard case .parts(let parts) = await Self.reader(store).read(text: caption, source: SharedRecipeSource()) else {
            Issue.record("a caption with part headings reads as parts")
            return
        }
        var save = LinkedRecipeSave(parts: parts)
        let (oilSeed, oil) = Self.saveAsTheEditorDoes(try #require(save.plan.recipe(0)), in: &save, store: store)
        #expect(oilSeed.name == "Chilli oil")
        #expect(oilSeed.makes == RecipeYield(quantity: 250, unit: "ml") && oilSeed.makesIsProposed, "its own unit, a whole figure")

        let dishSeed = store.recipeSeed(for: try #require(save.next), in: save)
        let row = try #require(Self.row(dishSeed, saying: "2 tbsp chilli oil"))
        #expect(row.selectedFoodItemId == oil.id && row.unit == "serving")
        #expect(abs(row.quantity - 2 * 14.7868 / 250) < 1e-6, "two tablespoons of 250 ml")
        #expect(dishSeed.rowNotes[row.id]?.linkedRecipeName == "Chilli oil")

        // The collapsed row reads that share in the unit of Makes ("30 ml"), not "0.12 serving".
        let saved = try #require(store.recipes.first { $0.id == oil.id })
        let shown = try #require(RecipeMakesText.madeAmount(forServings: row.quantity, of: saved))
        #expect(shown.unit == .milliliter && shown.quantity == 30)

        // The saved dish counts two tablespoons of the oil's fat, not the whole batch.
        let dish = store.addRecipe(name: dishSeed.name, servings: dishSeed.servings, notes: dishSeed.notes,
                                   ingredients: dishSeed.ingredients, steps: dishSeed.steps)
        let oilFat = Double(store.macroTotals(for: oil).fat)
        #expect(oilFat > 200, "precondition: 250 ml of oil is the batch")
        let dishFat = Double(store.macroTotals(for: dish).fat)
        #expect(abs(dishFat - (36 + 2 * 14.7868 / 250 * oilFat)) <= 2, "the dish's fat is \(dishFat)")
    }

    @Test func aPartMadeItsOwnRecipeWithNoLinkingLineIsUsedWhole() async throws {
        let store = Self.store()
        var parts = try await Self.partsSeed(store)
        let oilLine = try #require(parts.reading.parts[2].lines.first { $0.line.original == "90 ml dill oil" })
        parts.reading.setLink(on: false, line: oilLine.id)
        parts.reading.setRole(.ownRecipe, part: 0)
        var save = LinkedRecipeSave(parts: parts)
        let oilPlanned = try #require(save.plan.recipe(0))
        let (oilSeed, oil) = Self.saveAsTheEditorDoes(oilPlanned, in: &save, store: store, servings: 3)
        #expect(oilSeed.makes == RecipeYield(quantity: 1, unit: "l"), "what the slide states")
        Self.saveAsTheEditorDoes(try #require(save.plan.recipe(1)), in: &save, store: store)

        let dishSeed = store.recipeSeed(for: try #require(save.next), in: save)
        #expect(dishSeed.ingredients.count == 4, "the dish's three lines, then the oil's own row")
        let whole = try #require(dishSeed.ingredients.last)
        #expect(whole.selectedFoodItemId == oil.id && whole.name == "Herb oil")
        #expect(whole.quantity == 3 && whole.unit == "serving", "all of its servings")
        let note = try #require(dishSeed.rowNotes[whole.id])
        #expect(note.linkedRecipeName == "Herb oil" && note.original.isEmpty && !note.isLinkToCheck)
        // The line whose link was turned off is an ordinary line again.
        let boundToTheOil = dishSeed.ingredients.filter { $0.selectedFoodItemId == oil.id }
        #expect(boundToTheOil.count == 1)
    }

    @Test func aLinkRefusedByTheNestingRulesOrNotSavedStaysUnmatched() async throws {
        let store = Self.store()
        // Two recipes of the person's own, one inside the other.
        let base = store.addRecipe(name: "Base", servings: 1, ingredients: [
            ManualRecipeIngredientInput(name: "Stock", quantity: 100, unit: "g", protein: 1, carbs: 1, fat: 1)])
        let baseFood = try #require(store.prepareRecipeFood(for: base))
        let middle = store.addRecipe(name: "Middle", servings: 1, ingredients: [
            ManualRecipeIngredientInput(name: baseFood.name, selectedFoodItemId: baseFood.id, quantity: 1, unit: "serving")])
        let middleFood = try #require(store.prepareRecipeFood(for: middle))

        var save = LinkedRecipeSave(parts: try await Self.partsSeed(store))
        // In the oil's editor the person added "Middle": the oil is now three recipes deep.
        Self.saveAsTheEditorDoes(try #require(save.plan.recipe(0)), in: &save, store: store, extraRows: [
            ManualRecipeIngredientInput(name: middleFood.name, selectedFoodItemId: middleFood.id, quantity: 1, unit: "serving")])
        // The sauce is not saved at all.
        let dishPlanned = try #require(save.plan.dish)
        let dishSeed = store.recipeSeed(for: dishPlanned, in: save)

        let oilRow = try #require(Self.row(dishSeed, saying: "90 ml dill oil"))
        #expect(oilRow.selectedFoodItemId == nil, "a dish over three levels would be four deep")
        #expect(oilRow.name == "dill oil" && oilRow.quantity == 90 && oilRow.unit == "ml", "its amount is kept")
        let oilNote = try #require(dishSeed.rowNotes[oilRow.id])
        #expect(oilNote.isUnmatched && oilNote.linkedRecipeName == nil && oilNote.applies(to: oilRow))

        let sauceRow = try #require(Self.row(dishSeed, saying: "450 g prepared buttermilk sauce"))
        #expect(sauceRow.selectedFoodItemId == nil && sauceRow.quantity == 450 && sauceRow.unit == "g")
        #expect(dishSeed.rowNotes[sauceRow.id]?.isUnmatched == true)
        #expect(dishSeed.firstUnmatchedRowID == sauceRow.id, "the editor opens on the first row to pick a food for")
    }

    /// One part from made-up lines, read by the page reader's line parser.
    private static func part(_ id: Int, _ title: String, _ lines: [String]) -> RecipePart {
        RecipePart(id: id, title: title, lines: lines.enumerated().map { offset, text in
            RecipePartLine(id: id * 100 + offset, line: SharedRecipePageReader.ingredientLine(text, languages: InputLanguages([.english])))
        })
    }

    @Test func aSubRecipeThatUsesAnotherIsBoundThreeLevelsDeep() throws {
        let store = Self.store()
        var reading = RecipePartsReading(parts: [
            Self.part(0, "Dill salt", ["100 g dill"]),
            Self.part(1, "Lime dressing", ["200 g buttermilk", "20 g dill salt"]),
            Self.part(2, "Trout bowls", ["600 g trout", "150 g lime dressing"])
        ])
        reading.links = RecipePartsReader.proposedLinks(for: reading.parts)
        #expect(reading.links.count == 2)
        var save = LinkedRecipeSave(plan: reading.plan(), source: nil)
        #expect(save.plan.recipes.map(\.id) == [0, 1, RecipeLinkPlan.dishID])
        #expect(save.plan.recipes.map { save.plan.levelsAbove($0.id) } == [2, 1, 0])

        let (_, salt) = Self.saveAsTheEditorDoes(try #require(save.next), in: &save, store: store)
        let (dressingSeed, dressing) = Self.saveAsTheEditorDoes(try #require(save.next), in: &save, store: store)
        let saltRow = try #require(Self.row(dressingSeed, saying: "20 g dill salt"))
        #expect(saltRow.selectedFoodItemId == salt.id, "dish → dressing → salt is three levels: allowed")
        #expect(dressingSeed.rowNotes[saltRow.id]?.isShared == false, "pasted in the app: no share to name")
        #expect(dressingSeed.shared == nil)

        let dishSeed = store.recipeSeed(for: try #require(save.next), in: save)
        let dressingRow = try #require(Self.row(dishSeed, saying: "150 g lime dressing"))
        #expect(dressingRow.selectedFoodItemId == dressing.id)
    }

    @Test func onlyTheDishKeepsTheSharesLink() async throws {
        let store = Self.store()
        var save = LinkedRecipeSave(parts: try await Self.partsSeed(store))
        let link = try #require(Self.link).absoluteString
        let (oilSeed, _) = Self.saveAsTheEditorDoes(try #require(save.next), in: &save, store: store)
        #expect(!oilSeed.notes.contains(link) && oilSeed.shared?.url == nil && oilSeed.shared?.imageURL == nil)
        #expect(PastedReadNote(seed: oilSeed)?.sourceHost == nil)
        Self.saveAsTheEditorDoes(try #require(save.next), in: &save, store: store)
        let (dishSeed, dish) = Self.saveAsTheEditorDoes(try #require(save.next), in: &save, store: store)
        #expect(dishSeed.notes.contains(link) && dishSeed.shared?.url == Self.link)
        #expect(PastedReadNote(seed: dishSeed)?.sourceHost == "instagram.com")
        #expect(store.recipes.first { $0.id == dish.id }?.notes.contains(link) == true)
        let subNotes = store.recipes.filter { $0.id != dish.id }.map(\.notes)
        let noSubKeepsIt = subNotes.filter { $0.contains(link) }.isEmpty
        #expect(noSubKeepsIt)
    }

    @Test func removingTheSavedRecipesLeavesNoneBehind() async throws {
        let store = Self.store()
        let kept = store.addRecipe(name: "Mine", servings: 1, ingredients: [
            ManualRecipeIngredientInput(name: "Stock", quantity: 100, unit: "g", protein: 1, carbs: 1, fat: 1)])
        var save = LinkedRecipeSave(parts: try await Self.partsSeed(store))
        #expect(store.removeRecipes(savedIn: save) == 0, "nothing saved yet")
        for _ in 0..<save.count {
            Self.saveAsTheEditorDoes(try #require(save.next), in: &save, store: store)
        }
        #expect(store.recipes.count == 4)
        let recipeFoodsBefore = store.foodItems.filter(\.isRecipeFood).count
        #expect(recipeFoodsBefore == 2, "the two sub-recipes stand in the dish as recipe foods")

        #expect(store.removeRecipes(savedIn: save) == 3)
        #expect(store.recipes.map(\.id) == [kept.id], "the person's own recipe is untouched")
        let recipeFoodsLeft = store.foodItems.filter(\.isRecipeFood)
        #expect(recipeFoodsLeft.isEmpty, "left behind: \(recipeFoodsLeft.map(\.name))")
        #expect(store.removeRecipes(savedIn: save) == 0, "a second removal finds nothing")

        // Cancelled partway: only what was saved is removed.
        var partway = LinkedRecipeSave(parts: try await Self.partsSeed(store))
        Self.saveAsTheEditorDoes(try #require(partway.next), in: &partway, store: store)
        #expect(store.recipes.count == 2)
        #expect(store.removeRecipes(savedIn: partway) == 1)
        #expect(store.recipes.map(\.id) == [kept.id])
    }

    @Test func partsWithNoScreenToShowOpenAsOneFlatRecipe() async throws {
        let store = Self.store()
        let parts = try await Self.partsSeed(store)
        let flat = try #require(store.flatRecipeSeed(for: parts))
        #expect(flat.name == "Trout bowls" && flat.servings == 4, "the dish's own name and servings")
        #expect(flat.ingredients.count == 7 && flat.steps.count == 3)
        let bound = flat.rowNotes.values.filter { $0.linkedRecipeName != nil }
        #expect(bound.isEmpty && flat.makes == nil)
        #expect(flat.shared?.url == Self.link)
        var none = parts
        for part in none.reading.parts { none.reading.setLeftOut(true, part: part.id) }
        let nothing = store.flatRecipeSeed(for: none)
        #expect(nothing == nil)
    }
}
