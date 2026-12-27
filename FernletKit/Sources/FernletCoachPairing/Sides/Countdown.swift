/// How long each side waits. People have the time a code works; a device that has nothing to think about has seconds.
enum Wait {
    /// How long a code works.
    static let code = Duration.seconds(5 * 60)
    /// For a phone that has connected to say what it wants.
    static let firstWords = Duration.seconds(10)
    /// For the phone to uncover its number.
    static let opening = Duration.seconds(30)
    /// For the coach's device to save the phone's key and say so.
    static let finishing = Duration.seconds(30)
}

/// When something stops being good. A clock that goes backwards ends it at once: there is no telling how long it has been.
///
/// The readings are of the continuous clock, which goes on while the device sleeps and which nobody can set.
struct Countdown: Sendable {
    private let until: ContinuousClock.Instant
    private var last: ContinuousClock.Instant

    init(_ time: Duration, from now: ContinuousClock.Instant) { (until, last) = (now.advanced(by: time), now) }

    /// Looks at the clock. False from the last moment on.
    mutating func isGood(at now: ContinuousClock.Instant) -> Bool {
        guard now >= last, now < until else { return false }
        last = now
        return true
    }
}

/// Who has said that the safety codes are the same.
struct SaidSame: Equatable, Sendable {
    var here = false, there = false
    var both: Bool { here && there }
}
