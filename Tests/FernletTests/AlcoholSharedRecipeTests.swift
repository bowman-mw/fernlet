// AlcoholSharedRecipeTests.swift
// FernletTests
//
// Alcohol counts toward calories (`AlcoholCaloriesTests`, the owner's decision, 2026-11-30). A recipe
// sent to a friend carried protein, carbohydrate and fat for each ingredient and nothing else, on
// every route, so the friend's copy of a recipe made with wine read low. The owner picked "every
// route carries it" (second step, choice C). What is held here:
//
// 1. The key. `SharedRecipeIngredient.alcohol` is an optional number, written only when a line has
//    some, so every line without alcohol encodes byte for byte as it did.
// 2. The card, the file and the Shortcut (`RecipeExchangePacket`, hash-covered). A recipe without
//    alcohol goes out as version 1 or 2 exactly as before. A recipe with alcohol is version 3, in one
//    part or several, its hash covering the alcohol; each recipe has one valid version, so a version
//    1 or 2 packet carrying alcohol is refused and so is a version 3 packet carrying none. An older
//    build refuses a version 3 card as a format it does not know.
// 3. Nearby sharing and the pasted payload. They have no hash; the key rides, an older build ignores
//    it, and a key from a later build is ignored here.
// 4. The saved (web) recipe share states its serving's alcohol the same way.
// 5. The receiver mints its foods with the alcohol, so the friend's copy counts the sender's
//    calories; and the review sheet's total counts it without ever showing it.

import CryptoKit
import Foundation
import Testing
import FernletDomainModel
import FernletExchange
import FernletSocial
import FoodCatalog
@testable import Fernlet

@MainActor
struct AlcoholSharedRecipeTests {

    // MARK: - Fixtures: coq au vin, every id fixed

    static let recipeName = "Coq au vin"
    static let savedAt = Date(timeIntervalSince1970: 1_779_588_000)

    /// Chicken thigh, per 100 g.
    static func chicken() -> FoodItem {
        FoodItem(id: RecipeMultipartFixtures.fixedID(0xA2), name: "Chicken thigh", servingSize: 100, servingUnit: "g",
                 macros: Macros(protein: 20, carbs: 0, fat: 8), micronutrients: Micronutrients(),
                 category: "test", source: .manual, tags: ["recipe"])
    }

    /// Red wine, per 100 g: 3 g of carbohydrate and `alcohol` g of alcohol (10 as the catalog's table wine).
    static func redWine(alcohol: Int = 10) -> FoodItem {
        FoodItem(id: RecipeMultipartFixtures.fixedID(0xA3), name: "Red wine", servingSize: 100, servingUnit: "g",
                 macros: Macros(protein: 0, carbs: 3, fat: 0, alcohol: alcohol), micronutrients: Micronutrients(),
                 category: "test", source: .manual, tags: ["recipe"])
    }

    /// A recipe and the foods its lines are bound to.
    struct Sent {
        let recipe: RecipeDefinition
        let foodItems: [FoodItem]
    }

    /// 600 g of chicken and 400 g of wine for four: P120 C12 F48 and 40 g of alcohol, 1,240 kcal
    /// (960 from the three grams). One part by default; `inParts` makes it a marinade and a braise.
    /// `wineAlcohol: 0` is the same dish made with a wine that states no alcohol.
    static func coqAuVin(inParts: Bool = false, wineAlcohol: Int = 10) -> Sent {
        let chickenLine = RecipeIngredient(id: RecipeMultipartFixtures.fixedID(0xA6), foodItemId: chicken().id,
                                           quantity: 600, unit: "g")
        let wineLine = RecipeIngredient(id: RecipeMultipartFixtures.fixedID(0xA7), foodItemId: redWine().id,
                                        quantity: 400, unit: "g")
        let marinate = RecipeStep(id: RecipeMultipartFixtures.fixedID(0xA4), text: "Pour the wine over the chicken.")
        let simmer = RecipeStep(id: RecipeMultipartFixtures.fixedID(0xA5), text: "Simmer the chicken in the wine.",
                                durationSeconds: 2400)
        let parts = [
            RecipeComponent(id: RecipeMultipartFixtures.fixedID(0xAD), name: "Marinade",
                            ingredientIDs: [wineLine.id], stepIDs: [marinate.id]),
            RecipeComponent(id: RecipeMultipartFixtures.fixedID(0xAE), name: "Braise",
                            ingredientIDs: [chickenLine.id], stepIDs: [simmer.id])
        ]
        let recipe = RecipeDefinition(
            id: RecipeMultipartFixtures.fixedID(0xA1), name: recipeName, servings: 4,
            ingredients: inParts ? [wineLine, chickenLine] : [chickenLine, wineLine],
            notes: "Better the next day.", source: "manual", createdAt: savedAt, updatedAt: savedAt,
            steps: inParts ? [marinate, simmer] : [simmer],
            components: inParts ? parts : nil
        )
        return Sent(recipe: recipe, foodItems: [chicken(), redWine(alcohol: wineAlcohol)])
    }

    /// The whole dish uncooked: every gram of its lines, the wine's 40 g of alcohol in full (what the
    /// lines carry on the wire; the recipe's own steps then cook part of it off, `CookedAlcohol`).
    static let dish = MacroTotals(protein: 120, carbs: 12, fat: 48, alcohol: 40)

    static func packet(_ sent: Sent, includesNotes: Bool = true) throws -> RecipeExchangePacket {
        try RecipeExchangePacket(recipe: sent.recipe, foodItems: sent.foodItems, includesNotes: includesNotes)
    }

    // MARK: - Mirrors of what a build from before the key decodes

    /// `SharedRecipeIngredient` before 2026-11-30, in the form the hash-covered packet carries it: six
    /// keys, no `alcohol`.
    private struct PreAlcoholIngredient: Codable, Equatable {
        var name: String
        var quantity: Double
        var unit: String
        var protein: Int
        var carbs: Int
        var fat: Int
    }

    /// The payload a build from before the key decodes a share into (parts included: that build knows them).
    private struct PreAlcoholPayload: Codable {
        var format: String
        var version: Int
        var name: String
        var servings: Int
        var notes: String
        var ingredients: [PreAlcoholIngredient]
        var steps: [RecipeStep]?
        var components: [SharedRecipeComponent]?
    }

    /// The exchange packet that build decodes.
    private struct PreAlcoholPacket: Codable {
        var format: String
        var formatVersion: Int
        var packetID: UUID
        var originContentID: UUID
        var includesNotes: Bool
        var recipe: PreAlcoholPayload
        var contentHash: String
    }

    /// The hash pre-image that build computes, field for field.
    private struct PreAlcoholHashInput: Codable {
        var format: String
        var version: Int
        var packetID: UUID
        var originContentID: UUID
        var includesNotes: Bool
        var recipe: PreAlcoholPayload
    }

    /// What that build does with a packet it accepts: decode through its own shapes, then re-hash the
    /// frozen pre-image with the exchange's canonical encoder settings.
    private static func olderBuildRehash(_ packetData: Data) throws -> String {
        let old = try JSONDecoder().decode(PreAlcoholPacket.self, from: packetData)
        let input = PreAlcoholHashInput(format: old.format, version: old.formatVersion, packetID: old.packetID,
                                        originContentID: old.originContentID, includesNotes: old.includesNotes,
                                        recipe: old.recipe)
        return hex(SHA256.hash(data: try ExchangeMultipartRecipeTests.encode(input)))
    }

    private static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    /// `packet` restamped as `version`, with a hash that verifies under it, so the decode's own shape
    /// rule is what answers.
    private static func restamped(_ packet: RecipeExchangePacket, as version: Int) throws -> Data {
        var forged = packet
        forged.formatVersion = version
        forged.contentHash = try ExchangeMultipartRecipeTests.independentHash(of: forged, version: version)
        return try ExchangeMultipartRecipeTests.encode(forged)
    }

    // MARK: - (1) The key

    @Test func aLineStatesItsAlcoholOnlyWhenItHasSome() throws {
        let plain = SharedRecipeIngredient(name: "Rolled oats", quantity: 80, unit: "g", protein: 10, carbs: 54, fat: 6)
        let zero = SharedRecipeIngredient(name: "Rolled oats", quantity: 80, unit: "g", protein: 10, carbs: 54, fat: 6,
                                          alcohol: 0)
        let wine = SharedRecipeIngredient(name: "Red wine", quantity: 400, unit: "g", protein: 0, carbs: 12, fat: 0,
                                          alcohol: 40)
        let plainJSON = #"{"carbs":54,"fat":6,"name":"Rolled oats","protein":10,"quantity":80,"unit":"g"}"#

        #expect(try AlcoholCaloriesTests.sortedJSON(plain) == plainJSON, "the six keys every build wrote")
        #expect(zero == plain && zero.alcohol == nil)
        #expect(try AlcoholCaloriesTests.sortedJSON(zero) == plainJSON)
        #expect(SharedRecipeIngredient(name: "x", quantity: 1, unit: "g", protein: 0, carbs: 0, fat: 0, alcohol: -3).alcohol == nil)
        #expect(try AlcoholCaloriesTests.sortedJSON(wine)
                == #"{"alcohol":40,"carbs":12,"fat":0,"name":"Red wine","protein":0,"quantity":400,"unit":"g"}"#)
        #expect(try JSONDecoder().decode(SharedRecipeIngredient.self, from: JSONEncoder().encode(wine)) == wine)
        // A stated 0 is "none": one spelling for a line without alcohol.
        let statedZero = Data(#"{"alcohol":0,"carbs":54,"fat":6,"name":"Rolled oats","protein":10,"quantity":80,"unit":"g"}"#.utf8)
        #expect(try JSONDecoder().decode(SharedRecipeIngredient.self, from: statedZero) == plain)
    }

    @Test func carriesAlcoholAndDroppingAlcoholReachSubRecipes() {
        let wine = SharedRecipeIngredient(name: "Red wine", quantity: 400, unit: "g", protein: 0, carbs: 12, fat: 0, alcohol: 40)
        let wineWithout = SharedRecipeIngredient(name: "Red wine", quantity: 400, unit: "g", protein: 0, carbs: 12, fat: 0)
        let stock = SharedRecipeIngredient(name: "Stock", quantity: 500, unit: "g", protein: 5, carbs: 2, fat: 1)
        let sauce = SharedRecipePayload(name: "Wine sauce", servings: 2, notes: "", ingredients: [wine])
        let sauceWithout = SharedRecipePayload(name: "Wine sauce", servings: 2, notes: "", ingredients: [wineWithout])
        let plain = SharedRecipePayload(name: "Soup", servings: 2, notes: "", ingredients: [stock])
        let nested = SharedRecipePayload(name: "Soup", servings: 2, notes: "", ingredients: [stock], subRecipes: [sauce])

        #expect(!plain.carriesAlcohol && plain.droppingAlcohol() == plain)
        #expect(sauce.carriesAlcohol && sauce.droppingAlcohol() == sauceWithout)
        #expect(nested.carriesAlcohol)
        #expect(!nested.droppingAlcohol().carriesAlcohol)
        #expect(nested.droppingAlcohol().subRecipes == [sauceWithout])
    }

    // MARK: - (2) The card, the file and the Shortcut

    /// Schemes 1 and 2 are untouched: the pinned version-1 digest, the version-2 construction, and a
    /// build from before the key re-hashing both to the packet's own hash.
    @Test func aRecipeWithoutAlcoholGoesOutExactlyAsBefore() throws {
        let onePart = try ExchangeMessageEnvelopeV2Tests.goldenRecipePacket()
        #expect(onePart.formatVersion == 1)
        #expect(onePart.contentHash == ExchangeMessageEnvelopeV2Tests.goldenV1RecipeHash)
        #expect(try Self.olderBuildRehash(onePart.encodedData()) == onePart.contentHash)

        let inParts = try ExchangeMultipartRecipeTests.saladPacket()
        #expect(inParts.formatVersion == 2)
        #expect(try ExchangeMultipartRecipeTests.independentHash(of: inParts, version: 2) == inParts.contentHash)
        #expect(try Self.olderBuildRehash(inParts.encodedData()) == inParts.contentHash)

        // The same dish with a wine that states no alcohol is an ordinary version-1 recipe.
        let sober = try Self.packet(Self.coqAuVin(wineAlcohol: 0))
        #expect(sober.formatVersion == RecipeExchangePacket.formatVersion && !sober.recipe.carriesAlcohol)
        #expect(try Self.olderBuildRehash(sober.encodedData()) == sober.contentHash)
        #expect(try RecipeExchangePacket.decode(sober.encodedData()) == sober)
        for packet in [onePart, inParts, sober] {
            let bytes = try String(decoding: packet.encodedData(), as: UTF8.self)
            #expect(!bytes.contains("alcohol"))
            #expect(packet.recipe.droppingAlcohol() == packet.recipe)
        }
    }

    @Test func aRecipeMadeWithWineTravelsAsVersionThreeAndRoundTrips() throws {
        let packet = try Self.packet(Self.coqAuVin())
        let data = try packet.encodedData()
        let decoded = try RecipeExchangePacket.decode(data)

        #expect(RecipeExchangePacket.alcoholFormatVersion == 3)
        #expect(packet.formatVersion == 3)
        #expect(packet.recipe.components == nil, "parts are optional under version 3")
        #expect(packet.recipe.carriesAlcohol)
        #expect(packet.recipe.ingredients.map(\.alcohol) == [nil, 40])
        #expect(decoded == packet)
        #expect(decoded.recipe.ingredients.map(\.alcohol) == [nil, 40])
        #expect(String(decoding: data, as: UTF8.self).contains(#"{"alcohol":40,"carbs":12,"fat":0,"name":"Red wine""#))
        // Fractions and sub-recipes are stripped under 3 exactly as under 1 and 2.
        #expect(!packet.recipe.carriesPreciseMacros && !packet.recipe.carriesSubRecipes)
    }

    @Test func aRecipeInPartsMadeWithWineIsVersionThreeWithItsParts() throws {
        let packet = try Self.packet(Self.coqAuVin(inParts: true))
        let decoded = try RecipeExchangePacket.decode(packet.encodedData())

        #expect(packet.formatVersion == RecipeExchangePacket.alcoholFormatVersion)
        #expect(packet.recipe.components?.map(\.name) == ["Marinade", "Braise"])
        #expect(decoded == packet)
        #expect(decoded.recipe.componentSlices?.map(\.ingredients.count) == [1, 1])
        #expect(decoded.recipe.componentSlices?.first?.ingredients.first?.alcohol == 40)
    }

    /// Scheme 3 is scheme 1's construction with `version: 3` in the pre-image and the line's alcohol
    /// inside the recipe: checked against a pre-image spelled out here, and against one this file
    /// encodes itself, never against the code under test.
    @Test func theVersionThreeHashCoversTheAlcoholUnderItsOwnVersion() throws {
        let packet = try Self.packet(Self.coqAuVin())
        let preImage = ExchangeMultipartRecipeTests.PreImage(
            format: packet.format, version: 3, packetID: packet.packetID, originContentID: packet.originContentID,
            includesNotes: packet.includesNotes, recipe: packet.recipe)

        let encodedPreImage = try String(decoding: ExchangeMultipartRecipeTests.encode(preImage), as: UTF8.self)
        #expect(encodedPreImage == Self.versionThreePreImage)
        #expect(Self.hex(SHA256.hash(data: Data(Self.versionThreePreImage.utf8))) == packet.contentHash)
        #expect(try ExchangeMultipartRecipeTests.independentHash(of: packet, version: 3) == packet.contentHash)
        #expect(try ExchangeMultipartRecipeTests.independentHash(of: packet, version: 1) != packet.contentHash)
        #expect(try ExchangeMultipartRecipeTests.independentHash(of: packet, version: 2) != packet.contentHash)
        // The hash moves with the alcohol, and with nothing else changed.
        let stronger = try Self.packet(Self.coqAuVin(wineAlcohol: 11))
        let sober = try Self.packet(Self.coqAuVin(wineAlcohol: 0))
        #expect(stronger.formatVersion == 3 && stronger.contentHash != packet.contentHash)
        #expect(sober.formatVersion == 1 && sober.contentHash != packet.contentHash)
        #expect(stronger.recipe.droppingAlcohol() == sober.recipe && packet.recipe.droppingAlcohol() == sober.recipe)
        // GOLDEN: fill from first run. The 64-character digest of `versionThreePreImage` is not pinned
        // here as a literal (it could not be computed when this was written); the pre-image's bytes
        // are. After the first run add `static let versionThreeHash = "<digest>"` and
        // `#expect(packet.contentHash == Self.versionThreeHash)`.
    }

    /// The canonical scheme-3 pre-image of the one-part fixture: sorted keys, the wine line's
    /// `alcohol` first among its keys, `version: 3` last.
    static let versionThreePreImage = #"{"format":"fernlet.exchange.recipe","includesNotes":true,"originContentID":"00000000-0000-0000-0000-0000000000A1","packetID":"00000000-0000-0000-0000-0000000000A1","recipe":{"format":"fernlet.recipe","ingredients":[{"carbs":0,"fat":48,"name":"Chicken thigh","protein":120,"quantity":600,"unit":"g"},{"alcohol":40,"carbs":12,"fat":0,"name":"Red wine","protein":0,"quantity":400,"unit":"g"}],"name":"Coq au vin","notes":"Better the next day.","servings":4,"steps":[{"durationSeconds":2400,"id":"00000000-0000-0000-0000-0000000000A5","text":"Simmer the chicken in the wine."}],"version":1},"version":3}"#

    /// One valid version per recipe, even with a hash that verifies: alcohol may not ride version 1
    /// or 2 (an older reader would call the file corrupt), and version 3 is for nothing else.
    @Test func versionsOneAndTwoMayNotCarryAlcoholAndVersionThreeMustCarryIt() throws {
        let wine = try Self.packet(Self.coqAuVin())
        let wineInParts = try Self.packet(Self.coqAuVin(inParts: true))
        let oats = try ExchangeMessageEnvelopeV2Tests.goldenRecipePacket()
        let salad = try ExchangeMultipartRecipeTests.saladPacket()

        let crossed: [(what: String, data: Data)] = try [
            ("alcohol in version 1", Self.restamped(wine, as: 1)),
            ("alcohol in version 2", Self.restamped(wineInParts, as: 2)),
            ("alcohol and parts in version 1", Self.restamped(wineInParts, as: 1)),
            ("version 3 with no alcohol", Self.restamped(oats, as: 3)),
            ("version 3 in parts with no alcohol", Self.restamped(salad, as: 3))
        ]
        for forged in crossed {
            #expect(throws: ExchangePacketError.invalidPayload, Comment(rawValue: forged.what)) {
                try RecipeExchangePacket.decode(forged.data)
            }
        }
        // Controls: each honest packet opens, and a version this build does not know is refused as such.
        for honest in [wine, wineInParts, oats, salad] {
            #expect(try RecipeExchangePacket.decode(honest.encodedData()) == honest)
        }
        #expect(throws: ExchangePacketError.unsupportedFormat) {
            try RecipeExchangePacket.decode(Self.restamped(wine, as: 4))
        }
    }

    @Test func editingTheAlcoholAfterHashingFailsTheHash() throws {
        let packet = try Self.packet(Self.coqAuVin())
        var raised = packet
        raised.recipe.ingredients[1].alcohol = 41
        var removed = packet
        removed.recipe = packet.recipe.droppingAlcohol()
        var added = packet
        added.recipe.ingredients[0].alcohol = 5

        for tampered in [raised, removed, added] {
            #expect(throws: ExchangePacketError.invalidHash) {
                try RecipeExchangePacket.decode(ExchangeMultipartRecipeTests.encode(tampered))
            }
        }
        // With the alcohol taken out and the hash redone, what is left is a version-3 packet without any.
        #expect(throws: ExchangePacketError.invalidPayload) { try RecipeExchangePacket.decode(Self.restamped(removed, as: 3)) }
    }

    /// A build from before the key reads the version first and knows only 1 and 2, so it answers
    /// "This Fernlet item can't be opened" (the owner accepted that). Its hash would not verify
    /// either, which is why the version, not the hash, has to be the gate.
    @Test func anOlderBuildRefusesAVersionThreeCardAsAFormatItDoesNotKnow() throws {
        let data = try Self.packet(Self.coqAuVin()).encodedData()
        let older = try JSONDecoder().decode(PreAlcoholPacket.self, from: data)

        #expect(![1, 2].contains(older.formatVersion), "the older gate refuses it as unsupportedFormat")
        #expect(older.recipe.ingredients.last == PreAlcoholIngredient(name: "Red wine", quantity: 400, unit: "g",
                                                                      protein: 0, carbs: 12, fat: 0))
        #expect(try Self.olderBuildRehash(data) != older.contentHash)
    }

    /// A version-3 packet rides a Messages card and the Messages catalog like any other.
    @Test func aVersionThreePacketFitsAMessagesCardAndComesBackWhole() throws {
        let packet = try Self.packet(Self.coqAuVin(inParts: true))
        let url = try ExchangeMessageEnvelope(recipe: packet).messageURL()
        let recovered = try ExchangeMessageEnvelope.decode(messageURL: url)

        guard case .recipe(let received) = try recovered.validatedPayload() else {
            Issue.record("Expected a recipe.")
            return
        }
        #expect(received == packet)
        #expect(received.recipe.carriesAlcohol)
        let entry = try FernletMessagesRecipeCatalogEntry(packet: packet)
        let catalog = try FernletMessagesCatalog(recipes: [entry], workouts: [])
        #expect(try FernletMessagesCatalog.decode(catalog.encodedData()) == catalog)
        // The Share screen's "Send in Messages" row offers the card for it.
        let onePart = Self.coqAuVin()
        let offered = try Self.packet(onePart)
        #expect(FernletStore.messagesCardOffer(for: onePart.recipe, foodItems: onePart.foodItems, includesNotes: true)
                == .ready(offered))
    }

    // MARK: - (3) Nearby sharing and the pasted payload

    @Test func theNearbyAndPastedPayloadCarriesTheKeyAndAnOlderBuildIgnoresIt() throws {
        let sent = Self.coqAuVin(inParts: true)
        let payload = RecipeShareCodec.payload(for: sent.recipe, foodItems: sent.foodItems)
        let json = try AlcoholCaloriesTests.sortedJSON(payload)

        #expect(payload.version == 1, "an optional key, never a new payload version")
        #expect(payload.ingredients.map(\.alcohol) == [40, nil])
        #expect(json.components(separatedBy: "alcohol").count == 2, "on the wine's line only")
        #expect(try RecipeShareCodec.decodePayload(from: json) == payload)
        #expect(try RecipeShareCodec.decodePayload(from: LegacyRecipeShareTextFixture.text(for: payload)) == payload)
        // A build from before the key reads the same recipe with three grams a line.
        let older = try JSONDecoder().decode(PreAlcoholPayload.self, from: Data(json.utf8))
        #expect(older.version == 1 && older.ingredients.count == 2)
        #expect(older.ingredients.first == PreAlcoholIngredient(name: "Red wine", quantity: 400, unit: "g",
                                                                protein: 0, carbs: 12, fat: 0))
        // The mesh sends the payload's JSON and reads it back; nothing re-hashes it on the way.
        let share = RecipeShareCodec.proximityPayload(for: sent.recipe, foodItems: sent.foodItems)
        let received = try JSONDecoder().decode(ProximityRecipeSharePayload.self, from: JSONEncoder().encode(share))
        #expect(received.recipe.local == payload)
        let withheld = try #require(received.omittingShareNotes().recipe.local)
        #expect(withheld.ingredients.map(\.alcohol) == [40, nil], "\"Include notes\" off withholds words, not numbers")
        // A recipe without alcohol has no such key anywhere.
        let sober = Self.coqAuVin(inParts: true, wineAlcohol: 0)
        let soberPayload = RecipeShareCodec.payload(for: sober.recipe, foodItems: sober.foodItems)
        let soberJSON = try AlcoholCaloriesTests.sortedJSON(soberPayload)
        #expect(!soberJSON.contains("alcohol"))
        #expect(soberPayload == payload.droppingAlcohol())
    }

    /// Bytes from a later build: keys this build has never heard of, on the payload and on a line,
    /// beside the alcohol. Both the paste reader and the mesh type read the recipe and keep the alcohol.
    @Test func aPayloadWithKeysFromALaterBuildStillDecodesWithItsAlcohol() throws {
        let local = #"{"format":"fernlet.recipe","version":1,"name":"Coq au vin","servings":4,"notes":"","aLaterKey":{"a":1},"ingredients":[{"name":"Red wine","quantity":400,"unit":"g","protein":0,"carbs":12,"fat":0,"alcohol":40,"aLaterKey":true}]}"#
        let pasted = try RecipeShareCodec.decodePayload(from: local)
        #expect(pasted.ingredients.map(\.alcohol) == [40])

        let mesh = #"{"format":"fernlet.proximity.recipe","version":1,"id":"00000000-0000-0000-0000-0000000000B1","sentAt":0,"aLaterKey":[1,2],"recipe":{"kind":"local","aLaterKey":"x","local":\#(local)}}"#
        let received = try JSONDecoder().decode(ProximityRecipeSharePayload.self, from: Data(mesh.utf8))
        #expect(received.recipe.local == pasted)

        let store = makeTestStore()
        #expect(try store.importProximityRecipeShare(received) == .imported(name: Self.recipeName))
        let imported = try #require(store.recipes.first)
        #expect(store.macroTotals(for: imported) == MacroTotals(protein: 0, carbs: 12, fat: 0, alcohol: 40))
    }

    @Test func alcoholOnTheWireIsBoundedLikeTheOtherGrams() throws {
        func line(alcohol: String) -> String {
            #"{"format":"fernlet.recipe","version":1,"name":"Punch","servings":2,"notes":"","ingredients":[{"name":"Rum","quantity":100,"unit":"g","protein":0,"carbs":0,"fat":0,"alcohol":\#(alcohol)}]}"#
        }
        for hostile in ["-1", "\(SharedRecipeLimits.maxMacroGrams + 1)", "\(Int.max)", "1.5", #""40""#] {
            #expect(throws: RecipeImportError.invalidPayload, "alcohol \(hostile)") {
                try RecipeShareCodec.decodePayload(from: line(alcohol: hostile))
            }
        }
        // Inclusive at the cap, like protein, carbs and fat; a stated 0 or null is a line without any.
        #expect(try RecipeShareCodec.decodePayload(from: line(alcohol: "\(SharedRecipeLimits.maxMacroGrams)"))
            .ingredients.first?.alcohol == SharedRecipeLimits.maxMacroGrams)
        #expect(try RecipeShareCodec.decodePayload(from: line(alcohol: "0")).ingredients.first?.alcohol == nil)
        #expect(try RecipeShareCodec.decodePayload(from: line(alcohol: "null")).ingredients.first?.alcohol == nil)
        // A payload built in-process never met the decoder: the exchange validator refuses a negative too.
        var forged = SharedRecipePayload(name: "Punch", servings: 2, notes: "", ingredients: [
            SharedRecipeIngredient(name: "Rum", quantity: 100, unit: "g", protein: 0, carbs: 0, fat: 0, alcohol: 33)
        ])
        #expect(throws: Never.self) { try ExchangeRecipePayloadValidator.validate(forged) }
        forged.ingredients[0].alcohol = -1
        #expect(throws: ExchangePacketError.invalidPayload) { try ExchangeRecipePayloadValidator.validate(forged) }
    }

    // MARK: - (5) The friend's copy

    /// The sender's recipe and the friend's copy count the same calories, by the card and by the
    /// nearby share, for a one-part recipe and one in parts.
    @Test(arguments: [false, true])
    func theFriendsCopyCountsTheSendersCalories(inParts: Bool) throws {
        let sent = Self.coqAuVin(inParts: inParts)
        let senders = MealBuilder.macroTotals(for: sent.recipe, foodItems: sent.foodItems)
        // The wine simmers 40 minutes (the step's timer), so about 32 % of its 40 g counts
        // (`CookedAlcohol`, 2026-11-30): 13 g, 91 kcal beside the three grams' 960.
        #expect(senders == MacroTotals(protein: 120, carbs: 12, fat: 48, alcohol: 13))
        #expect(senders.calories == 1051)

        // The card, the file and the Shortcut: the packet's recipe is handed to the import as JSON
        // (`ExchangeIntentService.importRecipe`).
        let cardStore = makeTestStore()
        let packet = try RecipeExchangePacket.decode(Self.packet(sent).encodedData())
        let byCard = try cardStore.importRecipe(from: String(decoding: JSONEncoder().encode(packet.recipe), as: UTF8.self))
        #expect(cardStore.macroTotals(for: byCard) == senders)
        #expect(cardStore.macroTotals(for: byCard).calories == senders.calories)
        let wine = try #require(cardStore.foodCatalog.items(forRecipe: byCard).first { $0.name == "Red wine" })
        #expect(wine.macros == Macros(protein: 0, carbs: 12, fat: 0, alcohol: 40))
        #expect(wine.calories == 328)
        #expect(byCard.isMultipart == inParts)

        // Nearby.
        let meshStore = makeTestStore()
        let share = RecipeShareCodec.proximityPayload(for: sent.recipe, foodItems: sent.foodItems)
        let received = try JSONDecoder().decode(ProximityRecipeSharePayload.self, from: JSONEncoder().encode(share))
        #expect(try meshStore.importProximityRecipeShare(received) == .imported(name: Self.recipeName))
        let byMesh = try #require(meshStore.recipes.first)
        #expect(meshStore.macroTotals(for: byMesh) == senders)
        #expect(meshStore.macroTotals(for: byMesh).calories == senders.calories)
    }

    /// A food with fractional grams AND alcohol: the fraction rides `preciseMacros` (three grams, as
    /// ever), the alcohol rides the line, and the payload built here is the payload a friend decodes.
    @Test func aLineWithFractionalGramsAndAlcoholArrivesAsItWasBuilt() throws {
        let punch = FoodItem(id: RecipeMultipartFixtures.fixedID(0xA8), name: "House punch", servingSize: 100, servingUnit: "g",
                             macros: Macros(protein: 0, carbs: 9, fat: 0, alcohol: 6), micronutrients: Micronutrients(),
                             category: "test", source: .manual, tags: ["recipe"],
                             preciseMacros: PreciseMacros(protein: 0.2, carbs: 9.4, fat: 0))
        let recipe = RecipeDefinition(
            id: RecipeMultipartFixtures.fixedID(0xA9), name: "Punch bowl", servings: 2,
            ingredients: [RecipeIngredient(id: RecipeMultipartFixtures.fixedID(0xAA), foodItemId: punch.id, quantity: 200, unit: "g")],
            source: "manual", createdAt: Self.savedAt, updatedAt: Self.savedAt)
        let senders = MealBuilder.macroTotals(for: recipe, foodItems: [punch])
        #expect(senders == MacroTotals(protein: 0, carbs: 19, fat: 0, alcohol: 12))

        let built = RecipeShareCodec.payload(for: recipe, foodItems: [punch])
        let line = try #require(built.ingredients.first)
        #expect(line.carbs == 19 && line.alcohol == 12)
        #expect(line.preciseMacros != nil && line.preciseMacros?.alcohol == 0 && line.preciseMacrosAgreeWithWholeGrams)
        let json = try AlcoholCaloriesTests.sortedJSON(built)
        #expect(json.components(separatedBy: "alcohol").count == 2, "never inside preciseMacros")
        #expect(try RecipeShareCodec.decodePayload(from: json) == built)

        let store = makeTestStore()
        let imported = try store.importRecipe(from: json)
        #expect(store.macroTotals(for: imported) == senders)
        let food = try #require(store.foodCatalog.items(forRecipe: imported).first)
        #expect(food.macros == Macros(protein: 0, carbs: 19, fat: 0, alcohol: 12) && food.hasFractionalMacros)
        // The card rounds the fraction away as it always has, and still carries the alcohol.
        let packet = try RecipeExchangePacket(recipe: recipe, foodItems: [punch], includesNotes: true)
        #expect(packet.formatVersion == 3 && !packet.recipe.carriesPreciseMacros)
        #expect(packet.recipe.ingredients.first?.alcohol == 12)
        #expect(try RecipeExchangePacket.decode(packet.encodedData()) == packet)
    }

    // MARK: - (4) The saved (web) recipe share

    static func bourguignon(alcohol: Int) -> RecipeDefinition {
        RecipeDefinition(
            name: "Beef bourguignon", servings: 6, ingredients: [], notes: "From the web.",
            source: MealLogSource.webImport, createdAt: savedAt, updatedAt: savedAt,
            webImport: RecipeWebImport(sourceURLString: "https://example.com/bourguignon",
                                       ingredientLines: ["1 kg beef chuck", "2 cups red wine"],
                                       macros: Macros(protein: 30, carbs: 20, fat: 10, alcohol: alcohol),
                                       micronutrients: Micronutrients(fiber: 3)))
    }

    @Test func aSavedWebRecipeCarriesItsAlcoholToTheFriend() throws {
        let share = RecipeShareCodec.proximityPayload(for: Self.bourguignon(alcohol: 9), foodItems: [])
        let saved = try #require(share.recipe.saved)
        #expect(saved.alcohol == 9)
        #expect(try AlcoholCaloriesTests.sortedJSON(saved).hasPrefix(#"{"alcohol":9,"carbs":20,"fat":10,"#))

        let received = try JSONDecoder().decode(ProximityRecipeSharePayload.self, from: JSONEncoder().encode(share))
        #expect(received.recipe.saved?.alcohol == 9 && received.recipe.saved?.protein == 30)
        #expect(received.clampedForReview().recipe.saved?.alcohol == 9)
        let store = makeTestStore()
        _ = try store.importProximityRecipeShare(received)
        let friends = try #require(store.savedRecipes.first?.webImport)
        #expect(friends.macros == Macros(protein: 30, carbs: 20, fat: 10, alcohol: 9))
        #expect(friends.macros.calories == 353, "290 from the three grams, 63 from the alcohol")
    }

    @Test func aSavedWebRecipeWithoutAlcoholSendsNoKeyAndABadFigureIsRefused() throws {
        let share = RecipeShareCodec.proximityPayload(for: Self.bourguignon(alcohol: 0), foodItems: [])
        let saved = try #require(share.recipe.saved)
        #expect(saved.alcohol == nil)
        let savedJSON = try AlcoholCaloriesTests.sortedJSON(saved)
        #expect(!savedJSON.contains("alcohol"))
        #expect(SharedSavedRecipePayload(name: "x", sourceURLString: "", ingredients: [], summary: "", servings: 1,
                                         protein: 1, carbs: 1, fat: 1, micronutrients: Micronutrients(), alcohol: 0).alcohol == nil)

        func wire(alcohol: Any) throws -> Data {
            let encoded = try JSONEncoder().encode(share)
            var root = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            var recipe = try #require(root["recipe"] as? [String: Any])
            var savedObject = try #require(recipe["saved"] as? [String: Any])
            savedObject["alcohol"] = alcohol
            recipe["saved"] = savedObject
            root["recipe"] = recipe
            return try JSONSerialization.data(withJSONObject: root)
        }
        for hostile in [-1, SharedRecipeLimits.maxMacroGrams + 1, Int.max] {
            #expect(throws: RecipeImportError.invalidPayload, "alcohol \(hostile)") {
                try JSONDecoder().decode(ProximityRecipeSharePayload.self, from: wire(alcohol: hostile))
            }
        }
        let atCap = try JSONDecoder().decode(ProximityRecipeSharePayload.self, from: wire(alcohol: SharedRecipeLimits.maxMacroGrams))
        #expect(atCap.recipe.saved?.alcohol == SharedRecipeLimits.maxMacroGrams)
        let statedZero = try JSONDecoder().decode(ProximityRecipeSharePayload.self, from: wire(alcohol: 0))
        #expect(statedZero.recipe.saved != nil && statedZero.recipe.saved?.alcohol == nil)
    }

    // MARK: - The review sheet

    /// The sheet's total is what the import will count, alcohol included; it draws protein, carbs and
    /// fat only (`RecipeMacroTags`), so the alcohol is in the calories and nowhere else.
    @Test func theReviewSheetsTotalCountsTheAlcoholItNeverShows() throws {
        let sent = Self.coqAuVin()
        let local = RecipeShareCodec.proximityPayload(for: sent.recipe, foodItems: sent.foodItems).recipe
        let localTotal = try #require(ProximityRecipeShareReviewSheet.sharedMacroTotals(of: local))
        // What the import counts: the wine simmered 40 minutes leaves 13 of its 40 g (`CookedAlcohol`).
        #expect(localTotal == MealBuilder.macroTotals(for: sent.recipe, foodItems: sent.foodItems))
        #expect(localTotal == MacroTotals(protein: 120, carbs: 12, fat: 48, alcohol: 13))

        let saved = RecipeShareCodec.proximityPayload(for: Self.bourguignon(alcohol: 9), foodItems: []).recipe
        let savedTotal = try #require(ProximityRecipeShareReviewSheet.sharedMacroTotals(of: saved))
        #expect(savedTotal == MacroTotals(protein: 30, carbs: 20, fat: 10, alcohol: 9))
        #expect(savedTotal.calories == 290 + 9 * Macros.kcalPerGramAlcohol)

        // A payload built in-process is clamped term by term, the alcohol like the rest.
        let hostile = [
            SharedRecipeIngredient(name: "a", quantity: 1, unit: "g", protein: 0, carbs: 0, fat: 0, alcohol: .max),
            SharedRecipeIngredient(name: "b", quantity: 1, unit: "g", protein: 0, carbs: 0, fat: 0, alcohol: .max)
        ]
        #expect(ProximityRecipeShareReviewSheet.boundedMacroSum(hostile, { $0.alcohol ?? 0 }) == 2 * SharedRecipeLimits.maxMacroGrams)
    }
}
