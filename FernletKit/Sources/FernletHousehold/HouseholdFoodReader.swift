// HouseholdFoodReader.swift
// FernletHousehold
//
// Which copy of a person's own shared food this device shows (household step 2e; plan section 18, rules 2, 3 and 6). THE ONE
// RULE for it: the page, a scan, a save, what goes up and what is asked all ask this file. Their own food and the household's
// may say different things. The own one gives way where it says what the household once had; anything else is the person's,
// typed where no act could be noted: it stands, and they are asked.
//
// NOTHING HERE WRITES: the person's foods take what is shown at their next save (`HouseholdFoodDesk.foodsBeforeAnySave()`).

import FernletDomainModel
import Foundation

/// The person's own products and foods, as the household's logic asks for them. The app's store is one.
@MainActor
public protocol HouseholdFoodBookReading: AnyObject {
    /// Every food of the person's own.
    var ownFoods: [FoodItem] { get }
    /// The ids of the recipes and foods this device knows were deleted: an id with a mark is never used again.
    var deletedIDs: Set<UUID> { get }
}

/// What the household says of an own food, as far as this device knows: the row, with what was done here and is not there yet
/// put over it as carrying it out will.
nonisolated struct HouseholdFoodSide {
    /// The food.
    var food: FoodItem
    /// What it says.
    var digest: HouseholdPartDigest
    /// When it was made so.
    var at: Date
    /// What it was before.
    var old: [HouseholdPartDigest]
    /// Whether the row's list of those is full: a text may have fallen off it.
    var isFull: Bool
}

/// How much one desk looked at: what a listing costs has to grow with the foods there are, not with their square. Only counted,
/// never shown; `HouseholdFoodEffortTests` holds the bound.
nonisolated final class HouseholdFoodEffort {
    /// How many readers were made: each goes through all of the person's foods and all that waits, once.
    var readers = 0
    /// How many waiting and carried acts were looked at to say which food is which item.
    var actsLookedAt = 0
    /// How many listings were made.
    var listings = 0
}

/// Reads the person's own foods and the household's together, as they stand now.
nonisolated struct HouseholdFoodReader {
    /// The household's.
    let shelf: HouseholdFoodShelf
    /// What this device remembers.
    let ledger: HouseholdFoodLedger
    /// The person's own, by id.
    let own: [UUID: FoodItem]
    /// The items of own foods that were put back under another id, by that id, as far as an act here says so: worked out once,
    /// since every food of a listing asks.
    private let moved: [UUID: HouseholdItemID]

    /// Makes a reader.
    init(shelf: HouseholdFoodShelf, ledger: HouseholdFoodLedger, own foods: [FoodItem], effort: HouseholdFoodEffort? = nil) {
        self.shelf = shelf
        self.ledger = ledger
        own = Dictionary(foods.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        moved = Self.moved(ledger)
        effort?.readers += 1
        effort?.actsLookedAt += ledger.waiting.count + ledger.carried.count
    }

    /// Which item each id stands for that an act gives one: what waits before what was carried out, and alike at every reading.
    private static func moved(_ ledger: HouseholdFoodLedger) -> [UUID: HouseholdItemID] {
        func items(_ acts: [(key: String, bookID: UUID?)]) -> [(UUID, HouseholdItemID)] {
            acts.compactMap { hex, bookID in
                bookID.flatMap { id in HouseholdHex.bytes(hex).flatMap { HouseholdItemID($0) }.map { (id, $0) } }
            }.sorted { $0.1 < $1.1 }
        }
        let acts = items(ledger.waiting.map { ($0.key, $0.value.bookID) }) + items(ledger.carried.map { ($0.key, $0.value.acts.bookID) })
        return Dictionary(acts, uniquingKeysWith: { first, _ in first })
    }

    /// Whether the item is in the household, or an act here says it will be.
    func isIn(_ item: HouseholdItemID) -> Bool {
        ledger.waiting(for: item)?.sharing?.shares ?? ledger.carried[item.hex]?.acts.sharing?.shares ?? (shelf.own[item]?.isLive == true)
    }

    /// The person's foods the household has or is about to have, with their own ids.
    var watched: [(item: HouseholdItemID, bookID: UUID)] {
        let live = shelf.ownLive.map { (item: $0.key.item, bookID: ledger.waiting(for: $0.key.item)?.bookID ?? $0.bookID) }
        let known = Set(live.map(\.item))
        let coming = Set(ledger.waiting.keys).union(ledger.carried.keys).compactMap { hex -> (item: HouseholdItemID, bookID: UUID)? in
            guard let item = HouseholdHex.bytes(hex).flatMap({ HouseholdItemID($0) }), !known.contains(item), isIn(item) else { return nil }
            let bookID = ledger.waiting[hex]?.bookID ?? ledger.carried[hex]?.acts.bookID ?? shelf.own[item]?.food?.bookID
            return (item, bookID ?? item.uuid)
        }
        return live + coming.sorted { $0.item < $1.item }
    }

    /// The item an own food is, or would be shared as: also one put back under another id a moment ago.
    func item(ofBook id: UUID) -> HouseholdItemID {
        moved[id] ?? shelf.item(ofBook: id)
    }

    /// What the household says of `item`, the acts of this device over it; `nil` where there is nothing to go by.
    func theirSide(_ item: HouseholdItemID) -> HouseholdFoodSide? {
        let row = shelf.own[item], carried = ledger.carried[item.hex]
        var side = row?.food.map { food in
            HouseholdFoodSide(food: food.food, digest: food.digest, at: food.body.actAt ?? .distantPast, old: food.body.earlier,
                              isFull: food.body.earlier.count >= HouseholdFoodBody.maxEarlier)
        }
        if let carried, let act = carried.acts.text, carried.row != row?.rowDigest { put(act, over: &side, isMoved: row?.isLive == true) }
        if let act = ledger.waiting(for: item)?.text {
            put(act, over: &side, isMoved: row?.isLive == true && act.startedFrom != row?.rowDigest && act.startedFrom != carried?.row)
        }
        return side
    }

    private func put(_ act: HouseholdFoodTextAct, over side: inout HouseholdFoodSide?, isMoved: Bool) {
        let mine = act.digest
        guard var held = side else {
            side = HouseholdFoodSide(food: act.food, digest: mine, at: act.at, old: act.betweenDigests, isFull: false)
            return
        }
        held.old += act.betweenDigests
        if held.digest.full != mine.full {
            // The rule of `HouseholdFoodStep`: where the row moved on, the later of the two.
            let isOvertaken = isMoved && held.at > HouseholdRecipeStep.floor(act.at)
            held.old.append(isOvertaken ? mine : held.digest)
            if !isOvertaken { (held.food, held.digest, held.at) = (act.food, mine, max(act.at, held.at)) }
        }
        side = held
    }

    // MARK: - The person's own and the household's

    /// Whether the person's copy says what `known` did, as far as an older Fernlet leaves it to be told.
    private static func says(_ food: FoodItem, _ mine: HouseholdPartDigest, _ known: HouseholdPartDigest) -> Bool {
        mine.full == known.full || (HouseholdRecipeOlderBuilds.isBare(food) && mine.loose == known.loose)
    }

    /// Whose copy of an own food stands.
    enum Pick: Equatable {
        /// Both say the same.
        case same
        /// The person's: changed where no act could be noted, or just theirs.
        case book
        /// The household's: the person's is an older one.
        case household
    }

    /// Whose copy stands. A copy is old when it says what the household had once, as the row lists it or this device remembers.
    /// What both last said is not enough where the row does not list it: that row was made without knowing of it.
    func pick(_ food: FoodItem, _ item: HouseholdItemID, _ side: HouseholdFoodSide) -> Pick {
        let mine = HouseholdRecipeParts.food(food)
        if mine.full == side.digest.full { return .same }
        if Self.says(food, mine, side.digest) { return .household }
        if !isIn(item), let out = ledger.whenTakenOut(item, theirs: side.digest), !Self.says(food, mine, out) { return .book }
        if side.isFull, let agreed = ledger.agreed(item), Self.says(food, mine, agreed) { return .household }
        return (side.old + ledger.old(item)).contains { Self.says(food, mine, $0) } ? .household : .book
    }

    /// An own food as this device shows it, and as every act on it starts (rule 2); `nil` for one the person's foods do not
    /// hold. One that is out of the household is the person's own, unless `evenIfTakenOut` asks for it as it would come back.
    func shown(ofBook id: UUID, evenIfTakenOut: Bool = false) -> (food: FoodItem, pick: Pick)? {
        guard let food = own[id] else { return nil }
        let item = item(ofBook: id)
        guard isIn(item) || evenIfTakenOut, let side = theirSide(item) else { return (food, .book) }
        let pick = pick(food, item, side)
        return (pick == .household ? Self.taking(side.food, into: food) : food, pick)
    }

    /// The household's words and numbers in the person's own food: its id stays, and what never travels.
    static func taking(_ theirs: FoodItem, into mine: FoodItem) -> FoodItem {
        var out = theirs
        out.id = mine.id
        out.lastVerified = mine.lastVerified
        out.sourceURL = mine.ownLink(whereSameAs: theirs)
        out.tags = theirs.tags + mine.tags.filter { HouseholdRecipeSending.isPrivate($0) && !theirs.tags.contains($0) }
        return out
    }
}
