// HouseholdHouseRoomScene.swift
// Fernlet
//
// The household's house, front on (step 4a; `room()` in the drawings' `s4_common.js`): the striped wall with two windows, the
// floor's boards, the things on their spots, and everyone who lives here on theirs, breathing as Sprout does on the map (still with
// Reduce Motion). In the evening (dusk and night) the room is dim, the windows show stars and each lamp glows.
//
// It always has everybody in it, so it never says who is home; only somebody who is blocked is left out. As a picture it is one
// VoiceOver stop. In Decorate it has no people; each thing in it is a stop with its own actions, and while something is picked the
// grid of free spots shows, each spot a 44-point target.
//
// Artwork in this file: the household's room.
// The drawing is reserved under ARTWORK-LICENSE.md; the code is under the Mozilla Public License 2.0 (LICENSE).

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// What Decorate does with the room's taps, and what it shows of the visit.
struct HouseholdHouseRoomEditing {
    /// The thing picked in the room, outlined.
    var picked: HouseholdItemID?
    /// The thing last put in or moved, outlined.
    var outlined: HouseholdItemID?
    /// The free spots for the picked thing: the grid, and the targets.
    var freeSpots: [HouseholdHouseSpot] = []
    /// Which ways each thing can be moved by VoiceOver.
    var steps: (HouseholdHousePiece) -> [HouseholdHouseStep] = { _ in [] }
    /// A thing in the room was tapped.
    var tapPiece: (HouseholdItemID) -> Void = { _ in }
    /// A free spot was tapped.
    var tapSpot: (HouseholdHouseSpot) -> Void = { _ in }
    /// A VoiceOver move.
    var move: (HouseholdItemID, HouseholdHouseStep) -> Void = { _, _ in }
    /// A VoiceOver "Take it out".
    var takeOut: (HouseholdItemID) -> Void = { _ in }
}

/// The house's room.
struct HouseholdHouseRoomScene: View {
    /// The things in it.
    let room: HouseholdHouseRoom
    /// Everyone drawn, in the order they joined; eight at most are drawn.
    var people: [HouseholdHousePerson] = []
    /// Pets standing in it (step 4b), in the order they were added; six at most are drawn.
    var pets: [HouseholdPetLook] = []
    /// Whether it is evening: dim, stars in the windows, lamps glowing.
    let isEvening: Bool
    /// Decorate's taps; `nil` draws a picture.
    var editing: HouseholdHouseRoomEditing?
    /// What VoiceOver hears for the picture: on Pets, "The house, with the pets".
    var picture = HouseholdHouseCopy.picture

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.displayScale) private var displayScale

    /// The widest it gets: on an iPad it stays a picture over the tiles.
    private static let widest: CGFloat = 460

    var body: some View {
        let layout = HouseholdHouseRoomLayout(accessibilitySize: dynamicTypeSize.isAccessibilitySize)
        let shape = RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius, style: .continuous)
        Color.clear
            .aspectRatio(HouseholdHouseRoomLayout.width / layout.height, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    // A pixel of the picture is a whole number of the screen's, so no seam shows between two; the little that is too
                    // big is cut at the edges, and everything in the room is kept inside what shows (`view.shown`).
                    let view = HouseholdHouseRoomView(size: proxy.size, displayScale: displayScale, layout: layout, frame: FernletFramedLook.frameWidth)
                    drawn(layout, view: view)
                        .frame(width: view.cell * HouseholdHouseRoomLayout.width, height: view.cell * layout.height, alignment: .topLeading)
                        .offset(x: -view.cut.width, y: -view.cut.height)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .background { shape.fill(WorldPalette.ink.opacity(0.25)).offset(y: 3) }
            .modifier(HouseholdHouseRoomAccessibility(isPicture: editing == nil, picture: picture))
            .frame(maxWidth: Self.widest)
            .frame(maxWidth: .infinity)
    }

    /// Everything in the room, back to front.
    private func drawn(_ layout: HouseholdHouseRoomLayout, view: HouseholdHouseRoomView) -> some View {
        let cell = view.cell
        return ZStack(alignment: .topLeading) {
            HouseholdHouseRoomBackdrop(layout: layout, isEvening: isEvening, grid: editing?.freeSpots ?? [])
            // R2: bounded by the room's 24 things, eight people and six pets.
            ForEach(stand(layout, in: view)) { standing in
                standing.view(cell: cell)
            }
            if isEvening { glow(layout, view: view) }
            if let editing { outline(editing, layout, view: view) }
            if let editing { HouseholdHouseRoomTargets(room: room, layout: layout, cell: cell, editing: editing) }
        }
    }

    /// The things, then the people and pets, the further back first in each: nothing ever stands in front of somebody
    /// (owner, 2026-12-17).
    private func stand(_ layout: HouseholdHouseRoomLayout, in view: HouseholdHouseRoomView) -> [HouseholdHouseStanding] {
        let things = room.pieces.map { piece in
            let sprite = HouseholdHouseSprites.sprite(piece.thing)
            return HouseholdHouseStanding(id: "t\(piece.id.hex)", kind: .thing(sprite, view.kept(layout.frame(of: piece.thing, on: piece.spot))))
        }
        var living: [HouseholdHouseStanding] = []
        if editing == nil {
            let spots = layout.people(count: people.count)
            for (index, person) in people.prefix(spots.count).enumerated() {
                living.append(HouseholdHouseStanding(id: "p\(index)", kind: .person(person, view.kept(feet: spots[index]))))
            }
            for (index, look) in pets.prefix(layout.pets.count).enumerated() {
                let pet = HouseholdPetSprites.sprite(look)
                let frame = view.petFrame(columns: pet.width, rows: pet.height, size: HouseholdPetSprites.scale(look.size), foot: layout.pets[index])
                living.append(HouseholdHouseStanding(id: "a\(index)", kind: .pet(pet, frame)))
            }
        }
        return things.sorted { $0.foot < $1.foot } + living.sorted { $0.foot < $1.foot }
    }

    /// Each lamp's warm light, fading out to nothing.
    private func glow(_ layout: HouseholdHouseRoomLayout, view: HouseholdHouseRoomView) -> some View {
        let cell = view.cell, light = Color(red: 1, green: 220 / 255, blue: 140 / 255)
        return Canvas { context, _ in
            // R2: bounded by the room's 24 things.
            for piece in room.pieces where piece.thing == .lamp {
                let frame = view.kept(layout.frame(of: .lamp, on: piece.spot))
                let centre = CGPoint(x: frame.midX * cell, y: (frame.minY + 4) * cell), radius = 26 * cell
                let fade = Gradient(colors: [light.opacity(0.42), light.opacity(0.2), light.opacity(0)])
                context.fill(Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)),
                             with: .radialGradient(fade, center: centre, startRadius: 0, endRadius: radius))
            }
        }
        .allowsHitTesting(false)
    }

    /// The dashed outline on the thing picked, or last moved.
    private func outline(_ editing: HouseholdHouseRoomEditing, _ layout: HouseholdHouseRoomLayout, view: HouseholdHouseRoomView) -> some View {
        let cell = view.cell
        return Canvas { context, _ in
            guard let id = editing.picked ?? editing.outlined, let piece = room.piece(id) else { return }
            let frame = view.kept(layout.frame(of: piece.thing, on: piece.spot)).insetBy(dx: -2, dy: -2)
            let box = CGRect(x: frame.minX * cell, y: frame.minY * cell, width: frame.width * cell, height: frame.height * cell)
            context.stroke(Path(box), with: .color(WorldPalette.rgb(0x2F7FC0)), style: StrokeStyle(lineWidth: cell, dash: [2 * cell, 2 * cell]))
        }
        .allowsHitTesting(false)
    }
}

/// One thing, person or pet in the room, and where its foot is (what is further back is drawn first, people and pets over things).
private struct HouseholdHouseStanding: Identifiable {
    /// What it is, and where.
    enum Kind {
        /// A thing, its frame.
        case thing(WorldSprite, CGRect)
        /// Somebody, the middle of their feet.
        case person(HouseholdHousePerson, CGPoint)
        /// A pet, its frame.
        case pet(WorldSprite, CGRect)
    }

    let id: String
    let kind: Kind

    /// The row its foot is on.
    var foot: CGFloat {
        switch kind {
        case .thing(_, let frame), .pet(_, let frame): frame.maxY
        case .person(_, let feet): feet.y
        }
    }

    @ViewBuilder func view(cell: CGFloat) -> some View {
        switch kind {
        case .thing(let sprite, let frame):
            WorldSpriteView(sprite: sprite, scale: cell * HouseholdHouseRoomLayout.thingScale)
                .position(x: frame.midX * cell, y: frame.midY * cell)
        case .pet(let sprite, let frame):
            WorldSpriteView(sprite: sprite, scale: cell * frame.width / CGFloat(max(1, sprite.width)))
                .position(x: frame.midX * cell, y: frame.midY * cell)
        case .person(let person, let feet):
            ZStack {
                Ellipse().fill(Color(red: 40 / 255, green: 22 / 255, blue: 8 / 255).opacity(0.28)).frame(width: 10 * cell, height: cell)
                    .position(x: feet.x * cell, y: (feet.y + 0.5) * cell)
                // Breathing as on the map; Reduce Motion holds it still (the sprite's own rule).
                HouseholdCompanionSprite(look: person.look, isMe: person.isMe, scale: cell)
                    .alignmentGuide(VerticalAlignment.center) { $0[.bottom] }
                    .frame(width: 0, height: 0, alignment: Alignment(horizontal: .center, vertical: .bottom))
                    .position(x: feet.x * cell, y: feet.y * cell)
            }
        }
    }
}

/// One VoiceOver stop as a picture; in Decorate a container of the things and spots.
private struct HouseholdHouseRoomAccessibility: ViewModifier {
    let isPicture: Bool
    let picture: LocalizedStringResource

    func body(content: Content) -> some View {
        if isPicture {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(picture))
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("household.house.room")
        } else {
            content
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("household.house.decorate.room")
        }
    }
}

/// The wall, the floor, the windows, and the grid of free spots while something is picked.
private struct HouseholdHouseRoomBackdrop: View {
    let layout: HouseholdHouseRoomLayout
    let isEvening: Bool
    let grid: [HouseholdHouseSpot]

    var body: some View {
        Canvas { context, size in
            let cell = size.width / HouseholdHouseRoomLayout.width
            let paint = HouseholdHouseRoomPaint(context: context, cell: cell)
            walls(paint)
            // R2: two windows.
            for window in HouseholdHouseRoomLayout.windows { self.window(window, paint) }
            // R2: bounded by the 32 spots.
            for spot in grid {
                let area = layout.rect(spot).insetBy(dx: 0.5, dy: 0.5)
                let box = CGRect(x: area.minX * cell, y: area.minY * cell, width: area.width * cell, height: area.height * cell)
                context.fill(Path(box), with: .color(WorldPalette.rgb(0x2F7FC0).opacity(0.12)))
                context.stroke(Path(box), with: .color(WorldPalette.rgb(0x2F7FC0).opacity(0.5)), lineWidth: cell / 1.5)
            }
        }
        .allowsHitTesting(false)
    }

    private func walls(_ paint: HouseholdHouseRoomPaint) {
        let floor = layout.floor, height = layout.height, width = HouseholdHouseRoomLayout.width
        paint.fill(0, 0, width, height, isEvening ? 0xB9A98A : 0xE9D8B4)
        // R2: ten stripes of wallpaper.
        for stripe in 0 ..< 10 { paint.fill(CGFloat(stripe) * 10, 0, 5, floor, isEvening ? 0xB2A282 : 0xE3D0A8) }
        paint.fill(0, floor, width, height - floor, isEvening ? 0x8E6A44 : 0xB9824C)
        let joint: UInt32 = isEvening ? 0x7A5A38 : 0xA06C3A
        // R2: at most eight rows of boards, five joints in each.
        for row in 0 ..< 8 where floor + CGFloat(row) * 6 < height {
            let y = floor + CGFloat(row) * 6
            paint.fill(0, y, width, 1, joint)
            let first = y.truncatingRemainder(dividingBy: 4) * 7
            for board in 0 ..< 5 where first + CGFloat(board) * 24 < width { paint.fill(first + CGFloat(board) * 24, y, 1, 6, joint) }
        }
        paint.fill(0, floor - 2, width, 2, 0x8A5E36)
    }

    private func window(_ frame: CGRect, _ paint: HouseholdHouseRoomPaint) {
        let x = frame.minX, y = frame.minY, width = frame.width, height = frame.height
        paint.box(x, y, width, height, isEvening ? 0x2E3B66 : 0xBFE0EE)
        if isEvening {
            paint.fill(x + 4, y + 3, 1, 1, 0xFFF1CF)
            paint.fill(x + width - 6, y + 6, 1, 1, 0xFFF1CF)
        } else {
            paint.fill(x + 2, y + height - 6, width - 4, 4, 0x8DB050)
        }
        paint.fill(x + (width / 2).rounded(.down), y + 1, 1, height - 2, WorldSprite.ink)
        paint.fill(x + 1, y + (height / 2).rounded(.down), width - 2, 1, WorldSprite.ink)
        paint.fill(x - 1, y + height, width + 2, 2, 0x8A5E36)
    }
}

/// Fills on the drawing's grid.
private struct HouseholdHouseRoomPaint {
    let context: GraphicsContext
    let cell: CGFloat

    func fill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ colour: UInt32) {
        context.fill(Path(CGRect(x: x * cell, y: y * cell, width: width * cell, height: height * cell)), with: .color(WorldPalette.rgb(colour)))
    }

    /// A box with an ink edge.
    func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ colour: UInt32) {
        fill(x, y, width, height, WorldSprite.ink)
        fill(x + 1, y + 1, width - 2, height - 2, colour)
    }
}
