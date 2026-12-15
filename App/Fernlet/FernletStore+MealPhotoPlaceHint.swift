import AIContext
import FernletDomainModel
import Foundation
import WorldMapStore

/// The place a meal photo goes with, as a hint for the iPhone's own model (owner's picks, 2026-12-14; N14).
///
/// - **Which places** (1A, 3B): any place Fernlet already knows (a home, the hotel of a stay, a remembered
///   place, a favourite place to eat, a workout space, by the person's own name), else a restaurant the person
///   just arrived at (the blue button's arrival offer, whose Apple name is held in memory only), else the place
///   to eat a visit under way is at, when a name for it is on hand.
/// - **What is told** (2A): the place's name and up to five meals logged there, newest first
///   (``MealPhotoPlaceHint``).
/// - **Switches** (4A): no switch of its own. Each kind follows its own (``mealPlaceSwitchIsOn(_:defaults:)``);
///   a restaurant follows "Remember places I eat out".
/// - **Where the person is** comes only from a reading the map's location source already holds, precise and
///   recent (``MealPlaceRules/isUsable(_:at:)``). Nothing here builds the source or starts location.
/// - **Never** in a decoy, never saved, never shown (5B: Apple's name stays off the screen, N4-B), and never
///   given to the Vision path. The audit log names only the fields.
extension FernletStore {
    /// The place hint for a photo read now, or nil when there is none to give.
    func mealPhotoPlaceHint(now: Date = Date()) -> MealPhotoPlaceHint? {
        let source = worldLocationIfStarted
        return mealPhotoPlaceHint(reading: source?.latest, arrival: source?.hotelOffers.arrival, now: now)
    }

    /// ``mealPhotoPlaceHint(now:)`` over the reading `fix`, the arrival offer held in memory `arrival` and the
    /// switches in `defaults` (the seam the tests use). A known place with a name wins; then a restaurant just
    /// arrived at; then the place to eat a visit under way is at.
    func mealPhotoPlaceHint(reading fix: WorldFix?, arrival: WorldArrivalOffer?, now: Date,
                        defaults: UserDefaults = .standard) -> MealPhotoPlaceHint? {
        guard !duressSessionActive, let fix, MealPlaceRules.isUsable(fix, at: now) else { return nil }
        let known = mealPlace(reading: fix, now: now, defaults: defaults)
        if let known, let name = hintName(for: known) {
            return MealPhotoPlaceHint(name: name, mealNames: newestFirst(keptMealNames(at: known)))
        }
        let eatingOutOn = mealPlaceSwitchIsOn(.eatingPlace, defaults: defaults)
        guard eatingOutOn else { return nil }
        if let place = arrivalPlace(arrival, at: fix.point) { return place }
        return visitPlace(at: fix, now: now)
    }

    /// The name a known place goes by in a hint: its own; nil when none is on hand, or for a place to eat
    /// that has only the stand-in "A place you eat".
    private func hintName(for place: MealPlaceHere) -> String? {
        guard let name = place.name else { return nil }
        let isStandIn = place.kind == .eatingPlace && name == AddressedCopy.plain(WorldPlaceIconCopy.unnamedPlace)
        return isStandIn ? nil : name
    }

    /// A place to eat's own name: the person's, else Apple's given again by reference (in memory); nil for none.
    private func ownEatingName(_ place: EatingPlace) -> String? {
        place.label ?? worldPlaces.eatingNames[place.id]
    }

    /// The restaurant the person just arrived at, by Apple's name (in memory only), with the meals logged at
    /// that place to eat when Fernlet knows it. Nil for a gym, an offer with no name, an offer at a home or
    /// the current hotel, or a reading that has left it.
    private func arrivalPlace(_ offer: WorldArrivalOffer?, at point: GeoPoint) -> MealPhotoPlaceHint? {
        guard let offer, offer.kind == .restaurant, !offer.name.isEmpty, !offer.isLeft(at: point),
              worldPlaces.homes.base(near: offer.anchor) == nil else { return nil }
        let placeID = offer.placeID ?? worldPlaces.eatingVisit.flatMap { visit in
            visit.point.distance(to: point) <= EatingPlace.atRadius ? visit.placeID : nil
        }
        let eating = placeID.flatMap { id in worldPlaces.eatingPlaces.first { $0.placeID == id } }
        return MealPhotoPlaceHint(name: offer.name, mealNames: newestFirst(eating?.meals.map(\.name) ?? []))
    }

    /// The place to eat a visit under way (or just ended) is at, when the reading stands there and a name for
    /// it is on hand; nil otherwise.
    private func visitPlace(at fix: WorldFix, now: Date) -> MealPhotoPlaceHint? {
        guard let visit = worldPlaces.eatingVisit, visit.covers(now),
              visit.point.distance(to: fix.point) <= EatingPlace.atRadius,
              let eating = worldPlaces.eatingPlaces.first(where: { $0.id == visit.id || $0.placeID == visit.placeID }),
              let name = ownEatingName(eating) else { return nil }
        return MealPhotoPlaceHint(name: name, mealNames: newestFirst(eating.meals.map(\.name)))
    }

    /// `names`, kept oldest first, newest first and each once by the usuals' own fold; at most
    /// ``MealPhotoPlaceHint/maximumMeals``.
    private func newestFirst(_ names: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for name in names.reversed() where result.count < MealPhotoPlaceHint.maximumMeals {
            let folded = MealUsuals.foldedName(name)
            guard !folded.isEmpty, seen.insert(folded).inserted else { continue }
            result.append(name)
        }
        return result
    }
}
