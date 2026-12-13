// HouseholdFoodBody.swift
// FernletHousehold
//
// The body of a `product` or `food` row (household step 2e, first half): one JSON object, kept as it was read, so that a key
// a later Fernlet added is carried through an edit made here. A food is ONE part: nothing of it is merged, the act made later
// stands whole.
//
// KEYS (frozen; they are inside signed rows):
//   food       the food, under the item's id
//   at         when the act that made it was made, whole seconds since 1970
//   sharedAt   the same of the act that put it in, or put it in again
//   earlier    what it was before, newest first (HouseholdPartDigest/token): at most sixteen
//   original   for a version: {"by": member, "item": item} of the first one
//   basedOn    for a version: the digest of the original when it was made or last looked at
//   kept       for a version: the original's food as it was then
//   bookID     which food of its author's this is, when that is not the item's own id
//
// NOT CARRIED: when it was scanned, how much of it anyone had, and what was searched for when it was looked up
// (`HouseholdRecipeSending.outgoing(_:)`, the one a recipe's foods go through too).

import FernletDomainModel
import Foundation

/// Which of the two rows a shared food is. Chosen when it is first shared, and the item's for good: a food made by hand whose
/// barcode is added later goes on in the same row, or its versions and everybody's copies would lose it.
public nonisolated enum HouseholdFoodKind: String, CaseIterable, Sendable {
    /// Scanned, or looked up on a web page.
    case scanned
    /// Made by hand.
    case byHand

    /// What `food` would be shared as.
    public init(of food: FoodItem) {
        self = FoodBarcode.normalized(food.barcode) != nil || food.sourceURL != nil ? .scanned : .byHand
    }

    /// The kind a row of `kind` is, or `nil` for a row of something else.
    init?(_ kind: HouseholdRowKind) {
        switch kind.known {
        case .product: self = .scanned
        case .food: self = .byHand
        default: return nil
        }
    }

    /// The kind of its rows.
    var row: HouseholdKnownKind { self == .scanned ? .product : .food }
}

/// Whose food, and which. Two people's rows with one item id are two foods.
public nonisolated struct HouseholdFoodKey: Hashable, Sendable, Comparable {
    /// Who put it in.
    public let author: HouseholdMemberID
    /// The item: the id the food was first shared under.
    public let item: HouseholdItemID

    /// Makes a key.
    public init(author: HouseholdMemberID, item: HouseholdItemID) {
        self.author = author
        self.item = item
    }

    /// By author, then item, so that every device lists alike.
    public static func < (lhs: HouseholdFoodKey, rhs: HouseholdFoodKey) -> Bool {
        lhs.author == rhs.author ? lhs.item < rhs.item : lhs.author < rhs.author
    }
}

/// The body of a shared food: the JSON object as it was read, and what this build reads out of it.
public nonisolated struct HouseholdFoodBody: Equatable, Sendable {
    /// How many earlier texts a body lists.
    public static let maxEarlier = 16

    /// The object. A key this build does not know stays in it.
    private(set) var raw: [String: JSONValue]

    /// The top-level keys (see the head of this file).
    enum Key: String, CaseIterable, CodingKey {
        case food, at, sharedAt, earlier, original, basedOn, kept, bookID
    }

    /// An empty body, for a food shared for the first time.
    init() { raw = [:] }

    // MARK: - Reading and writing

    /// Reads a body of the person's own. Bounded: a row is at most ``HouseholdBounds/maxBodyBytes``.
    public init(decoding bytes: Data) throws(HouseholdRecipeBodyError) {
        guard bytes.count <= HouseholdBounds.maxBodyBytes else { throw .tooLarge }
        guard let object = try? JSONDecoder().decode([String: JSONValue].self, from: bytes),
              case .object? = object[Key.food.rawValue] else { throw .malformed }
        raw = object
    }

    /// The bytes of the body: sorted keys, so that the same body is the same bytes.
    public func encoded() throws(HouseholdRecipeBodyError) -> Data {
        guard let bytes = try? HouseholdRecipeCoding.encoder().encode(raw) else { throw .malformed }
        guard bytes.count <= HouseholdBounds.maxBodyBytes else { throw .tooLarge }
        return bytes
    }

    // MARK: - What it says

    /// Whether there is a food in it: not before the first act is written.
    var hasFood: Bool { raw[Key.food.rawValue] != nil }
    /// When the act that made the food as it is was made.
    public var actAt: Date? { date(.at) }
    /// When the act that put it in, or put it in again, was made.
    public var sharedAt: Date? { date(.sharedAt) }
    /// The digest of the original a version was made from or last looked at.
    public var basedOn: HouseholdTextDigest? { text(.basedOn).flatMap { HouseholdTextDigest(hex: $0) } }
    /// The original as it was when this version was made from it or last looked at.
    public var kept: FoodItem? { raw[Key.kept.rawValue].flatMap { HouseholdRecipeCoding.value($0) } }
    /// Which food of its author's this is, when it is not the item's own id: one deleted there and put back has a new id.
    public var bookID: UUID? { text(.bookID).flatMap { UUID(uuidString: $0) } }

    /// What it was before, newest first. One a later build wrote is passed over.
    var earlier: [HouseholdPartDigest] {
        guard case .array(let list)? = raw[Key.earlier.rawValue] else { return [] }
        return list.prefix(Self.maxEarlier).compactMap { value in
            guard case .string(let token) = value else { return nil }
            return HouseholdPartDigest(token: token)
        }
    }

    /// The first one, when this is a version.
    public var original: HouseholdFoodKey? {
        guard case .object(let link)? = raw[Key.original.rawValue], case .string(let by)? = link["by"], case .string(let item)? = link["item"],
              let author = HouseholdHex.bytes(by).flatMap({ HouseholdMemberID($0) }),
              let item = HouseholdHex.bytes(item).flatMap({ HouseholdItemID($0) }) else { return nil }
        return HouseholdFoodKey(author: author, item: item)
    }

    /// The person's own food, under the item's id: a body that gives it another is read under the row's.
    public func food(item: HouseholdItemID) -> FoodItem? {
        guard var food: FoodItem = raw[Key.food.rawValue].flatMap({ HouseholdRecipeCoding.value($0) }) else { return nil }
        food.id = item.uuid
        return food
    }

    // MARK: - Writing into it

    /// Takes the food of an act on this device: every key this build knows is written or cleared, every key it does not know
    /// stays, in the body and in the food. What it was joins the earlier ones.
    mutating func take(_ food: FoodItem, at: Date) throws(HouseholdRecipeBodyError) {
        let before = digest
        var held: [String: JSONValue] = [:]
        if case .object(let object)? = raw[Key.food.rawValue] { held = object }
        let entry = try HouseholdRecipeCoding.object(HouseholdRecipeSending.outgoing(food))
        raw[Key.food.rawValue] = .object(held.filter { !HouseholdRecipeKeys.food.contains($0.key) }.merging(entry) { _, new in new })
        raw[Key.at.rawValue] = Self.seconds(at)
        noteEarlier([before].compactMap { $0 })
    }

    /// Lists `digests`, newest first, among what the food was: an edit that lost to one made later on the person's other device,
    /// or one their book held between two sendings. What it says now is never listed.
    mutating func noteEarlier(_ digests: [HouseholdPartDigest]) {
        let now = digest?.full
        var seen: Set<String> = [], out: [JSONValue] = []
        // R2: bounded by the list a body may hold, and by what one act brings.
        for digest in digests + earlier where digest.full != now && out.count < Self.maxEarlier && seen.insert(digest.full).inserted {
            out.append(.string(digest.token))
        }
        raw[Key.earlier.rawValue] = out.isEmpty ? nil : .array(out)
    }

    /// Notes when it was put in: a removal made before that, and only now carried out, gives way to it.
    mutating func setSharedAt(_ at: Date) { raw[Key.sharedAt.rawValue] = Self.seconds(at) }

    /// Writes the link of a version, and the original as it was looked at: its digest and itself, together. The first one is set
    /// once and never changes.
    mutating func setVersion(_ link: HouseholdFoodLink) throws(HouseholdRecipeBodyError) {
        if original == nil, let first = link.original {
            raw[Key.original.rawValue] = .object(["by": .string(first.author.hex), "item": .string(first.item.hex)])
        }
        if let basedOn = link.basedOn { raw[Key.basedOn.rawValue] = .string(basedOn.hex) }
        if let kept = link.kept { raw[Key.kept.rawValue] = .object(try HouseholdRecipeCoding.object(HouseholdRecipeSending.outgoing(kept))) }
    }

    /// Writes which food of the person's this is.
    mutating func setBookID(_ id: UUID) { raw[Key.bookID.rawValue] = .string(id.uuidString) }

    // MARK: - Pieces

    /// What the food in hand says, or `nil` while there is none.
    var digest: HouseholdPartDigest? {
        guard let food: FoodItem = raw[Key.food.rawValue].flatMap({ HouseholdRecipeCoding.value($0) }) else { return nil }
        return HouseholdRecipeParts.food(food)
    }

    private static func seconds(_ date: Date) -> JSONValue { .integer(Int64(max(0, date.timeIntervalSince1970.rounded(.down)))) }

    private func date(_ key: Key) -> Date? {
        guard case .integer(let seconds)? = raw[key.rawValue], seconds >= 0 else { return nil }
        return Date(timeIntervalSince1970: Double(seconds))
    }

    private func text(_ key: Key) -> String? {
        guard case .string(let text)? = raw[key.rawValue] else { return nil }
        return text
    }
}

// MARK: - Somebody else's

extension HouseholdFoodBody {
    /// The smallest and the largest serving, and portion, somebody else's food is read with.
    static let servingRange = 0.001 ... HouseholdRecipeReceiving.maxQuantity

    /// Somebody else's body, read straight into what this build knows and bounded as it is read. A member's app can be
    /// changed, and a row may be 64 KB of anything: what is unknown is passed over, every number and length is bounded, and a
    /// food that claims to be one of Fernlet's own list or a recipe is none. The row itself keeps every byte.
    static func readingTheirs(_ bytes: Data, item: HouseholdItemID) -> (body: HouseholdFoodBody, food: FoodItem)? {
        guard bytes.count <= HouseholdBounds.maxBodyBytes,
              let read = try? HouseholdRecipeCoding.decoder().decode(HouseholdTheirFood.self, from: bytes),
              let food = checked(read.food, item: item) else { return nil }
        var body = HouseholdFoodBody()
        body.raw = read.links
        return (body, food)
    }

    /// Whether everybody else's Fernlet would read `food`.
    static func isReadable(_ food: FoodItem) -> Bool { checked(food, item: HouseholdItemID(uuid: food.id)) != nil }

    private static func checked(_ food: FoodItem, item: HouseholdItemID) -> FoodItem? {
        guard !food.source.isBundledReference, !food.isRecipeFood, servingRange.contains(food.servingSize),
              var out = HouseholdRecipeReceiving.checked(food), !out.name.isEmpty else { return nil }
        out.id = item.uuid
        out.lastVerified = nil
        out.portions = out.portions.filter { servingRange.contains($0.amount) && servingRange.contains($0.gramWeight) }
        return out
    }
}

/// What is read of somebody else's body.
private nonisolated struct HouseholdTheirFood: Decodable {
    let food: FoodItem
    /// The small keys that say what it is a version of, when it was made and which food of their book it is.
    let links: [String: JSONValue]

    /// The original a version keeps: only its name is shown of somebody else's.
    private struct Kept: Decodable { let name: String }

    /// The link of a version.
    private struct Link: Decodable { let by: String, item: String }

    private typealias Key = HouseholdFoodBody.Key

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        food = try container.decode(FoodItem.self, forKey: .food)
        var links: [String: JSONValue] = [:]
        for key in [Key.at, .sharedAt] {
            if let seconds = try? container.decodeIfPresent(Int64.self, forKey: key) { links[key.rawValue] = .integer(seconds) }
        }
        if let link = try? container.decodeIfPresent(Link.self, forKey: .original), link.by.utf8.count <= 64, link.item.utf8.count <= 64 {
            links[Key.original.rawValue] = .object(["by": .string(link.by), "item": .string(link.item)])
        }
        if let text = try? container.decodeIfPresent(String.self, forKey: .bookID), text.utf8.count <= 64 { links[Key.bookID.rawValue] = .string(text) }
        if let kept = try? container.decodeIfPresent(Kept.self, forKey: .kept) {
            links[Key.kept.rawValue] = .object(["name": .string(ItemNameModeration.sanitizedName(kept.name, maxLength: SharedRecipeLimits.maxNameCharacters))])
        }
        self.links = links
    }
}

extension HouseholdFoodBody {
    /// The name of the original as it was when this version was made or last looked at: all that is read of somebody else's.
    var keptName: String? {
        guard case .object(let kept)? = raw[Key.kept.rawValue], case .string(let name)? = kept["name"] else { return nil }
        return name
    }
}
