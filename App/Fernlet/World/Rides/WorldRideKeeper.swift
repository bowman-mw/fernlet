import Foundation
import WorldMapStore

/// Car and bike detection on the phone (round 7; `b1-home-car`, `b1-home-bike`): the ``WorldRideWatch``
/// fed with the map's readings and, while "Log my bike rides" or background mapping is on and Motion &
/// Fitness is allowed, the
/// motion coprocessor's activity (``WorldMotionReading``). Owned by ``WorldLocationSource`` (`rides`), so
/// it hears every reading the map hears; in memory only, nothing on disk.
///
/// - **Home reads** ``isDriving`` (riding along) and ``loggedRide`` (the bike-ride note).
/// - **The location source reads** ``isDriving`` through ``onDrivingChanged`` to trace a drive in the
///   background when background mapping is on, and ``isCycling`` through ``onCyclingChanged`` to follow a
///   bike ride the same way (Refinements group 19, `ref-ride-line`).
/// - **Home reads** ``ridePoints``, the ride's line so far, while a ride is on.
/// - **The store logs** each finished bike ride through ``onBikeRide`` (`FernletStore+WorldRides`), which
///   also sets ``loggedRide`` for the note.
/// - **Motion is read in order:** while ``usesMotion``, each reading may ask for the samples since the last
///   query ended, at most every ``queryInterval``, one query at a time, never further back than
///   ``maxLookBack``. While a drive or ride is on and the app runs, a bounded loop ticks the watch every
///   ``tickInterval`` so a drive ends when the car is parked and the readings stop. The loop is bounded at
///   ``maxTicks`` (twelve hours); the next reading starts a new one, and a drive without readings never lasts that
///   long (`WorldRideWatch.maxQuietTime` ends it within half an hour, whatever Motion says).
@MainActor
@Observable
final class WorldRideKeeper {
    /// How the person is moving now.
    private(set) var mode: WorldRideMode = .onFoot
    /// The bike ride just logged, for Home's note; nil once the note has gone.
    var loggedRide: WorldLoggedRide?
    /// What the person said the drive under way really is on the blue button (owner, 2026-11-30): Home's plate and
    /// card read it. Nil for a car, and cleared when a drive starts or ends.
    private(set) var driveLabel: WornRideLabel?

    /// Whether the person is driving now (riding along).
    var isDriving: Bool {
        if case .driving = mode { return true }
        return false
    }

    /// Why the last drive ended (the location source cools a trace down only after one that ended on foot); nil
    /// before the first.
    var lastDriveEnd: WorldDriveEnd? { watch.lastDriveEnd }
    /// When the last drive ended; nil before the first.
    var lastDriveEndedAt: Date? { watch.lastDriveEndedAt }

    /// Whether the person is on a bike now (a catch-up waits for the live ride).
    var isCycling: Bool {
        if case .cycling = mode { return true }
        return false
    }

    /// The bike ride's line so far, while a ride is under way (Refinements group 19, `ref-ride-line`): the
    /// readings Home draws behind the bike in the walk line's green, empty on foot or in a car.
    private(set) var ridePoints: [RoutePoint] = []

    /// Called when a drive starts (true) or ends (false).
    @ObservationIgnored var onDrivingChanged: ((Bool) -> Void)?
    /// Called when a bike ride starts (true) or ends, logged or not (false): the location source follows a
    /// ride closely while it is on (Refinements group 19, `ref-ride-line`).
    @ObservationIgnored var onCyclingChanged: ((Bool) -> Void)?
    /// Called with each finished bike ride long enough to log.
    @ObservationIgnored var onBikeRide: ((WorldBikeRide) -> Void)?

    @ObservationIgnored private var watch = WorldRideWatch()
    /// Where motion activity comes from (CoreMotion on the phone; a test swaps in a scripted stream with
    /// ``replaceMotion(with:)``).
    @ObservationIgnored private(set) var motion: any WorldMotionReading

    /// The moment the last motion query reached; nil before the first.
    @ObservationIgnored private var queryEnd: Date?
    /// The motion query in flight, if any (tests await it).
    @ObservationIgnored private(set) var motionQuery: Task<Void, Never>?
    /// The tick loop, running while a drive or ride is on.
    @ObservationIgnored private var ticks: Task<Void, Never>?

    /// Motion is asked for at most this often, on readings.
    static let queryInterval: TimeInterval = 30
    /// A query never reaches further back than this (a long night in the background).
    static let maxLookBack: TimeInterval = 6 * 60 * 60
    /// How often the loop ticks while a drive or ride is on.
    static let tickInterval: TimeInterval = 30
    /// The most ticks one loop runs (twelve hours; a bound).
    static let maxTicks = 1_440
    /// The most events one step applies (a bound; one step makes at most a few).
    static let maxEvents = 16

    /// A keeper reading `motion` (CoreMotion on the phone; tests pass a scripted stream).
    init(motion: (any WorldMotionReading)? = nil) {
        self.motion = motion ?? WorldMotionSource()
    }

    /// Whether motion samples are read (the store sets it: "Log my bike rides" or background mapping on, Motion
    /// allowed, no decoy). Off, the keeper decides by speed alone and never sees a bike; a ride on ends unlogged.
    var usesMotion = false {
        didSet {
            guard usesMotion != oldValue else { return }
            watch.usesMotion = usesMotion
            queryEnd = nil
            apply([])
        }
    }

    /// What the stop watch is told about the car (``WorldFix/inCar``): nil without motion, else whether the
    /// coprocessor says the person is in a car now.
    var inCarFlag: Bool? {
        guard usesMotion else { return nil }
        return isDriving
    }

    /// What Motion's latest confident sample says and since when; nil while Motion is not read or before the first
    /// sample (the location source's walk follow reads it).
    var motionNow: (kind: WorldMotionKind, since: Date)? { watch.motionNow }

    /// The moment Motion's activity is known through (the last query's end); nil while Motion is not read or before
    /// the first query. The location source reads it when Fernlet leaves the front: old news starts no listen.
    var motionKnownThrough: Date? { usesMotion ? queryEnd : nil }

    /// Swaps where motion comes from (tests' scripted stream); the next query starts afresh.
    func replaceMotion(with motion: any WorldMotionReading) {
        self.motion = motion
        queryEnd = nil
    }

    /// A flight is under way (the flight gate): a drive or ride ends, the ride unlogged, and the motion through
    /// `date` is never read, since a plane's activity reads as a car.
    func takeOff(at date: Date) {
        queryEnd = max(queryEnd ?? date, date)
        apply(watch.takeOff(at: date))
    }

    /// Whether a car is connected now (CarPlay or a car the car book knows; owner 2026-11-09): the location source
    /// sets it from `WorldCarKeeper`. A car going ends a drive whose readings have been quiet.
    var carLinked = false {
        didSet {
            guard carLinked != oldValue else { return }
            watch.carLinked = carLinked
            if !carLinked { apply(watch.carUnlinked(at: Date())) }
        }
    }

    /// Driving Focus turned on, or the Start a drive action ran: a drive starts after a short run above walking pace
    /// until `date`.
    func hint(until date: Date) {
        watch.hint(until: date)
    }

    /// "Train, bus or boat?" on the blue button (owner, 2026-11-30): what the drive under way really is, nil for a car
    /// again. Nothing on foot or on a bike.
    func label(_ label: WornRideLabel?) {
        guard isDriving else { return }
        driveLabel = label
    }

    /// End ride on the blue button (owner, 2026-11-30): the drive ends at `date`, whatever the readings say.
    func endByHand(at date: Date) {
        apply(watch.endByHand(at: date))
    }

    /// Driving Focus turned off, or the End a drive action ran, at `date`: a quiet drive ends there.
    func endHint(at date: Date) {
        apply(watch.endHint(at: date))
    }

    /// Takes a location reading from the map's source, and asks for the motion since the last query when
    /// it is due.
    func handle(_ fix: WorldFix) {
        apply(watch.observe(fix))
        readMotion(through: fix.at)
    }

    /// Asks for the motion samples from the last query's end to `end`, when Motion is read, no query is in
    /// flight and the last one is at least ``queryInterval`` old.
    private func readMotion(through end: Date) {
        guard usesMotion, motionQuery == nil else { return }
        let start = max(queryEnd ?? end.addingTimeInterval(-Self.queryInterval), end.addingTimeInterval(-Self.maxLookBack))
        guard end.timeIntervalSince(start) >= Self.queryInterval else { return }
        motionQuery = Task { [weak self] in
            guard let samples = await self?.motion.samples(from: start, to: end) else { return }
            self?.took(samples, through: end)
        }
    }

    /// Feeds a query's samples to the watch, the activity known through the query's end (a car's activity
    /// that has held long enough starts a drive there); dropped when Motion went off meanwhile.
    private func took(_ samples: [WorldMotionSample], through end: Date) {
        motionQuery = nil
        guard usesMotion else { return }
        queryEnd = end
        apply(watch.observe(samples, through: end))
        apply(watch.tick(at: end))
    }

    /// Applies what changed: the mode and the ride's line first, then the drive callback and finished rides,
    /// then the ride callback (also when Motion went off mid-ride, which ends it unlogged), then the tick loop.
    private func apply(_ events: [WorldRideEvent]) {
        let wasCycling = isCycling
        if mode != watch.mode { mode = watch.mode }
        let points = watch.ridePoints
        if points != ridePoints { ridePoints = points }
        for event in events.prefix(Self.maxEvents) {
            switch event {
            case .driveStarted:
                driveLabel = nil
                onDrivingChanged?(true)
            case .driveEnded:
                driveLabel = nil
                onDrivingChanged?(false)
            case .rideStarted:
                break
            case .rideEnded(let ride):
                onBikeRide?(ride)
            }
        }
        if wasCycling != isCycling { onCyclingChanged?(isCycling) }
        followTicks()
    }

    /// The tick loop and a motion query end with the keeper (the memory wall's ML1); both capture it
    /// weakly, so this only stops a sleeping task outliving it.
    isolated deinit {
        ticks?.cancel()
        motionQuery?.cancel()
    }

    /// Starts the tick loop when a drive or ride begins and stops it when the person is on foot again.
    private func followTicks() {
        guard mode != .onFoot else {
            ticks?.cancel()
            ticks = nil
            return
        }
        guard ticks == nil else { return }
        ticks = Task { [weak self] in
            for _ in 0..<WorldRideKeeper.maxTicks {
                do {
                    try await Task.sleep(for: .seconds(WorldRideKeeper.tickInterval))
                } catch {
                    return
                }
                guard self?.tickNow() == true else { return }
            }
            self?.ticks = nil
        }
    }

    /// One tick of the loop: the motion since the last query, then the watch as of now. Whether the person
    /// is still driving or cycling. The location source also ticks when iOS pauses its updates at a stop.
    @discardableResult
    func tickNow() -> Bool {
        let now = Date()
        readMotion(through: now)
        apply(watch.tick(at: now))
        return mode != .onFoot
    }
}
