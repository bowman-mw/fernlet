//
//  FernletStore+WatchOnPhone.swift
//  Fernlet
//
//  A workout on the Apple Watch, as the iPhone shows it (watch plan step 9, owner 2026-12-20, F and D): where the
//  watch stands, what Move's cards say, "Continue on iPhone", and what a finished watch workout's heart rate teaches
//  about the person's maximum. The line itself is `FernletStore+Watch.swift`; the cards are `MoveWatchRunCards.swift`.
//
//  Nothing here waits on the iPhone being woken: every card is worked out from what this iPhone already has when it
//  is drawn.
//

import Foundation
import FernletDomainModel
import FernletFoundation
import FernletPersistence

/// Where the Apple Watch stands from this iPhone, as Move's cards say it.
enum WatchReach: Equatable {
    /// No watch with Fernlet on the line.
    case none
    /// A watch with Fernlet that would not get a live message now.
    case away
    /// In reach.
    case near

    init(_ transport: (any WatchTransport)?) {
        guard let transport, transport.hasCounterpart else {
            self = .none
            return
        }
        self = transport.isReachable ? .near : .away
    }
}

/// What Move's "Today's workout" card says about the watch's copy of its session.
enum WatchPlanState: Equatable {
    /// The watch said it holds exactly this plan: "On your Apple Watch".
    case ready
    /// Offered, and the watch has not said so yet: "Sending to your watch…".
    case sending
}

extension FernletStore {
    // MARK: Move's cards

    /// The watch's word on today's session `sessionID`, or nil when it is not the one offered to a watch with Fernlet,
    /// and in a decoy.
    func watchPlanState(for sessionID: UUID) -> WatchPlanState? {
        guard !duressSessionActive, watchLink.reach != .none, let desk = watchLink.desk,
              desk.offered?.sessionID == sessionID else { return nil }
        return desk.isReady ? .ready : .sending
    }

    /// The watch's workout under way on `dayKey`, while this iPhone cannot reach the watch: the day's list keeps its
    /// place until the finished workout arrives. Only a workout this iPhone heard start.
    func watchRunWaiting(on dayKey: String) -> GuidedWorkoutRunState? {
        guard let run = guidedRunState, run.isCarriedByWatch, !run.isDone, run.committedDayKey == dayKey,
              watchLink.reach != .near else { return nil }
        return run
    }

    // MARK: Continue on iPhone

    /// "Continue on iPhone": this iPhone takes the watch's workout back and carries on from its last copy. The grant
    /// goes up and the session is fenced through every grant before (``WatchDesk/takeBack(_:)``), and the watch hears it
    /// with the next context, now or when it is back in reach; it then says "Continued on iPhone" and uses nothing it
    /// recorded since. Returns false when there is no watch workout under way here, or the new grant could not be kept.
    @discardableResult
    func continueWatchRunHere(now: Date = Date()) -> Bool {
        guard let run = guidedRunState, run.isCarriedByWatch, !run.isDone else { return false }
        var taken: GuidedWorkoutRunState?
        guard watchLink.change({ desk in
            taken = desk.takeBack(run)
            return taken != nil
        }), let taken else { return false }
        watchLink.noteAsked(nil)
        carryOnFromWatch(taken, now: now)
        watchLink.sendContext()
        // The next workout may go to the watch now this one is here.
        offerTodaysPlanToWatch()
        return true
    }

    // MARK: A higher maximum from a watch workout

    /// A cardio workout the watch carried was just logged here (watch plan step 9, D): what its heart rate showed is kept
    /// as evidence, exactly as an iPhone workout's parts are, and Move looks for a higher maximum once it shows
    /// (``noteMaxHeartRateAfterWatchRun(now:defaults:)``), so the raise comes with its card.
    func learnFromWatchRun(_ run: GuidedWorkoutRunState, now: Date = Date(), defaults: UserDefaults = .standard) {
        guard run.isCarriedByWatch, run.isFinishedNaturally, run.exercises.contains(where: { $0.segment != nil }) else { return }
        keepWatchHeartRateEvidence(of: run, now: now, defaults: defaults)
        watchRunForMaxCheck = run
    }

    /// Keeps each cardio part's highest 15-second rate from the watch's summary that is above the maximum in use, as
    /// `GuidedZoneDirector` keeps an iPhone part's. Only while the watch may read heart rate by this iPhone's rule, and
    /// only for a part of this run, at a rate a heart can beat, at a time already past.
    func keepWatchHeartRateEvidence(of run: GuidedWorkoutRunState, now: Date = Date(), defaults: UserDefaults = .standard) {
        guard watchReadsHeartRate(defaults: defaults), let peaks = run.watchHeartRate?.peaks, !peaks.isEmpty else { return }
        let cardio = Set(run.exercises.filter { $0.segment != nil }.map(\.id))
        let inUse = HeartRateZones(age: effectiveUserProfile.age, ownMaximum: WorkoutZonePreferences.maxHeartRate(in: defaults),
                                   learnedMaximum: deviceHealthResidueStore.learnedMaxHeartRate.learned)
        let maximum = Int(inUse.maximumHeartRate.rounded())
        for peak in peaks.prefix(GuidedWorkoutRunState.WatchHeartRate.maxPeaks)
        where cardio.contains(peak.stepID) && peak.bpm > maximum && HeartRateZones.plausibleBPM.contains(peak.bpm) && peak.at <= now {
            keepHeartRateEvidence(CardioHeartRateEvidence(
                date: peak.at, highestSustainedBPM: peak.bpm, sustainedSeconds: MaxHeartRateLearning.sustainedSeconds,
                effectiveMaximum: maximum, source: .watch
            ), now: now)
        }
    }
}
