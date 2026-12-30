import Foundation

/// Reads the land files of a ``WorldHeightField`` many times in a row, for a map that asks for thousands of small hexes
/// in one go: ``WorldHeightSampler``'s twin for the closest zooms. It holds the square degrees it has touched, so a read
/// is arithmetic and an array lookup, not a lock. A value: each drawing makes its own and lets it go; the field keeps
/// the unpacked tiles between drawings, at most ``WorldHeightField/maxCachedTiles`` of them.
///
/// **One value per hex.** A hex wider than a 460 m cell reads blocks of 2 x 2 or 4 x 4 cells
/// (``cellsPerBlock(hexAcross:)``), because a finer grid read once per hex is noisy. A block's value leans toward its top
/// (``leaningToTop(mean:highest:)``) as a cell of the overview does, so a range keeps its rock and snow as the map goes
/// in. A hex as small as a cell reads plain cells.
///
/// **Water.** A lake counts at the height the file holds for it, near its shore's, so no cliff is drawn round a mountain
/// lake; the sea is 0 m.
///
/// **Where no land file is** it answers nil, and the map asks the overview instead: the edge between the two shows as it
/// falls (the owner's pick 5 of 2026-12-28).
public nonisolated struct WorldFineHeightSampler: Sendable {
    /// The most square degrees one sampler holds before it starts afresh (a screen touches a dozen at most).
    public static let maxHeldTiles = 32
    /// The blocks there are, in cells along a side, widest first. Each divides ``WorldLandTile/side``.
    static let blockSizes = [4, 2, 1]

    /// One square degree the sampler has touched.
    private struct Held {
        /// Its tile; nil where the land file says there is only sea.
        let tile: WorldLandTile?
        /// The blocks worked out so far, row by row; NaN where not yet. Empty for the sea.
        var blocks: [Float]
    }

    private let field: WorldHeightField
    private var coarse: WorldHeightSampler?
    /// Cells along a side of a block, and blocks along a side of a square degree.
    private let cells: Int, side: Int
    private var held: [Held] = []
    /// Where each square degree touched sits in ``held``; -1 for one with no land file.
    private var places: [Int: Int] = [:]
    private var lastDegree = -1
    private var lastPlace = -1

    /// A sampler of `field` for hexes `across` wide (flat side to flat side, in normalised Web Mercator units, where the
    /// whole world is 1 across). `overview` fills in beside a land file's edge.
    public init(field: WorldHeightField, overview: WorldHeightOverview?, hexAcross across: Double) {
        self.field = field
        coarse = overview.flatMap { WorldHeightSampler(overview: $0, level: 0) }
        cells = Self.cellsPerBlock(hexAcross: across)
        side = WorldLandTile.side / cells
    }

    /// Cells along a side of the block a hex `across` wide reads: the widest of ``blockSizes`` no wider than the hex.
    public static func cellsPerBlock(hexAcross across: Double) -> Int {
        let wide = across * 360 * Double(WorldLandTile.side)
        return blockSizes.first { Double($0) <= wide } ?? 1
    }

    /// What a block with this average and this highest cell counts as: 45 % and 55 %, as a cell of the bundled overview
    /// does (the owner's pick 1 of 2026-12-28).
    static func leaningToTop(mean: Double, highest: Double) -> Double { 0.45 * mean + 0.55 * highest }

    /// The look of the hex centred on the Mercator point (`x`, `y`), `across` wide, as
    /// ``WorldHeightSampler/hexLook(x:y:across:)`` works it out; nil where no land file holds its centre.
    public mutating func hexLook(x: Double, y: Double, across: Double) -> WorldHeightHexLook? {
        guard let ground = heights(x: x, y: y, across: across) else { return nil }
        return WorldHeightHexLook(x: x, y: y, across: across, height: ground.here, east: ground.east, west: ground.west,
                                  north: ground.north, south: ground.south)
    }

    /// The height in metres of the hex centred on the Mercator point (`x`, `y`), `across` wide, and its smooth shade
    /// (``WorldHeightLook/shade(east:west:north:south:spacing:exaggeration:)``), for a map with steps of its own (the
    /// Home fog); nil where no land file holds its centre.
    public mutating func ground(x: Double, y: Double, across: Double) -> (height: Double, shade: Double)? {
        guard let ground = heights(x: x, y: y, across: across) else { return nil }
        let metres = across / WebMercator.unitsPerMetre(at: WebMercator.geo(x: x - x.rounded(.down), y: y).latitude)
        return (ground.here, WorldHeightLook.shade(east: ground.east, west: ground.west, north: ground.north, south: ground.south,
                                                   spacing: metres, exaggeration: WorldHeightLook.exaggeration(cellMetres: metres)))
    }

    /// The heights at (`x`, `y`) and `across` to its east, west, north and south; nil where no land file holds the middle.
    private mutating func heights(x: Double, y: Double, across: Double) -> (here: Double, east: Double, west: Double, north: Double, south: Double)? {
        guard x.isFinite, y.isFinite, across.isFinite, across > 0,
              let height = self.height(x: x, y: y), let east = self.height(x: x + across, y: y, beside: height),
              let west = self.height(x: x - across, y: y, beside: height), let north = self.height(x: x, y: y - across, beside: height),
              let south = self.height(x: x, y: y + across, beside: height) else { return nil }
        return (height, east, west, north, south)
    }

    /// The height at the normalised Web Mercator point (`x`, `y`) in metres, read between the four block middles round it;
    /// nil where no land file is. `x` may be any turn round the world.
    public mutating func height(x: Double, y: Double) -> Double? { height(x: x, y: y, beside: nil) }

    /// The height at (`x`, `y`): from the land files, and from the overview where they have none, but only next to a place
    /// that has (`known`, that place's height, which also stands in where there is no overview).
    private mutating func height(x: Double, y: Double, beside known: Double?) -> Double? {
        guard x.isFinite, y.isFinite else { return nil }
        let point = WebMercator.geo(x: x - x.rounded(.down), y: y)
        let down = (90 - point.latitude) * Double(side), along = (point.longitude + 180) * Double(side)
        let here = block(row: Int(down), column: Int(along))
        guard let spare = here ?? known else { return nil }
        guard here != nil else { return coarse?.height(latitude: point.latitude, longitude: point.longitude) ?? spare }
        let row = (down - 0.5).rounded(.down), column = (along - 0.5).rounded(.down)
        let south = down - 0.5 - row, east = along - 0.5 - column, top = Int(row), left = Int(column)
        let north = filled(top, left, spare) * (1 - east) + filled(top, left + 1, spare) * east
        let below = filled(top + 1, left, spare) * (1 - east) + filled(top + 1, left + 1, spare) * east
        return north * (1 - south) + below * south
    }

    /// The block at `row`, `column`, or the overview's height at its middle, or `spare` with no overview.
    private mutating func filled(_ row: Int, _ column: Int, _ spare: Double) -> Double {
        if let block = block(row: row, column: column) { return block }
        let latitude = 90 - (Double(row) + 0.5) / Double(side), longitude = (Double(column) + 0.5) / Double(side) - 180
        return coarse?.height(latitude: latitude, longitude: longitude) ?? spare
    }

    /// The value of the block at `row` (down from the north pole) and `column` (east from 180 degrees west, wrapping), or
    /// nil where no land file is.
    private mutating func block(row: Int, column: Int) -> Double? {
        let row = min(max(row, 0), 180 * side - 1), round = 360 * side
        let column = (column % round + round) % round
        let degree = row / side * 360 + column / side
        if degree != lastDegree { (lastDegree, lastPlace) = (degree, place(of: degree)) }
        guard lastPlace >= 0 else { return nil }
        guard let tile = held[lastPlace].tile else { return 0 }
        let number = row % side * side + column % side
        let known = held[lastPlace].blocks[number]
        guard known.isNaN else { return Double(known) }
        let made = Self.value(of: tile, row: row % side * cells, column: column % side * cells, cells: cells)
        held[lastPlace].blocks[number] = Float(made)
        return made
    }

    /// Where the square degree `degree` (numbered east, then south, from the north-west corner of the world) sits in
    /// ``held``, taking it from the field the first time; -1 with no land file there.
    private mutating func place(of degree: Int) -> Int {
        if let known = places[degree] { return known }
        if places.count >= Self.maxHeldTiles { (held, places) = ([], [:]) }
        let south = 89 - degree / 360, west = degree % 360 - 180
        let tile = field.fineTile(south: south, west: west)
        guard tile != nil || field.hasFine(at: GeoPoint(Double(south) + 0.5, Double(west) + 0.5)) else {
            places[degree] = -1
            return -1
        }
        held.append(Held(tile: tile, blocks: tile == nil ? [] : [Float](repeating: .nan, count: side * side)))
        places[degree] = held.count - 1
        return held.count - 1
    }

    /// What the `cells` x `cells` block of `tile` with its north-west cell at `row`, `column` counts as. The sea takes no
    /// part unless the block is all sea. Bounded: 16 cells.
    private static func value(of tile: WorldLandTile, row: Int, column: Int, cells: Int) -> Double {
        guard cells > 1 else { return Double(tile.level(row: row, column: column)) }
        var sum = 0, count = 0, highest = Int.min
        for down in 0..<cells {
            for along in 0..<cells where tile.ground(row: row + down, column: column + along) != .sea {
                let level = tile.level(row: row + down, column: column + along)
                sum += level
                count += 1
                highest = max(highest, level)
            }
        }
        guard count > 0 else { return 0 }
        return leaningToTop(mean: Double(sum) / Double(count), highest: Double(highest))
    }
}
