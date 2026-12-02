import Foundation
import WorldMapStore

/// A kind of place Apple Maps can be asked for around a point (owner, 2026-11-15: "Can be used for things like
/// food tracking and workouts too"). The hotel and, on a tapped subway hop, the station are asked for today; the others are here so the meal and workout
/// screens can use the same seam later. Frozen tokens.
nonisolated enum WorldNearbyCategory: String, CaseIterable, Sendable {
    /// A hotel (the drive-end check-in offer).
    case hotel
    /// A restaurant (for food tracking, later).
    case restaurant
    /// A gym (for workouts, later).
    case gym
    /// A public transport station (a tapped subway hop's two ends, owner 2026-11-15).
    case station
}

/// One place an Apple Maps lookup returned: its kind, Apple's name for it, where it is and Apple's reference to
/// it. Plain values, held in memory only; the name and the point are never written. The reference is the one part
/// Apple's terms let an app keep, and it is kept only for a restaurant, once a meal is logged from its offer
/// (``WorldPlacesKeeper/noteArrivalMeals(_:placeID:at:)``).
nonisolated struct WorldNearbyPlace: Equatable, Sendable {
    /// Which of the asked-for kinds it is.
    let category: WorldNearbyCategory
    /// Apple's name for it ("The Ace Hotel").
    let name: String
    /// Where it is.
    let point: GeoPoint
    /// Apple's reference to it (`MKMapItem.identifier`), nil when Apple gave none.
    var placeID: String? = nil
}

/// Asks what is near a point (owner, 2026-11-15, the hotel check-in). Only the point, the radius and the kinds go
/// out (to Apple Maps, the map's own destination: `AppleNearbyFinder`); what comes back is plain values. Tests stand
/// in a fake.
@MainActor
protocol WorldNearbyFinding {
    /// The places of `categories` within `radius` metres of `point`, or nil when there is no answer (offline, a
    /// throttle, an invalid point). "Nothing here" is an empty list.
    func places(around point: GeoPoint, radius: Double, categories: [WorldNearbyCategory]) async -> [WorldNearbyPlace]?
}

/// The check-in offer the blue button shows after a drive ends at a hotel (owner, 2026-11-15): Apple's name for the
/// hotel and where it is. In memory only, never written; tapping it opens the check-in sheet, which starts its name
/// field with ``name`` and keeps only the name the person confirms (owner's pick HOTEL-name, 2026-12-01).
nonisolated struct WorldHotelOffer: Equatable, Sendable {
    /// The hotel's name, as Apple Maps gives it.
    let name: String
    /// Where it is.
    let point: GeoPoint
}
