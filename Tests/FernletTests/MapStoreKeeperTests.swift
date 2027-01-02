import Foundation
import Synchronization
import Testing
import WorldMapStore
@testable import Fernlet

/// Apple's side of the maps, made up: the edition this phone has, and what asking for the newest brings.
final class MapEditionTestSource: MapEditionSource {
    private struct State {
        var here: Data?
        var newest: Data?
        var asked = 0
    }

    private let state: Mutex<State>

    init(here: Data? = nil, newest: Data? = nil) {
        state = Mutex(State(here: here, newest: newest))
    }

    var asked: Int { state.withLock { $0.asked } }

    func localEdition() -> Data? { state.withLock { $0.here } }

    func requestNewest() async throws {
        let came = state.withLock { state -> Bool in
            state.asked += 1
            guard let newest = state.newest else { return false }
            state.here = newest
            return true
        }
        guard came else { throw CocoaError(.fileNoSuchFile) }
    }
}

/// A host whose answers wait until the test lets them go.
actor MapStoreHeldHost: MapStoreTransporting {
    private let host: MapStoreTestHost
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var watching: [CheckedContinuation<Void, Never>] = []
    private var asked = 0

    init(_ files: [String: Data]) { host = MapStoreTestHost(files) }

    func file(for request: URLRequest, bytes: Int) async throws -> Data {
        asked += 1
        watching.forEach { $0.resume() }
        watching = []
        if !isOpen { await withCheckedContinuation { waiting.append($0) } }
        return try await host.file(for: request, bytes: bytes)
    }

    /// Returns once a file was asked for.
    func waitUntilAsked() async {
        guard asked == 0 else { return }
        await withCheckedContinuation { watching.append($0) }
    }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }

    var requestCount: Int { host.requests.count }
}

/// Whether the keeper is in a decoy (or its watch has Fernlet), changed by the test.
@MainActor final class MapStoreTestFlag { var isOn = false }

private let oregon = MapStoreSquare(layer: .world, south: 80, west: -250, side: 10)
private let alps = MapStoreSquare(layer: .world, south: 90, west: 10, side: 10)
private let corvallis = GeoPoint(44.56, -123.26)
private let zurich = GeoPoint(47.37, 8.54)

/// A real region file with one river of `kilometres`, 40 m wide, no road and no land.
func mapStoreRegionFile(kilometres: UInt8 = 9) throws -> Data {
    let little = { (value: Int) in MapStoreTestEdition.little(value, 4) }
    let body = Data([1, kilometres, 40, 2, 0, 0, 10, 10, 0, 0])
    let packed = try (body as NSData).compressed(using: .zlib) as Data
    return Data(WorldMapRegion.magic) + little(body.count) + little(packed.count) + packed + Data(count: 50)
}

func freshMapShelf() -> MapStoreShelf {
    MapStoreShelf(folder: FileManager.default.temporaryDirectory.appendingPathComponent("maps-\(UUID().uuidString)", isDirectory: true))
}

func freshMapDefaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: "fernlet.tests.maps.\(UUID().uuidString)"))
}

/// The keeper: who may ask, for what, and what is left afterwards.
@MainActor
struct MapStoreKeeperTests {
    private func edition(_ number: UInt32 = 3) throws -> MapStoreTestEdition {
        MapStoreTestEdition(number: number, squares: [(oregon, try mapStoreRegionFile()), (alps, try mapStoreRegionFile(kilometres: 20))])
    }

    private func keeper(_ source: MapEditionTestSource, _ host: any MapStoreTransporting, shelf: MapStoreShelf = freshMapShelf(),
                        defaults: UserDefaults? = nil, decoy: MapStoreTestFlag? = nil) throws -> MapStoreKeeper {
        MapStoreKeeper(shelf: shelf, source: source, transport: host, pace: MapStorePace(), defaults: try defaults ?? freshMapDefaults(),
                       isDecoy: { decoy?.isOn ?? false })
    }

    /// The choice gate: unanswered and "Use standard maps" ask neither Apple nor the host for anything.
    @Test func nothingIsAskedForWithoutAYes() async throws {
        let map = try edition(), source = MapEditionTestSource(here: map.file, newest: map.file)
        let host = MapStoreTestHost(try map.hosted()), keeper = try keeper(source, host)
        #expect(keeper.choice == .notAsked)
        keeper.want([corvallis])
        #expect(keeper.task == nil)
        keeper.choose(.standard)
        keeper.want([corvallis])
        keeper.wantAhead(of: corvallis, course: 90)
        #expect(keeper.task == nil)
        #expect(source.asked == 0 && host.requests.isEmpty)
        keeper.choose(.download)
        #expect(keeper.task == nil, "the answer alone asks for nothing: only a place does")
        keeper.want([corvallis])
        await keeper.task?.value
        #expect(source.asked == 1 && keeper.regions.map(\.square) == [oregon])
    }

    @Test func theAnswerIsSavedAndReadsAsNotAskedOtherwise() throws {
        let defaults = try freshMapDefaults(), map = MapEditionTestSource()
        try keeper(map, MapStoreTestHost([:]), defaults: defaults).choose(.download)
        #expect(WorldMapPreferences.mapsChoice(in: defaults) == .download)
        #expect(try keeper(map, MapStoreTestHost([:]), defaults: defaults).choice == .download)
        defaults.set("a later build's answer", forKey: WorldMapPreferences.Key.mapsChoice)
        #expect(WorldMapPreferences.mapsChoice(in: defaults) == .notAsked)
        WorldMapPreferences.setMapsChoice(.standard, in: defaults)
        WorldMapPreferences.clearAll(in: defaults)
        #expect(defaults.object(forKey: WorldMapPreferences.Key.mapsChoice) == nil)
    }

    /// A decoy asks for nothing, draws nothing and offers no delete; the maps are back when it ends.
    @Test func aDecoyAsksForNothingAndShowsNothing() async throws {
        let map = try edition(), source = MapEditionTestSource(here: map.file, newest: map.file), decoy = MapStoreTestFlag()
        let host = MapStoreTestHost(try map.hosted()), keeper = try keeper(source, host, decoy: decoy)
        keeper.choose(.download)
        keeper.want([corvallis])
        await keeper.task?.value
        let asked = host.requests.count
        #expect(keeper.visibleRegions.count == 1 && keeper.offersDelete)
        decoy.isOn = true
        keeper.want([zurich])
        #expect(keeper.task == nil && host.requests.count == asked && source.asked == 1)
        #expect(keeper.visibleRegions.isEmpty && !keeper.offersDelete)
        decoy.isOn = false
        #expect(keeper.visibleRegions.count == 1)
    }

    /// A decoy that begins while a region is on its way keeps nothing of it.
    @Test func aDecoyStartingMidDownloadKeepsNothing() async throws {
        let map = try edition(), decoy = MapStoreTestFlag(), shelf = freshMapShelf(), host = MapStoreHeldHost(try map.hosted())
        let keeper = try keeper(MapEditionTestSource(here: map.file, newest: map.file), host, shelf: shelf, decoy: decoy)
        keeper.choose(.download)
        keeper.want([corvallis])
        let task = keeper.task
        await host.waitUntilAsked()
        decoy.isOn = true
        await host.open()
        await task?.value
        #expect(keeper.regions.isEmpty && shelf.isEmpty)
    }

    /// "Use standard maps" and Delete everything stop a download under way, and nothing it brings is kept.
    @Test(arguments: [false, true]) func offStopsADownload(deletingEverything: Bool) async throws {
        let map = try edition(), shelf = freshMapShelf(), host = MapStoreHeldHost(try map.hosted())
        let keeper = try keeper(MapEditionTestSource(here: map.file, newest: map.file), host, shelf: shelf)
        keeper.choose(.download)
        keeper.want([corvallis])
        let task = keeper.task
        await host.waitUntilAsked()
        if deletingEverything { #expect(keeper.forgetEverything()) } else { keeper.choose(.standard) }
        #expect(keeper.task == nil)
        await host.open()
        await task?.value
        #expect(shelf.isEmpty && keeper.regions.isEmpty)
        #expect(keeper.choice == (deletingEverything ? .notAsked : .standard))
    }

    /// Off keeps the maps already here until the person deletes them.
    @Test func offKeepsTheMapsUntilTheyAreDeleted() async throws {
        let map = try edition(), shelf = freshMapShelf()
        let keeper = try keeper(MapEditionTestSource(newest: map.file), MapStoreTestHost(try map.hosted()), shelf: shelf)
        var changes = 0
        keeper.onRegionsChanged = { changes += 1 }
        keeper.choose(.download)
        keeper.want([corvallis])
        await keeper.task?.value
        keeper.choose(.standard)
        #expect(keeper.visibleRegions.count == 1 && keeper.offersDelete && changes == 1)
        #expect(keeper.deleteMaps())
        #expect(keeper.regions.isEmpty && !keeper.offersDelete && changes == 2)
        #expect(!FileManager.default.fileExists(atPath: shelf.folder.path))
    }

    /// A region already here is not asked for again, by this launch or the next, until the edition changes it.
    @Test func whatIsHereIsNotFetchedAgain() async throws {
        let map = try edition(), shelf = freshMapShelf(), defaults = try freshMapDefaults(), host = MapStoreTestHost(try map.hosted())
        let source = MapEditionTestSource(here: map.file, newest: map.file)
        let first = try keeper(source, host, shelf: shelf, defaults: defaults)
        first.choose(.download)
        first.want([corvallis])
        await first.task?.value
        let asked = host.requests.count
        first.want([corvallis])
        #expect(first.task == nil, "a drive names its square with every reading")
        let second = try keeper(source, host, shelf: shelf, defaults: defaults)
        second.want([corvallis])
        await second.task?.value
        #expect(host.requests.count == asked && second.regions.count == 1)

        let changed = MapStoreTestEdition(number: 4, squares: [(oregon, try mapStoreRegionFile(kilometres: 77))])
        let newer = MapStoreTestHost(try changed.hosted())
        let third = try keeper(MapEditionTestSource(here: map.file, newest: changed.file), newer, shelf: shelf, defaults: defaults)
        third.want([corvallis])
        await third.task?.value
        #expect(third.regions.first?.rivers.first?.kilometres == 77)
        #expect(shelf.regions().count == 1, "the new file takes the old one's place")
    }

    /// A place asked for while another is on its way is brought next, not forgotten.
    @Test func aPlaceAskedForDuringADownloadIsBroughtToo() async throws {
        let map = try edition(), host = MapStoreHeldHost(try map.hosted())
        let keeper = try keeper(MapEditionTestSource(here: map.file, newest: map.file), host)
        keeper.choose(.download)
        keeper.want([corvallis])
        await host.waitUntilAsked()
        keeper.want([zurich])
        await host.open()
        await keeper.task?.value
        #expect(Set(keeper.regions.map(\.square)) == [oregon, alps])
    }

    /// A 404 means the edition is retired: Apple is asked for the newest once more, never in a loop.
    @Test func aRetiredEditionAsksAppleOnce() async throws {
        let old = try edition(3), new = try edition(4)
        let source = MapEditionTestSource(here: old.file), host = MapStoreTestHost(try new.hosted())
        let stuck = try keeper(source, host)
        stuck.choose(.download)
        stuck.want([corvallis])
        await stuck.task?.value
        #expect(source.asked == 2, "once this launch, once for the 404")
        #expect(stuck.regions.isEmpty)
        let requests = host.requests.count
        stuck.want([corvallis])
        #expect(stuck.task == nil && host.requests.count == requests, "a failed fetch rests first")
        stuck.want([corvallis], now: Date().addingTimeInterval(MapStoreKeeper.restAfterFailure + 60))
        await stuck.task?.value
        #expect(host.requests.count > requests)
    }

    @Test func aNewerEditionFromAppleBringsTheRegion() async throws {
        let new = try edition(4), source = MapEditionTestSource(newest: new.file)
        let keeper = try keeper(source, MapStoreTestHost(try new.hosted()))
        keeper.choose(.download)
        keeper.want([corvallis])
        await keeper.task?.value
        #expect(source.asked == 1 && keeper.regions.map(\.square) == [oregon])
    }

    /// A square the edition doesn't list is never asked of the host.
    @Test func aSquareNotOnOfferAsksTheHostForNothing() async throws {
        let map = try edition(), host = MapStoreTestHost(try map.hosted())
        let keeper = try keeper(MapEditionTestSource(here: map.file, newest: map.file), host)
        keeper.choose(.download)
        keeper.want([GeoPoint(0.5, 0.5)])
        await keeper.task?.value
        #expect(host.requests.isEmpty)
        keeper.want([GeoPoint(0.6, 0.6)])
        #expect(keeper.task == nil)
    }
}

private let oregonLand = MapStoreSquare(layer: .land, south: 80, west: -250, side: 10)
private let alpsLand = MapStoreSquare(layer: .land, south: 90, west: 10, side: 10)

/// A real land file for `square`, level ground `number` steps of 10 m high in its north-west square degree.
private func landFile(_ square: MapStoreSquare, number: Int = 5) throws -> Data {
    try WorldLandTestFile(south: square.south, west: square.west, tiles: [0: .init(raw: WorldLandTestFile.level(number))]).build()
}

/// Land files: they come, hide and go with the World regions, never hold one back, and are asked for only with the heights on.
@MainActor
struct MapStoreLandTests {
    private func edition(_ number: UInt32 = 3) throws -> MapStoreTestEdition {
        MapStoreTestEdition(number: number, squares: [(oregon, try mapStoreRegionFile()), (alps, try mapStoreRegionFile(kilometres: 20)),
                                                      (oregonLand, try landFile(oregonLand)), (alpsLand, try landFile(alpsLand))])
    }

    private func keeper(_ map: MapStoreTestEdition, _ host: any MapStoreTransporting, shelf: MapStoreShelf = freshMapShelf(), bringsLand: Bool? = true,
                        decoy: MapStoreTestFlag? = nil) throws -> MapStoreKeeper {
        let source = MapEditionTestSource(here: map.file, newest: map.file), pace = MapStorePace(clock: MapStoreTestClock().clock)
        let isDecoy = { @MainActor in decoy?.isOn ?? false }
        let made = try bringsLand.map { MapStoreKeeper(shelf: shelf, source: source, transport: host, pace: pace, defaults: try freshMapDefaults(), bringsLand: $0, isDecoy: isDecoy) }
            ?? MapStoreKeeper(shelf: shelf, source: source, transport: host, pace: pace, defaults: freshMapDefaults(), isDecoy: isDecoy)
        made.choose(.download)
        return made
    }

    /// The host's file names of `squares`.
    private func names(_ squares: [MapStoreSquare], in map: MapStoreTestEdition) throws -> Set<String> {
        let edition = try MapStoreEdition(data: map.file)
        return Set(try squares.flatMap { square in
            let entry = try #require(edition.squares[square])
            return (0..<edition.parts(of: entry)).map { edition.fileName(of: square, part: $0) }
        })
    }

    private func asked(_ host: MapStoreTestHost) -> [String] { host.requests.compactMap { $0.url?.lastPathComponent } }

    /// The switch off: a list with land files brings the region alone, and a land file already here stays packed on the
    /// shelf, goes with the maps, and is not read.
    @Test func withHeightsOffNoLandFileIsAskedFor() async throws {
        let map = try edition(), host = MapStoreTestHost(try map.hosted()), shelf = freshMapShelf()
        shelf.keep(.init(square: alpsLand, data: try landFile(alpsLand)), visit: shelf.visit)
        let keeper = try WorldHeightsFeature.$testOverride.withValue(false) { try self.keeper(map, host, shelf: shelf, bringsLand: nil) }
        keeper.want([corvallis])
        await keeper.task?.value
        #expect(keeper.regions.map(\.square) == [oregon] && keeper.land.isEmpty)
        #expect(Set(asked(host)) == (try names([oregon], in: map)))
        #expect(shelf.regions().count == 2 && keeper.deleteMaps() && shelf.isEmpty)
    }

    /// The switch as it ships, over the pack that is live today: its folder holds `edition-v1.bin` alone, which is read, and
    /// the World region comes from it. No land file is on its list, so none is asked for.
    @Test func aShippingBuildReadsTodaysPackAndBringsItsRegions() async throws {
        let map = MapStoreTestEdition(squares: [(oregon, try mapStoreRegionFile())]), host = MapStoreTestHost(try map.hosted())
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("maps-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try map.file.write(to: folder.appendingPathComponent("edition-v1.bin"))
        let shipping = AppleHostedMapEdition()
        #expect(WorldHeightsFeature.isOnInShippingBuilds && shipping.bringsLand)
        let read = AppleHostedMapEdition.edition(in: folder, named: shipping.fileNames)
        #expect(read == map.file)
        let keeper = MapStoreKeeper(shelf: freshMapShelf(), source: MapEditionTestSource(here: read, newest: read), transport: host,
                                    pace: MapStorePace(clock: MapStoreTestClock().clock), defaults: try freshMapDefaults(), isDecoy: { false })
        keeper.choose(.download)
        keeper.want([corvallis])
        await keeper.task?.value
        #expect(keeper.regions.map(\.square) == [oregon] && keeper.land.isEmpty)
        #expect(Set(asked(host)) == (try names([oregon], in: map)))
    }

    /// The land file comes after its region, in a fetch of its own, and its arrival does not make the maps draw the
    /// regions again. Neither is asked for twice, by this launch or the next.
    @Test func aLandFileComesWithItsRegion() async throws {
        let map = try edition(), host = MapStoreTestHost(try map.hosted()), shelf = freshMapShelf(), keeper = try keeper(map, host, shelf: shelf)
        var changes = (regions: 0, land: 0)
        keeper.onRegionsChanged = { changes.regions += 1 }
        keeper.onLandChanged = { changes.land += 1 }
        keeper.want([corvallis])
        await keeper.task?.value
        #expect(keeper.regions.map(\.square) == [oregon] && keeper.land.map(\.square) == [oregonLand])
        let region = try names([oregon], in: map), land = try names([oregonLand], in: map), order = asked(host)
        #expect(Set(order.prefix(region.count)) == region && Set(order.dropFirst(region.count)) == land && order.count == region.count + land.count)
        #expect(changes.regions == 1 && changes.land == 1)
        keeper.want([corvallis])
        #expect(keeper.task == nil)
        let next = try self.keeper(map, host, shelf: shelf)
        next.want([corvallis])
        await next.task?.value
        #expect(next.land.count == 1 && next.regions.count == 1 && host.requests.count == order.count)
    }

    /// Dry land with no river or road has no World region; it still gets its land file. The other way round works too.
    @Test func eitherComesAlone() async throws {
        let map = MapStoreTestEdition(squares: [(oregonLand, try landFile(oregonLand)), (alps, try mapStoreRegionFile())])
        let keeper = try keeper(map, MapStoreTestHost(try map.hosted()))
        keeper.want([corvallis, zurich])
        await keeper.task?.value
        #expect(keeper.land.map(\.square) == [oregonLand] && keeper.regions.map(\.square) == [alps])
    }

    /// A decoy asks for none and shows none, one that starts mid-download keeps none, and deleting takes both kinds.
    @Test func landHidesAndGoesWithTheRegions() async throws {
        let map = try edition(), decoy = MapStoreTestFlag(), shelf = freshMapShelf()
        let keeper = try keeper(map, MapStoreTestHost(try map.hosted()), shelf: shelf, decoy: decoy)
        keeper.want([corvallis])
        await keeper.task?.value
        #expect(keeper.visibleLand.count == 1)
        decoy.isOn = true
        keeper.want([zurich])
        #expect(keeper.task == nil && keeper.visibleLand.isEmpty && !keeper.offersDelete)
        decoy.isOn = false
        keeper.choose(.standard)
        #expect(keeper.visibleLand.count == 1 && keeper.offersDelete, "off keeps the maps until they are deleted")
        #expect(keeper.deleteMaps() && keeper.land.isEmpty && keeper.regions.isEmpty && shelf.isEmpty)

        let held = MapStoreHeldHost(try map.hosted()), other = freshMapShelf(), late = try self.keeper(map, held, shelf: other, decoy: decoy)
        late.want([corvallis])
        let task = late.task
        await held.waitUntilAsked()
        decoy.isOn = true
        await held.open()
        await task?.value
        #expect(late.land.isEmpty && other.isEmpty)
    }

    /// A land file that will not come rests alone: its region is here, and the next region still comes at once.
    @Test func aBadLandFileHoldsNoRegionBack() async throws {
        let map = try edition(), land = try names([oregonLand, alpsLand], in: map)
        var files = try map.hosted()
        for name in land { files[name]?[20] ^= 1 }
        let host = MapStoreTestHost(files), keeper = try keeper(map, host)
        keeper.want([corvallis])
        await keeper.task?.value
        #expect(keeper.regions.map(\.square) == [oregon] && keeper.land.isEmpty)
        let tries = asked(host).filter(land.contains).count
        keeper.want([corvallis])
        #expect(keeper.task == nil, "the land file rests")
        keeper.want([zurich])
        await keeper.task?.value
        #expect(Set(keeper.regions.map(\.square)) == [oregon, alps])
        #expect(asked(host).filter(land.contains).count == tries, "and is not asked for with the next region")
        keeper.want([corvallis], now: Date().addingTimeInterval(MapStoreKeeper.restAfterFailure + 60))
        await keeper.task?.value
        #expect(asked(host).filter(land.contains).count > tries)
    }

    /// A file that opens but is no land file, or is another square's, is not kept.
    @Test func whatDoesNotReadIsNotKept() async throws {
        let map = MapStoreTestEdition(squares: [(oregonLand, try landFile(alpsLand)), (alpsLand, Data([1, 2, 3]))])
        let shelf = freshMapShelf(), keeper = try keeper(map, MapStoreTestHost(try map.hosted()), shelf: shelf)
        keeper.want([corvallis, zurich])
        await keeper.task?.value
        #expect(keeper.land.isEmpty && shelf.isEmpty)
    }

    /// More land files than one fetch may ask for come in several, all in one run.
    @Test func manyLandFilesComeInSeveralFetches() async throws {
        let squares = (0..<60).map { MapStoreSquare(layer: .land, south: $0 / 10 * 10, west: $0 % 10 * 10, side: 10) }
        let map = MapStoreTestEdition(squares: try squares.map { ($0, try landFile($0)) })
        let host = MapStoreTestHost(try map.hosted()), keeper = try keeper(map, host)
        keeper.want(squares.map { GeoPoint(Double($0.south) / 2 + 1, Double($0.west) / 2 + 1) })
        await keeper.task?.value
        #expect(host.requests.count > MapStoreClient.maxFilesPerFetch && keeper.land.count == squares.count)
    }
}

/// The files, and the square a point is in.
struct MapStoreShelfTests {
    /// A name says nothing, the folder stays out of backups, and what is read is what was kept.
    @Test func namesSayNothingAndNothingIsBackedUp() throws {
        let shelf = freshMapShelf(), region = MapStoreShelf.Region(square: oregon, data: try mapStoreRegionFile())
        #expect(shelf.isEmpty && shelf.regions().isEmpty)
        #expect(shelf.keep(region, visit: shelf.visit))
        #expect(shelf.keep(.init(square: alps, data: Data([1, 2])), visit: shelf.visit))
        let names = try FileManager.default.contentsOfDirectory(atPath: shelf.folder.path)
        #expect(names.count == 2 && names.allSatisfy { UUID(uuidString: $0) != nil })
        #expect(try shelf.folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(shelf.regions().contains(region))
        #expect(shelf.remove() && shelf.isEmpty)
    }

    @Test func aFileThatIsNoRegionIsRemoved() throws {
        let shelf = freshMapShelf()
        shelf.keep(.init(square: oregon, data: Data([7])), visit: shelf.visit)
        let stray = shelf.folder.appendingPathComponent("stray")
        try Data("not a region".utf8).write(to: stray)
        #expect(shelf.regions().count == 1)
        #expect(!FileManager.default.fileExists(atPath: stray.path))
    }

    /// A write that started before a delete, or before downloads went off, leaves nothing.
    @Test func aLateWriteIsRefused() throws {
        let shelf = freshMapShelf(), region = MapStoreShelf.Region(square: oregon, data: Data([7])), visit = shelf.visit
        #expect(shelf.remove())
        #expect(!shelf.keep(region, visit: visit))
        let next = shelf.visit
        shelf.refuseLateWrites()
        #expect(!shelf.keep(region, visit: next) && shelf.isEmpty)
    }

    /// The limit is a layer's own: a shelf full of regions still takes a land file, and no other region.
    @Test func aFullLayerLeavesRoomForTheOther() throws {
        let shelf = freshMapShelf()
        try FileManager.default.createDirectory(at: shelf.folder, withIntermediateDirectories: true)
        for number in 0..<MapStoreShelf.maxRegions {
            let square = MapStoreSquare(layer: .world, south: number / 72 * 10, west: number % 72 * 10 - 360, side: 10)
            try MapStoreShelf.bytes(of: .init(square: square, data: Data([1]))).write(to: shelf.folder.appendingPathComponent(UUID().uuidString))
        }
        let next = MapStoreSquare(layer: .world, south: -180, west: 0, side: 10)
        #expect(!shelf.keep(.init(square: next, data: Data([7])), visit: shelf.visit))
        #expect(shelf.keep(.init(square: MapStoreSquare(layer: .land, south: -180, west: 0, side: 10), data: Data([7])), visit: shelf.visit))
        #expect(shelf.keep(.init(square: MapStoreSquare(layer: .world, south: 0, west: -360, side: 10), data: Data([7])), visit: shelf.visit),
                "one already here is replaced")
        #expect(shelf.regions().count == MapStoreShelf.maxRegions + 1)
    }

    @Test func aSquareFromAPointAtTheEdges() {
        let cases: [(GeoPoint, Int, Int)] = [
            (corvallis, 80, -250), (GeoPoint(45, -120), 90, -240), (GeoPoint(-0.1, -0.1), -10, -10), (GeoPoint(0, 0), 0, 0),
            (GeoPoint(90, 180), 170, -360), (GeoPoint(-90, -180), -180, -360), (GeoPoint(10, 179.9), 20, 350)
        ]
        for (point, south, west) in cases {
            #expect(MapStoreSquare.world(containing: point) == MapStoreSquare(layer: .world, south: south, west: west, side: 10),
                    "\(point)")
            #expect(MapStoreSquare.land(containing: point) == MapStoreSquare(layer: .land, south: south, west: west, side: 10), "\(point)")
        }
    }

    @Test func aheadIsAHundredKilometresAlongTheCourse() {
        for course in [0.0, 90, 200] {
            let ahead = MapStoreKeeper.ahead(of: corvallis, course: course)
            #expect(abs(corvallis.distance(to: ahead) - 100_000) < 1_500, "\(course)")
        }
        #expect(MapStoreKeeper.ahead(of: corvallis, course: 90).longitude > corvallis.longitude)
        #expect(MapStoreKeeper.ahead(of: corvallis, course: 180).latitude < corvallis.latitude)
    }
}

/// Where regions are asked for, and what the maps are handed.
@MainActor
struct MapRegionChoiceTests {
    private static let now = Date(timeIntervalSince1970: 1_798_000_000)

    private func flight(_ to: String, inHours hours: Double) throws -> PassportFlight {
        try #require(PassportFlight(from: "PDX", to: to, departure: Self.now.addingTimeInterval(hours * 3600), sources: .fernlet))
    }

    /// Flights to come and one just landed, and the trip first; never a history read from a file.
    @Test func arrivalsAreThoseStillToComeOrJustLanded() throws {
        var book = PassportBook()
        book.addFlights([try flight("NRT", inHours: -24 * 200), try flight("DEN", inHours: -20)])
        book.setUpcomingFlights([try flight("ZRH", inHours: 72), try flight("LHR", inHours: 30), try flight("OSL", inHours: -24 * 9)])
        #expect(FernletStore.worldMapArrivals(in: book, trip: nil, now: Self.now) == ["DEN", "LHR", "ZRH"])
        #expect(FernletStore.worldMapArrivals(in: book, trip: .airport("ZRH"), now: Self.now) == ["ZRH", "DEN", "LHR"])
        #expect(FernletStore.worldMapArrivals(in: PassportBook(), trip: nil, now: Self.now).isEmpty)
    }

    private func storeWithMaps(shelf: MapStoreShelf = freshMapShelf()) throws -> (store: FernletStore, host: MapStoreTestHost, shelf: MapStoreShelf) {
        let map = MapStoreTestEdition(squares: [(oregon, try mapStoreRegionFile()), (alps, try mapStoreRegionFile(kilometres: 20))])
        let (store, _, _) = makeTestStoreWithRepositories(sensitiveVisibilityDefaults: uniqueSensitiveVisibilityDefaults())
        let host = MapStoreTestHost(try map.hosted())
        store.worldMaps = MapStoreKeeper(shelf: shelf, source: MapEditionTestSource(here: map.file, newest: map.file), transport: host, pace: MapStorePace(),
                                         defaults: try freshMapDefaults(), isDecoy: { [weak store] in store?.duressSessionActive ?? true })
        return (store, host, shelf)
    }

    /// Saving a home asks for its region, which the drawn maps then read; a decoy's maps have none.
    @Test func aHomeBringsItsRegionAndADecoyHidesIt() async throws {
        let (store, host, _) = try storeWithMaps()
        let home = HomePlace(kind: .home, label: "Home", point: corvallis)
        #expect(store.saveWorldHome(home))
        #expect(store.worldMaps.task == nil && host.requests.isEmpty, "not answered yet")
        store.worldMaps.choose(.download)
        store.wantWorldMaps()
        await store.worldMaps.task?.value
        #expect(store.worldFog.atlas.mapRegions.map(\.square) == [oregon])
        #expect(WorldViewContent.live(store: store).rivers.count == 1)
        let change = store.worldFog.atlas.mapRegionsChange
        store.duressSessionActive = true
        #expect(store.worldFog.atlas.mapRegions.isEmpty && store.worldFog.atlas.mapRegionsChange > change)
        #expect(WorldViewContent.live(store: store).rivers.isEmpty)
        #expect(store.worldMapPoints().isEmpty)
        store.duressSessionActive = false
        #expect(store.worldFog.atlas.mapRegions.count == 1)
    }

    /// A home brings its land file as well where heights are on: the maps' heights are finer there, a decoy has the
    /// app's own alone, and Delete map history takes the file.
    @Test func aHomeBringsItsHeightsAndADecoyHidesThem() async throws {
        let map = MapStoreTestEdition(squares: [(oregon, try mapStoreRegionFile()), (oregonLand, try landFile(oregonLand, number: 123))])
        let (store, _, _) = makeTestStoreWithRepositories(sensitiveVisibilityDefaults: uniqueSensitiveVisibilityDefaults())
        let shelf = freshMapShelf(), inOregon = GeoPoint(44.5, -124.5)
        store.worldMaps = MapStoreKeeper(shelf: shelf, source: MapEditionTestSource(here: map.file, newest: map.file), transport: MapStoreTestHost(try map.hosted()),
                                         pace: MapStorePace(), defaults: try freshMapDefaults(), bringsLand: true, isDecoy: { [weak store] in store?.duressSessionActive ?? true })
        store.worldFog.atlas.openHeights = { nil }
        #expect(store.worldFog.atlas.heightField == nil)
        store.worldMaps.choose(.download)
        #expect(store.saveWorldHome(HomePlace(kind: .home, label: "Home", point: corvallis)))
        await store.worldMaps.task?.value
        #expect(store.worldFog.atlas.heightField?.height(at: inOregon) == 1_230)
        store.duressSessionActive = true
        #expect(store.worldFog.atlas.mapLand.isEmpty && store.worldFog.atlas.heightField == nil)
        store.duressSessionActive = false
        #expect(store.worldFog.atlas.heightField?.hasFine(at: inOregon) == true)
        #expect(store.deleteWorldMapHistory() && shelf.isEmpty && store.worldFog.atlas.heightField == nil)
    }

    /// No land file ships in the app (the three for Georgia, bundled for a field trial, went when land files could be
    /// downloaded): with nothing downloaded the maps are handed none, so there are no fine heights, peaks or parks there,
    /// and nothing of the kind is in the app's bundle.
    @Test func withNothingDownloadedThereAreNoLandHeights() async throws {
        let (store, _, _) = makeTestStoreWithRepositories(sensitiveVisibilityDefaults: uniqueSensitiveVisibilityDefaults())
        let atlas = store.worldFog.atlas, bloodMountain = GeoPoint(34.7399, -83.9369)
        await store.worldMaps.loadIfNeeded()
        #expect(store.worldMaps.visibleLand.isEmpty && atlas.mapLand.isEmpty && WorldViewLandFiles.live(atlas) == nil)
        #expect(atlas.heightField?.hasFine(at: bloodMountain) != true)
        #expect(WorldPeakSource.live(atlas) == nil)
        let packs = Bundle.main.urls(forResourcesWithExtension: "pack", subdirectory: nil) ?? []
        #expect(!packs.contains { $0.lastPathComponent.hasPrefix("TrialLand") }, "\(packs.map(\.lastPathComponent))")
    }

    /// Delete map history takes the downloaded maps too, keeps the answer, and brings nothing back for a deleted home; a
    /// home saved afterwards brings its region again. Nothing real goes in a decoy.
    @Test func deleteMapHistoryTakesTheMapsAndAsksForNoneOfThem() async throws {
        let (store, host, shelf) = try storeWithMaps()
        let home = HomePlace(kind: .home, label: "Home", point: corvallis)
        store.worldMaps.choose(.download)
        #expect(store.saveWorldHome(home))
        await store.worldMaps.task?.value
        store.duressSessionActive = true
        #expect(store.deleteWorldMapHistory())
        store.duressSessionActive = false
        #expect(!shelf.isEmpty && store.worldMaps.regions.count == 1, "a decoy deleted real maps")
        let requests = host.requests.count
        #expect(store.deleteWorldMapHistory())
        #expect(shelf.isEmpty && store.worldMaps.regions.isEmpty && store.worldFog.atlas.mapRegions.isEmpty)
        #expect(store.worldMaps.choice == .download)
        store.reloadWorldHomes()
        store.wantWorldMaps()
        await store.worldMaps.task?.value
        #expect(shelf.isEmpty && host.requests.count == requests, "a deleted home's region came back")
        #expect(store.saveWorldHome(home))
        await store.worldMaps.task?.value
        #expect(store.worldMaps.regions.map(\.square) == [oregon])
    }

    /// Maps that can't be deleted make Delete map history say it failed, and stay on the map.
    @Test func deleteMapHistorySaysWhenTheMapsStay() async throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent("maps-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let shelf = MapStoreShelf(folder: parent.appendingPathComponent("kept", isDirectory: true))
        let (store, _, _) = try storeWithMaps(shelf: shelf)
        store.worldMaps.choose(.download)
        store.worldMaps.want([corvallis])
        await store.worldMaps.task?.value
        for folder in [shelf.folder, parent] {
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        }
        #expect(!store.deleteWorldMapHistory())
        #expect(store.worldMaps.regions.count == 1)
        for folder in [parent, shelf.folder] {
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        }
        #expect(store.deleteWorldMapHistory() && shelf.isEmpty)
    }

    /// The map's screens never name the keeper, so moving or zooming a map can ask for nothing.
    @Test func noMapScreenAsksForARegion() throws {
        var asking: Set<String> = []
        let files = try #require(FileManager.default.enumerator(at: RepoRoot.url("App/Fernlet"), includingPropertiesForKeys: nil))
        for case let file as URL in files where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            let code = text.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            guard code.contains(where: { $0.contains("wantWorldMaps") || $0.contains("worldMaps.want") || $0.contains("wantAhead(")
                || $0.contains("topo.want(") })
            else { continue }
            asking.insert(file.lastPathComponent)
        }
        #expect(asking == ["FernletStore.swift", "FernletStore+MapRegions.swift", "FernletStore+Watch.swift", "FernletStore+WatchTopo.swift", "FernletStore+WorldHomes.swift",
                           "FernletStore+WorldPlaces.swift", "FernletStore+WorldTrip.swift", "HomeMapSettingsView.swift",
                           "MapStoreKeeper.swift", "OfflineMapsPage.swift"])
    }

    /// The pack's manifest and the app name the same pack and folder, it is on demand, and the key's file is not in git.
    @Test func theEditionPackIsOnDemandAndItsFileIgnored() throws {
        let data = try Data(contentsOf: RepoRoot.url("MapEditionPack/Manifest.json"))
        let manifest = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(manifest["assetPackID"] as? String == AppleHostedMapEdition.packID)
        #expect((manifest["fileSelectors"] as? [[String: String]]) == [["directory": AppleHostedMapEdition.folderPath]])
        #expect((manifest["downloadPolicy"] as? [String: Any])?.keys.sorted() == ["onDemand"])
        let ignored = try String(contentsOf: RepoRoot.url(".gitignore"), encoding: .utf8)
        #expect(ignored.contains("MapEditionPack/Maps/") && ignored.contains("edition*.bin"))
    }

    /// Without heights the app reads the list it always read; with them, as it ships, the second, or the first from a pack
    /// that has no other.
    @Test func whichListIsRead() throws {
        #expect(AppleHostedMapEdition(bringsLand: false).fileNames == ["edition-v1.bin"])
        #expect(AppleHostedMapEdition().fileNames == ["edition-v2.bin", "edition-v1.bin"], "as it ships")
        let names = AppleHostedMapEdition(bringsLand: true).fileNames
        #expect(names == ["edition-v2.bin", "edition-v1.bin"])
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("maps-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(AppleHostedMapEdition.edition(in: folder, named: names) == nil)
        try Data([1]).write(to: folder.appendingPathComponent("edition-v1.bin"))
        #expect(AppleHostedMapEdition.edition(in: folder, named: names) == Data([1]))
        try Data([2]).write(to: folder.appendingPathComponent("edition-v2.bin"))
        #expect(AppleHostedMapEdition.edition(in: folder, named: names) == Data([2]))
        #expect(AppleHostedMapEdition.edition(in: folder, named: ["edition-v1.bin"]) == Data([1]))
    }
}

/// Setup's "Download better maps?" as the eating step's second page.
@MainActor
struct OnboardingMapsChoiceTests {
    private func modelAtDiet() throws -> (OnboardingCoordinatorModel, FernletStore, UserDefaults) {
        let (store, _, _) = makeTestStoreWithRepositories(sensitiveVisibilityDefaults: uniqueSensitiveVisibilityDefaults())
        let defaults = try freshMapDefaults()
        store.worldMaps = MapStoreKeeper(shelf: freshMapShelf(), source: MapEditionTestSource(), transport: MapStoreTestHost([:]), pace: MapStorePace(),
                                         defaults: defaults, isDecoy: { false })
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let marker = OnboardingCompletionMarker(url: folder.appendingPathComponent(OnboardingCompletionMarker.fileName))
        let model = OnboardingCoordinatorModel(store: store, defaults: defaults, marker: marker, onComplete: {})
        for _ in OnboardingCoordinatorModel.Step.allCases where model.step != .dietaryPattern { model.advance() }
        return (model, store, defaults)
    }

    @Test func setupStillCountsEightSteps() throws {
        let (model, _, _) = try modelAtDiet()
        #expect(OnboardingCoordinatorModel.Step.allCases.count == 8)
        model.dietChosen()
        #expect(model.isShowingMapsChoice && model.step == .dietaryPattern && model.mapsDraft == nil)
        model.currentBackAction?()
        #expect(!model.isShowingMapsChoice && model.step == .dietaryPattern, "Back returns to the eating choices")
    }

    @Test(arguments: [MapsChoice.download, .standard]) func theAnswerIsDraftUntilSetupFinishes(_ answer: MapsChoice) throws {
        let (model, store, defaults) = try modelAtDiet()
        model.dietChosen()
        model.answerMaps(answer)
        #expect(model.step == .permissions && !model.isShowingMapsChoice)
        #expect(store.worldMaps.choice == .notAsked && WorldMapPreferences.mapsChoice(in: defaults) == .notAsked)
        model.complete()
        #expect(store.worldMaps.choice == answer && WorldMapPreferences.mapsChoice(in: defaults) == answer)
    }

    /// The owner's words, letter for letter, and never a claim that nobody can know.
    @Test func theWordsAreTheOwners() {
        #expect(String(localized: MapsCopy.question) == "Download better maps?")
        #expect(String(localized: MapsCopy.what)
                == "Fernlet can download detailed map regions, such as rivers and trails, as you need them.")
        #expect(String(localized: MapsCopy.privacy)
                == "Files are encrypted and have meaningless names. Our host, Cloudflare, sees your internet address but isn't told which area you downloaded.")
        #expect(String(localized: MapsCopy.download) == "Download maps" && String(localized: MapsCopy.standard) == "Use standard maps")
    }
}
