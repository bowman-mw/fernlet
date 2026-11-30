// OnePickPerItem.swift
// Food search review 2026-11-29, F5: a model's meal answer keeps one catalog food per typed food.
// Pure value logic.
import Foundation

/// Keeps one catalog food for each food a person typed, out of the foods a model answered with.
///
/// The on-device model could answer "burger with fries" with a hamburger, a cheeseburger and two
/// chains' fries, and "a big mac" with a Big Mac, a Big Mac without sauce and three more rows, and the
/// meal logged all of them at high confidence (1,127 and 1,129 kcal). A person who types one food ate
/// one of it. The owner's call of 2026-11-30: keep the best pick for each typed food, and pause for
/// review whenever a pick was dropped or the answer still holds more foods than the text names.
///
/// - **A version of a typed food** is a pick whose name says every word of that food whole
///   (``FoodPlainness/saysItem(_:item:)``): "Big Mac" and "Big Mac, no sauce" for "big mac", a
///   hamburger and a cheeseburger for "burger". Two or more versions of one typed food keep the one
///   the standard search order ranks first among them; the same row picked twice counts as two.
/// - **Any other pick stays.** It may be a part of a dish the catalog has no row for (cheese and
///   bread for "grilled cheese"), which no rule here can tell from a stray pick; ``Outcome/namesMoreFoodsThanTyped``
///   says the answer holds more foods than were typed, and the caller opens the review sheet.
///
/// The typed foods are `MealItemSplitter`'s items with their amounts set aside (`MealAmountText.foodText(of:)`).
public nonisolated enum OnePickPerItem {
    /// What ``outcome(for:description:)`` decided.
    public struct Outcome: Equatable, Sendable {
        /// The positions, in the order given, of the picks to keep.
        public let keptIndexes: [Int]
        /// How many picks were dropped as a second version of a typed food.
        public let droppedCount: Int
        /// How many foods the text names.
        public let typedItemCount: Int

        /// Whether any pick was dropped.
        public var isChanged: Bool { droppedCount > 0 }
        /// Whether the kept picks still outnumber the foods the text names.
        public var namesMoreFoodsThanTyped: Bool { keptIndexes.count > typedItemCount }
        /// Whether the person should look at the answer before it is logged.
        public var needsReview: Bool { isChanged || namesMoreFoodsThanTyped }
    }

    /// R2: the most picks one answer is checked for; the model tiers cap theirs at 30 and 8.
    public static let maximumPicks = 64

    /// The picks to keep out of `picks`, the catalog foods a model answered `description` with.
    /// R2: bounded by ``maximumPicks`` × the typed items (`MealItemSplitter` caps those).
    public static func outcome(for picks: [FoodItem], description: String) -> Outcome {
        let typed = MealItemSplitter.items(from: MealItemSplitter.unmarked(description)).map(MealAmountText.foodText(of:))
        let checked = Array(picks.prefix(maximumPicks))
        let owners = checked.map { pick in typed.firstIndex { FoodPlainness.saysItem(pick.name, item: $0) } }
        var dropped = Set<Int>()
        for (itemIndex, item) in typed.enumerated() {
            let versions = checked.indices.filter { owners[$0] == itemIndex }
            guard versions.count > 1 else { continue }
            let best = FoodItemSearch.scoredResults(
                for: item, in: FoodItemSearch.Index(foodItems: versions.map { checked[$0] }), limit: 1
            ).first?.item.id
            let keep = versions.first { checked[$0].id == best } ?? versions[0]
            dropped.formUnion(versions.filter { $0 != keep })
        }
        return Outcome(
            keptIndexes: picks.indices.filter { !dropped.contains($0) },
            droppedCount: dropped.count,
            typedItemCount: typed.count
        )
    }
}
