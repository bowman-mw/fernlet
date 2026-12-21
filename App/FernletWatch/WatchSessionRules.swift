import Foundation

/// When the watch runs an Apple Health workout session, and what it reads in it (the watch plan, step 8).
///
/// The session keeps Fernlet in front when the wrist goes down, so the taps on the wrist and a timed step moving on
/// keep working with the screen off. It runs only for a workout under way on this watch, and only while the iPhone
/// copies workouts to Apple Health: with that off, Fernlet puts nothing in Apple Health, and a session would. Heart
/// rate is read only when the iPhone says the person allows it (``WatchContext/readsHeartRate``). The session's own
/// workout is always discarded (`WatchWorkoutSession.swift`); the iPhone saves the one workout.
///
/// Pure, so the rules are tested without a watch; compiled into the iPhone app too, whose tests run it.
enum WatchSessionRules {
    /// What a session is told it records. It is discarded, so this only tunes the watch's sensors.
    enum Activity: Equatable {
        /// A run with lifts in it.
        case strength
        /// Cardio only.
        case cardio
    }

    /// The session the watch should be running.
    struct Wanted: Equatable {
        /// The run it belongs to; a session for another run is ended first.
        let sessionID: UUID
        /// What it records.
        let activity: Activity
        /// Whether it reads heart rate.
        let readsHeartRate: Bool
    }

    /// The session `carrier` calls for, or nil for none: no run under way, a finished one, or workouts not going to
    /// Apple Health.
    static func wanted(for carrier: WatchRunCarrier) -> Wanted? {
        guard carrier.savesToHealth, let run = carrier.run, !run.isDone else { return nil }
        return Wanted(sessionID: run.sessionID, activity: run.isCardioOnly ? .cardio : .strength,
                      readsHeartRate: carrier.readsHeartRate)
    }

    /// The moment the countdown on screen runs out and the watch has something to do: a hold ends (it moves on), or
    /// a rest ends (a tap on the wrist). Nil when nothing counts down, or while paused.
    static func nextDeadline(of run: GuidedWorkoutRunState?) -> Date? {
        guard let run, !run.isDone, !run.isPaused else { return nil }
        if run.isResting { return run.restEndsAt }
        return run.holdWindow?.upperBound
    }

    // MARK: The heart-rate line on a cardio part

    /// The ranges the watch holds for the workout under way, in memory only (owner, 2026-12-20: "Send ranges, memory
    /// only").
    struct HeldRanges: Equatable {
        /// The workout they belong to.
        let sessionID: UUID
        let ranges: WatchZoneRanges
    }

    /// Whether ranges under `head` are the iPhone's, for the workout `carrier` runs now, on a watch that may read heart
    /// rate in it.
    static func takesRanges(_ head: WatchMessageHead, for carrier: WatchRunCarrier) -> Bool {
        guard head.kind == WatchLink.Kind.zones, head.sender == GuidedWorkoutRunState.CarrierToken.phone,
              let linkID = carrier.linkID, head.linkID == linkID, carrier.readsHeartRate,
              let run = carrier.run, !run.isDone else { return false }
        return head.sessionID == run.sessionID
    }

    /// What is left of `held` after a change of `carrier`: nothing once its workout ended or another began, or once
    /// the iPhone said heart rate is no longer read.
    static func keeps(_ held: HeldRanges?, for carrier: WatchRunCarrier) -> HeldRanges? {
        guard let held, carrier.readsHeartRate, let run = carrier.run, !run.isDone, run.sessionID == held.sessionID else {
            return nil
        }
        return held
    }

    /// The heart-rate line at `now` (owner, 2026-12-20, pick C): the fresh reading against the range the cardio part
    /// aims for. Nil while lifting, resting or paused, without the part's range, and 20 seconds after the last reading:
    /// the line is then gone, and nothing says why.
    static func heartRateLine(
        for run: GuidedWorkoutRunState?,
        ranges: WatchZoneRanges?,
        reading: WatchHeartRateReading?,
        now: Date
    ) -> WorkoutRunZone? {
        guard let run, !run.isDone, !run.isPaused, !run.isResting, var line = run.currentZone, let target = line.target,
              let range = ranges?.range(zone: target), let reading, reading.isFresh(at: now) else { return nil }
        line.bpm = reading.bpm
        line.low = range.lowerBound
        line.high = range.upperBound
        return line
    }

    /// The heart-rate line's rows that give way, last first: the reading, then the word.
    static let heartRateRows = 2

    /// Whether the cardio "Next" line keeps to one line, shrinking a little, before the heart rate gives way (owner,
    /// 2026-12-20, pick A for the 42 mm watch in Spanish). Only while the line shows and some of it is still on the
    /// page: with no reading, or once both rows have given way, "Next" wraps as before.
    static func nextKeepsToOneLine(showsHeartRate: Bool, rowsGivenWay: Int) -> Bool {
        showsHeartRate && rowsGivenWay < heartRateRows
    }
}

/// One heart-rate reading on the watch, in memory only (`WatchWorkoutSession.swift`).
struct WatchHeartRateReading: Equatable {
    /// How long a reading counts, as on the iPhone: after that the line about it goes, and nothing says why.
    static let freshSeconds: TimeInterval = 20
    /// Whole beats per minute.
    let bpm: Int
    /// When it arrived.
    let at: Date

    /// Whether it is recent enough to show at `now`.
    func isFresh(at now: Date) -> Bool {
        now.timeIntervalSince(at) <= Self.freshSeconds
    }
}
