// HouseholdTableSprites.swift
// Fernlet
//
// The picture at the top of the shared table's page and of the sheet for amounts (step 3b; the drawings' `scene("table", …)`):
// a room with a window, a picture and a lamp, everyone who lives here behind one table, and the dishes on it. Drawn on the
// drawing's own grid of 100 × 62 pixels (70 at accessibility sizes), with the companions in their own looks.
//
// It always has everybody in it, so it never says who is home; only somebody who is blocked is left out. Nothing in it moves.
// The table has room for two dishes: a pot, or a loaf for what is baked. The cards under it say the rest.

import FernletDomainModel
import FernletHousehold
import FernletUI
import SwiftUI

/// The table's own pixel art, key for key from the drawings' `SPR` table.
nonisolated enum HouseholdTableSprites {
    private static let ink = WorldSprite.ink
    /// A loaf of bread.
    static let bread = WorldSprite(rows: ["...kkkkk...", ".kkbbkbbkk.", "kbbbkbbkbbk", "kbbkbbkbbbk", "kcccccccccK", "kkkkkkkkkkk"],
                                   palette: ["k": ink, "K": ink, "b": 0xD9964A, "c": 0xF0D6A4])
    /// The lamp over the table.
    static let lamp = WorldSprite(rows: ["..kkkk..", ".kyyyyk.", "kyyyyyyk", "kkkkkkkk", "...kk...", "...kk...", "...kk...", "..kkkk.."],
                                  palette: ["k": ink, "y": 0xF2D58A])
    /// The picture on the wall.
    static let picture = WorldSprite(rows: ["kkkkkkkkk", "kYYYYYYYk", "kYccccgYk", "kYccgggYk", "kYgggggYk", "kYYYYYYYk", "kkkkkkkkk"],
                                     palette: ["k": ink, "Y": 0xE8B83A, "c": 0xBFD9E8, "g": 0x72A364])

    /// What stands on the table for a dish.
    @MainActor static func dish(_ icon: DishArt.Icon) -> WorldSprite { icon == .bakery ? bread : HouseholdJoinSprites.pot }
}

/// The room, everyone at the table, and what is on it. One picture to VoiceOver.
struct HouseholdTableScene: View {
    /// Everyone to draw, the person holding the device among them, in the order they sit.
    let people: [HouseholdTablePerson]
    /// What is on the table, in its order.
    let dishes: [DishArt.Icon]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.displayScale) private var displayScale

    /// The drawing's width in its own pixels.
    private static let columns: CGFloat = 100
    /// The widest it gets: on an iPad it stays a picture over the cards.
    private static let widest: CGFloat = 460

    var body: some View {
        let rows: CGFloat = dynamicTypeSize.isAccessibilitySize ? 70 : 62
        let places = HouseholdTablePlaces(people: people.count)
        let shape = RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius, style: .continuous)
        Color.clear
            .aspectRatio(Self.columns / rows, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    // A pixel of the picture is a whole number of the screen's, so no seam shows between two; the little that is
                    // too wide is cut at the sides.
                    let cell = (proxy.size.width * displayScale / Self.columns).rounded(.up) / displayScale
                    let top = HouseholdTableRoom.tableTop(rows: rows)
                    ZStack(alignment: .topLeading) {
                        HouseholdTableRoom(rows: rows, part: .wallAndFloor)
                        ForEach(Array(seated.enumerated()), id: \.offset) { index, person in
                            companion(person, cell: cell * places.size).position(x: places.centres[index] * cell, y: (top + 0.5) * cell)
                        }
                        HouseholdTableRoom(rows: rows, part: .table)
                        ForEach(Array(dishes.prefix(places.dishes.count).enumerated()), id: \.offset) { index, icon in
                            let sprite = HouseholdTableSprites.dish(icon)
                            WorldSpriteView(sprite: sprite, scale: cell)
                                .position(x: places.dishes[index] * cell, y: (top + (icon == .bakery ? -2 : -2.5)) * cell)
                        }
                    }
                    .frame(width: cell * Self.columns, height: cell * rows)
                    .offset(x: (proxy.size.width - cell * Self.columns) / 2)
                }
            }
            .modifier(HouseholdJoinNightDim())
            .clipShape(shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .background { shape.fill(WorldPalette.ink.opacity(0.25)).offset(y: 3) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(HouseholdTableCopy.scene))
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("table.scene")
            .frame(maxWidth: Self.widest)
            .frame(maxWidth: .infinity)
    }

    /// Everyone in their place.
    private var seated: [HouseholdTablePerson] { Array(people.prefix(HouseholdTablePlaces.most)) }

    /// One companion with its feet on the line it is placed at, standing still.
    private func companion(_ person: HouseholdTablePerson, cell: CGFloat) -> some View {
        WorldCompanionSprite(state: .thriving, look: WorldCompanionLook(appearance: person.look ?? .standard, state: .thriving, asleep: false),
                             isActive: false, pixelScale: cell)
            .alignmentGuide(VerticalAlignment.center) { $0[.bottom] }
            .frame(width: 0, height: 0, alignment: Alignment(horizontal: .center, vertical: .bottom))
    }
}

/// Where the companions and the dishes stand, in the drawing's pixels.
nonisolated struct HouseholdTablePlaces: Equatable, Sendable {
    /// The most companions the picture has room for: as many as a household holds.
    static let most = 8
    /// The middle of each companion, from the left.
    let centres: [CGFloat]
    /// How large a companion is, against the drawing's.
    let size: CGFloat
    /// The middle of each dish, between the first companions.
    let dishes: [CGFloat]

    /// The places for `people`: up to three sit where the drawing has them, more share the table's length.
    init(people: Int) {
        let count = min(max(people, 1), Self.most)
        guard count > 3 else {
            centres = count == 1 ? [50] : Array([19, 50, 81].prefix(count))
            size = 1
            dishes = [34, 65.5]
            return
        }
        let step = 90 / CGFloat(count)
        centres = (0 ..< count).map { 5 + step * (CGFloat($0) + 0.5) }
        size = min(1, step / 18)
        dishes = [5 + step, 5 + step * CGFloat(count - 1)]
    }
}

/// The room behind everyone, and the table in front of them.
private struct HouseholdTableRoom: View {
    /// What is drawn: the two lie on either side of the companions.
    enum Part { case wallAndFloor, table }

    let rows: CGFloat
    let part: Part

    /// The row the companions' feet are on: the table's upper edge lies two above it.
    static func tableTop(rows: CGFloat) -> CGFloat { (rows * 0.46).rounded() + 6 }

    var body: some View {
        Canvas { context, size in
            let cell = size.width / 100
            switch part {
            case .wallAndFloor: Self.room(in: context, cell: cell, rows: rows)
            case .table: Self.table(in: context, cell: cell, rows: rows)
            }
        }
    }

    private static func fill(_ context: GraphicsContext, _ cell: CGFloat, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ colour: UInt32) {
        context.fill(Path(CGRect(x: x * cell, y: y * cell, width: width * cell, height: height * cell)), with: .color(WorldPalette.rgb(colour)))
    }

    /// A box with an ink edge.
    private static func box(_ context: GraphicsContext, _ cell: CGFloat, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ colour: UInt32) {
        fill(context, cell, x, y, width, height, WorldSprite.ink)
        fill(context, cell, x + 1, y + 1, width - 2, height - 2, colour)
    }

    /// Puts a sprite on the grid, two of its pixels' size each.
    private static func put(_ sprite: WorldSprite, _ context: GraphicsContext, _ cell: CGFloat, _ x: CGFloat, _ y: CGFloat) {
        // R2: bounded by the sprite's own rows and columns.
        for (row, line) in sprite.rows.enumerated() {
            for (column, key) in line.enumerated() {
                guard let colour = sprite.palette[key] else { continue }
                fill(context, cell, x + CGFloat(column) * 2, y + CGFloat(row) * 2, 2, 2, colour)
            }
        }
    }

    private static func room(in context: GraphicsContext, cell: CGFloat, rows: CGFloat) {
        let floor = (rows * 0.46).rounded()
        fill(context, cell, 0, 0, 100, rows, 0xE9D8B4)
        // R2: ten stripes of wallpaper.
        for stripe in 0 ..< 10 { fill(context, cell, CGFloat(stripe) * 10, 0, 5, floor, 0xE3D0A8) }
        fill(context, cell, 0, floor, 100, rows - floor, 0xB9824C)
        // R2: at most eight rows of boards, four joints in each.
        for row in 0 ..< 8 where floor + CGFloat(row) * 6 < rows {
            let y = floor + CGFloat(row) * 6
            fill(context, cell, 0, y, 100, 1, 0xA06C3A)
            let first = y.truncatingRemainder(dividingBy: 4) * 7
            for joint in 0 ..< 5 where first + CGFloat(joint) * 24 < 100 { fill(context, cell, first + CGFloat(joint) * 24, y, 1, 6, 0xA06C3A) }
        }
        fill(context, cell, 0, floor - 2, 100, 2, 0x8A5E36)
        box(context, cell, 6, 4, 22, 18, 0xBFE0EE)
        fill(context, cell, 8, 16, 18, 4, 0x8DB050)
        fill(context, cell, 17, 5, 1, 16, WorldSprite.ink)
        fill(context, cell, 7, 13, 20, 1, WorldSprite.ink)
        fill(context, cell, 5, 22, 24, 2, 0x8A5E36)
        put(HouseholdTableSprites.picture, context, cell, 41, 3)
        put(HouseholdTableSprites.lamp, context, cell, 76, 4)
        fill(context, cell, 83, 0, 2, 4, WorldSprite.ink)
    }

    private static func table(in context: GraphicsContext, cell: CGFloat, rows: CGFloat) {
        let top = tableTop(rows: rows)
        box(context, cell, 3, top - 2, 94, 9, 0xC98D55)
        fill(context, cell, 4, top - 1, 92, 2, 0xDDA870)
        fill(context, cell, 10, top + 7, 4, rows - top - 10, 0x8A5E36)
        fill(context, cell, 86, top + 7, 4, rows - top - 10, 0x8A5E36)
    }
}
