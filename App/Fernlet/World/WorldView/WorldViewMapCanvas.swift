import FernletLook
import SwiftUI
import WorldMapStore

/// The world view's colours (the mockup's `fogInk`, `worldZoom` and `kit-explore.css`): faint land and sea
/// under the fog, the found ones in full, the lines on hex edges, and the framed chips' paper and ink.
nonisolated enum WorldViewInk {
    /// A hex's fill and its 0.8-pt edge: found land is green and found water blue (both modes); fogged land
    /// is pale sand and fogged sea pale blue, both darker at night.
    static func hex(land: Bool, found: Bool, dark: Bool) -> (fill: UInt32, edge: UInt32) {
        if found { return land ? (0x9DC27A, 0x8DB46B) : (0x6FA8D0, 0x629BC4) }
        if land { return dark ? (0x5A513E, 0x4E4636) : (0xD9C9A2, 0xCDBD96) }
        return dark ? (0x2B3743, 0x25303A) : (0xC3D7E3, 0xB7CCD9)
    }

    /// The sea behind every hex (the page's background).
    static func sea(dark: Bool) -> UInt32 { dark ? 0x2B3743 : 0xC3D7E3 }

    /// The ink of the country and state lines: dark brown by day, cream at night (the closest-zoom drawing).
    static func line(dark: Bool) -> UInt32 { dark ? 0xF3E6C8 : 0x3A2414 }
    /// The state and province line: 2.6 pt at 85 % (`ex-world-zoom`, approved).
    static let regionLineWidth = 2.6
    /// The country line: a little heavier than the state line.
    static let countryLineWidth = 3.4
    /// The lines' opacity.
    static let lineOpacity = 0.85
    /// A hex's edge line.
    static let hexEdgeWidth = 0.8

    /// A found airport's hexes: a stronger blue than found water, in both modes, so grounds read apart from the sea.
    static let airport: (fill: UInt32, edge: UInt32) = (0x4A86D8, 0x3B76C6)
    /// A runway: the mockup's dark runway ink (`--ap-rwy`), which holds on the blue by day and night.
    static let runway: UInt32 = 0x4A4F57
    /// A runway's centre line (`--ap-mark`).
    static let runwayMark: UInt32 = 0xD8DCE2
    /// A runway's width.
    static let runwayWidth = 3.5
    /// The zoom from which a runway is long enough on screen to carry its centre line.
    static let runwayMarkZoom = 3.5

    /// The chips' paper (`#FFF6E2`, in both modes as drawn).
    static let paper = WorldPalette.rgb(0xFFF6E2)
    /// The chips' text: the bark ink, darker under Increase Contrast (11:1 on the paper).
    static let text = WorldPalette.adaptive(light: 0x3A2414, dark: 0x3A2414, lightHC: 0x2A1808, darkHC: 0x2A1808)
    /// The chips' frame: the World ink.
    static let frame = WorldPalette.ink
    /// A dimmed + or −.
    static let dimmed = WorldPalette.rgb(0x8C7A66)
    /// The shade under a chip's bottom edge (`0 2px 0 rgba(40, 20, 8, .25)`).
    static let shade = Color(.sRGB, red: 40 / 255, green: 20 / 255, blue: 8 / 255, opacity: 0.25)
    /// The far markers' square.
    static let markerGold = WorldPalette.rgb(0xF2D58A)
}

/// The world view's map: the level's hexes over the whole screen, faint land and sea under the fog and what
/// the person uncovered in full and found airports' grounds in blue, their runways from City in, then the country
/// lines (from Country) and state lines (from State) on the hex edges, then the crossed major roads in amber, clipped to the uncovered hexes (from Country in), in one
/// path per colour. Decoration to VoiceOver: the markers and the zoom control carry the meaning.
///
/// The paths are a ``WorldViewMapDrawing`` built off the main actor for a little more than the screen; a pan or
/// pinch frame only moves and scales the last one, and a fresh one is built when the view has drifted, the data or
/// the colours changed (one build at a time, so a long gesture never starves it). A new hex detail's drawing fades
/// in over the old one (Reduce Motion: no fade), once the places it needs for its lines have arrived.
struct WorldViewMapCanvas: View {
    let camera: WorldViewCamera
    let model: WorldViewModel
    /// Read so the map redraws when places, uncovered hexes or the raster arrive.
    let generation: Int

    /// How long the old hexes take to fade.
    private static let fade = 0.22

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The drawing on screen (nil until the first lands: the sea alone).
    @State private var drawing: WorldViewMapDrawing?
    /// The old detail's drawing, fading out over `drawing`.
    @State private var fading: WorldViewMapDrawing?
    @State private var fadingOpacity = 0.0
    /// The drawing being built, or the last one built.
    @State private var request: WorldViewMapDrawing.Key?
    /// The last key built, so one build runs at a time.
    @State private var finished: WorldViewMapDrawing.Key?

    var body: some View {
        let dark = colorScheme == .dark
        ZStack {
            canvas(drawing, dark: dark)
            if fading != nil {
                canvas(fading, dark: dark).opacity(fadingOpacity)
            }
        }
        .accessibilityHidden(true)
        .task(id: request) { await build() }
        .onAppear { refresh() }
        .onChange(of: wanted) { refresh() }
        // Here, not at the end of `build()`: that runs on the view as it was when the build began, so what
        // arrived meanwhile (the crossed roads, last of all) would be missed until the map next moved.
        .onChange(of: finished) { refresh() }
    }

    /// One drawing where it falls on screen, over the sea.
    private func canvas(_ drawing: WorldViewMapDrawing?, dark: Bool) -> some View {
        Canvas(rendersAsynchronously: false) { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(WorldPalette.rgb(WorldViewInk.sea(dark: dark))))
            guard let drawing else { return }
            Self.draw(drawing, on: camera, in: &context)
        }
    }

    /// The key a drawing of the camera on screen now would have.
    private var wanted: WorldViewMapDrawing.Key {
        WorldViewMapDrawing.key(for: camera, generation: generation, dark: colorScheme == .dark)
    }

    // MARK: Building

    /// Asks for a fresh drawing when none is on its way and the one on screen is stale.
    private func refresh() {
        let wanted = wanted
        guard let request else { self.request = wanted; return }
        guard finished == request, request != wanted, drawing?.isStale(for: wanted) ?? true else { return }
        self.request = wanted
    }

    /// Builds the requested drawing off the main actor and shows it (`finished` changing then looks again). A
    /// new detail's drawing waits while places are being looked up: their arrival asks for a fresh one, with lines,
    /// and the old drawing keeps scaling with the fingers until then.
    private func build() async {
        guard let key = request, drawing?.key != key else { return }
        let detail = key.camera.detail
        let start = model.facts(at: detail)
        let built = await Task.detached(priority: .userInitiated) {
            var facts = start
            let made = WorldViewMapDrawing.build(key, facts: &facts)
            return (drawing: made, lands: facts.lands, looks: facts.looks)
        }.value
        guard !Task.isCancelled else { return }
        model.keepLands(built.lands, at: detail)
        model.keepLooks(built.looks, at: detail, version: start.landVersion)
        finished = key
        if drawing?.key.camera.detail == detail || !model.isLookingUpPlaces || drawing == nil { show(built.drawing) }
    }

    /// Puts `new` on screen, fading the old drawing out over it when the hexes changed.
    private func show(_ new: WorldViewMapDrawing) {
        let old = drawing
        drawing = new
        guard let old, old.key.camera.detail != new.key.camera.detail, !reduceMotion else { return }
        fading = old
        fadingOpacity = 1
        withAnimation(.easeOut(duration: Self.fade)) {
            fadingOpacity = 0
        } completion: {
            if fadingOpacity == 0 { fading = nil }
        }
    }

    // MARK: Drawing

    /// Draws `drawing` where it falls on a screen showing `camera`: the hexes and their edges, the lines, the
    /// roads on the uncovered hexes.
    private static func draw(_ drawing: WorldViewMapDrawing, on camera: WorldViewCamera, in context: inout GraphicsContext) {
        let placement = drawing.placement(on: camera), built = drawing.key.camera
        context.translateBy(x: placement.centre.x, y: placement.centre.y)
        context.scaleBy(x: placement.scale, y: placement.scale)
        context.translateBy(x: -built.size.width / 2, y: -built.size.height / 2)
        // Bounded: one entry per fill colour (five with no heights; with them, one per band and shade on screen, 90 at most).
        for hexes in drawing.hexes {
            context.fill(hexes.path, with: .color(WorldPalette.rgb(hexes.fill)))
            context.stroke(hexes.path, with: .color(WorldPalette.rgb(hexes.edge)), lineWidth: WorldViewInk.hexEdgeWidth)
        }
        drawRivers(drawing, in: &context)
        drawRunways(drawing, in: &context)
        let ink = WorldPalette.rgb(WorldViewInk.line(dark: drawing.key.dark)).opacity(WorldViewInk.lineOpacity)
        let style = { (width: Double) in StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
        context.stroke(drawing.region, with: .color(ink), style: style(WorldViewInk.regionLineWidth))
        context.stroke(drawing.country, with: .color(ink), style: style(WorldViewInk.countryLineWidth))
        guard !drawing.roads.isEmpty || !drawing.wornRoads.isEmpty || !drawing.wornRails.isEmpty || !drawing.wornFerries.isEmpty else { return }
        let level = built.level
        context.drawLayer { layer in
            layer.clip(to: drawing.uncovered)
            // The roads driven most: a thin grey road with an ink edge, under the crossed roads (owner 2026-11-15).
            if !drawing.wornRoads.isEmpty {
                let width = WornWaysStyle.yourWorldWidth(at: level)
                layer.stroke(drawing.wornRoads, with: .color(WorldPalette.rgb(WorldRoadStyle.ink)),
                             style: StrokeStyle(lineWidth: width + 1.5, lineCap: .round, lineJoin: .round))
                layer.stroke(drawing.wornRoads, with: .color(WornWaysStyle.ink(WornWaysStyle.road[WornLevel.two.rawValue], dark: drawing.key.dark)),
                             style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            drawWornTransit(drawing, width: WornWaysStyle.yourWorldWidth(at: level), in: &layer)
            // Bounded: one entry per road kind.
            for road in drawing.roads {
                WorldRoadPainter.stroke(road.path, width: WorldRoadStyle.worldWidth(at: level, kind: road.kind), in: &layer)
            }
        }
    }
}

private extension WorldViewMapCanvas {
    /// The railways and ferry crossings ridden most (owner 2026-11-15): a railway a thin dark line with ticks, a
    /// crossing a thin dashed line, under the crossed roads.
    static func drawWornTransit(_ drawing: WorldViewMapDrawing, width: CGFloat, in layer: inout GraphicsContext) {
        let dark = drawing.key.dark
        if !drawing.wornFerries.isEmpty {
            layer.stroke(drawing.wornFerries, with: .color(WornWaysStyle.ink(WornWaysStyle.yourWorldWake, dark: dark)),
                         style: StrokeStyle(lineWidth: max(1, width * 0.7), lineCap: .butt, lineJoin: .round, dash: [width * 2, width * 1.5]))
        }
        guard !drawing.wornRails.isEmpty else { return }
        let rail = WornWaysStyle.ink(WornWaysStyle.yourWorldRail, dark: dark)
        layer.stroke(drawing.wornRails, with: .color(rail), style: StrokeStyle(lineWidth: max(1, width * 0.6), lineCap: .round, lineJoin: .round))
        layer.stroke(drawing.wornRails, with: .color(rail),
                     style: StrokeStyle(lineWidth: width * 2, lineCap: .butt, lineJoin: .bevel, dash: [1, max(3, width * 2)]))
    }

    /// The runways, with a dashed centre line once they are long enough on screen to carry one.
    static func drawRunways(_ drawing: WorldViewMapDrawing, in context: inout GraphicsContext) {
        guard !drawing.runways.isEmpty else { return }
        context.stroke(drawing.runways, with: .color(WorldPalette.rgb(WorldViewInk.runway)),
                       style: StrokeStyle(lineWidth: WorldViewInk.runwayWidth, lineCap: .butt))
        guard drawing.key.camera.zoom >= WorldViewInk.runwayMarkZoom else { return }
        context.stroke(drawing.runways, with: .color(WorldPalette.rgb(WorldViewInk.runwayMark)),
                       style: StrokeStyle(lineWidth: 0.8, lineCap: .butt, dash: [4, 4]))
    }
}

/// The lines on hex edges (World-Exploration-Spec §2, "drawn on the hex edges"): each visible land hex is
/// compared with its east, south-east and south-west neighbours (so every edge is looked at once), and an
/// edge between two different places carries the line `WorldAtlas/border(between:and:)` names, when the
/// level draws it. A hex whose place is not looked up yet draws no line until it is.
nonisolated enum WorldViewBorders {
    /// One hex edge: the hex's unwrapped Mercator centre and the two corners (indices into the grid's
    /// `WorldViewHexGrid/cornerOffsets`) that bound the edge.
    typealias Edge = (x: Double, y: Double, corner: Int, next: Int)

    /// The forward neighbours: the axial step and the edge's corners (pointy-top, corners from 30°, y down).
    static let forward: [(dq: Int, dr: Int, corner: Int, next: Int)] = [(1, 0, 5, 0), (0, 1, 0, 1), (-1, 1, 1, 2)]

    /// The state-line and country-line edges among `hexes` at the facts' detail. Their land is the atlas's
    /// (``WorldViewMapFacts/holdsPlace(x:y:)``), not what the hexes draw, so the shore mask moves no line.
    static func segments(_ hexes: [WorldViewVisibleHex], facts: WorldViewMapFacts) -> (region: [Edge], country: [Edge]) {
        let level = facts.level, grid = facts.detail.hexGrid
        let across = 3.0.squareRoot() * grid.radius
        var region: [Edge] = [], country: [Edge] = []
        // Bounded: the hexes drawn (WorldViewCamera.maxDrawnHexes), three edges each.
        for hex in hexes {
            guard let known = facts.place(of: hex.cell), let here = known else { continue }
            for step in forward {
                let nx = hex.x + across * (Double(step.dq) + Double(step.dr) / 2), ny = hex.y + 1.5 * grid.radius * Double(step.dr)
                let cell = WorldViewCamera.canonical((nx, ny), in: grid)
                let there: AtlasPlaceName?
                if facts.holdsPlace(x: nx, y: ny) {
                    guard let looked = facts.place(of: cell) else { continue }
                    there = looked
                } else {
                    there = nil
                }
                let border = WorldAtlas.border(between: here, and: there)
                guard level.draws(border) else { continue }
                let edge: Edge = (hex.x, hex.y, step.corner, step.next)
                if border == .country { country.append(edge) } else { region.append(edge) }
            }
        }
        return (region, country)
    }
}
