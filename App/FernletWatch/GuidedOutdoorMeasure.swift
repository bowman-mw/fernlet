//
//  GuidedOutdoorMeasure.swift
//  Fernlet
//
//  The measuring half of a guided run, walk or ride outdoors (watch plan step 6, 2026-12-19; shared with the Apple
//  Watch in step 10, 2026-12-21): when a run listens, which readings join its line, and what the line adds up to.
//  Compiled into the iPhone app and the watch app, so a run measured on either adds up the same and its saved line has
//  the same bytes (pick J: "the iPhone's rules, unchanged").
//
//  The iPhone takes the point types and the codec from `WorldMapStore`. The watch links no store, so it compiles the
//  same four source files of that package (`GeoPoint`, `WorldRouteCodec`, `RouteClimb`, `Polyline`) itself
//  (`WatchBoundaryTests.theWatchCompilesTheRouteCodecItself`). Pure values: nothing here reads the clock, a file's
//  place on disk is the caller's, and no CoreLocation type comes in (`WatchLocation.swift` hands over plain readings).
//

import FernletDomainModel
import Foundation
#if os(iOS)
import WorldMapStore
#endif

nonisolated extension GuidedOutdoorActivity {
    /// The fastest a reading may be and still join the line, in metres a second: a car's for a run or a walk
    /// (as the map's walks), about 80 km/h for a ride.
    var speedCap: Double {
        switch self {
        case .run, .walk: RouteLineRules.footSpeedCap
        case .ride: RouteLineRules.rideSpeedCap
        }
    }
}

// MARK: - The choice

/// Whether a session can be done outdoors, and which way its own words point. Pure.
///
/// The planner's plain cardio line ("Steady cardio - 20 min") says neither, so the person chooses; nothing here
/// decides for them.
nonisolated enum GuidedOutdoorChoice {
    /// Words that put a cardio line indoors or in the water whatever else it says. Matching input, never drawn.
    private static let indoorWords: Set<String> = ["treadmill", "indoor", "indoors", "stationary", "elliptical", "row",
                                                   "rower", "rowing", "erg", "spin", "swim", "swimming", "pool"]
    /// The words that name each activity. Matching input, never drawn.
    private static let words: [GuidedOutdoorActivity: Set<String>] = [
        .run: ["run", "runs", "running", "jog", "jogs", "jogging"],
        .walk: ["walk", "walks", "walking", "hike", "hikes", "hiking"],
        .ride: ["ride", "rides", "riding", "bike", "biking", "cycle", "cycling"],
    ]

    /// Whether the Ready screen asks about outdoors for `session`: it has a timed cardio line that names no machine, or
    /// it has no timed cardio at all and `planActivity`, the activity its plan names, is a run, a walk, a hike or a ride.
    static func isOffered(for session: WorkoutProgram.SessionSuggestion, planActivity: WorkoutActivityType?) -> Bool {
        let lines = cardioLines(of: session)
        guard lines.isEmpty else { return lines.contains(where: isOutdoorLine) }
        return planActivity.flatMap(activity(for:)) != nil
    }

    /// The choice to offer first, by the plan's own activity, else by its lines' words, else by its title's: nil when
    /// they say nothing or name more than one.
    static func suggested(
        for session: WorkoutProgram.SessionSuggestion, planActivity: WorkoutActivityType?
    ) -> GuidedOutdoorActivity? {
        guard isOffered(for: session, planActivity: planActivity) else { return nil }
        if let planned = planActivity.flatMap(activity(for:)) { return planned }
        let lines = cardioLines(of: session).filter(isOutdoorLine)
        let named = Set(lines.flatMap(activities(in:)))
        return named.isEmpty ? only(activities(in: session.title)) : only(named)
    }

    /// Whether a timed cardio line can be done outdoors: it names no machine and no pool.
    static func isOutdoorLine(_ descriptor: String) -> Bool {
        WorkoutCardioMachines.machine(in: descriptor) == nil && !PoolSwimPlanner.isPoolSwimLine(descriptor)
            && words(of: descriptor).isDisjoint(with: indoorWords)
    }

    /// The outdoor activity `type` is, or nil for one that isn't a run, a walk, a hike or a ride outdoors.
    static func activity(for type: WorkoutActivityType) -> GuidedOutdoorActivity? {
        switch type {
        case .running: .run
        case .walking, .hiking: .walk
        case .cycling: .ride
        default: nil
        }
    }

    /// The session's timed cardio lines: its segments' own, and those the run will expand into segments when it starts.
    private static func cardioLines(of session: WorkoutProgram.SessionSuggestion) -> [String] {
        session.exercises.compactMap { step in
            if let segment = step.segment { return segment.descriptor }
            guard WorkoutTimedSessions.isDescriptor(step) else { return nil }
            switch WorkoutTimedSessions.classify(step.name) {
            case .steady, .intervals: return step.name
            case .mobilityFlow, .gentleStretch, nil: return nil
            }
        }
    }

    /// The activities `text` names.
    private static func activities(in text: String) -> Set<GuidedOutdoorActivity> {
        let said = words(of: text)
        return Set(GuidedOutdoorActivity.allCases.filter { !(words[$0] ?? []).isDisjoint(with: said) })
    }

    /// The one activity in `named`, or nil for none or several.
    private static func only(_ named: Set<GuidedOutdoorActivity>) -> GuidedOutdoorActivity? {
        named.count == 1 ? named.first : nil
    }

    /// `text`'s words, lowercased.
    private static func words(of text: String) -> Set<String> {
        Set(text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init))
    }
}

// MARK: - Readings and the line's rules

/// One location reading as a line takes it, in plain values.
nonisolated struct RouteReading: Equatable, Sendable {
    /// Where.
    let point: GeoPoint
    /// The reading's horizontal accuracy, in metres (smaller is better).
    let accuracy: Double
    /// When it was taken.
    let at: Date
    /// Whether the person allowed precise location.
    let isPrecise: Bool
    /// Its own speed in metres a second; nil when it gave none.
    var speed: Double?
    /// Its height above sea level and that height's accuracy, in metres; nil when it gave none.
    var altitude: Double?
    var verticalAccuracy: Double?
}

/// When a kept point joined a line, with the moving time and distance counted up to it (`WorldWalkRecorder.Kept`).
nonisolated struct RouteKept: Codable, Hashable, Sendable {
    let at: Date
    let movingSeconds: Double
    let movingMetres: Double
}

/// Which readings join a line, the map walk's rules (owner 2026-11-30), which a guided run outdoors keeps on both devices.
nonisolated enum RouteLineRules {
    /// The fastest a reading on foot may be, in metres a second: a car's (`WorldStopWatch.carSpeed`, about 25 km/h).
    static let footSpeedCap = 7.0
    /// The fastest a reading on a bike ride may be, about 80 km/h.
    static let rideSpeedCap = 22.0
    /// A car's speed (`WorldRideWatch.carSpeed`): a point of a watch line reached faster than this uncovers the map as a
    /// drive does, as the iPhone's own readings do (owner, 2026-12-21).
    static let carSpeed = 7.0
    /// The worst accuracy a reading may have and still join the line, in metres.
    static let maxAccuracy = 25.0
    /// The worst vertical accuracy a reading's height may have and still be kept, in metres.
    static let maxVerticalAccuracy = 15.0
    /// The least distance from the last kept point for a reading to be kept, in metres.
    static let minStep = 3.0
    /// The shortest step a pace between kept points is judged over, in seconds.
    static let minPaceSeconds = 5.0
    /// The longest gap between two kept points that still counts as moving, in seconds.
    static let maxGap = 30.0
    /// The slowest step between two kept points that still counts as moving, in metres a second.
    static let minMovingSpeed = 0.5

    /// A reading that joins the line, and the step it makes from the last kept point (nil for the first, or after a break).
    struct Joined {
        let step: (metres: Double, seconds: Double)?
    }

    /// Whether `reading` joins a line of `count` points whose last kept point is `last`, at no more than `cap` metres a
    /// second; nil when it doesn't. With `afterBreak` (a pause lay between) the step is neither judged nor counted.
    static func joins(
        _ reading: RouteReading, after last: (point: GeoPoint, at: Date)?, count: Int, cap: Double, afterBreak: Bool
    ) -> Joined? {
        guard reading.isPrecise, reading.accuracy <= maxAccuracy, count < WorldRouteCodec.maxPoints,
              !isTooFast(reading.speed, cap: cap) else { return nil }
        guard !afterBreak, let last else { return Joined(step: nil) }
        let metres = last.point.distance(to: reading.point)
        guard metres >= minStep else { return nil }
        let seconds = reading.at.timeIntervalSince(last.at)
        guard !isTooFast(metres: metres, seconds: seconds, cap: cap) else { return nil }
        return Joined(step: (metres, seconds))
    }

    /// A reading's height in metres; nil when it gave none, or its vertical accuracy is unknown or worse than
    /// ``maxVerticalAccuracy``.
    static func height(of reading: RouteReading) -> Double? {
        guard let altitude = reading.altitude, altitude.isFinite, let accuracy = reading.verticalAccuracy,
              (0...maxVerticalAccuracy).contains(accuracy) else { return nil }
        return altitude
    }

    /// Whether a reading's own speed is faster than `cap` (an unknown or negative speed is not).
    static func isTooFast(_ speed: Double?, cap: Double) -> Bool {
        guard let speed, speed.isFinite else { return false }
        return speed > cap
    }

    /// Whether a step of `metres` in `seconds` is faster than `cap`: judged only over ``minPaceSeconds`` or more, and a
    /// step back in time is too fast to trust.
    static func isTooFast(metres: Double, seconds: Double, cap: Double) -> Bool {
        guard seconds >= minPaceSeconds else { return seconds < 0 }
        return metres / seconds > cap
    }

    /// Whether a step between kept points counts as moving: quick enough, with no long gap.
    static func isMovingStep(metres: Double, seconds: Double) -> Bool {
        seconds > 0 && seconds <= maxGap && metres / seconds >= minMovingSpeed
    }
}

// MARK: - The gate

/// When a guided run outdoors listens, and which readings it keeps. Pure over the run's state.
enum GuidedOutdoorGate {
    /// Whether the whole run is measured rather than its cardio parts: it has none ("Running", marked done at the end).
    static func measuresWholeRun(_ state: GuidedWorkoutRunState) -> Bool {
        !state.exercises.contains { $0.segment != nil }
    }

    /// Whether the line under the step says the distance in place of "Take it at your own pace." (owner, 2026-12-21): a
    /// run outdoors measured whole, on its step with no sets, "Running / 2.4 km".
    static func distanceTakesThePaceLine(_ state: GuidedWorkoutRunState) -> Bool {
        guard measuresWholeRun(state), isOnMeasuredPart(state), let step = state.currentExercise else { return false }
        return step.sets < 1
    }

    /// Whether `step` is a cardio part that can be done outdoors.
    static func isMeasured(_ step: GuidedWorkoutRunState.Exercise) -> Bool {
        step.segment.map { GuidedOutdoorChoice.isOutdoorLine($0.descriptor) } ?? false
    }

    /// Whether the run needs location: from its start to the end of its last cardio part, so what comes before the
    /// cardio doesn't leave it without a claim when the phone is locked by then.
    static func wantsClaim(_ state: GuidedWorkoutRunState) -> Bool {
        guard state.outdoor != nil, !state.isDone else { return false }
        if measuresWholeRun(state) { return true }
        return state.exercises.indices.contains { $0 >= state.exerciseIndex && isMeasured(state.exercises[$0]) }
    }

    /// Whether the run is on a part that is measured, paused or not.
    static func isOnMeasuredPart(_ state: GuidedWorkoutRunState) -> Bool {
        guard state.outdoor != nil, !state.isDone else { return false }
        return measuresWholeRun(state) || (state.currentExercise.map { isMeasured($0) } ?? false)
    }

    /// Whether a reading taken at `date` counts: on a measured part, not paused then or now, and no later than the end
    /// of the part's time.
    static func keepsReading(_ state: GuidedWorkoutRunState, at date: Date) -> Bool {
        guard isOnMeasuredPart(state), !state.isPaused, !wasPaused(state, at: date) else { return false }
        if measuresWholeRun(state) { return state.startedAt.map { date >= $0 } ?? true }
        guard let setStartedAt = state.setStartedAt, date >= setStartedAt else { return false }
        guard let window = state.holdWindow else { return false }
        return date <= window.upperBound
    }

    /// Whether the run was paused at some time between the readings at `left` and `came`: a step across it (a drive home,
    /// a train) says nothing about how fast the person goes on the run.
    static func pausedBetween(_ left: Date, and came: Date, in state: GuidedWorkoutRunState) -> Bool {
        (state.pauses ?? []).contains { $0.startedAt >= left.addingTimeInterval(-1) && $0.startedAt < came }
    }

    /// Whether a pause that has ended was on at `date` (a reading handed over late).
    private static func wasPaused(_ state: GuidedWorkoutRunState, at date: Date) -> Bool {
        (state.pauses ?? []).contains { pause in
            date >= pause.startedAt && date < pause.startedAt.addingTimeInterval(TimeInterval(pause.seconds))
        }
    }
}

// MARK: - What the readings add up to

/// Which of a run's readings belong together: the cardio part each was taken in, and whether the step between two of
/// them was travelled during the run.
struct GuidedOutdoorPath {
    /// A measured step's time in the run.
    private struct Window {
        let id: UUID
        let start: Date
        let end: Date?
    }

    /// The run file keeps whole seconds, so its times may be up to this much off the readings'.
    private static let slack: TimeInterval = 1

    private let windows: [Window]
    private let pauses: [GuidedWorkoutRunState.Pause]

    /// The path of the run `state`.
    init(_ state: GuidedWorkoutRunState) {
        windows = state.exercises.compactMap { step in
            guard GuidedOutdoorGate.isMeasured(step), let start = step.startedAt else { return nil }
            return Window(id: step.id, start: start, end: step.endedAt)
        }
        pauses = state.pauses ?? []
    }

    /// The cardio part a reading at `date` was taken in: the one come to last, of those going on then. Nil in a run with
    /// no cardio parts.
    func part(at date: Date) -> UUID? {
        let begun = windows.filter { $0.start <= date }
        let open = begun.filter { window in window.end.map { date <= $0.addingTimeInterval(Self.slack) } ?? true }
        return (open.isEmpty ? begun : open).max { $0.start < $1.start }?.id
    }

    /// Whether the step from a reading at `from` to the next, at `to`, counts: not over a pause, and from one part to
    /// another only when the second followed straight on (a lift between two cardio parts is no distance).
    func joins(_ from: Date, _ to: Date) -> Bool {
        let crossesPause = pauses.contains { $0.startedAt > from.addingTimeInterval(-Self.slack) && $0.startedAt < to }
        guard !crossesPause else { return false }
        return part(at: from) == part(at: to) || to.timeIntervalSince(from) <= RouteLineRules.maxGap
    }
}

/// What a guided run outdoors covered, in all and in each cardio part. Codable, so a run finished on the watch keeps it
/// with the run while it waits for the iPhone (watch plan step 10).
struct GuidedOutdoorSummary: Codable, Hashable {
    /// One cardio part's share.
    struct Part: Codable, Hashable {
        /// Metres covered in it.
        var metres: Double
        /// Metres climbed in it; nil when too few of its readings had a height.
        var climb: Double?
    }

    /// Metres covered.
    var metres: Double
    /// Metres climbed and gone down; both nil when fewer than half the readings had a height.
    var climb: Double?
    var descent: Double?
    /// Each cardio part's share, by `GuidedWorkoutRunState.Exercise.id`. Empty for a run with none.
    var parts: [UUID: Part]

    /// The readings of one part, or of the whole run, as they join.
    private struct Tally {
        var metres = 0.0
        /// Whether any step counted; a lone reading says nothing.
        var hasStep = false
        /// The heights of each joined stretch, in order.
        var stretches: [[Double?]] = []

        /// Adds a reading `metres` on from the one before, on the same stretch, or on a new one that starts at `from`.
        mutating func add(_ altitude: Double?, metres step: Double?, startingAt from: [Double?]?) {
            if let step {
                metres += step
                hasStep = true
            }
            if let from {
                stretches.append(from + [altitude])
            } else if stretches.isEmpty {
                stretches = [[altitude]]
            } else {
                stretches[stretches.count - 1].append(altitude)
            }
        }

        /// Metres up and down over every stretch; nil when fewer than half the readings had a height.
        var climb: (up: Double, down: Double)? {
            let all = stretches.joined()
            guard all.count(where: { $0?.isFinite == true }) * 2 >= all.count else { return nil }
            let climbs = stretches.compactMap(RouteClimb.measure)
            guard !climbs.isEmpty else { return nil }
            return climbs.reduce((up: 0, down: 0)) { (up: $0.up + $1.up, down: $0.down + $1.down) }
        }
    }

    /// What `points`, each kept at its entry in `kept`, add up to over the run `state`; nil for fewer than two readings
    /// that join, or when the two lists disagree. One pass over the points.
    static func make(points: [RoutePoint], kept: [RouteKept], state: GuidedWorkoutRunState) -> GuidedOutdoorSummary? {
        guard points.count >= 2, points.count == kept.count else { return nil }
        let path = GuidedOutdoorPath(state)
        var whole = Tally()
        var parts: [UUID: Tally] = [:]
        var before: UUID?
        for index in points.indices {
            let altitude = points[index].altitude
            let part = path.part(at: kept[index].at)
            let joined = index > 0 && path.joins(kept[index - 1].at, kept[index].at)
            let step = joined ? points[index - 1].point.distance(to: points[index].point) : nil
            whole.add(altitude, metres: step, startingAt: joined ? nil : [])
            if let part {
                // A step from one part into the next is the next one's, with the height it set off from.
                let start: [Double?]? = part == before && joined ? nil : (joined ? [points[index - 1].altitude] : [])
                parts[part, default: Tally()].add(altitude, metres: step, startingAt: start)
            }
            before = part
        }
        guard whole.hasStep else { return nil }
        let climb = whole.climb
        return GuidedOutdoorSummary(
            metres: whole.metres, climb: climb?.up, descent: climb?.down,
            parts: parts.filter(\.value.hasStep).mapValues { Part(metres: $0.metres, climb: $0.climb?.up) }
        )
    }

    /// `points` ready to save: a point without a height takes its nearest neighbour's on the line, since a saved line
    /// keeps heights only when every point has one; none keeps its height when fewer than half have one. Two passes.
    static func filledHeights(_ points: [RoutePoint]) -> [RoutePoint] {
        let heights = points.map { point in point.altitude.flatMap { $0.isFinite ? $0 : nil } }
        let known = heights.indices.filter { heights[$0] != nil }
        guard !known.isEmpty, known.count * 2 >= points.count else { return points.map { RoutePoint($0.point) } }
        var next = 0
        return points.indices.map { index in
            // The first known height at or after this point, and the last one before it.
            while next < known.count, known[next] < index { next += 1 }
            let after = next < known.count ? known[next] : nil
            let earlier = next > 0 ? known[next - 1] : nil
            let nearest: Int? = switch (earlier, after) {
            case let (earlier?, after?): index - earlier < after - index ? earlier : after
            default: after ?? earlier
            }
            return RoutePoint(points[index].point, altitude: nearest.flatMap { heights[$0] })
        }
    }
}

// MARK: - Distance as a person reads it

/// A distance outdoors as the runner shows it: one decimal, in miles where the iPhone reads miles, else kilometres
/// (`OutdoorWords` on the iPhone, the round line on the watch).
nonisolated enum OutdoorDistance {
    /// Metres in a mile (`WorkoutMeasurementEntry.kilometersPerMile`).
    static let metresPerMile = 1.609344 * 1_000

    /// `metres` in miles or kilometres.
    static func shown(metres: Double, imperial: Bool) -> Double {
        imperial ? metres / metresPerMile : metres / 1_000
    }

    /// One decimal, so the live number keeps its shape; two under a tenth, so a short way never reads as none.
    static func number(_ shown: Double) -> FloatingPointFormatStyle<Double> {
        .number.precision(.fractionLength(shown > 0 && shown < 0.095 ? 2 : 1))
    }

    /// "2.4 mi", or "3.9 km".
    static func text(metres: Double, imperial: Bool, locale: Locale) -> String {
        let value = shown(metres: max(metres, 0), imperial: imperial)
        return Measurement(value: value, unit: imperial ? UnitLength.miles : UnitLength.kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: number(value)).locale(locale))
    }

    /// "– km", or "– mi": the unit with no number yet, before the first good reading (watch plan step 10, pick C).
    static func finding(imperial: Bool) -> String {
        "– " + (imperial ? UnitLength.miles : UnitLength.kilometers).symbol
    }
}
