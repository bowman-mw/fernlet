import FernletFoundation
import Foundation
import WorldMapStore

/// The Apple Watch's topographic squares on this iPhone (watch plan, step 10c): which to ask for, and opening one.
///
/// **Who may ask.** Only a build with ``WatchTopoFeature`` on, once the person chose "Download maps", while a paired watch
/// has the Fernlet app, and never in a decoy. All four are looked at again after every wait. Without them nothing is asked
/// of Apple or of the map host.
///
/// **For what.** ``MapStoreKeeper`` hands over the places it asks for itself, and never the map's camera. Each brings the
/// square degree it is in and the ones within ``neighbourMetres``. The edition (``MapStoreTopoEdition``) says which exist.
///
/// **Apart from the other maps.** It has its own edition, run and rest, and lets a World download under way finish before each
/// fetch, so nothing here holds a region or a land file back. The files are on the same shelf, so they are hidden and
/// deleted with the regions. Squares are megabytes, so none is held in memory: ``square(_:)`` opens one when it is wanted.
///
/// **What the Offline maps page reads.** ``offer(round:)`` says what a place would bring before it is added, ``state(now:)`` says whether a download is under way, how far its fetch is and
/// why the last one rests, ``pending(of:)`` which squares are still to come, and ``onChanged`` runs whenever either may
/// have changed. None of it asks for anything.
@MainActor
final class MapStoreTopoKeeper {
    /// How near a place a neighbouring square is asked for too, in metres: a hike may cross the edge.
    nonisolated static let neighbourMetres = 10_000.0
    /// The most files one fetch brings: enough for the largest square, few enough to hold in memory (32 MB).
    nonisolated static let filesPerFetch = MapStoreEdition.maxParts
    /// The most fetches one run makes.
    nonisolated static let maxRounds = 16

    /// The person's answer. ``MapStoreKeeper`` sets it.
    var choice: @MainActor () -> MapsChoice = { .notAsked }
    /// The World map's download under way, which goes first. ``MapStoreKeeper`` sets it.
    var worldDownload: @MainActor () -> Task<Void, Never>? = { nil }
    /// Runs when a download starts, ends, rests or is stopped, when squares were kept or forgotten, and as a fetch's
    /// files arrive: whenever ``state(now:)`` or ``pending(of:)`` may answer otherwise. ``MapStoreKeeper`` sets it.
    var onChanged: (@MainActor () -> Void)?
    /// Runs after a fetch's squares were kept, and is waited for, so the sizes are read before the download goes on.
    /// ``MapStoreKeeper`` sets it.
    var onKept: (@MainActor () async -> Void)?

    private let shelf: MapStoreShelf
    private let source: any MapEditionSource
    private let transport: any MapStoreTransporting
    private let pace: MapStorePace
    /// Whether topographic squares are asked for and opened.
    private let isOn: Bool
    private let hasWatchApp: @MainActor () -> Bool
    private let isDecoy: @MainActor () -> Bool
    private var wanted: Set<MapStoreSquare> = []
    /// The squares this launch already held against the edition: here and current, or not on offer.
    private var settled: Set<MapStoreSquare> = []
    /// The download under way; step 7 of the plan waits on it at Start, and so does a test.
    private(set) var task: Task<Void, Never>?
    /// Which run ``task`` is, so one that was stopped doesn't clear the next.
    private var run = 0
    /// Until when a failed download is let be.
    private var restsUntil: Date?
    /// Why the download rests: set where it rests, and nil again once a download starts or the rest is forgotten.
    private(set) var lastFailure: MapStoreError?
    /// The part of the fetch under way whose files arrived, 0 to 1.
    private var part = 0.0
    /// Which fetch ``part`` is of, so a file's late word of an earlier one is not counted.
    private var fetches = 0
    /// The bytes the edition says each waiting square is, as of the run's last look at the edition.
    private var offered: [MapStoreSquare: Int] = [:]
    /// Whether this launch asked Apple for the newest edition.
    private var askedForNewest = false

    /// A keeper over the World map's own `shelf`, `transport` and `pace`, with the topographic edition's `source`.
    init(shelf: MapStoreShelf, source: any MapEditionSource, transport: any MapStoreTransporting, pace: MapStorePace, isOn: Bool,
         hasWatchApp: @escaping @MainActor () -> Bool, isDecoy: @escaping @MainActor () -> Bool) {
        self.shelf = shelf
        self.source = source
        self.transport = transport
        self.pace = pace
        self.isOn = isOn
        self.hasWatchApp = hasWatchApp
        self.isDecoy = isDecoy
    }

    /// A download still running ends with the keeper (the memory wall's ML1).
    isolated deinit {
        task?.cancel()
    }

    /// How often a download was stopped: the answer changed, or the maps were deleted. Ground being cut for the watch from what
    /// was here before that is thrown away.
    private(set) var stops = 0

    /// Whether squares may be asked for now, and ground cut from them sent to the watch.
    var mayAsk: Bool { isOn && choice() == .download && hasWatchApp() && !isDecoy() }

    /// Whether the download under way may go on.
    private var mayGoOn: Bool { !Task.isCancelled && mayAsk }

    /// Asks for the squares round `places` (``MapStoreKeeper/want(_:now:)`` has checked them) that are not here yet.
    func want(_ places: [GeoPoint], now: Date = Date()) {
        guard mayAsk else { return }
        // Bounded: MapStoreKeeper.maxPoints and the added places, OfflinePlaceBook.maxPlaces.
        for place in places { wanted.formUnion(MapStoreSquare.topo(within: Self.neighbourMetres, of: place)) }
        wanted.subtract(settled)
        guard task == nil, !wanted.isEmpty, restsUntil.map({ $0 <= now }) ?? true else {
            // More may wait now than before.
            onChanged?()
            return
        }
        run += 1
        let mine = run
        lastFailure = nil
        part = 0
        task = Task { [weak self] in
            await self?.bringWanted()
            self?.ended(mine)
        }
        onChanged?()
    }

    /// The square kept for `square` (``WorldMapStore/MapStoreSquare/topo(containing:)``), opened off the main actor, or nil
    /// when it is not here, does not read, or this is a decoy.
    func square(_ square: MapStoreSquare) async -> WorldTopoSquare? {
        guard isOn, !isDecoy() else { return nil }
        let shelf = shelf
        let opened = await Task.detached(priority: .userInitiated) {
            shelf.region(for: square).flatMap { Self.opened($0.data, as: square) }
        }.value
        return isDecoy() ? nil : opened
    }

    /// Whether `square` was asked for and is neither here nor known not to be on offer.
    func mayStillCome(_ square: MapStoreSquare) -> Bool { wanted.contains(square) }

    /// Those of `squares` that were asked for and are neither here nor known not to be on offer.
    func pending(of squares: Set<MapStoreSquare>) -> Set<MapStoreSquare> { squares.intersection(wanted) }

    /// What the download is doing at `now`: resting while a failed one is let be, fetching while one is under way, else
    /// idle. Asks for nothing.
    func state(now: Date = Date()) -> OfflineRun {
        if let restsUntil, restsUntil > now { return .resting(unreachable: lastFailure == .unreachable) }
        return task == nil ? .idle : .fetching(part: part, offered: offered)
    }

    /// What the edition offers round `point`, for the Add a place screen before anything downloads. Reads the edition
    /// that is here; Apple is asked for the newest only while ``mayAsk`` holds, once a launch as for a download, and
    /// again when none is here. The map host is asked for nothing, and nothing is kept or waited for. Unknown where
    /// the squares are off, in a decoy, and for a point nowhere on the globe.
    func offer(round point: GeoPoint) async -> OfflineOffer {
        guard isOn, !isDecoy(), point.isValid else { return .unknown }
        if mayAsk, !askedForNewest {
            askedForNewest = true
            await askForNewest()
        }
        var edition = await openEdition()
        if edition == nil, mayAsk, !Task.isCancelled {
            await askForNewest()
            edition = await openEdition()
        }
        guard let edition, !isDecoy(), !Task.isCancelled else { return .unknown }
        return OfflinePlaceRules.offer(round: point, in: edition)
    }

    // MARK: What the World's keeper tells it

    /// Stops the download and forgets what was waiting. The shelf's late writes are ``MapStoreKeeper``'s to refuse.
    func stop() {
        stops += 1
        task?.cancel()
        task = nil
        wanted = []
        offered = [:]
        onChanged?()
    }

    /// The maps were deleted: every square may be asked for again.
    func forgetSettled() {
        settled = []
    }

    /// The person answered anew: a failed download may start again at once.
    func forgetRest() {
        restsUntil = nil
        lastFailure = nil
        onChanged?()
    }

    /// An added place was deleted and `squares` with it: they wait no longer, and may be asked for again. One that a
    /// fetch under way still brings is not kept.
    func forget(_ squares: Set<MapStoreSquare>) {
        settled.subtract(squares)
        wanted.subtract(squares)
        onChanged?()
    }

    // MARK: Downloading

    private func ended(_ mine: Int) {
        guard run == mine else { return }
        task = nil
        onChanged?()
    }

    /// A fetch's word that `done` of its `files` arrived, on the main actor. Dropped when it is of an earlier fetch than
    /// `fetch`, and never takes the part back.
    private func progressed(_ done: Int, of files: Int, fetch: Int) {
        guard fetch == fetches, task != nil, files > 0 else { return }
        let next = min(max(Double(done) / Double(files), part), 1)
        guard next != part else { return }
        part = next
        onChanged?()
    }

    /// Starts counting a new fetch's files, and hands back the listener its client tells of each: it hops to the main
    /// actor, where ``progressed(_:of:fetch:)`` keeps the part.
    private func countingFetch() -> @Sendable (Int, Int) -> Void {
        fetches += 1
        part = 0
        let mine = fetches
        return { [weak self] done, files in
            Task { @MainActor [weak self] in self?.progressed(done, of: files, fetch: mine) }
        }
    }

    /// Notes what the edition says each of the waiting squares weighs, for ``state(now:)``.
    private func note(_ edition: MapStoreTopoEdition) {
        offered = Dictionary(wanted.compactMap { square in edition.place(of: square).map { (square, $0.range.count) } },
                             uniquingKeysWith: { first, _ in first })
    }

    /// Brings the waiting squares: from the edition here, or after asking Apple for the newest when there is none or the
    /// host has retired it. Apple is asked at most twice a run.
    private func bringWanted() async {
        await worldDownload()?.value
        guard mayGoOn else { return }
        if !askedForNewest {
            askedForNewest = true
            await askForNewest()
        }
        var mayAskAgain = true
        // Bounded: maxRounds.
        for _ in 0..<Self.maxRounds {
            await worldDownload()?.value
            guard mayGoOn else { return }
            let opened = await openEdition()
            guard mayGoOn else { return }
            // No edition: most often Apple could not be reached for it.
            guard let edition = opened else { return rest(after: .unreachable) }
            let round = wanted
            note(edition)
            let missing = await missing(of: round, in: edition)
            guard mayGoOn else { return }
            // Only what still waits: a square forgotten meanwhile (``forget(_:)``) is neither settled nor kept.
            settle(round.subtracting(missing).intersection(wanted))
            guard !missing.isEmpty else { return }
            guard let client = MapStoreClient(choice: choice(), topo: edition, transport: transport, pace: pace) else { return }
            let visit = shelf.visit
            let fetch = await client.fetchTopo(Self.batch(of: missing, in: edition), progress: countingFetch())
            guard mayGoOn else { return }
            let came = fetch.squares.filter { wanted.contains($0.key) }
            await keep(came, visit: visit)
            guard mayGoOn else { return }
            // One the shelf could not keep is let be too: asking again would only download it again.
            settle(Set(came.keys).intersection(wanted))
            onChanged?()
            guard let failure = fetch.failure else { continue }
            FernletAuditLog.log("worldMap.mapStore.topoFetchFailed", context: ["error": "\(failure)"])
            guard failure == .retired, mayAskAgain else { return rest(after: failure) }
            mayAskAgain = false
            settled = []
            await askForNewest()
        }
    }

    private func settle(_ squares: Set<MapStoreSquare>) {
        settled.formUnion(squares)
        wanted.subtract(squares)
    }

    /// Lets a download that failed with `failure` be for ``MapStoreKeeper/restAfterFailure``. What was waiting still waits.
    private func rest(after failure: MapStoreError) {
        restsUntil = Date().addingTimeInterval(MapStoreKeeper.restAfterFailure)
        lastFailure = failure
        onChanged?()
    }

    /// Those of `squares` the edition has and this iPhone does not, or not as the edition has them. With the shelf full, only
    /// those that would take an old one's place.
    private func missing(of squares: Set<MapStoreSquare>, in edition: MapStoreTopoEdition) async -> Set<MapStoreSquare> {
        let shelf = shelf
        return await Task.detached(priority: .utility) {
            let offered = squares.filter { edition.place(of: $0) != nil }
            let here = shelf.checksums(of: offered), isFull = shelf.isFull(.topo)
            return offered.filter { square in
                guard let sum = here[square] else { return !isFull }
                return sum != edition.place(of: square)?.checksum
            }
        }.value
    }

    /// What one fetch brings of `missing`: squares in the order their groups hold them, so those that share a file come
    /// together, as many as fit in ``filesPerFetch`` files. The rest wait for the next round. Bounded: the missing squares.
    private static func batch(of missing: Set<MapStoreSquare>, in edition: MapStoreTopoEdition) -> Set<MapStoreSquare> {
        let places = missing.compactMap { square in edition.place(of: square).map { (square: square, place: $0) } }.sorted {
            let (one, other) = ($0.place, $1.place)
            return (one.group.south, one.group.west, one.range.lowerBound) < (other.group.south, other.group.west, other.range.lowerBound)
        }
        var batch: Set<MapStoreSquare> = [], files: Set<String> = []
        for (square, place) in places {
            let together = files.union(edition.fileNames(of: place))
            guard together.count <= filesPerFetch else { continue }
            batch.insert(square)
            files = together
        }
        return batch
    }

    private func askForNewest() async {
        do {
            try await source.requestNewest()
        } catch {
            FernletAuditLog.log("worldMap.mapStore.topoEditionRequestFailed")
        }
    }

    private func openEdition() async -> MapStoreTopoEdition? {
        let source = source
        return await Task.detached(priority: .utility) { () -> MapStoreTopoEdition? in
            guard let data = source.localEdition() else { return nil }
            do {
                return try MapStoreTopoEdition(data: data)
            } catch {
                FernletAuditLog.log("worldMap.mapStore.topoEditionRefused")
                return nil
            }
        }.value
    }

    /// Keeps the downloaded `squares` that open as what they were asked for as.
    private func keep(_ squares: [MapStoreSquare: Data], visit: Int) async {
        guard !squares.isEmpty else { return }
        let shelf = shelf
        await Task.detached(priority: .utility) {
            // Bounded: the squares one fetch brings.
            for (square, data) in squares where Self.opened(data, as: square) != nil {
                shelf.keep(MapStoreShelf.Region(square: square, data: data), visit: visit)
            }
        }.value
        await onKept?()
    }

    /// The square in `data`, or nil when it does not read or is another place's than `square`.
    private nonisolated static func opened(_ data: Data, as square: MapStoreSquare) -> WorldTopoSquare? {
        do {
            let opened = try WorldTopoSquare(data: data)
            return opened.south * 2 == square.south && opened.west * 2 == square.west ? opened : nil
        } catch {
            return nil
        }
    }
}

nonisolated extension MapStoreSquare {
    /// The side of one topographic square, in half degrees: 1 x 1 degree. The shelf keeps single squares, not groups.
    static let topoSide = 2

    /// The topographic square whose south-west corner is `south`, `west`, in whole degrees; `west` may run past 180.
    static func topo(south: Int, west: Int) -> MapStoreSquare {
        let onGlobe = ((west + 180) % 360 + 360) % 360 - 180
        return MapStoreSquare(layer: .topo, south: min(max(south, -90), 89) * topoSide, west: onGlobe * topoSide, side: topoSide)
    }

    /// The topographic square `point` is in.
    static func topo(containing point: GeoPoint) -> MapStoreSquare {
        topo(south: Int(point.latitude.rounded(.down)), west: Int(point.longitude.rounded(.down)))
    }

    /// The topographic square `point` is in and every other with a part within `metres` of it. For a few tens of kilometres;
    /// close to a pole, at most three degrees to either side.
    static func topo(within metres: Double, of point: GeoPoint) -> Set<MapStoreSquare> {
        let north = min(metres / GeoPoint.metresPerDegree, 3)
        let east = min(metres / max(point.metresPerDegreeLongitude, 1), 3)
        let degrees = { (value: Double) in Int(value.rounded(.down)) }
        var squares: Set<MapStoreSquare> = [topo(containing: point)]
        // Bounded: seven degrees each way, by the limits above.
        for south in max(degrees(point.latitude - north), -90)...min(max(degrees(point.latitude + north), -90), 89) {
            for west in degrees(point.longitude - east)...degrees(point.longitude + east) {
                let nearest = GeoPoint(min(max(point.latitude, Double(south)), Double(south + 1)),
                                       min(max(point.longitude, Double(west)), Double(west + 1)))
                guard point.distance(to: nearest) <= metres else { continue }
                squares.insert(topo(south: south, west: west))
            }
        }
        return squares
    }
}

nonisolated extension MapStoreTopoEdition {
    /// Where `square` lies, or nil when it is no single topographic square or the edition has none there.
    func place(of square: MapStoreSquare) -> Place? {
        guard square.layer == .topo, square.side == MapStoreSquare.topoSide else { return nil }
        return place(south: square.south / MapStoreSquare.topoSide, west: square.west / MapStoreSquare.topoSide)
    }
}
