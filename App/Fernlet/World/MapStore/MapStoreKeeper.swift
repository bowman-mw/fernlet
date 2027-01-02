import FernletFoundation
import Foundation
import Observation
import WorldMapStore

/// The downloaded maps (owner, 2026-12-27): the person's choice, the regions on this iPhone, and which to ask for next.
///
/// Regions are asked for from where the person is or is going, never from what the map shows
/// (`FernletStore+MapRegions`): a home, a flight's arrival airport when the flight is added, the ground about 100 km
/// ahead of a drive. So scrolling the map fetches nothing. Nothing is asked for, from Apple or the map host, until the
/// person chose "Download maps", nor ever in a decoy, which also shows no downloaded region: which regions are here says
/// where the person has been.
///
/// **Land files** (``WorldLandRegion``: heights, peaks and parks; heights build plan, step 6) come with the regions: for
/// the same places, at the same moments, behind the same answer, and they are hidden and deleted with them. They are
/// fetched after the World regions and apart from them, so a land file never holds a region back. Only where
/// ``WorldHeightsFeature`` is on: elsewhere, nothing asks for one or opens one. Three more are bundled for a field trial
/// (``WorldTrialLand``) and shown with them.
///
/// **The watch's topographic squares** are ``topo``'s: told the same places at the same moments, stopped and deleted with
/// the regions, and fetched in a run of their own, so one that fails or takes long holds back neither of the others.
///
/// **The Offline maps page** (watch plan, step 10c, build step 10) reads the rest: the places the person added for the
/// watch's trail maps (``addPlace(name:at:)``, kept on the shelf and deleted with the maps), what each weighs and how it
/// stands (``status(of:)``), and the sizes of what is here. An added place goes to ``topo`` alone: it never brings a
/// World region or a land file (owner pick 18 A). A decoy is shown no place and no size, and can add or delete none.
@MainActor
@Observable
final class MapStoreKeeper {
    /// How far ahead of a drive the next region is asked for, in metres.
    nonisolated static let aheadMetres = 100_000.0
    /// How long after a failed fetch the next may start.
    nonisolated static let restAfterFailure: TimeInterval = 15 * 60
    /// The most points one ask may name.
    nonisolated static let maxPoints = 64
    /// The most fetches one run makes: each brings what was asked for while the last ran.
    nonisolated static let maxRounds = 16

    /// The person's answer.
    private(set) var choice: MapsChoice
    /// The regions on this iPhone. A screen draws ``visibleRegions``.
    private(set) var regions: [WorldMapRegion] = []
    /// The land files on this iPhone, still packed. A map reads ``visibleLand``.
    private(set) var land: [WorldLandRegion] = []
    /// The land files bundled for the field trial (``WorldTrialLand``), once ``openTrialLand()`` ran. Never on the shelf, so
    /// deleting maps leaves them.
    private(set) var trialLand: [WorldLandRegion] = []
    /// The places the person added for the watch's trail maps, oldest first. A screen draws ``visiblePlaces``.
    private(set) var places: [OfflinePlace] = []
    /// The bytes of every kept file's data by its square (``MapStoreShelf/sizes()``). A screen reads ``visibleSizes``.
    private(set) var sizes: [MapStoreSquare: Int] = [:]
    /// What the topographic download was doing when ``topo`` last said it changed.
    private(set) var topoRun: OfflineRun = .idle

    /// Runs after ``regions`` changed.
    @ObservationIgnored var onRegionsChanged: (@MainActor () -> Void)?
    /// Runs after ``land`` changed.
    @ObservationIgnored var onLandChanged: (@MainActor () -> Void)?
    /// Runs after the person answered ``choose(_:)``, with the answer.
    @ObservationIgnored var onChoice: (@MainActor (MapsChoice) -> Void)?

    @ObservationIgnored private let shelf: MapStoreShelf
    @ObservationIgnored private let source: any MapEditionSource
    @ObservationIgnored private let transport: any MapStoreTransporting
    @ObservationIgnored private let pace: MapStorePace
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let isDecoy: @MainActor () -> Bool
    /// Whether land files are asked for and opened.
    @ObservationIgnored private let bringsLand: Bool
    /// Opens the land files bundled for the field trial. A keeper made without it (tests) has none.
    @ObservationIgnored private let trialLandFiles: @Sendable () -> [WorldLandRegion]
    @ObservationIgnored private var checksums: [MapStoreSquare: Data] = [:]
    @ObservationIgnored private var wanted: Set<MapStoreSquare> = []
    /// The squares this launch already held against the newest edition: here and current, or not on offer. A drive names
    /// its square with every reading, so these are not looked at again.
    @ObservationIgnored private var settled: Set<MapStoreSquare> = []
    /// The watch's topographic squares: for a person with the Fernlet watch app, where ``WatchTopoFeature`` is on.
    @ObservationIgnored let topo: MapStoreTopoKeeper
    /// The download under way; a test waits on it.
    @ObservationIgnored private(set) var task: Task<Void, Never>?
    /// Which run ``task`` is, so one that was stopped doesn't clear the next.
    @ObservationIgnored private var run = 0
    /// How often the maps were deleted, so sizes read before a delete are not shown after it.
    @ObservationIgnored private var deletes = 0
    /// The layers let be after a failed fetch, and until when.
    @ObservationIgnored private var resting: [MapStoreSquare.Layer: Date] = [:]
    /// Whether this launch read the shelf.
    @ObservationIgnored private var isLoaded = false
    /// Whether this launch asked Apple for the newest edition.
    @ObservationIgnored private var askedForNewest = false
    /// The added places as they are kept; ``places`` shows them.
    @ObservationIgnored private var book = OfflinePlaceBook()
    /// Whether this launch read the added places, or emptied them with the maps.
    @ObservationIgnored private var hasBook = false

    /// A keeper over `shelf`, reading the answer from `defaults`. A test passes its own `pace`, so suites share no count.
    /// `hasWatchApp` says whether a paired Apple Watch has Fernlet now.
    init(shelf: MapStoreShelf, source: any MapEditionSource, transport: any MapStoreTransporting = EphemeralMapStoreTransport(),
         pace: MapStorePace = .shared, defaults: UserDefaults = .standard, bringsLand: Bool = WorldHeightsFeature.isOn,
         topoSource: any MapEditionSource = AppleHostedTopoEdition(), bringsTopo: Bool = WatchTopoFeature.isOn,
         trialLandFiles: @escaping @Sendable () -> [WorldLandRegion] = { [] },
         hasWatchApp: @escaping @MainActor () -> Bool = { false }, isDecoy: @escaping @MainActor () -> Bool) {
        self.shelf = shelf
        self.source = source
        self.transport = transport
        self.pace = pace
        self.defaults = defaults
        self.isDecoy = isDecoy
        self.bringsLand = bringsLand
        self.trialLandFiles = trialLandFiles
        choice = WorldMapPreferences.mapsChoice(in: defaults)
        topo = MapStoreTopoKeeper(shelf: shelf, source: topoSource, transport: transport, pace: pace, isOn: bringsTopo,
                                  hasWatchApp: hasWatchApp, isDecoy: isDecoy)
        topo.choice = { [weak self] in self?.choice ?? .notAsked }
        topo.worldDownload = { [weak self] in self?.task }
        topo.onChanged = { [weak self] in self?.topoChanged() }
        topo.onKept = { [weak self] in await self?.refreshSizes() }
    }

    /// A download still running ends with the keeper (the memory wall's ML1).
    isolated deinit {
        task?.cancel()
    }

    /// The regions a screen may draw now: none in a decoy.
    var visibleRegions: [WorldMapRegion] { isDecoy() ? [] : regions }

    /// The land files a map may read now: the downloaded ones, then the bundled ones of other squares; none in a decoy. A
    /// downloaded file wins over the bundled one of its square: it is the newer, and two would draw each peak and park twice.
    var visibleLand: [WorldLandRegion] {
        guard !isDecoy() else { return [] }
        let downloaded = Set(land.map(\.square))
        return land + trialLand.filter { !downloaded.contains($0.square) }
    }

    /// The added places a screen may list now: none in a decoy.
    var visiblePlaces: [OfflinePlace] { isDecoy() ? [] : places }

    /// The sizes a screen may show now: none in a decoy.
    var visibleSizes: [MapStoreSquare: Int] { isDecoy() ? [:] : sizes }

    /// Whether Settings may offer to delete maps: some are here, and this is no decoy.
    var offersDelete: Bool { !isDecoy() && !shelf.isEmpty }

    /// Reads the regions kept on this iPhone, once a launch. They draw whatever the answer is now: turning downloads off
    /// keeps the maps already here until the person deletes them.
    func loadIfNeeded() async {
        guard !isLoaded else { return }
        await load()
    }

    /// Opens the land files bundled for the field trial, off the main actor, and hands them to the maps. Once a launch,
    /// whatever the answer to "Download maps" is; it asks for nothing.
    func openTrialLand() async {
        guard trialLand.isEmpty else { return }
        let files = trialLandFiles
        trialLand = await Task.detached(priority: .utility) { files() }.value
        guard !trialLand.isEmpty else { return }
        onLandChanged?()
    }

    /// Reads the shelf off the main actor, again when it was emptied meanwhile.
    private func load() async {
        let shelf = shelf, bringsLand = bringsLand
        // Bounded: two reads; a third change in that time is read by the change's own load.
        for _ in 0..<2 {
            let visit = shelf.visit
            let (read, sizes, places) = await Task.detached(priority: .utility) {
                let rows = shelf.regions(of: [.world, .land]).map { (square: $0.square, sum: MapStoreEdition.checksum(of: $0.data),
                                       region: WorldMapRegion(data: $0.data, square: $0.square),
                                       land: bringsLand ? WorldLandRegion(data: $0.data, square: $0.square) : nil) }
                return (rows, shelf.sizes(), shelf.placesData())
            }.value
            guard shelf.visit == visit else { continue }
            isLoaded = true
            if self.sizes != sizes { self.sizes = sizes }
            takeBook(places)
            let before = checksums
            checksums = Dictionary(read.map { ($0.square, $0.sum) }, uniquingKeysWith: { _, last in last })
            // A land file's arrival leaves the regions as they are, so the maps aren't drawn again for it, nor the other
            // way round.
            let isChanged = { (layer: MapStoreSquare.Layer) in
                before.filter { $0.key.layer == layer } != self.checksums.filter { $0.key.layer == layer }
            }
            if isChanged(.world) { show(read.compactMap(\.region)) }
            if isChanged(.land) { show(land: read.compactMap(\.land)) }
            return
        }
    }

    private func show(_ regions: [WorldMapRegion]) {
        guard !(self.regions.isEmpty && regions.isEmpty) else { return }
        self.regions = regions
        onRegionsChanged?()
    }

    private func show(land: [WorldLandRegion]) {
        guard !(self.land.isEmpty && land.isEmpty) else { return }
        self.land = land
        onLandChanged?()
    }

    /// Records the answer. "Use standard maps" stops a download under way.
    func choose(_ answer: MapsChoice) {
        choice = answer
        WorldMapPreferences.setMapsChoice(answer, in: defaults)
        onChoice?(answer)
        resting = [:]
        topo.forgetRest()
        guard answer != .download else { return }
        stop()
    }

    /// Deletes the downloaded maps, and stops a download under way; whether they are gone. Kept on screen when they
    /// could not be deleted.
    @discardableResult
    func deleteMaps() -> Bool {
        stop()
        settled = []
        topo.forgetSettled()
        guard shelf.remove() else { return false }
        checksums = [:]
        show([])
        show(land: [])
        // The added places' file went with the folder.
        book = OfflinePlaceBook()
        hasBook = true
        deletes += 1
        if !places.isEmpty { places = [] }
        if !sizes.isEmpty { sizes = [:] }
        return true
    }

    /// Delete everything: the maps and, in memory, the answer (`WorldMapPreferences.clearAll` removes the saved one).
    /// Whether the maps are gone.
    func forgetEverything() -> Bool {
        choice = .notAsked
        return deleteMaps()
    }

    /// Asks for the regions round `points`, and their land files where those are on, if the person chose downloads and
    /// they are not here yet. Some places have only one of the two: dry land without a river or a road has no region.
    func want(_ points: [GeoPoint], now: Date = Date()) {
        guard choice == .download, !isDecoy() else { return }
        let places = points.prefix(Self.maxPoints).filter(\.isValid)
        // The added places go to the topographic squares alone, never to `wanted` below.
        topo.want(places + book.places.map(\.point), now: now)
        wanted.formUnion(places.map(MapStoreSquare.world(containing:)))
        if bringsLand { wanted.formUnion(places.map(MapStoreSquare.land(containing:))) }
        wanted.subtract(settled)
        resting = resting.filter { $0.value > now }
        guard task == nil, wanted.contains(where: { resting[$0.layer] == nil }) else { return }
        run += 1
        let mine = run
        task = Task { [weak self] in
            await self?.bringWanted()
            self?.ended(mine)
        }
    }

    /// Asks for the region under `point` and the one ``aheadMetres`` along a drive heading `course` degrees from north.
    func wantAhead(of point: GeoPoint, course: Double, now: Date = Date()) {
        want([point, Self.ahead(of: point, course: course)], now: now)
    }

    /// The point ``aheadMetres`` from `point` toward `course`.
    nonisolated static func ahead(of point: GeoPoint, course: Double) -> GeoPoint {
        let angle = course * .pi / 180
        return point.offset(east: sin(angle) * aheadMetres, north: cos(angle) * aheadMetres)
    }

    // MARK: The Offline maps page

    /// Adds a place called `name` at `point`, keeps the list, and asks for the place's topographic squares. Nil, and
    /// nothing kept or asked for, in a decoy, unless the person chose "Download maps", when the list is full or could not
    /// be kept, and for a name or a point the book refuses (``OfflinePlaceBook/add(name:at:id:)``).
    @discardableResult
    func addPlace(name: String, at point: GeoPoint) -> OfflinePlace? {
        guard choice == .download, !isDecoy() else { return nil }
        openBookNow()
        var next = book
        guard let place = next.add(name: name, at: point), save(next) else { return nil }
        topo.want([place.point])
        return place
    }

    /// What the topographic edition offers round `point`, before the person taps Download on the Add a place screen:
    /// the squares and their bytes, none, or unknown. Unknown, with nobody asked, in a decoy and unless the person chose
    /// "Download maps". It asks the map host for nothing and adds nothing (``MapStoreTopoKeeper/offer(round:)``).
    func offer(round point: GeoPoint) async -> OfflineOffer {
        guard choice == .download, !isDecoy() else { return .unknown }
        return await topo.offer(round: point)
    }

    /// Deletes the added place `id`: from the list, and from the shelf those of its squares that no other added place
    /// and none of `automatic` (`FernletStore.worldMapPoints()`) needs. Whether the place is off the list; a square that
    /// could not be deleted stays counted with the ones that came by themselves. Refused in a decoy.
    @discardableResult
    func removePlace(_ id: UUID, keeping automatic: [GeoPoint]) -> Bool {
        guard !isDecoy() else { return false }
        openBookNow()
        var next = book
        guard let place = next.remove(id), save(next) else { return false }
        let squares = OfflinePlaceRules.removable(with: place, others: next.places, keeping: automatic)
        topo.forget(squares)
        guard shelf.remove(squares) else { return true }
        let left = sizes.filter { !squares.contains($0.key) }
        if left.count != sizes.count { sizes = left }
        return true
    }

    /// Tries the added places' squares again at once, after a download that failed: the page's "Try again".
    func retryTopo(now: Date = Date()) {
        topo.forgetRest()
        guard choice == .download, !isDecoy() else { return }
        openBookNow()
        topo.want(book.places.map(\.point), now: now)
    }

    /// How the added `place` stands: here, downloading, waiting for a connection, or failed. Here with nothing in a decoy.
    func status(of place: OfflinePlace) -> OfflinePlaceStatus {
        guard !isDecoy() else { return .here(bytes: 0) }
        let share = OfflinePlaceRules.shares(of: places, sizes: sizes).places[place.id] ?? 0
        return OfflinePlaceRules.status(pending: topo.pending(of: OfflinePlaceRules.squares(of: place)), share: share, run: topoRun)
    }

    /// The bytes of the topographic squares that came by themselves (home, hotel, trip, flight): all that no added place
    /// takes. 0 in a decoy.
    var automaticTopoBytes: Int {
        isDecoy() ? 0 : OfflinePlaceRules.shares(of: places, sizes: sizes).automatic
    }

    /// The bytes of the World map here: its regions and their land files. 0 in a decoy.
    var worldBytes: Int { bytes(of: [.world, .land]) }

    /// The bytes of the watch's topographic squares here, added places' and automatic ones alike. 0 in a decoy.
    var topoBytes: Int { bytes(of: [.topo]) }

    /// The bytes kept of `layers`, or 0 in a decoy.
    private func bytes(of layers: Set<MapStoreSquare.Layer>) -> Int {
        guard !isDecoy() else { return 0 }
        return sizes.filter { layers.contains($0.key.layer) }.values.reduce(0, +)
    }

    /// Takes the added places as this launch's first read of the shelf found them, and asks for their squares. Later
    /// reads change nothing: the book in memory is the newer.
    private func takeBook(_ data: Data?) {
        guard !hasBook else { return }
        hasBook = true
        guard let read = data.flatMap(OfflinePlaceBook.init(data:)), !read.places.isEmpty else { return }
        book = read
        places = read.places
        guard choice == .download, !isDecoy() else { return }
        topo.want(read.places.map(\.point))
    }

    /// Reads the added places here and now when this launch has not yet, before the list is changed: the file is a few
    /// kilobytes, and the person is waiting on their tap.
    private func openBookNow() {
        guard !hasBook else { return }
        takeBook(shelf.placesData())
    }

    /// Keeps `next` on the shelf and shows it; whether it was written. The book stays as it was when it was not.
    private func save(_ next: OfflinePlaceBook) -> Bool {
        guard shelf.keepPlaces(next.data, visit: shelf.visit) else { return false }
        book = next
        places = next.places
        return true
    }

    /// The topographic keeper changed: shows what its download is doing now.
    private func topoChanged() {
        let next = topo.state()
        guard next != topoRun else { return }
        topoRun = next
    }

    /// Reads the sizes again off the main actor, after squares were kept. Dropped when the maps were deleted meanwhile.
    private func refreshSizes() async {
        let shelf = shelf, before = deletes
        let read = await Task.detached(priority: .utility) { shelf.sizes() }.value
        guard deletes == before, read != sizes else { return }
        sizes = read
    }

    // MARK: Downloading

    /// Stops the download, refuses what it still writes, and forgets what was waiting.
    private func stop() {
        task?.cancel()
        task = nil
        topo.stop()
        shelf.refuseLateWrites()
        wanted = []
    }

    private func ended(_ mine: Int) {
        guard run == mine else { return }
        task = nil
    }

    /// Whether the download under way may go on.
    private var mayGoOn: Bool { !Task.isCancelled && choice == .download && !isDecoy() }

    /// Brings the waiting regions: from the edition here, or after asking Apple for the newest when there is none or the
    /// host has retired it. Apple is asked at most twice a run.
    private func bringWanted() async {
        await loadIfNeeded()
        guard mayGoOn else { return }
        if !askedForNewest {
            askedForNewest = true
            await askForNewest()
        }
        var mayAskAgain = true
        // Bounded: maxRounds.
        for _ in 0..<Self.maxRounds {
            guard mayGoOn else { return }
            guard let edition = await openEdition() else { return rest() }
            let round = wanted.filter { resting[$0.layer] == nil }
            let missing = round.filter { square in edition.squares[square].map { $0.checksum != checksums[square] } ?? false }
            settle(round.subtracting(missing))
            guard mayGoOn, !missing.isEmpty else { return }
            guard let client = MapStoreClient(choice: choice, edition: edition, transport: transport, pace: pace) else { return }
            let visit = shelf.visit
            let batch = Self.batch(of: missing, in: edition)
            let fetch = await client.fetch(batch)
            guard mayGoOn else { return }
            await keep(fetch.squares, visit: visit)
            // One the shelf could not keep is let be too: asking again would only download it again.
            settle(Set(fetch.squares.keys))
            guard let failure = fetch.failure else { continue }
            FernletAuditLog.log("worldMap.mapStore.fetchFailed", context: ["error": "\(failure)"])
            guard failure == .retired, mayAskAgain else {
                rest(after: batch)
                continue
            }
            mayAskAgain = false
            settled = []
            await askForNewest()
        }
    }

    private func settle(_ squares: Set<MapStoreSquare>) {
        settled.formUnion(squares)
        wanted.subtract(squares)
    }

    /// What one fetch brings of `missing`: World regions while any wait, then land files, as many as fit in
    /// ``MapStoreClient/maxFilesPerFetch`` files. The rest wait for the next round. Bounded: the missing squares.
    private static func batch(of missing: Set<MapStoreSquare>, in edition: MapStoreEdition) -> Set<MapStoreSquare> {
        let regions = missing.filter { $0.layer != .land }
        var batch: Set<MapStoreSquare> = [], room = MapStoreClient.maxFilesPerFetch
        for square in regions.isEmpty ? missing : regions {
            guard let files = edition.squares[square].map(edition.parts(of:)), files <= room else { continue }
            batch.insert(square)
            room -= files
        }
        return batch
    }

    /// Lets a failed download be until ``restAfterFailure`` has passed. What was waiting still waits.
    private func rest() {
        for layer in MapStoreSquare.Layer.allCases { resting[layer] = Date().addingTimeInterval(Self.restAfterFailure) }
    }

    /// Lets everything be after World regions failed, and land files alone after those did: one land file that will not
    /// come never holds a region back.
    private func rest(after batch: Set<MapStoreSquare>) {
        guard batch.allSatisfy({ $0.layer == .land }) else { return rest() }
        resting[.land] = Date().addingTimeInterval(Self.restAfterFailure)
    }

    private func askForNewest() async {
        do {
            try await source.requestNewest()
        } catch {
            FernletAuditLog.log("worldMap.mapStore.editionRequestFailed")
        }
    }

    private func openEdition() async -> MapStoreEdition? {
        let source = source
        return await Task.detached(priority: .utility) { () -> MapStoreEdition? in
            guard let data = source.localEdition() else { return nil }
            do {
                return try MapStoreEdition(data: data)
            } catch {
                FernletAuditLog.log("worldMap.mapStore.editionRefused")
                return nil
            }
        }.value
    }

    /// Keeps the downloaded `squares` that read as what they were asked for as, and draws them.
    private func keep(_ squares: [MapStoreSquare: Data], visit: Int) async {
        guard !squares.isEmpty else { return }
        let shelf = shelf
        await Task.detached(priority: .utility) {
            // Bounded: the squares one fetch brings.
            for (square, data) in squares where Self.reads(data, as: square) {
                shelf.keep(MapStoreShelf.Region(square: square, data: data), visit: visit)
            }
        }.value
        await load()
    }

    /// Whether the reader of `square`'s layer takes `data`.
    private nonisolated static func reads(_ data: Data, as square: MapStoreSquare) -> Bool {
        switch square.layer {
        case .world: WorldMapRegion(data: data, square: square) != nil
        case .land: WorldLandRegion(data: data, square: square) != nil
        case .trails, .topo: false
        }
    }
}

nonisolated extension MapStoreSquare {
    /// The side of a World region and of its land file, in half degrees: 5 x 5 degrees.
    static let worldSide = 10

    /// The World region `point` is in.
    static func world(containing point: GeoPoint) -> MapStoreSquare { region(of: .world, containing: point) }

    /// The land file of the region `point` is in.
    static func land(containing point: GeoPoint) -> MapStoreSquare { region(of: .land, containing: point) }

    /// The region `point` is in, as a square of `layer`.
    private static func region(of layer: Layer, containing point: GeoPoint) -> MapStoreSquare {
        let corner = { (degrees: Double, limit: Int) -> Int in
            min(max(Int((degrees * 2 / Double(worldSide)).rounded(.down)) * worldSide, -limit), limit - worldSide)
        }
        let longitude = point.longitude - 360 * ((point.longitude + 180) / 360).rounded(.down)
        return MapStoreSquare(layer: layer, south: corner(point.latitude, 180), west: corner(longitude, 360), side: worldSide)
    }
}
