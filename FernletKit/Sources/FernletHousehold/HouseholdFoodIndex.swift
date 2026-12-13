// HouseholdFoodIndex.swift
// FernletHousehold
//
// What a scan and a search by name find of the household's (household step 2e; the owner's picks of 2026-12-12): the foods in
// the order a scan offers them. In memory only: the app hands it to `FoodCatalog.setHouseholdFoods(_:ownAsShown:)`, which
// looks in the person's own foods first. Nothing here is ever stored or synced (plan section 18, rule 11).

import FernletDomainModel
import Foundation

/// The household's foods for the food catalog.
public nonisolated struct HouseholdFoodIndex: Equatable, Sendable {
    /// One food of it.
    private struct Entry {
        let food: FoodItem
        let shared: HouseholdSharedFood

        /// Whether a scan offers this before `other`: the person's own first, an original before anybody's version, the one
        /// changed last, and then alike on every device.
        func precedes(_ other: Entry) -> Bool {
            if shared.isMine != other.shared.isMine { return shared.isMine }
            let (isVersion, theirs) = (shared.body.original != nil, other.shared.body.original != nil)
            if isVersion != theirs { return theirs }
            if shared.changedAt != other.shared.changedAt { return shared.changedAt > other.shared.changedAt }
            return shared.key < other.shared.key
        }
    }

    /// The foods that are not among the person's own, in the order a scan offers them: everybody else's, and own ones this
    /// device's foods do not hold. Each under the id a meal or a line points at (``HouseholdFoodShelf/food(withID:)``).
    public private(set) var foods: [FoodItem] = []
    /// Who put each of ``foods`` in, by its id: one only stands for a food inside a recipe its own person wrote
    /// (``HouseholdRecipeResolver/suppliedFoods(beside:open:)``).
    public private(set) var authors: [UUID: HouseholdMemberID] = [:]
    /// The person's own foods whose household copy is the newer one, as they are shown: theirs until their next save.
    public private(set) var ownAsShown: [FoodItem] = []

    /// Nothing: no household, a decoy, or products switched off with nothing of the person's shared.
    public init() {}

    init(_ reader: HouseholdFoodReader) {
        let shelf = reader.shelf
        guard shelf.isIn else { return }
        let held = Set(reader.watched.filter { reader.own[$0.bookID] != nil }.map(\.item))
        // One id means one person's food. Anybody can write a row under an id that is somebody else's, or this person's.
        let entries = shelf.foods.values.filter { shared in
            shelf.answers(shared) && reader.own[shared.foodID] == nil
                // Of the person's own, only one their foods do not hold, and not one they deleted a moment ago.
                && !(shared.isMine && (held.contains(shared.key.item) || !reader.isIn(shared.key.item)))
        }.map { Entry(food: $0.shown, shared: $0) }
        foods = entries.sorted { $0.precedes($1) }.map(\.food)
        authors = Dictionary(entries.map { ($0.food.id, $0.shared.key.author) }, uniquingKeysWith: { first, _ in first })
        ownAsShown = reader.watched.compactMap { reader.shown(ofBook: $0.bookID) }.filter { $0.pick == .household }.map(\.food)
            .sorted { $0.id.uuidString < $1.id.uuidString }
    }

    /// Those of ``foods`` with this barcode, however it was rendered, in order.
    public func candidates(forBarcode raw: String) -> [FoodItem] {
        guard let barcode = FoodBarcode.normalized(raw) else { return [] }
        return foods.filter { FoodBarcode.normalized($0.barcode) == barcode }
    }
}
