import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// In the sample edition's Colorado square, 38 N 108 W, with no neighbour within 10 km.
private let colorado = GeoPoint(38.5, -107.5)
/// In the sample edition's Peru square, 3 S 72 W, about 2 km from the one to its east.
private let peru = GeoPoint(-2.5, -71.02)
private let coloradoTopo = MapStoreSquare.topo(south: 38, west: -108)
private let peruTopo: Set<MapStoreSquare> = [.topo(south: -3, west: -72), .topo(south: -3, west: -71)]

/// The watch's topographic squares: who may ask, for which places, what is kept, and that nothing here holds a World
/// region back. The edition and its files are the build script's made-up sample.
@MainActor
struct MapStoreTopoKeeperTests {
    /// The keeper and everything round it that a test looks at.
    @MainActor private struct Bench {
        let keeper: MapStoreKeeper
        let host: MapStoreTestHost
        let apple: MapEditionTestSource
        let shelf: MapStoreShelf
        let watch = MapStoreTestFlag()
        let decoy = MapStoreTestFlag()

        /// The World map's edition is `world`, or none. `edition` and `files` stand in for the sample's own.
        init(isOn: Bool = true, choice: MapsChoice = .download, edition: Data? = nil, files: [String: Data]? = nil,
                        world: MapStoreTestEdition? = nil, shelf: MapStoreShelf = freshMapShelf(), transport: (any MapStoreTransporting)? = nil) throws {
            let sample = try MapStoreTopoSample.read(), list = edition ?? sample.edition
            host = MapStoreTestHost(try (files ?? sample.files).merging(world?.hosted() ?? [:]) { first, _ in first })
            apple = MapEditionTestSource(here: list, newest: list)
            self.shelf = shelf
            let watch = watch, decoy = decoy
            watch.isOn = true
            keeper = MapStoreKeeper(shelf: shelf, source: MapEditionTestSource(here: world?.file, newest: world?.file), transport: transport ?? host,
                                    pace: MapStorePace(clock: MapStoreTestClock().clock), defaults: try freshMapDefaults(), bringsLand: false,
                                    topoSource: apple, bringsTopo: isOn, hasWatchApp: { watch.isOn }, isDecoy: { decoy.isOn })
            keeper.choose(choice)
        }

        /// Asks for `points` and waits for all of it.
        func bring(_ points: [GeoPoint], now: Date = Date()) async {
            keeper.want(points, now: now)
            await keeper.task?.value
            await keeper.topo.task?.value
        }

        var kept: Set<MapStoreSquare> { Set(shelf.regions(of: [.topo]).map(\.square)) }
        var asked: [String] { host.requests.compactMap { $0.url?.lastPathComponent } }
    }

    /// The host's names of the files `squares` lie in.
    private func names(_ squares: Set<MapStoreSquare>) throws -> Set<String> {
        let edition = try MapStoreTopoEdition(data: MapStoreTopoSample.read().edition)
        return Set(try squares.flatMap { edition.fileNames(of: try #require(edition.place(of: $0))) })
    }

    // MARK: Who may ask

    /// The switch, the answer, the watch app and the decoy: with any one of them wrong, neither Apple nor the host is asked.
    @Test func nothingIsAskedForUnlessEverythingHolds() async throws {
        let all = try Bench()
        await all.bring([colorado])
        #expect(all.kept == [coloradoTopo] && all.apple.asked == 1)

        let off = try Bench(isOn: false), unanswered = try Bench(choice: .notAsked), standard = try Bench(choice: .standard)
        let noWatch = try Bench(), decoy = try Bench()
        noWatch.watch.isOn = false
        decoy.decoy.isOn = true
        for (label, bench) in [("switch off", off), ("not answered", unanswered), ("standard maps", standard), ("no watch app", noWatch), ("decoy", decoy)] {
            await bench.bring([colorado])
            #expect(bench.apple.asked == 0 && bench.host.requests.isEmpty && bench.shelf.isEmpty, "\(label)")
        }
        noWatch.watch.isOn = true
        await noWatch.bring([colorado])
        #expect(noWatch.kept == [coloradoTopo], "the watch app was installed")
    }

    /// The switch is on in shipping builds since 2027-01-01. A keeper made with it off, as every shipping build was
    /// before, reads the switch by itself, asks for nothing, and does not open a square already here.
    @Test func aBuildWithTheSwitchOffAsksForNothing() async throws {
        #expect(WatchTopoFeature.isOnInShippingBuilds && WatchTopoFeature.isOn)
        WatchTopoFeature.$testOverride.withValue(false) { #expect(!WatchTopoFeature.isOn) }
        let bench = try Bench(), apple = MapEditionTestSource(here: try MapStoreTopoSample.read().edition)
        await bench.bring([colorado])
        let shelf = bench.shelf, host = bench.host, defaults = try freshMapDefaults()
        let off = WatchTopoFeature.$testOverride.withValue(false) {
            MapStoreKeeper(shelf: shelf, source: MapEditionTestSource(), transport: host, pace: MapStorePace(),
                           defaults: defaults, topoSource: apple, hasWatchApp: { true }, isDecoy: { false })
        }
        off.choose(.download)
        off.want([peru])
        #expect(off.topo.task == nil && apple.asked == 0)
        #expect(await off.topo.square(coloradoTopo) == nil)
        #expect(off.offersDelete && off.deleteMaps() && bench.shelf.isEmpty)
    }

    // MARK: For which places

    /// The square a place is in, its neighbours within 10 km, and only the files they lie in, a shared one once.
    @Test func aPlaceBringsItsSquareAndTheNearNeighbours() async throws {
        let bench = try Bench()
        await bench.bring([peru])
        #expect(bench.kept == peruTopo)
        #expect(Set(bench.asked) == (try names(peruTopo)) && bench.asked.count == Set(bench.asked).count)
        let square = try #require(await bench.keeper.topo.square(.topo(containing: peru)))
        #expect(square.south == -3 && square.west == -72)
        #expect(await bench.keeper.topo.square(coloradoTopo) == nil, "not here")
        let count = bench.asked.count
        await bench.bring([peru])
        #expect(bench.asked.count == count && bench.keeper.topo.task == nil)
        let next = try Bench(shelf: bench.shelf)
        await next.bring([peru])
        #expect(next.host.requests.isEmpty, "nor by the next launch")
    }

    /// A drive asks for the square 100 km ahead as well.
    @Test func aDriveBringsTheSquareAhead() async throws {
        let bench = try Bench()
        bench.keeper.wantAhead(of: colorado.offset(east: -100_000, north: 0), course: 90)
        await bench.keeper.topo.task?.value
        #expect(bench.kept == [coloradoTopo])
    }

    /// Where the edition has no map, the host is not asked.
    @Test func aPlaceWithoutAMapAsksTheHostForNothing() async throws {
        let bench = try Bench()
        await bench.bring([GeoPoint(0.5, 0.5)])
        #expect(bench.host.requests.isEmpty && bench.shelf.isEmpty)
        bench.keeper.want([GeoPoint(0.5, 0.5)])
        #expect(bench.keeper.topo.task == nil)
    }

    @Test func whichSquaresLieWithinTenKilometres() {
        let near = { (point: GeoPoint) in MapStoreSquare.topo(within: MapStoreTopoKeeper.neighbourMetres, of: point) }
        let square = { (south: Int, west: Int) in MapStoreSquare(layer: .topo, south: south * 2, west: west * 2, side: 2) }
        #expect(near(GeoPoint(38.5, -107.5)) == [square(38, -108)])
        #expect(near(GeoPoint(38.95, -107.5)) == [square(38, -108), square(39, -108)])
        #expect(near(GeoPoint(38.95, -107.05)) == [square(38, -108), square(39, -108), square(38, -107), square(39, -107)])
        // Each edge is 8.9 km away, the corner 12.5: the square across it is too far.
        #expect(near(GeoPoint(0.92, 0.92)) == [square(0, 0), square(1, 0), square(0, 1)])
        #expect(near(GeoPoint(10.5, 179.99)) == [square(10, 179), square(10, -180)], "over 180 degrees")
        #expect(near(GeoPoint(0, 0)) == [square(0, 0), square(-1, 0), square(0, -1), square(-1, -1)])
        for pole in [90.0, -90, 89.95, -89.95] {
            let squares = near(GeoPoint(pole, 20))
            #expect((1...14).contains(squares.count) && squares.allSatisfy { (-180...178).contains($0.south) && (-360..<360).contains($0.west) })
        }
    }

    // MARK: What is refused

    /// A file sealed with the right key, whose square is not the one the edition's checksum names, is not kept.
    @Test func aSquareThatFailsItsChecksumIsNotKept() async throws {
        let sample = try MapStoreTopoSample.read(), row = 146
        #expect(sample.edition[row] == 38, "the sample's first square is Colorado's")
        let bench = try Bench(edition: MapStoreTopoTestList.changed(sample.edition, at: row + 8, to: Data(repeating: 9, count: 16)))
        await bench.bring([colorado])
        #expect(Set(bench.asked) == (try names([coloradoTopo])) && bench.shelf.isEmpty)
        bench.keeper.want([colorado])
        #expect(bench.keeper.topo.task == nil, "it rests")
    }

    /// A square the shelf holds is fetched again once the edition's checksum for it is another, and takes the old one's place.
    @Test func aStaleSquareIsReplaced() async throws {
        let shelf = freshMapShelf()
        shelf.keep(.init(square: coloradoTopo, data: Data([1, 2, 3])), visit: shelf.visit)
        let bench = try Bench(shelf: shelf)
        #expect(await bench.keeper.topo.square(coloradoTopo) == nil, "what does not read is not opened")
        await bench.bring([colorado])
        #expect(shelf.regions().count == 1)
        #expect(await bench.keeper.topo.square(coloradoTopo) != nil)
    }

    /// A 404 asks Apple for the newest edition once more, never in a loop.
    @Test func aRetiredEditionAsksAppleOnce() async throws {
        let bench = try Bench(files: [:])
        await bench.bring([colorado])
        #expect(bench.apple.asked == 2 && bench.shelf.isEmpty)
        let count = bench.asked.count
        await bench.bring([colorado])
        #expect(bench.asked.count == count, "a failed fetch rests first")
        await bench.bring([colorado], now: Date().addingTimeInterval(MapStoreKeeper.restAfterFailure + 60))
        #expect(bench.asked.count > count)
    }

    /// A full shelf downloads no new square, and still renews one it has.
    @Test func aFullShelfDownloadsNothingNew() async throws {
        let shelf = freshMapShelf()
        try FileManager.default.createDirectory(at: shelf.folder, withIntermediateDirectories: true)
        for number in 0..<MapStoreShelf.maxRegions {
            let square = number == 0 ? coloradoTopo : MapStoreSquare.topo(south: 60 + number / 100, west: number % 100)
            try MapStoreShelf.bytes(of: .init(square: square, data: Data([1]))).write(to: shelf.folder.appendingPathComponent(UUID().uuidString))
        }
        let bench = try Bench(shelf: shelf)
        await bench.bring([peru, colorado])
        #expect(Set(bench.asked) == (try names([coloradoTopo])))
    }

    // MARK: Beside the World's regions

    /// A World region round `colorado`, for an edition of its own.
    private func world() throws -> (map: MapStoreTestEdition, square: MapStoreSquare, names: Set<String>) {
        let square = MapStoreSquare.world(containing: colorado), map = MapStoreTestEdition(squares: [(square, try mapStoreRegionFile())])
        return (map, square, Set(try map.hosted().keys))
    }

    /// Topographic files that will not come leave the regions alone: the World's come first, at once, and later ones too.
    @Test func aFailingSquareHoldsNoRegionBack() async throws {
        let world = try world(), squares = try names(peruTopo.union([coloradoTopo]))
        var files = try MapStoreTopoSample.read().files
        for name in squares { files[name]?[20] ^= 1 }
        let bench = try Bench(files: files, world: world.map)
        await bench.bring([peru])
        #expect(bench.keeper.regions.isEmpty && bench.shelf.isEmpty && !squares.isDisjoint(with: bench.asked))
        let before = bench.asked.count
        await bench.bring([colorado])
        #expect(bench.keeper.regions.map(\.square) == [world.square])
        #expect(Set(bench.asked.dropFirst(before)) == world.names, "the topographic squares rest; the region does not")
    }

    /// And the other way round: no World edition at all still brings the topographic squares.
    @Test func aFailingRegionHoldsNoSquareBack() async throws {
        let bench = try Bench()
        await bench.bring([colorado])
        #expect(bench.keeper.regions.isEmpty && bench.kept == [coloradoTopo])
    }

    /// The region's files are asked for before the topographic ones, and those squares are not among the maps' regions.
    @Test func theRegionComesFirst() async throws {
        let world = try world(), bench = try Bench(world: world.map)
        await bench.bring([colorado])
        let order = bench.asked
        #expect(Set(order.prefix(world.names.count)) == world.names)
        #expect(Set(order.dropFirst(world.names.count)) == (try names([coloradoTopo])))
        #expect(bench.keeper.regions.count == 1 && bench.shelf.regions().count == 2)
    }

    // MARK: Hiding and deleting

    /// A decoy opens none, and they are back when it ends. Off keeps them until the person deletes them.
    @Test func squaresHideAndGoWithTheRegions() async throws {
        let bench = try Bench()
        await bench.bring([colorado])
        bench.decoy.isOn = true
        #expect(await bench.keeper.topo.square(coloradoTopo) == nil)
        #expect(!bench.keeper.offersDelete)
        bench.decoy.isOn = false
        bench.watch.isOn = false
        bench.keeper.choose(.standard)
        #expect(await bench.keeper.topo.square(coloradoTopo) != nil)
        #expect(bench.keeper.offersDelete, "topographic squares alone are maps to delete")
        #expect(bench.keeper.deleteMaps() && bench.shelf.isEmpty)
        bench.watch.isOn = true
        bench.keeper.choose(.download)
        await bench.bring([colorado])
        #expect(bench.kept == [coloradoTopo], "a deleted square may be asked for again")
        #expect(bench.keeper.forgetEverything() && bench.shelf.isEmpty)
    }

    /// Everything that ends a download under way: nothing it still brings is kept.
    enum Ending: CaseIterable { case decoy, watchAppRemoved, downloadsOff, mapsDeleted, everythingDeleted }

    @Test(arguments: Ending.allCases) func whatEndsADownloadKeepsNothingOfIt(_ ending: Ending) async throws {
        let held = MapStoreHeldHost(try MapStoreTopoSample.read().files), bench = try Bench(transport: held)
        bench.keeper.want([colorado])
        let task = try #require(bench.keeper.topo.task)
        await held.waitUntilAsked()
        switch ending {
        case .decoy: bench.decoy.isOn = true
        case .watchAppRemoved: bench.watch.isOn = false
        case .downloadsOff: bench.keeper.choose(.standard)
        case .mapsDeleted: #expect(bench.keeper.deleteMaps())
        case .everythingDeleted: #expect(bench.keeper.forgetEverything())
        }
        await held.open()
        await task.value
        #expect(bench.shelf.isEmpty && bench.keeper.topo.task == nil)
    }

    // MARK: The store and the pack

    /// The store hands over a saved home once the watch has Fernlet; Delete map history takes the square, and a decoy's
    /// takes nothing.
    @Test func aHomeBringsItsSquareAndDeleteMapHistoryTakesIt() async throws {
        let (store, _, _) = makeTestStoreWithRepositories(sensitiveVisibilityDefaults: uniqueSensitiveVisibilityDefaults())
        let sample = try MapStoreTopoSample.read(), shelf = freshMapShelf(), watch = WatchPhoneLinkTests.FakeWatch()
        watch.hasCounterpart = false
        store.startWatchLink(over: watch)
        store.worldMaps = MapStoreKeeper(shelf: shelf, source: MapEditionTestSource(), transport: MapStoreTestHost(sample.files), pace: MapStorePace(),
                                         defaults: try freshMapDefaults(), topoSource: MapEditionTestSource(newest: sample.edition), bringsTopo: true,
                                         hasWatchApp: { [weak store] in store?.watchLink.transport?.hasCounterpart == true },
                                         isDecoy: { [weak store] in store?.duressSessionActive ?? true })
        store.worldMaps.choose(.download)
        #expect(store.saveWorldHome(HomePlace(kind: .home, label: "Home", point: colorado)))
        #expect(store.worldMaps.topo.task == nil, "no watch app")
        watch.hasCounterpart = true
        WatchTopoFeature.$testOverride.withValue(false) { watch.onChange?() }
        #expect(store.worldMaps.topo.task == nil, "a build with the switch off does not ask again")
        WatchTopoFeature.$testOverride.withValue(true) { watch.onChange?() }
        await store.worldMaps.topo.task?.value
        #expect(shelf.region(for: coloradoTopo) != nil)
        store.duressSessionActive = true
        #expect(store.deleteWorldMapHistory() && !shelf.isEmpty, "a decoy deleted real maps")
        store.duressSessionActive = false
        #expect(store.deleteWorldMapHistory() && shelf.isEmpty)
    }

    /// The pack's manifest and the app name the same pack and folder, neither is the World's, it is on demand, and the
    /// key's file is not in git.
    @Test func theTopoPackIsItsOwnAndItsFileIgnored() throws {
        #expect(AppleHostedTopoEdition.packID == "topo-edition" && AppleHostedTopoEdition.fileName == "edition-topo-v1.bin")
        #expect(AppleHostedTopoEdition.packID != AppleHostedMapEdition.packID && AppleHostedTopoEdition.folderPath != AppleHostedMapEdition.folderPath)
        let data = try Data(contentsOf: RepoRoot.url("TopoEditionPack/Manifest.json"))
        let manifest = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(manifest["assetPackID"] as? String == AppleHostedTopoEdition.packID)
        #expect((manifest["fileSelectors"] as? [[String: String]]) == [["directory": AppleHostedTopoEdition.folderPath]])
        #expect((manifest["downloadPolicy"] as? [String: Any])?.keys.sorted() == ["onDemand"])
        let ignored = try String(contentsOf: RepoRoot.url(".gitignore"), encoding: .utf8)
        #expect(ignored.contains("TopoEditionPack/TopoMaps/") && ignored.contains("TopoEditionPack/*.aar") && ignored.contains("edition*.bin"))
    }
}
