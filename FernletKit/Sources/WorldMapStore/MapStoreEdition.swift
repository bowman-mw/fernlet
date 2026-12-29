import CryptoKit
import Foundation

/// Why a downloaded map file, or the list that describes them, is refused.
public nonisolated enum MapStoreFormatError: Error, Equatable, Sendable {
    /// The edition's bytes are not a list this reader knows.
    case badEdition
    /// A file does not open as the part it was asked for as.
    case notGenuine
    /// A whole square's bytes are not the ones the edition lists.
    case wrongContent
}

/// One square of downloadable map: its layer, its south-west corner and its side, in half degrees.
///
/// A square is worked out on the phone and never leaves it. The host is only ever asked for a file name that says
/// nothing without the edition's key (``MapStoreEdition/fileName(of:part:)``).
public nonisolated struct MapStoreSquare: Hashable, Sendable {
    /// What a square holds. The numbers are the format's, frozen.
    public enum Layer: UInt8, Sendable, CaseIterable {
        /// Meant for trail maps once and never used: they are ``topo``. Kept because the number is taken for good.
        case trails = 1
        /// Your world's rivers and small lakes.
        case world = 2
        /// Heights, named peaks and parks (``WorldLandRegion``). An app from before it refuses a whole edition that names
        /// it, so an edition comes as two files: one without this layer for those apps, one with it.
        case land = 3
        /// The watch's topographic map: a whole group of squares (``WorldTopoGroup``). Only a topographic edition
        /// (``MapStoreTopoEdition``) lists it, and that lists nothing else.
        case topo = 4
    }

    /// What the square holds.
    public let layer: Layer
    /// Its south edge, in half degrees north of the equator.
    public let south: Int
    /// Its west edge, in half degrees east of Greenwich.
    public let west: Int
    /// Its side, in half degrees.
    public let side: Int

    /// The square of `layer` whose south-west corner is (`south`, `west`), `side` half degrees across.
    public init(layer: Layer, south: Int, west: Int, side: Int) {
        self.layer = layer
        self.south = south
        self.west = west
        self.side = side
    }

    /// The sides of a topographic group, in half degrees: a block of 32 degrees, halved down to one.
    private static let groupSides: Set<Int> = [2, 4, 8, 16, 32, 64]

    /// Whether the square lies on the globe. A topographic group is a block of a grid counted from 90 N 180 W, and one
    /// that starts at 172 E may run past 180, where it holds no square.
    var isOnGlobe: Bool {
        if layer == .topo {
            return Self.groupSides.contains(side) && south >= -180 && south + side <= 180 && (-360..<360).contains(west)
                && (180 - south).isMultiple(of: side) && (west + 360).isMultiple(of: side)
        }
        return side > 0 && south >= -180 && south + side <= 180 && west >= -360 && west + side <= 360
    }

    /// The square as the file names and keys spell it. Frozen: `Scripts/map-store/build_edition.py` writes the same.
    var formatID: String { "\(layer.rawValue)/\(south)/\(west)/\(side)" }
}

/// One edition of the downloadable maps: the key every file is sealed with, and the list of squares with their checksums.
///
/// **It comes through Apple, never from the map host.** The host holds files of one size with meaningless names; this
/// is what gives them meaning. The checksums are what makes a square genuine. The key proves nothing by itself: it is
/// in every phone that has the edition, so anybody, the host included, can take it from there. Never write copy that
/// says nobody can know which area was downloaded (owner, 2026-12-27).
///
/// The topographic map has an edition of its own, with another key and another list (``MapStoreTopoEdition``). This one
/// refuses a list that names its layer.
///
/// **Refuses, never traps**: a wrong magic, sizes that do not add up, an unknown layer, a square off the globe or
/// listed twice, and more squares or parts than ``maxSquares`` and ``maxParts``.
///
/// The layout is at the top of `Scripts/map-store/build_edition.py`, which writes it.
public nonisolated struct MapStoreEdition: Sendable {
    /// What the edition says about one square.
    public struct Entry: Equatable, Sendable {
        /// The square's length in bytes, before padding.
        public let length: Int
        /// The first 16 bytes of the square's SHA-256.
        public let checksum: Data
    }

    /// The file's first four bytes.
    public static let magic: [UInt8] = Array("FME1".utf8)
    /// The most squares an edition may list.
    public static let maxSquares = 100_000
    /// The most files one square may be cut into.
    public static let maxParts = 64
    /// The largest file an edition may use, before sealing.
    public static let maxPartBytes = 4_000_000
    /// What sealing adds to a file: a 12-byte nonce and a 16-byte tag.
    public static let sealingBytes = 28

    /// The layers this list may name.
    private static let layers: Set<MapStoreSquare.Layer> = [.trails, .world, .land]

    private static let headerBytes = 64
    /// One row's length, here and in a topographic edition's list of groups.
    static let entryBytes = 26

    /// The edition's number, which only goes up.
    public let number: UInt32
    /// The bytes of map in one file, padding included.
    public let partBytes: Int
    /// The folder the edition's files are in: 32 random hex digits.
    public let folder: String
    /// Every square on offer.
    public let squares: [MapStoreSquare: Entry]
    private let key: SymmetricKey

    /// The size of every file of the edition on the host.
    public var fileBytes: Int { partBytes + Self.sealingBytes }

    /// The edition in `data`, or ``MapStoreFormatError/badEdition``.
    public init(data: Data) throws {
        let bytes = [UInt8](data)
        guard bytes.count >= Self.headerBytes, Array(bytes[0..<4]) == Self.magic else { throw MapStoreFormatError.badEdition }
        let size = Self.integer(bytes, at: 8, count: 4), count = Self.integer(bytes, at: 60, count: 4)
        guard (1...Self.maxPartBytes).contains(size), count <= Self.maxSquares,
              bytes.count == Self.headerBytes + count * Self.entryBytes else { throw MapStoreFormatError.badEdition }
        var list: [MapStoreSquare: Entry] = [:]
        list.reserveCapacity(count)
        // Bounded: maxSquares.
        for index in 0..<count {
            let (square, entry) = try Self.entry(bytes, at: Self.headerBytes + index * Self.entryBytes)
            guard Self.layers.contains(square.layer), entry.length <= size * Self.maxParts, list.updateValue(entry, forKey: square) == nil else {
                throw MapStoreFormatError.badEdition
            }
        }
        self.init(head: bytes, partBytes: size, squares: list)
    }

    /// The edition of `head`'s number, folder and key, which every edition file has in the same places. The caller has
    /// checked the bytes, the size and the list.
    init(head: [UInt8], partBytes: Int, squares: [MapStoreSquare: Entry]) {
        number = UInt32(Self.integer(head, at: 4, count: 4))
        self.partBytes = partBytes
        folder = Self.hex(head[12..<28])
        key = SymmetricKey(data: head[28..<60])
        self.squares = squares
    }

    /// How many files `entry`'s square is cut into.
    public func parts(of entry: Entry) -> Int {
        (entry.length + partBytes - 1) / partBytes
    }

    /// The purpose labels the file names, file keys and sealed files start with. Frozen: the build script's too.
    private static let namePurpose = "fernlet.world.map-store.file-name.v1"
    private static let keyPurpose = "fernlet.world.map-store.file-key.v1"
    private static let filePurpose = "fernlet.world.map-store.file.v1"

    /// The name of one file of `square` on the host: 32 hex digits that say nothing without the key.
    public func fileName(of square: MapStoreSquare, part: Int) -> String {
        Self.hex(code(purpose: Self.namePurpose, square, part).prefix(16))
    }

    /// Opens one downloaded file, or throws ``MapStoreFormatError/notGenuine`` when it is not exactly this part of
    /// this square in this edition.
    public func open(_ sealed: Data, as square: MapStoreSquare, part: Int, of parts: Int) throws -> Data {
        guard sealed.count == fileBytes else { throw MapStoreFormatError.notGenuine }
        let fileKey = SymmetricKey(data: code(purpose: Self.keyPurpose, square, part))
        let bound = Data("\(Self.filePurpose)|\(number)|\(square.formatID)|\(part)|\(parts)".utf8)
        do {
            // Authenticated data: the file's purpose label, edition, square, part and part count.
            return try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: fileKey, authenticating: bound)
        } catch {
            throw MapStoreFormatError.notGenuine
        }
    }

    /// The square whose opened files are `parts`, in order: padding cut off and held to the edition's checksum.
    public func assemble(_ parts: [Data], entry: Entry) throws -> Data {
        guard parts.count == self.parts(of: entry) else { throw MapStoreFormatError.wrongContent }
        var whole = Data(capacity: parts.count * partBytes)
        // Bounded: maxParts.
        for part in parts { whole.append(part) }
        guard whole.count >= entry.length else { throw MapStoreFormatError.wrongContent }
        let square = Data(whole.prefix(entry.length))
        guard Self.checksum(of: square) == entry.checksum else { throw MapStoreFormatError.wrongContent }
        return square
    }

    /// The checksum an edition lists for a square holding `data`.
    public static func checksum(of data: Data) -> Data {
        Data(SHA256.hash(data: data).prefix(16))
    }

    /// The keyed code of one file under a purpose label, so a name is never another file's key.
    private func code(purpose: String, _ square: MapStoreSquare, _ part: Int) -> Data {
        let message = Data("\(purpose)|\(square.formatID)|\(part)".utf8)
        return Data(HMAC<SHA256>.authenticationCode(for: message, using: key))
    }

    /// One row of the list.
    static func entry(_ bytes: [UInt8], at offset: Int) throws -> (MapStoreSquare, Entry) {
        guard let layer = MapStoreSquare.Layer(rawValue: bytes[offset]) else { throw MapStoreFormatError.badEdition }
        let square = MapStoreSquare(layer: layer,
                                    south: Int(Int16(truncatingIfNeeded: integer(bytes, at: offset + 1, count: 2))),
                                    west: Int(Int16(truncatingIfNeeded: integer(bytes, at: offset + 3, count: 2))),
                                    side: Int(bytes[offset + 5]))
        let length = integer(bytes, at: offset + 6, count: 4)
        guard square.isOnGlobe, length > 0 else { throw MapStoreFormatError.badEdition }
        return (square, Entry(length: length, checksum: Data(bytes[(offset + 10)..<(offset + entryBytes)])))
    }

    /// A little-endian number of at most four bytes. The caller has checked the length.
    static func integer(_ bytes: [UInt8], at offset: Int, count: Int) -> Int {
        (0..<count).reduce(0) { $0 | Int(bytes[offset + $1]) << (8 * $1) }
    }

    /// Lowercase hex.
    private static func hex(_ bytes: some Sequence<UInt8>) -> String {
        let digits = Array("0123456789abcdef")
        return String(bytes.flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 0x0F)]] })
    }
}
