import Foundation
import WorldMapStore

/// When Take a trip is offered (owner, 2026-11-30: "The take a trip option should only pop up near an airport or when
/// you have a trip scheduled in the calendar. Currently, its always showing."): inside an airport's grounds (the
/// owner's pick: the flight finder's own grounds, which take in the terminals, parking and car hire), or with a flight
/// leaving within ``leadTime`` (the owner's pick: 24 hours), or while a trip is on (its End trip). Plain values, so the
/// rule is tested without a store.
///
/// A calendar flight counts only with "Flights from Calendar" on (off by default), and then only to offer the row: a
/// calendar flight may be someone else's, shared for a pick-up, so nothing is started or stamped from it (the ticket
/// is the person's own act). A flight the person imported from Flighty, or a ticket of their own, always counts.
nonisolated enum WorldTripRelevance {
    /// How far ahead a scheduled flight brings Take a trip (owner's pick, 2026-11-30).
    static let leadTime: TimeInterval = 24 * 60 * 60

    /// Whether Take a trip (or End trip) is offered now. `flights` is the passport's list (planned ones have a
    /// departure still ahead); `upcoming` the calendar's look-ahead; `readsCalendar` "Flights from Calendar".
    static func offersTrip(atAirport: Bool, onTrip: Bool, flights: [PassportFlight], upcoming: [PassportFlight],
                           readsCalendar: Bool, now: Date) -> Bool {
        if onTrip || atAirport { return true }
        let horizon = now.addingTimeInterval(leadTime)
        let soon = { (flight: PassportFlight) in flight.departure > now && flight.departure <= horizon }
        // Bounded: the calendar's look-ahead holds at most PassportBook.maxUpcomingFlights.
        if readsCalendar, upcoming.contains(where: soon) { return true }
        // Bounded: the passport's flights, each looked at once.
        return flights.contains { soon($0) && (readsCalendar || !$0.sources.subtracting(.calendar).isEmpty) }
    }
}
