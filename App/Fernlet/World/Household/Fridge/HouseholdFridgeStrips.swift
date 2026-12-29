// HouseholdFridgeStrips.swift
// Fernlet
//
// The strips the fridge raises (household step 4d), as today's strips are: "In the fridge" after Put away and Leftovers, "Gone"
// after Gone, each with the dish's name, a tub, and Undo. And what Put away and Leftovers do with their answer: a strip, the
// notice that one pot makes one tub when somebody else put it away first, nothing new when it was this person, a felt "no" when
// it could not be written down.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

extension HouseholdState {
    /// What a strip of the fridge's is known by.
    static let fridgeStripIdentifier = "fridgeToast"

    /// A strip of the fridge's: what happened, the dish, a tub, and Undo.
    func fridgeStrip(_ words: LocalizedStringResource, dish: String, undo: HouseholdFridgeUndo) -> FernletToastItem {
        let actions = fridgeActions
        return FernletToastItem(title: Text(words), detail: Text(verbatim: dish), spoken: [AddressedCopy.plain(words), dish].joined(separator: ", "),
                                identifier: Self.fridgeStripIdentifier, landing: .moved, onUndo: {
            Task { @MainActor in
                if await !actions.undo(undo) { FernletFeedback.system.play(.failed) }
            }
        }) {
            WorldSpriteView(sprite: TubArt.tub, scale: 3)
        }
    }

    /// Put away, on a dish of the table. `alreadyIn` hears of one somebody else put away first.
    func putAway(_ dish: HouseholdTableDish, toasts: FernletToastPresenter?, alreadyIn: @escaping (HouseholdFridgeAlreadyIn) -> Void) {
        let actions = fridgeActions
        Task { @MainActor [weak self] in
            let put = await actions.putAway(dish.key)
            self?.answer(put, dish: dish.name, undo: HouseholdFridgeUndo.putAway, toasts: toasts, alreadyIn: alreadyIn)
        }
    }

    /// Leftovers on a meal, answered with Mine or Anyone's.
    func leftovers(_ offer: HouseholdLeftoversOffer, isMine: Bool, toasts: FernletToastPresenter?, alreadyIn: @escaping (HouseholdFridgeAlreadyIn) -> Void) {
        let actions = fridgeActions
        Task { @MainActor [weak self] in
            let put = await actions.leftovers(offer.mealID, isMine)
            self?.answer(put, dish: offer.dish, undo: HouseholdFridgeUndo.leftovers, toasts: toasts, alreadyIn: alreadyIn)
        }
    }

    /// What a put says: the strip, the notice, or nothing.
    private func answer(_ put: HouseholdFridgePut, dish: String, undo: (HouseholdDishKey) -> HouseholdFridgeUndo, toasts: FernletToastPresenter?,
                        alreadyIn: (HouseholdFridgeAlreadyIn) -> Void) {
        switch put {
        case .into(let key): toasts?.show(fridgeStrip(HouseholdFridgeCopy.inTheFridge, dish: dish, undo: undo(key)))
        case .alreadyIn(let name?):
            FernletFeedback.system.play(.failed)
            alreadyIn(HouseholdFridgeAlreadyIn(by: name, dish: dish))
        case .alreadyIn(nil): FernletFeedback.system.play(.tick)
        case .notNow: FernletFeedback.system.play(.failed)
        }
    }
}

/// "Already in the fridge": somebody else put the dish away first, and Open the fridge.
struct HouseholdFridgeAlreadyInCard: View {
    let notice: HouseholdFridgeAlreadyIn
    /// Opens the fridge's page.
    let open: () -> Void

    var body: some View {
        HouseholdNoticeCard(sprite: TubArt.tub, title: Text(HouseholdFridgeCopy.alreadyIn),
                            detail: Text(HouseholdFridgeCopy.alreadyInLine(notice.by, dish: notice.dish)), buttons: {
            HouseholdSmallButton(title: Text(HouseholdFridgeCopy.openFridge), action: open).accessibilityIdentifier("fridge.alreadyIn.open")
        })
        .accessibilityIdentifier("fridge.alreadyIn")
    }
}
