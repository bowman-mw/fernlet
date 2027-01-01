import Foundation
import Observation
import WorldMapStore

/// Where the Add a place screen's map is asked to look (``AppleWidePinMap``). A camera of its own, because
/// ``WorldMapStore/WorldCamera`` stops at a neighbourhood's height and this map zooms out to a whole country (owner's
/// pick 2, 2027-01-01).
nonisolated struct WidePinCamera: Equatable, Sendable {
    /// The nearest and farthest this map's camera may sit, in metres: a street, out to a whole country.
    static let distanceRange: ClosedRange<Double> = 300...6_000_000
    /// The height the screen opens at: a region, so the person sees where they are looking.
    static let openingDistance = 400_000.0
    /// The height a picked search result is shown from: its valley and the ones beside it.
    static let placeDistance = 60_000.0

    /// Where the camera looks.
    var centre: GeoPoint
    /// Its height in metres, within ``distanceRange``.
    var distance: Double
    /// Bumped by every request, so the map moves only when asked.
    var revision: Int

    /// A camera over `centre` from `distance` metres, kept within ``distanceRange``.
    init(centre: GeoPoint, distance: Double, revision: Int = 0) {
        self.centre = centre
        self.distance = min(max(distance, Self.distanceRange.lowerBound), Self.distanceRange.upperBound)
        self.revision = revision
    }
}

/// Where the Add a place screen stands.
nonisolated enum OfflineAddStage: Equatable, Sendable {
    /// The person is moving the map under the pin, or searching.
    case moving
    /// A pin was dropped at the point, and the edition is being read for it.
    case checking(GeoPoint)
    /// The edition has these squares round the point, with their bytes: the area is outlined and Download offered.
    case ready(GeoPoint, squares: [MapStoreSquare: Int])
    /// The edition has no square round the point: "No trail map here".
    case none(GeoPoint)
    /// No edition could be had for the point: "Couldn't download", "Try again".
    case failed(GeoPoint)

    /// The point picked, which the pin stands on; nil while the person is still moving the map.
    var point: GeoPoint? {
        switch self {
        case .moving: nil
        case .checking(let point), .ready(let point, _), .none(let point), .failed(let point): point
        }
    }

    /// The squares to outline on the map.
    var outlined: Set<MapStoreSquare> {
        guard case .ready(_, let squares) = self else { return [] }
        return Set(squares.keys)
    }
}

/// What stands under the Add a place screen's search field.
nonisolated enum OfflineAddSearch: Equatable, Sendable {
    /// Nothing: no search yet, or its list was put away.
    case idle
    /// A search is under way.
    case searching
    /// The places found. Never empty.
    case hits([WorldPlaceSearchHit])
    /// The search found nothing.
    case none
    /// The search got no answer.
    case failed
}

/// The Add a place screen of Settings › Home map › Offline maps (watch plan step 10c, build step 10; drawings
/// `phone-pin`, `phone-ready` and `phone-none`, approved 2026-12-29; the owner's three picks of 2027-01-01).
///
/// **What it asks, and when.** Nothing until the person acts. Return in the search field sends the typed words to the
/// search (``WorldPlaceSearching``: Apple's). "Drop a pin here", or picking a found place, reads what the topographic
/// edition offers round that point (``MapStoreKeeper/offer(round:)``), which asks no map host. Only "Download" adds the
/// place (``MapStoreKeeper/addPlace(name:at:)``), and that is the first moment anything downloads. In a decoy nothing
/// is searched, read or added.
///
/// **What it keeps.** Nothing of the search's answer: the list is in memory until a place is picked, the field is
/// emptied or the screen closes. An added place keeps the name in the name field when Download is tapped (filled from
/// a picked place, typed for a dropped pin; owner's pick 3) and the point under the pin.
///
/// **No task is stored.** ``look`` and ``query`` are plain values; the page runs ``runLook()`` and ``runSearch()`` from
/// `.task(id:)`, which ends them with the page.
@MainActor
@Observable
final class OfflineAddPlaceModel {
    /// One read of the edition to run: for the page's `.task(id:)`.
    nonisolated struct Look: Equatable, Sendable {
        /// Which request this is.
        let id: Int
        /// The point under the pin.
        let point: GeoPoint
    }

    /// One search to run: for the page's `.task(id:)`.
    nonisolated struct Query: Equatable, Sendable {
        /// Which request this is.
        let id: Int
        /// The words as they are sent.
        let words: String
        /// What the map showed when the person pressed Return.
        let area: MapViewport?
    }

    /// Where the screen stands.
    private(set) var stage: OfflineAddStage = .moving
    /// What stands under the search field.
    private(set) var search: OfflineAddSearch = .idle
    /// Where the map is asked to look.
    private(set) var camera: WidePinCamera
    /// The read of the edition that should be running, or nil.
    private(set) var look: Look?
    /// The search that should be running, or nil.
    private(set) var query: Query?
    /// The name field's text.
    var name = ""
    /// The search field's text.
    var words = "" {
        didSet { if WorldPlaceSearchRules.words(words) == nil, words != oldValue { putSearchAway() } }
    }

    @ObservationIgnored private let searcher: any WorldPlaceSearching
    @ObservationIgnored private let isDecoy: @MainActor () -> Bool
    @ObservationIgnored private let offer: @MainActor (GeoPoint) async -> OfflineOffer
    @ObservationIgnored private let add: @MainActor (String, GeoPoint) -> Bool
    @ObservationIgnored private var requests = 0

    /// A screen whose map opens over `start`. `offer` reads what the edition has round a point, `add` adds a place and
    /// says whether it did, `searcher` finds places by name.
    init(start: GeoPoint, distance: Double = WidePinCamera.openingDistance, searcher: any WorldPlaceSearching,
         isDecoy: @escaping @MainActor () -> Bool, offer: @escaping @MainActor (GeoPoint) async -> OfflineOffer,
         add: @escaping @MainActor (String, GeoPoint) -> Bool) {
        camera = WidePinCamera(centre: start, distance: distance)
        self.searcher = searcher
        self.isDecoy = isDecoy
        self.offer = offer
        self.add = add
    }

    // MARK: The pin

    /// "Drop a pin here": picks `point`, the place under the pin, and has the edition read for it. Nothing for a point
    /// nowhere on the globe, or in a decoy.
    func dropPin(at point: GeoPoint) {
        guard point.isValid, !isDecoy() else { return }
        requests += 1
        stage = .checking(point)
        look = Look(id: requests, point: point)
    }

    /// Reads the edition for ``look`` and shows what it offers. An answer for a look the person has since left is dropped.
    func runLook() async {
        guard let mine = look else { return }
        let answer = await offer(mine.point)
        guard !Task.isCancelled, look == mine, stage == .checking(mine.point) else { return }
        look = nil
        switch answer {
        case .squares(let squares): stage = .ready(mine.point, squares: squares)
        case .none: stage = .none(mine.point)
        case .unknown: stage = .failed(mine.point)
        }
    }

    /// The person began moving the map: the pin is no longer on the picked point, so the screen is back to moving.
    /// A name filled in or typed for the point goes with it.
    func personMovedMap() {
        guard stage != .moving else { return }
        chooseAnother()
    }

    /// "Choose another place": back to moving the map.
    func chooseAnother() {
        stage = .moving
        look = nil
        name = ""
    }

    /// "Try again" after no edition could be had: reads it again for the same point.
    func retry() {
        guard case .failed(let point) = stage else { return }
        dropPin(at: point)
    }

    // MARK: Download

    /// The bytes the button names; 0 unless the area is outlined.
    var downloadBytes: Int {
        guard case .ready(_, let squares) = stage else { return 0 }
        return OfflineOffer.squares(squares).bytes
    }

    /// Whether Download may be tapped: the area is outlined and the name field holds a name (owner's pick 3).
    var canDownload: Bool {
        guard case .ready = stage else { return false }
        return PlaceRecord.validLabel(name) != nil
    }

    /// "Download": adds the place under the name in the field; whether it was added. The first moment anything is
    /// asked of the map host.
    func download() -> Bool {
        guard case .ready(let point, _) = stage, let label = PlaceRecord.validLabel(name), !isDecoy() else { return false }
        return add(label, point)
    }

    // MARK: Search

    /// Return in the search field: searches for the typed words, with `area` (what the map shows) as the hint.
    /// Nothing for empty words, or in a decoy.
    func submitSearch(area: MapViewport?) {
        guard !isDecoy(), let asked = WorldPlaceSearchRules.words(words) else { return }
        requests += 1
        search = .searching
        query = Query(id: requests, words: asked, area: area)
    }

    /// Runs ``query`` and lists what it found. An answer for a search the person has since left is dropped.
    func runSearch() async {
        guard let mine = query else { return }
        let found = await searcher.places(matching: mine.words, within: mine.area)
        guard !Task.isCancelled, query == mine else { return }
        query = nil
        guard let found else {
            search = .failed
            return
        }
        let hits = Array(found.prefix(WorldPlaceSearchRules.maxHits))
        search = hits.isEmpty ? .none : .hits(hits)
    }

    /// The person picked `hit` from the list: the map goes there, the name field takes its name, the list and the
    /// typed words are dropped, and the edition is read for its point as for a dropped pin.
    func pick(_ hit: WorldPlaceSearchHit) {
        guard hit.point.isValid, !isDecoy() else { return }
        camera = WidePinCamera(centre: hit.point, distance: WidePinCamera.placeDistance, revision: camera.revision &+ 1)
        putSearchAway()
        words = ""
        dropPin(at: hit.point)
        name = PlaceRecord.validLabel(hit.name) ?? ""
    }

    /// Drops the list and any search under way.
    private func putSearchAway() {
        query = nil
        if search != .idle { search = .idle }
    }
}
