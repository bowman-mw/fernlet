import Foundation
import FernletDomainModel
import FernletFoundation
import WorldMapStore

/// Walks and runs on the World map (World build, branch `world-ui`; World app plan step 5b, runs since step 5c). The
/// quick start's Walk together (step 6b) and a saved run route again start and end one; this is everything between.
///
/// - **Start:** the recorder starts, and location keeps running for the walk (``WorldLocationSource``'s
///   walk mode: precise for this walk only, and in the background while it records).
/// - **End:** the walk is logged as a walking activity through ``addWorkout(_:)``, so it reaches Move,
///   the silly stats and Health exactly as a hand-logged walk does, with its duration, its distance and, since
///   2026-12-30 (hike Live Activity step 1), its climb and descent as a guided run outdoors has them.
///   When "Save new routes" is on (``WorldMapPreferences``) and no decoy is open, its line is sealed on
///   this iPhone under the workout's id (``WorldRouteStore``). The fog has already lifted along it, reading
///   by reading.
/// - **Delete:** removing the workout removes its line (`removeWorkout(id:date:)`).
/// - **Ends by itself** (owner 2026-11-30, ``WorldWalkEnd``): location turned off, a drive, a bike ride or a flight
///   under way, or ``WorldWalkRecorder/stillTime`` with nothing new on the line. The walk is logged up to its last
///   reading on foot (``endWorldWalkBySelf(_:notAfter:defaults:)``), and Home shows its note as for End.
/// - **Saved as it goes** (owner 2026-11-30): about once a minute the walk so far is sealed in the map's vault
///   (``walkCheckpointFile``, under the buffer key, since a walk goes on with the phone locked); never in a decoy.
///   A walk Fernlet closed on is logged from it at the next front edge (``restoreWorldWalkCheckpoint(defaults:)``),
///   ending at its last saved reading, with the note "Your walk was saved when Fernlet closed". Logging or dropping
///   a walk removes the file, and every wipe of the map's vault takes it too.
///
/// **Never beside a guided run outdoors** (watch plan step 6, 2026-12-19): while one records, no map walk starts, so
/// one outing is one workout.
///
/// **On the Lock Screen** (hike Live Activity step 4, 2026-12-31): ``walkCard`` starts, follows and ends with the walk,
/// in a decoy too, where it is the decoy's own.
///
/// A decoy session can walk, and the walk is logged as the decoy logs anything, but no line is kept and
/// no line is read (``worldRoute(for:)``).
extension FernletStore {
    /// Starts recording a walk (or, from a saved run route, a run) at `date`; a no-op while one is already
    /// running, or while a guided run outdoors records. Walk or run together passes `decidesByPace`: the pace logs it as a walk or a run.
    /// `cameAlong` is who came along (household step 4b): the pets' names ticked on the card; `walkedWith` whose walk this one
    /// joins (household step 4c). Never any in a decoy, and no offer item there either. The walk keeps each point's height
    /// (hike Live Activity step 1, 2026-12-30), for its live climb and the logged workout's.
    func startWorldWalk(at date: Date = Date(), kind: WorldWalkRecorder.Kind = .walk, decidesByPace: Bool = false,
                        cameAlong: [String] = [], walkedWith: [String] = []) {
        guard !worldWalk.isRecording, !guidedOutdoorRecorder.isRecording else { return }
        // A walk an earlier launch saved is logged first, so the new walk's checkpoint never writes over it.
        restoreWorldWalkCheckpoint()
        let decoy = duressSessionActive
        worldWalk.start(at: date, kind: kind, decidesByPace: decidesByPace, cameAlong: decoy ? [] : cameAlong,
                        walkedWith: decoy ? [] : walkedWith, walkItem: decoy ? nil : HouseholdWalkItem.make(),
                        keepsHeight: true)
        // Before location starts, so a walk that can't go on finds its card to take down.
        walkCard.start(worldWalk)
        worldLocation.startWalk()
        householdWalkStarted(at: date)
    }

    /// Ends the walk at `date`: logs it as a walking (or running) workout, puts it on Where you've been's
    /// timeline, and keeps its line when allowed. The logged workout, or nil when no walk was running.
    @discardableResult
    func finishWorldWalk(at date: Date = Date(), defaults: UserDefaults = .standard) -> Workout? {
        worldLocation.stopWalk()
        guard let walk = worldWalk.finish(at: date) else { return nil }
        walkCard.finish(walk)
        householdWalkEnded(walk.walkItem)
        removeWorldWalkCheckpoint()
        return logWorldWalk(walk, defaults: defaults)
    }

    /// Drops the walk recording now, if any, logging nothing: its card (a "Walk done" one too), its hold on location and
    /// its sealed file go. For a decoy opening or closing, and for Delete everything.
    func dropWorldWalk() {
        walkCard.remove()
        guard worldWalk.isRecording else { return }
        worldWalk.cancel()
        worldLocation.stopWalk()
        removeWorldWalkCheckpoint()
    }

    /// Hands a reading to the walk recording now, and seals the walk so far when a checkpoint is due.
    func recordWorldWalk(_ fix: WorldFix) {
        guard worldWalk.isRecording else { return }
        worldWalk.record(fix)
        walkCard.update(worldWalk)
        checkpointWorldWalk(at: fix.at)
    }

    /// The sealed file a walk in progress is kept in (owner 2026-11-30): the walk lines' purpose and the buffer key,
    /// bound to its own context, as the ride in progress is (`worn-trip-ride.bin`).
    static let walkCheckpointFile = WorldMapVault.File(name: "walk-checkpoint.bin",
                                                       purpose: WorldMapVault.File.wornTripRide.purpose,
                                                       role: .buffer, context: Data("walk:checkpoint".utf8))
    /// How often a walk in progress is sealed, at most, in seconds.
    static let walkCheckpointInterval: TimeInterval = 60

    /// Seals the walk so far when ``walkCheckpointInterval`` has passed since the last time (at once the first time);
    /// never in a decoy. A write the phone refuses now is tried again with the next reading.
    func checkpointWorldWalk(at date: Date) {
        guard !duressSessionActive, let checkpoint = worldWalk.checkpoint() else { return }
        if let last = worldWalk.checkpointedAt, date.timeIntervalSince(last) < Self.walkCheckpointInterval { return }
        do {
            try worldMapVault.write(PropertyListEncoder().encode(checkpoint), to: Self.walkCheckpointFile)
            worldWalk.checkpointedAt = date
        } catch {
            FernletAuditLog.log("worldMap.walk.checkpointDeferred")
        }
    }

    /// Removes the walk in progress' sealed file (the walk was logged or dropped).
    func removeWorldWalkCheckpoint() {
        if !worldMapVault.remove(Self.walkCheckpointFile) { FernletAuditLog.log("worldMap.walk.checkpointNotRemoved") }
    }

    /// A walk an earlier launch saved and never logged (Fernlet closed on it): logged as a walk ending at its last saved
    /// reading, and put on Home's note ("Your walk was saved when Fernlet closed"). Nothing while a walk records (the
    /// file is that walk's) or in a decoy; a file the locked phone can't open yet waits for the next front edge, and one
    /// that can't be read, or holds too little to log, is removed.
    func restoreWorldWalkCheckpoint(defaults: UserDefaults = .standard) {
        guard !duressSessionActive, !worldWalk.isRecording else { return }
        let data: Data?
        do {
            data = try worldMapVault.read(Self.walkCheckpointFile)
        } catch {
            if !WorldMapVault.isTryAgainLater(error) { removeWorldWalkCheckpoint() }
            return
        }
        guard let data else { return }
        removeWorldWalkCheckpoint()
        let checkpoint: WorldWalkRecorder.Checkpoint
        do {
            checkpoint = try PropertyListDecoder().decode(WorldWalkRecorder.Checkpoint.self, from: data)
        } catch {
            FernletAuditLog.log("worldMap.walk.checkpointUnreadable")
            return
        }
        guard let walk = WorldWalkRecorder.walk(from: checkpoint) else {
            // Nothing to log, but a walk offered to the household is still closed (household step 4c).
            householdWalkEnded(checkpoint.walkItem)
            return
        }
        householdWalkEnded(walk.walkItem)
        var logged = noteWorldWalk(walk, defaults: defaults)
        logged.wasSaved = true
        worldWalkEndedBySelf = logged
    }

    /// The walk ended by itself (``WorldWalkEnd``; the location source tells): logged up to its last reading on foot,
    /// none kept after `notAfter`, and put on Home's note. A walk with fewer than two points left is dropped.
    func endWorldWalkBySelf(_ end: WorldWalkEnd, notAfter: Date?, defaults: UserDefaults = .standard) {
        worldLocation.stopWalk()
        let item = worldWalk.walkItem
        let walk = worldWalk.finish(notAfter: notAfter)
        walkCard.finish(walk)
        householdWalkEnded(item)
        removeWorldWalkCheckpoint()
        guard let walk else { return }
        worldWalkEndedBySelf = noteWorldWalk(walk, defaults: defaults)
    }

    /// Logs `walk` (in a decoy, keeps nothing and saves no fog) and returns its note's values.
    func noteWorldWalk(_ walk: WorldWalkRecorder.Walk, defaults: UserDefaults) -> WorldLoggedWalk {
        guard !duressSessionActive else {
            return WorldLoggedWalk(id: UUID(), dayKey: todayKey, metres: walk.metres, minutes: walk.minutes, isKept: false,
                                   kind: walk.kind)
        }
        let workout = logWorldWalk(walk, defaults: defaults)
        // What it was logged as: Walk or run together's pace decides only as it ends.
        let kind: WorldWalkRecorder.Kind = workout.activityType == .running ? .run : .walk
        worldFog.flush()
        return WorldLoggedWalk(id: workout.id, dayKey: FernletDate.dayKey(for: workout.completedAt),
                               metres: (workout.distanceMiles ?? 0) * 1_609.344, minutes: workout.duration ?? 1, isKept: true,
                               kind: kind, cameAlong: workout.cameAlong ?? [], walkedWith: workout.walkedWith ?? [])
    }

    /// Logs a finished walk as a walking (or running) workout, puts it on Where you've been's timeline, and keeps
    /// its line when allowed; the logged workout.
    private func logWorldWalk(_ walk: WorldWalkRecorder.Walk, defaults: UserDefaults) -> Workout {
        let workout = Self.walkWorkout(walk)
        addWorkout(workout, date: FernletDate.dayKey(for: walk.ended))
        worldPlaces.recordOuting(walk.kind == .run ? .run : .walk, at: walk.started, metres: walk.metres, workoutID: workout.id)
        guard WorldMapPreferences.saveNewRoutes(in: defaults), !duressSessionActive, walk.points.count >= 2 else {
            return workout
        }
        do {
            // As a guided run's line: a point without a height takes its neighbour's, since a line keeps all or none.
            try worldRoutes.save(GuidedOutdoorSummary.filledHeights(walk.points), for: workout.id)
            workoutRoutesChanged()
        } catch {
            // The workout is logged either way; a line that could not be sealed (the phone locked at the
            // wrong moment) is simply not kept.
            FernletAuditLog.log("worldMap.route.saveFailed")
        }
        return workout
    }

    /// The saved line of workout `id`, or a guided run's that still waits to be saved; nil when it has none, it cannot be
    /// read now, or a decoy is open.
    func worldRoute(for id: UUID) -> [RoutePoint]? {
        guard !duressSessionActive else { return nil }
        do {
            return try worldRoutes.route(for: id) ?? waitingGuidedLine(for: id)?.points
        } catch {
            return nil
        }
    }

    /// A finished walk as Move logs a walk: a light walking activity under the activity's frozen default
    /// name (drawn in the person's language), with its minutes and its distance in miles, ending when it
    /// ended, who came along (household step 4b) and who walked together (step 4c), which change none of that. Its
    /// climb and descent are set as a guided run's are (`measuringOutdoors`): the metres as measured, both nil when too
    /// few points had a height.
    static func walkWorkout(_ walk: WorldWalkRecorder.Walk) -> Workout {
        let activity: WorkoutActivityType = walk.kind == .run ? .running : .walking
        var workout = Workout(name: activity.defaultName, type: .cardio, mode: .activity, activityType: activity,
                       exercises: "", rpe: nil, notes: "", duration: walk.minutes, distanceMiles: walk.metres / 1_609.344,
                       intensity: walk.kind == .run ? .moderate : .light, completedAt: walk.ended, loggedAt: walk.ended,
                       cameAlong: walk.cameAlong, walkedWith: walk.walkedWith)
        let climb = walk.climb
        workout.elevationGainMeters = climb?.up
        workout.elevationLossMeters = climb?.down
        return workout
    }
}
