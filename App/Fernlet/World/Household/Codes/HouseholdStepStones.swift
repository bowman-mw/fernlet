// HouseholdStepStones.swift
// Fernlet
//
// The code screens' pixel art (household spec section 15; the drawings' `stones` canvas and the joining screens'
// sprites, `household-joining-2c/sprites2.js`): Sprout crossing four stepping stones over water between the two
// devices, one stone a code, carrying a key on the last. One picture for VoiceOver ("Step 2 of 4"). Without Reduce
// Motion Sprout steps across to the next stone; with it, Sprout stands on the next stone.

import FernletDomainModel
import FernletHousehold
import FernletUI
import SwiftUI

/// The household code screens' sprites, key for key from the approved drawings.
nonisolated enum HouseholdCodeSprites {
    /// The design's ink.
    private static let ink = WorldSprite.ink

    /// A phone, face on (`phone2`).
    static let phone = WorldSprite(
        rows: [".kkkkkk.", "kcccccck", "kcccccck", "kcccccck", "kcccccck", "kcccccck", "kcccccck", "kkkkkkkk", "kkkwwkkk", ".kkkkkk."],
        palette: ["k": ink, "c": 0xCFE7F0, "w": 0xFFFDF8])
    /// A tablet, side on (`pad2`).
    static let pad = WorldSprite(
        rows: ["kkkkkkkkkkkk", "kcccccccccck", "kcccccccccck", "kcccccccccck", "kcccccccccck", "kcccccccccck", "kcccccccccck",
               "kcccccccccck", "kkkkkwwkkkkk"],
        palette: ["k": ink, "c": 0xCFE7F0, "w": 0xFFFDF8])
    /// Two people (`people`).
    static let people = WorldSprite(
        rows: [".kk...kk.", "kkkk.kkkk", ".kk...kk.", "kkkk.kkkk", "kkkkkkkkk", "kkkk.kkkk"],
        palette: ["k": ink])
    /// The household's cloud (`cloud`, the joining screens' own, not the weather's).
    static let cloud = WorldSprite(
        rows: ["....kkkk....", "..kkwwwwkk..", ".kwwwwwwwwk.", "kwwwwwwwwwwk", "kwwwwwwwwwwk", ".kkkkkkkkkk."],
        palette: ["k": ink, "w": 0xDCEBF2])
    /// The house (`house`, the household page's).
    static let house = WorldSprite(
        rows: [".....k.....", "....krk....", "...krrrk...", "..krrrrrk..", ".krrrrrrrk.", "kkkkkkkkkkk", ".kwwwwwwwk.",
               ".kwyywwddk.", ".kwyywwddk.", ".kkkkkkkkk."],
        palette: ["k": ink, "r": 0xB4573E, "w": 0xF2E3C2, "y": 0xF2D58A, "d": 0x7A4B2A])
    /// The household's key Sprout carries (`key`).
    static let key = WorldSprite(
        rows: [".kkk......", "ky.yk.....", "ky.ykkkkkk", "ky.yk.k.k.", ".kkk......"],
        palette: ["k": ink, "y": 0xF2C14E])

    /// The sprite for a device of this kind: a phone unless it is an iPad.
    static func device(_ kind: HouseholdDeviceKind) -> WorldSprite {
        kind == .iPad ? pad : phone
    }
}

/// Sprout on four stepping stones between the device that is in (left bank) and the new device (right bank): the
/// stones crossed so far are light, Sprout stands on the current one, and carries the key on the fourth. Step 5 is
/// Sprout across, on the new device's bank.
struct HouseholdStepStones: View {
    /// The step: 1 to 4, or 5 once all four are done.
    let step: Int
    /// What the device that is in is (the left bank's device).
    let hostKind: HouseholdDeviceKind
    /// What the new device is (the right bank's).
    let newKind: HouseholdDeviceKind
    /// The companion's look.
    var look = WorldCompanionLook(appearance: .standard, state: .thriving, asleep: false)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    /// Points per scene pixel.
    private static let cell: CGFloat = 3
    /// The scene's height in its pixels.
    private static let rows = 30
    /// Points per pixel of Sprout and the key: Sprout as wide as a stone, as drawn.
    private static let spriteScale: CGFloat = 2
    /// The top row of the stones.
    private static let stoneTop = 21

    var body: some View {
        GeometryReader { proxy in
            let columns = max(60, Int(proxy.size.width / Self.cell))
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in Self.paint(&context, columns: columns, step: step, host: hostKind, new: newKind) }
                walker(columns: columns)
            }
            .frame(width: CGFloat(columns) * Self.cell, height: CGFloat(Self.rows) * Self.cell)
            .frame(maxWidth: .infinity)
        }
        .frame(height: CGFloat(Self.rows) * Self.cell)
        .overlay { if colorScheme == .dark { Color(red: 16 / 255, green: 16 / 255, blue: 30 / 255).opacity(0.34) } }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WorldPalette.ink, lineWidth: 2))
        .accessibilityElement()
        .accessibilityLabel(Text(step >= 5 ? HouseholdCodeCopy.allSteps : HouseholdCodeCopy.step(max(1, step))))
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("household.code.stones")
    }

    /// Sprout on its stone, and the key from the fourth on.
    private func walker(columns: Int) -> some View {
        let size = WorldCompanionSprite.size(scale: Self.spriteScale)
        let feet = CGFloat(Self.stoneTop + 2) * Self.cell
        return ZStack(alignment: .topLeading) {
            WorldCompanionSprite(state: .thriving, look: look, pixelScale: Self.spriteScale)
            if step >= 4 {
                WorldSpriteView(sprite: HouseholdCodeSprites.key, scale: Self.spriteScale)
                    .offset(x: size.width * 0.62, y: size.height * 0.42)
            }
        }
        .offset(x: Self.standingX(step: step, columns: columns) * Self.cell - size.width / 2, y: feet - size.height)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: step)
    }

    /// Where Sprout stands, in scene pixels: the left bank before step 1, a stone, or the right bank after 4.
    static func standingX(step: Int, columns: Int) -> CGFloat {
        guard step >= 1 else { return 10 }
        guard step <= 4 else { return CGFloat(columns) - 10 }
        return stoneCentre(step - 1, columns: columns)
    }

    /// The middle of stone `index` (0 to 3): evenly over the water between the banks, as drawn at 120 wide.
    static func stoneCentre(_ index: Int, columns: Int) -> CGFloat {
        let spacing = CGFloat(columns - 36) / 4
        return 18 + spacing * CGFloat(index) + spacing / 3
    }

    /// Water, the two banks, their devices and the stones.
    private static func paint(_ context: inout GraphicsContext, columns: Int, step: Int, host: HouseholdDeviceKind,
                              new: HouseholdDeviceKind) {
        let width = columns
        fill(&context, 0, 0, width, rows, 0x7FB3C8)
        // R2: bounded by 40 ripples.
        for ripple in 0 ..< 40 {
            fill(&context, (ripple * 37) % width, (ripple * 13) % rows, 3, 1, 0x93C3D6)
        }
        fill(&context, 0, 0, 17, rows, 0x8DB56E)
        fill(&context, width - 17, 0, 17, rows, 0x8DB56E)
        fill(&context, 17, 0, 1, rows, 0x5E8A50)
        fill(&context, width - 18, 0, 1, rows, 0x5E8A50)
        device(&context, kind: host, x: 4, wide: false)
        device(&context, kind: new, x: width - 16, wide: true)
        // R2: bounded by the four stones.
        for index in 0 ..< 4 {
            let centre = Int(stoneCentre(index, columns: columns).rounded())
            let crossed = index < step
            fill(&context, centre - 6, stoneTop, 13, 5, crossed ? 0xF2E3C2 : 0xB9B4A8)
            fill(&context, centre - 5, stoneTop + 5, 11, 2, crossed ? 0x8A7A5E : 0x77736A)
        }
    }

    /// A device on its bank, drawn as the drawing's: a dark body, a light screen, a glint. The right bank's is the
    /// larger, as an iPad beside a phone.
    private static func device(_ context: inout GraphicsContext, kind: HouseholdDeviceKind, x: Int, wide: Bool) {
        let isPad = kind == .iPad || (kind == .unknown && wide)
        let (y, width, height) = isPad ? (5, 14, 20) : (7, 9, 16)
        let left = wide ? x + 12 - width : x
        fill(&context, left, y, width, height, 0x2A1A10)
        fill(&context, left + 1, y + 1, width - 2, height - 3, 0xCFE7F0)
        fill(&context, left + 2, y + 2, 2, 2, 0xFFFFFF)
    }

    /// One rectangle of scene pixels.
    private static func fill(_ context: inout GraphicsContext, _ x: Int, _ y: Int, _ width: Int, _ height: Int, _ rgb: UInt32) {
        let rect = CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: CGFloat(width) * cell, height: CGFloat(height) * cell)
        context.fill(Path(rect), with: .color(WorldPalette.rgb(rgb)))
    }
}
