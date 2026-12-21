// GuidedWorkoutRunState+Easing.swift
// FernletWidgets  —  compiled into BOTH the Fernlet app target AND the FernletWidgets extension.
//
// The one time a workout offers to ease off when the heart rate stays high while lifting (watch plan step 5):
// which lifts it was seen in, and which rest the offer belongs to. It says "high", never a number, and none of
// it reaches the Lock Screen card: `contentState` does not read it.
//
// And what the Apple Watch's heart rate showed in a workout it carried (watch plan step 9, owner 2026-12-20, D): for
// each cardio part the highest rate held for 15 seconds, and whether a cardio workout sat above its range. The iPhone
// decides what counts. The lifts it stayed high in travel as ``GuidedWorkoutRunState/Easing/hotLifts``.

import Foundation

extension GuidedWorkoutRunState {
    /// What a run keeps about a heart rate that stayed high while lifting.
    ///
    /// Kept in the run so the offer stays made, and the lifts stay marked, when the app is closed and opened
    /// again in the middle of a workout. It goes with the run's file.
    struct Easing: Codable, Hashable, Sendable {
        /// The lifts it was seen in, by their frozen names, each once.
        var hotLifts: [String]
        /// The rest the offer was made in, as that rest's key. Set once, so leaving that rest ends the offer.
        var offeredRest: String?
        /// True once the person answered.
        var settled: Bool?
    }

    /// The lifts an easing keeps at most: as many as a logged workout keeps results for.
    static let maxHotLifts = 64

    /// How much "Rest 1 more minute" adds, in seconds.
    nonisolated static let easingRestSeconds = 60

    /// The current rest as ``Easing/offeredRest`` keeps it: the step and the set that comes next. Nil off a rest.
    private var restKey: String? {
        guard isResting, let exercise = currentExercise else { return nil }
        return "\(exercise.id.uuidString).\(currentSet)"
    }

    /// Whether the offer to ease off is on screen: in the one rest it was made in, until it is answered.
    var offersEasing: Bool {
        guard let easing, easing.settled != true, let offered = easing.offeredRest else { return false }
        return offered == restKey
    }

    /// Keeps `lifts` as the ones whose heart rate stayed high. The offer is made in the rest going on now, or
    /// else in the next one.
    mutating func noteHotLifts(_ lifts: [String]) {
        guard !isDone, !lifts.isEmpty else { return }
        var kept = easing ?? Easing(hotLifts: [])
        for lift in lifts where !kept.hotLifts.contains(lift) && kept.hotLifts.count < Self.maxHotLifts {
            kept.hotLifts.append(lift)
        }
        easing = kept
        offerEasingInThisRest()
    }

    /// Makes the offer in the rest going on now, unless this workout has made it already.
    mutating func offerEasingInThisRest() {
        guard let easing, easing.offeredRest == nil, easing.settled != true, let restKey else { return }
        self.easing?.offeredRest = restKey
    }

    /// The person answered: the offer is done for this workout.
    mutating func settleEasing() {
        easing?.settled = true
    }
}

extension GuidedWorkoutRunState {
    /// What the watch's heart rate showed in a workout it carried: a summary, never the readings.
    struct WatchHeartRate: Codable, Hashable, Sendable {
        /// The highest heart rate held for 15 seconds in one cardio part (`SustainedHeartRate` on the watch).
        struct Peak: Codable, Hashable, Sendable {
            /// The part: its step and its round.
            var stepID: UUID
            var set: Int
            /// The rate, in whole beats per minute.
            var bpm: Int
            /// When it was reached.
            var at: Date
        }

        /// One for each cardio part that held a rate, in the order they were done, at most ``maxPeaks``.
        var peaks: [Peak] = []
        /// True when the heart rate sat above its range for most of a cardio workout, as `CardioTargetTally` judges
        /// it (`Workout.cardioAboveTarget` on the iPhone). Nil otherwise.
        var cardioAboveTarget: Bool?

        /// Parts kept at most (R2): more than any workout has.
        static let maxPeaks = 64

        /// Whether there is nothing to send.
        var isEmpty: Bool { peaks.isEmpty && cardioAboveTarget != true }

        /// Keeps `bpm` as the highest of the part at `stepID`, round `set`, if it is higher than the one kept.
        mutating func note(_ bpm: Int, stepID: UUID, set: Int, at date: Date) {
            if let index = peaks.firstIndex(where: { $0.stepID == stepID && $0.set == set }) {
                guard bpm > peaks[index].bpm else { return }
                peaks[index].bpm = bpm
                peaks[index].at = date
                return
            }
            guard peaks.count < Self.maxPeaks else { return }
            peaks.append(Peak(stepID: stepID, set: set, bpm: bpm, at: date))
        }
    }
}
