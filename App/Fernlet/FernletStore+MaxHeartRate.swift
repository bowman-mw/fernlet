//
//  FernletStore+MaxHeartRate.swift
//  Fernlet
//
//  A higher maximum heart rate from hard cardio (watch plan step 5, B): raised in the same step that tells the
//  person, on the finish screen, and the way back. The rule is `MaxHeartRateLearning`; what is learned stays in
//  this device's health cache.
//

import Foundation
import FernletDomainModel
import FernletFoundation
import FernletPersistence

/// What the finish screen says about the person's maximum heart rate after one guided workout. In memory only,
/// so the card outlives a redraw and never comes back for the same run.
struct MaxHeartRateNotice: Equatable {
    /// What was done, and so what the card offers.
    enum Kind: Equatable {
        /// Fernlet raised its own estimate. `previous` is the learned maximum before, nil for the age estimate.
        case raised(previous: Int?)
        /// The person typed their own maximum, so a higher one is only suggested.
        case suggested
    }

    /// The run it was worked out after.
    let runID: UUID
    let kind: Kind
    /// The maximum in use before, in whole beats per minute.
    let current: Int
    /// The one hard cardio points to.
    let higher: Int
    /// The person tapped one of its buttons.
    var isAnswered = false
    /// Drawn at the top of Move, not on a finish screen: it came after a workout the Apple Watch carried, which never
    /// opens one (watch plan step 9, D). Either place draws it, never both.
    var onMove = false
}

extension FernletStore {
    /// The card to draw for `run`: the notice worked out after it, until it is answered. Never in a decoy.
    func maxHeartRateCard(after run: GuidedWorkoutRunState) -> MaxHeartRateNotice? {
        guard !duressSessionActive, let notice = maxHeartRateNotice, notice.runID == run.sessionID, !notice.isAnswered,
              !notice.onMove else { return nil }
        return notice
    }

    /// The card at the top of Move after a watch workout (watch plan step 9, D): the same card, until one of its buttons
    /// is tapped. Never in a decoy.
    var maxHeartRateCardOnMove: MaxHeartRateNotice? {
        guard !duressSessionActive, let notice = maxHeartRateNotice, notice.onMove, !notice.isAnswered else { return nil }
        return notice
    }

    /// Move's look after a watch workout was logged (``learnFromWatchRun(_:now:defaults:)``): once, as the finish screen
    /// looks after an iPhone workout, so the raise and Move's card come together. A workout whose finish screen did look
    /// already gets nothing more.
    func noteMaxHeartRateAfterWatchRun(now: Date = Date(), defaults: UserDefaults = .standard) {
        guard let run = watchRunForMaxCheck else { return }
        watchRunForMaxCheck = nil
        noteMaxHeartRate(after: run, onMove: true, now: now, defaults: defaults)
    }

    /// Looks, once for each finished run with guided cardio, whether hard cardio has shown a higher maximum. The
    /// age estimate is raised here, together with the notice that says so; a typed maximum only gets a suggestion.
    ///
    /// Nothing happens in a decoy, with Apple Health sharing off or with the heart rate switch off.
    func noteMaxHeartRate(after run: GuidedWorkoutRunState, onMove: Bool = false, now: Date = Date(),
                          defaults: UserDefaults = .standard) {
        guard run.isFinishedNaturally, maxHeartRateNotice?.runID != run.sessionID,
              run.exercises.contains(where: { $0.segment != nil }), mayChangeMaxHeartRate(defaults) else { return }
        let typed = WorkoutZonePreferences.maxHeartRate(in: defaults)
        var learned = deviceHealthResidueStore.learnedMaxHeartRate
        let previous = learned.learned
        let inUse = HeartRateZones(age: effectiveUserProfile.age, ownMaximum: typed, learnedMaximum: previous)
        let current = Int(inUse.maximumHeartRate.rounded())
        guard let higher = learned.candidate(current: current, now: now) else { return }
        guard typed == nil else {
            maxHeartRateNotice = MaxHeartRateNotice(runID: run.sessionID, kind: .suggested, current: current, higher: higher,
                                                    onMove: onMove)
            return
        }
        learned.raise(to: higher)
        // No card for a raise that did not happen.
        guard learned.learned == higher, keepLearnedMaxHeartRate(learned) else { return }
        maxHeartRateNotice = MaxHeartRateNotice(
            runID: run.sessionID, kind: .raised(previous: previous), current: current, higher: higher, onMove: onMove
        )
    }

    /// The card's main button: "Got it" leaves the raise as it is, "Use 188" puts the suggestion in place of the
    /// maximum the person typed.
    func acceptMaxHeartRate(_ notice: MaxHeartRateNotice, defaults: UserDefaults = .standard) {
        maxHeartRateNotice?.isAnswered = true
        guard notice.kind == .suggested, mayChangeMaxHeartRate(defaults) else { return }
        WorkoutZonePreferences.saveMaxHeartRate(notice.higher, in: defaults)
    }

    /// The card's way back: "Undo" returns to the maximum before the raise, "Keep 180" leaves the typed one. Both
    /// forget the days that led here, so it takes three new ones to ask again.
    func declineMaxHeartRate(_ notice: MaxHeartRateNotice, now: Date = Date(), defaults: UserDefaults = .standard) {
        maxHeartRateNotice?.isAnswered = true
        guard mayChangeMaxHeartRate(defaults) else { return }
        var learned = deviceHealthResidueStore.learnedMaxHeartRate
        switch notice.kind {
        case .raised(let previous): learned.goBack(to: previous, at: now)
        case .suggested: learned.goBack(to: learned.learned, at: now)
        }
        if !keepLearnedMaxHeartRate(learned) { FernletAuditLog.log("workout.maxHeartRate.goBack.failed") }
    }

    /// The learned maximum Workout setup names: the one above the age estimate. Nil when there is none, and in a
    /// decoy. A typed maximum wins over it, which is the field's business.
    var learnedMaxHeartRateInUse: Int? {
        guard !duressSessionActive, let learned = deviceHealthResidueStore.learnedMaxHeartRate.learned,
              Double(learned) > HeartRateZones.tanakaMaximum(age: effectiveUserProfile.age).rounded() else { return nil }
        return learned
    }

    /// Workout setup's "Back to 180": the age estimate again, and the days that raised it never count again.
    func useEstimatedMaxHeartRate(now: Date = Date()) {
        guard !duressSessionActive else { return }
        var learned = deviceHealthResidueStore.learnedMaxHeartRate
        guard learned.learned != nil else { return }
        learned.goBack(to: nil, at: now)
        if !keepLearnedMaxHeartRate(learned) { FernletAuditLog.log("workout.maxHeartRate.goBack.failed") }
    }

    /// Whether the maximum may change now: the person still shares their heart rate and agreed to Fernlet keeping
    /// what it shows, and this is no decoy. An
    /// answer after they turned it off must not write into the cache that emptied.
    private func mayChangeMaxHeartRate(_ defaults: UserDefaults) -> Bool {
        !duressSessionActive && WorkoutZonePreferences.current(in: defaults).usesHeartRateFully && isWorkoutHealthSharingEnabled
    }

    /// Keeps `learned` on this device. A write the disk refused still counts for this session, and the cache's
    /// next write carries it; false only when the cache did not take it at all.
    private func keepLearnedMaxHeartRate(_ learned: LearnedMaxHeartRate) -> Bool {
        if !deviceHealthResidueStore.recordLearnedMaxHeartRate(learned) {
            PersistenceFailureAudit.record("healthResidue.maxHeartRate.failed")
        }
        return deviceHealthResidueStore.learnedMaxHeartRate == learned
    }
}
