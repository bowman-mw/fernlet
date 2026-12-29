import Foundation
import Synchronization

/// The bundled heights overview, opened: the land's height all over the world, every 2 arc-minutes (3.7 km at the
/// equator), with three coarser copies for the wide zooms. The file is `WorldHeights.pack`, format `FWH1`, made by
/// `Scripts/map-store/build_heights_overview.py`, whose docstring is the format's contract. The heights are NOAA's
/// ETOPO 2022 (public domain, CC0-1.0), land only; a cell's value leans toward its highest point.
///
/// **Opening** reads the header and the table and refuses (``WorldHeightOverviewError``, never a trap) a wrong magic
/// or version, a level whose shape is not what its cell size gives, a kind over 2, and lengths that do not exactly
/// fill the file. Hand it mapped bytes: a tile is read only when a lookup needs it. It checks no checksum at runtime;
/// the tests pin ``expectedSHA256``.
///
/// **Levels.** ``levels`` lists the copies, finest first. A map reads the level whose cells are closest in size to
/// what it draws (``level(nearestArcSeconds:)``): a finer copy read at one point per hex is noisy.
///
/// **Lookups** are safe from any actor, all at once. ``height(at:level:)`` decodes at most one tile, and only when it
/// is not cached. Decoding runs outside the lock, so two readers missing one tile may both decode it (harmless: the
/// same answer, kept once).
///
/// **Memory.** The fixed parts take under 0.1 MB. At most ``maxCachedTiles`` decoded tiles are held, the longest
/// unread going first; a tile of the shipped file is 45 KB of heights and 3 KB of land bits at most, so the cache
/// holds about 3 MB when full. ``forgetTiles()`` empties it.
///
/// **A bad tile** (the xz stream fails, the bytes end early or run on, a cell that is not land carries a step, a
/// height leaves the 16-bit range) never traps and is not decoded again: its cells answer nil, as the sea does.
public nonisolated final class WorldHeightOverview: Sendable {
    /// The file's first four bytes.
    public static let magic: [UInt8] = Array("FWH1".utf8)
    /// The one format version this reader knows.
    public static let version: UInt16 = 1
    /// The whole file's cap: 12 MiB (owner, 2026-12-28). The builder refuses to write more, the tests fail more.
    public static let maxPackBytes = 12 * 1_048_576
    /// The shipped `WorldHeights.pack`'s SHA-256, in lowercase hex. Rebuilding the pack changes it on purpose, in the
    /// same commit.
    public static let expectedSHA256 = "b7f7b81e14667a985ce8b8f916916957572460760a3e22ca7ad066196af827dd"
    /// The most decoded tiles held at once.
    public static let maxCachedTiles = 64
    /// The most levels a file may hold (the shipped file has four).
    public static let maxLevels = 8
    /// The most cells on a tile's side (the shipped file's tiles are 150 a side).
    public static let maxTileSide = 256
    /// The most tiles all levels may hold together (the shipped file has 2,776).
    public static let maxTiles = 16_384
    /// The largest height step, in metres (the shipped file's is 10).
    public static let maxStepMetres = 100

    /// One copy of the world in the file: its cell size and its grid, which starts at 90° N, 180° W.
    public struct Level: Equatable, Sendable {
        /// A cell's side, in arc-seconds (120 is 2 arc-minutes).
        public let arcSeconds: Int
        /// Cells around the world.
        public let columns: Int
        /// Cells from the north pole to the south pole.
        public let rows: Int
        /// Tiles across.
        public let tilesAcross: Int
        /// Tiles down.
        public let tilesDown: Int
        /// Where this level's tiles start among all the file's tiles.
        let firstTile: Int

        /// How many tiles the level is cut into, across then down.
        public var tileCount: Int { tilesAcross * tilesDown }
    }

    /// The whole file, mapped; only the tiles asked for are ever touched.
    private let data: Data
    private let index: WorldHeightIndex
    private let cache = Mutex(WorldHeightTileCache<WorldHeightTile>(limit: WorldHeightOverview.maxCachedTiles))

    /// The overview in `data` (a whole pack file, ideally mapped), or the reason it is refused.
    public init(data: Data) throws {
        index = try WorldHeightIndex(data: data)
        self.data = data
    }

    /// The overview in `data`, or nil when it is refused for any reason (fail-safe: a map with no heights).
    public static func decode(_ data: Data) -> WorldHeightOverview? {
        do {
            return try WorldHeightOverview(data: data)
        } catch {
            return nil
        }
    }

    /// The file's copies of the world, finest first.
    public var levels: [Level] { index.levels }

    /// Metres in one height step.
    public var stepMetres: Int { index.stepMetres }

    /// Cells on a full tile's side.
    public var tileSide: Int { index.tileSide }

    /// The builder's provenance JSON (source, licence, the shore pack the land came from), when it is text.
    public var metaJSON: String? {
        String(bytes: WorldHeightIndex.slice(data, index.metaRange), encoding: .utf8)
    }

    /// The land's height at `point` in metres, read from `level` (0 is the finest); nil at sea, for an invalid
    /// point, for a level the file does not hold and in a tile that will not decode.
    public func height(at point: GeoPoint, level: Int) -> Int? {
        guard point.isValid, index.levels.indices.contains(level) else { return nil }
        let copy = index.levels[level], seconds = Double(copy.arcSeconds), side = index.tileSide
        var east = (point.longitude + 180).truncatingRemainder(dividingBy: 360)
        if east < 0 { east += 360 }
        let column = Self.wholeCells(east * 3600, in: seconds) % copy.columns
        let row = min(Self.wholeCells((90 - point.latitude) * 3600, in: seconds), copy.rows - 1)
        guard let tile = tile(row / side * copy.tilesAcross + column / side, level: level) else { return nil }
        return tile.metres(row: row % side, column: column % side, step: index.stepMetres)
    }

    /// The level whose cells are closest in size to `arcSeconds`, by ratio; the finest when `arcSeconds` is not a
    /// size. Bounded: ``maxLevels`` levels.
    public func level(nearestArcSeconds arcSeconds: Double) -> Int {
        guard arcSeconds.isFinite, arcSeconds > 0 else { return 0 }
        let wanted = log(arcSeconds)
        var best = 0, bestGap = Double.infinity
        for (number, level) in index.levels.enumerated() {
            let gap = abs(log(Double(level.arcSeconds)) - wanted)
            if gap < bestGap { (best, bestGap) = (number, gap) }
        }
        return best
    }

    /// What tile `number` of `level` holds: 0 no land, 1 all land, 2 land and sea; nil when there is no such tile.
    public func tileKind(_ number: Int, level: Int) -> Int? {
        key(of: number, level: level).map { Int(index.kinds[$0]) }
    }

    /// Tile `number` of `level` (across, then down, from 90° N, 180° W), from the cache or decoded now; nil when
    /// there is no such tile, when it has no land, or when it will not decode.
    public func tile(_ number: Int, level: Int) -> WorldHeightTile? {
        guard let key = key(of: number, level: level), index.kinds[key] != 0 else { return nil }
        if let known = cache.withLock({ $0.read(key) }) { return known }
        let decoded = decode(number, level: level, key: key)
        cache.withLock { $0.keep(decoded, under: key) }
        return decoded
    }

    /// Lets every decoded tile go (a screen that read many going away). The next lookups decode what they need.
    public func forgetTiles() {
        cache.withLock { $0.removeAll() }
    }

    /// How many decoded tiles are held (the tests' proof of the bound).
    public var cachedTileCount: Int {
        cache.withLock { $0.count }
    }

    // MARK: Tiles

    /// Where tile `number` of `level` sits among all the file's tiles, or nil when there is no such tile.
    private func key(of number: Int, level: Int) -> Int? {
        guard index.levels.indices.contains(level), number >= 0, number < index.levels[level].tileCount else { return nil }
        return index.levels[level].firstTile + number
    }

    /// Decodes tile `number` of `level`; nil for any fault in its bytes.
    private func decode(_ number: Int, level: Int, key: Int) -> WorldHeightTile? {
        let slot = Int(index.slots[key])
        guard slot >= 0, index.offsets.indices.contains(slot + 1) else { return nil }
        let size = index.size(ofTile: number, in: index.levels[level]), mixed = index.kinds[key] == 2
        let stored = [UInt8](WorldHeightIndex.slice(data, index.offsets[slot]..<index.offsets[slot + 1]))
        let limit = WorldHeightTile.decodedLimit(cells: size.rows * size.columns, mixed: mixed)
        guard let raw = WorldShoreXZ.decode(stored, limit: limit) else { return nil }
        return WorldHeightTile(decoded: raw, rows: size.rows, columns: size.columns, mixed: mixed)
    }

    /// How many whole cells of `size` fit in `length` (both in arc-seconds, `length` not negative): the builder's
    /// own floor division, step for step, so a point on a cell's edge lands in the same cell in both readers.
    static func wholeCells(_ length: Double, in size: Double) -> Int {
        guard length.isFinite, size > 0, length >= 0 else { return 0 }
        let quotient = (length - length.truncatingRemainder(dividingBy: size)) / size
        var whole = quotient.rounded(.down)
        if quotient - whole > 0.5 { whole += 1 }
        return Int(whole)
    }
}

/// The decoded height tiles a ``WorldHeightOverview`` or a ``WorldHeightField`` holds, the longest unread going first.
nonisolated struct WorldHeightTileCache<Tile> {
    /// One held tile; nil for one known bad.
    private struct Entry {
        let tile: Tile?
        var lastUse: UInt64
    }

    /// The most tiles held.
    let limit: Int
    private var entries: [Int: Entry] = [:]
    private var clock: UInt64 = 0

    /// An empty cache of at most `limit` tiles.
    init(limit: Int) {
        self.limit = limit
    }

    /// How many tiles are held.
    var count: Int { entries.count }

    /// The tile under `key` marked as just read: `.some(nil)` for one known bad, nil when not held.
    mutating func read(_ key: Int) -> Tile?? {
        guard let entry = entries[key] else { return nil }
        clock &+= 1
        entries[key]?.lastUse = clock
        return .some(entry.tile)
    }

    /// Holds `tile` under `key`, letting the longest unread go when the cache is full. Bounded: one pass over at most
    /// ``limit`` entries.
    mutating func keep(_ tile: Tile?, under key: Int) {
        entries.removeValue(forKey: key)
        if entries.count >= limit,
           let oldest = entries.min(by: { $0.value.lastUse < $1.value.lastUse }) {
            entries.removeValue(forKey: oldest.key)
        }
        clock &+= 1
        entries[key] = Entry(tile: tile, lastUse: clock)
    }

    /// Lets every tile go.
    mutating func removeAll() {
        entries = [:]
    }
}
