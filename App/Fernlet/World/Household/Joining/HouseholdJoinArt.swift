// HouseholdJoinArt.swift
// Fernlet
//
// The joining screens' pixel art (household spec section 15; the drawings' `scene("map", …)` and `scene("house",
// …)`): the house on its patch of grass with the companions in front, the room inside it with the companions
// standing in it, and each person's companion in a row's square. Drawn with the app's own pieces: Sprout's house
// from the map (``WorldPlaceSprites/house``), the companion sprite in each person's own look
// (``WorldCompanionSprite``; Sprout's own when the look is not known) and the drawings' few icons the app had no
// sprite for. One picture is one element to VoiceOver, named by the caller ("Rae, you and Sam in front of the
// house").

import FernletDomainModel
import FernletUI
import SwiftUI

/// The joining screens' icons the app had no sprite for, key for key from the drawings' `SPR` table
/// (`household-joining-2c/sprites2.js` and the game-feel kit).
nonisolated enum HouseholdJoinSprites {
    private static let ink = WorldSprite.ink
    /// The pot: We share most meals, Only when you're together.
    static let pot = WorldSprite(rows: ["....kk....", "..kkkkkk..", ".kRRRRRRk.", "kkkkkkkkkk", "kRRrRRRRRk", "kRRrRRRRRk",
                                        "kRRRRRRRRk", ".kRRRRRRk.", "..kkkkkk.."], palette: ["k": ink, "R": 0xB4573E, "r": 0xE09A80])
    /// The door: You can leave any time.
    static let door = WorldSprite(rows: ["kkkkkkk", "kBBBBBk", "kBBBBBk", "kBBBByk", "kBBBBBk", "kBBBBBk", "kkkkkkk"],
                                  palette: ["k": ink, "B": 0xA86A34, "y": 0xF2C14E])
    /// A phone, as a device: another device leaves.
    static let phone = WorldSprite(rows: [".kkkkkk.", "kcccccck", "kcccccck", "kcccccck", "kcccccck", "kcccccck", "kcccccck",
                                          "kkkkkkkk", "kkkwwkkk", ".kkkkkk."], palette: ["k": ink, "c": 0xCFE7F0, "w": 0xFFFDF8])
    /// An iPad: "Does Sam still have one that's in?".
    static let pad = WorldSprite(rows: ["kkkkkkkkkkkk", "kcccccccccck", "kcccccccccck", "kcccccccccck", "kcccccccccck",
                                        "kcccccccccck", "kcccccccccck", "kcccccccccck", "kkkkkwwkkkkk"],
                                 palette: ["k": ink, "c": 0xCFE7F0, "w": 0xFFFDF8])
    /// A pine on the grass around the house.
    static let pine = WorldSprite(rows: ["...k...", "..kgk..", ".kgggk.", "..kgk..", ".kgggk.", "kgggggk", "kkkdkkk", "...d..."],
                                  palette: ["k": 0x2F4A2A, "g": 0x4E7A48, "d": 0x6B4A2E])
    /// A flower on the grass.
    static let flower = WorldSprite(rows: [".p.", "pyp", ".p."], palette: ["p": 0xE49AAE, "y": 0xF2D58A])
    /// A window in the room.
    static let window = WorldSprite(rows: ["kkkkkkkkk", "kbbbkbbbk", "kbbbkbbbk", "kkkkkkkkk", "kgggkgggk", "kgggkgggk",
                                           "kkkkkkkkk"], palette: ["k": 0x5A3A22, "b": 0xBFD9E8, "g": 0x9CC47E])
    /// A potted plant in the room.
    static let plant = WorldSprite(rows: [".g.g.", "ggggg", ".ggg.", "..k..", ".rrr.", ".rrr."],
                                   palette: ["g": 0x5E844D, "k": 0x4A2E1C, "r": 0xB4573E])
}

/// One person's companion, standing still in their look (Sprout's own when it is not known). Decoration: the
/// row or picture it is in says who it is.
struct HouseholdJoinCompanion: View {
    /// Whose companion.
    let face: HouseholdJoinFace
    /// Points per sprite pixel.
    let scale: CGFloat

    var body: some View {
        WorldCompanionSprite(state: .thriving,
                             look: WorldCompanionLook(appearance: face.look ?? .standard, state: .thriving, asleep: false),
                             isActive: false, pixelScale: scale)
            .accessibilityHidden(true)
    }
}

/// The house on its patch of grass with the companions standing in front (`scene("map", …)`): the picture on
/// While they decide. One image to VoiceOver, named `label`.
struct HouseholdJoinOutsideScene: View {
    /// Who stands in front, left to right.
    let faces: [HouseholdJoinFace]
    /// What VoiceOver says ("Rae, you and Sam in front of the house").
    let label: Text

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack {
            HouseholdJoinGrass()
            VStack(spacing: 6) {
                WorldSpriteView(sprite: WorldPlaceSprites.house, scale: 6)
                    .shadow(color: WorldPalette.ink.opacity(0.3), radius: 0, x: 0, y: 3)
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(Array(faces.prefix(8).enumerated()), id: \.offset) { _, face in
                        HouseholdJoinCompanion(face: face, scale: faces.count > 4 ? 1.5 : 2)
                    }
                }
            }
            .padding(.vertical, 12)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 176)
        .modifier(HouseholdJoinNightDim())
        .clipShape(shape)
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .background { shape.fill(WorldPalette.ink.opacity(0.25)).offset(y: 3) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isImage)
    }
}

/// The grass round the house: a light field with darker tufts, pines at the edges and two flowers by the door.
/// Pixel blocks, so it stays crisp at every size.
struct HouseholdJoinGrass: View {
    var body: some View {
        ZStack {
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(WorldPalette.rgb(0x9CC47E)))
                // R2: a fixed 36 tufts.
                for index in 0..<36 {
                    let x = CGFloat((index * 53) % 97) / 97 * size.width
                    let y = CGFloat((index * 29) % 61) / 61 * size.height
                    context.fill(Path(CGRect(x: x.rounded(), y: y.rounded(), width: 6, height: 2)),
                                 with: .color(WorldPalette.rgb(0x86B26A)))
                }
            }
            HStack {
                VStack { pine; Spacer(); pine }
                Spacer()
                VStack { Spacer(); pine; pine }
            }
            .padding(10)
            HStack(spacing: 96) {
                WorldSpriteView(sprite: HouseholdJoinSprites.flower, scale: 3)
                WorldSpriteView(sprite: HouseholdJoinSprites.flower, scale: 3)
            }
            .offset(y: -6)
        }
        .accessibilityHidden(true)
    }

    private var pine: some View {
        WorldSpriteView(sprite: HouseholdJoinSprites.pine, scale: 3)
    }
}

/// The room inside the house with the companions standing in it (`scene("house", …)`): the picture on the ask
/// and after the yes. With `walksIn`, the last companion walks in from the right as the picture appears (with
/// Reduce Motion it is simply there). One image to VoiceOver, named `label`.
struct HouseholdJoinInsideScene: View {
    /// Who is in the room, left to right.
    let faces: [HouseholdJoinFace]
    /// What VoiceOver says ("You and Mike in the house").
    let label: Text
    /// Whether the last companion walks in.
    var walksIn = false
    @State private var arrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack(alignment: .bottom) {
            HouseholdJoinRoom()
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(Array(faces.prefix(8).enumerated()), id: \.offset) { index, face in
                    HouseholdJoinCompanion(face: face, scale: faces.count > 4 ? 1.5 : 2.5)
                        .offset(x: walksIn && index == min(faces.count, 8) - 1 && !arrived ? 220 : 0)
                }
            }
            .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 176)
        .modifier(HouseholdJoinNightDim())
        .clipShape(shape)
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .background { shape.fill(WorldPalette.ink.opacity(0.25)).offset(y: 3) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isImage)
        .onAppear {
            guard walksIn, !arrived else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.9)) { arrived = true }
        }
    }
}

/// A picture's dusk in dark mode (`.ph.dark .scene::after`): a night blue over it, so it doesn't glare beside the
/// dark paper.
struct HouseholdJoinNightDim: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.overlay {
            if colorScheme == .dark { WorldPalette.rgb(0x10101E).opacity(0.34).allowsHitTesting(false) }
        }
    }
}

/// The room: a striped wall with two windows and a plant, over a plank floor.
struct HouseholdJoinRoom: View {
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Canvas { context, size in
                    context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(WorldPalette.rgb(0xF2E3C2)))
                    // R2: one stripe every 16 points across a picture at most a screen wide.
                    for column in 0..<64 where CGFloat(column) * 16 < size.width {
                        context.fill(Path(CGRect(x: CGFloat(column) * 16, y: 0, width: 6, height: size.height)),
                                     with: .color(WorldPalette.rgb(0xEAD7AE)))
                    }
                }
                HStack(alignment: .bottom) {
                    WorldSpriteView(sprite: HouseholdJoinSprites.window, scale: 5)
                    Spacer()
                    WorldSpriteView(sprite: HouseholdJoinSprites.plant, scale: 4)
                    Spacer()
                    WorldSpriteView(sprite: HouseholdJoinSprites.window, scale: 5)
                }
                .padding(.horizontal, 22)
                .padding(.top, 12)
            }
            .frame(height: 92)
            WorldPalette.rgb(0x5A3A22).frame(height: 3)
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(WorldPalette.rgb(0xB57A45)))
                // R2: one plank line every 14 points down a floor under 200 points tall.
                for row in 1..<16 where CGFloat(row) * 14 < size.height {
                    context.fill(Path(CGRect(x: 0, y: CGFloat(row) * 14, width: size.width, height: 2)),
                                 with: .color(WorldPalette.rgb(0x9A6436)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A person's companion in a row's raised square (`.tile.face`): 44 pt, 62 at accessibility sizes.
struct HouseholdJoinFaceTile: View {
    /// Whose companion.
    let face: HouseholdJoinFace
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let large = dynamicTypeSize.isAccessibilitySize
        let shape = RoundedRectangle(cornerRadius: 8)
        HouseholdJoinCompanion(face: face, scale: large ? 2.2 : 1.6)
            .frame(width: large ? 62 : 44, height: large ? 62 : 44)
            .background(WorldPalette.paperLight, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .accessibilityHidden(true)
    }
}

/// An icon in a row's sage square (`.tile`): 36 pt, 52 at accessibility sizes.
struct HouseholdJoinIconTile: View {
    /// The icon.
    let sprite: WorldSprite
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let large = dynamicTypeSize.isAccessibilitySize
        let shape = RoundedRectangle(cornerRadius: 8)
        WorldSpriteView(sprite: sprite, scale: large ? 3 : 2)
            .frame(width: large ? 52 : 36, height: large ? 52 : 36)
            .background(WorldPalette.sage, in: shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .accessibilityHidden(true)
    }
}
