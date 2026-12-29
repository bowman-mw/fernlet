import Foundation

/// Where the workout on this watch stands, in as little as the next-workout piece needs (watch plan step 11, pick D): the
/// watch app writes it to ``WatchShared`` as its run changes. Never a heart rate, a weight, a place or a distance.
nonisolated struct WatchWorkoutNow: Codable, Hashable, Sendable {
    /// The name of the workout ready to start; nil when there is none.
    var ready: String?
    /// The run under way.
    var running: Running?
    /// The workout last finished here, and the watch's day it was finished on.
    var done: Done?

    /// The step under way, by the name the workout shows.
    struct Running: Codable, Hashable, Sendable {
        var title: String
        var exercise: String
        /// Which set of how many; nil for a step with only one.
        var set: Int?
        var of: Int?
    }

    /// A workout that came to its natural end.
    struct Done: Codable, Hashable, Sendable {
        var title: String
        var dayKey: String
    }
}

/// What the next-workout piece says: the five of pick D.
nonisolated enum WatchNextWorkout: Hashable, Sendable {
    /// Its name, and "About 40 min" when the iPhone said how long.
    case ready(title: String, minutes: Int?)
    /// The exercise, and "Set 2 of 3" when it has more than one.
    case running(WatchWorkoutNow.Running)
    /// "Done for today".
    case done(title: String)
    case restDay
    /// "No workout ready".
    case nothing

    /// The one that applies on `dayKey`: a run under way first, then a workout ready to start, so a second one of the day
    /// is not hidden by the first, then the one done today, then the rest day. `list` is the one of `dayKey`.
    static func now(_ workout: WatchWorkoutNow?, list: WatchList?, dayKey: String) -> WatchNextWorkout {
        if let running = workout?.running { return .running(running) }
        if let ready = workout?.ready { return .ready(title: ready, minutes: list?.nextMinutes) }
        if let done = workout?.done, done.dayKey == dayKey { return .done(title: done.title) }
        return list?.isRestDay == true ? .restDay : .nothing
    }
}
