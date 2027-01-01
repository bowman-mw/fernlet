import Foundation
import WorldMapStore

/// A place the person added on the Offline maps page, so the Apple Watch's trail map of it is on this iPhone before they
/// go (watch plan, step 10c, build step 10).
///
/// It stays until the person deletes it. The list is kept on this iPhone only (``MapStoreShelf/placesName``): never
/// synced, never in a backup, and deleted with the maps. A place brings only the watch's topographic squares, never a
/// World region (owner pick 18 A).
nonisolated struct OfflinePlace: Identifiable, Equatable, Sendable, Codable {
    /// Which place this is, for the list and for deleting it.
    let id: UUID
    /// The name the person sees: what they picked or typed.
    var name: String
    /// Degrees north of the equator.
    var latitude: Double
    /// Degrees east of Greenwich.
    var longitude: Double

    /// Where the place is.
    var point: GeoPoint { GeoPoint(latitude, longitude) }
}

/// The added places, in the order they were added, and the bytes they are kept as.
///
/// **Bounds:** at most ``maxPlaces`` places, each name at most ``maxNameLength`` characters and ``maxNameBytes`` bytes,
/// and a file of at most ``maxBytes``. What is read is held to the same limits as what is added, so a file that was
/// changed by hand can bring nothing an add would have refused.
nonisolated struct OfflinePlaceBook: Equatable, Sendable {
    /// The most places a person may add.
    static let maxPlaces = 40
    /// The most characters of a name that are kept.
    static let maxNameLength = 80
    /// The most bytes of a name that are kept: a character may be many bytes long.
    static let maxNameBytes = 400
    /// The longest file that is read.
    static let maxBytes = 256_000

    /// The places, oldest first.
    private(set) var places: [OfflinePlace]

    /// A book with no place.
    init() {
        places = []
    }

    /// The book kept as `data` (``data``), or nil when the bytes are none. A place that is nowhere on the globe, has no
    /// name, or repeats another's identifier is left out, and so is every place past ``maxPlaces``.
    init?(data: Data) {
        guard data.count <= Self.maxBytes else { return nil }
        let read: [OfflinePlace]
        do {
            read = try JSONDecoder().decode([OfflinePlace].self, from: data)
        } catch {
            return nil
        }
        var kept: [OfflinePlace] = [], seen: Set<UUID> = []
        // Bounded: maxPlaces kept, of a file of at most maxBytes.
        for place in read where kept.count < Self.maxPlaces {
            guard place.point.isValid, let name = Self.cleaned(place.name), seen.insert(place.id).inserted else { continue }
            kept.append(OfflinePlace(id: place.id, name: name, latitude: place.latitude, longitude: place.longitude))
        }
        places = kept
    }

    /// The book as bytes to keep: JSON, the places in order. Empty when it can't be written, which reads as no book.
    var data: Data {
        do {
            return try JSONEncoder().encode(places)
        } catch {
            return Data()
        }
    }

    /// Adds a place called `name` at `point` and hands it back, or nil when the book is full, the point is nowhere on the
    /// globe, or the name is empty once the space round it is gone. The name is kept trimmed and cut to the limits.
    @discardableResult
    mutating func add(name: String, at point: GeoPoint, id: UUID = UUID()) -> OfflinePlace? {
        guard places.count < Self.maxPlaces, point.isValid, let name = Self.cleaned(name),
              !places.contains(where: { $0.id == id }) else { return nil }
        let place = OfflinePlace(id: id, name: name, latitude: point.latitude, longitude: point.longitude)
        places.append(place)
        return place
    }

    /// Takes the place `id` out and hands it back, or nil when there is none.
    @discardableResult
    mutating func remove(_ id: UUID) -> OfflinePlace? {
        guard let index = places.firstIndex(where: { $0.id == id }) else { return nil }
        return places.remove(at: index)
    }

    /// `name` without the space round it, cut to ``maxNameLength`` characters and ``maxNameBytes`` bytes, or nil when
    /// nothing is left.
    private static func cleaned(_ name: String) -> String? {
        var cut = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNameLength))
        // Bounded: maxNameLength characters.
        for _ in 0..<maxNameLength {
            guard cut.utf8.count > maxNameBytes else { break }
            cut.removeLast()
        }
        guard cut.utf8.count <= maxNameBytes else { return nil }
        let name = cut.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }
}

/// How one added place stands, for its row on the Offline maps page.
nonisolated enum OfflinePlaceStatus: Equatable, Sendable {
    /// All it needs is here, or nothing is under way (downloads are off, or the watch has no Fernlet): the bytes here.
    case here(bytes: Int)
    /// Its squares are coming: the bytes here of all it needs. `of` is 0 until the edition has said how large they are.
    case downloading(done: Int, of: Int)
    /// The last try found no connection.
    case waiting
    /// The last try failed otherwise.
    case failed
}

/// What the topographic edition offers round a point, before anything downloads: the Add a place screen's question
/// (``MapStoreKeeper/offer(round:)``).
nonisolated enum OfflineOffer: Equatable, Sendable {
    /// These squares exist round the point, each with the bytes the edition says it is. Never empty.
    case squares([MapStoreSquare: Int])
    /// The edition has no square round the point: there is no trail map to download.
    case none
    /// No edition could be read (none is here and Apple could not be asked, or did not answer), so nothing is known.
    case unknown

    /// The bytes of everything on offer; 0 when nothing is.
    var bytes: Int {
        guard case .squares(let squares) = self else { return 0 }
        return squares.values.reduce(0) { $0 + max($1, 0) }
    }

    /// The squares on offer; none when nothing is.
    var squares: Set<MapStoreSquare> {
        guard case .squares(let squares) = self else { return [] }
        return Set(squares.keys)
    }
}

/// What the topographic download is doing now (``MapStoreTopoKeeper/state(now:)``).
nonisolated enum OfflineRun: Equatable, Sendable {
    /// Nothing is under way.
    case idle
    /// Squares are being fetched: the `part` of this fetch's files that arrived, 0 to 1, and the bytes the edition
    /// says each waiting square is.
    case fetching(part: Double, offered: [MapStoreSquare: Int])
    /// The last try failed and is let be for a while; `unreachable` when there was no connection.
    case resting(unreachable: Bool)
}

/// The sums behind the Offline maps page: which squares a place needs, what each place weighs, what a delete may take,
/// and how a place stands. Pure, so each is tested without a file or a download.
nonisolated enum OfflinePlaceRules {
    /// The topographic squares `place` needs: the one it is in and those within ``MapStoreTopoKeeper/neighbourMetres``.
    /// None for a place that is nowhere on the globe.
    static func squares(of place: OfflinePlace) -> Set<MapStoreSquare> {
        squares(round: place.point)
    }

    /// The topographic squares a place at `point` needs, or none when the point is nowhere on the globe.
    static func squares(round point: GeoPoint) -> Set<MapStoreSquare> {
        guard point.isValid else { return [] }
        return MapStoreSquare.topo(within: MapStoreTopoKeeper.neighbourMetres, of: point)
    }

    /// What `edition` offers a place at `point`: those of its squares (``squares(round:)``) the edition has, with their
    /// bytes, or ``OfflineOffer/none`` when it has none of them or the point is nowhere on the globe.
    static func offer(round point: GeoPoint, in edition: MapStoreTopoEdition) -> OfflineOffer {
        // Bounded: the squares round one point, at most seven degrees each way.
        let pairs = squares(round: point).compactMap { square in edition.place(of: square).map { (square, $0.range.count) } }
        return pairs.isEmpty ? .none : .squares(Dictionary(pairs, uniquingKeysWith: { first, _ in first }))
    }

    /// Sizes that add up: each place, in list order, takes the kept squares it needs that no earlier place took;
    /// `automatic` is the rest of the topographic layer. So a square two places share is counted once, for the older,
    /// and the shares and `automatic` together are the layer's bytes in `sizes`.
    static func shares(of places: [OfflinePlace], sizes: [MapStoreSquare: Int]) -> (places: [UUID: Int], automatic: Int) {
        var taken: Set<MapStoreSquare> = [], shares: [UUID: Int] = [:]
        // Bounded: maxPlaces.
        for place in places.prefix(OfflinePlaceBook.maxPlaces) where shares[place.id] == nil {
            let mine = squares(of: place).subtracting(taken)
            shares[place.id] = mine.reduce(0) { $0 + (sizes[$1] ?? 0) }
            taken.formUnion(mine)
        }
        let automatic = sizes.filter { $0.key.layer == .topo && !taken.contains($0.key) }.values.reduce(0, +)
        return (shares, automatic)
    }

    /// What deleting `place` may remove: its squares that no place of `others` and no point of `keeping` (the places
    /// that bring maps by themselves: home, hotel, trip, flight) needs. Of `keeping`, as many points count as one ask
    /// names (``MapStoreKeeper/maxPoints``).
    static func removable(with place: OfflinePlace, others: [OfflinePlace], keeping: [GeoPoint]) -> Set<MapStoreSquare> {
        var removable = squares(of: place)
        // Bounded: maxPlaces.
        for other in others.prefix(OfflinePlaceBook.maxPlaces) where other.id != place.id {
            removable.subtract(squares(of: other))
        }
        // Bounded: MapStoreKeeper.maxPoints.
        for point in keeping.prefix(MapStoreKeeper.maxPoints) {
            removable.subtract(squares(round: point))
        }
        return removable
    }

    /// How a place stands whose squares still to come are `pending` and whose kept squares weigh `share`, while the
    /// download is at `run`. Nothing pending, or nothing under way: here. While fetching, the whole is `share` and what
    /// the edition says the pending squares are, and the part of the fetch that arrived counts toward it.
    static func status(pending: Set<MapStoreSquare>, share: Int, run: OfflineRun) -> OfflinePlaceStatus {
        guard !pending.isEmpty else { return .here(bytes: share) }
        switch run {
        case .idle:
            return .here(bytes: share)
        case .resting(let unreachable):
            return unreachable ? .waiting : .failed
        case .fetching(let part, let offered):
            let total = max(share, 0) + pending.reduce(0) { $0 + max(offered[$1] ?? 0, 0) }
            let fraction = part.isFinite ? min(max(part, 0), 1) : 0
            return .downloading(done: Int(fraction * Double(total)), of: total)
        }
    }
}
