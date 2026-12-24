// WorldWalkPets.swift
// Fernlet
//
// Who came along, where the walk shows it (household step 4b): the blue button's card ("Coming along?"), the walk bar ("With
// Biscuit") and the walk's note ("Did someone come along?"). The chips and lines are the household's screens'
// (`HouseholdPetChips`, `HouseholdWalkWithLine`); these are only their mounts, kept apart so the walks together (step 4c) can
// change the same screens. None of them shows without pets: no household, the house off here, a decoy, the age pause.

import FernletLook
import FernletUI
import Foundation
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

/// How long the walk's note stays (household step 4b): its window from when it came up, from the last tick of "Did someone come
/// along?" once ticked, so ticking never races the note away; and whether it was undone, the only end that writes no walk line.
nonisolated struct WorldWalkNoteHold: Equatable, Sendable {
    /// How many times the window can start again before the note goes anyway.
    static let maxWaits = 256

    /// The logged walk the note is for.
    let walkID: UUID
    /// When the window last started.
    private(set) var since: ContinuousClock.Instant
    /// Whether Undo was tapped.
    private(set) var isUndone = false

    /// A hold for the note of `walkID`, its window starting `since`.
    init(walkID: UUID, since: ContinuousClock.Instant) {
        self.walkID = walkID
        self.since = since
    }

    /// What is left of `window` at `now` for the note of `id`: nothing for another walk's note.
    func left(of window: Duration, for id: UUID, now: ContinuousClock.Instant) -> Duration {
        guard id == walkID else { return .zero }
        return max(.zero, (since + window) - now)
    }

    /// A tick on the note's chips: the window starts again.
    mutating func ticked(at now: ContinuousClock.Instant) {
        since = now
    }

    /// Undo: the walk is gone, and no line goes up for it.
    mutating func undo() {
        isUndone = true
    }

    /// Whether the walk line goes up for the note of `id` as its hold ends: always, but after Undo.
    func writesLine(for id: UUID) -> Bool {
        id != walkID || !isUndone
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
