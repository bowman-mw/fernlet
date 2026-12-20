// CardioLadder.swift
// FernletDomainModel
//
// Cardio that builds up (watch plan step 5, section D, owner-approved 2026-12-19). Easy cardio, steady
// cardio and intervals each have their own short list of steps, and the next one follows from how the last
// ones went. Nothing is stored: today's step is worked out from the logged workouts every time, so deleting a
// workout undoes what it did.
//
// Where two of the approved rules meet, the gentler one wins:
// - a workout stopped early counts as Tough, whatever the answer was;
// - three weeks off takes a step off and drops a step up the last workout had earned;
// - a light day is one step below the last one, without a step up first;
// - on a day with two of a kind, the gentler of the two counts.
// Heart rate can only hold a step up back.

import Foundation

/// The steps of a cardio session that builds up, and which one today's plan uses.
///
/// Pure. The plan's line is frozen English (``line(for:step:)``); screens draw it through ``WorkoutPlanLine``.
/// Steps are never shown to the person as numbers.
public nonisolated enum CardioLadder {

    // MARK: The steps

    /// The three kinds of cardio that build up. Each moves on its own.
    public enum Kind: CaseIterable, Sendable {
        case easy, steady, intervals
    }

    /// The shape of one interval step, in whole minutes.
    public struct IntervalShape: Equatable, Sendable {
        /// How many times the hard and easy parts repeat.
        public let rounds: Int
        /// Minutes of each hard part.
        public let hard: Int
        /// Minutes of each easy part.
        public let easy: Int

        /// The whole session in minutes.
        public var minutes: Int { rounds * (hard + easy) }
        /// The plan-text clause: "8 × 1 min hard / 1 min easy". FROZEN.
        public var clause: String { "\(rounds) × \(hard) min hard / \(easy) min easy" }
    }

    /// Easy cardio's minutes, step 1 first. It stays at 40.
    static let easyMinutes = [15, 20, 25, 30, 35, 40]
    /// Steady cardio's minutes, step 1 first.
    static let steadyMinutes = [25, 30, 35, 40, 45, 50, 60]
    /// The interval shapes, step 1 first.
    static let intervalShapes = [
        IntervalShape(rounds: 6, hard: 1, easy: 2), IntervalShape(rounds: 8, hard: 1, easy: 2),
        IntervalShape(rounds: 8, hard: 1, easy: 1), IntervalShape(rounds: 10, hard: 1, easy: 1),
        IntervalShape(rounds: 6, hard: 2, easy: 2), IntervalShape(rounds: 5, hard: 3, easy: 2),
        IntervalShape(rounds: 4, hard: 4, easy: 3),
    ]

    /// Days between two steps up of one kind, at least.
    static let daysBetweenRises = 7
    /// Days without a kind that take one step off it.
    static let daysOff = 21
    /// Workouts in a row that make a pattern: Good, Tough, or shorter than the step.
    static let inARow = 2
    /// The share of a session (of its hard parts, for intervals) that must be done for it not to count as stopped early.
    static let doneShare = 0.95
    /// The workouts of one kind read back at most, the newest ones.
    static let maxEntries = 2_000

    /// How many steps `kind` has.
    public static func stepCount(of kind: Kind) -> Int {
        switch kind {
        case .easy: easyMinutes.count
        case .steady: steadyMinutes.count
        case .intervals: intervalShapes.count
        }
    }

    /// Where `kind` starts: step 1 for a beginner, the length every plan had before this for anyone else.
    public static func startStep(of kind: Kind, isBeginner: Bool) -> Int {
        guard !isBeginner else { return 1 }
        switch kind {
        case .easy: return 2
        case .steady: return 4
        case .intervals: return 3
        }
    }

    /// `step` kept inside `kind`'s steps.
    static func bounded(_ step: Int, of kind: Kind) -> Int {
        min(max(1, step), stepCount(of: kind))
    }

    /// The minutes of `kind`'s step, its easy parts included.
    public static func minutes(for kind: Kind, step: Int) -> Int {
        let index = bounded(step, of: kind) - 1
        switch kind {
        case .easy: return easyMinutes[index]
        case .steady: return steadyMinutes[index]
        case .intervals: return intervalShapes[index].minutes
        }
    }

    /// The generic plan line for `kind`'s step: "Easy cardio - 25 min". FROZEN.
    public static func line(for kind: Kind, step: Int) -> String {
        switch kind {
        case .easy, .steady: "\(head(of: kind)) - \(minutes(for: kind, step: step)) min"
        case .intervals: "\(head(of: kind)) - \(intervalShapes[bounded(step, of: kind) - 1].clause)"
        }
    }

    /// The frozen label of `kind`'s generic line, which is also its session's title.
    static func head(of kind: Kind) -> String {
        switch kind {
        case .easy: "Easy cardio"
        case .steady: "Steady cardio"
        case .intervals: "Intervals"
        }
    }

    // MARK: Reading a line

    /// The kind a plan line asks for, generic ("Easy cardio - 20 min") or on a machine ("Rowing machine -
    /// 20 min easy"); nil for every other line, including a walk and drills.
    public static func kind(of line: String) -> Kind? {
        guard let parts = WorkoutTimedSessions.split(line) else { return nil }
        let isMachine = WorkoutCardioMachines.machineNames.contains(parts.label)
        switch WorkoutTimedSessions.classify(line) {
        case .intervals:
            // "Conditioning intervals - 12 min" names a length, not a shape.
            guard WorkoutTimedSessions.intervals(in: parts.clause) != nil else { return nil }
            return isMachine || parts.label == head(of: .intervals) ? .intervals : nil
        case .steady(_, let pace):
            if isMachine { return pace == .easy ? .easy : .steady }
            if parts.label == head(of: .easy) { return .easy }
            return parts.label == head(of: .steady) ? .steady : nil
        case .mobilityFlow, .gentleStretch, nil:
            return nil
        }
    }

    /// The step a line of `kind` is at: the highest one no longer than the line, so a session cut to the
    /// chosen length reads as the step it came down to. Nil for an interval shape that is none of the steps.
    static func step(of line: String, kind: Kind) -> Int? {
        switch kind {
        case .easy, .steady:
            guard let minutes = WorkoutProgram.descriptorMinutes(in: line) else { return nil }
            let lengths = kind == .easy ? easyMinutes : steadyMinutes
            return max(1, lengths.filter { $0 <= minutes }.count)
        case .intervals:
            guard let clause = WorkoutTimedSessions.split(line)?.clause,
                  let shape = WorkoutTimedSessions.intervals(in: clause) else { return nil }
            return intervalShapes.firstIndex { WorkoutTimedSessions.intervals(in: $0.clause) == shape }.map { $0 + 1 }
        }
    }

    /// The seconds a line's parts last in all; nil for a line that isn't timed cardio.
    static func seconds(of line: String) -> Int? {
        let total = segments(of: line).reduce(0) { $0 + $1.seconds }
        return total > 0 ? total : nil
    }

    /// A line's timed parts, in order.
    private static func segments(of line: String) -> [CardioSegment] {
        guard let timed = WorkoutTimedSessions.classify(line) else { return [] }
        return WorkoutTimedSessions.segments(for: timed, descriptor: line)
    }
}

// MARK: - What was logged

public nonisolated extension CardioLadder {

    /// What a logged workout says about the next one, the gentlest first.
    enum Outcome: Int, Comparable, Sendable {
        /// Tough, or stopped early.
        case tough
        /// No answer, or an answer that may not add a step: the same again.
        case same
        case good
        case easy

        public static func < (lhs: Outcome, rhs: Outcome) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// One logged guided cardio workout, as far as the steps need it.
    struct Entry: Equatable, Sendable {
        public let kind: Kind
        /// The step its plan line was at.
        public let step: Int
        /// The length its plan line asked for, in seconds.
        public let seconds: Int
        /// Whole days before the day being planned.
        public let daysAgo: Int
        public let outcome: Outcome
        /// A light day, which counts neither way.
        public let isLight: Bool

        /// Creates an entry.
        public init(kind: Kind, step: Int, seconds: Int, daysAgo: Int, outcome: Outcome, isLight: Bool = false) {
            self.kind = kind
            self.step = step
            self.seconds = seconds
            self.daysAgo = daysAgo
            self.outcome = outcome
            self.isLight = isLight
        }

        /// Reads a logged workout, or nil when it isn't a guided cardio session of one of the kinds.
        ///
        /// A run of a planned workout is read from the plan's own lines. A lifting session with cardio at the
        /// end isn't one, and neither is cardio typed in by hand.
        public init?(_ workout: Workout, daysAgo: Int) {
            guard workout.loggedFromGuidedSession == true, workout.type == .cardio, daysAgo >= 0 else { return nil }
            let lines = (workout.plannedExercises ?? workout.exercises).split(whereSeparator: \.isNewline)
            guard let line = lines.lazy.map({ $0.trimmingCharacters(in: .whitespaces) })
                .first(where: { CardioLadder.kind(of: $0) != nil }),
                let kind = CardioLadder.kind(of: line), let step = CardioLadder.step(of: line, kind: kind),
                let seconds = CardioLadder.seconds(of: line) else { return nil }
            self.init(kind: kind, step: step, seconds: seconds, daysAgo: daysAgo,
                      outcome: CardioLadder.outcome(of: workout, line: line), isLight: workout.intensity == .light)
        }
    }

    /// What `workout` says about the next one of its kind.
    ///
    /// Easy and Good count only when the log has the parts that were done, so a workout ticked off without
    /// being timed never adds a step, and only when the heart rate stayed at or under the target.
    static func outcome(of workout: Workout, line: String) -> Outcome {
        if stoppedEarly(workout.cardioPartResults, line: line) { return .tough }
        guard let feel = workout.cardioFeel else { return .same }
        if feel == .tough { return .tough }
        guard workout.cardioAboveTarget != true, workout.cardioPartResults != nil else { return .same }
        return feel == .easy ? .easy : .good
    }

    /// Whether the parts done fall short of the line. Intervals go by their hard parts, since cutting a
    /// recovery short isn't stopping early. False when the log has no parts, which says nothing either way.
    static func stoppedEarly(_ parts: [CardioPartResult]?, line: String) -> Bool {
        guard let parts, !parts.isEmpty else { return false }
        let planned = segments(of: line)
        let hard = planned.filter { $0.pace == .hard }
        let needed = (hard.isEmpty ? planned : hard).reduce(0) { $0 + $1.seconds }
        let counted = hard.isEmpty ? parts : parts.filter { $0.pace == .hard }
        let done = counted.reduce(0) { $0 + $1.seconds }
        return Double(done) < Double(needed) * doneShare
    }

    /// The cardio entries in `days`, oldest first, for a plan on `today`. Pass days before today only, so
    /// today's plan stays put once its own session is logged; a day that isn't is left out.
    static func entries(in days: [(date: Date, workouts: [Workout])], today: Date, calendar: Calendar = .current) -> [Entry] {
        let start = calendar.startOfDay(for: today)
        var entries: [Entry] = []
        for day in days {
            let from = calendar.startOfDay(for: day.date)
            guard let daysAgo = calendar.dateComponents([.day], from: from, to: start).day, daysAgo > 0 else { continue }
            entries += day.workouts.compactMap { Entry($0, daysAgo: daysAgo) }
        }
        return entries.enumerated()
            .sorted { $0.element.daysAgo == $1.element.daysAgo ? $0.offset < $1.offset : $0.element.daysAgo > $1.element.daysAgo }
            .map(\.element)
    }
}

// MARK: - Today's step

public nonisolated extension CardioLadder {

    /// What today allows.
    struct Today: Sendable {
        public var isBeginner: Bool
        /// A light day: one step down.
        public var isLight: Bool
        /// A sore ankle, knee or hip: no step up.
        public var isSore: Bool
        /// The workout length the person chose, in minutes; nil for no limit.
        public var limitMinutes: Int?

        /// Creates today's conditions.
        public init(isBeginner: Bool = false, isLight: Bool = false, isSore: Bool = false, limitMinutes: Int? = nil) {
            self.isBeginner = isBeginner
            self.isLight = isLight
            self.isSore = isSore
            self.limitMinutes = limitMinutes
        }
    }

    /// The step of `kind` for today, worked out from `entries` (oldest first). The chosen length caps
    /// intervals here, at the highest step that fits; for the other two the plan cuts the minutes it names
    /// (``WorkoutSessionBudget/capped(_:length:)``).
    static func step(for kind: Kind, entries: [Entry], today: Today) -> Int {
        var standing = Standing(kind: kind, step: startStep(of: kind, isBeginner: today.isBeginner))
        for entry in counted(entries, kind: kind) { standing.record(entry) }
        standing.settle(daysAgo: 0)
        var step = standing.step
        if today.isLight {
            step = bounded(step - 1, of: kind)
        } else if !today.isSore, standing.mayRise(daysAgo: 0) {
            step = bounded(step + 1, of: kind)
        }
        guard kind == .intervals, let limit = today.limitMinutes else { return step }
        let fitting = (1...step).last { minutes(for: kind, step: $0) <= limit }
        return fitting ?? 1
    }

    /// The entries of `kind` that count, one a day, oldest first: light days are left out, and a day with two
    /// keeps the gentler outcome and the longer step.
    internal static func counted(_ entries: [Entry], kind: Kind) -> [Entry] {
        var days: [Entry] = []
        for entry in entries.lazy.filter({ $0.kind == kind && !$0.isLight }).suffix(maxEntries) {
            guard let last = days.last, last.daysAgo == entry.daysAgo else {
                days.append(entry)
                continue
            }
            days[days.count - 1] = Entry(
                kind: kind, step: max(last.step, entry.step), seconds: max(last.seconds, entry.seconds),
                daysAgo: entry.daysAgo, outcome: min(last.outcome, entry.outcome)
            )
        }
        return days
    }

    /// Where one kind stands after the workouts read so far.
    internal struct Standing {
        let kind: Kind
        /// The step the next workout repeats, a step up not yet taken left out.
        private(set) var step: Int
        private var goods = 0
        private var toughs = 0
        private var shorts = 0
        /// The last workout earned a step up.
        private var earnedRise = false
        /// When the last step up was first done, and when the last workout was.
        private var lastRise: Int?
        private var last: Int?

        init(kind: Kind, step: Int) {
            self.kind = kind
            self.step = step
        }

        /// Whether a workout on this day takes the step up the last one earned.
        func mayRise(daysAgo: Int) -> Bool {
            guard earnedRise, step < CardioLadder.stepCount(of: kind) else { return false }
            guard let lastRise else { return true }
            return lastRise - daysAgo >= CardioLadder.daysBetweenRises
        }

        /// Takes off the steps that are due by this day: two Tough in a row, and three weeks off.
        mutating func settle(daysAgo: Int) {
            if toughs >= CardioLadder.inARow { fall() }
            if let last, last - daysAgo >= CardioLadder.daysOff { fall() }
        }

        private mutating func fall() {
            step = CardioLadder.bounded(step - 1, of: kind)
            (goods, toughs, shorts, earnedRise) = (0, 0, 0, false)
        }

        /// Reads the next workout. A step up is taken only once a workout at the higher step is logged, so
        /// one that was held back (a sore knee, the week's limit, a short day) is never counted as taken.
        mutating func record(_ entry: Entry) {
            if last == nil {
                // Someone already doing less than the starting length goes on from there.
                step = min(step, entry.step)
            } else {
                settle(daysAgo: entry.daysAgo)
            }
            if entry.step > step, mayRise(daysAgo: entry.daysAgo) {
                step = CardioLadder.bounded(step + 1, of: kind)
                lastRise = entry.daysAgo
                goods = 0
            }
            note(entry.outcome, isShort: cameUpShort(entry.step))
            last = entry.daysAgo
        }

        /// Whether a workout was shorter than its step, so it can't earn the next one. The second in a row
        /// moves the step down to what was done, so lifting a length limit never brings back a big jump.
        private mutating func cameUpShort(_ done: Int) -> Bool {
            guard done < step else {
                shorts = 0
                return false
            }
            shorts += 1
            guard shorts >= CardioLadder.inARow else { return true }
            step = done
            shorts = 0
            return false
        }

        private mutating func note(_ outcome: Outcome, isShort: Bool) {
            toughs = outcome == .tough ? toughs + 1 : 0
            goods = outcome == .good && !isShort ? goods + 1 : 0
            earnedRise = !isShort && (outcome == .easy || goods >= CardioLadder.inARow)
        }
    }

    // MARK: Against last time

    /// How today's session compares with the last one of its kind.
    enum Change: Equatable, Sendable {
        case more, less
    }

    /// Whether `line` is longer or shorter than the last logged workout of its kind, light days included; nil
    /// when the length is the same, nothing of the kind was logged, or the line isn't one of the kinds.
    ///
    /// Intervals can get harder and shorter at once (8 × 1 min with a 2-minute rest, then with 1), and then
    /// neither word would be true, so that says nothing.
    static func change(to line: String, entries: [Entry]) -> Change? {
        guard let kind = kind(of: line), let seconds = seconds(of: line),
              let before = entries.last(where: { $0.kind == kind }), before.seconds != seconds else { return nil }
        let isLonger = seconds > before.seconds
        if kind == .intervals {
            guard let step = step(of: line, kind: kind), step != before.step, (step > before.step) == isLonger else { return nil }
        }
        return isLonger ? .more : .less
    }
}

public nonisolated extension InjuryLimits {
    /// Whether cardio should not build up today: a sore ankle, knee or hip, mild or severe, or walking and
    /// running avoided outright.
    var holdsCardioBack: Bool {
        barsWalking || !mildAreas.isDisjoint(with: Self.walkingAreas)
    }
}
