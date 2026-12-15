import FernletDomainModel
import FernletUI
import SwiftUI

/// The sheet a filled tray slot opens (game-feel item 6, approved 2026-12-02; question 5, pick A: one
/// meal opens it like a stack): the type as its title with Done, then that slot's meals as today's
/// meal cards, unchanged (tap to adjust, ✕ to remove with today's prompt), the slot's total when it
/// holds more than one meal, and "Add to <type>", which opens Log a meal with the type chosen.
///
/// It reads the slot's meals from the store on every render, so a removed or re-typed meal leaves at
/// once, and it closes itself when the slot is empty. SwiftUI shows one sheet per presenter, so Adjust,
/// the remove prompt and Log a meal are presented from inside this sheet, not by the Food panel.
struct FoodTraySlotSheet: View {
    var store: FernletStore
    let type: MealType
    /// The host's meal-logged toast, for meals added from here.
    var onMealsLogged: MealLogReporter = .none
    /// Opens the household's fridge on Food, from the notice that a dish was in it already (step 4d); `nil` offers no way there.
    var openFridge: (() -> Void)?
    @State private var correctingMeal: Meal?
    @State private var pendingRemoval: DestructiveConfirmation?
    @State private var isAddingMeal = false
    @Environment(\.dismiss) private var dismiss

    /// The slot's meals now, in the day's order.
    private var meals: [Meal] { FoodTraySlots.meals(of: type, in: store.day.meals) }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: Text(verbatim: type.displayName), onDone: { dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(meals) { meal in
                        TodayMealCard(
                            store: store,
                            meal: meal,
                            onDelete: { pendingRemoval = .removeMeal(meal, from: store) },
                            onCorrect: { correctingMeal = meal }
                        )
                        // Edit and Leftovers, in a household (step 4d); nothing without a fridge, and the card is today's.
                        HouseholdLeftoversButtons(household: store.household, meal: meal, onEdit: { correctingMeal = meal }, openFridge: fridgeOpener)
                    }
                    FoodTraySlotTotal(meals: meals, type: type, showsCalories: store.settings.showCalories)
                    addButton
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .padding(.bottom, 10)
            }
        }
        .foodSheetBackground()
        .onChange(of: meals.isEmpty) { _, isEmpty in
            if isEmpty { dismiss() }
        }
        .sheet(item: $correctingMeal) { meal in
            MealCorrectionSheet(store: store, meal: meal)
                .fernletFoodSheet(anchor: "sheet.mealCorrection")
        }
        .sheet(isPresented: $isAddingMeal) {
            // Closes this sheet too once the meal logs: the toast and its Undo show over the panel,
            // and a sheet left standing would hide them (the recipe book does the same).
            MealSheet(store: store, onLogged: onMealsLogged.then { dismiss() },
                      seed: MealSheetSeed(description: "", mealType: type))
                .fernletSheetChrome(anchor: "sheet.meal", detents: [.large])
        }
        .destructiveConfirmation($pendingRemoval)
    }

    /// Closes this sheet, then opens the fridge.
    private var fridgeOpener: (() -> Void)? {
        guard let openFridge else { return nil }
        return {
            dismiss()
            openFridge()
        }
    }

    /// "+ Add to lunch": Log a meal with this slot's type already chosen.
    private var addButton: some View {
        Button {
            isAddingMeal = true
        } label: {
            HStack(spacing: 10) {
                FernletIcon(.plus, scale: 2)
                FoodTrayCopy.addLabel(for: type)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.secondary))
        .padding(.top, 4)
        .accessibilityIdentifier("food.traySlot.add")
    }
}

/// A slot's total under its meals, shown only when it holds more than one: "<type> total", the protein
/// tag, and the calories when Show calories is on. Under a single meal it would only repeat that card.
struct FoodTraySlotTotal: View {
    let meals: [Meal]
    let type: MealType
    let showsCalories: Bool
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if meals.count > 1 {
            HStack(spacing: 10) {
                // One key with the slot as its argument, so a translator can put "total" where the
                // language wants it.
                Text("\(type.displayName) total")
                    .foregroundStyle(look?.dim ?? Color.slate)
                Spacer(minLength: 0)
                FoodMacroTag(kind: .protein, grams: meals.reduce(0) { $0 + $1.macros.protein })
                if showsCalories {
                    Text("\(meals.reduce(0) { $0 + $1.calories }) cal")
                        .foregroundStyle(look?.dim ?? Color.slate)
                }
            }
            .font(look == nil ? .fernlet(.stat) : FernletFramedFont.rowValue)
            .padding(.horizontal, 4)
        }
    }
}

extension DestructiveConfirmation {
    /// Removing a logged meal takes its sealed photo with it and can't be undone, so it asks first,
    /// through the same confirmation as the recipe-photo delete.
    static func removeMeal(_ meal: Meal, from store: FernletStore) -> DestructiveConfirmation {
        DestructiveConfirmation(
            title: "Remove this meal?",
            message: "\u{201C}\(meal.shownName)\u{201D} and any photo attached to it are removed from this device. Fernlet can't undo this.",
            confirmLabel: "Remove",
            auditEvent: "meal.deleteConfirmed",
            tone: .ask,
            perform: { store.deleteMeal(meal) }
        )
    }
}
