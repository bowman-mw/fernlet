import Foundation
import Synchronization

/// What a shore says lies at a point.
public nonisolated enum WorldShoreSurface: Sendable {
    /// Land.
    case land
    /// A lake or a river, from the shore's water squares.
    case inland
    /// The sea, from its finer coast.
    case sea
}

/// Something that says where land and water are, for drawing (N115, owner 2026-12-27).
///
/// A ``WorldShoreMask`` is one, ``WorldLayeredShore`` another (the full pack over the basic one), and ``WorldDrawnShore``
/// a third, which puts downloaded regions first. The passport's land rules take a ``WorldShoreMask`` itself, the basic
/// one in the app, so neither a downloaded region nor the full pack can ever change a stamp.
public nonisolated protocol WorldShoreReading: AnyObject, Sendable {
    /// Whether `point` is land.
    func isLand(at point: GeoPoint) -> Bool
    /// How much of the half-degree cell under `point` is land, 0...1, opening no tile.
    func landShare(at point: GeoPoint) -> Double
    /// What lies at `point`; ``WorldShoreSurface/land`` exactly where ``isLand(at:)``.
    func surface(at point: GeoPoint) -> WorldShoreSurface
    /// The side, in degrees, of the squares the lakes and rivers round `point` are kept in, counted from whole degrees;
    /// nil where there are none.
    func inlandSquare(at point: GeoPoint) -> Double?
    /// Lets every decoded tile go.
    func forgetTiles()
}

extension WorldShoreReading {
    /// A shore that keeps no lakes of its own: all its water is sea.
    public func surface(at point: GeoPoint) -> WorldShoreSurface { isLand(at: point) ? .land : .sea }
    /// None.
    public func inlandSquare(at point: GeoPoint) -> Double? { nil }
}

extension WorldShoreMask: WorldShoreReading {}

/// The land and water of one downloaded World region: the shore pack's own tiles (Docs/World-Shore-Pack.md), 25 of them,
/// each a degree on its side, so a region is never coarser than the map in the app.
nonisolated struct WorldRegionShore: Sendable {
    /// Tiles along a region's side.
    static let side = 5
    /// Tiles in a region.
    static let tileCount = side * side

    /// Each tile's coast kind: 0 all water, 1 all land, 2 stored. North to south, west to east, as in the pack.
    let coastKinds: [UInt8]
    /// Each tile's water code: 0 none, 1 stored at level 32, 2 stored at level 64.
    let waterCodes: [UInt8]
    /// The stored tiles, xz streams: the coast's, then the water's.
    let bodies: [Data]

    /// The shore in `bytes`, all of them: the 25 kinds, the 25 codes, a four-byte length for each stored tile, then
    /// the tiles. Nil when anything is off. Bounded: at most 50 tiles.
    init?(bytes: Data) {
        let head = [UInt8](bytes.prefix(2 * Self.tileCount))
        guard head.count == 2 * Self.tileCount, head.allSatisfy({ $0 <= 2 }) else { return nil }
        coastKinds = Array(head[..<Self.tileCount])
        waterCodes = Array(head[Self.tileCount...])
        let stored = coastKinds.count { $0 == 2 } + waterCodes.count { $0 != 0 }
        let lengths = [UInt8](bytes.dropFirst(head.count).prefix(4 * stored))
        guard lengths.count == 4 * stored else { return nil }
        var rest = bytes.dropFirst(head.count + lengths.count), bodies: [Data] = []
        for tile in 0..<stored {
            let length = (0..<4).reduce(0) { $0 | Int(lengths[4 * tile + $1]) << (8 * $1) }
            guard length > 0, length <= rest.count else { return nil }
            bodies.append(Data(rest.prefix(length)))
            rest = rest.dropFirst(length)
        }
        guard rest.isEmpty else { return nil }
        self.bodies = bodies
    }

    /// The coast (or the water) of tile `number`, decoded; nil when it isn't stored or won't decode.
    func decode(_ number: Int, water: Bool) -> WorldShoreTile? {
        let level = water ? WorldShoreMask.waterLevel(code: waterCodes[number]) : WorldShoreMask.coastLevel
        let slot = water ? coastKinds.count { $0 == 2 } + waterCodes[..<number].count { $0 != 0 }
            : coastKinds[..<number].count { $0 == 2 }
        guard bodies.indices.contains(slot),
              let raw = WorldShoreXZ.decode([UInt8](bodies[slot]), limit: WorldShoreTile.decodedLimit(level: level)) else { return nil }
        return WorldShoreTile(decoded: raw, level: level)
    }
}

/// The one place the drawn map asks for land and water (N115): a downloaded region where there is one, else `base`.
///
/// `base` is the app's ``WorldLayeredShore``: the full pack once it is on this iPhone, else the basic file in the app.
/// Safe from any actor; decoded tiles are held as ``WorldShoreMask`` holds its own, to the same bounds.
public nonisolated final class WorldDrawnShore: WorldShoreReading {
    private let base: any WorldShoreReading
    /// The downloaded tiles, by the shore pack's tile number.
    private let tiles: [Int: (shore: WorldRegionShore, number: Int)]
    private let cache = Mutex(WorldShoreTileCache())

    /// `regions` over `base`. Bounded: 25 tiles a region.
    public init(base: any WorldShoreReading, regions: [WorldMapRegion]) {
        self.base = base
        var tiles: [Int: (shore: WorldRegionShore, number: Int)] = [:]
        for region in regions {
            let north = region.square.south / 2 + WorldRegionShore.side - 1, west = region.square.west / 2
            for number in 0..<WorldRegionShore.tileCount {
                let row = 89 - (north - number / WorldRegionShore.side), column = west + number % WorldRegionShore.side + 180
                tiles[row * WorldShoreMask.tileColumns + column] = (region.shore, number)
            }
        }
        self.tiles = tiles
    }

    public func isLand(at point: GeoPoint) -> Bool { surface(at: point) == .land }

    public func surface(at point: GeoPoint) -> WorldShoreSurface {
        guard point.isValid else { return .sea }
        let place = WorldShoreMask.Place(point)
        guard let (shore, number) = tiles[place.tile] else { return base.surface(at: point) }
        switch shore.coastKinds[number] {
        case 0: return .sea
        case 1: break
        default:
            guard let coast = tile(place.tile, shore, number, water: false) else { return base.surface(at: point) }
            guard coast.isSet(north: place.north, east: place.east) else { return .sea }
        }
        guard shore.waterCodes[number] != 0 else { return .land }
        guard let water = tile(place.tile, shore, number, water: true) else { return base.surface(at: point) }
        return water.isSet(north: place.north, east: place.east) ? .inland : .land
    }

    public func inlandSquare(at point: GeoPoint) -> Double? {
        guard point.isValid else { return nil }
        guard let (shore, number) = tiles[WorldShoreMask.Place(point).tile] else { return base.inlandSquare(at: point) }
        return WorldShoreMask.squareSide(waterCode: shore.waterCodes[number])
    }

    /// Read from `base` alone: from this far a region says nothing it does not.
    public func landShare(at point: GeoPoint) -> Double { base.landShare(at: point) }

    public func forgetTiles() {
        cache.withLock { $0.removeAll() }
        base.forgetTiles()
    }

    /// A downloaded tile, from the cache or decoded now (outside the lock); nil when it won't decode.
    private func tile(_ key: Int, _ shore: WorldRegionShore, _ number: Int, water: Bool) -> WorldShoreTile? {
        let key = key * 2 + (water ? 1 : 0)
        if let known = cache.withLock({ $0.read(key) }) { return known }
        let decoded = shore.decode(number, water: water)
        cache.withLock { $0.keep(decoded, under: key) }
        return decoded
    }
}
