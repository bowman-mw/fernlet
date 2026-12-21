//
//  FernletStore+WatchRoute.swift
//  Fernlet
//
//  A run outdoors the Apple Watch measured, as the iPhone takes it in (watch plan step 10, 2026-12-21, shape 6 and picks
//  E and H). The watch sends the finished run's distance, climb and parts with the run, and its line as a file beside
//  it, always. With "Save new routes" off the iPhone throws the line away unread; with it on the line goes on Home's
//  map with its workout (waiting under the buffer key until the workout is in the log) and uncovers the map along it.
//  The iPhone says `saved` only once the workout is in the log and its line is handled, and the watch then deletes both.
//  Nothing of it in a decoy: the line waits on the watch until the decoy is gone.
//
//  The line itself is `FernletStore+GuidedOutdoor.swift`'s, the link `FernletStore+Watch.swift`.
//

import FernletDomainModel
import FernletFoundation
import Foundation
import WorldMapStore

extension FernletStore {

    /// A finished run's line from the watch, under `head`. Handled once: kept with "Save new routes" on, thrown away with
    /// it off; a copy sent again is only answered. Never a line of a session taken back from the watch (G), and nothing
    /// in a decoy, where it is not counted as handled, so the watch keeps it. Its run already in the log, the watch is
    /// told it can let both go.
    func takeLineFromWatch(_ head: WatchMessageHead, _ body: WatchRouteBody, defaults: UserDefaults = .standard) {
        guard !duressSessionActive, let desk = watchLink.desk, desk.takesLine(head), let sessionID = head.sessionID else { return }
        if !desk.hasLine(sessionID) {
            fileWatchLine(body, of: sessionID, defaults: defaults)
            guard watchLink.change({ $0.noteLineHandled(sessionID); return true }) else { return }
        }
        guard watchLink.desk?.saved.contains(sessionID) == true else { return }
        sayWatchRunSaved(head)
    }

    /// Keeps the line of `sessionID` when "Save new routes" is on: uncovers the map along it, and saves it on its logged
    /// workout, or keeps it waiting until the workout is in the log. With the setting off nothing is read or kept.
    private func fileWatchLine(_ body: WatchRouteBody, of sessionID: UUID, defaults: UserDefaults) {
        guard WorldMapPreferences.saveNewRoutes(in: defaults), let points = WorldRouteCodec.decode(body.line),
              points.count >= 2 else { return }
        let dayKey = FernletDate.date(fromDayKey: body.dayKey) == nil ? todayKey : body.dayKey
        worldFog.liftReceivedWalk(points.map(\.point), fast: Set(body.fast ?? []))
        defer { workoutRoutesChanged() }
        guard let logged = loggedWatchWorkoutID(sessionID, planned: body.plannedWorkoutID, dayKey: dayKey) else {
            keepWaitingGuidedLine(points, for: sessionID, dayKey: dayKey)
            return
        }
        do {
            try worldRoutes.save(points, for: logged)
        } catch {
            keepWaitingGuidedLine(points, for: logged, dayKey: dayKey)
        }
    }

    /// The watch's finished run `run` is now in the log: a line of it that came first and waits under its session id
    /// goes on the logged row (a planned workout's row has the plan's id). One the phone can't open or save yet waits on
    /// for the next front edge (``moveWaitingGuidedLines()``). Nothing in a decoy.
    func fileWaitingWatchLine(of run: GuidedWorkoutRunState) {
        guard !duressSessionActive,
              let logged = loggedWatchWorkoutID(run.sessionID, planned: run.plannedWorkoutID, dayKey: run.committedDayKey),
              let waiting = try? waitingGuidedLine(for: run.sessionID) else { return }
        defer { workoutRoutesChanged() }
        do {
            try worldRoutes.save(waiting.points, for: logged)
        } catch {
            // Under its own id it waits where it is; under a plan's it moves to the row's id.
            guard logged != run.sessionID else { return }
            keepWaitingGuidedLine(waiting.points, for: logged, dayKey: waiting.dayKey)
        }
        removeWaitingGuidedLine(for: run.sessionID)
    }

    /// The id of the row the watch's run `sessionID` logged on `dayKey`: its own, or its planned workout's guided row.
    func loggedWatchWorkoutID(_ sessionID: UUID, planned: UUID?, dayKey: String) -> UUID? {
        let workouts = loadDay(for: dayKey).workouts
        if workouts.contains(where: { $0.id == sessionID }) { return sessionID }
        guard let planned else { return nil }
        return workouts.last { $0.plannedWorkoutID == planned && $0.loggedFromGuidedSession == true }?.id
    }
}

extension GuidedOutdoorSummary {
    /// The summary as the iPhone logs it for `run`, a run outdoors the watch measured: only what makes sense, each part
    /// one of the run's own. Nil for a run indoors or a distance that is no distance.
    func checked(for run: GuidedWorkoutRunState) -> GuidedOutdoorSummary? {
        guard run.outdoor != nil, metres.isFinite, metres >= 0 else { return nil }
        let steps = Set(run.exercises.map(\.id))
        var checked = self
        checked.climb = climb.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        checked.descent = descent.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        checked.parts = parts.filter { steps.contains($0.key) && $0.value.metres.isFinite && $0.value.metres >= 0 }
        return checked
    }
}
