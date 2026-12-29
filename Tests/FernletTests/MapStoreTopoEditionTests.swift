import CryptoKit
import Foundation
import Testing
import WorldMapStore

/// A topographic edition's list, put together for a test the way `build_edition.py --topo` writes one. Its key is made up.
struct MapStoreTopoTestList {
    /// A square's row, and the length it lists.
    struct Square {
        var south: Int
        var west: Int
        var length = 60
    }

    /// A group's row and the squares written after it. Half degrees, as in the file.
    struct Group {
        var layer: UInt8 = 4
        var south: Int
        var west: Int
        var side: Int
        var squares: [Square]
        /// The length to list in place of the one its squares fill.
        var length: Int?
    }

    var partBytes = 100
    var key = Data(repeating: 7, count: 32)
    var groups: [Group]

    /// The file, closed with the code of `key`.
    var file: Data {
        let little = MapStoreTestEdition.little
        var bytes = Data(MapStoreTopoEdition.magic) + little(3, 4) + little(partBytes, 4) + Data(repeating: 0xAB, count: 16) + key
        bytes += little(groups.count, 4) + little(groups.map(\.squares.count).reduce(0, +), 4)
        for group in groups {
            let length = group.length ?? group.squares.reduce(20) { $0 + 12 + $1.length }
            bytes += Data([group.layer]) + little(group.south, 2) + little(group.west, 2) + Data([UInt8(group.side)]) + little(length, 4)
            bytes += Data(repeating: 1, count: 16)
        }
        for square in groups.flatMap(\.squares) {
            bytes += little(square.south, 2) + little(square.west, 2) + little(square.length, 4) + Data(repeating: 2, count: 16)
        }
        return bytes + Self.code(bytes, key: key)
    }

    /// The code that closes a list of `bytes`.
    static func code(_ bytes: Data, key: Data) -> Data {
        let message = Data("fernlet.world.map-store.topo-edition.v1|".utf8) + bytes
        return Data(HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: key)))
    }

    /// `file` with `bytes` written over it from `offset`, closed again with the key it then holds.
    static func changed(_ file: Data, at offset: Int, to bytes: Data) -> Data {
        var out = file.dropLast(32)
        out.replaceSubrange(offset..<(offset + bytes.count), with: bytes)
        return out + code(out, key: out[28..<60])
    }
}

/// `Tests/TestData/Topo-Sample-Edition.json`: what `edition_selftest.py --write-sample` wrote, with a made-up key.
struct MapStoreTopoSample: Decodable {
    let edition: Data
    let files: [String: Data]

    static func read() throws -> MapStoreTopoSample {
        try JSONDecoder().decode(MapStoreTopoSample.self, from: Data(contentsOf: RepoRoot.url("Tests/TestData/Topo-Sample-Edition.json")))
    }
}

/// The topographic edition's reader: held to a whole edition the build script made, and what it refuses.
struct MapStoreTopoEditionTests {
    /// Whether the reader refuses `data` as a bad edition. Any other error is a failure.
    private func isRefused(_ data: Data) -> Bool {
        do {
            _ = try MapStoreTopoEdition(data: data)
            return false
        } catch {
            #expect(error as? MapStoreFormatError == .badEdition)
            return true
        }
    }

    /// Every square of the script's edition is found, fetched by the names the script gave its files, opened, and is a
    /// square the topographic reader takes: one key, the same names and the same bytes on both sides.
    @Test func everySquareOfTheBuildScriptsEditionOpens() throws {
        let sample = try MapStoreTopoSample.read(), edition = try MapStoreTopoEdition(data: sample.edition)
        #expect(edition.files.number == 3 && edition.files.partBytes == 1_000 && edition.squareCount == 6 && edition.files.squares.count == 3)
        var asked: Set<String> = []
        for (south, west) in [(-3, -72), (-3, -71), (38, -108), (58, 179), (60, 172), (60, 174)] {
            let place = try #require(edition.place(south: south, west: west)), names = edition.fileNames(of: place)
            #expect(names.count == place.parts.count)
            let parts = try zip(place.parts, names).map { try edition.open(#require(sample.files[$1]), part: $0, of: place) }
            let square = try WorldTopoSquare(data: edition.assemble(parts, at: place))
            #expect(square.south == south && square.west == west)
            asked.formUnion(names)
        }
        #expect(asked == Set(sample.files.keys), "and no file is left over")
        #expect(edition.place(south: 38, west: -107) == nil && edition.place(south: 58, west: -181) == nil)
    }

    /// Whole groups open as the other edition's squares do, and the list's places are the ones the group's own list has.
    @Test func theListSaysWhatTheGroupsOwnListSays() throws {
        let sample = try MapStoreTopoSample.read(), edition = try MapStoreTopoEdition(data: sample.edition)
        for (group, entry) in edition.files.squares {
            let count = edition.files.parts(of: entry)
            let parts = try (0..<count).map { part in
                try edition.files.open(#require(sample.files[edition.files.fileName(of: group, part: part)]), as: group, part: part, of: count)
            }
            let list = try WorldTopoGroup(data: edition.files.assemble(parts, entry: entry))
            #expect(2 * list.south == group.south && 2 * list.west == group.west && 2 * list.side == group.side)
            for square in list.entries {
                let place = try #require(edition.place(south: square.south, west: square.west))
                #expect(place.group == group && place.range == square.range)
            }
        }
        let past = MapStoreSquare(layer: .topo, south: 116, west: 344, side: 64)
        #expect(edition.files.squares[past] != nil, "a group that starts at 172 E runs past 180")
        let committed = try Data(contentsOf: RepoRoot.url("Tests/TestData/Topo-Sample-Group.pack"))
        let first = MapStoreSquare(layer: .topo, south: -8, west: -144, side: 4)
        #expect(edition.files.squares[first]?.checksum == MapStoreEdition.checksum(of: committed))
    }

    /// A phone asks only for the files a square lies in.
    @Test func aSquareIsFetchedWithoutItsGroup() throws {
        let squares = [(10, 20, 150), (10, 21, 70), (11, 20, 300)].map { MapStoreTopoTestList.Square(south: $0.0, west: $0.1, length: $0.2) }
        let edition = try MapStoreTopoEdition(data: MapStoreTopoTestList(groups: [.init(south: 20, west: 40, side: 4, squares: squares)]).file)
        // The group's own list is 56 bytes; a file holds 100.
        let places = try squares.map { try #require(edition.place(south: $0.south, west: $0.west)) }
        #expect(places.map(\.range) == [56..<206, 206..<276, 276..<576])
        #expect(places.map(\.parts) == [0..<3, 2..<3, 2..<6])
        let place = places[1]
        #expect(edition.fileNames(of: place) == [edition.files.fileName(of: place.group, part: 2)])
        #expect(throws: MapStoreFormatError.notGenuine, "a file of the group the square is not in") {
            try edition.open(Data(count: 128), part: 1, of: place)
        }
        for parts in [[], [Data(count: 99)], [Data(count: 100), Data(count: 100)], [Data(count: 100)]] {
            #expect(throws: MapStoreFormatError.wrongContent) { try edition.assemble(parts, at: place) }
        }
    }

    /// A key that is not the edition's own is refused at opening, and neither map's list or files pass for the other's.
    @Test func aWrongKeyOrTheOtherMapsListIsRefused() throws {
        let sample = try MapStoreTopoSample.read()
        var otherKey = sample.edition
        otherKey.replaceSubrange(28..<60, with: Data(repeating: 9, count: 32))
        #expect(isRefused(otherKey))
        #expect(throws: MapStoreFormatError.badEdition) { try MapStoreEdition(data: sample.edition) }
        let world = MapStoreSquare(layer: .world, south: 80, west: -250, side: 10)
        #expect(isRefused(MapStoreTestEdition(squares: [(world, Data([1]))]).file))
        let mixed = MapStoreSquare(layer: .topo, south: 20, west: 40, side: 4)
        #expect(throws: MapStoreFormatError.badEdition, "the World's list never names a group") {
            try MapStoreEdition(data: MapStoreTestEdition(squares: [(mixed, Data([1]))]).file)
        }
        // The same list closed by another key opens, and opens none of the files.
        let edition = try MapStoreTopoEdition(data: sample.edition)
        let other = try MapStoreTopoEdition(data: MapStoreTopoTestList.changed(sample.edition, at: 28, to: Data(repeating: 9, count: 32)))
        let place = try #require(edition.place(south: 38, west: -108)), name = try #require(edition.fileNames(of: place).first)
        let sealed = try #require(sample.files[name])
        #expect(other.place(south: 38, west: -108) == place && other.fileNames(of: place) != [name])
        #expect(throws: MapStoreFormatError.notGenuine) { try other.open(sealed, part: 0, of: place) }
    }

    /// Every byte of the list counts: one changed anywhere, or a file cut short or run on, is refused and never traps.
    @Test func aDamagedFileIsRefusedWhereverTheDamageIs() throws {
        let good = try MapStoreTopoSample.read().edition
        #expect(!isRefused(good))
        for offset in good.indices {
            var bytes = good
            bytes[offset] ^= 0x41
            #expect(isRefused(bytes), "byte \(offset)")
        }
        for length in 0..<good.count { #expect(isRefused(good.prefix(length)), "\(length) bytes") }
        #expect(isRefused(good + Data([0])))
    }

    /// A list whose closing code is right is still refused for what it says.
    @Test func aListThatDoesNotAddUpIsRefused() {
        typealias Group = MapStoreTopoTestList.Group
        typealias Square = MapStoreTopoTestList.Square
        let one = [Square(south: 10, west: 20)], two = one + [Square(south: 11, west: 20)]
        let good = Group(south: 20, west: 40, side: 4, squares: two)
        #expect(!isRefused(MapStoreTopoTestList(groups: [good]).file))
        let cases: [(String, [Group])] = [
            ("the World's layer", [Group(layer: 2, south: 20, west: 40, side: 4, squares: two)]),
            ("a layer nobody knows", [Group(layer: 9, south: 20, west: 40, side: 4, squares: two)]),
            ("a side that is no block", [Group(south: 20, west: 40, side: 5, squares: two)]),
            ("a side of 0", [Group(south: 20, west: 40, side: 0, squares: two)]),
            ("a corner off the grid", [Group(south: 19, west: 40, side: 4, squares: one)]),
            ("a block past the south pole", [Group(south: -204, west: 40, side: 64, squares: [Square(south: -90, west: 20)])]),
            ("a block that starts past 180", [Group(south: 20, west: 360, side: 4, squares: [Square(south: 10, west: 180)])]),
            ("a square past 180", [Group(south: 116, west: 344, side: 64, squares: [Square(south: 60, west: 180)])]),
            ("a square outside its group", [Group(south: 20, west: 40, side: 4, squares: [Square(south: 12, west: 20)])]),
            ("squares out of order", [Group(south: 20, west: 40, side: 4, squares: two.reversed())]),
            ("a square twice", [Group(south: 20, west: 40, side: 4, squares: one + one)]),
            ("a square in two groups", [good, Group(south: 20, west: 40, side: 2, squares: one)]),
            ("a group twice", [good, good]),
            ("a square too short to be one", [Group(south: 20, west: 40, side: 4, squares: [Square(south: 10, west: 20, length: 52)])]),
            ("a square over the limit", [Group(south: 20, west: 40, side: 4, squares: [Square(south: 10, west: 20, length: 16_000_001)])]),
            ("a group longer than its squares", [Group(south: 20, west: 40, side: 4, squares: two, length: 165)]),
            ("a group shorter than its squares", [Group(south: 20, west: 40, side: 4, squares: two, length: 163)]),
            ("a group without squares", [good, Group(south: 28, west: 40, side: 4, squares: [], length: 20)]),
            ("no group", []),
        ]
        for (label, groups) in cases { #expect(isRefused(MapStoreTopoTestList(groups: groups).file), "\(label)") }
        #expect(isRefused(MapStoreTopoTestList(partBytes: 0, groups: [good]).file), "files of no bytes")
        #expect(isRefused(MapStoreTopoTestList(partBytes: 2, groups: [good]).file), "a group cut into more than 64 files")
        let file = MapStoreTopoTestList(groups: [good]).file
        for offset in [60, 64] {
            #expect(isRefused(MapStoreTopoTestList.changed(file, at: offset, to: Data(repeating: 0xFF, count: 4))), "a count of 4 billion")
        }
    }
}
