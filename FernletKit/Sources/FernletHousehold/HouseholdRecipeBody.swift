// HouseholdRecipeBody.swift
// FernletHousehold
//
// The body of a `recipe` row (household step 2d, plan section 7 and section 18's rules 2 to 5): one JSON
// object, kept as it was read, so that a key a later Fernlet added is carried through an edit made here.
//
// KEYS (frozen; they are inside signed rows):
//   recipe     the recipe, with no notes, no picture link, no "derived from" and its own id
//   foods      the foods its lines and its blocks' lines point at
//   blocks     the recipes it uses that are not shared themselves, deepest first
//   at         when the act that made this text was made, whole seconds since 1970
//   photoAt    the same of the photo
//   sharedAt   the same of the act that put the recipe in, or put it in again
//   earlier    text digests this recipe had before, newest first, at most sixteen
//   original   for a version: {"by": member, "item": item} of the first recipe
//   basedOn    for a version: the full digest of the original when it was made or last looked at
//   kept       for a version: the original's lines, name and servings as they were then (HouseholdKeptOriginal)
//   bookID     which recipe of its author's book this is, when that is not the item's own id
//
// NOT CARRIED: remote picture links (nobody's phone ever fetches a picture another member points at), anything
// logged, what the person searched for when a food was looked up, and the private notes (owner, 2026-12-11: "Private
// notes stay yours; the others never get them"). The photo is not here: it goes beside the row, sealed, and only one
// the person took or picked.

import FernletDomainModel
import Foundation

/// What a shared recipe does and does not carry, in one place.
public nonisolated enum HouseholdRecipePolicy {
    /// The marks on a looked-up food that hold what the person typed to find it: never sent.
    static let privateFoodTagPrefix = "web-query:"
    /// How many earlier texts a body lists.
    public static let maxEarlierTexts = 16
}

/// Why a recipe's body could not be made or read.
public nonisolated enum HouseholdRecipeBodyError: Error, Equatable, Sendable {
    /// Larger than one row may be (`HouseholdBounds.maxBodyBytes`), or with more parts than the bounds allow.
    case tooLarge
    /// Not a recipe body.
    case malformed
}

/// The body of a shared recipe: the JSON object as it was read, and what this build reads out of it.
public nonisolated struct HouseholdRecipeBody: Equatable, Sendable {
    /// The object. A key this build does not know stays in it.
    private(set) var raw: [String: JSONValue]

    /// The top-level keys (see the head of this file).
    enum Key: String, CaseIterable {
        case recipe, foods, blocks, at, photoAt, sharedAt, earlier, original, basedOn, kept, bookID
    }

    /// An empty body, for a recipe shared for the first time.
    init() { raw = [:] }

    // MARK: - Reading and writing

    /// Reads a body. Bounded: a row is at most ``HouseholdBounds/maxBodyBytes``.
    public init(decoding bytes: Data) throws(HouseholdRecipeBodyError) {
        guard bytes.count <= HouseholdBounds.maxBodyBytes else { throw .tooLarge }
        guard let object = try? JSONDecoder().decode([String: JSONValue].self, from: bytes),
              case .object? = object[Key.recipe.rawValue] else { throw .malformed }
        raw = object
    }

    /// The bytes of the body: sorted keys, so that the same body is the same bytes.
    public func encoded() throws(HouseholdRecipeBodyError) -> Data {
        guard let bytes = try? HouseholdRecipeCoding.encoder().encode(raw) else { throw .malformed }
        guard bytes.count <= HouseholdBounds.maxBodyBytes else { throw .tooLarge }
        return bytes
    }

    // MARK: - What it says

    /// Whether there is a recipe in it: not before the first words are written.
    var hasRecipe: Bool { raw[Key.recipe.rawValue] != nil }

    /// When the act that made the text was made.
    public var actAt: Date? { date(.at) }
    /// When the act that set the photo was made.
    public var photoAt: Date? { date(.photoAt) }
    /// When the act that put the recipe in, or put it in again, was made.
    public var sharedAt: Date? { date(.sharedAt) }
    /// The digest of the full text of the original a version was made from or last looked at.
    public var basedOn: HouseholdTextDigest? { digest(raw[Key.basedOn.rawValue]) }

    /// The original as it was when this version was made from it or last looked at.
    public var kept: HouseholdKeptOriginal? { value(.kept) }

    /// The texts this recipe had before, newest first.
    public var earlierTexts: [HouseholdTextDigest] {
        guard case .array(let list)? = raw[Key.earlier.rawValue] else { return [] }
        return list.prefix(HouseholdRecipePolicy.maxEarlierTexts).compactMap(digest)
    }

    /// The first recipe, when this one is a version.
    public var original: HouseholdRecipeKey? {
        guard case .object(let link)? = raw[Key.original.rawValue],
              let author = bytes(link["by"]).flatMap({ HouseholdMemberID($0) }),
              let item = bytes(link["item"]).flatMap({ HouseholdItemID($0) }) else { return nil }
        return HouseholdRecipeKey(author: author, item: item)
    }

    /// Which recipe of its author's book this is, when it is not the item's own id: one deleted there and put
    /// back has a new id, because a deleted id is never used again.
    public var bookID: UUID? {
        guard case .string(let text)? = raw[Key.bookID.rawValue] else { return nil }
        return UUID(uuidString: text)
    }

    /// The recipe with its foods, as another item reads it. `item` is the row's: a body that gives its recipe
    /// another id than its row is read under the row's. `isOwn` is whether the reader wrote it: what anybody
    /// else wrote is bounded again, marked as supplied by somebody else, and has no picture link.
    public func content(item: HouseholdItemID, isOwn: Bool) throws(HouseholdRecipeBodyError) -> HouseholdRecipeContent {
        guard let recipe: RecipeDefinition = value(.recipe) else { throw .malformed }
        let foods: [FoodItem] = list(.foods, max: HouseholdRecipeContent.maxFoods)
        let blocks: [RecipeDefinition] = list(.blocks, max: SharedRecipeLimits.maxSubRecipes)
        var content = HouseholdRecipeContent(recipe: recipe, foods: foods, blocks: blocks)
        content.recipe.id = item.uuid
        return isOwn ? content : try HouseholdRecipeReceiving.checked(content)
    }

    // MARK: - Writing into it

    /// Takes a new text made by an act on this device (rule 4): every key this build knows is written or
    /// cleared, every key it does not know stays, in the body, in the recipe, in its web page's part and in each
    /// food that was there before. The text it replaces joins the list of earlier ones.
    mutating func take(_ content: HouseholdRecipeContent, at: Date) throws(HouseholdRecipeBodyError) {
        let before = ownText
        try write(HouseholdRecipeSending.outgoing(content, at: at))
        raw[Key.at.rawValue] = Self.seconds(at)
        guard let now = ownText else { throw .malformed }
        var earlier = earlierTexts.filter { $0 != now }
        if let before, before != now { earlier = [before] + earlier.filter { $0 != before } }
        setEarlier(earlier)
    }

    /// Lists `digest` among the earlier texts: an edit that lost to one made later on the person's other
    /// device (rule 2), whose text both books would otherwise go on showing. The current text is never listed.
    mutating func noteLost(_ digest: HouseholdTextDigest) {
        guard digest != ownText else { return }
        setEarlier([digest] + earlierTexts.filter { $0 != digest })
    }

    /// Notes when the photo act beside this row was made.
    mutating func setPhotoAt(_ at: Date) { raw[Key.photoAt.rawValue] = Self.seconds(at) }

    /// Notes when the recipe was put in: a removal made before that, and only now carried out, gives way to it.
    mutating func setSharedAt(_ at: Date) { raw[Key.sharedAt.rawValue] = Self.seconds(at) }

    /// Writes the link of a version, and the original as it was looked at: its digest and its lines, together. The
    /// first recipe is set once and never changes.
    mutating func setVersion(original: HouseholdRecipeKey?, basedOn: HouseholdTextDigest?,
                             kept: HouseholdKeptOriginal? = nil) throws(HouseholdRecipeBodyError) {
        if self.original == nil, let original {
            raw[Key.original.rawValue] = .object(["by": .string(original.author.hex), "item": .string(original.item.hex)])
        }
        if let basedOn { raw[Key.basedOn.rawValue] = .string(basedOn.hex) }
        if let kept { raw[Key.kept.rawValue] = .object(try HouseholdRecipeCoding.object(kept)) }
    }

    /// Writes which recipe of the book this is; `nil` for the item's own id.
    mutating func setBookID(_ id: UUID?) { raw[Key.bookID.rawValue] = id.map { .string($0.uuidString) } }

    /// The digest of the text in hand, or `nil` while there is none.
    private var ownText: HouseholdTextDigest? {
        guard raw[Key.recipe.rawValue] != nil, let recipe: RecipeDefinition = value(.recipe) else { return nil }
        let foods: [FoodItem] = list(.foods, max: HouseholdRecipeContent.maxFoods)
        return HouseholdTextDigest(text: HouseholdRecipeContent(recipe: recipe, foods: foods))
    }

    private mutating func setEarlier(_ digests: [HouseholdTextDigest]) {
        let kept = digests.prefix(HouseholdRecipePolicy.maxEarlierTexts)
        raw[Key.earlier.rawValue] = kept.isEmpty ? nil : .array(kept.map { .string($0.hex) })
    }

    private mutating func write(_ content: HouseholdRecipeContent) throws(HouseholdRecipeBodyError) {
        guard content.foods.count <= HouseholdRecipeContent.maxFoods,
              content.blocks.count <= SharedRecipeLimits.maxSubRecipes else { throw .tooLarge }
        let recipe = try HouseholdRecipeCoding.object(content.recipe)
        raw[Key.recipe.rawValue] = .object(HouseholdRecipeKeys.merged(recipe, over: object(raw[Key.recipe.rawValue])))
        raw[Key.foods.rawValue] = try merged(content.foods, over: raw[Key.foods.rawValue], known: HouseholdRecipeKeys.food)
        raw[Key.blocks.rawValue] = content.blocks.isEmpty ? nil
            : try merged(content.blocks, over: raw[Key.blocks.rawValue], known: HouseholdRecipeKeys.recipe)
    }

    /// A list written over the one that was there, each entry over the one with its id.
    private func merged(_ values: [some Encodable], over old: JSONValue?,
                        known: Set<String>) throws(HouseholdRecipeBodyError) -> JSONValue {
        var before: [JSONValue: [String: JSONValue]] = [:]
        if case .array(let entries)? = old {
            // R2: bounded by the list a body may hold.
            for case .object(let entry) in entries.prefix(HouseholdRecipeContent.maxFoods) {
                if let id = entry["id"] { before[id] = entry }
            }
        }
        var out: [JSONValue] = []
        for value in values {
            let entry = try HouseholdRecipeCoding.object(value)
            let held = entry["id"].flatMap { before[$0] } ?? [:]
            out.append(.object(held.filter { !known.contains($0.key) }.merging(entry) { _, new in new }))
        }
        return .array(out)
    }

    // MARK: - Pieces

    private static func seconds(_ date: Date) -> JSONValue {
        .integer(Int64(max(0, date.timeIntervalSince1970.rounded(.down))))
    }

    private func date(_ key: Key) -> Date? {
        guard case .integer(let seconds)? = raw[key.rawValue], seconds >= 0 else { return nil }
        return Date(timeIntervalSince1970: Double(seconds))
    }

    private func digest(_ value: JSONValue?) -> HouseholdTextDigest? {
        guard case .string(let hex)? = value else { return nil }
        return HouseholdTextDigest(hex: hex)
    }

    private func bytes(_ value: JSONValue?) -> Data? {
        guard case .string(let hex)? = value else { return nil }
        return HouseholdHex.bytes(hex)
    }

    private func object(_ value: JSONValue?) -> [String: JSONValue] {
        guard case .object(let object)? = value else { return [:] }
        return object
    }

    private func value<Value: Decodable>(_ key: Key) -> Value? {
        raw[key.rawValue].flatMap { HouseholdRecipeCoding.value($0) }
    }

    /// The readable entries of a list: one that can't be read is left out, never the whole recipe.
    private func list<Value: Decodable>(_ key: Key, max: Int) -> [Value] {
        guard case .array(let entries)? = raw[key.rawValue] else { return [] }
        return entries.prefix(max).compactMap { HouseholdRecipeCoding.value($0) }
    }
}

/// The one way a recipe becomes JSON here: sorted keys, dates as whole seconds since 1970.
nonisolated enum HouseholdRecipeCoding {
    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }

    /// A value as its JSON object.
    static func object(_ value: some Encodable) throws(HouseholdRecipeBodyError) -> [String: JSONValue] {
        guard let bytes = try? encoder().encode(value),
              let object = try? decoder().decode([String: JSONValue].self, from: bytes) else { throw .malformed }
        return object
    }

    /// A value read back from its JSON, or `nil` when it is not one.
    static func value<Value: Decodable>(_ json: JSONValue) -> Value? {
        guard let bytes = try? encoder().encode(json) else { return nil }
        return try? decoder().decode(Value.self, from: bytes)
    }
}
