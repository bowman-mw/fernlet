import Foundation
import Testing
import FernletDomainModel
import FernletExchange
import ProximityKit
import FernletSocial
@testable import Fernlet

/// What the recipe Share screen's "Send in Messages" row offers (`FernletStore.recipeMessagesCardOffer`),
/// and the one draft every entry point builds (`FernletStore.recipeShareDraft(for:)`).
///
/// The row is offered only for a card `MSConversation` would accept, so the store builds the card's
/// URL up front: a recipe past the card's limits is offered as its `.fernletrecipe` file instead
/// (2026-11-30). A recipe saved from a web page is left out on purpose — its card
/// would carry no ingredients (the pinned defect in `FernletExchangeTests`), and this entry point
/// must not widen that. "Include notes" off withholds the notes AND the steps of a recipe the person
/// made, as the nearby share does. The device half (`canSendText`) is not here: it is false on every
/// simulator, and the view reads it live.
@MainActor
struct RecipeMessagesCardOfferTests {
    @Test func aRecipeThePersonMadeIsReadyWithItsNotesAndSteps() throws {
        let salad = RecipeMultipartFixtures.saladWithHomemadeDressing()
        let offer = FernletStore.messagesCardOffer(for: salad.recipe, foodItems: salad.foodItems, includesNotes: true)
        guard case .ready(let packet) = offer else {
            Issue.record("Expected a card, got \(offer).")
            return
        }
        #expect(packet == (try RecipeExchangePacket(recipe: salad.recipe, foodItems: salad.foodItems, includesNotes: true)),
                "the same packet the iMessage app's catalog publishes for this recipe")
        #expect(packet.includesNotes && packet.recipe.steps?.count == 5)
    }

    @Test func notesOffWithholdsTheNotesAndTheSteps() throws {
        let salad = RecipeMultipartFixtures.saladWithHomemadeDressing()
        let offer = FernletStore.messagesCardOffer(for: salad.recipe, foodItems: salad.foodItems, includesNotes: false)
        guard case .ready(let packet) = offer else {
            Issue.record("Expected a card, got \(offer).")
            return
        }
        #expect(!packet.includesNotes && packet.recipe.notes.isEmpty)
        #expect(packet.recipe.steps == nil, "step text is the sender's own prose, withheld like the notes")
        #expect(packet.recipe.ingredients.count == 9, "the ingredients still go")
    }

    @Test func aWebRecipeIsNotOfferedACard() {
        let offer = FernletStore.messagesCardOffer(for: RecipeShareTextTests.webRecipe(), foodItems: [], includesNotes: true)
        #expect(offer == .webImported)
    }

    /// Since 2026-11-30 a recipe too long for a card goes as its `.fernletrecipe` file
    /// (`MessagesFileAttachmentTests`); only one past the file bound keeps the "too long" note.
    @Test func aRecipeTooBigForACardIsOfferedAsAFile() {
        guard case .file = FernletStore.messagesCardOffer(for: Self.oversizeRecipe(), foodItems: [], includesNotes: true) else {
            Issue.record("A recipe too long for a card must be offered as its file.")
            return
        }
    }

    /// Every reader refuses a name past `SharedRecipeLimits.maxNameCharacters`, and until 2026-12-13 a
    /// longer one went out whole, in a file nobody could open. It is shortened in what is sent, at a
    /// character boundary, so builds already out there open it too; the saved recipe keeps its name.
    @Test(arguments: [121, 200, 201])
    func aNamePastTheReadersLimitIsShortenedSoAFriendCanOpenIt(length: Int) throws {
        let store = makeTestStore()
        let limit = SharedRecipeLimits.maxNameCharacters
        // The last character that fits is one family emoji: seven scalars, one Character.
        let kept = String(repeating: "a", count: limit - 1) + "👨‍👩‍👧‍👦"
        let name = kept + String(repeating: "b", count: length - limit)
        let recipe = Self.beans(named: name, in: store)
        #expect(recipe.name == name && name.count == length)

        let received = try Self.received(store.recipeMessagesCardOffer(for: recipe, includesNotes: true))
        #expect(received.recipe.name == kept)
        #expect(received.recipe.ingredients.map(\.name) == ["Beans"])
        #expect(store.recipes.first { $0.id == recipe.id }?.name == name, "the person's own recipe is untouched")

        // The same name in the file a Shortcut writes, and over the nearby radio.
        let packet = try RecipeExchangePacket(recipe: recipe, foodItems: store.foods(of: recipe), includesNotes: true)
        #expect(try Self.received(.file(packet)).recipe.name == kept)
        let nearby = try #require(store.proximityRecipeSharePayload(for: recipe).recipe.local)
        #expect(try JSONDecoder().decode(SharedRecipePayload.self, from: JSONEncoder().encode(nearby)).name == kept)
    }

    @Test func aNameAtTheReadersLimitGoesWhole() throws {
        let store = makeTestStore()
        let name = String(repeating: "a", count: SharedRecipeLimits.maxNameCharacters)
        let offer = store.recipeMessagesCardOffer(for: Self.beans(named: name, in: store), includesNotes: true)
        #expect(try Self.received(offer).recipe.name == name)
    }

    /// The reader's limit and the card's title limit are one number, so a shortened name fits a card.
    @Test func aShortenedNameFitsACard() {
        #expect(SharedRecipeLimits.maxNameCharacters <= ExchangeLimits.maxCardTitleCharacters)
        let store = makeTestStore()
        let recipe = Self.beans(named: String(repeating: "a", count: 150), in: store)
        guard case .ready = store.recipeMessagesCardOffer(for: recipe, includesNotes: true) else {
            Issue.record("A small recipe with a long name must get a card.")
            return
        }
    }

    /// A recipe used inside another goes beside it, and one long name there left them all behind.
    @Test func aLongNamedRecipeInsideAnotherStillArrives() throws {
        let store = makeTestStore()
        let name = String(repeating: "a", count: 150)
        let inner = Self.beans(named: name, in: store)
        let outer = store.addRecipe(name: "Chili", servings: 2,
                                    ingredients: [ManualRecipeIngredientInput(name: inner.name, selectedFoodItemId: inner.id,
                                                                              quantity: 1, unit: "serving")])
        let received = try Self.received(store.recipeMessagesCardOffer(for: outer, includesNotes: true))
        let kept = String(name.prefix(SharedRecipeLimits.maxNameCharacters))
        #expect(received.usedRecipes?.subRecipes.map(\.name) == [kept])
        #expect(store.recipes.first { $0.id == inner.id }?.name == name)
    }

    private static func beans(named name: String, in store: FernletStore) -> RecipeDefinition {
        store.addRecipe(name: name, servings: 2,
                        ingredients: [ManualRecipeIngredientInput(name: "Beans", quantity: 200, unit: "g",
                                                                  protein: 14, carbs: 40, fat: 1)])
    }

    /// What a friend's Fernlet makes of `offer`: the packet their review opens with.
    private static func received(_ offer: RecipeMessagesCardOffer) throws -> RecipeExchangePacket {
        switch offer {
        case .ready(let packet):
            let opened = FernletMessagesReceivedItem.resolve(messageURL: try ExchangeMessageEnvelope(recipe: packet).messageURL())
            guard case .recipe(let received, _) = opened else { throw Unopened(how: "card: \(opened)") }
            return received
        case .file(let packet):
            let file = try ExchangeMessageFile(recipe: packet)
            let opened = FernletExchangeFileItem.resolve(data: file.data, pathExtension: ExchangeMessageFile.recipeFilenameExtension)
            guard case .recipe(let record) = opened else { throw Unopened(how: "file: \(opened)") }
            return record.packet
        case .webImported, .tooLarge, .unavailable:
            throw Unopened(how: "not offered: \(offer)")
        }
    }

    private struct Unopened: Error { let how: String }

    /// Every Share-screen entry point builds its draft here, from either half of the recipe book.
    @Test func theDraftCarriesTheRecipeAndItsNearbyPayload() throws {
        let store = makeTestStore()
        let salad = RecipeMultipartFixtures.saladWithHomemadeDressing()
        let local = store.recipeShareDraft(for: salad.recipe)
        #expect(local.title == salad.recipe.name && local.recipe == salad.recipe)
        #expect(local.payload.recipe.kind == .local)

        let web = RecipeShareTextTests.webRecipe()
        let saved = store.recipeShareDraft(for: web)
        #expect(saved.title == web.name && saved.recipe == web)
        #expect(saved.payload.recipe.kind == .saved)
        #expect(saved.payload.recipe.saved?.sourceURLString == web.webImport?.sourceURLString)
    }

    /// Forty-five steps of a thousand incompressible characters: inside every recipe limit, far past
    /// what a Messages card carries.
    static func oversizeRecipe() -> RecipeDefinition {
        let steps = (0..<45).map { index in
            RecipeStep(text: (0..<28).map { _ in UUID().uuidString }.joined(separator: " ") + " \(index)")
        }
        return RecipeDefinition(name: "Forty-five long steps", servings: 2, ingredients: [], source: "manual",
                                createdAt: Date(timeIntervalSince1970: 1_779_664_800),
                                updatedAt: Date(timeIntervalSince1970: 1_779_664_800), steps: steps)
    }
}
