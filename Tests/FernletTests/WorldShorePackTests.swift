import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// The basic shore pack that ships in the app (N115): the pinned file, a quarter of the full pack's detail, and close
/// to it everywhere. The passport reads this file on every iPhone.
struct WorldShoreBasicPackTests {
    /// The bundled pack is the pinned one, small, and carries its licence and where it came from.
    @Test func theBundledPackIsThePinnedBasicOne() throws {
        let data = try WorldShoreTestFiles.basic()
        #expect(data.count < 8 * 1_048_576, "the point of the basic pack is its size")
        #expect(WorldAtlasPack.sha256Hex(data) == WorldShoreMask.basicExpectedSHA256)
        let mask = try WorldShoreMask(data: data)
        #expect(!mask.isFull && mask.coastLevel == WorldShoreMask.basicCoastLevel)
        let meta = mask.metaJSON ?? ""
        #expect(meta.contains("Open Database License 1.0") && meta.contains("OpenStreetMap contributors"),
                "the licence and credit travel with the data (ODbL 4.2)")
        #expect(meta.contains(WorldShoreMask.expectedSHA256), "it names the full pack it was made from")
    }

    /// The full pack is not in the app: that is the 23 MB this work saves.
    @Test func theFullPackDoesNotShipInTheApp() throws {
        #expect(Bundle.main.url(forResource: "WorldShore", withExtension: "pack") == nil)
        let project = try RepoRoot.source("App/Fernlet.xcodeproj/project.pbxproj")
        #expect(project.contains("World/Atlas/WorldShore.pack,"),
                "a full pack left in the app's folder by an older checkout must stay out of the target")
        let ignored = try RepoRoot.source(".gitignore")
        for line in ["App/Fernlet/World/Atlas/WorldShoreBasic.pack", "App/Fernlet/World/Atlas/WorldShore.pack", "ShorePack/Shore/", "ShorePack/*.aar"] {
            #expect(ignored.contains(line), "\(line) is not ignored")
        }
    }

    /// Every stored tile of the basic pack decodes through the reader at its own levels.
    @Test func everyBasicTileDecodesThroughTheReader() throws {
        let data = try WorldShoreTestFiles.basic()
        let mask = try WorldShoreMask(data: data)
        let tableStored = (0..<4).reduce(0) { $0 | Int(data[data.startIndex + 8 + $1]) << (8 * $1) }
        let table = [UInt8](try (data.subdata(in: 24..<(24 + tableStored)) as NSData).decompressed(using: .zlib) as Data)
        let tiles = WorldShoreTestPackBuilder.tiles
        var bad = 0, coast = 0, water = 0
        for index in 0..<tiles where table[index] == 2 || table[tiles + index] != 0 {
            let lat = 89 - index / 360, lon = index % 360 - 180
            let point = GeoPoint(Double(lat) + 0.5, Double(lon) + 0.5)
            mask.forgetTiles()
            _ = mask.surface(at: point)
            if table[index] == 2 {
                coast += 1
                if mask.cachedTiles.bytes == 0 { bad += 1 }
            }
            if table[tiles + index] != 0 {
                water += 1
                #expect(table[tiles + index] == 2, "the basic pack stores all its water at one level")
                #expect(mask.inlandSquare(at: point) == 1.0 / 160, "16 squares to a 0.1° cell")
            }
        }
        #expect(bad == 0 && coast > 1_000 && water > 1_000, "\(bad) of \(coast) coast tiles would not decode")
    }

    /// The far-out views draw the same from either pack: the overview is copied.
    @Test func bothPacksShareOneOverview() throws {
        let basic = try WorldShoreMask(data: WorldShoreTestFiles.basic()), full = try WorldShoreMask(data: WorldShoreTestFiles.full())
        var differ = 0
        // Bounded: 72 × 144 cells, every fifth half-degree cell.
        for row in 0..<72 {
            for column in 0..<144 {
                let point = GeoPoint(89.75 - Double(row) * 2.5, -179.75 + Double(column) * 2.5)
                if basic.landShare(at: point) != full.landShare(at: point) { differ += 1 }
            }
        }
        #expect(differ == 0)
    }

    /// The basic pack agrees with the full one nearly everywhere: on a fixed scatter of the whole world, and on the
    /// places the owner named for the full pack.
    @Test func theBasicPackIsCloseToTheFullOne() throws {
        let basic = try WorldShoreMask(data: WorldShoreTestFiles.basic()), full = try WorldShoreMask(data: WorldShoreTestFiles.full())
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(1 << 53)
        }
        var differ = 0
        let count = 60_000
        for _ in 0..<count {
            let point = GeoPoint(asin(next() * 2 - 1) * 180 / .pi, next() * 360 - 180)
            if basic.isLand(at: point) != full.isLand(at: point) { differ += 1 }
        }
        #expect(Double(differ) / Double(count) < 0.004, "\(differ) of \(count) points differ (0.15 % when made)")

        for (name, latitude, longitude) in [("Santa Rosa Island", 30.334, -87.13), ("Mercer Island", 47.57, -122.225),
                                            ("Vaxholm", 59.402, 18.352), ("Ouchy", 46.5065, 6.627)] {
            #expect(basic.isLand(at: GeoPoint(latitude, longitude)), "\(name) is land in the basic pack too")
        }
        for (name, latitude, longitude) in [("the Gulf off Santa Rosa", 30.329, -87.13), ("Lake Geneva", 46.46, 6.62)] {
            #expect(!basic.isLand(at: GeoPoint(latitude, longitude)), "\(name) is water in the basic pack too")
        }
    }
}

/// The full pack over the basic one: what the maps draw, the swap when the pack arrives, and who asks for it.
@MainActor
struct WorldShorePackTests {
    /// A mask where each listed degree tile is all land.
    private static func mask(land: [(Int, Int)]) throws -> WorldShoreMask {
        var pack = WorldShoreTestPackBuilder()
        for (lat, lon) in land { pack.setAllLand(lat: lat, lon: lon) }
        return try WorldShoreMask(data: pack.build())
    }

    private static let spot = GeoPoint(10.5, 20.5)

    /// A source whose pack can arrive later, counting what is asked of it.
    private final class Source: FullShoreSource, @unchecked Sendable {
        private let lock = NSLock()
        private var file: URL?
        private var arriving: URL?
        private var failures: Int
        private var asked = 0

        init(file: URL? = nil, arriving: URL? = nil, failures: Int = 0) {
            self.file = file
            self.arriving = arriving
            self.failures = failures
        }

        var requests: Int { lock.withLock { asked } }

        func localFile() -> URL? { lock.withLock { file } }

        func requestNewest() async throws {
            try lock.withLock {
                asked += 1
                guard failures == 0 else {
                    failures -= 1
                    throw CocoaError(.fileNoSuchFile)
                }
                if let arriving { file = arriving }
            }
        }
    }

    /// A request over `source` and a keeper that draws `basic`.
    private static func request(_ source: Source?, choice: MapsChoice, keeper: WorldAtlasKeeper) -> WorldShorePackRequest {
        WorldShorePackRequest(source: source, choice: { choice }, hasFull: { keeper.hasFullShore },
                              adopt: { keeper.adoptFullShore($0) })
    }

    private static func keeper(_ vault: WorldMapVault, basic: WorldShoreMask) throws -> WorldAtlasKeeper {
        let atlas = try WorldAtlas(data: WorldAtlasTestPackBuilder.standardWorld().build())
        return WorldAtlasKeeper(vault: vault, openAtlas: { atlas }, openShore: { .opened(basic) })
    }

    /// The layered shore reads the basic pack, then the full one from the moment it is adopted, with no new object.
    @Test func theLayeredShoreSwapsToTheFullPack() throws {
        let basic = try Self.mask(land: []), full = try Self.mask(land: [(10, 20)])
        let layered = WorldLayeredShore(basic: basic)
        #expect(!layered.isLand(at: Self.spot) && layered.surface(at: Self.spot) == .sea && layered.fullShore == nil)
        layered.adopt(full: full)
        #expect(layered.isLand(at: Self.spot) && layered.surface(at: Self.spot) == .land && layered.fullShore === full)
        #expect(WorldLayeredShore(basic: basic, full: full).isLand(at: Self.spot), "a pack already here is read at once")
    }

    /// The swap in the keeper: the maps draw the full pack, Home and Your world are told once, and the passport goes on
    /// reading the basic pack.
    @Test func theKeeperSwapsTheMapsAndNeverThePassport() throws {
        let vault = WorldMapVault.ephemeral()
        defer { _ = vault.clearAll() }
        let basic = try Self.mask(land: []), full = try Self.mask(land: [(10, 20)])
        let keeper = try Self.keeper(vault, basic: basic)
        let before = try #require(keeper.drawnShore)
        #expect(!before.isLand(at: Self.spot) && !keeper.hasFullShore && keeper.shoreChange == 0)

        keeper.adoptFullShore(full)
        let after = try #require(keeper.drawnShore)
        #expect(after.isLand(at: Self.spot) && keeper.hasFullShore && keeper.shoreChange == 1)
        #expect(after !== before, "Home keeps its terrain by the shore it read, so the swap hands it a new one")
        #expect(before.isLand(at: Self.spot), "a drawing already under way reads the full pack too")
        #expect(keeper.openedShore === basic, "the passport's mask is the basic pack, whatever arrived")

        keeper.adoptFullShore(try Self.mask(land: []))
        #expect(keeper.shoreChange == 1 && keeper.drawnShore?.isLand(at: Self.spot) == true, "once a session")
    }

    /// A pack that is already on the iPhone opens with the atlas, so the first map is drawn from it.
    @Test func aPackAlreadyHereOpensWithTheAtlas() async throws {
        let vault = WorldMapVault.ephemeral()
        defer { _ = vault.clearAll() }
        let atlas = try WorldAtlas(data: WorldAtlasTestPackBuilder.standardWorld().build())
        let basic = try Self.mask(land: []), full = try Self.mask(land: [(10, 20)])
        let keeper = WorldAtlasKeeper(vault: vault, openAtlas: { atlas }, openAtlasOffMain: { atlas },
                                      openShore: { .opened(basic) }, openFullShore: { full })
        keeper.beginOpening()
        for _ in 0..<5_000 where keeper.isOpeningAtlas {
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(keeper.hasFullShore && keeper.drawnShore?.isLand(at: Self.spot) == true && keeper.openedShore === basic)
    }

    /// A file that is not the full pack is refused: the wrong length, and the basic pack's detail.
    @Test func onlyTheFullPackIsTaken() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "shore-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let short = folder.appending(path: "short.pack")
        try WorldShoreTestPackBuilder().build().write(to: short)
        #expect(WorldShorePackFile.open(FullShoreFile(url: short)) == nil, "a small file is not the full pack")
        #expect(WorldShorePackFile.open(FullShoreFile(url: folder.appending(path: "none.pack"))) == nil)
        let real = try #require(WorldShorePackFile.open(FullShoreFile(url: WorldShoreTestFiles.fullURL)))
        #expect(real.isFull)
    }

    /// Standard maps, and no answer yet: Apple is asked, and the pack is swapped in when it comes.
    @Test func standardMapsAskAndSwap() async throws {
        for choice in [MapsChoice.standard, .notAsked] {
            let vault = WorldMapVault.ephemeral()
            defer { _ = vault.clearAll() }
            let keeper = try Self.keeper(vault, basic: try Self.mask(land: []))
            let source = Source(arriving: WorldShoreTestFiles.fullURL)
            let request = Self.request(source, choice: choice, keeper: keeper)
            await request.askIfNeeded()
            #expect(source.requests == 1 && keeper.hasFullShore && keeper.shoreChange == 1, "\(choice)")
            await request.askIfNeeded()
            #expect(source.requests == 1, "nothing more is asked once it is open")
        }
    }

    /// "Download maps": Apple is not asked, but a pack already on the iPhone is used.
    @Test func downloadedMapsNeverAsk() async throws {
        let vault = WorldMapVault.ephemeral()
        defer { _ = vault.clearAll() }
        let keeper = try Self.keeper(vault, basic: try Self.mask(land: []))
        let absent = Source(arriving: WorldShoreTestFiles.fullURL)
        await Self.request(absent, choice: .download, keeper: keeper).askIfNeeded()
        #expect(absent.requests == 0 && !keeper.hasFullShore)

        let here = Source(file: WorldShoreTestFiles.fullURL)
        await Self.request(here, choice: .download, keeper: keeper).askIfNeeded()
        #expect(here.requests == 0 && keeper.hasFullShore)
    }

    /// Offline: the maps stay on the basic pack, and the next return to the app asks again.
    @Test func aFailedRequestIsMadeAgain() async throws {
        let vault = WorldMapVault.ephemeral()
        defer { _ = vault.clearAll() }
        let keeper = try Self.keeper(vault, basic: try Self.mask(land: []))
        let source = Source(arriving: WorldShoreTestFiles.fullURL, failures: 1)
        let request = Self.request(source, choice: .standard, keeper: keeper)
        await request.askIfNeeded()
        #expect(source.requests == 1 && !keeper.hasFullShore && keeper.drawnShore != nil)
        await request.askIfNeeded()
        #expect(source.requests == 2 && keeper.hasFullShore)
    }

    /// No source (a test harness): nothing is asked of anyone.
    @Test func noSourceAsksNothing() async throws {
        let vault = WorldMapVault.ephemeral()
        defer { _ = vault.clearAll() }
        let keeper = try Self.keeper(vault, basic: try Self.mask(land: []))
        await Self.request(nil, choice: .standard, keeper: keeper).askIfNeeded()
        #expect(!keeper.hasFullShore)
    }

    /// The manifest the pack is built from and the app name the same pack and folder, it is on demand, its id and
    /// folder are no other pack's, and its file is not in git.
    @Test func theManifestAndTheAppAgree() throws {
        let data = try Data(contentsOf: RepoRoot.url("ShorePack/Manifest.json"))
        let manifest = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(manifest["assetPackID"] as? String == AppleHostedShorePack.packID)
        #expect((manifest["fileSelectors"] as? [[String: String]]) == [["directory": AppleHostedShorePack.folderPath]])
        #expect((manifest["downloadPolicy"] as? [String: Any])?.keys.sorted() == ["onDemand"])
        #expect(AppleHostedShorePack.packID == "world-shore" && AppleHostedShorePack.fileName == "WorldShore.pack")
        let others = [(AppleHostedMapEdition.packID, AppleHostedMapEdition.folderPath), (AppleHostedTopoEdition.packID, AppleHostedTopoEdition.folderPath),
                      (AppleHostedWorkoutPack.packID, AppleHostedWorkoutPack.folderPath)]
        for (id, folder) in others {
            #expect(id != AppleHostedShorePack.packID && folder != AppleHostedShorePack.folderPath)
        }
        let script = try RepoRoot.source("Scripts/shore-pack/make-pack.sh")
        #expect(script.contains("Shore/\(AppleHostedShorePack.fileName)") && script.contains("ba-package Manifest.json"))
        #expect(!script.contains("altool") && !script.contains("iTMSTransporter"), "the script builds and never uploads")
    }

    /// The request is wired where the app can act on it: at launch, on each return to the front, and on the choice.
    @Test func theAppAsksAtLaunchOnReturnAndOnTheChoice() throws {
        #expect(try RepoRoot.source("App/Fernlet/ContentView.swift").contains("store.worldShorePack.askIfNeeded()"))
        #expect(try RepoRoot.source("App/Fernlet/FernletApp.swift").contains("store.worldShorePack.askIfNeeded()"))
        let store = try RepoRoot.source("App/Fernlet/FernletStore.swift")
        #expect(store.contains("keeper.onChoice") && store.contains("self.worldShorePack.askIfNeeded()"))
    }
}
