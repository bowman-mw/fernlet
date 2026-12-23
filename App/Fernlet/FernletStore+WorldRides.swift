import FernletDomainModel
import FernletFoundation
import Foundation
import HealthKitGateway
import WorldMapStore

/// Car and bike detection's side of the store (round 7; `b1-home-car`, `b1-home-bike`): the map's
/// ``WorldRideKeeper`` (`worldLocation.rides`) wired to the fog, the location source and the workout log.
///
/// - **Bike rides log as exercise** (``logWorldBikeRide(_:defaults:)``): an outdoor cycling activity with its
///   minutes and, when the readings gave one, its distance, exactly as a hand-logged ride reaches Move, the
///   silly stats and Health. Only while "Log my bike rides" is on; a decoy logs nothing, shows no note and
///   leaves the motion history's checkpoint where it was.
/// - **The checkpoint** (``WorldMapPreferences/bikeRidesCheckedThrough(in:)``): turning the switch on starts
///   it at that moment, each logged ride moves it to the ride's end, and a catch-up moves it to now, so a
///   ride is logged once and never one from before the switch was on.
/// - **Catch-up** (``catchUpWorldBikeRides(now:defaults:)``): the rides the motion history holds from while
///   the app was closed, at most ``bikeRideCatchUpLimit`` back.
/// - **The ride's line and timeline stop** (Refinements group 19, `ref-ride-line`, `ref-ride-timeline`): a
///   logged ride joins Where you've been's timeline at its start, and its line is kept with its workout when
///   "Save new routes" is on, exactly as a walk's; a ride the catch-up found has no line. A decoy keeps
///   neither (it logs nothing).
/// - **Undo** removes the workout, its line and its timeline stop (``undoWorldBikeRide(_:)``); with Private
///   locked, a stop it already folded leaves at its next fold.
/// - **A guided ride outdoors is one workout, not two** (watch plan step 6, 2026-12-19): a detected ride that overlaps
///   one is not logged (``overlapsGuidedOutdoorRide(_:)``); the checkpoint still moves past it.
/// - **Car rides never log as exercise.**
extension FernletStore {
    /// How far back a catch-up looks through the motion history (iOS keeps a week).
    static let bikeRideCatchUpLimit: TimeInterval = 72 * 60 * 60
    /// The most rides one catch-up logs (a bound; three days hold far fewer).
    static let maxCaughtUpRides = 64

    /// Wires the ride keeper's callbacks to the store and reads Motion only when allowed
    /// (``worldRidesReadMotion(defaults:)``); and wires the flight gate (``wireWorldFlights()``) and the hotel check-in
    /// offer's gate (``wireWorldHotelOffers()``). Safe to call more than once (each front edge does).
    func wireWorldRides() {
        let rides = worldLocation.rides
        rides.onBikeRide = { [weak self] ride in self?.logWorldBikeRide(ride) }
        followWorldMotionPermission()
        rides.usesMotion = worldRidesReadMotion()
        // The car book learns, shows and asks nothing in a decoy (owner 2026-11-09, car signals).
        worldLocation.cars.isDecoy = duressSessionActive
        wireWorldFlights()
        wireWorldHotelOffers()
    }

    /// Whether rides are followed, kept and counted (`WorldFogKeeper.countsRides`): background mapping on as Settings
    /// shows it, the switch on and Always still allowed (F13 1A, owner 2026-11-19: counting follows background
    /// mapping). With iOS dropped to While Using the switch keeps its place for when Always comes back, but nothing is
    /// counted meanwhile, Fernlet open or not.
    ///
    /// - Parameters:
    ///   - switchOn: The saved background-mapping switch.
    ///   - permission: The location permission iOS reports now.
    /// - Returns: Whether rides count.
    nonisolated static func countsWorldRides(switchOn: Bool, permission: WorldLocationPermission) -> Bool {
        switchOn && permission == .always
    }

    /// "Log my bike rides" follows Motion & Fitness (owner 2026-11-30): with Motion no longer allowed (withdrawn in iOS's
    /// Settings, or reset there), the switch turns off and forgets its checkpoint, as turning it off does, so it never
    /// shows on while nothing can be logged. Never in a decoy (the switch is the real person's). Whether it turned off.
    @discardableResult
    func followWorldMotionPermission(defaults: UserDefaults = .standard) -> Bool {
        guard WorldMapPreferences.logsBikeRides(in: defaults), !duressSessionActive,
              worldLocation.rides.motion.permission != .allowed else { return false }
        WorldMapPreferences.setLogsBikeRides(false, in: defaults)
        WorldMapPreferences.setBikeRidesCheckedThrough(nil, in: defaults)
        FernletAuditLog.log("worldMap.rides.bikeSwitchOffNoMotion")
        return true
    }

    /// Whether the ride keeper may read Motion now: Motion & Fitness allowed, no decoy, and "Log my bike rides" or
    /// background mapping on (owner 2026-11-09: Motion tells a car from a bike, so background mapping's trips map
    /// properly, as well as finding bike rides). Neither on, car detection goes by speed alone.
    func worldRidesReadMotion(defaults: UserDefaults = .standard) -> Bool {
        guard WorldMapPreferences.logsBikeRides(in: defaults) || WorldMapPreferences.alwaysLowPower(in: defaults),
              !duressSessionActive else { return false }
        return worldLocation.rides.motion.permission == .allowed
    }

    /// Whether the motion history is looked through for bike rides the map didn't see: only with Motion read and
    /// "Log my bike rides" on (background mapping alone reads Motion for the live trip, never the history).
    func worldBikeRidesFromHistory(defaults: UserDefaults = .standard) -> Bool {
        WorldMapPreferences.logsBikeRides(in: defaults) && worldRidesReadMotion(defaults: defaults)
    }

    /// Background mapping just turned on in Settings (owner 2026-11-09): asks for Motion & Fitness when iOS
    /// hasn't asked yet, so car and bike detection can tell a drive from a ride for the trips it traces, then
    /// reads Motion if allowed. Never in a decoy, and never at a launch (iOS's prompt needs the person there).
    func askWorldMotionForBackgroundMapping(defaults: UserDefaults = .standard) async {
        let rides = worldLocation.rides
        if !duressSessionActive, WorldMapPreferences.alwaysLowPower(in: defaults), rides.motion.permission == .notAsked {
            _ = await rides.motion.requestAccess()
        }
        rides.usesMotion = worldRidesReadMotion(defaults: defaults)
    }

    /// Logs a finished bike ride as an outdoor cycling workout, puts it on Home's note and moves the
    /// checkpoint to its end; nil when nothing was logged ("Log my bike rides" off, a decoy, a ride that
    /// ended before the checkpoint, or one a guided ride outdoors already covers, which only moves the checkpoint).
    @discardableResult
    func logWorldBikeRide(_ ride: WorldBikeRide, defaults: UserDefaults = .standard) -> WorldLoggedRide? {
        guard WorldMapPreferences.logsBikeRides(in: defaults), !duressSessionActive else { return nil }
        let checked = WorldMapPreferences.bikeRidesCheckedThrough(in: defaults)
        guard checked.map({ ride.ended > $0 }) ?? true else { return nil }
        guard !overlapsGuidedOutdoorRide(ride) else {
            WorldMapPreferences.setBikeRidesCheckedThrough(ride.ended, in: defaults)
            FernletAuditLog.log("worldMap.rides.bikeGuided")
            return nil
        }
        let workout = Self.bikeRideWorkout(ride)
        let dayKey = FernletDate.dayKey(for: ride.ended)
        addWorkout(workout, date: dayKey)
        worldPlaces.recordOuting(.ride, at: ride.started, metres: ride.metres, workoutID: workout.id)
        keepWorldRideLine(ride, for: workout.id, defaults: defaults)
        let logged = WorldLoggedRide(id: workout.id, dayKey: dayKey, metres: ride.metres, minutes: ride.minutes, isKept: true)
        worldLocation.rides.loggedRide = logged
        WorldMapPreferences.setBikeRidesCheckedThrough(ride.ended, in: defaults)
        // The outcome's shape only (never a time, a place or a distance), for the device pass.
        FernletAuditLog.log("worldMap.rides.bikeLogged", context: ["distance": ride.metres == nil ? "unknown" : "known"])
        return logged
    }

    /// Whether `ride` overlaps a guided ride outdoors: one recording now, or a logged one
    /// (``isGuidedOutdoorRide(_:)``) whose time, its pauses put back, meets the ride's.
    func overlapsGuidedOutdoorRide(_ ride: WorldBikeRide) -> Bool {
        if guidedOutdoorRecorder.isRecordingRide, let started = guidedOutdoorRecorder.started, ride.ended > started {
            return true
        }
        let day: TimeInterval = 24 * 60 * 60
        // Bounded: at most worldCyclingDays days. A workout is filed on its end's day, so one past the ride's is read.
        for offset in 0..<Self.worldCyclingDays {
            let date = ride.started.addingTimeInterval(Double(offset) * day)
            guard date <= ride.ended.addingTimeInterval(day) else { break }
            let met = loadDay(for: FernletDate.dayKey(for: date)).workouts.contains { workout in
                guard Self.isGuidedOutdoorRide(workout) else { return false }
                let span = HealthWorkoutSpan(end: workout.completedAt, seconds: Double(max(0, workout.duration ?? 0)) * 60,
                                             pauses: workout.pauses ?? [])
                return span.start < ride.ended && span.end > ride.started
            }
            if met { return true }
        }
        return false
    }

    /// Whether a logged workout is a guided ride with a distance: the guided flow's own cycling row. One with no distance
    /// rode nowhere Fernlet knows of (a bike that stands still), so it stands for no detected ride.
    static func isGuidedOutdoorRide(_ workout: Workout) -> Bool {
        guard workout.activityType == .cycling, (workout.distanceMiles ?? 0) > 0 else { return false }
        return workout.cardioPartResults != nil || workout.loggedFromGuidedSession == true
    }

    /// Turns "Log my bike rides" on (asking for Motion & Fitness) or off; whether it is on afterwards. On only
    /// when Motion is allowed; turning it on starts the motion history's check from `now`, so no ride from
    /// before is logged. Off forgets the checkpoint and stops reading Motion unless background mapping still does.
    func setWorldBikeRides(_ on: Bool, now: Date = Date(), defaults: UserDefaults = .standard) async -> Bool {
        let rides = worldLocation.rides
        guard on else {
            WorldMapPreferences.setLogsBikeRides(false, in: defaults)
            WorldMapPreferences.setBikeRidesCheckedThrough(nil, in: defaults)
            rides.usesMotion = worldRidesReadMotion(defaults: defaults)
            return false
        }
        let allowed = await rides.motion.requestAccess()
        WorldMapPreferences.setLogsBikeRides(allowed, in: defaults)
        guard allowed else {
            rides.usesMotion = false
            return false
        }
        WorldMapPreferences.setBikeRidesCheckedThrough(now, in: defaults)
        rides.usesMotion = worldRidesReadMotion(defaults: defaults)
        return true
    }

    /// Looks through the motion history since the last check (at most ``bikeRideCatchUpLimit`` back) for
    /// bike rides the map didn't see (the app was closed) and logs each one that started after the
    /// checkpoint; the note shows the newest. The checkpoint then moves to `now`, or to just before a ride
    /// still going, so that ride is found once it ends. Nothing while the switch is off, Motion isn't
    /// allowed, a decoy is open or a ride is on live; the app's front edge calls it.
    func catchUpWorldBikeRides(now: Date = Date(), defaults: UserDefaults = .standard) async {
        let rides = worldLocation.rides
        guard worldBikeRidesFromHistory(defaults: defaults), !rides.isCycling else { return }
        guard let checked = WorldMapPreferences.bikeRidesCheckedThrough(in: defaults), checked < now else {
            WorldMapPreferences.setBikeRidesCheckedThrough(now, in: defaults)
            return
        }
        let samples = await rides.motion.samples(from: max(checked, now.addingTimeInterval(-Self.bikeRideCatchUpLimit)), to: now)
        // The switch, the decoy or a live ride may have changed while the history was read.
        guard worldBikeRidesFromHistory(defaults: defaults), !rides.isCycling,
              WorldMapPreferences.bikeRidesCheckedThrough(in: defaults) == checked else { return }
        let found = WorldRideWatch.rides(in: samples, until: now).filter { $0.started > checked }
        for ride in found.prefix(Self.maxCaughtUpRides) {
            logWorldBikeRide(ride, defaults: defaults)
        }
        let open = WorldRideWatch.openRideStart(in: samples, until: now).map { $0.addingTimeInterval(-1) }
        WorldMapPreferences.setBikeRidesCheckedThrough(max(checked, min(now, open ?? now)), in: defaults)
    }

    /// Keeps a logged ride's line with its workout, exactly as a finished walk's
    /// (`finishWorldWalk(at:defaults:)`): only with "Save new routes" on, no decoy, and at least two points
    /// (a ride the catch-up found has none). A line that can't be sealed now is simply not kept.
    private func keepWorldRideLine(_ ride: WorldBikeRide, for workoutID: UUID, defaults: UserDefaults) {
        guard WorldMapPreferences.saveNewRoutes(in: defaults), !duressSessionActive, ride.points.count >= 2 else { return }
        do {
            try worldRoutes.save(ride.points, for: workoutID)
            workoutRoutesChanged()
        } catch {
            FernletAuditLog.log("worldMap.route.saveFailed")
        }
    }

    /// The bike-ride note's Undo: the ride's workout goes, its saved line with it (`removeWorkout(id:date:)`),
    /// and its stop on Where you've been's timeline: the waiting one, or, with Private open, the one already
    /// folded in. Whether the workout was removed.
    @discardableResult
    func undoWorldBikeRide(_ ride: WorldLoggedRide) -> Bool {
        guard ride.isKept else { return false }
        let removed = removeWorkout(id: ride.id, date: ride.dayKey)
        worldPlaces.removeOuting(workoutID: ride.id)
        removeFoldedWorldRide(workoutID: ride.id)
        return removed
    }

    /// Takes a ride's stop off the folded timeline when Private is open (its hub key is at hand); while it is
    /// locked, queues the removal for Private's next fold (owner 2026-10-29). Nothing in a decoy.
    private func removeFoldedWorldRide(workoutID: UUID) {
        guard !duressSessionActive else { return }
        guard let key = hubContentKeyProvider?() else {
            worldPlaces.queueOutingRemoval(workoutID: workoutID)
            return
        }
        do {
            let log = try worldPlaces.store.log(hubKey: key)
            let next = log.deletingOuting(workoutID: workoutID)
            if next != log { try worldPlaces.store.saveLog(next, hubKey: key) }
        } catch {
            worldPlaces.queueOutingRemoval(workoutID: workoutID)
            FernletAuditLog.log("worldMap.places.undoRideDeferred")
        }
    }

    /// How long the bike ride on the timeline (`stop`) lasted, in minutes, from its cycling workout (looked
    /// up by id on the day it started, then the next, for a ride past midnight); nil when the workout is gone
    /// or has no duration, or for any other stop.
    func worldRideMinutes(for stop: PlaceStop) -> Int? {
        guard stop.kind == .ride, let id = stop.workoutID, !duressSessionActive else { return nil }
        let days = [stop.at, stop.at.addingTimeInterval(24 * 60 * 60)]
        for day in days {
            let workout = loadDay(for: FernletDate.dayKey(for: day)).workouts.first { $0.id == id }
            if let workout { return workout.duration }
        }
        return nil
    }

    /// The outdoor cycling workouts in the log that overlap `interval`, each from its end less its minutes to its end
    /// (F13 2B, the owner's idea): Fernlet's own logged bike rides, and the cycling workouts Health's sync brings in from
    /// any app (Apple Watch, Strava) when Fernlet reads workouts from Health. A workout is filed on its end's day, so the
    /// days from the interval's start to one past its end are read, at most ``worldCyclingDays``. None in a decoy.
    func worldCyclingWorkouts(during interval: DateInterval) -> [DateInterval] {
        guard !duressSessionActive else { return [] }
        let day: TimeInterval = 24 * 60 * 60
        var found: [DateInterval] = []
        // Bounded: at most worldCyclingDays days.
        for offset in 0..<Self.worldCyclingDays {
            let date = interval.start.addingTimeInterval(Double(offset) * day)
            guard date <= interval.end.addingTimeInterval(day) else { break }
            for workout in loadDay(for: FernletDate.dayKey(for: date)).workouts where workout.activityType == .cycling {
                let start = workout.completedAt.addingTimeInterval(-Double(max(0, workout.duration ?? 0)) * 60)
                let ride = DateInterval(start: min(start, workout.completedAt), end: workout.completedAt)
                if ride.start < interval.end, ride.end > interval.start { found.append(ride) }
            }
        }
        return found
    }

    /// The most days one look reads (a few days of rides and the day after).
    static let worldCyclingDays = 6

    /// A finished bike ride as Move logs one: a moderate outdoor cycling activity under the activity's frozen
    /// default name (drawn in the person's language), with its minutes and, when known, its distance in miles,
    /// ending when it ended.
    static func bikeRideWorkout(_ ride: WorldBikeRide) -> Workout {
        let activity = WorkoutActivityType.cycling
        return Workout(name: activity.defaultName, type: .cardio, mode: .activity, activityType: activity, exercises: "",
                       rpe: nil, notes: "", duration: ride.minutes, distanceMiles: ride.metres.map { $0 / 1_609.344 },
                       intensity: .moderate, completedAt: ride.ended, loggedAt: ride.ended)
    }
}
