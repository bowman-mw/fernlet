import Foundation

/// One cell's ground heights in a ``WorldTopoSquare``: a square grid of whole metres above sea level.
///
/// In a full cell (360 a side) the value at row i, column j is the ground i arc-seconds south of the cell's north edge
/// and j arc-seconds east of its west edge. In a small cell (120 a side) it is the mean of the nine full values from
/// 3i, 3j to 3i + 2, 3j + 2, so it sits at their middle, 3i + 1 arc-seconds south and 3j + 1 east. The cell's south and
/// east edges are not in the grid: they are the first row and column of the cells beyond.
public nonisolated struct WorldTopoHeights: Equatable, Sendable {
    /// The lowest and highest height the format allows, in metres.
    public static let range = -1_000...9_000

    /// Heights along a side: 360 or 120.
    public let side: Int
    /// Every height in metres, row by row from the north-west: `side` times `side` of them.
    public let metres: [Int16]

    /// The height at `row`, `column`, or nil outside the grid.
    public func metres(row: Int, column: Int) -> Int? {
        guard (0..<side).contains(row), (0..<side).contains(column) else { return nil }
        return Int(metres[row * side + column])
    }

    /// The heights in `raw`, a cell's unpacked bytes: every value's low byte, then every value's high byte, each the
    /// zigzag of the height less its guess. Nil when there are not two bytes a height or a height is out of range.
    /// Bounded: `side` times `side`, half the bytes of `raw`.
    init?(unpacked raw: [UInt8], side: Int) {
        let count = side * side
        guard side > 0, raw.count == count * 2 else { return nil }
        var metres = [Int16](repeating: 0, count: count)
        for cell in 0..<count {
            let guess: Int
            if cell >= side, cell % side != 0 {
                guess = Self.guess(west: Int(metres[cell - 1]), north: Int(metres[cell - side]), corner: Int(metres[cell - side - 1]))
            } else {
                guess = cell == 0 ? 0 : Int(metres[cell < side ? cell - 1 : cell - side])
            }
            let step = Int(raw[cell]) | Int(raw[count + cell]) << 8
            let height = guess + (step >> 1 ^ -(step & 1))
            guard Self.range.contains(height) else { return nil }
            metres[cell] = Int16(height)
        }
        (self.side, self.metres) = (side, metres)
    }

    /// The median-edge guess of LOCO-I, from the heights to the west, north and north-west.
    private static func guess(west: Int, north: Int, corner: Int) -> Int {
        if corner >= max(west, north) { return min(west, north) }
        if corner <= min(west, north) { return max(west, north) }
        return west + north - corner
    }
}

/// A hiking route some way in a ``WorldTopoSquare`` carries: OpenStreetMap's route relation, without a line of its own.
public nonisolated struct WorldTopoRoute: Equatable, Sendable {
    /// How far a route's network reaches. The raw values are the format's own.
    public enum Network: UInt8, Sendable, CaseIterable {
        /// The map does not say.
        case unknown = 0
        /// A local walk.
        case local = 1
        /// A regional route.
        case regional = 2
        /// A national route.
        case national = 3
        /// An international route.
        case international = 4
    }

    /// The colour of a route's waymark. The raw values are the format's own.
    public enum Colour: UInt8, Sendable, CaseIterable {
        /// The map does not say.
        case unknown = 0
        /// Red.
        case red = 1
        /// Blue.
        case blue = 2
        /// Green.
        case green = 3
        /// Yellow.
        case yellow = 4
        /// Orange.
        case orange = 5
        /// Black.
        case black = 6
        /// White.
        case white = 7
        /// Brown.
        case brown = 8
        /// Purple.
        case purple = 9
    }

    /// The route's name; empty when it has none.
    public let name: String
    /// The route's short sign, such as "GR 11"; empty when it has none.
    public let sign: String
    /// How far its network reaches.
    public let network: Network
    /// Its waymark's colour.
    public let colour: Colour

    /// The routes in `raw`, a square's unpacked list, or nil when the bytes are not one. Bounded: a route takes at
    /// least four bytes of `raw`.
    static func list(unpacked raw: [UInt8]) -> [WorldTopoRoute]? {
        var reader = AtlasByteReader(raw, tag: "FWT1"), routes: [WorldTopoRoute] = []
        do {
            let count = try reader.topoCount(ofAtLeast: 4)
            routes.reserveCapacity(count)
            for _ in 0..<count {
                let name = try reader.topoText(least: 0), sign = try reader.topoText(least: 0)
                guard let network = Network(rawValue: try reader.u8()), let colour = Colour(rawValue: try reader.u8()) else { return nil }
                routes.append(WorldTopoRoute(name: name, sign: sign, network: network, colour: colour))
            }
            try reader.expectEnd()
        } catch {
            return nil
        }
        return routes
    }
}

/// One cell's map lines in a ``WorldTopoSquare``: its ways, its other lines, its areas and its peaks, each list in
/// rising order of ``Kind`` and, within a kind, in the file's order.
///
/// Everything is cut at the cell's edges, and both cells hold the crossing at the same place, so a cell can be drawn
/// alone. A line that runs exactly along an edge is only in the cell to its east or north.
public nonisolated struct WorldTopoMapLines: Equatable, Sendable {
    /// What a feature is. The raw values are the format's own.
    public enum Kind: UInt8, Sendable, CaseIterable {
        /// A path, a bridleway, steps or a via ferrata.
        case trail = 1
        /// A farm or forest road.
        case track = 2
        /// A footway or cycleway.
        case footway = 3
        /// A motorway, trunk, primary or secondary road.
        case mainRoad = 4
        /// A tertiary or unclassified road.
        case minorRoad = 5
        /// A residential, service or pedestrian street, a sidewalk or a crossing.
        case townStreet = 6
        /// A stream.
        case stream = 7
        /// A river or canal.
        case river = 8
        /// The edge of a national park.
        case nationalParkEdge = 9
        /// The edge of another protected area or nature reserve.
        case parkEdge = 10
        /// Woods.
        case woods = 11
        /// A lake, a reservoir or a wide river.
        case water = 12
        /// A peak.
        case peak = 13
    }

    /// A place in a cell, in steps of 0.00001 degree from its south-west corner.
    public struct Point: Equatable, Sendable {
        /// Steps across a cell: a point on the east or north edge has this many.
        public static let stepsPerCell = 10_000

        /// Steps east of the west edge, 0 to ``stepsPerCell``.
        public let east: UInt16
        /// Steps north of the south edge, 0 to ``stepsPerCell``.
        public let north: UInt16
    }

    /// A trail, a road or a street.
    public struct Way: Equatable, Sendable {
        /// Which of the six kinds of way it is.
        public let kind: Kind
        /// Its name, or nil.
        public let name: String?
        /// The hiking routes that follow it: places in ``WorldTopoSquare/routes()``, rising, each one in the list.
        public let routes: [Int]
        /// Its line: two points or more.
        public let points: [Point]
    }

    /// A stream, a river or the edge of a park.
    public struct Line: Equatable, Sendable {
        /// Which of the four kinds of line it is.
        public let kind: Kind
        /// Its name, or nil.
        public let name: String?
        /// Its line: two points or more.
        public let points: [Point]
    }

    /// Woods or water, for filling. An area cut at the cell's edge runs along that edge, so an outline drawn round one
    /// has to leave out what lies on the edge.
    public struct Area: Equatable, Sendable {
        /// ``Kind/woods`` or ``Kind/water``.
        public let kind: Kind
        /// Its name, or nil.
        public let name: String?
        /// The outline, then any holes: at least one ring, each of three points or more, the last joining the first.
        public let rings: [[Point]]
    }

    /// A peak.
    public struct Peak: Equatable, Sendable {
        /// Its name, or nil.
        public let name: String?
        /// Its height in metres as OpenStreetMap gives it, or nil when it does not.
        public let metres: Int?
        /// Where it stands.
        public let place: Point
    }

    /// Trails, roads and streets.
    public private(set) var ways: [Way] = []
    /// Streams, rivers and the edges of parks.
    public private(set) var lines: [Line] = []
    /// Woods and water.
    public private(set) var areas: [Area] = []
    /// Peaks.
    public private(set) var peaks: [Peak] = []

    /// No map lines at all.
    static let empty = WorldTopoMapLines()

    private init() {}

    /// The map lines in `raw`, a cell's unpacked bytes, or nil when the format does not allow them. `routeCount` is
    /// the length of the square's list of routes.
    init?(unpacked raw: [UInt8], routeCount: Int) {
        do {
            var reader = WorldTopoLineReader(try WorldTopoLineReader.opened(raw), routeCount: routeCount)
            try read(&reader)
        } catch {
            return nil
        }
    }

    /// Reads every section. Bounded: the kinds rise from section to section, so there are at most as many as
    /// ``Kind`` has, and a feature takes at least three bytes.
    private mutating func read(_ reader: inout WorldTopoLineReader) throws {
        var last: UInt8 = 0
        for _ in Kind.allCases where !reader.bytes.isAtEnd {
            guard let kind = Kind(rawValue: try reader.bytes.u8()), kind.rawValue > last else { throw reader.fault("kind") }
            last = kind.rawValue
            for _ in 0..<(try reader.bytes.topoCount(ofAtLeast: 3, least: 1)) {
                try readFeature(kind, &reader)
            }
        }
        try reader.bytes.expectEnd()
    }

    /// Reads one feature of `kind`. Bounded: a ring takes at least seven bytes.
    private mutating func readFeature(_ kind: Kind, _ reader: inout WorldTopoLineReader) throws {
        let name = try reader.name()
        switch kind {
        case .trail, .track, .footway, .mainRoad, .minorRoad, .townStreet:
            let routes = try reader.marks()
            ways.append(Way(kind: kind, name: name, routes: routes, points: try reader.points(least: 2)))
        case .stream, .river, .nationalParkEdge, .parkEdge:
            lines.append(Line(kind: kind, name: name, points: try reader.points(least: 2)))
        case .woods, .water:
            var rings: [[Point]] = []
            for _ in 0..<(try reader.bytes.topoCount(ofAtLeast: 7, least: 1)) {
                rings.append(try reader.points(least: 3))
            }
            areas.append(Area(kind: kind, name: name, rings: rings))
        case .peak:
            let metres = try reader.peakHeight()
            peaks.append(Peak(name: name, metres: metres, place: try reader.point()))
        }
    }
}

/// Reads the pieces of a cell's map lines: names, route marks, points and heights, each checked as it is read.
private nonisolated struct WorldTopoLineReader {
    /// The bytes after the cell's names.
    var bytes: AtlasByteReader
    /// The cell's names, counted from 1 in the file.
    private let names: [String]
    /// The length of the square's list of routes.
    private let routeCount: Int

    /// A cell's names and the reader standing after them.
    typealias Opened = (bytes: AtlasByteReader, names: [String])

    /// A reader of the features after `opened`'s names, whose route marks must be under `routeCount`.
    init(_ opened: Opened, routeCount: Int) {
        (bytes, names, self.routeCount) = (opened.bytes, opened.names, routeCount)
    }

    /// Reads the names at the front of `raw`. Bounded: a name takes at least two bytes.
    static func opened(_ raw: [UInt8]) throws -> Opened {
        var bytes = AtlasByteReader(raw, tag: "FWT1"), names: [String] = []
        for _ in 0..<(try bytes.topoCount(ofAtLeast: 2)) {
            names.append(try bytes.topoText(least: 1))
        }
        return (bytes, names)
    }

    /// The error for a bad `field`.
    func fault(_ field: String) -> WorldAtlasPackError {
        .malformed(bytes.tag, field)
    }

    /// A feature's name, or nil when it has none.
    mutating func name() throws -> String? {
        let number = Int64(try bytes.topoNumber())
        guard number <= Int64(names.count) else { throw fault("name") }
        return number == 0 ? nil : names[Int(number) - 1]
    }

    /// The routes a way carries, rising. Bounded: a mark takes at least one byte.
    mutating func marks() throws -> [Int] {
        let count = try bytes.topoCount(ofAtLeast: 1)
        var marks: [Int] = [], last: Int64 = -1
        marks.reserveCapacity(count)
        for _ in 0..<count {
            last += Int64(try bytes.topoNumber()) + 1
            guard last < Int64(routeCount) else { throw fault("route") }
            marks.append(Int(last))
        }
        return marks
    }

    /// A line of `least` points or more, each inside the cell. Bounded: a point takes at least two bytes.
    mutating func points(least: Int) throws -> [WorldTopoMapLines.Point] {
        let count = try bytes.topoCount(ofAtLeast: 2, least: least)
        var points: [WorldTopoMapLines.Point] = []
        points.reserveCapacity(count)
        var east = Int64(try bytes.topoNumber()), north = Int64(try bytes.topoNumber())
        points.append(try place(east: east, north: north))
        for _ in 1..<max(1, count) {
            east += try bytes.topoStep()
            north += try bytes.topoStep()
            points.append(try place(east: east, north: north))
        }
        return points
    }

    /// One place on its own.
    mutating func point() throws -> WorldTopoMapLines.Point {
        let east = Int64(try bytes.topoNumber()), north = Int64(try bytes.topoNumber())
        return try place(east: east, north: north)
    }

    /// A peak's height in metres, or nil when it is not known.
    mutating func peakHeight() throws -> Int? {
        let stored = Int64(try bytes.topoNumber()), range = WorldTopoHeights.range
        guard stored <= Int64(range.count) else { throw fault("height") }
        return stored == 0 ? nil : Int(stored) - 1 + range.lowerBound
    }

    /// The point at `east`, `north`, refused outside the cell.
    private func place(east: Int64, north: Int64) throws -> WorldTopoMapLines.Point {
        let steps = 0...Int64(WorldTopoMapLines.Point.stepsPerCell)
        guard steps.contains(east), steps.contains(north) else { throw fault("point") }
        return WorldTopoMapLines.Point(east: UInt16(east), north: UInt16(north))
    }
}
