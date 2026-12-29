// HouseholdPetAddSheet.swift
// Fernlet
//
// Adding a pet (step 4b; the drawings' `q2`): Cancel, "Add a pet", and the four kinds two to a row, each a tile with the kind's pet
// and its word; one to a row at accessibility sizes. Picking one closes the sheet and opens the new pet's look, where it gets its
// name. Each tile is one VoiceOver stop, a button.

import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// Add a pet.
struct HouseholdPetAddSheet: View {
    /// A kind was picked.
    let pick: (HouseholdPetKind) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let perRow = dynamicTypeSize.isAccessibilitySize ? 1 : 2, kinds = HouseholdPetKind.allCases
        ScrollView {
            VStack(spacing: 12) {
                // R2: four kinds, so two rows (four at accessibility sizes).
                ForEach(Array(stride(from: 0, to: kinds.count, by: perRow)), id: \.self) { start in
                    HStack(spacing: 12) {
                        ForEach(kinds[start ..< min(start + perRow, kinds.count)], id: \.self) { kind in tile(kind) }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(HouseholdPetsCopy.add), onCancel: { dismiss() })
        }
        .fernletSheet()
        .accessibilityIdentifier("household.pets.add.sheet")
    }

    /// The drawings' pet of each kind (`pBiscuit`, `pMochi`, `pRabbit`, `pBird`).
    static func sample(_ kind: HouseholdPetKind) -> HouseholdPetLook {
        switch kind {
        case .dog: HouseholdPetLook(name: "", kind: .dog, coat: .patches, main: 0, second: 0, ears: .floppy, eyes: 0, collar: 1, size: .medium)
        case .cat: HouseholdPetLook(name: "", kind: .cat, coat: .tabby, main: 5, second: 4, ears: .pointy, eyes: 0, collar: 2, size: .medium)
        case .rabbit: HouseholdPetLook(name: "", kind: .rabbit, coat: .patches, main: 3, second: 4, ears: .pointy, eyes: 0, collar: 2, size: .medium)
        case .bird: HouseholdPetLook(name: "", kind: .bird, coat: .plain, main: 0, second: 0, ears: nil, eyes: 0, collar: 0, size: .medium)
        }
    }

    private func tile(_ kind: HouseholdPetKind) -> some View {
        Button {
            dismiss()
            pick(kind)
        } label: {
            VStack(spacing: 6) {
                HouseholdPetSpriteView(look: Self.sample(kind), scale: 2.4, followsSize: false)
                Text(HouseholdPetsCopy.kind(kind))
                    .font(FernletFramedFont.bodyBold)
                    .foregroundStyle(WorldPalette.bark)
                    .fernletWrappingText()
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .fernletFrameRulePiece(.tile, fill: WorldPalette.paper, cornerRadius: 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("household.pets.add.\(kind.rawValue)")
    }
}
