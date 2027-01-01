//
//  WatchTopoRules.swift
//  Fernlet
//
//  What the Apple Watch's topographic map shows and how it is drawn (watch plan step 10c, build step 8), as in the drawings
//  the owner approved on 2026-12-29 (step 6, picks 1 to 14): when it stands in for the streets and the forest, what each zoom
//  step leaves out, every line's colour, width and dashes, which hiking route a shared trail is called by, and the credit.
//
//  Build step 9 adds how it comes and goes (picks O and Q, 2026-12-21): the ripple that opens the forest the first time in a
//  workout, and the mountain button's switch.
//
//  Compiled into the watch app, which draws by it, and the iPhone app, whose tests run it. Pure values.
//

import CoreGraphics
import Foundation
#if os(iOS)
import WorldMapStore
#endif

/// The rules of the topographic map.
nonisolated enum WatchTopoRules {
    /// How far off the map's edge the person may be before the streets and the forest come back, in metres: a position
    /// wanders by less, so the map doesn't change back and forth along the edge.
    static let edgeMetres = 50.0

    /// Whether the topographic map shows with the person at `here`: where the ground under them has one. Without a cut, or
    /// past its edge, the map is the one without it. `wasShown` keeps it for a few steps past the edge.
    static func shows(_ cut: WatchTopoCut?, at here: GeoPoint, wasShown: Bool) -> Bool {
        guard let cut else { return false }
        if cut.ground(at: here).hasMap { return true }
        guard wasShown else { return false }
        return [(1.0, 0.0), (0, 1), (-1, 0), (0, -1), (0.7, 0.7), (-0.7, 0.7), (-0.7, -0.7), (0.7, -0.7)].contains { east, north in
            cut.ground(at: here.offset(east: east * edgeMetres, north: north * edgeMetres)).hasMap
        }
    }

    /// Whether the topographic map stands in for the streets and the forest. `isReady` is that there is a picture of the
    /// ground under the person. Outside a workout that is all it takes. In a workout it first reveals itself
    /// (``reveals(isReady:isWorkout:isInSight:_:)``), then stays until the workout ends, unless the mountain button is off.
    static func stands(isReady: Bool, isWorkout: Bool, _ choice: WatchTopoChoice) -> Bool {
        guard isReady else { return false }
        return !isWorkout || (choice.isRevealed && !choice.isOff)
    }

    /// Whether the map is to reveal itself now (pick O): once in a workout, and only while somebody can see it, so with the
    /// wrist down or another page in front it waits.
    static func reveals(isReady: Bool, isWorkout: Bool, isInSight: Bool, _ choice: WatchTopoChoice) -> Bool {
        isReady && isWorkout && isInSight && !choice.isRevealed && !choice.isOff
    }

    /// Whether the mountain button stands on the left edge (pick Q): in a workout whose ground here has a topographic map.
    static func hasButton(isHere: Bool, isWorkout: Bool) -> Bool { isHere && isWorkout }

    /// How long a switch of the map fades, and the reveal with Reduce Motion on, in seconds.
    static let fadeSeconds = 0.25
    static let calmSeconds = 0.6

    /// The credit under the name (pick 13): OpenStreetMap's, and who measured the heights. Names, never localized.
    static func credit(for sources: Set<WatchTopoHeightSource>) -> String {
        var names = [WatchMapRules.credit]
        if sources.contains(.usgs3DEP) { names.append("USGS") }
        if sources.contains(.copernicus30) || sources.contains(.copernicus90) { names.append("Copernicus") }
        return names.joined(separator: " · ")
    }

    /// Whether a way of `kind` shows at `zoom`: at the widest step sidewalks and town streets go (pick 7). A hiking route's
    /// own line shows always.
    static func shows(_ kind: WatchTopoKind, at zoom: WatchMapZoom) -> Bool {
        zoom != .far || (kind != .footway && kind != .townStreet)
    }

    /// The lines a way is drawn with. A hiking route is one plum line however many routes follow it (pick 6), with the
    /// trail's dashes on it.
    static func strokes(of kind: WatchTopoKind, isRoute: Bool, at zoom: WatchMapZoom) -> [WatchTopoStroke] {
        guard shows(kind, at: zoom) else { return isRoute ? [.route] : [] }
        let own: WatchTopoStroke? = switch kind {
        case .trail: isRoute ? .routeDashes : .trail
        case .track: isRoute ? .routeDashes : .track
        case .footway: isRoute ? .routeDashes : .footway
        case .mainRoad: .mainRoad
        case .minorRoad: .minorRoad
        case .townStreet: .townStreet
        default: nil
        }
        return (isRoute ? [.route] : []) + [own].compactMap(\.self)
    }

    /// The route a trail that several follow is called by (pick 6): the one whose network reaches farthest, then one with a
    /// sign, then one that isn't named as a stage of another, then the shortest name. A place in `routes`; nil when none of
    /// `marks` has a name or a sign.
    static func first(of marks: [Int], in routes: [WatchTopoRoute]) -> Int? {
        let named = marks.filter { routes.indices.contains($0) && !(routes[$0].name.isEmpty && routes[$0].sign.isEmpty) }
        let rank = { (mark: Int) -> [Int] in
            let route = routes[mark]
            return [-Int(route.network.rawValue), route.sign.isEmpty ? 1 : 0, route.name.contains(" - ") ? 1 : 0, route.name.count, mark]
        }
        return named.min { rank($0).lexicographicallyPrecedes(rank($1)) }
    }

    /// What is drawn first when a picture would hold too much: the least number goes in first.
    static func importance(of way: WatchTopoWay) -> Int {
        if !way.routes.isEmpty { return 0 }
        return switch way.kind {
        case .trail: 1
        case .track: 2
        case .mainRoad: 3
        case .minorRoad: 4
        case .footway: 5
        default: 6
        }
    }
    /// How many numbers ``importance(of:)`` gives.
    static let importances = 7
}

/// A kind of line on the topographic map.
nonisolated enum WatchTopoStroke: Hashable, Sendable, CaseIterable {
    case contour, boldContour, stream, river, townStreet, minorRoad, mainRoad, route, track, footway, trail, routeDashes, parkEdge
}

/// How a line is drawn, in points.
nonisolated struct WatchTopoPen: Hashable, Sendable {
    let colour: UInt32
    let width: Double
    /// Drawn and left out in turn; empty for a whole line.
    var dashes: [Double] = []
    var opacity = 1.0
}

/// The map's colours, from the approved drawings.
nonisolated enum WatchTopoInk {
    /// Ground with a map, and ground without one with its slanted lines (pick 14).
    static let ground: UInt32 = 0xF3EEDF
    static let plain: UInt32 = 0xEDE6D3
    static let slant: UInt32 = 0xD9CFB8
    static let woods: UInt32 = 0xDDE8C9
    static let water: UInt32 = 0xA9CDE6
    static let stream: UInt32 = 0x5E9ACB
    static let contour: UInt32 = 0xD2B48E
    static let boldContour: UInt32 = 0xB8865A
    static let road: UInt32 = 0xFFFFFF
    static let roadEdge: UInt32 = 0xCFC6B4
    static let trail: UInt32 = 0x5A3A22
    static let track: UInt32 = 0x9C8468
    static let footway: UInt32 = 0xA08C74
    /// The one plum of every hiking route (pick 4).
    static let route: UInt32 = 0xA8326B
    static let park: UInt32 = 0x3E7D3A
    static let cream: UInt32 = 0xFFF6E0
    static let bark: UInt32 = 0x3B2416
    static let white: UInt32 = 0xFFFFFF

    /// The slanted lines where there is no map: how far apart along the picture's top, and how wide, in points.
    static let slantEvery = 9.0
    static let slantWidth = 1.0

    /// Every line of the map at `zoom`, the lowest first. A road's edge lies under every road, so crossings stay open.
    static func layers(at zoom: WatchMapZoom) -> [(stroke: WatchTopoStroke, pen: WatchTopoPen)] {
        let isFar = zoom == .far
        let (roads, routes, trails) = switch zoom {
        case .near: (1.2, 4.2, 1.8)
        case .middle: (0.8, 3.0, 1.2)
        case .far: (0.6, 2.2, 0.8)
        }
        let widths: [(WatchTopoStroke, Double)] = [(.townStreet, 2.0 * roads), (.minorRoad, 2.6 * roads), (.mainRoad, 3.4 * roads)]
        return [(.contour, WatchTopoPen(colour: contour, width: 0.8)), (.boldContour, WatchTopoPen(colour: boldContour, width: 1.3)),
                (.stream, WatchTopoPen(colour: stream, width: isFar ? 0.9 : 1.4)), (.river, WatchTopoPen(colour: stream, width: isFar ? 1.6 : 2.4))]
            + widths.map { ($0.0, WatchTopoPen(colour: roadEdge, width: $0.1 + 1)) } + widths.map { ($0.0, WatchTopoPen(colour: road, width: $0.1)) }
            + [(.route, WatchTopoPen(colour: route, width: routes)),
               (.track, WatchTopoPen(colour: track, width: trails * 1.05, dashes: [7, 2])),
               (.footway, WatchTopoPen(colour: footway, width: trails * 0.75, dashes: [1.6, 1.6])),
               (.trail, WatchTopoPen(colour: trail, width: trails, dashes: isFar ? [2.4, 1.6] : [3.6, 2.2])),
               (.routeDashes, WatchTopoPen(colour: cream, width: trails * 0.55, dashes: [3.2, 2.2])),
               // The soft band tells a park's edge from the green line somebody walked (pick 8).
               (.parkEdge, WatchTopoPen(colour: park, width: 7, opacity: 60.0 / 255)), (.parkEdge, WatchTopoPen(colour: park, width: 1.5))]
    }
}

/// What the person and the workout made of the topographic map (picks O and Q). It lasts for one workout: the next one
/// reveals the map again, switched on.
nonisolated struct WatchTopoChoice: Hashable, Sendable {
    /// Whether the map revealed itself in this workout. The ripple plays once.
    private(set) var isRevealed = false
    /// Whether the mountain button is off. Off stays off until it is tapped again.
    private(set) var isOff = false

    /// The map revealed itself.
    mutating func reveal() { isRevealed = true }

    /// A tap on the mountain button. A switch is a quick fade, so the ripple doesn't play after one.
    mutating func flip() {
        isOff.toggle()
        isRevealed = true
    }
}

/// One change of the map in sight between the forest's and the topographic one. It is drawn by the clock, not by an
/// animation of the system's: how much of each map shows is worked out for the moment a frame is drawn.
nonisolated struct WatchTopoChange: Hashable, Sendable {
    /// How it looks.
    enum Kind: Hashable, Sendable {
        /// The forest ripples open from Sprout outward (pick O): the first time in a workout.
        case ripple
        /// The same moment with Reduce Motion on: a fade.
        case calm
        /// A quick fade: the mountain button, the first screen, the map's edge.
        case fade
    }

    let kind: Kind
    /// Whether the topographic map comes; else it goes, and the forest comes back.
    let isComing: Bool
    /// When it began.
    let start: Date

    /// How long it takes, in seconds.
    var seconds: Double {
        switch kind {
        case .ripple: WatchTopoRipple.seconds
        case .calm: WatchTopoRules.calmSeconds
        case .fade: WatchTopoRules.fadeSeconds
        }
    }

    /// Whether the forest opens hex by hex; else the two maps fade into each other.
    var isRipple: Bool { kind == .ripple && isComing }

    /// How far through it is at `now`: 0 to 1.
    func progress(at now: Date) -> Double {
        let through = now.timeIntervalSince(start) / seconds
        return through.isFinite ? min(1, max(0, through)) : 1
    }

    /// How much of the topographic map shows at `now` in a fade, 0 to 1, slow at both ends. The forest shows the rest.
    func amount(at now: Date) -> Double {
        let through = progress(at: now), eased = through * through * (3 - 2 * through)
        return isComing ? eased : 1 - eased
    }

    /// How much of the names shows at `now`: with the ground in a fade, and once the ripple is nearly out.
    func names(at now: Date) -> Double {
        isRipple ? min(1, max(0, (progress(at: now) - Self.namesFrom) / (1 - Self.namesFrom))) : amount(at: now)
    }
    /// How far through the ripple the names begin to show.
    static let namesFrom = 0.85
}

/// One moment of the ripple that opens the forest (pick O): a front runs from Sprout to the screen's farthest corner, and
/// behind it each hex shrinks a little and fades, the nearest first, while the ground comes in under it.
nonisolated struct WatchTopoRipple: Hashable, Sendable {
    /// How much of it has played, 0 to 1.
    let progress: Double
    /// From the middle of the screen to past its farthest corner, in points: as far as a hex that shows there has its
    /// middle.
    let reach: Double

    /// How long it plays, in seconds.
    static let seconds = 2.0
    /// How wide the stretch is in which a hex goes, as a share of ``reach``.
    static let band = 0.35
    /// How much smaller a hex is when it has faded away.
    static let shrink = 0.45
    /// How many looks a fading hex has: each is one fill.
    static let steps = 6
    /// A hex smaller than this from its middle to a corner, in points, is too small to tell apart: the forest then fades as
    /// a ring. And the most rows or columns of hexes looked at on one screen.
    static let smallest = 3.0
    static let mostAcross = 160

    /// The moment `progress` of the way through, on `camera`'s screen.
    init(progress: Double, on camera: WatchMapCamera) {
        self.progress = progress.isFinite ? min(1, max(0, progress)) : 1
        let corner = (camera.width * camera.width + camera.height * camera.height).squareRoot() / 2
        reach = max(1, corner + 2 * min(Self.hex(on: camera), corner))
    }

    /// A hex on `camera`'s screen, from its middle to a corner, in points.
    static func hex(on camera: WatchMapCamera) -> Double { MercatorHexGrid.radius * camera.perUnit }

    /// How far out the front is, in points. At the end it is past the farthest corner by the band's width.
    var front: Double { progress * (1 + Self.band) * reach }
    /// The band's width in points.
    var width: Double { Self.band * reach }

    /// How far gone the forest is `distance` points from Sprout: 0 whole, 1 gone.
    func gone(at distance: Double) -> Double {
        min(1, max(0, (front - distance) / width))
    }

    /// The ground under the forest: all there within `whole` points of Sprout, none past `none`. It comes in twice as fast
    /// as a hex goes, so the contours are there behind a hex half gone.
    var ground: (whole: Double, none: Double) {
        (max(0, front - width / 2), max(1, front))
    }

    /// One fill of the forest's mask.
    struct Part {
        let path: CGPath
        let opacity: Double
        /// Filled by the even-odd rule: the screen with a round hole in it.
        var hasHole = false
    }

    /// What is left of the forest on `camera`'s screen, as the fills of a mask: the screen past the front, whole hexes along
    /// it, and behind it hexes smaller and fainter by steps. Nil when the hexes are too small to tell apart:
    /// ``ring`` is the mask then.
    func forest(on camera: WatchMapCamera) -> [Part]? {
        let scale = NatureFogScale(radius: Self.hex(on: camera), reduced: true)
        let row = scale.radius * 1.5, across = scale.hexWidth
        guard scale.radius >= Self.smallest, camera.height / row < Double(Self.mostAcross),
              camera.width / across < Double(Self.mostAcross) else { return nil }
        // The grid's own points, as the forest's painter counts them.
        let left = camera.minX * scale.pointsPerUnit - scale.radius, top = camera.minY * scale.pointsPerUnit - scale.radius
        let right = left + camera.width + 2 * scale.radius, bottom = top + camera.height + 2 * scale.radius
        let middle = CGPoint(x: camera.width / 2, y: camera.height / 2)
        let paths = (0...Self.steps).map { _ in CGMutablePath() }
        // Past this nothing has begun, and the screen's own fill does.
        let outer = front + 2 * scale.radius
        for r in Int((top / row).rounded(.up))...Int((bottom / row).rounded(.down)) {
            let shift = Double(r) / 2
            for q in Int((left / across - shift).rounded(.up))...Int((right / across - shift).rounded(.down)) {
                let centre = scale.centre(of: HexCell(q: q, r: r))
                let spot = CGPoint(x: centre.x - left - scale.radius, y: centre.y - top - scale.radius)
                let distance = hypot(spot.x - middle.x, spot.y - middle.y)
                guard distance <= outer else { continue }
                let gone = gone(at: distance)
                guard gone < 1 else { continue }
                // Step 0 is a whole hex, a little larger so no seam shows between two of them.
                let step = gone <= 0 ? 0 : min(Self.steps, 1 + Int(gone * Double(Self.steps)))
                paths[step].addLines(between: (0..<6).map { NatureFogGrower.corner(spot, scale.radius * Self.size(at: step), $0) })
                paths[step].closeSubpath()
            }
        }
        var parts = paths.enumerated().filter { !$0.element.isEmpty }.map { Part(path: $0.element, opacity: Self.opacity(at: $0.offset)) }
        if front + scale.radius < reach {
            let screen = CGMutablePath()
            screen.addRect(CGRect(x: 0, y: 0, width: camera.width, height: camera.height))
            let hole = front + scale.radius
            screen.addEllipse(in: CGRect(x: middle.x - hole, y: middle.y - hole, width: 2 * hole, height: 2 * hole))
            parts.append(Part(path: screen, opacity: 1, hasHole: true))
        }
        return parts
    }

    /// The forest where its hexes are too small to tell apart: none of it within `none` points of Sprout, all of it past
    /// `whole`.
    var ring: (none: Double, whole: Double) {
        (max(0, front - width), max(1, front))
    }

    /// How large a hex of `step` is drawn, of its own size, and how much of it shows.
    static func size(at step: Int) -> Double {
        step <= 0 ? 1.03 : 1 - shrink * (Double(step) - 0.5) / Double(steps)
    }
    static func opacity(at step: Int) -> Double {
        step <= 0 ? 1 : max(0, 1 - (Double(step) - 0.5) / Double(steps))
    }
}
