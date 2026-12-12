import AIProviders
import FernletDomainModel
import FernletExchange
import FernletSocial
import Foundation
import Testing
@testable import Fernlet

/// Recipe step tags (owner 2026-11-30: "pull temp, time, and cooking method") on every route that makes,
/// copies or sends a step, and the one-time read of saved recipes.
///
/// Every route's expectation is written as "what `RecipeStepReader.filled` makes of the plain steps", so
/// these tests hold whether the reader is still its stub or the real one.
@MainActor
struct RecipeStepTagsTests {

    // MARK: - Fixtures

    /// A step's words and tags, without its id: what two routes are compared on.
    struct Tags: Equatable {
        var text: String
        var durationSeconds: Int?
        var durationUpToSeconds: Int?
        var method: RecipeStepMethod?
        var heat: RecipeStepHeat?

        init(_ step: RecipeStep) {
            text = step.text
            durationSeconds = step.durationSeconds
            durationUpToSeconds = step.durationUpToSeconds
            method = step.method
            heat = step.heat
        }
    }

    nonisolated static func tags(_ steps: [RecipeStep]?) -> [Tags]? {
        steps?.map(Tags.init)
    }

    /// `step` with a method, a range's long end and a hob heat, its id, words and timer kept.
    nonisolated static func tagged(_ step: RecipeStep) -> RecipeStep {
        RecipeStep(id: step.id, text: step.text, durationSeconds: step.durationSeconds,
                   durationUpToSeconds: (step.durationSeconds ?? 600) + 600, method: .simmer,
                   heat: RecipeStepHeat(hob: .mediumLow))
    }

    /// `recipe` with every step tagged.
    nonisolated static func tagged(_ recipe: RecipeDefinition) -> RecipeDefinition {
        var copy = recipe
        copy.steps = recipe.steps?.map { tagged($0) }
        return copy
    }

    /// A stand-in reader that gives every step without a method "Mix": lets the migration tests see a
    /// change while the real reader is still a stub.
    nonisolated static func mixReader(_ steps: [RecipeStep]) -> [RecipeStep] {
        steps.map { step in
            var read = step
            if read.method == nil { read.method = .mix }
            return read
        }
    }

    /// The same, giving "Boil": a second pass that must not run.
    nonisolated static func boilReader(_ steps: [RecipeStep]) -> [RecipeStep] {
        steps.map { step in
            var read = step
            read.method = .boil
            return read
        }
    }

    static let plainTexts = [
        "Preheat the oven to 350°F.",
        "Bake the chicken for 50 to 60 minutes.",
        "Chill overnight."
    ]

    static func canonical<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    static func scratchDefaults() -> (defaults: UserDefaults, tearDown: () -> Void) {
        let suiteName = "fernlet-tests-steptags-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return (defaults, { defaults.removePersistentDomain(forName: suiteName) })
    }

    static func webRecipe(steps: [RecipeStep]?) -> RecipeDefinition {
        let at = Date(timeIntervalSince1970: 1_779_664_800)
        return RecipeDefinition(
            name: "Web braise", servings: 4, ingredients: [], notes: "", source: MealLogSource.webImport,
            createdAt: at, updatedAt: at,
            webImport: RecipeWebImport(sourceURLString: "https://example.com/braise", ingredientLines: ["Beef"],
                                       macros: Macros(protein: 30, carbs: 5, fat: 10), micronutrients: Micronutrients()),
            steps: steps
        )
    }

    // MARK: - The step's own encoding

    @Test func aStepWithoutTagsEncodesByteForByteAsBefore() throws {
        let timed = RecipeStep(id: RecipeMultipartFixtures.fixedID(0xD1), text: "Stir.", durationSeconds: 120)
        let untimed = RecipeStep(id: RecipeMultipartFixtures.fixedID(0xD2), text: "Serve.")

        #expect(try Self.canonical(timed)
                == #"{"durationSeconds":120,"id":"00000000-0000-0000-0000-0000000000D1","text":"Stir."}"#)
        #expect(try Self.canonical(untimed) == #"{"id":"00000000-0000-0000-0000-0000000000D2","text":"Serve."}"#)
    }

    @Test func tagsEncodeUnderTheirFrozenKeys() throws {
        let step = RecipeStep(id: RecipeMultipartFixtures.fixedID(0xD3), text: "Bake.", durationSeconds: 3000,
                              durationUpToSeconds: 3600, method: .bake, heat: RecipeStepHeat(fahrenheit: 350))

        #expect(try Self.canonical(step)
                == #"{"durationSeconds":3000,"durationUpToSeconds":3600,"heat":{"fahrenheit":350},"id":"00000000-0000-0000-0000-0000000000D3","method":"bake","text":"Bake."}"#)
    }

    @Test(arguments: [
        #"{"text":"Bake.","method":"sousVide"}"#,
        #"{"text":"Bake.","method":7}"#,
        #"{"text":"Bake.","heat":{"fahrenheit":9000}}"#,
        #"{"text":"Bake.","heat":{"celsius":-4}}"#,
        #"{"text":"Bake.","heat":"hot"}"#,
        #"{"text":"Bake.","heat":{"hob":"lava","appliance":"turbo"}}"#,
        #"{"text":"Bake.","durationUpToSeconds":"soon"}"#,
        #"{"text":"Bake.","durationSeconds":600,"durationUpToSeconds":300}"#,
        #"{"text":"Bake.","durationUpToSeconds":999999999}"#
    ])
    func anUnreadableTagDecodesAsNoTagNeverAFailure(json: String) throws {
        let step = try JSONDecoder().decode(RecipeStep.self, from: Data(json.utf8))

        #expect(step.text == "Bake.")
        #expect(step.method == nil)
        #expect(step.heat == nil)
        #expect(step.durationUpToSeconds == nil)
        #expect(!step.hasTags)
    }

    @Test func strippedOfTagsIsTextAndATimerAnOlderBuildAccepts() throws {
        let step = Self.tagged(RecipeStep(id: RecipeMultipartFixtures.fixedID(0xD4), text: "Simmer.", durationSeconds: 3000))
        let long = Self.tagged(RecipeStep(text: "Braise.", durationSeconds: 6 * 3600))

        #expect(step.hasTags)
        #expect(step.strippedOfTags == RecipeStep(id: step.id, text: "Simmer.", durationSeconds: 3000))
        #expect(!step.strippedOfTags.hasTags)
        #expect(try Self.canonical(step.strippedOfTags) == Self.canonical(RecipeStep(id: step.id, text: "Simmer.", durationSeconds: 3000)))
        #expect(long.strippedOfTags.durationSeconds == nil, "a timer over four hours is one an older build refuses")
    }

    // MARK: - Nothing that copies a step drops its tags

    @Test func theSanitizerKeepsTags() throws {
        let step = Self.tagged(RecipeStep(text: "  Simmer the sauce.  ", durationSeconds: 900))
        let sanitized = try #require(RecipeStepSanitizer.sanitized([step]))

        #expect(sanitized.map(\.text) == ["Simmer the sauce."])
        #expect(sanitized.first?.method == .simmer)
        #expect(sanitized.first?.durationUpToSeconds == step.durationUpToSeconds)
        #expect(sanitized.first?.heat == step.heat)
    }

    @Test func aDeletedRecipesCopiedStepKeepsItsTags() {
        let step = Self.tagged(RecipeStep(text: "Blend the fruit.", durationSeconds: 60))
        let copied = RecipeFoodSync.copiedStep(step, from: "Dragonfruit sauce")

        #expect(copied.text == "Dragonfruit sauce: Blend the fruit.")
        #expect(copied.id != step.id)
        #expect(copied.durationSeconds == 60)
        #expect(copied.method == step.method)
        #expect(copied.durationUpToSeconds == step.durationUpToSeconds)
        #expect(copied.heat == step.heat)
    }

    @Test func partLabelsGoOnAndComeOffWithTheTags() {
        let step = Self.tagged(RecipeStep(text: "Whisk the oil.", durationSeconds: 30))
        let labelled = RecipeComponentWire.labelled(step, partName: "Dressing")
        let unlabelled = RecipeComponentWire.unlabelled(labelled, partName: "Dressing")

        #expect(labelled.text == "Dressing: Whisk the oil.")
        #expect(Tags(unlabelled) == Tags(step))
        #expect(unlabelled.id == step.id)
        #expect(labelled.method == step.method)
    }

    @Test func aReceivedRecipeInPartsKeepsItsStepsTagsUnderNewIDs() throws {
        let parts = [
            SharedRecipeComponentContent(name: "Sauce", ingredients: [Self.wireLine("Wine")],
                                         steps: [Self.tagged(RecipeStep(text: "Reduce the wine.", durationSeconds: 600))]),
            SharedRecipeComponentContent(name: "Chicken", ingredients: [Self.wireLine("Chicken")],
                                         steps: [Self.tagged(RecipeStep(text: "Sear the chicken.", durationSeconds: 300))])
        ]
        let payload = SharedRecipePayload.assembled(name: "Chicken in wine", servings: 2, notes: "", parts: parts)
        let layout = RecipeComponentImport.layout(for: payload, ingredientIDs: [UUID(), UUID()])
        let steps = try #require(layout.steps)

        #expect(steps.map(\.text) == ["Reduce the wine.", "Sear the chicken."])
        #expect(Self.tags(steps) == Self.tags(parts.flatMap(\.steps)))
        #expect(Set(steps.map(\.id)).isDisjoint(with: parts.flatMap(\.steps).map(\.id)), "a peer's ids are never kept")
        #expect(layout.components?.flatMap(\.stepIDs) == steps.map(\.id))
    }

    @Test func theNearbyReviewClampKeepsTags() throws {
        let step = Self.tagged(RecipeStep(text: "Braise.", durationSeconds: 5400))
        let saved = SharedSavedRecipePayload(name: "Braise", sourceURLString: "", ingredients: [], summary: "",
                                             servings: 2, protein: 1, carbs: 1, fat: 1, micronutrients: Micronutrients(),
                                             steps: [step])
        let payload = ProximityRecipeSharePayload(recipe: ProximitySharedRecipe(kind: .saved, saved: saved))
        let clamped = try #require(payload.clampedForReview().recipe.saved?.steps)

        #expect(Self.tags(clamped) == Self.tags([step]))
    }

    nonisolated static func wireLine(_ name: String) -> SharedRecipeIngredient {
        SharedRecipeIngredient(name: name, quantity: 100, unit: "g", protein: 5, carbs: 5, fat: 5)
    }

    // MARK: - Every route that makes steps reads them

    @Test func aWebImportReadsItsSteps() {
        let steps = RecipeWebImporter.orderedSteps(from: Self.plainTexts)
        let expected = RecipeStepReader.filled(Self.plainTexts.map { RecipeStep(text: $0) })

        #expect(Self.tags(steps) == Self.tags(expected))
    }

    @Test func aPastedOrSharedRecipeReadsItsSteps() {
        let draft = PastedRecipeDraft(name: "Roast chicken", servings: 4, ingredients: [], steps: Self.plainTexts,
                                      reader: .pageData)
        let seed = PastedRecipeSeed(draft: draft, rows: [])
        let expected = RecipeStepReader.filled(Self.plainTexts.map { RecipeStep(text: $0) })

        #expect(Self.tags(seed.steps) == Self.tags(expected))
    }

    @Test func aFriendsSavedRecipeReadsTheStepsItArrivedWith() {
        let arrived = Self.plainTexts.map { RecipeStep(text: $0) } + [Self.tagged(RecipeStep(text: "Rest.", durationSeconds: 300))]
        let expected = RecipeStepReader.filled(RecipeStepSanitizer.sanitized(arrived) ?? [])

        #expect(Self.tags(FernletStore.sanitizedSharedSteps(arrived)) == Self.tags(expected))
        #expect(FernletStore.sanitizedSharedSteps(arrived)?.last?.method == .simmer, "a tag the sender set is kept")
    }

    @Test func aFriendsRecipeWithoutTagsIsReadOnImport() throws {
        let store = makeTestStore()
        let plain = Self.plainTexts.map { RecipeStep(text: $0) }
        let payload = SharedRecipePayload(name: "Roast chicken", servings: 4, notes: "",
                                          ingredients: [Self.wireLine("Chicken")], steps: plain)
        let text = String(decoding: try JSONEncoder().encode(payload), as: UTF8.self)
        let imported = try store.importRecipe(from: text)

        #expect(Self.tags(imported.steps) == Self.tags(RecipeStepReader.filled(plain)))
    }

    /// A Messages card, a file or a Shortcut: the packet carries no tags, and the receiver reads them
    /// from the words — exactly what the reader makes of the stripped steps.
    @Test func anExchangePacketsStepsAreReadOnArrival() throws {
        let store = makeTestStore()
        let sent = AlcoholSharedRecipeTests.coqAuVin(inParts: false, wineAlcohol: 0)
        let packet = try RecipeExchangePacket(recipe: Self.tagged(sent.recipe), foodItems: sent.foodItems, includesNotes: true)
        let text = String(decoding: try JSONEncoder().encode(packet.recipe), as: UTF8.self)
        let imported = try store.importRecipe(from: text)
        let stripped = (sent.recipe.steps ?? []).map(\.strippedOfTags)

        #expect(Self.tags(imported.steps) == Self.tags(RecipeStepReader.filled(stripped)))
    }

    // MARK: - The hash-covered exchange packet: bytes and hash as before tags under schemes 1 and 2

    /// Schemes 1 and 2 send steps as a build before tags does. Scheme 3 (a recipe with alcohol, never
    /// written by such a build) carries them: `CookedAlcoholTests.schemeThreeCarriesTheStepTagsAndTheCopyCooksTheSame`.
    @Test(arguments: [(false, 0, 1), (true, 0, 2)])
    func aPacketWithTaggedStepsIsByteForByteThePacketWithout(inParts: Bool, wineAlcohol: Int, version: Int) throws {
        let sent = AlcoholSharedRecipeTests.coqAuVin(inParts: inParts, wineAlcohol: wineAlcohol)
        let plain = try RecipeExchangePacket(recipe: sent.recipe, foodItems: sent.foodItems, includesNotes: true)
        let tagged = try RecipeExchangePacket(recipe: Self.tagged(sent.recipe), foodItems: sent.foodItems, includesNotes: true)

        #expect(plain.formatVersion == version)
        #expect(tagged.formatVersion == version)
        #expect(tagged.contentHash == plain.contentHash)
        #expect(try tagged.encodedData() == plain.encodedData())
        #expect(try RecipeExchangePacket.decode(tagged.encodedData()) == plain)
    }

    @Test func theSaladInPartsWithTaggedStepsIsByteForByteThePacketWithout() throws {
        let salad = RecipeMultipartFixtures.saladWithHomemadeDressing()
        let plain = try RecipeExchangePacket(recipe: salad.recipe, foodItems: salad.foodItems, includesNotes: true)
        let tagged = try RecipeExchangePacket(recipe: Self.tagged(salad.recipe), foodItems: salad.foodItems, includesNotes: true)
        let json = String(decoding: try tagged.encodedData(), as: UTF8.self)

        #expect(tagged.formatVersion == RecipeExchangePacket.multipartFormatVersion)
        #expect(try tagged.encodedData() == plain.encodedData())
        #expect(tagged.contentHash == plain.contentHash)
        #expect(!json.contains("\"method\"") && !json.contains("\"heat\"") && !json.contains("durationUpToSeconds"))
    }

    /// A step's time can now be up to two days; the packet sends it as an older build reads it (no
    /// timer), instead of failing the older validator's 240-minute check.
    @Test func aStepTimeOverFourHoursGoesOutWithoutItsTimer() throws {
        let sent = AlcoholSharedRecipeTests.coqAuVin(inParts: false, wineAlcohol: 0)
        var recipe = sent.recipe
        recipe.steps = [RecipeStep(text: "Marinate overnight.", durationSeconds: 8 * 3600, method: .soak)]
        let packet = try RecipeExchangePacket(recipe: recipe, foodItems: sent.foodItems, includesNotes: true)

        #expect(packet.recipe.steps?.first?.durationSeconds == nil)
        #expect(packet.recipe.steps?.first?.hasTags == false)
    }

    // MARK: - Nearby sharing

    /// An older build imports the `.local` arm through the paste validator, which refuses a recipe with
    /// any timer over 240 minutes: that timer is dropped (and read again by a newer receiver), every
    /// other tag rides along.
    @Test func theNearbyLocalArmCarriesTagsAndATimerAnOlderBuildAccepts() throws {
        let sent = AlcoholSharedRecipeTests.coqAuVin(inParts: false, wineAlcohol: 0)
        var recipe = Self.tagged(sent.recipe)
        recipe.steps = (recipe.steps ?? []) + [RecipeStep(text: "Chill overnight.", durationSeconds: 8 * 3600,
                                                          durationUpToSeconds: 10 * 3600, method: .chill)]
        let local = try #require(RecipeShareCodec.proximityPayload(for: recipe, foodItems: sent.foodItems).recipe.local)
        let steps = try #require(local.steps)

        #expect(Self.tags(Array(steps.prefix(1))) == Self.tags(Array((recipe.steps ?? []).prefix(1))))
        #expect(steps.last?.method == .chill)
        #expect(steps.last?.durationSeconds == nil)
        #expect(steps.last?.durationUpToSeconds == nil)
        #expect(throws: Never.self) { try ExchangeRecipePayloadValidator.validate(local) }
    }

    /// The `.saved` arm's decode checks no timer on any build, so its steps go as they are.
    @Test func theNearbySavedArmCarriesItsStepsAsTheyAre() throws {
        let step = RecipeStep(text: "Braise for 6 hours.", durationSeconds: 6 * 3600, method: .bake,
                              heat: RecipeStepHeat(fahrenheit: 275))
        let payload = RecipeShareCodec.proximityPayload(for: Self.webRecipe(steps: [step]), foodItems: [])

        #expect(Self.tags(payload.recipe.saved?.steps) == Self.tags([step]))
    }

    @Test func aNearbyRecipeKeepsTheTagsItsSenderSet() throws {
        let store = makeTestStore()
        let sent = AlcoholSharedRecipeTests.coqAuVin(inParts: false, wineAlcohol: 0)
        let recipe = Self.tagged(sent.recipe)
        let payload = RecipeShareCodec.proximityPayload(for: recipe, foodItems: sent.foodItems)
        _ = try store.importProximityRecipeShare(payload)
        let imported = try #require(store.recipes.first)

        #expect(Self.tags(imported.steps) == Self.tags(RecipeStepReader.filled(recipe.steps ?? [])))
        #expect(imported.steps?.first?.method == .simmer)
    }

    // MARK: - Saved recipes are read once

    @Test func theMigrationFillsMissingTagsOnlyAndReportsOnlyChangedRecipes() {
        let at = Date(timeIntervalSince1970: 1_779_000_000)
        let untouched = RecipeDefinition(name: "Toast", servings: 1, ingredients: [], source: "manual",
                                         createdAt: at, updatedAt: at,
                                         steps: [RecipeStep(text: "Toast.", method: .grill)])
        let stepless = RecipeDefinition(name: "Apple", servings: 1, ingredients: [], source: "manual",
                                        createdAt: at, updatedAt: at)
        let plain = RecipeDefinition(name: "Shake", servings: 1, ingredients: [], source: "manual",
                                     createdAt: at, updatedAt: at,
                                     steps: [RecipeStep(text: "Shake.", durationSeconds: 30), RecipeStep(text: "Bake.", method: .bake)])
        let result = RecipeStepTagsMigration.migrated([untouched, stepless, plain], reading: Self.mixReader)

        #expect(result.recipes.map(\.id) == [untouched.id, stepless.id, plain.id])
        #expect(result.changed.map(\.id) == [plain.id])
        #expect(result.recipes[0] == untouched)
        #expect(result.recipes[1] == stepless)
        #expect(result.recipes[2].steps?.map(\.method) == [.mix, .bake], "a method already there is kept")
        #expect(result.recipes[2].steps?.first?.durationSeconds == 30)
        #expect(result.recipes[2].updatedAt == at, "the read is not the person's edit")
    }

    @Test func theMigrationKeepsAPersonsTimerAndTagsWithTheRealReader() {
        let at = Date(timeIntervalSince1970: 1_779_000_000)
        let mine = RecipeStep(text: "Bake the chicken for 50 to 60 minutes.", durationSeconds: 45 * 60,
                              durationUpToSeconds: 70 * 60, method: .grill, heat: RecipeStepHeat(celsius: 200))
        let recipe = RecipeDefinition(name: "Chicken", servings: 2, ingredients: [], source: "manual",
                                      createdAt: at, updatedAt: at, steps: [mine])
        let read = RecipeStepTagsMigration.migrated([recipe]).recipes[0]

        #expect(Self.tags(read.steps) == Self.tags([mine]))
    }

    @Test func theMigrationRefusesAReadThatChangesTheSteps() {
        let at = Date(timeIntervalSince1970: 1_779_000_000)
        let recipe = RecipeDefinition(name: "Soup", servings: 2, ingredients: [], source: "manual",
                                      createdAt: at, updatedAt: at, steps: [RecipeStep(text: "Simmer.")])
        let result = RecipeStepTagsMigration.migrated([recipe]) { steps in
            steps.map { RecipeStep(text: $0.text, method: .simmer) }   // new ids: not the same steps
        }

        #expect(result.changed.isEmpty)
        #expect(result.recipes == [recipe])
    }

    @Test func theStoreReadsTheBookAndSavedWebRecipesOnceThenNever() throws {
        let store = makeTestStore()
        let (defaults, tearDown) = Self.scratchDefaults()
        defer { tearDown() }
        store.webImageAttemptDefaults = defaults
        let at = Date(timeIntervalSince1970: 1_779_000_000)
        let manual = RecipeDefinition(name: "Shake", servings: 1, ingredients: [], source: "manual",
                                      createdAt: at, updatedAt: at, steps: [RecipeStep(text: "Shake.", durationSeconds: 30)])
        store.setBookForTesting(recipes: [manual])
        let web = Self.webRecipe(steps: [RecipeStep(text: "Braise.")])
        store.addSavedRecipe(web)

        store.readRecipeStepTagsOnce(reading: Self.mixReader)

        #expect(store.recipes.first { $0.id == manual.id }?.steps?.map(\.method) == [.mix])
        #expect(store.recipes.first { $0.id == manual.id }?.steps?.first?.durationSeconds == 30)
        #expect(store.savedRecipes.first { $0.id == web.id }?.steps?.map(\.method) == [.mix])
        #expect(defaults.bool(forKey: FernletStore.recipeStepTagsReadKey))

        store.readRecipeStepTagsOnce(reading: Self.boilReader)

        #expect(store.recipes.first { $0.id == manual.id }?.steps?.map(\.method) == [.mix], "the read runs once")
        #expect(store.savedRecipes.first { $0.id == web.id }?.steps?.map(\.method) == [.mix])
    }
}
