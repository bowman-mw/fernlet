import FernletDomainModel
import Foundation

/// The saved recipes a shared recipe uses, sent beside it in a ``RecipeExchangePacket`` so the receiver
/// gets them as recipes of their own (owner, 2026-12-12: "Yes, send them too"), as a nearby share does.
///
/// **Beside the recipe, not inside it.** A packet's content hash covers its ``RecipeExchangePacket/recipe``,
/// and a build from before this type re-hashes the recipe it decoded. So `recipe` stays exactly what it was:
/// the whole recipe, flat, each recipe it uses a fixed ingredient with its steps in a labelled leading
/// part. This type is one optional key next to it. An older build ignores a key it does not know, its hash
/// check still passes, and it opens the complete flat recipe. The packet's format version does not move, and
/// a recipe that uses no other recipe has no key at all, so its bytes are what they always were.
///
/// The older hash cannot cover this key, so it carries its own (``contentHash``), taken over the packet's
/// hash too: it belongs to one packet and cannot be moved to another.
///
/// Received bytes get the checks a nearby share gets (``validate(beside:)``): at most
/// `SharedRecipeLimits.maxSubRecipes`, each inside the usual text, number and step limits, and each
/// naming only recipes before it in the list, so the list can never loop. A packet that fails any of them is refused.
public nonisolated struct RecipeExchangeUsedRecipes: Codable, Equatable, Sendable {
    /// One ingredient line of the packet's recipe that is another recipe.
    public struct Line: Codable, Equatable, Sendable {
        /// The line's index in the packet's `recipe.ingredients`.
        public var line: Int
        /// The recipe it uses: an index in ``RecipeExchangeUsedRecipes/subRecipes``.
        public var recipe: Int

        /// A line that uses a recipe.
        public init(line: Int, recipe: Int) {
            self.line = line
            self.recipe = recipe
        }
    }

    /// Which lines use which recipe, in line order. Never empty.
    public var lines: [Line]
    /// The recipes, deepest first, each flat. The wire key must stay `subRecipes`: it is what tells
    /// `SharedRecipePayload`'s decode that these are sub-recipes, which may name one another and may
    /// not carry sub-recipes of their own.
    public var subRecipes: [SharedRecipePayload]
    /// SHA-256 over the packet's own content hash and the two lists above.
    public var contentHash: String

    /// The recipes `nested` carries, or nil when there are none to send or a receiver would refuse one
    /// (a name or note past the wire's limits). The packet's flat recipe holds everything either way.
    ///
    /// Grams are whole, as in the rest of the packet. Step tags and long timers stay: only a build that
    /// knows this key reads them.
    ///
    /// - Parameters:
    ///   - nested: `ExchangeRecipePayloadBuilder.nestedPayload(for:foodItems:recipes:)`'s payload.
    ///   - includesNotes: False empties every recipe's notes.
    ///   - packetHash: The packet's own content hash.
    static func made(
        from nested: SharedRecipePayload, includesNotes: Bool, packetHash: String
    ) throws -> RecipeExchangeUsedRecipes? {
        let lines = nested.ingredients.enumerated().compactMap { index, ingredient in
            ingredient.subRecipeIndex.map { Line(line: index, recipe: $0) }
        }
        guard !lines.isEmpty, let subRecipes = nested.subRecipes, !subRecipes.isEmpty else { return nil }
        let sent = subRecipes.map { recipe in
            var copy = recipe.droppingPreciseMacros()
            if !includesNotes { copy.notes = "" }
            return copy
        }
        let hash = try hash(lines: lines, subRecipes: sent, packetHash: packetHash)
        let made = RecipeExchangeUsedRecipes(lines: lines, subRecipes: sent, contentHash: hash)
        return made.isReadBackWhole ? made : nil
    }

    /// Whether a receiver decodes exactly this value: its decode refuses what is past a limit.
    private var isReadBackWhole: Bool {
        do {
            let decoded = try ExchangeCoder.decode(Self.self, from: ExchangeCoder.encode(self))
            try subRecipes.forEach { try ExchangeRecipePayloadValidator.validate($0) }
            return decoded == self
        } catch {
            return false
        }
    }

    /// Checks these recipes against the packet they came in.
    ///
    /// - Throws: ``ExchangePacketError/invalidHash`` when they were edited or belong to another packet,
    ///   ``ExchangePacketError/invalidPayload`` when their shape is not one a sender writes, or the
    ///   validator's error for a recipe past the limits.
    func validate(beside packet: RecipeExchangePacket) throws {
        let expected = try Self.hash(lines: lines, subRecipes: subRecipes, packetHash: packet.contentHash)
        guard contentHash == expected else { throw ExchangePacketError.invalidHash }
        guard !subRecipes.isEmpty, subRecipes.count <= SharedRecipeLimits.maxSubRecipes,
              linesAreValid(ingredientCount: packet.recipe.ingredients.count),
              !subRecipes.contains(where: \.carriesPreciseMacros),
              payload(for: packet.recipe).subRecipeReferencesAreValid else {
            throw ExchangePacketError.invalidPayload
        }
        try subRecipes.forEach { try ExchangeRecipePayloadValidator.validate($0) }
    }

    /// At least one line, each once and in order, every index in range.
    private func linesAreValid(ingredientCount: Int) -> Bool {
        guard !lines.isEmpty, lines.count <= ingredientCount else { return false }
        return lines.allSatisfy { (0..<ingredientCount).contains($0.line) && subRecipes.indices.contains($0.recipe) }
            && zip(lines, lines.dropFirst()).allSatisfy { $0.line < $1.line }
    }

    /// `recipe` with these recipes back inside it, the form a nearby share has and the importer saves.
    func payload(for recipe: SharedRecipePayload) -> SharedRecipePayload {
        var nested = recipe
        for entry in lines where nested.ingredients.indices.contains(entry.line) {
            nested.ingredients[entry.line].subRecipeIndex = entry.recipe
        }
        nested.subRecipes = subRecipes
        return nested
    }

    private static func hash(lines: [Line], subRecipes: [SharedRecipePayload], packetHash: String) throws -> String {
        try ExchangeHasher.hexDigest(of: HashInput(packetHash: packetHash, lines: lines, subRecipes: subRecipes))
    }

    /// What ``contentHash`` is taken over. Frozen, like `RecipeHashInput`: a changed field would make
    /// every packet already sent read as damaged.
    private struct HashInput: Encodable {
        var format = "fernlet.exchange.recipe.used"
        var version = 1
        var packetHash: String
        var lines: [Line]
        var subRecipes: [SharedRecipePayload]
    }
}

extension RecipeExchangePacket {
    /// The recipe as an importer saves it: with the recipes it uses when the packet brought them
    /// (``usedRecipes``), else ``recipe`` as it is.
    public var importPayload: SharedRecipePayload { usedRecipes?.payload(for: recipe) ?? recipe }

    /// Whether any notes travel, the recipe's own or those of a recipe it uses. What a screen says when
    /// it tells the person "Notes included"; ``includesNotes`` is the hashed flag for the recipe's own.
    public var carriesNotes: Bool {
        includesNotes || usedRecipes?.subRecipes.contains { !$0.notes.isEmpty } == true
    }

    /// This packet without the recipes it uses: the complete flat recipe, as an older build reads it.
    public func withoutUsedRecipes() -> RecipeExchangePacket {
        var copy = self
        copy.usedRecipes = nil
        return copy
    }
}
