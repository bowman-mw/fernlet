// HouseholdLeftoversViews.swift
// Fernlet
//
// Leftovers, on one of today's meals in the Food tray (household step 4d): Edit and Leftovers under the meal's card, and the
// question "Put the rest in the fridge?" with Anyone's and Mine (Mine first in a household that shares the basics), and where
// Mine stays. Alone in the household it doesn't ask: the dish goes in as the sharing says, and the strip says so. With no
// household, after the duress code, or past its 4 days there is no button, and the meal's card is today's.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// Edit and Leftovers under one meal of the tray, while the store offers Leftovers for it; nothing otherwise.
struct HouseholdLeftoversButtons: View {
    let household: HouseholdState
    let meal: Meal
    /// Edit: today's Adjust.
    let onEdit: () -> Void
    /// Opens the fridge's page, from the notice that it was in already; `nil` where it can't be opened from here.
    var openFridge: (() -> Void)?
    /// The question, open over the tray; and the moment it plays at, in a DEBUG test scene.
    @State var asking: HouseholdLeftoversOffer?
    var fixedNow: Date?
    @State private var alreadyIn: HouseholdFridgeAlreadyIn?
    @Environment(\.fernletToastPresenter) private var toasts

    var body: some View {
        if let offer = household.fridgeActions.leftoversOffer(meal) {
            EqualColumnsOrStackLayout(spacing: 10) {
                HouseholdSmallButton(title: Text("Edit"), action: onEdit).accessibilityIdentifier("tray.meal.edit")
                Button { tap(offer) } label: {
                    HStack(spacing: 8) {
                        WorldSpriteView(sprite: TubArt.tub, scale: 2).accessibilityHidden(true)
                        Text(HouseholdFridgeCopy.leftovers).fernletWrappingText().multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                .accessibilityIdentifier("tray.meal.leftovers")
            }
            .modifier(HouseholdLeftoversQuestion(asking: $asking, now: fixedNow ?? Date()) { offer, isMine in put(offer, isMine: isMine) })
            .fernletPrompt(Text(HouseholdFridgeCopy.alreadyIn), isPresented: Binding(get: { alreadyIn != nil }, set: { if !$0 { alreadyIn = nil } }),
                           presenting: alreadyIn, tone: .fact) { notice in
                if let openFridge {
                    FernletPromptButton(Text(HouseholdFridgeCopy.openFridge), role: .main, identifier: "fridge.alreadyIn.open") {
                        alreadyIn = nil
                        openFridge()
                    }
                }
                FernletPromptButton("Done", role: .cancel) { alreadyIn = nil }
            } message: { notice in
                Text(HouseholdFridgeCopy.alreadyInLine(notice.by, dish: notice.dish))
            }
        }
    }

    /// Alone it goes straight in; otherwise it asks.
    private func tap(_ offer: HouseholdLeftoversOffer) {
        if offer.asks { asking = offer } else { put(offer, isMine: offer.mineFirst) }
    }

    private func put(_ offer: HouseholdLeftoversOffer, isMine: Bool) {
        household.leftovers(offer, isMine: isMine, toasts: toasts) { alreadyIn = $0 }
    }
}

/// "Put the rest in the fridge?": the dish and when it was cooked, Anyone's and Mine in the sharing's order, Cancel, and where
/// Mine stays.
struct HouseholdLeftoversQuestion: ViewModifier {
    @Binding var asking: HouseholdLeftoversOffer?
    let now: Date
    /// The answer: whether it is Mine.
    let answer: (HouseholdLeftoversOffer, Bool) -> Void

    func body(content: Content) -> some View {
        content.fernletPrompt(Text(HouseholdFridgeCopy.askTitle), isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
                              tone: .ask, accessory: asking.flatMap { HouseholdFridgeWording.mineNote($0) }.map { AnyView(note($0)) }) {
            if let offer = asking {
                if offer.mineFirst {
                    button(HouseholdFridgeCopy.mine, offer, isMine: true, isMain: true)
                    button(HouseholdFridgeCopy.anyones, offer, isMine: false, isMain: false)
                } else {
                    button(HouseholdFridgeCopy.anyones, offer, isMine: false, isMain: true)
                    button(HouseholdFridgeCopy.mine, offer, isMine: true, isMain: false)
                }
            }
            FernletPromptButton("Cancel", role: .cancel, identifier: "leftovers.cancel") { asking = nil }
        } message: {
            asking.map { Text(HouseholdFridgeWording.goesIn($0, now: now)) }
        }
    }

    private func button(_ title: LocalizedStringResource, _ offer: HouseholdLeftoversOffer, isMine: Bool, isMain: Bool) -> FernletPromptButton {
        FernletPromptButton(Text(title), role: isMain ? .main : .plain, identifier: isMine ? "leftovers.mine" : "leftovers.anyones") {
            asking = nil
            answer(offer, isMine)
        }
    }

    private func note(_ line: LocalizedStringResource) -> some View {
        Text(line)
            .font(FernletFramedFont.note)
            .foregroundStyle(WorldPalette.dim)
            .fernletWrappingText()
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("leftovers.note")
    }
}
