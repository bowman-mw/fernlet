import CoreLocation
import FernletFoundation
import Foundation
import WorldMapStore

/// One location reading for the World map, in plain coordinates: no CoreLocation type leaves this file.
nonisolated struct WorldFix: Equatable, Sendable {
    /// Where.
    let point: GeoPoint
    /// The reading's horizontal accuracy, in metres (smaller is better).
    let accuracy: Double
    /// When it was taken.
    let at: Date
    /// Whether the person allowed precise location (with approximate location iOS hands over a point
    /// somewhere in the area).
    let isPrecise: Bool
    /// CoreLocation's own speed for the reading, in metres a second; nil when it gave none (W-14: the stop
    /// watch tells a car pulling away from a red light from a person who stopped).
    var speed: Double? = nil
    /// CoreLocation's course for the reading, in degrees clockwise from true north; nil when it gave none (the
    /// follow glide carries Sprout on along it between a drive's readings, ``WorldFollowGlide``).
    var course: Double? = nil
    /// Whether car detection says the person is in a car (round 7: Motion's automotive activity, read only
    /// while "Log my bike rides" or background mapping is on, and allowed); nil when Motion is off, and the stop watch then keeps its
    /// speed rule (W-14).
    var inCar: Bool? = nil
    /// Whether CarPlay or one of the person's cars (`WorldCarKeeper.isLinked`) was connected (ferry and train build,
    /// owner 2026-11-15): a train never has one, a ferry may carry one. Unlike ``inCar`` (Motion's automotive, true on a
    /// train too), false proves nothing: a taxi, a bus, a friend's car.
    var carLinked = false
    /// Whether the reading is inside the grounds of the airport just landed at (the flight gate): the passport
    /// reads nothing from it, so a country and its continent stamp only once the person leaves (World-Airports-Spec
    /// §4.2, the owner's note on 9).
    var atLandedAirport = false
    /// Whether the reading is inside an airport's grounds, not flying (the flight gate's current airport): there only
    /// walking lifts the fog (owner 2026-11-02, decided 2026-11-13), so the plane train clears no concourse.
    var atAirport = false
    /// What the person said the drive under way is on the blue button (owner, 2026-11-30); nil for a car, unsaid, or
    /// on foot. Each drive reading carries it, so a ride the fog keeper starts again mid-drive (a long gap, an airport
    /// station) keeps it.
    var rideLabel: WornRideLabel? = nil
    /// The reading's altitude above sea level and its accuracy, in metres; nil when CoreLocation gave none (the
    /// flight gate tells a climb-out from a train leaving an airport's station by it).
    var altitude: Double? = nil
    var verticalAccuracy: Double? = nil
}

/// A stop iOS noticed in Always mode's low-power visits, in plain values: where, how sure, and when the
/// person arrived (World build step 5c: background visits fill "Where you've been").
nonisolated struct WorldVisit: Equatable, Sendable {
    /// Where.
    let point: GeoPoint
    /// How sure, in metres.
    let accuracy: Double
    /// When the person arrived.
    let arrived: Date
    /// When the person left, once iOS knows (a visit is delivered again on departure); nil until then.
    /// Read only against the person's homes and hotel (round 6, `ref-home-where`: "you left").
    var departed: Date? = nil
}

/// The person's location answer, as the World map reads it.
nonisolated enum WorldLocationPermission: Equatable, Sendable {
    /// Not asked yet.
    case notAsked
    /// Declined, or restricted on this phone.
    case denied
    /// While Using the App (the default the World map asks for).
    case whileUsing
    /// Always: only for the opt-in low-power mode.
    case always
}

/// Who a recording in ``WorldLocationSource`` is for (watch plan step 6, 2026-12-19): each holds its own claim on the
/// updates and the one background session, and gives back only its own. The raw values are frozen tokens.
nonisolated enum WorldWalkHolder: String, CaseIterable, Sendable {
    /// The map walk or run the person started (``WorldLocationSource/isWalking``).
    case world
    /// A guided run, walk or ride outdoors. It never ends by a detected drive or ride, or by standing still: the
    /// guided run says when it is over.
    case guided
}

/// What the World map's continuous background updates follow, with Always and background mapping on
/// (round 7): a drive's road (`nf-car`), a bike ride's line (Refinements group 19, `ref-ride-line`), or a walk
/// nobody started (owner 2026-11-21).
nonisolated enum WorldTrace: Equatable, Sendable {
    /// A drive car detection found: traced as a lane of fog 25 m either side of the road.
    case drive
    /// A bike ride Motion found: followed closely for its line, lifting the fog like a walk.
    case ride
    /// A walk a listen saw (owner 2026-11-21, pick A): followed at the walk pace until the person is still, lifting
    /// the fog as any walk does.
    case walk
}

/// The World map's location, following the permission the person gave (design page answer 3; World
/// app plan step 5a). **The only new file in the app that imports CoreLocation**
/// (`MapAndLocationConfinementBoundaryTests`; the other is `WeatherKitService.swift`).
///
/// - **While Using:** updates run only while Fernlet is open, a panel or sheet over the map or not (W-09 (i),
///   owner 2026-10-26), and stop when the app goes to the background (``startForeground()`` /
///   ``stopForeground(leavingFront:)``), every 10 m of movement — every 25 m at ten-metre accuracy while the map is behind
///   a panel, sheet or tab and nothing records (``offMapPace``). Every reading iOS delivers is handed on, in order.
/// - **Always, low power (opt-in, off by default):** iOS's visit and significant-change updates
///   (``setLowPowerAlways(_:)``), which need no `location` background mode and use little battery.
/// - **A drive, traced (round 7; owner 2026-10-26: "For the car it should show where you've been while
///   driving even if it's in the background"):** with Always and background mapping on, a drive that car
///   detection finds (``WorldRideKeeper/onDrivingChanged``) switches to continuous updates that keep running
///   in the background (the `location` background mode, automotive navigation), so the map uncovers the road
///   driven as a lane (`nf-car`, 25 m either side). When the drive ends, exactly what ran before comes back: the
///   low-power mode stays, a walk or the map in front keep their updates, and otherwise the updates stop. This
///   widens the `location` background mode's use beyond a walk the person started; the approved privacy sentence
///   says so ("…and, while you're driving or riding, the road you take"). Never without Always and background
///   mapping, and never during a walk (``tracesDrive(permission:backgroundMapping:declaresBackground:walking:)``).
/// - **Fernlet ends a trace, not iOS (owner 2026-11-09: trips dropping in the background, "really long stop
///   lights"):** iOS never pauses a trace's updates (`pausesLocationUpdatesAutomatically` off while one runs),
///   because paused updates never come back on their own and a long light or a jam looked like a parked car.
///   Car detection's own parked rule ends the drive instead. After a drive that ended on foot, which a light can
///   still fake, the updates keep running for ``traceCoolDown``, so a drive picking up again is traced at once
///   (``coolsDown(after:)``); a parked drive goes straight to the leaving fence.
/// - **The leaving fence (same day):** with Always and background mapping on, whenever continuous updates stop
///   (the app goes to the background, a trace, a walk or a listen ends) and with every low-power reading, iOS is
///   asked to watch a circle round the latest reading (``fenceRadius(afterQuietListens:accuracy:)``, region
///   monitoring, which needs no GPS). Leaving it wakes Fernlet, even after iOS closed it, for a listen: continuous
///   updates for ``listenTime`` so car and bike detection can tell a drive or a ride from a walk, much sooner
///   than iOS's significant-change updates (often half a kilometre and minutes later, too far apart for the speed
///   rule). A drive or ride found takes the updates over; a listen that finds none ends and the next fence is
///   wider (up to ``maxFenceRadius``, so a long walk costs a few short listens), until a trace or a visit resets
///   it. A low-power reading faster than walking starts a listen too
///   (``listens(afterLowPowerSpeed:)``). Background mapping off, Always withdrawn or the delete funnel take the
///   fence down (``removeLeavingFence()``).
/// - **A locked launch (owner 2026-11-09):** when iOS relaunches a closed Fernlet with the phone locked, a source
///   starts before the store (`WorldLockedMapping`), answering "is background mapping on?" from the switch's marker
///   (``init(manager:backgroundMapping:)``); the store's own source is that one once the phone unlocks.
/// - **Never waiting on CoreLocation at start (the launch hang of 2026-12-02):** building the source asks CoreLocation
///   nothing. Reading the manager's permission before CoreLocation has answered is a synchronous call to iOS's
///   location service on the main thread, and launches of a build in the simulator were sampled waiting in it on
///   "Getting Fernlet ready…". The permission comes from ``locationManagerDidChangeAuthorization(_:)``, which iOS calls once the
///   manager exists; that first answer counts as the answer at start, not a change (``answer(status:accuracy:)``).
///   Until it comes ``permission`` reads `.notAsked`, ``awaitsAnswer`` is true (Home shows the first day's map, no
///   intro), and a start asked for meanwhile (``startForeground()``, a listen) waits and runs when it comes.
/// - **Car signals (owner 2026-11-09):** ``cars`` reads the audio route with every reading and on each route change;
///   CarPlay or a car the car book knows connected holds a drive and shortens its start (`WorldRideKeeper.carLinked`),
///   and connecting while the app runs in the background starts a listen. Driving Focus's "Map my drive" filter and the
///   Start a drive / End a drive actions reach ``hintDrive(_:now:)``: a hint shortens the start for ``hintLife`` and
///   listens ``hintListenTime``; its end ends a quiet drive.
/// - **A road trip's passengers trace no drive (owner-approved 2026-11-10, World-RoadTrip-Spec `rt-mapper`):** while a
///   road trip is on and another member's iPhone maps (``setRoadTripPassenger(_:)``, told by the trip's keeper), no drive
///   trace starts and one running stops (``startsTrace(_:roadTripPassenger:)``): "the others stay in background mapping's
///   low-power mode until the next stop". Car detection still runs, so Sprout rides along, and the low-power mode, the
///   leaving fence and its listens stay, except that no listen starts, and one running ends, once the passenger is
///   known to be driving (``listens(roadTripPassenger:driving:)``): a listen only looks for a drive to trace, so fence
///   after fence down the road would trace the drive by another name. A bike ride is followed as ever.
/// - **A bike ride, followed closely (Refinements group 19, `ref-ride-line`, owner-approved 2026-10-29):**
///   exactly as a drive is traced, under the same conditions
///   (``followsRide(permission:backgroundMapping:declaresBackground:walking:)``), a ride car and bike
///   detection finds (``WorldRideKeeper/onCyclingChanged``) gets continuous background updates for the
///   `fitness` activity, so its line is drawn without cutting corners; the blue pill shows while it runs. It
///   stops when the ride ends, or at once when background mapping goes off.
/// - **A walk nobody started, followed (owner 2026-11-21, pick A of the city-walk investigation):** a pocketed walk
///   used to get one listen per fence, each fence twice as wide, so about a quarter of it was uncovered. Now a listen
///   that sees steady walking (`WorldWalkFollow`: good readings at walking pace and, where Motion is read, Motion
///   saying walking or running) keeps the continuous background updates as a third trace, ``WorldTrace/walk``, at
///   ``walkPace`` for the `fitness` activity, until the person has been still a few minutes; then the fence is armed
///   at its narrowest. A drive or a bike ride found takes the updates over as ever, and a road trip's passenger who
///   turns out to be driving loses the follow at once (`followWalk(_:)`), so a passenger's drive is never traced
///   by another name. Under exactly a trace's conditions (Always, background mapping on, no walk the person started);
///   the blue pill shows while it runs. **Why not `CLLocationUpdate.liveUpdates`:** read against Apple's
///   documentation on 2026-11-20, it takes no distance filter or accuracy, its `stationary` flag's behaviour is not
///   documented, and its background session is to be created in the foreground, while a follow starts from a fence
///   exit in the background; so the rules stay Fernlet's own, on the manager that already runs the fence.
/// - **Staying awake after a background wake (the owner's phone log of 2026-11-20):** iOS suspended Fernlet about ten
///   seconds into 11 of 13 listens, and into a drive's trace started by a fence exit, so a listen was a burst of a few
///   readings and a walk follow started from one would stall the same way. Updates started with Fernlet open kept
///   running. Three things answer it, each from Apple's own words (read 2026-11-20), none provable on a simulator:
///   (1) a background activity session held for background mapping (`mappingSession`): Apple says a new session
///   must start in the foreground but an outstanding one can be rejoined from the background, and must be re-created
///   at once on a background launch (WWDC23 "Discover streamlined location updates"), so it is made with
///   CoreLocation's first answer after the source is built, whenever Fernlet opens, and when the mode turns on, and
///   it ends with the mode; (2) no distance filter while Fernlet is not open (``managerFilter(for:appOpen:)``): an
///   Apple engineer's reply (Developer Forums thread 726945) says that since iOS 16.4 an app running both standard updates and significant-change monitoring may be
///   suspended in the background when it sets a distance filter, unless the filter is off and the accuracy a hundred
///   metres or better, or the location indicator shows; the readings are thinned here to the same spacing instead
///   (``handsOn(_:after:spacing:)``), so the keepers do no more work than before; (3) a listen ends by the clock of
///   the readings as well as by its sleeping task, which does not run while suspended (`listenUntil`).
/// - **Leaving the front while moving (the owner's phone log of the evening of 2026-11-20):** every time Fernlet
///   went to the background on a ten-minute walk the updates stopped in the same second, and no fence exit came
///   during the walk (iOS delivered eight fence or visit wakes all evening). So when Fernlet leaves the front with
///   nothing continuous running, and the recent readings or Motion show the person moving
///   (``listensOnLeaving(readingsMoving:motion:motionKnown:now:)``, `WorldMoveWatch`), a listen starts at once, with
///   the fence armed behind it as ever; the readings taken with Fernlet open already count toward its walk, so a
///   walk under way is followed within seconds. Standing still starts none: the updates stop and only the fence
///   watches, exactly as before. A trace or a listen already running when Fernlet comes to the front or leaves it
///   is never touched by either.
/// - **Subway hops (owner 2026-11-21):** underground nothing is traced. When a good reading comes back after a gap
///   that could be a ride (`WorldSubwayHopWatch`), Motion's history for the gap is read once, and a gap that was
///   mostly automotive at a train's pace is handed to ``onSubwayHop`` to be kept as a dotted hop. No GPS is used for
///   it, and only where Motion is read.
/// - **The tracker diary (owner 2026-11-21):** while its Settings switch is on, ``diary`` is told of each fence exit,
///   fence armed, listen, trace, mode and Motion change, and counts each minute's readings by accuracy. Never a
///   coordinate: `WorldDiaryEvent` has no field for one.
/// - **Asking:** ``requestWhileUsing()`` and ``requestAlways()`` are called only from the approved
///   permission screens (step 5c: the map intro's Turn on location, and Settings → Home map's background
///   mapping after its explainer); nothing here asks on its own.
/// - **A walk or run** (``startWalk(for:)`` / ``stopWalk(for:)``, plan step 5b): updates keep running while a walk
///   or run the person started records, even when the map leaves the screen. With approximate location it
///   asks for precise location for this walk only (temporary full accuracy, purpose `WorldWalk`; asked once, at the
///   start: while ``isPrecise`` is false the walk bar says the walk isn't recording, owner 2026-12-01), and it
///   holds a background activity session (the `location` background mode) so a walk with the phone in a
///   pocket keeps its line. Both Info.plist halves ship with the approved strings (step 5c); a build
///   without one skips it, never crashes into it.
/// - **A guided run outdoors** (watch plan step 6, 2026-12-19) records through the same claim: ``startWalk(for:)`` and
///   ``stopWalk(for:)`` take a ``WorldWalkHolder``. Readings, pace and the one background session last while anyone
///   holds a claim (``isRecordingWalk``), and no trace, follow or listen starts meanwhile; only the map's own walk
///   (``isWalking``) ends by itself on a drive, a ride, a flight or standing still. Losing the permission ends both, and
///   ``onGuidedLocationLost`` tells the guided side. A guided claim never asks for anything, precise location included.
/// - **Background mapping on** (``WorldMapPreferences/alwaysLowPower(in:)``) arms the low-power mode as soon
///   as Always is allowed, including when iOS relaunches the app for a visit (the store builds this source at
///   launch when the switch is on, W-09 B1). Allowing Always later, in iOS's Settings, turns the switch on
///   (``turnsOnBackgroundMapping(from:to:)``).
///
/// Every reading goes first to the flight gate (``flights``: nothing flown over goes further), then to car and
/// bike detection (``rides``), then to ``onFix`` as a ``WorldFix``
/// carrying its in-car answer, and every low-power visit to ``onVisit`` as a ``WorldVisit``; what to do with
/// them (lift the fog, note a stop) is the keepers' call. Delegate
/// callbacks arrive off the main actor and hop to it with the values they carry, as `WeatherKitService` does.
@MainActor
@Observable
final class WorldLocationSource: NSObject {
    /// The person's current answer (`.notAsked` until CoreLocation's first answer, ``hasAnswer``).
    private(set) var permission: WorldLocationPermission = .notAsked
    /// Whether CoreLocation's first answer has come (``answer(status:accuracy:)``, or a test's ``apply(status:accuracy:observed:)``).
    private(set) var hasAnswer = false
    /// Whether the person's answer is still to come: iOS's prompt is up (``isAsking``), or CoreLocation has not given
    /// its first answer yet. Home shows the first day's map meanwhile, never the off scene or the intro.
    var awaitsAnswer: Bool { isAsking || !hasAnswer }
    /// Whether the map's updates were asked for (``startForeground()``) before CoreLocation's first answer: they start
    /// when it comes, unless ``stopForeground(leavingFront:)`` came first.
    @ObservationIgnored private var wantsForeground = false
    /// A listen asked for before CoreLocation's first answer (a fence exit, a car, a hint on a cold launch): it runs
    /// when the answer comes, for what is left of it, under the usual rules (``startListening(for:because:)``).
    @ObservationIgnored private var pendingListen: (until: Date, reason: WorldListenReason)?
    /// Whether precise location is allowed.
    private(set) var isPrecise = false
    /// The latest reading this session.
    private(set) var latest: WorldFix?
    /// Called with every reading.
    @ObservationIgnored var onFix: ((WorldFix) -> Void)?
    /// Called with every low-power visit (Always mode).
    @ObservationIgnored var onVisit: ((WorldVisit) -> Void)?
    /// Called with each subway hop found (`lookForHop(_:)`); the fog keeper keeps it.
    @ObservationIgnored var onSubwayHop: ((WorldSubwayHopCandidate) -> Void)?
    /// Called when a walk the person started ends by itself (owner 2026-11-30, ``WorldWalkEnd``), with the time no
    /// point after which is on foot (a drive's or a ride's start; nil: the last kept point). The store logs the walk;
    /// the source stops the walk's updates right after, whatever the store did.
    @ObservationIgnored var onWalkEnded: ((WorldWalkEnd, Date?) -> Void)?
    /// Whether the walk the person started has stood still long enough to end at a time (the store's recorder,
    /// ``WorldWalkRecorder/isStill(at:)``); nil answers no.
    @ObservationIgnored var walkIsStill: ((Date) -> Bool)?
    /// Called when a guided run's claim ended because location was turned off, or Fernlet's permission withdrawn, in
    /// iOS's Settings: the claim is already given back, and the run goes on without new readings.
    @ObservationIgnored var onGuidedLocationLost: (() -> Void)?

    /// Car and bike detection (round 7), fed every reading this source hands on.
    let rides = WorldRideKeeper()
    /// The flight gate (World-Airports-Spec §6.1): weighs every reading first, and none it refuses goes further.
    let flights = WorldFlightKeeper()
    /// The connected car (owner 2026-11-09, car signals): CarPlay or a car the car book knows, read with every reading.
    let cars = WorldCarKeeper()
    /// The tracker diary (owner 2026-11-21): while its switch is on, what this source did and when, events only.
    let diary = WorldTrackerDiary()
    /// The hotel check-in offer (owner 2026-11-15): told when a drive starts and ends, and fed every reading after
    /// ``onFix``, so the offer goes once the person leaves.
    let hotelOffers = WorldHotelOfferKeeper()

    /// How long a hint (Driving Focus on, the Start a drive action) primes a drive's start.
    nonisolated static let hintLife: TimeInterval = 30 * 60
    /// How long the listen a hint starts runs: the drive usually starts within a few minutes of the Focus turning on.
    nonisolated static let hintListenTime: TimeInterval = 5 * 60

    /// Who holds a claim on the updates now: they keep running off the map, and in the background, while anyone does.
    private(set) var walkHolders: Set<WorldWalkHolder> = []

    /// Whether the person's own map walk is recording (Home and the blue button read it; never a guided run).
    var isWalking: Bool { walkHolders.contains(.world) }

    /// Whether anything is recording, the map's walk or a guided run outdoors.
    var isRecordingWalk: Bool { !walkHolders.isEmpty }

    /// Whether a guided run asked for its claim before CoreLocation's first answer (a relaunch picking the run up
    /// again): it is taken when the answer comes, unless ``stopWalk(for:)`` came first.
    @ObservationIgnored private var wantsGuidedClaim = false

    /// What continuous background updates follow now, if anything: a drive or a bike ride (round 7).
    private(set) var trace: WorldTrace?

    /// Whether a drive is being traced: continuous updates that keep running in the background (round 7).
    var isTracingDrive: Bool { trace == .drive }

    /// Whether a bike ride is being followed closely, the same way (Refinements group 19, `ref-ride-line`).
    var isFollowingRide: Bool { trace == .ride }

    /// Whether a walk nobody started is being followed (owner 2026-11-21).
    var isFollowingWalk: Bool { trace == .walk }

    /// Whether the readings now are the map's own: updates running for the map on screen, not for a walk or a guided run.
    var isFollowingMap: Bool { isUpdating && !isRecordingWalk }

    @ObservationIgnored private let manager: CLLocationManager
    @ObservationIgnored private var isUpdating = false
    @ObservationIgnored private var isMonitoringAlways = false
    @ObservationIgnored private var walkSession: CLBackgroundActivitySession?
    /// The background activity session held while background mapping runs, so updates started from a fence exit or a
    /// visit keep Fernlet running (the phone log of 2026-11-20); nil while the mode is off.
    @ObservationIgnored private var mappingSession: CLBackgroundActivitySession?
    /// A background-created session can rejoin an existing one. Establish it again when the app next opens.
    @ObservationIgnored private var mappingSessionStartedInForeground = false
    /// When the running listen is over by the readings' own clock; nil while none runs.
    @ObservationIgnored private var listenUntil: Date?
    /// The last reading handed on while Fernlet was not open (``handsOn(_:after:spacing:)``).
    @ObservationIgnored private var lastHandedOn: WorldFix?
    /// Whether Home's map is the front page (``setMapOnScreen(_:)``); behind, readings come at ``offMapPace``.
    @ObservationIgnored private var mapOnScreen = true
    /// Whether car and bike detection says a drive or a ride is under way.
    @ObservationIgnored private var riding = (driving: false, cycling: false)
    /// The trace's cool-down after a drive that ended on foot: when it fires with no drive or ride on, the trace ends.
    @ObservationIgnored private var coolDown: Task<Void, Never>?
    /// The listen after leaving the fence: when it fires with no drive or ride found, the updates stop.
    @ObservationIgnored private var listening: Task<Void, Never>?
    /// Listens in a row that found no drive or ride (each widens the next fence), at most ``maxQuietListens``.
    @ObservationIgnored private var quietListens = 0
    /// When a reading last read the audio route (``readsRoute(at:lastRead:)``); nil before one.
    @ObservationIgnored private var lastRouteRead: Date?
    /// What Motion last said, as the diary last heard it (a change is a line).
    @ObservationIgnored private var diaryMotion: WorldMotionKind?
    /// Subway hops' rules: the last good reading, to tell a gap from (``lookForHop(_:)``).
    @ObservationIgnored private var hops = WorldSubwayHopWatch()
    /// The motion query about a hop candidate, if one is in flight (tests await it).
    @ObservationIgnored private(set) var hopQuery: Task<Void, Never>?
    /// The walk follow's rules: what a listen has seen of a walk, and whether a followed one still moves.
    @ObservationIgnored private var walk = WorldWalkFollow()
    /// Whether the recent readings show the person moving (asked when Fernlet leaves the front).
    @ObservationIgnored private var moves = WorldMoveWatch()
    /// The walk follow's loop: it ticks every ``walkTickInterval`` so a walk that stopped (no readings come from a
    /// still phone) ends.
    @ObservationIgnored private var walkTicks: Task<Void, Never>?

    /// The started walk's loop: it checks every ``walkWatchInterval`` whether the walk stood still (``walkWatch(at:)``).
    @ObservationIgnored private var walkWatcher: Task<Void, Never>?
    /// The reading car and bike detection is weighing, while it weighs it: a drive that ends on it (parked, on the
    /// first reading after the phone came back out) looks for a hotel or an arrival round it, not round the reading
    /// before it, which may be where the phone was put away.
    @ObservationIgnored private var arriving: WorldFix?

    /// How often a started walk checks whether it stood still, in seconds.
    nonisolated static let walkWatchInterval: TimeInterval = 60
    /// The most checks one started walk makes: a day of them (a bound; a walk still moving after that runs on unwatched).
    nonisolated static let maxWalkWatches = 24 * 60

    /// How often the walk follow checks whether the person is still, in seconds.
    nonisolated static let walkTickInterval: TimeInterval = 30
    /// The most checks one walk follow makes (a bound: `WorldWalkFollow.maxTime` ends it first).
    nonisolated static let maxWalkTicks = Int(WorldWalkFollow.maxTime / walkTickInterval) + 1

    /// The least time between two audio-route reads a reading makes, in seconds (location power, owner 2026-11-17,
    /// option F): a drive delivers about one reading a second, and the route-change notification covers a running app.
    nonisolated static let routeReadGap: TimeInterval = 10

    /// Whether a reading taken `at` reads the audio route again: the first one, one ``routeReadGap`` after `lastRead`,
    /// or one dated before it (a clock change).
    nonisolated static func readsRoute(at: Date, lastRead: Date?) -> Bool {
        guard let lastRead else { return true }
        return at.timeIntervalSince(lastRead) >= routeReadGap || at < lastRead
    }

    /// Whether a listen is running: continuous updates after the person left the leaving fence.
    var isListening: Bool { listening != nil }

    /// Whether this iPhone is a road trip's passenger now: a trip is on and another member's iPhone maps (owner-approved
    /// 2026-11-10, `rt-mapper`). Told by the trip's keeper; false with no trip and in a decoy.
    @ObservationIgnored private(set) var isRoadTripPassenger = false

    /// Whether a trace's cool-down is running: a drive ended on foot and the updates still run a while.
    var isCoolingDown: Bool { coolDown != nil }

    /// How long a trace's updates keep running after a drive that ended on foot (owner 2026-11-09).
    nonisolated static let traceCoolDown: TimeInterval = 3 * 60
    /// How long a listen runs after the person leaves the fence: long enough for the speed rule's half minute
    /// at a car's speed, or a motion query, once the car is out of the driveway.
    nonisolated static let listenTime: TimeInterval = 2 * 60
    /// The leaving fence's region identifier (a frozen token: iOS keeps the region under it across launches).
    nonisolated static let fenceIdentifier = "WorldLeaving"
    /// The leaving fence's radius after a trace or a visit, before the reading's accuracy is added, in metres
    /// (about the smallest circle iOS watches well).
    nonisolated static let fenceRadius = 150.0
    /// The widest leaving fence, accuracy included, in metres.
    nonisolated static let maxFenceRadius = 1_000.0
    /// The most quiet listens that widen the fence (150, 300, 600, then 1 000 m).
    nonisolated static let maxQuietListens = 3
    /// The worst accuracy a reading may have to place the fence, in metres.
    nonisolated static let fenceMaxAccuracy = 200.0

    /// How readings come while the map is in front, or a walk, drive or ride records: iOS's best, every 10 m.
    nonisolated static let fullPace = (accuracy: kCLLocationAccuracyBest, distanceFilter: 10.0)
    /// How readings come with the map behind a panel, sheet or tab and nothing recording (owner 2026-10-31,
    /// perf review): every 25 m at iOS's ten-metre accuracy. Unlocking is unchanged: a reading lifts every hex
    /// within ``WorldFogKeeper/liftRadius`` (50 m), so lifts 25 m apart overlap with no gap, and ten-metre
    /// readings sit far inside the fog's and ride detection's 65 m limit. Never iOS's hundred-metre mode,
    /// whose readings often miss that limit and would quietly stop the map uncovering.
    nonisolated static let offMapPace = (accuracy: kCLLocationAccuracyNearestTenMeters, distanceFilter: 25.0)

    /// How readings come while a walk nobody started is followed in the background (owner 2026-11-21): every 25 m at
    /// iOS's ten-metre accuracy, as ``offMapPace`` and for its reasons. A reading lifts 50 m round it, so lifts 25 m
    /// apart leave no gap, and the person asked for the battery to be spared by the tracker itself.
    nonisolated static let walkPace = offMapPace

    /// The Info.plist purpose key the walk's temporary full-accuracy request names (a frozen token).
    static let walkAccuracyPurposeKey = "WorldWalk"

    /// Whether background mapping's switch is on: the switch itself (``WorldMapPreferences/alwaysLowPower(in:)``), or,
    /// for the source a locked launch starts before the store (`WorldLockedMapping`, owner 2026-11-09), its marker,
    /// which a locked phone can still read.
    @ObservationIgnored private let backgroundMapping: @MainActor () -> Bool

    /// A source answering "is background mapping on?" with `backgroundMapping` (the switch when nil).
    init(manager: CLLocationManager = CLLocationManager(), backgroundMapping: (@MainActor () -> Bool)? = nil) {
        self.manager = manager
        self.backgroundMapping = backgroundMapping ?? { WorldMapPreferences.alwaysLowPower() }
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = Self.fullPace.accuracy
        manager.distanceFilter = Self.fullPace.distanceFilter
        // No permission read here: before CoreLocation's first answer it is a synchronous call to iOS's location
        // service on the main thread (the launch hang of 2026-12-02). The answer comes to the delegate instead.
        rides.onDrivingChanged = { [weak self] driving in
            self?.riding.driving = driving
            if driving { self?.startTrace(.drive) } else { self?.endTrace(.drive) }
            self?.applyPace()
            self?.hotelDrivingChanged(driving)
            self?.noteMode()
        }
        rides.onCyclingChanged = { [weak self] cycling in
            self?.riding.cycling = cycling
            if cycling { self?.startTrace(.ride) } else { self?.endTrace(.ride) }
            self?.applyPace()
            self?.noteMode()
        }
        rides.carLinked = cars.isLinked
        cars.onLinkChanged = { [weak self] linked in self?.carLinkChanged(linked) }
    }

    /// A drive started or ended, for the hotel check-in offer: a start drops any offer; an end on foot or parked
    /// (never one a flight or a bike ride ended) looks round the latest reading.
    private func hotelDrivingChanged(_ driving: Bool) {
        guard !driving else {
            hotelOffers.driveStarted()
            return
        }
        switch rides.lastDriveEnd {
        case .onFoot, .parked, .byHand: hotelOffers.driveEnded(at: (arriving ?? latest)?.point)
        case .cycling, .flight, nil: hotelOffers.clear()
        }
    }

    /// Tells the diary the mode car and bike detection is in now.
    private func noteMode() {
        diary.note(.mode, detail: WorldTrackerDiary.token(for: rides.mode))
    }

    /// Tells the diary when Motion's activity is no longer what it last heard.
    private func noteMotion() {
        let kind = rides.motionNow?.kind
        guard kind != diaryMotion else { return }
        diaryMotion = kind
        if let kind { diary.note(.motion, detail: kind.rawValue) }
    }

    /// A car connected or went (CarPlay, or a car the car book knows): car detection hears it, and a car connecting
    /// while the app runs in the background with nothing continuous on starts a listen.
    private func carLinkChanged(_ linked: Bool) {
        rides.carLinked = linked
        if linked { startListening(because: .carLinked) }
    }

    /// "Train, bus or boat?" on the blue button (owner, 2026-11-30): what the drive under way really is, nil for a car
    /// again; a train, bus or boat takes back what the drive counted towards learning a car.
    func labelDrive(_ label: WornRideLabel?) {
        rides.label(label)
        if label != nil, case .driving(let since) = rides.mode { cars.notADrive(since: since) }
    }

    /// End ride on the blue button (owner, 2026-11-30): the drive ends now, with no hold, so a car still moving starts
    /// a new one after the usual ``WorldRideWatch/carHold``.
    func endDriveByHand(now: Date = Date()) {
        rides.endByHand(at: now)
    }

    /// Driving Focus turned on or off, or the Start a drive or End a drive action ran (owner 2026-11-09, car signals).
    /// On primes a drive's start for ``hintLife`` and, with Always and background mapping on, starts a listen of
    /// ``hintListenTime``; off ends a quiet drive.
    func hintDrive(_ on: Bool, now: Date = Date()) {
        guard on else {
            rides.endHint(at: now)
            return
        }
        rides.hint(until: now.addingTimeInterval(Self.hintLife))
        startListening(for: Self.hintListenTime, because: .hint)
    }

    /// The cool-down, the listen and the walk follow's loop end with the source (the memory wall's ML1); each
    /// captures it weakly, so this only stops a sleeping task outliving it.
    isolated deinit {
        coolDown?.cancel()
        listening?.cancel()
        walkTicks?.cancel()
        walkWatcher?.cancel()
        hopQuery?.cancel()
    }

    /// Home's map came to the front or went behind a panel, a sheet or another tab.
    func setMapOnScreen(_ onScreen: Bool) {
        guard onScreen != mapOnScreen else { return }
        mapOnScreen = onScreen
        applyPace()
    }

    /// The pace readings come at: ``fullPace`` while the map is in front or a walk the person started, a drive or a
    /// ride records (their lines keep only readings within 25 m), ``offMapPace`` otherwise, which is also
    /// ``walkPace``: a walk followed in the background records no line.
    nonisolated static func pace(mapOnScreen: Bool, recording: Bool) -> (accuracy: CLLocationAccuracy, distanceFilter: CLLocationDistance) {
        mapOnScreen || recording ? fullPace : offMapPace
    }

    /// Whether the map counts as in front for the pace: on screen and, while a walk is followed, with Fernlet open
    /// (in the background the map is on no screen, whatever page was left in front).
    nonisolated static func mapInFront(onScreen: Bool, appOpen: Bool, followingWalk: Bool) -> Bool {
        onScreen && (appOpen || !followingWalk)
    }

    /// The distance filter the manager is given for `pace`: the pace's own while Fernlet is open, none otherwise.
    /// With a filter set, iOS may suspend an app whose updates run beside significant-change monitoring in the
    /// background (Apple Developer Forums thread 726945, since iOS 16.4); the readings are thinned here instead.
    nonisolated static func managerFilter(for pace: (accuracy: CLLocationAccuracy, distanceFilter: CLLocationDistance),
                                          appOpen: Bool) -> CLLocationDistance {
        appOpen ? pace.distanceFilter : kCLDistanceFilterNone
    }

    /// The longest a reading that has not moved `spacing` is held back while Fernlet is not open, in seconds: a still
    /// phone still hands one on this often, so a drive's parked rule and a walk's still rule keep hearing.
    nonisolated static let thinTime: TimeInterval = 10

    /// Whether a reading taken with no distance filter is handed on: the first, one `spacing` metres or more from the
    /// last handed on, one ``thinTime`` after it, or one dated before it (a clock change). Nil `spacing` (Fernlet is
    /// open, where iOS filters) hands every reading on.
    nonisolated static func handsOn(_ fix: WorldFix, after last: WorldFix?, spacing: Double?) -> Bool {
        guard let spacing, let last else { return true }
        let seconds = fix.at.timeIntervalSince(last.at)
        return seconds >= thinTime || seconds < 0 || last.point.distance(to: fix.point) >= spacing
    }

    /// The spacing readings are thinned to now: the pace's distance while a listen or a trace runs with Fernlet not
    /// open (the only time the manager updates with no filter), nil otherwise.
    private var thinSpacing: Double? {
        Self.thins(appOpen: isUpdating, continuous: listening != nil || trace != nil) ? currentPace.distanceFilter : nil
    }

    /// Whether readings are thinned here: only those of continuous updates running while Fernlet is not open. iOS's
    /// low-power readings and visits always go on.
    nonisolated static func thins(appOpen: Bool, continuous: Bool) -> Bool {
        !appOpen && continuous
    }

    /// The pace that applies now (``pace(mapOnScreen:recording:)``).
    private var currentPace: (accuracy: CLLocationAccuracy, distanceFilter: CLLocationDistance) {
        let recording = isRecordingWalk || trace == .drive || trace == .ride || riding.driving || riding.cycling || listening != nil
        let inFront = Self.mapInFront(onScreen: mapOnScreen, appOpen: isUpdating, followingWalk: trace == .walk)
        return Self.pace(mapOnScreen: inFront, recording: recording)
    }

    /// Updates the running location request without interrupting a handoff between the map, a listen and a trace.
    private func applyPace() {
        let pace = currentPace
        let filter = Self.managerFilter(for: pace, appOpen: isUpdating)
        if manager.desiredAccuracy != pace.accuracy { manager.desiredAccuracy = pace.accuracy }
        if manager.distanceFilter != filter { manager.distanceFilter = filter }
        let automatic = isMonitoringAlways && (listening != nil || trace != nil)
        // Core Location keeps delivering continuous updates when the request starts in the foreground with
        // background delivery enabled. Prepare it before a drive is detected, while the map is already updating.
        let foregroundMapping = isMonitoringAlways && isUpdating
        let backgrounds = Self.declaresBackgroundLocation && (walkSession != nil || automatic || foregroundMapping)
        if manager.allowsBackgroundLocationUpdates != backgrounds { manager.allowsBackgroundLocationUpdates = backgrounds }
        if manager.showsBackgroundLocationIndicator != automatic { manager.showsBackgroundLocationIndicator = automatic }
        let pauses = !backgrounds
        if manager.pausesLocationUpdatesAutomatically != pauses { manager.pausesLocationUpdatesAutomatically = pauses }
        let activity = trace.map(Self.activityType(for:)) ?? .other
        if manager.activityType != activity { manager.activityType = activity }
    }

    /// Whether iOS's location prompt is up: asked for, not answered yet (the companion hint waits for it).
    private(set) var isAsking = false

    /// Asks for While Using (the approved permission screen's button).
    func requestWhileUsing() {
        guard permission == .notAsked else { return }
        isAsking = true
        manager.requestWhenInUseAuthorization()
    }

    /// Asks to upgrade to Always (Settings → Home map's opt-in, after its explainer).
    func requestAlways() {
        guard permission == .whileUsing else { return }
        manager.requestAlwaysAuthorization()
    }

    /// Starts updates while Fernlet is open; a no-op without permission or when already running. Asked before
    /// CoreLocation's first answer, it starts when the answer comes.
    func startForeground() {
        guard hasAnswer else {
            wantsForeground = true
            return
        }
        guard permission == .whileUsing || permission == .always, !isUpdating else { return }
        isUpdating = true
        lastHandedOn = nil
        holdMappingSession()
        applyPace()
        manager.startUpdatingLocation()
    }

    /// Stops the map's updates (the app went to the background) and arms the leaving fence where the person is;
    /// a walk or a guided run keeps them running until it ends. `leavingFront` (the app's own edges) also starts a listen at once
    /// when the person is moving; ending a walk the person started, or losing the permission, never does.
    func stopForeground(leavingFront: Bool = true) {
        wantsForeground = false
        guard isUpdating, !isRecordingWalk else { return }
        isUpdating = false
        defer { applyPace() }
        diary.flush()
        // A drive's trace (or a ride's or a walk's follow), or a listen, keeps the updates running in the background
        // until it ends.
        guard trace == nil, listening == nil else { return }
        armFence()
        // Moving: listen at once, since the fence's exit may come minutes late or never (the phone log of 2026-11-20).
        let now = Date()
        if leavingFront, Self.listensOnLeaving(readingsMoving: moves.isMoving(at: now), motion: rides.motionNow?.kind,
                                               motionKnown: rides.motionKnownThrough, now: now) {
            startListening(because: .leftFront)
        }
        if listening == nil { manager.stopUpdatingLocation() }
    }

    /// Whether leaving the front starts a listen at once: the recent readings show movement (`WorldMoveWatch`), or
    /// Motion, read no more than `WorldMoveWatch.freshTime` ago, says walking, running, cycling or a vehicle. Still,
    /// unknown, not read or read long ago, nothing starts: standing still costs nothing.
    nonisolated static func listensOnLeaving(readingsMoving: Bool, motion: WorldMotionKind?, motionKnown: Date?,
                                             now: Date) -> Bool {
        if readingsMoving { return true }
        guard let motion, let motionKnown, motion != .stationary, motion != .unknown else { return false }
        let age = now.timeIntervalSince(motionKnown)
        return age >= 0 && age <= WorldMoveWatch.freshTime
    }

    /// Keeps updates running for a walk the person started, or for a guided run outdoors (`holder`), holding one
    /// background session between them while the app declares one. Only the map's walk asks for precise location when
    /// approximate is allowed; a guided run asks for nothing. A no-op without permission or when `holder` already holds
    /// its claim; a guided claim asked for before CoreLocation's first answer waits for it.
    func startWalk(for holder: WorldWalkHolder = .world) {
        guard hasAnswer || holder != .guided else {
            wantsGuidedClaim = true
            return
        }
        guard permission == .whileUsing || permission == .always, !walkHolders.contains(holder) else { return }
        // The walk's own mode, untouched by a drive or a ride: a trace or follow running ends first (a reading
        // in a car or on a bike picks it up again once the walk is over).
        stopTrace()
        walkHolders.insert(holder)
        if holder == .world, !isPrecise, Self.declares("NSLocationTemporaryUsageDescriptionDictionary") {
            manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: Self.walkAccuracyPurposeKey)
        }
        if walkSession == nil, Self.declaresBackgroundLocation {
            walkSession = CLBackgroundActivitySession()
        }
        applyPace()
        startForeground()
        if holder == .world { startWalkWatch() }
    }

    /// Starts the started walk's loop: every ``walkWatchInterval`` it asks whether the walk stood still.
    private func startWalkWatch() {
        walkWatcher?.cancel()
        walkWatcher = Task { [weak self] in
            for _ in 0..<WorldLocationSource.maxWalkWatches {
                do {
                    try await Task.sleep(for: .seconds(WorldLocationSource.walkWatchInterval))
                } catch {
                    return
                }
                guard self?.walkWatch(at: Date()) == true else { return }
            }
        }
    }

    /// One check of the started walk at `now`: a walk that stood still ``WorldWalkRecorder/stillTime`` ends by itself.
    /// Whether the walk still records. Internal so tests can check.
    @discardableResult
    func walkWatch(at now: Date) -> Bool {
        guard isWalking else { return false }
        guard walkIsStill?(now) == true else { return true }
        endWalkBySelf(.still, notAfter: nil)
        return false
    }

    /// Why the started walk ends with car and bike detection's answer: a drive or a ride under way ends it (owner
    /// 2026-11-30); nil while on foot.
    nonisolated static func walkEnd(driving: Bool, cycling: Bool) -> WorldWalkEnd? {
        if driving { return .drive }
        return cycling ? .ride : nil
    }

    /// The started walk ended by itself: the store hears why (and logs it), then the walk's updates stop.
    private func endWalkBySelf(_ end: WorldWalkEnd, notAfter: Date?) {
        guard isWalking else { return }
        FernletAuditLog.log("worldMap.location.walkEnded", context: ["why": end.rawValue])
        onWalkEnded?(end, notAfter)
        stopWalk(for: .world)
    }

    /// When the drive or ride under way started, for cutting a walk back to before it.
    private var rideStart: Date? {
        switch rides.mode {
        case .driving(let since), .cycling(let since): since
        case .onFoot: nil
        }
    }

    /// Ends `holder`'s hold on updates, and only its own. With the last one the background session goes, and updates
    /// stop unless the map is still on screen (the map restarts them when it next comes to the front, or its owner
    /// calls ``startForeground()``).
    func stopWalk(for holder: WorldWalkHolder = .world) {
        if holder == .guided { wantsGuidedClaim = false }
        guard walkHolders.remove(holder) != nil else { return }
        if holder == .world {
            walkWatcher?.cancel()
            walkWatcher = nil
        }
        guard !isRecordingWalk else { return }
        walkSession?.invalidate()
        walkSession = nil
        stopForeground(leavingFront: false)
    }

    /// The permission went while a guided run held its claim: the claim is given back first, then the guided side hears.
    private func endGuidedClaim() {
        guard walkHolders.contains(.guided) else { return }
        FernletAuditLog.log("worldMap.location.guidedLost")
        stopWalk(for: .guided)
        onGuidedLocationLost?()
    }

    /// Whether background mapping holds a background activity session: under exactly the leaving fence's conditions
    /// (Always and the switch on), where the app declares the `location` background mode.
    nonisolated static func holdsMappingSession(permission: WorldLocationPermission, backgroundMapping: Bool,
                                                declaresBackground: Bool) -> Bool {
        permission == .always && backgroundMapping && declaresBackground
    }

    /// Keeps a session for the opt-in mode. After a background launch, establish it in the foreground too:
    /// the first attempt can only rejoin a session iOS still holds.
    private func holdMappingSession() {
        let holds = Self.holdsMappingSession(permission: permission, backgroundMapping: isMonitoringAlways,
                                             declaresBackground: Self.declaresBackgroundLocation)
        guard holds else {
            mappingSession?.invalidate()
            mappingSession = nil
            mappingSessionStartedInForeground = false
            return
        }
        guard mappingSession == nil || (isUpdating && !mappingSessionStartedInForeground) else { return }
        let previous = mappingSession
        mappingSession = CLBackgroundActivitySession()
        mappingSessionStartedInForeground = isUpdating
        previous?.invalidate()
    }

    /// Whether the app's Info.plist has `key` (an undeclared feature is skipped, never crashed into).
    nonisolated static func declares(_ key: String) -> Bool {
        Bundle.main.object(forInfoDictionaryKey: key) != nil
    }

    /// Whether the app declares the `location` background mode (setting background updates without it
    /// traps).
    nonisolated static var declaresBackgroundLocation: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])?.contains("location") == true
    }

    /// Turns the low-power Always mode on or off; on needs the Always permission. Off always takes the leaving
    /// fence down, even when the mode wasn't running (iOS keeps a fence across launches).
    func setLowPowerAlways(_ on: Bool) {
        guard !on || permission == .always else { return }
        let changed = on != isMonitoringAlways
        isMonitoringAlways = on
        if !on { removeLeavingFence() }
        holdMappingSession()
        guard changed else { return }
        if on {
            manager.startMonitoringVisits()
            manager.startMonitoringSignificantLocationChanges()
        } else {
            manager.stopMonitoringVisits()
            manager.stopMonitoringSignificantLocationChanges()
            stopTrace(thenFence: false)
        }
        applyPace()
        if on, isUpdating { manager.startUpdatingLocation() }
    }

    /// Whether a drive is traced with continuous background updates: only with Always, background mapping on
    /// and the `location` background mode declared (setting background updates without it traps), and never
    /// while a walk records (its own mode stays exactly as it is).
    nonisolated static func tracesDrive(permission: WorldLocationPermission, backgroundMapping: Bool,
                                        declaresBackground: Bool, walking: Bool) -> Bool {
        permission == .always && backgroundMapping && declaresBackground && !walking
    }

    /// Whether a detected bike ride is followed closely (Refinements group 19, `ref-ride-line`): exactly as a
    /// drive is traced (``tracesDrive(permission:backgroundMapping:declaresBackground:walking:)``), with
    /// Always, background mapping on, the `location` background mode declared, and no walk recording.
    nonisolated static func followsRide(permission: WorldLocationPermission, backgroundMapping: Bool,
                                        declaresBackground: Bool, walking: Bool) -> Bool {
        tracesDrive(permission: permission, backgroundMapping: backgroundMapping, declaresBackground: declaresBackground,
                    walking: walking)
    }

    /// The activity iOS is told the updates are for: automotive navigation for a drive, fitness for a bike ride or
    /// a walk (Apple's type for walking, running and cycling, so iOS keeps the readings close to the path). None is
    /// paused by iOS: Fernlet's own rules end them.
    nonisolated static func activityType(for trace: WorldTrace) -> CLActivityType {
        switch trace {
        case .drive: .automotiveNavigation
        case .ride, .walk: .fitness
        }
    }

    /// Whether a drive that ended this way keeps its trace's updates running for ``traceCoolDown``: only one that
    /// ended on foot, which a long red light can still fake. A parked one goes straight to the leaving fence, one
    /// that became a bike ride hands over, and a flight ends everything.
    nonisolated static func coolsDown(after end: WorldDriveEnd?) -> Bool {
        end == .onFoot
    }

    // MARK: A road trip's passengers (owner-approved 2026-11-10)

    /// Whether a trace of `kind` may start: never a drive's on a road trip's passenger, whose trip another member's
    /// iPhone maps; a bike ride's or a walk's always (a walk's ends at once when the passenger is found driving,
    /// ``followsWalk(driving:cycling:)``).
    nonisolated static func startsTrace(_ kind: WorldTrace, roadTripPassenger: Bool) -> Bool {
        kind != .drive || !roadTripPassenger
    }

    /// Whether a listen may start: never while a road trip's passenger is driving, since the drive is found and
    /// another iPhone traces it.
    nonisolated static func listens(roadTripPassenger: Bool, driving: Bool) -> Bool {
        !(roadTripPassenger && driving)
    }

    /// The road trip's keeper says this iPhone became a passenger (true), or maps again or the trip is over (false).
    /// A passenger's drive trace stops at once, and a listen that found the drive ends; mapping again traces a drive
    /// under way.
    func setRoadTripPassenger(_ passenger: Bool) {
        guard passenger != isRoadTripPassenger else { return }
        isRoadTripPassenger = passenger
        guard passenger else {
            if rides.isDriving { startTrace(.drive) }
            return
        }
        stopTrace(.drive)
        if rides.isDriving { endPassengerListen() }
    }

    /// A road trip's passenger is driving: a listen running ends now, as one that found nothing would (the updates stop
    /// unless the map or a walk keeps them, and the fence is armed where the person is), without widening the next
    /// fence.
    private func endPassengerListen() {
        guard listening != nil else { return }
        endListening(because: .passengerDriving)
        applyPace()
        guard trace == nil, !isUpdating, !isRecordingWalk else { return }
        manager.stopUpdatingLocation()
        armFence()
    }

    /// Starts tracing a drive, or following a bike ride, when
    /// ``tracesDrive(permission:backgroundMapping:declaresBackground:walking:)`` allows; when it is already
    /// followed, only the cool-down ends (the drive picked up again). A drive becoming a ride (or back) hands the
    /// updates over, and a listen running ends, since the trace takes its updates over. iOS's blue location pill
    /// shows while either runs (owner 2026-10-29), so the person can see the road or the ride is being noted. A road
    /// trip's passenger traces no drive (``startsTrace(_:roadTripPassenger:)``), and a listen that found it ends.
    private func startTrace(_ kind: WorldTrace) {
        guard trace != kind else {
            endCoolDown()
            return
        }
        guard Self.startsTrace(kind, roadTripPassenger: isRoadTripPassenger) else {
            // A passenger's drive: nothing of it is traced, under any name.
            stopTrace(.walk)
            endPassengerListen()
            return
        }
        guard Self.tracesDrive(permission: permission, backgroundMapping: isMonitoringAlways && backgroundMapping(),
                               declaresBackground: Self.declaresBackgroundLocation, walking: isRecordingWalk) else { return }
        endListening(because: .traceTookOver)
        quietListens = 0
        finishTrace()
        trace = kind
        diary.note(.traceStarted, detail: WorldTrackerDiary.token(for: kind))
        if kind == .walk { startWalkTicks() } else { walk.reset() }
        applyPace()
        manager.startUpdatingLocation()
    }

    /// Car or bike detection says the drive or the ride ended: the trace of that `kind` ends, at once or, after a
    /// drive that ended on foot (``coolsDown(after:)``), once ``traceCoolDown`` passes with no drive or ride on.
    private func endTrace(_ kind: WorldTrace) {
        guard trace == kind else { return }
        guard kind == .drive, Self.coolsDown(after: rides.lastDriveEnd) else {
            stopTrace(kind)
            return
        }
        endCoolDown()
        coolDown = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(WorldLocationSource.traceCoolDown))
            } catch {
                return
            }
            self?.coolDownOver()
        }
    }

    /// The cool-down ran out: the trace ends unless a drive or a ride is on again.
    private func coolDownOver() {
        coolDown = nil
        guard !rides.isDriving, !rides.isCycling else { return }
        stopTrace()
    }

    /// Cancels a running cool-down (the drive picked up again, or the trace ends another way).
    private func endCoolDown() {
        coolDown?.cancel()
        coolDown = nil
    }

    /// Ends a drive's trace or a ride's follow (only that `kind`'s, when given) and puts back exactly what
    /// ran before: the map in front or a walk keep their updates, otherwise the updates stop,
    /// background updates go back off and, `thenFence`, the leaving fence is armed where the trace ended. The
    /// low-power mode is never touched. A no-op when nothing (or another kind) is followed.
    private func stopTrace(_ kind: WorldTrace? = nil, thenFence: Bool = true) {
        guard let trace, kind.map({ $0 == trace }) ?? true else { return }
        finishTrace()
        applyPace()
        guard !isUpdating, !isRecordingWalk else { return }
        manager.stopUpdatingLocation()
        if thenFence { armFence(at: arriving) }
    }

    /// Retires the trace's state. When another trace takes over, the location request keeps running.
    private func finishTrace() {
        guard let trace else { return }
        self.trace = nil
        diary.note(.traceEnded, detail: WorldTrackerDiary.token(for: trace))
        diary.flush()
        endCoolDown()
        endWalkTicks()
    }

    // MARK: The leaving fence (owner 2026-11-09)

    /// Whether the leaving fence may be armed: only with Always and background mapping on, where iOS can watch a
    /// region at all.
    nonisolated static func armsFence(permission: WorldLocationPermission, backgroundMapping: Bool,
                                      monitoringAvailable: Bool) -> Bool {
        permission == .always && backgroundMapping && monitoringAvailable
    }

    /// The leaving fence's radius round a reading of `accuracy` after `quiet` listens in a row that found no drive or
    /// ride: ``fenceRadius`` doubled for each (at most ``maxQuietListens``), plus the accuracy, at most
    /// ``maxFenceRadius``. Nil for a reading too rough to place it (worse than ``fenceMaxAccuracy``).
    nonisolated static func fenceRadius(afterQuietListens quiet: Int, accuracy: Double) -> Double? {
        guard accuracy.isFinite, accuracy >= 0, accuracy <= fenceMaxAccuracy else { return nil }
        let doublings = max(0, min(quiet, maxQuietListens))
        return min(maxFenceRadius, fenceRadius * Double(1 << doublings) + accuracy)
    }

    /// Whether a low-power reading (a significant change, with nothing continuous running) starts a listen: only
    /// one whose own speed is faster than walking, so the person is likely in a car or on a bike already.
    nonisolated static func listens(afterLowPowerSpeed speed: Double?) -> Bool {
        guard let speed else { return false }
        return speed > WorldRideWatch.walkingSpeed
    }

    /// Asks iOS to watch a circle round `fix` (the latest reading when nil), replacing the last fence: leaving it
    /// starts a listen. A no-op when ``armsFence(permission:backgroundMapping:monitoringAvailable:)`` refuses or the
    /// reading is too rough.
    private func armFence(at fix: WorldFix? = nil) {
        guard let fix = fix ?? latest,
              Self.armsFence(permission: permission, backgroundMapping: backgroundMapping(),
                             monitoringAvailable: CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self)),
              let radius = Self.fenceRadius(afterQuietListens: quietListens, accuracy: fix.accuracy) else { return }
        let centre = CLLocationCoordinate2D(latitude: fix.point.latitude, longitude: fix.point.longitude)
        let region = CLCircularRegion(center: centre, radius: min(radius, manager.maximumRegionMonitoringDistance),
                                      identifier: Self.fenceIdentifier)
        region.notifyOnEntry = false
        region.notifyOnExit = true
        manager.startMonitoring(for: region)
        diary.note(.fenceArmed, value: Int(region.radius.rounded()))
    }

    /// Takes the leaving fence down and ends a listen (background mapping off, Always withdrawn, the delete funnel).
    func removeLeavingFence() {
        // Bounded: iOS lets an app watch at most twenty regions.
        for region in manager.monitoredRegions where region.identifier == Self.fenceIdentifier {
            manager.stopMonitoring(for: region)
        }
        pendingListen = nil
        guard listening != nil else { return }
        endListening(because: .mappingOff)
        applyPace()
        if trace == nil, !isUpdating, !isRecordingWalk { manager.stopUpdatingLocation() }
    }

    /// The person left the fence (or a car connected, or a hint came): continuous updates for `duration`
    /// (``listenTime`` by default), unless updates already run (the map in front, a walk, a trace) or a listen is
    /// on, the fence is no longer allowed, or a road trip's passenger is driving (``listens(roadTripPassenger:driving:)``).
    fileprivate func startListening(for duration: TimeInterval = WorldLocationSource.listenTime,
                                    because reason: WorldListenReason) {
        guard hasAnswer else {
            // Before CoreLocation's first answer nothing is known to allow it: it waits for the answer (the longest
            // one asked for, when several are).
            let until = Date().addingTimeInterval(duration)
            if pendingListen.map({ $0.until < until }) ?? true { pendingListen = (until, reason) }
            return
        }
        guard isMonitoringAlways, listening == nil, trace == nil, !isUpdating, !isRecordingWalk,
              Self.declaresBackgroundLocation,
              Self.listens(roadTripPassenger: isRoadTripPassenger, driving: rides.isDriving),
              Self.armsFence(permission: permission, backgroundMapping: backgroundMapping(),
                             monitoringAvailable: true) else { return }
        diary.note(.listenStarted, detail: reason.rawValue)
        walk.countFromHere()
        listenUntil = Date().addingTimeInterval(duration)
        listening = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(duration))
            } catch {
                return
            }
            self?.listenOver()
        }
        applyPace()
        manager.startUpdatingLocation()
    }

    /// A listen ran out with no drive or ride found (a trace ends it first): the updates stop unless the map or a
    /// walk keeps them, and the next, wider fence is armed where the person is now.
    private func listenOver() {
        listening?.cancel()
        listening = nil
        listenUntil = nil
        diary.note(.listenEnded, detail: WorldListenEnd.timeUp.rawValue)
        noteNoWalk()
        diary.flush()
        walk.reset()
        quietListens = min(quietListens + 1, Self.maxQuietListens)
        applyPace()
        guard trace == nil, !isUpdating, !isRecordingWalk else { return }
        manager.stopUpdatingLocation()
        armFence()
    }

    /// Tells the diary what stood between the listen that just ran out and a walk follow
    /// (`WorldWalkFollow.blocker(motionRead:motion:)`), with how many of its readings were good and how many too
    /// rough: the phone log of 2026-11-20 could not say why three full listens followed nothing.
    private func noteNoWalk() {
        let motion = rides.motionNow?.kind
        let blocker: WorldWalkBlocker? = Self.followsWalk(driving: rides.isDriving, cycling: rides.isCycling)
            ? walk.blocker(motionRead: rides.usesMotion, motion: motion) : .motionSaysRide
        guard let blocker else { return }
        diary.note(.walkNotSeen, detail: blocker.rawValue, counts: [walk.goodSeen, walk.roughSeen])
    }

    /// Cancels a running listen, leaving the updates to whoever takes them over; the diary hears why.
    private func endListening(because end: WorldListenEnd) {
        if listening != nil { diary.note(.listenEnded, detail: end.rawValue) }
        listening?.cancel()
        listening = nil
        listenUntil = nil
    }

    /// Whether a listen due to end at `until` is over at `now`: its sleeping task does not run while iOS has Fernlet
    /// suspended (the phone log of 2026-11-20: listens "ended" minutes late, at the next wake), so each reading asks.
    nonisolated static func listenIsOver(until: Date?, now: Date) -> Bool {
        guard let until else { return false }
        return now >= until
    }

    // MARK: Subway hops (owner 2026-11-21)

    /// Shows a stamped reading to the hop rules; a candidate (the first good reading after a gap that could be a
    /// ride) asks Motion's history about the gap, once, where Motion is read.
    private func lookForHop(_ fix: WorldFix) {
        let candidate = hops.observe(fix, moving: rides.isDriving || rides.isCycling)
        guard let candidate, rides.usesMotion, hopQuery == nil else { return }
        hopQuery = Task { [weak self] in
            guard let samples = await self?.rides.motion.samples(from: candidate.left, to: candidate.arrived) else { return }
            self?.tookHop(candidate, samples: samples)
        }
    }

    /// Motion's history for a candidate's gap came back: a hop when it was mostly automotive at a train's pace
    /// (`WorldSubwayHopWatch.isHop`), unless a drive or a ride turned out to be on, or Motion went off meanwhile.
    private func tookHop(_ candidate: WorldSubwayHopCandidate, samples: [WorldMotionSample]) {
        hopQuery = nil
        guard rides.usesMotion, !rides.isDriving, !rides.isCycling else { return }
        let automotive = WorldSubwayHopWatch.automotiveSeconds(in: samples, from: candidate.left, to: candidate.arrived)
        guard WorldSubwayHopWatch.isHop(candidate, automotive: automotive) else { return }
        FernletAuditLog.log("worldMap.location.subwayHop")
        onSubwayHop?(candidate)
    }

    // MARK: A walk nobody started, followed (owner 2026-11-21)

    /// Whether a walk may be followed, or go on being followed: never once car or bike detection says a drive or a
    /// ride is on. Their trace takes over, and where it may not (a road trip's passenger) nothing is traced at all.
    nonisolated static func followsWalk(driving: Bool, cycling: Bool) -> Bool {
        !driving && !cycling
    }

    /// Shows a reading to the walk follow, after car and bike detection heard it: a followed walk notes whether it
    /// moved, and ends at once when a drive or a ride is on; a listen looks for steady walking and, seeing it,
    /// becomes the follow. With Fernlet open and nothing recording the readings are only noted, so a listen that
    /// starts as Fernlet leaves the front (``stopForeground()``) already knows the walk; no follow starts in front.
    private func followWalk(_ fix: WorldFix) {
        let walks = Self.followsWalk(driving: rides.isDriving, cycling: rides.isCycling)
        if trace == .walk {
            if walks { walk.follow(fix) } else { stopTrace(.walk) }
            return
        }
        guard Self.watchesForWalk(listening: listening != nil, appOpen: isUpdating, walking: isRecordingWalk),
              trace == nil, walks else { return }
        let motion = rides.motionNow?.kind
        walk.see(fix, motion: motion)
        guard listening != nil, walk.seesWalk(motionRead: rides.usesMotion, motion: motion) else { return }
        startTrace(.walk)
        guard trace == .walk else { return }
        walk.start(at: fix.at)
        FernletAuditLog.log("worldMap.location.walkFollowed")
    }

    /// Whether a reading is shown to the walk rules: during a listen, and with Fernlet open while no walk the person
    /// started records.
    nonisolated static func watchesForWalk(listening: Bool, appOpen: Bool, walking: Bool) -> Bool {
        listening || (appOpen && !walking)
    }

    /// Starts the walk follow's loop: every ``walkTickInterval`` it asks whether the person is still.
    private func startWalkTicks() {
        walkTicks?.cancel()
        walkTicks = Task { [weak self] in
            for _ in 0..<WorldLocationSource.maxWalkTicks {
                do {
                    try await Task.sleep(for: .seconds(WorldLocationSource.walkTickInterval))
                } catch {
                    return
                }
                guard self?.walkTick(at: Date()) == true else { return }
            }
            self?.walkTicks = nil
            self?.stopTrace(.walk)
        }
    }

    /// One check of a followed walk at `now`: Motion is read through now (a still phone hands on no reading to ask
    /// with), and a walk that is over ends, arming the fence at its narrowest where the person stopped. Whether the
    /// walk is still followed. Internal so tests can tick.
    @discardableResult
    func walkTick(at now: Date) -> Bool {
        guard trace == .walk else { return false }
        rides.tickNow()
        noteMotion()
        let motion = rides.motionNow
        guard walk.isOver(at: now, motion: motion?.kind, motionSince: motion?.since) else { return true }
        FernletAuditLog.log("worldMap.location.walkStill")
        stopTrace(.walk)
        return false
    }

    /// Cancels the walk follow's loop and forgets its rules' state.
    private func endWalkTicks() {
        walkTicks?.cancel()
        walkTicks = nil
        walk.reset()
    }

    /// Whether a change of answer CoreLocation reported while running turns background mapping's switch on
    /// (W-09): Always newly allowed, in iOS's upgrade prompt or later in iOS's Settings. CoreLocation's first answer
    /// after the source is built is not a change, so a switch the person turned off stays off.
    nonisolated static func turnsOnBackgroundMapping(from old: WorldLocationPermission, to new: WorldLocationPermission) -> Bool {
        old != .always && new == .always
    }

    /// One answer from CoreLocation's delegate: the first is the answer at start (not a change, so it never turns
    /// background mapping's switch on), and runs what was asked for before it (``startForeground()``, a guided claim, a listen);
    /// any later one is a change. Internal so tests can give an answer as the delegate does.
    func answer(status: CLAuthorizationStatus, accuracy: CLAccuracyAuthorization) {
        let first = !hasAnswer
        apply(status: status, accuracy: accuracy, observed: !first)
        guard first else { return }
        if wantsForeground {
            wantsForeground = false
            startForeground()
        }
        if wantsGuidedClaim {
            wantsGuidedClaim = false
            startWalk(for: .guided)
        }
        if let pending = pendingListen {
            pendingListen = nil
            let left = pending.until.timeIntervalSinceNow
            if left > 0 { startListening(for: left, because: pending.reason) }
        }
    }

    /// How long a drive hint waits for CoreLocation's first answer, at most, in seconds.
    nonisolated static let answerWait: TimeInterval = 3
    /// How often a wait for the first answer looks, in seconds.
    nonisolated static let answerStep: TimeInterval = 0.05

    /// Waits for CoreLocation's first answer, at most `limit` seconds: at once when it has come. A drive hint on a cold
    /// background launch waits here before its action returns, since iOS may suspend Fernlet once it has and the listen
    /// that waits for the answer (`startListening(for:because:)`) would start late or never. The main thread is never
    /// held. Whether the answer came.
    @discardableResult
    func waitForAnswer(atMost limit: TimeInterval = WorldLocationSource.answerWait) async -> Bool {
        // Bounded: one look each step until the limit.
        for _ in 0..<max(0, Int((limit / Self.answerStep).rounded(.up))) {
            guard !hasAnswer else { return true }
            do {
                try await Task.sleep(for: .seconds(Self.answerStep))
            } catch {
                return hasAnswer
            }
        }
        return hasAnswer
    }

    /// Records the permission and accuracy CoreLocation reports; `observed` when it is a change reported
    /// while running (not the first answer, ``answer(status:accuracy:)``). Internal so tests can give an answer;
    /// ``answer(status:accuracy:)`` is the only caller in the app.
    func apply(status: CLAuthorizationStatus, accuracy: CLAccuracyAuthorization, observed: Bool = true) {
        let old = permission
        if !hasAnswer { hasAnswer = true }
        permission = Self.permission(for: status)
        isPrecise = accuracy == .fullAccuracy
        // Location wakes run before the records store loads, so this write first asks whether the
        // settings view is the real one: on a view a locked wake read as empty it would replace them all.
        if observed, Self.turnsOnBackgroundMapping(from: old, to: permission), SettingsDefaultsKeeper.standardIsTrustworthy {
            WorldMapPreferences.setAlwaysLowPower(true)
        }
        if permission != .notAsked { isAsking = false }
        guard permission != .always else {
            // Background mapping, when the person turned it on, runs as soon as Always is allowed.
            if backgroundMapping() { setLowPowerAlways(true) }
            return
        }
        setLowPowerAlways(false)
        stopTrace()
        if permission == .denied || permission == .notAsked {
            // A walk the person started is logged as far as it went, not left recording with no updates (owner 2026-11-30).
            endWalkBySelf(.locationOff, notAfter: nil)
            stopWalk(for: .world)
            endGuidedClaim()
            stopForeground(leavingFront: false)
        }
    }

    /// Hands a reading on, as plain values: the flight gate weighs it first, and a reading it refuses (in the air,
    /// or maybe climbing out) goes nowhere, not even to ``latest`` (Home keeps the last place on the ground), and
    /// ends any drive or ride once a flight is under way. Then car and bike detection hears it, so the reading
    /// handed to ``onFix`` carries its in-car answer (round 7). A low-power reading moves the leaving fence to it,
    /// and starts a listen when it was faster than walking (``listens(afterLowPowerSpeed:)``). Internal so tests
    /// can hand readings in; the delegate is the only caller in the app.
    func deliver(_ fix: WorldFix) {
        guard fix.point.isValid, fix.accuracy.isFinite, fix.accuracy >= 0 else { return }
        guard Self.handsOn(fix, after: lastHandedOn, spacing: thinSpacing) else { return }
        lastHandedOn = fix
        diary.countReading(accuracy: fix.accuracy, at: fix.at)
        if listening != nil, Self.listenIsOver(until: listenUntil, now: Date()) { listenOver() }
        guard flights.admits(fix) else {
            if flights.isFlying {
                rides.takeOff(at: fix.at)
                endWalkBySelf(.flight, notAfter: nil)
            }
            return
        }
        let lowPower = !isUpdating && !isRecordingWalk && trace == nil && listening == nil
        moves.observe(fix)
        // The route again from a reading: a suspended app hears no route change, and a car may have connected since.
        // At most every ``routeReadGap`` (option F, owner 2026-11-17); route changes while running still arrive at once.
        if Self.readsRoute(at: fix.at, lastRead: lastRouteRead) {
            lastRouteRead = fix.at
            cars.refresh()
        }
        arriving = fix
        rides.handle(fix)
        arriving = nil
        noteMotion()
        if isWalking, let end = Self.walkEnd(driving: rides.isDriving, cycling: rides.isCycling) {
            endWalkBySelf(end, notAfter: rideStart)
        }
        if rides.isDriving { startTrace(.drive) } else if rides.isCycling { startTrace(.ride) }
        followWalk(fix)
        var stamped = fix
        stamped.inCar = rides.inCarFlag
        stamped.carLinked = cars.isLinked
        stamped.atLandedAirport = flights.layoverAirport != nil
        stamped.atAirport = flights.currentAirport != nil
        stamped.rideLabel = rides.driveLabel
        latest = stamped
        onFix?(stamped)
        lookForHop(stamped)
        hotelOffers.noteReading(stamped.point)
        cars.noteReading(stamped, mode: rides.mode, inTransit: rides.driveLabel != nil)
        guard lowPower, trace == nil else { return }
        armFence(at: stamped)
        if Self.listens(afterLowPowerSpeed: stamped.speed) { startListening(because: .fastReading) }
    }

    /// A pause queued during a mode change must not strand an active background request.
    fileprivate func resumeBackgroundUpdatesAfterPause() {
        guard manager.allowsBackgroundLocationUpdates else { return }
        manager.startUpdatingLocation()
    }

    /// Hands a low-power visit on, as plain values (a visit with no known time is dropped, and so is one that
    /// arrived during a flight). A stop iOS noticed narrows the leaving fence again; one it saw the person leave
    /// within ``departureListenWindow`` starts a listen (``listensAfterVisit(departed:now:)``).
    private func deliverVisit(_ visit: WorldVisit) {
        guard visit.point.isValid, visit.accuracy.isFinite, visit.accuracy >= 0,
              visit.arrived != .distantPast, visit.arrived != .distantFuture,
              !flights.isInFlight(visit.arrived) else { return }
        quietListens = 0
        onVisit?(visit)
        if Self.listensAfterVisit(departed: visit.departed, now: Date()) { startListening(because: .visitDeparture) }
    }

    /// How recently a visit's departure must have been for it to start a listen (iOS often reports one late).
    nonisolated static let departureListenWindow: TimeInterval = 10 * 60

    /// Whether a visit iOS saw the person leave at `departed` starts a listen at `now`: only a departure within
    /// ``departureListenWindow`` (an older one is a trip already over, or one the fence caught).
    nonisolated static func listensAfterVisit(departed: Date?, now: Date) -> Bool {
        guard let departed, departed <= now else { return false }
        return now.timeIntervalSince(departed) <= departureListenWindow
    }

    /// The World map's reading of a CoreLocation status.
    nonisolated static func permission(for status: CLAuthorizationStatus) -> WorldLocationPermission {
        switch status {
        case .notDetermined: .notAsked
        case .authorizedWhenInUse: .whileUsing
        case .authorizedAlways: .always
        default: .denied
        }
    }
}

extension WorldLocationSource: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus, accuracy = manager.accuracyAuthorization
        Task { @MainActor in self.answer(status: status, accuracy: accuracy) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // Every reading, oldest first: iOS batches them (a walk in a pocket, a slow wake), and the fog and the
        // walk's line want each one, not only the last (W-09).
        let fixes = Self.fixes(from: locations, precise: manager.accuracyAuthorization == .fullAccuracy)
        guard !fixes.isEmpty else { return }
        Task { @MainActor in
            for fix in fixes { self.deliver(fix) }
        }
    }

    /// The readings iOS delivered, as plain values in the order delivered (at most ``maxBatch``, the newest).
    nonisolated static func fixes(from locations: [CLLocation], precise: Bool) -> [WorldFix] {
        locations.suffix(maxBatch).map { location in
            // A negative speed is CoreLocation's "unknown".
            WorldFix(point: GeoPoint(location.coordinate.latitude, location.coordinate.longitude),
                     accuracy: location.horizontalAccuracy, at: location.timestamp, isPrecise: precise,
                     speed: location.speed >= 0 ? location.speed : nil,
                     course: location.course >= 0 && location.courseAccuracy >= 0 ? location.course : nil,
                     altitude: location.verticalAccuracy >= 0 ? location.altitude : nil,
                     verticalAccuracy: location.verticalAccuracy >= 0 ? location.verticalAccuracy : nil)
        }
    }

    /// The most readings one delivery hands on (a bound on a batch; iOS's are far smaller).
    nonisolated static let maxBatch = 500

    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        let precise = manager.accuracyAuthorization == .fullAccuracy
        let point = GeoPoint(visit.coordinate.latitude, visit.coordinate.longitude)
        // iOS marks an unknown arrival with the distant past; such a visit is a departure seen alone.
        let arrived = visit.arrivalDate == .distantPast ? visit.departureDate : visit.arrivalDate
        let fix = WorldFix(point: point, accuracy: visit.horizontalAccuracy, at: arrived, isPrecise: precise)
        let departed = visit.departureDate == .distantFuture ? nil : visit.departureDate
        let stop = WorldVisit(point: point, accuracy: visit.horizontalAccuracy, arrived: arrived, departed: departed)
        Task { @MainActor in
            self.deliver(fix)
            self.deliverVisit(stop)
        }
    }

    nonisolated func locationManagerDidPauseLocationUpdates(_ manager: CLLocationManager) {
        Task { @MainActor in self.resumeBackgroundUpdatesAfterPause() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        // The person left the leaving fence (iOS relaunches Fernlet for it when it was closed): listen a while.
        guard region.identifier == Self.fenceIdentifier else { return }
        Task { @MainActor in
            self.diary.note(.fenceExit)
            self.startListening(because: .fenceExit)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?,
                                     withError error: Error) {
        // Nothing to undo: without the fence, iOS's significant changes and visits still wake the map.
        FernletAuditLog.log("worldMap.location.fenceFailed")
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Nothing to undo: a failed reading is no reading. The map keeps the last one it had.
        FernletAuditLog.log("worldMap.location.failed")
    }
}
