import SwiftUI

/// A drawn picture of the forest, and the ground it covers.
struct WatchForestPicture: Sendable {
    /// What a picture is drawn from. Another one needs another picture.
    struct Subject: Hashable, Sendable {
        let piece: WatchMapPiece
        let zoom: WatchMapZoom
        let highContrast: Bool
        /// Pixels per point.
        let scale: Double
    }

    let subject: Subject
    let frame: WatchForestFrame
    let image: CGImage

    /// Whether the picture does for `subject` as `camera` shows it.
    func fits(_ subject: Subject, _ camera: WatchMapCamera) -> Bool { self.subject == subject && frame.covers(camera) }
}

/// Draws the forest near the person with the worn paths under it, once for a zoom step and a stretch of ground
/// (``WatchForestFrame``), off the main actor. Turning the wrist or a new position only moves the picture.
///
/// The forest is the iPhone's own (`NatureFogGrower` lays it out, `NatureFogDrawer` paints it), in its light colours, as in
/// the approved drawings. At the closest step a hex is 11 to 14 points and grows the iPhone's trees, grass, flowers and
/// boulders. At 800 m it is 4 to 5, and takes the detail the iPhone keeps for a map zoomed out: trees and far-off flowers.
/// At 2 km a hex is under 2 points, where the iPhone draws no forest at all; there it is flat, in the palette's greens for
/// open ground and woods.
nonisolated enum WatchForestPainter {
    /// The picture of `area` over `frame`; nil when there is no memory for one.
    static func picture(of area: WatchMapArea, _ subject: WatchForestPicture.Subject, over frame: WatchForestFrame) -> WatchForestPicture? {
        let wide = Int((frame.width * subject.scale).rounded(.up)), high = Int((frame.height * subject.scale).rounded(.up))
        guard (1...4_096).contains(wide), (1...4_096).contains(high), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // y down, in points, as the forest's drawing takes it.
        context.translateBy(x: 0, y: CGFloat(high))
        context.scaleBy(x: subject.scale, y: -subject.scale)
        drawWornPaths(area, subject, frame, in: context)
        let scale = NatureFogScale(radius: MercatorHexGrid.radius * frame.perUnit, reduced: subject.zoom != .near)
        let origin = CGPoint(x: frame.minX * scale.pointsPerUnit, y: frame.minY * scale.pointsPerUnit)
        let bounds = CGRect(origin: origin, size: CGSize(width: frame.width, height: frame.height))
        let palette = NatureFogPalette(dark: false, highContrast: subject.highContrast)
        if scale.radius < NatureFogScale.minimumRadius {
            drawFlat(area, scale: scale, palette: palette, bounds: bounds, in: context)
        } else {
            drawForest(area, scale: scale, palette: palette, bounds: bounds, in: context)
        }
        return context.makeImage().map { WatchForestPicture(subject: subject, frame: frame, image: $0) }
    }

    /// The iPhone's forest over `bounds`.
    private static func drawForest(_ area: WatchMapArea, scale: NatureFogScale, palette: NatureFogPalette, bounds: CGRect, in context: CGContext) {
        let atlas = NatureFogAtlas(palette: palette, preparing: false)
        // A tree is asked about from five hexes away, and asks two further on.
        let round = cells(in: bounds.insetBy(dx: -9 * scale.radius, dy: -9 * scale.radius), scale: scale)
        let grower = NatureFogGrower(scale: scale, clearing: clearing(of: area, round), atlas: atlas, terrain: NatureTerrainMemo(area))
        let layout = grower.layout(in: bounds)
        NatureFogDrawer.drawVeils(layout, scale: scale, palette: palette, in: context, origin: bounds.origin)
        NatureFogDrawer.drawGround(layout, scale: scale, palette: palette, in: context, origin: bounds.origin)
        NatureFogDrawer.drawPieces(layout, atlas: atlas, in: context, origin: bounds.origin)
    }

    /// What of `cells` shows the map. Past the piece the watch knows nothing, so nothing is drawn there either.
    static func clearing(of area: WatchMapArea, _ cells: [HexCell]) -> NatureFogClearing {
        var clearing = NatureFogClearing(), veiled: Set<HexCell> = []
        for cell in cells {
            switch area.ground(at: cell)?.forest {
            case .wild: break
            case .driven:
                clearing.lifted.insert(cell)
                clearing.driven.insert(cell)
            case .veiled: veiled.insert(cell)
            case .clear, nil: clearing.lifted.insert(cell)
            }
        }
        clearing.veils = NatureFogVeils(veiled)
        return clearing
    }

    /// Every hex whose centre lies in `bounds` (points of `scale`'s grid).
    private static func cells(in bounds: CGRect, scale: NatureFogScale) -> [HexCell] {
        let row = scale.radius * 1.5, width = scale.hexWidth
        guard row > 0, bounds.width / width < 400, bounds.height / row < 400 else { return [] }
        var found: [HexCell] = []
        for r in Int((bounds.minY / row).rounded(.up))...Int((bounds.maxY / row).rounded(.down)) {
            let shift = Double(r) / 2
            for q in Int((bounds.minX / width - shift).rounded(.up))...Int((bounds.maxX / width - shift).rounded(.down)) {
                found.append(HexCell(q: q, r: r))
            }
        }
        return found
    }

    /// The forest as flat colour, for hexes too small for its art: open ground, woods where the iPhone's woods grow, and
    /// water, on whole pixels.
    private static func drawFlat(_ area: WatchMapArea, scale: NatureFogScale, palette: NatureFogPalette, bounds: CGRect, in context: CGContext) {
        var fills: [Flat: CGMutablePath] = [:]
        for cell in cells(in: bounds.insetBy(dx: -scale.radius, dy: -scale.radius), scale: scale) {
            guard let ground = area.ground(at: cell), ground.forest != .clear else { continue }
            let at = NatureFogRules.offset(of: cell), centre = scale.centre(of: cell)
            let paint: NaturePaint = ground.isWater ? .water : NatureFogRules.woods(at.col, at.row) > 0.5 ? .woods : .grassA
            let flat = Flat(forest: ground.forest, paint: paint), path = fills[flat] ?? CGMutablePath()
            path.addPath(NatureFogDrawer.hexPath(CGPoint(x: centre.x - bounds.minX, y: centre.y - bounds.minY), radius: scale.radius))
            fills[flat] = path
        }
        context.setShouldAntialias(false)
        for (flat, path) in fills {
            context.setAlpha(flat.forest == .driven ? NatureFogDrawer.drivenOpacity : flat.forest == .veiled ? NatureFogDrawer.veilOpacity : 1)
            context.addPath(path)
            context.setFillColor(palette.color(flat.paint))
            context.fillPath()
        }
        context.setAlpha(1)
        context.setShouldAntialias(true)
    }

    /// One colour of the flat forest.
    private struct Flat: Hashable {
        let forest: WatchForest
        let paint: NaturePaint
    }

    /// The worn paths, the least worn first, so the most worn lies on top. A faded one is thinner on the ground.
    private static func drawWornPaths(_ area: WatchMapArea, _ subject: WatchForestPicture.Subject, _ frame: WatchForestFrame, in context: CGContext) {
        let width = WatchWornLook.width(at: subject.zoom)
        context.setLineCap(.square)
        context.setLineJoin(.round)
        for worn in area.wornPaths.reversed() {
            let path = CGMutablePath()
            path.addLines(between: worn.points.map { CGPoint(x: ($0.x - frame.minX) * frame.perUnit, y: ($0.y - frame.minY) * frame.perUnit) })
            context.setAlpha(worn.level == 0 ? 0.6 : 1)
            if worn.level == 3 || subject.highContrast { stroke(path, WatchWornLook.edge, width + 1.5, in: context) }
            stroke(path, WatchWornLook.dirt[worn.level], width, in: context)
        }
        context.setAlpha(1)
    }

    private static func stroke(_ path: CGPath, _ colour: UInt32, _ width: Double, in context: CGContext) {
        context.addPath(path)
        context.setStrokeColor(NatureFogPalette.color(rgb: colour))
        context.setLineWidth(width)
        context.strokePath()
    }
}

/// The forest's pictures, one a zoom step, so going back to a step shows it at once.
@Observable
final class WatchForestBook {
    private(set) var pictures: [WatchMapZoom: WatchForestPicture] = [:]
    /// The piece on the map now: a picture of another, finished late, is let go.
    @ObservationIgnored private var piece: WatchMapPiece?
    @ObservationIgnored private var drawing: (subject: WatchForestPicture.Subject, frame: WatchForestFrame)?

    /// Draws the forest of `area` for what `camera` shows, unless the picture there does.
    func follow(_ area: WatchMapArea?, _ camera: WatchMapCamera, zoom: WatchMapZoom, highContrast: Bool, scale: Double) async {
        piece = area?.piece
        guard let area else {
            if !pictures.isEmpty { pictures = [:] }
            return
        }
        let subject = WatchForestPicture.Subject(piece: area.piece, zoom: zoom, highContrast: highContrast, scale: scale)
        if pictures[zoom]?.fits(subject, camera) == true { return }
        if let drawing, drawing.subject == subject, drawing.frame.covers(camera) { return }
        let frame = WatchForestFrame(round: camera)
        drawing = (subject, frame)
        let made = await Self.draw(area, subject, frame)
        if drawing?.subject == subject, drawing?.frame == frame { drawing = nil }
        guard let made, piece == subject.piece else { return }
        // Pictures of an older piece stay until the first of the new one is here.
        pictures = pictures.filter { $0.value.subject.piece == subject.piece }
        pictures[zoom] = made
    }

    @concurrent private nonisolated static func draw(
        _ area: WatchMapArea, _ subject: WatchForestPicture.Subject, _ frame: WatchForestFrame
    ) async -> WatchForestPicture? {
        WatchForestPainter.picture(of: area, subject, over: frame)
    }
}
