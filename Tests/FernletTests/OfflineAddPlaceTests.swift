import CoreGraphics
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// In the sample edition's Colorado square, 38 N 108 W, with no neighbour within 10 km.
private let colorado = GeoPoint(38.5, -107.5)
/// In the sample edition's Peru square, 3 S 72 W, about 2 km from the one to its east.
private let peru = GeoPoint(-2.5, -71.02)
/// Far from every square of the sample edition.
private let ocean = GeoPoint(-40, -130)
/// The Colorado square.
private let coloradoTopo = MapStoreSquare.topo(south: 38, west: -108)

/// A search that notes what it was asked and answers the same every time.
@MainActor private final class CountingSearch: WorldPlaceSearching {
    /// What every search finds; nil for no answer.
    var answer: [WorldPlaceSearchHit]?
    /// The words of each search, in order.
    private(set) var asked: [String] = []

    init(answer: [WorldPlaceSearchHit]? = []) {
        self.answer = answer
    }

    func places(matching words: String, within area: MapViewport?) async -> [WorldPlaceSearchHit]? {
        asked.append(words)
        return answer
    }
}

/// What a screen under test did: the points it read the edition for and the places it added.
@MainActor private final class AddLog {
    /// The points the edition was read for.
    var looked: [GeoPoint] = []
    /// The places added: name and point.
    var added: [(name: String, point: GeoPoint)] = []
    /// What the edition offers.
    var offer = OfflineOffer.squares([coloradoTopo: 2_700_000])
    /// Whether an add succeeds.
    var adds = true
    /// Whether this is a decoy.
    var isDecoy = false
}

/// A screen over `log`, searching through `search`.
@MainActor private func screen(_ log: AddLog, search: CountingSearch? = nil) -> OfflineAddPlaceModel {
    OfflineAddPlaceModel(start: colorado, searcher: search ?? CountingSearch(), isDecoy: { log.isDecoy }, offer: { point in
        log.looked.append(point)
        return log.offer
    }, add: { name, point in
        log.added.append((name, point))
        return log.adds
    })
}

/// `count` places a search might find, called "Place 0" and so on.
private func hits(_ count: Int) -> [WorldPlaceSearchHit] {
    (0..<count).map { WorldPlaceSearchHit(id: $0, name: "Place \($0)", detail: "Colorado", point: GeoPoint(38 + Double($0) * 0.01, -107.5)) }
}

/// The Add a place screen's model (watch plan step 10c, build step 10), with fixed answers for the edition and the
/// search: what each tap asks, what is shown after, and that nothing is asked before the person acts.
@MainActor
struct OfflineAddPlaceTests {
    /// Opening the screen and typing ask nobody for anything.
    @Test func nothingIsAskedUntilThePersonActs() async {
        let log = AddLog(), search = CountingSearch(answer: hits(2)), model = screen(log, search: search)
        model.words = "Ouray"
        model.name = "Somewhere"
        await model.runLook()
        await model.runSearch()
        #expect(model.stage == .moving && model.search == .idle && model.look == nil && model.query == nil)
        #expect(log.looked.isEmpty && log.added.isEmpty && search.asked.isEmpty)
        #expect(!model.canDownload && !model.download() && log.added.isEmpty, "a name alone downloads nothing")
    }

    /// A dropped pin reads the edition once, outlines what it offers, and Download waits for a name (owner's pick 3).
    @Test func aDroppedPinOutlinesAndDownloadWaitsForAName() async {
        let log = AddLog(), model = screen(log)
        model.dropPin(at: colorado)
        #expect(model.stage == .checking(colorado) && model.look?.point == colorado && log.looked.isEmpty)
        #expect(model.stage.point == colorado && OfflineAddStage.moving.point == nil)
        await model.runLook()
        #expect(model.stage == .ready(colorado, squares: [coloradoTopo: 2_700_000]) && model.look == nil && log.looked == [colorado])
        #expect(model.stage.outlined == [coloradoTopo] && model.downloadBytes == 2_700_000)
        #expect(!model.canDownload && !model.download() && log.added.isEmpty, "no name yet")
        model.name = "   "
        #expect(!model.canDownload && !model.download())
        model.name = "  Blue Lakes  "
        #expect(model.canDownload && model.download())
        #expect(log.added.count == 1 && log.added.first?.name == "Blue Lakes" && log.added.first?.point == colorado)
        log.adds = false
        #expect(!model.download(), "a full list or a failed write says so")
    }

    /// No square: "No trail map here", and Choose another place goes back. No edition: "Couldn't download", and Try
    /// again reads it once more for the same point.
    @Test func noMapAndNoEdition() async {
        let log = AddLog(), model = screen(log)
        log.offer = .none
        model.dropPin(at: ocean)
        await model.runLook()
        #expect(model.stage == .none(ocean) && model.stage.outlined.isEmpty && model.downloadBytes == 0 && !model.canDownload)
        model.chooseAnother()
        #expect(model.stage == .moving)
        log.offer = .unknown
        model.dropPin(at: colorado)
        await model.runLook()
        #expect(model.stage == .failed(colorado))
        log.offer = .squares([coloradoTopo: 1])
        model.retry()
        #expect(model.stage == .checking(colorado))
        await model.runLook()
        #expect(model.stage == .ready(colorado, squares: [coloradoTopo: 1]) && log.looked == [ocean, colorado, colorado])
        model.chooseAnother()
        model.retry()
        #expect(model.stage == .moving, "Try again is only for a failed read")
    }

    /// Moving the map leaves the picked point: back to moving, the name gone, and an answer still on its way is dropped.
    @Test func movingTheMapLeavesThePoint() async {
        let log = AddLog(), model = screen(log)
        model.dropPin(at: colorado)
        let late = model.look
        model.personMovedMap()
        #expect(model.stage == .moving && model.look == nil)
        await model.runLook()
        #expect(model.stage == .moving && log.looked.isEmpty, "nothing to run")
        model.dropPin(at: peru)
        #expect(model.look != late)
        await model.runLook()
        model.name = "Peru"
        model.personMovedMap()
        #expect(model.stage == .moving && model.name.isEmpty && !model.canDownload)
        model.personMovedMap()
        #expect(model.stage == .moving)
    }

    /// Only Return searches, with the words trimmed; at most five places are listed; emptying the field puts the list away.
    @Test func onlyReturnSearches() async {
        let log = AddLog(), search = CountingSearch(answer: hits(9)), model = screen(log, search: search)
        model.words = "  Ouray "
        #expect(model.query == nil && search.asked.isEmpty)
        let area = MapViewport(minX: 0.2, minY: 0.3, width: 0.01, height: 0.02)
        model.submitSearch(area: area)
        #expect(model.search == .searching && model.query?.words == "Ouray" && model.query?.area == area && search.asked.isEmpty)
        await model.runSearch()
        #expect(search.asked == ["Ouray"] && model.query == nil)
        #expect(model.search == .hits(Array(hits(9).prefix(WorldPlaceSearchRules.maxHits))))
        model.words = ""
        #expect(model.search == .idle)
        model.submitSearch(area: nil)
        #expect(model.query == nil && search.asked == ["Ouray"], "nothing typed, nothing sent")
        model.words = String(repeating: "a", count: 500)
        model.submitSearch(area: nil)
        #expect(model.query?.words.count == WorldPlaceSearchRules.maxWords)
    }

    /// Nothing found and no answer each say so.
    @Test func aSearchWithNothingOrNoAnswer() async {
        let log = AddLog(), search = CountingSearch(answer: []), model = screen(log, search: search)
        model.words = "Nowhere at all"
        model.submitSearch(area: nil)
        await model.runSearch()
        #expect(model.search == .none)
        search.answer = nil
        model.submitSearch(area: nil)
        await model.runSearch()
        #expect(model.search == .failed && search.asked.count == 2)
    }

    /// Picking a found place moves the map there, fills the name, drops the list and the typed words, and reads the
    /// edition as for a dropped pin. The name kept is the one in the field at Download, which the person may change.
    @Test func pickingAFoundPlace() async throws {
        let log = AddLog(), search = CountingSearch(answer: hits(3)), model = screen(log, search: search)
        model.words = "Place"
        model.submitSearch(area: nil)
        await model.runSearch()
        let hit = try #require(hits(3).last), before = model.camera.revision
        model.pick(hit)
        #expect(model.camera.centre == hit.point && model.camera.revision != before && model.camera.distance == WidePinCamera.placeDistance)
        #expect(model.search == .idle && model.words.isEmpty && model.name == "Place 2" && model.stage == .checking(hit.point))
        await model.runLook()
        #expect(model.canDownload)
        model.name = "Our cabin"
        #expect(model.download() && log.added.first?.name == "Our cabin" && log.added.first?.point == hit.point)
    }

    /// In a decoy nothing is searched, read or added.
    @Test func aDecoyAsksNothing() async {
        let log = AddLog(), search = CountingSearch(answer: hits(1)), model = screen(log, search: search)
        log.isDecoy = true
        model.words = "Ouray"
        model.submitSearch(area: nil)
        model.dropPin(at: colorado)
        model.pick(hits(1)[0])
        await model.runSearch()
        await model.runLook()
        #expect(model.stage == .moving && model.search == .idle && search.asked.isEmpty && log.looked.isEmpty)
        log.isDecoy = false
        model.dropPin(at: colorado)
        await model.runLook()
        model.name = "Colorado"
        log.isDecoy = true
        #expect(!model.download() && log.added.isEmpty)
    }

    /// The camera stays between a street and a whole country, and a point nowhere on the globe is not picked.
    @Test func theCameraAndThePointAreHeldToTheirLimits() {
        #expect(WidePinCamera(centre: colorado, distance: 1).distance == WidePinCamera.distanceRange.lowerBound)
        #expect(WidePinCamera(centre: colorado, distance: 9e9).distance == WidePinCamera.distanceRange.upperBound)
        #expect(WidePinCamera.distanceRange.upperBound > WorldCamera.farthestEver, "wider than every other map")
        let log = AddLog(), model = screen(log)
        model.dropPin(at: GeoPoint(95, 0))
        #expect(model.stage == .moving && model.look == nil)
    }

    /// A square's outline lands where the map shows its corners.
    @Test func theOutlineFollowsTheMap() {
        let size = CGSize(width: 400, height: 800)
        let viewport = MapViewport.around(GeoPoint(38.5, -107.5), heightMetres: 400_000, size: size)
        let frame = OfflineSquaresOutline.frame(of: coloradoTopo, in: viewport, size: size)
        let corner = viewport.screenPoint(for: GeoPoint(39, -108), in: size), other = viewport.screenPoint(for: GeoPoint(38, -107), in: size)
        #expect(abs(frame.minX - corner.x) < 0.01 && abs(frame.minY - corner.y) < 0.01)
        #expect(abs(frame.maxX - other.x) < 0.01 && abs(frame.maxY - other.y) < 0.01)
        #expect(frame.contains(CGPoint(x: 200, y: 400)), "the middle of the square is the middle of the view")
    }
}

/// The keeper's side of the Add a place screen: what the edition offers round a point before anything downloads, who
/// is asked for it, and that asking keeps and fetches nothing. The edition is the build script's made-up sample.
@MainActor
struct OfflineOfferTests {
    /// The keeper and what a test looks at round it.
    @MainActor private struct Bench {
        /// The keeper under test.
        let keeper: MapStoreKeeper
        /// The map host, which notes what it was asked for.
        let host: MapStoreTestHost
        /// The shelf the keeper keeps on.
        let shelf = freshMapShelf()
        /// Apple's side of the topographic edition, which counts its asks.
        let apple: MapEditionTestSource
        /// Whether the paired watch has Fernlet.
        let watch = MapStoreTestFlag()
        /// Whether this is a decoy.
        let decoy = MapStoreTestFlag()

        /// A keeper whose answer is `choice`. The sample edition is on this iPhone with `here`, and Apple has it with `newest`.
        init(choice: MapsChoice = .download, here: Bool = true, newest: Bool = true) throws {
            let sample = try MapStoreTopoSample.read()
            host = MapStoreTestHost(sample.files)
            apple = MapEditionTestSource(here: here ? sample.edition : nil, newest: newest ? sample.edition : nil)
            let watch = watch, decoy = decoy
            watch.isOn = true
            keeper = MapStoreKeeper(shelf: shelf, source: MapEditionTestSource(), transport: host, pace: MapStorePace(clock: MapStoreTestClock().clock),
                                    defaults: try freshMapDefaults(), bringsLand: false, topoSource: apple, bringsTopo: true,
                                    hasWatchApp: { watch.isOn }, isDecoy: { decoy.isOn })
            keeper.choose(choice)
        }
    }

    /// The rule: the squares round a point that the edition has, with its bytes; none where it has none.
    @Test func theRuleReadsTheEdition() throws {
        let edition = try MapStoreTopoEdition(data: MapStoreTopoSample.read().edition)
        let size = try #require(edition.place(of: coloradoTopo)).range.count
        #expect(OfflinePlaceRules.offer(round: colorado, in: edition) == .squares([coloradoTopo: size]))
        #expect(OfflineOffer.squares([coloradoTopo: size]).bytes == size && OfflineOffer.squares([coloradoTopo: size]).squares == [coloradoTopo])
        let two = OfflinePlaceRules.offer(round: peru, in: edition)
        #expect(two.squares == OfflinePlaceRules.squares(round: peru) && two.squares.count == 2, "a place near an edge brings its neighbour")
        #expect(two.bytes == two.squares.reduce(0) { $0 + (edition.place(of: $1)?.range.count ?? 0) })
        #expect(OfflinePlaceRules.offer(round: ocean, in: edition) == .none && OfflineOffer.none.bytes == 0 && OfflineOffer.none.squares.isEmpty)
        #expect(OfflinePlaceRules.offer(round: GeoPoint(95, 0), in: edition) == .none && OfflineOffer.unknown.bytes == 0)
    }

    /// The keeper says what the edition has, asks the map host for nothing, starts no download and keeps nothing.
    @Test func anOfferAsksTheHostForNothing() async throws {
        let bench = try Bench()
        let offer = await bench.keeper.offer(round: colorado)
        #expect(offer.squares == [coloradoTopo] && offer.bytes > 0)
        #expect(await bench.keeper.offer(round: ocean) == .none)
        #expect(bench.host.requests.isEmpty && bench.keeper.topo.task == nil && bench.keeper.task == nil)
        #expect(bench.shelf.isEmpty && bench.keeper.places.isEmpty && bench.keeper.topoRun == .idle)
        #expect(bench.apple.asked == 1, "Apple is asked for the newest edition once a launch")
    }

    /// With no edition here Apple is asked; with none to be had the answer is unknown, and the next look asks again.
    @Test func withoutAnEditionAppleIsAsked() async throws {
        let bench = try Bench(here: false)
        #expect(await bench.keeper.offer(round: colorado).squares == [coloradoTopo] && bench.apple.asked == 1)
        let none = try Bench(here: false, newest: false)
        #expect(await none.keeper.offer(round: colorado) == .unknown && none.apple.asked == 2)
        #expect(await none.keeper.offer(round: colorado) == .unknown && none.apple.asked == 3)
        #expect(none.host.requests.isEmpty)
    }

    /// Unanswered, "Use standard maps" and a decoy are told nothing and nobody is asked. Without Fernlet on the watch the
    /// edition here is read but Apple is not asked.
    @Test func whoMayAsk() async throws {
        // Bounded: the two answers.
        for choice in [MapsChoice.notAsked, .standard] {
            let bench = try Bench(choice: choice)
            #expect(await bench.keeper.offer(round: colorado) == .unknown && bench.apple.asked == 0, "\(choice)")
        }
        let decoy = try Bench()
        decoy.decoy.isOn = true
        #expect(await decoy.keeper.offer(round: colorado) == .unknown && decoy.apple.asked == 0 && decoy.host.requests.isEmpty)
        let noWatch = try Bench()
        noWatch.watch.isOn = false
        #expect(await noWatch.keeper.offer(round: colorado).squares == [coloradoTopo] && noWatch.apple.asked == 0)
        let neither = try Bench(here: false)
        neither.watch.isOn = false
        #expect(await neither.keeper.offer(round: colorado) == .unknown && neither.apple.asked == 0)
    }

    /// The fog-free wide map and Apple's search are built on the Add a place screen and nowhere else, so no other map
    /// loses its fog or its zoom limit and no other screen searches (owner's picks 1 and 2, 2027-01-01).
    @Test func theWideMapAndTheSearchBelongToThisScreenAlone() throws {
        var found: [String: Set<String>] = [:]
        let files = try #require(FileManager.default.enumerator(at: RepoRoot.url("App"), includingPropertiesForKeys: nil))
        for case let file as URL in files where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            let code = text.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            // Bounded: the three spellings.
            for spelling in ["AppleWidePinMap(", "ApplePlaceSearch(", "WidePinCamera("] where code.contains(where: { $0.contains(spelling) }) {
                found[spelling, default: []].insert(file.lastPathComponent)
            }
        }
        #expect(found["AppleWidePinMap("] == ["OfflineAddPlacePage.swift"])
        #expect(found["ApplePlaceSearch("] == ["OfflineAddPlacePage.swift"])
        #expect(found["WidePinCamera("] == ["OfflineAddPlace.swift"])
    }

    /// The scenes' fixed answers are the drawing's: Ouray needs two squares, 5.3 MB together.
    @Test func theScenesAreTheDrawings() async {
        #expect(OfflineMapsTestScenes.ourayOffer.squares == OfflinePlaceRules.squares(round: OfflineMapsTestScenes.ourayPoint))
        #expect(OfflineMapsCopy.size(OfflineMapsTestScenes.ourayOffer.bytes, locale: Locale(identifier: "en_US")) == "5.3 MB")
        let ready = OfflineMapsTestScenes.addModel(named: "add-ready")
        await ready.runLook()
        #expect(ready.canDownload && ready.name == "Ouray, Colorado")
        let unnamed = OfflineMapsTestScenes.addModel(named: "add-unnamed")
        await unnamed.runLook()
        #expect(unnamed.stage.outlined.count == 2 && !unnamed.canDownload)
        let found = OfflineMapsTestScenes.addModel(named: "add-search")
        await found.runSearch()
        #expect(found.search == .hits(OfflineMapsTestScenes.hits))
        #expect(Set(OfflineMapsTestScenes.addNames).isSubset(of: OfflineMapsTestScenes.names))
    }
}
