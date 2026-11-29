import Foundation
import WorldMapStore

/// What one stop at a known place needs Apple's name and kind for (owner, 2026-11-29), so they are asked for
/// once, by the place's reference, however many parts need them. In memory only.
nonisolated struct KnownPlaceAsk: Equatable, Sendable {
    /// The remember spot just offered there, whose sheet fills Apple's name in; nil when none was.
    var spot: UUID?
    /// Whether the place's kind is still to be told for "Remember places I eat out" (once a session).
    var eats: Bool
    /// Whether the arrival offer waits on the name and kind.
    var arrival: Bool

    /// Whether any part needs the answer.
    var isNeeded: Bool { spot != nil || eats || arrival }
}

extension WorldPlacesKeeper {
    // MARK: Arrival offers at a known place (owner, 2026-11-29)

    /// Decides the arrival offer at the known `place` the person stopped at, while the map is open: at most once a
    /// stop, never in a decoy, with both switches off, or while the store holds one. A place the person keeps with a
    /// restaurant's or gym's icon is offered at once from that icon, with no request; any other place with Apple's
    /// reference waits on its name and kind, asked for by that reference only when the lookup spacing allows
    /// (`due`). Whether the offer waits on that answer.
    func knownArrivalNeedsName(_ place: KnownPlace, at point: GeoPoint, now: Date, due: Bool) -> Bool {
        guard !isDecoy, onArrival != nil, remembersPlaces() || remembersEatingOut(), !holdsArrival() else { return false }
        let since = stopWatch.stayStart ?? now
        if let asked = arrivalStop, asked.place == place.id, asked.since == since { return false }
        if let kept = keptPlace(for: place, near: point) {
            arrivalStop = (place.id, since)
            offerKeptArrival(kept, at: point, now: now)
            return false
        }
        guard place.placeID != nil, due else { return false }
        arrivalStop = (place.id, since)
        return true
    }

    /// The place the person keeps that is the known `place` (or within ``WorldPlaceMarks/keptRadius`` of `point`),
    /// from the marks as they read now (as last read when they can't be).
    func keptPlace(for place: KnownPlace, near point: GeoPoint) -> WorldKeptPlace? {
        let kept = marks.read()?.kept ?? keptPlaces
        return kept.first { $0.id == place.id } ?? kept.first { $0.point.distance(to: point) <= WorldPlaceMarks.keptRadius }
    }

    /// Hands the store the arrival offer at the kept place `kept` by the icon its kind earned when it was
    /// remembered, under that kind's switch: no request, and no name kept or shown. The offer carries the person's
    /// own name for it, or the one Apple gave again for its icon's tag this session (in memory), for "Find the
    /// menu"'s search; else none.
    private func offerKeptArrival(_ kept: WorldKeptPlace, at point: GeoPoint, now: Date) {
        guard let onArrival, let icon = kept.icon else { return }
        let kind = WorldArrivalKind(icon)
        guard WorldArrivalRules.allows(kind, remembersPlaces: remembersPlaces(), remembersEatingOut: remembersEatingOut()) else { return }
        let name = kept.label ?? eatingNames[kept.id] ?? ""
        onArrival(WorldArrivalOffer(kind: kind, name: name, point: kept.point, anchor: point, since: now))
    }
}
