// HouseholdFoodActs.swift
// FernletHousehold
//
// What the person did to their products and foods on this device and has not gone up yet (household step 2e). ONLY AN ACT
// PUBLISHES, as for recipes (`HouseholdRecipeActs.swift`): nothing here compares the person's foods with the shelf to decide
// what to send. A food is small and one part, so an act carries it itself.

import FernletDomainModel
import Foundation

/// New words or numbers for a food: typed, scanned again, or made on another device and shared by the person here.
public nonisolated struct HouseholdFoodTextAct: Codable, Equatable, Sendable {
    /// When the person did it, on this device's clock.
    public var at: Date
    /// The digest of the row the person was looking at: `nil` when there was none.
    public var startedFrom: Data?
    /// The food, as it leaves this device.
    public var food: FoodItem
    /// What it said in acts noted here before this one and never sent, as digest tokens: the person's own sync may have taken
    /// them to another device, which has to know them as old.
    var between: [String] = []

    /// The keys it is written with.
    enum CodingKeys: String, CodingKey { case at, startedFrom, food, between }

    /// Makes an act; the food loses here what is never carried.
    init(at: Date, startedFrom: Data?, food: FoodItem, between: [String] = []) {
        self.at = at
        self.startedFrom = startedFrom
        self.food = HouseholdRecipeSending.outgoing(food)
        self.between = between
    }

    /// What the food says.
    var digest: HouseholdPartDigest { HouseholdRecipeParts.food(food) }
    /// The digests of ``between``.
    var betweenDigests: [HouseholdPartDigest] { between.compactMap { HouseholdPartDigest(token: $0) } }

    /// Takes on an act this one was noted after: what it said is one of the texts between.
    mutating func follows(_ older: HouseholdFoodTextAct) {
        saysBetween([older.digest.token] + older.between)
    }

    /// Notes what the food was, each once and never what it says now. Nothing changes where all of it is noted already.
    mutating func saysBetween(_ tokens: [String]) {
        var seen = Set(between + [digest.token])
        between = Array((tokens.filter { seen.insert($0).inserted } + between).prefix(HouseholdFoodBody.maxEarlier))
    }
}

/// A version's link: the first food, and how it was as the person last looked at it.
public nonisolated struct HouseholdFoodLink: Codable, Equatable, Sendable {
    /// Who put the first one in, as hex.
    var author: String
    /// The first one's item, as hex.
    var item: String
    /// The digest of the first one when this version was made, or when the person last answered Keep mine or Use it here too;
    /// `nil` when it could not be read then.
    public var basedOn: HouseholdTextDigest?
    /// The first one as it was then. It moves with ``basedOn``, always together.
    public var kept: FoodItem?

    /// Makes a link to `original` as it is now.
    public init(original: HouseholdFoodKey, now food: FoodItem?) {
        author = original.author.hex
        item = original.item.hex
        kept = food.map(HouseholdRecipeSending.outgoing)
        basedOn = food.flatMap { HouseholdTextDigest(hex: HouseholdRecipeParts.food($0).full) }
    }

    /// The link a row says.
    init?(_ body: HouseholdFoodBody) {
        guard let original = body.original else { return nil }
        self.init(original: original, now: nil)
        basedOn = body.basedOn
        kept = body.kept
    }

    /// The first one.
    public var original: HouseholdFoodKey? {
        guard let author = HouseholdHex.bytes(author).flatMap({ HouseholdMemberID($0) }),
              let item = HouseholdHex.bytes(item).flatMap({ HouseholdItemID($0) }) else { return nil }
        return HouseholdFoodKey(author: author, item: item)
    }
}

/// Everything waiting for one food. One of each kind: a later act of a kind takes the place of the earlier.
public nonisolated struct HouseholdWaitingFood: Codable, Equatable, Sendable {
    /// New words or numbers.
    public var text: HouseholdFoodTextAct?
    /// Shared, or taken out.
    public var sharing: HouseholdSharingAct?
    /// A version's link, or where it was last looked at.
    public var link: HouseholdFoodLink?
    /// Which food of this person's it is, when that is not the item's own id.
    public var bookID: UUID?

    /// The keys it is written with.
    enum CodingKeys: String, CodingKey { case text, sharing, link, bookID }

    /// No acts.
    public init() {}

    /// Whether nothing waits.
    public var isEmpty: Bool { text == nil && sharing == nil && link == nil && bookID == nil }

    /// These acts without those `done` carried: what the person did meanwhile stays.
    func without(_ done: HouseholdWaitingFood) -> HouseholdWaitingFood {
        var left = self
        if left.text == done.text { left.text = nil }
        if left.sharing == done.sharing { left.sharing = nil }
        if left.link == done.link { left.link = nil }
        if left.bookID == done.bookID { left.bookID = nil }
        return left
    }

    /// Takes `later` over these.
    mutating func take(_ later: HouseholdWaitingFood) {
        if let newer = later.text { noteText(newer) }
        sharing = later.sharing ?? sharing
        link = later.link ?? link
        bookID = later.bookID ?? bookID
    }

    /// The person changed the food; what waited before goes under it.
    mutating func noteText(_ act: HouseholdFoodTextAct) {
        var act = act
        if let held = text { act.follows(held) }
        text = act
    }

    /// The person shared it or took it out. Taken out: what was waiting goes nowhere any more.
    mutating func noteSharing(_ shares: Bool, at: Date, startedFrom: Data?) {
        sharing = HouseholdSharingAct(at: at, startedFrom: startedFrom, shares: shares)
        if !shares { text = nil }
    }

    /// Those of these acts that `row`, which was written without them, does not say: the food when it is neither its own nor
    /// among its earlier ones, and the link when it is another.
    func notSaid(by row: HouseholdSharedFood) -> HouseholdWaitingFood {
        var left = HouseholdWaitingFood()
        if let text {
            let known = Set(row.body.earlier.map(\.full) + [row.digest.full])
            if !([text.digest] + text.betweenDigests).allSatisfy({ known.contains($0.full) }) { left.text = text }
        }
        if let link, row.body.original != link.original || row.body.basedOn != link.basedOn { left.link = link }
        if let bookID, row.bookID != bookID { left.bookID = bookID }
        return left
    }
}
