import Foundation
import WorldMapStore

/// Cuts the ground round a workout from the downloaded topographic squares, for the Apple Watch (watch plan step 10c, build
/// step 7). Pure, so it runs off the main actor and is tested without a store.
///
/// **How much.** ``reach`` to each side of the place the watch named. A corner is then under 10 km away, so a cut never
/// touches a square the iPhone hasn't asked for already (``MapStoreTopoKeeper/neighbourMetres``), and the watch, which draws
/// 2 km across, has kilometres left when it loses its iPhone.
///
/// **What.** Everything in the squares over that ground, unchanged: heights at each cell's own tier, and every line, cut at
/// the edge. Beside a square that isn't here the ground says so (``WatchTopoPatch/Ground``).
///
/// **Too large.** Over ``WatchTopoCut/maxBytes`` it leaves things out in ``WatchTopoOmission``'s order, then reaches less far.
nonisolated enum WatchTopoCutter {
    /// How far a cut reaches to each side, in metres.
    static let reach = 7_000.0
    /// How far one reaches that is too large even without its woods, tried in turn.
    static let shorterReaches = [5_000.0, 3_500, 2_000]

    /// What one try leaves out.
    private struct Attempt {
        let reach: Double
        let omission: WatchTopoOmission
    }

    /// Every try, in turn.
    private static var attempts: [Attempt] {
        WatchTopoOmission.allCases.map { Attempt(reach: reach, omission: $0) } + shorterReaches.map { Attempt(reach: $0, omission: .woods) }
    }

    /// The squares a cut round `point` touches; none for no place on the map.
    static func squares(around point: GeoPoint) -> Set<MapStoreSquare> {
        guard let box = box(around: point, reach: reach) else { return [] }
        return Set(box.cells.map { square(ofCell: $0) })
    }

    /// The cut round `point` from `squares`, those that are here; the ones in `coming` are still to be downloaded. Nil when
    /// there is no ground to draw at all, or no place. Bounded: the seven ``attempts``.
    static func cut(around point: GeoPoint, from squares: [MapStoreSquare: WorldTopoSquare], coming: Set<MapStoreSquare>,
                    maxBytes: Int = WatchTopoCut.maxBytes) -> WatchTopoCut? {
        for attempt in attempts {
            guard !Task.isCancelled, let box = box(around: point, reach: attempt.reach) else { return nil }
            var gathering = Gathering(box: box, omission: attempt.omission, squares: squares, coming: coming)
            guard let contents = gathering.contents(around: point, reach: attempt.reach) else { return nil }
            guard let cut = WatchTopoCut(contents) else { return nil }
            if cut.data.count <= maxBytes { return cut }
        }
        return nil
    }

    /// The whole blocks within `reach` metres north, south, east and west of `point`: at least the one it is in, and half a
    /// degree to each side at most, which is less than `reach` past 82 degrees north.
    static func box(around point: GeoPoint, reach: Double) -> WatchTopoBox? {
        guard point.isValid else { return nil }
        let blocks = { (middle: Double, half: Double) -> Range<Int> in
            let own = Int((middle * 100).rounded(.down))
            let first = min(Int(((middle - half) * 100).rounded(.up)), own), end = max(Int(((middle + half) * 100).rounded(.down)), own + 1)
            return first..<end
        }
        let tall = blocks(point.latitude, reach / GeoPoint.metresPerDegree).clamped(to: -9_000..<9_000)
        let wide = blocks(point.longitude, min(reach / max(point.metresPerDegreeLongitude, 1), 0.49))
        let west = (wide.lowerBound + 18_000 + 36_000) % 36_000 - 18_000
        return WatchTopoBox(south: tall.lowerBound, west: west, rows: tall.count, columns: wide.count)
    }

    /// The square a cell of 0.1 degree is in, by its corner in tenths of a degree.
    static func square(ofCell cell: (south: Int, west: Int)) -> MapStoreSquare {
        let degree = { (tenths: Int) -> Int in Int((Double(tenths) / 10).rounded(.down)) }
        return MapStoreSquare.topo(south: degree(cell.south), west: degree(cell.west))
    }

    /// The number of a cell in its square: row by row from the north-west.
    static func number(ofCell cell: (south: Int, west: Int)) -> Int {
        let within = { (value: Int) in (value % 10 + 10) % 10 }
        return (9 - within(cell.south)) * 10 + within(cell.west)
    }
}

/// What a cut has gathered so far, cell by cell.
private nonisolated struct Gathering {
    let box: WatchTopoBox
    let omission: WatchTopoOmission
    let squares: [MapStoreSquare: WorldTopoSquare]
    let coming: Set<MapStoreSquare>

    private var patches: [WatchTopoPatch] = []
    private var sources: Set<WatchTopoHeightSource> = []
    private var routes: [WatchTopoRoute] = []
    private var routeNumbers: [WatchTopoRoute: Int] = [:]
    private var ways: [WatchTopoWay] = []
    private var lines: [WatchTopoLine] = []
    private var areas: [WatchTopoArea] = []
    private var peaks: [WatchTopoPeak] = []

    init(box: WatchTopoBox, omission: WatchTopoOmission, squares: [MapStoreSquare: WorldTopoSquare], coming: Set<MapStoreSquare>) {
        (self.box, self.omission, self.squares, self.coming) = (box, omission, squares, coming)
    }

    /// Everything over the box; nil when no cell of it has a map. Bounded: the box's cells.
    mutating func contents(around point: GeoPoint, reach: Double) -> WatchTopoContents? {
        for cell in box.cells {
            guard let patch = patch(over: cell) else { return nil }
            patches.append(patch)
        }
        guard patches.contains(where: \.ground.hasMap) else { return nil }
        // A sort that keeps the order within a kind, so the same squares always give the same bytes.
        let sorted = { (kinds: [WatchTopoKind]) in kinds.indices.sorted { (kinds[$0], $0) < (kinds[$1], $1) } }
        return WatchTopoContents(box: box, middle: middle(point), reach: Int(reach), omission: omission, sources: sources, lacks: lacks,
                                 patches: patches, routes: routes, ways: sorted(ways.map(\.kind)).map { ways[$0] },
                                 lines: sorted(lines.map(\.kind)).map { lines[$0] }, areas: sorted(areas.map(\.kind)).map { areas[$0] },
                                 peaks: peaks)
    }

    private func middle(_ point: GeoPoint) -> WatchTopoPoint {
        let west = Double(box.west) / 100, turned = point.longitude < west ? point.longitude + 360 : point.longitude
        let step = { (degrees: Double, end: Int) in min(max(Int((degrees * WatchTopoBox.stepsPerDegree).rounded()), 0), end) }
        return WatchTopoPoint(east: step(turned - west, box.width), north: step(point.latitude - Double(box.south) / 100, box.height))
    }

    /// The squares still to come that the box touches, in order.
    private var lacks: [WatchTopoCorner] {
        Set(box.cells.map { WatchTopoCutter.square(ofCell: $0) }).intersection(coming).subtracting(squares.keys).map(WatchTopoCorner.init)
            .sorted { ($0.south, $0.west) < ($1.south, $1.west) }
    }

    /// The ground of `cell`, whose features are gathered on the way. A cell whose heights are damaged has no map.
    private mutating func patch(over cell: (south: Int, west: Int)) -> WatchTopoPatch? {
        let place = WatchTopoCutter.square(ofCell: cell), number = WatchTopoCutter.number(ofCell: cell), frame = box.frame(ofCell: cell)
        guard let square = squares[place] else {
            return WatchTopoPatch(ground: coming.contains(place) ? .notHere : .noMap, frame: frame, metres: [])
        }
        guard let ground = WatchTopoPatch.Ground(square.tier(ofCell: number)), let heights = square.heights(inCell: number) else {
            return WatchTopoPatch(ground: .noMap, frame: frame, metres: [])
        }
        if let source = WatchTopoHeightSource(rawValue: square.heightSource.rawValue) { sources.insert(source) }
        if let features = square.mapLines(inCell: number) {
            gather(features, routes: square.routes() ?? [], origin: box.origin(ofCell: cell))
        }
        return WatchTopoPatch(ground: ground, frame: frame, metres: Self.part(of: heights, ground, frame, origin: box.origin(ofCell: cell)))
    }

    /// The heights of a cell that lie in `frame`. Bounded: the cell's rows.
    private static func part(of heights: WorldTopoHeights, _ ground: WatchTopoPatch.Ground, _ frame: WatchTopoFrame,
                             origin: (east: Int, north: Int)) -> [Int16] {
        let size = WatchTopoPatch.size(of: ground, over: frame), perBlock = ground.heightsPerBlock
        let top = (origin.north + WorldTopoMapLines.Point.stepsPerCell - frame.north) / WatchTopoBox.stepsPerBlock * perBlock
        let left = (frame.west - origin.east) / WatchTopoBox.stepsPerBlock * perBlock
        return (top..<(top + size.rows)).flatMap { row in
            heights.metres[(row * heights.side + left)..<(row * heights.side + left + size.columns)]
        }
    }

    /// Adds a cell's features that lie in the box, cut at its edge. Bounded: the cell's features.
    private mutating func gather(_ features: WorldTopoMapLines, routes: [WorldTopoRoute], origin: (east: Int, north: Int)) {
        let place = { (point: WorldTopoMapLines.Point) in WatchTopoPoint(east: origin.east + Int(point.east), north: origin.north + Int(point.north)) }
        let clip = WatchTopoClip(width: box.width, height: box.height)
        for way in features.ways {
            guard let kind = WatchTopoKind(rawValue: way.kind.rawValue), omission.keeps(kind, isRoute: !way.routes.isEmpty) else { continue }
            let pieces = clip.pieces(of: way.points.map(place))
            guard !pieces.isEmpty else { continue }
            let marks = Set(way.routes.filter(routes.indices.contains).map { mark(routes[$0]) }).sorted()
            ways += pieces.map { WatchTopoWay(kind: kind, name: way.name, routes: marks, points: $0) }
        }
        for line in features.lines {
            guard let kind = WatchTopoKind(rawValue: line.kind.rawValue) else { continue }
            lines += clip.pieces(of: line.points.map(place)).map { WatchTopoLine(kind: kind, name: line.name, points: $0) }
        }
        for area in features.areas {
            guard let kind = WatchTopoKind(rawValue: area.kind.rawValue), omission.keeps(kind, isRoute: false),
                  let outline = area.rings.first.flatMap({ clip.ring($0.map(place)) }) else { continue }
            let holes = area.rings.dropFirst().compactMap { clip.ring($0.map(place)) }
            areas.append(WatchTopoArea(kind: kind, name: area.name, rings: [outline] + holes))
        }
        for peak in features.peaks where clip.holds(place(peak.place)) {
            peaks.append(WatchTopoPeak(name: peak.name, metres: peak.metres, place: place(peak.place)))
        }
    }

    /// The number of `route` in the cut's one list: squares number their own, and a long route is several records in one.
    private mutating func mark(_ route: WorldTopoRoute) -> Int {
        let route = WatchTopoRoute(name: route.name, sign: route.sign, network: .init(rawValue: route.network.rawValue) ?? .unknown)
        if let known = routeNumbers[route] { return known }
        routes.append(route)
        routeNumbers[route] = routes.count - 1
        return routes.count - 1
    }
}

nonisolated extension WatchTopoCorner {
    /// The corner of a topographic square.
    init(_ square: MapStoreSquare) {
        self.init(south: square.south / MapStoreSquare.topoSide, west: square.west / MapStoreSquare.topoSide)
    }
}

nonisolated extension WatchTopoPatch.Ground {
    /// The ground of a cell of `tier`; nil for one without a map.
    init?(_ tier: WorldTopoSquare.Tier) {
        switch tier {
        case .none: return nil
        case .small: self = .small
        case .full: self = .full
        }
    }
}

/// Cuts lines and rings at the edge of a cut. A point inside stays exactly where it is; only a crossing is worked out, to the
/// nearest step.
nonisolated struct WatchTopoClip {
    /// The far corner; the near one is 0, 0.
    let width: Int
    let height: Int

    /// Whether `point` is inside, the edge included.
    func holds(_ point: WatchTopoPoint) -> Bool {
        (0...width).contains(point.east) && (0...height).contains(point.north)
    }

    /// The parts of `line` inside, each two points or more. Bounded: the line's points.
    func pieces(of line: [WatchTopoPoint]) -> [[WatchTopoPoint]] {
        if line.allSatisfy(holds) { return line.count >= 2 ? [line] : [] }
        var pieces: [[WatchTopoPoint]] = [], piece: [WatchTopoPoint] = []
        for (from, to) in zip(line, line.dropFirst()) {
            guard let part = part(from: from, to: to) else { continue }
            if piece.last != part.from {
                if piece.count >= 2 { pieces.append(piece) }
                piece = [part.from]
            }
            if part.to != part.from { piece.append(part.to) }
        }
        return piece.count >= 2 ? pieces + [piece] : pieces
    }

    /// The part of the step from `from` to `to` that is inside (Liang and Barsky); nil when none is.
    private func part(from: WatchTopoPoint, to: WatchTopoPoint) -> (from: WatchTopoPoint, to: WatchTopoPoint)? {
        let east = Double(to.east - from.east), north = Double(to.north - from.north)
        var start = 0.0, end = 1.0
        for (step, room) in [(-east, from.east), (east, width - from.east), (-north, from.north), (north, height - from.north)] {
            if step == 0 {
                if room < 0 { return nil }
            } else if step < 0 {
                start = max(start, Double(room) / step)
            } else {
                end = min(end, Double(room) / step)
            }
        }
        guard start <= end else { return nil }
        let at = { (share: Double) in
            WatchTopoPoint(east: min(max(from.east + Int((east * share).rounded()), 0), width),
                           north: min(max(from.north + Int((north * share).rounded()), 0), height))
        }
        return (start == 0 ? from : at(start), end == 1 ? to : at(end))
    }

    /// The part of `ring` inside, running along the edge where it was cut (Sutherland and Hodgman); nil when nothing of it is.
    func ring(_ ring: [WatchTopoPoint]) -> [WatchTopoPoint]? {
        guard !ring.allSatisfy(holds) else { return ring }
        let sides: [(room: (WatchTopoPoint) -> Int, limit: (WatchTopoPoint) -> WatchTopoPoint)] = [
            ({ $0.east }, { WatchTopoPoint(east: 0, north: $0.north) }),
            ({ width - $0.east }, { WatchTopoPoint(east: width, north: $0.north) }),
            ({ $0.north }, { WatchTopoPoint(east: $0.east, north: 0) }),
            ({ height - $0.north }, { WatchTopoPoint(east: $0.east, north: height) }),
        ]
        var kept = ring
        for side in sides { kept = Self.cut(kept, room: side.room, limit: side.limit) }
        return kept.count >= 3 && Self.doubledArea(kept) != 0 ? kept : nil
    }

    /// `ring` without what lies past one side. `room` is how far inside a point is, `limit` puts a crossing on the side.
    private static func cut(_ ring: [WatchTopoPoint], room: (WatchTopoPoint) -> Int, limit: (WatchTopoPoint) -> WatchTopoPoint) -> [WatchTopoPoint] {
        guard var last = ring.last else { return [] }
        var kept: [WatchTopoPoint] = []
        let add = { (point: WatchTopoPoint) in if kept.last != point { kept.append(point) } }
        for point in ring {
            let before = room(last), here = room(point)
            if (before < 0) != (here < 0) {
                let share = Double(before) / Double(before - here)
                add(limit(WatchTopoPoint(east: last.east + Int((Double(point.east - last.east) * share).rounded()),
                                         north: last.north + Int((Double(point.north - last.north) * share).rounded()))))
            }
            if here >= 0 { add(point) }
            last = point
        }
        if kept.count > 1, kept.first == kept.last { kept.removeLast() }
        return kept
    }

    private static func doubledArea(_ ring: [WatchTopoPoint]) -> Int {
        zip(ring, ring.dropFirst() + ring.prefix(1)).reduce(0) { $0 + $1.0.east * $1.1.north - $1.1.east * $1.0.north }
    }
}
