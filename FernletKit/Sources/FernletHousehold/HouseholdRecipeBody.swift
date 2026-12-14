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
//   earlier    what its parts were before, newest first (HouseholdPartEntry): at most sixteen of a part
//   times      when each part last changed, for those that did since the recipe was put in: {part: whole seconds}
//   original   for a version: {"by": member, "item": item} of the first recipe
//   basedOn    for a version: the full digest of the original when it was made or last looked at
//   kept       for a version: the original's lines, name and servings as they were then (HouseholdKeptOriginal)
//   bookID     which recipe of its author's book this is, when that is not the item's own id
//
// NOT CARRIED: remote picture links (nobody's phone ever fetches a picture another member points at), anything
// logged, what the person searched for when a food was looked up, when they scanned it, the name a line gives a recipe of
// another household, and the private notes (owner, 2026-12-11: "Private
// notes stay yours; the others never get them"). The photo is not here: it goes beside the row, sealed, and only one
// the person took or picked.

import FernletDomainModel
import Foundation

/// What a shared recipe does and does not carry, in one place.
public nonisolated enum HouseholdRecipePolicy {
    /// The marks on a looked-up food that hold what the person typed to find it: never sent.
    static let privateFoodTagPrefix = "web-query:"
    /// How many earlier texts of one part a body lists.
    public static let maxEarlierTexts = 16
    /// How many a body lists in all, and how many parts' times.
    static let maxEarlierInAll = 128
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
    enum Key: String, CaseIterable, CodingKey {
        case recipe, foods, blocks, at, photoAt, sharedAt, earlier, times, original, basedOn, kept, bookID
    }

    /// An empty body, for a recipe shared for the first time.
    init() { raw = [:] }

    /// The recipe's part of an object that was read already and bounded there: a dish on the table carries a recipe in the same
    /// keys (`HouseholdDishBody`).
    init(object: [String: JSONValue]) { raw = object }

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

    /// What its parts were before, newest first. One a later build wrote is passed over.
    var earlier: [HouseholdPartEntry] {
        guard case .array(let list)? = raw[Key.earlier.rawValue] else { return [] }
        return list.prefix(HouseholdRecipePolicy.maxEarlierInAll).compactMap { value in
            guard case .string(let token) = value else { return nil }
            return HouseholdPartEntry(token: token)
        }
    }

    /// Those of `entries`, newest first, that this body neither says nor lists, as far as it has room for them. A text that fell
    /// off a full list is not missing: the person's two devices would go on listing it again for each other.
    func missing(of entries: [HouseholdPartEntry]) -> [HouseholdPartEntry] {
        let listed = earlier, now = parts
        var seen = Set(listed), count = listed.reduce(into: [HouseholdPartKey: Int]()) { $0[$1.key, default: 0] += 1 }, out: [HouseholdPartEntry] = []
        // R2: bounded by what one body lists.
        for entry in entries where now?[entry.key]?.full != entry.digest.full && seen.insert(entry).inserted {
            guard count[entry.key, default: 0] < HouseholdRecipePolicy.maxEarlierTexts, listed.count + out.count < HouseholdRecipePolicy.maxEarlierInAll else { continue }
            count[entry.key, default: 0] += 1
            out.append(entry)
        }
        return out
    }

    /// When a part last changed: when the text was made, for one that did not since the recipe was put in.
    func changedAt(_ key: HouseholdPartKey) -> Date? {
        guard case .object(let times)? = raw[Key.times.rawValue], case .integer(let seconds)? = times[key.token], seconds >= 0 else { return actAt }
        return Date(timeIntervalSince1970: Double(seconds))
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
    /// food that was there before. What a part was joins the list of earlier ones. `times` says when a part was changed, where
    /// that was not `at`.
    mutating func take(_ content: HouseholdRecipeContent, at: Date, times: [HouseholdPartKey: Date] = [:]) throws(HouseholdRecipeBodyError) {
        let before = parts
        try write(HouseholdRecipeSending.outgoing(content.inOnePiece(), at: at))
        raw[Key.at.rawValue] = Self.seconds(at)
        guard let now = parts else { throw .malformed }
        guard let before else { return }
        let changed = now.differing(from: before)
        noteTimes(changed.map { ($0.key, times[$0.key] ?? at) })
        noteEarlier(before.differing(from: now))
    }

    /// Lists `entries` among what the parts were: an edit that lost to one made later on the person's other device (rule 2),
    /// or words this device's own book held between two sendings. What a part says now is never listed.
    mutating func noteEarlier(_ entries: [HouseholdPartEntry]) {
        let now = parts
        var count: [HouseholdPartKey: Int] = [:], seen: Set<HouseholdPartEntry> = [], out: [JSONValue] = []
        // R2: bounded by the list a body may hold, and by what one act brings.
        for entry in entries.sorted(by: { $0.token < $1.token }) + earlier where now?[entry.key]?.full != entry.digest.full && seen.insert(entry).inserted {
            guard count[entry.key, default: 0] < HouseholdRecipePolicy.maxEarlierTexts, out.count < HouseholdRecipePolicy.maxEarlierInAll else { continue }
            count[entry.key, default: 0] += 1
            out.append(.string(entry.token))
        }
        raw[Key.earlier.rawValue] = out.isEmpty ? nil : .array(out)
    }

    private mutating func noteTimes(_ changed: [(HouseholdPartKey, Date)]) {
        var times: [String: JSONValue] = [:]
        if case .object(let held)? = raw[Key.times.rawValue] { times = held }
        for (key, at) in changed { times[key.token] = Self.seconds(at) }
        // A food or a recipe inside that is no longer used needs none.
        let now = parts
        times = times.filter { token, _ in HouseholdPartKey(token: token).map { now?[$0] != nil } ?? false }
        guard times.count <= HouseholdRecipePolicy.maxEarlierInAll else { return raw[Key.times.rawValue] = nil }
        raw[Key.times.rawValue] = times.isEmpty ? nil : .object(times)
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

    /// The parts of the recipe in hand, or `nil` while there is none.
    private var parts: HouseholdRecipeParts? {
        guard let recipe: RecipeDefinition = value(.recipe) else { return nil }
        return HouseholdRecipeParts(HouseholdRecipeContent(recipe: recipe, foods: list(.foods, max: HouseholdRecipeContent.maxFoods),
                                                          blocks: list(.blocks, max: SharedRecipeLimits.maxSubRecipes)))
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

extension HouseholdRecipeBody {
    /// Somebody else's body, read straight into what this build knows and bounded as it is read. A member's app can be
    /// changed, and a row may be 64 KB of anything: what is unknown is passed over and never made into values, a list is read
    /// no further than a recipe may go, and one entry that is no food or recipe is left out. The row itself keeps every byte.
    /// `limit` is the largest body of the row it is in.
    static func readingTheirs(_ bytes: Data, item: HouseholdItemID,
                              upTo limit: Int = HouseholdBounds.maxBodyBytes) -> (body: HouseholdRecipeBody, content: HouseholdRecipeContent)? {
        guard bytes.count <= limit,
              let read = try? HouseholdRecipeCoding.decoder().decode(HouseholdTheirRecipe.self, from: bytes) else { return nil }
        var content = HouseholdRecipeContent(recipe: read.recipe, foods: read.foods, blocks: read.blocks)
        content.recipe.id = item.uuid
        guard let checked = try? HouseholdRecipeReceiving.checked(content) else { return nil }
        var body = HouseholdRecipeBody()
        body.raw = read.links
        return (body, checked)
    }
}

/// What is read of somebody else's body.
private nonisolated struct HouseholdTheirRecipe: Decodable {
    let recipe: RecipeDefinition
    let foods: [FoodItem]
    let blocks: [RecipeDefinition]
    /// The small keys that say what it is a version of, when it was made and which recipe of their book it is.
    let links: [String: JSONValue]

    /// The original a version keeps: only its name is shown of somebody else's.
    private struct Kept: Decodable {
        let n: String
    }

    /// The link of a version.
    private struct Link: Decodable {
        let by: String
        let item: String
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        recipe = try container.decode(RecipeDefinition.self, forKey: .recipe)
        foods = Self.list(container, .foods, max: HouseholdRecipeContent.maxFoods)
        blocks = Self.list(container, .blocks, max: SharedRecipeLimits.maxSubRecipes)
        var links: [String: JSONValue] = [:]
        for key in [Key.at, .photoAt, .sharedAt] {
            if let seconds = try? container.decodeIfPresent(Int64.self, forKey: key) { links[key.rawValue] = .integer(seconds) }
        }
        if let link = try? container.decodeIfPresent(Link.self, forKey: .original), link.by.utf8.count <= 64, link.item.utf8.count <= 64 {
            links[Key.original.rawValue] = .object(["by": .string(link.by), "item": .string(link.item)])
        }
        if let text = try? container.decodeIfPresent(String.self, forKey: .bookID), text.utf8.count <= 64 {
            links[Key.bookID.rawValue] = .string(text)
        }
        if let kept = try? container.decodeIfPresent(Kept.self, forKey: .kept) {
            let name = String(kept.n.prefix(SharedRecipeLimits.maxNameCharacters))
            links[Key.kept.rawValue] = .object(["n": .string(name), "s": .integer(1), "l": .array([]), "t": .string(""), "m": .string("")])
        }
        self.links = links
    }

    private typealias Key = HouseholdRecipeBody.Key

    /// At most `max` entries of a list, each that reads.
    private static func list<Value: Decodable>(_ container: KeyedDecodingContainer<Key>, _ key: Key, max: Int) -> [Value] {
        guard var entries = try? container.nestedUnkeyedContainer(forKey: key) else { return [] }
        var out: [Value] = []
        // R2: bounded by `max`, whatever the list holds.
        for _ in 0 ..< max {
            guard !entries.isAtEnd, let entry = try? entries.superDecoder() else { break }
            if let value = try? Value(from: entry) { out.append(value) }
        }
        return out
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
