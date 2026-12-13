// HouseholdFoodSupply.swift
// FoodCatalog
//
// The products and foods other people of the person's household put in, as the catalog finds them (household step 2e; the
// owner's picks of 2026-12-12). Handed in by the app (`FoodCatalog.setHouseholdFoods(_:ownAsShown:)`), held in memory, and
// never stored, synced or made one of the person's own here.
//
// WHERE THEY ARE FOUND, and nowhere else:
//   - by barcode (`FoodCatalog.scan(_:)`, `FoodCatalog.item(forBarcode:)`), after the person's own and before every bundled
//     list. Only the two scanners ask by barcode.
//   - by name in a search the person typed (`FoodCatalog.results(for:…context: .userTyped…)`), which only the search fields
//     ask for (`CatalogTypeahead`: Log meal, the recipe editor, Adjust meal), and the spelling offered under an empty one.
// NOT in what reads a whole meal in words, a recipe page or a photo: those ask `candidates(for:)`, `scoredResults(for:)`,
// `exactNameMatch(forNormalized:)`, `ownFoods()`, `packagedFoods(…)`, `referenceIndex()` or a `.machineGenerated` search, and
// none of them looks here (`HouseholdFoodCatalogTests`). By id they are found only where the app also hands them to
// `setSuppliedItems(_:)`, as it does the foods of the household's recipes.

import FernletDomainModel
import Foundation

/// What a scan found.
public nonisolated struct FoodScan: Equatable, Sendable {
    /// Whose the food is.
    public enum Place: Equatable, Sendable {
        /// The person's own.
        case own
        /// Somebody else's in their household, or an own one that only the household holds.
        case household
        /// Fernlet's list.
        case catalog
    }

    /// The food: the amount sheet opens with it at once.
    public let food: FoodItem
    /// Whose it is.
    public let place: Place
    /// The household's others with the same barcode, in the order they come up, where their numbers differ from this one's and
    /// from each other's ("Sam saved this one too").
    public let others: [FoodItem]

    /// Makes one from its parts.
    public init(food: FoodItem, place: Place, others: [FoodItem] = []) {
        self.food = food
        self.place = place
        self.others = others
    }
}

/// The household's foods as the catalog holds them.
nonisolated struct HouseholdFoodSupply: Sendable {
    /// Every one, in the order a scan offers them.
    private(set) var foods: [FoodItem] = []
    /// The person's own foods the household has a newer copy of, by id, as they are shown.
    private(set) var ownAsShown: [UUID: FoodItem] = [:]
    private var byBarcode: [String: [FoodItem]] = [:]

    /// None.
    init() {}

    init(foods: [FoodItem], ownAsShown: [FoodItem]) {
        self.foods = foods
        self.ownAsShown = Dictionary(ownAsShown.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // R2: bounded by the rows one phone holds (the household's bounds).
        for food in foods {
            if let barcode = FoodBarcode.normalized(food.barcode) { byBarcode[barcode, default: []].append(food) }
        }
    }

    /// Whether there is nothing in it.
    var isEmpty: Bool { foods.isEmpty && ownAsShown.isEmpty }

    /// The foods with a barcode (normalized), in order.
    func foods(withBarcode barcode: String) -> [FoodItem] { byBarcode[barcode] ?? [] }

    /// `food` as it is shown: the household's newer copy of it, or itself.
    func shown(_ food: FoodItem) -> FoodItem { ownAsShown[food.id] ?? food }

    /// What a search by name offers beside the person's own `foods`: not one that says the same as one of theirs (the same name,
    /// barcode and numbers), which would be the same row twice. A copy only a recipe took hides nothing.
    func searchable(beside own: [FoodItem]) -> [FoodItem] {
        guard !foods.isEmpty else { return [] }
        let saved = Dictionary(grouping: own.filter { !$0.isHouseholdCopy }.map(shown)) { FoodItemSearch.normalized($0.name) }
        let held = Set(own.map(\.id))
        return foods.filter { food in
            guard !held.contains(food.id) else { return false }
            return saved[FoodItemSearch.normalized(food.name)]?.contains {
                FoodBarcode.normalized($0.barcode) == FoodBarcode.normalized(food.barcode) && $0.hasSameNumbers(as: food)
            } != true
        }
    }
}
