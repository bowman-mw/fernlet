import Foundation
import FernletDomainModel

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

    /// Whether the outdoor `run` with a line being recorded needs location now, with the wrist down too: to its last
    /// cardio part, and past it while the person goes back to the start (watch plan step 10b, pick G).
    static func wantsLocation(for run: GuidedWorkoutRunState?, isGoingBack: Bool) -> Bool {
        guard let run, run.outdoor != nil, !run.isDone else { return false }
        return isGoingBack || GuidedOutdoorGate.wantsClaim(run)
    }

    // MARK: The heart-rate line on a cardio part

    /// The heart-rate numbers the watch holds for one workout, in its file until the workout ends (owner, 2026-12-20,
    /// pick A, in place of "memory only").
    struct HeldRanges: Codable, Hashable {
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

/// What the heart rate shows in the workout the watch carries (watch plan step 9, owner 2026-12-20, picks B, C and D),
/// by the iPhone's own rules: the lifts it stays high in (``GuidedRunHeartRate``, so the run offers to ease off), a zone
/// tap when it drifts out of a cardio part's range (``GuidedZoneNudgeTracker``), and for each cardio part the highest rate
/// held for 15 seconds (`SustainedHeartRate`), which leaves the watch with the finished workout.
///
/// In memory, fed by `WatchRunKeeper`; its summary goes into the carrier's file so a watch app that starts over keeps
/// it. Pure: the time comes from the caller.
struct WatchHeartRateFollower {
    /// What one reading asks of the watch.
    struct Heard: Equatable {
        /// The lifts the heart rate stayed high in, when the run has not marked all of them yet.
        var hotLifts: [String]?
        /// A zone tap is due, the heart rate having drifted this way. Only with "Zone nudges" on.
        var nudge: WorkoutRunZone.Band?
    }

    /// A cardio part: its step and round.
    private struct Part: Equatable {
        let stepID: UUID
        let set: Int
    }

    /// The part and the zone a zone tap is aimed at: a new one settles before a drift counts.
    private struct Aim: Equatable {
        let stepID: UUID
        let set: Int
        let zone: Int
    }

    /// What the heart rate showed so far in the run under way, as the finished workout carries it.
    private(set) var summary = GuidedWorkoutRunState.WatchHeartRate()
    /// The run being followed.
    private(set) var sessionID: UUID?
    private var shown = GuidedRunHeartRate()
    private var part: Part?
    private var sustained = SustainedHeartRate()
    private var tracker = GuidedZoneNudgeTracker()
    /// The part and zone the zone tap is aimed at.
    private var aim: Aim?
    private var lastReadingAt: Date?

    /// The lifts the heart rate stayed high in, once it has shown enough to say so.
    var hotLifts: [String] { shown.easing.hotLifts }

    /// The run moved on to `run`, or the numbers changed. A new run starts over from `kept`, what the carrier's file
    /// held of it.
    mutating func runChanged(to run: GuidedWorkoutRunState?, zones: WatchZoneRanges?, kept: GuidedWorkoutRunState.WatchHeartRate?,
                             at now: Date) {
        guard let run else { return }
        if run.sessionID != sessionID {
            self = WatchHeartRateFollower()
            sessionID = run.sessionID
            summary = kept ?? GuidedWorkoutRunState.WatchHeartRate()
        }
        shown.runChanged(to: run, lines: zones?.lines, at: now)
        let next = Self.part(of: run)
        if next != part {
            part = next
            sustained = SustainedHeartRate()
        }
        let nextAim = run.currentExercise.flatMap { step in
            run.currentZone?.target.map { Aim(stepID: step.id, set: run.currentSet, zone: $0) }
        }
        guard nextAim != aim else { return }
        aim = nextAim
        if nextAim != nil { tracker.retarget(at: now) }
    }

    /// A reading in `run`, judged against `zones`. Nothing without the iPhone's numbers, and nothing while paused.
    mutating func heard(_ reading: WatchHeartRateReading, in run: GuidedWorkoutRunState, zones: WatchZoneRanges?) -> Heard {
        guard let zones, run.sessionID == sessionID, !run.isDone else { return Heard() }
        defer { lastReadingAt = reading.at }
        if let lastReadingAt, reading.at.timeIntervalSince(lastReadingAt) > WatchHeartRateReading.freshSeconds {
            tracker.readingLost()
        }
        guard !run.isPaused else {
            tracker.retarget(at: reading.at)
            return Heard()
        }
        let target = run.cardioPartCounts ? run.currentZone?.target.flatMap { zones.range(zone: $0) } : nil
        // Without the lifting lines nothing counts as high: a cardio workout still has its range.
        shown.reading(reading.bpm, at: reading.at, lines: zones.lines ?? LiftHeartRateEasing.Lines(high: 0, restHigh: 0),
                      target: target)
        var heard = Heard()
        if !hotLifts.allSatisfy((run.easing?.hotLifts ?? []).contains) { heard.hotLifts = hotLifts }
        guard !run.isOnLift else { return heard }
        noteHeld(reading, cardioOnly: run.isCardioOnly)
        heard.nudge = nudge(reading, in: run, zones: zones)
        return heard
    }

    /// Adds the reading to the cardio part's highest held rate, and to whether the workout sat above its range.
    private mutating func noteHeld(_ reading: WatchHeartRateReading, cardioOnly: Bool) {
        guard let part else { return }
        let before = sustained.highest
        sustained.add(bpm: reading.bpm, at: reading.at)
        if let highest = sustained.highest, highest != before {
            summary.note(highest, stepID: part.stepID, set: part.set, at: reading.at)
        }
        // A tally that has counted enough judges the workout; before that, what the file kept stands.
        guard shown.tally.countedSeconds >= CardioTargetTally.minimumSeconds else { return }
        summary.cardioAboveTarget = cardioOnly && shown.tally.isAboveTarget ? true : nil
    }

    /// The zone tap due now, if any: the iPhone's rule (`GuidedZoneDirector.nudgeIfDue`), followed whatever the switch
    /// says, and given only with it on.
    private mutating func nudge(_ reading: WatchHeartRateReading, in run: GuidedWorkoutRunState, zones: WatchZoneRanges) -> WorkoutRunZone.Band? {
        guard let band = WatchSessionRules.heartRateLine(for: run, ranges: zones, reading: reading, now: reading.at)?.band,
              tracker.observe(inRange: band == .inRange, at: reading.at), zones.nudgesOn else { return nil }
        return band
    }

    /// The cardio part `run` is in, or nil off one.
    private static func part(of run: GuidedWorkoutRunState) -> Part? {
        guard run.isWorking || run.isResting, let exercise = run.currentExercise, exercise.segment != nil else { return nil }
        return Part(stepID: exercise.id, set: run.currentSet)
    }
}
