// HouseholdFridgeFoodViews.swift
// Fernlet
//
// Where the table and the fridge live (household step 4d, owner 2026-12-14: on Food, not in the house): two rows, always there
// in a household, "The table" with its dishes and "Fridge" with its tubs, each opening its page. And Log meal's Fridge helper
// beside Recent, while there is a tub, with the sheet that lists them: a tub there opens Eat.
//
// With no household, after the duress code, or with Catch up in person off and nothing on them, none of it shows and Food is
// today's.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// "The table" and "Fridge" on Food, in one section. Draws nothing where neither shows.
struct HouseholdFoodRows: View {
    let household: HouseholdState
    /// Opens the table's page.
    let openTable: () -> Void
    /// Opens the fridge's page.
    let openFridge: () -> Void

    var body: some View {
        let shown = HouseholdFoodRowsShown(table: household.table, fridge: household.fridge)
        if !shown.isEmpty {
            FernletFramedSection {
                if let dishes = shown.table {
                    HouseholdButtonRow(label: HouseholdRowLabel(icon: .sprite(HouseholdJoinSprites.pot), title: Text(HouseholdTableCopy.title),
                                                                value: Text(HouseholdFridgeWording.dishes(dishes))), action: openTable)
                        .accessibilityIdentifier("food.table")
                }
                if let tubs = shown.fridge {
                    HouseholdButtonRow(label: HouseholdRowLabel(icon: .sprite(TubArt.fridge), title: Text(HouseholdFridgeCopy.title),
                                                                value: Text(HouseholdFridgeWording.tubs(tubs))), action: openFridge)
                        .accessibilityIdentifier("food.fridge")
                }
            }
        }
    }
}

/// "Fridge", one of Log meal's small helpers (as `FoodHelperButton`). In a household it stands where Recent stood, also with an
/// empty fridge (owner change 2026-12-15, `LogMealPastButton`); without a fridge it draws nothing.
struct HouseholdFridgeHelperButton: View {
    let household: HouseholdState
    let action: () -> Void

    var body: some View {
        if household.fridge.isOn {
            Button(action: action) {
                HStack(spacing: 8) {
                    WorldSpriteView(sprite: TubArt.fridge, scale: 2)
                    Text(HouseholdFridgeCopy.title)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
            .accessibilityIdentifier("meal.fridge")
        }
    }
}

/// The tubs, from Log meal: each opens the sheet for how much, and once that is added both close.
struct HouseholdFridgePickSheet: View {
    let household: HouseholdState
    /// Hears which meal was added, for the logged strip.
    var reporter = MealLogReporter.none
    /// The moment it opened, in a DEBUG test scene.
    var fixedNow: Date?
    /// Runs once a meal is added from it.
    var onEaten: () -> Void = {}
    @State private var eating: HouseholdFridgeTub?
    @Environment(\.dismiss) private var dismiss

    private var board: HouseholdFridgeBoard { household.fridge }

    var body: some View {
        let now = fixedNow ?? Date()
        VStack(spacing: 0) {
            SheetHeader(title: Text(HouseholdFridgeCopy.title), onCancel: { dismiss() }) { EmptyView() }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    let tubs = board.shown(at: now)
                    // An empty fridge says so, and how things get in (owner change 2026-12-15: the button is there all the same).
                    if tubs.isEmpty { HouseholdFridgeNothing().padding(.top, 24) }
                    // R2: bounded by the tubs a household keeps within 4 days.
                    ForEach(tubs) { tub in
                        HouseholdTubCard(tub: tub, board: board, now: now, hasButtons: false,
                                         handlers: HouseholdTubHandlers(eat: { eating = $0 }, gone: { _ in }, open: { eating = $0 }))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
        }
        .fernletSheet()
        .accessibilityIdentifier("fridge.pick")
        .sheet(item: $eating) { tub in
            HouseholdFridgeEatSheet(household: household, tub: tub, reporter: reporter, now: now) {
                dismiss()
                onEaten()
            }
            .worldDesignLanguage()
        }
        .onChange(of: board.isOn, initial: true) { _, isOn in if !isOn, eating == nil { dismiss() } }
    }
}
