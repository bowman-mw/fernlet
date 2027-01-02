import Foundation
import Testing
import FernletDomainModel
@testable import FoodCatalog
@testable import Fernlet

/// The branded catalog's pack: when ``BrandedCatalogResourceLoader`` downloads, retries and gives up,
/// against a stand-in pack, and the real 364,457-product database attached to the live catalog.
///
/// The real database is gitignored (`BrandedFoodPack/README.md`), so that one test skips on a checkout
/// without it, CI's included. A download from Apple is a device check.
struct BrandedFoodPackTests {
    /// This build's real database in the working tree, or nil. The replay probes read it through this.
    static var databaseURL: URL? {
        usableBrandedDatabase(at: RepoRoot.url("BrandedFoodPack/\(AppleHostedFoodPack.databasePath)"))
    }

    /// `url` when it names a branded database worth opening, else nil (missing, or an empty file).
    static func usableBrandedDatabase(at url: URL) -> URL? {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return size > 0 ? url : nil
    }

    // MARK: The loader

    /// A pack that holds what a test gives it and counts what it is asked.
    private actor StandInPack: BrandedFoodPack {
        private(set) var local: URL?
        private let arriving: Result<URL?, any Error>
        private(set) var downloads = 0
        private(set) var removals = 0
        private let refusesRemoval: Bool

        init(local: URL? = nil, arriving: Result<URL?, any Error> = .success(nil), refusesRemoval: Bool = false) {
            self.refusesRemoval = refusesRemoval
            self.local = local
            self.arriving = arriving
        }

        func localDatabase() -> URL? { local }

        func download(progress: @Sendable (Double) async -> Void) async throws {
            downloads += 1
            await progress(0.5)
            local = try arriving.get()
        }

        func remove() throws {
            removals += 1
            if refusesRemoval { throw CocoaError(.fileWriteUnknown) }
            local = nil
        }
    }

    /// Settings of its own for one loader, so no test reads another's removal, nor the app's.
    private static func ownDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "BrandedFoodPackTests.\(UUID().uuidString)"))
    }

    private static let offline: Result<URL?, any Error> = .failure(URLError(.notConnectedToInternet))

    /// A one-food database, with `user_version` set to `version` when one is given.
    private static func database(version: Int32? = nil) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pack-\(UUID().uuidString).sqlite")
        let food = FoodItem(
            name: "Oat squares", brandSource: "Pack", servingSize: 30, servingUnit: "g",
            macros: Macros(protein: 3, carbs: 20, fat: 2), micronutrients: Micronutrients(), category: "Cereal",
            source: .usda, dataType: .branded, tags: ["branded"], portions: [])
        try FoodCatalogDatabaseBuilder.build(items: [food], to: url)
        if let version { try CompactCatalogLayoutTests.execute("PRAGMA user_version = \(version);", at: url) }
        return url
    }

    @MainActor @Test func aPackAlreadyHereOpensWithoutADownload() async throws {
        let pack = StandInPack(local: try Self.database(), arriving: Self.offline)
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([]))
        await BrandedCatalogResourceLoader(pack: pack, defaults: try Self.ownDefaults()).loadBrandedCatalog(into: catalog)
        #expect(catalog.hasBrandedSource)
        #expect(await pack.downloads == 0)
    }

    @MainActor @Test func aMissingPackIsDownloadedAndAttached() async throws {
        let pack = StandInPack(arriving: .success(try Self.database()))
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([]))
        let loader = BrandedCatalogResourceLoader(pack: pack, defaults: try Self.ownDefaults())
        async let first: Void = loader.loadBrandedCatalog(into: catalog)
        async let second: Void = loader.loadBrandedCatalog(into: catalog)
        _ = await (first, second)
        #expect(catalog.hasBrandedSource)
        guard case .onThisPhone(foods: 1, let bytes) = loader.state else {
            Issue.record("\(loader.state)")
            return
        }
        #expect(bytes > 0)
        #expect(await pack.downloads == 1, "overlapping calls share one download")
    }

    @MainActor @Test func aFailedDownloadIsTriedAgainOnlyAfterTheInterval() async throws {
        let pack = StandInPack(arriving: Self.offline)
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([]))
        let loader = BrandedCatalogResourceLoader(pack: pack, defaults: try Self.ownDefaults())
        await loader.loadBrandedCatalog(into: catalog)
        #expect(!catalog.hasBrandedSource)
        #expect(loader.state == .failed)
        await loader.retryIfNeeded(into: catalog, now: Date().addingTimeInterval(BrandedCatalogResourceLoader.retryInterval - 30))
        #expect(await pack.downloads == 1)
        await loader.retryIfNeeded(into: catalog, now: Date().addingTimeInterval(BrandedCatalogResourceLoader.retryInterval + 30))
        #expect(await pack.downloads == 2)
    }

    /// A live pack without this build's file, or with a layout a later build wrote, counts as no pack.
    @MainActor @Test func aPackThisBuildCannotReadIsNoPack() async throws {
        let later = try Self.database(version: FoodCatalogLayout.newestVersion + 1)
        for arriving in [nil, later] {
            let pack = StandInPack(arriving: .success(arriving))
            let catalog = FoodCatalog(source: InMemoryBundledFoodSource([]))
            let loader = BrandedCatalogResourceLoader(pack: pack, defaults: try Self.ownDefaults())
            await loader.loadBrandedCatalog(into: catalog)
            #expect(!catalog.hasBrandedSource)
            await loader.retryIfNeeded(into: catalog, now: Date().addingTimeInterval(BrandedCatalogResourceLoader.retryInterval * 2))
            #expect(await pack.downloads == 1, "the newest pack is already here: asking again cannot help")
        }
    }

    /// iOS deleted the open file under the app: searches answer nothing until the next return to the app
    /// opens the list again.
    @MainActor @Test func aListWhoseFileWentAwayIsOpenedAgain() async throws {
        let foods = (1...4_000).map { number in
            FoodItem(
                name: "Oat squares \(number)", brandSource: "Pack", servingSize: 30, servingUnit: "g",
                macros: Macros(protein: 3, carbs: 20, fat: 2), micronutrients: Micronutrients(), category: "Cereal",
                source: .usda, dataType: .branded, tags: ["branded"], portions: [])
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("pack-\(UUID().uuidString).sqlite")
        try FoodCatalogDatabaseBuilder.build(items: foods, to: file)
        let pack = StandInPack(local: file)
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([]))
        let loader = BrandedCatalogResourceLoader(pack: pack, defaults: try Self.ownDefaults())
        await loader.loadBrandedCatalog(into: catalog)
        await loader.retryIfNeeded(into: catalog)
        #expect(!catalog.results(for: "oat squares 3999", context: .userTyped).isEmpty, "a list that answers is left alone")

        // What iOS leaves of the open file, and the new pack's file under the same name.
        let whole = try Data(contentsOf: file)
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: 0)
        try handle.close()
        try FileManager.default.removeItem(at: file)
        try whole.write(to: file)
        #expect(catalog.results(for: "oat squares 1234", context: .userTyped).isEmpty, "the failure this guards against")

        await loader.retryIfNeeded(into: catalog)
        #expect(catalog.results(for: "oat squares 1234", context: .userTyped).first?.name == "Oat squares 1234")
        #expect(await pack.downloads == 0)
    }

    // MARK: Removing it

    /// A removed list stays removed at every later launch and foreground, until the person downloads it.
    @MainActor @Test func aRemovedListStaysRemovedUntilAskedFor() async throws {
        let file = try Self.database()
        let pack = StandInPack(local: file, arriving: .success(file))
        let defaults = try Self.ownDefaults()
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([]))
        let loader = BrandedCatalogResourceLoader(pack: pack, defaults: defaults)
        await loader.loadBrandedCatalog(into: catalog)
        let food = try #require(catalog.results(for: "oat", context: .userTyped).first)
        #expect(loader.foodsOnlyInTheList(among: [food.id, UUID()]) == [food.id], "the count in the question")

        await loader.remove(from: catalog)
        #expect(loader.state == .removed)
        #expect(!catalog.hasBrandedSource)
        #expect(await pack.local == nil)

        let nextLaunch = BrandedCatalogResourceLoader(pack: pack, defaults: defaults)
        #expect(nextLaunch.state == .removed)
        await nextLaunch.loadBrandedCatalog(into: catalog)
        await nextLaunch.retryIfNeeded(into: catalog, now: .distantFuture)
        #expect(!catalog.hasBrandedSource)
        #expect(await pack.downloads == 0)

        await nextLaunch.downloadAgain(into: catalog)
        #expect(catalog.hasBrandedSource)
        #expect(await pack.downloads == 1)
        #expect(defaults.object(forKey: BrandedCatalogResourceLoader.removedKey) == nil)
    }

    /// A removal iOS refuses keeps the list out of the app, and the next launch asks iOS again.
    @MainActor @Test func aRefusedRemovalIsAskedAgainNextLaunch() async throws {
        let pack = StandInPack(local: try Self.database(), refusesRemoval: true)
        let defaults = try Self.ownDefaults()
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([]))
        let loader = BrandedCatalogResourceLoader(pack: pack, defaults: defaults)
        await loader.loadBrandedCatalog(into: catalog)
        await loader.remove(from: catalog)
        let nextLaunch = BrandedCatalogResourceLoader(pack: pack, defaults: defaults)
        await nextLaunch.loadBrandedCatalog(into: catalog)
        #expect(!catalog.hasBrandedSource)
        #expect(await pack.removals == 2)
        #expect(await pack.downloads == 0)

        // "Delete everything" forgets the choice, as a fresh install has none.
        nextLaunch.forgetRemoval()
        #expect(BrandedCatalogResourceLoader(pack: pack, defaults: defaults).state == .downloading(0))
    }

    @MainActor @Test func aSizeReadsInWholeMegabytes() {
        #expect(SettingsPackagedFoodsCard.size(122_437_632).filter(\.isNumber) == "122")
        #expect(SettingsPackagedFoodsCard.size(AppleHostedFoodPack.downloadBytes).filter(\.isNumber) == "36")
    }

    // MARK: The wiring

    /// One file per pack talks to `AssetPackManager` (the workout pack's is `DownloadedWorkoutPack`), the download is wired with Apple's hosting, and nothing of
    /// On-Demand Resources is left in the project.
    @Test func thePackIsWiredInOnePlace() throws {
        var naming: Set<String> = []
        for root in ["App", "FernletKit/Sources"] {
            let files = try #require(FileManager.default.enumerator(at: RepoRoot.url(root), includingPropertiesForKeys: nil))
            for case let file as URL in files where file.pathExtension == "swift" {
                let text = try String(contentsOf: file, encoding: .utf8)
                #expect(!text.contains("NSBundleResource" + "Request"), "\(file.lastPathComponent)")
                if text.contains("import BackgroundAssets") { naming.insert(file.lastPathComponent) }
            }
        }
        #expect(naming == ["BrandedFoodPack.swift", "DownloadedWorkoutPack.swift", "FoodPackDownloader.swift",
                           "MapStoreEditionPack.swift", "WorldShorePack.swift"])

        let info = Bundle.main.infoDictionary ?? [:]
        #expect(info["BAAppGroupID"] as? String == "group.MBO.Fernlet")
        #expect(info["BAHasManagedAssetPacks"] as? Bool == true)
        #expect(info["BAUsesAppleHosting"] as? Bool == true)

        let project = try String(contentsOf: RepoRoot.url("App/Fernlet.xcodeproj/project.pbxproj"), encoding: .utf8)
        #expect(!project.contains("assetTagsByRelativePath"))
    }

    /// The manifest the pack is built from names the same pack and the same file the app asks for.
    @Test func theManifestAndTheAppAgree() throws {
        struct Manifest: Decodable {
            struct Selector: Decodable { let file: String }
            let assetPackID: String
            let fileSelectors: [Selector]
        }
        let manifest = try JSONDecoder().decode(
            Manifest.self, from: Data(contentsOf: RepoRoot.url("BrandedFoodPack/Manifest.json")))
        #expect(manifest.assetPackID == AppleHostedFoodPack.packID)
        #expect(manifest.fileSelectors.map(\.file).contains(AppleHostedFoodPack.databasePath))
    }

    // MARK: The real database

    /// A GTIN that lives ONLY in the pack — the branded split is disjoint from the base's curated 50k
    /// floor by construction, and this is verified against both shipped databases.
    private static let packOnlyBarcode = "01633636543505"   // "Granola, Cinnamon, Raisin"

    @Test func theRealDatabaseAttachesResolvesBarcodeAndFallsBackOnDetach() throws {
        guard let databaseURL = Self.databaseURL else { return }   // not built on this checkout — skip

        let catalog = FoodCatalog.bundled()
        let baseCount = catalog.bundledCount
        #expect(baseCount > 100_000, "base catalog should carry generics + the 50k curated floor")
        #expect(catalog.item(forBarcode: Self.packOnlyBarcode) == nil)

        // Open the branded source with the scale-tuned config the loader uses.
        let branded = try #require(
            SQLiteBundledFoodSource(url: databaseURL, skipPriorityOrder: true, candidateCap: 600),
            "should open the branded database"
        )
        #expect(branded.count == 364_457)

        catalog.attachBrandedSource(branded)
        #expect(catalog.hasBrandedSource)
        #expect(catalog.bundledCount == baseCount + branded.count)

        let scanned = try #require(catalog.item(forBarcode: Self.packOnlyBarcode))
        #expect(scanned.name.localizedCaseInsensitiveContains("granola"))
        #expect(scanned.barcode == Self.packOnlyBarcode)
        // The id a recipe or a meal already holds (uuid5 of the barcode, Scripts/branded-catalog).
        #expect(scanned.id == UUID(uuidString: "27d6c4f3-302e-586c-9a25-b10cb60f1ec7"))

        // All-searchable: branded products surface in text search too.
        #expect(!catalog.results(for: "granola", context: .userTyped).isEmpty)

        // A branded row is found again by its id: a recipe keeps its food when it is read back.
        #expect(branded.items(ids: [scanned.id]).map(\.id) == [scanned.id])
        #expect(catalog.item(id: scanned.id)?.name == scanned.name)

        // Detach → graceful fallback to the base floor; the pack-only product no longer resolves.
        catalog.detachBrandedSource()
        #expect(!catalog.hasBrandedSource)
        #expect(catalog.bundledCount == baseCount)
        #expect(catalog.item(forBarcode: Self.packOnlyBarcode) == nil)
    }
}
