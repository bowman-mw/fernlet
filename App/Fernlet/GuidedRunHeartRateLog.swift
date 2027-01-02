//
//  GuidedRunHeartRateLog.swift
//  Fernlet
//
//  What a guided workout's heart rate leaves in its log (watch plan step 5): the lifts it stayed high in
//  (`ExerciseResult.hrHot`), and whether it sat above the target for most of a cardio workout
//  (`Workout.cardioAboveTarget`). Both only ever hold the next session back.
//
//  Both come from Apple Health, so they stay on this iPhone: every synced write drops them
//  (`HealthKitStorageStrip.swift`) and the device's health cache keeps them. Today's are written there in
//  the same step as the log, or a relaunch the same day would lose them; a past day's are written by the
//  diary. Delete everything and turning Health off empty the cache.
//

import Foundation
import FernletDomainModel
import FernletFoundation
import FernletPersistence

extension FernletStore {
    /// Whether to ask, as a guided workout opens, if the heart-rate switch may do what it does now. Only where it
    /// would do anything: workouts shared with Apple Health, and no decoy.
    func asksAboutHeartRateUse(defaults: UserDefaults = .standard) -> Bool {
        !duressSessionActive && WorkoutZonePreferences.asksAboutFullUse(in: defaults) && isWorkoutHealthSharingEnabled
    }

    /// Keeps the person's answer, and lets a run under way follow it at once.
    func answerHeartRateUse(_ agreed: Bool, defaults: UserDefaults = .standard) {
        guard !duressSessionActive else { return }
        WorkoutZonePreferences.answerFullUse(agreed, in: defaults)
        guidedZones.switchesChanged()
        guidedRestAlerts.switchesChanged()
        // A workout on the watch follows the answer too.
        offerTodaysPlanToWatch()
    }

    /// `workout`, the log of the finished run `state`, with what its heart rate showed marked on it. Unmarked when
    /// nothing did, in a decoy, and once the person turned the switch or sharing off.
    func markingHeartRate(_ workout: Workout, from state: GuidedWorkoutRunState) -> Workout {
        guard guidedZones.mayKeepHeartRate else { return workout }
        let shown = guidedZones.heartRateShown(inRun: state.sessionID)
        let hot = Set((state.easing?.hotLifts ?? []) + (shown?.easing.hotLifts ?? []))
        // A workout the Apple Watch carried brings the watch's own tally (watch plan step 9, D).
        let above = state.isCardioOnly && (shown?.tally.isAboveTarget == true || state.watchHeartRate?.cardioAboveTarget == true)
        guard !hot.isEmpty || above else { return workout }
        return workout.markingHeartRate(hotLifts: hot, aboveTarget: above)
    }

    /// Records the marks of a workout just logged on `date` in this device's health cache.
    func keepHeartRateMarks(of workout: Workout, date: String) {
        guard date == todayKey, workout.carriesHeartRateMark else { return }
        captureTodayHealthKitResidue()
    }

    /// Takes a deleted workout's marks out of this device's health cache. Only its marks, never today's whole
    /// residue: after Health was turned off the day in memory still holds readings the cache must not get back.
    func forgetHeartRateMarks(of workout: Workout, date: String) {
        guard date == todayKey, workout.carriesHeartRateMark,
              let residue = deviceHealthResidueStore.residue(for: date) else { return }
        guard deviceHealthResidueStore.record(residue.removingMarks(of: workout.id), for: date) else {
            PersistenceFailureAudit.record("healthResidue.heartRateMarks.removeFailed")
            return
        }
    }
}
