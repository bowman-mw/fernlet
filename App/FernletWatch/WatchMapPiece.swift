//
//  WatchMapPiece.swift
//  Fernlet
//
//  The piece of the map near the person, as the iPhone sends it to the Apple Watch (watch plan step 10b, picks A and C,
//  2026-12-21): the forest within 2 km, which of it is water, the worn paths there, and Sprout's look. Nothing else: no
//  route, home, pin, place, name or date, and nothing that says why a hex is clear.
//
//  Compiled into the iPhone app, which cuts it, and the watch app, which draws from it. Pure values: no clock, no store.
//

import Foundation
#if os(iOS)
import WorldMapStore
#endif

/// The watch asks for the piece round where it is, rounded to about 100 m. Sent live only, so it is never kept on its way.
nonisolated struct WatchMapAsk: Codable, Hashable, Sendable {
    /// The rounded position.
    let latitude: Double
    let longitude: Double

    /// The steps in one degree: a thousandth, 111 m of latitude.
    private static let steps = 1_000.0

    /// An ask round `point`, rounded.
    init(near point: GeoPoint) {
        latitude = (point.latitude * Self.steps).rounded() / Self.steps
        longitude = (point.longitude * Self.steps).rounded() / Self.steps
    }

    /// The rounded position, or nil when it is no place on the map.
    var point: GeoPoint? {
        let point = GeoPoint(latitude, longitude)
        return point.isValid && abs(point.latitude) <= WebMercator.maxLatitude ? point : nil
    }
}

/// What the forest is over one hex of the watch's map.
nonisolated enum WatchForest: UInt8, Sendable, CaseIterable {
    /// The forest stands.
    case wild = 0
    /// The map shows.
    case clear = 1
    /// Only driven past: see-through forest.
    case driven = 2
    /// A found airport's ground, not walked: veiled.
    case veiled = 3
}

/// The hexes of a piece: every one within a round reach of a middle hex, in one order both devices work out the same way,
/// in whole numbers. `MercatorHexGrid`'s own lists stop at a cap a 2 km piece passes, without saying so.
nonisolated struct WatchHexDisc: Hashable, Sendable {
    /// One row of hexes.
    private struct Row: Hashable, Sendable {
        /// The first column and how many follow, from the middle hex.
        let first: Int
        let count: Int
        /// The place of the row's first hex in the order.
        let start: Int
    }

    /// The middle hex.
    let middle: HexCell
    /// The reach: a hex `q`, `r` from the middle is in when q² + qr + r² is at most this.
    let reach: Int
    /// How many hexes there are.
    let count: Int
    private let rows: [Row]
    private let lastRow: Int

    /// The largest reach, about 69,000 hexes: 2 km as far as 70° north or south, a little less beyond.
    static let maxReach = 19_000

    /// The hexes round `middle` within `reach`; nil for a reach that is not one.
    init?(middle: HexCell, reach: Int) {
        guard (1...Self.maxReach).contains(reach) else { return nil }
        self.middle = middle
        self.reach = reach
        lastRow = Int((Double(4 * reach) / 3).squareRoot())
        var rows: [Row] = [], start = 0
        for r in -lastRow...lastRow {
            let half = Double(4 * reach - 3 * r * r).squareRoot()
            var first = Int(((-Double(r) - half) / 2).rounded(.up)), last = Int(((-Double(r) + half) / 2).rounded(.down))
            // The square root may round across a whole number; the rule in whole numbers decides.
            if Self.size(first - 1, r) <= reach { first -= 1 } else if Self.size(first, r) > reach { first += 1 }
            if Self.size(last + 1, r) <= reach { last += 1 } else if Self.size(last, r) > reach { last -= 1 }
            let count = max(0, last - first + 1)
            rows.append(Row(first: first, count: count, start: start))
            start += count
        }
        self.rows = rows
        count = start
    }

    /// The hexes within `metres` of `point`.
    init?(around point: GeoPoint, metres: Double) {
        let rings = metres / MercatorHexGrid.groundRadius(at: point.latitude)
        guard rings.isFinite, rings > 0 else { return nil }
        self.init(middle: MercatorHexGrid.cell(containing: point), reach: max(1, Int(min(rings * rings / 3, Double(Self.maxReach)))))
    }

    /// q² + qr + r²: a third of the squared distance between the hexes' centres, in hex radii.
    private static func size(_ q: Int, _ r: Int) -> Int { q * q + q * r + r * r }

    /// The place of `cell` in the order, or nil when it is outside.
    func place(of cell: HexCell) -> Int? {
        let r = cell.r - middle.r
        guard abs(r) <= lastRow else { return nil }
        let row = rows[r + lastRow], column = cell.q - middle.q - row.first
        return column >= 0 && column < row.count ? row.start + column : nil
    }

    /// Every hex, in order.
    var cells: [HexCell] {
        var cells: [HexCell] = []
        cells.reserveCapacity(count)
        for (index, row) in rows.enumerated() {
            for column in 0..<row.count {
                cells.append(HexCell(q: middle.q + row.first + column, r: middle.r + index - lastRow))
            }
        }
        return cells
    }

    /// Whether the Mercator position (`x`, `y`) is within the reach.
    func holds(x: Double, y: Double) -> Bool {
        let centre = MercatorHexGrid.centre(of: middle)
        let dx = (x - centre.x) / MercatorHexGrid.radius, dy = (y - centre.y) / MercatorHexGrid.radius
        return dx * dx + dy * dy <= Double(3 * reach)
    }
}

/// One stretch of a worn path in a piece: how worn, and its points as whole steps from the middle hex's centre.
nonisolated struct WatchWornPath: Codable, Hashable, Sendable {
    /// `WornLevel`'s raw value: 0 faded, 1 trodden, 2 worn, 3 well worn.
    let level: Int
    /// Each point's x and y as two whole numbers of two bytes, low byte first.
    let steps: Data

    static let levels = 0...3
    /// The steps in one hex radius: about 1.1 m each at 45°.
    static let stepsPerRadius = 16.0

    /// A stretch through `points` (Mercator), measured from `middle`; nil with fewer than two points or one too far away.
    init?(level: Int, points: [(x: Double, y: Double)], from middle: HexCell) {
        guard Self.levels.contains(level), points.count >= 2 else { return nil }
        let centre = MercatorHexGrid.centre(of: middle), step = MercatorHexGrid.radius / Self.stepsPerRadius
        var bytes = Data(capacity: points.count * 4)
        for point in points {
            for value in [(point.x - centre.x) / step, (point.y - centre.y) / step] {
                guard let whole = Int16(exactly: value.rounded()) else { return nil }
                let bits = UInt16(bitPattern: whole)
                bytes.append(UInt8(bits & 0xFF))
                bytes.append(UInt8(bits >> 8))
            }
        }
        self.level = level
        steps = bytes
    }

    /// How many points it has.
    var count: Int { steps.count / 4 }

    /// Whether it reads as a stretch.
    var isSound: Bool { Self.levels.contains(level) && steps.count >= 8 && steps.count.isMultiple(of: 4) }

    /// Its points in Mercator units, measured from `middle`.
    func points(from middle: HexCell) -> [(x: Double, y: Double)] {
        let centre = MercatorHexGrid.centre(of: middle), step = MercatorHexGrid.radius / Self.stepsPerRadius
        let bytes = [UInt8](steps)
        func whole(at index: Int) -> Double {
            Double(Int16(bitPattern: UInt16(bytes[index]) | UInt16(bytes[index + 1]) << 8))
        }
        return stride(from: 0, to: bytes.count - 3, by: 4).map {
            (centre.x + whole(at: $0) * step, centre.y + whole(at: $0 + 2) * step)
        }
    }
}

/// Sprout's look for the watch's map: the body, what is worn and the colours, as the widget's look says them, with the
/// same keys. Never the state or the feeling, which say how the day goes, nor the name.
nonisolated struct WatchSproutLook: Codable, Hashable, Sendable {
    var bodyStyleRaw: String
    var bodyColorHex: String?
    var accessoryRaw: String
    var accessoryColorHex: String?
    var scarfColorHex: String?
    var capColorHex: String?
    var sideItemRaw: String?
    var sideItemColorHex: String?
    var items: [Item]?
    var hairRaw: String?
    var hairColorHex: String?
    var eyesRaw: String?
    var eyeColorHex: String?
    var patternRaw: String?
    var faceRaw: String?
    var faceColorHex: String?

    /// One worn piece the person drew, as the widget's look holds it.
    struct Item: Codable, Hashable, Sendable {
        var x: Int
        var y: Int
        var width: Int
        var height: Int
        var palette: [String]
        var pixels: [Int]
        var coversHead: Bool
    }
}

/// The body of a ``WatchLink/Kind/map`` message.
nonisolated struct WatchMapPiece: Codable, Hashable, Sendable {
    /// The middle hex, under the rounded position the watch asked about, and the reach (``WatchHexDisc``).
    let q: Int
    let r: Int
    let reach: Int
    /// Two hexes a byte in the disc's order, low half first: two bits of ``WatchForest``, then one for water.
    let forest: Data
    /// The worn paths, most worn first. Nil for none.
    var worn: [WatchWornPath]?
    /// Sprout's look. Nil draws the plain one.
    var look: WatchSproutLook?
    /// Which map it was cut from (``WatchContext/mapID``): a made-up id, new after Delete map history. Nil before the first,
    /// and from an earlier build.
    var mapID: UUID?

    /// How far a piece reaches, in metres.
    static let metres = 2_000.0
    /// The most stretches of worn path, and the most points in all of them.
    static let maxPaths = 300
    static let maxPathPoints = 4_000
    /// The bit that says water.
    private static let water: UInt8 = 4

    /// The piece over `disc`, with each hex's forest and water as `ground` says.
    init(disc: WatchHexDisc, worn: [WatchWornPath], look: WatchSproutLook?, ground: (HexCell) -> (forest: WatchForest, isWater: Bool)) {
        q = disc.middle.q
        r = disc.middle.r
        reach = disc.reach
        var bytes = [UInt8](repeating: 0, count: (disc.count + 1) / 2)
        for (index, cell) in disc.cells.enumerated() {
            let ground = ground(cell)
            let half = ground.forest.rawValue | (ground.isWater ? Self.water : 0)
            bytes[index / 2] |= index.isMultiple(of: 2) ? half : half << 4
        }
        forest = Data(bytes)
        self.worn = worn.isEmpty ? nil : worn
        self.look = look
    }

    /// The hex at `place` in the disc's order, as packed.
    fileprivate static func half(_ bytes: [UInt8], at place: Int) -> (forest: WatchForest, isWater: Bool) {
        let half = place.isMultiple(of: 2) ? bytes[place / 2] & 0xF : bytes[place / 2] >> 4
        return (WatchForest(rawValue: half & 3) ?? .wild, half & water != 0)
    }
}

/// A piece opened for drawing: ask it about a hex, or walk its hexes and worn paths. Nil when the piece makes no sense.
nonisolated struct WatchMapArea: Hashable, Sendable {
    /// The piece as it came.
    let piece: WatchMapPiece
    /// Its hexes.
    let disc: WatchHexDisc
    private let bytes: [UInt8]

    init?(_ piece: WatchMapPiece) {
        let far = 1 << 24
        guard abs(piece.q) < far, abs(piece.r) < far,
              let disc = WatchHexDisc(middle: HexCell(q: piece.q, r: piece.r), reach: piece.reach),
              piece.forest.count == (disc.count + 1) / 2 else { return nil }
        let worn = piece.worn ?? []
        guard worn.count <= WatchMapPiece.maxPaths, worn.allSatisfy(\.isSound),
              worn.reduce(0, { $0 + $1.count }) <= WatchMapPiece.maxPathPoints else { return nil }
        self.piece = piece
        self.disc = disc
        bytes = [UInt8](piece.forest)
    }

    /// The middle of the piece.
    var middle: GeoPoint { MercatorHexGrid.centreGeo(of: disc.middle) }

    /// Sprout's look, or nil for the plain one.
    var look: WatchSproutLook? { piece.look }

    /// What `cell` is, or nil outside the piece, where the watch knows nothing.
    func ground(at cell: HexCell) -> (forest: WatchForest, isWater: Bool)? {
        disc.place(of: cell).map { WatchMapPiece.half(bytes, at: $0) }
    }

    /// The worn paths, most worn first, their points in Mercator units.
    var wornPaths: [(level: Int, points: [(x: Double, y: Double)])] {
        (piece.worn ?? []).map { ($0.level, $0.points(from: disc.middle)) }
    }
}
