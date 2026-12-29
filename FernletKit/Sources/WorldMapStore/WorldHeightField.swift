import Foundation
import Synchronization

/// The ground's height anywhere: from a land file (``WorldLandRegion``, a cell every 460 m) where one is on the phone,
/// from the bundled ``WorldHeightOverview`` (3.7 km) everywhere else. The one height source the maps and the fog share.
///
/// **Heights only.** It takes land files but hands on none of their peaks or parks, nor any river or road, so whatever
/// holds a field can learn how high the ground is and nothing else from what was downloaded.
///
/// **Water.** The sea is 0 m. A lake is about as high as its shore (``WorldLandTile/level(row:column:)``), so a slope
/// beside a mountain lake is no cliff; from the overview a lake is 0 m, as ``WorldHeightSampler`` has it.
///
/// **Where the two meet**, inside a land file's edge, the last half cell blends into the overview, whose heights lean
/// toward the top; outside the edge the overview answers alone, so a step may show there.
///
/// **Lookups** are safe from any actor, all at once. Each unpacks the tiles it needs outside the lock and keeps them.
/// A loop over thousands of places should hold ``fineTile(south:west:)`` itself, as ``WorldHeightSampler`` holds the
/// overview's, rather than take a lock for each.
///
/// **Memory.** Beside the packed files, at most ``maxCachedTiles`` unpacked tiles (115 KB each, 130 KB with water), the
/// longest unread going first; ``forgetTiles()`` lets them go. A damaged tile counts as not here.
public nonisolated final class WorldHeightField: Sendable {
    /// The most land-file tiles held unpacked at once.
    public static let maxCachedTiles = 64
    /// The widest circle ``meanHeight(around:radius:)`` averages, in metres.
    public static let maxMeanRadius = 5_000.0
    /// The furthest from the equator it averages, in degrees: about where the maps end. Nearer a pole a circle would
    /// hold too many cells.
    public static let maxMeanLatitude = 85.0
    /// Cells of a land file from pole to pole.
    private static let rows = 180 * WorldLandTile.side
    /// Cells of a land file round the world.
    private static let columns = 360 * WorldLandTile.side

    private let overview: WorldHeightOverview?
    /// The land files, by ``corner(south:west:)``.
    private let regions: [Int: WorldLandRegion]
    private let cache = Mutex(WorldHeightTileCache<WorldLandTile>(limit: WorldHeightField.maxCachedTiles))

    /// A field over `overview`, finer where `regions` lie. Two files of one square: the later counts.
    public init(overview: WorldHeightOverview?, regions: [WorldLandRegion]) {
        self.overview = overview
        self.regions = Dictionary(regions.map { (Self.corner(south: $0.south, west: $0.west), $0) }, uniquingKeysWith: { _, last in last })
    }

    /// The height at `point` in metres, read between the four cell middles round it; nil for a point that is not on the
    /// globe, and where there is neither a land file nor an overview.
    public func height(at point: GeoPoint) -> Double? {
        guard point.isValid else { return nil }
        var coarse = overview.flatMap { WorldHeightSampler(overview: $0, level: 0) }
        let home = Self.cell(of: point)
        guard let here = level(row: home.row, column: home.column) else {
            return coarse?.height(latitude: point.latitude, longitude: point.longitude)
        }
        let down = (90 - point.latitude) * Double(WorldLandTile.side) - 0.5
        let along = (point.longitude + 180) * Double(WorldLandTile.side) - 0.5
        let row = down.rounded(.down), column = along.rounded(.down)
        let read = { (row: Int, column: Int) -> Double in
            if let level = self.level(row: row, column: column) { return Double(level) }
            let middle = Self.middle(row: row, column: column)
            return coarse?.height(latitude: middle.latitude, longitude: middle.longitude) ?? Double(here)
        }
        let top = Int(row), left = Int(column), south = down - row, east = along - column
        let north = read(top, left) * (1 - east) + read(top, left + 1) * east
        let below = read(top + 1, left) * (1 - east) + read(top + 1, left + 1) * east
        return north * (1 - south) + below * south
    }

    /// Whether a land file answers at `point`, sea included.
    public func hasFine(at point: GeoPoint) -> Bool {
        guard point.isValid else { return false }
        let cell = Self.cell(of: point)
        return level(row: cell.row, column: cell.column) != nil
    }

    /// The average height within `radius` metres of `point`, from the cells whose middles lie there and the one that
    /// holds `point`: about 15 cells for 1 km at the equator, more to the north and south. From land files alone, never
    /// the overview, which is too coarse: nil when any of those cells is in no land file, when `radius` is not above 0
    /// and at most ``maxMeanRadius``, and past ``maxMeanLatitude``. Bounded by those two: under 6,000 cells.
    public func meanHeight(around point: GeoPoint, radius: Double) -> Double? {
        guard point.isValid, abs(point.latitude) <= Self.maxMeanLatitude, radius > 0, radius <= Self.maxMeanRadius else { return nil }
        let home = Self.cell(of: point), side = Double(WorldLandTile.side)
        let up = Int(radius * side / GeoPoint.metresPerDegree) + 1, across = Int(radius * side / point.metresPerDegreeLongitude) + 1
        var sum = 0, count = 0
        for row in (home.row - up)...(home.row + up) {
            for column in (home.column - across)...(home.column + across) {
                let isHome = row == home.row && column == home.column
                guard isHome || Self.middle(row: row, column: column).distance(to: point) <= radius else { continue }
                guard let level = level(row: row, column: column) else { return nil }
                sum += level
                count += 1
            }
        }
        return Double(sum) / Double(count)
    }

    /// The land file's tile whose south-west corner is `south`, `west` in whole degrees, unpacked or from the cache; nil
    /// where no land file is, where the tile has no land, and when it will not unpack.
    public func fineTile(south: Int, west: Int) -> WorldLandTile? {
        guard (-90..<90).contains(south), (-180..<180).contains(west), let region = regions[Self.corner(south: south, west: west)],
              let number = region.tileNumber(south: south, west: west), region.tileKind(number) != 0 else { return nil }
        let key = (south + 90) * 360 + west + 180
        if let known = cache.withLock({ $0.read(key) }) { return known }
        let tile = region.heightTile(number)
        cache.withLock { $0.keep(tile, under: key) }
        return tile
    }

    /// Lets every unpacked tile go, the overview's too. The next lookups unpack what they need.
    public func forgetTiles() {
        cache.withLock { $0.removeAll() }
        overview?.forgetTiles()
    }

    /// How many unpacked land-file tiles are held (the tests' proof of the bound).
    public var cachedTileCount: Int {
        cache.withLock { $0.count }
    }

    // MARK: Cells

    /// What names the 5 x 5 degree region holding the square degree at `south`, `west`.
    private static func corner(south: Int, west: Int) -> Int {
        (south + 90) / WorldLandRegion.tilesAcross * 72 + (west + 180) / WorldLandRegion.tilesAcross
    }

    /// The land-file cell holding `point`, which is on the globe. Rows run down from the north pole, columns east from
    /// 180 degrees west.
    private static func cell(of point: GeoPoint) -> (row: Int, column: Int) {
        (min(Int((90 - point.latitude) * Double(WorldLandTile.side)), rows - 1), Int((point.longitude + 180) * Double(WorldLandTile.side)) % columns)
    }

    /// The middle of the cell at `row`, `column`. The longitude may run past 180 degrees, as the column does.
    private static func middle(row: Int, column: Int) -> GeoPoint {
        GeoPoint(90 - (Double(row) + 0.5) / Double(WorldLandTile.side), (Double(column) + 0.5) / Double(WorldLandTile.side) - 180)
    }

    /// The level of the cell at `row`, `column` in metres (``WorldLandTile/level(row:column:)``); nil when no land file
    /// answers there. A row past a pole reads the last row; the column wraps round the world.
    private func level(row: Int, column: Int) -> Int? {
        let side = WorldLandTile.side, row = min(max(row, 0), Self.rows - 1), wrapped = column % Self.columns
        let column = wrapped < 0 ? wrapped + Self.columns : wrapped
        let south = 89 - row / side, west = column / side - 180
        guard let region = regions[Self.corner(south: south, west: west)], let number = region.tileNumber(south: south, west: west) else { return nil }
        guard region.tileKind(number) != 0 else { return 0 }
        return fineTile(south: south, west: west)?.level(row: row % side, column: column % side)
    }
}
