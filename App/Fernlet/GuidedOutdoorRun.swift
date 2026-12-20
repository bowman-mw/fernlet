//
//  GuidedOutdoorRun.swift
//  Fernlet
//
//  A guided run, walk or ride outdoors, on the iPhone (watch plan step 6, 2026-12-19): whether a session can be
//  done outdoors, when the phone listens and which readings it keeps, what the readings add up to, and the
//  director that follows one run. The store's side (the claim on location, the sealed files, the log) is
//  `FernletStore+GuidedOutdoor.swift`.
//
//  Nothing here is a second tracker. The readings are `WorldLocationSource`'s, the line is a second
//  `WorldWalkRecorder`, and the saved line is the one `WorldRouteStore`. No place, distance or climb is ever put
//  in the run's app-group file: it only says that the person chose to be outdoors
//  (`GuidedWorkoutRunState.outdoorRaw`).
//

import FernletDomainModel
import FernletFoundation
import Foundation
import UIKit
import WorldMapStore

nonisolated extension GuidedOutdoorActivity {
    /// What a cardio session done this way logs as.
    var activityType: WorkoutActivityType {
        switch self {
        case .run: .running
        case .walk: .walking
        case .ride: .cycling
        }
    }

    /// The fastest a reading may be and still join the line, in metres a second: a car's for a run or a walk
    /// (as the map's walks), about 80 km/h for a ride.
    var speedCap: Double {
        switch self {
        case .run, .walk: WorldWalkRecorder.maxSpeed
        case .ride: 22
        }
    }

    /// What it is on Where you've been's timeline.
    var outing: PlaceStop.Kind {
        switch self {
        case .run: .run
        case .walk: .walk
        case .ride: .ride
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

// MARK: - The gate

/// When a guided run outdoors listens, and which readings it keeps. Pure over the run's state.
enum GuidedOutdoorGate {
    /// Whether the whole run is measured rather than its cardio parts: it has none ("Running", marked done at the end).
    static func measuresWholeRun(_ state: GuidedWorkoutRunState) -> Bool {
        !state.exercises.contains { $0.segment != nil }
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
        return part(at: from) == part(at: to) || to.timeIntervalSince(from) <= WorldWalkRecorder.maxGap
    }
}

/// What a guided run outdoors covered, in all and in each cardio part.
struct GuidedOutdoorSummary: Equatable {
    /// One cardio part's share.
    struct Part: Equatable {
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
    static func make(
        points: [RoutePoint], kept: [WorldWalkRecorder.Kept], state: GuidedWorkoutRunState
    ) -> GuidedOutdoorSummary? {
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

/// What the runner can say about a guided run outdoors, on a part that is measured.
enum GuidedOutdoorProgress: Equatable {
    /// No reading good enough yet.
    case finding
    /// Precise Location is off for Fernlet, so no reading will be.
    case notPrecise
    /// The metres covered so far in the whole run.
    case metres(Double)
}

/// A finished guided run's readings, taken from the director once.
struct GuidedOutdoorTrace {
    /// The line, with each point's own height when it had one.
    let points: [RoutePoint]
    /// When each point was kept.
    let kept: [WorldWalkRecorder.Kept]
}

// MARK: - The director

/// Follows one guided run outdoors: claims location for it, hands the good readings to its recorder, keeps the metres
/// the runner shows, and seals the line so far about once a minute.
///
/// - **The claim** runs from the run's start, with the app in front, to the end of its last cardio part
///   (``GuidedOutdoorGate/wantsClaim(_:)``). A pause keeps it. With nothing new on the line, and no move of the run, for
///   ``WorldWalkRecorder/stillTime`` it is given back, and taken again when the run next changes with the app in front.
/// - **The trace** belongs to one run. A natural finish leaves it for the log to take (``take(for:)``); a run given up,
///   wiped or replaced, and a decoy opening or closing, drop it with its sealed copy.
/// - **A decoy** measures a run started in it, and seals nothing.
@MainActor
@Observable
final class GuidedOutdoorDirector {
    /// What the director asks of the store.
    struct Seams {
        /// Takes the guided run's claim on location updates, and gives it back.
        var claim: @MainActor () -> Void
        var release: @MainActor () -> Void
        var holdsClaim: @MainActor () -> Bool
        /// Whether the app is in front: only there may background location begin.
        var isAppActive: @MainActor () -> Bool = { UIApplication.shared.applicationState == .active }
        var now: @MainActor () -> Date = { Date() }
        var isDecoy: @MainActor () -> Bool
        /// The sealed line so far, bound to the run with this id: read (nil when there is none), written, and removed.
        var readCheckpoint: @MainActor (UUID) throws -> Data?
        var writeCheckpoint: @MainActor (Data, UUID) throws -> Void
        var removeCheckpoint: @MainActor () -> Void
    }

    /// What became of reading the sealed line so far.
    private enum Saved {
        case found(WorldWalkRecorder.Checkpoint)
        case none
        /// The phone can't open it yet; it must not be written over.
        case later
    }

    /// How often the line so far is sealed, at most, in seconds.
    static let checkpointInterval: TimeInterval = 60
    /// How often a held claim is checked for standing still, in seconds, and how many times at most (a day).
    private static let idleInterval: TimeInterval = 60
    private static let maxIdleChecks = 24 * 60

    /// The metres covered so far; nil before the first good reading. The same sum as ``GuidedOutdoorSummary``'s.
    private(set) var metres: Double?
    /// The run whose line is being recorded, or waits for its finish to be logged.
    private(set) var tracedRunID: UUID?

    @ObservationIgnored private let recorder: WorldWalkRecorder
    @ObservationIgnored private let seams: Seams
    /// The run a decoy opened or closed on: never started again, which would log part of it as the whole.
    @ObservationIgnored private var refusedRunID: UUID?
    /// When the run last changed.
    @ObservationIgnored private var changedAt: Date?
    /// Gives the claim back after standing still.
    @ObservationIgnored private var idleTask: Task<Void, Never>?

    /// A director recording into `recorder`.
    init(recorder: WorldWalkRecorder, seams: Seams) {
        self.recorder = recorder
        self.seams = seams
    }

    /// The idle check ends with the director (the memory wall's ML1).
    isolated deinit {
        idleTask?.cancel()
    }

    // MARK: The run

    /// The run changed, or went away. Nothing happens for a run indoors.
    func runChanged(to state: GuidedWorkoutRunState?) {
        guard let state else { return drop() }
        guard let activity = state.outdoor, !state.isDone || state.completedNaturally else {
            if tracedRunID != nil { drop() }
            return
        }
        if let tracedRunID, tracedRunID != state.sessionID { drop() }
        guard refusedRunID != state.sessionID else { return }
        refusedRunID = nil
        guard GuidedOutdoorGate.wantsClaim(state) else {
            rest(sealing: !state.isDone)
            return
        }
        guard begin(state, as: activity) else { return }
        changedAt = seams.now()
        guard seams.isAppActive() else { return }
        if !seams.holdsClaim() { seams.claim() }
        startIdleChecks()
    }

    /// Records `state`'s line from here, or goes on from its sealed copy. Whether it records.
    private func begin(_ state: GuidedWorkoutRunState, as activity: GuidedOutdoorActivity) -> Bool {
        guard tracedRunID != state.sessionID else { return true }
        recorder.cancel()
        metres = nil
        switch saved(for: state.sessionID) {
        case .later:
            return false
        case .found(let checkpoint):
            if recorder.resume(from: checkpoint) {
                recorder.checkpointedAt = checkpoint.kept.last?.at
                metres = GuidedOutdoorSummary.make(points: recorder.points, kept: recorder.kept, state: state)?.metres ?? 0
            }
        case .none:
            break
        }
        if !recorder.isRecording {
            recorder.start(at: state.startedAt ?? seams.now(), kind: activity == .run ? .run : .walk,
                           speedCap: activity.speedCap, keepsHeight: true)
        }
        tracedRunID = state.sessionID
        return true
    }

    /// The run needs no more readings, or none for now: the claim goes back and the line stays.
    private func rest(sealing: Bool) {
        guard tracedRunID != nil else { return }
        stopIdleChecks()
        seams.release()
        if sealing { seal(at: seams.now()) }
    }

    // MARK: Readings

    /// Adds a reading to `state`'s line when it counts, and seals the line so far when that is due.
    func record(_ fix: WorldFix, in state: GuidedWorkoutRunState?) {
        guard recorder.isRecording, let state, state.sessionID == tracedRunID,
              GuidedOutdoorGate.keepsReading(state, at: fix.at) else { return }
        let count = recorder.points.count
        let broken = recorder.kept.last.map { GuidedOutdoorGate.pausedBetween($0.at, and: fix.at, in: state) } ?? false
        recorder.record(fix, afterBreak: broken)
        guard recorder.points.count > count else { return }
        metres = (metres ?? 0) + lastStep(in: state)
        if let last = recorder.checkpointedAt, fix.at.timeIntervalSince(last) < Self.checkpointInterval { return }
        seal(at: fix.at)
    }

    /// The metres the newest point added, by ``GuidedOutdoorPath``'s rule.
    private func lastStep(in state: GuidedWorkoutRunState) -> Double {
        let points = recorder.points.suffix(2), kept = recorder.kept.suffix(2)
        guard points.count == 2, let from = points.first, let to = points.last, let left = kept.first, let came = kept.last,
              GuidedOutdoorPath(state).joins(left.at, came.at) else { return 0 }
        return from.point.distance(to: to.point)
    }

    /// Fernlet lost its permission while the run held its claim: the line so far is sealed and waits.
    func locationLost() {
        stopIdleChecks()
        seal(at: seams.now())
    }

    // MARK: The finish

    /// The finished run's line, once: from memory, else from its sealed copy (a finish on the Lock Screen that
    /// Fernlet was launched for). Nil with fewer than two points. The trace and its copy are gone afterwards.
    func take(for state: GuidedWorkoutRunState) -> GuidedOutdoorTrace? {
        defer { drop() }
        guard state.outdoor != nil, refusedRunID != state.sessionID else { return nil }
        if tracedRunID == state.sessionID {
            guard recorder.points.count >= 2 else { return nil }
            return GuidedOutdoorTrace(points: recorder.points, kept: recorder.kept)
        }
        guard tracedRunID == nil, case .found(let checkpoint) = saved(for: state.sessionID),
              let points = WorldWalkRecorder.line(of: checkpoint) else { return nil }
        return GuidedOutdoorTrace(points: points, kept: checkpoint.kept)
    }

    /// Drops the trace, its sealed copy and the claim.
    func drop() {
        stopIdleChecks()
        seams.release()
        recorder.cancel()
        tracedRunID = nil
        metres = nil
        changedAt = nil
        seams.removeCheckpoint()
    }

    /// A decoy opened or closed: neither side keeps the other's line, and the run going on, `state`, is not started
    /// again partway.
    func decoyChanged(during state: GuidedWorkoutRunState?) {
        drop()
        refusedRunID = state?.outdoor == nil ? nil : state?.sessionID
    }

    // MARK: The sealed copy

    /// Reads the sealed line of the run `id`; never in a decoy. One that can't ever be read counts as none.
    private func saved(for id: UUID) -> Saved {
        guard !seams.isDecoy() else { return .none }
        do {
            guard let data = try seams.readCheckpoint(id) else { return .none }
            return .found(try PropertyListDecoder().decode(WorldWalkRecorder.Checkpoint.self, from: data))
        } catch {
            return WorldMapVault.isTryAgainLater(error) ? .later : .none
        }
    }

    /// Seals the line so far; never in a decoy, nor with fewer than two points. A write the phone refuses is tried
    /// again with the next point.
    private func seal(at date: Date) {
        guard !seams.isDecoy(), let tracedRunID, recorder.points.count >= 2,
              let checkpoint = recorder.checkpoint() else { return }
        do {
            try seams.writeCheckpoint(PropertyListEncoder().encode(checkpoint), tracedRunID)
            recorder.checkpointedAt = date
        } catch {
            FernletAuditLog.log("workout.outdoor.checkpointDeferred")
        }
    }

    // MARK: Standing still

    /// Checks the held claim once a minute until it goes.
    private func startIdleChecks() {
        guard idleTask == nil else { return }
        idleTask = Task { [weak self] in
            for _ in 0..<Self.maxIdleChecks {
                do {
                    try await Task.sleep(for: .seconds(Self.idleInterval))
                } catch {
                    return
                }
                guard let self, !self.releaseIfIdle(at: self.seams.now()) else { return }
            }
            self?.rest(sealing: true)
        }
    }

    private func stopIdleChecks() {
        idleTask?.cancel()
        idleTask = nil
    }

    /// Gives the claim back when neither the line nor the run has moved for ``WorldWalkRecorder/stillTime`` at `now`.
    /// Whether it did. Internal so tests can check.
    @discardableResult
    func releaseIfIdle(at now: Date) -> Bool {
        guard tracedRunID != nil else { return true }
        let moved = [recorder.lastMovedAt, changedAt].compactMap { $0 }.max()
        guard let moved, now.timeIntervalSince(moved) >= WorldWalkRecorder.stillTime else { return false }
        rest(sealing: true)
        return true
    }
}
