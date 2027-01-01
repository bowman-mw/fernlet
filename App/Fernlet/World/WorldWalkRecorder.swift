import FernletDomainModel
import Foundation
import WorldMapStore

/// A walk being recorded for the World map (World app plan step 5b): the line it draws, from the
/// readings ``WorldLocationSource`` hands on while a walk runs. Plain values only; no CoreLocation here,
/// so the recorder is driven in tests by the same ``WorldFix`` readings the phone produces.
///
/// Only good readings join the line: precise ones (with approximate location iOS hands over a point
/// somewhere in the area, which would draw a scribble), at most ``maxAccuracy`` metres out, and at least
/// ``minStep`` metres from the last kept point, so standing still adds nothing. Bounded: at most
/// ``maxPoints`` points (the codec's own cap); past it the walk still runs and only stops growing its line.
///
/// **A walk is on foot** (owner 2026-11-30): a reading faster than ``maxSpeed`` (a car's speed, about 25 km/h) never
/// joins the line, nor does a step from the last kept point that implies it, so a drive, a train or the far side of a
/// flight adds no line and no distance. Each kept point remembers when it was kept and the moving pace so far, so a
/// walk that ended by itself (``WorldWalkEnd``) is cut back to its last reading on foot (``finish(notAfter:)``).
///
/// **Saved as it goes** (owner 2026-11-30): ``checkpoint()`` is the walk so far as plain values, which the store seals
/// in the map's vault about once a minute; a walk Fernlet closed on is logged from it at the next launch
/// (``walk(from:)``), ending at its last saved reading.
///
/// **A guided run outdoors too** (watch plan step 6, 2026-12-19): a second recorder on the store, fed the same readings,
/// starts with its own ``speedCap`` (a bike ride is faster than a walk) and ``keepsHeight``. ``resume(from:)`` goes on
/// from a checkpoint after a relaunch; a map walk is logged from its checkpoint instead.
///
/// **A map walk keeps heights too** (hike Live Activity step 1, 2026-12-30): `FernletStore.startWorldWalk` starts it
/// with ``keepsHeight``, so each kept point has its height when the reading's was good, the checkpoint carries them
/// (``Checkpoint/altitudes``), and the finished walk says how far it climbed and dropped (``Walk/climb``), which the
/// logged workout keeps as a guided run's does. ``climb`` counts it while the walk records: ``liveClimb`` is the part
/// later readings can't take back, so a number shown live never goes down.
///
/// It records, and it tells a walk from a run by the pace (`ref-run-first`, approved 2026-10-25: "Walk or run
/// together" asks nothing up front). The moving pace comes from the GPS readings themselves: the time and
/// distance between kept points where the person was moving (``minMovingSpeed`` or faster, no gap longer
/// than ``maxGap``); stops and lost signal don't count. A moving pace of ``runningSpeed`` or faster is a
/// run (``paceKind(metres:seconds:)``). No motion sensor is read: CoreMotion's activity would need the
/// Motion & Fitness permission, which is asked only when "Log my bike rides" or background mapping is turned
/// on (decided 2026-10-22; background mapping since 2026-11-09). Move can change a walk to a run afterwards (and back). `FernletStore.finishWorldWalk`
/// turns a finished walk into a logged workout and, when "Save new routes" is on and no decoy is open, a
/// sealed line (a run's line too).
@MainActor
final class WorldWalkRecorder {
    /// What is being recorded (World build step 5c, owner's Q12: runs save their line too). The raw
    /// values are frozen tokens.
    nonisolated enum Kind: String, Equatable, Sendable {
        /// A saved walk again, or Walk or run together at a walking pace: logged as a walk.
        case walk
        /// A saved run route again, or Walk or run together at a running pace: logged as a run.
        case run
    }

    /// When a kept point joined the line, with the moving time and distance counted up to it: the one form both
    /// devices keep (`GuidedOutdoorMeasure.swift`, watch plan step 10).
    typealias Kept = RouteKept

    /// The walk so far, as the store seals it (``checkpoint()``): kept only while the walk records, and removed once
    /// it is logged or dropped.
    nonisolated struct Checkpoint: Codable, Equatable, Sendable {
        let started: Date
        /// ``Kind``'s raw value (a frozen token).
        let kind: String
        let decidesByPace: Bool
        /// The line's points as recorded (never thinned, so each has its entry in ``kept``).
        let points: [GeoPoint]
        /// One entry per point of the line.
        let kept: [Kept]
        /// Who came along (household step 4b): the pets' names ticked at the start; `nil` in a checkpoint from before it.
        var cameAlong: [String]?
        /// Who walked together (household step 4c): the people's names; `nil` in a checkpoint from before it, or with nobody.
        var walkedWith: [String]?
        /// The walk's offer item (household step 4c), 32 hex; `nil` in a checkpoint from before it.
        var walkItem: String?
        /// Each point's height in metres, nil for a point without one; `nil` for a recording that keeps no heights and in
        /// a checkpoint from before them (a map walk's from before 2026-12-30), which is logged with no climb.
        var altitudes: [Double?]?
        /// The recording's ``WorldWalkRecorder/speedCap``; `nil` for a walk's own (every map walk).
        var speedCap: Double?
        /// Whether the recording keeps heights; `nil` for one that doesn't (a map walk's checkpoint from before 2026-12-30).
        var keepsHeight: Bool?
    }

    /// A finished walk or run.
    struct Walk: Equatable {
        /// The kept readings, in order.
        let points: [RoutePoint]
        /// When the walk started and ended.
        let started: Date
        let ended: Date
        /// A walk or a run.
        var kind: Kind = .walk
        /// Who came along (household step 4b): the pets' names ticked at the start, as the workout keeps them.
        var cameAlong: [String] = []
        /// Who walked together (household step 4c): the people's names, as the workout keeps them.
        var walkedWith: [String] = []
        /// The walk's offer item (household step 4c), 32 hex; `nil` for none.
        var walkItem: String?

        /// The line's length in metres.
        var metres: Double { WorldRouteCodec.length(of: points) }
        /// The metres climbed and gone down (``RouteClimb``); nil when fewer than half of the points have a height, as in
        /// a walk from a checkpoint saved before walks kept them.
        var climb: (up: Double, down: Double)? { RouteClimb.measure(points.map(\.altitude)) }
        /// The walk's length in whole minutes, at least one.
        var minutes: Int { max(1, Int((ended.timeIntervalSince(started) / 60).rounded())) }
    }

    /// The fastest a reading on a walk may be, in metres a second: a car's (``WorldRideWatch/carSpeed``, 7 m/s, about
    /// 25 km/h, the owner's cap of 2026-11-30). A sprint stays under it.
    nonisolated static let maxSpeed = WorldRideWatch.carSpeed
    /// The shortest step a pace between kept points is judged over, in seconds (a second's GPS jitter is no speed).
    nonisolated static let minPaceSeconds = RouteLineRules.minPaceSeconds
    /// How long a walk may go without a new kept point before it ends by itself, in seconds (owner 2026-11-30: 30
    /// minutes standing still, or nothing on foot since).
    static let stillTime: TimeInterval = 30 * 60
    /// The worst accuracy a reading may have and still join the line, in metres.
    static let maxAccuracy = RouteLineRules.maxAccuracy
    /// The worst vertical accuracy a reading's height may have and still be kept, in metres.
    nonisolated static let maxVerticalAccuracy = RouteLineRules.maxVerticalAccuracy
    /// The least distance from the last kept point for a reading to be kept, in metres.
    static let minStep = RouteLineRules.minStep
    /// The most points one walk keeps.
    nonisolated static let maxPoints = WorldRouteCodec.maxPoints
    /// The moving pace at or above which Walk or run together logs a run, in metres a second (2.2 m/s is
    /// about 7.9 km/h: a 7:35 kilometre, a 12:12 mile; brisk walking stays under it, an easy jog over).
    nonisolated static let runningSpeed = 2.2
    /// The slowest step between two kept points that still counts as moving, in metres a second.
    static let minMovingSpeed = RouteLineRules.minMovingSpeed
    /// The longest gap between two kept points that still counts as moving, in seconds (longer is a stop
    /// or lost signal).
    static let maxGap = RouteLineRules.maxGap
    /// Below this much moving time or distance the pace says nothing, and the outing stays a walk.
    nonisolated static let minMovingSeconds = 60.0
    nonisolated static let minMovingMetres = 150.0

    /// When the walk running now started, or nil when none is.
    private(set) var started: Date?
    /// The points kept so far.
    private(set) var points: [RoutePoint] = []
    /// What the recording now is (a walk when none is running; Walk or run together stays a walk until
    /// its pace decides at the end).
    private(set) var kind: Kind = .walk
    /// Whether the pace decides walk or run when the recording ends (Walk or run together).
    private(set) var decidesByPace = false
    /// Who came along (household step 4b): the pets' names ticked on the card, for the bar's "With Biscuit" and the logged workout.
    private(set) var cameAlong: [String] = []
    /// Who walked together (household step 4c): the people who joined this walk, or whose walk this one joined, by name.
    private(set) var walkedWith: [String] = []
    /// The walk's offer item (household step 4c): 16 random bytes as 32 hex, made at the start; `nil` in a decoy.
    private(set) var walkItem: String?
    /// The fastest a reading may be and still join the line, in metres a second: ``maxSpeed`` unless the recording
    /// started with its own.
    private(set) var speedCap = WorldWalkRecorder.maxSpeed
    /// Whether kept points keep their height, for the climb: a guided run's, and a map walk's since 2026-12-30.
    private(set) var keepsHeight = false
    /// The climb counted as points join the line (every kept point's height, or none for a point without one); empty
    /// when nothing records.
    private(set) var climb = RouteClimb.Tally()
    /// The metres climbed and gone down so far that later readings can't take back, so neither ever goes down while
    /// the walk records; nil before two points have a height, or while fewer than half do.
    var liveClimb: (up: Double, down: Double)? { climb.settled }
    /// When each kept point joined the line, with the moving pace up to it; one entry per point.
    private(set) var kept: [Kept] = []
    /// When the walk was last sealed (``checkpoint()``), so the store seals it about once a minute.
    var checkpointedAt: Date?
    /// When the last point joined the line.
    private var lastKeptAt: Date? { kept.last?.at }
    /// The time and distance spent moving so far (between kept points, stops left out).
    private(set) var movingSeconds = 0.0
    private(set) var movingMetres = 0.0

    /// Whether a walk is recording.
    var isRecording: Bool { started != nil }

    /// Whether what is recording goes faster than anyone on foot: a guided bike ride outdoors.
    var isRecordingRide: Bool { isRecording && speedCap > Self.maxSpeed }

    /// When the walk last moved: its last kept point, or its start before one; nil when none is recording.
    var lastMovedAt: Date? { lastKeptAt ?? started }

    /// Whether the walk has gone ``stillTime`` without a new kept point by `now`.
    func isStill(at now: Date) -> Bool {
        guard let lastMovedAt else { return false }
        return now.timeIntervalSince(lastMovedAt) >= Self.stillTime
    }

    /// Starts a walk (or a run) at `date`; a no-op while one is already running. With `decidesByPace`
    /// (Walk or run together) the pace picks walk or run when it ends. `speedCap` is the fastest a reading may be, in
    /// metres a second (a value that isn't a speed is the walk's own), and `keepsHeight` keeps each point's height when
    /// the reading's is good (``height(of:)``).
    func start(at date: Date, kind: Kind = .walk, decidesByPace: Bool = false, cameAlong: [String] = [],
               walkedWith: [String] = [], walkItem: String? = nil, speedCap: Double = WorldWalkRecorder.maxSpeed,
               keepsHeight: Bool = false) {
        guard started == nil else { return }
        self.speedCap = Self.validCap(speedCap)
        self.keepsHeight = keepsHeight
        self.walkedWith = Workout.walkedWithNames(walkedWith) ?? []
        self.walkItem = walkItem
        started = date
        points = []
        self.kind = kind
        self.decidesByPace = decidesByPace
        self.cameAlong = Workout.cameAlongNames(cameAlong) ?? []
        kept = []
        climb = RouteClimb.Tally()
        checkpointedAt = nil
        movingSeconds = 0
        movingMetres = 0
    }

    /// Adds `name` to who walked together (household step 4c), without restarting anything. Returns whether it was added: not
    /// while no walk records, not twice, not past `Workout/maxWalkedWith`.
    @discardableResult
    func walked(with name: String) -> Bool {
        guard started != nil, let kept = Workout.walkedWithNames(walkedWith + [name]), kept != walkedWith else { return false }
        walkedWith = kept
        return true
    }

    /// Adds a reading to the line when it is good enough, on foot and far enough from the last one, and counts
    /// the step towards the moving pace when it was a moving one. With `afterBreak` (a guided run's pause lay between the
    /// last kept point and this one) the step wasn't part of the outing: it is neither judged by its speed nor counted.
    /// The rules are ``RouteLineRules``', which the Apple Watch keeps too.
    func record(_ fix: WorldFix, afterBreak: Bool = false) {
        let last = points.last.flatMap { point in lastKeptAt.map { (point: point.point, at: $0) } }
        guard started != nil, let joined = RouteLineRules.joins(fix.reading, after: last, count: points.count, cap: speedCap,
                                                                afterBreak: afterBreak) else { return }
        if let step = joined.step { countStep(metres: step.metres, seconds: step.seconds) }
        let altitude = keepsHeight ? Self.height(of: fix) : nil
        points.append(RoutePoint(fix.point, altitude: altitude))
        climb.add(altitude)
        kept.append(Kept(at: fix.at, movingSeconds: movingSeconds, movingMetres: movingMetres))
        assert(kept.count == points.count, "one kept entry per point")
    }

    /// A reading's height in metres; nil when it gave none, or its vertical accuracy is unknown or worse than
    /// ``maxVerticalAccuracy``.
    nonisolated static func height(of fix: WorldFix) -> Double? {
        RouteLineRules.height(of: fix.reading)
    }

    /// `cap` when it is a speed, else ``maxSpeed``.
    nonisolated static func validCap(_ cap: Double?) -> Double {
        guard let cap, cap.isFinite, cap > 0 else { return maxSpeed }
        return cap
    }

    /// Whether a reading's own speed is faster than `cap`, a walk's by default (an unknown or negative speed is not).
    nonisolated static func isTooFast(_ speed: Double?, cap: Double = maxSpeed) -> Bool {
        RouteLineRules.isTooFast(speed, cap: cap)
    }

    /// Whether a step of `metres` in `seconds` is faster than `cap`, a walk's by default: judged only over
    /// ``minPaceSeconds`` or more, and a step back in time is too fast to trust.
    nonisolated static func isTooFast(metres: Double, seconds: Double, cap: Double = maxSpeed) -> Bool {
        RouteLineRules.isTooFast(metres: metres, seconds: seconds, cap: cap)
    }

    /// Counts one step between kept points as moving when it was quick enough and had no long gap.
    private func countStep(metres: Double, seconds: Double) {
        guard RouteLineRules.isMovingStep(metres: metres, seconds: seconds) else { return }
        movingSeconds += seconds
        movingMetres += metres
    }

    /// Ends the walk at `date` and hands it back; nil when none was running. Walk or run together is
    /// logged as the pace says.
    func finish(at date: Date) -> Walk? {
        guard let started else { return nil }
        let decided = decidesByPace ? Self.paceKind(metres: movingMetres, seconds: movingSeconds) : kind
        let walk = Walk(points: points, started: started, ended: max(date, started), kind: decided, cameAlong: cameAlong,
                        walkedWith: walkedWith, walkItem: walkItem)
        cancel()
        return walk
    }

    /// Ends a walk that ended by itself (``WorldWalkEnd``) at its last kept point, dropping the points kept after
    /// `notAfter` (a drive's or a ride's start: the readings in the car or on the bike before either was told), and
    /// hands it back; nil when none was running, or when fewer than two points are left (nothing walked to log).
    func finish(notAfter: Date?) -> Walk? {
        guard let started else { return nil }
        let cut = Self.cut(kept, notAfter: notAfter)
        let line = Array(points.prefix(cut.count))
        let last = cut.last
        let decided = decidesByPace
            ? Self.paceKind(metres: last?.movingMetres ?? 0, seconds: last?.movingSeconds ?? 0) : kind
        let names = cameAlong, people = walkedWith, item = walkItem
        cancel()
        guard line.count >= 2, let last else { return nil }
        return Walk(points: line, started: started, ended: max(last.at, started), kind: decided, cameAlong: names,
                    walkedWith: people, walkItem: item)
    }

    /// The kept entries up to and including `notAfter` (all of them when nil).
    nonisolated static func cut(_ kept: [Kept], notAfter: Date?) -> [Kept] {
        guard let notAfter else { return kept }
        guard let first = kept.firstIndex(where: { $0.at > notAfter }) else { return kept }
        return Array(kept.prefix(first))
    }

    /// The walk so far, to seal; nil when none is recording.
    func checkpoint() -> Checkpoint? {
        guard let started else { return nil }
        return Checkpoint(started: started, kind: kind.rawValue, decidesByPace: decidesByPace,
                          points: points.map(\.point), kept: kept, cameAlong: cameAlong.isEmpty ? nil : cameAlong,
                          walkedWith: walkedWith.isEmpty ? nil : walkedWith, walkItem: walkItem,
                          altitudes: keepsHeight ? points.map(\.altitude) : nil,
                          speedCap: speedCap == Self.maxSpeed ? nil : speedCap, keepsHeight: keepsHeight ? true : nil)
    }

    /// The line a checkpoint saved, heights and all; nil when it holds fewer than two points, holds a point that isn't
    /// valid or too many, or its points, entries and heights disagree.
    nonisolated static func line(of checkpoint: Checkpoint) -> [RoutePoint]? {
        guard checkpoint.points.count >= 2, checkpoint.points.count == checkpoint.kept.count,
              checkpoint.points.count <= maxPoints, checkpoint.points.allSatisfy(\.isValid) else { return nil }
        guard let altitudes = checkpoint.altitudes else { return checkpoint.points.map { RoutePoint($0) } }
        guard altitudes.count == checkpoint.points.count else { return nil }
        return zip(checkpoint.points, altitudes).map { point, altitude in
            RoutePoint(point, altitude: altitude.flatMap { $0.isFinite ? $0 : nil })
        }
    }

    /// Goes on recording from a checkpoint (a guided run Fernlet closed on), its start, points, pace and settings as
    /// saved, and its climb counted again from the saved heights (one pass, at most ``maxPoints``). Whether it did: not while anything records, nor from a checkpoint ``line(of:)`` refuses.
    @discardableResult
    func resume(from checkpoint: Checkpoint) -> Bool {
        guard started == nil, let line = Self.line(of: checkpoint), let last = checkpoint.kept.last else { return false }
        start(at: checkpoint.started, kind: Kind(rawValue: checkpoint.kind) ?? .walk,
              decidesByPace: checkpoint.decidesByPace, cameAlong: checkpoint.cameAlong ?? [],
              walkedWith: checkpoint.walkedWith ?? [], walkItem: checkpoint.walkItem,
              speedCap: Self.validCap(checkpoint.speedCap), keepsHeight: checkpoint.keepsHeight ?? false)
        points = line
        kept = checkpoint.kept
        for point in line.prefix(Self.maxPoints) { climb.add(point.altitude) }
        movingSeconds = last.movingSeconds
        movingMetres = last.movingMetres
        return true
    }

    /// The walk a checkpoint saved, ending at its last saved point; nil when it holds fewer than two points (nothing
    /// walked to log), holds a point that isn't valid or too many, or its points and entries disagree.
    nonisolated static func walk(from checkpoint: Checkpoint) -> Walk? {
        guard let points = line(of: checkpoint), let last = checkpoint.kept.last else { return nil }
        let kind = Kind(rawValue: checkpoint.kind) ?? .walk
        let decided = checkpoint.decidesByPace ? paceKind(metres: last.movingMetres, seconds: last.movingSeconds) : kind
        return Walk(points: points, started: checkpoint.started, ended: max(last.at, checkpoint.started), kind: decided,
                    cameAlong: Workout.cameAlongNames(checkpoint.cameAlong) ?? [],
                    walkedWith: Workout.walkedWithNames(checkpoint.walkedWith) ?? [], walkItem: checkpoint.walkItem)
    }

    /// A run when `metres` covered while moving for `seconds` is a running pace; otherwise, or with too
    /// little to go on, a walk.
    nonisolated static func paceKind(metres: Double, seconds: Double) -> Kind {
        guard seconds >= minMovingSeconds, metres >= minMovingMetres else { return .walk }
        return metres / seconds >= runningSpeed ? .run : .walk
    }

    /// Drops the walk without keeping anything (a decoy opening or closing mid-walk, or Delete everything).
    func cancel() {
        started = nil
        points = []
        kind = .walk
        decidesByPace = false
        cameAlong = []
        walkedWith = []
        walkItem = nil
        speedCap = Self.maxSpeed
        keepsHeight = false
        kept = []
        climb = RouteClimb.Tally()
        checkpointedAt = nil
        movingSeconds = 0
        movingMetres = 0
    }
}

extension WorldFix {
    /// The reading as a line takes it (``RouteLineRules``).
    nonisolated var reading: RouteReading {
        RouteReading(point: point, accuracy: accuracy, at: at, isPrecise: isPrecise, speed: speed, altitude: altitude,
                     verticalAccuracy: verticalAccuracy)
    }
}

/// Why a walk the person started ended without their End (owner 2026-11-30). The raw values are frozen tokens (the
/// audit log's).
nonisolated enum WorldWalkEnd: String, Equatable, Sendable {
    /// Location was turned off, or Fernlet's permission withdrawn, in iOS's Settings.
    case locationOff
    /// Car detection found a drive under way.
    case drive
    /// Bike detection found a ride under way.
    case ride
    /// The flight gate found a flight under way.
    case flight
    /// Nothing new joined the line for ``WorldWalkRecorder/stillTime``.
    case still
}
