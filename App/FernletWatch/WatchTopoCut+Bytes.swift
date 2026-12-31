//
//  WatchTopoCut+Bytes.swift
//  Fernlet
//
//  The bytes of a cut of the topographic map (watch plan step 10c, build step 7), written on the iPhone and read on the Apple
//  Watch. They are never kept longer than a workout, and both apps come in one build, so the version only has to refuse a
//  build that disagrees.
//
//      0   "FWC1"
//      4   version, u8 = 1
//      5   CRC-32 of every other byte, u32
//      9   the heights' stored length, u32, and their unpacked length, u32
//      17  the map's unpacked length, u32
//      21  the heights, then the map, each packed on its own (LZMA)
//
//  All numbers are little-endian. In the map a varint is a LEB128 number of at most five bytes; a signed one is stored as a
//  zigzag. The map: box, middle, reach, omission, sources, lacking squares, one byte of ground a patch, the names, the
//  routes, then the ways, lines, areas and peaks. The heights: for each patch with a map, the low bytes of every number and
//  then the high bytes, each the zigzag of a height less its guess, as in the squares (`FWT1-Format.md`, "Heights").
//

import Foundation
#if os(iOS)
import WorldMapStore
#endif

nonisolated extension WatchTopoCut {
    static let magic: [UInt8] = Array("FWC1".utf8)
    static let version: UInt8 = 1
    static let headBytes = 21
    /// Where the checksum lies.
    private static let checksumRange = 5..<9
    /// The most bytes the map's features may unpack to.
    static let maxMapBytes = 8 << 20

    /// The cut of `contents` as bytes; nil when the system can't pack them.
    init?(_ contents: WatchTopoContents) {
        var heights: [UInt8] = []
        for patch in contents.patches { WatchTopoHeightCoder.write(patch, to: &heights) }
        let map = WatchTopoMapCoder.write(contents)
        guard map.count <= Self.maxMapBytes, let packedHeights = Self.packed(heights), let packedMap = Self.packed(map) else { return nil }
        var data = Data(Self.magic) + [Self.version] + Data(count: 4)
        for value in [packedHeights.count, heights.count, map.count] { data += Self.little(value) }
        data += packedHeights + packedMap
        data.replaceSubrange(Self.checksumRange, with: Self.little(Int(Self.checksum(of: data))))
        self.data = data
        self.contents = contents
    }

    /// The cut in `data`, or nil for anything damaged, cut short, too large, or written by another version. Nothing is
    /// unpacked before the checksum is right.
    init?(data: Data) {
        guard data.count > Self.headBytes, data.count <= Self.maxBytes else { return nil }
        let data = Data(data), head = [UInt8](data.prefix(Self.headBytes))
        let number = { (at: Int) in (0..<4).reduce(UInt32(0)) { $0 | UInt32(head[at + $1]) << UInt32(8 * $1) } }
        guard Array(head[0..<4]) == Self.magic, head[4] == Self.version, number(5) == Self.checksum(of: data) else { return nil }
        let stored = number(9), heightBytes = number(13), mapBytes = number(17)
        guard stored <= UInt32(data.count - Self.headBytes), heightBytes <= UInt32(WatchTopoHeightCoder.maxBytes),
              mapBytes <= UInt32(Self.maxMapBytes) else { return nil }
        let split = Self.headBytes + Int(stored)
        guard let map = Self.unpacked(data[split...], to: Int(mapBytes)),
              let heights = Self.unpacked(data[Self.headBytes..<split], to: Int(heightBytes)) else { return nil }
        do {
            contents = try WatchTopoMapCoder.read(map, heights: heights)
        } catch {
            return nil
        }
        self.data = data
    }

    /// `bytes` packed; none for none.
    private static func packed(_ bytes: [UInt8]) -> Data? {
        guard !bytes.isEmpty else { return Data() }
        do {
            return try (Data(bytes) as NSData).compressed(using: .lzma) as Data
        } catch {
            return nil
        }
    }

    /// `stored` unpacked, or nil when it isn't exactly `count` bytes.
    private static func unpacked(_ stored: Data, to count: Int) -> [UInt8]? {
        guard count > 0 else { return stored.isEmpty ? [] : nil }
        do {
            let bytes = try (Data(stored) as NSData).decompressed(using: .lzma) as Data
            return bytes.count == count ? [UInt8](bytes) : nil
        } catch {
            return nil
        }
    }

    private static func little(_ value: Int) -> [UInt8] {
        let bits = UInt32(clamping: value)
        return [UInt8(bits & 0xFF), UInt8(bits >> 8 & 0xFF), UInt8(bits >> 16 & 0xFF), UInt8(bits >> 24)]
    }

    /// The CRC-32 (zlib's) of `data` without the checksum's own bytes, half a byte at a time.
    static func checksum(of data: Data) -> UInt32 {
        var value: UInt32 = 0xFFFF_FFFF
        // Bounded: the bytes of a cut.
        for part in [data.prefix(checksumRange.lowerBound), data.dropFirst(checksumRange.upperBound)] {
            for byte in part {
                value ^= UInt32(byte)
                value = value >> 4 ^ halves[Int(value & 0xF)]
                value = value >> 4 ^ halves[Int(value & 0xF)]
            }
        }
        return ~value
    }

    /// The CRC-32 of each half byte.
    private static let halves: [UInt32] = (0..<16).map { half in
        (0..<4).reduce(UInt32(half)) { value, _ in value & 1 == 1 ? value >> 1 ^ 0xEDB8_8320 : value >> 1 }
    }
}

/// Why a cut's bytes were refused. A token for tests, never shown.
nonisolated enum WatchTopoDamage: Error {
    case tooShort, number, count, name, box, ground, height, kind, point, route, leftOver
}

/// A patch's heights as bytes, and back.
nonisolated enum WatchTopoHeightCoder {
    /// The most bytes the heights of a cut take: every block full, two bytes a height.
    static let maxBytes = WatchTopoBox.maxRows * WatchTopoBox.maxColumns * 36 * 36 * 2

    /// Adds `patch`'s heights to `bytes`.
    static func write(_ patch: WatchTopoPatch, to bytes: inout [UInt8]) {
        let start = bytes.count, count = patch.metres.count
        bytes.append(contentsOf: repeatElement(0, count: count * 2))
        for place in 0..<count {
            let less = Int(patch.metres[place]) - guess(patch.metres, at: place, across: patch.columns)
            let step = less >= 0 ? less * 2 : -less * 2 - 1
            bytes[start + place] = UInt8(step & 0xFF)
            bytes[start + count + place] = UInt8(step >> 8 & 0xFF)
        }
    }

    /// The heights of a patch of `ground` over `frame`, which start at `at` in `bytes`; moves `at` past them.
    static func read(_ bytes: [UInt8], at: inout Int, ground: WatchTopoPatch.Ground, frame: WatchTopoFrame) throws -> WatchTopoPatch {
        let size = WatchTopoPatch.size(of: ground, over: frame), count = size.rows * size.columns
        guard bytes.count - at >= count * 2 else { throw WatchTopoDamage.tooShort }
        var metres = [Int16](repeating: 0, count: count)
        for place in 0..<count {
            let step = Int(bytes[at + place]) | Int(bytes[at + count + place]) << 8
            let height = guess(metres, at: place, across: size.columns) + (step >> 1 ^ -(step & 1))
            guard WatchTopoPatch.range.contains(height) else { throw WatchTopoDamage.height }
            metres[place] = Int16(height)
        }
        at += count * 2
        guard let patch = WatchTopoPatch(ground: ground, frame: frame, metres: metres) else { throw WatchTopoDamage.height }
        return patch
    }

    /// The median-edge guess of LOCO-I for the height at `place`, from those to its west, north and north-west.
    private static func guess(_ metres: [Int16], at place: Int, across columns: Int) -> Int {
        guard place > 0 else { return 0 }
        guard place >= columns else { return Int(metres[place - 1]) }
        let north = Int(metres[place - columns])
        guard place % columns != 0 else { return north }
        let west = Int(metres[place - 1]), corner = Int(metres[place - columns - 1])
        if corner >= max(west, north) { return min(west, north) }
        if corner <= min(west, north) { return max(west, north) }
        return west + north - corner
    }
}

/// Everything of a cut but its heights as bytes, and back.
nonisolated enum WatchTopoMapCoder {
    // MARK: Writing

    static func write(_ contents: WatchTopoContents) -> [UInt8] {
        var writer = WatchTopoWriter(), names = WatchTopoNames()
        let box = contents.box
        writer.signed(box.south)
        writer.signed(box.west)
        for value in [box.rows, box.columns, contents.middle.east, contents.middle.north, contents.reach] { writer.number(value) }
        writer.bytes.append(contents.omission.rawValue)
        writer.list(contents.sources.map(\.rawValue).sorted()) { $0.bytes.append($1) }
        writer.list(contents.lacks) {
            $0.signed($1.south)
            $0.signed($1.west)
        }
        writer.bytes += contents.patches.map(\.ground.rawValue)
        // The features come after the names they use, which are known only once they are written.
        var features = WatchTopoWriter()
        write(contents, to: &features, &names)
        writer.list(names.all) { $0.text($1) }
        writer.list(contents.routes) {
            $0.text($1.name)
            $0.text($1.sign)
            $0.bytes.append($1.network.rawValue)
        }
        return writer.bytes + features.bytes
    }

    private static func write(_ contents: WatchTopoContents, to writer: inout WatchTopoWriter, _ names: inout WatchTopoNames) {
        writer.list(contents.ways) { writer, way in
            writer.bytes.append(way.kind.rawValue)
            writer.number(names.number(of: way.name))
            writer.list(way.routes) { $0.number($1) }
            writer.points(way.points)
        }
        writer.list(contents.lines) { writer, line in
            writer.bytes.append(line.kind.rawValue)
            writer.number(names.number(of: line.name))
            writer.points(line.points)
        }
        writer.list(contents.areas) { writer, area in
            writer.bytes.append(area.kind.rawValue)
            writer.number(names.number(of: area.name))
            writer.list(area.rings) { $0.points($1) }
        }
        writer.list(contents.peaks) { writer, peak in
            writer.number(names.number(of: peak.name))
            writer.number(peak.metres.map { $0 - WatchTopoPatch.range.lowerBound + 1 } ?? 0)
            writer.number(peak.place.east)
            writer.number(peak.place.north)
        }
    }

    // MARK: Reading

    /// The contents in `map` and `heights`. Throws ``WatchTopoDamage`` for whatever the format doesn't allow.
    static func read(_ map: [UInt8], heights: [UInt8]) throws -> WatchTopoContents {
        var reader = WatchTopoReader(map)
        guard let box = WatchTopoBox(south: try reader.signed(), west: try reader.signed(), rows: try reader.number(),
                                     columns: try reader.number()) else { throw WatchTopoDamage.box }
        reader.box = box
        let middle = try reader.point(), reach = try reader.number(), rawOmission = try reader.byte()
        guard reach > 0, reach <= 100_000, let omission = WatchTopoOmission(rawValue: rawOmission) else { throw WatchTopoDamage.box }
        let sources = try reader.list(ofAtLeast: 1) { try $0.token(WatchTopoHeightSource.self) }
        let lacks = try reader.list(ofAtLeast: 2) { WatchTopoCorner(south: try $0.signed(), west: try $0.signed()) }
        guard lacks.allSatisfy({ (-90..<90).contains($0.south) && (-180..<180).contains($0.west) }) else { throw WatchTopoDamage.box }
        let patches = try readPatches(&reader, box, heights)
        reader.names = try reader.list(ofAtLeast: 1) { try $0.text() }
        let routes = try reader.list(ofAtLeast: 3) {
            WatchTopoRoute(name: try $0.text(), sign: try $0.text(), network: try $0.token(WatchTopoRoute.Network.self))
        }
        let ways = try reader.list(ofAtLeast: 5) { try readWay(&$0, routeCount: routes.count) }
        let lines = try reader.list(ofAtLeast: 5) {
            WatchTopoLine(kind: try $0.kind(.stream ... .parkEdge), name: try $0.name(), points: try $0.points(least: 2))
        }
        let areas = try reader.list(ofAtLeast: 5) { try readArea(&$0) }
        let peaks = try reader.list(ofAtLeast: 4) {
            WatchTopoPeak(name: try $0.name(), metres: try readPeakHeight(&$0), place: try $0.point())
        }
        guard reader.isAtEnd else { throw WatchTopoDamage.leftOver }
        return WatchTopoContents(box: box, middle: middle, reach: reach, omission: omission, sources: Set(sources), lacks: lacks,
                                 patches: patches, routes: routes, ways: ways, lines: lines, areas: areas, peaks: peaks)
    }

    /// The patches: one byte of ground each, then their heights from `heights`, which they must use up. Bounded: the box's cells.
    private static func readPatches(_ reader: inout WatchTopoReader, _ box: WatchTopoBox, _ heights: [UInt8]) throws -> [WatchTopoPatch] {
        var patches: [WatchTopoPatch] = [], at = 0
        for cell in box.cells {
            let ground = try reader.token(WatchTopoPatch.Ground.self)
            patches.append(try WatchTopoHeightCoder.read(heights, at: &at, ground: ground, frame: box.frame(ofCell: cell)))
        }
        guard at == heights.count else { throw WatchTopoDamage.leftOver }
        return patches
    }

    private static func readWay(_ reader: inout WatchTopoReader, routeCount: Int) throws -> WatchTopoWay {
        let kind = try reader.kind(.trail ... .townStreet), name = try reader.name()
        let routes = try reader.list(ofAtLeast: 1) { try $0.number() }
        guard routes.allSatisfy({ $0 < routeCount }), zip(routes, routes.dropFirst()).allSatisfy(<) else { throw WatchTopoDamage.route }
        return WatchTopoWay(kind: kind, name: name, routes: routes, points: try reader.points(least: 2))
    }

    private static func readArea(_ reader: inout WatchTopoReader) throws -> WatchTopoArea {
        let kind = try reader.kind(.woods ... .water), name = try reader.name()
        let rings = try reader.list(ofAtLeast: 7) { try $0.points(least: 3) }
        guard !rings.isEmpty else { throw WatchTopoDamage.count }
        return WatchTopoArea(kind: kind, name: name, rings: rings)
    }

    private static func readPeakHeight(_ reader: inout WatchTopoReader) throws -> Int? {
        let stored = try reader.number()
        guard stored <= WatchTopoPatch.range.count else { throw WatchTopoDamage.height }
        return stored == 0 ? nil : stored - 1 + WatchTopoPatch.range.lowerBound
    }
}

nonisolated extension WatchTopoKind: Comparable {
    static func < (one: WatchTopoKind, other: WatchTopoKind) -> Bool { one.rawValue < other.rawValue }
}

/// The names a cut's features use, each once, counted from 1 in the order they are first used.
private nonisolated struct WatchTopoNames {
    private(set) var all: [String] = []
    private var numbers: [String: Int] = [:]

    /// The number of `name`; 0 for none.
    mutating func number(of name: String?) -> Int {
        guard let name else { return 0 }
        if let known = numbers[name] { return known }
        all.append(name)
        numbers[name] = all.count
        return all.count
    }
}

/// Writes the pieces of a cut's map.
private nonisolated struct WatchTopoWriter {
    var bytes: [UInt8] = []

    /// A varint. Everything written is a count or a place, far under 32 bits.
    mutating func number(_ value: Int) {
        var left = UInt32(clamping: value)
        // Bounded: five groups of seven bits.
        for _ in 0..<5 {
            let low = UInt8(left & 0x7F)
            left >>= 7
            bytes.append(left == 0 ? low : low | 0x80)
            if left == 0 { return }
        }
    }

    mutating func signed(_ value: Int) { number(value >= 0 ? value * 2 : -value * 2 - 1) }

    mutating func text(_ text: String) {
        let utf8 = Array(text.utf8)
        number(utf8.count)
        bytes += utf8
    }

    mutating func list<Item>(_ items: [Item], _ write: (inout WatchTopoWriter, Item) -> Void) {
        number(items.count)
        for item in items { write(&self, item) }
    }

    /// How many points, the first, then each one's step from the one before.
    mutating func points(_ points: [WatchTopoPoint]) {
        number(points.count)
        guard var last = points.first else { return }
        number(last.east)
        number(last.north)
        for point in points.dropFirst() {
            signed(point.east - last.east)
            signed(point.north - last.north)
            last = point
        }
    }
}

/// Reads the pieces of a cut's map, each checked as it is read. Never past the end.
private nonisolated struct WatchTopoReader {
    private let bytes: [UInt8]
    private var at = 0
    /// The ground every point must lie in; set once it is read.
    var box: WatchTopoBox?
    /// The names features use; set once they are read.
    var names: [String] = []

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    var isAtEnd: Bool { at == bytes.count }

    mutating func byte() throws -> UInt8 {
        guard at < bytes.count else { throw WatchTopoDamage.tooShort }
        defer { at += 1 }
        return bytes[at]
    }

    /// A varint of at most 31 bits, so it is a whole number on every watch.
    mutating func number() throws -> Int {
        var value: UInt64 = 0
        // Bounded: five groups of seven bits.
        for group in 0..<5 {
            let next = try byte()
            value |= UInt64(next & 0x7F) << UInt64(7 * group)
            guard next & 0x80 == 0 else { continue }
            guard value <= UInt64(Int32.max) else { throw WatchTopoDamage.number }
            return Int(value)
        }
        throw WatchTopoDamage.number
    }

    mutating func signed() throws -> Int {
        let stored = try number()
        return stored >> 1 ^ -(stored & 1)
    }

    mutating func token<Token: RawRepresentable>(_ type: Token.Type) throws -> Token where Token.RawValue == UInt8 {
        guard let token = Token(rawValue: try byte()) else { throw WatchTopoDamage.ground }
        return token
    }

    mutating func kind(_ allowed: ClosedRange<WatchTopoKind>) throws -> WatchTopoKind {
        guard let kind = WatchTopoKind(rawValue: try byte()), allowed.contains(kind) else { throw WatchTopoDamage.kind }
        return kind
    }

    /// How many items of `least` bytes or more follow; refused when the bytes left can't hold them.
    private mutating func count(ofAtLeast least: Int) throws -> Int {
        let count = try number()
        guard count <= (bytes.count - at) / least else { throw WatchTopoDamage.count }
        return count
    }

    /// A list of items of `least` bytes or more. Bounded: the bytes left.
    mutating func list<Item>(ofAtLeast least: Int, _ read: (inout WatchTopoReader) throws -> Item) throws -> [Item] {
        let count = try count(ofAtLeast: least)
        var items: [Item] = []
        items.reserveCapacity(count)
        for _ in 0..<count { items.append(try read(&self)) }
        return items
    }

    mutating func text() throws -> String {
        let count = try count(ofAtLeast: 1)
        guard let text = String(validating: bytes[at..<(at + count)], as: UTF8.self) else { throw WatchTopoDamage.name }
        at += count
        return text
    }

    mutating func name() throws -> String? {
        let number = try number()
        guard number <= names.count else { throw WatchTopoDamage.name }
        return number == 0 ? nil : names[number - 1]
    }

    private func place(east: Int, north: Int) throws -> WatchTopoPoint {
        guard let box, (0...box.width).contains(east), (0...box.height).contains(north) else { throw WatchTopoDamage.point }
        return WatchTopoPoint(east: east, north: north)
    }

    mutating func point() throws -> WatchTopoPoint { try place(east: try number(), north: try number()) }

    /// A line of `least` points or more. Bounded: a point takes at least two bytes.
    mutating func points(least: Int) throws -> [WatchTopoPoint] {
        let count = try count(ofAtLeast: 2)
        guard count >= least else { throw WatchTopoDamage.count }
        var last = try point(), points = [last]
        points.reserveCapacity(count)
        for _ in 1..<count {
            last = try place(east: last.east + (try signed()), north: last.north + (try signed()))
            points.append(last)
        }
        return points
    }
}
