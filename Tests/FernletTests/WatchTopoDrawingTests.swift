import FernletDomainModel
import FernletFoundation
import SwiftUI
import Testing
import WorldMapStore
@testable import Fernlet

/// Made-up ground for the drawing of the watch's topographic map (watch plan step 10c, build step 8): cells of 0.1 degree
/// side by side, whose heights follow a rule.
private nonisolated enum WatchTopoGroundFixture {
    /// The two sizes of screen the map is drawn for, in points.
    static let screens = [CGSize(width: 187, height: 223), CGSize(width: 208, height: 248)]
    static let metric = Locale(identifier: "en_US")

    /// Contents `across` cells wide and `grounds.count / across` high from 38 N 107.7 W, or from `south` and `west` in
    /// hundredths of a degree. `height` gives metres for a place counted in heights of 30 m east and south of the corner.
    static func contents(_ grounds: [WatchTopoPatch.Ground], across: Int, south: Int = 3_800, west: Int = -10_770,
                         ways: [WatchTopoWay] = [], lines: [WatchTopoLine] = [], areas: [WatchTopoArea] = [], peaks: [WatchTopoPeak] = [],
                         routes: [WatchTopoRoute] = [], height: (Int, Int) -> Int = { _, _ in 800 }) throws -> WatchTopoContents {
        let box = try #require(WatchTopoBox(south: south, west: west, rows: grounds.count / across * 10, columns: across * 10))
        let patches = try zip(box.cells, grounds).map { cell, ground in
            let frame = box.frame(ofCell: cell), size = WatchTopoPatch.size(of: ground, over: frame)
            let each = ground == .small ? 3 : 1, inset = ground == .small ? 1 : 0
            let left = frame.west / 1_000 * 36, top = (box.height - frame.north) / 1_000 * 36
            let metres = (0..<size.rows).flatMap { row in
                (0..<size.columns).map { Int16(height(left + $0 * each + inset, top + row * each + inset)) }
            }
            return try #require(WatchTopoPatch(ground: ground, frame: frame, metres: metres))
        }
        return WatchTopoContents(box: box, middle: WatchTopoPoint(east: box.width / 2, north: box.height / 2), reach: 7_000, omission: .nothing,
                                 sources: [.usgs3DEP], lacks: [], patches: patches, routes: routes, ways: ways, lines: lines, areas: areas, peaks: peaks)
    }

    /// The camera with the place `east`, `north` of the cut's corner, in steps, in the middle of the screen.
    static func camera(_ contents: WatchTopoContents, east: Int, north: Int, _ zoom: WatchMapZoom, _ screen: CGSize = screens[1]) -> WatchMapCamera {
        let longitude = Double(contents.box.west) / 100 + Double(east) / 100_000
        return WatchMapCamera(centre: GeoPoint(Double(contents.box.south) / 100 + Double(north) / 100_000, longitude >= 180 ? longitude - 360 : longitude),
                              zoom: zoom, width: screen.width, height: screen.height)
    }

    static func look(_ zoom: WatchMapZoom, imperial: Bool = false) -> WatchTopoScene.Look { .init(zoom: zoom, imperial: imperial, locale: metric) }

    static func room(_ screen: CGSize, left: Int = 2, right: Int = 2) -> WatchTopoRoom {
        WatchTopoRoom(width: screen.width, height: screen.height, top: 40, topPlate: 27, bottomPlate: 0, left: left, right: right)
    }

    static func points(_ places: [(Int, Int)]) -> [WatchTopoPoint] { places.map { WatchTopoPoint(east: $0.0, north: $0.1) } }

    /// Letters half as wide as they are high.
    static func measure(_ text: String, _ size: Double) -> Double { Double(text.count) * size / 2 }

    /// The names of `scene` placed on `screen` as `camera` shows it.
    static func placed(_ scene: WatchTopoScene, _ frame: WatchForestFrame, _ camera: WatchMapCamera, _ room: WatchTopoRoom,
                       grow: Double = 1) -> WatchTopoWordPlacer {
        let corner = frame.corner(on: camera)
        return WatchTopoWordPlacer(scene, room: room, corner: CGPoint(x: -corner.x, y: -corner.y), grow: grow, measure: measure)
    }

    /// The words in `placer` of `kind`.
    static func words(_ placer: WatchTopoWordPlacer, _ kind: WatchTopoWords.Kind) -> [String] {
        placer.placed.filter { $0.look == .name(kind) }.map { $0.lines.joined(separator: " ") }
    }
}

// MARK: - Places and heights

/// Where the ground falls on a picture, and its heights from patch to patch.
@MainActor
@Suite struct WatchTopoPlaneTests {
    private typealias F = WatchTopoGroundFixture

    /// A place of the cut falls where the camera has it, so the map lies under the person's line: near the equator, far
    /// north, far south and on both sides of 180 degrees.
    @Test(arguments: [(0, 0), (3_800, -10_770), (6_990, 1_800), (-5_500, -7_000), (-1_700, 17_990), (-1_700, -18_000)])
    func aPlaceIsWhereTheCameraHasIt(_ corner: (Int, Int)) throws {
        let contents = try F.contents([.small, .small], across: 2, south: corner.0, west: corner.1), cut = try #require(WatchTopoCut(contents))
        for screen in F.screens {
            for zoom in WatchMapZoom.allCases {
                for east in [9_500, 10_500] {
                    let camera = F.camera(contents, east: east, north: 5_000, zoom, screen), frame = WatchForestFrame(round: camera)
                    let plane = try #require(WatchTopoPlane(box: contents.box, frame: frame)), at = frame.corner(on: camera)
                    for (over, up) in [(0, 0), (90, 80), (-100, -90), (70, -60)] {
                        let place = WatchTopoPoint(east: east + over, north: 5_000 + up), spot = plane.spot(place)
                        let geo = cut.geo(place)
                        // On the side of 180 degrees the camera is on, the camera's own answer; across it, a world away.
                        let seen = camera.spot(of: geo), turn = ((seen.x - at.x - spot.x) / camera.perUnit).rounded() * camera.perUnit
                        #expect(abs(spot.x + at.x + turn - seen.x) < 0.1 && abs(spot.y + at.y - seen.y) < 0.1, "\(corner) \(zoom) \(place)")
                    }
                    #expect(plane.reach.touches([WatchTopoPoint(east: east, north: 5_000)]))
                }
            }
        }
    }

    /// Ground that rises evenly does so across the seam of a cell measured every 30 m and one measured every 90 m, both
    /// ways, and there is no height where there is no map.
    @Test func theGridRunsOnFromPatchToPatch() throws {
        let contents = try F.contents([.full, .small, .small, .noMap], across: 2) { east, south in 100 + 4 * east + 2 * south }
        let reach = WatchTopoFrame(west: 9_000, south: 9_000, east: 11_000, north: 11_000)
        let grid = try #require(WatchTopoGrid(contents, under: reach, scale: 1))
        var known = 0
        for row in 5..<(grid.rows - 5) {
            for column in 5..<(grid.columns - 5) {
                let east = grid.left + column, south = grid.top + row
                guard east <= 360 || south <= 360 else {
                    #expect(grid.height(row, column).isNaN)
                    continue
                }
                known += 1
                // Beside the ground without a map the last heights are carried on, which bends the slope a little.
                if east < 350 || south < 350 { #expect(abs(grid.height(row, column) - Float(100 + 4 * east + 2 * south)) < 0.1, "\(east) \(south)") }
            }
        }
        #expect(known > 1_000)
        let place = grid.place(row: 0, column: 0)
        #expect(abs(place.east - Double(grid.left) * 1_000 / 36) < 1e-6 && abs(place.north - (20_000 - Double(grid.top) * 1_000 / 36)) < 1e-6)
        #expect(WatchTopoGrid(contents, under: WatchTopoFrame(west: 30_000, south: 0, east: 31_000, north: 900), scale: 1) == nil, "past the cut")
    }

    /// A long line is thinned and cut at the picture; one past it leaves nothing.
    @Test func aLineIsCutAtThePicture() throws {
        let contents = try F.contents([.small], across: 1), camera = F.camera(contents, east: 5_000, north: 5_000, .near)
        let plane = try #require(WatchTopoPlane(box: contents.box, frame: WatchForestFrame(round: camera)))
        let dense = (0...10_000).map { WatchTopoPoint(east: $0, north: 5_000) }, runs = plane.runs(dense)
        #expect(runs.count == 1 && (runs.first?.count ?? .max) < 1_000)
        #expect(plane.runs(F.points([(0, 0), (10_000, 0)])).isEmpty && plane.runs([]).isEmpty)
        #expect(!plane.reach.touches(F.points([(0, 0), (10_000, 0)])) && plane.reach.touches(F.points([(0, 5_000), (10_000, 5_000)])))
        #expect(plane.ring(F.points([(5_000, 5_000), (5_000, 5_000), (5_000, 5_000)])) == nil, "no area")
    }
}

// MARK: - Contours

/// The contours: how far apart, whole from patch to patch, and never too many.
@MainActor
@Suite struct WatchTopoContourTests {
    private typealias F = WatchTopoGroundFixture

    private func contours(_ contents: WatchTopoContents, _ zoom: WatchMapZoom, east: Int, north: Int, imperial: Bool = false) throws
        -> (lines: [WatchTopoContour], plane: WatchTopoPlane) {
        let frame = WatchForestFrame(round: F.camera(contents, east: east, north: north, zoom))
        let plane = try #require(WatchTopoPlane(box: contents.box, frame: frame))
        let grid = try #require(WatchTopoGrid(contents, under: plane.reach, scale: WatchTopoInterval.perMetre(imperial: imperial)))
        return (WatchTopoContours.lines(of: grid, on: plane, every: WatchTopoInterval(zoom: zoom, imperial: imperial)), plane)
    }

    /// Picks 2 and 6: 20 m and 100, 50 and 250 zoomed out; 50 ft and 250, 200 and 1,000 zoomed out.
    @Test func howFarApartTheyAre() {
        let all = WatchMapZoom.allCases.flatMap { zoom in [false, true].map { WatchTopoInterval(zoom: zoom, imperial: $0) } }
        #expect(all.map(\.step) == [20, 50, 20, 50, 50, 200] && all.map(\.bold) == [100, 250, 100, 250, 250, 1_000])
        #expect(all.allSatisfy { $0.bold.isMultiple(of: $0.step) })
    }

    /// Over an even slope across four cells, two of each kind, every level is one unbroken line from top to bottom.
    @Test func aContourIsWholeAcrossCells() throws {
        let contents = try F.contents([.full, .small, .small, .full], across: 2) { east, _ in 103 + 2 * east }
        let (lines, plane) = try contours(contents, .middle, east: 10_000, north: 10_000)
        #expect(lines.count > 3 && Set(lines.map(\.level)).count == lines.count, "a level is broken in two")
        for line in lines {
            #expect(line.level.isMultiple(of: 20) && line.isBold == line.level.isMultiple(of: 100))
            let heights = line.points.map(\.y), across = line.points.map(\.x)
            #expect((heights.min() ?? 1) <= 0 && (heights.max() ?? 0) >= plane.height, "\(line.level) ends inside the picture")
            #expect((across.max() ?? 1) - (across.min() ?? 0) < 0.5, "\(line.level) bends")
        }
        #expect(lines.map(\.level) == lines.map(\.level).sorted())
    }

    /// Level ground on a level, such as a lake at 800 m, has no contour at all, and uneven smoothing makes none.
    @Test func levelGroundHasNone() throws {
        for (zoom, imperial) in [(WatchMapZoom.near, false), (.middle, false), (.far, false), (.middle, true)] {
            #expect(try contours(try F.contents([.full, .small], across: 2), zoom, east: 10_000, north: 5_000, imperial: imperial).lines.isEmpty)
        }
    }

    /// Round a hill a contour closes.
    @Test func aContourRoundAHillCloses() throws {
        let contents = try F.contents([.full], across: 1) { east, south in 1_000 - 2 * Int(hypot(Double(east - 180), Double(south - 180)).rounded()) }
        let lines = try contours(contents, .middle, east: 5_000, north: 5_000).lines, rings = lines.filter { $0.points.first == $0.points.last }
        #expect(rings.count >= 2 && rings.allSatisfy { $0.points.count > 8 })
    }

    /// They run up to the edge of the map, not to the last height before it, and never past it.
    @Test(arguments: [WatchTopoPatch.Ground.full, .small]) func theyReachTheEdgeOfTheMap(_ ground: WatchTopoPatch.Ground) throws {
        let contents = try F.contents([ground, .noMap], across: 2) { _, south in 100 + 3 * south }
        let (lines, plane) = try contours(contents, .near, east: 9_990, north: 5_000), edge = plane.spot(east: 10_000, north: 5_000).x
        #expect(!lines.isEmpty)
        for line in lines { #expect(abs((line.points.map(\.x).max() ?? 0) - edge) < 0.01) }
    }

    /// Ground no mountain has: the lines stop at a limit instead of filling the watch's memory.
    @Test func wildGroundIsBounded() throws {
        let wild = try F.contents([.full], across: 1) { east, south in (east / 5 + south / 5).isMultiple(of: 2) ? -1_000 : 9_000 }
        let lines = try contours(wild, .far, east: 5_000, north: 5_000, imperial: true).lines
        #expect(lines.reduce(0) { $0 + $1.points.count } <= 2 * WatchTopoContours.maxPieces)
        #expect(lines.allSatisfy { $0.isBold })
    }
}

// MARK: - What is shown

/// The choices of the approved drawings (step 6).
@MainActor
@Suite struct WatchTopoRulesTests {
    private typealias F = WatchTopoGroundFixture

    /// No cut, or no map here, is today's map. A few steps past the edge don't change it back and forth.
    @Test func whenTheMapShows() throws {
        let cut = try #require(WatchTopoCut(try F.contents([.small, .noMap], across: 2)))
        let at = { (east: Int) in cut.geo(WatchTopoPoint(east: east, north: 5_000)) }
        #expect(!WatchTopoRules.shows(nil, at: at(5_000), wasShown: true))
        #expect(WatchTopoRules.shows(cut, at: at(5_000), wasShown: false))
        #expect(!WatchTopoRules.shows(cut, at: at(10_020), wasShown: false) && WatchTopoRules.shows(cut, at: at(10_020), wasShown: true))
        #expect(!WatchTopoRules.shows(cut, at: at(10_200), wasShown: true))
        #expect(!WatchTopoRules.shows(cut, at: GeoPoint(10, 10), wasShown: true))
    }

    @Test func theCreditNamesTheHeights() {
        #expect(WatchTopoRules.credit(for: [.usgs3DEP]) == "© OpenStreetMap · USGS")
        #expect(WatchTopoRules.credit(for: [.copernicus30, .copernicus90]) == "© OpenStreetMap · Copernicus")
        #expect(WatchTopoRules.credit(for: []) == WatchMapRules.credit)
    }

    /// Pick 7: zoomed out, sidewalks and town streets go; a route along one stays.
    @Test func whatEachStepLeavesOut() {
        let shown = { (zoom: WatchMapZoom) in WatchTopoKind.allCases.filter { !WatchTopoRules.strokes(of: $0, isRoute: false, at: zoom).isEmpty } }
        #expect(shown(.near) == [.trail, .track, .footway, .mainRoad, .minorRoad, .townStreet] && shown(.middle) == shown(.near))
        #expect(shown(.far) == [.trail, .track, .mainRoad, .minorRoad])
        #expect(WatchTopoRules.strokes(of: .footway, isRoute: true, at: .far) == [.route])
        #expect(WatchTopoRules.strokes(of: .trail, isRoute: true, at: .near) == [.route, .routeDashes])
        #expect(WatchTopoRules.strokes(of: .mainRoad, isRoute: true, at: .near) == [.route, .mainRoad])
    }

    /// Every line has a pen at every step, and roads, routes and park edges lie in the order they were drawn.
    @Test func everyLineHasItsPen() throws {
        for zoom in WatchMapZoom.allCases {
            let layers = WatchTopoInk.layers(at: zoom), order = layers.map(\.stroke)
            #expect(Set(order) == Set(WatchTopoStroke.allCases) && layers.allSatisfy { $0.pen.width > 0 && $0.pen.dashes.allSatisfy { $0 > 0 } })
            let route = try #require(order.firstIndex(of: .route)), dashes = try #require(order.firstIndex(of: .routeDashes))
            #expect(route < dashes && order.lastIndex(of: .mainRoad) ?? .max < route && order.last == .parkEdge)
            #expect(layers.filter { $0.pen.colour == WatchTopoInk.route }.count == 1, "one plum line")
        }
    }

    /// Pick 6: the widest network, then a sign, then no stage of another, then the shortest name.
    @Test func whichRouteNamesATrail() {
        let routes = [WatchTopoRoute(name: "Long loop", sign: "", network: .local), WatchTopoRoute(name: "River walk", sign: "7", network: .local),
                      WatchTopoRoute(name: "Coast - stage 2", sign: "C", network: .national), WatchTopoRoute(name: "Coast path", sign: "C", network: .national),
                      WatchTopoRoute(name: "", sign: "", network: .international)]
        #expect(WatchTopoRules.first(of: [0, 1, 2, 3, 4], in: routes) == 3)
        #expect(WatchTopoRules.first(of: [0, 1], in: routes) == 1 && WatchTopoRules.first(of: [0], in: routes) == 0)
        #expect(WatchTopoRules.first(of: [4], in: routes) == nil && WatchTopoRules.first(of: [9], in: routes) == nil)
    }
}

/// One picture before it is drawn: what is near, within the limit, and named once.
@MainActor
@Suite struct WatchTopoSceneTests {
    private typealias F = WatchTopoGroundFixture

    private func scene(_ contents: WatchTopoContents, _ zoom: WatchMapZoom, _ screen: CGSize = F.screens[1], imperial: Bool = false) throws
        -> (scene: WatchTopoScene, frame: WatchForestFrame, camera: WatchMapCamera) {
        let camera = F.camera(contents, east: 5_000, north: 5_000, zoom, screen), frame = WatchForestFrame(round: camera)
        return (try #require(WatchTopoScene(contents, over: frame, look: F.look(zoom, imperial: imperial))), frame, camera)
    }

    /// Three records of one route on a trail in three pieces: one line a piece, and one label (pick 6). Where one route goes
    /// on alone it has its own.
    @Test func aRepeatedRouteIsOneLineAndOneLabel() throws {
        let adt = (0..<3).map { WatchTopoRoute(name: "American Discovery Trail \($0)", sign: "ADT", network: .national) }
        let routes = adt + [WatchTopoRoute(name: "Creek", sign: "12", network: .local)]
        let shared = [(4_000, 4_600), (4_600, 5_100), (5_100, 5_400)].map { west, east in
            WatchTopoWay(kind: .trail, name: "Old road", routes: [0, 1, 2, 3], points: F.points([(west, 5_040), (east, 5_040)]))
        }
        let alone = WatchTopoWay(kind: .trail, name: nil, routes: [3], points: F.points([(5_000, 5_040), (5_000, 4_300)]))
        let contents = try F.contents([.small], across: 1, ways: shared + [alone], routes: routes)
        for zoom in WatchMapZoom.allCases {
            let (scene, frame, camera) = try scene(contents, zoom), near = zoom == .near
            #expect(scene.lines[.route]?.count == scene.lines[.routeDashes]?.count && (near || scene.lines[.route]?.count == 4))
            let signs = F.words(F.placed(scene, frame, camera, F.room(F.screens[1])), .sign)
            #expect(signs.filter { $0 == "ADT" }.count == 1 && signs.filter { $0 == "12" }.count <= 1 && Set(signs).isSubset(of: ["ADT", "12"]), "\(zoom) \(signs)")
            #expect(scene.words.names.filter { $0.kind == .trail }.isEmpty, "the route names it")
        }
    }

    /// Route numbers at every step, trail names at the two closer ones, park names in capitals at the two wider ones, and
    /// heights on the bold lines but not zoomed out.
    @Test func whichWordsEachStepHas() throws {
        let trail = WatchTopoWay(kind: .trail, name: "Ridge", routes: [], points: F.points([(4_000, 5_050), (6_000, 5_050)]))
        let route = WatchTopoWay(kind: .trail, name: nil, routes: [0], points: F.points([(4_000, 4_950), (6_000, 4_950)]))
        let unsigned = WatchTopoWay(kind: .trail, name: nil, routes: [1], points: F.points([(4_000, 4_900), (6_000, 4_900)]))
        let park = WatchTopoLine(kind: .parkEdge, name: "Pine Park", points: F.points([(5_050, 0), (5_050, 10_000)]))
        let contents = try F.contents([.full], across: 1, ways: [trail, route, unsigned], lines: [park], routes: [
            WatchTopoRoute(name: "Numbered", sign: "9", network: .local), WatchTopoRoute(name: "Unnumbered", sign: "", network: .local),
        ]) { east, _ in 100 + 5 * east }
        let words = { (zoom: WatchMapZoom) in Set(try self.scene(contents, zoom).scene.words.names.map(\.kind)) }
        #expect(try words(.near) == [.sign, .route, .trail, .height])
        #expect(try words(.middle) == [.sign, .route, .trail, .park, .height])
        #expect(try words(.far) == [.sign, .park])
        #expect(try scene(contents, .far).scene.words.names.contains { $0.text == "PINE PARK" })
    }

    /// The densest town keeps within the limit, and its hiking routes are what stays.
    @Test func aDenseTownIsBounded() throws {
        let street = { (index: Int) in
            WatchTopoWay(kind: .townStreet, name: nil, routes: [], points: (0..<40).map { WatchTopoPoint(east: 4_700 + $0 * 15, north: 4_700 + (index * 7 + $0 % 2 * 9) % 600) })
        }
        let trail = WatchTopoWay(kind: .trail, name: nil, routes: [0], points: F.points([(4_000, 5_000), (6_000, 5_000)]))
        let contents = try F.contents([.small], across: 1, ways: (0..<4_000).map(street) + [trail], routes: [WatchTopoRoute(name: "", sign: "1", network: .local)])
        let town = try scene(contents, .middle).scene
        #expect(town.pointCount <= WatchTopoScene.maxPoints + 1_000 && town.pointCount > WatchTopoScene.maxPoints / 2)
        #expect(town.lines[.route]?.count == 1)
        #expect(try scene(contents, .far).scene.lines[.townStreet] == nil)
    }

    /// Woods and water keep their holes, and what is far away isn't in the picture.
    @Test func onlyWhatIsNearIsThere() throws {
        let square = { (at: Int, half: Int) in F.points([(at - half, at - half), (at + half, at - half), (at + half, at + half), (at - half, at + half)]) }
        let areas = [WatchTopoArea(kind: .woods, name: nil, rings: [square(5_000, 400), square(5_000, 100)]),
                     WatchTopoArea(kind: .water, name: nil, rings: [square(5_000, 90)]), WatchTopoArea(kind: .water, name: nil, rings: [square(500, 90)])]
        let far = WatchTopoLine(kind: .stream, name: nil, points: F.points([(100, 100), (900, 900)]))
        let scene = try scene(try F.contents([.small], across: 1, lines: [far], areas: areas), .near).scene
        #expect(scene.woods.map(\.count) == [2] && scene.water.count == 1 && scene.lines[.stream] == nil)
        let bare = scene.withoutLines
        #expect(bare.woods.isEmpty && bare.water.isEmpty && bare.lines.isEmpty && bare.paper == scene.paper)
    }

    /// Where the cut has no map there is nothing but the edge's lines.
    @Test func withoutAMapNothingIsThere() throws {
        let trail = WatchTopoWay(kind: .trail, name: "Ridge", routes: [], points: F.points([(4_000, 5_000), (6_000, 5_000)]))
        let scene = try scene(try F.contents([.notHere], across: 1, ways: [trail]), .middle).scene
        #expect(scene.paper.isEmpty && scene.lines.isEmpty && scene.words.names.isEmpty)
    }

    /// Peaks say their height in the person's unit, and none where OpenStreetMap has none.
    @Test func peaksSayTheirHeight() throws {
        let peaks = [WatchTopoPeak(name: "Low", metres: nil, place: WatchTopoPoint(east: 5_020, north: 5_020)),
                     WatchTopoPeak(name: "Mount Daniel", metres: 2_427, place: WatchTopoPoint(east: 5_000, north: 5_060)),
                     WatchTopoPeak(name: "Away", metres: 9_000, place: WatchTopoPoint(east: 100, north: 100))]
        let contents = try F.contents([.small], across: 1, peaks: peaks)
        let said = { (imperial: Bool) in
            try self.scene(contents, .near, imperial: imperial).scene.words.peaks.map { $0.text?.replacingOccurrences(of: "\u{a0}", with: " ") }
        }
        #expect(try said(false) == ["Mount Daniel 2,427 m", "Low"] && said(true) == ["Mount Daniel 7,963 ft", "Low"])
    }
}

// MARK: - Names

/// Where names go: clear of everything, on ground with a map, on both screens and at every text size.
@MainActor
@Suite struct WatchTopoWordsTests {
    private typealias F = WatchTopoGroundFixture

    /// A busy place: many trails and parks, peaks and steep ground, with the edge of the map through it.
    private func busy() throws -> WatchTopoContents {
        let trails = (0..<12).map { index in
            WatchTopoWay(kind: .trail, name: "Trail number \(index)", routes: index.isMultiple(of: 3) ? [index / 3] : [],
                         points: F.points([(8_800, 4_600 + index * 70), (10_000, 4_500 + index * 90)]))
        }
        let parks = (0..<3).map { WatchTopoLine(kind: .parkEdge, name: "Park \($0)", points: F.points([(9_000 + $0 * 300, 0), (9_100 + $0 * 300, 10_000)])) }
        let peaks = (0..<6).map { WatchTopoPeak(name: "Peak \($0)", metres: 1_000 + $0, place: WatchTopoPoint(east: 9_300 + $0 * 110, north: 4_700 + $0 * 120)) }
        let routes = (0..<4).map { WatchTopoRoute(name: "", sign: "GR \($0)", network: .regional) }
        return try F.contents([.full, .noMap], across: 2, ways: trails, lines: parks, peaks: peaks, routes: routes) { east, south in 100 + 3 * east + south }
    }

    @Test(arguments: WatchMapZoom.allCases) func nothingLiesOnAnything(_ zoom: WatchMapZoom) throws {
        let contents = try busy()
        for screen in F.screens {
            for grow in [1.0, 1.3, 3] {
                let camera = F.camera(contents, east: 9_700, north: 5_000, zoom, screen), frame = WatchForestFrame(round: camera), room = F.room(screen)
                let scene = try #require(WatchTopoScene(contents, over: frame, look: F.look(zoom))), placer = F.placed(scene, frame, camera, room, grow: grow)
                let corner = frame.corner(on: camera), boxes = placer.placed.map { $0.box.offsetBy(dx: corner.x, dy: corner.y) }
                #expect(!boxes.isEmpty, "\(zoom) \(screen) \(grow)")
                for (index, box) in boxes.enumerated() {
                    #expect(!room.taken.contains { $0.intersects(box) } && !boxes[..<index].contains { $0.intersects(box) })
                    #expect(box.minX >= 4 && box.maxX <= screen.width - 4 && box.minY >= room.top && box.maxY <= screen.height)
                    #expect(box.maxX <= F.edge(contents, frame, at: 10_000) + corner.x + 0.01, "a name past the edge of the map")
                }
                for kind in WatchTopoWords.Kind.allCases {
                    let words = F.words(placer, kind)
                    #expect(words.count <= kind.most && Set(words).count == words.count, "\(words)")
                }
            }
        }
    }

    /// Pick 12: up to 13 points from 10, never smaller than drawn.
    @Test func howMuchNamesGrow() {
        #expect([0.8, 1, 1.2, 1.3, 3, .nan].map(WatchTopoWordPlacer.growth) == [1, 1, 1.2, 1.3, 1.3, 1])
        #expect(WatchTopoWordPlacer.peakSize * 1.3 == 13)
    }

    /// A long name takes two lines, and one too long for two is left out, not cut short.
    @Test func longNames() throws {
        let names = ["Horsethief Canyon Trails", String(repeating: "Endless", count: 6)]
        for (index, name) in names.enumerated() {
            let trail = WatchTopoWay(kind: .trail, name: name, routes: [], points: F.points([(4_000, 4_800), (6_000, 4_800)]))
            let contents = try F.contents([.small], across: 1, ways: [trail]), camera = F.camera(contents, east: 5_000, north: 5_000, .middle)
            let frame = WatchForestFrame(round: camera), scene = try #require(WatchTopoScene(contents, over: frame, look: F.look(.middle)))
            #expect(F.placed(scene, frame, camera, F.room(F.screens[1])).placed.map(\.lines) == (index == 0 ? [["Horsethief", "Canyon Trails"]] : []))
        }
    }

    /// The marks along a line lie evenly, over its corners too.
    @Test func marksAreEven() {
        let marks = WatchTopoWordPlacer.marks(along: [CGPoint(x: 0, y: 0), CGPoint(x: 4, y: 0), CGPoint(x: 25, y: 0), CGPoint(x: 25, y: 17)])
        #expect(marks == [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 20, y: 0), CGPoint(x: 25, y: 5), CGPoint(x: 25, y: 15)])
        #expect(WatchTopoWordPlacer.marks(along: []).isEmpty)
    }

    /// The names keep clear of what the page puts on the map: two buttons a side in a workout, a plate on the first screen.
    @Test func theRoomIsThePages() {
        for screen in F.screens {
            let run = F.room(screen), home = WatchTopoRoom(width: screen.width, height: screen.height, top: 40, topPlate: 0, bottomPlate: 41, left: 2, right: 0)
            #expect(run.taken.count == 7 && home.taken.count == 5)
            #expect(run.taken.contains { $0.contains(CGPoint(x: 23, y: screen.height / 2 - 20)) && !$0.contains(CGPoint(x: 23, y: screen.height / 2 + 20)) })
            #expect(home.taken.contains { $0.contains(CGPoint(x: 10, y: screen.height - 30)) })
            #expect(!home.taken.contains { $0.contains(CGPoint(x: screen.width - 23, y: screen.height / 2 - 20)) })
        }
    }
}

private nonisolated extension WatchTopoGroundFixture {
    /// Where a place `east` of the cut's corner lies across a picture.
    static func edge(_ contents: WatchTopoContents, _ frame: WatchForestFrame, at east: Double) -> CGFloat {
        WatchTopoPlane(box: contents.box, frame: frame)?.spot(east: east, north: 5_000).x ?? 0
    }
}

// MARK: - The picture

/// The pictures themselves: right side up, in the map's colours, and no larger than they are shown.
@MainActor
@Suite struct WatchTopoPainterTests {
    private typealias F = WatchTopoGroundFixture

    /// The colour of `image` at a point of the picture, as 0xRRGGBB and how opaque it is.
    private func colour(_ image: CGImage, _ spot: CGPoint, scale: Double) throws -> (rgb: UInt32, alpha: UInt8) {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let pixel = try #require(image.cropping(to: CGRect(x: (spot.x * scale).rounded(.down), y: (spot.y * scale).rounded(.down), width: 1, height: 1)))
        let context = try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return (UInt32(bytes[0]) << 16 | UInt32(bytes[1]) << 8 | UInt32(bytes[2]), bytes[3])
    }

    private func isNear(_ one: UInt32, _ other: UInt32) -> Bool {
        [16, 8, 0].allSatisfy { abs(Int(one >> $0 & 0xFF) - Int(other >> $0 & 0xFF)) <= 3 }
    }

    @Test func theGroundIsWhereItBelongs() throws {
        let lake = WatchTopoArea(kind: .water, name: nil, rings: [F.points([(9_800, 5_050), (9_950, 5_050), (9_950, 5_150), (9_800, 5_150)])])
        let contents = try F.contents([.small, .noMap], across: 2, areas: [lake]), cut = try #require(WatchTopoCut(contents))
        for screen in F.screens {
            let camera = F.camera(contents, east: 9_900, north: 5_000, .middle, screen), frame = WatchForestFrame(round: camera)
            let subject = WatchTopoPicture.Subject(cut: cut.mark, look: F.look(.middle), scale: 2)
            let picture = try #require(WatchTopoPainter.picture(of: cut, subject, over: frame)), plane = try #require(WatchTopoPlane(box: contents.box, frame: frame))
            #expect(picture.image.width == Int(frame.width * 2) && picture.image.height == Int(frame.height * 2) && picture.fits(subject, camera))
            let at = { (east: Double, north: Double) in try self.colour(picture.image, plane.spot(east: east, north: north), scale: 2) }
            #expect(isNear(try at(9_875, 5_100).rgb, WatchTopoInk.water), "the lake is north of the person")
            #expect(isNear(try at(9_875, 4_900).rgb, WatchTopoInk.ground) && picture.scene.lines.isEmpty && picture.sources == [.usgs3DEP])
            // Past the edge: the plain ground, or one of its slanted lines.
            let past = try (0..<12).map { try at(10_100 + Double($0) * 3, 5_000).rgb }
            #expect(past.contains { isNear($0, WatchTopoInk.plain) } && !past.contains { isNear($0, WatchTopoInk.ground) })
        }
    }

    @Test func theNamesAreOverClearGround() throws {
        let trail = WatchTopoWay(kind: .trail, name: nil, routes: [0], points: F.points([(4_000, 4_800), (6_000, 4_800)]))
        let contents = try F.contents([.small], across: 1, ways: [trail], routes: [WatchTopoRoute(name: "", sign: "1068", network: .local)])
        let cut = try #require(WatchTopoCut(contents)), camera = F.camera(contents, east: 5_000, north: 5_000, .middle), frame = WatchForestFrame(round: camera)
        let subject = WatchTopoPicture.Subject(cut: cut.mark, look: F.look(.middle), scale: 2)
        let picture = try #require(WatchTopoPainter.picture(of: cut, subject, over: frame)), room = F.room(F.screens[1])
        let corner = CGPoint(x: -frame.corner(on: camera).x, y: -frame.corner(on: camera).y)
        let names = WatchTopoLettering.Subject(picture: subject, frame: frame, room: room, grow: 1)
        let lettering = try #require(WatchTopoPainter.lettering(on: picture, names, corner: corner))
        #expect(lettering.fits(names, corner) && !lettering.fits(names, CGPoint(x: corner.x + WatchTopoLettering.farthest, y: corner.y)))
        #expect(try colour(lettering.image, CGPoint(x: 2, y: 2), scale: 2).alpha == 0)
        let sign = try #require(WatchTopoWordPlacer(picture.scene, room: room, corner: corner, grow: 1, measure: WatchTopoPainter.width).placed.first)
        #expect(sign.lines == ["1068"])
        #expect(isNear(try colour(lettering.image, CGPoint(x: sign.box.minX + 2, y: sign.box.midY), scale: 2).rgb, WatchTopoInk.route))
        #expect(WatchTopoPainter.width(of: "1068", size: 20) > WatchTopoPainter.width(of: "1068", size: 10))
    }

    /// Without a cut the page is the one it was, the pictures are drawn off the main actor, and the map takes no scrolling.
    @Test func thePageIsTodaysWithoutACut() throws {
        let ground = try RepoRoot.source("App/FernletWatch/WatchMapGround.swift"), view = try RepoRoot.source("App/FernletWatch/WatchTopoView.swift")
        #expect(ground.contains("if hasTopo {\n                        WatchTopoGroundView("))
        #expect(ground.contains("if isUnder {\n                        if isConnected { WatchStreetsView("))
        #expect(ground.contains("hasTopo = (showsTopo || change != nil) && topo.hasPictures, isUnder = !showsTopo || change != nil"))
        #expect(!ground.contains(".animation(") && !ground.contains(".transition("), "the clock draws a change, not the system")
        #expect(!WatchTopoRules.stands(isReady: false, isWorkout: true, WatchTopoChoice()))
        #expect(view.contains("@concurrent private nonisolated static func draw(") && !view.contains("Gesture"))
        #expect(WatchTopoFeature.isOnInShippingBuilds, "on since 2027-01-01")
    }
}

/// Build step 9: the reveal (pick O) and the mountain button's switch (pick Q).
@Suite struct WatchTopoRevealTests {
    private typealias F = WatchTopoGroundFixture

    /// The first time in a workout the map reveals itself, once somebody can see it. Then it stands until the workout ends.
    @Test func itRevealsItselfOnceInAWorkout() {
        var choice = WatchTopoChoice()
        #expect(!WatchTopoRules.stands(isReady: true, isWorkout: true, choice), "the forest, until the ripple begins")
        #expect(!WatchTopoRules.reveals(isReady: false, isWorkout: true, isInSight: true, choice), "no picture yet")
        #expect(!WatchTopoRules.reveals(isReady: true, isWorkout: true, isInSight: false, choice), "the wrist is down: it waits")
        #expect(WatchTopoRules.reveals(isReady: true, isWorkout: true, isInSight: true, choice))
        choice.reveal()
        #expect(WatchTopoRules.stands(isReady: true, isWorkout: true, choice))
        #expect(!WatchTopoRules.reveals(isReady: true, isWorkout: true, isInSight: true, choice), "the ripple plays once")
        #expect(!WatchTopoRules.stands(isReady: false, isWorkout: true, choice), "off the map's edge the forest is back")
    }

    /// Outside a workout there is no ripple and no switch: the map stands as soon as there is a picture.
    @Test func theFirstScreenOnlyShowsIt() {
        var off = WatchTopoChoice()
        off.flip()
        for choice in [WatchTopoChoice(), off] {
            #expect(WatchTopoRules.stands(isReady: true, isWorkout: false, choice))
            #expect(!WatchTopoRules.reveals(isReady: true, isWorkout: false, isInSight: true, choice))
        }
        #expect(!WatchTopoRules.hasButton(isHere: true, isWorkout: false))
        #expect(WatchTopoRules.hasButton(isHere: true, isWorkout: true))
        #expect(!WatchTopoRules.hasButton(isHere: false, isWorkout: true), "no map for this place: no button")
    }

    /// Pick Q: off stays off until the next tap, and after a tap the map comes with a fade, never the ripple.
    @Test func theMountainButtonSwitchesIt() {
        var choice = WatchTopoChoice()
        choice.reveal()
        choice.flip()
        #expect(choice.isOff && !WatchTopoRules.stands(isReady: true, isWorkout: true, choice))
        #expect(!WatchTopoRules.reveals(isReady: true, isWorkout: true, isInSight: true, choice))
        choice.flip()
        #expect(!choice.isOff && WatchTopoRules.stands(isReady: true, isWorkout: true, choice))
        var early = WatchTopoChoice()
        early.flip()
        early.flip()
        #expect(early.isRevealed && WatchTopoRules.stands(isReady: true, isWorkout: true, early), "switched before the reveal: no ripple later")
    }

    /// A change is drawn by the clock: the ripple takes two seconds and brings the names at its end; a fade is quick, slow
    /// at both ends, and runs either way; with Reduce Motion the reveal is a longer fade.
    @Test func aChangeIsDrawnByTheClock() {
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        let ripple = WatchTopoChange(kind: .ripple, isComing: true, start: start)
        #expect(ripple.seconds == 2 && ripple.isRipple)
        #expect(ripple.progress(at: start) == 0 && ripple.progress(at: start + 1) == 0.5 && ripple.progress(at: start + 9) == 1)
        #expect(ripple.progress(at: start - 1) == 0)
        #expect(ripple.names(at: start + 1.6) == 0 && ripple.names(at: start + 1.9) > 0 && ripple.names(at: start + 2) == 1)
        let coming = WatchTopoChange(kind: .fade, isComing: true, start: start), going = WatchTopoChange(kind: .fade, isComing: false, start: start)
        #expect(coming.seconds == WatchTopoRules.fadeSeconds && coming.seconds <= 0.3 && !coming.isRipple && !going.isRipple)
        #expect(coming.amount(at: start) == 0 && coming.amount(at: start + 1) == 1 && going.amount(at: start) == 1 && going.amount(at: start + 1) == 0)
        let half = start + WatchTopoRules.fadeSeconds / 2, early = start + WatchTopoRules.fadeSeconds / 10
        #expect(abs(coming.amount(at: half) - 0.5) < 1e-9 && abs(coming.amount(at: half) + going.amount(at: half) - 1) < 1e-9)
        #expect(coming.amount(at: early) < 0.1 && coming.names(at: half) == coming.amount(at: half))
        let calm = WatchTopoChange(kind: .calm, isComing: true, start: start)
        #expect(calm.seconds == WatchTopoRules.calmSeconds && !calm.isRipple && calm.seconds > coming.seconds)
    }

    /// The choice lasts for one workout, and the next reveals the map again.
    @Test @MainActor func theChoiceEndsWithTheWorkout() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("watch-topo-\(UUID().uuidString)", isDirectory: true)
        let keeper = WatchTopoKeeper(directory: folder), first = UUID()
        keeper.follow(first, staysOpen: true)
        keeper.reveal()
        keeper.flip()
        keeper.follow(first, staysOpen: true)
        #expect(keeper.choice.isOff && keeper.choice.isRevealed, "the same workout keeps it")
        keeper.follow(nil, staysOpen: true)
        #expect(keeper.choice == WatchTopoChoice())
        keeper.flip()
        keeper.follow(UUID(), staysOpen: true)
        #expect(keeper.choice == WatchTopoChoice(), "a new workout starts switched on, not yet revealed")
    }

    /// The ripple runs from Sprout to the farthest corner in two seconds, the nearest hex first.
    @Test func theRippleRunsOutwardFromSprout() {
        for screen in F.screens {
            let camera = WatchMapCamera(centre: GeoPoint(38.02, -107.67), zoom: .near, width: screen.width, height: screen.height)
            let begin = WatchTopoRipple(progress: 0, on: camera), half = WatchTopoRipple(progress: 0.5, on: camera), end = WatchTopoRipple(progress: 1, on: camera)
            let corner = hypot(screen.width, screen.height) / 2
            #expect(begin.gone(at: 0) == 0 && begin.gone(at: corner) == 0, "the forest is whole")
            #expect(end.gone(at: 0) == 1 && end.gone(at: corner + WatchTopoRipple.hex(on: camera)) == 1, "the forest is gone, past the corners")
            #expect(half.gone(at: 0) == 1 && half.gone(at: corner) == 0 && half.reach > corner)
            let near = half.gone(at: half.front - half.width * 0.75), far = half.gone(at: half.front - half.width * 0.25)
            #expect(near > far && far > 0 && near < 1, "nearest first")
            #expect(half.ground.whole < half.ground.none && half.ground.none <= half.front + 1)
            #expect(half.gone(at: half.ground.whole) >= 0.5 - 1e-9, "the contours are there behind a hex half gone")
            #expect(WatchTopoRipple(progress: .nan, on: camera).progress == 1 && WatchTopoRipple(progress: -3, on: camera).progress == 0)
        }
    }

    /// The forest's mask: the whole screen at the start, nothing at the end, and in between whole hexes ahead of the front
    /// and smaller, fainter ones behind it. Hexes too small to tell apart fade as a ring.
    @Test func theForestOpensHexByHex() throws {
        let screen = F.screens[1], middle = CGPoint(x: screen.width / 2, y: screen.height / 2)
        for zoom in [WatchMapZoom.near, .middle] {
            let camera = WatchMapCamera(centre: GeoPoint(38.02, -107.67), zoom: zoom, width: screen.width, height: screen.height)
            let begin = try #require(WatchTopoRipple(progress: 0, on: camera).forest(on: camera))
            #expect(begin.contains { $0.hasHole && $0.opacity == 1 && $0.path.contains(CGPoint(x: 3, y: 3), using: .evenOdd) })
            #expect(begin.contains { !$0.hasHole && $0.opacity == 1 && $0.path.contains(middle) }, "Sprout's own hex is still whole")
            let end = try #require(WatchTopoRipple(progress: 1, on: camera).forest(on: camera))
            #expect(end.isEmpty)
            let half = WatchTopoRipple(progress: 0.5, on: camera), parts = try #require(half.forest(on: camera))
            #expect(parts.count > 3 && parts.count <= WatchTopoRipple.steps + 2)
            #expect(parts.allSatisfy { $0.opacity > 0 && $0.opacity <= 1 })
            #expect(!parts.contains { $0.path.contains(middle, using: $0.hasHole ? .evenOdd : .winding) }, "gone round Sprout")
            let corner = CGPoint(x: 1, y: 1)
            #expect(parts.contains { $0.opacity == 1 && $0.path.contains(corner, using: $0.hasHole ? .evenOdd : .winding) }, "whole at the corner")
        }
        let wide = WatchMapCamera(centre: GeoPoint(38.02, -107.67), zoom: .far, width: screen.width, height: screen.height)
        let ripple = WatchTopoRipple(progress: 0.5, on: wide)
        #expect(WatchTopoRipple.hex(on: wide) < WatchTopoRipple.smallest, "hexes of two points")
        #expect(ripple.forest(on: wide) == nil && ripple.ring.none < ripple.ring.whole)
        #expect((1...WatchTopoRipple.steps).allSatisfy { WatchTopoRipple.size(at: $0) < WatchTopoRipple.size(at: $0 - 1) })
        #expect((1...WatchTopoRipple.steps).allSatisfy { WatchTopoRipple.opacity(at: $0) < WatchTopoRipple.opacity(at: $0 - 1) })
        #expect(WatchTopoRipple.size(at: WatchTopoRipple.steps) > 0.5, "a hex shrinks a little, not to nothing")
    }

    /// The mountain button is a third one on the left, names keep clear of it, VoiceOver reads a switch, and a switched-off
    /// map draws nothing new.
    @Test func theButtonIsOnThePage() throws {
        let page = try RepoRoot.source("App/FernletWatch/WatchMapPage.swift"), view = try RepoRoot.source("App/FernletWatch/WatchTopoView.swift")
        #expect(page.contains("left: hasMountain ? 3 : 2"))
        #expect(page.contains("WatchMapButton(symbol: \"mountain.2.fill\", name: WatchWords.topoMap, isLit: mountain.isOn"))
        #expect(page.contains(".accessibilityRepresentation {\n                Toggle(isOn:"))
        #expect(page.contains("change = WatchTopoChange(kind: reduceMotion ? .calm : .ripple, isComing: true, start: .now)"))
        #expect(view.contains("guard let need, let cut, isHere, !need.isOff else { return nil }"))
        let two = F.room(F.screens[0], left: 2), three = F.room(F.screens[0], left: 3)
        #expect(three.taken.count == two.taken.count + 1)
        #expect(three.taken.contains { $0.minX == 0 && $0.maxY > F.screens[0].height / 2 + 40 }, "the third button is under + and −")
    }
}
