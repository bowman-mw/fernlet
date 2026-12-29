import Foundation
import Synchronization

/// One square of the offline topographic map, opened: 1 by 1 degree of ground heights, map lines, names and hiking
/// routes. The file is format `FWT1`, made by `Scripts/map-store/build_topo_square.py`; the contract is
/// `Scripts/map-store/FWT1-Format.md`. The lines are OpenStreetMap's (ODbL), the heights Copernicus's or the USGS's.
///
/// **Cells.** A square holds 100 cells of 0.1 degree, numbered row times 10 plus column from the north-west corner.
/// Each has its own ``Tier``, so one square can be detailed in a park and plain around it.
///
/// **Opening** reads the head and the list of cells, checks the whole file's CRC-32 (so it reads every byte once) and
/// unpacks nothing. It refuses (``WorldTopoError``, never a trap) whatever the format's "On opening a square" lists.
///
/// **Reading** unpacks one part of one cell when it is asked for: ``heights(inCell:)``, ``mapLines(inCell:)``, or the
/// square's ``routes()``. It is safe from any actor, all at once. Unpacking runs outside the lock, so two readers
/// missing one part may both unpack it (harmless: the same answer, kept once).
///
/// **A damaged part** answers nil, spoils no other cell and is never unpacked again, even after ``forgetCells()``.
/// A cell's heights and its map lines are separate parts: one still reads when the other is damaged. Map lines carry
/// numbers in the square's list of routes, so when that list is damaged every cell's lines answer nil.
///
/// **Memory.** Beside the file itself, at most ``maxCachedCells`` cells' heights (259 KB each in a full cell) and as
/// many cells' map lines are held, the longest unread going first.
public nonisolated final class WorldTopoSquare: Sendable {
    /// The file's first four bytes.
    public static let magic: [UInt8] = Array("FWT1".utf8)
    /// The one format version this reader knows.
    public static let version: UInt8 = 1
    /// The most bytes a square, or a group of squares, may take.
    public static let maxBytes = 16_000_000
    /// Cells in a square.
    public static let cellCount = 100
    /// The most bytes one cell's map lines may unpack to.
    public static let maxLineBytes = 4 << 20
    /// The most bytes a square's routes may unpack to.
    public static let maxRouteBytes = 1 << 20
    /// The most cells whose heights are held at once, and the most whose map lines are.
    public static let maxCachedCells = 16

    /// How much one cell holds. The raw values are the format's own.
    public enum Tier: UInt8, Sendable, CaseIterable {
        /// Nothing.
        case none = 0
        /// Heights every 3 arc-seconds (about 90 m) and no town streets, except one a hiking route follows.
        case small = 1
        /// Heights every arc-second (about 30 m) and every road.
        case full = 2

        /// Heights along one side of a cell of this tier.
        public var heightsPerSide: Int {
            switch self {
            case .none: 0
            case .small: 120
            case .full: 360
            }
        }
    }

    /// Where a square's heights came from, which decides the credit it needs. The raw values are the format's own.
    public enum HeightSource: UInt8, Sendable, CaseIterable {
        /// Copernicus GLO-30 (above the EGM2008 geoid).
        case copernicus30 = 1
        /// The USGS's 3DEP at 1 arc-second (above NAVD 88).
        case usgs3DEP = 2
        /// Copernicus GLO-90 (above the EGM2008 geoid).
        case copernicus90 = 3
    }

    private let data: Data
    private let index: WorldTopoIndex
    private let held = Mutex(WorldTopoHeld())

    /// The square in `data` (a whole square and nothing else; a slice will do), or the ``WorldTopoError`` it is
    /// refused with.
    public init(data: Data) throws {
        index = try WorldTopoIndex(data: data)
        self.data = data
    }

    /// The latitude of the south-west corner, in whole degrees.
    public var south: Int { index.south }

    /// The longitude of the south-west corner, in whole degrees.
    public var west: Int { index.west }

    /// Where the heights came from.
    public var heightSource: HeightSource { index.source }

    /// The day of the OpenStreetMap data, in days since 2020-01-01; nil when the square does not say.
    public var mapDay: Int? { index.mapDay == 0 ? nil : index.mapDay }

    /// Every cell's tier, row by row from the north-west: always ``cellCount`` of them.
    public var tiers: [Tier] { index.tiers }

    /// The tier of cell `cell`; ``Tier/none`` for a number that is not a cell.
    public func tier(ofCell cell: Int) -> Tier {
        index.tiers.indices.contains(cell) ? index.tiers[cell] : .none
    }

    /// The ground heights of cell `cell`; nil when it has no tier, is not a cell, or will not unpack.
    public func heights(inCell cell: Int) -> WorldTopoHeights? {
        guard let place = index.places[cell] else { return nil }
        if let known = held.withLock({ $0.heights.read(cell) }) { return known }
        let side = tier(ofCell: cell).heightsPerSide
        let read = WorldTopoXZ.unpack(bytes(place.heights), exactly: side * side * 2)
            .flatMap { WorldTopoHeights(unpacked: $0, side: side) }
        held.withLock { $0.heights.keep(read, under: cell) }
        return read
    }

    /// The map lines of cell `cell`, with none in them when the square stores none for it; nil when the cell has no
    /// tier, is not a cell, or will not unpack.
    public func mapLines(inCell cell: Int) -> WorldTopoMapLines? {
        guard let place = index.places[cell] else { return nil }
        guard place.unpackedLines > 0 else { return .empty }
        if let known = held.withLock({ $0.lines.read(cell) }) { return known }
        let read = routes().flatMap { routes in
            WorldTopoXZ.unpack(bytes(place.lines), exactly: place.unpackedLines)
                .flatMap { WorldTopoMapLines(unpacked: $0, routeCount: routes.count) }
        }
        held.withLock { $0.lines.keep(read, under: cell) }
        return read
    }

    /// The square's hiking routes; a ``WorldTopoMapLines/Way``'s ``WorldTopoMapLines/Way/routes`` are places in this
    /// list. Empty when the square has none; nil when the list will not unpack.
    public func routes() -> [WorldTopoRoute]? {
        guard index.unpackedRoutes > 0 else { return [] }
        if let known = held.withLock({ $0.routes }) { return known }
        let read = WorldTopoXZ.unpack(bytes(index.routes), exactly: index.unpackedRoutes)
            .flatMap(WorldTopoRoute.list(unpacked:))
        held.withLock { $0.routes = .some(read) }
        return read
    }

    /// Lets every unpacked cell go. What is known to be damaged stays known, and the routes stay.
    public func forgetCells() {
        held.withLock {
            $0.heights.removeAll()
            $0.lines.removeAll()
        }
    }

    /// How many unpacked parts are held: cells' heights and cells' map lines (the tests' proof of the bound).
    public var heldPartCount: Int {
        held.withLock { $0.heights.count + $0.lines.count }
    }

    /// How many cells' heights and cells' map lines are known to be damaged (the tests' proof they are kept as such).
    public var damagedPartCount: Int {
        held.withLock { $0.heights.damaged.count + $0.lines.damaged.count }
    }

    /// The stored bytes of `range`, which the index has checked lies inside the file.
    private func bytes(_ range: Range<Int>) -> [UInt8] {
        [UInt8](WorldHeightIndex.slice(data, range))
    }
}

/// What a ``WorldTopoSquare`` has unpacked so far.
private nonisolated struct WorldTopoHeld {
    /// Cells' heights.
    var heights = WorldTopoCellCache<WorldTopoHeights>()
    /// Cells' map lines.
    var lines = WorldTopoCellCache<WorldTopoMapLines>()
    /// The square's routes: nil before they are asked for, `.some(nil)` when they are damaged.
    var routes: [WorldTopoRoute]??
}

/// One kind of unpacked part, by cell: at most ``WorldTopoSquare/maxCachedCells`` held, the longest unread going
/// first, and beside them the cells whose part is damaged (at most ``WorldTopoSquare/cellCount``).
private nonisolated struct WorldTopoCellCache<Part> {
    /// One held part and when it was last read.
    private struct Entry {
        let part: Part
        var lastUse: UInt64
    }

    private var entries: [Int: Entry] = [:]
    private var clock: UInt64 = 0
    /// The cells whose part would not unpack.
    private(set) var damaged: Set<Int> = []

    /// How many parts are held.
    var count: Int { entries.count }

    /// The part of `cell`, marked as just read: `.some(nil)` when it is known to be damaged, nil when not held.
    mutating func read(_ cell: Int) -> Part?? {
        if damaged.contains(cell) { return .some(nil) }
        guard let entry = entries[cell] else { return nil }
        clock &+= 1
        entries[cell]?.lastUse = clock
        return .some(entry.part)
    }

    /// Holds `part` for `cell`, letting the longest unread go when full; a nil part marks the cell damaged.
    mutating func keep(_ part: Part?, under cell: Int) {
        guard let part else {
            damaged.insert(cell)
            return
        }
        entries.removeValue(forKey: cell)
        if entries.count >= WorldTopoSquare.maxCachedCells,
           let oldest = entries.min(by: { $0.value.lastUse < $1.value.lastUse }) {
            entries.removeValue(forKey: oldest.key)
        }
        clock &+= 1
        entries[cell] = Entry(part: part, lastUse: clock)
    }

    /// Lets every held part go; the damaged cells stay marked.
    mutating func removeAll() {
        entries = [:]
    }
}
