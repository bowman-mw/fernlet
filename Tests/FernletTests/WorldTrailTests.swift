import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// Hiking trails on Home (heights build plan, step 12, section 6b): how a square's trail lines become pieces, how
/// saved walks wear them in (1, 5 and 15 walks, within about 15 m), and what Home then draws: stitches where a trail
/// is not walked yet (over the fog in a park, under it elsewhere, long trails alone when zoomed out), worn dirt where
/// it is, and no footpath or saved line beside a walked trail.
@MainActor
struct WorldTrailTests {
    nonisolated private static let start = GeoPoint(34.7399, -83.9371)
    nonisolated private static let today: UInt16 = 2_000

    /// A straight line `metres` east of `from`, a point every 5 m, `north` metres to the side.
    nonisolated private static func line(from: GeoPoint = start, east metres: Double, north: Double = 0) -> [GeoPoint] {
        let steps = max(1, Int(metres / 5))
        return (0...steps).map { from.offset(east: metres * Double($0) / Double(steps), north: north) }
    }

    nonisolated private static func way(_ points: [GeoPoint], name: String? = nil, route: Bool = false) -> WorldTrailNet.Way {
        WorldTrailNet.Way(name: name, carriesRoute: route, points: points)
    }

    /// An index that keeps steps, with each of `lines` walked `passes` times.
    nonisolated private static func index(_ lines: [[GeoPoint]], passes: Int) -> WornFootpathIndex {
        var index = WornFootpathIndex(keepsSteps: true)
        for line in lines {
            for _ in 0..<passes { index.add(UUID(), day: today, line: line) }
        }
        return index
    }

    nonisolated private static func drawing(_ net: WorldTrailNet, index: WornFootpathIndex, land: [WorldLandRegion] = [],
                                            saved: [[GeoPoint]] = []) -> WornWaysDrawing {
        WornWaysBuilder.make(index: index, ways: [:], today: today, trails: saved, trailStamp: 1, generation: 1,
                             hiking: WornTrailsRequest(net: net, land: land, stamp: 1))
    }

    // MARK: The net

    @Test func aTrailIsCutIntoPiecesOfAboutAHundredMetres() {
        let net = WorldTrailNet(ways: [Self.way(Self.line(east: 1_040))])
        #expect(net.pieces.count == 11)
        for piece in net.pieces.dropLast() {
            #expect(abs(WorldTrailNet.metres(along: piece.points) - 100) < 0.1)
        }
        for (one, next) in zip(net.pieces, net.pieces.dropFirst()) { #expect(one.points.last == next.points.first) }
        #expect(abs(net.pieces.reduce(0) { $0 + WorldTrailNet.metres(along: $1.points) } - 1_040) < 1)
        // Two far-apart points are cut too.
        #expect(WorldTrailNet(ways: [Self.way([Self.start, Self.start.offset(east: 450, north: 0)])]).pieces.count == 5)
        #expect(WorldTrailNet(ways: [Self.way([Self.start])]).isEmpty)
    }

    @Test func aTrailIsLongByItsLineItsNameOrARoute() {
        let far = Self.start.offset(east: 0, north: 5_000)
        let net = WorldTrailNet(ways: [Self.way(Self.line(east: 3_100)),
                                       Self.way(Self.line(from: far, east: 1_600), name: "Coosa"),
                                       Self.way(Self.line(from: far.offset(east: 0, north: 900), east: 1_600), name: "Coosa"),
                                       Self.way(Self.line(from: far.offset(east: 0, north: 1_800), east: 400), name: "Spur"),
                                       Self.way(Self.line(from: far.offset(east: 0, north: 2_700), east: 400), route: true)])
        let isLong = Dictionary(net.pieces.map { ($0.way, $0.isLong) }, uniquingKeysWith: { one, _ in one })
        #expect(isLong == [0: true, 1: true, 2: true, 3: false, 4: true])
    }

    /// A named footway is a trail with no hiking route on it (the owner, 2027-01-01: the Freeman Trail and the Trahlyta
    /// Lake Trail in Georgia are mapped so). A forest road still needs a route, and a name makes no street a trail.
    @Test func aNamedFootwayIsATrail() {
        #expect(WorldTrailNet.isTrail(kind: .footway, isNamed: true, carriesRoute: false))
        #expect(WorldTrailNet.isTrail(kind: .footway, isNamed: false, carriesRoute: true))
        #expect(!WorldTrailNet.isTrail(kind: .footway, isNamed: false, carriesRoute: false))
        #expect(WorldTrailNet.isTrail(kind: .trail, isNamed: false, carriesRoute: false))
        #expect(!WorldTrailNet.isTrail(kind: .track, isNamed: true, carriesRoute: false))
        #expect(WorldTrailNet.isTrail(kind: .track, isNamed: true, carriesRoute: true))
        // Bounded: the 13 kinds. Nothing but a trail, a footway or a forest road is ever a trail.
        for kind in WorldTopoMapLines.Kind.allCases where ![.trail, .footway, .track].contains(kind) {
            #expect(!WorldTrailNet.isTrail(kind: kind, isNamed: true, carriesRoute: true), "\(kind)")
        }
    }

    @Test func onlyHikingTrailsAreReadFromASquare() throws {
        let data = try Data(contentsOf: RepoRoot.url("Tests/TestData/Topo-Sample-Group.pack")), group = try WorldTopoGroup(data: data)
        var trails = 0, plain = 0, cells: [(cell: WorldTrailNet.Cell, lines: WorldTopoMapLines)] = []
        for entry in group.entries {
            let square = try group.open(entry, from: Data(data[entry.range]))
            for row in 0..<10 {
                for column in 0..<10 {
                    let cell = WorldTrailNet.Cell(south: square.south * 10 + row, west: square.west * 10 + column)
                    #expect(cell.square == (square.south, square.west) && cell.number == (9 - row) * 10 + column)
                    guard let lines = square.mapLines(inCell: cell.number) else { continue }
                    // A trail, a footway with a name or a hiking route, or a forest road with a route; never a street.
                    trails += lines.ways.filter { way in
                        let isNamed = way.name?.isEmpty == false, isRoute = !way.routes.isEmpty
                        return way.kind == .trail || (way.kind == .footway && (isNamed || isRoute)) || (way.kind == .track && isRoute)
                    }.count
                    plain += lines.ways.filter { $0.kind == .trail }.count
                    #expect(lines.ways.allSatisfy { way in way.kind != .townStreet || !WorldTrailNet.isTrail(way) })
                    cells.append((cell, lines))
                }
            }
        }
        let net = WorldTrailNet(cells: cells)
        #expect(plain > 0 && trails >= plain && Set(net.pieces.map { $0.way }).count == trails)
        // Every piece lies in one of the cells read, its north and east edges counted in (a trail is cut at the edge,
        // so its end point is on it).
        for piece in net.pieces {
            #expect(cells.contains { held in
                piece.points.allSatisfy { point in
                    let north = point.latitude * 10 - Double(held.cell.south), east = point.longitude * 10 - Double(held.cell.west)
                    return (-0.0001...1.0001).contains(north) && (-0.0001...1.0001).contains(east)
                }
            })
        }
    }

    @Test func aCellKnowsItsSquareSouthAndWestOfZero() {
        let cell = WorldTrailNet.Cell(containing: GeoPoint(-2.95, -71.05))
        #expect(cell == WorldTrailNet.Cell(south: -30, west: -711))
        // The square's south row, its east column.
        #expect(cell.square == (-3, -72) && cell.number == 99)
        #expect(WorldTrailNet.Cell(south: -21, west: -720).number == 0)
        #expect(WorldTrailNet.Cell(containing: GeoPoint(34.7399, -83.9371)).number == 20)
    }

    // MARK: Wear

    @Test func walksWearATrailInAtOneFiveAndFifteen() {
        let trail = Self.line(east: 600), net = WorldTrailNet(ways: [Self.way(trail)])
        #expect([0, 1, 4, 5, 14, 15, 40].map { WorldTrailWear.level(forWalks: $0) } == [nil, .one, .one, .two, .two, .three, .three])
        for (passes, level) in [(1, WornLevel.one), (5, .two), (15, .three)] {
            // Each walk wobbles up to 10 m off the trail.
            let walked = Self.index([Self.line(east: 600, north: 10)], passes: passes)
            let walks = WorldTrailWear.walks(along: net, in: walked.steps)
            #expect(walks.allSatisfy { $0 == passes })
            let drawn = Self.drawing(net, index: walked).hiking
            #expect(!drawn.walkedByLevel[level.rawValue].isEmpty && drawn.groundStitches.isEmpty)
            #expect(WornLevel.allCases.filter { $0 != level }.allSatisfy { drawn.walkedByLevel[$0.rawValue].isEmpty })
        }
    }

    @Test func aWalkBesideATrailDoesNotWearIt() {
        let net = WorldTrailNet(ways: [Self.way(Self.line(east: 600))])
        let beside = Self.index([Self.line(east: 600, north: 40)], passes: 3)
        #expect(WorldTrailWear.walks(along: net, in: beside.steps).allSatisfy { $0 == 0 })
        // A walk that only crosses it wears nothing either.
        let across = Self.index([(0...80).map { Self.start.offset(east: 300, north: Double($0) * 5 - 200) }], passes: 3)
        #expect(WorldTrailWear.walks(along: net, in: across.steps).allSatisfy { $0 == 0 })
        #expect(Self.drawing(net, index: beside).hiking.walkedByLevel.allSatisfy { $0.isEmpty })
    }

    @Test func anOutAndBackHikeIsOneWalk() {
        let trail = Self.line(east: 400), net = WorldTrailNet(ways: [Self.way(trail)])
        let walked = Self.index([trail + trail.reversed()], passes: 1)
        #expect(WorldTrailWear.walks(along: net, in: walked.steps).allSatisfy { $0 == 1 })
    }

    @Test func oneMissedPieceBetweenWalkedOnesIsWalked() {
        let net = WorldTrailNet(ways: [Self.way(Self.line(east: 700))])
        // The walk's line strays 60 m off the trail from 310 to 390 m along it.
        let walk = Self.line(east: 300) + Self.line(from: Self.start.offset(east: 310, north: 60), east: 80)
            + Self.line(from: Self.start.offset(east: 400, north: 0), east: 300)
        let walks = WorldTrailWear.walks(along: net, in: Self.index([walk], passes: 2).steps)
        #expect(walks == Array(repeating: 2, count: 7))
        // Two missed pieces in a row stay unwalked.
        let parts = [Self.line(east: 300), Self.line(from: Self.start.offset(east: 500, north: 0), east: 200)]
        #expect(WorldTrailWear.walks(along: net, in: Self.index(parts, passes: 2).steps) == [2, 2, 2, 0, 0, 2, 2])
    }

    @Test func stepsAreKeptOnlyWhenAskedFor() {
        var plain = WornFootpathIndex()
        plain.add(UUID(), day: Self.today, line: Self.line(east: 300))
        #expect(plain.steps.isEmpty)
        #expect(!Self.index([Self.line(east: 300)], passes: 1).steps.isEmpty)
        #expect(WorldTrailsFeature.isOnInShippingBuilds, "on since 2027-01-01")
    }

    // MARK: What Home draws

    @Test func aTrailNotWalkedYetIsStitchesAndOnlyLongOnesShowZoomedOut() {
        let net = WorldTrailNet(ways: [Self.way(Self.line(east: 3_200)),
                                       Self.way(Self.line(from: Self.start.offset(east: 0, north: 900), east: 500))])
        let drawn = Self.drawing(net, index: WornFootpathIndex(keepsSteps: true)).hiking
        #expect(drawn.walkedByLevel.allSatisfy { $0.isEmpty } && drawn.walkedCells.isEmpty)
        // No land file, so no park: every stitch is under the fog.
        #expect(drawn.parkStitches.isEmpty && drawn.longParkStitches.isEmpty)
        #expect(!drawn.longGroundStitches.isEmpty && drawn.groundStitches.count > drawn.longGroundStitches.count)
        #expect(!Self.drawing(net, index: WornFootpathIndex()).isEmpty)
        #expect(Self.drawing(.none, index: WornFootpathIndex()).hiking.isEmpty)
    }

    @Test func insideAParkTheStitchesGoOverTheFog() throws {
        let region = try WorldLandRegion(data: Data(contentsOf: RepoRoot.url("Tests/TestData/Land-Sample-Region.pack")))
        let parks = WorldParkIndex(regions: [region])
        let park = try #require(region.parks.first), inside = region.point(of: park.label)
        #expect(parks.contains(inside))
        let outside = try #require([0.5, 1.5, 2.5, 3.5, 4.5].lazy.map { GeoPoint(Double(region.square.south) / 2 + $0, Double(region.square.west) / 2 + $0) }
            .first { !parks.contains($0) })
        let net = WorldTrailNet(ways: [Self.way(Self.line(from: inside, east: 60)), Self.way(Self.line(from: outside, east: 60))])
        let drawn = Self.drawing(net, index: WornFootpathIndex(), land: [region]).hiking
        #expect(drawn.parkStitches.count == 1 && drawn.groundStitches.count == 1)
        #expect(Self.drawing(net, index: WornFootpathIndex()).hiking.groundStitches.count == 2)
    }

    @Test func aWalkedTrailTakesTheFootpathAndTheSavedLineBesideIt() {
        let trail = Self.line(east: 600), walk = Self.line(east: 600, north: 8)
        let net = WorldTrailNet(ways: [Self.way(trail)])
        let walked = Self.index([walk], passes: 6)
        // Without the trail the six walks wear a footpath.
        let without = Self.drawing(.none, index: walked, saved: [walk])
        #expect(!without.footpaths.isEmpty && without.hiking.isEmpty)
        let with = Self.drawing(net, index: walked, saved: [walk])
        #expect(with.footpaths.isEmpty && with.trails.isEmpty && with.zoomedOutTrails.isEmpty)
        #expect(!with.hiking.walkedByLevel[WornLevel.two.rawValue].isEmpty)
        #expect(with.contentHash != without.contentHash)
        // A walk elsewhere still wears its own footpath.
        let far = Self.line(from: Self.start.offset(east: 0, north: 500), east: 300)
        #expect(!Self.drawing(net, index: Self.index([far], passes: 3)).footpaths.isEmpty)
    }

    @Test func stitchesLeaveAGapWhereTheWornStretchEnds() throws {
        let net = WorldTrailNet(ways: [Self.way(Self.line(east: 800))])
        let drawn = Self.drawing(net, index: Self.index([Self.line(east: 400)], passes: 1)).hiking
        let worn = try #require(drawn.walkedByLevel[WornLevel.one.rawValue].last)
        let stitches = try #require(drawn.groundStitches.first)
        let gap = (try #require(stitches.xs.first) - (try #require(worn.xs.last))) / WebMercator.unitsPerMetre(at: Self.start.latitude)
        #expect(abs(gap - WorldTrailWear.joinGapMetres) < 0.5)
        #expect(WorldTrailWear.trimmed(Self.line(east: 5), fromStart: 9) == nil)
    }

    // MARK: The view's cells

    @Test func theViewAsksForTheCellsItTouchesAndNeverTooMany() {
        let size = CGSize(width: 400, height: 800)
        let home = WorldTrailsModel.cells(in: .around(Self.start, heightMetres: 1_700, size: size))
        #expect(home.contains(WorldTrailNet.Cell(containing: Self.start)) && home.count <= 4)
        // 300 m from a cell's south edge, the margin brings the cell to the south too.
        let edge = WorldTrailsModel.cells(in: .around(GeoPoint(34.7027, -83.95), heightMetres: 1_700, size: size))
        #expect(edge.contains(WorldTrailNet.Cell(south: 346, west: -840)) && edge.contains(WorldTrailNet.Cell(south: 347, west: -840)))
        let far = WorldTrailsModel.cells(in: .around(Self.start, heightMetres: 400_000, size: size))
        #expect(far.count == WorldTrailNet.maxCells && far.contains(WorldTrailNet.Cell(containing: Self.start)))
        #expect(WorldTrailsModel.cells(in: MapViewport(minX: 0, minY: 0, width: 0, height: 0)).isEmpty)
    }
}
