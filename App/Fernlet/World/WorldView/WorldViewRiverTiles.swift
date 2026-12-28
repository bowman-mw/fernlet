import FernletLook
import SwiftUI
import WorldMapStore

/// The river tiles as shapes (owner, 2026-12-27: Carcassonne's tiles, "with land on the sides"): each hex's river runs
/// from side to side through its middle, and a small lake lies in it. The land beside the water is the hex itself, so a
/// tile takes the green of uncovered ground and the sand of the fog.
nonisolated enum WorldViewRiverTiles {
    /// The river's width, as a share of the way from a hex's middle to its side.
    static let riverWidth = 0.46
    /// The sandy bank showing on both sides together, as the same share.
    static let bankWidth = 0.26
    /// A lake's half width and half height, as the same share.
    static let lakeSize = CGSize(width: 0.56, height: 0.46)
    /// How far past the side an arm reaches, so two tiles meet with no seam.
    static let overlap = 1.02

    /// The tiles of one ground, uncovered or under the fog, in the drawing's screen points.
    struct Layer: Sendable {
        /// Whether its hexes are uncovered.
        let found: Bool
        /// The rivers' middle lines, stroked twice: the banks, then the water.
        var rivers = Path()
        /// The lakes, and each with its bank.
        var lakes = Path()
        var lakeBanks = Path()

        /// Whether nothing is drawn.
        var isEmpty: Bool { rivers.isEmpty && lakes.isEmpty }
    }

    /// The colours of a ground's rivers. Lakes take the map's own water. So do rivers, but for the fog at night, where
    /// that is too dark to follow as a line: there they are lighter than the fog, and still fainter than uncovered ones
    /// (owner, 2026-12-27).
    static func ink(found: Bool, dark: Bool) -> (river: UInt32, lake: UInt32, bank: UInt32) {
        let water = WorldViewInk.hex(land: false, found: found, dark: dark).fill
        return (!found && dark ? 0x5F8099 : water, water, found ? 0xD9CF9C : dark ? 0x6B6149 : 0xE6DABA)
    }

    /// Adds the tile with `sides` (bit `i` is side `i` of `WorldRiverTiles/steps`), and a lake if `lake`, of the hex
    /// centred at `centre` whose sides are `reach` points from it.
    static func add(sides: UInt8, lake: Bool, at centre: CGPoint, reach: Double, to layer: inout Layer) {
        addRivers(sides, at: centre, reach: reach, to: &layer.rivers)
        guard lake else { return }
        addLake(at: centre, reach: reach, grown: 0, to: &layer.lakes)
        addLake(at: centre, reach: reach, grown: bankWidth / 2, to: &layer.lakeBanks)
    }

    /// The river from side to side: the two sides farthest apart make the main course, the others flow into its middle,
    /// and a lone side is a spring that ends at the hex's middle.
    private static func addRivers(_ sides: UInt8, at centre: CGPoint, reach: Double, to path: inout Path) {
        let arms = (0..<6).filter { sides >> UInt8($0) & 1 == 1 }
        guard let first = arms.first else { return }
        let end = { (side: Int, share: Double) -> CGPoint in
            let angle = Double(side) * .pi / 3
            return CGPoint(x: centre.x + cos(angle) * reach * share, y: centre.y + sin(angle) * reach * share)
        }
        guard arms.count > 1 else {
            path.move(to: end(first, overlap))
            path.addLine(to: centre)
            return
        }
        let main = widest(arms), start = end(main.0, overlap), finish = end(main.1, overlap)
        path.move(to: start)
        path.addQuadCurve(to: finish, control: centre)
        // Halfway along that curve.
        let middle = CGPoint(x: (start.x + finish.x) / 4 + centre.x / 2, y: (start.y + finish.y) / 4 + centre.y / 2)
        // Bounded: four sides at most.
        for arm in arms where arm != main.0 && arm != main.1 {
            path.move(to: end(arm, overlap))
            let inner = end(arm, 0.35)
            path.addQuadCurve(to: middle, control: CGPoint(x: inner.x + (middle.x - centre.x) * 0.2,
                                                           y: inner.y + (middle.y - centre.y) * 0.2))
        }
    }

    /// The two of `arms` (two or more) farthest apart round the hex, the first such pair.
    private static func widest(_ arms: [Int]) -> (Int, Int) {
        var best = (arms[0], arms[1]), width = 0
        // Bounded: six sides, fifteen pairs.
        for (index, one) in arms.enumerated() {
            for other in arms.dropFirst(index + 1) {
                let apart = min(other - one, 6 - (other - one))
                if apart > width { (best, width) = ((one, other), apart) }
            }
        }
        return best
    }

    /// A lake: an oval with an uneven shore, `grown` wider all round for its bank.
    private static func addLake(at centre: CGPoint, reach: Double, grown: Double, to path: inout Path) {
        let points = (0..<24).map { index -> CGPoint in
            let angle = Double(index) * .pi / 12
            return CGPoint(x: centre.x + reach * (lakeSize.width + grown) * cos(angle) * (1 + 0.1 * sin(3 * angle + 1)),
                           y: centre.y - reach * (lakeSize.height + grown) * sin(angle) * (1 + 0.1 * sin(2 * angle)))
        }
        path.addLines(points)
        path.closeSubpath()
    }
}

nonisolated extension WorldViewMapDrawing {
    /// The river tiles of the hexes in `hexes`, the fog's first. A hex the map already draws as water, or an airport's,
    /// gets none, and a lake beside open water is left out: it is most often part of it. Bounded: the hexes drawn.
    static func riverLayers(_ hexes: [WorldViewVisibleHex], camera: WorldViewCamera,
                            facts: inout WorldViewMapFacts) -> [WorldViewRiverTiles.Layer] {
        guard !facts.rivers.sides.isEmpty || !facts.rivers.lakes.isEmpty else { return [] }
        let grid = facts.detail.hexGrid, across = 3.0.squareRoot() * grid.radius
        var fogged = WorldViewRiverTiles.Layer(found: false), found = WorldViewRiverTiles.Layer(found: true)
        for hex in hexes {
            let sides = facts.rivers.sides[hex.cell] ?? 0
            var lake = facts.rivers.lakes.contains(hex.cell)
            guard sides != 0 || lake, !facts.airports.contains(hex.cell), facts.isLand(hex.cell, x: hex.x, y: hex.y) else { continue }
            // Bounded: six neighbours.
            for step in WorldRiverTiles.steps where lake {
                let x = hex.x + across * (Double(step.q) + Double(step.r) / 2), y = hex.y + 1.5 * grid.radius * Double(step.r)
                lake = facts.isLand(WorldViewCamera.canonical((x, y), in: grid), x: x, y: y)
            }
            let centre = camera.screenPoint(x: hex.x, y: hex.y), reach = across / 2 * camera.scale
            if facts.isFound(hex.cell) {
                WorldViewRiverTiles.add(sides: sides, lake: lake, at: centre, reach: reach, to: &found)
            } else {
                WorldViewRiverTiles.add(sides: sides, lake: lake, at: centre, reach: reach, to: &fogged)
            }
        }
        return [fogged, found].filter { !$0.isEmpty }
    }
}

extension WorldViewMapCanvas {
    /// The river tiles: every bank first, then all the water, so no bank crosses a neighbour's river.
    static func drawRivers(_ drawing: WorldViewMapDrawing, in context: inout GraphicsContext) {
        let camera = drawing.key.camera, reach = camera.detail.hexGrid.radius * 3.0.squareRoot() / 2 * camera.scale
        let line = { (share: Double) in StrokeStyle(lineWidth: share * reach, lineCap: .round, lineJoin: .round) }
        // Bounded: two grounds.
        for layer in drawing.rivers {
            let bank = WorldPalette.rgb(WorldViewRiverTiles.ink(found: layer.found, dark: drawing.key.dark).bank)
            context.stroke(layer.rivers, with: .color(bank), style: line(WorldViewRiverTiles.riverWidth + WorldViewRiverTiles.bankWidth))
            context.fill(layer.lakeBanks, with: .color(bank))
        }
        for layer in drawing.rivers {
            let ink = WorldViewRiverTiles.ink(found: layer.found, dark: drawing.key.dark)
            context.stroke(layer.rivers, with: .color(WorldPalette.rgb(ink.river)), style: line(WorldViewRiverTiles.riverWidth))
            context.fill(layer.lakes, with: .color(WorldPalette.rgb(ink.lake)))
        }
    }
}
