//
//  FernletStore+GuidedOutdoor.swift
//  Fernlet
//
//  The store's side of a guided run, walk or ride outdoors (watch plan step 6, 2026-12-19): what the runner's
//  screens ask and set, the claim on location, the sealed files, and what a finished run leaves in its log.
//  The rules are in `GuidedOutdoorRun.swift`.
//

import FernletDomainModel
import FernletFoundation
import Foundation
import UIKit
import WorldMapStore

/// What a finished guided run outdoors covered, between the log's marks and its saved line.
struct GuidedOutdoorFinish {
    /// Its readings; nil for a run the Apple Watch measured, whose line comes as a file of its own (watch plan step 10).
    let trace: GuidedOutdoorTrace?
    /// What they add up to.
    let summary: GuidedOutdoorSummary
}

/// A finished run's line that could not be sealed for good because the phone was locked: kept under the buffer key,
/// with the day its workout is filed on, until Fernlet is next in front.
struct GuidedOutdoorWaitingLine: Codable {
    /// The day the workout is filed on.
    let dayKey: String
    /// The line, as `WorldRouteCodec` writes it.
    let line: Data
}

extension FernletStore {

    // MARK: The screens' side

    /// Whether the Ready screen asks about outdoors for `session` (``GuidedOutdoorChoice/isOffered(for:planActivity:)``).
    func offersGuidedOutdoor(for session: WorkoutProgram.SessionSuggestion) -> Bool {
        GuidedOutdoorChoice.isOffered(for: session, planActivity: plannedRunLink(for: session)?.activity)
    }

    /// The choice to offer first for `session`; nil when its words say nothing.
    func suggestedGuidedOutdoor(for session: WorkoutProgram.SessionSuggestion) -> GuidedOutdoorActivity? {
        GuidedOutdoorChoice.suggested(for: session, planActivity: plannedRunLink(for: session)?.activity)
    }

    /// What the runner can say about the distance now. Nil when the run isn't outdoors, Fernlet has no location
    /// permission, or the run is not on a part that is measured. It stands still while the run is paused. Reading it
    /// never starts location.
    var guidedOutdoorProgress: GuidedOutdoorProgress? { guidedOutdoorProgress(for: guidedRunState) }

    /// ``guidedOutdoorProgress`` as it is for `run`: the live run, or the one a Lock Screen button just moved it to.
    func guidedOutdoorProgress(for run: GuidedWorkoutRunState?) -> GuidedOutdoorProgress? {
        guard let run, GuidedOutdoorGate.isOnMeasuredPart(run), guidedOutdoor.tracedRunID == run.sessionID,
              let location = worldLocationIfStarted,
              location.permission == .whileUsing || location.permission == .always else { return nil }
        guard location.isPrecise else { return .notPrecise }
        return guidedOutdoor.metres.map(GuidedOutdoorProgress.metres) ?? .finding
    }

    /// Whether a guided run holds location updates now. Reading it never starts location.
    var holdsGuidedOutdoorLocation: Bool {
        worldLocationIfStarted?.walkHolders.contains(.guided) == true
    }

    /// Whether workout `id` has a line on this iPhone, saved or still waiting to be. Never in a decoy. A view that reads
    /// it reads it again when a line is saved or deleted. Every workout row asks as it draws, so the vault is read for
    /// the first only (``workoutRouteIDs``).
    func hasWorkoutRoute(_ id: UUID) -> Bool {
        // Registers the view that asks, whichever way it is answered.
        _ = workoutRouteRevision
        guard !duressSessionActive else { return false }
        if let workoutRouteIDs { return workoutRouteIDs.contains(id) }
        do {
            let ids = try worldRoutes.workoutIDs().union(waitingGuidedLineIDs())
            workoutRouteIDs = ids
            return ids.contains(id)
        } catch {
            // Not kept: a vault that can't be read now hasn't said that there are none.
            FernletAuditLog.log("worldMap.routes.listDeferred")
            return false
        }
    }

    /// A line was saved, moved or deleted, or the vault was cleared, or a decoy opened or closed: the kept ids are read
    /// again at the next ask, and the views that asked ask again.
    func workoutRoutesChanged() {
        workoutRouteIDs = nil
        workoutRouteRevision += 1
    }

    /// Deletes the lines of `ids`, saved or waiting. Whether all are gone. Never called in a decoy.
    @discardableResult
    func removeWorkoutLines(_ ids: [UUID]) -> Bool {
        guard !ids.isEmpty else { return true }
        var gone = true
        for id in ids {
            let waitingGone = removeWaitingGuidedLine(for: id)
            if !worldRoutes.delete(for: id) || !waitingGone { gone = false }
        }
        workoutRoutesChanged()
        return gone
    }

    /// Deletes the line of workout `id`, saved or waiting; the workout keeps its distance and climb. Nothing in a
    /// decoy. Whether it is gone.
    func deleteWorkoutRoute(_ id: UUID) -> Bool {
        guard !duressSessionActive else { return false }
        return removeWorkoutLines([id])
    }

    // MARK: Start

    /// Puts the person's choice on a run about to start, when `session` can be done outdoors. A map walk still
    /// recording ends and is logged first, so one outing is never two workouts.
    func chooseGuidedOutdoor(_ choice: GuidedOutdoorActivity?, for session: WorkoutProgram.SessionSuggestion,
                             on state: inout GuidedWorkoutRunState) {
        guard let choice, offersGuidedOutdoor(for: session) else { return }
        state.outdoorRaw = choice.rawValue
        guard worldWalk.isRecording else { return }
        // The workout has its own card, so the walk's goes at once, with no "Walk done".
        walkCard.remove()
        finishWorldWalk()
    }

    // MARK: The director's seams

    /// The sealed file a guided run's line so far is kept in, bound to the run: the map walk's purpose and the buffer
    /// key, since a run goes on with the phone locked.
    static func guidedOutdoorCheckpointFile(for sessionID: UUID) -> WorldMapVault.File {
        WorldMapVault.File(name: "guided-outdoor-checkpoint.bin", purpose: WorldMapVault.File.wornTripRide.purpose,
                           role: .buffer, context: Data("guided-outdoor:checkpoint:\(sessionID.uuidString)".utf8))
    }

    /// What ``guidedOutdoor`` asks of this store.
    func guidedOutdoorSeams() -> GuidedOutdoorDirector.Seams {
        GuidedOutdoorDirector.Seams(
            claim: { [weak self] in self?.worldLocation.startWalk(for: .guided) },
            release: { [weak self] in self?.releaseGuidedOutdoorLocation() },
            holdsClaim: { [weak self] in self?.holdsGuidedOutdoorLocation ?? false },
            isDecoy: { [weak self] in self?.duressSessionActive ?? true },
            readCheckpoint: { [weak self] id in try self?.worldMapVault.read(Self.guidedOutdoorCheckpointFile(for: id)) },
            writeCheckpoint: { [weak self] data, id in
                try self?.worldMapVault.write(data, to: Self.guidedOutdoorCheckpointFile(for: id))
            },
            removeCheckpoint: { [weak self] in
                // Removed by its name alone, whichever run it was bound to.
                guard let vault = self?.worldMapVault else { return }
                if !vault.remove(Self.guidedOutdoorCheckpointFile(for: UUID())) {
                    FernletAuditLog.log("workout.outdoor.checkpointNotRemoved")
                }
            }
        )
    }

    /// Gives the guided run's claim back, if location was ever started. With the app in front the map's own updates go
    /// on, as Home keeps them.
    private func releaseGuidedOutdoorLocation() {
        guard let location = worldLocationIfStarted else { return }
        let held = holdsGuidedOutdoorLocation
        location.stopWalk(for: .guided)
        if held, UIApplication.shared.applicationState == .active { location.startForeground() }
    }

    // MARK: The finish

    /// Takes the finished run's readings, once, and what they add up to; nil for a run indoors or with nothing
    /// measured. Both finish paths call it just before they log. A run the watch carried is never asked about: taking
    /// drops whatever is being recorded, which then belongs to another run. Its finish is what the watch measured,
    /// `watchSummary` (step 10), with no readings.
    func takeGuidedOutdoor(for state: GuidedWorkoutRunState, watchSummary: GuidedOutdoorSummary? = nil) -> GuidedOutdoorFinish? {
        guard !state.isCarriedByWatch else {
            return watchSummary?.checked(for: state).map { GuidedOutdoorFinish(trace: nil, summary: $0) }
        }
        guard let trace = guidedOutdoor.take(for: state),
              let summary = GuidedOutdoorSummary.make(points: trace.points, kept: trace.kept, state: state) else { return nil }
        return GuidedOutdoorFinish(trace: trace, summary: summary)
    }

    /// `workout`, the log of the finished run `state`, as what the person did outdoors: the activity they chose (a
    /// cardio session only; a planned hike stays a hike), and the distance, climb and each cardio part's share as
    /// measured, in place of a distance its plan aimed for.
    func measuringOutdoors(_ workout: Workout, from state: GuidedWorkoutRunState, outdoors: GuidedOutdoorFinish?) -> Workout {
        guard let activity = state.outdoor else { return workout }
        var workout = workout
        let isSport = SessionKind(rawValue: state.sessionKindRaw) == .sport
        if workout.mode == .activity, !isSport, workout.activityType.flatMap(GuidedOutdoorChoice.activity(for:)) != activity {
            workout.activityType = activity.activityType
        }
        guard let summary = outdoors?.summary else { return workout }
        // Apple Health takes a distance by the workout's activity, and a lift or a sport's is walking and running: a ride
        // inside one keeps its distance on its cardio part only.
        if activity != .ride || workout.activityType == .cycling {
            workout.distanceMiles = summary.metres / 1_609.344
        }
        workout.elevationGainMeters = summary.climb
        workout.elevationLossMeters = summary.descent
        workout.cardioPartResults = GuidedRunTimedLog.cardioParts(of: state, measured: summary.parts)
        return workout
    }

    /// Puts a logged run outdoors on Where you've been's timeline and keeps its line when "Save new routes" is on, as a
    /// map walk's. Nothing in a decoy. A run the watch measured goes on the timeline from its distance, whatever the
    /// setting says (step 10, H); its line comes on its own (`FernletStore+WatchRoute.swift`).
    func keepGuidedOutdoor(_ outdoors: GuidedOutdoorFinish?, of workout: Workout, from state: GuidedWorkoutRunState,
                           defaults: UserDefaults = .standard) {
        guard let outdoors, let activity = state.outdoor, !duressSessionActive else { return }
        let started = outdoors.trace?.kept.first?.at ?? state.startedAt ?? workout.completedAt
        worldPlaces.recordOuting(activity.outing, at: started, metres: outdoors.summary.metres, workoutID: workout.id)
        guard let trace = outdoors.trace, WorldMapPreferences.saveNewRoutes(in: defaults) else { return }
        defer { workoutRoutesChanged() }
        let line = GuidedOutdoorSummary.filledHeights(trace.points)
        do {
            try worldRoutes.save(line, for: workout.id)
        } catch {
            keepWaitingGuidedLine(line, for: workout.id, dayKey: state.committedDayKey)
        }
    }

    // MARK: A line waiting for the phone to be unlocked

    /// How a waiting line's file name starts (its workout's id follows). Not `route-`, which counts saved lines.
    private static let waitingLinePrefix = "guided-line-"
    /// The most waiting lines moved at one front edge.
    private static let maxWaitingLines = 64
    /// How long a waiting line whose workout isn't found waits on: a day that couldn't be read looks like an empty one.
    private static let maxWaitingDays = 7

    /// The sealed file workout `id`'s line waits in, bound to that workout.
    static func waitingGuidedLineFile(for id: UUID) -> WorldMapVault.File {
        WorldMapVault.File(name: "\(waitingLinePrefix)\(id.uuidString).bin", purpose: WorldMapVault.File.wornTripRide.purpose,
                           role: .buffer, context: Data("guided-outdoor:line:\(id.uuidString)".utf8))
    }

    /// Keeps `line` under the buffer key until it can be saved: the phone was locked when the run finished, or a line
    /// from the watch came before its workout.
    func keepWaitingGuidedLine(_ line: [RoutePoint], for id: UUID, dayKey: String) {
        let waiting = GuidedOutdoorWaitingLine(dayKey: dayKey, line: WorldRouteCodec.encode(line))
        do {
            try worldMapVault.write(PropertyListEncoder().encode(waiting), to: Self.waitingGuidedLineFile(for: id))
        } catch {
            // The workout is logged either way; its line is simply not kept.
            FernletAuditLog.log("workout.outdoor.lineNotKept")
        }
    }

    /// Removes workout `id`'s waiting line. Whether none is left.
    @discardableResult
    func removeWaitingGuidedLine(for id: UUID) -> Bool {
        worldMapVault.remove(Self.waitingGuidedLineFile(for: id))
    }

    /// The workouts whose line waits.
    private func waitingGuidedLineIDs() throws -> [UUID] {
        let names = try worldMapVault.fileNames(withPrefix: Self.waitingLinePrefix, limit: Self.maxWaitingLines)
        return names.compactMap { name in
            UUID(uuidString: String(name.dropFirst(Self.waitingLinePrefix.count).dropLast(".bin".count)))
        }
    }

    /// Workout `id`'s waiting line and the day its workout is filed on; nil when none waits. Throws when the phone can't
    /// open it now, or when its bytes are bad.
    func waitingGuidedLine(for id: UUID) throws -> (dayKey: String, points: [RoutePoint])? {
        guard let data = try worldMapVault.read(Self.waitingGuidedLineFile(for: id)) else { return nil }
        let waiting = try PropertyListDecoder().decode(GuidedOutdoorWaitingLine.self, from: data)
        guard let points = WorldRouteCodec.decode(waiting.line) else { throw WorldMapVault.VaultError.unopenable }
        return (waiting.dayKey, points)
    }

    /// Fernlet is in front: saves each waiting line whose workout is still in the log, and removes the others after a
    /// week. Nothing in a decoy; one the phone can't open or save yet waits on.
    func moveWaitingGuidedLines() {
        guard !duressSessionActive else { return }
        // Asked while the vault couldn't be read: the views ask again, now that it may be.
        if workoutRouteIDs == nil { workoutRoutesChanged() }
        let waiting: [UUID]
        do {
            waiting = try waitingGuidedLineIDs()
        } catch {
            FernletAuditLog.log("worldMap.routes.listDeferred")
            return
        }
        for id in waiting {
            do {
                try moveWaitingGuidedLine(for: id)
            } catch {
                if !WorldMapVault.isTryAgainLater(error) { removeWaitingGuidedLine(for: id) }
            }
        }
        if !waiting.isEmpty { workoutRoutesChanged() }
    }

    /// Saves workout `id`'s waiting line and removes its file, or only removes it when the workout has been gone for a week.
    private func moveWaitingGuidedLine(for id: UUID) throws {
        guard let waiting = try waitingGuidedLine(for: id) else { return }
        if loadDay(for: waiting.dayKey).workouts.contains(where: { $0.id == id }) {
            try worldRoutes.save(waiting.points, for: id)
        } else if Self.waitsOn(dayKey: waiting.dayKey, now: Date()) {
            return
        }
        removeWaitingGuidedLine(for: id)
    }

    /// Whether a line filed on `dayKey`, whose workout isn't found, waits on at `now`: for ``maxWaitingDays``. Removing the
    /// workout here removes its line at once (``removeWorkoutLines(_:)``).
    static func waitsOn(dayKey: String, now: Date) -> Bool {
        guard let day = FernletDate.date(fromDayKey: dayKey) else { return false }
        return now.timeIntervalSince(day) < TimeInterval(maxWaitingDays * 24 * 3_600)
    }

    /// Removes every waiting line ("Delete all stored routes"). Whether all went.
    func removeWaitingGuidedLines() -> Bool {
        do {
            let removed = try waitingGuidedLineIDs().map { removeWaitingGuidedLine(for: $0) }
            return removed.allSatisfy { $0 }
        } catch {
            return false
        }
    }
}
