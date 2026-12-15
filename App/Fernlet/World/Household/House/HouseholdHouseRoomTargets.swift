// HouseholdHouseRoomTargets.swift
// Fernlet
//
// Decorate's taps on the room (step 4a): each thing in it, on its own spot, is a button (to VoiceOver "Sofa, left, front", with
// Move left, Move right, Move back, Move to the front where it can, and Take it out); while something is picked, each free spot
// that takes it is a button too ("left, back"). Every target is at least 44 points square, centred on its spot.

import FernletHousehold
import FernletUI
import SwiftUI

/// The room's targets in Decorate.
struct HouseholdHouseRoomTargets: View {
    let room: HouseholdHouseRoom
    let layout: HouseholdHouseRoomLayout
    /// Points per pixel of the drawing.
    let cell: CGFloat
    let editing: HouseholdHouseRoomEditing

    var body: some View {
        ZStack(alignment: .topLeading) {
            // R2: bounded by the 32 spots.
            ForEach(editing.freeSpots, id: \.self) { spot in
                target(spot) { editing.tapSpot(spot) }
                    .accessibilityLabel(Text(HouseholdHouseCopy.spot(spot)))
                    .accessibilityIdentifier("household.house.spot.\(spot.col).\(spot.row)")
            }
            // R2: bounded by the room's 24 things.
            ForEach(room.pieces) { piece in
                target(piece.spot) { editing.tapPiece(piece.id) }
                    .accessibilityLabel(Text(HouseholdHouseCopy.piece(piece)))
                    .accessibilityAddTraits(editing.picked == piece.id ? .isSelected : [])
                    .accessibilityActions { actions(piece) }
                    .accessibilityIdentifier("household.house.piece.\(piece.thing.rawValue).\(piece.spot.col).\(piece.spot.row)")
            }
        }
    }

    private func target(_ spot: HouseholdHouseSpot, action: @escaping () -> Void) -> some View {
        let area = layout.rect(spot)
        let size = CGSize(width: max(44, area.width * cell), height: max(44, area.height * cell))
        return Button(action: action) {
            Color.clear.frame(width: size.width, height: size.height).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .position(x: area.midX * cell, y: area.midY * cell)
    }

    @ViewBuilder private func actions(_ piece: HouseholdHousePiece) -> some View {
        let steps = editing.steps(piece)
        // R2: four ways at most.
        ForEach(HouseholdHouseStep.allCases.filter { steps.contains($0) }, id: \.self) { step in
            Button { editing.move(piece.id, step) } label: { Text(Self.word(step)) }
        }
        Button { editing.takeOut(piece.id) } label: { Text(HouseholdHouseCopy.takeOut) }
    }

    /// A move's words. A thing on the wall only has left and right: no spot behind or before the wall takes it.
    static func word(_ step: HouseholdHouseStep) -> LocalizedStringResource {
        switch step {
        case .left: HouseholdHouseCopy.moveLeft
        case .right: HouseholdHouseCopy.moveRight
        case .back: HouseholdHouseCopy.moveBack
        case .front: HouseholdHouseCopy.moveFront
        }
    }
}
