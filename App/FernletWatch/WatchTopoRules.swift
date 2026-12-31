//
//  WatchTopoRules.swift
//  Fernlet
//
//  What the Apple Watch's topographic map shows and how it is drawn (watch plan step 10c, build step 8), as in the drawings
//  the owner approved on 2026-12-29 (step 6, picks 1 to 14): when it stands in for the streets and the forest, what each zoom
//  step leaves out, every line's colour, width and dashes, which hiking route a shared trail is called by, and the credit.
//
//  Compiled into the watch app, which draws by it, and the iPhone app, whose tests run it. Pure values.
//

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
