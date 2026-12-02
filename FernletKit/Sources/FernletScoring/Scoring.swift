import Foundation
import FernletFoundation
import FernletDomainModel

/// The companion's gentle first-person copy for AI-degraded moments.
///
/// Each case names a situation where the on-device AI could not (or should not) run — a failed meal
/// analysis, a spent daily budget, AI switched off — and `message(for:addressing:)` returns the matching
/// reassuring line, so every fallback surface speaks with one voice. Consumed by
/// `AIRetryQueueService` (StoreCore) when it saves a local meal estimate, by the food log's
/// retry banner, and by the AI section of Settings.
///
/// Display copy, localized (2026-10-20): the two screens draw it, and the retry record's `note` that
/// `AIRetryQueueService` stores it in has no reader at all, so nothing compares these lines.
public enum FernletVoice: CaseIterable, Sendable {
    case mealAnalysisFailed
    case workoutSuggestionUnavailable
    case journalAnalysisQueued
    case retryAvailable
    case aiUnavailable
    /// The daily on-device AI budget is spent for today (`.sleepy` / `.resting` overlay). Distinct
    /// from `.aiUnavailable` (AI switched off): the helper is capable and enabled, just resting until
    /// the counter resets at midnight. Surfaced on quota fallback per Ladder §3.2 step 6.
    case aiResting

    /// The user-facing line for a fallback situation, in the companion's gentle voice.
    ///
    /// `address` is the user's term of address (the effective profile's
    /// `BiologicalSex.termOfAddress`; a view's `fernletTermOfAddress`): ``retryAvailable``'s line
    /// says "when you are ready", which Spanish agrees with the user (*lista*), so it resolves
    /// through `AddressedCopy`. The others read the same for everyone and stay plain keys.
    public static func message(for voice: FernletVoice, addressing address: TermOfAddress) -> String {
        switch voice {
        case .mealAnalysisFailed:
            String(localized: "fernletVoice.mealAnalysisFailed",
                   defaultValue: "I saved this with a local estimate. We can give it another look later.",
                   bundle: .module, comment: "The companion speaking, after the on-device AI could not analyze a logged meal")
        case .workoutSuggestionUnavailable:
            String(localized: "fernletVoice.workoutSuggestionUnavailable",
                   defaultValue: "I made a simple local option for today. Keep it gentle and useful.",
                   bundle: .module, comment: "The companion speaking, when it suggested a workout without the on-device AI")
        case .journalAnalysisQueued:
            String(localized: "fernletVoice.journalAnalysisQueued",
                   defaultValue: "Your journal is saved. I will look for patterns when the helper is awake again.",
                   bundle: .module, comment: "The companion speaking, when a journal entry is saved but the on-device AI ('the helper') is unavailable")
        case .retryAvailable:
            AddressedCopy.string(
                LocalizedStringResource("fernletVoice.retryAvailable",
                                        defaultValue: "A few saved notes can be revisited when you are ready.",
                                        bundle: .module, comment: "Food log banner: some meals were saved with a local estimate and can be looked at again"),
                addressing: address)
        case .aiUnavailable:
            String(localized: "fernletVoice.aiUnavailable",
                   defaultValue: "The quiet helper is off right now, so Fernlet will use local fallbacks.",
                   bundle: .module, comment: "Settings, AI section: the on-device AI ('the quiet helper') is switched off")
        case .aiResting:
            String(localized: "fernletVoice.aiResting",
                   defaultValue: "The quiet helper is resting for today. Fernlet will use local care until tomorrow.",
                   bundle: .module, comment: "Settings, AI section: today's on-device AI budget is used up; it resets at midnight")
        }
    }
}

extension ScoringWeights {
    /// Gentle period-phase leniency: on a personally-harder phase, shift a *small* slice (30%) of the
    /// workout demand toward restorative sleep/hydration, so a lower-movement day during a hard phase is
    /// not penalised as sharply. Much milder than `adjustedForSickness` (which zeroes workout entirely).
    /// `.none` is the identity, preserving byte-for-byte the period-unaware weight vector. Total stays 1.
    ///
    /// Lives here (the scoring module) rather than on the carved-down `ScoringWeights` value type because
    /// it depends on ``PeriodSignalStrength``, which sits above the domain layer (period-module egress).
    public func adjustedForPeriod(_ leniency: PeriodSignalStrength) -> ScoringWeights {
        guard leniency == .suggested else { return self }
        var adjusted = self
        let shifted = workoutWeight * 0.3
        adjusted.workoutWeight -= shifted
        adjusted.sleepWeight += shifted * 0.6
        adjusted.hydrationWeight += shifted * 0.4
        return adjusted
    }
}

/// Maps the user's selected goal to the canonical scoring-weight vector.
///
/// Each `GoalType` gets a hand-tuned `ScoringWeights` mix — `.mentalHealth` weighs journaling
/// highest, `.recovery` weighs sleep highest, `.strength`/`.sportsPrep` lean into meals and
/// workouts, `.bodybuilding` moves a little of that toward sleep — and every vector sums to 1 (debug-asserted). `DiaryStore` and the app's
/// `FernletStore` fetch the vector here on every daily-score computation, before the sickness and
/// period adjustments are layered on.
public enum GoalWeights {
    /// The hand-tuned weight vector for a goal.
    ///
    /// - Important: The components must sum to 1; this is checked only with `assert`
    ///   (debug builds), so new vectors must keep the invariant by construction.
    public static func forGoal(_ goal: GoalType) -> ScoringWeights {
        let weights: ScoringWeights
        switch goal {
        case .wellness:
            weights = ScoringWeights(journalWeight: 0.18, mealWeight: 0.22, workoutWeight: 0.18, sleepWeight: 0.22, hydrationWeight: 0.12, hygieneWeight: 0.08)
        case .strength:
            weights = ScoringWeights(journalWeight: 0.10, mealWeight: 0.28, workoutWeight: 0.28, sleepWeight: 0.18, hydrationWeight: 0.12, hygieneWeight: 0.04)
        case .weightManagement:
            weights = ScoringWeights(journalWeight: 0.12, mealWeight: 0.30, workoutWeight: 0.22, sleepWeight: 0.18, hydrationWeight: 0.14, hygieneWeight: 0.04)
        case .mentalHealth:
            weights = ScoringWeights(journalWeight: 0.30, mealWeight: 0.18, workoutWeight: 0.16, sleepWeight: 0.22, hydrationWeight: 0.10, hygieneWeight: 0.04)
        case .recovery:
            weights = ScoringWeights(journalWeight: 0.18, mealWeight: 0.20, workoutWeight: 0.08, sleepWeight: 0.32, hydrationWeight: 0.16, hygieneWeight: 0.06)
        case .exploring:
            weights = ScoringWeights(journalWeight: 0.18, mealWeight: 0.22, workoutWeight: 0.18, sleepWeight: 0.22, hydrationWeight: 0.12, hygieneWeight: 0.08)
        case .sportsPrep:
            weights = ScoringWeights(journalWeight: 0.10, mealWeight: 0.26, workoutWeight: 0.30, sleepWeight: 0.18, hydrationWeight: 0.12, hygieneWeight: 0.04)
        case .bodybuilding:
            // Strength's shape with a little of the workout weight moved to sleep: rest on purpose.
            weights = ScoringWeights(journalWeight: 0.10, mealWeight: 0.28, workoutWeight: 0.26, sleepWeight: 0.20, hydrationWeight: 0.12, hygieneWeight: 0.04)
        }
        assert(abs(weights.total - 1.0) < 0.000_001, "scoring weights must sum to 1")
        return weights
    }
}

/// The overall score plus the per-component sub-scores and the exact (sickness-adjusted)
/// weight vector that produced it. Persisted into `DailyHealthScore` for later inspection.
///
/// Produced by ``FernletScoring/FernletScoring``'s `computeBreakdown` and consumed wherever a score
/// needs to be explained rather than merely displayed: `DiaryStore` persists it into each day's
/// `DailyHealthScore`, and the app's period bridge reads the stored `sleep`/`mood`/`workout`/`meal`
/// entries back out to learn which cycle phases are personally harder (the trainer export ships the
/// overall score only, never the components). Because
/// ``appliedWeights`` records the post-adjustment vector actually applied, a historical score can
/// be audited without re-deriving the day's adjustments.
public struct ScoreBreakdown: Equatable {
    /// The final 0–1 daily score (weighted component sum plus the capped stress nudge).
    public var overall: Double
    /// Per-component 0–1 sub-scores, keyed `journal`/`meal`/`workout`/`sleep`/`hydration`/`hygiene`,
    /// plus UNWEIGHTED readings that never enter ``overall``: `mood` (the journal tag on the
    /// retired tag scale — see ``FernletScoring/journalMoodScore(for:)``) and, beside each richer
    /// part, the earlier formula's reading of the same day: `legacySleep`
    /// (``FernletScoring/legacySleepComponentKey``), `legacyMeal`
    /// (``FernletScoring/legacyMealComponentKey``) and `legacyWorkout`
    /// (``FernletScoring/legacyWorkoutComponentKey``). Rows persisted before 2026-09-23 have no
    /// `mood` key; their `journal` value was that same mood reading. Rows persisted before a richer
    /// part have no `legacy…` key for it; their plain value was that same reading.
    public var components: [String: Double]
    /// The exact weight vector applied — after the sickness and period adjustments.
    public var appliedWeights: ScoringWeights

    public init(overall: Double, components: [String: Double], appliedWeights: ScoringWeights) {
        self.overall = overall
        self.components = components
        self.appliedWeights = appliedWeights
    }
}

/// The deterministic scoring engine: pure functions from a day's logged signals to the 0–1
/// wellbeing score (and companion state) at the heart of Fernlet.
///
/// A namespace enum that deliberately shares the module's name. `computeBreakdown` is the single
/// entry point the stores use: it blends six 0–1 component scores — journaling (any written entry
/// earns the same credit, whatever its feeling tag; a day of mood check-ins only earns half the credit
/// above not journaling), meals (eating enough, then protein, variety and plants, when the caller
/// passes a ``FoodScoringReading``), movement (by goal family and what the day called for, with
/// earned rest counting, when the caller passes an ``ExerciseScoringReading``), sleep (how the night
/// felt first, with the tracked hours and stages under it, when the caller passes a
/// ``SleepScoringReading``), hydration, personal care — under
/// a goal-derived `ScoringWeights` vector, then
/// layers the gentle modifiers on top: sickness reweighting, the ``PeriodScoringAdjustment``
/// leniencies, the capped micronutrient nudge, and the capped ``StressEngine`` nudge. `DiaryStore`
/// (and the app's `FernletStore` facade) call it for every day's `DailyHealthScore`;
/// `DerivedSignalFactory` (LocalPersistence) reuses `recoveryReadinessScore` for the derived
/// signals, and `CuratedNutrientSources` (FoodCatalog) reuses `dedupedNutrientGaps`.
///
/// Invariants callers rely on: every score is clamped to 0…1; every optional refinement
/// (HealthKit sleep/activity data, nutrient gaps, period adjustment, stress modifier, the sleep, food
/// and exercise readings) defaults to an identity, so a call supplying only the original inputs reproduces the original scores
/// byte-for-byte; and the additive nudges are capped so no modifier can dominate the weighted sum.
/// All members are stateless nonisolated statics, callable from any isolation context.
public enum FernletScoring {
    /// The journal component for a day with at least one journal entry — ANY entry, whatever its
    /// `FeelingTag`.
    ///
    /// Owner decision, 2026-09-23: "journaling, no matter the type of day, should score the same
    /// amount of points. The point is to encourage these habits." The component used to be weighted
    /// by the tag (hard 0.30 … bright 1.0), so writing about a hard day scored BELOW not writing at
    /// all (``noJournalEntryScore``). It is now the top of that retired scale, so no entry of any
    /// tag earns less than it did before the change, and writing always beats not writing.
    public static let journalEntryScore: Double = 1.0

    /// The journal component for a day with no journal entry. Deliberately unchanged (0.55) by the
    /// flattening: not writing costs nothing it did not already cost, and an entry still clears it
    /// by 0.45.
    public static let noJournalEntryScore: Double = 0.55

    /// The journal component for a day whose only journal activity is one-tap mood check-ins
    /// (see ``isCheckInOnly(_:)``): half the credit a written entry earns ABOVE not journaling,
    /// 0.55 + 0.45 / 2 = 0.775.
    ///
    /// Owner decision, 2026-09-24: "maybe a check in is worth half the points of a journal entry",
    /// confirmed as half the credit above the no-entry baseline rather than half of 1.0 (0.5), which
    /// would have scored a check-in BELOW writing nothing. So a check-in always beats not checking
    /// in, and any written entry the same day still earns the full ``journalEntryScore``.
    public static let checkInOnlyScore: Double = noJournalEntryScore + (journalEntryScore - noJournalEntryScore) / 2

    /// Maps a day's latest journal tag to its 0–1 journal-component score:
    /// ``journalEntryScore`` for a day with a written entry, ``checkInOnlyScore`` when
    /// `checkInOnly` says the day holds nothing but mood check-ins, and ``noJournalEntryScore`` for
    /// none. The tag decides only WHETHER there is an entry — how the day felt never costs points
    /// (see ``journalMoodScore(for:)`` for where the feeling still goes). `checkInOnly` defaults to
    /// `false`, so a caller that never passes it scores exactly as before the check-in rule.
    public static func journalComponentScore(for tag: FeelingTag?, checkInOnly: Bool = false) -> Double {
        guard tag != nil else { return noJournalEntryScore }
        return checkInOnly ? checkInOnlyScore : journalEntryScore
    }

    /// Whether a day's journal holds ONLY one-tap mood check-ins: at least one entry, and every entry
    /// one that `FernletStore.logQuickMood` positively marked (`isQuickMood`) and that still has no
    /// text. One written entry anywhere in the day makes it a written day.
    ///
    /// Never inferred from empty text alone. A sealed entry synced from another device, or one read
    /// while the private lock is closed, also has empty text but `isQuickMood == false`, so it
    /// counts as written and keeps its full credit. The same goes for a check-in saved before the
    /// marker existed: it decodes as `false`, so an old day never loses points to this rule.
    public static func isCheckInOnly(_ entries: [JournalEntry]) -> Bool {
        guard !entries.isEmpty else { return false }
        return entries.allSatisfy { $0.isQuickMood && $0.text.isEmpty }
    }

    /// How the day felt, on the retired tag-weighted scale (hard 0.3 … bright 1.0; no entry reads as
    /// a quiet 0.55).
    ///
    /// No longer scored. `computeBreakdown` carries it as the UNWEIGHTED `"mood"` breakdown entry,
    /// because the app's period bridge reads a per-day mood from the stored breakdown to learn which
    /// cycle phases are personally harder — and before the flattening that mood WAS the `"journal"`
    /// component. Reading the flat credit instead would turn "mood tends to be tender in this phase"
    /// into "you journal less in this phase". The values are the retired journal values exactly, so
    /// the bridge's inputs are byte-identical to what it read before.
    public static func journalMoodScore(for tag: FeelingTag?) -> Double {
        switch tag {
        case .bright: 1
        case .good: 0.85
        case .neutral: 0.6
        case .quiet: 0.55
        case .tired: 0.4
        case .hard: 0.3
        case nil: 0.55
        }
    }

    /// Maps a self-reported sleep quality to a 0–1 score, optionally refined with HealthKit
    /// signals. With only `quality` supplied the result is identical to the original enum mapping
    /// (so existing callers and snapshots are unaffected). When `sleepHours` is present the score
    /// blends the subjective quality with an objective duration factor; when stage data is present
    /// a small bonus/penalty is applied for deep/REM proportions.
    ///
    /// This is TODAY'S formula, kept unchanged on purpose (2026-12-01). The day's sleep part is now
    /// ``feltFirstSleepScore(_:sleepHours:stages:reading:isSick:)`` whenever `computeBreakdown` is
    /// given a ``SleepScoringReading``, and this function stays as three things: the floor that
    /// score can never fall below, the unweighted `"legacySleep"` reading the period bridge compares
    /// across cycle phases, and what ``recoveryReadinessScore(restingHeartRateBPM:heartRateVariabilityMS:sleepQuality:sleepHours:)``
    /// reads, so the Move readiness line does not shift.
    public static func sleepScore(_ quality: SleepQuality?, sleepHours: Double? = nil, stages: SleepStagesData? = nil) -> Double {
        let base: Double
        switch quality {
        case .great: base = 1
        case .good: base = 0.8
        case .ok: base = 0.6
        case .poor: base = 0.35
        case nil: base = 0.6
        }
        guard sleepHours != nil || (stages?.hasStageBreakdown ?? false) else { return base }

        var score = base
        if let sleepHours {
            // 70% subjective quality, 30% objective duration — keeps the user's felt experience
            // primary while letting an unusually short/long night move the needle.
            score = base * 0.7 + sleepDurationFactor(sleepHours) * 0.3
        }
        if let bonus = sleepStageQualityBonus(stages) {
            score += bonus
        }
        return min(max(score, 0), 1)
    }

    /// Objective duration quality, 0–1. 7–9 h is ideal; short sleep is penalised more steeply than
    /// long sleep.
    public static func sleepDurationFactor(_ hours: Double) -> Double {
        if hours >= 7 && hours <= 9 { return 1 }
        if hours >= 6 && hours < 7 { return 0.85 }
        if hours >= 5 && hours < 6 { return 0.65 }
        if hours < 5 { return max(0.3, hours / 5 * 0.45) }
        if hours > 9 && hours <= 10 { return 0.9 }
        return 0.75 // > 10 h
    }

    /// Small ±bonus from sleep-stage proportions. Returns nil when there is no usable stage
    /// breakdown. Healthy adult reference: deep ≈ 13–23 %, REM ≈ 20–25 % of total asleep time.
    public static func sleepStageQualityBonus(_ stages: SleepStagesData?) -> Double? {
        guard let stages, stages.hasStageBreakdown,
              let total = stages.totalAsleepMinutes, total > 0 else { return nil }
        let deepPct = (stages.deepMinutes ?? 0) / total
        let remPct = (stages.remMinutes ?? 0) / total
        var bonus = 0.0
        if deepPct >= 0.13 { bonus += 0.03 } else if deepPct < 0.08 { bonus -= 0.03 }
        if remPct >= 0.20 { bonus += 0.03 } else if remPct < 0.13 { bonus -= 0.03 }
        return bonus
    }

    /// Exercise/movement quality, 0–1. With no HealthKit activity supplied this reproduces the
    /// original `workoutCount > 0 ? 0.9 : 0.45` behaviour exactly. When activity is present, a
    /// genuinely active day lifts the score — most notably so that days with real movement but no
    /// manually-logged workout are no longer flattened to 0.45.
    ///
    /// This is the EARLIER formula, kept unchanged on purpose (2026-12-01). The day's exercise part
    /// is ``richerExerciseScore(workoutCount:steps:activeEnergyKilocalories:exerciseMinutes:reading:)``
    /// whenever `computeBreakdown` is given an ``ExerciseScoringReading``, and this function stays
    /// as three things: the score of a workout whose level or length is unknown, the score of a day
    /// with no session and nothing lifting it, and the unweighted `"legacyWorkout"` reading the
    /// period bridge compares across cycle phases.
    public static func exerciseIntensityScore(
        workoutCount: Int,
        steps: Int? = nil,
        activeEnergyKilocalories: Double? = nil,
        exerciseMinutes: Double? = nil
    ) -> Double {
        let base = workoutCount > 0 ? 0.9 : 0.45
        guard steps != nil || activeEnergyKilocalories != nil || exerciseMinutes != nil else { return base }

        let steps = steps ?? 0
        let energy = activeEnergyKilocalories ?? 0
        let exercise = exerciseMinutes ?? 0
        let bonus: Double
        if steps >= 10_000 || energy >= 500 || exercise >= 30 {
            bonus = workoutCount > 0 ? 0.1 : 0.25
        } else if steps >= 6_000 || energy >= 250 || exercise >= 15 {
            bonus = workoutCount > 0 ? 0.05 : 0.15
        } else {
            bonus = 0
        }
        return min(max(base + bonus, 0), 1)
    }

    /// Autonomic recovery readiness, 0–1, synthesised from resting HR + HRV and sleep. Returns nil
    /// when neither HR nor HRV is available (so callers can cleanly fall back to behaviour-only
    /// signals). Higher HRV and lower resting HR indicate better recovery.
    ///
    /// The sleep part is TODAY'S ``sleepScore(_:sleepHours:stages:)`` on purpose, not the richer
    /// sleep score: the derived-signal gates compare this value, and the Move readiness line must
    /// not shift when the day's sleep part does (2026-12-01).
    public static func recoveryReadinessScore(
        restingHeartRateBPM: Double?,
        heartRateVariabilityMS: Double?,
        sleepQuality: SleepQuality?,
        sleepHours: Double?
    ) -> Double? {
        guard restingHeartRateBPM != nil || heartRateVariabilityMS != nil else { return nil }
        var components: [Double] = []
        if let hrv = heartRateVariabilityMS {
            // ~10 ms → 0, ~80 ms → 1 (clamped). SDNN overnight is a coarse recovery proxy.
            components.append(min(max((hrv - 10) / 70, 0), 1))
        }
        if let rhr = restingHeartRateBPM {
            // ~45 bpm → 1, ~95 bpm → 0 (clamped).
            components.append(min(max(1 - (rhr - 45) / 50, 0), 1))
        }
        components.append(sleepScore(sleepQuality, sleepHours: sleepHours))
        guard components.isEmpty == false else { return nil }
        return components.reduce(0, +) / Double(components.count)
    }

    /// Personal-care score from the checked built-in hygiene items (convenience over the count-based overload).
    public static func hygieneScore(_ checked: Set<HygieneItem>) -> Double {
        hygieneScore(completedCount: checked.count, taskCount: HygieneItem.allCases.count)
    }

    /// Fraction of the day's personal-care tasks completed, clamped to 0–1 (0 when there are no tasks).
    public static func hygieneScore(completedCount: Int, taskCount: Int) -> Double {
        guard taskCount > 0 else { return 0 }
        return min(Double(completedCount) / Double(taskCount), 1)
    }

    /// Convenience over `computeBreakdown` that returns only the overall 0–1 score.
    ///
    /// Same parameters and identity-preserving defaults; callers that need the per-component
    /// sub-scores or the applied weight vector use `computeBreakdown` directly.
    public static func compute(
        journalTag: FeelingTag?,
        journalIsCheckInOnly: Bool = false,
        mealCount: Int,
        workoutCount: Int,
        sleepQuality: SleepQuality?,
        bottleCount: Int,
        hydrationTarget: Int,
        hygiene: Set<HygieneItem>,
        hygieneTaskCount: Int = HygieneItem.allCases.count,
        completedPersonalCareTaskCount: Int? = nil,
        weights: ScoringWeights,
        isSick: Bool = false,
        nutrientGaps: [NutrientGap] = [],
        micronutrientDataCoverageRatio: Double = 0,
        sleepHours: Double? = nil,
        sleepStages: SleepStagesData? = nil,
        activitySteps: Int? = nil,
        activeEnergyKilocalories: Double? = nil,
        exerciseMinutes: Double? = nil,
        periodAdjustment: PeriodScoringAdjustment = .none,
        stressModifier: Double = 0,
        sleepReading: SleepScoringReading? = nil,
        foodReading: FoodScoringReading? = nil,
        exerciseReading: ExerciseScoringReading? = nil
    ) -> Double {
        computeBreakdown(
            journalTag: journalTag,
            journalIsCheckInOnly: journalIsCheckInOnly,
            mealCount: mealCount,
            workoutCount: workoutCount,
            sleepQuality: sleepQuality,
            bottleCount: bottleCount,
            hydrationTarget: hydrationTarget,
            hygiene: hygiene,
            hygieneTaskCount: hygieneTaskCount,
            completedPersonalCareTaskCount: completedPersonalCareTaskCount,
            weights: weights,
            isSick: isSick,
            nutrientGaps: nutrientGaps,
            micronutrientDataCoverageRatio: micronutrientDataCoverageRatio,
            sleepHours: sleepHours,
            sleepStages: sleepStages,
            activitySteps: activitySteps,
            activeEnergyKilocalories: activeEnergyKilocalories,
            exerciseMinutes: exerciseMinutes,
            periodAdjustment: periodAdjustment,
            stressModifier: stressModifier,
            sleepReading: sleepReading,
            foodReading: foodReading,
            exerciseReading: exerciseReading
        ).overall
    }

    /// Computes the overall score along with the per-component sub-scores and the applied
    /// (sickness-adjusted) weight vector. `compute` returns only `.overall`; callers that need
    /// to persist the breakdown (`DailyHealthScore`) use this directly.
    ///
    /// `journalTag` is the day's LAST entry's tag (nil for no entry). `journalIsCheckInOnly` is
    /// ``isCheckInOnly(_:)`` over the same day's entries; a day holding only mood check-ins earns
    /// ``checkInOnlyScore``. The mood reading ignores it and reads the tag alone.
    ///
    /// `sleepReading` turns the richer sleep score on (owner's picks 2026-12-01): the sleep part is
    /// then ``feltFirstSleepScore(_:sleepHours:stages:reading:isSick:)``, and today's formula for the
    /// same night rides along as the unweighted `"legacySleep"` entry. With the default, nil, the
    /// sleep part and the whole breakdown are what they were before the reading existed.
    ///
    /// `foodReading` and `exerciseReading` do the same for the richer food score
    /// (``richerFoodScore(mealCount:reading:)``, with the micronutrient nudge still on top) and the
    /// richer exercise score
    /// (``richerExerciseScore(workoutCount:steps:activeEnergyKilocalories:exerciseMinutes:reading:)``):
    /// the earlier formulas ride along as the unweighted `"legacyMeal"` and `"legacyWorkout"`
    /// entries, and with the default, nil, each part is what it was before its reading existed. On a
    /// sick day exercise still carries no weight, whatever the reading says.
    public static func computeBreakdown(
        journalTag: FeelingTag?,
        journalIsCheckInOnly: Bool = false,
        mealCount: Int,
        workoutCount: Int,
        sleepQuality: SleepQuality?,
        bottleCount: Int,
        hydrationTarget: Int,
        hygiene: Set<HygieneItem>,
        hygieneTaskCount: Int = HygieneItem.allCases.count,
        completedPersonalCareTaskCount: Int? = nil,
        weights: ScoringWeights,
        isSick: Bool = false,
        nutrientGaps: [NutrientGap] = [],
        micronutrientDataCoverageRatio: Double = 0,
        sleepHours: Double? = nil,
        sleepStages: SleepStagesData? = nil,
        activitySteps: Int? = nil,
        activeEnergyKilocalories: Double? = nil,
        exerciseMinutes: Double? = nil,
        periodAdjustment: PeriodScoringAdjustment = .none,
        stressModifier: Double = 0,
        sleepReading: SleepScoringReading? = nil,
        foodReading: FoodScoringReading? = nil,
        exerciseReading: ExerciseScoringReading? = nil
    ) -> ScoreBreakdown {
        // The earlier food and exercise formulas always run: each is its part when no reading is
        // passed, and the bridge's unweighted reading when one is.
        let micronutrientModifier = micronutrientDataCoverageRatio >= 0.5 ? micronutrientModifier(from: nutrientGaps) : 0
        let legacyMealScore = min(max(earlierMealLadderScore(mealCount: mealCount) + micronutrientModifier, 0), 1)
        let mealScore = foodReading.map {
            min(max(richerFoodScore(mealCount: mealCount, reading: $0) + micronutrientModifier, 0), 1)
        } ?? legacyMealScore
        let legacyWorkoutScore = exerciseIntensityScore(
            workoutCount: workoutCount,
            steps: activitySteps,
            activeEnergyKilocalories: activeEnergyKilocalories,
            exerciseMinutes: exerciseMinutes
        )
        let workoutScore = exerciseReading.map {
            richerExerciseScore(workoutCount: workoutCount, steps: activitySteps,
                                activeEnergyKilocalories: activeEnergyKilocalories,
                                exerciseMinutes: exerciseMinutes, reading: $0)
        } ?? legacyWorkoutScore
        // Hydration target: the sickness multiplier (×1.2) and the period relief (×0.85, a *softer*
        // expectation on a personally-harder phase) compose. With `.none` relief the target is
        // byte-identical to the period-unaware result.
        let sicknessTarget = isSick ? Int(ceil(Double(hydrationTarget) * 1.2)) : hydrationTarget
        let reliefTarget = periodAdjustment.hydrationRelief == .suggested
            ? Int((Double(sicknessTarget) * 0.85).rounded())
            : sicknessTarget
        let target = max(reliefTarget, 1)
        let hydrationScore = min(Double(bottleCount) / Double(target), 1)
        let adjustedWeights = weights.adjustedForSickness(isSick).adjustedForPeriod(periodAdjustment.leniency)
        let careCompletedCount = completedPersonalCareTaskCount ?? hygiene.count
        let careScore = hygieneScore(completedCount: careCompletedCount, taskCount: hygieneTaskCount)
        let journalScore = journalComponentScore(for: journalTag, checkInOnly: journalIsCheckInOnly)
        // Today's sleep formula always runs: it is the sleep part when no reading is passed, and the
        // floor and the bridge's unweighted reading when one is.
        let legacySleepScore = sleepScore(sleepQuality, sleepHours: sleepHours, stages: sleepStages)
        let sleepScoreValue = sleepReading.map {
            feltFirstSleepScore(sleepQuality, sleepHours: sleepHours, stages: sleepStages, reading: $0, isSick: isSick)
        } ?? legacySleepScore
        let baseOverall = min(
            journalScore * adjustedWeights.journalWeight +
            mealScore * adjustedWeights.mealWeight +
            workoutScore * adjustedWeights.workoutWeight +
            sleepScoreValue * adjustedWeights.sleepWeight +
            hydrationScore * adjustedWeights.hydrationWeight +
            careScore * adjustedWeights.hygieneWeight,
            1
        )
        // Gentle stress modifier (opt-in "body signals"): a small, capped additive nudge on the
        // overall — never a component, never dominant (mirrors `micronutrientModifier`). The
        // clamp is re-applied here so no caller can exceed ±[−0.04, +0.02]. With the default 0
        // the result is byte-identical to the stress-unaware score.
        let clampedStressModifier = StressEngine.clampScoringModifier(stressModifier)
        let overall = clampedStressModifier == 0
            ? baseOverall
            : min(max(baseOverall + clampedStressModifier, 0), 1)
        var components: [String: Double] = [
            "journal": journalScore,
            // Unweighted: never enters `overall`. The period bridge's mood reading.
            "mood": journalMoodScore(for: journalTag),
            "meal": mealScore,
            "workout": workoutScore,
            "sleep": sleepScoreValue,
            "hydration": hydrationScore,
            "hygiene": careScore
        ]
        // Unweighted, and only beside the richer sleep score: the period bridge's sleep reading.
        if sleepReading != nil { components[legacySleepComponentKey] = legacySleepScore }
        // The same for the richer food and exercise scores: the bridge's meal and workout readings.
        if foodReading != nil { components[legacyMealComponentKey] = legacyMealScore }
        if exerciseReading != nil { components[legacyWorkoutComponentKey] = legacyWorkoutScore }
        return ScoreBreakdown(overall: overall, components: components, appliedWeights: adjustedWeights)
    }

    /// The derived signals carry both a 7-day and a 14-day micronutrient record, each holding
    /// the full nutrient set. Flattening them would let `micronutrientModifier` count a single
    /// nutrient gap (or coverage) twice. Collapse to one entry per nutrient with a status-aware
    /// tie-break: a `.gap` in any window must survive (the modifier penalises persistent gaps,
    /// so a recent 7-day gap must not be masked by a 14-day `.covered`), and within the same
    /// status the longer window wins — both keep `windowDays >= 7` so the filter still matches.
    public static func dedupedNutrientGaps(from gaps: [NutrientGap]) -> [NutrientGap] {
        var byKey: [String: NutrientGap] = [:]
        for gap in gaps {
            guard let existing = byKey[gap.nutrientKey] else {
                byKey[gap.nutrientKey] = gap
                continue
            }
            if preferNutrientGap(gap, over: existing) {
                byKey[gap.nutrientKey] = gap
            }
        }
        return Array(byKey.values)
    }

    private static func preferNutrientGap(_ candidate: NutrientGap, over existing: NutrientGap) -> Bool {
        if candidate.status == .gap && existing.status != .gap { return true }
        if candidate.status != .gap && existing.status == .gap { return false }
        return candidate.windowDays > existing.windowDays
    }

    /// Fraction of the supplied meals carrying usable micronutrient data (forwards to
    /// `MicronutrientGapAnalyzer`); the micronutrient modifier only applies at ≥ 0.5 coverage.
    public static func micronutrientDataCoverageRatio(for meals: [Meal]) -> Double {
        MicronutrientGapAnalyzer.micronutrientDataCoverageRatio(for: meals)
    }

    /// The small, capped meal-score nudge from windowed nutrient gaps: persistent reliable gaps
    /// subtract up to −0.05; well-covered nutrients add up to +0.03 (never both).
    public static func micronutrientModifier(from nutrientGaps: [NutrientGap]) -> Double {
        let reliableSignals = nutrientGaps.filter { $0.dataCoverageRatio >= 0.5 }
        guard reliableSignals.isEmpty == false else { return 0 }
        let persistentGaps = reliableSignals.filter { $0.status == .gap && $0.windowDays >= 7 }
        if persistentGaps.isEmpty == false {
            return max(Double(persistentGaps.count) * -0.015, -0.05)
        }
        let covered = reliableSignals.filter { $0.status == .covered && $0.coverageRatio >= 0.5 }
        return min(Double(covered.count) * 0.01, 0.03)
    }

    /// Bands a 0–1 score into the companion's presentation state; `isSick` overrides everything to `.sick`.
    public static func state(for score: Double, isSick: Bool = false) -> CompanionState {
        if isSick { return .sick }
        if score >= 0.75 { return .thriving }
        if score >= 0.50 { return .okay }
        if score >= 0.25 { return .tired }
        return .resting
    }
}

/// Deterministic keyword-heuristic meal estimator — the always-available local fallback for
/// meal logging.
///
/// The bottom rung of the meal-analysis ladder: when the AI providers and the food-catalog match
/// decline or fail, `parse` still turns a free-text description into a saved `Meal` with rough
/// keyword-derived macros, marked "Estimated" so the review flow can revisit it later.
/// `MealResolutionService`, `DiaryStore`, `SavedRecipeService`, and AIProviders'
/// `FoundationFoodSelection` also borrow `classifyMealType` / `mealName` piecemeal to fill the
/// gaps the smarter paths leave blank. Pure statics — no I/O, no state.
public enum MealParser {
    /// Builds a locally estimated `Meal` from a free-text description — never fails, never leaves the device.
    public static func parse(_ description: String, fallbackType: MealType? = nil) -> Meal {
        let type = fallbackType ?? classifyMealType(description)
        let macros = estimateMacros(description, type: type)
        return Meal(
            name: mealName(from: description),
            mealType: type,
            macros: macros,
            quality: macros.protein >= Macros.goodProteinThreshold ? .good : .ok,
            confidence: MealConfidence.estimated.token,
            note: "A rough estimate from what you typed. Check the amounts if it looks off.",
            source: MealLogSource.manual
        )
    }

    /// Picks the meal slot: a slot word in the description wins, otherwise the (injectable) hour of day decides.
    ///
    /// Only the slot words override the clock: "breakfast", "lunch", "dinner" or "supper", "snack", and the
    /// workout phrases ("pre-workout", "before gym", "before lift"; "post-workout", "after gym", "after lift").
    /// They are checked in that order, so the first one found answers. Food and amount words decide nothing
    /// (owner's decision, 2026-11-30, food search review finding F13): "oatmeal", "pancake" and "waffle" used to
    /// file a meal as Breakfast at any hour, "sandwich" as Lunch and "handful" as a Snack, so a sandwich typed at
    /// 10 pm landed under Lunch. With no slot word the hour table answers: before 10 breakfast, before 14 lunch,
    /// before 17 snack, otherwise dinner. `hour` is 0 to 23 and defaults to the current hour on the device's
    /// calendar; tests pass a fixed one.
    public static func classifyMealType(_ description: String, hour: Int = Calendar.current.component(.hour, from: .now)) -> MealType {
        let lower = description.lowercased()
        if lower.contains("breakfast") { return .breakfast }
        if lower.contains("lunch") { return .lunch }
        if lower.contains("dinner") || lower.contains("supper") { return .dinner }
        if lower.contains("pre-workout") || lower.contains("before gym") || lower.contains("before lift") { return .preWorkout }
        if lower.contains("post-workout") || lower.contains("after gym") || lower.contains("after lift") { return .postWorkout }
        if lower.contains("snack") { return .snack }
        if hour < 10 { return .breakfast }
        if hour < 14 { return .lunch }
        if hour < 17 { return .snack }
        return .dinner
    }

    /// Derives a short display name from the first few words of the description ("Meal" when empty).
    public static func mealName(from description: String) -> String {
        let words = description
            .replacingOccurrences(of: "from", with: " ")
            .split(separator: " ")
            .prefix(5)
            .map(String.init)
        let name = words.joined(separator: " ").trimmingCharacters(in: .punctuationCharacters)
        return name.isEmpty ? "Meal" : name.capitalized
    }

    /// Rough keyword-bumped macro estimate, clamped to plausible single-meal ceilings.
    private static func estimateMacros(_ description: String, type: MealType) -> Macros {
        let lower = description.lowercased()
        var protein = 18
        var carbs = 35
        var fat = 14

        if lower.contains("chicken") || lower.contains("turkey") || lower.contains("protein") || lower.contains("steak") || lower.contains("fish") {
            protein += 20
            fat += 4
        }
        if lower.contains("egg") || lower.contains("yogurt") || lower.contains("tofu") {
            protein += 12
            fat += 6
        }
        if lower.contains("rice") || lower.contains("pasta") || lower.contains("bread") || lower.contains("toast") || lower.contains("oat") || lower.contains("tortilla") {
            carbs += 35
        }
        if lower.contains("salad") || lower.contains("vegetable") || lower.contains("greens") {
            carbs = max(18, carbs - 12)
            fat = max(8, fat - 4)
        }
        if lower.contains("fried") || lower.contains("burger") || lower.contains("pizza") || lower.contains("taco") || lower.contains("cheese") {
            fat += 16
            carbs += 18
        }
        if type == .snack {
            protein = max(8, protein - 8)
            carbs = max(12, carbs - 12)
            fat = max(6, fat - 6)
        }

        return Macros(protein: min(protein, 90), carbs: min(carbs, 160), fat: min(fat, 80))
    }
}

/// Deterministic local fallbacks for workout planning: a same-day session suggestion and
/// three gentle starter fitness goals.
///
/// `defaultGoals` seeds onboarding (`OnboardingCoordinator`) and the goals sheet with starter
/// `FitnessGoal`s shaped around the user's stated interests and constraints. `suggestion` builds an
/// energy-matched `Workout` without AI; it currently has no production call sites — only
/// `defaultGoals` is wired into the app. Pure statics, no state.
///
/// Localization (2026-10-20): the suggestion's NAME is a frozen English `WorkoutFallbackName`
/// (it is the stored `Workout.name`, drawn through `Workout.displayedName`), its exercise lines are
/// plan text and stay English like every other plan's, and its note and every field of the starter
/// goals are composed in the device's language from `WorkoutFallbackCopy`, as the planner's own
/// notes are: they are stored on the row or the goal and drawn as stored, and nothing compares them.
public enum WorkoutPlanner {
    /// An energy-matched local `Workout` (25/40/55 min) aligned to the user's first fitness goal.
    public static func suggestion(energy: WorkoutIntensity, goal: String, context: String, goals: [FitnessGoal]) -> Workout {
        let alignedGoal = goals.first?.goal ?? goal
        let duration = energy == .light ? 25 : energy == .moderate ? 40 : 55
        let exercises: String
        switch energy {
        case .light:
            exercises = "Easy walk - 20 min\nMobility flow - 5 min\nBreathing reset - 2 min"
        case .moderate:
            exercises = "Goblet squat - 3 x 8\nDB row - 3 x 10\nIncline push-up - 3 x 8\nWalk - 10 min"
        case .hard:
            exercises = "Squat or leg press - 4 x 6\nBench or push-up - 4 x 8\nRow - 4 x 10\nCarry - 4 rounds"
        }
        let note = WorkoutFallbackCopy.suggestionNote(goal: alignedGoal.lowercased(), context: context)
        return Workout(name: WorkoutFallbackName.suggested(energy).rawValue, type: .mixed, exercises: exercises,
                       rpe: nil, notes: note, duration: duration, intensity: energy)
    }

    /// Three gentle starter `FitnessGoal`s (1-week / 4-week / 3-month) shaped around the stated
    /// interests and constraints.
    public static func defaultGoals(level: String, interests: String, constraints: String) -> [FitnessGoal] {
        let trimmedInterests = interests.trimmingCharacters(in: .whitespacesAndNewlines)
        let focus: String? = trimmedInterests.isEmpty ? nil : interests
        let limits = constraints.trimmingCharacters(in: .whitespacesAndNewlines)
        let weekly = WorkoutFallbackCopy.weeklyStructure(limits: limits)
        return [
            FitnessGoal(type: .strength, goal: WorkoutFallbackCopy.sessionsGoal(focus: focus),
                        timeframe: WorkoutFallbackCopy.oneWeek, metric: WorkoutFallbackCopy.sessionsCompleted,
                        weeklyStructure: weekly),
            FitnessGoal(type: .wellness, goal: WorkoutFallbackCopy.sustainableGoal,
                        timeframe: WorkoutFallbackCopy.fourWeeks, metric: WorkoutFallbackCopy.rpeMetric,
                        weeklyStructure: weekly),
            FitnessGoal(type: .exploring, goal: WorkoutFallbackCopy.rhythmGoal(focus: focus),
                        timeframe: WorkoutFallbackCopy.threeMonths, metric: WorkoutFallbackCopy.consistentWeeks,
                        milestones: [WorkoutFallbackCopy.weekFourCheckIn, WorkoutFallbackCopy.weekEightAdjust],
                        weeklyStructure: weekly)
        ]
    }
}

/// The words FernletScoring's AI-free workout fallbacks write into a suggestion's note and the
/// starter goals, each a `String(localized:bundle: .module)` key composed in the device's language.
///
/// Whole sentences only, with the user's own interests, constraints or goal as a placeholder: the
/// "general strength" a blank interests field used to splice in is a second whole sentence, so a
/// translator never has to agree a sentence with an English fragment.
enum WorkoutFallbackCopy {
    /// The note on `WorkoutPlanner.suggestion`'s workout: `goal` is the user's goal, lowercased as before.
    static func suggestionNote(goal: String, context: String) -> String {
        guard !context.isEmpty else {
            return String(localized: "workoutFallback.note.builtAround", defaultValue: "Built around \(goal).", bundle: .module,
                          comment: "Note on a workout suggested without AI. Argument: the person's fitness goal, e.g. 'complete 3 running sessions in a week'.")
        }
        return String(localized: "workoutFallback.note.builtAroundWithContext", defaultValue: "Built around \(goal) with: \(context).", bundle: .module,
                      comment: "Note on a workout suggested without AI. Arguments: the person's fitness goal, then what they said about today in their own words.")
    }

    /// The starter goals' shared weekly structure: `limits` is the user's constraints, trimmed.
    static func weeklyStructure(limits: String) -> String {
        guard !limits.isEmpty else {
            return String(localized: "workoutFallback.goal.weekly", defaultValue: "Three flexible sessions with one easier day between harder efforts.", bundle: .module,
                          comment: "Weekly structure of a starter fitness goal Fernlet wrote")
        }
        return String(localized: "workoutFallback.goal.weeklyAround", defaultValue: "Three flexible sessions shaped around: \(limits).", bundle: .module,
                      comment: "Weekly structure of a starter fitness goal Fernlet wrote. Argument: the person's own constraints, e.g. 'shoulder issues, hotel gyms only'.")
    }

    /// The one-week goal: `focus` is the user's interests, or nil for the general-strength default.
    static func sessionsGoal(focus: String?) -> String {
        guard let focus else {
            return String(localized: "workoutFallback.goal.sessionsGeneral", defaultValue: "Complete 3 general strength sessions in a week", bundle: .module,
                          comment: "A starter fitness goal Fernlet wrote, for someone who named no interests")
        }
        return String(localized: "workoutFallback.goal.sessions", defaultValue: "Complete 3 \(focus) sessions in a week", bundle: .module,
                      comment: "A starter fitness goal Fernlet wrote. Argument: the person's interests in their own words, e.g. 'running, mobility'.")
    }

    /// The three-month goal: `focus` as in ``sessionsGoal(focus:)``.
    static func rhythmGoal(focus: String?) -> String {
        guard let focus else {
            return String(localized: "workoutFallback.goal.rhythmGeneral", defaultValue: "Build a repeatable general strength rhythm", bundle: .module,
                          comment: "A starter fitness goal Fernlet wrote, for someone who named no interests")
        }
        return String(localized: "workoutFallback.goal.rhythm", defaultValue: "Build a repeatable \(focus) rhythm", bundle: .module,
                      comment: "A starter fitness goal Fernlet wrote. Argument: the person's interests in their own words, e.g. 'running, mobility'.")
    }

    /// The four-week goal.
    static var sustainableGoal: String {
        String(localized: "workoutFallback.goal.sustainable", defaultValue: "Keep most sessions at a sustainable effort", bundle: .module,
               comment: "A starter fitness goal Fernlet wrote")
    }

    /// The starter goals' timeframes and measures.
    static var oneWeek: String {
        String(localized: "workoutFallback.goal.oneWeek", defaultValue: "1 week", bundle: .module, comment: "Timeframe of a starter fitness goal")
    }
    static var fourWeeks: String {
        String(localized: "workoutFallback.goal.fourWeeks", defaultValue: "4 weeks", bundle: .module, comment: "Timeframe of a starter fitness goal")
    }
    static var threeMonths: String {
        String(localized: "workoutFallback.goal.threeMonths", defaultValue: "3 months", bundle: .module, comment: "Timeframe of a starter fitness goal")
    }
    static var sessionsCompleted: String {
        String(localized: "workoutFallback.goal.sessionsCompleted", defaultValue: "sessions completed", bundle: .module,
               comment: "How a starter fitness goal is measured, shown after its timeframe ('1 week - sessions completed')")
    }
    static var rpeMetric: String {
        String(localized: "workoutFallback.goal.rpeMostly", defaultValue: "RPE mostly 6-8", bundle: .module,
               comment: "How a starter fitness goal is measured: rate of perceived exertion mostly between 6 and 8 out of 10")
    }
    static var consistentWeeks: String {
        String(localized: "workoutFallback.goal.consistentWeeks", defaultValue: "10 consistent weeks", bundle: .module,
               comment: "How a starter fitness goal is measured")
    }
    static var weekFourCheckIn: String {
        String(localized: "workoutFallback.goal.weekFourCheckIn", defaultValue: "week 4 check-in", bundle: .module,
               comment: "A milestone of a starter fitness goal: look at how it is going in week 4")
    }
    static var weekEightAdjust: String {
        String(localized: "workoutFallback.goal.weekEightAdjust", defaultValue: "week 8 adjust", bundle: .module,
               comment: "A milestone of a starter fitness goal: adjust the plan in week 8")
    }

    /// The note on one of ``WorkoutSuggestionLibrary``'s templates, by its frozen name.
    ///
    /// Balanced Strength Circuit's note says how the user will feel (*centrado*, *centrada*), so it
    /// resolves through `AddressedCopy` for `address`, the user's term of address.
    static func templateNote(_ name: WorkoutFallbackName, addressing address: TermOfAddress) -> String {
        switch name {
        case .steadyCareWalk: String(localized: "workoutFallback.note.steadyCareWalk", defaultValue: "A simple local fallback for a balanced day.", bundle: .module, comment: "Note on the suggested workout 'Steady Care Walk'")
        case .balancedStrengthCircuit:
            AddressedCopy.string(
                LocalizedStringResource("workoutFallback.note.balancedStrengthCircuit", defaultValue: "Enough movement to feel grounded.",
                                        bundle: .module, comment: "Note on the suggested workout 'Balanced Strength Circuit'"),
                addressing: address)
        case .strengthBase: String(localized: "workoutFallback.note.strengthBase", defaultValue: "A repeatable strength template.", bundle: .module, comment: "Note on the suggested workout 'Strength Base'")
        case .hardStrengthDay: String(localized: "workoutFallback.note.hardStrengthDay", defaultValue: "Use only if energy is genuinely there.", bundle: .module, comment: "Note on the suggested workout 'Hard Strength Day'")
        case .lowFrictionWalk: String(localized: "workoutFallback.note.lowFrictionWalk", defaultValue: "Steady movement without optimization pressure.", bundle: .module, comment: "Note on the suggested workout 'Low Friction Walk'")
        case .moveAndStrength: String(localized: "workoutFallback.note.moveAndStrength", defaultValue: "A practical mixed session.", bundle: .module, comment: "Note on the suggested workout 'Move And Strength'")
        case .moodReset: String(localized: "workoutFallback.note.moodReset", defaultValue: "Start easy and let it count.", bundle: .module, comment: "Note on the suggested workout 'Mood Reset'")
        case .steadyMindCircuit: String(localized: "workoutFallback.note.steadyMindCircuit", defaultValue: "Predictable movement, low decision load.", bundle: .module, comment: "Note on the suggested workout 'Steady Mind Circuit'")
        case .recoveryFlow: String(localized: "workoutFallback.note.recoveryFlow", defaultValue: "Recovery still counts as care.", bundle: .module, comment: "Note on the suggested workout 'Recovery Flow'")
        case .softRebuild: String(localized: "workoutFallback.note.softRebuild", defaultValue: "Keep the ceiling low today.", bundle: .module, comment: "Note on the suggested workout 'Soft Rebuild'")
        case .trySomethingSmall: String(localized: "workoutFallback.note.trySomethingSmall", defaultValue: "Gather information, not perfection.", bundle: .module, comment: "Note on the suggested workout 'Try Something Small'")
        case .curiousChallenge: String(localized: "workoutFallback.note.curiousChallenge", defaultValue: "A contained experiment for a high-energy day.", bundle: .module, comment: "Note on the suggested workout 'Curious Challenge'")
        case .travelDayReset: travelDayNote
        case .suggestedLight, .suggestedModerate, .suggestedHard: ""
        }
    }
}

/// Static goal- and intensity-keyed library of hand-written local workout suggestions.
///
/// A read-only lookup of gentle `WorkoutSuggestion` templates per `GoalType`, intended as AI-free
/// fallback content. Goals without templates (currently `.sportsPrep`) silently fall back to the
/// `.wellness` set, and an intensity with no match falls back to every template for the goal.
/// As of the current tree it is exercised only by the unit tests — no production surface
/// consumes it.
public struct WorkoutSuggestionLibrary {
    /// Templates matching the goal and intensity; falls back to all of the goal's templates, and
    /// to the `.wellness` set for goals without any. `address` is the user's term of address, which
    /// a template's note agrees with.
    public static func suggestions(
        for goal: GoalType, intensity: WorkoutIntensity, addressing address: TermOfAddress
    ) -> [WorkoutSuggestion] {
        let table = templates(addressing: address)
        let base = table[goal] ?? table[.wellness] ?? []
        let matching = base.filter { $0.intensity == intensity }.map(\.suggestion)
        if matching.isEmpty {
            return base.map(\.suggestion)
        }
        return matching
    }

    /// The hand-written template table.
    ///
    /// R9: BUILT per call, not a stored `static let`. Its element type (`WorkoutSuggestion`,
    /// from FernletDomainModel) is not `Sendable`, so as shared storage under this target's
    /// nonisolated default it required a `nonisolated(unsafe)` opt-out — an unsafe seam bought
    /// purely by a missing conformance in another module. A function is not shared mutable state at
    /// all: each caller gets its own freshly built literal, so no opt-out is needed and the values
    /// are identical. The one caller binds it once (`let table = templates(addressing:)`), and the
    /// library is a small AI-free fallback table read on a suggestion miss, so rebuilding costs
    /// nothing. (It was a computed property until the notes took the user's term of address.)
    ///
    /// Localization (2026-10-20): each template's name is its frozen ``WorkoutFallbackName`` (a taken
    /// template is saved under it and drawn through `Workout.displayedName`), its exercise lines are
    /// plan text and stay English, and its note is composed in the device's language, agreed with
    /// `address`.
    private static func templates(
        addressing address: TermOfAddress
    ) -> [GoalType: [(intensity: WorkoutIntensity, suggestion: WorkoutSuggestion)]] {
        // One template: saved under `name`'s frozen spelling, with its localized note.
        let template = { (name: WorkoutFallbackName, exercises: String) in
            WorkoutSuggestion(name: name.rawValue, exercises: exercises,
                              notes: WorkoutFallbackCopy.templateNote(name, addressing: address))
        }
        return [
            .wellness: [
                (.light, template(.steadyCareWalk, "Easy walk - 20 min\nGentle stretch - 5 min")),
                (.moderate, template(.balancedStrengthCircuit, "Goblet squat - 3 x 8\nDB row - 3 x 10\nIncline push-up - 3 x 8"))
            ],
            .strength: [
                (.moderate, template(.strengthBase, "Squat or leg press - 4 x 6\nBench or push-up - 4 x 8\nRow - 4 x 10")),
                (.hard, template(.hardStrengthDay, "Main lift - 5 x 5\nAccessory pull - 4 x 8\nCarry - 4 rounds"))
            ],
            .weightManagement: [
                (.light, template(.lowFrictionWalk, "Brisk walk - 25 min\nMobility - 5 min")),
                (.moderate, template(.moveAndStrength, "Step-up - 3 x 10\nDB row - 3 x 10\nWalk - 12 min"))
            ],
            .mentalHealth: [
                (.light, template(.moodReset, "Outdoor walk - 15 min\nBreathing reset - 3 min\nNeck and shoulders - 5 min")),
                (.moderate, template(.steadyMindCircuit, "Bike or walk - 10 min\nBodyweight circuit - 3 rounds\nCooldown - 5 min"))
            ],
            .recovery: [
                (.light, template(.recoveryFlow, "Gentle mobility - 12 min\nEasy walk - 10 min\nBreathing - 3 min")),
                (.moderate, template(.softRebuild, "Light row - 3 x 12\nGlute bridge - 3 x 10\nWalk - 10 min"))
            ],
            .exploring: [
                (.light, template(.trySomethingSmall, "Walk a new route - 15 min\nPick one mobility drill - 5 min")),
                (.hard, template(.curiousChallenge, "Choose one main lift - 4 x 6\nChoose one carry - 4 rounds\nCooldown - 5 min"))
            ],
            // Bodybuilding reuses Strength's two frozen names (no new persisted spelling) with
            // hypertrophy rep ranges: a press, a pull and legs in the moderate base.
            .bodybuilding: [
                (.moderate, template(.strengthBase, "Squat or leg press - 4 x 10\nBench or push-up - 4 x 10\nRow - 4 x 12")),
                (.hard, template(.hardStrengthDay, "Main lift - 4 x 8\nAccessory push - 3 x 12\nAccessory pull - 3 x 12"))
            ]
        ]
    }
}
