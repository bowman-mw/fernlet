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
private actor MapStoreHeldHost: MapStoreTransporting {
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

/// Whether the keeper is in a decoy, changed by the test.
@MainActor private final class DecoyFlag { var isOn = false }

private let oregon = MapStoreSquare(layer: .world, south: 80, west: -250, side: 10)
private let alps = MapStoreSquare(layer: .world, south: 90, west: 10, side: 10)
private let corvallis = GeoPoint(44.56, -123.26)
private let zurich = GeoPoint(47.37, 8.54)

/// A real region file with one river of `kilometres`, 40 m wide, no road and no land.
private func regionFile(kilometres: UInt8 = 9) throws -> Data {
    let little = { (value: Int) in MapStoreTestEdition.little(value, 4) }
    let body = Data([1, kilometres, 40, 2, 0, 0, 10, 10, 0, 0])
    let packed = try (body as NSData).compressed(using: .zlib) as Data
    return Data(WorldMapRegion.magic) + little(body.count) + little(packed.count) + packed + Data(count: 50)
}

private func freshShelf() -> MapStoreShelf {
    MapStoreShelf(folder: FileManager.default.temporaryDirectory.appendingPathComponent("maps-\(UUID().uuidString)", isDirectory: true))
}

private func freshDefaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: "fernlet.tests.maps.\(UUID().uuidString)"))
}

/// The keeper: who may ask, for what, and what is left afterwards.
@MainActor
struct MapStoreKeeperTests {
    private func edition(_ number: UInt32 = 3) throws -> MapStoreTestEdition {
        MapStoreTestEdition(number: number, squares: [(oregon, try regionFile()), (alps, try regionFile(kilometres: 20))])
    }

    private func keeper(_ source: MapEditionTestSource, _ host: any MapStoreTransporting, shelf: MapStoreShelf = freshShelf(),
                        defaults: UserDefaults? = nil, decoy: DecoyFlag? = nil) throws -> MapStoreKeeper {
        MapStoreKeeper(shelf: shelf, source: source, transport: host, pace: MapStorePace(), defaults: try defaults ?? freshDefaults(),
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
        let defaults = try freshDefaults(), map = MapEditionTestSource()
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
        let map = try edition(), source = MapEditionTestSource(here: map.file, newest: map.file), decoy = DecoyFlag()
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
        let map = try edition(), decoy = DecoyFlag(), shelf = freshShelf(), host = MapStoreHeldHost(try map.hosted())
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
        let map = try edition(), shelf = freshShelf(), host = MapStoreHeldHost(try map.hosted())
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
        let map = try edition(), shelf = freshShelf()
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
        let map = try edition(), shelf = freshShelf(), defaults = try freshDefaults(), host = MapStoreTestHost(try map.hosted())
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

        let changed = MapStoreTestEdition(number: 4, squares: [(oregon, try regionFile(kilometres: 77))])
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

/// The files, and the square a point is in.
struct MapStoreShelfTests {
    /// A name says nothing, the folder stays out of backups, and what is read is what was kept.
    @Test func namesSayNothingAndNothingIsBackedUp() throws {
        let shelf = freshShelf(), region = MapStoreShelf.Region(square: oregon, data: try regionFile())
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
        let shelf = freshShelf()
        shelf.keep(.init(square: oregon, data: Data([7])), visit: shelf.visit)
        let stray = shelf.folder.appendingPathComponent("stray")
        try Data("not a region".utf8).write(to: stray)
        #expect(shelf.regions().count == 1)
        #expect(!FileManager.default.fileExists(atPath: stray.path))
    }

    /// A write that started before a delete, or before downloads went off, leaves nothing.
    @Test func aLateWriteIsRefused() throws {
        let shelf = freshShelf(), region = MapStoreShelf.Region(square: oregon, data: Data([7])), visit = shelf.visit
        #expect(shelf.remove())
        #expect(!shelf.keep(region, visit: visit))
        let next = shelf.visit
        shelf.refuseLateWrites()
        #expect(!shelf.keep(region, visit: next) && shelf.isEmpty)
    }

    @Test func aSquareFromAPointAtTheEdges() {
        let cases: [(GeoPoint, Int, Int)] = [
            (corvallis, 80, -250), (GeoPoint(45, -120), 90, -240), (GeoPoint(-0.1, -0.1), -10, -10), (GeoPoint(0, 0), 0, 0),
            (GeoPoint(90, 180), 170, -360), (GeoPoint(-90, -180), -180, -360), (GeoPoint(10, 179.9), 20, 350)
        ]
        for (point, south, west) in cases {
            #expect(MapStoreSquare.world(containing: point) == MapStoreSquare(layer: .world, south: south, west: west, side: 10),
                    "\(point)")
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

    private func storeWithMaps(shelf: MapStoreShelf = freshShelf()) throws -> (store: FernletStore, host: MapStoreTestHost, shelf: MapStoreShelf) {
        let map = MapStoreTestEdition(squares: [(oregon, try regionFile()), (alps, try regionFile(kilometres: 20))])
        let (store, _, _) = makeTestStoreWithRepositories(sensitiveVisibilityDefaults: uniqueSensitiveVisibilityDefaults())
        let host = MapStoreTestHost(try map.hosted())
        store.worldMaps = MapStoreKeeper(shelf: shelf, source: MapEditionTestSource(here: map.file, newest: map.file), transport: host, pace: MapStorePace(),
                                         defaults: try freshDefaults(), isDecoy: { [weak store] in store?.duressSessionActive ?? true })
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
            guard code.contains(where: { $0.contains("wantWorldMaps") || $0.contains("worldMaps.want") || $0.contains("wantAhead(") })
            else { continue }
            asking.insert(file.lastPathComponent)
        }
        #expect(asking == ["FernletStore.swift", "FernletStore+MapRegions.swift", "FernletStore+WorldHomes.swift",
                           "FernletStore+WorldPlaces.swift", "FernletStore+WorldTrip.swift", "HomeMapSettingsView.swift",
                           "MapStoreKeeper.swift"])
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
}

/// Setup's "Download better maps?" as the eating step's second page.
@MainActor
struct OnboardingMapsChoiceTests {
    private func modelAtDiet() throws -> (OnboardingCoordinatorModel, FernletStore, UserDefaults) {
        let (store, _, _) = makeTestStoreWithRepositories(sensitiveVisibilityDefaults: uniqueSensitiveVisibilityDefaults())
        let defaults = try freshDefaults()
        store.worldMaps = MapStoreKeeper(shelf: freshShelf(), source: MapEditionTestSource(), transport: MapStoreTestHost([:]), pace: MapStorePace(),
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
