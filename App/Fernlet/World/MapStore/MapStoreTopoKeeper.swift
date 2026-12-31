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
        // Bounded: MapStoreKeeper.maxPoints.
        for place in places { wanted.formUnion(MapStoreSquare.topo(within: Self.neighbourMetres, of: place)) }
        wanted.subtract(settled)
        guard task == nil, !wanted.isEmpty, restsUntil.map({ $0 <= now }) ?? true else { return }
        run += 1
        let mine = run
        task = Task { [weak self] in
            await self?.bringWanted()
            self?.ended(mine)
        }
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

    // MARK: What the World's keeper tells it

    /// Stops the download and forgets what was waiting. The shelf's late writes are ``MapStoreKeeper``'s to refuse.
    func stop() {
        stops += 1
        task?.cancel()
        task = nil
        wanted = []
    }

    /// The maps were deleted: every square may be asked for again.
    func forgetSettled() {
        settled = []
    }

    /// The person answered anew: a failed download may start again at once.
    func forgetRest() {
        restsUntil = nil
    }

    // MARK: Downloading

    private func ended(_ mine: Int) {
        guard run == mine else { return }
        task = nil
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
            guard let edition = opened else { return rest() }
            let round = wanted
            let missing = await missing(of: round, in: edition)
            guard mayGoOn else { return }
            settle(round.subtracting(missing))
            guard !missing.isEmpty else { return }
            guard let client = MapStoreClient(choice: choice(), topo: edition, transport: transport, pace: pace) else { return }
            let visit = shelf.visit
            let fetch = await client.fetchTopo(Self.batch(of: missing, in: edition))
            guard mayGoOn else { return }
            await keep(fetch.squares, visit: visit)
            guard mayGoOn else { return }
            // One the shelf could not keep is let be too: asking again would only download it again.
            settle(Set(fetch.squares.keys))
            guard let failure = fetch.failure else { continue }
            FernletAuditLog.log("worldMap.mapStore.topoFetchFailed", context: ["error": "\(failure)"])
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

    /// Lets a failed download be for ``MapStoreKeeper/restAfterFailure``. What was waiting still waits.
    private func rest() {
        restsUntil = Date().addingTimeInterval(MapStoreKeeper.restAfterFailure)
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
