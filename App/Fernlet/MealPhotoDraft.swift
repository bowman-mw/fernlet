import FernletDomainModel
import FernletScoring
import Foundation
import FoodCatalog

/// A meal read from a photo, as "Check this meal" holds it: the foods, which of them count, the meal's
/// name and slot. Nothing here is logged until the person taps "Log meal" (``meal``).
///
/// Every calorie and macro comes from the catalog rows behind ``Item/component``; the photo gave only
/// names and rough grams.
nonisolated struct MealPhotoDraft: Identifiable {
    /// One food on the sheet, with its tick.
    struct Item: Identifiable {
        /// The catalog food and its amount, edited as on every other meal sheet.
        var component: MealComponentCorrectionInput
        /// The reader was guessing: shown with "Not sure" until the person ticks it.
        let isUnsure: Bool
        /// Whether the food counts.
        var isTicked: Bool
        var id: UUID { component.id }

        /// A food as it opens: ticked unless the reader was guessing.
        init(component: MealComponentCorrectionInput, isUnsure: Bool = false) {
            self.component = component
            self.isUnsure = isUnsure
            isTicked = !isUnsure
        }
    }

    let id = UUID()
    /// The meal's name field.
    var name: String
    var mealType: MealType
    var items: [Item]
    /// Foods the reader named that Fernlet's list does not have, shown under "Couldn't find".
    let unmatchedItems: [String]

    /// A draft named by `title`, or by its ticked foods when there is none (``foodsTitle(_:)``).
    init(title: String?, mealType: MealType, items: [Item], unmatchedItems: [String] = []) {
        self.mealType = mealType
        self.items = items
        self.unmatchedItems = unmatchedItems
        let ticked = items.filter(\.isTicked)
        name = title.flatMap { $0.isEmpty ? nil : $0 }
            ?? Self.foodsTitle((ticked.isEmpty ? items : ticked).map { FoodNames.shown($0.component.name) })
    }

    /// A meal's title made of its first three foods in the app's language, "Fideos, carne y huevo": each
    /// name up to its first comma or bracket, so the catalog's "cocinados" and "sin especificar" stay out.
    static func foodsTitle(_ shownNames: [String]) -> String {
        var short: [String] = []
        for name in shownNames where short.count < 3 {
            let plain = name.prefix { $0 != "," && $0 != "(" }.trimmingCharacters(in: .whitespaces)
            let word = short.isEmpty ? plain : plain.prefix(1).lowercased() + plain.dropFirst()
            guard !word.isEmpty, !short.contains(where: { $0.caseInsensitiveCompare(word) == .orderedSame }) else { continue }
            short.append(word)
        }
        return short.formatted(.list(type: .and))
    }

    /// The foods that count.
    var tickedComponents: [MealComponentCorrectionInput] {
        items.filter(\.isTicked).map(\.component)
    }

    /// "Log meal" waits for a tick: an empty meal is never logged.
    var canLog: Bool { items.contains(where: \.isTicked) }

    /// What the ticked foods add up to, which is what ``meal`` logs.
    var total: Macros {
        tickedComponents.map(\.snapshot).reduce(into: MacroTotals()) { $0.add($1.macros) }.macros
    }

    /// Adds a food the person picked, ticked, at one usual serving.
    mutating func add(_ component: MealComponentCorrectionInput) {
        items.append(Item(component: component))
    }

    /// The meal to log: the ticked foods, the name and the slot. Nil while nothing is ticked.
    var meal: Meal? {
        let snapshots = tickedComponents.map(\.snapshot)
        guard !snapshots.isEmpty else { return nil }
        var micronutrients = Micronutrients()
        for snapshot in snapshots { micronutrients.add(snapshot.micronutrients) }
        let macros = total
        return Meal(
            name: storedName(for: snapshots), mealType: mealType, macros: macros, macroSnapshot: macros,
            micronutrientSnapshot: micronutrients, componentSnapshots: snapshots, mealSource: .manual,
            isAIFallback: false, quality: macros.protein >= Macros.goodProteinThreshold ? .good : .ok,
            confidence: MealConfidence.reviewed.token, note: "", source: MealLogSource.foundationModelFoodSelection
        )
    }

    /// The name to store: the words in the field, or the foods' frozen English names when it was emptied,
    /// the title a screen can draw in the app's language (``Meal/shownName``).
    private func storedName(for snapshots: [MealComponentSnapshot]) -> String {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? snapshots.prefix(3).map(\.name).joined(separator: ", ") : typed
    }
}

extension MealPhotoDraft {
    /// The draft for a meal the Vision reader matched, every food ticked: the same sheet, whichever
    /// reader answered (owner, 2026-12-12). Nil when a meal has no foods behind its numbers, so there is
    /// nothing to tick.
    ///
    /// `typedName` is the meal's name when there is one; the words the Vision reader made up never are.
    init?(resolution: MealResolution, typedName: String?) {
        guard let first = resolution.meals.first,
              resolution.meals.allSatisfy({ !$0.componentSnapshots.isEmpty }) else { return nil }
        let components = resolution.meals.flatMap(\.componentSnapshots)
        self.init(
            title: typedName ?? first.shownName, mealType: first.mealType,
            items: components.map { Item(component: MealComponentCorrectionInput(snapshot: $0)) },
            unmatchedItems: resolution.unmatchedItems
        )
    }
}
