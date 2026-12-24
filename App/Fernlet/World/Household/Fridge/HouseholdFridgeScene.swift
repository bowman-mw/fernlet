// HouseholdFridgeScene.swift
// Fernlet
//
// The picture at the top of the fridge's page (household step 4d; the drawings' `fridge(c)` in `s4_common.js`): the inside of
// a fridge on the drawing's own grid, 100 pixels wide, two tubs a shelf, each with a paper label that says its age in days (none
// on the day it was cooked), red on its last day. Drawn in the order the rows under it list them, newest first.
//
// One picture to VoiceOver ("The fridge"): the rows say each tub. Nothing in it moves.
//
// Artwork in this file: the inside of the fridge.
// The drawing is reserved under ARTWORK-LICENSE.md; the code is under the Mozilla Public License 2.0 (LICENSE).

import FernletLook
import FernletUI
import SwiftUI

/// One tub as the picture draws it.
nonisolated struct HouseholdFridgeSceneTub: Equatable, Sendable {
    /// Its kind.
    let kind: TubArt.Kind
    /// Its lid where it isn't its kind's own.
    var lid: UInt32?
    /// The digit on its label; `nil`: no label.
    var label: Int?
}

/// The fridge, with its tubs on the shelves.
struct HouseholdFridgeScene: View {
    /// The tubs, in order; the picture holds ``HouseholdFridgeBoard/mostInThePicture`` of them.
    let tubs: [HouseholdFridgeSceneTub]

    /// The drawing's width in its own pixels.
    private static let columns: CGFloat = 100
    /// The widest it gets: on an iPad it stays a picture over the rows.
    private static let widest: CGFloat = 460

    /// How tall the drawing is for this many tubs: 36 a shelf, and 8 more.
    static func rows(for count: Int) -> CGFloat { CGFloat(max(1, (count + 1) / 2) * 36 + 8) }

    var body: some View {
        let shown = Array(tubs.prefix(HouseholdFridgeBoard.mostInThePicture))
        let rows = Self.rows(for: shown.count)
        let shape = RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius, style: .continuous)
        Color.clear
            .aspectRatio(Self.columns / rows, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    // The drawing fills the width exactly: every cell of it is in the frame, the teal edge included.
                    let cell = proxy.size.width / Self.columns
                    Canvas { context, _ in Self.draw(shown, rows: rows, in: context, cell: cell) }
                        .frame(width: cell * Self.columns, height: cell * rows)
                        .offset(x: (proxy.size.width - cell * Self.columns) / 2)
                }
            }
            .modifier(HouseholdJoinNightDim())
            .clipShape(shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .background { shape.fill(WorldPalette.ink.opacity(0.25)).offset(y: 3) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(HouseholdFridgeCopy.scene))
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("fridge.scene")
            .frame(maxWidth: Self.widest)
            .frame(maxWidth: .infinity)
    }

    // MARK: - Drawing

    private static func fill(_ context: GraphicsContext, _ cell: CGFloat, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ colour: UInt32) {
        context.fill(Path(CGRect(x: x * cell, y: y * cell, width: width * cell, height: height * cell)), with: .color(WorldPalette.rgb(colour)))
    }

    /// A box with an ink edge.
    private static func box(_ context: GraphicsContext, _ cell: CGFloat, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ colour: UInt32) {
        fill(context, cell, x, y, width, height, WorldSprite.ink)
        fill(context, cell, x + 1, y + 1, width - 2, height - 2, colour)
    }

    /// Puts rows of a sprite on the grid, `size` of the drawing's pixels each.
    private static func put(_ sprite: WorldSprite, _ context: GraphicsContext, _ cell: CGFloat, _ x: CGFloat, _ y: CGFloat, size: CGFloat) {
        // R2: bounded by the sprite's own rows and columns.
        for (row, line) in sprite.rows.enumerated() {
            for (column, key) in line.enumerated() {
                guard let colour = sprite.palette[key] else { continue }
                fill(context, cell, x + CGFloat(column) * size, y + CGFloat(row) * size, size, size, colour)
            }
        }
    }

    private static func draw(_ tubs: [HouseholdFridgeSceneTub], rows: CGFloat, in context: GraphicsContext, cell: CGFloat) {
        fill(context, cell, 0, 0, 100, rows, 0xB9D3D0)
        box(context, cell, 3, 2, 94, rows - 3, 0xEEF4F2)
        fill(context, cell, 6, 5, 88, rows - 9, 0xDDE9E7)
        let shelves = max(1, (tubs.count + 1) / 2)
        let height = ((rows - 10) / CGFloat(shelves)).rounded(.down)
        // R2: three shelves at most.
        for shelf in 1 ... shelves {
            let y = 5 + height * CGFloat(shelf) - 2
            fill(context, cell, 6, y, 88, 1, 0x8FA9A6)
            fill(context, cell, 6, y + 1, 88, 1, 0xC9DAD7)
        }
        // R2: six tubs at most.
        for (index, tub) in tubs.enumerated() {
            let x = 10 + CGFloat(index % 2) * 44, y = 5 + height * CGFloat(index / 2 + 1) - 2 - 30
            put(TubArt.sprite(tub.kind, lid: tub.lid), context, cell, x, y, size: 2)
            guard let label = tub.label else { continue }
            let isLast = label >= HouseholdFridgeBoard.lastDay
            box(context, cell, x + 13, y + 16, 12, 10, isLast ? 0xF2CFC0 : 0xFFFDF8)
            let ink: UInt32 = isLast ? 0xB8543D : WorldSprite.ink
            put(WorldSprite(rows: digits[min(label, 4)], palette: ["k": ink]), context, cell, x + 15, y + 18, size: 1)
            put(WorldSprite(rows: dee, palette: ["k": ink]), context, cell, x + 19, y + 18, size: 1)
        }
    }

    /// The label's digits, 0 to 4, three pixels by five.
    private static let digits: [[String]] = [
        [".k.", "k.k", "k.k", "k.k", ".k."], [".k.", "kk.", ".k.", ".k.", "kkk"], ["kk.", "..k", ".k.", "k..", "kkk"],
        ["kk.", "..k", ".k.", "..k", "kk."], ["k.k", "k.k", "kkk", "..k", "..k"]
    ]
    /// The label's "d", for days.
    private static let dee = ["..k", "..k", ".kk", "k.k", ".kk"]
}

extension HouseholdFridgeBoard {
    /// The picture's tubs at `now`, in the order of the rows.
    func sceneTubs(at now: Date, calendar: Calendar = .current) -> [HouseholdFridgeSceneTub] {
        shown(at: now, calendar: calendar).map { tub in
            HouseholdFridgeSceneTub(kind: TubArt.kind(of: tub.content), lid: lid(of: tub),
                                    label: HouseholdFridgeWording.label(days: HouseholdFridgeWording.age(tub.cookedAt, now: now, calendar: calendar)))
        }
    }
}
