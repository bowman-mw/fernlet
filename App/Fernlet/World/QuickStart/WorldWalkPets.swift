// WorldWalkPets.swift
// Fernlet
//
// Who came along, where the walk shows it (household step 4b): the blue button's card ("Coming along?"), the walk bar ("With
// Biscuit") and the walk's note ("Did someone come along?"). The chips and lines are the household's screens'
// (`HouseholdPetChips`, `HouseholdWalkWithLine`); these are only their mounts, kept apart so the walks together (step 4c) can
// change the same screens. None of them shows without pets: no household, the house off here, a decoy, the age pause.

import FernletUI
import SwiftUI

/// The card's chips: the pets, and which are ticked (kept by the map, which passes them to the walk's start).
struct WorldWalkPetsPick {
    /// The household's pets, in their order.
    let pets: [HouseholdPetChipEntry]
    /// The ticked chips, by id.
    let ticked: Binding<Set<String>>
}

/// "Coming along?" under the card's rows.
struct WorldWalkPetsCardChips: View {
    let pick: WorldWalkPetsPick

    var body: some View {
        HouseholdPetChips(title: .comingAlong, pets: pick.pets, ticked: pick.ticked)
            .accessibilityIdentifier("world.quickStart.comingAlong")
    }
}

/// "Did someone come along?" over the walk's note, when nobody was ticked at the start: a tick writes the names on the logged
/// workout at once.
struct WorldWalkPetsAsk: View {
    /// The household's pets, in their order.
    let pets: [HouseholdPetChipEntry]
    /// Called with the ticked chips' ids after each tick.
    let onChange: (Set<String>) -> Void
    @State private var ticked: Set<String> = []

    var body: some View {
        HouseholdPetChips(title: .didSomeoneComeAlong, pets: pets, ticked: $ticked)
            .padding(10)
            .background(WorldPalette.paper, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(WorldPalette.ink, lineWidth: 3))
            .onChange(of: ticked) { _, now in onChange(now) }
            .accessibilityIdentifier("world.walkToast.cameAlong")
    }
}

extension View {
    /// The walk bar's words with "With Biscuit" under them (its own element for VoiceOver) when somebody came along.
    func withCameAlong(_ names: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            self
            if !names.isEmpty {
                HouseholdWalkWithLine(names: names)
                    .accessibilityIdentifier("world.walkBar.cameAlong")
            }
        }
    }
}

extension View {
    /// The walk's note with "Did someone come along?" over it, when there are pets to ask about.
    func walkPetsAsk(_ pets: [HouseholdPetChipEntry], onChange: @escaping (Set<String>) -> Void) -> some View {
        VStack(spacing: 8) {
            if !pets.isEmpty { WorldWalkPetsAsk(pets: pets, onChange: onChange) }
            self
        }
    }
}

/// Move's "Came along" on a walk or a run (Edit workout): the chips, and that it stays in the person's log.
struct MoveCameAlongField: View {
    /// The pets there now, and the names the workout already has.
    let pets: [HouseholdPetChipEntry]
    /// The ticked chips, by name.
    let ticked: Binding<Set<String>>
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HouseholdPetChips(title: .cameAlong, pets: pets, ticked: ticked)
            Text(HouseholdWalkCopy.cameAlongNote)
                .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.body)
                .foregroundStyle(look?.dim ?? Color.slate)
                .fernletWrappingText()
        }
        .accessibilityIdentifier("workout.edit.cameAlong")
    }
}
