import CryptoKit
import FernletDomainModel
import FernletExchange
import FoodCatalog
import Foundation
import Testing
@testable import Fernlet

/// A recipe sent by Messages card or file brings the saved recipes it uses as recipes of their own
/// (`RecipeExchangePacket.usedRecipes`, owner 2026-12-12).
///
/// They ride beside the packet's hashed recipe, so three things are pinned here: a new build gets them
/// back through a card and a file, two levels deep; a build from before the key (mirrored below, field
/// for field) still verifies and opens the complete flat recipe; and bytes nobody honest writes are refused.
@MainActor
struct MessagesUsedRecipesTests {

    // MARK: - Round trips

    @Test func twoLevelsOfRecipesSurviveACard() throws {
        let sender = try Kitchen()
        guard case .ready(let packet) = sender.store.recipeMessagesCardOffer(for: sender.lasagna, includesNotes: true) else {
            Issue.record("The lasagna must fit a card.")
            return
        }
        let url = try ExchangeMessageEnvelope(recipe: packet).messageURL()
        guard case .recipe(let received, let card) = FernletMessagesReceivedItem.resolve(messageURL: url) else {
            Issue.record("The card did not open as a recipe.")
            return
        }
        #expect(received == packet)
        #expect(card.title == "Lasagna" && card.ingredientCount == 2)
        try Self.expectThreeRecipes(from: received, sentBy: sender)
    }

    @Test func twoLevelsOfRecipesSurviveAFileAndTheReviewInbox() throws {
        let sender = try Kitchen()
        let packet = try sender.store.recipeExchangePacket(for: sender.lasagna, includesNotes: true)
        let file = try ExchangeMessageFile(recipe: packet)
        guard case .recipe(let record) = FernletExchangeFileItem.resolve(data: file.data, pathExtension: "fernletrecipe") else {
            Issue.record("The file did not open as a recipe.")
            return
        }
        #expect(record.packet == packet)
        try Self.expectThreeRecipes(from: record.packet, sentBy: sender)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let inbox = FernletMessagesInboxStore(directory: directory)
        let queued = try inbox.enqueue(packet)
        #expect(try inbox.record(id: queued.id)?.packet == packet)
        #expect(inbox.clear())
    }

    /// Saving the same recipe twice, or one whose inner recipe is already in the book, makes no second copy.
    @Test func whatIsAlreadyInTheBookIsReused() throws {
        let sender = try Kitchen()
        let lasagna = try sender.store.recipeExchangePacket(for: sender.lasagna, includesNotes: true)
        let sauce = try sender.store.recipeExchangePacket(for: sender.sauce, includesNotes: true)
        let receiver = makeTestStore()
        _ = try Self.save(sauce, in: receiver)
        #expect(Set(receiver.recipes.map(\.name)) == ["Stock", "Red sauce"])

        let saved = try Self.save(lasagna, in: receiver)
        #expect(receiver.recipes.count == 3)
        #expect(saved.ingredients.first?.foodItemId == sender.sauce.id, "the sauce saved first is the one used")
        _ = try Self.save(lasagna, in: receiver)
        _ = try Self.save(lasagna, in: receiver, id: UUID())
        #expect(receiver.recipes.filter { $0.name == "Red sauce" }.count == 1)
        #expect(receiver.recipes.filter { $0.name == "Stock" }.count == 1)
        #expect(receiver.recipes.filter { $0.name == "Lasagna" }.count == 2, "only the copy asked for by a new id")
    }

    /// A recipe already here under the packet's id is kept, so the recipes it uses aren't left loose beside it.
    @Test func aRecipeAlreadyHereBringsNothingLoose() throws {
        let sender = try Kitchen()
        let packet = try sender.store.recipeExchangePacket(for: sender.lasagna, includesNotes: true)
        let receiver = makeTestStore()
        _ = try Self.save(packet.withoutUsedRecipes(), in: receiver)
        #expect(receiver.recipes.map(\.name) == ["Lasagna"])
        _ = try Self.save(packet, in: receiver)
        #expect(receiver.recipes.map(\.name) == ["Lasagna"])
    }

    // MARK: - What older builds and plain recipes get

    @Test func anOlderBuildVerifiesAndOpensTheWholeFlatRecipe() throws {
        let sender = try Kitchen()
        let packet = try sender.store.recipeExchangePacket(for: sender.lasagna, includesNotes: true)
        let data = try packet.encodedData()
        #expect(String(decoding: data, as: UTF8.self).contains(#""usedRecipes":"#))

        let older = try JSONDecoder().decode(OlderPacket.self, from: data)
        #expect([1, 2, 3].contains(older.formatVersion))
        let preImage = OlderHashInput(format: older.format, version: older.formatVersion, packetID: older.packetID,
                                      originContentID: older.originContentID, includesNotes: older.includesNotes,
                                      recipe: older.recipe)
        let digest = SHA256.hash(data: try ExchangeMultipartRecipeTests.encode(preImage))
        #expect(digest.map { String(format: "%02x", $0) }.joined() == older.contentHash, "its hash check still passes")
        #expect(older.recipe.ingredients.map(\.name) == ["Red sauce", "Noodles"])
        #expect(older.recipe.steps?.map(\.text) == ["Stock: Boil the bones", "Red sauce: Simmer", "Lasagna: Bake"])
        #expect(!older.recipe.carriesSubRecipes)
    }

    /// The hashed half is what was sent before this, so the packet's version and hash don't move.
    @Test func theFlatHalfIsThePacketSentBefore() throws {
        let sender = try Kitchen()
        let packet = try sender.store.recipeExchangePacket(for: sender.lasagna, includesNotes: true)
        let before = try RecipeExchangePacket(recipe: sender.store.sharingDefinition(for: sender.lasagna),
                                              foodItems: sender.store.foods(of: sender.lasagna), includesNotes: true)
        #expect(before.usedRecipes == nil)
        #expect(packet.withoutUsedRecipes() == before)
        #expect(packet.formatVersion == before.formatVersion && packet.contentHash == before.contentHash)
    }

    @Test func aRecipeThatUsesNoneHasNoKey() throws {
        let sender = try Kitchen()
        let packet = try sender.store.recipeExchangePacket(for: sender.stock, includesNotes: true)
        #expect(packet.usedRecipes == nil && packet.importPayload == packet.recipe)
        #expect(!String(decoding: try packet.encodedData(), as: UTF8.self).contains("usedRecipes"))
    }

    // MARK: - What is sent

    @Test func notesOffWithholdsEveryRecipesWords() throws {
        let sender = try Kitchen()
        guard case .ready(let packet) = sender.store.recipeMessagesCardOffer(for: sender.lasagna, includesNotes: false) else {
            Issue.record("Expected a card.")
            return
        }
        let used = try #require(packet.usedRecipes)
        #expect(packet.recipe.steps == nil && used.subRecipes.allSatisfy { $0.steps == nil && $0.notes.isEmpty })
        #expect(!packet.carriesNotes)

        // The Shortcut's "Include notes" off keeps the steps, as it always has, and no notes.
        let exported = try sender.store.recipeExchangePacket(for: sender.lasagna, includesNotes: false)
        #expect(exported.usedRecipes?.subRecipes.allSatisfy { $0.notes.isEmpty } == true)
        #expect(!exported.carriesNotes)
    }

    @Test func notesOfAnInnerRecipeAreSaidToTravel() throws {
        let sender = try Kitchen()
        let packet = try sender.store.recipeExchangePacket(for: sender.lasagna, includesNotes: true)
        #expect(!packet.includesNotes, "the lasagna has no notes of its own")
        #expect(packet.usedRecipes?.subRecipes.map(\.notes) == ["Nan's way", ""])
        #expect(packet.carriesNotes)
    }

    @Test func aWebImportedInnerRecipeStaysAFixedIngredient() throws {
        let store = makeTestStore()
        let web = RecipeShareTextTests.webRecipe()
        store.addSavedRecipe(web)
        let saved = try #require(store.savedRecipes.first)
        let toast = store.addRecipe(name: "Toast", servings: 1,
                                    ingredients: [ManualRecipeIngredientInput(name: saved.name, selectedFoodItemId: saved.id,
                                                                              quantity: 1, unit: "serving")], steps: [])
        let packet = try store.recipeExchangePacket(for: toast, includesNotes: true)
        #expect(packet.usedRecipes == nil)
        #expect(packet.recipe.ingredients.map(\.name) == [saved.name])
    }

    /// A recipe that isn't in the person's own book (one a household shows) goes alone.
    @Test func aRecipeOutsideTheBookGoesAlone() throws {
        let sender = try Kitchen()
        var elsewhere = sender.lasagna
        elsewhere.id = UUID()
        let packet = try sender.store.recipeExchangePacket(for: elsewhere, includesNotes: true)
        #expect(packet.usedRecipes == nil)
        #expect(packet.recipe.ingredients.map(\.name) == ["Red sauce", "Noodles"])
    }

    /// Nothing about a recipe but its name, servings, notes, ingredients and steps has a way in.
    @Test func aRecipeSentAlongCarriesNoMarks() throws {
        let sender = try Kitchen()
        let packet = try sender.store.recipeExchangePacket(for: sender.lasagna, includesNotes: true)
        let used = try #require(packet.usedRecipes)
        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(used)) as? [String: Any])
        let recipes = try #require(json["subRecipes"] as? [[String: Any]])
        let allowed: Set<String> = ["format", "version", "name", "servings", "notes", "ingredients", "steps"]
        #expect(recipes.allSatisfy { Set($0.keys).isSubset(of: allowed) })
        #expect(!String(decoding: try packet.encodedData(), as: UTF8.self).contains(sender.sauce.id.uuidString))
    }

    @Test func theMessagesPickerHasTheInnerRecipes() throws {
        let sender = try Kitchen()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        #expect(FernletMessagesCatalogPublisher(directory: directory).publish(from: sender.store))
        let catalog = try #require(try FernletMessagesCatalogFileStore(directory: directory).read())
        let entry = try #require(catalog.recipes.first { $0.card.title == "Lasagna" })
        #expect(entry.packet == (try sender.store.recipeExchangePacket(for: sender.lasagna, includesNotes: true)))
        #expect(entry.packet.usedRecipes?.subRecipes.map(\.name) == ["Stock", "Red sauce"])
    }

    // MARK: - Size

    /// Card with them, then the file with them, then (past the file's own limit) the flat recipe alone.
    @Test func aRecipeTooLongWithItsRecipesBecomesAFileThatHoldsThem() throws {
        let sender = try Kitchen(sauceSteps: 10, plainWords: true)
        let alone = FernletStore.messagesCardOffer(for: sender.store.sharingDefinition(for: sender.lasagna),
                                                   foodItems: sender.store.foods(of: sender.lasagna), includesNotes: true)
        guard case .ready = alone else {
            Issue.record("The flat recipe alone must fit a card, or this tests nothing.")
            return
        }
        guard case .file(let packet) = sender.store.recipeMessagesCardOffer(for: sender.lasagna, includesNotes: true) else {
            Issue.record("Expected a file.")
            return
        }
        #expect(packet.usedRecipes?.subRecipes.count == 2)
        #expect(FernletExchangeFileItem.resolve(data: try ExchangeMessageFile(recipe: packet).data,
                                                pathExtension: "fernletrecipe") != .invalid)
    }

    @Test func pastTheFileLimitTheFlatRecipeStillGoes() throws {
        let sender = try Kitchen(sauceSteps: 40)
        guard case .file(let packet) = sender.store.recipeMessagesCardOffer(for: sender.lasagna, includesNotes: true) else {
            Issue.record("Expected a file.")
            return
        }
        #expect(packet.usedRecipes == nil)
        #expect(packet.recipe.steps?.count == 43, "whole, the sauce's steps in their own part")
        #expect(try RecipeExchangePacket.decode(packet.encodedData()) == packet)
    }

    /// An inner recipe a receiver would refuse (notes past the wire's 2,000 characters) doesn't stop the share.
    @Test func anInnerRecipePastTheLimitsLeavesTheFlatRecipe() throws {
        let store = makeTestStore()
        let longNotes = String(repeating: "a", count: SharedRecipeLimits.maxNotesCharacters + 1)
        let sauce = store.addRecipe(name: "Sauce", servings: 2, notes: longNotes, ingredients: [Kitchen.food("Tomato")], steps: [])
        let pasta = store.addRecipe(name: "Pasta", servings: 2, ingredients: [Kitchen.use(sauce, servings: 1)], steps: [])
        let packet = try store.recipeExchangePacket(for: pasta, includesNotes: true)
        #expect(packet.usedRecipes == nil)
        #expect(try RecipeExchangePacket.decode(packet.encodedData()) == packet)
    }

    // MARK: - Bytes nobody honest writes

    @Test func editedOrBorrowedRecipesFailTheirHash() throws {
        let sender = try Kitchen()
        var edited = try sender.store.recipeExchangePacket(for: sender.lasagna, includesNotes: true)
        edited.usedRecipes?.subRecipes[0].name = "Something else"
        #expect(throws: ExchangePacketError.invalidHash) { try Self.reread(edited) }

        var borrowed = try sender.store.recipeExchangePacket(for: sender.stock, includesNotes: true)
        borrowed.usedRecipes = try sender.store.recipeExchangePacket(for: sender.lasagna, includesNotes: true).usedRecipes
        #expect(throws: ExchangePacketError.invalidHash) { try Self.reread(borrowed) }
    }

    /// Each of these carries a hash that verifies, so the shape check is what refuses it.
    @Test func badShapesAreRefusedEvenWithAGoodHash() throws {
        typealias Used = RecipeExchangeUsedRecipes
        let bad: [(String, (inout Used) -> Void)] = [
            ("no lines", { $0.lines = [] }),
            ("no recipes", { $0.subRecipes = [] }),
            ("a line past the end", { $0.lines[0].line = 2 }),
            ("a negative line", { $0.lines[0].line = -1 }),
            ("a recipe past the end", { $0.lines[0].recipe = 2 }),
            ("a negative recipe", { $0.lines[0].recipe = -1 }),
            ("one line twice", { $0.lines.append($0.lines[0]) }),
            ("a recipe using itself", { $0.subRecipes[1].ingredients[0].subRecipeIndex = 1 }),
            ("a loop", { $0.subRecipes[0].ingredients[0].subRecipeIndex = 1 }),
            ("no ingredients", { $0.subRecipes[0].ingredients = [] }),
            ("a blank name", { $0.subRecipes[0].name = "  " }),
            ("too many", { used in used.subRecipes = Array(repeating: used.subRecipes[0], count: SharedRecipeLimits.maxSubRecipes + 1) }),
            ("too many steps", { $0.subRecipes[0].steps = Array(repeating: RecipeStep(text: "Stir"), count: SharedRecipeLimits.maxSteps + 1) }),
            ("a step too long", { $0.subRecipes[0].steps = [RecipeStep(text: String(repeating: "a", count: 2_001))] }),
            ("a name too long", { $0.subRecipes[0].name = String(repeating: "a", count: 121) }),
            ("grams past the cap", { $0.subRecipes[0].ingredients[0].protein = .max }),
            ("a negative amount", { $0.subRecipes[0].ingredients[0].quantity = -1 }),
            ("too many servings", { $0.subRecipes[0].servings = 60 }),
            ("another format", { $0.subRecipes[0].version = 2 })
        ]
        let packet = try Kitchen().lasagnaPacket()
        _ = try Self.reread(Self.forged(packet) { _ in })
        for (name, change) in bad {
            #expect(throws: (any Error).self, "\(name)") { try Self.reread(Self.forged(packet, change)) }
        }
    }

    /// A recipe inside an inner recipe is never read, so a payload can't nest the decode deeper.
    @Test func anInnerRecipesOwnRecipesAreNeverRead() throws {
        var packet = try Kitchen().lasagnaPacket()
        let inner = try #require(packet.usedRecipes?.subRecipes[0])
        packet.usedRecipes?.subRecipes[1].subRecipes = [inner]
        let data = try ExchangeMultipartRecipeTests.encode(packet)
        let decoded = try RecipeExchangePacket.decode(data)
        #expect(decoded.usedRecipes?.subRecipes[1].subRecipes == nil)
    }

    // MARK: - Helpers

    /// A lasagna that uses a red sauce that uses a stock.
    private struct Kitchen {
        let store: FernletStore
        let stock: RecipeDefinition
        let sauce: RecipeDefinition
        let lasagna: RecipeDefinition

        /// `sauceSteps` adds that many long steps, in words that don't compress unless `plainWords`.
        @MainActor init(sauceSteps: Int = 0, plainWords: Bool = false) throws {
            store = makeTestStore()
            stock = store.addRecipe(name: "Stock", servings: 4, notes: "Nan's way", ingredients: [Self.food("Bones")],
                                    steps: [RecipeStep(text: "Boil the bones", durationSeconds: 12 * 3_600)])
            let long = (0..<sauceSteps).map { _ in
                RecipeStep(text: (0..<24).map { _ in plainWords ? "Stir it slowly until it thickens." : UUID().uuidString }
                    .joined(separator: " "))
            }
            sauce = store.addRecipe(name: "Red sauce", servings: 4,
                                    ingredients: [Self.use(stock, servings: 2), Self.food("Tomato")],
                                    steps: [RecipeStep(text: "Simmer")] + long.dropLast())
            lasagna = store.addRecipe(name: "Lasagna", servings: 2,
                                      ingredients: [Self.use(sauce, servings: 2), Self.food("Noodles")],
                                      steps: [RecipeStep(text: "Bake")] + long.suffix(1))
        }

        @MainActor func lasagnaPacket() throws -> RecipeExchangePacket {
            try store.recipeExchangePacket(for: lasagna, includesNotes: true)
        }

        static func food(_ name: String) -> ManualRecipeIngredientInput {
            ManualRecipeIngredientInput(name: name, quantity: 200, unit: "g", protein: 8, carbs: 40, fat: 4)
        }

        static func use(_ recipe: RecipeDefinition, servings: Double) -> ManualRecipeIngredientInput {
            ManualRecipeIngredientInput(name: recipe.name, selectedFoodItemId: recipe.id, quantity: servings, unit: "serving")
        }
    }

    /// Saves a received packet as `ExchangeIntentService.importRecipe` does.
    private static func save(_ packet: RecipeExchangePacket, in store: FernletStore, id: UUID? = nil) throws -> RecipeDefinition {
        let text = String(decoding: try JSONEncoder().encode(packet.importPayload), as: UTF8.self)
        return try store.importRecipe(from: text, id: id ?? packet.originContentID)
    }

    private static func expectThreeRecipes(from packet: RecipeExchangePacket, sentBy sender: Kitchen) throws {
        let receiver = makeTestStore()
        let lasagna = try save(packet, in: receiver)
        let sauce = try #require(receiver.recipes.first { $0.name == "Red sauce" })
        let stock = try #require(receiver.recipes.first { $0.name == "Stock" })
        #expect(receiver.recipes.count == 3)
        #expect(lasagna.ingredients.first?.foodItemId == sauce.id && lasagna.ingredients.first?.quantity == 2)
        #expect(sauce.ingredients.first?.foodItemId == stock.id)
        #expect(stock.notes == "Nan's way" && stock.servings == 4)
        #expect(stock.steps?.map(\.durationSeconds) == [12 * 3_600], "a long timer travels too")
        #expect(lasagna.steps?.map(\.text) == ["Bake"] && !lasagna.isMultipart, "the inner steps are the inner recipes' now")
        #expect(receiver.cookingSteps(for: lasagna).map(\.step.text) == ["Boil the bones", "Simmer", "Bake"])
        #expect(receiver.macroTotals(for: lasagna) == sender.store.macroTotals(for: sender.lasagna))
    }

    private static func reread(_ packet: RecipeExchangePacket) throws -> RecipeExchangePacket {
        try RecipeExchangePacket.decode(ExchangeMultipartRecipeTests.encode(packet))
    }

    /// `packet` with its used recipes changed and their hash made right again, computed here and not by
    /// the code under test.
    private static func forged(
        _ packet: RecipeExchangePacket, _ change: (inout RecipeExchangeUsedRecipes) -> Void
    ) throws -> RecipeExchangePacket {
        var copy = packet
        var used = try #require(copy.usedRecipes)
        change(&used)
        let preImage = UsedHashInput(packetHash: packet.contentHash, lines: used.lines, subRecipes: used.subRecipes)
        used.contentHash = SHA256.hash(data: try ExchangeMultipartRecipeTests.encode(preImage))
            .map { String(format: "%02x", $0) }.joined()
        copy.usedRecipes = used
        return copy
    }

    /// The used recipes' hash pre-image. Frozen: a changed field breaks every packet already sent.
    private struct UsedHashInput: Encodable {
        var format = "fernlet.exchange.recipe.used"
        var version = 1
        var packetHash: String
        var lines: [RecipeExchangeUsedRecipes.Line]
        var subRecipes: [SharedRecipePayload]
    }

    /// The packet a build from before 2026-12-12 decodes: no `usedRecipes`.
    private struct OlderPacket: Decodable {
        var format: String
        var formatVersion: Int
        var packetID: UUID
        var originContentID: UUID
        var includesNotes: Bool
        var recipe: SharedRecipePayload
        var contentHash: String
    }

    /// What that build hashes.
    private struct OlderHashInput: Encodable {
        var format: String
        var version: Int
        var packetID: UUID
        var originContentID: UUID
        var includesNotes: Bool
        var recipe: SharedRecipePayload
    }
}
