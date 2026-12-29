// HouseholdPetsRows.swift
// Fernlet
//
// The rows of Plants and Pets (step 4b; `prow` and `pet` in the drawings' `s4b.js`): a tile with the plant or the pet, its name in
// bold and its line under it, and at the end Water, the drop, or Edit look. At accessibility sizes the button goes under the
// words, full width, as the large-text drawings have it. Each row is one VoiceOver stop: its name and line, with Water or Edit look
// as its action.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// A row's tile: the sprite on its square.
struct HouseholdPetsTile<Art: View>: View {
    /// The square's side: 36 for a plant, 52 for a pet, as drawn.
    let side: CGFloat
    /// Raised paper (a pet's) rather than sage (a plant's).
    var raised = false
    @ViewBuilder let art: () -> Art
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        art()
            .frame(width: side, height: side)
            .fernletFrameRulePiece(.tile, fill: raised ? (look?.raised ?? WorldPalette.paperLight) : WorldPalette.sage, cornerRadius: 8)
            .accessibilityHidden(true)
    }
}

/// A row: the tile, the words and the end.
struct HouseholdPetsRow<Tile: View, End: View>: View {
    let title: Text
    let detail: Text?
    @ViewBuilder let tile: () -> Tile
    @ViewBuilder let end: () -> End
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) { tile(); words }
                end().frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 12)
        } else {
            HStack(alignment: .center, spacing: 12) {
                tile()
                words
                end()
            }
            .padding(.vertical, 10)
            .frame(minHeight: 44)
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            title
                .font(FernletFramedFont.bodyBold)
                .foregroundStyle(look?.text ?? WorldPalette.bark)
                .fernletWrappingText()
            if let detail {
                detail
                    .font(FernletFramedFont.note)
                    .foregroundStyle(look?.dim ?? WorldPalette.dim)
                    .fernletWrappingText()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A plant's row: Water, or the drop once it had a drink today.
struct HouseholdPlantRow: View {
    let plant: HouseholdPlantEntry
    /// Whether Water may be tapped here.
    let mayWrite: Bool
    let water: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HouseholdPetsRow(title: Text(HouseholdPlantsCopy.name(plant.thing)), detail: Text(HouseholdPlantsCopy.stage(plant.stage))) {
            HouseholdPetsTile(side: 36) { WorldSpriteView(sprite: HouseholdHouseSprites.sprite(plant.thing), scale: 1.6) }
        } end: {
            end
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: HouseholdPlantsCopy.spoken(plant)))
        .modifier(HouseholdPlantWaterAction(isShown: !plant.hadDrinkToday && mayWrite, water: water))
        .accessibilityIdentifier("household.plants.row.\(plant.thing.rawValue)")
    }

    @ViewBuilder private var end: some View {
        if plant.hadDrinkToday {
            WorldSpriteView(sprite: WorldSprites.drop, scale: 2)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityIdentifier("household.plants.drop")
        } else if mayWrite {
            Button(action: water) { Text(HouseholdPlantsCopy.water).fernletWrappingText() }
                .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
                .accessibilityIdentifier("household.plants.water")
        }
    }
}

/// Water, as the row's VoiceOver action, while it can be given.
private struct HouseholdPlantWaterAction: ViewModifier {
    let isShown: Bool
    let water: () -> Void

    func body(content: Content) -> some View {
        if isShown {
            content.accessibilityAction(named: Text(HouseholdPlantsCopy.water)) { water() }
        } else {
            content
        }
    }
}

/// A pet's row: Edit look at the end, where the pet may be changed here.
struct HouseholdPetRow: View {
    let pet: HouseholdPetEntry
    /// Edit look, or nil where the look can't be changed here (`l2`, `l4`).
    let editLook: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let name = HouseholdPetsCopy.shownName(pet)
        HouseholdPetsRow(title: Text(verbatim: name), detail: Text(HouseholdPetsCopy.line(pet))) {
            HouseholdPetsTile(side: 52, raised: true) { HouseholdPetSpriteView(look: pet.look, scale: 2, followsSize: false) }
        } end: {
            if let editLook {
                Button(action: editLook) { Text(HouseholdPetsCopy.editLook).fernletWrappingText() }
                    .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                    .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
                    .accessibilityIdentifier("household.pets.editLook")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(name), \(AddressedCopy.plain(HouseholdPetsCopy.line(pet)))"))
        .modifier(HouseholdPetEditAction(editLook: editLook))
        .accessibilityIdentifier("household.pets.row")
    }
}

/// Edit look, as the row's VoiceOver action (the drawing reads the row as a button).
private struct HouseholdPetEditAction: ViewModifier {
    let editLook: (() -> Void)?

    func body(content: Content) -> some View {
        if let editLook {
            content
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { editLook() }
                .accessibilityAction(named: Text(HouseholdPetsCopy.editLook)) { editLook() }
        } else {
            content
        }
    }
}
