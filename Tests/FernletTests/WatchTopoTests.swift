import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// Values the topographic ground's tests share (watch plan step 10c). Every square here is made up.
@MainActor
private enum WatchTopoFixture {
    /// The builder's sample group: 3 S 72 W and its neighbour to the east, with every kind of feature.
    static func builderSquares() throws -> [MapStoreSquare: WorldTopoSquare] {
        let data = try Data(contentsOf: RepoRoot.url("Tests/TestData/Topo-Sample-Group.pack")), group = try WorldTopoGroup(data: data)
        return Dictionary(uniqueKeysWithValues: try group.entries.map {
            (.topo(south: $0.south, west: $0.west), try group.open($0, from: Data(data[$0.range])))
        })
    }

    /// The middle of a cell of the square whose corner is `south`, `west`.
    static func middle(of cell: Int, south: Int, west: Int) -> GeoPoint {
        GeoPoint(Double(south) + Double(9 - cell / 10) / 10 + 0.05, Double(west) + Double(cell % 10) / 10 + 0.05)
    }

    /// Uneven ground over a whole cell, with no pattern to it, so a smaller piece packs smaller.
    static func hills(_ ground: WatchTopoPatch.Ground, seed: Int = 0) throws -> Data {
        let side = ground.heightsPerBlock * 10
        var random = WorldTopoTestRandom(state: UInt64(seed + 1))
        let metres = (0..<(side * side)).map { Int16(800 + seed * 40 + $0 / side * 3 + random.next(below: 25)) }
        let whole = WatchTopoFrame(west: 0, south: 0, east: 10_000, north: 10_000)
        var bytes: [UInt8] = []
        WatchTopoHeightCoder.write(try #require(WatchTopoPatch(ground: ground, frame: whole, metres: metres)), to: &bytes)
        return Data(bytes)
    }

    static func number(_ value: Int) -> [UInt8] { value < 128 ? [UInt8(value)] : [UInt8(value & 127 | 128)] + number(value >> 7) }

    static func points(_ points: [(Int, Int)]) -> [UInt8] {
        var bytes = number(points.count) + number(points[0].0) + number(points[0].1)
        for (from, to) in zip(points, points.dropFirst()) {
            for step in [to.0 - from.0, to.1 - from.1] { bytes += number(step >= 0 ? step * 2 : -step * 2 - 1) }
        }
        return bytes
    }

    /// A cell's map lines with a trail across it that a route follows, a street the route follows and `streets` it doesn't,
    /// as many minor roads and woods, a park's edge, a lake round the whole cell and a peak at its middle.
    static func features(streets: Int = 1) -> Data {
        let zigzag = { (at: Int) in points((0..<40).map { (100 + $0 * 250, 100 + (at * 97 + $0 * $0 * 31) % 9_800) }) }
        let many = { (one: (Int) -> [UInt8]) in number(streets) + (0..<streets).flatMap(one) }
        var bytes: [UInt8] = [3, 5] + Array("Ridge".utf8) + [4] + Array("Park".utf8) + [4] + Array("Peak".utf8)
        bytes += [1, 1, 1, 1, 0] + points([(0, 5_000), (3_333, 5_100), (10_000, 5_000)])
        bytes += [5] + many { [0, 0] + zigzag($0) }
        bytes += [6] + number(streets + 1) + [0, 1, 0] + points([(4_000, 4_000), (6_000, 6_000)]) + (0..<streets).flatMap { [0, 0] + zigzag($0 + 500) }
        bytes += [10, 1, 2] + points([(0, 0), (10_000, 10_000)])
        bytes += [11] + many { [0, 1] + points([(200, 200), (9_000, 300 + $0 * 13 % 700), (5_000 + $0 * 7 % 900, 9_000)]) }
        bytes += [12, 1, 0, 1] + points([(0, 0), (10_000, 0), (10_000, 10_000), (0, 10_000)])
        bytes += [13, 1, 3] + number(3_501) + number(5_000) + number(5_000)
        return Data(bytes)
    }

    /// One route, "GR 11", national.
    static let route = Data([1, 5] + Array("Trail".utf8) + [5] + Array("GR 11".utf8) + [3, 0])

    /// A square at `south`, `west` with `cells`, each uneven ground with `features`.
    static func square(south: Int, west: Int, cells: [Int: WatchTopoPatch.Ground], streets: Int = 1) throws -> WorldTopoSquare {
        var made = WorldTopoTestSquare(south: south, west: west, routes: route, cells: [:])
        for (cell, ground) in cells {
            made.cells[cell] = .init(tier: ground.rawValue, heights: try hills(ground, seed: cell % 7), lines: features(streets: streets))
        }
        return try WorldTopoSquare(data: made.build())
    }

    /// A cut round the middle of cell 55 of a square with nine cells of ground, and what it was cut from.
    static func cut(streets: Int = 1, maxBytes: Int = WatchTopoCut.maxBytes, at point: GeoPoint? = nil) throws -> (cut: WatchTopoCut?, square: WorldTopoSquare) {
        let nine = [44, 45, 46, 54, 55, 56, 64, 65, 66]
        let square = try square(south: 38, west: -108, cells: Dictionary(uniqueKeysWithValues: nine.map { ($0, $0 == 55 ? .full : .small) }), streets: streets)
        let point = point ?? middle(of: 55, south: 38, west: -108)
        return (WatchTopoCutter.cut(around: point, from: [.topo(south: 38, west: -108): square], coming: [], maxBytes: maxBytes), square)
    }
}

/// A point of a feature inside a cut, for counting: what it belongs to and where it lies.
private struct WatchTopoMark: Hashable {
    let kind: UInt8
    let name: String?
    let place: WatchTopoPoint
    /// The routes of a way, by name; the height of a peak.
    var extra = ""
}

// MARK: - The cut

/// The ground cut on the iPhone: what the squares hold, no more and no less, at every edge.
@MainActor
@Suite struct WatchTopoCutterTests {
    private typealias F = WatchTopoFixture

    /// Every height of `cut` is the square's own at that place, and every point of a line, an area or a peak inside a cell of
    /// it is there as often as in the square, with its name and its routes.
    private func expectSame(_ cut: WatchTopoCut, _ squares: [MapStoreSquare: WorldTopoSquare], _ label: String) throws {
        let contents = cut.contents, box = contents.box
        var there: [WatchTopoMark: Int] = [:], cutOut: [WatchTopoMark: Int] = [:]
        // A cell's edge is left out: a ring clipped there may say a corner once where the square says it twice.
        let isInside = { (place: WatchTopoPoint) in
            place.east > 0 && place.north > 0 && place.east < box.width && place.north < box.height
                && (place.east + box.west * 1_000) % 10_000 != 0 && (place.north + box.south * 1_000) % 10_000 != 0
        }
        for (cell, patch) in zip(box.cells, contents.patches) {
            let number = WatchTopoCutter.number(ofCell: cell)
            guard let square = squares[WatchTopoCutter.square(ofCell: cell)], square.tier(ofCell: number) != .none else {
                #expect(!patch.ground.hasMap && patch.metres.isEmpty, "\(label)")
                continue
            }
            let heights = try #require(square.heights(inCell: number)), side = Double(heights.side), origin = box.origin(ofCell: cell)
            #expect(patch.ground == (heights.side == 360 ? .full : .small), "\(label)")
            let inset = patch.ground == .small ? 1.0 / 3 : 0
            var wrong = 0
            for row in 0..<patch.rows {
                for column in 0..<patch.columns {
                    let place = patch.place(row: row, column: column)
                    let down = (Double(origin.north) + 10_000 - place.north) / 10_000 * side - inset
                    let across = (place.east - Double(origin.east)) / 10_000 * side - inset
                    if heights.metres(row: Int(down.rounded()), column: Int(across.rounded())) != patch.metres(row: row, column: column) { wrong += 1 }
                }
            }
            #expect(wrong == 0 && patch.rows * patch.columns == patch.metres.count, "\(label): \(wrong) heights differ")
            let map = try #require(square.mapLines(inCell: number)), routes = try #require(square.routes())
            func note(_ kind: UInt8, _ name: String?, _ points: [WorldTopoMapLines.Point], _ extra: String = "") {
                for point in points {
                    let place = WatchTopoPoint(east: origin.east + Int(point.east), north: origin.north + Int(point.north))
                    if isInside(place) { there[WatchTopoMark(kind: kind, name: name, place: place, extra: extra), default: 0] += 1 }
                }
            }
            for way in map.ways { note(way.kind.rawValue, way.name, way.points, way.routes.map { routes[$0].name + routes[$0].sign }.sorted().joined()) }
            for line in map.lines { note(line.kind.rawValue, line.name, line.points) }
            for area in map.areas { note(area.kind.rawValue, area.name, area.rings.flatMap { $0 }) }
            for peak in map.peaks { note(13, peak.name, [peak.place], "\(peak.metres ?? -9)") }
        }
        func take(_ kind: WatchTopoKind, _ name: String?, _ points: [WatchTopoPoint], _ extra: String = "") {
            for place in points where isInside(place) { cutOut[WatchTopoMark(kind: kind.rawValue, name: name, place: place, extra: extra), default: 0] += 1 }
        }
        for way in contents.ways { take(way.kind, way.name, way.points, way.routes.map { contents.routes[$0].name + contents.routes[$0].sign }.sorted().joined()) }
        for line in contents.lines { take(line.kind, line.name, line.points) }
        for area in contents.areas { take(area.kind, area.name, area.rings.flatMap { $0 }) }
        for peak in contents.peaks { take(.peak, peak.name, [peak.place], "\(peak.metres ?? -9)") }
        // A crossing worked out at the cut's own edge lies on it, so it is in neither list.
        #expect(there == cutOut, "\(label): \(there.count) points in the squares, \(cutOut.count) in the cut")
    }

    /// Cut round each cell of the builder's sample with a map, both tiers and every kind of feature, the cut holds what the
    /// square's own reader gives, and comes back from its bytes the same.
    @Test func theCutHoldsWhatTheSquaresDo() throws {
        let squares = try F.builderSquares()
        for (square, cells) in [(MapStoreSquare.topo(south: -3, west: -72), [0, 57, 99]), (.topo(south: -3, west: -71), [42])] {
            for cell in cells {
                let point = F.middle(of: cell, south: -3, west: square.west / 2)
                // Its middle, and close to a corner, so the edge runs through other parts of the cell.
                for place in [point, point.offset(east: 5_000, north: -4_000), point.offset(east: -4_500, north: 5_000)] {
                    let cut = try #require(WatchTopoCutter.cut(around: place, from: squares, coming: []))
                    try expectSame(cut, squares, "cell \(cell)")
                    #expect(cut.contents.omission == .nothing && cut.contents.reach == 7_000)
                    #expect(WatchTopoCut(data: cut.data)?.contents == cut.contents, "it reads back the same")
                }
            }
        }
        let kinds = try #require(WatchTopoCutter.cut(around: F.middle(of: 0, south: -3, west: -72), from: squares, coming: [])).contents
        #expect(Set(kinds.ways.map(\.kind) + kinds.lines.map(\.kind) + kinds.areas.map(\.kind)).count == 12 && !kinds.peaks.isEmpty)
        #expect(kinds.sources.count == 1)
    }

    /// The same for made-up ground nine cells wide, whose names, sign and heights are read back by hand.
    @Test func theNamesAndSignsAreThere() throws {
        let made = try F.cut(streets: 4), cut = try #require(made.cut)
        try expectSame(cut, [.topo(south: 38, west: -108): made.square], "nine cells")
        let contents = try #require(WatchTopoCut(data: cut.data)).contents
        #expect(contents.routes == [WatchTopoRoute(name: "Trail", sign: "GR 11", network: .national)])
        let trails = contents.ways.filter { $0.kind == .trail }
        #expect(trails.count == 3 && trails.allSatisfy { $0.name == "Ridge" && $0.routes == [0] }, "the middle row, a piece in each cell")
        #expect(contents.lines.allSatisfy { $0.kind == .parkEdge && $0.name == "Park" } && !contents.lines.isEmpty)
        #expect(contents.peaks.contains { $0.name == "Peak" && $0.metres == 2_500 })
        #expect(contents.ways.map(\.kind) == contents.ways.map(\.kind).sorted())
        #expect(contents.patches.filter { $0.ground == .full }.count == 1)
    }

    /// Whole blocks within 7 km, the middle where it was asked, and good for half as far.
    @Test func howFarACutReaches() throws {
        let point = F.middle(of: 55, south: 38, west: -108).offset(east: 700, north: -300)
        let cut = try #require(try F.cut(at: point).cut), box = cut.contents.box
        #expect(cut.middle.distance(to: point) < 2)
        for (edge, away) in [(GeoPoint(Double(box.south) / 100, point.longitude), "south"), (GeoPoint(Double(box.south + box.rows) / 100, point.longitude), "north"),
                             (GeoPoint(point.latitude, Double(box.west) / 100), "west"), (GeoPoint(point.latitude, Double(box.west + box.columns) / 100), "east")] {
            #expect((5_800.0...7_050).contains(edge.distance(to: point)), "\(away): \(edge.distance(to: point))")
        }
        #expect(cut.does(at: point.offset(east: 3_400, north: 0)) && !cut.does(at: point.offset(east: 3_600, north: 0)))
        #expect(cut.ground(at: point) == .full && cut.ground(at: point.offset(east: 0, north: 20_000)) == .noMap)
        // Never a square the iPhone would not have asked for: from anywhere, all within the keeper's ten kilometres.
        for latitude in stride(from: -88.0, through: 88, by: 3.71) {
            for longitude in stride(from: -180.0, to: 180, by: 13.33) {
                let place = GeoPoint(latitude, longitude)
                guard place.isValid else { continue }
                #expect(WatchTopoCutter.squares(around: place).isSubset(of: MapStoreSquare.topo(within: MapStoreTopoKeeper.neighbourMetres, of: place)), "\(place)")
            }
        }
    }

    /// Beside a square that isn't there the ground says so: one still to come apart from one there is none of.
    @Test func aMissingNeighbourSaysSo() throws {
        let west = try F.square(south: 38, west: -108, cells: [59: .small, 49: .full]), east = try F.square(south: 38, west: -107, cells: [50: .small])
        let here = MapStoreSquare.topo(south: 38, west: -108), next = MapStoreSquare.topo(south: 38, west: -107)
        let point = GeoPoint(38.45, -107.01), over = GeoPoint(38.45, -106.97)
        #expect(WatchTopoCutter.squares(around: point) == [here, next])
        let both = try #require(WatchTopoCutter.cut(around: point, from: [here: west, next: east], coming: []))
        try expectSame(both, [here: west, next: east], "joined")
        #expect(both.ground(at: over) == .small && both.ground(at: point) == .small && both.contents.lacks.isEmpty)
        #expect(both.contents.routes.count == 1, "both squares name the route, and it is one")
        let none = try #require(WatchTopoCutter.cut(around: point, from: [here: west], coming: []))
        #expect(none.ground(at: over) == .noMap && none.ground(at: point) == .small && none.contents.lacks.isEmpty)
        let coming = try #require(WatchTopoCutter.cut(around: point, from: [here: west], coming: [next, .topo(south: 10, west: 10)]))
        #expect(coming.ground(at: over) == .notHere && coming.contents.lacks == [WatchTopoCorner(south: 38, west: -107)])
        #expect(WatchTopoCut(data: coming.data)?.contents == coming.contents)
        #expect(WatchTopoCutter.cut(around: point, from: [:], coming: [here, next]) == nil, "no ground at all is no cut")
        #expect(WatchTopoCutter.cut(around: F.middle(of: 0, south: 38, west: -108), from: [here: west], coming: []) == nil, "nor is a part without trails")
    }

    /// Over 180 degrees, and as close to a pole as a place on the map can be.
    @Test func theDateLineAndThePoles() throws {
        let west = MapStoreSquare.topo(south: 10, west: 179), east = MapStoreSquare.topo(south: 10, west: -180)
        let squares = [west: try F.square(south: 10, west: 179, cells: [59: .small]), east: try F.square(south: 10, west: -180, cells: [50: .full])]
        for point in [GeoPoint(10.45, 179.99), GeoPoint(10.45, -179.99)] {
            let cut = try #require(WatchTopoCutter.cut(around: point, from: squares, coming: []))
            try expectSame(cut, squares, "\(point)")
            #expect(cut.ground(at: GeoPoint(10.45, 179.96)) == .small && cut.ground(at: GeoPoint(10.45, -179.96)) == .full)
            #expect(cut.middle.distance(to: point) < 2 && cut.geo(cut.contents.middle).longitude < 180)
        }
        for latitude in [84.9, -84.9, 82, -60] {
            let point = GeoPoint(latitude, 12)
            guard point.isValid else { continue }
            let box = try #require(WatchTopoCutter.box(around: point, reach: WatchTopoCutter.reach))
            #expect(box.columns <= 98 && box.rows >= 11 && (1...4).contains(WatchTopoCutter.squares(around: point).count), "\(latitude)")
        }
        #expect(WatchTopoCutter.box(around: GeoPoint(.nan, 0), reach: 7_000) == nil && WatchTopoCutter.squares(around: GeoPoint(.nan, 0)).isEmpty)
    }

    /// Too large, it leaves out streets, then small roads, then woods, and only then reaches less far. A street a hiking
    /// route follows stays, and so does everything the map is for.
    @Test func whatIsLeftOutFirst() throws {
        let whole = try #require(try F.cut(streets: 30).cut)
        var limit = whole.data.count, seen: [(WatchTopoOmission, Int)] = [(whole.contents.omission, whole.contents.reach)]
        // Bounded: the seven tries.
        for _ in 0..<7 {
            guard let next = try F.cut(streets: 30, maxBytes: limit - 1).cut else { break }
            #expect(next.data.count < limit)
            limit = next.data.count
            seen.append((next.contents.omission, next.contents.reach))
            let kinds = Dictionary(grouping: next.contents.ways, by: \.kind)
            #expect(kinds[.trail] != nil && !next.contents.lines.isEmpty && !next.contents.peaks.isEmpty)
            #expect(kinds[.townStreet]?.allSatisfy { $0.routes == [0] } == true, "the street the route follows")
            #expect((kinds[.minorRoad] == nil) == (next.contents.omission.rawValue >= 2))
            #expect(next.contents.areas.contains { $0.kind == .woods } == (next.contents.omission != .woods))
            #expect(next.contents.areas.contains { $0.kind == .water })
            #expect(WatchTopoCut(data: next.data)?.contents == next.contents)
        }
        #expect(seen.map(\.0) == [.nothing, .townStreets, .smallRoads, .woods, .woods, .woods, .woods])
        #expect(seen.map(\.1) == [7_000, 7_000, 7_000, 7_000, 5_000, 3_500, 2_000])
        #expect(try F.cut(streets: 30, maxBytes: 100).cut == nil)
    }

    /// Lines and rings at the edge: what is inside stays as it is, and a crossing lies on the edge.
    @Test func theEdgeCutsCleanly() {
        let clip = WatchTopoClip(width: 100, height: 50), p = { (east: Int, north: Int) in WatchTopoPoint(east: east, north: north) }
        #expect(clip.pieces(of: [p(0, 0), p(100, 50)]) == [[p(0, 0), p(100, 50)]])
        #expect(clip.pieces(of: [p(-50, 25), p(150, 25)]) == [[p(0, 25), p(100, 25)]])
        #expect(clip.pieces(of: [p(10, 10), p(10, 90), p(20, 90), p(20, 10)]) == [[p(10, 10), p(10, 50)], [p(20, 50), p(20, 10)]], "out and in again")
        #expect(clip.pieces(of: [p(-10, 5), p(-5, 9)]).isEmpty && clip.pieces(of: [p(-10, 0), p(0, 0), p(-10, 10)]).isEmpty, "touching is not in")
        #expect(clip.pieces(of: [p(-10, -10), p(-10, 60), p(110, 60)]).isEmpty)
        #expect(clip.ring([p(1, 1), p(9, 1), p(9, 9)]) == [p(1, 1), p(9, 1), p(9, 9)])
        #expect(clip.ring([p(-10, -10), p(200, -10), p(200, 200), p(-10, 200)]).map(Set.init) == [p(0, 0), p(100, 0), p(100, 50), p(0, 50)], "all round it")
        #expect(clip.ring([p(-10, 0), p(-10, 9), p(-5, 9)]) == nil && clip.ring([p(-10, 0), p(0, 5), p(-10, 9)]) == nil)
    }
}

// MARK: - Damage

/// A cut's bytes on the watch: anything wrong is refused, and nothing traps.
@MainActor
@Suite struct WatchTopoDamageTests {
    private typealias F = WatchTopoFixture

    /// `data` with its checksum made right for what it now holds.
    private func sealed(_ data: Data) -> Data {
        var data = data
        guard data.count >= WatchTopoCut.headBytes else { return data }
        let sum = WatchTopoCut.checksum(of: data)
        data.replaceSubrange(5..<9, with: (0..<4).map { UInt8(sum >> UInt32(8 * $0) & 255) })
        return data
    }

    @Test func aDamagedCutIsRefused() throws {
        let good = try #require(try F.cut().cut).data
        #expect(WatchTopoCut(data: good) != nil && WatchTopoCut(data: (Data([1, 2]) + good)[2...]) != nil, "a slice opens")
        for count in [0, 1, 20, 21, 22, good.count / 2, good.count - 1] { #expect(WatchTopoCut(data: good.prefix(count)) == nil, "\(count) bytes") }
        #expect(WatchTopoCut(data: good + Data([0])) == nil)
        for place in stride(from: 0, to: good.count, by: 97) {
            var data = good
            data[place] ^= 4
            #expect(WatchTopoCut(data: data) == nil, "byte \(place)")
        }
        // The checksum right and the rest wrong: the version, and each length of the head.
        for (place, byte) in [(0, 0), (4, 2), (9, 1), (12, 255), (13, 1), (16, 255), (17, 1), (20, 255)] as [(Int, UInt8)] {
            var data = good
            data[place] = byte
            #expect(WatchTopoCut(data: sealed(data)) == nil, "head byte \(place)")
        }
        #expect(sealed(good) == good)
        #expect(WatchTopoCut(data: Data(count: WatchTopoCut.maxBytes + 1)) == nil)
    }

    /// Changed under the checksum and under the packing, bytes are refused or read; what reads lies inside the cut.
    /// Bounded: 3,000 tries on a small map.
    @Test func randomDamageNeverTraps() throws {
        let contents = try #require(try F.cut().cut).contents
        let map = WatchTopoMapCoder.write(contents)
        var heights: [UInt8] = [], random = WorldTopoTestRandom(state: 7), refused = 0, read = 0
        for patch in contents.patches { WatchTopoHeightCoder.write(patch, to: &heights) }
        #expect(try WatchTopoMapCoder.read(map, heights: heights) == contents)
        // Without heights, so each try is quick: the same map over ground that isn't there.
        let bare = WatchTopoContents(box: contents.box, middle: contents.middle, reach: contents.reach, omission: .nothing, sources: [.usgs3DEP],
                                     lacks: [WatchTopoCorner(south: 38, west: -107)],
                                     patches: contents.box.cells.compactMap { WatchTopoPatch(ground: .noMap, frame: contents.box.frame(ofCell: $0), metres: []) },
                                     routes: contents.routes, ways: Array(contents.ways.prefix(6)), lines: contents.lines, areas: contents.areas, peaks: contents.peaks)
        let sound = WatchTopoMapCoder.write(bare)
        #expect(try WatchTopoMapCoder.read(sound, heights: []) == bare)
        for _ in 0..<3_000 {
            var bytes = sound
            for _ in 0...random.next(below: 3) { bytes[random.next(below: bytes.count)] = UInt8(random.next(below: 256)) }
            if random.next(below: 9) == 0 { bytes.removeLast(random.next(below: bytes.count)) }
            guard let opened = try? WatchTopoMapCoder.read(bytes, heights: []) else {
                refused += 1
                continue
            }
            read += 1
            let places = opened.ways.flatMap(\.points) + opened.lines.flatMap(\.points) + opened.areas.flatMap { $0.rings.flatMap { $0 } } + opened.peaks.map(\.place)
            #expect(places.allSatisfy { (0...opened.box.width).contains($0.east) && (0...opened.box.height).contains($0.north) })
        }
        #expect(refused > 500 && read > 50, "\(refused) refused, \(read) read")
        #expect(throws: WatchTopoDamage.self) { try WatchTopoMapCoder.read(map, heights: heights + [0]) }
        #expect(throws: WatchTopoDamage.self) { try WatchTopoMapCoder.read(map, heights: Array(heights.dropLast())) }
        heights[0] = 255
        heights[contents.patches.first { $0.ground.hasMap }.map(\.metres.count) ?? 0] = 255
        #expect(throws: WatchTopoDamage.self) { try WatchTopoMapCoder.read(map, heights: heights) }
    }
}

// MARK: - On the line

/// The new message beside the old ones, which stay as they were.
@MainActor
@Suite struct WatchTopoLinkTests {
    private typealias L = WatchLinkFixture

    /// The largest cut there can be is under 1 MB as a file, with bytes that don't squeeze; no other kind may be that large.
    @Test func theLargestCutFitsAFile() throws {
        var random = WorldTopoTestRandom(state: 3)
        let cut = Data((0..<WatchTopoCut.maxBytes).map { _ in UInt8(random.next(below: 256)) }), body = WatchTopoBody(cut: cut, mapID: UUID())
        let data = try L.message(WatchLink.Kind.topo, body, link: UUID())
        #expect(data.count < 1_000_000 && data.count <= WatchLink.maxFileBytes && data.count > WatchLink.maxContextBytes, "\(data.count)")
        guard case .message(let head, let opened) = WatchLink.read(data) else {
            Issue.record("the largest cut did not open")
            return
        }
        #expect(head.kind == "topo" && WatchLink.body(WatchTopoBody.self, of: opened) == body)
        if case .unreadable = WatchLink.read(try L.message(WatchLink.Kind.map, body, link: UUID())) {} else { Issue.record("a map that large was opened") }
    }

    /// A watch without ground asks in the very bytes it always did, and an earlier iPhone reads the new ask.
    @Test func theAskIsTheOneItWas() throws {
        struct OldAsk: Codable, Equatable { let latitude: Double; let longitude: Double }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var ask = WatchMapAsk(near: GeoPoint(45.511849, -122.626049))
        #expect(String(decoding: try encoder.encode(ask), as: UTF8.self) == #"{"latitude":45.512,"longitude":-122.626}"#)
        #expect(try JSONDecoder().decode(WatchMapAsk.self, from: encoder.encode(ask)) == ask)
        ask.topoLacks = [WatchTopoCorner(south: 45, west: -122)]
        let new = try encoder.encode(ask)
        #expect(try JSONDecoder().decode(OldAsk.self, from: new) == OldAsk(latitude: 45.512, longitude: -122.626))
        #expect(try JSONDecoder().decode(WatchMapAsk.self, from: new).topoLacks == ask.topoLacks)
    }

    /// Ground on its way as a file is told from a plan and a line: a new plan drops neither.
    @Test func theFileSaysWhatItIs() {
        let tag = WatchFileTag.metadata(for: .topo)
        #expect(tag as? [String: String] == ["kind": "topo"] && WatchFileTag.isTopo(tag) && !WatchFileTag.isReplacedByNewPlan(tag))
        for other in [WatchFileTag.metadata(for: .plan), WatchFileTag.metadata(for: .route(UUID())), nil] { #expect(!WatchFileTag.isTopo(other)) }
    }
}

// MARK: - The iPhone's answer

/// What the store sends when the watch asks, and everything that keeps it from sending.
@MainActor
@Suite(.serialized)
struct WatchTopoAnswerTests {
    private typealias F = WatchTopoFixture
    /// In the sample edition: the full cell of Colorado's square, with nothing but that square round it.
    private static let colorado = WatchTopoFixture.middle(of: 57, south: 38, west: -108)
    /// The last cell of 3 S 72 W, beside 3 S 71 W, which the edition has, and 4 S, which it hasn't.
    private static let peru = WatchTopoFixture.middle(of: 99, south: -3, west: -72)

    /// A watch that keeps what was sent to it.
    private final class TopoWatch: WatchTransport {
        var onMessage: ((Data) -> Void)?
        var onChange: (() -> Void)?
        var hasCounterpart = true
        var isReachable = true
        private(set) var link: UUID?
        private(set) var kinds: [String] = []
        private(set) var cuts: [WatchTopoCut] = []
        private(set) var mapIDs: [UUID?] = []
        private(set) var drops = 0
        func start() {}
        func dropTopo() { drops += 1 }

        func send(_ data: Data, as delivery: WatchDelivery) -> Bool {
            guard case .message(let head, let opened) = WatchLink.read(data) else { return false }
            link = head.linkID
            kinds.append(head.kind)
            guard head.kind == WatchLink.Kind.topo else { return true }
            #expect(delivery == .topo && head.sessionID == nil)
            guard let body = WatchLink.body(WatchTopoBody.self, of: opened), let cut = WatchTopoCut(data: body.cut) else { return false }
            cuts.append(cut)
            mapIDs.append(body.mapID)
            return true
        }
    }

    @MainActor private struct Bench {
        let store: FernletStore
        let watch = TopoWatch()
        let shelf: MapStoreShelf

        /// A store with a watch, whose maps come from `transport`, or the sample edition's files.
        init(transport: (any MapStoreTransporting)? = nil, choice: MapsChoice = .download, shelf: MapStoreShelf = freshMapShelf()) throws {
            let store = makeTestStore(), sample = try MapStoreTopoSample.read()
            (self.store, self.shelf) = (store, shelf)
            store.startWatchLink(over: watch)
            watch.onChange?()
            store.worldFog.load()
            store.worldMaps = MapStoreKeeper(shelf: shelf, source: MapEditionTestSource(), transport: transport ?? MapStoreTestHost(sample.files),
                                             pace: MapStorePace(), defaults: try freshMapDefaults(), topoSource: MapEditionTestSource(newest: sample.edition),
                                             bringsTopo: true, hasWatchApp: { [weak store] in store?.watchLink.transport?.hasCounterpart == true },
                                             isDecoy: { [weak store] in store?.duressSessionActive ?? true })
            store.worldMaps.choose(choice)
            store.watchTopo = WatchTopoAnswerer(waits: [1, 80])
        }

        /// The watch asks, in a build with the switch on unless `isOn` says no; nothing is waited for.
        func say(at point: GeoPoint, lacks: [WatchTopoCorner]? = nil, isOn: Bool = true) throws {
            var ask = WatchMapAsk(near: point)
            ask.topoLacks = lacks
            let data = try WatchLinkFixture.message(WatchLink.Kind.needMap, ask, link: #require(watch.link), sender: GuidedWorkoutRunState.CarrierToken.watch)
            WatchTopoFeature.$testOverride.withValue(isOn) { watch.onMessage?(data) }
        }

        /// The watch asks, and the store has done all it will about it.
        func ask(at point: GeoPoint, lacks: [WatchTopoCorner]? = nil, isOn: Bool = true) async throws {
            try say(at: point, lacks: lacks, isOn: isOn)
            await store.watchTopo.settled()
            if store.watchMapStarted { await store.watchMap.settled() }
        }
    }

    /// The bytes of a square of the sample edition, as a download leaves them on the shelf.
    private func sampleSquare(south: Int, west: Int) throws -> MapStoreShelf.Region {
        let sample = try MapStoreTopoSample.read(), edition = try MapStoreTopoEdition(data: sample.edition)
        let place = try #require(edition.place(south: south, west: west))
        let parts = try zip(place.parts, edition.fileNames(of: place)).map { try edition.open(#require(sample.files[$1]), part: $0, of: place) }
        return .init(square: .topo(south: south, west: west), data: try edition.assemble(parts, at: place))
    }

    /// Asked online with no square there, the iPhone downloads it and the cut follows, beside the forest. A watch that holds
    /// one whole gets no other.
    @Test func anAskBringsTheSquareAndTheCut() async throws {
        let bench = try Bench()
        try await bench.ask(at: Self.colorado)
        #expect(bench.watch.cuts.count == 1 && bench.watch.kinds.filter { $0 == "map" }.count == 1)
        let cut = try #require(bench.watch.cuts.first)
        #expect(cut.ground(at: Self.colorado) == .full && cut.contents.lacks.isEmpty && cut.middle.distance(to: Self.colorado) < 100)
        #expect(bench.watch.mapIDs == [bench.store.watchLink.desk?.mapID])
        try await bench.ask(at: Self.colorado, lacks: [])
        #expect(bench.watch.cuts.count == 1 && bench.watch.kinds.filter { $0 == "map" }.count == 2, "the forest still goes")
        try await bench.ask(at: Self.colorado)
        #expect(bench.watch.cuts.count == 2, "a relaunched watch")
        try await bench.ask(at: GeoPoint(0.5, 0.5))
        #expect(bench.watch.cuts.count == 2, "no map there")
    }

    /// What is here goes after a moment, saying what it lacks; the rest follows when it came.
    @Test func theRestFollows() async throws {
        let shelf = freshMapShelf(), held = MapStoreHeldHost(try MapStoreTopoSample.read().files)
        shelf.keep(try sampleSquare(south: -3, west: -72), visit: shelf.visit)
        let bench = try Bench(transport: held, shelf: shelf)
        try bench.say(at: Self.peru)
        await held.waitUntilAsked()
        // Bounded: ten seconds.
        for _ in 0..<100 where bench.watch.cuts.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        let first = try #require(bench.watch.cuts.first), over = GeoPoint(-2.95, -70.995)
        #expect(first.contents.lacks == [WatchTopoCorner(south: -3, west: -71)] && first.ground(at: over) == .notHere)
        #expect(first.ground(at: Self.peru) == .small && first.ground(at: GeoPoint(-3.005, -71.05)) == .noMap)
        await held.open()
        await bench.store.watchTopo.settled()
        #expect(bench.watch.cuts.count == 2)
        #expect(bench.watch.cuts.last?.contents.lacks == [] && bench.watch.cuts.last?.ground(at: over) == .noMap, "that square has no trails there")
        // A watch that still lacks a square is sent it; one that lacks another is not.
        try await bench.ask(at: Self.peru, lacks: [WatchTopoCorner(south: -3, west: -71)])
        #expect(bench.watch.cuts.count == 3)
        try await bench.ask(at: Self.peru, lacks: [WatchTopoCorner(south: 9, west: 9)])
        #expect(bench.watch.cuts.count == 3)
    }

    /// Offline, what is here goes and the rest is let be.
    @Test func offlineWhatIsHereGoes() async throws {
        let shelf = freshMapShelf()
        shelf.keep(try sampleSquare(south: 38, west: -108), visit: shelf.visit)
        let bench = try Bench(transport: MapStoreTestHost([:]), shelf: shelf)
        try await bench.ask(at: Self.colorado)
        #expect(bench.watch.cuts.count == 1)
        try await bench.ask(at: Self.peru)
        #expect(bench.watch.cuts.count == 1 && bench.store.watchTopo.waiting == nil)
    }

    /// Everything that sends nothing, each on its own.
    enum Hold: CaseIterable { case switchOff, decoy, downloadsOff, notAsked, noWatchApp, outOfReach }

    @Test(arguments: Hold.allCases) func nothingGoesUnlessEverythingHolds(_ hold: Hold) async throws {
        let shelf = freshMapShelf()
        shelf.keep(try sampleSquare(south: 38, west: -108), visit: shelf.visit)
        let host = MapStoreTestHost([:]), choice: MapsChoice = hold == .downloadsOff ? .standard : hold == .notAsked ? .notAsked : .download
        let bench = try Bench(transport: host, choice: choice, shelf: shelf)
        switch hold {
        case .decoy: bench.store.duressSessionActive = true
        case .noWatchApp: bench.watch.hasCounterpart = false
        case .outOfReach: bench.watch.isReachable = false
        case .switchOff, .downloadsOff, .notAsked: break
        }
        try await bench.ask(at: Self.colorado, isOn: hold != .switchOff)
        #expect(!bench.watch.kinds.contains("topo") && host.requests.isEmpty)
        bench.store.duressSessionActive = false
    }

    /// With the switch off, as every shipping build was before 2027-01-01, the watch is sent the kinds it always was, and
    /// no keeper for the ground is even made.
    @Test func aBuildWithTheSwitchOffSendsWhatItDid() async throws {
        #expect(WatchTopoFeature.isOn, "on in shipping builds since 2027-01-01")
        let store = makeTestStore(), watch = TopoWatch()
        let ask = try WatchTopoFeature.$testOverride.withValue(false) {
            #expect(!WatchTopoFeature.isOn)
            store.startWatchLink(over: watch)
            watch.onChange?()
            store.worldFog.load()
            return try WatchLinkFixture.message(WatchLink.Kind.needMap, WatchMapAsk(near: Self.colorado), link: #require(watch.link),
                                                sender: GuidedWorkoutRunState.CarrierToken.watch)
        }
        let before = watch.kinds
        WatchTopoFeature.$testOverride.withValue(false) { watch.onMessage?(ask) }
        await store.watchMap.settled()
        #expect(watch.kinds == before + ["map"] && !before.contains("topo") && !store.watchTopoStarted)
        let deleted = WatchTopoFeature.$testOverride.withValue(false) {
            store.duressSessionActive = true
            store.duressSessionActive = false
            return store.deleteWorldMapHistory()
        }
        #expect(deleted && watch.drops == 0 && !store.watchTopoStarted)
    }

    /// Whatever ends an answer while its square is still coming: nothing goes after it, and a cut on its way is taken back.
    enum Ending: CaseIterable { case decoy, historyDeleted, mapsDeleted, downloadsOff }

    @Test(arguments: Ending.allCases) func whatEndsAnAnswerSendsNothing(_ ending: Ending) async throws {
        let held = MapStoreHeldHost(try MapStoreTopoSample.read().files), bench = try Bench(transport: held)
        try bench.say(at: Self.colorado)
        await held.waitUntilAsked()
        switch ending {
        case .decoy: bench.store.duressSessionActive = true
        case .historyDeleted: #expect(bench.store.deleteWorldMapHistory())
        case .mapsDeleted: #expect(bench.store.worldMaps.deleteMaps())
        case .downloadsOff: bench.store.worldMaps.choose(.standard)
        }
        await held.open()
        await bench.store.watchTopo.settled()
        #expect(bench.watch.cuts.isEmpty)
        if ending == .decoy || ending == .historyDeleted { #expect(bench.watch.drops > 0 && bench.store.watchTopo.waiting == nil) }
        bench.store.duressSessionActive = false
    }

    /// The place asked about is in no log line.
    @Test func thePlaceIsNeverLogged() throws {
        let source = try RepoRoot.source("App/Fernlet/FernletStore+WatchTopo.swift")
        #expect(source.components(separatedBy: "FernletAuditLog.log(").count == 2 && source.contains(#"FernletAuditLog.log("watch.topo.notSent")"#))
        #expect(!source.contains("print(") && !source.contains("Logger("))
    }
}

// MARK: - On the watch

/// What the watch holds, and that it goes when it should.
@MainActor
@Suite struct WatchTopoKeeperTests {
    private typealias F = WatchTopoFixture
    private static let here = WatchTopoFixture.middle(of: 55, south: 38, west: -108)

    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("watch-topo-\(UUID().uuidString)", isDirectory: true) }

    private func body(_ mapID: UUID? = nil) throws -> WatchTopoBody { WatchTopoBody(cut: try #require(try F.cut().cut).data, mapID: mapID) }

    private func isKept(in folder: URL) -> Bool { FileManager.default.fileExists(atPath: folder.appendingPathComponent(WatchTopoFile.fileName).path) }

    /// A keeper that asked at the middle of a cut and holds it.
    private func holding(in folder: URL, mapID: UUID? = nil) async throws -> WatchTopoKeeper {
        let keeper = WatchTopoKeeper(directory: folder)
        #expect(keeper.lacks(askingAt: Self.here) == nil, "nothing held: have it sent")
        keeper.take(try body(mapID))
        await keeper.settled()
        #expect(keeper.cut != nil)
        return keeper
    }

    /// It takes what it asked for, says so in the next ask, and asks for another past half the cut's reach.
    @Test func itHoldsWhatItAskedFor() async throws {
        let folder = folder(), unasked = WatchTopoKeeper(directory: folder)
        unasked.take(try body())
        await unasked.settled()
        #expect(unasked.cut == nil, "nothing was asked for")
        let keeper = try await holding(in: folder)
        #expect(!isKept(in: folder), "outside a workout it is in memory alone")
        #expect(keeper.lacks(askingAt: Self.here.offset(east: 3_000, north: 0)) == [])
        #expect(keeper.lacks(askingAt: Self.here.offset(east: 4_000, north: 0)) == nil)
        let held = keeper.cut
        keeper.take(try body())
        await keeper.settled()
        #expect(keeper.cut == held, "of another place than the one asked about last")
        keeper.forget()
        #expect(keeper.cut == nil)
        keeper.take(try body())
        await keeper.settled()
        #expect(keeper.cut == nil, "one that comes after Fernlet left the screen")
    }

    /// Damaged bytes change nothing: not what is held, not what is kept.
    @Test func aDamagedCutChangesNothing() async throws {
        let folder = folder(), keeper = try await holding(in: folder), held = keeper.cut
        var bad = try body().cut
        bad[bad.count / 2] ^= 1
        for bytes in [bad, Data(), Data(count: 40), Data(bad.prefix(100))] {
            keeper.take(WatchTopoBody(cut: bytes, mapID: nil))
            await keeper.settled()
            #expect(keeper.cut == held)
        }
    }

    /// Kept with a workout outdoors, read back after a relaunch, and deleted when the workout ends.
    @Test func itIsKeptWithTheWorkoutAndGoesWithIt() async throws {
        let folder = folder(), workout = UUID(), keeper = try await holding(in: folder), held = keeper.cut
        keeper.follow(workout, staysOpen: true)
        #expect(isKept(in: folder))
        let relaunched = WatchTopoKeeper(directory: folder)
        relaunched.follow(workout, staysOpen: false)
        await relaunched.settled()
        #expect(relaunched.cut == held && relaunched.lacks(askingAt: Self.here) == [])
        relaunched.follow(nil, staysOpen: false)
        #expect(relaunched.cut == nil && !isKept(in: folder), "the workout ended off screen")
        keeper.follow(nil, staysOpen: true)
        #expect(keeper.cut == held && !isKept(in: folder), "it ended on screen")

        // One that comes during a workout is kept as it comes; the next workout's is its own.
        let next = WatchTopoKeeper(directory: folder)
        next.follow(workout, staysOpen: true)
        _ = next.lacks(askingAt: Self.here)
        next.take(try body())
        await next.settled()
        #expect(isKept(in: folder))
        let other = WatchTopoKeeper(directory: folder)
        other.follow(UUID(), staysOpen: true)
        await other.settled()
        #expect(other.cut == nil && !isKept(in: folder), "another workout's ground is deleted")
    }

    /// A file that is damaged, in its own form or in the cut's, goes and nothing is held.
    @Test func aDamagedFileGoes() async throws {
        let workout = UUID(), folder = folder(), file = WatchTopoFile(directory: folder)
        #expect(file.read() == .none && file.remove())
        #expect(file.write(.init(sessionID: workout, body: WatchTopoBody(cut: Data([1, 2, 3]), mapID: nil))))
        let url = folder.appendingPathComponent(WatchTopoFile.fileName)
        #expect(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        let keeper = WatchTopoKeeper(directory: folder)
        keeper.follow(workout, staysOpen: true)
        await keeper.settled()
        #expect(keeper.cut == nil && !isKept(in: folder))
        try Data("not a list".utf8).write(to: url)
        #expect(file.read() == .damaged)
        keeper.follow(workout, staysOpen: true)
        #expect(!isKept(in: folder))
    }

    /// Delete map history on the iPhone takes the ground too, from the file as well, and one cut before it stays out.
    @Test func itGoesWithTheMapHistory() async throws {
        let folder = folder(), old = UUID(), new = UUID(), workout = UUID(), keeper = try await holding(in: folder, mapID: old)
        keeper.follow(workout, staysOpen: true)
        keeper.hear(mapID: old)
        #expect(keeper.cut != nil && isKept(in: folder), "the same map said again")
        keeper.hear(mapID: new)
        #expect(keeper.cut == nil && !isKept(in: folder) && keeper.lacks(askingAt: Self.here) == nil)
        keeper.take(try body(old))
        await keeper.settled()
        #expect(keeper.cut == nil, "late on its way")
        keeper.take(try body(new))
        await keeper.settled()
        #expect(keeper.cut != nil && isKept(in: folder))
        keeper.erase()
        #expect(keeper.cut == nil && !isKept(in: folder), "the iPhone was erased")
        // One still being opened when the word comes.
        _ = keeper.lacks(askingAt: Self.here)
        keeper.take(try body(old))
        keeper.hear(mapID: old)
        keeper.hear(mapID: new)
        await keeper.settled()
        #expect(keeper.cut == nil)
    }

    /// The run's keeper, which only the watch compiles, has the ground follow the piece of the forest.
    @Test func theRunsKeeperHasItFollow() throws {
        let keeper = try RepoRoot.source("App/FernletWatch/WatchRunKeeper.swift")
        for line in ["ask.topoLacks = topo.lacks(askingAt: ask.point)", "case WatchLink.Kind.topo: return takeTopo(head, opened)",
                     "topo.follow(WatchMapHolder.session(of: carrier.run), staysOpen: isInFront)", "map.forget()\n        topo.forget()",
                     "topo.hear(mapID: context.mapID)", "if carrier.linkID != before.linkID { topo.erase() }"] {
            #expect(keeper.components(separatedBy: line).count == 2, "\(line)")
        }
        #expect(keeper.contains("guard head.sender == GuidedWorkoutRunState.CarrierToken.phone, head.linkID == carrier.linkID,\n              let body = WatchLink.body(WatchTopoBody.self"))
        let line = try RepoRoot.source("App/FernletWatch/WatchConnectivityLink.swift")
        #expect(line.contains("if delivery == .topo { dropTopo() }") && line.contains("where WatchFileTag.isTopo(waiting.file.metadata) { waiting.cancel() }"))
    }
}
