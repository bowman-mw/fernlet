import Foundation

/// One downloaded World region (``MapStoreSquare/Layer/world``), 5 x 5 degrees: its rivers and small lakes for Your
/// world's river tiles, its land and water for every drawn map, and its major roads (owner, 2026-12-27; N114, N115).
///
/// Only the picture reads it. The passport, the fog and the lines on hex edges keep reading the bundled map, so the same
/// place never gives a different stamp depending on what was downloaded.
///
/// **The fog's one exception is not this file** (the owner's pick 7, 2026-12-28): the fog keeper may hold a
/// ``WorldHeightField``, the heights of the land files and nothing else, to see farther from high ground (``FogReach``).
///
/// `Scripts/map-store/build_world_region.py` writes the file and describes its layout. **Refuses, never traps**: bytes
/// that end early or go on too long, counts over the caps below, and a point outside the region. The data is
/// OpenStreetMap's (ODbL), so a map drawing it carries the credit.
public nonisolated struct WorldMapRegion: Sendable {
    /// One stretch of river.
    public struct River: Sendable, Equatable {
        /// The whole river's length in kilometres, past the region's edge too. Far zooms draw only long rivers.
        public let kilometres: Int
        /// Its typical width in metres: half its length is at least this wide. 0 when most of it is mapped as a line alone.
        public let metresWide: Int
        /// Its course, in order: at least two points.
        public let points: [GeoPoint]
    }

    /// One lake, pond or reservoir.
    public struct Lake: Sendable, Equatable {
        /// Its middle.
        public let centre: GeoPoint
        /// Its area in square metres.
        public let area: Double
    }

    /// One highway or main road, for ``WorldDrawnRoads``.
    public struct Road: Sendable, Equatable {
        /// Its kind and its lines, cut at the region's edge. Its token names it in this region alone and is never kept.
        public let line: AtlasRoad
        /// What it is known by in the next region too: its number or name, hashed; 0 for a road with neither.
        public let mark: UInt32
        /// The numbers of the atlas's roads it stands in for (``AtlasRoad/token(number:)``), ascending.
        public let replaces: [UInt32]
    }

    /// The file's first four bytes.
    public static let magic: [UInt8] = Array("FWR4".utf8)
    /// Bytes before the rivers: the mark, their length unpacked, their length in the file.
    static let headerBytes = 12
    /// The most bytes a region's rivers may unpack to.
    public static let maxBodyBytes = 16 * 1_048_576
    /// The most rivers, the most lakes and the most roads a region may hold.
    public static let maxFeatures = 200_000
    /// The most points a region's rivers, and its roads, may hold.
    public static let maxPoints = 2_000_000
    /// The most of the atlas's roads one road may stand in for.
    static let maxReplaced = 4_096
    /// One step of the coordinates of rivers and lakes, in degrees.
    static let step = 1e-4
    /// One step of a road's coordinates in 1e-5 degrees, the atlas's own unit.
    static let roadStep = 2

    /// The square it covers.
    public let square: MapStoreSquare
    /// Its land and water.
    let shore: WorldRegionShore
    /// The rivers.
    public let rivers: [River]
    /// The lakes.
    public let lakes: [Lake]
    /// The highways and main roads.
    public let roads: [Road]

    /// The region in `data`, which the edition lists as `square`; nil when the bytes are not one.
    public init?(data: Data, square: MapStoreSquare) {
        let head = [UInt8](data.prefix(Self.headerBytes))
        guard square.layer == .world, square.side == 2 * WorldRegionShore.side, head.count == Self.headerBytes,
              Array(head[0..<4]) == Self.magic else { return nil }
        let number = { (at: Int) in (0..<4).reduce(0) { $0 | Int(head[at + $1]) << (8 * $1) } }
        let length = number(4), stored = number(8), rest = data.dropFirst(Self.headerBytes)
        guard length <= Self.maxBodyBytes, stored <= rest.count, let shore = WorldRegionShore(bytes: rest.dropFirst(stored)),
              let body = WorldAtlasInflate.inflate(Data(rest.prefix(stored)), rawLength: length) else { return nil }
        var reader = Reader(bytes: body, square: square)
        guard let rivers = reader.rivers(), let lakes = reader.lakes(), let roads = reader.roads(),
              reader.isAtEnd else { return nil }
        self.square = square
        self.shore = shore
        self.rivers = rivers
        self.lakes = lakes
        self.roads = roads
    }

    /// Reads a region's body from front to back.
    private struct Reader {
        let bytes: [UInt8]
        let square: MapStoreSquare
        var at = 0
        var pointsRead = 0

        /// Whether every byte was read.
        var isAtEnd: Bool { at == bytes.count }

        /// The next number, or nil at the end or past 32 bits.
        mutating func number() -> Int? {
            var value = 0
            // Bounded: five bytes hold 32 bits.
            for shift in stride(from: 0, to: 35, by: 7) {
                guard at < bytes.count else { return nil }
                let byte = bytes[at]
                at += 1
                value |= Int(byte & 0x7F) << shift
                if byte < 0x80 { return value }
            }
            return nil
        }

        /// The next step either way.
        mutating func signed() -> Int? {
            number().map { $0 & 1 == 0 ? $0 / 2 : -($0 + 1) / 2 }
        }

        /// The next count, or nil when it is over `limit`.
        mutating func count(limit: Int) -> Int? {
            number().flatMap { $0 <= limit ? $0 : nil }
        }

        /// The point one step on from `last`, which moves there; nil outside the region.
        mutating func point(after last: inout (east: Int, north: Int)) -> GeoPoint? {
            guard let east = signed(), let north = signed() else { return nil }
            last = (last.east + east, last.north + north)
            let side = Int((Double(square.side) / 2 / WorldMapRegion.step).rounded())
            guard (0...side).contains(last.east), (0...side).contains(last.north) else { return nil }
            return GeoPoint(Double(square.south) / 2 + Double(last.north) * WorldMapRegion.step,
                            Double(square.west) / 2 + Double(last.east) * WorldMapRegion.step)
        }

        mutating func rivers() -> [River]? {
            guard let count = count(limit: WorldMapRegion.maxFeatures) else { return nil }
            var rivers: [River] = []
            // Bounded: maxFeatures rivers and maxPoints points in all.
            for _ in 0..<count {
                guard let kilometres = number(), let width = number(),
                      let length = self.count(limit: WorldMapRegion.maxPoints - pointsRead),
                      length >= 2 else { return nil }
                pointsRead += length
                var last = (east: 0, north: 0), points: [GeoPoint] = []
                for _ in 0..<length {
                    guard let point = point(after: &last) else { return nil }
                    points.append(point)
                }
                rivers.append(River(kilometres: kilometres, metresWide: width, points: points))
            }
            return rivers
        }

        mutating func lakes() -> [Lake]? {
            guard let count = count(limit: WorldMapRegion.maxFeatures) else { return nil }
            var lakes: [Lake] = [], last = (east: 0, north: 0)
            // Bounded: maxFeatures.
            for _ in 0..<count {
                guard let centre = point(after: &last), let area = number() else { return nil }
                lakes.append(Lake(centre: centre, area: Double(area) * 1000))
            }
            return lakes
        }

        mutating func roads() -> [Road]? {
            guard let count = count(limit: WorldMapRegion.maxFeatures) else { return nil }
            var roads: [Road] = [], last = (east: 0, north: 0), left = WorldMapRegion.maxPoints
            // Bounded: maxFeatures roads and maxPoints points in all.
            for index in 0..<count {
                guard let kind = number().flatMap(UInt8.init(exactly:)).flatMap(AtlasRoadKind.init(rawValue:)),
                      let mark = number().flatMap(UInt32.init(exactly:)), let replaces = numbers(),
                      let lines = self.count(limit: left / 2), lines >= 1 else { return nil }
                var lons: [Int32] = [], lats: [Int32] = [], ends: [Int] = []
                for _ in 0..<lines {
                    guard let points = self.count(limit: left), points >= 2 else { return nil }
                    left -= points
                    for _ in 0..<points {
                        guard let point = roadPoint(after: &last) else { return nil }
                        lons.append(point.lon)
                        lats.append(point.lat)
                    }
                    ends.append(lons.count)
                }
                let token = "region:\(square.south):\(square.west):\(index)"
                roads.append(Road(line: AtlasRoad(token: token, kind: kind, lons: lons, lats: lats, lineEnds: ends),
                                  mark: mark, replaces: replaces))
            }
            return roads
        }

        /// The atlas's road numbers one road replaces, each a step on from the one before.
        private mutating func numbers() -> [UInt32]? {
            guard let count = count(limit: WorldMapRegion.maxReplaced) else { return nil }
            var numbers: [UInt32] = []
            for _ in 0..<count {
                guard let step = number(), step > 0 || numbers.isEmpty,
                      let next = UInt32(exactly: Int(numbers.last ?? 0) + step) else { return nil }
                numbers.append(next)
            }
            return numbers
        }

        /// A road's next point in 1e-5 degrees, one step on from `last`, which moves there; nil outside the region.
        private mutating func roadPoint(after last: inout (east: Int, north: Int)) -> (lon: Int32, lat: Int32)? {
            guard let east = signed(), let north = signed() else { return nil }
            last = (last.east + east, last.north + north)
            let half = Int(AtlasPolygon.unitsPerDegree / 2), side = square.side * half / WorldMapRegion.roadStep
            guard (0...side).contains(last.east), (0...side).contains(last.north) else { return nil }
            return (Int32(square.west * half + last.east * WorldMapRegion.roadStep),
                    Int32(square.south * half + last.north * WorldMapRegion.roadStep))
        }
    }
}
