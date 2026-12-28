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

    /// Runs after ``regions`` changed.
    @ObservationIgnored var onRegionsChanged: (@MainActor () -> Void)?

    @ObservationIgnored private let shelf: MapStoreShelf
    @ObservationIgnored private let source: any MapEditionSource
    @ObservationIgnored private let transport: any MapStoreTransporting
    @ObservationIgnored private let pace: MapStorePace
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let isDecoy: @MainActor () -> Bool
    @ObservationIgnored private var checksums: [MapStoreSquare: Data] = [:]
    @ObservationIgnored private var wanted: Set<MapStoreSquare> = []
    /// The squares this launch already held against the newest edition: here and current, or not on offer. A drive names
    /// its square with every reading, so these are not looked at again.
    @ObservationIgnored private var settled: Set<MapStoreSquare> = []
    /// The download under way; a test waits on it.
    @ObservationIgnored private(set) var task: Task<Void, Never>?
    /// Which run ``task`` is, so one that was stopped doesn't clear the next.
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var restUntil = Date.distantPast
    /// Whether this launch read the shelf.
    @ObservationIgnored private var isLoaded = false
    /// Whether this launch asked Apple for the newest edition.
    @ObservationIgnored private var askedForNewest = false

    /// A keeper over `shelf`, reading the answer from `defaults`. A test passes its own `pace`, so suites share no count.
    init(shelf: MapStoreShelf, source: any MapEditionSource, transport: any MapStoreTransporting = EphemeralMapStoreTransport(),
         pace: MapStorePace = .shared, defaults: UserDefaults = .standard, isDecoy: @escaping @MainActor () -> Bool) {
        self.shelf = shelf
        self.source = source
        self.transport = transport
        self.pace = pace
        self.defaults = defaults
        self.isDecoy = isDecoy
        choice = WorldMapPreferences.mapsChoice(in: defaults)
    }

    /// A download still running ends with the keeper (the memory wall's ML1).
    isolated deinit {
        task?.cancel()
    }

    /// The regions a screen may draw now: none in a decoy.
    var visibleRegions: [WorldMapRegion] { isDecoy() ? [] : regions }

    /// Whether Settings may offer to delete maps: some are here, and this is no decoy.
    var offersDelete: Bool { !isDecoy() && !shelf.isEmpty }

    /// Reads the regions kept on this iPhone, once a launch. They draw whatever the answer is now: turning downloads off
    /// keeps the maps already here until the person deletes them.
    func loadIfNeeded() async {
        guard !isLoaded else { return }
        await load()
    }

    /// Reads the shelf off the main actor, again when it was emptied meanwhile.
    private func load() async {
        let shelf = shelf
        // Bounded: two reads; a third change in that time is read by the change's own load.
        for _ in 0..<2 {
            let visit = shelf.visit
            let read = await Task.detached(priority: .utility) {
                shelf.regions().map { (square: $0.square, sum: MapStoreEdition.checksum(of: $0.data),
                                       region: WorldMapRegion(data: $0.data, square: $0.square)) }
            }.value
            guard shelf.visit == visit else { continue }
            isLoaded = true
            checksums = Dictionary(read.map { ($0.square, $0.sum) }, uniquingKeysWith: { _, last in last })
            show(read.compactMap(\.region))
            return
        }
    }

    private func show(_ regions: [WorldMapRegion]) {
        guard !(self.regions.isEmpty && regions.isEmpty) else { return }
        self.regions = regions
        onRegionsChanged?()
    }

    /// Records the answer. "Use standard maps" stops a download under way.
    func choose(_ answer: MapsChoice) {
        choice = answer
        WorldMapPreferences.setMapsChoice(answer, in: defaults)
        restUntil = .distantPast
        guard answer != .download else { return }
        stop()
    }

    /// Deletes the downloaded maps, and stops a download under way; whether they are gone. Kept on screen when they
    /// could not be deleted.
    @discardableResult
    func deleteMaps() -> Bool {
        stop()
        settled = []
        guard shelf.remove() else { return false }
        checksums = [:]
        show([])
        return true
    }

    /// Delete everything: the maps and, in memory, the answer (`WorldMapPreferences.clearAll` removes the saved one).
    /// Whether the maps are gone.
    func forgetEverything() -> Bool {
        choice = .notAsked
        return deleteMaps()
    }

    /// Asks for the regions round `points`, if the person chose downloads and they are not here yet.
    func want(_ points: [GeoPoint], now: Date = Date()) {
        guard choice == .download, !isDecoy() else { return }
        wanted.formUnion(points.prefix(Self.maxPoints).filter(\.isValid).map(MapStoreSquare.world(containing:)))
        wanted.subtract(settled)
        guard !wanted.isEmpty, task == nil, now >= restUntil else { return }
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

    // MARK: Downloading

    /// Stops the download, refuses what it still writes, and forgets what was waiting.
    private func stop() {
        task?.cancel()
        task = nil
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
            let round = wanted
            let missing = round.filter { square in edition.squares[square].map { $0.checksum != checksums[square] } ?? false }
            settle(round.subtracting(missing))
            guard mayGoOn, !missing.isEmpty else { return }
            guard let client = MapStoreClient(choice: choice, edition: edition, transport: transport, pace: pace) else { return }
            let visit = shelf.visit
            let fetch = await client.fetch(missing)
            guard mayGoOn else { return }
            await keep(fetch.squares, visit: visit)
            // One the shelf could not keep is let be too: asking again would only download it again.
            settle(Set(fetch.squares.keys))
            guard let failure = fetch.failure else { continue }
            FernletAuditLog.log("worldMap.mapStore.fetchFailed", context: ["error": "\(failure)"])
            guard failure == .retired, mayAskAgain else { return rest() }
            mayAskAgain = false
            settled = []
            await askForNewest()
        }
    }

    private func settle(_ squares: Set<MapStoreSquare>) {
        settled.formUnion(squares)
        wanted.subtract(squares)
    }

    /// Lets a failed download be until ``restAfterFailure`` has passed. What was waiting still waits.
    private func rest() {
        restUntil = Date().addingTimeInterval(Self.restAfterFailure)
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

    /// Keeps the downloaded `squares` that read as regions, and draws them.
    private func keep(_ squares: [MapStoreSquare: Data], visit: Int) async {
        guard !squares.isEmpty else { return }
        let shelf = shelf
        await Task.detached(priority: .utility) {
            // Bounded: the squares one fetch brings.
            for (square, data) in squares where WorldMapRegion(data: data, square: square) != nil {
                shelf.keep(MapStoreShelf.Region(square: square, data: data), visit: visit)
            }
        }.value
        await load()
    }
}

nonisolated extension MapStoreSquare {
    /// The side of a World region, in half degrees: 5 x 5 degrees.
    static let worldSide = 10

    /// The World region `point` is in.
    static func world(containing point: GeoPoint) -> MapStoreSquare {
        let corner = { (degrees: Double, limit: Int) -> Int in
            min(max(Int((degrees * 2 / Double(worldSide)).rounded(.down)) * worldSide, -limit), limit - worldSide)
        }
        let longitude = point.longitude - 360 * ((point.longitude + 180) / 360).rounded(.down)
        return MapStoreSquare(layer: .world, south: corner(point.latitude, 180), west: corner(longitude, 360), side: worldSide)
    }
}
