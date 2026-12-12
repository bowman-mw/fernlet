// HouseholdRecipeText.swift
// FernletHousehold
//
// Short digests of a recipe's words (household step 2d; plan section 18, "What goes up, and when", 3).
//
// THE TEXT DIGEST answers one question only: is the recipe in this device's book the one on the shelf, or one
// the shelf had before? It never decides what goes up. It leaves out everything an older Fernlet drops when it
// writes the book back (`HouseholdRecipeOlderBuilds`), the ids of lines and steps, which are made anew at each
// save, the private notes, dates, and where a picture is. It reads a recipe in parts as the parts migration
// leaves it, so that the migration, which runs without an act, changes no digest. FROZEN: digests travel inside
// rows, so a changed byte makes every book look changed to every device.
//
// THE FULL DIGEST is for versions (`basedOn`): it adds the steps' words, what the recipe makes and the recipes
// copied into it. Rows are written by acts only, so nothing an older Fernlet dropped can reach one.

import FernletCrypto
import FernletDomainModel
import Foundation

/// A short digest of a recipe's words: 16 lower-case hex characters.
public nonisolated struct HouseholdTextDigest: Hashable, Sendable, Codable {
    /// The hex.
    public let hex: String

    /// How many bytes of the SHA-256 are kept.
    static let byteCount = 8

    /// Wraps a digest as a body carries it, or returns `nil` for anything else.
    public init?(hex: String) {
        let digits = Array(hex.utf8)
        guard digits.count == Self.byteCount * 2,
              digits.allSatisfy({ ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) }) else { return nil }
        self.hex = hex
    }

    private init(_ bytes: Data) {
        hex = HouseholdHex.string(Data(bytes.prefix(Self.byteCount)))
    }

    /// Written as its hex.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }

    /// Read from its hex.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let digest = HouseholdTextDigest(hex: try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a text digest")
        }
        self = digest
    }

    // MARK: - The two digests

    /// The text digest (see the head of this file).
    public init(text content: HouseholdRecipeContent) {
        self.init(HouseholdDigest.full(FernletCryptoPurpose.Hash.householdRecipeV1, [Data([0x01]), Self.text(content)]))
    }

    /// The full digest (see the head of this file).
    public init(full content: HouseholdRecipeContent) {
        var writer = HouseholdByteWriter()
        writer.appendData(Self.text(content))
        Self.append(steps: content.recipe.steps, makes: content.recipe.makes, to: &writer)
        writer.appendUInt32(UInt32(truncatingIfNeeded: content.blocks.count))
        for block in content.blocks {
            writer.appendData(Self.text(HouseholdRecipeContent(recipe: block, foods: content.foods)))
            Self.append(steps: block.steps, makes: block.makes, to: &writer)
        }
        self.init(HouseholdDigest.full(FernletCryptoPurpose.Hash.householdRecipeV1, [Data([0x02]), writer.bytes]))
    }

    private static func append(steps: [RecipeStep]?, makes: RecipeYield?, to writer: inout HouseholdByteWriter) {
        let words = (steps ?? []).map { folded($0.text) }
        writer.appendUInt32(UInt32(truncatingIfNeeded: words.count))
        for word in words { writer.appendData(word) }
        writer.appendData(makes.map { number($0.quantity) + folded($0.unit) } ?? Data())
    }

    private static func text(_ content: HouseholdRecipeContent) -> Data {
        // In parts, or as the migration leaves it: one text.
        let recipe = content.recipe.components == nil ? content.recipe : RecipePartsMigration.split(content.recipe).parent
        let foods = Dictionary(content.foods.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var writer = HouseholdByteWriter()
        writer.appendData(folded(recipe.name))
        writer.appendUInt32(UInt32(clamping: max(recipe.servings, 0)))
        writer.appendUInt32(UInt32(truncatingIfNeeded: recipe.ingredients.count))
        for line in recipe.ingredients {
            writer.appendData(food(foods[line.foodItemId], id: line.foodItemId))
            writer.appendData(number(line.quantity))
            writer.appendData(folded(line.unit))
        }
        writer.appendByte(recipe.webImport == nil ? 0 : 1)
        if let page = recipe.webImport {
            writer.appendData(folded(page.sourceURLString))
            writer.appendUInt32(UInt32(truncatingIfNeeded: page.ingredientLines.count))
            for line in page.ingredientLines { writer.appendData(folded(line)) }
            writer.appendData(grams(page.macros))
        }
        return writer.bytes
    }

    /// What a line points at. The person's own food by its words and numbers, whatever its id; a built-in
    /// food and the stand-in of another recipe by their id alone, since their numbers move without anyone's
    /// doing (a new catalog, the recipe foods worked out again); and so a food that is missing.
    private static func food(_ food: FoodItem?, id: UUID) -> Data {
        guard let food, !food.source.isBundledReference, !food.isRecipeFood else {
            return Data([0x00]) + HouseholdItemID(uuid: id).bytes
        }
        return Data([0x01]) + folded(food.name) + Data([0x00]) + number(food.servingSize) + folded(food.servingUnit)
            + Data([0x00]) + grams(food.macros)
    }

    /// Protein, carbohydrate and fat: alcohol is among what an older Fernlet drops.
    private static func grams(_ macros: Macros) -> Data {
        var writer = HouseholdByteWriter()
        for grams in [macros.protein, macros.carbs, macros.fat] {
            writer.appendUInt64(UInt64(bitPattern: Int64(grams)))
        }
        return writer.bytes
    }

    private static func number(_ value: Double) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendUInt64((value == 0 ? 0 : value).bitPattern)
        return writer.bytes
    }

    private static func folded(_ text: String) -> Data {
        Data(text.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping.utf8)
    }
}
