// SharedRecipeDishesTests.swift
// FernletTests
//
// Several recipes in one share (owner picks 2026-12-02): what the app's reader makes of pictures that
// hold two or more separate recipes. Shared photos, and an Instagram carousel fetched by the post
// reader, come back as ``SharedRecipeReading/dishes(_:)`` with each recipe's name, servings, the
// pictures it may keep as its photo and the one proposed for it; at most five are listed and the rest
// are counted; pictures that are one dish (one recipe and its plate, a sauce the dish uses) still
// read as parts; the same pictures can be read again as ONE dish; and a small picture is doubled
// before its text is recognised.
//
// Every slide and caption here is a look-alike written for these tests (a miso aubergine, a coconut
// dal, a green sauce, honey carrots), never a creator's own text. The photo reading is injected as
// made-up lines, so nothing touches Vision or a network; AI is off.

import CoreGraphics
import Foundation
import Testing
import AIContext
import AppServices
import FernletDomainModel
import FoodCatalog
@testable import AIProviders
@testable import Fernlet

/// Made-up slides of separate recipes, and a reader that answers each picture with one of them: what
/// the tests of several recipes in one share are built from.
@MainActor
enum RecipeDishesFixture {
    /// A quota store with nothing recorded, for a gate whose AI is off anyway.
    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    /// The fixture did not read as separate recipes.
    enum FixtureError: Error { case notDishes }

    /// A whole recipe that serves two: three ingredients and one step.
    static let aubergine = RecognizedLinesFixture.stacked("""
    Miso aubergine
    Serves 2
    2 aubergines
    3 tbsp miso paste
    1 tbsp honey
    Brush the aubergines with the miso and roast them until soft.
    """)
    /// A whole recipe that serves four: two ingredients and one step.
    static let dal = RecognizedLinesFixture.stacked("""
    Coconut dal
    Serves 4
    250 g red lentils
    400 ml coconut milk
    Simmer the lentils in the coconut milk until thick.
    """)
    /// A plate picture whose words repeat the aubergine's name.
    static let auberginePlate = RecognizedLinesFixture.stacked("MISO AUBERGINE")
    /// A plate picture whose words repeat the dal's name.
    static let dalPlate = RecognizedLinesFixture.stacked("COCONUT DAL")
    /// A picture whose words name no recipe.
    static let portrait = RecognizedLinesFixture.stacked("Summer 2019")
    /// Two named recipes that state no servings: nothing in the pictures says they are separate.
    static let greenSauce = RecognizedLinesFixture.stacked("""
    Green sauce
    30 g parsley
    50 ml olive oil
    Blend the parsley with the oil until smooth.
    """)
    static let honeyCarrots = RecognizedLinesFixture.stacked("""
    Honey carrots
    500 g carrots
    1 tbsp honey
    Roast the carrots with the honey until golden.
    """)

    /// A made-up whole recipe named `name` that serves two.
    static func recipe(_ name: String) -> [RecognizedTextLine] {
        RecognizedLinesFixture.stacked("""
        \(name)
        Serves 2
        200 g rice
        1 tbsp oil
        Cook the rice in the oil until it is tender.
        """)
    }

    /// One byte per picture: its index, which is how the injected photo reading tells them apart.
    static func photos(_ count: Int) -> [Data] {
        (0..<count).map { Data([UInt8($0)]) }
    }

    /// A reader on `catalog` with AI off, whose photo reading answers each picture with the slide
    /// `slideIndex` says it is (by default its one byte).
    static func reader(
        catalog: FoodCatalog, slides: [[RecognizedTextLine]], postReader: RecipePostReader? = nil,
        slideIndex: @escaping (Data) -> Int? = { $0.first.map(Int.init) }
    ) -> SharedRecipeReader {
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(
            AIDeviceCapability(onDeviceFoundationModels: false)))
        return SharedRecipeReader(
            catalog: catalog, aiEnabled: false,
            gate: FernletAIGate(router: router, quotaStore: NoQuota(), intent: .off),
            fetchPage: { _ in throw RecipeWebImportError.fetchFailed },
            recognizeLines: { data in
                guard let index = slideIndex(data), slides.indices.contains(index) else { return [] }
                return slides[index]
            },
            postReader: postReader ?? .offline())
    }

    /// A store with no foods of its own and AI off.
    static func store() -> FernletStore {
        let store = makeTestStore()
        store.settings.aiStatus = .off
        return store
    }

    /// `slides` shared as photos and read through the app's reader: the list of recipes' seed.
    static func seed(
        _ store: FernletStore, slides: [[RecognizedTextLine]], source: SharedRecipeSource? = nil
    ) async throws -> SharedRecipeDishesSeed {
        let reading = await reader(catalog: store.foodCatalog, slides: slides)
            .read(photos: photos(slides.count), source: source ?? SharedRecipeSource())
        guard case .dishes(let seed) = reading else { throw FixtureError.notDishes }
        return seed
    }
}

@MainActor
struct SharedRecipeDishesTests {
    private typealias Fixture = RecipeDishesFixture

    private static func parts(_ reading: SharedRecipeReading) -> SharedRecipePartsSeed? {
        if case .parts(let seed) = reading { return seed }
        return nil
    }

    private static func dishes(_ reading: SharedRecipeReading) -> SharedRecipeDishesSeed? {
        if case .dishes(let seed) = reading { return seed }
        return nil
    }

    // MARK: - Pictures that hold separate recipes

    @Test func twoRecipesWithTheirPlatesAreTwoDishesEachWithItsPhoto() async throws {
        let store = Fixture.store()
        let link = try #require(URL(string: "https://example.com/two-dinners"))
        let slides = [Fixture.auberginePlate, Fixture.aubergine, Fixture.dalPlate, Fixture.dal, Fixture.portrait]
        let seed = try await Fixture.seed(store, slides: slides, source: SharedRecipeSource(url: link))
        #expect(seed.isSure, "each plate carries its recipe's name")
        #expect(seed.leftOutCount == 0 && seed.pictures == Fixture.photos(5) && seed.lines.count == 5)
        #expect(seed.source.url == link)
        #expect(seed.dishes.map(\.id) == [0, 1])
        #expect(seed.dishes.map(\.name) == ["Miso aubergine", "Coconut dal"])
        #expect(seed.dishes.map(\.parts.reading.servings) == [2, 4])
        #expect(seed.dishes.map(\.proposedPhoto) == [0, 2])
        #expect(seed.dishes.map(\.parts.reading.textlessPictures) == [[0, 4], [2, 4]],
                "its own plate first, then the picture no recipe claimed; never the other recipe's plate")
        #expect(seed.dishes.map { $0.parts.reading.parts.map(\.pictureIndexes) } == [[[1]], [[3]]])
        #expect(seed.dishes.map { $0.parts.reading.parts.flatMap(\.lines).count } == [3, 2])
        let everyDishCarriesTheShare = seed.dishes.allSatisfy {
            $0.parts.pictures == Fixture.photos(5) && $0.parts.source?.url == link
        }
        #expect(everyDishCarriesTheShare)
        #expect(!RecipeDishesReviewModel(seed: seed).isFromPost, "shared pictures, not a post")
    }

    @Test func threeRecipesAreThreeDishes() async throws {
        let store = Fixture.store()
        let seed = try await Fixture.seed(store, slides: [Fixture.aubergine, Fixture.dal, Fixture.recipe("Saffron pilaf")])
        #expect(seed.dishes.map(\.name) == ["Miso aubergine", "Coconut dal", "Saffron pilaf"])
        #expect(seed.isSure, "each states its own servings")
        #expect(seed.dishes.map(\.proposedPhoto) == [nil, nil, nil])
        let noneHasAPhotoToOffer = seed.dishes.allSatisfy(\.parts.reading.textlessPictures.isEmpty)
        #expect(noneHasAPhotoToOffer && seed.leftOutCount == 0)
    }

    @Test func sevenRecipesListFiveAndCountTheRest() async throws {
        let store = Fixture.store()
        let names = ["Saffron pilaf", "Coconut dal", "Miso aubergine", "Charred leeks", "Braised fennel", "Sesame noodles", "Pea fritters"]
        let seed = try await Fixture.seed(store, slides: names.map(Fixture.recipe))
        #expect(RecipeDishSplitter.maxDishes == 5, "the list's note says how many Fernlet lists")
        #expect(seed.dishes.map(\.name) == Array(names.prefix(5)))
        #expect(seed.leftOutCount == 2 && seed.pictures.count == 7 && seed.lines.count == 7)
    }

    @Test func namedRecipesWithNothingToSeparateThemAreDishesToAskAbout() async throws {
        let store = Fixture.store()
        let seed = try await Fixture.seed(store, slides: [Fixture.greenSauce, Fixture.honeyCarrots])
        #expect(!seed.isSure, "no servings of their own and no picture that names them")
        #expect(seed.dishes.map(\.name) == ["Green sauce", "Honey carrots"])
    }

    @Test func anInstagramCarouselOfTwoRecipesIsTwoDishesAndOnePost() async throws {
        typealias Post = RecipePostFetchTests
        let embed = try Post.embedPage(caption: "Two dinners, both in the slides", slides: 4)
        var answers = [
            Post.instagramPost: CannedRecipePostTransport.page(
                Post.instagramPage(caption: "Two dinners, both in the slides"), at: Post.instagramPost),
            Post.instagramEmbed: CannedRecipePostTransport.page(embed, at: Post.instagramEmbed)
        ]
        for index in 0..<4 { answers[Post.slideAddress(index)] = Post.slidePicture(index) }
        let transport = CannedRecipePostTransport(answers)
        let defaults = try #require(UserDefaults(suiteName: "SharedRecipeDishesTests.\(UUID().uuidString)"))
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Fixture.store()
        // A fetched slide is a fake JPEG whose fifth byte says which slide it is.
        let reader = Fixture.reader(
            catalog: store.foodCatalog,
            slides: [Fixture.auberginePlate, Fixture.aubergine, Fixture.dalPlate, Fixture.dal],
            postReader: RecipePostReader(transport: transport, defaults: defaults, now: { now }),
            slideIndex: { $0.count > 4 ? Int($0[$0.startIndex + 4]) : nil })
        let reading = await reader.read(SharedRecipeInboxRecord(urlString: Post.instagramPost + "?igsh=abc"), photos: [])
        #expect(transport.addresses == [Post.instagramPost, Post.instagramEmbed]
                + (0..<4).map(Post.slideAddress), "the post, its embed page, then each slide once, in order")
        let seed = try #require(Self.dishes(reading), "a carousel of two whole recipes reads as two dishes")
        #expect(seed.dishes.map(\.name) == ["Miso aubergine", "Coconut dal"])
        #expect(seed.dishes.map(\.proposedPhoto) == [0, 2] && seed.pictures.count == 4)
        #expect(seed.source.url?.absoluteString == Post.instagramPost, "the post's own address, cleaned")
        #expect(RecipeDishesReviewModel(seed: seed).isFromPost)
        #expect(RecipePostReader.holdsRecipe(reading))
        #expect(RecipePostTally.budget(for: .instagram, in: defaults, now: now).used == 1,
                "one post, however many recipes and pictures")
    }

    // MARK: - Pictures that are still one dish

    @Test func oneRecipeAndItsPlateIsStillOnePartWithAPhotoToOffer() async throws {
        let store = Fixture.store()
        let reading = await Fixture.reader(catalog: store.foodCatalog, slides: [Fixture.auberginePlate, Fixture.aubergine])
            .read(photos: Fixture.photos(2), source: SharedRecipeSource())
        let seed = try #require(Self.parts(reading), "one recipe and a plate is one dish, as before")
        #expect(seed.reading.parts.map(\.title) == ["Miso aubergine"] && seed.reading.textlessPictures == [0])
    }

    @Test func aSauceTheNextSlideUsesIsStillOneDishInParts() async throws {
        let store = Fixture.store()
        let chilliOil = RecognizedLinesFixture.stacked("""
        Chilli oil
        100 g chilli flakes
        400 g sunflower oil
        Warm the oil and pour it over the flakes.
        """)
        let bowls = RecognizedLinesFixture.stacked("""
        Noodle bowls
        Serves 2
        300 g noodles
        60 ml chilli oil
        Toss the noodles and spoon the oil over.
        """)
        let reading = await Fixture.reader(catalog: store.foodCatalog, slides: [chilliOil, bowls])
            .read(photos: Fixture.photos(2), source: SharedRecipeSource())
        let seed = try #require(Self.parts(reading), "a recipe another slide's line uses is that dish's part")
        #expect(seed.reading.parts.map(\.title) == ["Chilli oil", "Noodle bowls"])
        #expect(seed.reading.links.count == 1 && seed.reading.dishName == "Noodle bowls")
    }

    @Test func theSamePicturesCanBeReadAgainAsOneDish() async throws {
        let store = Fixture.store()
        let slides = [Fixture.auberginePlate, Fixture.aubergine, Fixture.dal]
        let seed = try await Fixture.seed(store, slides: slides)
        #expect(seed.dishes.count == 2)
        let again = await Fixture.reader(catalog: store.foodCatalog, slides: slides)
            .readAsOneDish(lines: seed.lines, pictures: seed.pictures, source: seed.source)
        let parts = try #require(Self.parts(again), "the person said they are parts of one dish")
        #expect(parts.reading.parts.map(\.title) == ["Miso aubergine", "Coconut dal"])
        #expect(parts.reading.parts.map(\.pictureIndexes) == [[1], [2]])
        #expect(parts.reading.textlessPictures == [0] && parts.pictures == Fixture.photos(3))
    }

    // MARK: - A small picture is read at double size

    private static func image(width: Int, height: Int) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.9, green: 0.5, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try #require(context.makeImage())
    }

    @Test func aPictureUnderTheReadingSizeIsDoubledAndOneAtItIsLeftAlone() throws {
        let limit = SharedRecipeTextRecognizer.maxPixelSize
        let small = SharedRecipeTextRecognizer.enlarged(try Self.image(width: 600, height: 750))
        #expect(small.width == 1_200 && small.height == 1_500, "a post's slide is read at double size")
        let justUnder = SharedRecipeTextRecognizer.enlarged(try Self.image(width: limit - 1, height: 4))
        #expect(justUnder.width == (limit - 1) * 2 && justUnder.height == 8)
        let atTheLimit = SharedRecipeTextRecognizer.enlarged(try Self.image(width: 8, height: limit))
        #expect(atTheLimit.width == 8 && atTheLimit.height == limit, "a phone screenshot is read as it is")
    }

    // MARK: - Text that holds several recipes

    /// A made-up text of two whole recipes.
    private static let twoRecipes = """
    Miso aubergine
    Serves 2
    2 aubergines
    3 tbsp miso paste
    Brush the aubergines with the miso and roast them until soft.

    Coconut dal
    Serves 4
    250 g red lentils
    400 ml coconut milk
    Simmer the lentils in the coconut milk until thick.
    """

    @Test func sharedTextOfTwoRecipesIsTwoDishesAndCanBeReadAsOne() async throws {
        let store = Fixture.store()
        let reader = Fixture.reader(catalog: store.foodCatalog, slides: [])
        let seed = try #require(Self.dishes(await reader.read(text: Self.twoRecipes, source: SharedRecipeSource())))
        #expect(seed.isFromText && seed.isSure && seed.pictures.isEmpty)
        #expect(seed.dishes.map(\.name) == ["Miso aubergine", "Coconut dal"])
        #expect(seed.dishes.map(\.parts.reading.servings) == [2, 4])
        #expect(seed.dishes.allSatisfy { $0.parts.reading.parts.allSatisfy { $0.lines.count == 2 && $0.steps.count == 1 } })
        let model = RecipeDishesReviewModel(seed: seed)
        #expect(model.isFromText && !model.isFromPost)
        #expect(model.rows.allSatisfy { $0.thumbnail == nil })
        #expect(Self.dishes(await reader.readAsOneDish(seed)) == nil, "read again as one recipe, never as a list")
        #expect(Self.dishes(await reader.read(text: Self.twoRecipes, source: SharedRecipeSource(), allowsDishes: false)) == nil)
        #expect(Self.dishes(await reader.read(text: Self.twoRecipes, source: SharedRecipeSource(), allowsParts: false)) == nil,
                "spoken words are always one recipe")
    }

    @Test func aTextDishOpensTheEditorAlone() async throws {
        let store = Fixture.store()
        let reading = await Fixture.reader(catalog: store.foodCatalog, slides: [])
            .read(text: Self.twoRecipes, source: SharedRecipeSource())
        var model = RecipeDishesReviewModel(seed: try #require(Self.dishes(reading)))
        model.continueToChecks()
        let check = try #require(model.check)
        #expect(check.opensEditorDirectly && check.initialPhoto == nil)
        let seed = try #require(store.flatRecipeSeed(for: check.parts))
        #expect(seed.name == "Miso aubergine" && seed.servings == 2 && seed.ingredients.count == 2)
    }

    @Test func oneScreenshotOfTwoRecipesIsTwoDishes() async throws {
        let store = Fixture.store()
        let reading = await Fixture.reader(
            catalog: store.foodCatalog, slides: [RecognizedLinesFixture.stacked(Self.twoRecipes.replacingOccurrences(of: "\n\n", with: "\n"))])
            .read(photos: Fixture.photos(1), source: SharedRecipeSource())
        #expect(Self.dishes(reading)?.dishes.map(\.name) == ["Miso aubergine", "Coconut dal"])
    }

    @Test func aCaptionOfTwoRecipesIsTwoDishesOfOnePost() async throws {
        typealias Post = RecipePostFetchTests
        let transport = CannedRecipePostTransport([
            Post.tiktokVideo: CannedRecipePostTransport.page(
                try Post.tiktokPage(item: ["desc": Self.twoRecipes]), at: Post.tiktokVideo)
        ])
        let defaults = try #require(UserDefaults(suiteName: "SharedRecipeDishesTests.\(UUID().uuidString)"))
        let store = Fixture.store()
        let reader = Fixture.reader(
            catalog: store.foodCatalog, slides: [],
            postReader: RecipePostReader(transport: transport, defaults: defaults))
        let seed = try #require(Self.dishes(await reader.read(SharedRecipeInboxRecord(urlString: Post.tiktokVideo), photos: [])))
        #expect(seed.dishes.map(\.name) == ["Miso aubergine", "Coconut dal"])
        #expect(RecipeDishesReviewModel(seed: seed).isFromPost && seed.isFromText)
    }

    @Test func aCaptionWithPartHeadingsIsStillOneDishInParts() async throws {
        let caption = """
        Summer salad
        Serves 4
        For the dressing:
        2 tbsp honey
        1 lemon
        For the salad:
        1 cucumber
        200 g tomatoes
        Method:
        Whisk the dressing, then toss everything together.
        """
        let store = Fixture.store()
        let reading = await Fixture.reader(catalog: store.foodCatalog, slides: []).read(text: caption, source: SharedRecipeSource())
        #expect(Self.parts(reading)?.reading.parts.count == 2)
    }

    // MARK: - Import recipe's paste box

    @Test func pastedTextOfTwoRecipesIsTheListWithNoSource() async throws {
        let store = Fixture.store()
        guard case .dishes(let seed) = await store.pastedRecipeReading(from: Self.twoRecipes) else {
            Issue.record("two pasted recipes are the list")
            return
        }
        #expect(seed.dishes.map(\.name) == ["Miso aubergine", "Coconut dal"] && seed.isFromText)
        #expect(seed.dishes.allSatisfy { $0.parts.source == nil })
        #expect(!RecipeDishesReviewModel(seed: seed).isFromPost)
        if case .dishes = await store.pastedRecipeReading(from: Self.twoRecipes, allowsDishes: false) {
            Issue.record("said to be one recipe, it is never a list")
        }
    }

    // MARK: - A web page with several recipes

    /// A made-up page whose data states two recipes.
    private static let twoRecipePage = """
    {"@graph":[{"@type":"Recipe","name":"Miso aubergine","recipeYield":"2","image":"/img/a.jpg",
     "recipeIngredient":["2 aubergines","3 tbsp miso paste"],"recipeInstructions":["Roast the aubergines."],
     "nutrition":{"@type":"NutritionInformation","calories":"300 kcal"}},
     {"@type":"Recipe","name":"Coconut dal","recipeYield":"4","image":"/img/b.jpg",
     "recipeIngredient":["250 g red lentils","400 ml coconut milk"],"recipeInstructions":["Simmer the lentils."]}]}
    """

    @Test func aPageOfTwoRecipesIsTheListFromSafariAndFromALink() async throws {
        let store = Fixture.store()
        let link = "https://recipes.example.com/two-dinners"
        var fetching = Fixture.reader(catalog: store.foodCatalog, slides: [])
        fetching.fetchPage = { _ in "<html><script type=\"application/ld+json\">\(Self.twoRecipePage)</script></html>" }
        let safari = SharedRecipeInboxRecord(urlString: link, jsonLD: [Self.twoRecipePage], pageText: "Two dinners")
        for record in [safari, SharedRecipeInboxRecord(urlString: link)] {
            let seed = try #require(Self.dishes(await fetching.read(record, photos: [])))
            #expect(seed.dishes.map(\.name) == ["Miso aubergine", "Coconut dal"] && seed.isFromPage && seed.isSure)
            #expect(seed.dishes.map(\.parts.reading.servings) == [2, 4])
            #expect(seed.dishes.map { $0.parts.source?.imageURL?.lastPathComponent } == ["a.jpg", "b.jpg"])
            #expect(seed.dishes.map { $0.parts.source?.label?.calories } == [300, nil])
            var model = RecipeDishesReviewModel(seed: seed)
            #expect(!model.offersOneDish && !model.isFromPost && !model.isFromText, "the page says they are separate")
            model.continueToChecks()
            let check = try #require(model.check)
            #expect(check.opensEditorDirectly && check.parts.source?.imageURL?.lastPathComponent == "a.jpg")
            let editor = try #require(store.flatRecipeSeed(for: check.parts))
            #expect(editor.name == "Miso aubergine" && !editor.readLineByLine, "read from the page's own data")
        }
    }
}
