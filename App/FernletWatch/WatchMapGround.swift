import SwiftUI

/// The map's colours that aren't the forest's, from the approved drawings.
enum WatchMapLook {
    static let cream = Color(red: 1, green: 0.965, blue: 0.878)
    static let bark = Color(red: 0.231, green: 0.141, blue: 0.086)
    /// Where the streets would be, with no connection.
    static let plain = Color(red: 0.929, green: 0.902, blue: 0.827)
    static let line = Color(red: 0.247, green: 0.420, blue: 0.224)
    static let trailEdge = Color(red: 0.180, green: 0.322, blue: 0.188)
    static let plate = Color(red: 0.149, green: 0.133, blue: 0.110).opacity(0.93)
    static let bar = Color(red: 1, green: 0.980, blue: 0.941).opacity(0.85)
    static let barInk = Color(red: 0.149, green: 0.133, blue: 0.110)
}

/// The map itself, filling the screen: Apple's streets or plain ground, the worn paths and the forest, the person's line,
/// and Sprout in the middle. All of it is placed by one ``WatchMapCamera``.
///
/// With a cut of the topographic map for the ground here (step 10c) that is drawn instead: the streets, the worn paths and
/// the forest step aside (pick 1), and its names stand over the line. It comes with the ripple the first time in a workout
/// (pick O) and with a quick fade otherwise; while either plays, both maps are here.
struct WatchMapGround: View {
    let zoom: WatchMapZoom
    /// The run whose line is drawn; nil on the first screen.
    var run: GuidedWorkoutRunState?
    let isConnected: Bool
    let credit: WatchMapCredit
    let topo: WatchTopoBook
    /// Whether the topographic map stands in now, and how it comes while it reveals itself.
    let showsTopo: Bool
    var entrance: WatchTopoEntrance?
    let controls: WatchMapControls
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.isLuminanceReduced) private var isWristDown
    @Environment(\.displayScale) private var scale
    @Environment(\.locale) private var locale
    /// How much larger the person's text size makes the names.
    @ScaledMetric(relativeTo: .caption2) private var grow = 1.0
    /// The forest's pictures, kept while the topographic map hides it, so the mountain button brings it back at once.
    @State private var forest = WatchForestBook()
    /// The topographic map has come in whole: the streets and the forest under it are let go.
    @State private var isAlone = false

    /// What says whether the maps under the topographic one may go.
    private struct Settling: Hashable {
        let showsTopo: Bool
        let entrance: WatchTopoEntrance?
    }

    var body: some View {
        GeometryReader { room in
            if let here = keeper.position, room.size.width > 0 {
                let camera = WatchMapCamera(centre: here, zoom: zoom, width: room.size.width, height: room.size.height)
                let ripple = showsTopo ? entrance?.rippleStart : nil, isUnder = !showsTopo || !isAlone
                ZStack {
                    if isUnder {
                        if isConnected { WatchStreetsView(camera: camera, credit: credit) } else { WatchMapLook.plain }
                    }
                    if showsTopo {
                        WatchTopoGroundView(book: topo, camera: camera, zoom: zoom)
                            .mask { WatchTopoGroundMask(start: ripple, camera: camera) }
                            .transition(.opacity)
                    }
                    if isUnder {
                        WatchForestView(book: forest, area: keeper.mapArea, camera: camera, zoom: zoom)
                            .mask { WatchCreditClearance(credit: credit, isOn: isConnected) }
                            .mask { WatchForestRippleMask(start: ripple, camera: camera) }
                            .opacity(showsTopo && ripple == nil ? 0 : 1)
                            .transition(.opacity)
                    }
                    if let run { WatchLineView(run: run, camera: camera) }
                    if showsTopo, ripple == nil { WatchTopoLetteringView(book: topo, camera: camera).transition(.opacity) }
                    // The wrist is down: the map stays, dark enough for the always-on screen.
                    if isWristDown { Color.black.opacity(0.55) }
                    WatchSproutView(look: keeper.mapArea?.look)
                    WatchSproutPointer()
                }
                // The ripple draws the change itself; a switch, or the reveal with Reduce Motion on, fades.
                .animation(ripple == nil ? .easeInOut(duration: entrance?.seconds ?? WatchTopoRules.fadeSeconds) : nil, value: showsTopo)
                .animation(.easeInOut(duration: WatchTopoRules.fadeSeconds), value: ripple == nil)
                .task(id: need(at: here, camera)) { await topo.follow(need(at: here, camera), of: keeper.topo.cut) }
            } else {
                WatchMapLook.plain.overlay { if isWristDown { Color.black.opacity(0.55) } }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .task(id: Settling(showsTopo: showsTopo, entrance: entrance)) { await settle() }
    }

    /// Lets the streets and the forest go once the topographic map has come in, and has them back under it before it goes.
    private func settle() async {
        guard showsTopo else {
            isAlone = false
            return
        }
        guard entrance == nil else { return }
        do { try await Task.sleep(for: .seconds(WatchTopoRules.fadeSeconds + 0.1)) } catch { return }
        isAlone = true
    }

    /// What the topographic map is to show with the person at `here`.
    private func need(at here: GeoPoint, _ camera: WatchMapCamera) -> WatchTopoNeed {
        WatchTopoNeed(cut: keeper.topo.cut?.mark, here: here, camera: camera,
                      look: WatchTopoScene.Look(zoom: zoom, imperial: keeper.carrier.usesImperial, locale: locale),
                      room: WatchTopoRoom(width: camera.width, height: camera.height, top: controls.top, topPlate: controls.topPlate,
                                          bottomPlate: controls.bottomPlate, left: controls.left, right: controls.right),
                      grow: grow, scale: scale, isOff: run != nil && keeper.topo.choice.isOff)
    }
}

/// The pointer, reading the compass by itself so a turn of the wrist draws nothing but it.
struct WatchSproutPointer: View {
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.isLuminanceReduced) private var isWristDown

    var body: some View {
        let isGoingBack = keeper.isGoingBack
        if let degrees = WatchMapRules.pointer(heading: keeper.heading, wayBack: keeper.wayBack?.direction,
                                               isGoingBack: isGoingBack, isWristDown: isWristDown) {
            WatchPointerView(degrees: degrees, isWayBack: isGoingBack)
        }
    }
}

/// The forest's picture, moved to where it lies under the camera, and another drawn when it runs out.
struct WatchForestView: View {
    /// The pictures, held by the map: they outlast this view while the topographic map stands in for it.
    let book: WatchForestBook
    let area: WatchMapArea?
    let camera: WatchMapCamera
    let zoom: WatchMapZoom
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.displayScale) private var scale

    /// What calls for another look at the book.
    private struct Need: Hashable {
        let piece: WatchMapPiece?
        let camera: WatchMapCamera
        let highContrast: Bool
    }

    var body: some View {
        Color.clear
            .overlay(alignment: .topLeading) {
                if let picture = book.pictures[zoom], area != nil, picture.frame.perUnit == camera.perUnit {
                    let corner = picture.frame.corner(on: camera)
                    Image(decorative: picture.image, scale: scale)
                        .interpolation(.none)
                        .offset(x: (corner.x * scale).rounded() / scale, y: (corner.y * scale).rounded() / scale)
                }
            }
            .clipped()
            .allowsHitTesting(false)
            .task(id: Need(piece: area?.piece, camera: camera, highContrast: contrast == .increased)) {
                await book.follow(area, camera, zoom: zoom, highContrast: contrast == .increased, scale: scale)
            }
    }
}

/// The person's line: green, or the gold dotted trail to the flag while going back (pick G).
struct WatchLineView: View {
    let run: GuidedWorkoutRunState
    let camera: WatchMapCamera
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        let back = keeper.isGoingBack ? keeper.wayBack : nil
        let line = back == nil ? keeper.line : []
        Canvas { context, _ in
            if let back { drawTrail(back, in: context) } else { drawLine(line, in: context) }
        }
        .allowsHitTesting(false)
    }

    private func drawLine(_ stretches: [ArraySlice<GeoPoint>], in context: GraphicsContext) {
        let path = path(stretches.flatMap { camera.visible($0) })
        context.stroke(path, with: .color(WatchMapLook.cream), style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
        context.stroke(path, with: .color(WatchMapLook.line), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
    }

    private func drawTrail(_ back: WatchWayBack, in context: GraphicsContext) {
        let trail = back.trail
        // From the flag on, so the dots lie still while the person comes along.
        let path = path(trail.flatMap { camera.visible(Array($0.reversed())) })
        context.stroke(path, with: .color(WatchMapLook.trailEdge), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
        context.stroke(path, with: .color(WatchLook.gold), style: StrokeStyle(lineWidth: 3.5, lineJoin: .round, dash: [5.5, 4.5]))
        if back.plate == .offLine, let place = trail.first?.first {
            var link = Path()
            link.move(to: CGPoint(x: camera.width / 2, y: camera.height / 2))
            link.addLine(to: camera.spot(of: place))
            context.stroke(link, with: .color(WatchMapLook.cream), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            context.stroke(link, with: .color(WatchMapLook.line), style: StrokeStyle(lineWidth: 2.8, dash: [3, 3]))
        }
        drawFlag(at: camera.spot(of: back.start), in: context)
    }

    /// The little flag where the workout began, in whole pixels.
    private func drawFlag(at foot: CGPoint, in context: GraphicsContext) {
        let x = (foot.x * 2).rounded() / 2, y = (foot.y * 2).rounded() / 2
        context.fill(Path(CGRect(x: x - 1.5, y: y - 17, width: 11.5, height: 9)), with: .color(WatchMapLook.bark))
        context.fill(Path(CGRect(x: x - 1.5, y: y - 17, width: 3, height: 18)), with: .color(WatchMapLook.bark))
        context.fill(Path(CGRect(x: x + 1.5, y: y - 15.5, width: 7, height: 6)), with: .color(WatchLook.gold))
    }

    private func path(_ parts: [[CGPoint]]) -> Path {
        var path = Path()
        for part in parts { path.addLines(part) }
        return path
    }
}
