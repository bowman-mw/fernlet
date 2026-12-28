import Foundation
import SwiftUI
import Testing
import UIKit
import WorldMapStore
@testable import Fernlet

/// Grey roads where they meet, loop or run side by side (owner 2026-12-27: "it messes up if the 2 lanes in a road are too
/// far apart, at round abouts, at back to back turns"). Each case is a few true roads in Portland, driven ten times each
/// with GPS noise and counted as the app counts a drive; what ``WornWaysBuilder`` draws must close its loops, meet at one
/// point with nothing doubled, and draw two roads too close to tell apart as one line. The renders (the app's own
/// ``WornWaysPainter``) go beside ``WornPathsSmoothingTests``' own.
@MainActor
struct WornWaysJunctionTests {
    typealias Spot = (east: Double, north: Double)
    nonisolated static let origin = WornPathsSmoothingTests.road.origin
    nonisolated static let seeds: [UInt64] = [7, 8, 9, 10, 11, 12, 13, 14]

    // MARK: Scenes

    /// A few true roads, each a line of corners in metres east and north of ``origin``.
    nonisolated struct Scene: Sendable, CustomTestStringConvertible {
        let name: String
        let roads: [[Spot]]
        /// How many times each road is driven; ten where it isn't said.
        var drives: [Int] = []
        var testDescription: String { name }
    }

    nonisolated static let block = Scene(name: "Block loop", roads: [[(0, 0), (300, 0), (300, 200), (0, 200), (0, 0)]])
    nonisolated static let crossroads = Scene(name: "Crossroads", roads: [[(-500, 30), (500, -30)], [(40, -500), (-40, 500)]])
    nonisolated static let merge = Scene(name: "Merge at 15 degrees", roads: [[(0, -600), (0, 600)], [(-155.3, -579.6), (0, 0), (0, 600)]])
    nonisolated static let joining = Scene(name: "60 m apart, joining", roads: [[(0, -600), (0, 600)], [(60, -600), (60, 300), (0, 450), (0, 600)]])
    nonisolated static let divided = directions(40)
    /// A street driven four times between two roads driven ten.
    nonisolated static let rareLink = Scene(name: "Rare link", roads: directions(100).roads + [[(0, 0), (100, 0)]], drives: [10, 10, 4])
    /// Sixteen downtown blocks of 80 m.
    nonisolated static let smallBlocks = Scene(name: "Small blocks, 80 m", roads: (0...4).flatMap { line -> [[Spot]] in
        let at = Double(line) * 80
        return [[(0, at), (320, at)], [(at, 0), (at, 320)]]
    })
    nonisolated static let grid = Scene(name: "Grid of streets", roads: [
        [(0, 0), (400, 0)], [(0, 200), (400, 200)], [(0, 400), (400, 400)], [(0, 0), (0, 400)], [(200, 0), (200, 400)], [(400, 0), (400, 400)]
    ])

    /// A road whose two directions run `apart` metres apart.
    nonisolated static func directions(_ apart: Double) -> Scene {
        Scene(name: "Directions \(Int(apart)) m apart", roads: [[(0, -600), (0, 600)], [(apart, 600), (apart, -600)]])
    }

    /// A crossroads with a roundabout of `radius`, driven on the right: straight on each way, and one left turn.
    nonisolated static func roundabout(_ radius: Double) -> Scene {
        func arc(_ from: Double, _ to: Double) -> [Spot] {
            stride(from: from, through: to, by: 15).map { (radius * cos($0 * .pi / 180), radius * sin($0 * .pi / 180)) }
        }
        return Scene(name: "Roundabout \(Int(radius)) m", roads: [
            [(0, -400)] + arc(270, 450) + [(0, 400)], [(0, 400)] + arc(90, 270) + [(0, -400)],
            [(-400, 0)] + arc(180, 360) + [(400, 0)], [(400, 0)] + arc(0, 180) + [(-400, 0)], [(0, -400)] + arc(270, 540) + [(-400, 0)]
        ])
    }

    /// Two right-angle turns `apart` metres apart.
    nonisolated static func turns(_ apart: Double) -> Scene {
        Scene(name: "Turns \(Int(apart)) m apart", roads: [[(-400, 0), (0, 0), (0, apart), (400, apart)]])
    }

    /// One drive along `road`: a reading every 25 m, in a lane 0 to 4 m right of the line, 6 m of noise across it.
    nonisolated static func drive(_ road: [Spot], _ random: inout WornPathsSmoothingTests.Seeded) -> [GeoPoint] {
        let lane = Double.random(in: 0...4, using: &random)
        var points: [GeoPoint] = [], from = Double.random(in: 0..<25, using: &random)
        for (a, b) in zip(road, road.dropFirst()) {
            let length = hypot(b.east - a.east, b.north - a.north), e = (b.east - a.east) / length, n = (b.north - a.north) / length
            while from <= length {
                let across = lane + 6 * random.gaussian()
                points.append(origin.offset(east: a.east + e * from + n * across, north: a.north + n * from - e * across))
                from += 25
            }
            from -= length
        }
        return points
    }

    /// The counter after ten drives of each road of `scene`, as `kind`.
    nonisolated static func ways(_ scene: Scene, seed: UInt64, kind: WornWayKind = .road) -> [WornWayKey: WornTally] {
        var random = WornPathsSmoothingTests.Seeded(state: seed), ways: [WornWayKey: WornTally] = [:]
        for index in 0..<10 {
            let day = WornPathsSmoothingTests.today - UInt16(10 - index)
            for (place, road) in scene.roads.enumerated() where index < (scene.drives.isEmpty ? 10 : scene.drives[place]) {
                for cell in WornFootpaths.cells(along: drive(road, &random)) {
                    let key = WornWayKey(cell: cell, kind: kind)
                    if var tally = ways[key] {
                        tally.pass(on: day, thresholds: .forKind(kind))
                        ways[key] = tally
                    } else {
                        ways[key] = .first(on: day)
                    }
                }
            }
        }
        return ways
    }

    // MARK: Measures

    /// What is drawn of a scene: its lines in metres east and north of ``origin``.
    nonisolated struct Drawn {
        let lines: [[Spot]]

        init(_ lines: [[(x: Double, y: Double)]]) {
            let unit = WebMercator.unitsPerMetre(at: origin.latitude), middle = WebMercator.unit(origin)
            self.lines = lines.map { $0.map { (($0.x - middle.x) / unit, (middle.y - $0.y) / unit) } }
        }

        init(_ scene: Scene, seed: UInt64, kind: WornWayKind = .road) {
            let ways = WornWaysJunctionTests.ways(scene, seed: seed, kind: kind)
            self.init(WornWaysSmoothing.smoothedLines(WornWaysSmoothing.pooledLevels(ways, kind: kind, today: WornPathsSmoothingTests.today),
                                                      weights: WornWaysSmoothing.weights(ways, kind: kind)).map(\.points))
        }

        /// How many line ends meet at each point where a line ends.
        private var ends: [Int] {
            var count: [[Double]: Int] = [:]
            for line in lines { for end in [line[0], line[line.count - 1]] { count[[end.east, end.north], default: 0] += 1 } }
            return Array(count.values)
        }

        /// The ends nothing meets, and the points where three lines or more do.
        var looseEnds: Int { ends.filter { $0 == 1 }.count }
        var junctions: Int { ends.filter { $0 > 2 }.count }
        var length: Double { lines.reduce(0) { $0 + WornWaysJunctionTests.length($1) } }

        /// The longest stretch of `scene`'s roads with no line within `reach` metres.
        func longestGap(_ scene: Scene, reach: Double = 20) -> Double {
            var longest = 0.0
            for road in scene.roads {
                var run = 0.0
                for spot in WornWaysJunctionTests.walk(road) {
                    run = WornWaysJunctionTests.distance(spot, to: lines) > reach ? run + 5 : 0
                    longest = max(longest, run)
                }
            }
            return longest
        }

        /// The furthest any line strays from `scene`'s roads.
        func furthestOff(_ scene: Scene) -> Double {
            lines.flatMap(WornWaysJunctionTests.walk).map { WornWaysJunctionTests.distance($0, to: scene.roads) }.max() ?? .infinity
        }

        /// Where the lines cross `north` metres north, from west to east.
        func crossings(north: Double) -> [Double] {
            lines.flatMap { line in
                zip(line, line.dropFirst()).compactMap { a, b -> Double? in
                    guard (a.north <= north) != (b.north <= north) else { return nil }
                    return a.east + (b.east - a.east) * (north - a.north) / (b.north - a.north)
                }
            }.sorted()
        }
    }

    nonisolated static func length(_ line: [Spot]) -> Double {
        zip(line, line.dropFirst()).reduce(0) { $0 + hypot($1.1.east - $1.0.east, $1.1.north - $1.0.north) }
    }

    /// `line` every 5 m.
    nonisolated static func walk(_ line: [Spot]) -> [Spot] {
        zip(line, line.dropFirst()).flatMap { a, b -> [Spot] in
            let steps = max(1, Int(hypot(b.east - a.east, b.north - a.north) / 5))
            return (0...steps).map { step in
                let t = Double(step) / Double(steps)
                return (a.east + (b.east - a.east) * t, a.north + (b.north - a.north) * t)
            }
        }
    }

    nonisolated static func distance(_ spot: Spot, to lines: [[Spot]]) -> Double {
        var best = Double.infinity
        for line in lines {
            for (a, b) in zip(line, line.dropFirst()) {
                let dx = b.east - a.east, dy = b.north - a.north, square = dx * dx + dy * dy
                let t = square > 0 ? max(0, min(1, ((spot.east - a.east) * dx + (spot.north - a.north) * dy) / square)) : 0
                best = min(best, hypot(spot.east - a.east - t * dx, spot.north - a.north - t * dy))
            }
        }
        return best
    }

    // MARK: Loops and meetings

    /// A drive round the block closes, whatever is counted (roads, railways and ferry wakes draw the same way).
    @Test(arguments: seeds, [WornWayKind.road, .rail, .ferry])
    func aLoopCloses(seed: UInt64, kind: WornWayKind) {
        let drawn = Drawn(Self.block, seed: seed, kind: kind)
        #expect(drawn.looseEnds == 0 && drawn.junctions == 0, "\(drawn.looseEnds) loose ends, \(drawn.junctions) junctions")
        #expect(drawn.longestGap(Self.block, reach: 25) < 20, "\(drawn.longestGap(Self.block, reach: 25)) m undrawn")
        #expect(drawn.length < Self.length(Self.block.roads[0]) * 1.03, "nothing doubled: \(drawn.length) m")
    }

    /// Two roads cross at one point, with a small or a large roundabout too, and no stub doubles beside it.
    @Test(arguments: seeds, [crossroads, roundabout(15), roundabout(35)])
    func aCrossingIsOnePoint(seed: UInt64, scene: Scene) {
        let drawn = Drawn(scene, seed: seed)
        #expect(drawn.junctions == 1 && drawn.looseEnds == 4, "\(drawn.junctions) junctions, \(drawn.looseEnds) loose ends")
        #expect(drawn.longestGap(scene, reach: 25) < 20, "\(drawn.longestGap(scene, reach: 25)) m undrawn")
        #expect(drawn.length < 2_050, "nothing doubled: \(drawn.length) m")
    }

    /// Two roads that merge meet once: one line down the middle where they are too close to tell apart, then two.
    @Test(arguments: seeds) func aMergeMeetsOnce(seed: UInt64) {
        let drawn = Drawn(Self.merge, seed: seed)
        #expect(drawn.junctions == 1 && drawn.looseEnds <= 4, "\(drawn.junctions) junctions, \(drawn.looseEnds) loose ends")
        #expect(drawn.furthestOff(Self.merge) < 40, "\(drawn.furthestOff(Self.merge)) m off")
        #expect(drawn.crossings(north: 300).count == 1)
        #expect(drawn.crossings(north: -500).count == 2)
    }

    /// Four blocks draw as four blocks: every corner closed, one point at each of the five meetings.
    @Test(arguments: seeds) func aGridHoldsTogether(seed: UInt64) {
        let drawn = Drawn(Self.grid, seed: seed)
        #expect(drawn.looseEnds == 0 && drawn.junctions == 5, "\(drawn.looseEnds) loose ends, \(drawn.junctions) junctions")
        #expect(drawn.longestGap(Self.grid, reach: 25) < 20, "\(drawn.longestGap(Self.grid, reach: 25)) m undrawn")
        #expect(drawn.length < 2_400 * 1.03, "nothing doubled: \(drawn.length) m")
    }

    // MARK: Side by side

    /// Two directions too close to tell apart are one line down the middle, never a zigzag from side to side.
    @Test(arguments: seeds, [15.0, 25, 40]) func closeDirectionsAreOneLine(seed: UInt64, apart: Double) {
        let drawn = Drawn(Self.directions(apart), seed: seed)
        #expect(drawn.junctions == 0 && drawn.looseEnds == 2, "\(drawn.junctions) junctions, \(drawn.looseEnds) loose ends")
        for north in stride(from: -550.0, through: 550, by: 50) {
            let across = drawn.crossings(north: north)
            #expect(across.count == 1 && abs((across.first ?? .infinity) - apart / 2) < 14, "\(across) at \(north)")
        }
    }

    /// Two roads 60 m apart that join are one line along the stretch they share, and it carries on whole past the join.
    @Test(arguments: seeds) func roadsThatJoinAreOneLine(seed: UInt64) {
        let drawn = Drawn(Self.joining, seed: seed)
        #expect(drawn.junctions <= 1, "\(drawn.junctions) junctions")
        for north in stride(from: -250.0, through: 550, by: 50) {
            #expect(drawn.crossings(north: north).count == 1, "\(drawn.crossings(north: north)) at \(north)")
        }
    }

    /// Two roads far enough apart to tell apart stay two.
    @Test(arguments: seeds) func roadsWellApartStayTwo(seed: UInt64) {
        let scene = Self.directions(100), drawn = Drawn(scene, seed: seed)
        #expect(drawn.junctions == 0 && drawn.looseEnds == 4, "\(drawn.junctions) junctions, \(drawn.looseEnds) loose ends")
        #expect(drawn.longestGap(scene, reach: 25) < 25, "\(drawn.longestGap(scene, reach: 25)) m undrawn")
    }

    /// Two roads 80 m apart, near the least the counter tells apart, stay two; a stray rung between them is allowed, a merge isn't.
    @Test(arguments: seeds) func roadsJustFarEnoughApartStayTwo(seed: UInt64) {
        let scene = Self.directions(80), drawn = Drawn(scene, seed: seed)
        #expect(drawn.junctions <= 2, "\(drawn.junctions) junctions")
        #expect(drawn.longestGap(scene, reach: 25) < 40, "\(drawn.longestGap(scene, reach: 25)) m undrawn")
        for north in stride(from: -500.0, through: 500, by: 100) { #expect(drawn.crossings(north: north).count >= 2, "one line at \(north)") }
    }

    /// A street driven only a few times between two busy roads is still a street, not stray readings.
    @Test(arguments: seeds) func aRareLinkIsKept(seed: UInt64) {
        let drawn = Drawn(Self.rareLink, seed: seed)
        #expect((1...2).contains(drawn.junctions) && drawn.looseEnds == 4, "\(drawn.junctions) junctions, \(drawn.looseEnds) loose ends")
        #expect(drawn.longestGap(Self.rareLink, reach: 25) < 60, "\(drawn.longestGap(Self.rareLink, reach: 25)) m undrawn")
    }

    /// Small downtown blocks stay a net of closed blocks; at the counter's limit their lines may wander, never break up.
    @Test(arguments: seeds) func smallBlocksStayClosed(seed: UInt64) {
        let drawn = Drawn(Self.smallBlocks, seed: seed)
        #expect(drawn.looseEnds <= 1 && drawn.junctions >= 11, "\(drawn.looseEnds) loose ends, \(drawn.junctions) junctions")
    }

    // MARK: Turns

    /// Two turns close together stay one unbroken line near both (a corner may be cut a little).
    @Test(arguments: seeds, [50.0, 100]) func backToBackTurnsStayWhole(seed: UInt64, apart: Double) {
        let scene = Self.turns(apart), drawn = Drawn(scene, seed: seed)
        #expect(drawn.junctions == 0 && drawn.looseEnds == 2, "\(drawn.junctions) junctions, \(drawn.looseEnds) loose ends")
        #expect(drawn.longestGap(scene, reach: 25) < 35, "\(drawn.longestGap(scene, reach: 25)) m undrawn")
    }

    // MARK: Your world

    /// Your world, which draws only long roads, draws the same closed loop.
    @Test func yourWorldClosesTheLoopToo() {
        let long = Scene(name: "Long loop", roads: [[(0, 0), (2_600, 0), (2_600, 2_300), (0, 2_300), (0, 0)]])
        let drawing = WornWaysBuilder.yourWorldRoads(Self.ways(long, seed: 7), today: WornPathsSmoothingTests.today, generation: 1)
        let drawn = Drawn(drawing.pieces.map { Array(zip($0.xs, $0.ys)).map { (x: $0.0, y: $0.1) } })
        #expect(drawing.roadCount == 1)
        #expect(drawn.looseEnds == 0 && drawn.junctions == 0, "\(drawn.looseEnds) loose ends, \(drawn.junctions) junctions")
    }

    // MARK: Renders

    /// One sheet of every case as Home draws it, the true roads in blue, about 600 m across each.
    @Test func rendersEveryCase() throws {
        let scenes: [(Scene, Spot)] = [(Self.block, (150, 100)), (Self.crossroads, (0, 0)), (Self.merge, (0, -100)), (Self.joining, (30, 250)),
                                       (Self.divided, (20, 0)), (Self.grid, (200, 200)), (Self.roundabout(15), (0, 0)), (Self.roundabout(35), (0, 0)),
                                       (Self.directions(25), (12, 0)), (Self.directions(100), (50, 0)), (Self.turns(50), (0, 25)), (Self.turns(100), (0, 50)),
                                       (Self.directions(80), (40, 0)), (Self.rareLink, (50, 0)), (Self.smallBlocks, (160, 160))]
        let side = 260.0, size = CGSize(width: side, height: side)
        let tiles = scenes.map { scene, middle in
            let drawing = WornWaysBuilder.make(index: WornFootpathIndex(), ways: Self.ways(scene, seed: 7), today: WornPathsSmoothingTests.today,
                                               trails: [], trailStamp: 0, generation: 1)
            let viewport = MapViewport.around(Self.origin.offset(east: middle.east, north: middle.north), heightMetres: 520, size: size)
            return (scene, drawing, viewport)
        }
        let sheet = Canvas { context, _ in
            for (index, (scene, drawing, viewport)) in tiles.enumerated() {
                var tile = context
                tile.translateBy(x: Double(index % 4) * (side + 8), y: Double(index / 4) * (side + 30) + 22)
                tile.draw(Text(scene.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.black), at: CGPoint(x: 2, y: -11), anchor: .leading)
                tile.clip(to: Path(CGRect(origin: .zero, size: size)))
                tile.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.87, green: 0.91, blue: 0.83)))
                WornWaysPainter.draw(drawing, in: &tile, size: size, viewport: viewport, dark: false, highContrast: false)
                for road in scene.roads {
                    var path = Path()
                    path.addLines(road.map { spot in
                        let unit = WebMercator.unit(Self.origin.offset(east: spot.east, north: spot.north))
                        return viewport.screenPoint(x: unit.x, y: unit.y, in: size)
                    })
                    tile.stroke(path, with: .color(.blue.opacity(0.7)), lineWidth: 0.7)
                }
            }
        }.frame(width: 4 * (side + 8), height: 4 * (side + 30)).background(.white)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let data = try #require(renderer.uiImage?.pngData())
        try FileManager.default.createDirectory(at: WornPathsSmoothingTests.outputFolder, withIntermediateDirectories: true)
        try data.write(to: WornPathsSmoothingTests.outputFolder.appendingPathComponent("junctions.png"))
    }
}
