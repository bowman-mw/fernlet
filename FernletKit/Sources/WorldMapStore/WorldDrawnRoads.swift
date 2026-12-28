import Foundation
import Synchronization

/// The major roads the maps draw and cross (owner, 2026-12-27; N114): a downloaded region's where there is one, else the
/// atlas's (``WorldAtlas/roads``).
///
/// Inside a downloaded square the atlas's lines are cut away at its edge, so nothing is drawn twice. A road is still one
/// road across that edge: a region's road names the atlas's roads it replaces, and two regions' roads are one where the
/// same road ends at the same place on the edge they share. Crossing any part turns every part amber.
///
/// A trip's geography (``WorldAtlas/isNearMajorRoad(_:within:)``) feeds saved trips and never reads this. Making one is
/// cheap; the first question works the ``table`` out, so ask off the main actor. Two are the same only when they are the
/// same object, which is how ``AtlasRoadCrossings`` knows its answers are out of date.
public nonisolated final class WorldDrawnRoads: Sendable {
    /// The roads, their index, and which of them are parts of one road.
    struct Table: Sendable {
        /// The atlas's roads in their order, without what lies in a region, then the regions'.
        let roads: [AtlasRoad]
        /// Their segments by one-degree cell.
        let grid: AtlasRoadIndex
        /// Each road's whole, by the index of the first of its parts.
        let whole: [Int32]
        /// The parts of each whole that has more than one, ascending.
        let parts: [Int32: [Int32]]
    }

    private let atlas: WorldAtlas
    private let regions: [WorldMapRegion]
    private let made = Mutex<Table?>(nil)

    /// `atlas`'s roads, with those of `regions` in their squares.
    public init(atlas: WorldAtlas, regions: [WorldMapRegion] = []) {
        self.atlas = atlas
        self.regions = regions
    }

    /// The roads, worked out by whoever asks first; another asking meanwhile waits for that.
    var table: Table {
        made.withLock { kept in
            if let kept { return kept }
            let new = Self.table(atlas: atlas, regions: regions)
            kept = new
            return new
        }
    }

    /// `atlas`'s table with `regions` put in; the atlas's alone when there are none.
    private static func table(atlas: WorldAtlas, regions: [WorldMapRegion]) -> Table {
        let plain = Table(roads: atlas.roads, grid: atlas.roadGrid, whole: Array(0..<Int32(atlas.roads.count)), parts: [:])
        guard !regions.isEmpty else { return plain }
        let squares = regions.map { RoadSquare($0.square) }
        let cut = atlas.roads.indices.filter { index in squares.contains { $0.overlaps(atlas.roads[index]) } }
        var roads = atlas.roads
        for index in cut { roads[index] = roads[index].outside(squares) }
        var parents = Array(0..<Int32(roads.count)), ends: [RoadEdge: [(along: Int32, road: Int32)]] = [:]
        // Bounded: each region's roads, capped at decode.
        for (region, square) in zip(regions, squares) {
            for road in region.roads {
                let index = Int32(roads.count)
                roads.append(road.line)
                parents.append(index)
                // Bounded: at most WorldMapRegion.maxReplaced numbers a road.
                for number in road.replaces {
                    if let other = atlas.roadIndex[AtlasRoad.token(number: number)] { join(index, Int32(other), &parents) }
                }
                for end in square.ends(of: road) { ends[end.edge, default: []].append((end.along, index)) }
            }
        }
        // Bounded: each line's two ends, each once.
        for list in ends.values {
            let sorted = list.sorted { $0.along < $1.along }
            for (a, b) in zip(sorted, sorted.dropFirst()) where b.along - a.along <= RoadSquare.sameEnd { join(a.road, b.road, &parents) }
        }
        guard let grid = try? AtlasRoadIndex(atlas.roadGrid, of: atlas.roads, for: roads, changed: Set(cut.map(Int32.init))) else { return plain }
        let whole = parents.indices.map { root(of: Int32($0), &parents) }
        let parts = Dictionary(grouping: whole.indices.map(Int32.init)) { whole[Int($0)] }.filter { $0.value.count > 1 }
        return Table(roads: roads, grid: grid, whole: whole, parts: parts)
    }

    /// The first part of `road`'s whole. Bounded: each step halves the way there, and a parent is never after its child.
    private static func root(of road: Int32, _ parents: inout [Int32]) -> Int32 {
        var at = Int(road)
        for _ in parents.indices where parents[at] != Int32(at) {
            parents[at] = parents[Int(parents[at])]
            at = Int(parents[at])
        }
        return Int32(at)
    }

    /// Makes `a` and `b` parts of one road, known by the earlier.
    private static func join(_ a: Int32, _ b: Int32, _ parents: inout [Int32]) {
        let first = root(of: a, &parents), second = root(of: b, &parents)
        parents[Int(max(first, second))] = min(first, second)
    }
}

/// A place roads can go on from one region into the next: one road, on one line of the grid of squares.
nonisolated struct RoadEdge: Hashable {
    /// ``WorldMapRegion/Road/mark``.
    let mark: UInt32
    /// Whether the line runs north to south.
    let isMeridian: Bool
    /// The line's longitude or latitude, in 1e-5 degrees; 180 degrees east is 180 west.
    let line: Int32
}

/// A downloaded square's edges, in the roads' units of 1e-5 degrees.
nonisolated struct RoadSquare: Sendable {
    /// How far apart two regions may end one road on the edge they share: about 100 metres, since each keeps one line of
    /// a road with two carriageways and may not keep the same one.
    static let sameEnd: Int32 = 100

    let west: Int32, south: Int32, east: Int32, north: Int32

    init(_ square: MapStoreSquare) {
        let half = Int32(AtlasPolygon.unitsPerDegree / 2)
        west = Int32(square.west) * half
        south = Int32(square.south) * half
        east = west + Int32(square.side) * half
        north = south + Int32(square.side) * half
    }

    /// Whether `road`'s box meets the square.
    func overlaps(_ road: AtlasRoad) -> Bool {
        !road.lons.isEmpty && road.minLon <= east && road.maxLon >= west && road.minLat <= north && road.maxLat >= south
    }

    /// Where `road`'s lines end on the square's edges.
    func ends(of road: WorldMapRegion.Road) -> [(edge: RoadEdge, along: Int32)] {
        var ends: [(edge: RoadEdge, along: Int32)] = [], start = 0
        // Bounded: the road's lines, two ends each.
        for end in road.line.lineEnds {
            for point in [start, end - 1] where road.line.lons.indices.contains(point) {
                let lon = road.line.lons[point], lat = road.line.lats[point]
                if lon == west || lon == east {
                    ends.append((RoadEdge(mark: road.mark, isMeridian: true, line: lon == 18_000_000 ? -lon : lon), lat))
                } else if lat == south || lat == north {
                    ends.append((RoadEdge(mark: road.mark, isMeridian: false, line: lat), lon))
                }
            }
            start = end
        }
        return ends
    }

    /// The part of the segment `a` to `b` inside the square, as fractions of its length; nil when none is.
    func inside(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> (from: Double, to: Double)? {
        let dx = b.x - a.x, dy = b.y - a.y
        var from = 0.0, to = 1.0
        for (p, q) in [(-dx, a.x - Double(west)), (dx, Double(east) - a.x), (-dy, a.y - Double(south)), (dy, Double(north) - a.y)] {
            if p == 0 {
                guard q >= 0 else { return nil }
            } else if p < 0 {
                from = max(from, q / p)
            } else {
                to = min(to, q / p)
            }
        }
        return from < to ? (from, to) : nil
    }
}

nonisolated extension AtlasRoad {
    /// The road without what lies in `squares`, its lines cut at their edges; with no line when all of it does. Its token
    /// and kind stay. Bounded: the road's points, each against the squares its box meets.
    func outside(_ squares: [RoadSquare]) -> AtlasRoad {
        let near = squares.filter { $0.overlaps(self) }
        var lons: [Int32] = [], lats: [Int32] = [], ends: [Int] = [], start = 0
        func close() {
            let begun = ends.last ?? 0
            if lons.count - begun >= 2 {
                ends.append(lons.count)
            } else {
                lons.removeLast(lons.count - begun)
                lats.removeLast(lats.count - begun)
            }
        }
        func add(_ x: Double, _ y: Double) {
            let lon = Int32(x.rounded()), lat = Int32(y.rounded())
            if lons.count > (ends.last ?? 0), lons.last == lon, lats.last == lat { return }
            lons.append(lon)
            lats.append(lat)
        }
        for end in lineEnds {
            for point in start..<max(start, end - 1) {
                let a = (x: Double(self.lons[point]), y: Double(self.lats[point]))
                let b = (x: Double(self.lons[point + 1]), y: Double(self.lats[point + 1]))
                for part in Self.left(near.compactMap { $0.inside(a, b) }) {
                    if part.from > 0 { close() }
                    add(a.x + (b.x - a.x) * part.from, a.y + (b.y - a.y) * part.from)
                    add(a.x + (b.x - a.x) * part.to, a.y + (b.y - a.y) * part.to)
                    if part.to < 1 { close() }
                }
            }
            close()
            start = end
        }
        return AtlasRoad(token: token, kind: kind, lons: lons, lats: lats, lineEnds: ends)
    }

    /// What is left of 0...1 without `taken`.
    private static func left(_ taken: [(from: Double, to: Double)]) -> [(from: Double, to: Double)] {
        var left: [(from: Double, to: Double)] = [], at = 0.0
        for part in taken.sorted(by: { $0.from < $1.from }) {
            if part.from > at { left.append((at, part.from)) }
            at = max(at, part.to)
        }
        return at < 1 ? left + [(at, 1)] : left
    }
}
