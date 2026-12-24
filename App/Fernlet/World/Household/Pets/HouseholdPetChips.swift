// HouseholdPetChips.swift
// Fernlet
//
// Who came along on a walk or a run (step 4b; the drawings' `w1` to `w5`), as small pieces the walk's own screens mount: the pets as
// chips that tick on and off ("Coming along?" on the blue button's card, "Did someone come along?" in the note when a walk ends,
// "Came along" when it is edited in Move), the walk bar's line "With Biscuit" with a paw, and Move's caption "With Biscuit". Step
// 4c changes these screens next, so each piece stands alone. With no household, or in a decoy, the walk's screens show none.
//
// A chip is one VoiceOver stop: the pet's name, selected or not, after the heading.

import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// One pet a chip shows.
nonisolated struct HouseholdPetChipEntry: Equatable, Sendable, Identifiable {
    /// The walk's own key for it (the pet's item in hex, or its name).
    let id: String
    /// The name shown: the kind's word where the name was reported here.
    let name: String
    /// How it looks; `nil` draws the paw (a pet no longer in the house, still named on a workout).
    var look: HouseholdPetLook?
}

/// The pets as chips, with their heading.
struct HouseholdPetChips: View {
    /// The heading over the chips.
    enum Title: Equatable {
        /// "Coming along?"
        case comingAlong
        /// "Did someone come along?"
        case didSomeoneComeAlong
        /// "Came along"
        case cameAlong

        var words: LocalizedStringResource {
            switch self {
            case .comingAlong: HouseholdWalkCopy.comingAlong
            case .didSomeoneComeAlong: HouseholdWalkCopy.didSomeoneComeAlong
            case .cameAlong: HouseholdWalkCopy.cameAlong
            }
        }
    }

    /// The heading, or none.
    let title: Title?
    let pets: [HouseholdPetChipEntry]
    /// The ids ticked.
    @Binding var ticked: Set<String>
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title.words)
                    .font(FernletFramedFont.bodyBold)
                    .foregroundStyle(look?.text ?? WorldPalette.bark)
                    .fernletWrappingText()
                    .accessibilityAddTraits(.isHeader)
            }
            EqualColumnsOrStackLayout(spacing: 8) {
                // R2: six pets at most.
                ForEach(pets.prefix(HouseholdBounds.maxPets)) { pet in chip(pet) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("household.walk.chips")
    }

    private func chip(_ pet: HouseholdPetChipEntry) -> some View {
        let isOn = ticked.contains(pet.id)
        return Button {
            if isOn { ticked.remove(pet.id) } else { ticked.insert(pet.id) }
        } label: {
            HStack(spacing: 6) {
                if let look = pet.look {
                    HouseholdPetSpriteView(look: look, scale: 1.1, followsSize: false)
                } else {
                    WorldSpriteView(sprite: HouseholdHouseSprites.paw, scale: 2)
                }
                Text(verbatim: pet.name).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ChipButtonStyle(selected: isOn))
        .accessibilityLabel(Text(verbatim: pet.name))
        .accessibilityIdentifier("household.walk.chip.\(pet.id)")
    }
}

/// The walk bar's line: a paw and "With Biscuit".
struct HouseholdWalkWithLine: View {
    /// The names ticked, as shown.
    let names: [String]
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        HStack(spacing: 8) {
            WorldSpriteView(sprite: HouseholdHouseSprites.paw, scale: 2)
            Text(HouseholdWalkCopy.with(names))
                .font(FernletFramedFont.bodyBold)
                .foregroundStyle(look?.text ?? WorldPalette.bark)
                .fernletWrappingText()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("household.walk.with")
    }
}

/// Move's caption under a workout's line: "With Biscuit" on sage, small (`cap`).
struct HouseholdWalkWithCaption: View {
    /// The names on the workout.
    let names: [String]
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Text(HouseholdWalkCopy.with(names))
            .font(FernletFramedFont.note.weight(.semibold))
            .foregroundStyle(look?.text ?? WorldPalette.bark)
            .fernletWrappingText()
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(WorldPalette.sage, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .accessibilityIdentifier("household.walk.caption")
    }
}
