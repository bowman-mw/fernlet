import Foundation

/// The look of one hex of a height-coloured map: its colour band and its shade step (``WorldHeightLook``). Two small
/// whole numbers, so a map draws a handful of fills and never one per hex.
public nonisolated struct WorldHeightHexLook: Hashable, Sendable {
    /// The colour band, 0 (lowland green) to 7 (snow).
    public let band: Int
    /// The shade step, -2 (deep shadow) to +2 (brightly lit).
    public let shade: Int

    /// Low, level ground: the look land has with no heights at all.
    public static let flat = WorldHeightHexLook(band: 0, shade: 0)

    /// A look, held to the bands and steps there are.
    public init(band: Int, shade: Int) {
        self.band = min(max(band, 0), WorldHeightLook.bandCount - 1)
        self.shade = min(max(shade, WorldHeightLook.shadeSteps.lowerBound), WorldHeightLook.shadeSteps.upperBound)
    }

    /// The look packed into one byte (band times five, plus the shade step from 0), for a per-hex cache.
    public var code: UInt8 { UInt8(band * WorldHeightLook.shadeSteps.count + shade - WorldHeightLook.shadeSteps.lowerBound) }

    /// The look a ``code`` stands for; a byte that is no code reads as ``flat``.
    public init(code: UInt8) {
        let steps = WorldHeightLook.shadeSteps.count
        guard Int(code) < WorldHeightLook.bandCount * steps else { self = .flat; return }
        self.init(band: Int(code) / steps, shade: Int(code) % steps + WorldHeightLook.shadeSteps.lowerBound)
    }

    /// Whether the hex draws exactly as it would with no heights: one of the two lowland bands, which share a colour,
    /// and no shade.
    public var drawsAsToday: Bool { band <= 1 && shade == 0 }
}

/// Reads one copy of the ``WorldHeightOverview`` many times in a row, for a map that asks for thousands of hexes in
/// one go: it holds the tiles it has touched, so a read is arithmetic and an array lookup, not a lock. A value: each
/// drawing makes its own and lets it go; the overview's own cache keeps the decoded tiles between drawings.
///
/// A height is read **between** cells (bilinear, from the four cell centres round the point), so two points one hex
/// apart never land in the same cell and read the same value. The sea counts as 0 m, as the approved pictures drew it.
public nonisolated struct WorldHeightSampler: Sendable {
    /// The most tiles one sampler holds before it starts afresh (a screen touches a handful).
    public static let maxHeldTiles = 32

    /// The level it reads (0 is the finest).
    public let level: Int
    private let overview: WorldHeightOverview
    private let copy: WorldHeightOverview.Level
    private let side: Int
    private let step: Int
    private var held: [Int: WorldHeightTile?] = [:]
    private var lastNumber = -1
    private var lastTile: WorldHeightTile?

    /// A sampler of `level` of `overview`; nil when the file holds no such level.
    public init?(overview: WorldHeightOverview, level: Int) {
        guard overview.levels.indices.contains(level), overview.tileSide > 0 else { return nil }
        self.overview = overview
        self.level = level
        copy = overview.levels[level]
        side = overview.tileSide
        step = overview.stepMetres
    }

    /// A sampler of the level whose cells are closest in size to hexes `across` wide (flat side to flat side, in
    /// normalised Web Mercator units, where the whole world is 1 across): a finer copy read once per hex is noisy.
    public init?(overview: WorldHeightOverview, hexAcross across: Double) {
        self.init(overview: overview, level: overview.level(nearestArcSeconds: across * 360 * 3600))
    }

    /// The height of the cell at `row`, `column` in metres, 0 at sea. The column wraps round the world; a row past
    /// either pole reads the last row.
    public mutating func cell(row: Int, column: Int) -> Double {
        let row = min(max(row, 0), copy.rows - 1)
        var column = column % copy.columns
        if column < 0 { column += copy.columns }
        let number = row / side * copy.tilesAcross + column / side
        if number != lastNumber {
            if let known = held[number] {
                lastTile = known
            } else {
                if held.count >= Self.maxHeldTiles { held = [:] }
                lastTile = overview.tile(number, level: level)
                held[number] = .some(lastTile)
            }
            lastNumber = number
        }
        return Double(lastTile?.metres(row: row % side, column: column % side, step: step) ?? 0)
    }

    /// The height at a place in metres, read between the four cell centres round it; 0 for a place that is not a
    /// number.
    public mutating func height(latitude: Double, longitude: Double) -> Double {
        guard latitude.isFinite, longitude.isFinite else { return 0 }
        let seconds = Double(copy.arcSeconds)
        let down = (90 - min(max(latitude, -90), 90)) * 3600 / seconds - 0.5
        let along = (AtlasGrid.normalised(longitude) + 180) * 3600 / seconds - 0.5
        let row = down.rounded(.down), column = along.rounded(.down)
        let south = down - row, east = along - column
        let north = cell(row: Int(row), column: Int(column)) * (1 - east) + cell(row: Int(row), column: Int(column) + 1) * east
        let below = cell(row: Int(row) + 1, column: Int(column)) * (1 - east) + cell(row: Int(row) + 1, column: Int(column) + 1) * east
        return north * (1 - south) + below * south
    }

    /// The height at the normalised Web Mercator point (`x`, `y`) in metres; `x` may be any turn round the world.
    public mutating func height(x: Double, y: Double) -> Double {
        let point = WebMercator.geo(x: x - x.rounded(.down), y: y)
        return height(latitude: point.latitude, longitude: point.longitude)
    }

    /// The look of the hex centred on the Mercator point (`x`, `y`), `across` wide (flat side to flat side, Mercator
    /// units): its band from the height at its centre and the tree line there, its shade from the heights one hex to
    /// the east, west, north and south. The same hex gets the same look wherever the map looks from.
    public mutating func hexLook(x: Double, y: Double, across: Double) -> WorldHeightHexLook {
        guard x.isFinite, y.isFinite, across.isFinite, across > 0 else { return .flat }
        let centre = WebMercator.geo(x: x - x.rounded(.down), y: y)
        let metres = across / WebMercator.unitsPerMetre(at: centre.latitude)
        let band = WorldHeightLook.band(height: height(latitude: centre.latitude, longitude: centre.longitude),
                                        treeLine: WorldHeightLook.treeLine(at: centre))
        let shade = WorldHeightLook.shadeStep(east: height(x: x + across, y: y), west: height(x: x - across, y: y),
                                              north: height(x: x, y: y - across), south: height(x: x, y: y + across),
                                              spacing: metres, exaggeration: WorldHeightLook.exaggeration(cellMetres: metres))
        return WorldHeightHexLook(band: band, shade: shade)
    }
}
