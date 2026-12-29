// HouseholdRecipeElsewhere.swift
// Fernlet
//
// What the recipe book, the plan and an ingredient say of a household's recipe this device can't show (step 2d, spec section
// 16): one a newer Fernlet saved, and one that is in a household this device is not in, or was taken out. In a decoy a
// planned dinner has its name and nothing else.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// A recipe a newer Fernlet saved (`nw3`): "Update Fernlet to see this" under an info mark, with whose it is. Nothing to tap.
struct HouseholdUnreadableTile: View {
    let tag: RecipeTileTag

    var body: some View {
        RecipeTileFace(model: model)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: model.name + ", " + tag.spokenLine))
            .accessibilityIdentifier("recipeBook.unreadable")
    }

    private var model: RecipeTileModel {
        RecipeTileModel(name: AddressedCopy.plain(HouseholdRecipeCopy.updateToSee), kind: .yours,
                        icon: DishArt.icon(forDishNamed: "", mainIngredient: nil), lead: nil, photoRecipeID: nil, tag: tag,
                        isUnreadable: true)
    }
}

/// One planned dinner whose recipe this device has not (`plan`): its name, and where it is, unless nothing may be said.
struct HouseholdPlannedElsewhereRow: View {
    let dinner: PlannedDinner
    /// This device's word.
    let device: String

    var body: some View {
        HouseholdRowLabel(icon: .sprite(WorldSprites.bowlInk), title: title, detail: detail)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("plan.elsewhere")
    }

    private var title: Text {
        dinner.name.map { Text(verbatim: $0) } ?? Text(HouseholdRecipeCopy.plannedNoName)
    }

    private var detail: Text? {
        switch dinner.place {
        case .here, .unsaid: nil
        case .householdElsewhere: Text(HouseholdRecipeCopy.notOnDevice(device))
        case .notSharedAnymore: Text(HouseholdRecipeCopy.notShared)
        }
    }
}

/// The line under an ingredient that is a household's recipe this device can't read.
struct HouseholdElsewhereNote: View {
    /// Whether this device is in the household: the recipe was then taken out of it.
    let isInHousehold: Bool
    let device: String
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Text(isInHousehold ? HouseholdRecipeCopy.notShared : HouseholdRecipeCopy.notOnDevice(device))
            .font(FernletFramedFont.rowDetail)
            .foregroundStyle(look?.dim ?? WorldPalette.dim)
            .fixedSize(horizontal: false, vertical: true)
    }
}
