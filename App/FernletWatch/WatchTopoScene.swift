//
//  WatchTopoScene.swift
//  Fernlet
//
//  One picture of the Apple Watch's topographic map before it is drawn (watch plan step 10c, build step 8): what of a cut is
//  near enough to show, as points on the picture. A cut holds up to 73,000 pieces and 165,000 points; a scene holds what a
//  picture shows of them, within a limit, the least important left out first.
//
//  Compiled into the watch app, which makes scenes off the main thread, and the iPhone app, whose tests run it. Pure values.
//

import CoreGraphics
import Foundation
#if os(iOS)
import WorldMapStore
#endif

/// Everything on one picture of the map, in points from its top left corner.
nonisolated struct WatchTopoScene: Sendable {
    /// What a scene is made for, beside the cut and the ground it covers.
    struct Look: Hashable, Sendable {
        let zoom: WatchMapZoom
        /// Whether heights are in feet.
        let imperial: Bool
        /// The language numbers are written in.
        let locale: Locale
    }

    /// Where the ground has a map.
    let paper: [CGRect]
    /// Woods and water: the outline and any holes of each, for the even-odd rule.
    private(set) var woods: [[[CGPoint]]] = []
    private(set) var water: [[[CGPoint]]] = []
    private(set) var lines: [WatchTopoStroke: [[CGPoint]]] = [:]
    /// What may be written on it.
    private(set) var words = WatchTopoWords()

    /// The most points of lines, and of outlines, on one picture. The densest town at the widest step takes fewer.
    static let maxPoints = 40_000

    /// What `contents` shows over `frame`; nil where the frame has no size.
    init?(_ contents: WatchTopoContents, over frame: WatchForestFrame, look: Look) {
        guard let plane = WatchTopoPlane(box: contents.box, frame: frame) else { return nil }
        let reach = plane.reach
        paper = contents.patches.filter(\.ground.hasMap).compactMap { plane.rect(of: $0.frame) }
        guard !paper.isEmpty else { return }
        addContours(contents, on: plane, look)
        var left = Self.maxPoints
        addLines(contents.lines, on: plane, reach, look, left: &left)
        addWays(contents, on: plane, reach, look, left: &left)
        addAreas(contents.areas, on: plane, reach)
        addPeaks(contents.peaks, on: plane, reach, look)
        words.sort(at: look.zoom)
    }

    /// The scene once it is drawn: what names are placed by, without the lines and outlines.
    var withoutLines: WatchTopoScene {
        var scene = self
        (scene.woods, scene.water, scene.lines) = ([], [], [:])
        return scene
    }

    /// How many points its lines have.
    var pointCount: Int { lines.values.reduce(0) { $0 + $1.reduce(0) { $0 + $1.count } } }

    private mutating func addContours(_ contents: WatchTopoContents, on plane: WatchTopoPlane, _ look: Look) {
        let interval = WatchTopoInterval(zoom: look.zoom, imperial: look.imperial)
        guard let grid = WatchTopoGrid(contents, under: plane.reach, scale: WatchTopoInterval.perMetre(imperial: look.imperial)) else { return }
        for contour in WatchTopoContours.lines(of: grid, on: plane, every: interval) {
            lines[contour.isBold ? .boldContour : .contour, default: []].append(contour.points)
            // Numbers on the bold lines, but not at the widest step (pick 3).
            if contour.isBold, look.zoom != .far {
                words.add(contour.level.formatted(.number.locale(look.locale)), .height, along: [contour.points])
            }
        }
    }

    /// Rivers and the edges of parks, then streams.
    private mutating func addLines(_ features: [WatchTopoLine], on plane: WatchTopoPlane, _ reach: WatchTopoFrame, _ look: Look, left: inout Int) {
        let isStream = { (line: WatchTopoLine) in line.kind == .stream }
        for line in features.filter({ !isStream($0) }) + features.filter(isStream) {
            guard left > 0 else { return }
            guard reach.touches(line.points) else { continue }
            let runs = plane.runs(line.points), isPark = line.kind == .parkEdge || line.kind == .nationalParkEdge
            left -= runs.reduce(0) { $0 + $1.count }
            lines[isPark ? .parkEdge : line.kind == .river ? .river : .stream, default: []] += runs
            // A park's name in capitals, at the two wider steps (pick 9).
            if isPark, look.zoom != .near, let name = line.name {
                words.add(name.uppercased(with: look.locale), .park, along: runs, rank: line.kind == .nationalParkEdge ? 1 : 0)
            }
        }
    }

    /// Trails, roads and streets, the most important first.
    private mutating func addWays(_ contents: WatchTopoContents, on plane: WatchTopoPlane, _ reach: WatchTopoFrame, _ look: Look, left: inout Int) {
        var near = [[Int]](repeating: [], count: WatchTopoRules.importances)
        for (index, way) in contents.ways.enumerated() where !way.routes.isEmpty || WatchTopoRules.shows(way.kind, at: look.zoom) {
            if reach.touches(way.points) { near[WatchTopoRules.importance(of: way)].append(index) }
        }
        for index in near.joined() {
            guard left > 0 else { return }
            let way = contents.ways[index], runs = plane.runs(way.points)
            guard !runs.isEmpty else { continue }
            left -= runs.reduce(0) { $0 + $1.count }
            for stroke in WatchTopoRules.strokes(of: way.kind, isRoute: !way.routes.isEmpty, at: look.zoom) { lines[stroke, default: []] += runs }
            name(way, runs, contents.routes, look)
        }
    }

    /// Notes what `way` may be called: its route's sign at every step, else the route's name, or its own when no route names
    /// it, at the two closer ones (pick 5). Pieces with the same words share one label.
    private mutating func name(_ way: WatchTopoWay, _ runs: [[CGPoint]], _ routes: [WatchTopoRoute], _ look: Look) {
        if let first = WatchTopoRules.first(of: way.routes, in: routes) {
            let route = routes[first], rank = Int(route.network.rawValue)
            if !route.sign.isEmpty {
                words.add(route.sign, .sign, along: runs, rank: rank)
            } else if look.zoom != .far {
                words.add(route.name, .route, along: runs, rank: rank)
            }
        } else if look.zoom != .far, way.kind == .trail || way.kind == .track, let name = way.name {
            words.add(name, .trail, along: runs)
        }
    }

    private mutating func addAreas(_ areas: [WatchTopoArea], on plane: WatchTopoPlane, _ reach: WatchTopoFrame) {
        var left = Self.maxPoints
        for kind in [WatchTopoKind.water, .woods] {
            for area in areas where area.kind == kind {
                guard left > 0 else { return }
                guard let outline = area.rings.first, reach.touches(outline), let first = plane.ring(outline) else { continue }
                let rings = [first] + area.rings.dropFirst().compactMap(plane.ring)
                left -= rings.reduce(0) { $0 + $1.count }
                if kind == .water { water.append(rings) } else { woods.append(rings) }
            }
        }
    }

    /// Peaks with their name and height (pick 11).
    private mutating func addPeaks(_ peaks: [WatchTopoPeak], on plane: WatchTopoPlane, _ reach: WatchTopoFrame, _ look: Look) {
        for peak in peaks where reach.touches([peak.place]) {
            words.peaks.append(WatchTopoWords.Peak(spot: plane.spot(peak.place), metres: peak.metres ?? .min, text: peak.name.map { name in
                guard let metres = peak.metres else { return name }
                return name + " " + Self.height(metres: metres, look)
            }))
        }
    }

    /// "2,427 m" or "7,963 ft", as the person's language writes it.
    static func height(metres: Int, _ look: Look) -> String {
        let height = Measurement(value: Double(metres), unit: UnitLength.meters).converted(to: look.imperial ? .feet : .meters)
        return height.formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                             numberFormatStyle: .number.precision(.fractionLength(0))).locale(look.locale))
    }
}
