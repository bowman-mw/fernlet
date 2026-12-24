// HouseholdAskedSheet.swift
// Fernlet
//
// While they decide (`asked`), household spec section 15, approved 2026-12-03: the house with the people asked
// and you in front of it, "Asked Rae and Sam", each person's Joined or Not yet (a no is never shown, and neither
// is being in another household), the note and Done. The ask ends when the hangout ends or the person asking
// stops; Done closes the sheet and leaves that to the caller.

import FernletLook
import FernletSocial
import FernletUI
import SwiftUI

/// While they decide (`asked`): no Cancel, the picture first, then the title, one row per person asked, the note
/// and Done. VoiceOver: "Rae, you and Sam in front of the house, image" · "Asked Rae and Sam, heading" · "Rae,
/// Joined" · "Sam, Not yet" · the note · "Done, button".
struct HouseholdAskedSheet: View {
    /// The household's name ("Maple Street").
    let householdName: String
    /// Whether this ask starts the household (the note says it starts with the first yes) or adds to one.
    let isStarting: Bool
    /// The people asked, in the order they were asked.
    let seats: [HouseholdAskedSeat]
    /// Your own companion, for the picture.
    let you: HouseholdJoinFace
    /// Closes the sheet.
    let onDone: () -> Void

    var body: some View {
        HouseholdJoinSheetBody {
            HouseholdJoinOutsideScene(faces: HouseholdJoinWording.withYou(seats.map(\.face), you: you),
                                  label: Text(verbatim: HouseholdJoinWording.inFrontLabel(others: seats.map(\.face.name))))
            HouseholdJoinSheetTitle(text: Text(HouseholdJoinCopy.askedTitle(HouseholdJoinCopy.names(seats.map(\.face.name)))))
            FernletFramedSection(header: nil) {
                ForEach(seats) { HouseholdJoinAskedRow(seat: $0) }
            }
            HouseholdJoinNoteText(text: Text(isStarting ? HouseholdJoinCopy.askedNoteStarting(householdName)
                                                    : HouseholdJoinCopy.askedNoteAdding))
        } footer: {
            HouseholdJoinWideButton(title: Text(HouseholdJoinCopy.done), identifier: "household.asked.done", action: onDone)
        }
        .fernletSheet()
        .accessibilityIdentifier("household.asked")
    }
}

/// One person asked: their companion, their name in bold, and Joined with a tick or Not yet. One element to
/// VoiceOver ("Rae, Joined"); at accessibility sizes the word goes under the name.
struct HouseholdJoinAskedRow: View {
    /// The person and how far they are.
    let seat: HouseholdAskedSeat

    var body: some View {
        AdaptiveStack(spacing: 10, horizontalAlignment: .leading) {
            HouseholdJoinFaceTile(face: seat.face)
            AdaptiveStack(spacing: 4, horizontalAlignment: .leading) {
                HouseholdJoinRowWords(title: Text(verbatim: seat.face.name))
                HStack(spacing: 10) {
                    Text(seat.status == .joined ? HouseholdJoinCopy.joined : HouseholdJoinCopy.notYet)
                        .font(FernletFramedFont.rowValue)
                        .foregroundStyle(WorldPalette.dim)
                        .fernletWrappingText()
                    if seat.status == .joined {
                        WorldSpriteView(sprite: WorldSprites.check, scale: 2).accessibilityHidden(true)
                    }
                }
            }
        }
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("household.asked.person")
    }
}
