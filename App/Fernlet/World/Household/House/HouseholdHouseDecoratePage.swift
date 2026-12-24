// HouseholdHouseDecoratePage.swift
// Fernlet
//
// Decorate (step 4a; the drawings' `d1` to `d3` and `d5`): the room without people, then the chips, the note and the things to put
// in; tap a thing, then a free spot in the room. Tap a thing in the room to pick it: its name, "Tap a spot in the room to move it."
// and Take it out. The room shows its free spots while something is picked. With 24 things in it the room is full. Undo goes back
// one change of this visit; Done, or leaving any other way, writes the difference between the room as it opened and as it is.

import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// Decorate.
///
/// **Equatable, and whoever pushes it applies `.equatable()`:** its closure is the house page's and does not count.
struct HouseholdHouseDecoratePage: View, Equatable {
    /// The household's name: Back reads it.
    let household: String
    /// The room as Decorate opens.
    let room: HouseholdHouseRoom
    let isEvening: Bool
    /// Whether the room may be changed here; off, nothing is written.
    let mayWrite: Bool
    /// The visit a DEBUG test scene starts with.
    var start: HouseholdHouseDecorating?
    /// Writes the difference.
    let apply: (_ from: HouseholdHouseRoom, _ to: HouseholdHouseRoom) -> Void

    /// Equal on what it draws.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.household == rhs.household && lhs.room == rhs.room && lhs.isEvening == rhs.isEvening && lhs.mayWrite == rhs.mayWrite
            && lhs.start == rhs.start
    }

    @State private var visit: HouseholdHouseDecorating?
    @State private var isFinished = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let visit = visit ?? start ?? HouseholdHouseDecorating(room: room)
        HouseholdPageColumn {
            HouseholdHouseRoomScene(room: visit.room, isEvening: isEvening, editing: editing(visit))
            if visit.room.isFull {
                HouseholdNoticeCard(sprite: HouseholdTableSprites.lamp, title: Text(HouseholdHouseCopy.fullTitle), detail: Text(HouseholdHouseCopy.fullLine))
                    .accessibilityIdentifier("household.house.full")
            }
            if let piece = visit.pickedPiece {
                picked(piece)
            } else {
                chips(visit)
                HouseholdNote(text: Text(HouseholdHouseCopy.decorateNote)).accessibilityIdentifier("household.house.decorate.note")
                things(visit)
            }
            EqualColumnsOrStackLayout(spacing: 10) {
                HouseholdPageButton(title: Text(HouseholdHouseCopy.undo)) { change { $0.undo() } }
                    .disabled(!visit.canUndo)
                    .accessibilityIdentifier("household.house.undo")
                HouseholdPageButton(title: Text(HouseholdHouseCopy.done), kind: .primary, action: finish)
                    .accessibilityIdentifier("household.house.done")
            }
        }
        .fernletPushedPage(HouseholdHouseCopy.decorate)
        .onAppear { if self.visit == nil { self.visit = start ?? HouseholdHouseDecorating(room: room) } }
        .onDisappear(perform: write)
        .accessibilityIdentifier("household.house.decorate")
    }

    /// Changes the visit.
    private func change(_ body: (inout HouseholdHouseDecorating) -> Void) {
        var next = visit ?? start ?? HouseholdHouseDecorating(room: room)
        body(&next)
        visit = next
    }

    private func editing(_ visit: HouseholdHouseDecorating) -> HouseholdHouseRoomEditing {
        var editing = HouseholdHouseRoomEditing()
        editing.picked = { if case .piece(let id) = visit.picked { id } else { nil } }()
        editing.outlined = visit.outlined
        editing.freeSpots = visit.freeSpots
        editing.steps = { visit.steps(for: $0) }
        editing.tapPiece = { id in change { $0.tapPiece(id) } }
        editing.tapSpot = { spot in
            change { if $0.tapSpot(spot, newID: { HouseholdItemID.random() }) { FernletFeedback.system.play(.tick) } }
        }
        editing.move = { id, step in change { _ = $0.move(id, step) } }
        editing.takeOut = { id in change { $0.takeOut(id) } }
        return editing
    }

    // MARK: - Picked in the room

    private func picked(_ piece: HouseholdHousePiece) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                WorldSpriteView(sprite: HouseholdHouseSprites.sprite(piece.thing), scale: 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(HouseholdHouseCopy.name(piece.thing)).font(FernletFramedFont.bodyBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                    Text(HouseholdHouseCopy.moveHint).font(FernletFramedFont.note).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("household.house.picked")
            HouseholdPageButton(title: Text(HouseholdHouseCopy.takeOut)) { change { $0.takeOut() } }
                .accessibilityIdentifier("household.house.takeOut")
        }
    }

    // MARK: - The list

    private func chips(_ visit: HouseholdHouseDecorating) -> some View {
        let all: [(HouseholdHouseCategory?, LocalizedStringResource)] = [
            (nil, HouseholdHouseCopy.all), (.seats, HouseholdHouseCopy.seats), (.lights, HouseholdHouseCopy.lights),
            (.walls, HouseholdHouseCopy.walls), (.plants, HouseholdHouseCopy.plants)
        ]
        return PassportFlowLayout(spacing: 8, lineSpacing: 8) {
            // R2: five chips.
            ForEach(all.indices, id: \.self) { index in
                let (chip, words) = all[index]
                Button { change { $0.chip = chip } } label: { Text(words) }
                    .buttonStyle(ChipButtonStyle(selected: visit.chip == chip))
                    .accessibilityAddTraits(visit.chip == chip ? .isSelected : [])
                    .accessibilityIdentifier("household.house.chip.\(index)")
            }
        }
    }

    private func things(_ visit: HouseholdHouseDecorating) -> some View {
        let perRow = dynamicTypeSize.isAccessibilitySize ? 2 : 4, listed = visit.listed
        return VStack(spacing: 8) {
            // R2: eleven things at most, so six rows.
            ForEach(Array(stride(from: 0, to: listed.count, by: perRow)), id: \.self) { start in
                HStack(alignment: .top, spacing: 8) {
                    ForEach(start ..< start + perRow, id: \.self) { index in
                        if index < listed.count {
                            thing(listed[index], isPicked: visit.picked == .new(listed[index]), isFull: visit.room.isFull)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1).accessibilityHidden(true)
                        }
                    }
                }
            }
        }
    }

    private func thing(_ thing: HouseholdHouseThing, isPicked: Bool, isFull: Bool) -> some View {
        Button { change { $0.tapList(thing) } } label: {
            VStack(spacing: 6) {
                WorldSpriteView(sprite: HouseholdHouseSprites.sprite(thing), scale: 2).frame(height: 30)
                Text(HouseholdHouseCopy.name(thing))
                    .font(FernletFramedFont.note)
                    .foregroundStyle(WorldPalette.bark)
                    .multilineTextAlignment(.center)
                    .fernletWrappingText()
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 44)
            .fernletFrameRulePiece(.tile, fill: WorldPalette.paper, cornerRadius: 12)
            .overlay {
                if isPicked { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(WorldPalette.mossInk, lineWidth: 3) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFull)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("household.house.thing.\(thing.rawValue)")
    }

    // MARK: - Leaving

    private func finish() {
        write()
        dismiss()
    }

    /// Writes the difference once, on Done or on leaving.
    private func write() {
        guard !isFinished else { return }
        isFinished = true
        let visit = visit ?? start ?? HouseholdHouseDecorating(room: room)
        if mayWrite, visit.hasChanges { apply(visit.opened, visit.room) }
    }
}
