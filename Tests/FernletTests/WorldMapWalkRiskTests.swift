import CoreLocation
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// One made-up airport for the plane's clock: a well-known code on a simple 3 km circle, not the shipped pack's.
private nonisolated struct RiskAirports: AirportGroundsLookup {
    let all: [WorldAirport]

    func airports(containing point: GeoPoint) -> [WorldAirport] {
        // Bounded: one airport.
        all.filter { $0.contains(point) }
    }
}

/// The state map's three map and walk risks (owner's picks of 2026-12-01).
///
/// - `walk-recording#3`: with precise location off (declined, or switched off mid-walk) the walk records nothing, so
///   the walk bar says so instead of "Precise location on for this walk".
/// - `flight-phase#0`: flying only ends with a reading, so with location off Home is the location-off Home, not the
///   plane, and a flight past 24 hours by the clock shows no plane; a late landing still lands.
/// - `map-tile-loading#0`: Offline also ends when the map draws every visible tile after a new load began or Fernlet
///   came back to the front, never on the failed load's own report.
@MainActor
struct WorldMapWalkRiskTests {
    private static let park = GeoPoint(45.5205, -122.6255)
    private static let cdgPoint = GeoPoint(49.0097, 2.5479)
    private static let start = Date(timeIntervalSinceReferenceDate: 815_000_000)
    private static let airports = RiskAirports(all: [
        WorldAirport(token: "CDG", iata: "CDG", ident: "XCDG", point: cdgPoint, countryCode: "FR", size: .large,
                     timeZoneIdentifier: "UTC", englishName: "CDG", spanishName: nil, englishCity: "CDG",
                     spanishCity: nil, grounds: .circle(radiusMetres: 3_000)),
    ])

    /// A test store whose map location is allowed While Using, precise (as iOS would answer).
    private static func allowedStore() -> FernletStore {
        let store = makeTestStore()
        store.worldLocation.apply(status: .authorizedWhenInUse, accuracy: .fullAccuracy, observed: false)
        return store
    }

    /// A reading `east` metres along the park at `second`, precise or not.
    private static func fix(_ east: Double, _ second: Double, precise: Bool) -> WorldFix {
        WorldFix(point: park.offset(east: east, north: 0), accuracy: precise ? 5 : 20,
                 at: start.addingTimeInterval(second), isPrecise: precise, speed: 1.4)
    }

    // MARK: walk-recording#3: the walk bar with precise location off

    /// The bar's line: precise on for this walk or run; off, that nothing is recording.
    @Test func theWalkBarsLineFollowsPreciseLocation() {
        #expect(WorldWalkCopy.preciseLine(kind: .walk, isPrecise: true).key == "worldWalk.precise")
        #expect(WorldWalkCopy.preciseLine(kind: .run, isPrecise: true).key == "worldWalk.precise.run")
        #expect(WorldWalkCopy.preciseLine(kind: .walk, isPrecise: false).key == "worldWalk.precise.off")
        #expect(WorldWalkCopy.preciseLine(kind: .run, isPrecise: false).key == "worldWalk.precise.off.run")
    }

    /// VoiceOver hears the precise-off line after the distance, and the usual words while precise is on.
    @Test func voiceOverHearsThatTheWalkIsNotRecording() {
        let on = WorldWalkCopy.spoken(640, kind: .walk)
        let off = WorldWalkCopy.spoken(640, kind: .walk, isPrecise: false)
        #expect(WorldWalkCopy.spoken(640, kind: .walk, isPrecise: true) == on)
        #expect(off != on && off.count > on.count)
        let runOff = WorldWalkCopy.spoken(640, kind: .run, isPrecise: false)
        #expect(runOff != off && runOff != WorldWalkCopy.spoken(640, kind: .run))
    }

    /// Precise switched off in iOS's Settings mid-walk: the walk stays on and keeps what it had, readings stop joining
    /// its line, and the facts the bar reads say approximate; precise back, the line grows again.
    @Test func preciseSwitchedOffMidWalkRecordsNothingAndTheBarCanTell() {
        let store = Self.allowedStore()
        let source = store.worldLocation
        store.startWorldWalk(at: Self.start)
        for step in 0...5 { store.recordWorldWalk(Self.fix(Double(step) * 10, Double(step) * 8, precise: true)) }
        let before = store.worldWalk.points.count
        #expect(before == 6)

        source.apply(status: .authorizedWhenInUse, accuracy: .reducedAccuracy)
        #expect(source.isWalking && store.worldWalk.isRecording, "approximate location never ends the walk")
        #expect(!source.isPrecise)
        #expect(WorldMapPresence.make(permission: source.permission, isPrecise: source.isPrecise) == .approximate)
        for step in 6...10 { store.recordWorldWalk(Self.fix(Double(step) * 10, Double(step) * 8, precise: false)) }
        #expect(store.worldWalk.points.count == before, "an approximate reading never joins the line")

        source.apply(status: .authorizedWhenInUse, accuracy: .fullAccuracy)
        #expect(WorldMapPresence.make(permission: source.permission, isPrecise: source.isPrecise) == .precise)
        // Past the stretch walked unseen, slowly enough to still be on foot.
        store.recordWorldWalk(Self.fix(110, 120, precise: true))
        #expect(store.worldWalk.points.count == before + 1)
        store.worldWalk.cancel()
        source.stopWalk()
    }

    // MARK: flight-phase#0: the plane with no reading to end it

    /// The detector's clock: a flight is overdue only past its longest by the clock, and only while one is under way.
    @Test func aFlightIsOverdueADayAfterTakeOffByTheClock() {
        var detector = FlightDetector()
        #expect(!detector.isFlightOverdue(at: Self.start.addingTimeInterval(30 * 86_400)))
        let nowhere = GeoPoint(44.0, -110.0)
        _ = detector.observe(FlightFix(point: nowhere, at: Self.start, accuracy: 10, speed: 480 / 3.6), airports: Self.airports)
        #expect(detector.isFlying)
        #expect(!detector.isFlightOverdue(at: Self.start))
        #expect(!detector.isFlightOverdue(at: Self.start.addingTimeInterval(FlightDetector.longestFlight)))
        #expect(detector.isFlightOverdue(at: Self.start.addingTimeInterval(FlightDetector.longestFlight + 1)))
        #expect(detector.isFlying, "asking the clock ends nothing: the next reading does")
    }

    /// A flight past its longest by the clock still lands at the first reading on the ground inside an airport: the
    /// clock only stops the plane showing, so the airport and the flight are never lost to it.
    @Test func anOverdueFlightStillLandsAtItsNextReading() {
        var detector = FlightDetector()
        let nowhere = GeoPoint(44.0, -110.0)
        _ = detector.observe(FlightFix(point: nowhere, at: Self.start, accuracy: 10, speed: 480 / 3.6), airports: Self.airports)
        let late = Self.start.addingTimeInterval(30 * 3_600)
        #expect(detector.isFlightOverdue(at: late))
        let landing = detector.observe(FlightFix(point: Self.cdgPoint, at: late, accuracy: 10, speed: 1), airports: Self.airports)
        #expect(landing.events == [.airportFound(token: "CDG", how: .landing, at: late),
                                   .landed(token: "CDG", from: nil, departed: Self.start, at: late)])
        #expect(landing.mayKeep && !detector.isFlying && !detector.isFlightOverdue(at: late))
    }

    /// Only an answer that lets Fernlet read location can end a flight, so only then does Home show the plane.
    @Test func thePlaneNeedsLocationOn() {
        #expect(WorldFlyingHome.readsLocation(.whileUsing))
        #expect(WorldFlyingHome.readsLocation(.always))
        #expect(!WorldFlyingHome.readsLocation(.denied))
        #expect(!WorldFlyingHome.readsLocation(.notAsked))
        #expect(WorldFlyingHome.showsGateFlight(isFlying: true, overdue: false))
        #expect(!WorldFlyingHome.showsGateFlight(isFlying: true, overdue: true))
        #expect(!WorldFlyingHome.showsGateFlight(isFlying: false, overdue: false))
    }

    /// Location turned off after take-off: Home stops showing the plane (it used to stay for good, across
    /// relaunches), the flight itself stays on, and the plane is back when location is. A day after take-off it shows
    /// no plane even with location on and no reading.
    @Test func locationOffWinsOverThePlaneAndADayEndsIt() {
        let store = Self.allowedStore()
        let source = store.worldLocation
        source.flights.useAirports({ Self.airports }, iataCode: { $0 })
        let cruise = WorldFix(point: GeoPoint(45.7640, 4.8357), accuracy: 10, at: Self.start, isPrecise: true, speed: 870 / 3.6)
        source.deliver(cruise)
        #expect(source.flights.isFlying)
        let soon = Self.start.addingTimeInterval(3_600)
        #expect(WorldFlyingHome.shows(store, at: soon))

        source.apply(status: .denied, accuracy: .fullAccuracy)
        #expect(source.flights.isFlying, "turning location off ends no flight")
        #expect(!WorldFlyingHome.shows(store, at: soon), "location off: the location-off Home, not the plane")

        source.apply(status: .authorizedWhenInUse, accuracy: .fullAccuracy)
        #expect(WorldFlyingHome.shows(store, at: soon))
        #expect(WorldFlyingHome.shows(store, at: Self.start.addingTimeInterval(FlightDetector.longestFlight)))
        #expect(!WorldFlyingHome.shows(store, at: Self.start.addingTimeInterval(FlightDetector.longestFlight + 60)))
        #expect(source.flights.isFlightOverdue(at: Self.start.addingTimeInterval(FlightDetector.longestFlight + 60)))
    }

    // MARK: map-tile-loading#0: Offline's second way out

    /// The failed load's own "drew every tile" report is never believed: a map half drawn from its cache stays Offline.
    @Test func theFailedLoadsOwnRenderReportKeepsOffline() {
        let status = WorldTileStatus()
        status.loading()
        status.failed()
        status.rendered(fully: true)
        #expect(status.state == .failed && !status.believesRender)
    }

    /// A load that began after the failure and then drew every visible tile ends Offline, with no "finished loading"
    /// from MapKit; a draw with tiles missing does not.
    @Test func aFullDrawAfterANewLoadEndsOffline() {
        let status = WorldTileStatus()
        status.failed()
        status.loading()
        #expect(status.state == .failed, "a retry must not hide the offline plate before tiles arrive")
        status.rendered(fully: false)
        #expect(status.state == .failed)
        status.rendered(fully: true)
        #expect(status.state == .ready && status.loadingSince == nil && !status.believesRender)
    }

    /// Coming back to the front makes the map's next full draw end an Offline from before; Offline stays until then.
    @Test func comingBackToTheFrontLetsAFullDrawEndOffline() {
        let status = WorldTileStatus()
        status.failed()
        status.returnedToFront()
        #expect(status.state == .failed, "the front edge alone uncovers nothing")
        status.rendered(fully: true)
        #expect(status.state == .ready)
        // With nothing failed, the front edge and a full draw change nothing.
        status.returnedToFront()
        status.rendered(fully: true)
        #expect(status.state == .ready && !status.believesRender)
    }

    /// A retry that fails again starts over: its own draw report is not believed either.
    @Test func aRetryThatFailsAgainStaysOffline() {
        let status = WorldTileStatus()
        status.failed()
        status.loading()
        status.failed()
        status.rendered(fully: true)
        #expect(status.state == .failed)
    }

    /// A full draw never ends the loading plate by itself (only Offline has the second way out), and the plate under
    /// the status plate follows the state.
    @Test func aFullDrawLeavesLoadingAloneAndThePlateFollows() {
        let status = WorldTileStatus()
        status.loading()
        status.rendered(fully: true)
        #expect(status.state == .loading)
        status.failed()
        #expect(Self.notice(status) == .offline)
        status.loading()
        status.rendered(fully: true)
        #expect(Self.notice(status) == nil)
    }

    /// The map's plate for a tile status on an ordinary day (precise, walked before, on foot).
    private static func notice(_ status: WorldTileStatus) -> WorldMapNoticeKind? {
        WorldMapNoticeKind.make(presence: .precise, tiles: status.state, loadingLong: false,
                                liftedCells: WorldMapNoticeKind.firstDayCellLimit + 1, isDecoy: false, isWalking: false)
    }
}
