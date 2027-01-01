//
//  GuidedOutdoorRun.swift
//  Fernlet
//
//  A guided run, walk or ride outdoors, on the iPhone (watch plan step 6, 2026-12-19): the director that follows one
//  run. Whether a session can be done outdoors, when a run listens, which readings it keeps and what they add up to are
//  shared with the Apple Watch (`App/FernletWatch/GuidedOutdoorMeasure.swift`, step 10). The store's side (the claim on
//  location, the sealed files, the log) is `FernletStore+GuidedOutdoor.swift`.
//
//  Nothing here is a second tracker. The readings are `WorldLocationSource`'s, the line is a second
//  `WorldWalkRecorder`, and the saved line is the one `WorldRouteStore`. No place, distance or climb is ever put
//  in the run's app-group file: it only says that the person chose to be outdoors
//  (`GuidedWorkoutRunState.outdoorRaw`).
//  The workout's Live Activity shows the distance and the climb from this memory alone (`GuidedOutdoorCard.swift`).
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

    /// What it is on Where you've been's timeline.
    var outing: PlaceStop.Kind {
        switch self {
        case .run: .run
        case .walk: .walk
        case .ride: .ride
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
/// - **A run taken back from the Apple Watch** ("Continue on iPhone", watch plan step 10, G) is measured from the moment
///   this iPhone began on it (``measuresFrom(_:now:)``); the watch's part of the line is never used.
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
    /// The metres climbed so far that later readings can't take back (``WorldWalkRecorder/liveClimb``), for the workout
    /// card: nil until the heights can be trusted, and with no trace. It never goes down, and is never a descent.
    var climbed: Double? { tracedRunID == nil ? nil : recorder.liveClimb?.up }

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
            recorder.start(at: Self.measuresFrom(state, now: seams.now()), kind: activity == .run ? .run : .walk,
                           speedCap: activity.speedCap, keepsHeight: true)
        }
        tracedRunID = state.sessionID
        return true
    }

    /// When `state`'s line starts: the run's own start, or `now` for a run this iPhone took back from the watch partway
    /// ("Continue on iPhone", watch plan step 10, G), so its distance counts from there and nothing the watch covered
    /// is counted here.
    static func measuresFrom(_ state: GuidedWorkoutRunState, now: Date) -> Date {
        let takenBack = state.authority?.carrierRaw == GuidedWorkoutRunState.CarrierToken.phone
            && state.authority?.fencedThrough != nil
        return takenBack ? now : (state.startedAt ?? now)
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
