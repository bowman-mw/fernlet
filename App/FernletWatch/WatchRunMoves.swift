import Foundation
import FernletDomainCore

/// The rules behind the watch's workout screens (watch plan step 8): what "Skip" does now, how the Crown moves a
/// number, when a lift's last rep is asked about, and which exercises the list shows.
///
/// Pure values over the shared run, compiled into the iPhone app too, whose tests run them. The screens decide
/// nothing of their own. Every moment comes from the caller.
extension GuidedWorkoutRunState {
    /// Whether this workout is cardio and nothing else: timed cardio parts, and no counted lift. It decides
    /// which one question the finish screen asks, on the iPhone and the watch.
    ///
    /// A held plank or carry in the lifting part is a lift. A warm-up, activation work, a cool-down, a stretch
    /// (wherever a coach's plan put it) and a line that is only marked done are not. Not in the widgets' shared
    /// file, which cannot look an exercise up in the catalog.
    var isCardioOnly: Bool {
        exercises.contains { $0.segment != nil } && !exercises.contains { Self.isCountedLift($0) }
    }

    /// Whether a step is a lift with sets. An exercise the catalog doesn't know counts as one: on the watch, which
    /// carries no catalog, each one does (`DeviceExerciseCatalog`).
    private static func isCountedLift(_ step: Exercise) -> Bool {
        guard step.segment == nil, step.block == BlockToken.lifting, step.sets >= 1 else { return false }
        switch DeviceExerciseCatalog.modality(ofExerciseNamed: step.name) {
        case .mobility, .cardio: return false
        case .strength, .power, .balance, nil: return true
        }
    }

    /// Whether the current step is one countdown and nothing to count: a stretch, a balance hold, a cardio part.
    var isOneHold: Bool { currentExercise?.holdSeconds != nil && (currentExercise?.sets ?? 0) <= 1 }

    /// The reps the current set counts, or its drop: the person's own number, else the plan's. Nil for a step not
    /// counted so.
    var repsOfCurrentSet: Int? {
        guard let exercise = currentExercise, exercise.holdSeconds == nil, exercise.tracking != nil else { return nil }
        return drop?.reps ?? exercise.reps(ofSet: currentSet)
    }

    /// Writes the current set's reps, or its drop's, leaving every other set's as they are.
    mutating func setRepsOfCurrentSet(_ reps: Int) {
        guard drop == nil else { return setDropReps(reps) }
        guard let exercise = currentExercise, let tracking = exercise.tracking else { return }
        var sets = tracking.actualReps ?? []
        // The drops logged so far are rows of their own.
        let missing = totalSetsForCurrent + (tracking.actualDrops ?? []).filter { $0 }.count - sets.count
        if missing > 0 { sets += Array(repeating: tracking.targetReps, count: missing) }
        guard let row = Tracking.row(ofSet: currentSet, drops: tracking.actualDrops), sets.indices.contains(row) else { return }
        sets[row] = reps
        setActualReps(sets, forExercise: exercise.id)
    }

    /// The lift "How was the last rep?" asks about after the run moved from `before` to this: the one whose last set
    /// was just done, or the first lift of the superset that was. Never for a skipped lift, a warm-up set or a max
    /// attempt, as on the iPhone.
    func liftToAskAbout(after before: GuidedWorkoutRunState) -> UUID? {
        guard before.isWorking, justDoneLift != before.justDoneLift else { return nil }
        return lastRepLifts.first { $0.tracking?.effortRaw == nil }?.id
    }

    /// The lift of the same superset to ask about after `lift`: the next one with no answer. Nil when `lift` was the
    /// last, and outside a superset.
    func liftToAskAbout(next lift: UUID) -> UUID? {
        let lifts = lastRepLifts
        guard let place = lifts.firstIndex(where: { $0.id == lift }) else { return nil }
        return lifts.dropFirst(place + 1).first { $0.tracking?.effortRaw == nil }?.id
    }

    /// The rep after the last one `lift`'s last set got: the one "Missed" is about.
    static func nextRep(of lift: Exercise) -> Int {
        (lift.reps(ofSet: max(1, lift.sets)) ?? 0) + 1
    }

    /// Which note the current set needs read first: a test set's or a max attempt's, once for each lift. Nil for
    /// any other set.
    var checkNote: String? {
        guard let exercise = currentExercise, let raw = exercise.tracking?.calibrationRaw,
              raw == CalibrationToken.test || raw == CalibrationToken.attempt else { return nil }
        return raw + exercise.name
    }

    /// Whole minutes from the start to the finish, pauses left out, and at least one. Nil for a run not finished.
    var minutesTaken: Int? {
        guard let startedAt, let finishedAt else { return nil }
        return max(1, (Int(finishedAt.timeIntervalSince(startedAt)) - (pausedSeconds ?? 0)) / 60)
    }
}

extension GuidedWorkoutRunState.Tracking {
    /// Where a lift with no weight yet and no known gear starts: an empty bar, a light dumbbell, a light stack.
    var firstWeight: Double {
        let pounds = unitRaw != LoadUnit.kg.rawValue
        switch equipmentRaw {
        case Equipment.barbell.rawValue: return pounds ? 45 : 20
        case Equipment.dumbbell.rawValue, Equipment.kettlebell.rawValue: return pounds ? 10 : 4
        default: return pounds ? 20 : 10
        }
    }
}

/// What the one skip button does at this point of the run: the iPhone's own choice, in its order.
enum WatchRunSkip: Equatable {
    case warmUp, cardio, finishEarly, coolDown, warmUpSets
    /// The drop after a set: left out, and on to what follows.
    case drop
    /// The last lift: the workout finishes with it, so the person is asked first.
    case lastLift
    case exercise

    /// Nil when there is nothing to skip to.
    init?(_ run: GuidedWorkoutRunState) {
        if run.isOnDrop {
            self = .drop
        } else if run.canSkipBlock {
            switch run.currentBlock {
            case GuidedWorkoutRunState.BlockToken.warmUp: self = .warmUp
            case GuidedWorkoutRunState.BlockToken.coolDown: self = .coolDown
            default: self = run.hasStepAfterCurrentBlock && run.currentBlock == GuidedWorkoutRunState.BlockToken.cardio ? .cardio : .finishEarly
            }
        } else if run.canSkipWarmUpSets {
            self = .warmUpSets
        } else if run.canSkipAndFinish {
            self = .lastLift
        } else if run.canSkipToNextExercise {
            self = .exercise
        } else {
            return nil
        }
    }

    func apply(to run: inout GuidedWorkoutRunState, now: Date) {
        switch self {
        case .warmUp, .cardio, .finishEarly, .coolDown: run.skipBlock(now: now)
        case .warmUpSets: run.skipWarmUpSets(now: now)
        case .drop: run.skipDrop(now: now)
        case .lastLift: run.skipAndFinish(now: now)
        case .exercise: run.skipToNextExercise(now: now)
        }
    }
}

/// A number the Crown turns: every value it can stop at, lowest first, and the one it is on.
struct WatchNumberDial: Equatable {
    private(set) var stops: [Double]
    private(set) var place: Int
    var value: Double { stops[place] }

    /// Stops to either side of a weight at most (R2). More than any gym's rack.
    static let reach = 200
    static let maxReps = 100
    /// Where the effort dial begins. Nothing is saved until "Save".
    static let firstEffort = 6

    /// The weights one tap apart on the iPhone, from the lightest the gear has, starting at the one picked.
    /// Nil for a lift that takes no load.
    static func weight(_ tracking: GuidedWorkoutRunState.Tracking) -> WatchNumberDial? {
        guard tracking.isLoadable, let step = tracking.step, step > 0 else { return nil }
        let start = tracking.selected ?? tracking.loads?.first ?? max(step, tracking.firstWeight)
        var lower: [Double] = [], higher: [Double] = []
        for direction in [-1, 1] {
            var walking = tracking
            walking.selected = start
            for _ in 0..<reach {
                let here = walking.selected ?? start
                guard let next = walking.steppedWeight(direction: direction, start: start), next > 0,
                      direction > 0 ? next > here : next < here else { break }
                walking.selected = next
                if direction > 0 { higher.append(next) } else { lower.append(next) }
            }
        }
        return WatchNumberDial(stops: lower.reversed() + [start] + higher, place: lower.count)
    }

    static func reps(_ reps: Int) -> WatchNumberDial {
        WatchNumberDial(stops: (0...maxReps).map(Double.init), place: min(max(0, reps), maxReps))
    }

    static func effort() -> WatchNumberDial {
        WatchNumberDial(stops: (1...10).map(Double.init), place: firstEffort - 1)
    }

    mutating func move(to place: Int) { self.place = min(max(0, place), stops.count - 1) }
}

/// One line of the watch's Exercises list: an exercise with its warm-up sets and parts as one, or a whole superset.
struct WatchExerciseRow: Identifiable, Equatable {
    /// Where the exercise stands in the run.
    enum Standing: Equatable {
        case now, skipped, done
        case ahead(sets: Int)
    }

    /// Its first step.
    let id: UUID
    let name: String
    let standing: Standing
    /// The step to hand to ``GuidedWorkoutRunState/doNow(stepAt:now:)``, when "Do this now" can do it.
    let doNow: Int?

    /// The run's exercises in order. The stretches of a warm-up or cool-down are walked one by one, so one is
    /// listed only while it is the current step. Bounded: each pass moves past at least one step.
    static func rows(of run: GuidedWorkoutRunState) -> [WatchExerciseRow] {
        var rows: [WatchExerciseRow] = []
        var index = 0
        while index < run.exercises.count, let steps = run.stopSteps(around: index) {
            index = steps.upperBound + 1
            let first = run.exercises[steps.lowerBound]
            let isNow = steps.contains(run.exerciseIndex) && !run.isDone
            guard isNow || isListed(first.block) else { continue }
            rows.append(WatchExerciseRow(id: first.id, name: run.stopName(of: steps), standing: standing(of: steps, in: run, isNow: isNow),
                                         doNow: run.doNowStep(around: steps.lowerBound)))
        }
        return rows
    }

    private static func isListed(_ block: String) -> Bool {
        GuidedWorkoutRunState.isMovable(block: block) || block == GuidedWorkoutRunState.BlockToken.cardio
    }

    private static func standing(of steps: ClosedRange<Int>, in run: GuidedWorkoutRunState, isNow: Bool) -> Standing {
        if isNow { return .now }
        let working = run.exercises[steps].filter { !$0.isRampSet }
        guard steps.lowerBound > run.exerciseIndex, !run.isDone else {
            let left = steps.contains { run.wasLeftBehind($0) } || working.contains { $0.tracking?.skipped == true }
            return left ? .skipped : .done
        }
        // A superset's sets are its rounds: as many as its longest lift has.
        if run.supersetGroup(at: steps.lowerBound) != nil { return .ahead(sets: working.map(\.sets).max() ?? 0) }
        return .ahead(sets: working.reduce(0) { $0 + ($1.segment == nil ? max(0, $1.sets) : 0) })
    }
}

/// The Exercises list cut into pages, so that nothing on the watch scrolls.
struct WatchExercisePages {
    private let pages: [ArraySlice<WatchExerciseRow>]
    /// The page with the exercise being done.
    private let now: Int
    /// Whether each row has its second word under its name, because a name is long or the letters are large.
    let isStacked: Bool
    var count: Int { pages.count }
    /// The longest name that shares a line with "3 sets" on the smallest watch.
    static let shortName = 17

    /// One more row than a page holds beside the arrows still goes on a single page, in the arrows' place.
    init(_ rows: [WatchExerciseRow], isLargeText: Bool) {
        isStacked = isLargeText || rows.contains { $0.name.count > Self.shortName }
        let perPage = isStacked ? 2 : 3
        let length = rows.count <= perPage + 1 ? perPage + 1 : perPage
        pages = stride(from: 0, to: rows.count, by: length).map { rows[$0..<min($0 + length, rows.count)] }
        now = pages.firstIndex { $0.contains { $0.standing == .now } } ?? 0
    }

    /// The page to show: the one turned to, else the one with the exercise being done.
    func place(_ turned: Int?) -> Int { max(0, min(turned ?? now, count - 1)) }

    func rows(on page: Int) -> ArraySlice<WatchExerciseRow> { pages.indices.contains(page) ? pages[page] : [] }
}
