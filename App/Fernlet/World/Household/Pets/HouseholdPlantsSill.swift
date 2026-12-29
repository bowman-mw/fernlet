// HouseholdPlantsSill.swift
// Fernlet
//
// The windowsill (step 4b; the drawings' `sill` scene in `sprites_built.js`): one wide window over a wooden sill, the room's plants
// standing on it, two of the people who live here and the watering can on the floor under it. In the drawing's own pixels, 100
// wide. As a picture it is one VoiceOver stop. Nothing moves in it.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// The windowsill's geometry.
nonisolated struct HouseholdPlantsSillLayout: Equatable, Sendable {
    /// The drawing's width in its own pixels.
    static let width: CGFloat = 100
    /// How many plants stand on the sill: the rest are in the rows.
    static let maxDrawn = 6

    /// The drawing's height: taller at accessibility sizes, as the drawings are.
    let height: CGFloat

    /// The sill at the person's text size.
    init(accessibilitySize: Bool) { height = accessibilitySize ? 66 : 62 }

    /// The row where the floor starts.
    var floor: CGFloat { height - 22 }

    /// The left edge of each of `count` plants on the sill: the drawing's four at 8, 32, 56 and 81; fewer or more share it evenly.
    static func plantLefts(count: Int) -> [CGFloat] {
        let shown = min(max(count, 0), maxDrawn)
        if shown == 4 { return [8, 32, 56, 81] }
        let step = 92 / CGFloat(max(shown, 1))
        // R2: at most six.
        return (0 ..< shown).map { (4 + step * (CGFloat($0) + 0.5) - 10).rounded() }
    }
}

/// The windowsill with the plants.
struct HouseholdPlantsSill: View {
    let plants: [HouseholdPlantEntry]
    /// The two drawn under it: the first two of the household.
    let people: [HouseholdHousePerson]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let layout = HouseholdPlantsSillLayout(accessibilitySize: dynamicTypeSize.isAccessibilitySize)
        let shape = RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius, style: .continuous)
        Color.clear
            .aspectRatio(HouseholdPlantsSillLayout.width / layout.height, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let cell = (proxy.size.width * displayScale / HouseholdPlantsSillLayout.width).rounded(.up) / displayScale
                    drawn(layout, cell: cell)
                        .frame(width: cell * HouseholdPlantsSillLayout.width, height: cell * layout.height, alignment: .topLeading)
                        .offset(x: (proxy.size.width - cell * HouseholdPlantsSillLayout.width) / 2)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .background { shape.fill(WorldPalette.ink.opacity(0.25)).offset(y: 3) }
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(HouseholdPlantsCopy.picture))
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("household.plants.sill")
    }

    private func drawn(_ layout: HouseholdPlantsSillLayout, cell: CGFloat) -> some View {
        let lefts = HouseholdPlantsSillLayout.plantLefts(count: plants.count), sillTop = layout.floor - 6
        return ZStack(alignment: .topLeading) {
            HouseholdPlantsSillBackdrop(layout: layout)
            // R2: at most six plants.
            ForEach(Array(zip(lefts.indices, lefts)), id: \.0) { index, left in
                let sprite = HouseholdHouseSprites.sprite(plants[index].thing)
                let size = CGSize(width: CGFloat(sprite.width) * 2, height: CGFloat(sprite.height) * 2)
                WorldSpriteView(sprite: sprite, scale: cell * 2)
                    .position(x: (left + size.width / 2) * cell, y: (sillTop - size.height / 2) * cell)
            }
            // R2: two people.
            ForEach(Array(people.prefix(2).enumerated()), id: \.offset) { index, person in
                HouseholdFace(look: person.look, isMe: person.isMe, scale: cell)
                    .alignmentGuide(VerticalAlignment.center) { $0[.bottom] }
                    .frame(width: 0, height: 0, alignment: Alignment(horizontal: .center, vertical: .bottom))
                    .position(x: (index == 0 ? 19 : 37) * cell, y: (layout.height - 3) * cell)
            }
            WorldSpriteView(sprite: HouseholdPlantsSillLayoutArt.can, scale: cell * 2)
                .position(x: (66 + 10) * cell, y: (layout.height - 17 + 7) * cell)
        }
    }
}

/// The watering can (`can2`).
nonisolated enum HouseholdPlantsSillLayoutArt {
    /// A blue watering can, 10 by 7.
    static let can = WorldSprite(rows: [".........k", "......kk.k", "kkkkkkBkkk", "kBBBBBBk..", "kBhBBBBk..", "kBBBBBBk..", ".kkkkkk..."],
                                 palette: ["k": WorldSprite.ink, "B": 0x5FB8C9, "h": 0xD8F2FF])
}

/// The wall, the window, the sill and the floor.
private struct HouseholdPlantsSillBackdrop: View {
    let layout: HouseholdPlantsSillLayout

    var body: some View {
        Canvas { context, size in
            let cell = size.width / HouseholdPlantsSillLayout.width
            func fill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ colour: UInt32) {
                context.fill(Path(CGRect(x: x * cell, y: y * cell, width: width * cell, height: height * cell)), with: .color(WorldPalette.rgb(colour)))
            }
            let floor = layout.floor, height = layout.height, width = HouseholdPlantsSillLayout.width
            fill(0, 0, width, height, 0xE9D8B4)
            // R2: ten stripes of wallpaper.
            for stripe in 0 ..< 10 { fill(CGFloat(stripe) * 10, 0, 5, floor, 0xE3D0A8) }
            fill(0, floor, width, height - floor, 0xB9824C)
            // R2: at most four rows of boards, five joints in each.
            for row in 0 ..< 4 where floor + CGFloat(row) * 6 < height {
                let y = floor + CGFloat(row) * 6, first = y.truncatingRemainder(dividingBy: 4) * 7
                fill(0, y, width, 1, 0xA06C3A)
                for board in 0 ..< 5 where first + CGFloat(board) * 24 < width { fill(first + CGFloat(board) * 24, y, 1, 6, 0xA06C3A) }
            }
            fill(0, floor - 2, width, 2, 0x8A5E36)
            // The window (`win(10, 5, 80, floor - 11)`).
            let top: CGFloat = 5, paneHeight = floor - 11
            fill(10, top, 80, paneHeight, WorldSprite.ink)
            fill(11, top + 1, 78, paneHeight - 2, 0xBFE0EE)
            fill(12, top + paneHeight - 6, 76, 4, 0x8DB050)
            fill(50, top + 1, 1, paneHeight - 2, WorldSprite.ink)
            fill(11, top + (paneHeight / 2).rounded(.down), 78, 1, WorldSprite.ink)
            fill(9, top + paneHeight, 82, 2, 0x8A5E36)
            // The sill.
            fill(2, floor - 6, 96, 6, 0xC98D55)
            fill(2, floor, 96, 1, 0x5A3A22)
        }
        .allowsHitTesting(false)
    }
}
