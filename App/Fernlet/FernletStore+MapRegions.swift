import FernletDomainModel
import Foundation
import WorldMapStore

/// Which downloaded map regions the person needs (owner, 2026-12-27), and handing the ones here to the maps.
///
/// These are the only places a region is asked for: the homes and hotel, the arrival airport of a flight still to come or
/// just landed, a trip's destination, and a drive. The map's camera is never one, so scrolling fetches nothing.
/// ``MapStoreKeeper`` asks for nothing unless the person chose "Download maps", and never in a decoy. The watch's topographic
/// squares are asked for from the same places (``MapStoreTopoKeeper``).
extension FernletStore {
    /// How long after landing a flight's arrival still counts as somewhere the person is.
    nonisolated static let mapsKeepLanding: TimeInterval = 48 * 60 * 60

    /// Hands the regions a screen may draw to the maps: none in a decoy. Runs when they change and at a decoy's edges.
    func showWorldMapRegions() {
        let regions = worldMaps.visibleRegions
        guard !(regions.isEmpty && worldFog.atlas.mapRegions.isEmpty) else { return }
        worldFog.atlas.mapRegions = regions
    }

    /// Hands the land files a map may read to the maps, as ``showWorldMapRegions()`` does the regions: none in a decoy.
    func showWorldMapLand() {
        let land = worldMaps.visibleLand
        guard !(land.isEmpty && worldFog.atlas.mapLand.isEmpty) else { return }
        worldFog.atlas.mapLand = land
    }

    /// Asks for the regions of the places the person has or is going to: at launch and each return to the front, when a
    /// home or a flight is added, and when downloads are turned on.
    func wantWorldMaps(now: Date = Date()) {
        guard worldMaps.choice == .download, !duressSessionActive, !deleteAllInProgress else { return }
        worldMaps.want(worldMapPoints(now: now), now: now)
    }

    /// Asks again once the Apple Watch is known to have Fernlet, for its topographic squares: at launch the system says so
    /// only after the first ask, and the person may install the app at any time. Nothing where ``WatchTopoFeature`` is off.
    func wantWorldMapsForWatch() {
        guard WatchTopoFeature.isOn, worldMapsStarted, watchLink.transport?.hasCounterpart == true else { return }
        wantWorldMaps()
    }

    /// Asks for the region under a drive and the one ahead of it. Nothing on foot, on a bike, or without a heading.
    func wantWorldMapsAhead(of fix: WorldFix) {
        guard worldMaps.choice == .download, worldLocation.rides.isDriving, let course = fix.course else { return }
        worldMaps.wantAhead(of: fix.point, course: course)
    }

    /// The homes and hotel, then where the flights and the trip go.
    func worldMapPoints(now: Date = Date()) -> [GeoPoint] {
        guard !duressSessionActive else { return [] }
        let homes = worldHomes.bases.map(\.point)
        let codes = Self.worldMapArrivals(in: worldFog.atlas.book, trip: worldLocationIfStarted?.flights.tripDestination, now: now)
        guard !codes.isEmpty, let airports = worldLocationIfStarted?.flights.airportsShelf.pack() else { return homes }
        return homes + codes.compactMap { airports.point(iata: $0)?.point }
    }

    /// The codes of the airports `book`'s flights still to come or just landed arrive at, and of `trip`. Never those of
    /// flights flown long ago: a history read from a file would ask for every region in it.
    nonisolated static func worldMapArrivals(in book: PassportBook, trip: WorldTripDestination?, now: Date) -> [String] {
        let since = now.addingTimeInterval(-mapsKeepLanding)
        let flights = (book.upcomingFlights + book.flights).filter { ($0.arrival ?? $0.departure) >= since }
        let codes = (trip.map { [$0.code] } ?? []) + flights.sorted { $0.departure < $1.departure }.map(\.to)
        var seen: Set<String> = []
        return codes.filter { seen.insert($0).inserted }
    }
}
