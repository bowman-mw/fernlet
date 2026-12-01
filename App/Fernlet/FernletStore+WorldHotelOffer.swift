import Foundation
import WorldMapStore

/// The hotel check-in offer on the store (owner, 2026-11-15: "when checking in at a hotel, it should unlock a circle
/// half the diameter of the home circle. And when you show up to a hotel, the option to check in should pop up on the
/// blue button"; "Ask apple maps whats nearby every time a drive ends").
///
/// - **The gate** (``worldHotelLookupAllowed(at:defaults:)``): when a drive ends, the location source's
///   ``WorldHotelOfferKeeper`` asks Apple Maps round where it ended only with no decoy, precise location, a switch on
///   for at least one kind, and the end point not within ``HomeBook/atRadius`` of a home or the current hotel. It
///   asks only for the kinds whose switch is on (``worldDriveEndCategories(defaults:)``): hotels and gyms with
///   "Remember places I stop at", restaurants with "Remember places I eat out" (owner's picks N1-B and N5-B,
///   2026-11-27; the arrival offers are `FernletStore+WorldArrivalOffer`).
/// - **The offer** (``worldHotelOffer``) is held in memory only, never written; the blue button shows "Check in at the
///   Ace". A hotel stayed at before is offered too, and checking in there is a welcome back (``HomeBook/checkingIn(_:)``).
/// - **Checking in** opens the Remember this place sheet with Hotel picked (``WorldPlaceSheetMode/checkIn(_:)``),
///   its name field filled in from Apple Maps (``worldHotelCheckInStart(_:)``) for the person to keep or change
///   (owner's pick HOTEL-name, 2026-12-01, for Apple's terms on storing Map Data). Only the name they confirm is
///   kept, "Your hotel" when they leave it empty (``checkInAtWorldHotelOffer(named:at:)``), in their own hotel
///   book, encrypted on this iPhone; Apple's name is never written, and the offer goes with the check-in.
extension FernletStore {
    /// Gives the offer keeper its gate (called with the rides' wiring, before the first reading).
    func wireWorldHotelOffers() {
        worldLocation.hotelOffers.mayLook = { [weak self] point in self?.worldHotelLookupAllowed(at: point) ?? false }
        worldLocation.hotelOffers.categories = { [weak self] in self?.worldDriveEndCategories() ?? [] }
        worldPlaces.onArrival = { [weak self] offer in self?.worldArrivalFound(offer) }
        worldPlaces.holdsArrival = { [weak self] in self?.worldLocation.hotelOffers.arrival != nil }
    }

    /// Whether a drive ending at `point` may ask Apple Maps what is round it: never in a decoy, without precise
    /// location, with every kind's switch off, or at a home or the current hotel.
    func worldHotelLookupAllowed(at point: GeoPoint, defaults: UserDefaults = .standard) -> Bool {
        guard !duressSessionActive, worldLocation.isPrecise, !worldDriveEndCategories(defaults: defaults).isEmpty else { return false }
        return worldHomes.base(near: point) == nil
    }

    /// The kinds a drive's end asks Apple Maps for, by the switches now (``WorldArrivalRules/driveEndCategories(remembersPlaces:remembersEatingOut:)``).
    func worldDriveEndCategories(defaults: UserDefaults = .standard) -> [WorldNearbyCategory] {
        WorldArrivalRules.driveEndCategories(remembersPlaces: WorldMapPreferences.remembersPlaces(in: defaults),
                                             remembersEatingOut: WorldMapPreferences.remembersEatingOut(in: defaults))
    }

    /// The hotel to offer a check-in at now: none in a decoy, nor once the current stay is at that hotel.
    var worldHotelOffer: WorldHotelOffer? {
        guard !duressSessionActive, let offer = worldLocation.hotelOffers.offer else { return nil }
        if let stay = worldHomes.hotel, stay.point.distance(to: offer.point) <= HomeBook.sameHotelRadius { return nil }
        return offer
    }

    /// What the check-in sheet's name field starts with for `offer`, and whether it came from Apple Maps: a hotel
    /// stayed at before within ``HomeBook/sameHotelRadius`` starts with the person's own name for it (a welcome back),
    /// else Apple's name, else empty (the prompt then reads "Your hotel").
    func worldHotelCheckInStart(_ offer: WorldHotelOffer) -> (name: String, fromAppleMaps: Bool) {
        let before = worldHomes.pastHotels.first { $0.point.distance(to: offer.point) <= HomeBook.sameHotelRadius }
        if let before { return (before.label, false) }
        let apple = offer.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return (apple, !apple.isEmpty)
    }

    /// "Check in here" on the check-in sheet: starts the stay under the name the person confirmed (Apple's name is
    /// only ever the field's starting text), "Your hotel" when they left it empty, at `point`; the offer goes.
    /// Whether it checked in.
    @discardableResult
    func checkInAtWorldHotelOffer(named name: String, at point: GeoPoint) -> Bool {
        let label = PlaceRecord.validLabel(name) ?? WorldHomeCopy.defaultHotelName
        let checkedIn = checkInWorldHotel(HomePlace(kind: .hotel, label: label, point: point))
        if checkedIn { worldLocation.hotelOffers.clear() }
        return checkedIn
    }
}
