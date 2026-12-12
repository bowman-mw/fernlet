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
    /// What the name field opened with, when it was made of the foods' names; nil for a name the person
    /// typed or the dish's own.
    private let foodsTitle: (drawn: String, stored: String)?

    /// A draft named by `title`, or by its ticked foods when there is none (the first three, or every
    /// food when nothing is ticked).
    init(title: String?, mealType: MealType, items: [Item], unmatchedItems: [String] = []) {
        self.mealType = mealType
        self.items = items
        self.unmatchedItems = unmatchedItems
        if let title, !title.isEmpty {
            name = title
            foodsTitle = nil
        } else {
            let ticked = items.filter(\.isTicked)
            let foods = (ticked.isEmpty ? items : ticked).map(\.component.name)
            let stored = foods.prefix(3).joined(separator: ", ")
            name = FoodNames.shownTitle(stored, components: foods)
            foodsTitle = (name, stored)
        }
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

    /// The name to store. A title made of the foods is stored as their English names while it still names
    /// the meal's first three foods, so a screen can draw it in the app's language (``Meal/shownName``);
    /// once a tick has changed them, the words on screen are kept.
    private func storedName(for snapshots: [MealComponentSnapshot]) -> String {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let foods = snapshots.prefix(3).map(\.name).joined(separator: ", ")
        guard !typed.isEmpty else { return foods }
        guard let foodsTitle, typed == foodsTitle.drawn, foodsTitle.stored == foods else { return typed }
        return foodsTitle.stored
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
