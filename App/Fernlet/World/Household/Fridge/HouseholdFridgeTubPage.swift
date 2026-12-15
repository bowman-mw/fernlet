// HouseholdFridgeTubPage.swift
// Fernlet
//
// One tub of the household's fridge (step 4d): what it is, how old, who cooked it; Eat; and changing one's mind after dinner.
// A tub that is Mine can be made anyone's; one this person cooked that is anyone's can be made theirs (NEW, not drawn). Gone,
// as on the fridge's page. Once the tub has gone, the page closes; but an Eat sheet that is open stays, says so (e5), and can still
// add what the person had: the page closes once the sheet has.

import FernletDomainModel
import FernletHousehold
import FernletUI
import SwiftUI

/// A tub's page. **Equatable, and whoever pushes it applies `.equatable()`** (see `HouseholdTablePage`).
struct HouseholdFridgeTubPage: View, Equatable {
    var store: FernletStore
    /// The tub as it was when it was tapped: what the page draws while it slides away after the tub has gone.
    let tub: HouseholdFridgeTub
    /// Hears which meal was added, for the logged strip.
    var reporter = MealLogReporter.none
    /// The moment it plays at, in a DEBUG test scene.
    var fixedNow: Date?

    /// Equal on which tub it is; how the tub stands is read from the board.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.store === rhs.store && lhs.tub.key == rhs.tub.key && lhs.fixedNow == rhs.fixedNow
    }

    @State private var eating: HouseholdFridgeTub?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fernletToastPresenter) private var toasts

    private var household: HouseholdState { store.household }
    private var board: HouseholdFridgeBoard { store.household.fridge }
    /// The tub as it stands now; `nil` once it has gone.
    private var live: HouseholdFridgeTub? { board.tub(tub.key) }

    var body: some View {
        let shown = live ?? tub, now = fixedNow ?? Date()
        HouseholdPageColumn {
            HouseholdFridgeTubHeader(tub: shown, board: board, now: now)
            HouseholdPageButton(title: Text(HouseholdFridgeCopy.eat), kind: .primary) { eating = shown }.accessibilityIdentifier("fridge.tubPage.eat")
            EqualColumnsOrStackLayout(spacing: 10) {
                if shown.canShare {
                    HouseholdPageButton(title: Text(HouseholdFridgeCopy.makeAnyones)) { change(household.fridgeActions.makeAnyones) }
                        .accessibilityIdentifier("fridge.tubPage.makeAnyones")
                } else if shown.canKeep {
                    HouseholdPageButton(title: Text(HouseholdFridgeCopy.makeMine)) { change(household.fridgeActions.makeMine) }
                        .accessibilityIdentifier("fridge.tubPage.makeMine")
                }
                HouseholdPageButton(title: Text(HouseholdFridgeCopy.gone)) { handlers.gone(shown) }.accessibilityIdentifier("fridge.tubPage.gone")
            }
            HouseholdNote(text: Text(HouseholdFridgeCopy.rule))
        }
        .fernletPushedPage(verbatim: shown.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $eating, onDismiss: { if live == nil { dismiss() } }) { tub in
            HouseholdFridgeEatSheet(household: household, tub: tub, reporter: reporter, now: fixedNow ?? Date()).worldDesignLanguage()
        }
        .onChange(of: live == nil, initial: true) { _, hasGone in if Self.closes(hasGone: hasGone, isEating: eating != nil) { dismiss() } }
        .accessibilityIdentifier("fridge.tubPage")
    }

    private var handlers: HouseholdTubHandlers {
        .over(household, toasts: toasts, eat: { eating = $0 }, open: { _ in })
    }

    /// Make it anyone's, or mine: felt, and the tub's tag says where it stands.
    private func change(_ act: @escaping @MainActor (HouseholdDishKey) async -> Bool) {
        let key = tub.key
        Task { @MainActor in FernletFeedback.system.play(await act(key) ? .moved : .failed) }
    }

    /// Whether the page closes now: its tub has gone and no Eat sheet is open over it. One that is open stays to the end.
    nonisolated static func closes(hasGone: Bool, isEating: Bool) -> Bool { hasGone && !isEating }
}
