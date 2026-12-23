import Foundation

extension WatchBreath.Pattern {
    /// The iPhone's own pattern of the same name.
    var preset: BreathingPreset {
        switch self {
        case .box: .box
        case .relax: .relax
        }
    }
}

/// One slow-breathing session on the watch (watch plan step 11, pick I), told from the moment it began alone: which part of
/// the breath it is, how many seconds of it are left, when the wrist is tapped and when it ends. Nothing is counted, so it
/// is right after any pause in drawing, the wrist down included.
///
/// Compiled into the iPhone app too, whose tests run it. It asks its caller for the time.
struct WatchBreathingClock: Equatable {
    /// Where a session stands.
    struct Moment: Equatable {
        /// The parts begun since the start, from 0: a new number is a new part, also when the breath is held twice.
        let step: Int
        let phase: BreathPhase
        /// Whole seconds left of the part, never 0.
        let secondsLeft: Int
    }

    let pattern: WatchBreath.Pattern
    let minutes: Int
    let startedAt: Date

    /// Nil for a length there is no session of.
    init?(_ pattern: WatchBreath.Pattern, minutes: Int, startedAt: Date) {
        guard WatchBreath.lengths.contains(minutes) else { return nil }
        self.pattern = pattern
        self.minutes = minutes
        self.startedAt = startedAt
    }

    /// The iPhone's rule: whole breaths until the chosen length is reached, and the one under way then goes to its end.
    var breaths: Int { Int((Double(minutes) * 60 / breath).rounded(.up)) }
    /// When the last breath ends.
    var end: Date { startedAt.addingTimeInterval(Double(breaths) * breath) }

    /// Every tap on the wrist, soonest first: the iPhone's, spread over each breath in, and one as a breath out begins.
    var taps: [Date] {
        (0..<breaths).flatMap { round -> [Date] in
            var from = Double(round) * breath
            return pattern.preset.phases.flatMap { phase -> [Date] in
                defer { from += phase.seconds }
                return phase.tapOffsets.map { startedAt.addingTimeInterval(from + $0) }
            }
        }
    }

    /// Where the session stands at `date`. Before the start it is the first moment, and after the end the last.
    func moment(at date: Date) -> Moment {
        let phases = pattern.preset.phases
        // To the thousandth, so a look meant for a whole second doesn't fall just before it.
        let elapsed = min(max(0, (date.timeIntervalSince(startedAt) * 1_000).rounded() / 1_000), Double(breaths) * breath - 0.001)
        let round = Int(elapsed / breath)
        var left = elapsed - Double(round) * breath
        for (index, phase) in phases.enumerated() {
            guard left >= phase.seconds else {
                return Moment(step: round * phases.count + index, phase: phase, secondsLeft: Int((phase.seconds - left).rounded(.up)))
            }
            left -= phase.seconds
        }
        return Moment(step: (round + 1) * phases.count - 1, phase: phases[phases.count - 1], secondsLeft: 1)
    }

    /// Whether Fernlet was asleep over a moment due at `due` and woke at `now`: nobody was led through that breath, so the
    /// session was left, not finished.
    static func slept(over due: Date, until now: Date) -> Bool { now.timeIntervalSince(due) > 5 }

    private var breath: Double { pattern.preset.phases.reduce(0) { $0 + $1.seconds } }
}

extension WatchBreath {
    /// From its first breath to its last, which is a little longer than the minutes chosen: the breath under way when they
    /// are over goes to its end. Nil for one that makes no sense, or of a pattern this Fernlet doesn't know.
    var session: DateInterval? {
        guard let pattern = Pattern(rawValue: pattern),
              let clock = WatchBreathingClock(pattern, minutes: minutes, startedAt: endedAt) else { return nil }
        let length = clock.end.timeIntervalSince(clock.startedAt)
        return DateInterval(start: endedAt.addingTimeInterval(-length), end: endedAt)
    }
}
