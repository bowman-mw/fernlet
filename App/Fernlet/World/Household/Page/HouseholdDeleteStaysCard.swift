// HouseholdDeleteStaysCard.swift
// Fernlet
//
// Delete everything, in a household (household spec section 15, `del1`): its own card, "Stays with Maple
// Street", between "This deletes" and "Kept on purpose". Deleting one person's data changes nothing for the
// others (owner, 2026-12-03); the sentence about the person's other device shows only while one is in.

import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// What Delete everything says stays with the household, while this device is in one.
struct HouseholdDeleteStays: Equatable {
    /// The household's name as this device shows it.
    let household: String
    /// "Recipes you put in · 9".
    let recipesPutIn: Int
    /// "Versions and products · 17".
    let productsPutIn: Int
    /// The word for another of this person's devices that is in ("iPad"), or `nil` with none.
    let otherDevice: String?

    /// The card for `model`, or `nil` while this device is in no household.
    init?(model: HouseholdScreenModel) {
        guard model.standing.isIn else { return nil }
        household = model.householdWord
        recipesPutIn = model.counts.recipesPutIn
        productsPutIn = model.counts.productsPutIn
        otherDevice = model.otherDevice.map { HouseholdPageCopy.deviceWord($0.kind) }
    }
}

/// The "Stays with Maple Street" card of Delete everything (`del1`): four rows with their pixel icons (dropped at
/// accessibility sizes, as the sheet's own lists drop theirs), then the note.
struct HouseholdDeleteStaysCard: View {
    let stays: HouseholdDeleteStays
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(verbatim: AddressedCopy.plain(HouseholdPageCopy.staysWith(stays.household)))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("deleteAll.householdList")
            VStack(alignment: .leading, spacing: 10) {
                row(WorldSprites.diary, HouseholdPageCopy.recipesPutIn(stays.recipesPutIn), detail: HouseholdPageCopy.withYourName)
                row(WorldSprites.doc, HouseholdPageCopy.productsPutIn(stays.productsPutIn), detail: HouseholdPageCopy.withYourName)
                row(YourSpacesSprites.house, HouseholdPageCopy.housePlantsPets, detail: nil)
                row(WorldSprites.basket, HouseholdGroceryCopy.listAndGym, detail: nil)
            }
            .settingsCard()
            note
        }
    }

    /// One thing that stays: one stop for VoiceOver.
    private func row(_ sprite: WorldSprite, _ title: LocalizedStringResource, detail: LocalizedStringResource?) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if !dynamicTypeSize.isAccessibilitySize { WorldPlaqueIcon(sprite: sprite, scale: 2).padding(.top, 2) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(FernletFramedFont.rowTitleBold)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                if let detail {
                    Text(detail)
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(look?.dim ?? Color.slate)
                        .fernletWrappingText()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    /// "Deleting yours doesn't change anything for the others." and, with another device in, the sentence about it.
    private var note: some View {
        let lines = [HouseholdPageCopy.deleteOthers] + (stays.otherDevice.map { [HouseholdPageCopy.deleteOtherDevice($0)] } ?? [])
        return Text(verbatim: lines.map { AddressedCopy.plain($0) }.joined(separator: " "))
            .font(.fernlet(.bodySmall))
            .foregroundStyle(Color.slate)
            .fernletWrappingText()
    }
}
