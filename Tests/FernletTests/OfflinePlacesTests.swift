import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// In the sample edition's Colorado square, 38 N 108 W, with no neighbour within 10 km.
private let colorado = GeoPoint(38.5, -107.5)
/// In the sample edition's Peru square, 3 S 72 W, about 2 km from the one to its east.
private let peru = GeoPoint(-2.5, -71.02)
/// In the middle of the Peru square's eastern neighbour, 3 S 71 W: that square alone.
private let peruEast = GeoPoint(-2.5, -70.5)
/// In the middle of the Peru square, 3 S 72 W: that square alone.
private let peruWest = GeoPoint(-2.5, -71.5)
/// The Colorado square.
private let coloradoTopo = MapStoreSquare.topo(south: 38, west: -108)
/// The Peru square.
private let peruTopo = MapStoreSquare.topo(south: -3, west: -72)
/// The Peru square's eastern neighbour.
private let peruEastTopo = MapStoreSquare.topo(south: -3, west: -71)

/// A place called `name` at `point`, as a book would hand it back.
private func place(_ name: String, at point: GeoPoint) -> OfflinePlace {
    OfflinePlace(id: UUID(), name: name, latitude: point.latitude, longitude: point.longitude)
}

/// The added places' values, with no keeper and no download: the book and its file, the sums behind the page, and the
/// shelf's side of them.
struct OfflinePlacesTests {
    // MARK: The book

    /// What is added is what is read back, in order, and a removed place is handed back once.
    @Test func theBookReadsBackWhatItKept() throws {
        var book = OfflinePlaceBook()
        let firstAdded = book.add(name: "Black Canyon", at: colorado)
        let first = try #require(firstAdded)
        let secondAdded = book.add(name: "  Río Napo \n", at: peru)
        let second = try #require(secondAdded)
        #expect(second.name == "Río Napo" && second.point == peru)
        let read = try #require(OfflinePlaceBook(data: book.data))
        #expect(read == book && read.places == [first, second])
        #expect(book.remove(first.id) == first && book.remove(first.id) == nil && book.places == [second])
        #expect(OfflinePlaceBook(data: OfflinePlaceBook().data)?.places.isEmpty == true)
    }

    /// A full book, a name that is only space, a point off the globe and an identifier already here are refused.
    @Test func theBookRefusesWhatItMayNotHold() throws {
        var book = OfflinePlaceBook()
        #expect(book.add(name: " \n\t", at: colorado) == nil && book.add(name: "", at: colorado) == nil)
        // Bounded: the four points.
        for point in [GeoPoint(91, 0), GeoPoint(0, 181), GeoPoint(.nan, 0), GeoPoint(0, .infinity)] {
            #expect(book.add(name: "Nowhere", at: point) == nil, "\(point)")
        }
        let longAdded = book.add(name: String(repeating: "a", count: 200), at: colorado)
        let long = try #require(longAdded)
        #expect(long.name.count == OfflinePlaceBook.maxNameLength)
        #expect(book.add(name: "Twice", at: peru, id: long.id) == nil)
        // Bounded: maxPlaces.
        for number in 1..<OfflinePlaceBook.maxPlaces {
            #expect(book.add(name: "Place \(number)", at: colorado) != nil)
        }
        #expect(book.places.count == OfflinePlaceBook.maxPlaces && book.add(name: "One more", at: colorado) == nil)
    }

    /// A name of many-byte characters is cut to the byte limit too.
    @Test func aNameIsCutToItsBytes() throws {
        var book = OfflinePlaceBook()
        let family = "👨‍👩‍👧‍👦"
        let addedAdded = book.add(name: String(repeating: family, count: 80), at: colorado)
        let added = try #require(addedAdded)
        #expect(added.name.utf8.count <= OfflinePlaceBook.maxNameBytes && added.name.hasPrefix(family))
        #expect(OfflinePlaceBook(data: book.data) == book)
    }

    /// Bytes that are no book read as none, never as a trap; a changed file brings nothing an add would have refused.
    @Test func badBytesAreRefusedAndAChangedFileIsHeldToTheLimits() throws {
        // Bounded: the five files.
        for bytes in [Data(), Data("not a book".utf8), Data("{}".utf8), Data([0xFF, 0x00]), Data(#"[{"id":7}]"#.utf8)] {
            #expect(OfflinePlaceBook(data: bytes) == nil)
        }
        #expect(OfflinePlaceBook(data: Data(repeating: 0x20, count: OfflinePlaceBook.maxBytes + 1)) == nil)
        let twin = place("Twin", at: peru)
        var written = [place("Off the globe", at: GeoPoint(200, 0)), place("   ", at: colorado), twin, twin]
        // Bounded: maxPlaces and five more.
        for number in 0..<(OfflinePlaceBook.maxPlaces + 5) { written.append(place("Place \(number)", at: colorado)) }
        let read = try #require(OfflinePlaceBook(data: try JSONEncoder().encode(written)))
        #expect(read.places.count == OfflinePlaceBook.maxPlaces && read.places.first == twin)
        #expect(read.places.allSatisfy { $0.point.isValid && $0.name != "   " } && Set(read.places.map(\.id)).count == read.places.count)
    }

    // MARK: The sums

    /// A place needs its square and the near neighbours, as the topographic keeper asks for them.
    @Test func aPlaceNeedsItsSquareAndTheNearNeighbours() {
        #expect(OfflinePlaceRules.squares(of: place("Colorado", at: colorado)) == [coloradoTopo])
        #expect(OfflinePlaceRules.squares(of: place("Peru", at: peru)) == [peruTopo, peruEastTopo])
        #expect(OfflinePlaceRules.squares(of: place("Nowhere", at: GeoPoint(.nan, 0))).isEmpty)
    }

    /// The shares and the automatic rest are the topographic layer's bytes: a shared square counts once, for the older place.
    @Test func sharesAddUpWithASharedSquareCountedOnce() {
        let world = MapStoreSquare.world(containing: colorado)
        let sizes = [peruTopo: 100, peruEastTopo: 200, coloradoTopo: 400, world: 1_000]
        let both = place("Both", at: peru), east = place("East", at: peruEast)
        let first = OfflinePlaceRules.shares(of: [both, east], sizes: sizes)
        #expect(first.places == [both.id: 300, east.id: 0] && first.automatic == 400)
        let other = OfflinePlaceRules.shares(of: [east, both], sizes: sizes)
        #expect(other.places == [east.id: 200, both.id: 100] && other.automatic == 400)
        // Bounded: the two orders.
        for shares in [first, other] {
            #expect(shares.places.values.reduce(0, +) + shares.automatic == 700, "the topographic squares, and no World region")
        }
        let none = OfflinePlaceRules.shares(of: [], sizes: sizes)
        #expect(none.places.isEmpty && none.automatic == 700)
        #expect(OfflinePlaceRules.shares(of: [both], sizes: [:]).places == [both.id: 0])
    }

    /// A delete takes a square only when no other added place and no automatic place needs it.
    @Test func aDeleteKeepsWhatAnotherPlaceNeeds() {
        let both = place("Both", at: peru), east = place("East", at: peruEast)
        #expect(OfflinePlaceRules.removable(with: both, others: [], keeping: []) == [peruTopo, peruEastTopo])
        #expect(OfflinePlaceRules.removable(with: both, others: [east], keeping: []) == [peruTopo])
        #expect(OfflinePlaceRules.removable(with: both, others: [both, east], keeping: []) == [peruTopo], "itself in the list is no other")
        #expect(OfflinePlaceRules.removable(with: both, others: [], keeping: [peruWest]) == [peruEastTopo])
        #expect(OfflinePlaceRules.removable(with: both, others: [east], keeping: [peruWest, colorado]).isEmpty)
        #expect(OfflinePlaceRules.removable(with: east, others: [both], keeping: []).isEmpty)
        #expect(OfflinePlaceRules.removable(with: both, others: [], keeping: [GeoPoint(.nan, 0), GeoPoint(0, 400)]).count == 2)
    }

    /// The status table: here with nothing pending or nothing under way, else what the download says.
    @Test func howAPlaceStands() {
        let pending: Set<MapStoreSquare> = [peruEastTopo], offered = [peruEastTopo: 600, coloradoTopo: 9_000]
        let status = { (pending: Set<MapStoreSquare>, run: OfflineRun) in OfflinePlaceRules.status(pending: pending, share: 200, run: run) }
        // Bounded: the four runs.
        for run in [OfflineRun.idle, .fetching(part: 0.5, offered: offered), .resting(unreachable: true), .resting(unreachable: false)] {
            #expect(status([], run) == .here(bytes: 200), "\(run)")
        }
        #expect(status(pending, .idle) == .here(bytes: 200))
        #expect(status(pending, .resting(unreachable: true)) == .waiting)
        #expect(status(pending, .resting(unreachable: false)) == .failed)
        #expect(status(pending, .fetching(part: 0.5, offered: offered)) == .downloading(done: 400, of: 800))
        #expect(status(pending, .fetching(part: 0, offered: offered)) == .downloading(done: 0, of: 800))
        #expect(status(pending, .fetching(part: 7, offered: offered)) == .downloading(done: 800, of: 800))
        #expect(status(pending, .fetching(part: .nan, offered: offered)) == .downloading(done: 0, of: 800))
        #expect(status(pending, .fetching(part: 0.5, offered: [:])) == .downloading(done: 100, of: 200), "the edition has not said yet")
    }

    // MARK: The shelf

    /// The places' file is no region: reading the regions leaves it, an empty shelf stays empty with it, and deleting
    /// the maps takes it.
    @Test func thePlacesFileIsKeptApartFromTheRegions() throws {
        let shelf = freshMapShelf(), bytes = Data("the places".utf8)
        #expect(shelf.placesData() == nil)
        #expect(shelf.keepPlaces(bytes, visit: shelf.visit))
        #expect(try shelf.folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(try FileManager.default.contentsOfDirectory(atPath: shelf.folder.path) == [MapStoreShelf.placesName])
        #expect(shelf.isEmpty && shelf.regions().isEmpty && shelf.sizes().isEmpty && !shelf.isFull(.topo))
        #expect(shelf.placesData() == bytes, "reading the regions removed no places")
        #expect(shelf.keep(.init(square: coloradoTopo, data: Data([1, 2, 3])), visit: shelf.visit))
        #expect(shelf.keepPlaces(Data("newer".utf8), visit: shelf.visit) && shelf.placesData() == Data("newer".utf8))
        #expect(shelf.regions().count == 1 && !shelf.isEmpty)
        let visit = shelf.visit
        #expect(shelf.remove() && shelf.placesData() == nil && shelf.isEmpty)
        #expect(!shelf.keepPlaces(bytes, visit: visit) && shelf.placesData() == nil, "a late write is refused")
    }

    /// Each kept file's data by its square, and deleting some squares leaves the others and the places.
    @Test func sizesAreTheDataAndSomeSquaresCanGo() throws {
        let shelf = freshMapShelf(), world = MapStoreSquare.world(containing: colorado)
        let kept = [coloradoTopo: 300, peruTopo: 20, peruEastTopo: 1, world: 4_000]
        // Bounded: the four squares.
        for (square, count) in kept {
            #expect(shelf.keep(.init(square: square, data: Data(repeating: 7, count: count)), visit: shelf.visit))
        }
        #expect(shelf.keepPlaces(Data("the places".utf8), visit: shelf.visit))
        #expect(shelf.sizes() == kept)
        let visit = shelf.visit
        #expect(shelf.remove([peruTopo, peruEastTopo, .topo(south: 0, west: 0)]))
        #expect(shelf.visit == visit, "writes under way are not refused")
        #expect(shelf.sizes() == [coloradoTopo: 300, world: 4_000] && Set(shelf.regions().map(\.square)) == [coloradoTopo, world])
        #expect(shelf.placesData() != nil)
        #expect(shelf.remove([]) && shelf.sizes().count == 2)
        #expect(freshMapShelf().remove([coloradoTopo]), "nothing here is nothing to delete")
    }
}

/// The keeper's side of the Offline maps page: who may add a place, what an added place asks for, what a decoy is shown,
/// and what the deletes take. The edition and its files are the build script's made-up sample.
@MainActor
struct OfflinePlacesKeeperTests {
    /// The keeper and everything round it that a test looks at.
    @MainActor private struct Bench {
        /// The keeper under test.
        let keeper: MapStoreKeeper
        /// The map host, which notes what it was asked for.
        let host: MapStoreTestHost
        /// The shelf the keeper keeps on.
        let shelf: MapStoreShelf
        /// Whether the paired watch has Fernlet.
        let watch = MapStoreTestFlag()
        /// Whether this is a decoy.
        let decoy = MapStoreTestFlag()

        /// A keeper whose answer is `choice`, with the sample topographic edition (none with `hasEdition` false, no file
        /// on the host with `files` empty) and the World edition `world`, or none.
        init(choice: MapsChoice = .download, hasEdition: Bool = true, files: [String: Data]? = nil, world: MapStoreTestEdition? = nil,
             shelf: MapStoreShelf = freshMapShelf()) throws {
            let sample = try MapStoreTopoSample.read(), list = hasEdition ? sample.edition : nil
            host = MapStoreTestHost(try (files ?? sample.files).merging(world?.hosted() ?? [:]) { first, _ in first })
            self.shelf = shelf
            let watch = watch, decoy = decoy
            watch.isOn = true
            keeper = MapStoreKeeper(shelf: shelf, source: MapEditionTestSource(here: world?.file, newest: world?.file), transport: host,
                                    pace: MapStorePace(clock: MapStoreTestClock().clock), defaults: try freshMapDefaults(), bringsLand: false,
                                    topoSource: MapEditionTestSource(here: list, newest: list), bringsTopo: true,
                                    hasWatchApp: { watch.isOn }, isDecoy: { decoy.isOn })
            keeper.choose(choice)
        }

        /// Adds a place and waits for all it brings.
        func add(_ name: String, at point: GeoPoint) async throws -> OfflinePlace {
            let place = try #require(keeper.addPlace(name: name, at: point))
            await settle()
            return place
        }

        /// Waits for the downloads under way.
        func settle() async {
            await keeper.task?.value
            await keeper.topo.task?.value
        }

        /// The topographic squares on the shelf.
        var kept: Set<MapStoreSquare> { Set(shelf.regions(of: [.topo]).map(\.square)) }
        /// The names of the files the host was asked for.
        var asked: [String] { host.requests.compactMap { $0.url?.lastPathComponent } }
        /// The places the shelf's file holds.
        var written: [OfflinePlace] { shelf.placesData().flatMap(OfflinePlaceBook.init(data:))?.places ?? [] }
    }

    /// The host's names of the files `squares` lie in, and the bytes the edition says they are.
    private func offered(_ squares: Set<MapStoreSquare>) throws -> (names: Set<String>, bytes: Int) {
        let edition = try MapStoreTopoEdition(data: MapStoreTopoSample.read().edition)
        let places = try squares.map { try #require(edition.place(of: $0)) }
        return (Set(places.flatMap(edition.fileNames(of:))), places.reduce(0) { $0 + $1.range.count })
    }

    /// Unanswered, "Use standard maps" and a decoy add nothing and write nothing; a name the book refuses neither.
    @Test func addingNeedsTheAnswerDownloadAndNoDecoy() throws {
        // Bounded: the two answers.
        for choice in [MapsChoice.notAsked, .standard] {
            let bench = try Bench(choice: choice)
            #expect(bench.keeper.addPlace(name: "Colorado", at: colorado) == nil, "\(choice)")
            #expect(bench.keeper.places.isEmpty && bench.shelf.placesData() == nil && bench.keeper.topo.task == nil)
        }
        let bench = try Bench()
        bench.decoy.isOn = true
        #expect(bench.keeper.addPlace(name: "Colorado", at: colorado) == nil)
        bench.decoy.isOn = false
        #expect(bench.keeper.places.isEmpty && bench.shelf.placesData() == nil && bench.host.requests.isEmpty)
        #expect(bench.keeper.addPlace(name: "  ", at: colorado) == nil && bench.keeper.addPlace(name: "Nowhere", at: GeoPoint(95, 0)) == nil)
        #expect(bench.shelf.placesData() == nil)
    }

    /// An added place is kept on the shelf, asks the topographic keeper for its squares, and stands as downloading until
    /// they are here; then its size is the edition's.
    @Test func anAddedPlaceAsksForItsSquares() async throws {
        let bench = try Bench(), keeper = bench.keeper, peruSquares: Set<MapStoreSquare> = [peruTopo, peruEastTopo]
        let place = try #require(keeper.addPlace(name: "Río Napo", at: peru))
        #expect(keeper.places == [place] && keeper.visiblePlaces == [place] && bench.written == [place])
        #expect(keeper.topo.task != nil && keeper.topo.pending(of: peruSquares) == peruSquares)
        #expect(keeper.status(of: place) == .downloading(done: 0, of: 0), "under way, before the edition said how large")
        if case .fetching = keeper.topoRun {} else { Issue.record("not fetching: \(keeper.topoRun)") }
        await bench.settle()
        let offer = try offered(peruSquares)
        #expect(bench.kept == peruSquares && Set(bench.asked) == offer.names)
        #expect(keeper.topoRun == .idle && keeper.status(of: place) == .here(bytes: offer.bytes))
        #expect(keeper.sizes == bench.shelf.sizes() && keeper.visibleSizes == keeper.sizes)
        #expect(keeper.topoBytes == offer.bytes && keeper.automaticTopoBytes == 0 && keeper.worldBytes == 0)
    }

    /// The next launch reads the places and the sizes from the shelf, and fetches nothing that is here.
    @Test func theNextLaunchReadsThePlaces() async throws {
        let bench = try Bench(), place = try await bench.add("Colorado", at: colorado)
        let next = try Bench(shelf: bench.shelf)
        #expect(next.keeper.places.isEmpty)
        await next.keeper.loadIfNeeded()
        await next.settle()
        #expect(next.keeper.places == [place] && next.keeper.sizes == bench.keeper.sizes && !next.keeper.sizes.isEmpty)
        #expect(next.host.requests.isEmpty && next.keeper.status(of: place) == bench.keeper.status(of: place))
        let unread = try Bench(shelf: bench.shelf), second = try #require(unread.keeper.addPlace(name: "Peru", at: peru))
        #expect(unread.keeper.places == [place, second], "an add before the first read keeps the places already kept")
        await unread.settle()
    }

    /// A square that came by itself is the automatic row's, and an added place over it takes it.
    @Test func whatCameByItselfIsCountedApart() async throws {
        let bench = try Bench(), keeper = bench.keeper
        keeper.want([colorado])
        await bench.settle()
        let bytes = try offered([coloradoTopo]).bytes
        #expect(keeper.places.isEmpty && keeper.automaticTopoBytes == bytes && keeper.topoBytes == bytes)
        let place = try await bench.add("Colorado", at: colorado)
        #expect(keeper.status(of: place) == .here(bytes: bytes) && keeper.automaticTopoBytes == 0 && keeper.topoBytes == bytes)
    }

    /// A decoy is shown no place and no size, and can delete none; they are back when it ends.
    @Test func aDecoyShowsNoPlacesAndNoSizes() async throws {
        let bench = try Bench(), keeper = bench.keeper, place = try await bench.add("Colorado", at: colorado)
        bench.decoy.isOn = true
        #expect(keeper.visiblePlaces.isEmpty && keeper.visibleSizes.isEmpty)
        #expect(keeper.status(of: place) == .here(bytes: 0) && keeper.topoBytes == 0 && keeper.automaticTopoBytes == 0 && keeper.worldBytes == 0)
        #expect(!keeper.removePlace(place.id, keeping: []) && bench.written == [place] && bench.kept == [coloradoTopo])
        keeper.retryTopo()
        #expect(keeper.topo.task == nil)
        bench.decoy.isOn = false
        #expect(keeper.visiblePlaces == [place] && keeper.visibleSizes.keys.contains(coloradoTopo) && keeper.topoBytes > 0)
    }

    /// Delete maps takes the places with the maps, in memory and on the shelf.
    @Test func deletingTheMapsForgetsThePlaces() async throws {
        let bench = try Bench(), keeper = bench.keeper
        _ = try await bench.add("Colorado", at: colorado)
        #expect(keeper.offersDelete && keeper.deleteMaps())
        #expect(keeper.places.isEmpty && keeper.sizes.isEmpty && bench.shelf.placesData() == nil && bench.shelf.isEmpty)
        #expect(keeper.topoBytes == 0 && keeper.topoRun == .idle)
        let next = try Bench(shelf: bench.shelf)
        await next.keeper.loadIfNeeded()
        #expect(next.keeper.places.isEmpty)
        let again = try await bench.add("Colorado", at: colorado)
        #expect(bench.kept == [coloradoTopo] && keeper.places == [again], "a place may be added again")
        #expect(keeper.forgetEverything() && keeper.places.isEmpty && bench.shelf.placesData() == nil)
    }

    /// Deleting a place takes its own squares and leaves the ones another place or an automatic place needs.
    @Test func removingAPlaceDeletesOnlyItsOwnSquares() async throws {
        let bench = try Bench(), keeper = bench.keeper
        let both = try await bench.add("Both", at: peru), east = try await bench.add("East", at: peruEast)
        let far = try await bench.add("Colorado", at: colorado)
        let eastBytes = try offered([peruEastTopo]).bytes, farBytes = try offered([coloradoTopo]).bytes
        let bothBytes = try offered([peruTopo, peruEastTopo]).bytes
        #expect(bench.kept == [peruTopo, peruEastTopo, coloradoTopo])
        #expect(!keeper.removePlace(UUID(), keeping: []) && keeper.places.count == 3)
        #expect(keeper.removePlace(both.id, keeping: [colorado]))
        #expect(bench.kept == [peruEastTopo, coloradoTopo] && keeper.places == [east, far] && bench.written == [east, far])
        #expect(keeper.sizes == bench.shelf.sizes() && keeper.status(of: east) == .here(bytes: eastBytes))
        #expect(keeper.removePlace(far.id, keeping: [colorado]))
        #expect(bench.kept == [peruEastTopo, coloradoTopo], "home still needs it")
        #expect(keeper.automaticTopoBytes == farBytes)
        #expect(keeper.removePlace(east.id, keeping: []) && bench.kept == [coloradoTopo] && keeper.places.isEmpty && bench.written.isEmpty)
        let requests = bench.host.requests.count
        let back = try await bench.add("Both", at: peru)
        #expect(bench.kept == [peruTopo, peruEastTopo, coloradoTopo] && bench.host.requests.count > requests, "a deleted square is asked for again")
        #expect(keeper.status(of: back) == .here(bytes: bothBytes))
    }

    /// An added place brings the watch's squares alone: no World region, whatever the World edition offers there.
    @Test func anAddedPlaceNeverAsksForAWorldRegion() async throws {
        let square = MapStoreSquare.world(containing: colorado)
        let world = MapStoreTestEdition(squares: [(square, try mapStoreRegionFile())]), bench = try Bench(world: world)
        #expect(bench.keeper.addPlace(name: "Colorado", at: colorado) != nil)
        #expect(bench.keeper.task == nil, "no World download started")
        await bench.settle()
        bench.keeper.want([])
        #expect(bench.keeper.task == nil)
        await bench.settle()
        #expect(bench.keeper.regions.isEmpty && bench.keeper.worldBytes == 0 && bench.kept == [coloradoTopo])
        let names = try offered([coloradoTopo]).names
        #expect(Set(bench.asked) == names, "only the topographic files")
        bench.keeper.want([colorado])
        await bench.settle()
        #expect(bench.keeper.regions.map(\.square) == [square] && bench.keeper.worldBytes > 0, "a home there does bring the region")
    }

    /// Without the watch app nothing is asked for an added place; it stands as here with nothing.
    @Test func withoutTheWatchAppAnAddedPlaceAsksForNothing() throws {
        let bench = try Bench()
        bench.watch.isOn = false
        let place = try #require(bench.keeper.addPlace(name: "Colorado", at: colorado))
        #expect(bench.keeper.topo.task == nil && bench.host.requests.isEmpty)
        #expect(bench.keeper.status(of: place) == .here(bytes: 0) && bench.keeper.topoRun == .idle)
    }

    /// A download that fails rests: waiting when nothing could be reached, failed otherwise; "Try again" starts it anew.
    @Test func aFailedDownloadWaitsOrFailsAndMayBeTriedAgain() async throws {
        let unreachable = try Bench(hasEdition: false), waiting = try await unreachable.add("Colorado", at: colorado)
        #expect(unreachable.keeper.topoRun == .resting(unreachable: true) && unreachable.keeper.status(of: waiting) == .waiting)
        #expect(unreachable.keeper.topo.lastFailure == .unreachable)

        let retired = try Bench(files: [:]), failed = try await retired.add("Colorado", at: colorado)
        #expect(retired.keeper.topoRun == .resting(unreachable: false) && retired.keeper.status(of: failed) == .failed)
        #expect(retired.keeper.topo.lastFailure == .retired)
        let asked = retired.asked.count
        retired.keeper.want([colorado])
        #expect(retired.keeper.topo.task == nil, "it rests")
        retired.keeper.retryTopo()
        #expect(retired.keeper.topo.task != nil && retired.keeper.topo.lastFailure == nil)
        if case .fetching = retired.keeper.topoRun {} else { Issue.record("not fetching: \(retired.keeper.topoRun)") }
        await retired.settle()
        #expect(retired.asked.count > asked && retired.keeper.status(of: failed) == .failed)
        retired.keeper.choose(.download)
        #expect(retired.keeper.topoRun == .idle && retired.keeper.status(of: failed) == .here(bytes: 0), "a new answer forgets the rest")
    }
}

/// What the Offline maps page shows for a keeper, and how it writes sizes (watch plan step 10c, build step 10).
@MainActor
struct OfflineMapsPageTests {
    /// A keeper over an empty shelf that asks nobody.
    private func keeper(decoy: Bool = false) throws -> MapStoreKeeper {
        MapStoreKeeper(shelf: freshMapShelf(), source: MapEditionTestSource(), defaults: try freshMapDefaults(), bringsLand: false,
                       bringsTopo: false, isDecoy: { decoy })
    }

    /// Without Fernlet on a paired watch there is no trail section and no trail storage line (owner's pick 17 A).
    @Test func withoutTheWatchAppThereIsNoTrailSection() throws {
        let model = WatchTopoFeature.$testOverride.withValue(true) {
            OfflineMapsModel(keeper: try? keeper(), hasWatchApp: false)
        }
        #expect(model?.trail == nil && model?.storage?.trailBytes == nil && model?.storage != nil)
    }

    /// With it, the section is there even with no place added, and the storage has its line.
    @Test func withTheWatchAppTheTrailSectionShows() throws {
        let model = WatchTopoFeature.$testOverride.withValue(true) {
            OfflineMapsModel(keeper: try? keeper(), hasWatchApp: true)
        }
        #expect(model?.trail == OfflineMapsModel.Trail(automaticBytes: 0, places: []) && model?.storage?.trailBytes == 0)
    }

    /// With the feature off nothing of the trail maps shows, whatever the watch has.
    @Test func switchedOffThereIsNoTrailSection() throws {
        let model = WatchTopoFeature.$testOverride.withValue(false) {
            OfflineMapsModel(keeper: try? keeper(), hasWatchApp: true)
        }
        #expect(model?.trail == nil && model?.storage?.trailBytes == nil)
    }

    /// A decoy shows the switch and nothing of the maps.
    @Test func aDecoyShowsNoMaps() throws {
        let model = WatchTopoFeature.$testOverride.withValue(true) {
            OfflineMapsModel(keeper: try? keeper(decoy: true), hasWatchApp: true, isDecoy: true)
        }
        #expect(model?.trail == nil && model?.storage == nil && model?.totalBytes == 0)
    }

    /// The drawings' sizes add up: the row's total is the World map's and the trail maps' together.
    @Test func theScenesAddUp() {
        let model = OfflineMapsTestScenes.model(named: "auto")
        #expect(model.totalBytes == 26_300_000)
        #expect(OfflineMapsTestScenes.names.allSatisfy { OfflineMapsTestScenes.model(named: $0).storage != nil })
    }

    /// Sizes are written short, and a download's two sizes share one unit.
    @Test func sizesReadAsTheDrawings() {
        let english = Locale(identifier: "en_US")
        #expect(OfflineMapsCopy.size(5_300_000, locale: english) == "5.3 MB")
        let sizes = OfflineMapsCopy.progress(done: 1_500_000, of: 5_300_000, locale: english)
        #expect(sizes.done == "1.5" && sizes.total == "5.3 MB")
        let spanish = OfflineMapsCopy.progress(done: 1_500_000, of: 5_300_000, locale: Locale(identifier: "es_ES"))
        #expect(spanish.done == "1,5" && spanish.total == "5,3 MB")
        // Nothing to come yet still reads as a size.
        #expect(OfflineMapsCopy.progress(done: 0, of: 0, locale: english).total == "0.0 MB")
    }
}
