import Foundation

/// One downloaded land file (``MapStoreSquare/Layer/land``), opened: 5 x 5 degrees of ground heights every 15
/// arc-seconds (460 m), named peaks and park outlines, beside the rivers and roads of the ``WorldMapRegion`` of the
/// same square. The file is format `FWL1`, made by `Scripts/map-store/build_land_region.py`; the contract is
/// `Scripts/map-store/FWL1-Format.md`. The heights are NOAA's ETOPO 2022 (CC0-1.0), the peaks and parks
/// OpenStreetMap's (ODbL), so a map drawing those two carries the credit.
///
/// **Opening** reads the head, checks the whole file's CRC-32 and unpacks the peaks and the parks. It refuses
/// (``WorldLandError``, never a trap) whatever the format's "What a reader refuses" lists for the three. The heights
/// stay packed.
///
/// **Heights** unpack one tile, a square degree, each time ``heightTile(_:)`` is asked: it holds nothing it unpacked,
/// so it is a value, safe from any actor. ``WorldHeightField`` keeps the tiles a map reads, and is what a map or the
/// fog should hold for heights. A damaged tile answers nil and spoils nothing else.
public nonisolated struct WorldLandRegion: Sendable {
    /// The file's first four bytes.
    public static let magic: [UInt8] = Array("FWL1".utf8)
    /// The one format version this reader knows.
    public static let version: UInt8 = 1
    /// The most bytes a land file may take.
    public static let maxBytes = 16_000_000
    /// Tiles of heights across a region, and down it: a tile is one square degree.
    public static let tilesAcross = 5
    /// Tiles of heights in a region.
    public static let tileCount = tilesAcross * tilesAcross
    /// The most bytes the peaks, or the parks, may unpack to.
    public static let maxPieceBytes = 8 << 20
    /// The most peaks a region may hold: more than the fullest has (the eastern Alps, 41,410 on 2026-12-27).
    public static let maxPeaks = 60_000
    /// The most parks a region may hold.
    public static let maxParks = 40_000
    /// The most points a region's park outlines may hold together.
    public static let maxPoints = 1_000_000

    /// A place in the region, counted from its south-west corner in steps of 0.00002 degree (2.2 m north to south).
    /// ``WorldLandRegion/point(of:)`` turns it into a point on the globe.
    public struct Place: Hashable, Sendable {
        /// Steps across a region, and up it.
        public static let steps: Int32 = 250_000
        /// Steps in a degree.
        public static let perDegree = 50_000.0
        /// Steps east of the region's west edge, 0 to ``steps``.
        public let east: Int32
        /// Steps north of its south edge, 0 to ``steps``.
        public let north: Int32

        /// The place `east` and `north` steps from the corner, which may lie outside the region.
        public init(east: Int32, north: Int32) {
            self.east = east
            self.north = north
        }
    }

    /// A name as OpenStreetMap has it. Names are data, never display strings to translate.
    public struct Name: Hashable, Sendable {
        /// The name in use there; empty for a park with none, never for a peak.
        public let local: String
        /// The English name, when there is one and it is not the same.
        public let english: String?
        /// The Spanish name, when there is one and it is not the same.
        public let spanish: String?
    }

    /// A named mountain top or volcano.
    public struct Peak: Equatable, Sendable {
        /// Its name.
        public let name: Name
        /// Its height in metres, OpenStreetMap's own unless ``isHeightWorkedOut``.
        public let metres: Int
        /// Whether OpenStreetMap gives no usable height, so ``metres`` is the highest ground within a cell of it: good
        /// enough to rank it by, lower than the true top, and never to be shown.
        public let isHeightWorkedOut: Bool
        /// Where it is.
        public let place: Place
    }

    /// What a park is. The raw values are the format's own.
    public enum ParkKind: UInt8, Sendable, CaseIterable {
        /// A national park.
        case national = 1
        /// Another protected area, or a nature reserve. Some are national forests with towns inside.
        case protected = 2
        /// Another park, of 0.2 km² or more.
        case other = 3
    }

    /// One park, or the part of it inside this region.
    public struct Park: Equatable, Sendable {
        /// What it is.
        public let kind: ParkKind
        /// Its name; ``Name/local`` is empty when it has none.
        public let name: Name
        /// The whole park's area in thousands of square metres, past the region's edge too.
        public let area: Int
        /// A point inside the part of the park stored here, for a name plate.
        public let label: Place
        /// Whether ``label`` is the whole park's one label. A park cut by a region's edge has it in one region alone.
        public let holdsLabel: Bool
        /// Its outline, holes and separate parts all together: a ring's last point joins its first. Cut at the
        /// region's edge, and then running along it.
        public let rings: [[Place]]

        /// The largest protected area, in thousands of square metres (100 km²), that still clears a town's fog on Home.
        public static let largestProtectedClearingTowns = 100_000

        /// Whether Home's fog draws no town inside it: any park but a protected area so large that whole towns lie in it, as
        /// Saint Paul does in the Mississippi's (the owner, 2026-12-30). A national park always does.
        public var clearsTowns: Bool { kind != .protected || area <= Self.largestProtectedClearingTowns }

        /// Whether `place` is inside the park: a line from it crosses the rings an odd number of times. Bounded: the
        /// park's points.
        public func contains(_ place: Place) -> Bool {
            var isInside = false
            for ring in rings {
                guard var from = ring.last else { continue }
                for to in ring {
                    defer { from = to }
                    guard (from.north > place.north) != (to.north > place.north) else { continue }
                    let along = (Int64(to.east) - Int64(from.east)) * (Int64(place.north) - Int64(from.north))
                    let across = (Int64(place.east) - Int64(from.east)) * (Int64(to.north) - Int64(from.north))
                    if to.north > from.north ? along > across : along < across { isInside.toggle() }
                }
            }
            return isInside
        }
    }

    /// The latitude of the south-west corner, in whole degrees.
    public let south: Int
    /// The longitude of the south-west corner, in whole degrees.
    public let west: Int
    /// The day of the OpenStreetMap data, in days since 2020-01-01; nil when the file does not say.
    public let mapDay: Int?
    /// The named peaks, highest first.
    public let peaks: [Peak]
    /// The parks, largest first: the last one that holds a place is the smallest park there.
    public let parks: [Park]
    /// The whole file: the tiles stay packed in it.
    private let data: Data
    private let index: WorldLandIndex

    /// The land file in `data` (a whole file and nothing else; a slice will do), or the ``WorldLandError`` it is
    /// refused with.
    public init(data: Data) throws {
        let index = try WorldLandIndex(data: data)
        guard let peaks = Self.unpack(index.peaks, of: data, with: Peak.list) else { throw WorldLandError.badPeaks }
        guard let parks = Self.unpack(index.parks, of: data, with: Park.list) else { throw WorldLandError.badParks }
        (south, west, mapDay) = (index.south, index.west, index.mapDay == 0 ? nil : index.mapDay)
        (self.peaks, self.parks, self.data, self.index) = (peaks, parks, data, index)
    }

    /// The land file in `data`, which the edition lists as `square`; nil when it is refused or is another square's.
    public init?(data: Data, square: MapStoreSquare) {
        do {
            try self.init(data: data)
        } catch {
            return nil
        }
        guard self.square == square else { return nil }
    }

    /// The square it covers, as an edition lists it.
    public var square: MapStoreSquare {
        MapStoreSquare(layer: .land, south: 2 * south, west: 2 * west, side: 2 * Self.tilesAcross)
    }

    /// What tile `number` holds: 0 no land, 1 all land, 2 land and water; nil when there is no such tile. Tiles are
    /// numbered across, then down, from the north-west corner.
    public func tileKind(_ number: Int) -> Int? {
        index.kinds.indices.contains(number) ? Int(index.kinds[number]) : nil
    }

    /// The number of the tile whose south-west corner is `south`, `west` in whole degrees; nil outside the region.
    public func tileNumber(south: Int, west: Int) -> Int? {
        let row = self.south + Self.tilesAcross - 1 - south, column = west - self.west
        guard (0..<Self.tilesAcross).contains(row), (0..<Self.tilesAcross).contains(column) else { return nil }
        return row * Self.tilesAcross + column
    }

    /// The heights of tile `number`, unpacked now; nil when it has no land, is not a tile, or will not unpack.
    public func heightTile(_ number: Int) -> WorldLandTile? {
        guard let kind = tileKind(number), kind != 0 else { return nil }
        return Self.unpack(index.tiles[number], of: data) { raw, _ in WorldLandTile(unpacked: raw, mixed: kind == 2) }
    }

    /// The point on the globe of `place`.
    public func point(of place: Place) -> GeoPoint {
        GeoPoint(Double(south) + Double(place.north) / Place.perDegree, Double(west) + Double(place.east) / Place.perDegree)
    }

    /// The place of `point`, to the nearest step; nil when it is not in the region.
    public func place(of point: GeoPoint) -> Place? {
        guard point.isValid else { return nil }
        let north = ((point.latitude - Double(south)) * Place.perDegree).rounded()
        let east = ((point.longitude - Double(west)) * Place.perDegree).rounded()
        let range = 0...Double(Place.steps)
        guard range.contains(north), range.contains(east) else { return nil }
        return Place(east: Int32(east), north: Int32(north))
    }

    /// What `read` makes of `piece`'s bytes and its count: nil when the stream is not whole, or `read` refuses. A piece
    /// with nothing in it is read from no bytes.
    private static func unpack<Part>(_ piece: WorldLandIndex.Piece, of data: Data,
                                     with read: (_ raw: [UInt8], _ count: Int) -> Part?) -> Part? {
        guard piece.unpacked > 0 else { return read([], 0) }
        return WorldTopoXZ.unpack([UInt8](WorldHeightIndex.slice(data, piece.stored)), exactly: piece.unpacked)
            .flatMap { read($0, piece.count) }
    }
}

/// One square degree of ground heights: 240 by 240 cells of 15 arc-seconds (460 m), row by row from the north-west. A
/// cell's height stands for its middle.
public nonisolated struct WorldLandTile: Sendable {
    /// What a cell is, by the shore pack at its middle. The raw values are the ones the format's digest uses.
    public enum Ground: UInt8, Sendable {
        /// The sea, or ground the source has no height for.
        case sea = 0
        /// Land.
        case land = 1
        /// A lake or a river.
        case water = 2
    }

    /// Cells along a side.
    public static let side = 240
    /// Cells in a tile.
    public static let cellCount = side * side
    /// Metres in one step of a height.
    public static let stepMetres = 10
    /// The steps a cell may hold, one that is not land too.
    static let steps: ClosedRange<Int64> = -45...900
    /// Bytes of one of the two masks.
    static let maskBytes = cellCount / 8
    /// The most bytes a tile unpacks to: two masks, the base, and three bytes a cell.
    static let maxUnpackedBytes = 2 * maskBytes + 5 + 3 * cellCount

    /// Every cell's number, in steps of ``stepMetres``. One that is not land **holds** a number that is no height:
    /// ask ``ground(row:column:)`` first.
    public let numbers: [Int16]
    /// A bit per cell, least significant first, set for land, then the same for inland water; nil when all is land.
    private let masks: [UInt8]?

    /// The tile in `raw`, a stored tile's unpacked bytes, or nil for any fault the format names. Bounded:
    /// ``cellCount``.
    init?(unpacked raw: [UInt8], mixed: Bool) {
        let maskEnd = mixed ? 2 * Self.maskBytes : 0
        guard raw.count > maskEnd else { return nil }
        let masks = mixed ? Array(raw[..<maskEnd]) : nil
        if let masks {
            var land = 0
            for byte in 0..<Self.maskBytes {
                guard masks[byte] & masks[Self.maskBytes + byte] == 0 else { return nil }
                land += masks[byte].nonzeroBitCount
            }
            guard (1..<Self.cellCount).contains(land) else { return nil }
        }
        var reader = AtlasByteReader(Array(raw[maskEnd...]), tag: "FWL1")
        var numbers = [Int16](repeating: 0, count: Self.cellCount)
        do {
            let base = try reader.topoStep()
            for cell in 0..<Self.cellCount {
                let step = try reader.topoStep()
                guard step == 0 || masks.map({ $0[cell >> 3] >> UInt8(cell & 7) & 1 == 1 }) ?? true else { return nil }
                let number = Self.guess(numbers, cell, base: base) + step
                guard Self.steps.contains(number) else { return nil }
                numbers[cell] = Int16(number)
            }
            try reader.expectEnd()
        } catch {
            return nil
        }
        (self.numbers, self.masks) = (numbers, masks)
    }

    /// What the format guesses for `cell` from the cells before it.
    private static func guess(_ numbers: [Int16], _ cell: Int, base: Int64) -> Int64 {
        guard cell > 0 else { return base }
        guard cell >= side else { return Int64(numbers[cell - 1]) }
        let north = Int64(numbers[cell - side])
        guard cell % side != 0 else { return north }
        let west = Int64(numbers[cell - 1]), corner = Int64(numbers[cell - side - 1])
        let low = min(west, north), high = max(west, north)
        return corner >= high ? low : corner <= low ? high : west + north - corner
    }

    /// What the cell at `row`, `column` is; the sea outside the tile.
    public func ground(row: Int, column: Int) -> Ground {
        guard (0..<Self.side).contains(row), (0..<Self.side).contains(column) else { return .sea }
        guard let masks else { return .land }
        let cell = row * Self.side + column, bit = UInt8(cell & 7)
        if masks[cell >> 3] >> bit & 1 == 1 { return .land }
        return masks[Self.maskBytes + (cell >> 3)] >> bit & 1 == 1 ? .water : .sea
    }

    /// The height of the land at `row`, `column` in metres; nil for water, the sea and a cell outside the tile.
    public func metres(row: Int, column: Int) -> Int? {
        ground(row: row, column: column) == .land ? Int(numbers[row * Self.side + column]) * Self.stepMetres : nil
    }

    /// The level to work a slope out from at `row`, `column`, in metres: the land's height, for inland water the number
    /// it holds (near its shore's height, so no cliff is drawn round a mountain lake), and 0 for the sea.
    public func level(row: Int, column: Int) -> Int {
        ground(row: row, column: column) == .sea ? 0 : Int(numbers[row * Self.side + column]) * Self.stepMetres
    }
}
