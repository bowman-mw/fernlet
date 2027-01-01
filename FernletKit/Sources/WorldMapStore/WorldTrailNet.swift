import Foundation

/// The hiking trails round a map's view, read from the topographic squares already on the iPhone (heights build plan,
/// step 12) and cut into pieces of about ``pieceMetres``, so each piece can be worn by the walks along it.
///
/// A trail here is OpenStreetMap's path, bridleway, steps or via ferrata (``WorldTopoMapLines/Kind/trail``); a footway
/// that has a name or that a hiking route follows (much of the Appalachian Trail is mapped as a footway, and many park
/// trails are footways with a name and no route: the owner's decision, 2027-01-01); and a farm or forest road that a
/// hiking route follows. The squares keep footways and cycleways as one kind, so a named cycleway or a named footpath
/// in a town counts too. No footway with neither name nor route, no other forest road, and no street. The squares
/// store a trail cut at each cell's edge, so one trail on the ground may be several ``Way``s.
///
/// Public map data, the same on every phone. Nothing here is stored: it is read again whenever the map moves on.
public nonisolated struct WorldTrailNet: Sendable {
    /// How long one piece is, in metres; the last piece of a trail may be shorter.
    public static let pieceMetres = 100.0
    /// From how long a trail counts as long, in metres: only these show not yet walked when the map is zoomed out.
    public static let longMetres = 3_000.0
    /// The most pieces kept: 2,400 km of trail.
    public static let maxPieces = 24_000
    /// The most cells read at once.
    public static let maxCells = 25

    /// One cell of a topographic square: 0.1 by 0.1 degree, named by its south-west corner in tenths of a degree.
    public struct Cell: Hashable, Sendable {
        /// The south edge, in tenths of a degree of latitude.
        public let south: Int
        /// The west edge, in tenths of a degree of longitude.
        public let west: Int

        /// The cell whose south-west corner is at `south`, `west` tenths of a degree.
        public init(south: Int, west: Int) {
            (self.south, self.west) = (south, west)
        }

        /// The cell `point` is in.
        public init(containing point: GeoPoint) {
            self.init(south: Int((point.latitude * 10).rounded(.down)), west: Int((point.longitude * 10).rounded(.down)))
        }

        /// The south-west corner of the square the cell is in, in whole degrees.
        public var square: (south: Int, west: Int) {
            (Int((Double(south) / 10).rounded(.down)), Int((Double(west) / 10).rounded(.down)))
        }

        /// The cell's number in its square: row times 10 plus column, from the north-west corner.
        public var number: Int {
            let corner = square
            return (9 - (south - corner.south * 10)) * 10 + (west - corner.west * 10)
        }

        /// The place of `point`, a point of this cell's map lines.
        public func place(of point: WorldTopoMapLines.Point) -> GeoPoint {
            GeoPoint(Double(south) / 10 + Double(point.north) * 0.00001, Double(west) / 10 + Double(point.east) * 0.00001)
        }
    }

    /// One trail line as a square stores it.
    public struct Way: Sendable {
        /// Its name, or nil.
        public let name: String?
        /// Whether a hiking route follows it.
        public let carriesRoute: Bool
        /// Its line: two points or more.
        public let points: [GeoPoint]

        /// A trail through `points`.
        public init(name: String?, carriesRoute: Bool, points: [GeoPoint]) {
            (self.name, self.carriesRoute, self.points) = (name, carriesRoute, points)
        }
    }

    /// About 100 m of one trail.
    public struct Piece: Sendable {
        /// Which ``Way`` it is cut from, counted in the order the ways were given. Pieces of one way follow each other,
        /// each starting where the one before ends.
        public let way: Int
        /// Whether its trail is long: ``WorldTrailNet/longMetres`` or more under one name or in one line, or a hiking
        /// route follows it.
        public let isLong: Bool
        /// Its line: two points or more.
        public let points: [GeoPoint]
    }

    /// Every piece, way by way.
    public let pieces: [Piece]

    /// No trail at all.
    public static let none = WorldTrailNet(ways: [])

    /// Whether there is no trail.
    public var isEmpty: Bool { pieces.isEmpty }

    /// The trails among the map lines of `cells`. Bounded: the cells' ways.
    public init(cells: [(cell: Cell, lines: WorldTopoMapLines)]) {
        var ways: [Way] = []
        for (cell, lines) in cells.prefix(Self.maxCells) {
            for way in lines.ways where Self.isTrail(way) {
                ways.append(Way(name: way.name, carriesRoute: !way.routes.isEmpty, points: way.points.map(cell.place(of:))))
            }
        }
        self.init(ways: ways)
    }

    /// Whether `way` is a hiking trail: a trail; a footway with a name or with a hiking route on it; or a forest road
    /// with a hiking route on it.
    public static func isTrail(_ way: WorldTopoMapLines.Way) -> Bool {
        isTrail(kind: way.kind, isNamed: way.name?.isEmpty == false, carriesRoute: !way.routes.isEmpty)
    }

    /// The rule of ``isTrail(_:)`` by itself: what a way of `kind` is, given whether it has a name and whether a hiking
    /// route follows it.
    public static func isTrail(kind: WorldTopoMapLines.Kind, isNamed: Bool, carriesRoute: Bool) -> Bool {
        switch kind {
        case .trail: true
        case .footway: isNamed || carriesRoute
        case .track: carriesRoute
        default: false
        }
    }

    /// The net of `ways`. Bounded: the ways' points, and ``maxPieces``.
    public init(ways: [Way]) {
        let lengths = ways.map { Self.metres(along: $0.points) }
        var byName: [String: Double] = [:]
        for (way, length) in zip(ways, lengths) {
            guard let name = way.name, !name.isEmpty else { continue }
            byName[name, default: 0] += length
        }
        var pieces: [Piece] = []
        for (index, way) in ways.enumerated() where pieces.count < Self.maxPieces {
            let named = way.name.flatMap { byName[$0] } ?? 0
            let isLong = way.carriesRoute || max(lengths[index], named) >= Self.longMetres
            for points in Self.cut(way.points) where pieces.count < Self.maxPieces {
                pieces.append(Piece(way: index, isLong: isLong, points: points))
            }
        }
        self.pieces = pieces
    }

    /// The length of the line through `points`, in metres. Bounded: the points.
    public static func metres(along points: [GeoPoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }

    /// `points` cut into lines ``pieceMetres`` long, each starting where the one before ends; the last may be shorter.
    /// A cut falls wherever the length is reached, between two points too. Bounded: the points, and at most
    /// ``maxCutsPerStretch`` cuts between two of them.
    static func cut(_ points: [GeoPoint]) -> [[GeoPoint]] {
        guard var from = points.first, points.count >= 2 else { return [] }
        var lines: [[GeoPoint]] = [], run = [from], left = pieceMetres
        for to in points.dropFirst() {
            var stretch = from.distance(to: to)
            for _ in 0..<maxCutsPerStretch where stretch - left > cutSlackMetres {
                from = from.lerp(to: to, left / stretch)
                lines.append(run + [from])
                (run, stretch, left) = ([from], stretch - left, pieceMetres)
            }
            run.append(to)
            left -= stretch
            from = to
            guard left <= cutSlackMetres else { continue }
            lines.append(run)
            (run, left) = ([to], pieceMetres)
        }
        if run.count >= 2 { lines.append(run) }
        return lines
    }

    /// The most cuts between two points of a line: a cell is under 16 km from corner to corner.
    static let maxCutsPerStretch = 256
    /// How near a piece's full length a point must be for the cut to fall on it, in metres.
    static let cutSlackMetres = 0.01
}

/// Where the person has walked, finely enough to tell a trail from the street beside it: how many saved walks, runs
/// and rides passed through each small square of ground, about 10 m across (heights build plan, step 12).
///
/// Worked out in memory from the saved lines, as the worn paths are, and never stored. A line counts once for a square
/// however often it crosses it, so an out-and-back hike is one walk.
public nonisolated struct WorldTrailSteps: Sendable {
    /// A square's side at the equator, in metres; it narrows with the cosine of the latitude, as the map does.
    public static let stepMetres = 12.0
    /// The most squares counted; later lines add only to squares already there.
    public static let maxSteps = 600_000
    /// The most walks a square counts: past the highest level's, so a byte does.
    public static let maxCount: UInt8 = 250

    private static let side = stepMetres * WebMercator.unitsPerMetre(at: 0)
    private var counts: [UInt64: UInt8] = [:]

    /// Nothing walked.
    public init() {}

    /// Whether nothing is counted.
    public var isEmpty: Bool { counts.isEmpty }

    /// How many squares are counted.
    public var count: Int { counts.count }

    /// Counts `line` once in every square it passes through. Bounded: at most ``WornFootpaths/maxPointsPerRoute``
    /// points, each stretch sampled at most 256 times.
    public mutating func add(_ line: [GeoPoint]) {
        guard var from = line.first else { return }
        var passed: Set<UInt64> = [Self.key(of: from)]
        for to in line.prefix(WornFootpaths.maxPointsPerRoute).dropFirst() {
            let samples = min(256, max(1, Int((from.distance(to: to) / WornFootpaths.sampleStep).rounded(.up))))
            for sample in 1...samples {
                passed.insert(Self.key(of: from.lerp(to: to, Double(sample) / Double(samples))))
            }
            from = to
        }
        for key in passed {
            if let known = counts[key] {
                counts[key] = min(known, Self.maxCount - 1) + 1
            } else if counts.count < Self.maxSteps {
                counts[key] = 1
            }
        }
    }

    /// The most walks counted in any square within `metres` of `point`. Bounded: at most nine squares each way.
    public func walks(near point: GeoPoint, within metres: Double) -> Int {
        guard !counts.isEmpty else { return 0 }
        let across = Self.stepMetres * max(cos(point.latitude * .pi / 180), 0.05)
        let reach = min(4, max(1, Int((metres / across).rounded(.up))))
        let unit = WebMercator.unit(point)
        let column = Int64((unit.x / Self.side).rounded(.down)), row = Int64((unit.y / Self.side).rounded(.down))
        var most: UInt8 = 0
        for east in -reach...reach {
            for south in -reach...reach where Double(east * east + south * south).squareRoot() * across <= metres + across * 0.71 {
                most = max(most, counts[Self.key(column: column + Int64(east), row: row + Int64(south))] ?? 0)
            }
        }
        return Int(most)
    }

    private static func key(of point: GeoPoint) -> UInt64 {
        let unit = WebMercator.unit(point)
        return key(column: Int64((unit.x / side).rounded(.down)), row: Int64((unit.y / side).rounded(.down)))
    }

    private static func key(column: Int64, row: Int64) -> UInt64 {
        UInt64(UInt32(truncatingIfNeeded: column)) << 32 | UInt64(UInt32(truncatingIfNeeded: row))
    }
}

/// The rules by which walks wear a trail in (heights build plan, section 6b and round 2 picks 19 and 20): a walk counts
/// for a piece when its line stays within about ``matchMetres`` of it; one walk gives the lightest worn look, 5 the
/// next, 15 the darkest. A walked trail never fades back to one not yet walked.
public nonisolated enum WorldTrailWear {
    /// How near a walk must stay to a trail to count for it, in metres.
    public static let matchMetres = 15.0
    /// The share of a piece a walk must stay that near for.
    public static let matchShare = 0.6
    /// How far apart a piece is sampled, in metres.
    public static let sampleMetres = 10.0
    /// The walks that reach levels 1, 2 and 3.
    public static let thresholds = (1, 5, 15)
    /// The gap left between a worn stretch and the stitches that follow it, in metres: 4 art pixels at Home's zoom.
    public static let joinGapMetres = 8.75

    /// The worn level `walks` walks give a piece; nil for none.
    public static func level(forWalks walks: Int) -> WornLevel? {
        if walks >= thresholds.2 { return .three }
        if walks >= thresholds.1 { return .two }
        return walks >= thresholds.0 ? .one : nil
    }

    /// How many walks count for each piece of `net`, in its order. One unwalked piece between two walked ones of the
    /// same trail line counts as walked as often as the lesser of them: nobody skips 100 m of a trail. Bounded: the
    /// net's pieces, each sampled at most 64 times.
    public static func walks(along net: WorldTrailNet, in steps: WorldTrailSteps) -> [Int] {
        guard !steps.isEmpty else { return Array(repeating: 0, count: net.pieces.count) }
        var walks = net.pieces.map { walks(along: $0.points, in: steps) }
        for index in walks.indices.dropFirst().dropLast() where walks[index] == 0 {
            let way = net.pieces[index].way
            guard net.pieces[index - 1].way == way, net.pieces[index + 1].way == way else { continue }
            walks[index] = min(walks[index - 1], walks[index + 1])
        }
        return walks
    }

    /// How many walks stayed near the line through `points` for ``matchShare`` of it. Bounded: at most 64 samples.
    static func walks(along points: [GeoPoint], in steps: WorldTrailSteps) -> Int {
        let samples = self.samples(along: points)
        guard !samples.isEmpty else { return 0 }
        let seen = samples.map { steps.walks(near: $0, within: matchMetres) }.sorted(by: >)
        let needed = min(seen.count, max(1, Int((Double(seen.count) * matchShare).rounded(.up))))
        return seen[needed - 1]
    }

    /// Places along the line through `points`, about ``sampleMetres`` apart, its ends left out. Bounded: 64 samples.
    static func samples(along points: [GeoPoint]) -> [GeoPoint] {
        let length = WorldTrailNet.metres(along: points)
        guard length > 0, var from = points.first else { return [] }
        let count = min(64, max(3, Int((length / sampleMetres).rounded(.up))))
        let gap = length / Double(count)
        var samples: [GeoPoint] = [], next = gap / 2, walked = 0.0
        for to in points.dropFirst() {
            let stretch = from.distance(to: to)
            for _ in 0..<64 where stretch > 0 && next <= walked + stretch && samples.count < count {
                samples.append(from.lerp(to: to, (next - walked) / stretch))
                next += gap
            }
            walked += stretch
            from = to
        }
        return samples
    }

    /// The line through `points` with `metres` taken off its start. Nil when nothing of two points is left. Bounded:
    /// the points.
    public static func trimmed(_ points: [GeoPoint], fromStart metres: Double) -> [GeoPoint]? {
        guard metres > 0 else { return points.count >= 2 ? points : nil }
        var left = metres
        for (index, pair) in zip(points, points.dropFirst()).enumerated() {
            let stretch = pair.0.distance(to: pair.1)
            guard stretch > left else {
                left -= stretch
                continue
            }
            return [pair.0.lerp(to: pair.1, left / stretch)] + points.dropFirst(index + 1)
        }
        return nil
    }
}
