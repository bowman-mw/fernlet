import Foundation

/// Why a heights overview was refused (`Scripts/map-store/build_heights_overview.py`, "The file"). The cases are
/// tokens for logs and tests, never display text.
public nonisolated enum WorldHeightOverviewError: Error, Equatable, Sendable {
    /// The file is bigger than ``WorldHeightOverview/maxPackBytes``.
    case tooLarge
    /// The header is cut off, a count in it is out of range, or its table and meta run past the end of the file.
    case badHeader
    /// The first four bytes are not "FWH1".
    case badMagic
    /// The version is not ``WorldHeightOverview/version``.
    case badVersion
    /// A level's columns or rows are not what its cell size gives, the levels are not finest first, or they hold
    /// more than ``WorldHeightOverview/maxTiles`` tiles.
    case badLevel
    /// The table is not as long as its levels, kinds and stored tiles need.
    case badTable
    /// A tile's kind is not 0, 1 or 2.
    case badKind
    /// A stored tile's length is zero, or the lengths do not exactly fill the file.
    case badLengths
}

/// A heights overview's header and table, read and checked once at opening.
nonisolated struct WorldHeightIndex: Sendable {
    /// The header's length.
    static let headerBytes = 20
    /// One level's row in the table: cell size, columns, rows.
    static let levelBytes = 12
    /// Arc-seconds around the world.
    static let secondsAround = 360 * 3600

    /// Metres in one height step.
    let stepMetres: Int
    /// Cells on a full tile's side.
    let tileSide: Int
    /// The copies, finest first.
    let levels: [WorldHeightOverview.Level]
    /// Every tile's kind, level after level.
    let kinds: [UInt8]
    /// Every tile's place among the stored tiles, or -1 for a tile with no land.
    let slots: [Int32]
    /// Where each stored tile starts in the file, and after the last, where the file ends.
    let offsets: [Int]
    /// Where the builder's JSON sits in the file.
    let metaRange: Range<Int>

    /// Reads and checks the header and the table of `data`.
    init(data: Data) throws {
        guard data.count <= WorldHeightOverview.maxPackBytes else { throw WorldHeightOverviewError.tooLarge }
        guard data.count >= Self.headerBytes else { throw WorldHeightOverviewError.badHeader }
        let head = [UInt8](Self.slice(data, 0..<Self.headerBytes))
        guard Array(head[0..<4]) == WorldHeightOverview.magic else { throw WorldHeightOverviewError.badMagic }
        guard Self.u16(head, at: 4) == Int(WorldHeightOverview.version) else { throw WorldHeightOverviewError.badVersion }
        let count = Self.u16(head, at: 6), step = Self.u16(head, at: 8), side = Self.u16(head, at: 10)
        let table = Self.u32(head, at: 12), words = Self.u32(head, at: 16), room = data.count - Self.headerBytes
        guard (1...WorldHeightOverview.maxLevels).contains(count), (1...WorldHeightOverview.maxStepMetres).contains(step),
              (1...WorldHeightOverview.maxTileSide).contains(side), table <= room, words <= room - table else {
            throw WorldHeightOverviewError.badHeader
        }
        let bytes = [UInt8](Self.slice(data, Self.headerBytes..<(Self.headerBytes + table)))
        let levels = try Self.levels(bytes, count: count, side: side)
        let tiles = levels.reduce(0) { $0 + $1.tileCount }, kindsStart = Self.levelBytes * count
        guard bytes.count >= kindsStart + tiles else { throw WorldHeightOverviewError.badTable }
        let kinds = Array(bytes[kindsStart..<(kindsStart + tiles)])
        let slots = try Self.slots(kinds)
        let stored = slots.reduce(0) { $0 + ($1 >= 0 ? 1 : 0) }
        guard bytes.count == kindsStart + tiles + 4 * stored else { throw WorldHeightOverviewError.badTable }
        let bodies = Self.headerBytes + table + words
        offsets = try Self.offsets(bytes, from: kindsStart + tiles, stored: stored, bodies: bodies, end: data.count)
        (stepMetres, tileSide, metaRange) = (step, side, (Self.headerBytes + table)..<bodies)
        (self.levels, self.kinds, self.slots) = (levels, kinds, slots)
    }

    /// The rows and columns of tile `number` of `level`: a full side, or what is left on the east and south edges.
    func size(ofTile number: Int, in level: WorldHeightOverview.Level) -> (rows: Int, columns: Int) {
        let down = number / level.tilesAcross, across = number % level.tilesAcross
        return (min(tileSide, level.rows - down * tileSide), min(tileSide, level.columns - across * tileSide))
    }

    /// The bytes of `range`, counted from the start of the file (`data` may be a slice).
    static func slice(_ data: Data, _ range: Range<Int>) -> Data {
        data[(data.startIndex + range.lowerBound)..<(data.startIndex + range.upperBound)]
    }

    /// The table's `count` levels, each with the shape its cell size gives. Bounded: ``WorldHeightOverview/maxLevels``.
    private static func levels(_ table: [UInt8], count: Int, side: Int) throws -> [WorldHeightOverview.Level] {
        guard table.count >= levelBytes * count else { throw WorldHeightOverviewError.badTable }
        var levels: [WorldHeightOverview.Level] = [], tiles = 0, finer = 0
        for number in 0..<count {
            let at = levelBytes * number
            let seconds = u32(table, at: at), columns = u32(table, at: at + 4), rows = u32(table, at: at + 8)
            guard seconds > finer, secondsAround % seconds == 0, columns == secondsAround / seconds,
                  rows == (secondsAround / 2 + seconds - 1) / seconds else { throw WorldHeightOverviewError.badLevel }
            let across = (columns + side - 1) / side, down = (rows + side - 1) / side
            levels.append(WorldHeightOverview.Level(arcSeconds: seconds, columns: columns, rows: rows, tilesAcross: across,
                                                    tilesDown: down, firstTile: tiles))
            tiles += across * down
            guard tiles <= WorldHeightOverview.maxTiles else { throw WorldHeightOverviewError.badLevel }
            finer = seconds
        }
        return levels
    }

    /// Each tile's place among the stored ones, from its kind. Bounded: ``WorldHeightOverview/maxTiles``.
    private static func slots(_ kinds: [UInt8]) throws -> [Int32] {
        var slots = [Int32](repeating: -1, count: kinds.count), next: Int32 = 0
        for (tile, kind) in kinds.enumerated() {
            guard kind <= 2 else { throw WorldHeightOverviewError.badKind }
            guard kind != 0 else { continue }
            slots[tile] = next
            next += 1
        }
        return slots
    }

    /// Where each of the `stored` tiles starts, from the lengths at `start` in the table; they must fill the file
    /// from `bodies` to `end` exactly. Bounded: `stored`, at most ``WorldHeightOverview/maxTiles``.
    private static func offsets(_ table: [UInt8], from start: Int, stored: Int, bodies: Int, end: Int) throws -> [Int] {
        var offsets = [Int](repeating: bodies, count: stored + 1)
        for slot in 0..<stored {
            let length = u32(table, at: start + 4 * slot)
            guard length > 0, offsets[slot] + length <= end else { throw WorldHeightOverviewError.badLengths }
            offsets[slot + 1] = offsets[slot] + length
        }
        guard offsets[stored] == end else { throw WorldHeightOverviewError.badLengths }
        return offsets
    }

    /// The little-endian `UInt16` at `index`, which the caller has checked is inside `bytes`.
    private static func u16(_ bytes: [UInt8], at index: Int) -> Int {
        Int(bytes[index]) | Int(bytes[index + 1]) << 8
    }

    /// The little-endian `UInt32` at `index`, which the caller has checked is inside `bytes`.
    private static func u32(_ bytes: [UInt8], at index: Int) -> Int {
        u16(bytes, at: index) | u16(bytes, at: index + 2) << 16
    }
}

/// One decoded tile of a ``WorldHeightOverview``: its cells' heights and which of them are land.
public nonisolated struct WorldHeightTile: Sendable {
    /// Rows of cells, north to south.
    public let rows: Int
    /// Columns of cells, west to east.
    public let columns: Int
    /// Every cell's height in steps, row by row from the north-west. A cell that is not land holds the height of
    /// the last land before it, which means nothing: ask ``isLand(row:column:)`` first.
    public let steps: [Int16]
    /// A bit per cell, least significant first, set for land; nil when every cell is land.
    private let landBits: [UInt8]?

    /// The most bytes one cell's step takes in a file the builder wrote (its steps are all under 2 to the 21st).
    static let maxStepBytes = 3
    /// The largest step from one cell to the next that still lands inside 16 bits.
    static let maxChange: Int64 = 65_535

    /// The most bytes a tile of `cells` cells decodes to: its land bits when it has sea, then every cell's step.
    static func decodedLimit(cells: Int, mixed: Bool) -> Int {
        (mixed ? (cells + 7) / 8 : 0) + cells * maxStepBytes
    }

    /// The tile in `raw`, a stored tile's unpacked bytes; nil when they end early or run on, when a cell that is not
    /// land carries a step, or when a height leaves the 16-bit range. Bounded: `rows` times `columns` cells, each at
    /// most ``WorldHeightOverview/maxTileSide``.
    init?(decoded raw: [UInt8], rows: Int, columns: Int, mixed: Bool) {
        let side = WorldHeightOverview.maxTileSide, cells = rows * columns
        guard (1...side).contains(rows), (1...side).contains(columns) else { return nil }
        let bitBytes = mixed ? (cells + 7) / 8 : 0
        guard raw.count >= bitBytes + cells else { return nil }
        let bits = mixed ? Array(raw[..<bitBytes]) : nil
        var reader = AtlasByteReader(Array(raw[bitBytes...]), tag: "FWH1")
        var steps = [Int16](repeating: 0, count: cells)
        do {
            for cell in 0..<cells {
                let change = try reader.zigzag()
                let guess = cell % columns != 0 ? steps[cell - 1] : cell > 0 ? steps[cell - columns] : 0
                let land = bits.map { $0[cell >> 3] >> UInt8(cell & 7) & 1 == 1 } ?? true
                guard land || change == 0, abs(change) <= Self.maxChange,
                      let height = Int16(exactly: Int64(guess) + change) else { return nil }
                steps[cell] = height
            }
            try reader.expectEnd()
        } catch {
            return nil
        }
        (self.rows, self.columns, self.steps, landBits) = (rows, columns, steps, bits)
    }

    /// Whether the cell at `row`, `column` is land (false outside the tile).
    public func isLand(row: Int, column: Int) -> Bool {
        guard row >= 0, row < rows, column >= 0, column < columns else { return false }
        guard let landBits else { return true }
        let cell = row * columns + column
        return landBits[cell >> 3] >> UInt8(cell & 7) & 1 == 1
    }

    /// The height of the cell at `row`, `column` in metres, `step` metres to a step; nil where it is not land.
    public func metres(row: Int, column: Int, step: Int) -> Int? {
        guard isLand(row: row, column: column) else { return nil }
        return Int(steps[row * columns + column]) * step
    }
}
