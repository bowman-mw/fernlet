// HouseholdDishBody.swift
// FernletHousehold
//
// The body of a `dish` row (household step 3b): what somebody cooked, so that the others can read it and have some. One JSON
// object, kept as it was read, so that a key a later Fernlet adds stays in it. The row passes only in person and dies within
// days; this file says what is in it and nothing of how it travels.
//
// KEYS (frozen; they are inside signed rows):
//   recipe     the recipe as it was cooked, in the keys of a shared recipe's body (`HouseholdRecipeBody`) and cleaned as one is:
//              no private notes, no picture link, no "derived from". Its id is the dish's own, and its dates and those of its
//              blocks are when it was cooked, so a recipe that is just yours gives away nothing of when it came into your book
//   foods      the foods its lines and its blocks' lines point at
//   blocks     the recipes it uses, deepest first: all of them, also those that are in the household themselves
//   cookedAt   when it was cooked, whole seconds since 1970
//   yield      how many servings were cooked; left out when the cook didn't say
//   fromMeal   true where the dish was made from a meal the cook logged, for its leftovers, and has no recipe page of its own
//              (step 4d): nobody is offered to open its recipe or add its ingredients. Left out otherwise
//
// NOT CARRIED: who had any, how much anybody had, the cook's meal, and whether the recipe is shared.

import FernletCrypto
import FernletDomainModel
import Foundation

extension HouseholdItemID {
    /// The id of the dish that `cook` cooked as the meal `meal` (frozen). The cook's devices can make it again for a meal they
    /// know; nobody can get from a dish to the meal.
    public init(dishOf cook: HouseholdMemberID, meal: UUID) {
        self.init(unchecked: HouseholdDigest.sixteen(FernletCryptoPurpose.Hash.householdDishIDV1,
                                                     [Data([0x01]), cook.bytes, HouseholdItemID(uuid: meal).bytes]))
    }
}

extension HouseholdDishKey {
    /// The dish that `cook` cooked as the meal `meal`.
    public init(cook: HouseholdMemberID, meal: UUID) {
        self.init(owner: cook, item: HouseholdItemID(dishOf: cook, meal: meal))
    }
}

/// The body of a dish: the JSON object as it was read, and what this build reads out of it.
public nonisolated struct HouseholdDishBody: Equatable, Sendable {
    /// The largest body that is read: as much as a today row may hold. What this build writes is smaller, a recipe's 64 KB and
    /// the two numbers beside it.
    static let maxBytes = 108 * 1024
    /// The last second a date may name (the end of the year 9999).
    static let maxSeconds: Int64 = 253_402_300_799

    /// The object. A key this build does not know stays in it.
    private(set) var raw: [String: JSONValue]

    /// The top-level keys of the dish itself; the recipe's are ``HouseholdRecipeBody``'s.
    enum Key: String, CodingKey {
        case cookedAt, yield, fromMeal
    }

    /// Makes the body of a dish. Refuses a recipe that is too large for one row. `fromMeal` says that it was made from a logged meal
    /// for its leftovers, and that its recipe has no page.
    public init(_ content: HouseholdRecipeContent, item: HouseholdItemID, cookedAt: Date, yield: Int?,
                fromMeal: Bool = false) throws(HouseholdRecipeBodyError) {
        var content = content
        content.recipe.id = item.uuid
        content.recipe.createdAt = cookedAt
        for index in content.blocks.indices { content.blocks[index].createdAt = cookedAt }
        var recipe = HouseholdRecipeBody()
        try recipe.take(content, at: cookedAt)
        _ = try recipe.encoded()
        raw = recipe.raw
        raw[HouseholdRecipeBody.Key.at.rawValue] = nil
        raw[Key.cookedAt.rawValue] = .integer(Int64(Self.wholeSecond(cookedAt).timeIntervalSince1970))
        if let yield, Self.yields.contains(yield) { raw[Key.yield.rawValue] = .integer(Int64(yield)) }
        if fromMeal { raw[Key.fromMeal.rawValue] = .bool(true) }
    }

    /// Reads a body. Bounded: never more than a today row may hold.
    public init(decoding bytes: Data) throws(HouseholdRecipeBodyError) {
        guard bytes.count <= Self.maxBytes else { throw .tooLarge }
        guard let object = try? JSONDecoder().decode([String: JSONValue].self, from: bytes),
              case .object? = object[HouseholdRecipeBody.Key.recipe.rawValue] else { throw .malformed }
        raw = object
    }

    /// The bytes of the body: sorted keys, so that the same body is the same bytes.
    public func encoded() throws(HouseholdRecipeBodyError) -> Data {
        guard let bytes = try? HouseholdRecipeCoding.encoder().encode(raw) else { throw .malformed }
        guard bytes.count <= Self.maxBytes else { throw .tooLarge }
        return bytes
    }

    /// When it was cooked, or `nil` for what is no date.
    public var cookedAt: Date? {
        guard case .integer(let seconds)? = raw[Key.cookedAt.rawValue] else { return nil }
        return Self.date(seconds)
    }

    /// How many servings were cooked.
    public var yield: Int? {
        guard case .integer(let servings)? = raw[Key.yield.rawValue] else { return nil }
        return Self.servings(servings)
    }

    /// Whether it was made from a logged meal, and its recipe has no page.
    public var fromMeal: Bool { raw[Key.fromMeal.rawValue] == .bool(true) }

    /// `date` without its fraction of a second: what a body carries.
    static func wholeSecond(_ date: Date) -> Date {
        Date(timeIntervalSince1970: min(max(date.timeIntervalSince1970.rounded(.down), 0), Double(maxSeconds)))
    }

    private static let yields = 1 ... SharedRecipeLimits.maxServings

    private static func date(_ seconds: Int64) -> Date? {
        (1 ... maxSeconds).contains(seconds) ? Date(timeIntervalSince1970: Double(seconds)) : nil
    }

    private static func servings(_ value: Int64) -> Int? { Int(exactly: value).flatMap { yields.contains($0) ? $0 : nil } }
}

/// What a dish's body says, ready to show.
nonisolated struct HouseholdDishReading: Equatable, Sendable {
    /// The recipe with its foods.
    let content: HouseholdRecipeContent
    /// When it was cooked.
    let cookedAt: Date
    /// How many servings.
    let yield: Int?
    /// Whether it was made from a logged meal.
    let fromMeal: Bool

    /// Reads a dish of this person's own, from this device or their other one; `nil` for what is none.
    init?(own bytes: Data, item: HouseholdItemID) {
        guard let body = try? HouseholdDishBody(decoding: bytes), let cookedAt = body.cookedAt,
              let content = try? HouseholdRecipeBody(object: body.raw).content(item: item, isOwn: true) else { return nil }
        (self.content, self.cookedAt, yield, fromMeal) = (content, cookedAt, body.yield, body.fromMeal)
    }

    /// Reads somebody else's; `nil` for what is none. It is bounded and cleaned as a recipe of theirs on a shelf is, its numbers
    /// are worked out here, and a name that holds a word Fernlet doesn't show, or that is none, is `hiddenName`.
    init?(theirs bytes: Data, item: HouseholdItemID, hiddenName: String) {
        guard let read = HouseholdRecipeBody.readingTheirs(bytes, item: item, upTo: HouseholdDishBody.maxBytes),
              let said = try? JSONDecoder().decode(Said.self, from: bytes) else { return nil }
        var content = read.content.hidingNames(hiddenName).replacing(recipes: [:], foods: [:])
        if content.recipe.name.isEmpty { content.recipe.name = hiddenName }
        self.content = content
        cookedAt = said.cookedAt
        yield = said.yield
        fromMeal = said.fromMeal
    }

    /// The two numbers of a body and whether it came from a meal, read with nothing else of it made into values.
    private struct Said: Decodable {
        let cookedAt: Date
        let yield: Int?
        let fromMeal: Bool

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: HouseholdDishBody.Key.self)
            let body = HouseholdDishBody(cookedAt: try container.decode(Int64.self, forKey: .cookedAt),
                                         yield: try? container.decodeIfPresent(Int64.self, forKey: .yield))
            guard let cookedAt = body.cookedAt else {
                throw DecodingError.dataCorruptedError(forKey: .cookedAt, in: container, debugDescription: "no date")
            }
            (self.cookedAt, yield) = (cookedAt, body.yield)
            fromMeal = (try? container.decodeIfPresent(Bool.self, forKey: .fromMeal)) == true
        }
    }
}

private nonisolated extension HouseholdDishBody {
    /// The two numbers alone, to be read by the one rule for them.
    init(cookedAt: Int64, yield: Int64?) {
        raw = [Key.cookedAt.rawValue: .integer(cookedAt)]
        if let yield { raw[Key.yield.rawValue] = .integer(yield) }
    }
}
