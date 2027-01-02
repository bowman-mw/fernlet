// PoolSwimPlanner.swift
// FernletDomainModel
//
// Builds the suggested pool swim (owner's picks 2026-12-11) and places it in the plan.
//
// - The plan carries a pool swim as one frozen descriptor line, "Pool swim - 30 min", in a cardio
//   session titled "Pool swim" (``WorkoutSessions/poolSwim``). The line is sized to the session length
//   (20/30/45/60 min, ``defaultMinutes`` with no limit) and is never timed by the guided runner: the
//   swim is a card to read, and the phone stays in the bag.
// - The card's sets are drawn from that line, the pool length and the day, by ``workout(minutes:
//   poolLength:intensity:dayKey:)``: deterministic templates — an easy warm-up, one drill set, a main
//   set at steady effort with rest given in seconds (no pace is known, so no send-offs), an easy
//   cool-down. The main set's shape and the drill change with the date, so it is not the same swim
//   every time. Every distance is a multiple of 50 in the pool's unit, so a whole number of lengths
//   in a 25 yd, 25 m or 50 m pool, and the estimate never runs past the minutes.
// - The pace assumed is an easy recreational one (2:30 per 100 yd, about 2:44 per 100 m): Workout
//   setup's level is how long someone has lifted, not how they swim, so it is not read.
// - A swimmer — sport prep with swimming as the sport — gets one pool day in each round of their
//   split (``withPoolDays(_:)``), between the first and second half of the gym days, which all stay.

import Foundation

/// The deterministic pool swim generator and its place in the planner.
public nonisolated enum PoolSwimPlanner {

    /// The FROZEN English session title and plan-line head: stored as a session name and a plan line,
    /// matched by the rotation. Screens draw ``WorkoutSessionNames`` and ``WorkoutPlanLine``.
    public static let sessionTitle = PoolSwimLine.sessionTitle
    /// The minutes a pool swim is planned for when the session length has no limit.
    public static let defaultMinutes = 45
    /// The shortest and longest swim built, in minutes.
    static let minuteRange = 10...120
    /// Every distance is a multiple of this — a whole number of lengths in each pool.
    static let block = 50
    /// The assumed easy recreational pace, in seconds per 100 of the pool's unit.
    static let yardPacePer100 = 150
    static let metrePacePer100 = 164
    /// How much slower than that pace an easy swim and a drill go, in percent.
    static let easyPercent = 115
    static let drillPercent = 135
    /// Rest between drill repeats, in seconds.
    static let drillRestSeconds = 15
    /// The most repeats one line holds, and the most blocks one continuous swim holds.
    static let maxReps = 30
    static let maxContinuousBlocks = 40

    /// One main-set shape: repeats of `blocks` × 50, `restSeconds` apart, in `stroke`.
    struct MainShape {
        let blocks: Int
        let restSeconds: Int
        let stroke: PoolSwimStroke
    }

    /// The main sets, one a day in turn: 50s, 100s, 200s, then 100s of the swimmer's choice.
    static let mainShapes = [
        MainShape(blocks: 1, restSeconds: 15, stroke: .free),
        MainShape(blocks: 2, restSeconds: 20, stroke: .free),
        MainShape(blocks: 4, restSeconds: 30, stroke: .free),
        MainShape(blocks: 2, restSeconds: 20, stroke: .choice),
    ]

    // MARK: - The plan line

    /// The plan line for a swim of `minutes`: "Pool swim - 30 min". FROZEN English plan text.
    public static func descriptor(minutes: Int) -> String {
        "\(sessionTitle) - \(minutes) min"
    }

    /// Whether `line` is a pool swim's plan line.
    public static func isPoolSwimLine(_ line: String) -> Bool {
        PoolSwimLine.isPoolSwimLine(line)
    }

    /// The minutes a planned session swims, or nil when it is not a pool swim.
    public static func minutes(in session: WorkoutProgram.SessionSuggestion) -> Int? {
        guard session.kind == .cardio, let line = session.exercises.first?.name, isPoolSwimLine(line) else { return nil }
        return WorkoutProgram.descriptorMinutes(in: line)
    }

    /// Whether a logged row is a swim that does a swimmer's pool day: a Pool Swim or an Open Water
    /// Swim, however it was named or wherever it came from.
    public static func countsAsPoolDay(_ workout: Workout) -> Bool {
        workout.activityType == .swimmingPool || workout.activityType == .swimmingOpenWater
    }

    /// Whether a planned session is a pool swim, drawn as the swim card rather than as rows.
    public static func isPoolSwim(_ session: WorkoutProgram.SessionSuggestion) -> Bool {
        minutes(in: session) != nil
    }

    /// `line` sized to the session length when it is a pool swim's: the length's minutes, or
    /// ``defaultMinutes`` with no limit. Any other line comes back unchanged.
    static func sized(_ line: String, length: WorkoutSessionLength) -> String {
        guard isPoolSwimLine(line) else { return line }
        return descriptor(minutes: length.minutes ?? defaultMinutes)
    }

    // MARK: - Swimmers' plans

    /// Whether the person trains for swimming: the sport-prep goal, with swimming (pool or open water)
    /// the first sport Workout setup names.
    public static func swimsAsSport(profile: WorkoutProfile, goal: GoalType) -> Bool {
        guard goal == .sportsPrep, let sport = WorkoutSportActivity.sport(named: profile.sport, region: nil) else { return false }
        return sport == .swimmingPool || sport == .swimmingOpenWater
    }

    /// `split` as the planner walks it for this person: with one pool day a round for a swimmer
    /// (``swimsAsSport(profile:goal:)``), unchanged for everyone else.
    public static func plannedSplit(_ split: TrainingSplit, profile: WorkoutProfile, goal: GoalType) -> TrainingSplit {
        swimsAsSport(profile: profile, goal: goal) ? withPoolDays(split) : split
    }

    /// `split` with one pool swim day added after the first half of its days (Day 1, Day 2, Pool swim,
    /// Day 3, Day 4), so it sits between gym days. Every gym day stays; a split that already has a pool
    /// day comes back unchanged.
    public static func withPoolDays(_ split: TrainingSplit) -> TrainingSplit {
        let hasPool = split.days.contains { day in day.sessions.contains { $0.title == sessionTitle } }
        guard !hasPool else { return split }
        var days = split.days
        let index = (days.count + 1) / 2
        days.insert(WorkoutSplitDay(title: sessionTitle, sessions: [WorkoutSessions.poolSwim]), at: index)
        return TrainingSplit(id: split.id, name: split.name, specificity: split.specificity,
                             goalFit: split.goalFit, days: days)
    }

    // MARK: - The swim

    /// A number for the day that moves on by one from one day to the next within a month, read from a
    /// "yyyy-MM-dd" key; 0 for a key it cannot read.
    public static func daySeed(_ dayKey: String) -> Int {
        let parts = dayKey.split(separator: "-").prefix(3).compactMap { Int($0) }
        guard parts.count == 3 else { return 0 }
        return max(0, parts[0] * 372 + (parts[1] - 1) * 31 + (parts[2] - 1))
    }

    /// The swim for `minutes` in a pool of `poolLength` on the day `dayKey`, at today's `intensity`.
    ///
    /// The time splits as a fifth warm-up, a fifth drills, half main set and a tenth cool-down, each
    /// filled with whole 50s at the assumed pace and rounded down; if the floors still run long, the
    /// main set, then the drills, give up repeats until the estimate fits, and time the rounding left
    /// over goes to more main-set repeats. The same inputs always build the same swim.
    public static func workout(minutes: Int, poolLength: PoolLength, intensity: WorkoutIntensity,
                               dayKey: String) -> PoolSwimWorkout {
        let budget = min(max(minutes, minuteRange.lowerBound), minuteRange.upperBound) * 60
        let pace = poolLength.isYards ? yardPacePer100 : metrePacePer100
        let seed = daySeed(dayKey)
        let drill = PoolSwimDrill.allCases[(seed * 3) % PoolSwimDrill.allCases.count]
        let shape = mainShapes[seed % mainShapes.count]
        var sets = [
            continuous(.warmUp, seconds: budget * 20 / 100, pace: pace),
            repeats(.drills, seconds: budget * 20 / 100, distance: block, restSeconds: drillRestSeconds,
                    secondsPerBlock: swimSeconds(block, pace: pace, percent: drillPercent), drill: drill),
            mainSet(seconds: budget * 50 / 100, pace: pace, shape: shape, intensity: intensity),
            continuous(.coolDown, seconds: budget * 10 / 100, pace: pace),
        ]
        fit(&sets, budget: budget)
        return PoolSwimWorkout(poolLength: poolLength, intensity: intensity, sets: sets)
    }

    /// Seconds to swim `distance` at `pace` (per 100) slowed to `percent`.
    static func swimSeconds(_ distance: Int, pace: Int, percent: Int) -> Int {
        distance * pace * percent / 10_000
    }

    /// One easy continuous swim filling about `seconds`: whole 50s, at least one.
    static func continuous(_ part: PoolSwimPart, seconds: Int, pace: Int) -> PoolSwimSet {
        let perBlock = max(1, swimSeconds(block, pace: pace, percent: easyPercent))
        let blocks = min(max(seconds / perBlock, 1), maxContinuousBlocks)
        return PoolSwimSet(part: part, reps: 1, distance: blocks * block, estimatedSeconds: blocks * perBlock)
    }

    /// Repeats of `distance` filling about `seconds`, `restSeconds` apart: at least one.
    static func repeats(_ part: PoolSwimPart, seconds: Int, distance: Int, restSeconds: Int, secondsPerBlock: Int,
                        drill: PoolSwimDrill? = nil, stroke: PoolSwimStroke? = nil) -> PoolSwimSet {
        let perRep = max(1, secondsPerBlock * (distance / block) + restSeconds)
        let reps = min(max(seconds / perRep, 1), maxReps)
        return PoolSwimSet(part: part, reps: reps, distance: distance, restSeconds: restSeconds,
                           drill: drill, stroke: stroke, estimatedSeconds: reps * perRep)
    }

    /// The main set in today's shape: steady (a little easier and with ten seconds more rest on a
    /// light day, a little stronger on a hard one). When fewer than two of today's repeats fit, it
    /// swims 50s instead.
    static func mainSet(seconds: Int, pace: Int, shape: MainShape, intensity: WorkoutIntensity) -> PoolSwimSet {
        let percent = intensity == .light ? 105 : (intensity == .hard ? 95 : 100)
        let rest = shape.restSeconds + (intensity == .light ? 10 : 0)
        let perBlock = swimSeconds(block, pace: pace, percent: percent)
        let set = repeats(.main, seconds: seconds, distance: shape.blocks * block, restSeconds: rest,
                          secondsPerBlock: perBlock, stroke: shape.stroke)
        guard set.reps < 2, shape.blocks > 1 else { return set }
        return repeats(.main, seconds: seconds, distance: block, restSeconds: rest, secondsPerBlock: perBlock,
                       stroke: shape.stroke)
    }

    /// Takes repeats off the main set, then the drills, while the estimate runs past `budget`
    /// seconds (each keeps at least one), then gives the main set back the repeats the rounding left
    /// room for. Bounded by ``maxReps`` per line.
    static func fit(_ sets: inout [PoolSwimSet], budget: Int) {
        for part in [PoolSwimPart.main, .drills] {
            guard let index = sets.firstIndex(where: { $0.part == part }) else { continue }
            let perRep = sets[index].estimatedSeconds / max(sets[index].reps, 1)
            for _ in 0..<maxReps {
                let total = sets.reduce(0) { $0 + $1.estimatedSeconds }
                guard total > budget, sets[index].reps > 1 else { break }
                sets[index].reps -= 1
                sets[index].estimatedSeconds = sets[index].reps * perRep
            }
        }
        guard let main = sets.firstIndex(where: { $0.part == .main }) else { return }
        let perRep = sets[main].estimatedSeconds / max(sets[main].reps, 1)
        for _ in 0..<maxReps {
            let total = sets.reduce(0) { $0 + $1.estimatedSeconds }
            guard total + perRep <= budget, sets[main].reps < maxReps else { break }
            sets[main].reps += 1
            sets[main].estimatedSeconds = sets[main].reps * perRep
        }
    }
}

extension WorkoutSessions {
    /// A pool swim (``PoolSwimPlanner``): a cardio session whose one line the planner sizes to the
    /// session length and the app draws as the swim card. The 45 here is the no-limit length.
    public static let poolSwim = WorkoutSessionTemplate(
        title: PoolSwimPlanner.sessionTitle, kind: .cardio,
        conditioning: PoolSwimPlanner.descriptor(minutes: PoolSwimPlanner.defaultMinutes))
}
