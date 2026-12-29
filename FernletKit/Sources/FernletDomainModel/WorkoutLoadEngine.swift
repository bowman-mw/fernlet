// WorkoutLoadEngine.swift
// FernletDomainModel
//
// Load-aware progression, the owner's spec of 2026-10-19. Deterministic and stateless: everything is
// derived from the lift's logged sessions (``LiftExposure``) each time a plan is built, so there is no
// stored estimate to drift out of step with the history.
//
// - The estimate is Epley's one-rep max with the reps left in the tank added back:
//   weight × (1 + (reps + RIR) / 30), from sets of 12 reps or fewer, weighted 3:2:1 over the last
//   three sessions in eight weeks.
// - Confidence sets how wide the prescribed range is: ±10 % low, ±5 % medium, one step at high.
// - The next prescription follows the last result: completed → one more rep (or, at the top of the
//   range, a fixed step heavier and back to the bottom — G4: one step upper body, one or two lower), as
//   often as the lifter's training age allows (G3: every success for a beginner, two in a row from six
//   months, once per block past two years); tough or a miss → repeat; lighter only after two misses
//   on days with no sleep or readiness flag (G10, 2026-10-20: one session's estimated max moves 3–5 %
//   from day to day, so one miss is mostly noise, and a miss after a short night or on a light day
//   holds the load instead of counting; so does a miss that got further than the one before it, 2026-12-22).
// - Weights land on what the location has (``WorkoutWeightInventory``) when it says, and a step that
//   would raise the load by more than ``WorkoutLoadEngine/lightLoadGuardRatio`` — or a step that
//   doesn't exist there — waits for reps first, then a set (WorkoutLoadEngine+Inventory.swift).
//
// Numbers the owner approved on 2026-10-19 live in the named constants below.

import Foundation

/// How a lift's prescription changes from its last session — what the session note explains.
public nonisolated enum LoadChange: Equatable, Sendable {
    /// Nothing logged yet: the lifter picks the weight.
    case firstTime
    /// Completed: one more rep at the same weight.
    case moreReps
    /// Completed at the top of the range on a lift that takes no load: one more set.
    case moreSets
    /// Completed on a fixed-rep goal: one step heavier.
    case addWeight
    /// Completed at the top of the range: heavier, reps back to the bottom.
    case backToBottom
    /// Tough, a miss that doesn't yet call for less, or a heart rate that stayed high: the same again.
    case same
    /// A miss on a day flagged for sleep or readiness (G10): the load holds and the miss doesn't count.
    case heldAfterFlag
    /// A miss only in the later sets of a long session with nothing eaten for a while (G12): the load
    /// holds and the miss doesn't count.
    case heldUnfueled
    /// Completed, but a lifter past their first six months on the lift steps after two successful
    /// sessions in a row (G3): the same again, once more.
    case confirming
    /// Completed, but a lifter past two years on the lift steps once per block (G3): the same load
    /// until the block's time is up.
    case blockHold
    /// A second miss in a row on unflagged days: a little lighter.
    case lighter
    /// A third unflagged miss in a row: lighter and one set fewer, for one session.
    case lighterFewerSets
    /// Back after a long gap: a little lighter to start again.
    case afterBreak
    /// A fresh baseline — after a calibration, a goal change, or repeated overrides.
    case recalibrated
    /// The lifter said it hurt: no progression.
    case holdForPain
    /// The lifter's equipment tops out: the same weight, more reps.
    case holdForEquipment
    /// The next load is too big a jump, or there is none here (``LiftPlan/cap``): one more rep at the
    /// same weight first, up to ``WorkoutLoadEngine/equipmentExtraReps`` past the range.
    case repsFirst
    /// Past the range by the extra reps: one more set at the same weight before the jump (or, with
    /// nothing heavier here, instead of it).
    case setFirst
    /// The one extra set has been done and nothing more can be added here — a bodyweight lift at the
    /// top of its range, or a lift at the heaviest load (or the least help) this place has (w7,
    /// 2026-11-10): the extra set is kept, and the note offers the next harder variation, or says
    /// plainly that there is none. Said once; after it the lift is ``heldAtTop``.
    case toppedOut
    /// Still at that top a session later: the same again, with nothing more to say.
    case heldAtTop
    /// A marked deload week (w5, 2026-11-10): last time's weight and reps, about half the sets, and
    /// never a step up.
    case deloadWeek
}

/// A rep target or range read from a prescription's reps text ("5", "8-12").
public nonisolated struct RepScheme: Equatable, Sendable {
    public let low: Int
    public let high: Int

    public init(low: Int, high: Int) {
        self.low = max(1, low)
        self.high = max(self.low, high)
    }

    /// Parses "5" or "8-12"; nil for anything else ("40 s", "AMRAP").
    public init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let fixed = Int(trimmed) {
            guard fixed > 0 else { return nil }
            self.init(low: fixed, high: fixed)
            return
        }
        let parts = trimmed.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let low = Int(parts[0]), let high = Int(parts[1]), low > 0, high >= low else {
            return nil
        }
        self.init(low: low, high: high)
    }

    public var isRange: Bool { high > low }

    public func contains(_ reps: Int) -> Bool { reps >= low && reps <= high }
}

/// The engine's estimate of a lift's one-rep max and how far to trust it.
public nonisolated struct LoadEstimate: Equatable, Sendable {
    public var oneRepMax: Double
    public var unit: LoadUnit
    public var confidence: EstimateConfidence
    /// The estimate was re-centered on the lifter's own picks (repeated overrides, or a "too heavy" /
    /// "too light" answer) rather than on the whole recent history.
    public var recentered: Bool = false
}

/// What a lift does next session: sets, reps, the weight range, and why it changed.
public nonisolated struct LiftPlan: Equatable, Sendable {
    public var sets: Int
    public var reps: Int
    public var prescription: WeightPrescription?
    public var change: LoadChange
    public var askReasonOnOverride: Bool
    /// The weight the last regular session used, in ``unit`` (converted when that session was logged
    /// in the other one), for the note ("up from 135 lb") and the deload's kept load.
    public var previousWeight: Double?
    public var unit: LoadUnit
    /// The range was re-centered on the lifter's own recent picks.
    public var recentered: Bool = false
    /// Why the weight waits for reps (``LoadChange/repsFirst``, ``LoadChange/setFirst``); nil otherwise.
    public var cap: LoadCap? = nil
    /// The gear the lift is loaded with, for the note's noun ("your next dumbbell").
    public var equipment: Equipment? = nil
    /// The last regular session's sleep or readiness flag, for the hold note's words.
    public var previousFlag: WorkoutSessionFlag? = nil
    /// The lift is done on an assisted machine (``WorkoutAssistedLifts``): the weight is help, so the
    /// note says "less help" and "more help".
    public var assisted: Bool = false
    /// While a long-trained lifter's block holds the load (``LoadChange/blockHold``): the day the
    /// block's time is up (w8). Nil otherwise, and once that day has come.
    public var holdUntil: Date? = nil
}

/// The deterministic rules of load-aware progression: estimate, confidence, range, next step.
public nonisolated enum WorkoutLoadEngine {

    // MARK: Approved numbers (owner, 2026-10-19)

    /// Epley is meaningless past about a dozen reps; such sets never feed the estimate.
    public static let epleyMaxReps = 12
    /// Reps left in the tank a prescription aims for.
    public static let targetRepsInReserve = 2.0
    /// Reps in reserve a calibration test set is stopped at ("one or two left").
    public static let testSetRepsInReserve = 1.5
    /// Sessions older than this don't feed the estimate.
    public static let estimateWindowDays = 56
    /// High confidence needs three sessions inside this window…
    public static let highConfidenceWindowDays = 42
    /// …whose estimates agree within this ratio.
    public static let highConfidenceSpread = 1.05
    /// A calibration this recent lifts confidence to at least medium.
    public static let calibrationConfidenceDays = 35
    /// Range half-widths by confidence.
    public static let lowConfidenceHalfWidth = 0.10
    public static let mediumConfidenceHalfWidth = 0.05
    /// The weight step after a completed top-of-range session (G4, 2026-10-20): fixed, not a
    /// percentage. An upper-body lift moves one equipment step (5 lb; 2.5 kg, 2 on dumbbells — the
    /// research's 2.5–5 lb, 1.25–2.5 kg); a lower-body lift one or two (5–10 lb, 2.5–5 kg), two once
    /// this fraction of the load rounds to two steps. On a location's own weights the step lands on
    /// the nearest load it has.
    public static let lowerBodyStepFraction = 0.05
    public static let lowerBodyMaxSteps = 2.0
    /// The block a lifter past two years on a lift progresses by (G3): the load is held this long.
    public static let blockDays = 28
    /// Misses in a row on unflagged days before the load goes lighter (G10: a flagged miss holds the
    /// load and never counts).
    public static let missesForLighter = 2
    /// Lighter after two unflagged misses, and after the third in a row.
    public static let missDecrease = 0.05
    public static let repeatedMissDecrease = 0.10
    /// Unflagged misses in a row that also drop a set.
    public static let missesForFewerSets = 3
    /// A gap longer than this restarts a little lighter.
    public static let breakDays = 28
    public static let afterBreakDecrease = 0.10
    /// Overrides counted over this many recent sessions…
    public static let overrideWindow = 5
    /// …and this many before the next one asks why.
    public static let overridesBeforeAsking = 2
    /// No second ask on a lift inside this window.
    public static let reasonQuietDays = 28
    /// Extra reps an equipment-capped lift may climb past its range.
    public static let equipmentExtraReps = 3
    /// Cap on the sessions read per lift (R3: history is user data).
    public static let maxExposuresPerLift = 64
    /// Weights closer than this are the same weight.
    public static let weightTolerance = 0.01

    // MARK: Units and steps

    /// The smallest sensible change for the gear a lift is loaded with, or nil when it takes no load.
    public static func step(for equipment: Equipment, unit: LoadUnit) -> Double? {
        switch equipment {
        case .barbell, .machine, .cable: unit == .lb ? 5 : 2.5
        case .dumbbell, .kettlebell: unit == .lb ? 5 : 2
        case .bodyweight, .band, .bench, .none, .cardio: nil
        }
    }

    /// Squats, hinges and lunges take the larger step.
    public static func isLowerBody(_ pattern: MovementPattern) -> Bool {
        pattern == .squat || pattern == .hinge || pattern == .lunge
    }

    /// `value` rounded to the nearest multiple of `step`.
    public static func rounded(_ value: Double, toStep step: Double) -> Double {
        guard step > 0, value.isFinite else { return value }
        return (value / step).rounded() * step
    }

    /// A weight as the log and the runner print it: "105", "62.5".
    public static func weightText(_ weight: Double) -> String {
        guard weight.isFinite, abs(weight) < 100_000 else { return "0" }
        let tenths = (weight * 10).rounded()
        if tenths.truncatingRemainder(dividingBy: 10) == 0 { return String(Int(tenths / 10)) }
        return String(format: "%.1f", tenths / 10)
    }

    /// The weight most of a session's sets were done at — its working weight (w2, 2026-11-10). Sets
    /// within ``weightTolerance`` of each other are one weight; on a tie the heavier of the tied
    /// weights wins, so two sets at each of two weights reads as before (the heavier, with the lighter
    /// pair as dropped sets). Nil for no sets. One heavier set — a top set before back-off sets, a
    /// last set taken up a step, a mistyped 500 after two sets at 50 — never sets it. Bounded: reads
    /// at most ``ExerciseResult/maxSets`` weights.
    public static func mostUsedWeight(_ weights: [Double]) -> Double? {
        let sets = weights.prefix(ExerciseResult.maxSets).filter(\.isFinite)
        var best: (weight: Double, count: Int)?
        for weight in sets {
            let count = sets.filter { abs($0 - weight) <= weightTolerance }.count
            guard let current = best else {
                best = (weight, count)
                continue
            }
            if count > current.count || (count == current.count && weight > current.weight) { best = (weight, count) }
        }
        return best?.weight
    }

    /// Whole days from `date` to `today` (negative when `date` is later).
    static func days(from date: Date, to today: Date) -> Int {
        Int((today.timeIntervalSince(date) / 86_400).rounded(.down))
    }

    // MARK: Estimate

    /// Epley's one-rep max with reps in reserve added back, or nil outside 1…``epleyMaxReps`` reps.
    /// A true single — one rep with nothing left — is its own max (w6, 2026-11-10): Epley at one rep
    /// would add 3.3 % to a weight that was, by definition, the most the lifter could do. The trend
    /// reads a single the same way (`WorkoutTrend/setEstimates(of:in:bodyWeightKg:)`).
    public static func epley(weight: Double, reps: Int, repsInReserve: Double) -> Double? {
        guard weight > 0, weight.isFinite, reps >= 1, reps <= epleyMaxReps else { return nil }
        let effortReps = Double(reps) + max(0, repsInReserve)
        guard effortReps > 1 else { return weight }
        return weight * (1 + effortReps / 30)
    }

    /// One session's estimated max in `unit`, or nil when it can't say (no weight, a ramp set, the
    /// lighter plateau session, a set outside Epley's range, or an assisted machine, whose number is
    /// help and no measure of a max — ``WorkoutAssistedLifts``). A missed set was a set to the limit.
    public static func estimatedMax(of exposure: LiftExposure, in unit: LoadUnit) -> Double? {
        guard let weight = exposure.weight, exposure.calibration != .ramp, !exposure.easierSession,
              !exposure.assisted else {
            return nil
        }
        let reserve: Double
        if exposure.calibration == .attempt || !exposure.completed {
            reserve = 0
        } else if let effort = exposure.effort {
            reserve = effort.repsInReserve
        } else {
            reserve = exposure.calibration == .test ? testSetRepsInReserve : targetRepsInReserve
        }
        let inUnit = unit.converted(weight, from: exposure.unit ?? unit)
        return epley(weight: inUnit, reps: exposure.bestReps, repsInReserve: reserve)
    }

    /// The current estimate from a lift's sessions (oldest first), or nil with nothing to go on.
    public static func estimate(from exposures: [LiftExposure], unit: LoadUnit, today: Date) -> LoadEstimate? {
        let window = exposures.suffix(maxExposuresPerLift).filter {
            days(from: $0.date, to: today) <= estimateWindowDays && estimatedMax(of: $0, in: unit) != nil
        }
        guard !window.isEmpty else { return nil }
        let basis = estimateBasis(window)
        let values = basis.sessions.suffix(3).compactMap { estimatedMax(of: $0, in: unit) }
        guard !values.isEmpty else { return nil }
        var total = 0.0
        var weights = 0.0
        for (index, value) in values.enumerated() {
            total += value * Double(index + 1)
            weights += Double(index + 1)
        }
        let confidence = basis.recalibrated
            ? EstimateConfidence.low
            : confidenceLevel(of: basis.sessions, values: values, today: today)
        return LoadEstimate(oneRepMax: total / weights, unit: unit, confidence: confidence,
                            recentered: basis.recalibrated)
    }

    /// The sessions the estimate rests on. A "too heavy" / "too light" answer, or two overrides in a
    /// row the same way, recalibrates: only those sessions count, at low confidence.
    static func estimateBasis(_ window: [LiftExposure]) -> (sessions: [LiftExposure], recalibrated: Bool) {
        guard let last = window.last else { return (window, false) }
        if last.overrideReason == .tooHeavy || last.overrideReason == .tooLight {
            return ([last], true)
        }
        guard window.count >= 2 else { return (window, false) }
        let previous = window[window.count - 2]
        if let direction = last.overrideDirection, previous.overrideDirection == direction,
           last.completed, previous.completed {
            return (Array(window.suffix(2)), true)
        }
        return (window, false)
    }

    /// High: three sessions in six weeks agreeing within 5 % and no override in the last two.
    /// Medium: two sessions, or a recent calibration. Low otherwise.
    static func confidenceLevel(of sessions: [LiftExposure], values: [Double], today: Date) -> EstimateConfidence {
        guard !sessions.isEmpty, let low = values.min(), let high = values.max(), low > 0 else { return .low }
        let recent = sessions.filter { days(from: $0.date, to: today) <= highConfidenceWindowDays }
        let noRecentOverride = sessions.suffix(2).allSatisfy { $0.overrideDirection == nil }
        if recent.count >= 3, values.count >= 3, high / low <= highConfidenceSpread, noRecentOverride {
            return .high
        }
        if sessions.count >= 2 { return .medium }
        let calibrated = sessions.contains {
            ($0.calibration == .test || $0.calibration == .attempt)
                && days(from: $0.date, to: today) <= calibrationConfidenceDays
        }
        return calibrated ? .medium : .low
    }

    /// The weight that leaves about two reps in the tank at `reps`, rounded to the step.
    public static func workingWeight(oneRepMax: Double, reps: Int, step: Double) -> Double {
        let raw = oneRepMax / (1 + (Double(max(1, reps)) + targetRepsInReserve) / 30)
        return max(step, rounded(raw, toStep: step))
    }

    /// The range around a suggested weight: ±10 % at low confidence, ±5 % at medium, one step up at
    /// high — always on the equipment's steps and never below one step. With a `ladder` (the
    /// location's weights) every value is a load the location has instead
    /// (`rangeOnLoads(_:suggested:confidence:step:unit:)`).
    public static func prescription(
        suggested: Double, confidence: EstimateConfidence, step: Double, unit: LoadUnit, ladder: LoadLadder? = nil
    ) -> WeightPrescription? {
        guard step > 0, suggested > 0, suggested.isFinite else { return nil }
        if let ladder {
            return rangeOnLoads(ladder, suggested: suggested, confidence: confidence, step: step, unit: unit)
        }
        let center = max(step, rounded(suggested, toStep: step))
        guard confidence != .high else {
            return WeightPrescription(low: center, high: center + step, suggested: center,
                                      step: step, unit: unit, confidence: confidence)
        }
        let half = confidence == .medium ? mediumConfidenceHalfWidth : lowConfidenceHalfWidth
        let floorStep = ((center * (1 - half)) / step + 1e-9).rounded(.down) * step
        let ceilStep = ((center * (1 + half)) / step - 1e-9).rounded(.up) * step
        let low = max(step, min(center - step, floorStep))
        let high = max(center + step, ceilStep)
        return WeightPrescription(low: low, high: high, suggested: center, step: step, unit: unit, confidence: confidence)
    }
}

// MARK: - The next prescription

extension WorkoutLoadEngine {

    /// What one lift's last session says about the next: the inputs ``plan(_:)`` reads.
    public struct LiftInputs: Sendable {
        public var scheme: RepScheme
        public var baseSets: Int
        public var exposures: [LiftExposure]
        public var equipment: Equipment?
        public var isLowerBody: Bool
        public var defaultUnit: LoadUnit
        public var today: Date
        /// The location's weights; nil or empty moves by the equipment's usual steps.
        public var inventory: WorkoutWeightInventory?
        /// How long the person has trained this lift (G3): a beginner steps after every successful
        /// session, an intermediate after two in a row, an advanced lifter once per block.
        public var tier: TrainingTier
        /// The lift is done on an assisted machine, where the weight is help (``WorkoutAssistedLifts``):
        /// every move is turned round. When the caller does not say, the lift's own sessions do
        /// (``LiftExposure/assisted``), so every path that plans from history gets it right.
        public var assisted: Bool
        /// This is a marked deload week (w5): the plan repeats last time's weight and reps at about
        /// half the sets and never steps up.
        public var deloadWeek: Bool

        public init(
            scheme: RepScheme, baseSets: Int, exposures: [LiftExposure], equipment: Equipment?,
            isLowerBody: Bool, defaultUnit: LoadUnit, today: Date, inventory: WorkoutWeightInventory? = nil,
            tier: TrainingTier = .beginner, assisted: Bool? = nil, deloadWeek: Bool = false
        ) {
            self.scheme = scheme
            self.baseSets = baseSets
            self.exposures = Array(exposures.suffix(maxExposuresPerLift))
            self.equipment = equipment
            self.isLowerBody = isLowerBody
            self.defaultUnit = defaultUnit
            self.today = today
            self.inventory = inventory
            self.tier = tier
            self.assisted = assisted ?? (exposures.last?.assisted ?? false)
            self.deloadWeek = deloadWeek
        }
    }

    /// How the weight moves from the anchor session.
    enum WeightMove: Equatable {
        case hold
        case up
        case down(Double)
    }

    /// The decision ``outcome(of:history:scheme:loadable:cap:)`` reaches before any weight math.
    struct Outcome: Equatable {
        var reps: Int
        var setsDelta: Int
        var change: LoadChange
        var move: WeightMove
        /// Set when the weight waits for reps because the next load is too big or missing.
        var cap: LoadCap? = nil
    }

    /// The next session of one lift.
    ///
    /// With weights set at the location (``LiftInputs/inventory``), the last weight is first placed
    /// on what the location can load (``placed(_:on:assisted:)``: the nearest, but never a step up
    /// past the light-load guard) and every move lands on a load it has (``LoadLadder``). With or
    /// without them, a step up that the light-load guard calls too big — or one that doesn't exist —
    /// becomes reps first, then a set (``loadCap(from:step:lowerBody:ladder:)``). On an assisted
    /// machine the weight is help and every move is turned round (``WorkoutAssistedLifts``). In a
    /// marked deload week the plan repeats last time at about half the sets
    /// (`deloadWeekOutcome(_:inputs:)`, ``deloadWeekSets(_:)``).
    public static func plan(_ inputs: LiftInputs) -> LiftPlan {
        let history = inputs.exposures.filter { $0.calibration != .ramp }
        let unit = history.last(where: { $0.unit != nil })?.unit ?? inputs.defaultUnit
        let step = inputs.equipment.flatMap { Self.step(for: $0, unit: unit) }
        let ladder = step == nil ? nil : inputs.equipment.flatMap { inputs.inventory?.ladder(for: $0, in: unit) }
        let estimate = Self.estimate(from: history, unit: unit, today: inputs.today)
        let ask = askReasonOnOverride(history, today: inputs.today)
        guard let anchor = history.last(where: { !$0.easierSession && $0.calibration == nil }) else {
            return firstPlan(inputs, estimate: estimate, step: step, ladder: ladder, unit: unit, ask: ask)
        }
        let base = anchor.weight.map {
            placed(unit.converted($0, from: anchor.unit ?? unit), on: ladder, assisted: inputs.assisted)
        }
        let cap = step.flatMap { step in base.flatMap { stepCap(from: $0, step: step, ladder: ladder, inputs: inputs) } }
        var outcome = inputs.deloadWeek
            ? deloadWeekOutcome(anchor, inputs: inputs)
            : anchorOutcome(anchor, history: history, inputs: inputs, loadable: step != nil, cap: cap)
        var weight = base
        if let step, let base {
            weight = inputs.assisted
                ? helpMoved(base, by: outcome.move, step: step, ladder: ladder)
                : movedOnto(base, by: outcome.move, step: step, lowerBody: inputs.isLowerBody, ladder: ladder)
        }
        let ceiling = cap == nil ? inputs.scheme.high : inputs.scheme.high + equipmentExtraReps
        if !inputs.deloadWeek,
           recalibrationReason(anchor: anchor, history: history, scheme: inputs.scheme, ceiling: ceiling),
           let estimate, let step {
            outcome.reps = inputs.scheme.contains(outcome.reps) ? outcome.reps : inputs.scheme.low
            let fresh = workingWeight(oneRepMax: estimate.oneRepMax, reps: outcome.reps, step: step)
            weight = heldBack(fresh, after: history.last, base: base, assisted: inputs.assisted)
            outcome.change = .recalibrated
            if outcome.cap != nil { outcome.setsDelta = min(0, outcome.setsDelta) }
            outcome.cap = nil
        }
        let confidence = estimate?.confidence ?? (weight == nil ? .none : .low)
        let prescription = step.flatMap { step in
            weight.flatMap { Self.prescription(suggested: $0, confidence: confidence, step: step, unit: unit, ladder: ladder) }
        }
        let sets = inputs.deloadWeek ? deloadWeekSets(inputs.baseSets) : max(1, inputs.baseSets + outcome.setsDelta)
        var plan = LiftPlan(
            sets: sets, reps: outcome.reps, prescription: prescription,
            change: outcome.change, askReasonOnOverride: ask,
            // In the plan's unit (w6): the anchor may have been logged in the other one.
            previousWeight: anchor.weight.map { unit.converted($0, from: anchor.unit ?? unit) }, unit: unit,
            recentered: estimate?.recentered ?? false, cap: outcome.cap, equipment: inputs.equipment,
            previousFlag: anchor.flag
        )
        plan.assisted = inputs.assisted
        if outcome.change == .blockHold {
            plan.holdUntil = blockHoldEnd(anchor, history: history, today: inputs.today)
        }
        return plan
    }

    /// A fresh baseline is no step up either when the heart rate stayed high in the session before it
    /// (``LiftExposure/hrHot``): no heavier than `base`, or on an assisted machine no less help.
    static func heldBack(_ fresh: Double, after newest: LiftExposure?, base: Double?, assisted: Bool) -> Double {
        guard newest?.hrHot == true, let base else { return fresh }
        return assisted ? max(fresh, base) : min(fresh, base)
    }

    /// Why this lift can't simply step: the light-load guard's reasons for a loaded lift
    /// (``loadCap(from:step:lowerBody:ladder:)``), or the least help an assisted machine gives
    /// (``helpCap(from:step:ladder:)``).
    static func stepCap(from weight: Double, step: Double, ladder: LoadLadder?, inputs: LiftInputs) -> LoadCap? {
        inputs.assisted
            ? helpCap(from: weight, step: step, ladder: ladder)
            : loadCap(from: weight, step: step, lowerBody: inputs.isLowerBody, ladder: ladder)
    }

    /// A marked deload week's decision (w5): last time's reps at last time's weight — held, whatever
    /// the last result was. Never a step, a cut or an extra set.
    static func deloadWeekOutcome(_ anchor: LiftExposure, inputs: LiftInputs) -> Outcome {
        let ceiling = inputs.scheme.high + equipmentExtraReps
        let reps = (inputs.scheme.low...ceiling).contains(anchor.targetReps) ? anchor.targetReps : inputs.scheme.low
        return Outcome(reps: reps, setsDelta: 0, change: .deloadWeek, move: .hold)
    }

    /// About half the usual sets, rounded up, for a marked deload week (w5): 3 → 2, 4 → 2, 5 → 3.
    public static func deloadWeekSets(_ sets: Int) -> Int {
        max(1, (max(1, sets) + 1) / 2)
    }

    /// The day a long-trained lifter's block is up (w8): ``blockDays`` after the first of the
    /// sessions in a row at the anchor's prescription. Nil once that day has come — the hold is then
    /// for the second good session in a row, not for time.
    static func blockHoldEnd(_ anchor: LiftExposure, history: [LiftExposure], today: Date) -> Date? {
        let regular = history.filter { !$0.easierSession && $0.calibration == nil }
        let held = regular.reversed().prefix { samePrescription($0, anchor) }
        guard let first = held.last else { return nil }
        let end = first.date.addingTimeInterval(Double(blockDays) * 86_400)
        return days(from: today, to: end) >= 1 ? end : nil
    }

    /// The anchor's decision: a little lighter after a long break, else what its result says.
    static func anchorOutcome(
        _ anchor: LiftExposure, history: [LiftExposure], inputs: LiftInputs, loadable: Bool, cap: LoadCap?
    ) -> Outcome {
        guard days(from: anchor.date, to: inputs.today) <= breakDays else {
            let reps = inputs.scheme.contains(anchor.targetReps) ? anchor.targetReps : inputs.scheme.low
            return Outcome(reps: reps, setsDelta: 0, change: .afterBreak, move: .down(afterBreakDecrease))
        }
        return outcome(of: anchor, history: history, scheme: inputs.scheme, loadable: loadable, cap: cap,
                       tier: inputs.tier, today: inputs.today)
    }

    /// A lift with no regular session yet: the bottom of the range, and a suggestion only when a
    /// calibration already gave an estimate.
    static func firstPlan(
        _ inputs: LiftInputs, estimate: LoadEstimate?, step: Double?, ladder: LoadLadder?, unit: LoadUnit, ask: Bool
    ) -> LiftPlan {
        let reps = inputs.scheme.low
        var prescription: WeightPrescription?
        if let estimate, let step {
            let weight = workingWeight(oneRepMax: estimate.oneRepMax, reps: reps, step: step)
            prescription = self.prescription(
                suggested: weight, confidence: estimate.confidence, step: step, unit: unit, ladder: ladder
            )
        }
        var plan = LiftPlan(
            sets: inputs.deloadWeek ? deloadWeekSets(inputs.baseSets) : max(1, inputs.baseSets), reps: reps,
            prescription: prescription,
            change: prescription == nil ? .firstTime : .recalibrated, askReasonOnOverride: ask,
            previousWeight: nil, unit: unit, equipment: inputs.equipment
        )
        plan.assisted = inputs.assisted
        return plan
    }

    /// Rebaseline from the estimate when the newest session was a calibration, or the goal's reps
    /// moved out from under the anchor (5s after a block of 8–12s). A lift working through its extra
    /// reps (`ceiling` above the range, while the next load waits) has not moved out from under it.
    static func recalibrationReason(
        anchor: LiftExposure, history: [LiftExposure], scheme: RepScheme, ceiling: Int? = nil
    ) -> Bool {
        guard let newest = history.last else { return false }
        if newest.calibration == .test || newest.calibration == .attempt { return true }
        let top = max(scheme.high, ceiling ?? scheme.high)
        return !(scheme.low...top).contains(anchor.targetReps)
    }

    /// The rep and load decision from the anchor session's result. With a `cap` (the next load is
    /// too big a jump or missing), targets up to ``equipmentExtraReps`` past the range still count,
    /// and a completed session at the top climbs reps, then a set, before the load moves
    /// (``cappedOutcome(target:scheme:cap:anchor:history:)``).
    ///
    /// A miss holds the load. It goes lighter only after ``missesForLighter`` misses in a row on days
    /// with no sleep or readiness flag; a flagged miss (``LiftExposure/flag``) always holds and never
    /// counts toward a cut, and nor does a miss only in the later sets of a long session started
    /// without food (``LiftExposure/backOffMissUnfueled``, G12).
    ///
    /// A session whose heart rate stayed high (``LiftExposure/hrHot``) is the same again, completed or missed:
    /// it never steps up, and its miss never counts.
    static func outcome(
        of anchor: LiftExposure, history: [LiftExposure], scheme: RepScheme, loadable: Bool, cap: LoadCap? = nil,
        tier: TrainingTier = .beginner, today: Date? = nil
    ) -> Outcome {
        let ceiling = cap == nil ? scheme.high : scheme.high + equipmentExtraReps
        let target = (scheme.low...ceiling).contains(anchor.targetReps) ? anchor.targetReps : scheme.low
        if anchor.overrideReason == .pain {
            return Outcome(reps: target, setsDelta: 0, change: .holdForPain, move: .hold)
        }
        guard anchor.completed else {
            if anchor.flag != nil { return Outcome(reps: target, setsDelta: 0, change: .heldAfterFlag, move: .hold) }
            if anchor.backOffMissUnfueled { return Outcome(reps: target, setsDelta: 0, change: .heldUnfueled, move: .hold) }
            if anchor.hrHot || lastMissGotFurther(history) {
                return Outcome(reps: target, setsDelta: 0, change: .same, move: .hold)
            }
            let misses = trailingMisses(history)
            if misses >= missesForFewerSets {
                return Outcome(reps: target, setsDelta: -1, change: .lighterFewerSets, move: .down(repeatedMissDecrease))
            }
            if misses >= missesForLighter {
                return Outcome(reps: target, setsDelta: 0, change: .lighter, move: .down(missDecrease))
            }
            return Outcome(reps: target, setsDelta: 0, change: .same, move: .hold)
        }
        if anchor.effort == .tough || anchor.hrHot { return Outcome(reps: target, setsDelta: 0, change: .same, move: .hold) }
        if !readyToStep(anchor, history: history, tier: tier, today: today ?? anchor.date) {
            return Outcome(reps: target, setsDelta: 0, change: tier == .advanced ? .blockHold : .confirming, move: .hold)
        }
        if anchor.overrideReason == .equipment || !loadable {
            let capped = anchor.overrideReason == .equipment
            let top = capped ? scheme.high + equipmentExtraReps : scheme.high
            return repsOnlyOutcome(target: target, scheme: scheme, equipmentCapped: capped,
                                   sessionsAtTop: sessionsAtTop(top, anchor: anchor, history: history))
        }
        if let cap, target >= scheme.high {
            return cappedOutcome(target: target, scheme: scheme, cap: cap, anchor: anchor, history: history)
        }
        if scheme.isRange && target < scheme.high {
            return Outcome(reps: target + 1, setsDelta: 0, change: .moreReps, move: .hold)
        }
        return Outcome(reps: scheme.low, setsDelta: 0, change: scheme.isRange ? .backToBottom : .addWeight, move: .up)
    }

    /// Progress on reps, then one extra set, when the load can't move: bodyweight and band work, or a
    /// lifter whose equipment tops out. At most one extra set (w7, 2026-11-10): the session after it
    /// keeps the set and says the lift has topped out (``LoadChange/toppedOut`` — the note offers the
    /// next harder variation), and from then on it holds with nothing more said
    /// (``LoadChange/heldAtTop``). `sessionsAtTop` is ``sessionsAtTop(_:anchor:history:)``; a fixed-rep
    /// scheme has no climb, so its first completed session is already at the top.
    static func repsOnlyOutcome(target: Int, scheme: RepScheme, equipmentCapped: Bool, sessionsAtTop: Int = 1) -> Outcome {
        let ceiling = equipmentCapped ? scheme.high + equipmentExtraReps : scheme.high
        if target < ceiling {
            return Outcome(reps: target + 1, setsDelta: 0,
                           change: equipmentCapped ? .holdForEquipment : .moreReps, move: .hold)
        }
        if let held = toppedOutChange(sessionsAtTop: sessionsAtTop) {
            return Outcome(reps: ceiling, setsDelta: 1, change: held, move: .hold)
        }
        return Outcome(reps: ceiling, setsDelta: 1,
                       change: equipmentCapped ? .holdForEquipment : .moreSets, move: .hold)
    }

    /// What a lift with nothing left to add says after its one extra set (w7): topped out on the
    /// second session in a row at the top, held from the third; nil on the first, which adds the set.
    static func toppedOutChange(sessionsAtTop: Int) -> LoadChange? {
        if sessionsAtTop >= 3 { return .heldAtTop }
        return sessionsAtTop == 2 ? .toppedOut : nil
    }

    /// Regular sessions in a row, newest backwards and the anchor included, completed at `top` reps
    /// (or more) at the anchor's weight — how long a lift has had nothing left to add. Counted by
    /// sessions, not sets, so a time budget trimming the extra set can't restart it. Bounded by the
    /// history (at most ``maxExposuresPerLift``).
    static func sessionsAtTop(_ top: Int, anchor: LiftExposure, history: [LiftExposure]) -> Int {
        let regular = history.filter { !$0.easierSession && $0.calibration == nil }
        return regular.reversed().prefix { session in
            session.completed && session.targetReps >= top && sameWeight(session, anchor)
        }.count
    }

    /// The same weight (in either unit), or both with no load.
    static func sameWeight(_ a: LiftExposure, _ b: LiftExposure) -> Bool {
        guard let first = a.weight, let second = b.weight else { return a.weight == nil && b.weight == nil }
        let unit = b.unit ?? a.unit ?? .lb
        return abs(unit.converted(first, from: a.unit ?? unit) - second) <= weightTolerance
    }

    /// Whether a completed session may take the next step yet, by training age (G3, 2026-10-20): a
    /// beginner steps after every successful session; an intermediate after two in a row at the same
    /// prescription (ACSM's two-for-two); an advanced lifter once per block — two in a row, with the
    /// load held at least ``blockDays``. A success is completed without "tough" (about two reps left
    /// in the tank), or with a set past its target.
    static func readyToStep(_ anchor: LiftExposure, history: [LiftExposure], tier: TrainingTier, today: Date) -> Bool {
        guard tier != .beginner else { return true }
        let regular = history.filter { !$0.easierSession && $0.calibration == nil }
        guard regular.count >= 2, let previous = regular.dropLast().last,
              isSuccess(previous), samePrescription(previous, anchor) else { return false }
        guard tier == .advanced else { return true }
        let held = regular.reversed().prefix { samePrescription($0, anchor) }
        guard let first = held.last else { return false }
        return days(from: first.date, to: today) >= blockDays
    }

    /// Completed with reps to spare: not marked tough, or with a set past its target.
    static func isSuccess(_ exposure: LiftExposure) -> Bool {
        guard exposure.completed else { return false }
        return exposure.effort != .tough || exposure.bestReps > exposure.targetReps
    }

    /// The same target reps at the same weight (in either unit), or both with no load.
    static func samePrescription(_ a: LiftExposure, _ b: LiftExposure) -> Bool {
        a.targetReps == b.targetReps && sameWeight(a, b)
    }

    /// Regular sessions in a row, newest backwards, that missed their target on an unflagged day. A
    /// flagged miss, a back-off-only miss with nothing eaten for a while (G12), or one whose heart rate stayed
    /// high, neither counts nor breaks the run; a completed session ends it.
    static func trailingMisses(_ history: [LiftExposure]) -> Int {
        var count = 0
        let sessions = regular(history)
        for (index, exposure) in sessions.enumerated().reversed() {
            guard !exposure.completed else { break }
            if index > 0, gotFurther(exposure, than: sessions[index - 1]) { continue }
            if exposure.flag == nil && !exposure.backOffMissUnfueled && !exposure.hrHot { count += 1 }
        }
        return count
    }

    /// The sessions a plan follows from: no lighter plateau session, and no strength check.
    private static func regular(_ history: [LiftExposure]) -> [LiftExposure] {
        history.filter { !$0.easierSession && $0.calibration == nil }
    }

    /// Whether the newest regular session is a miss that got further than the miss before it.
    static func lastMissGotFurther(_ history: [LiftExposure]) -> Bool {
        let last = Array(regular(history).suffix(2))
        return last.count == 2 && gotFurther(last[1], than: last[0])
    }

    /// Whether `miss` fell short of the same prescription as the miss `before` it, but by less (owner,
    /// 2026-12-22): more reps over as many sets, or the same reps with the last, missed rep moved further
    /// (``LastRepNote/reach``). Such a miss holds the load and is not counted, so nobody is sent lighter while
    /// they are closing in on it. Repeating the same miss still counts.
    static func gotFurther(_ miss: LiftExposure, than before: LiftExposure) -> Bool {
        guard !miss.completed, !before.completed, samePrescription(miss, before),
              miss.repsPerSet.count == before.repsPerSet.count, miss.lighterSets <= before.lighterSets else { return false }
        let reps = miss.workingSetReps.reduce(0, +)
        let repsBefore = before.workingSetReps.reduce(0, +)
        guard reps == repsBefore else { return reps > repsBefore }
        guard miss.repsPerSet == before.repsPerSet, let reach = miss.lastRep?.reach, let reached = before.lastRep?.reach else {
            return false
        }
        return reach > reached
    }

    /// `weight` moved one decision's worth, on the equipment's steps.
    static func moved(_ weight: Double, by move: WeightMove, step: Double, lowerBody: Bool) -> Double {
        switch move {
        case .hold:
            return weight
        case .up:
            guard lowerBody else { return weight + step }
            let steps = min(lowerBodyMaxSteps, max(1, (weight * lowerBodyStepFraction / step).rounded()))
            return weight + steps * step
        case .down(let fraction):
            return max(step, min(weight - step, rounded(weight * (1 - fraction), toStep: step)))
        }
    }

    /// Two overrides in the lift's last five sessions, and no answer in the last four weeks: the next
    /// pick outside the range asks why.
    public static func askReasonOnOverride(_ history: [LiftExposure], today: Date) -> Bool {
        let overrides = history.suffix(overrideWindow).filter { $0.overrideDirection != nil }.count
        guard overrides >= overridesBeforeAsking else { return false }
        let answeredRecently = history.contains {
            $0.overrideReason != nil && days(from: $0.date, to: today) <= reasonQuietDays
        }
        return !answeredRecently
    }
}
