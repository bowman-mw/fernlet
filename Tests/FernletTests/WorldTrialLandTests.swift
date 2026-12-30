import FernletFoundation
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// The three land files for Georgia bundled for the field trial of 2026-12-30: the files themselves, that the maps have
/// them from launch with nothing downloaded, that a decoy has none, and that a downloaded file takes its square's place.
/// This suite goes with `WorldTrialLand`.
@MainActor
struct WorldTrialLandTests {
    /// One bundled file as it left the builder.
    private struct Pinned {
        let resource: String
        let bytes: Int
        let sha256: String
        /// What `build_land_region.py --check` prints for it: the digest of everything decoded.
        let decoded: String
        let square: MapStoreSquare
    }

    private static let pinned = [
        Pinned(resource: "TrialLand-n060w170-10", bytes: 382_941, sha256: "e05b4a8bbd48862bb52ad540f65fc57a1a294472c6ddfb786d7c7f2665b7f9e3",
               decoded: "d43df736ef94fb2ce2469323c645941aac373f15cf8c8efbcaecdff06596ea44", square: .init(layer: .land, south: 60, west: -170, side: 10)),
        Pinned(resource: "TrialLand-n060w180-10", bytes: 369_925, sha256: "4337ae2ba38a5675b4966af852137c0a3df788fac898fb60b05e5bb0a3c4862a",
               decoded: "0f37394786bf7cfd4fc03854eee4da5110494f40f84184f93677a0d7820b82fb", square: .init(layer: .land, south: 60, west: -180, side: 10)),
        Pinned(resource: "TrialLand-n070w170-10", bytes: 605_153, sha256: "9a1fc0c2314807b8aabd04bf4b3f8239ed86a5ea50678801c22c0d55ccde6a25",
               decoded: "4502254b0a4b1d93bc423942408c70127be1d9a75ac6cd91c7801030daf560d1", square: .init(layer: .land, south: 70, west: -170, side: 10))
    ]
    private static let bloodMountain = GeoPoint(34.7399, -83.9369)
    private static var squares: [MapStoreSquare] { pinned.map(\.square) }

    private func store() throws -> FernletStore {
        let (store, _, _) = makeTestStoreWithRepositories(sensitiveVisibilityDefaults: uniqueSensitiveVisibilityDefaults())
        store.worldMaps = MapStoreKeeper(shelf: freshMapShelf(), source: MapEditionTestSource(), transport: MapStoreTestHost([:]), pace: MapStorePace(),
                                         defaults: try freshMapDefaults(), trialLandFiles: { WorldTrialLand.bundled() },
                                         isDecoy: { [weak store] in store?.duressSessionActive ?? true })
        return store
    }

    // MARK: The files

    /// Each bundled file's size and checksum, and that the app reads out of it what the builder does.
    @Test func theBundledFilesArePinnedAndRead() throws {
        #expect(WorldTrialLand.resources == Self.pinned.map(\.resource))
        for file in Self.pinned {
            let url = try #require(Bundle.main.url(forResource: file.resource, withExtension: "pack"))
            let data = try Data(contentsOf: url)
            #expect(data.count == file.bytes && WorldAtlasPack.sha256Hex(data) == file.sha256, "\(file.resource)")
            let region = try WorldLandRegion(data: data)
            #expect(region.square == file.square && WorldLandRegionDigest.of(region) == file.decoded, "\(file.resource)")
        }
    }

    /// Opened together: all three, with the hike's mountain among the peaks. With the look off, no file is read.
    @Test func theyOpenOnlyWithTheLookOn() {
        let files = WorldTrialLand.bundled()
        #expect(files.map(\.square) == Self.squares)
        #expect(files.first?.peaks.contains { $0.name.local == "Blood Mountain" } == true)
        WorldHeightsFeature.$testOverride.withValue(false) { #expect(WorldTrialLand.bundled().isEmpty) }
        #expect(WorldTrialLand.bundled(in: Bundle(for: MapEditionTestSource.self)).isEmpty, "a missing file is left out")
    }

    // MARK: The hand-over

    /// The app's own keeper has them, and the root view opens them at launch.
    @Test func theAppOpensThemAtLaunch() async throws {
        let (store, _, _) = makeTestStoreWithRepositories(sensitiveVisibilityDefaults: uniqueSensitiveVisibilityDefaults())
        await store.worldMaps.openTrialLand()
        #expect(store.worldFog.atlas.mapLand.map(\.square) == Self.squares)
        #expect(try RepoRoot.source("App/Fernlet/ContentView.swift").contains("Task { await store.worldMaps.openTrialLand() }"))
    }

    /// The maps have them before "Download maps" is answered, a decoy has none, and they are back when it ends. Delete map
    /// history leaves them: they are the app's own.
    @Test func theMapsHaveThemFromLaunchAndADecoyNone() async throws {
        let store = try store(), atlas = store.worldFog.atlas
        #expect(atlas.mapLand.isEmpty && store.worldMaps.choice == .notAsked)
        await store.worldMaps.openTrialLand()
        #expect(atlas.mapLand.map(\.square) == Self.squares)
        #expect(atlas.heightField?.hasFine(at: Self.bloodMountain) == true && WorldViewLandFiles.live(atlas)?.regions.count == 3)
        #expect(!store.worldMaps.offersDelete, "nothing of the person's to delete")
        store.duressSessionActive = true
        #expect(store.worldMaps.visibleLand.isEmpty && atlas.mapLand.isEmpty && WorldViewLandFiles.live(atlas) == nil)
        #expect(atlas.heightField?.hasFine(at: Self.bloodMountain) != true)
        store.duressSessionActive = false
        #expect(atlas.mapLand.count == 3)
        #expect(store.deleteWorldMapHistory() && atlas.mapLand.count == 3)
    }

    /// A decoy already showing when they open gets none; its end hands them over.
    @Test func openedInADecoyTheyWaitForItsEnd() async throws {
        let store = try store()
        store.duressSessionActive = true
        await store.worldMaps.openTrialLand()
        #expect(store.worldFog.atlas.mapLand.isEmpty)
        store.duressSessionActive = false
        #expect(store.worldFog.atlas.mapLand.count == 3)
    }

    /// A downloaded land file takes the place of the bundled one of its square, whichever came first; the other two stay, and
    /// deleting the downloaded maps brings the bundled one back.
    @Test(arguments: [true, false])
    func aDownloadedFileWinsOverTheBundledOne(trialFirst: Bool) async throws {
        let square = Self.squares[0], file = WorldLandTestFile(south: 60, west: -170, tiles: [0: .init(raw: WorldLandTestFile.level(123))])
        let map = MapStoreTestEdition(squares: [(square, try file.build())])
        let keeper = MapStoreKeeper(shelf: freshMapShelf(), source: MapEditionTestSource(here: map.file, newest: map.file), transport: MapStoreTestHost(try map.hosted()),
                                    pace: MapStorePace(clock: MapStoreTestClock().clock), defaults: try freshMapDefaults(),
                                    trialLandFiles: { WorldTrialLand.bundled() }, isDecoy: { false })
        if trialFirst { await keeper.openTrialLand() }
        keeper.choose(.download)
        keeper.want([Self.bloodMountain])
        await keeper.task?.value
        if !trialFirst { await keeper.openTrialLand() }
        #expect(keeper.visibleLand.map(\.square) == Self.squares, "each square once")
        #expect(keeper.land.count == 1 && keeper.visibleLand.first?.peaks.count == 1, "the downloaded file's one made-up peak")
        #expect(WorldHeightField(overview: nil, regions: keeper.visibleLand).height(at: GeoPoint(34.5, -84.5)) == 1_230, "the downloaded heights")
        #expect(keeper.deleteMaps() && keeper.visibleLand.map(\.square) == Self.squares && keeper.land.isEmpty)
        #expect(keeper.visibleLand.first?.peaks.count == 974, "the bundled file's")
    }
}
