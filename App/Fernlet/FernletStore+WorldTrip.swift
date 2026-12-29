import Foundation
import WorldMapStore

/// Take a trip on the store (World-Airports-Spec §5, §7, §10.7): what the blue button's trip row and the airport's
/// card read, the ticket's suggestions and starting values, Sprout's boarding pass, and today's calendar flight at
/// the airport. Everything is read on this iPhone; the destination is kept only in the flight keeper's sealed
/// vault state (``WorldFlightKeeper/tripFile``). **A decoy** offers no trip, opens no ticket or pass, and reads no
/// calendar flight; with "Airports and flights" off there is no Take a trip, but a trip a flight started can still be
/// ended.
extension FernletStore {
    /// Whether Take a trip is offered: never in a decoy, nor with "Airports and flights" off.
    var worldMayTakeTrip: Bool {
        !duressSessionActive && keepsWorldAirportsAndFlights()
    }

    /// The airport whose grounds hold the person, by name, for the blue button's card (nil while flying or in a decoy).
    var worldQuickStartAirportName: String? {
        worldCurrentAirport.map { WorldAirportCopy.name($0) }
    }

    /// The airport whose grounds hold the person, from the bundled list.
    var worldCurrentAirport: WorldAirport? {
        let flights = worldLocation.flights
        guard !duressSessionActive, !flights.isFlying, let token = flights.currentAirport else { return nil }
        return flights.airportsShelf.pack()?.airport(token: token)
    }

    /// The trip row: "Take a trip" near an airport or with a flight within a day (``WorldTripRelevance``), or "End trip ·
    /// London" while one is on; nil where it isn't offered. End trip shows whenever a trip is on, even with "Airports and
    /// flights" off (owner 2026-11-30): a flight the gate found still starts one, so the person can always end it.
    var worldQuickStartTripOption: WorldQuickStartOption? {
        guard !duressSessionActive else { return nil }
        let flights = worldLocation.flights
        if flights.isOnTrip { return .endTrip(city: flights.tripDestination.map(worldTripCity)) }
        guard worldMayTakeTrip, worldOffersTrip() else { return nil }
        return .takeATrip(companion: WorldRecenterCopy.companionName(self))
    }

    /// Whether Take a trip is relevant now (owner, 2026-11-30): inside an airport's grounds, a flight leaving within a
    /// day (a calendar one only with "Flights from Calendar" on), or a trip on. Read in memory; no calendar read.
    func worldOffersTrip(now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        let book = WorldExploreState.book(self)
        return WorldTripRelevance.offersTrip(atAirport: worldCurrentAirport != nil, onTrip: worldLocation.flights.isOnTrip,
                                             flights: book.flights, upcoming: book.upcomingFlights,
                                             readsCalendar: WorldMapPreferences.readsCalendarFlights(in: defaults), now: now)
    }

    /// A destination's city in the app's language ("London"), or its code.
    func worldTripCity(_ destination: WorldTripDestination) -> String {
        WorldBoardingPassRule.city(of: destination, airports: worldLocation.flights.airportsShelf.pack(),
                                   spanish: WorldExploreCopy.showsSpanish)
    }

    /// The ticket's suggestions for `text` from the bundled list, at most `limit` (none in a decoy).
    func worldTripSuggestions(_ text: String, limit: Int) -> [WorldTripSuggestion] {
        guard !duressSessionActive, let pack = worldLocation.flights.airportsShelf.pack() else { return [] }
        return WorldTripSuggestions.search(text, in: pack.airports, spanish: WorldExploreCopy.showsSpanish, limit: limit)
    }

    /// The ticket as it opens: From the airport the person is at (or blank), today, and what today's calendar flight
    /// fills in (`today`: To and the departure time).
    func worldTicketRequest(today: WorldTripToday?, now: Date = Date()) -> WorldTripTicketRequest {
        let from = worldCurrentAirport.map { WorldBoardingPass.Stop(code: $0.code, place: WorldAirportCopy.city($0)) }
        var request = WorldTripTicketRequest(from: from, date: now)
        if let today {
            request.destination = .airport(today.destination)
            request.text = today.city
            request.departure = today.departure
        }
        request.offersCalendar = worldTicketOffersCalendar(atAirport: from != nil, filledIn: today != nil,
                                                           access: EventKitCalendarSource.currentAccess())
        return request
    }

    /// Whether a ticket offers to turn on Flights from Calendar (owner's pick, 2026-11-02): at an airport, with To not
    /// filled in, the switch off and iOS not having refused (it wouldn't ask again). Never in a decoy, nor with
    /// "Airports and flights" off.
    func worldTicketOffersCalendar(atAirport: Bool, filledIn: Bool, access: CalendarAccess,
                                   defaults: UserDefaults = .standard) -> Bool {
        atAirport && !filledIn && access != .refused && !duressSessionActive && !worldFog.atlas.isDecoy
            && keepsWorldAirportsAndFlights(defaults: defaults) && !WorldMapPreferences.readsCalendarFlights(in: defaults)
    }

    /// "Start trip": starts the trip, sealing its destination. False in a decoy, with the switch off, or on a trip.
    @discardableResult
    func startWorldTrip(to destination: WorldTripDestination?, at date: Date = Date()) -> Bool {
        guard worldMayTakeTrip else { return false }
        defer { wantWorldMaps() }
        return worldLocation.flights.startTrip(to: destination, at: date)
    }

    /// "End trip".
    func endWorldTrip(at date: Date = Date()) {
        worldLocation.flights.endTrip(at: date)
    }

    /// Sprout's boarding pass for the tower of `airport` (§5); nil in a decoy.
    func worldBoardingPass(at airport: WorldAirport, now: Date = Date()) -> WorldBoardingPass? {
        guard !duressSessionActive else { return nil }
        let flights = worldLocation.flights
        return WorldBoardingPassRule.pass(at: airport, isOnTrip: flights.isOnTrip, destination: flights.tripDestination,
                                          tripStartedAt: flights.tripStartedAt, flights: WorldExploreState.book(self).flights,
                                          airports: flights.airportsShelf.pack(), spanish: WorldExploreCopy.showsSpanish, now: now)
    }

    /// What today's calendar flight depends on, for Home to read it again when any of it changes (§10.7): the airport,
    /// the trip, the flight, a decoy, and the upcoming flights, because a calendar look can finish after the person
    /// reached the airport. In memory only. Bounded by `PassportBook/maxUpcomingFlights`.
    var worldTripTodaySource: [String] {
        let flights = worldLocation.flights
        return [flights.currentAirport ?? "", flights.isOnTrip ? "trip" : "", flights.isFlying ? "air" : "",
                duressSessionActive ? "decoy" : ""]
            + worldFog.atlas.book.upcomingFlights.map { "\($0.route)@\($0.departure.timeIntervalSince1970)" }
    }

    /// Today's calendar flight from the airport the person is at (§10.7), while no trip is on: where it goes, its
    /// city and its departure. Nil elsewhere, in a decoy, with either switch off, or with none. DEBUG
    /// `FERNLET_UI_TEST_TRIP=today` stands a made-up one in.
    func worldTripToday(now: Date = Date()) -> WorldTripToday? {
        let flights = worldLocation.flights
        guard !duressSessionActive, !flights.isOnTrip, let airport = worldCurrentAirport else { return nil }
        let pack = flights.airportsShelf.pack()
        let city = { (code: String) in pack?.airport(code: code).map { WorldAirportCopy.city($0) } ?? code }
        if let staged = UITestSupport.tripSceneToday(now: now) {
            return WorldTripToday(destination: staged.destination, departure: staged.departure, city: city(staged.destination))
        }
        guard let iata = airport.iata, let today = worldCalendarFlightToday(atAirport: iata, now: now) else { return nil }
        return WorldTripToday(destination: today.destination, departure: today.departure, city: city(today.destination))
    }
}

/// Today's calendar flight from the airport the person is at (§10.7): its destination's IATA code, that city's name
/// in the app's language, and its departure. In memory only, never in a widget or notification.
nonisolated struct WorldTripToday: Equatable, Sendable {
    let destination: String
    let departure: Date
    let city: String
}
