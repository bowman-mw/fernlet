import FernletDomainModel
import SwiftUI

// The watch's map draws the iPhone map's own Sprout: `WorldCompanionPainter.swift`, compiled into both.

extension WorldCompanionLook {
    /// The person's Sprout from the look the iPhone sent (nil: the plain one). A name a newer iPhone made up draws the
    /// plain piece in its place. A body whose colour follows the day is green, as in the
    /// approved drawings: the watch isn't told how the day goes.
    init(_ look: WatchSproutLook?) {
        guard let look else {
            self.init(body: Self.stateHex(.thriving))
            return
        }
        let accessory = Self.value(look.accessoryColorHex)
        self.init(body: Self.value(look.bodyColorHex) ?? Self.stateHex(.thriving),
                  shape: Self.shape(look.bodyStyleRaw), topper: Self.topper(look.accessoryRaw),
                  topperColor: accessory == Self.leaf ? nil : accessory, scarf: Self.value(look.scarfColorHex),
                  cap: Self.value(look.capColorHex), side: Self.side(look.sideItemRaw),
                  sideColor: Self.value(look.sideItemColorHex) ?? Self.bark,
                  items: (look.items ?? []).prefix(4).compactMap(Self.item(_:)))
        hair = Self.named(look.hairRaw, in: WorldCompanionHair.allCases) ?? .none
        hairColor = Self.value(look.hairColorHex) ?? Self.hairBrown
        eyes = Self.named(look.eyesRaw, in: WorldCompanionEyes.allCases) ?? .round
        eyeColor = Self.value(look.eyeColorHex) ?? WorldCompanionPainter.ink
        pattern = Self.named(look.patternRaw, in: WorldCompanionPattern.allCases) ?? .plain
        faceWear = Self.named(look.faceRaw, in: WorldCompanionFaceWear.allCases) ?? .none
        let face = Self.value(look.faceColorHex)
        faceColor = face == Self.leaf ? nil : face
    }

    /// The painter's case an iPhone's token names: both carry the same names.
    private static func named<Case>(_ raw: String?, in cases: [Case]) -> Case? {
        guard let raw else { return nil }
        return cases.first { String(describing: $0) == raw }
    }

    private static func shape(_ raw: String) -> WorldCompanionShape {
        switch raw {
        case "softBlob": .soft
        case "pear": .pear
        case "puddle": .puddle
        default: .circle
        }
    }

    private static func topper(_ raw: String) -> WorldCompanionTopper {
        switch raw {
        case "sprout": .sprout
        case "flower": .flower
        case "glasses": .glasses
        default: .none
        }
    }

    private static func side(_ raw: String?) -> WorldCompanionSide {
        switch raw {
        case "waterBottle": .bottle
        case "mug": .mug
        case "book": .book
        case "dumbbell": .dumbbell
        default: .none
        }
    }

    /// A piece the person drew, kept inside the frame; nil when it makes no sense.
    private static func item(_ art: WatchSproutLook.Item) -> WorldCompanionItemArt? {
        let frame = WorldCompanionGrid.self
        guard (1...frame.frameWidth).contains(art.width), (1...frame.frameHeight).contains(art.height),
              art.pixels.count == art.width * art.height,
              (-frame.frameX...frame.frameWidth - frame.frameX - art.width).contains(art.x),
              (-frame.frameY...frame.frameHeight - frame.frameY - art.height).contains(art.y) else { return nil }
        let colours = art.palette.prefix(64).map { value($0) }
        return WorldCompanionItemArt(x: art.x, y: art.y, width: art.width, height: art.height,
                                     cells: art.pixels.map { colours.indices.contains($0) ? colours[$0] : nil }, coversHead: art.coversHead)
    }
}

/// Sprout in the middle of the map: the person. Drawn again only when the look changes.
struct WatchSproutView: View {
    let look: WatchSproutLook?
    @Environment(\.colorSchemeContrast) private var contrast
    /// Points a sprite pixel: three whole pixels of the screen.
    private static let unit = 1.5

    var body: some View {
        let grid = WorldCompanionPainter.paint(state: .thriving, look: WorldCompanionLook(look), pose: WorldCompanionPose(),
                                               increasedContrast: contrast == .increased)
        Canvas { context, _ in
            let unit = Self.unit, left = Double(WorldCompanionGrid.frameX), top = Double(WorldCompanionGrid.frameY)
            context.fill(Path(CGRect(x: (left + 4) * unit, y: (top + 21) * unit, width: 12 * unit, height: unit)), with: .color(.black.opacity(0.28)))
            for y in 0..<WorldCompanionGrid.frameHeight {
                for x in 0..<WorldCompanionGrid.frameWidth {
                    guard let rgb = grid.frameColor(x: x, y: y) else { continue }
                    context.fill(Path(CGRect(x: Double(x) * unit, y: Double(y) * unit, width: unit, height: unit)),
                                 with: .color(Color(cgColor: NatureFogPalette.color(rgb: rgb))))
                }
            }
        }
        .frame(width: Double(WorldCompanionGrid.frameWidth) * Self.unit, height: Double(WorldCompanionGrid.frameHeight) * Self.unit)
        .accessibilityHidden(true)
    }
}

/// The pointer beside Sprout: cream for the way the person faces, gold for the way back. It turns on its own, so nothing
/// else on the map is drawn again.
struct WatchPointerView: View {
    /// Degrees clockwise from the top of the screen.
    let degrees: Double
    let isWayBack: Bool

    var body: some View {
        WatchPointerShape()
            .fill(isWayBack ? WatchLook.gold : WatchMapLook.cream)
            .stroke(WatchMapLook.bark, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
            .frame(width: 2 * WatchPointerShape.reach, height: 2 * WatchPointerShape.reach)
            .rotationEffect(.degrees(degrees))
            .accessibilityHidden(true)
    }
}

/// An arrowhead that points up, off the middle of its frame by enough to clear Sprout.
struct WatchPointerShape: Shape {
    /// From the middle to the tip, in points.
    static let reach = 33.0

    func path(in rect: CGRect) -> Path {
        let middle = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.move(to: CGPoint(x: middle.x, y: middle.y - Self.reach))
        path.addLine(to: CGPoint(x: middle.x + 7.5, y: middle.y - 20.5))
        path.addLine(to: CGPoint(x: middle.x, y: middle.y - 23))
        path.addLine(to: CGPoint(x: middle.x - 7.5, y: middle.y - 20.5))
        path.closeSubpath()
        return path
    }
}
