import CoreLocation
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// Values the map's tests share (watch plan step 10b).
@MainActor
private enum WatchMapFixture {
    /// A park in Portland, on land.
    nonisolated static let park = GeoPoint(45.5118, -122.6260)
    nonisolated static let start = Date(timeIntervalSince1970: 1_800_000_000)

    static func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    static func reading(_ point: GeoPoint, accuracy: Double = 8, isPrecise: Bool = true, at date: Date = start) -> RouteReading {
        RouteReading(point: point, accuracy: accuracy, at: date, isPrecise: isPrecise, speed: nil, altitude: nil, verticalAccuracy: nil)
    }

    /// A piece round `point` with nothing in it but the forest.
    static func piece(around point: GeoPoint = park) throws -> WatchMapPiece {
        let disc = try #require(WatchHexDisc(around: point, metres: WatchMapPiece.metres))
        return WatchMapPiece(disc: disc, worn: [], look: nil) { _ in (.wild, false) }
    }

    static let look = WatchSproutLook(bodyStyleRaw: "classic", bodyColorHex: "88AA66", accessoryRaw: "none")

    static func outdoorRun() -> GuidedWorkoutRunState {
        var run = WatchLinkFixture.plan()
        run.authority = .init(carrierRaw: GuidedWorkoutRunState.CarrierToken.watch, epoch: 1, planRevision: 1)
        run.begin(now: start)
        run.outdoorRaw = GuidedOutdoorActivity.run.rawValue
        return run
    }
}

// MARK: - The piece

/// The piece of the map on its way to the watch: its hexes, its paths, and what a piece that makes no sense comes to.
@MainActor
@Suite struct WatchMapPieceTests {
    private typealias F = WatchMapFixture

    /// The disc's own list is every hex of the round, once, in an order ``WatchHexDisc/place(of:)`` reads back.
    @Test(arguments: [1, 2, 3, 7, 12, 100, 361]) func theDiscHoldsEveryHexOfTheRound(_ reach: Int) throws {
        let middle = MercatorHexGrid.cell(containing: F.park)
        let disc = try #require(WatchHexDisc(middle: middle, reach: reach))
        let far = 2 * Int(Double(reach).squareRoot()) + 2
        var expected: Set<HexCell> = []
        for q in -far...far {
            for r in -far...far where q * q + q * r + r * r <= reach { expected.insert(HexCell(q: middle.q + q, r: middle.r + r)) }
        }
        let cells = disc.cells
        #expect(cells.count == disc.count && Set(cells) == expected)
        #expect(cells.enumerated().allSatisfy { disc.place(of: $0.element) == $0.offset })
        #expect(disc.place(of: HexCell(q: middle.q + far, r: middle.r)) == nil)
    }

    /// 2 km is all there, past the grid's own silent cap.
    @Test func twoKilometresAreAllThere() throws {
        let disc = try #require(WatchHexDisc(around: F.park, metres: WatchMapPiece.metres))
        #expect(disc.count > MercatorHexGrid.maxCellsPerQuery, "\(disc.count)")
        for bearing in stride(from: 0.0, to: 360, by: 15) {
            let east = sin(bearing * .pi / 180), north = cos(bearing * .pi / 180)
            #expect(disc.place(of: MercatorHexGrid.cell(containing: F.park.offset(east: 1_950 * east, north: 1_950 * north))) != nil)
            #expect(disc.place(of: MercatorHexGrid.cell(containing: F.park.offset(east: 2_080 * east, north: 2_080 * north))) == nil)
        }
        let north = try #require(WatchHexDisc(around: GeoPoint(84, 20), metres: WatchMapPiece.metres))
        #expect(north.reach == WatchHexDisc.maxReach, "bounded near the pole")
    }

    /// Every hex comes back as it was, through the link's own bytes.
    @Test func everyHexComesBackAsItWas() throws {
        let disc = try #require(WatchHexDisc(around: F.park, metres: WatchMapPiece.metres))
        func ground(_ cell: HexCell) -> (forest: WatchForest, isWater: Bool) {
            let mixed = abs(cell.q &* 31 &+ cell.r &* 17)
            return (WatchForest(rawValue: UInt8(mixed % 4)) ?? .wild, mixed % 7 == 0)
        }
        let sent = WatchMapPiece(disc: disc, worn: [], look: F.look, ground: ground)
        let data = try WatchLinkFixture.message(WatchLink.Kind.map, sent, link: UUID())
        guard case .message(let head, let opened) = WatchLink.read(data) else {
            Issue.record("the piece did not open")
            return
        }
        #expect(head.kind == "map" && head.sessionID == nil)
        let read = try #require(WatchLink.body(WatchMapPiece.self, of: opened))
        #expect(read == sent)
        let area = try #require(WatchMapArea(read))
        #expect(area.look == F.look && area.wornPaths.isEmpty)
        for cell in disc.cells {
            let there = try #require(area.ground(at: cell)), was = ground(cell)
            guard there == was else {
                Issue.record("\(cell) came back as \(there), not \(was)")
                return
            }
        }
        #expect(area.ground(at: HexCell(q: disc.middle.q + 1_000, r: disc.middle.r)) == nil)
    }

    /// A path comes back within a step (about a metre) of where it was.
    @Test func aPathComesBackWithinAStep() throws {
        let middle = MercatorHexGrid.cell(containing: F.park)
        let points = (0...20).map { WebMercator.unit(F.park.offset(east: Double($0) * 90 - 900, north: Double($0) * 13)) }
        let path = try #require(WatchWornPath(level: 2, points: points, from: middle))
        #expect(path.isSound && path.count == 21)
        let back = path.points(from: middle), step = MercatorHexGrid.radius / WatchWornPath.stepsPerRadius
        #expect(zip(points, back).allSatisfy { abs($0.x - $1.x) <= step && abs($0.y - $1.y) <= step })
        #expect(WatchWornPath(level: 2, points: Array(points.prefix(1)), from: middle) == nil)
        #expect(WatchWornPath(level: 4, points: points, from: middle) == nil)
        #expect(WatchWornPath(level: 1, points: points, from: HexCell(q: 0, r: 0)) == nil, "too far away to say")
    }

    /// The watch opens nothing that makes no sense: a wrong length, a wrong reach, a broken path.
    @Test func aPieceThatMakesNoSenseIsNotOpened() throws {
        let good = try F.piece()
        #expect(WatchMapArea(good) != nil)
        func changed(_ change: (inout [String: Any]) -> Void) throws -> WatchMapArea? {
            var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(good)) as? [String: Any])
            change(&object)
            let piece = try JSONDecoder().decode(WatchMapPiece.self, from: JSONSerialization.data(withJSONObject: object))
            return WatchMapArea(piece)
        }
        #expect(try changed { $0["reach"] = 12 } == nil)
        #expect(try changed { $0["reach"] = -1 } == nil)
        #expect(try changed { $0["reach"] = Int.max } == nil)
        #expect(try changed { $0["q"] = Int.max } == nil)
        #expect(try changed { $0["r"] = Int.min + 1 } == nil)
        #expect(try changed { $0["forest"] = Data([1, 2, 3]).base64EncodedString() } == nil)
        #expect(try changed { $0["worn"] = [["level": 1, "steps": Data([1, 2, 3]).base64EncodedString()]] } == nil)
        #expect(try changed { $0["worn"] = [["level": 9, "steps": Data(count: 8).base64EncodedString()]] } == nil)
    }

    /// The watch names a place rounded to a thousandth of a degree.
    @Test func theAskIsRounded() throws {
        let ask = WatchMapAsk(near: GeoPoint(45.511849, -122.626049))
        #expect(ask.latitude == 45.512 && ask.longitude == -122.626)
        #expect(try #require(ask.point).distance(to: F.park) < 100)
        #expect(WatchMapAsk(near: GeoPoint(89, 0)).point == nil)
    }

    /// The look says what the widget's look says, under the same keys, but for the background, which the map is.
    @Test func theLookIsTheWidgetsWithoutItsBackground() throws {
        let item = WidgetSnapshot.CompanionLook.ItemArt(x: 1, y: 2, width: 3, height: 4, palette: ["FFFFFF"], pixels: [0, 1], coversHead: true)
        var look = makeTestStore().widgetCompanionLook
        look.items = [item]
        look.hairRaw = "bob"
        look.backgroundRaw = "meadow"
        func object(_ value: some Encodable) throws -> NSDictionary {
            try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? NSDictionary)
        }
        let widget = try #require(try object(look).mutableCopy() as? NSMutableDictionary)
        #expect(widget["backgroundRaw"] != nil)
        widget.removeObject(forKey: "backgroundRaw")
        #expect(try object(WatchSproutLook(look)) == widget)
    }
}

// MARK: - Cutting it

/// What the iPhone cuts, from the map's own clearing: what each hex says, which stretches of path go, and how large the
/// message is.
@MainActor
@Suite struct WatchMapCutterTests {
    private typealias F = WatchMapFixture

    private static let head = WatchMessageHead(kind: WatchLink.Kind.map, sender: GuidedWorkoutRunState.CarrierToken.phone,
                                               linkID: UUID(), sentAt: F.start)

    private static func piece(_ line: [GeoPoint], level: WornLevel = .two) -> WornPiece {
        WornPiece(level: level, points: line.map(WebMercator.unit))
    }

    private static func airport(at point: GeoPoint) -> WorldAirport {
        let square = [(700.0, 500.0), (700, -500), (-700, -500), (-700, 500)].map { point.offset(east: $0.0, north: $0.1) }
        return WorldAirport(token: "TST", iata: "TST", ident: "TST", point: point, countryCode: "US", size: .large,
                            timeZoneIdentifier: "America/Los_Angeles", englishName: "TST", spanishName: nil, englishCity: "TST",
                            spanishCity: nil, grounds: .outline(square))
    }

    /// The four states, each as Home draws it. A home's clearing is a clear hex and nothing else says so.
    @Test func eachHexSaysWhatHomeDraws() throws {
        let walked = MercatorHexGrid.cell(containing: F.park), home = MercatorHexGrid.cell(containing: F.park.offset(east: 300, north: 0))
        let driven = MercatorHexGrid.cell(containing: F.park.offset(east: 0, north: 400))
        let field = F.park.offset(east: 0, north: -1_200)
        let clearing = NatureFogClearing(lifted: [walked, driven, home], uncovered: [home],
                                         veils: NatureFogVeils(airports: [Self.airport(at: field)]), driven: [driven, home])
        let ground = WatchMapGround(clearing: clearing, terrain: nil)
        let piece = try #require(WatchMapCutter.piece(around: F.park, ground: ground, paths: [], look: nil))
        let area = try #require(WatchMapArea(piece))
        #expect(area.ground(at: walked)?.forest == .clear && area.ground(at: home)?.forest == .clear)
        #expect(area.ground(at: driven)?.forest == .driven)
        #expect(area.ground(at: MercatorHexGrid.cell(containing: field))?.forest == .veiled)
        #expect(area.ground(at: MercatorHexGrid.cell(containing: F.park.offset(east: -900, north: 0)))?.forest == .wild)
        #expect(piece.worn == nil && piece.look == nil)
        #expect(WatchMapCutter.piece(around: GeoPoint(200, 0), ground: ground, paths: [], look: nil) == nil)
    }

    /// Only the stretches within 2 km go, each a stretch of its own, most worn first and simplified.
    @Test func onlyTheStretchesNearbyGo() throws {
        let disc = try #require(WatchHexDisc(around: F.park, metres: WatchMapPiece.metres))
        let through = stride(from: -4_000.0, through: 4_000, by: 5).map { F.park.offset(east: $0, north: 100) }
        let away = stride(from: 0.0, through: 500, by: 5).map { F.park.offset(east: 9_000 + $0, north: 0) }
        // Out past the edge and back in: two stretches.
        let bend = stride(from: 0.0, through: 1_000, by: 5).map { F.park.offset(east: 1_500 + min($0, 1_000 - $0) * 2, north: -200) }
        let paths = [Self.piece(away, level: .three), Self.piece(bend, level: .one), Self.piece(through, level: .three)]
        let kept = WatchMapCutter.stretches(of: paths, in: disc, latitude: F.park.latitude)
        #expect(kept.map(\.level) == [3, 1, 1])
        #expect(kept.allSatisfy { $0.count <= 4 }, "straight lines keep their ends: \(kept.map(\.count))")
        #expect(kept.flatMap { $0.points(from: disc.middle) }.allSatisfy {
            WebMercator.geo(x: $0.x, y: $0.y).distance(to: F.park) < 2_080
        })
    }

    /// A dense city: forest of every kind cell by cell, 400 winding paths and a Sprout with drawn pieces still go live.
    @Test func aDenseCityFitsALiveMessage() throws {
        let disc = try #require(WatchHexDisc(around: F.park, metres: WatchMapPiece.metres))
        var random = SplitMix(seed: 7)
        let cells = disc.cells
        // Walked in blocks of streets, with driven ones between: far busier than a person's own map.
        let lifted = Set(cells.filter { _ in random.next() % 2 == 0 }), driven = lifted.filter { _ in random.next() % 3 == 0 }
        let paths = (0..<400).map { index -> WornPiece in
            var point = F.park.offset(east: Double(random.next() % 3_000) - 1_500, north: Double(random.next() % 3_000) - 1_500)
            let line = (0..<60).map { _ -> GeoPoint in
                point = point.offset(east: Double(random.next() % 40) - 20, north: Double(random.next() % 40) - 20)
                return point
            }
            return Self.piece(line, level: WornLevel(rawValue: index % 4) ?? .one)
        }
        var look = WatchMapFixture.look
        look.items = (0..<4).map { _ in
            WatchSproutLook.Item(x: 0, y: 0, width: 32, height: 32, palette: (0..<12).map { "\($0)A\($0)B\($0)C" },
                                 pixels: (0..<1_024).map { _ in Int(random.next() % 12) }, coversHead: false)
        }
        let ground = WatchMapGround(clearing: NatureFogClearing(lifted: lifted, driven: driven), terrain: nil)
        let piece = try #require(WatchMapCutter.piece(around: F.park, ground: ground, paths: paths, look: look))
        let worn = try #require(piece.worn)
        #expect(worn.count <= WatchMapPiece.maxPaths && worn.reduce(0) { $0 + $1.count } <= WatchMapPiece.maxPathPoints)
        #expect(worn.first?.level == 3, "the most worn go first")
        let full = try WatchLink.write(Self.head, piece), message = try #require(try WatchMapCutter.message(Self.head, piece))
        #expect(message.count <= WatchLink.maxLiveBytes, "\(message.count) bytes")
        var plain = piece
        plain.worn = nil
        plain.look = nil
        let usual = try WatchLink.write(Self.head, F.piece())
        // The sizes a person reads in the test's log.
        print("WATCH-MAP-SIZES dense \(full.count) sent \(message.count) forest \(try WatchLink.write(Self.head, plain).count) wild \(usual.count)")
        #expect(usual.count < 4_096, "\(usual.count) bytes for a forest nobody walked")
    }

    /// Too large still goes: the least worn paths are left out first, then what Sprout wears; the forest never is.
    @Test func aMessageTooLargeLosesItsPathsThenWhatSproutWears() throws {
        let disc = try #require(WatchHexDisc(around: F.park, metres: WatchMapPiece.metres))
        var random = SplitMix(seed: 11)
        let noise = Dictionary(uniqueKeysWithValues: disc.cells.map { ($0, UInt8(random.next() % 8)) })
        var look = WatchMapFixture.look
        look.items = [WatchSproutLook.Item(x: 0, y: 0, width: 300, height: 300, palette: ["FFFFFF"],
                                           pixels: (0..<90_000).map { _ in Int(random.next() % 4_096) }, coversHead: false)]
        let paths = try (0..<300).map { index -> WatchWornPath in
            let points = (0..<13).map { _ in
                WebMercator.unit(F.park.offset(east: Double(random.next() % 3_000) - 1_500, north: Double(random.next() % 3_000) - 1_500))
            }
            return try #require(WatchWornPath(level: index < 10 ? 3 : 1, points: points, from: disc.middle))
        }
        let piece = WatchMapPiece(disc: disc, worn: paths, look: look) {
            (WatchForest(rawValue: (noise[$0] ?? 0) & 3) ?? .wild, (noise[$0] ?? 0) & 4 != 0)
        }
        let message = try #require(try WatchMapCutter.message(Self.head, piece))
        #expect(message.count <= WatchLink.maxLiveBytes)
        guard case .message(_, let opened) = WatchLink.read(message) else {
            Issue.record("the message did not open")
            return
        }
        let read = try #require(WatchLink.body(WatchMapPiece.self, of: opened))
        #expect(read.forest == piece.forest && read.worn == nil && read.look?.items == nil)
        #expect(read.look?.bodyStyleRaw == look.bodyStyleRaw)
    }
}

/// A small generator, so the dense cases are the same every run.
private struct SplitMix {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - Holding it on the watch

/// When the watch asks, what it takes, and how long a piece is kept.
@MainActor
@Suite struct WatchMapHolderTests {
    private typealias F = WatchMapFixture

    /// A holder standing at the park with its piece.
    private func holding() throws -> WatchMapHolder {
        var holder = WatchMapHolder()
        #expect(holder.located(F.reading(F.park)) == true)
        let asked = holder.ask(now: F.start, isInReach: true)
        #expect(asked == WatchMapAsk(near: F.park))
        let took = holder.take(try F.piece())
        #expect(took)
        return holder
    }

    /// It asks at opening, once it knows where it is and the iPhone is in reach, and not again while the piece will do.
    @Test func itAsksOnceItKnowsWhereItIs() throws {
        var holder = WatchMapHolder()
        #expect(holder.ask(now: F.start, isInReach: true) == nil, "nowhere to ask about")
        #expect(!holder.located(F.reading(F.park, isPrecise: false)) && !holder.located(F.reading(F.park, accuracy: 400)))
        #expect(holder.here == nil, "an approximate place is no place on the map")
        #expect(holder.located(F.reading(F.park)) == true)
        #expect(holder.ask(now: F.start, isInReach: false) == nil)
        #expect(holder.ask(now: F.start, isInReach: true) != nil, "out of reach counted as asked")
        var held = try holding()
        #expect(held.ask(now: F.at(4_000), isInReach: true) == nil)
    }

    /// An ask not answered goes again after a minute, then two, up to a quarter of an hour; opening Fernlet starts over.
    @Test func anAskNotAnsweredGoesAgainLessAndLess() {
        var holder = WatchMapHolder(), now = F.start, waits: [TimeInterval] = []
        #expect(holder.located(F.reading(F.park)) == true)
        #expect(holder.ask(now: now, isInReach: true) != nil)
        for _ in 0..<7 {
            var wait: TimeInterval = 0
            while holder.ask(now: now.addingTimeInterval(wait), isInReach: true) == nil, wait < 2_000 { wait += 10 }
            waits.append(wait)
            now += wait
        }
        #expect(waits == [60, 120, 240, 480, 900, 900, 900])
        holder.opened()
        #expect(holder.ask(now: now.addingTimeInterval(1), isInReach: true) != nil)
        holder.notSent()
        #expect(holder.ask(now: now.addingTimeInterval(2), isInReach: true) != nil, "one that never left counts for nothing")
    }

    /// More than a kilometre from the middle it asks again, and keeps the old piece until the new one comes.
    @Test func aKilometreOnItAsksAgain() throws {
        var holder = try holding()
        #expect(holder.located(F.reading(F.park.offset(east: 900, north: 0))) == true)
        #expect(holder.ask(now: F.at(600), isInReach: true) == nil)
        let on = F.park.offset(east: 1_200, north: 0)
        #expect(holder.located(F.reading(on)) == true)
        #expect(holder.ask(now: F.at(700), isInReach: true) == WatchMapAsk(near: on))
        #expect(holder.area != nil)
        let took = holder.take(try F.piece(around: try #require(WatchMapAsk(near: on).point)))
        #expect(took && (holder.area?.middle.distance(to: on) ?? .infinity) < 100)
    }

    /// An outdoor Start wants a fresh piece. Out of reach it stays wanted, and goes once the iPhone is back.
    @Test func anOutdoorStartOutOfReachAsksOnceTheIPhoneIsBack() throws {
        var holder = try holding()
        holder.startedOutdoors()
        #expect(holder.ask(now: F.at(10), isInReach: false) == nil)
        #expect(holder.area != nil, "the piece held stays until then")
        #expect(holder.ask(now: F.at(900), isInReach: true) != nil)
        let took = holder.take(try F.piece())
        #expect(took)
        #expect(holder.ask(now: F.at(4_000), isInReach: true) == nil)
    }

    /// Only the answer to the ask still out is taken.
    @Test func onlyItsOwnAnswerIsTaken() throws {
        var holder = WatchMapHolder()
        let early = holder.take(try F.piece())
        #expect(!early, "nothing was asked")
        #expect(holder.located(F.reading(F.park)) == true)
        #expect(holder.ask(now: F.start, isInReach: true) != nil)
        let elsewhere = holder.take(try F.piece(around: F.park.offset(east: 5_000, north: 0)))
        #expect(!elsewhere && holder.area == nil)
        let took = holder.take(try F.piece()), again = holder.take(try F.piece())
        #expect(took && !again)
        holder.forget()
        #expect(holder == WatchMapHolder(), "nothing is left")
    }

    /// The compass, else the way the person moves, else nothing.
    @Test func theHeadingFallsBackToMovement() {
        func heading(_ compass: Double?, _ accuracy: Double, _ course: Double?, _ speed: Double?) -> Double? {
            WatchMapHolder.heading(compass: compass, compassAccuracy: accuracy, course: course, speed: speed)
        }
        #expect(heading(90, 10, 200, 3) == 90)
        #expect(heading(90, -1, 200, 3) == 200, "a compass that isn't sure")
        #expect(heading(nil, -1, 200, 3) == 200)
        #expect(heading(nil, -1, 200, 0.2) == nil, "standing still")
        #expect(heading(nil, -1, -1, 3) == nil && heading(nil, -1, nil, nil) == nil && heading(.nan, 5, .nan, 3) == nil)
    }

    /// The piece is kept with a workout under way outdoors alone, for that workout alone, and goes with it.
    @Test func aPieceIsKeptWithItsWorkoutAlone() throws {
        let run = F.outdoorRun()
        #expect(WatchMapHolder.session(of: run) == run.sessionID)
        var indoors = run, over = run
        indoors.outdoorRaw = nil
        for step in 1...50 where !over.isDone { over.isResting ? over.skipRest(now: F.at(Double(step))) : over.markSetDone(now: F.at(Double(step))) }
        #expect(WatchMapHolder.session(of: indoors) == nil && WatchMapHolder.session(of: nil) == nil)
        #expect(over.isDone && WatchMapHolder.session(of: over) == nil)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = WatchMapFile(directory: folder), piece = try F.piece()
        #expect(file.read(for: run.sessionID) == nil && file.remove())
        #expect(file.write(piece, for: run.sessionID) && file.write(piece, for: run.sessionID))
        #expect(try WatchSharedFileTests.isLeftOutOfBackup(folder.appendingPathComponent(WatchMapFile.fileName)), "kept after a second write")
        #expect(WatchMapFile(directory: folder).read(for: run.sessionID) == piece, "a relaunch still has it")
        #expect(file.read(for: UUID()) == nil, "another workout's")
        var relaunched = WatchMapHolder()
        let restored = relaunched.restore(piece)
        #expect(restored && relaunched.area?.piece == piece)
        #expect(file.remove())
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}

// MARK: - The iPhone's answer

/// What the store answers, and when it answers nothing.
@MainActor
@Suite(.serialized)
struct WatchMapAnswerTests {
    private typealias F = WatchMapFixture

    /// A watch that keeps the maps sent to it.
    private final class MapWatch: WatchTransport {
        var onMessage: ((Data) -> Void)?
        var onChange: (() -> Void)?
        var hasCounterpart = true
        var isReachable = true
        private(set) var maps: [Data] = []
        private(set) var deliveries: [WatchDelivery] = []
        private(set) var link: UUID?
        func start() {}

        func send(_ data: Data, as delivery: WatchDelivery) -> Bool {
            guard case .message(let head, _) = WatchLink.read(data) else { return false }
            link = head.linkID
            guard head.kind == WatchLink.Kind.map else { return true }
            guard isReachable else { return false }
            maps.append(data)
            deliveries.append(delivery)
            return true
        }

        func piece() throws -> WatchMapPiece {
            guard let data = maps.last, case .message(_, let opened) = WatchLink.read(data) else { throw CocoaError(.coderReadCorrupt) }
            return try #require(WatchLink.body(WatchMapPiece.self, of: opened))
        }
    }

    private func linked() -> (store: FernletStore, watch: MapWatch) {
        let store = makeTestStore(), watch = MapWatch()
        store.startWatchLink(over: watch)
        watch.onChange?()
        return (store, watch)
    }

    /// The watch asks, and the store has done what it will about it.
    private func ask(_ store: FernletStore, _ watch: MapWatch, at point: GeoPoint = WatchMapFixture.park) async throws {
        let link = try #require(watch.link)
        let data = try WatchLinkFixture.message(WatchLink.Kind.needMap, WatchMapAsk(near: point), link: link,
                                                sender: GuidedWorkoutRunState.CarrierToken.watch)
        watch.onMessage?(data)
        if store.watchMapStarted { await store.watchMap.settled() }
    }

    /// The forest walked, a home's clearing and Sprout's look go; the home, its name and its point do not.
    @Test func theAnswerHoldsTheForestAndNothingAboutTheHome() async throws {
        let (store, watch) = linked()
        store.worldFog.load()
        store.worldFog.handle(WorldFix(point: F.park, accuracy: 8, at: Date(), isPrecise: true))
        let door = F.park.offset(east: 700, north: 0)
        #expect(store.saveWorldHome(HomePlace(kind: .home, label: "Grandmas Cottage", point: door)))
        try await ask(store, watch)
        #expect(watch.maps.count == 1 && watch.deliveries == [.live], "live alone: nothing stays on its way")
        let piece = try watch.piece(), area = try #require(WatchMapArea(piece))
        #expect(area.ground(at: MercatorHexGrid.cell(containing: F.park))?.forest == .clear)
        #expect(area.ground(at: MercatorHexGrid.cell(containing: door))?.forest == .clear, "a home's round clearing")
        #expect(area.ground(at: MercatorHexGrid.cell(containing: F.park.offset(east: 0, north: 1_500)))?.forest == .wild)
        #expect(area.look == WatchSproutLook(store.widgetCompanionLook))
        // What is in the message, key by key: there is no other place for anything to hide.
        let object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(piece)) as? [String: Any])
        #expect(Set(object.keys).isSubset(of: ["q", "r", "reach", "forest", "worn", "look", "mapID"]), "\(object.keys.sorted())")
        let text = String(decoding: try JSONEncoder().encode(piece), as: UTF8.self)
        for word in ["Grandmas", "Cottage", "45.51", "122.6", "home", "latitude", "name", "state", "feeling"] {
            #expect(!text.contains(word), "the piece says \(word)")
        }
    }

    /// Two saved walks wear a path the piece carries, as steps from its middle.
    @Test func aWornPathNearbyGoesAlong() async throws {
        let (store, watch) = linked()
        store.worldFog.load()
        for _ in 0..<2 {
            let start = Calendar.current.startOfDay(for: Date())
            store.startWorldWalk(at: start)
            for east in stride(from: 0.0, through: 300, by: 2.5) {
                store.worldWalk.record(WorldFix(point: F.park.offset(east: east, north: 0), accuracy: 5, at: start, isPrecise: true))
            }
            #expect(store.finishWorldWalk(at: start.addingTimeInterval(240)) != nil)
        }
        try await ask(store, watch)
        let worn = try #require(try watch.piece().worn)
        #expect(worn.allSatisfy { $0.level == 1 && $0.isSound } && !worn.isEmpty)
    }

    /// Nothing in a decoy, and nothing kept for after it.
    @Test func aDecoyAnswersNothing() async throws {
        let (store, watch) = linked()
        store.worldFog.load()
        store.duressSessionActive = true
        try await ask(store, watch)
        #expect(watch.maps.isEmpty && (!store.watchMapStarted || store.watchMap.waiting == nil))
        store.duressSessionActive = false
        store.answerWaitingWatchMap()
        if store.watchMapStarted { await store.watchMap.settled() }
        #expect(watch.maps.isEmpty)
        // One that opened while the piece was being cut.
        let link = try #require(watch.link)
        watch.onMessage?(try WatchLinkFixture.message(WatchLink.Kind.needMap, WatchMapAsk(near: F.park), link: link,
                                                      sender: GuidedWorkoutRunState.CarrierToken.watch))
        store.duressSessionActive = true
        await store.watchMap.settled()
        try await Task.sleep(for: .milliseconds(300))
        #expect(watch.maps.isEmpty && store.watchMap.waiting == nil)
        store.duressSessionActive = false
    }

    /// An ask from another pairing, or of no place, is let go; out of reach the piece is dropped, not kept.
    @Test func anAskThatIsNotTheWatchsIsLetGo() async throws {
        let (store, watch) = linked()
        store.worldFog.load()
        watch.onMessage?(try WatchLinkFixture.message(WatchLink.Kind.needMap, WatchMapAsk(near: F.park), link: UUID(),
                                                      sender: GuidedWorkoutRunState.CarrierToken.watch))
        #expect(!store.watchMapStarted)
        try await ask(store, watch, at: GeoPoint(89, 10))
        #expect(watch.maps.isEmpty && store.watchMap.waiting == nil)
        watch.isReachable = false
        try await ask(store, watch)
        #expect(watch.maps.isEmpty)
        watch.isReachable = true
        store.answerWaitingWatchMap()
        await store.watchMap.settled()
        #expect(watch.maps.isEmpty, "the watch asks again itself")
    }

    /// "Not known" is never "all wild": while the lifted cells can't be read, the ask waits in memory.
    @Test func theSealedMapIsNotCalledWild() throws {
        let source = try RepoRoot.source("App/Fernlet/FernletStore+WatchMap.swift")
        #expect(source.contains("guard fog.store.isLoaded else { return false }"))
        #expect(!source.contains("latitude, context") && !source.contains("print("))
        #expect(try RepoRoot.source("App/Fernlet/FernletStore+WorldPlaces.swift").contains("worldFog.load()\n        answerWaitingWatchMap()"))
    }
}

// MARK: - Delete map history

/// Deleting the map history on the iPhone takes the piece on the watch with it, whenever the watch next hears.
@MainActor
@Suite(.serialized)
struct WatchMapForgottenTests {
    private typealias F = WatchMapFixture
    private typealias L = WatchLinkFixture

    /// A watch that keeps the latest context and every map, as WatchConnectivity would for one out of reach.
    private final class KeptWatch: WatchTransport {
        var onMessage: ((Data) -> Void)?
        var onChange: (() -> Void)?
        var hasCounterpart = true
        var isReachable = true
        private(set) var context: WatchContext?
        private(set) var contexts = 0
        private(set) var pieces: [WatchMapPiece] = []
        func start() {}

        func send(_ data: Data, as delivery: WatchDelivery) -> Bool {
            guard isReachable || delivery != .live, case .message(let head, let opened) = WatchLink.read(data) else { return false }
            if head.kind == WatchLink.Kind.context {
                context = WatchLink.body(WatchContext.self, of: opened)
                contexts += 1
            }
            if head.kind == WatchLink.Kind.map, let piece = WatchLink.body(WatchMapPiece.self, of: opened) { pieces.append(piece) }
            return true
        }
    }

    private func piece(of mapID: UUID?) throws -> WatchMapPiece {
        var piece = try F.piece()
        piece.mapID = mapID
        return piece
    }

    /// A holder at the park with a piece of `mapID`, told the iPhone has that map.
    private func holding(_ mapID: UUID?) throws -> WatchMapHolder {
        var holder = WatchMapHolder()
        let changed = holder.hear(mapID: mapID)
        #expect(!changed && holder.located(F.reading(F.park)) == true)
        #expect(holder.ask(now: F.start, isInReach: true) != nil)
        let took = holder.take(try piece(of: mapID))
        #expect(took)
        return holder
    }

    private func linked() throws -> (store: FernletStore, watch: KeptWatch, link: UUID) {
        let store = makeTestStore(), watch = KeptWatch()
        store.startWatchLink(over: watch)
        watch.onChange?()
        store.worldFog.load()
        return (store, watch, try #require(watch.context?.linkID))
    }

    private func ask(_ store: FernletStore, _ watch: KeptWatch, _ link: UUID) async throws {
        watch.onMessage?(try L.message(WatchLink.Kind.needMap, WatchMapAsk(near: F.park), link: link,
                                       sender: GuidedWorkoutRunState.CarrierToken.watch))
        if store.watchMapStarted { await store.watchMap.settled() }
    }

    // MARK: On the watch

    /// The same map said again changes nothing; another one takes the piece, and a new one is asked for at once.
    @Test func thePieceGoesWithItsMap() throws {
        for (before, after) in [(nil, UUID()), (UUID(), UUID()), (UUID(), nil)] as [(UUID?, UUID?)] {
            var holder = try holding(before)
            let same = holder.hear(mapID: before)
            #expect(!same && holder.area != nil && holder.ask(now: F.at(1), isInReach: true) == nil)
            let changed = holder.hear(mapID: after)
            #expect(changed && holder.area == nil && holder.here != nil)
            #expect(holder.ask(now: F.at(2), isInReach: true) != nil)
            // One cut before the deletion, late on its way.
            let late = holder.take(try piece(of: before))
            #expect(!late && holder.area == nil)
            let took = holder.take(try piece(of: after))
            #expect(took)
        }
    }

    /// A relaunch reads the piece kept with the workout before the iPhone is heard, and lets it go on the first word. One
    /// the watch couldn't open until later isn't taken either, nor one still on its way after Fernlet left the screen.
    @Test func aPieceKeptWithAWorkoutGoesToo() throws {
        let old = UUID(), new = UUID()
        var relaunched = WatchMapHolder()
        let restored = relaunched.restore(try piece(of: old))
        #expect(restored)
        let changed = relaunched.hear(mapID: new)
        #expect(changed && relaunched.area == nil)
        let again = relaunched.restore(try piece(of: old))
        #expect(!again && relaunched.area == nil)
        relaunched.forget()
        #expect(relaunched.located(F.reading(F.park)) == true && relaunched.ask(now: F.start, isInReach: true) != nil)
        let late = relaunched.take(try piece(of: old))
        #expect(!late)
        // The first word about the map it has is no change.
        var kept = WatchMapHolder()
        _ = kept.restore(try piece(of: old))
        let first = kept.hear(mapID: old)
        #expect(!first && kept.area != nil)
    }

    /// A build before this one says and hears nothing of it, and all else reads as before.
    @Test func earlierBuildsReadOn() throws {
        struct OldContext: Codable { var linkID: UUID; var offer: WatchContext.Offer? }
        struct OldPiece: Codable { var q: Int; var r: Int; var reach: Int; var forest: Data }
        var desk = WatchDesk()
        #expect(desk.context.mapID == nil)
        let earlier = try JSONEncoder().encode(desk)
        #expect(!String(decoding: earlier, as: UTF8.self).contains("mapID"))
        #expect(try JSONDecoder().decode(WatchDesk.self, from: earlier) == desk)
        desk.startNewMap()
        let first = try #require(desk.context.mapID)
        #expect(try JSONDecoder().decode(OldContext.self, from: JSONEncoder().encode(desk.context)).linkID == desk.linkID)
        #expect(try JSONDecoder().decode(OldPiece.self, from: JSONEncoder().encode(piece(of: first))).reach > 0)
        #expect(!String(decoding: try JSONEncoder().encode(F.piece()), as: UTF8.self).contains("mapID"))
        desk.startNewMap()
        #expect(desk.context.mapID != first)
    }

    /// The keeper, which only the watch compiles, drops the file with the piece.
    @Test func theKeeperDropsTheFileToo() throws {
        let keeper = try RepoRoot.source("App/FernletWatch/WatchRunKeeper.swift")
        #expect(keeper.contains("if map.hear(mapID: context.mapID) {\n            mapKept = nil\n            mapFile.remove()\n            askForMap()"))
        #expect(keeper.contains("if carrier.linkID != before.linkID { map = WatchMapHolder() }"), "an iPhone erased")
    }

    // MARK: From the iPhone

    /// Delete map history says so in the context, which waits for a watch out of reach, and the next piece is of the new map.
    @Test func deletingTheMapHistoryTellsTheWatch() async throws {
        let (store, watch, link) = try linked()
        store.worldFog.handle(WorldFix(point: F.park, accuracy: 8, at: Date(), isPrecise: true))
        try await ask(store, watch, link)
        let old = try #require(watch.pieces.last)
        #expect(old.mapID == nil && watch.context?.mapID == nil)
        #expect(WatchMapArea(old)?.ground(at: MercatorHexGrid.cell(containing: F.park))?.forest == .clear)
        watch.isReachable = false
        #expect(store.deleteWorldMapHistory())
        let mapID = try #require(watch.context?.mapID)
        #expect(watch.context?.linkID == link, "the workouts on the watch stay")
        watch.isReachable = true
        store.worldFog.load()
        try await ask(store, watch, link)
        let new = try #require(watch.pieces.last)
        #expect(new.mapID == mapID && watch.pieces.count == 2)
        #expect(WatchMapArea(new)?.ground(at: MercatorHexGrid.cell(containing: F.park))?.forest == .wild)
        // Kept in this iPhone's file, for a watch that hears only after a relaunch here.
        #expect(store.watchLink.desk?.mapID == mapID)
        let before = watch.contexts
        #expect(store.deleteAllWorldRoutes(), "the worn paths go with the lines")
        #expect(watch.contexts == before + 1 && watch.context?.mapID != mapID)
    }

    /// One being cut while the history is deleted never goes.
    @Test func aPieceBeingCutIsThrownAway() async throws {
        let (store, watch, link) = try linked()
        watch.onMessage?(try L.message(WatchLink.Kind.needMap, WatchMapAsk(near: F.park), link: link,
                                       sender: GuidedWorkoutRunState.CarrierToken.watch))
        #expect(store.deleteWorldMapHistory())
        try await Task.sleep(for: .milliseconds(500))
        #expect(watch.pieces.isEmpty && store.watchMap.waiting == nil)
    }

    /// Delete Everything starts a new pairing, at which the watch erases all it has, the map with it.
    @Test func deleteEverythingIsANewPairing() throws {
        let (store, watch, link) = try linked()
        #expect(store.deleteWorldMapHistory())
        #expect(store.watchLink.wipe())
        #expect(watch.context?.linkID != link && watch.context?.mapID == nil)
    }

    /// In a decoy nothing real is deleted, so the watch hears nothing, as it would show.
    @Test func aDecoyTellsTheWatchNothing() throws {
        let (store, watch, _) = try linked()
        store.duressSessionActive = true
        let before = watch.contexts
        #expect(store.deleteWorldMapHistory() && store.deleteAllWorldRoutes())
        #expect(watch.contexts == before && watch.context?.mapID == nil)
        store.duressSessionActive = false
    }

    /// The recovery lock deletes the map's history too, past the two buttons.
    @Test func everyWayTheHistoryGoesTellsTheWatch() throws {
        let view = try RepoRoot.source("App/Fernlet/ContentView.swift")
        let purge = try #require(view.components(separatedBy: "installRecoveryLockPurgeHook").dropFirst().first?.components(separatedBy: "\n        }\n").first)
        #expect(purge.contains("worldFog.clearAll()") && purge.contains("store.forgetMapOnWatch()"))
    }
}

// MARK: - Arriving

/// The word over the Start plate (pick P): how the watch holds it, and what the iPhone sends.
@MainActor
@Suite(.serialized)
struct WatchArrivalTests {
    private typealias F = WatchMapFixture
    private typealias L = WatchLinkFixture

    // MARK: On the watch

    private func context(_ place: String? = "gym", suggestion: Bool? = true, desk: WatchDesk) -> WatchContext {
        var context = desk.context
        context.arrival = place.map { WatchContext.Arrival(placeRaw: $0, isSuggestion: suggestion) }
        return context
    }

    private func desk() -> WatchDesk {
        var desk = WatchDesk()
        _ = desk.offer(L.plan())
        return desk
    }

    /// It stays through the walk in from the car park, goes well beyond, and doesn't come back with the same offer.
    @Test func theWordGoesOnceThePersonLeaves() throws {
        let desk = desk(), said = context(desk: desk), offer = try #require(said.offer)
        var holder = WatchArrivalHolder()
        holder.hear(said, sentAt: F.start, now: F.start, here: F.park)
        #expect(holder.place == .gym)
        for _ in 0..<3 {
            let walkedIn = holder.located(F.reading(F.park.offset(east: 150, north: 0)))
            #expect(walkedIn == nil && holder.place == .gym, "the gym is across the car park")
        }
        // Indoors: a bad reading far off, one good one far off, and back.
        for (metres, accuracy) in [(340.0, 90.0), (340, 90), (300, 8), (20, 8), (300, 8)] {
            let noisy = holder.located(F.reading(F.park.offset(east: metres, north: 0), accuracy: accuracy))
            #expect(noisy == nil && holder.place == .gym)
        }
        let left = holder.located(F.reading(F.park.offset(east: 320, north: 0)))
        #expect(left == offer && holder.place == nil)
        holder.hear(said, sentAt: F.at(60), now: F.at(60), here: F.park)
        #expect(holder.place == nil, "the same offer after the person left")
        var next = desk
        _ = next.offer(L.plan(names: ["Curl"]))
        holder.hear(context("home", desk: next), sentAt: F.at(90), now: F.at(90), here: nil)
        #expect(holder.place == .home)
        // Heard before the watch knew where it was: measured from its first position.
        let first = holder.located(F.reading(F.park)), far = F.reading(F.park.offset(east: 300, north: 0))
        let once = holder.located(far), twice = holder.located(far)
        #expect(first == nil && once == nil && twice != nil)
    }

    /// Today's own workout stays when the person leaves; only the word goes.
    @Test func todaysWorkoutOutlivesTheWord() {
        var holder = WatchArrivalHolder()
        holder.hear(context(suggestion: nil, desk: desk()), sentAt: F.start, now: F.start, here: F.park)
        let far = F.reading(F.park.offset(east: 500, north: 0))
        _ = holder.located(far)
        let left = holder.located(far)
        #expect(left == nil && holder.place == nil)
    }

    /// Nothing said, a word from a newer build, no plan, or a context hours old: no word.
    @Test func whatSaysNothing() {
        let desk = desk()
        for said in [context(nil, desk: desk), context("moonBase", desk: desk), context(desk: WatchDesk())] {
            var holder = WatchArrivalHolder()
            holder.hear(context(desk: desk), sentAt: F.start, now: F.start, here: F.park)
            holder.hear(said, sentAt: F.start, now: F.start, here: F.park)
            #expect(holder.place == nil)
        }
        var holder = WatchArrivalHolder()
        holder.hear(context(desk: desk), sentAt: F.start, now: F.at(8_000), here: F.park)
        #expect(holder.place == nil)
    }

    /// A suggestion the person walked away from is let go and not taken again, and any other offer is.
    @Test func aSuggestionPassedUpIsNotTakenAgain() throws {
        var (desk, watch) = try L.ready()
        let offer = try #require(desk.context.offer)
        let passed = watch.passUp(offer)
        #expect(passed && watch.plan == nil && !watch.canStart)
        let said = try L.message(WatchLink.Kind.context, context(desk: desk), link: desk.linkID)
        #expect(watch.receive(said, now: F.start).isEmpty && watch.plan == nil)
        #expect(watch.receive(try L.offer(desk), now: F.start).isEmpty && watch.plan == nil, "the plan itself, late")
        // The carrier's file keeps it over a relaunch.
        watch = try JSONDecoder().decode(WatchRunCarrier.self, from: JSONEncoder().encode(watch))
        #expect(watch.receive(said, now: F.start).isEmpty)
        #expect(desk.offer(L.plan(names: ["Curl"])) == true)
        #expect(watch.receive(try L.context(desk), now: F.start) == [.needPlan])
        #expect(watch.receive(try L.offer(desk), now: F.start).count == 1 && watch.canStart)
    }

    /// A context replayed hours later brings no suggestion back; the same offer said again now does.
    @Test func anOldSuggestionIsNotOnOffer() throws {
        var (desk, watch) = try L.ready()
        let said = context(desk: desk)
        let old = try L.message(WatchLink.Kind.context, said, link: desk.linkID)
        #expect(watch.receive(old, now: F.at(8_000)).isEmpty && !watch.canStart)
        #expect(watch.receive(old, now: F.at(60)) == [.needPlan])
        // Today's own plan is never too old for that.
        (desk, watch) = try L.ready()
        let plain = try L.message(WatchLink.Kind.context, context(suggestion: nil, desk: desk), link: desk.linkID)
        #expect(watch.receive(plain, now: F.at(8_000)).count == 1 && watch.canStart)
    }

    /// An earlier build's context has no word, and an earlier watch reads the plan as before.
    @Test func earlierBuildsReadOn() throws {
        struct OldContext: Codable { var linkID: UUID; var offer: WatchContext.Offer? }
        let desk = desk()
        let new = try JSONEncoder().encode(context(desk: desk))
        #expect(try JSONDecoder().decode(OldContext.self, from: new).offer == desk.context.offer)
        #expect(try JSONDecoder().decode(WatchContext.self, from: JSONEncoder().encode(desk.context)).arrival == nil)
        // What the word says: its two keys, never a place.
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(WatchContext.Arrival(placeRaw: "gym", isSuggestion: true)))
        #expect(Set(try #require(object as? [String: Any]).keys) == ["placeRaw", "isSuggestion"])
    }

    // MARK: From the iPhone

    private static let gymOffer = WorldArrivalOffer(kind: .gym, name: "Iron Works", point: WatchMapFixture.park,
                                                    anchor: WatchMapFixture.park, since: Date().addingTimeInterval(-60))

    /// A store with a watch on the line and location in use, and nothing planned.
    private func arriving() -> (store: FernletStore, watch: WatchPhoneLinkTests.FakeWatch) {
        let store = makeTestStore(), watch = WatchPhoneLinkTests.FakeWatch()
        store.startWatchLink(over: watch)
        store.worldLocation.apply(status: .authorizedWhenInUse, accuracy: .fullAccuracy, observed: false)
        #expect(watch.carrier.plan == nil && store.watchLink.arrival == nil)
        return (store, watch)
    }

    /// At a gym with nothing planned the watch gets one suggested workout and the word; nothing becomes today's plan
    /// here, and the space in use stays. Said again it is the same offer, and it goes with the arrival.
    @Test func atAGymASuggestionIsOffered() throws {
        let (store, watch) = arriving()
        let space = store.trainingSettings.activeWorkoutLocation.id
        store.worldLocation.hotelOffers.arrive(Self.gymOffer)
        #expect(store.watchLink.arrival == WatchContext.Arrival(placeRaw: "gym", isSuggestion: true))
        let plan = try #require(watch.carrier.plan)
        #expect(watch.carrier.canStart && plan.committedDayKey == store.todayKey)
        #expect(store.trainingSettings.activeWorkoutLocation.id == space && store.guidedRunState == nil)
        #expect(store.day.workouts.isEmpty)
        let sent = watch.sent
        store.offerTodaysPlanToWatch()
        store.watchArrivalMayHaveChanged()
        #expect(watch.sent == sent && watch.carrier.plan == plan)
        store.worldLocation.hotelOffers.clearArrival()
        #expect(store.watchLink.arrival == nil && store.watchLink.suggestion == nil && watch.carrier.plan == nil)
        #expect(store.watchLink.desk?.offered == nil)
    }

    /// Without background mapping nothing here notices the person leaving, so an arrival nobody saw for an hour isn't said
    /// again when the watch comes near at home; a reading since keeps it.
    @Test func aGymFoundHoursAgoIsNotSaid() throws {
        let (store, watch) = arriving()
        let hoursAgo = Date().addingTimeInterval(-10_800), found = Self.gymOffer
        store.worldLocation.hotelOffers.arrive(WorldArrivalOffer(kind: .gym, name: found.name, point: found.point,
                                                                 anchor: found.anchor, since: hoursAgo))
        watch.onChange?()
        #expect(store.watchArrivalNow() == nil && store.watchLink.arrival == nil && !watch.carrier.canStart)
        store.worldLocation.deliver(WorldFix(point: F.park, accuracy: 8, at: Date(), isPrecise: true))
        #expect(store.watchArrivalNow()?.place == .gym, "still there")
    }

    /// The suggestion started on the watch is one workout, carried and logged once, and ends the arrival's offer.
    @Test func aSuggestionStartedOnTheWatchIsLoggedOnce() throws {
        let (store, watch) = arriving()
        store.worldLocation.hotelOffers.arrive(Self.gymOffer)
        let run = try watch.begin()
        #expect(store.guidedRunState?.sessionID == run.sessionID && store.isGuidedRunOnWatch)
        store.watchArrivalMayHaveChanged()
        #expect(store.watchLink.desk?.offered == nil && watch.carrier.plan == nil, "a second workout on offer during one")
        _ = try watch.finish()
        #expect(store.day.workouts.map(\.id) == [run.sessionID])
        #expect(store.watchLink.arrival == nil && !watch.carrier.canStart, "it goes once a workout is logged")
    }

    /// Started here instead, whatever it is, the suggestion goes: never two workouts at once.
    @Test func aWorkoutStartedHereEndsTheOffer() throws {
        let (store, watch) = arriving()
        store.worldLocation.hotelOffers.arrive(Self.gymOffer)
        #expect(watch.carrier.canStart)
        #expect(store.startGuidedRun(GuidedOutdoorFixture.session([GuidedOutdoorFixture.steady])))
        #expect(!watch.carrier.canStart && watch.carrier.plan == nil && store.watchLink.arrival == nil)
    }

    /// Today's own workout stays the one on offer: only the word is added, and only the word goes.
    @Test func todaysWorkoutKeepsItsGrant() throws {
        let (store, watch) = arriving()
        let lifts = [PrescribedExercise(name: "Bench", sets: 2, reps: "8", role: .main, fromCatalog: true)]
        let planned = WorkoutProgram.SessionSuggestion(title: "Push", timeLabel: "", kind: .strength, exercises: lifts,
                                                       suggestion: WorkoutSuggestion(name: "Push", exercises: "Bench: 2 x 8", notes: ""))
        let base = store.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        store.replaceGuidedWorkoutPlan(
            WorkoutProgram.DayPlan(splitName: "Test", dayTitle: "Day", sessions: [planned], droppedSlots: [], locationName: "Test"),
            replacing: Set(base.sessions.map(\.id)))
        store.approveTodaysGuidedPlan()
        let held = try #require(watch.carrier.plan)
        #expect(held.sessionID == planned.id)
        let before = watch.sent
        store.worldLocation.hotelOffers.arrive(Self.gymOffer)
        #expect(store.watchLink.arrival == WatchContext.Arrival(placeRaw: "gym", isSuggestion: nil))
        #expect(watch.carrier.plan == held && watch.sent == before + [WatchLink.Kind.context], "\(watch.sent)")
        store.worldLocation.hotelOffers.clearArrival()
        #expect(store.watchLink.arrival == nil && watch.carrier.plan == held)
    }

    /// Nothing in a decoy, on an unwell day, at a restaurant, or before location was ever used.
    @Test func whenNothingIsSaid() throws {
        let (store, watch) = arriving()
        var meal = Self.gymOffer
        meal = WorldArrivalOffer(kind: .restaurant, name: "Hoshi", point: meal.point, anchor: meal.anchor, since: meal.since)
        store.worldLocation.hotelOffers.arrive(meal)
        #expect(store.watchArrivalNow() == nil && watch.carrier.plan == nil)
        store.worldLocation.hotelOffers.arrive(Self.gymOffer)
        #expect(watch.carrier.canStart)
        store.duressSessionActive = true
        #expect(store.watchArrivalNow() == nil)
        watch.onChange?()
        #expect(store.watchLink.arrival == nil, "the word stayed in a decoy")
        store.duressSessionActive = false
        #expect(makeTestStore().watchArrivalNow() == nil)
    }

    /// A home counts only with a workout space set up there, while the reading is fresh, and until a workout is logged.
    @Test func atHomeWithAWorkoutSpace() throws {
        let (store, watch) = arriving()
        #expect(store.saveWorldHome(HomePlace(kind: .home, label: "Home", point: F.park)))
        let fix = WorldFix(point: F.park, accuracy: 8, at: Date(), isPrecise: true)
        store.worldLocation.deliver(fix)
        #expect(store.watchArrivalNow() == nil, "no workout space there")
        let space = WorkoutLocation(name: "Garage", ownedEquipment: [])
        store.setWorkoutLocations([space] + store.settings.workoutLocations, activeID: store.settings.activeWorkoutLocationID)
        #expect(try store.worldSpacePins.setPin(F.park, for: space.id))
        #expect(store.watchArrivalNow() == WatchArrivalNow(place: .home, spaceID: space.id))
        #expect(store.watchArrivalNow(now: Date().addingTimeInterval(7_200)) == nil, "an old reading says nothing")
        store.offerTodaysPlanToWatch()
        #expect(store.watchLink.arrival?.placeRaw == "home" && watch.carrier.canStart)
        #expect(store.watchLink.suggestion?.basis.location.id == space.id)
        store.addWorkout(Workout(name: "Walk", type: .cardio, exercises: "", rpe: nil, notes: "", duration: 20, intensity: .light))
        #expect(store.watchLink.arrival == nil && !watch.carrier.canStart, "it goes once a workout is logged")
    }
}
