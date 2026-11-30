import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// Take a trip only when it's relevant (owner, 2026-11-30: "only pop up near an airport or when you have a trip scheduled
/// in the calendar. Currently, its always showing."): inside an airport's grounds, a flight within 24 hours (a calendar
/// one only with "Flights from Calendar" on), or on a trip.
struct WorldTripRelevanceTests {
    private static let now = Date(timeIntervalSince1970: 2_000_000_000)

    private static func flight(leavingIn hours: Double, sources: PassportFlight.Sources) throws -> PassportFlight {
        try #require(PassportFlight(from: "PDX", to: "HNL", departure: now.addingTimeInterval(hours * 3_600), arrival: nil,
                                    sources: sources, timesUnsure: false,
                                    eventHash: sources.contains(.calendar) ? String(repeating: "a", count: 64) : nil))
    }

    private static func offers(airport: Bool = false, trip: Bool = false, flights: [PassportFlight] = [],
                               upcoming: [PassportFlight] = [], calendar: Bool = false) -> Bool {
        WorldTripRelevance.offersTrip(atAirport: airport, onTrip: trip, flights: flights, upcoming: upcoming,
                                      readsCalendar: calendar, now: now)
    }

    /// Nowhere near an airport with nothing booked: no row. Inside the grounds, or on a trip (End trip): the row.
    @Test func anAirportOrATripOffersItAndNothingElseDoes() {
        #expect(!Self.offers())
        #expect(Self.offers(airport: true))
        #expect(Self.offers(trip: true))
    }

    /// A calendar flight within 24 hours offers it only with "Flights from Calendar" on; one further ahead, or already
    /// gone, never does.
    @Test func aCalendarFlightWithinADayOffersItWithTheSwitchOn() throws {
        let tomorrow = try Self.flight(leavingIn: 20, sources: .calendar)
        #expect(!Self.offers(upcoming: [tomorrow]), "the switch is off by default")
        #expect(Self.offers(upcoming: [tomorrow], calendar: true))
        #expect(!Self.offers(upcoming: [try Self.flight(leavingIn: 25, sources: .calendar)], calendar: true))
        #expect(!Self.offers(upcoming: [try Self.flight(leavingIn: -1, sources: .calendar)], calendar: true))
        #expect(Self.offers(upcoming: [try Self.flight(leavingIn: 24, sources: .calendar)], calendar: true), "24 h is inside")
    }

    /// A planned Flighty flight within a day offers it with the calendar switch off; a calendar-only one in the passport
    /// needs the switch, one also in Flighty doesn't.
    @Test func aPlannedFlightOffersItWhateverTheCalendarSwitch() throws {
        #expect(Self.offers(flights: [try Self.flight(leavingIn: 6, sources: .flighty)]))
        #expect(!Self.offers(flights: [try Self.flight(leavingIn: 6, sources: .calendar)]))
        #expect(Self.offers(flights: [try Self.flight(leavingIn: 6, sources: .calendar)], calendar: true))
        #expect(Self.offers(flights: [try Self.flight(leavingIn: 6, sources: [.calendar, .flighty])]))
        #expect(!Self.offers(flights: [try Self.flight(leavingIn: 30, sources: .flighty)]))
        #expect(!Self.offers(flights: [try Self.flight(leavingIn: -3, sources: .fernlet)]), "a flown flight is no plan")
    }

    /// The lead time is the owner's pick.
    @Test func theLeadTimeIsADay() {
        #expect(WorldTripRelevance.leadTime == 86_400)
    }
}
