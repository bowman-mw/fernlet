import Foundation

/// Which river tile each hex of one zoom detail draws (owner, 2026-12-27: "a standard set of tiles ... with land on
/// the sides. Think of the tiles from Carcassonne").
///
/// A tile is the set of the hex's six sides a river crosses, plus whether a small lake lies in it. Both hexes of a side
/// always agree, so tiles laid side by side make one unbroken river. Turned round, the 63 sets of sides are the 13
/// shapes of the set: a spring, two bends, a straight, and the ways three to six rivers meet.
public nonisolated struct WorldRiverTiles: Sendable, Equatable {
    /// The steps to a hex's neighbours, side 0 to the east and on clockwise as drawn (y runs south).
    public static let steps: [HexCell] = [HexCell(q: 1, r: 0), HexCell(q: 0, r: 1), HexCell(q: -1, r: 1),
                                          HexCell(q: -1, r: 0), HexCell(q: 0, r: -1), HexCell(q: 1, r: -1)]
    /// The share of a hex a lake must cover to be drawn on it.
    public static let lakeShare = 0.12

    /// The sides each hex's river crosses: bit `i` is side `i` of ``steps``. Never zero.
    public private(set) var sides: [HexCell: UInt8] = [:]
    /// The hexes holding a lake smaller than a hex.
    public private(set) var lakes: Set<HexCell> = []

    /// No river and no lake.
    public static let none = WorldRiverTiles()

    private init() {}

    /// The tiles of `regions` on `detail`'s hexes; none farther out than State. Runs off the main actor.
    public init(regions: [WorldMapRegion], detail: AtlasZoomDetail) {
        guard Self.shortestRiver(at: detail) != nil else { return }
        let grid = detail.hexGrid
        // Bounded: the regions held, each with its own caps.
        for region in regions {
            for river in region.rivers where Self.draws(river, at: detail) { add(river.points, in: grid) }
        }
        matchEndsOfTheWorld(turn: Self.hexesRound(grid))
        removeTriangles()
        findLakes(in: regions, grid: grid)
    }

    /// The shortest river `detail` draws, in kilometres, so a far zoom is not a tangle; nil where none are drawn.
    public static func shortestRiver(at detail: AtlasZoomDetail) -> Int? {
        switch detail.halfSteps {
        case ..<3: nil
        case 3...6: 15
        case 7: 5
        default: 0
        }
    }

    /// The least typical width, in metres, of the rivers State draws.
    public static let stateWidth = 30
    /// A river this many kilometres long shows at State however its width is mapped.
    public static let stateLength = 200

    /// Whether `detail` draws `river`: long enough for it, and at State one of the bigger rivers (owner, 2026-12-27:
    /// "only the bigger rivers at State zoom"). Length alone won't do: a short, wide river joins two longer ones, and
    /// many long ones are streams.
    public static func draws(_ river: WorldMapRegion.River, at detail: AtlasZoomDetail) -> Bool {
        guard let shortest = shortestRiver(at: detail), river.kilometres >= shortest else { return false }
        return detail.level != .state || river.metresWide >= stateWidth || river.kilometres >= stateLength
    }

    /// Adds one river's course. A side crossed an even number of times is not crossed at all, so a bend that dips into a
    /// neighbour and comes straight back leaves no mark. An end on the 180-degree line, coming from the west, goes on
    /// into the hex where the river's next piece begins; that piece adds nothing, as two joins could cancel out.
    private mutating func add(_ course: [GeoPoint], in grid: WorldViewHexGrid) {
        var crossed: [Side: Bool] = [:]
        var last = course.first.flatMap { Self.hexPastLine($0, in: grid) }, before: (x: Double, y: Double)?
        // Bounded: the course's points, each stretch cut into steps of a fifth of a hex's radius.
        for point in course {
            let unit = WebMercator.unit(point), from = before ?? (unit.x, unit.y)
            let length = ((unit.x - from.x) * (unit.x - from.x) + (unit.y - from.y) * (unit.y - from.y)).squareRoot()
            let count = max(1, Int((length / (grid.radius * 0.2)).rounded(.up)))
            for index in 1...count {
                let share = Double(index) / Double(count)
                let hex = grid.cell(x: from.x + (unit.x - from.x) * share, y: from.y + (unit.y - from.y) * share)
                if let last, last != hex { Self.walk(from: last, to: hex) { crossed[$0, default: false].toggle() } }
                last = hex
            }
            before = (unit.x, unit.y)
        }
        if let last, let past = course.last.flatMap({ Self.hexPastLine($0, in: grid) }) {
            Self.walk(from: last, to: past) { crossed[$0, default: false].toggle() }
        }
        for (side, isCrossed) in crossed where isCrossed {
            let there = Self.neighbour(of: side.hex, side.index)
            sides[side.hex, default: 0] |= 1 << UInt8(side.index)
            sides[there, default: 0] |= 1 << UInt8(side.index + 3)
        }
    }

    /// How many columns of hexes go round the world. It is never quite a whole number, so a hex and its copy a turn away
    /// lie up to half a hex apart; the world view takes them for one (`WorldViewCamera.canonical`).
    private static func hexesRound(_ grid: WorldViewHexGrid) -> Int { Int((1 / (3.0.squareRoot() * grid.radius)).rounded()) }

    /// For a point at 180 degrees east, the hex that holds it as 180 west, numbered on from the east's: the hex the point
    /// is in, or one touching it. Nil for any other point.
    private static func hexPastLine(_ point: GeoPoint, in grid: WorldViewHexGrid) -> HexCell? {
        guard point.longitude == 180 else { return nil }
        let west = grid.cell(x: 0, y: WebMercator.unit(point).y)
        return HexCell(q: west.q + hexesRound(grid), r: west.r)
    }

    /// Gives the hexes by the 180-degree line the sides of their copies `turn` columns away, so both numbers of a hex
    /// answer alike. Three columns at each end, so ``removeTriangles()`` finds the same rings on both.
    private mutating func matchEndsOfTheWorld(turn: Int) {
        // Bounded: the river hexes.
        for (hex, crossed) in sides {
            let column = Double(hex.q) + Double(hex.r) / 2
            if column < 3 { sides[HexCell(q: hex.q + turn, r: hex.r), default: 0] |= crossed }
            if column > Double(turn) - 3 { sides[HexCell(q: hex.q - turn, r: hex.r), default: 0] |= crossed }
        }
    }

    /// One side between two hexes, named once: from the hex that has it as side 0, 1 or 2.
    private struct Side: Hashable {
        let hex: HexCell
        let index: Int
    }

    /// Hands `cross` each side between `start` and `end`, neighbour by neighbour (nearly always one).
    private static func walk(from start: HexCell, to end: HexCell, cross: (Side) -> Void) {
        var here = start
        // Bounded: a step is a fifth of a radius, so two hexes at most lie between.
        for _ in 0..<3 where here != end {
            let nearest = (0..<6).min { distance(neighbour(of: here, $0), end) < distance(neighbour(of: here, $1), end) } ?? 0
            let there = neighbour(of: here, nearest)
            cross(nearest < 3 ? Side(hex: here, index: nearest) : Side(hex: there, index: nearest - 3))
            here = there
        }
    }

    /// The hex across side `index` of `hex`.
    static func neighbour(of hex: HexCell, _ index: Int) -> HexCell {
        let step = steps[index % 6]
        return HexCell(q: hex.q + step.q, r: hex.r + step.r)
    }

    /// Hexes between `a` and `b`.
    private static func distance(_ a: HexCell, _ b: HexCell) -> Int {
        let q = Int(a.q) - Int(b.q), r = Int(a.r) - Int(b.r)
        return (abs(q) + abs(r) + abs(q + r)) / 2
    }

    /// Opens every ring of three hexes round one corner, which two rivers side by side would draw as a blot: one side
    /// goes, the one whose two hexes have the most, and all three stay joined.
    private mutating func removeTriangles() {
        let order = sides.keys.sorted { ($0.r, $0.q) < ($1.r, $1.q) }
        // Bounded: the river hexes, six corners each.
        for hex in order {
            for index in 0..<6 {
                let next = (index + 1) % 6, a = Self.neighbour(of: hex, index), b = Self.neighbour(of: hex, next)
                guard has(hex, index), has(hex, next), has(a, (index + 2) % 6) else { continue }
                let ring = [(hex, index, a), (hex, next, b), (a, (index + 2) % 6, b)]
                guard let busiest = ring.max(by: { busy($0.0) + busy($0.2) < busy($1.0) + busy($1.2) }) else { continue }
                sides[busiest.0]? &= ~(1 << UInt8(busiest.1))
                sides[busiest.2]? &= ~(1 << UInt8((busiest.1 + 3) % 6))
            }
        }
    }

    /// Whether a river crosses side `index` of `hex`.
    private func has(_ hex: HexCell, _ index: Int) -> Bool { (sides[hex] ?? 0) >> UInt8(index) & 1 == 1 }

    /// How many sides of `hex` a river crosses.
    private func busy(_ hex: HexCell) -> Int { (sides[hex] ?? 0).nonzeroBitCount }

    /// Finds the hexes whose lakes, each smaller than the hex, cover ``lakeShare`` of it together. (A bigger lake is
    /// whole water hexes, from the bundled map.)
    private mutating func findLakes(in regions: [WorldMapRegion], grid: WorldViewHexGrid) {
        var covered: [HexCell: Double] = [:]
        // Bounded: the regions held, maxFeatures lakes each.
        for lake in regions.lazy.flatMap(\.lakes) {
            let across = grid.groundAcrossMetres(at: lake.centre.latitude), hexArea = across * across * 3.0.squareRoot() / 2
            guard lake.area < hexArea else { continue }
            covered[grid.cell(containing: lake.centre), default: 0] += lake.area / hexArea
        }
        lakes = Set(covered.filter { $0.value >= Self.lakeShare }.keys)
    }
}
