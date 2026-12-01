//
//  RicherSleepScoringTests.swift
//  FernletTests
//
//  Richer scoring, part 1 (owner's picks 2026-12-01): the shared scoring-input builder and the
//  "how it felt comes first" sleep score. Nothing was checked against real days before this shipped
//  (the owner picked "ship straight away"), so every row of the plan's Sleep table is a case here,
//  with the exact number beside the two-decimal figure the table prints.
//

import Foundation
import Testing
import FernletDomainModel
import FernletScoring
@testable import FernletPersistence
import LocalPersistence
import DiaryStore
import PeriodContextBridge
@testable import Fernlet

@MainActor
struct RicherSleepScoringTests {

    // MARK: - The plan's Sleep table

    /// One row of the Sleep table in the richer-scoring plan.
    struct Night {
        var label: String
        var quality: SleepQuality?
        /// Apple Health's hours, nil when it has none.
        var healthHours: Double?
        /// The hours on the sleep log (typed by hand in the table's one such row).
        var loggedHours: Double?
        /// Deep and REM as shares of the time asleep, nil for a night with no stages.
        var deepShare: Double?
        var remShare: Double?
        var awakeMinutes: Double?
        /// Today's formula, exactly, and as the table prints it.
        var today: Double
        var todayPrinted: Double
        /// The richer score, exactly, and as the table prints it.
        var feltFirst: Double
        var feltFirstPrinted: Double

        var stages: SleepStagesData? {
            guard let deepShare, let remShare, let hours = healthHours else { return nil }
            let total = hours * 60
            return SleepStagesData(deepMinutes: total * deepShare, coreMinutes: total * (1 - deepShare - remShare),
                                   remMinutes: total * remShare, awakeMinutes: awakeMinutes, totalAsleepMinutes: total)
        }
    }

    /// 5.5 h against the 7 h edge with a 10% deep share, a 15% REM share and 90 minutes awake:
    /// 0.70 × 5.5/7 + 0.15 × 0.10/0.13 + 0.15 × 0.15/0.20 − 0.0375.
    private static let shortBrokenNightTracked = 0.70 * (5.5 / 7) + 0.15 * (0.10 / 0.13) + 0.15 * 0.75 - 0.0375

    static let table: [Night] = [
        Night(label: "Watch tracked 8 h with good stages, no rating", quality: nil, healthHours: 8,
              deepShare: 0.16, remShare: 0.22, awakeMinutes: 20,
              today: 0.78, todayPrinted: 0.78, feltFirst: 1.0, feltFirstPrinted: 1.00),
        Night(label: "Phone tracked 8 h (no stages), no rating", quality: nil, healthHours: 8,
              today: 0.72, todayPrinted: 0.72, feltFirst: 1.0, feltFirstPrinted: 1.00),
        Night(label: "Rated good, 7.5 h, good stages", quality: .good, healthHours: 7.5,
              deepShare: 0.15, remShare: 0.21, awakeMinutes: 25,
              today: 0.92, todayPrinted: 0.92, feltFirst: 0.92, feltFirstPrinted: 0.92),
        Night(label: "Rated great, 6.2 h, 70 min awake", quality: .great, healthHours: 6.2,
              deepShare: 0.14, remShare: 0.20, awakeMinutes: 70,
              today: 1.0, todayPrinted: 1.00, feltFirst: 1.0, feltFirstPrinted: 1.00),
        Night(label: "Rated poor, but 8 h with good stages", quality: .poor, healthHours: 8,
              deepShare: 0.16, remShare: 0.22, awakeMinutes: 20,
              today: 0.605, todayPrinted: 0.60, feltFirst: 0.61, feltFirstPrinted: 0.61),
        Night(label: "Rated ok, 5.5 h, 90 min awake", quality: .ok, healthHours: 5.5,
              deepShare: 0.10, remShare: 0.15, awakeMinutes: 90,
              today: 0.615, todayPrinted: 0.61, feltFirst: 0.36 + 0.4 * shortBrokenNightTracked, feltFirstPrinted: 0.66),
        Night(label: "No rating, 5.5 h, 90 min awake", quality: nil, healthHours: 5.5,
              deepShare: 0.10, remShare: 0.15, awakeMinutes: 90,
              today: 0.615, todayPrinted: 0.61, feltFirst: shortBrokenNightTracked, feltFirstPrinted: 0.74),
        Night(label: "Rated ok, typed 8 h by hand", quality: .ok, healthHours: nil, loggedHours: 8,
              today: 0.60, todayPrinted: 0.60, feltFirst: 0.76, feltFirstPrinted: 0.76),
        Night(label: "Rated good, nothing tracked or typed", quality: .good, healthHours: nil,
              today: 0.80, todayPrinted: 0.80, feltFirst: 0.80, feltFirstPrinted: 0.80)
    ]

    /// A figure the table prints to two decimals: within half a hundredth of the exact value.
    private static func prints(_ value: Double, as printed: Double) -> Bool {
        abs(value - printed) <= 0.005 + 1e-9
    }

    @Test func everyRowOfThePlansSleepTable() {
        #expect(Self.table.count == 9)
        for night in Self.table { Self.checkTableRow(night) }
    }

    private static func checkTableRow(_ night: Night) {
        let today = FernletScoring.sleepScore(night.quality, sleepHours: night.healthHours, stages: night.stages)
        let richer = FernletScoring.feltFirstSleepScore(
            night.quality, sleepHours: night.healthHours, stages: night.stages,
            reading: SleepScoringReading(hoursBand: .adult, loggedHours: night.loggedHours), isSick: false)
        #expect(abs(today - night.today) < 1e-9, "\(night.label): today's formula gives \(today)")
        #expect(prints(today, as: night.todayPrinted), "\(night.label): today's formula")
        #expect(abs(richer - night.feltFirst) < 1e-9, "\(night.label): the richer score is \(richer)")
        #expect(prints(richer, as: night.feltFirstPrinted), "\(night.label): the richer score")
        #expect(richer >= today, "\(night.label)")
    }

    /// The same rows through `computeBreakdown`: the reading makes the sleep part the richer score and
    /// adds today's formula as the unweighted entry; without it nothing at all changes.
    @Test func theBreakdownCarriesBothReadings() {
        for night in Self.table { Self.checkBreakdown(night) }
    }

    private static func checkBreakdown(_ night: Night) {
        let weights = GoalWeights.forGoal(.wellness)
        func breakdown(_ reading: SleepScoringReading?) -> ScoreBreakdown {
            FernletScoring.computeBreakdown(
                journalTag: .good, mealCount: 3, workoutCount: 1, sleepQuality: night.quality,
                bottleCount: 6, hydrationTarget: 8, hygiene: [.teethAM, .shower], weights: weights,
                sleepHours: night.healthHours, sleepStages: night.stages, sleepReading: reading)
        }
        let original = FernletScoring.computeBreakdown(
            journalTag: .good, mealCount: 3, workoutCount: 1, sleepQuality: night.quality,
            bottleCount: 6, hydrationTarget: 8, hygiene: [.teethAM, .shower], weights: weights,
            sleepHours: night.healthHours, sleepStages: night.stages)
        let unchanged = breakdown(nil)
        #expect(unchanged == original, "\(night.label)")
        #expect(unchanged.components[FernletScoring.legacySleepComponentKey] == nil, "\(night.label)")
        #expect(abs((unchanged.components["sleep"] ?? -1) - night.today) < 1e-9, "\(night.label)")

        let richer = breakdown(SleepScoringReading(hoursBand: .adult, loggedHours: night.loggedHours))
        #expect(abs((richer.components["sleep"] ?? -1) - night.feltFirst) < 1e-9, "\(night.label)")
        #expect(abs((richer.components[FernletScoring.legacySleepComponentKey] ?? -1) - night.today) < 1e-9, "\(night.label)")
        // The unweighted entry never enters the overall: only the sleep part's lift does.
        let lift = (night.feltFirst - night.today) * richer.appliedWeights.sleepWeight
        #expect(abs(richer.overall - (original.overall + lift)) < 1e-9, "\(night.label)")
        var others = richer.components
        others[FernletScoring.legacySleepComponentKey] = nil
        others["sleep"] = original.components["sleep"]
        #expect(others == original.components, "\(night.label)")
    }

    // MARK: - Never below today's score

    private static let gridStages: [SleepStagesData?] = {
        var all: [SleepStagesData?] = [nil, SleepStagesData(totalAsleepMinutes: 420)]
        for (deep, rem) in [(0.03, 0.08), (0.10, 0.15), (0.16, 0.22), (0.30, 0.30)] {
            for awake in [nil, 0, 45, 60, 105, 240] as [Double?] {
                all.append(SleepStagesData(deepMinutes: 420 * deep, coreMinutes: 420 * (1 - deep - rem),
                                           remMinutes: 420 * rem, awakeMinutes: awake, totalAsleepMinutes: 420))
            }
        }
        return all
    }()

    @Test func neverBelowTodaysScoreForTheSameNight() {
        let qualities: [SleepQuality?] = [nil, .poor, .ok, .good, .great]
        let healthHours: [Double?] = [nil, 0, 2, 4.9, 5, 5.5, 6, 6.2, 6.99, 7, 8, 9, 9.5, 10, 10.5, 14, 24]
        let loggedHours: [Double?] = [nil, 0, 3, 6.5, 8, 11, 24]
        let bands: [SleepHoursBand] = [.adult, .teen, .olderAdult]
        var checked = 0
        var failures: [String] = []
        for quality in qualities {
            for hours in healthHours {
                for logged in loggedHours {
                    for stages in Self.gridStages {
                        for band in bands {
                            for sick in [false, true] {
                                let today = FernletScoring.sleepScore(quality, sleepHours: hours, stages: stages)
                                let richer = FernletScoring.feltFirstSleepScore(
                                    quality, sleepHours: hours, stages: stages,
                                    reading: SleepScoringReading(hoursBand: band, loggedHours: logged), isSick: sick)
                                checked += 1
                                if richer < today || richer > 1 || richer < 0 || !richer.isFinite {
                                    failures.append("\(String(describing: quality)) hk \(String(describing: hours)) log \(String(describing: logged)) \(band) sick \(sick): \(richer) < \(today)")
                                }
                            }
                        }
                    }
                }
            }
        }
        #expect(checked == 5 * 17 * 7 * 26 * 3 * 2)
        #expect(failures.isEmpty, "\(failures.count) nights scored below today's formula, first: \(failures.prefix(3))")
    }

    /// Typed hours are not part of today's formula, so a short typed night cannot lower the score:
    /// rated ok and typed 4 h blends to 0.36 + 0.4 × 4/7 = 0.589, and stays at today's 0.60.
    @Test func aShortTypedNightCannotLowerTheScore() {
        let reading = SleepScoringReading(hoursBand: .adult, loggedHours: 4)
        #expect(FernletScoring.feltFirstSleepScore(.ok, sleepHours: nil, stages: nil, reading: reading, isSick: false) == 0.6)
        #expect(FernletScoring.feltFirstSleepScore(.great, sleepHours: nil, stages: nil, reading: reading, isSick: false) == 1.0)
    }

    // MARK: - Unknown adds nothing

    @Test func unknownAddsNothing() {
        let stages = SleepStagesData(deepMinutes: 70, coreMinutes: 280, remMinutes: 100, awakeMinutes: 200, totalAsleepMinutes: 450)
        for quality in [nil, .poor, .ok, .good, .great] as [SleepQuality?] {
            // No hours from Apple Health and none on the log: today's score, stages or not.
            for candidate in [nil, stages] as [SleepStagesData?] {
                let richer = FernletScoring.feltFirstSleepScore(
                    quality, sleepHours: nil, stages: candidate, reading: SleepScoringReading(), isSick: false)
                #expect(richer == FernletScoring.sleepScore(quality, sleepHours: nil, stages: candidate))
            }
            // Hours that are not a number: today's score.
            let broken = FernletScoring.feltFirstSleepScore(
                quality, sleepHours: nil, stages: nil,
                reading: SleepScoringReading(loggedHours: .nan), isSick: false)
            #expect(broken == FernletScoring.sleepScore(quality))
        }
        // No stages: the tracked score is the hours part alone.
        #expect(FernletScoring.trackedSleepScore(hours: 6, band: .adult, stages: nil, countsTimeAwake: true) == 6.0 / 7.0)
        // A bare asleep total is not a stage breakdown.
        let bare = SleepStagesData(awakeMinutes: 300, totalAsleepMinutes: 360)
        #expect(FernletScoring.trackedSleepScore(hours: 6, band: .adult, stages: bare, countsTimeAwake: true) == 6.0 / 7.0)
        // Minutes awake not known: nothing comes off.
        var unknownAwake = stages
        unknownAwake.awakeMinutes = nil
        var noneAwake = stages
        noneAwake.awakeMinutes = 0
        #expect(FernletScoring.trackedSleepScore(hours: 7.5, band: .adult, stages: unknownAwake, countsTimeAwake: true)
                == FernletScoring.trackedSleepScore(hours: 7.5, band: .adult, stages: noneAwake, countsTimeAwake: true))
        #expect(FernletScoring.sleepAwakeDeduction(nil) == 0)
    }

    // MARK: - Time awake, and its waivers

    @Test func theFirstFortyFiveMinutesAwakeAreFreeAndTheDeductionIsCapped() {
        func stages(awake: Double) -> SleepStagesData {
            SleepStagesData(deepMinutes: 76.8, coreMinutes: 297.6, remMinutes: 105.6, awakeMinutes: awake, totalAsleepMinutes: 480)
        }
        #expect(FernletScoring.sleepAwakeDeduction(stages(awake: 0)) == 0)
        #expect(FernletScoring.sleepAwakeDeduction(stages(awake: 45)) == 0)
        #expect(abs(FernletScoring.sleepAwakeDeduction(stages(awake: 75)) - 0.025) < 1e-12)
        #expect(abs(FernletScoring.sleepAwakeDeduction(stages(awake: 105)) - 0.05) < 1e-12)
        #expect(FernletScoring.sleepAwakeDeduction(stages(awake: 300)) == 0.05)
        // An 8 h night with good stages, no rating: 1.00, 0.975, 0.95, and no lower however long awake.
        let reading = SleepScoringReading()
        func score(awake: Double) -> Double {
            FernletScoring.feltFirstSleepScore(nil, sleepHours: 8, stages: stages(awake: awake), reading: reading, isSick: false)
        }
        #expect(abs(score(awake: 45) - 1.0) < 1e-9)
        #expect(abs(score(awake: 75) - 0.975) < 1e-9)
        #expect(abs(score(awake: 105) - 0.95) < 1e-9)
        #expect(abs(score(awake: 300) - 0.95) < 1e-9)
    }

    @Test func aSickDayTakesNoAwakeDeduction() {
        let stages = SleepStagesData(deepMinutes: 33, coreMinutes: 247.5, remMinutes: 49.5, awakeMinutes: 90, totalAsleepMinutes: 330)
        let reading = SleepScoringReading()
        let waived = Self.shortBrokenNightTracked + 0.0375
        // No rating: 0.7404 on an ordinary day, 0.7779 on a sick day.
        let unrated = FernletScoring.feltFirstSleepScore(nil, sleepHours: 5.5, stages: stages, reading: reading, isSick: false)
        let unratedSick = FernletScoring.feltFirstSleepScore(nil, sleepHours: 5.5, stages: stages, reading: reading, isSick: true)
        #expect(abs(unrated - Self.shortBrokenNightTracked) < 1e-9)
        #expect(abs(unratedSick - waived) < 1e-9)
        #expect(abs(unratedSick - 0.7778846153846153) < 1e-9)
        // Rated ok: 0.6562 on an ordinary day, 0.6712 on a sick day.
        let rated = FernletScoring.feltFirstSleepScore(.ok, sleepHours: 5.5, stages: stages, reading: reading, isSick: false)
        let ratedSick = FernletScoring.feltFirstSleepScore(.ok, sleepHours: 5.5, stages: stages, reading: reading, isSick: true)
        #expect(abs(rated - 0.6561538461538461) < 1e-9)
        #expect(abs(ratedSick - 0.6711538461538461) < 1e-9)
        // Through the breakdown: the sick flag reaches the sleep part.
        let sick = FernletScoring.computeBreakdown(
            journalTag: nil, mealCount: 1, workoutCount: 0, sleepQuality: .ok, bottleCount: 2, hydrationTarget: 8,
            hygiene: [], weights: GoalWeights.forGoal(.wellness), isSick: true,
            sleepHours: 5.5, sleepStages: stages, sleepReading: reading)
        #expect(abs((sick.components["sleep"] ?? -1) - 0.6711538461538461) < 1e-9)
        #expect(sick.appliedWeights == GoalWeights.forGoal(.wellness).adjustedForSickness(true), "the sick-day split is untouched")
    }

    @Test func aNightRatedGoodOrGreatTakesNoAwakeDeduction() {
        // Deep 12% and REM 19% of the night: neither earns nor costs anything in today's formula.
        func stages(hours: Double, awake: Double) -> SleepStagesData {
            let total = hours * 60
            return SleepStagesData(deepMinutes: total * 0.12, coreMinutes: total * 0.69, remMinutes: total * 0.19,
                                   awakeMinutes: awake, totalAsleepMinutes: total)
        }
        func score(_ quality: SleepQuality?, hours: Double, awake: Double) -> Double {
            FernletScoring.feltFirstSleepScore(quality, sleepHours: hours, stages: stages(hours: hours, awake: awake),
                                               reading: SleepScoringReading(), isSick: false)
        }
        let stageParts = 0.15 * (0.12 / 0.13) + 0.15 * (0.19 / 0.20)
        // Rated good, 8 h, four hours awake: 0.48 + 0.4 × 0.981 = 0.8724, above today's 0.86.
        #expect(score(.good, hours: 8, awake: 240) == score(.good, hours: 8, awake: 0))
        #expect(abs(score(.good, hours: 8, awake: 240) - (0.48 + 0.4 * (0.70 + stageParts))) < 1e-9)
        #expect(score(.good, hours: 8, awake: 240) > FernletScoring.sleepScore(.good, sleepHours: 8, stages: stages(hours: 8, awake: 240)))
        // Rated great, 6.5 h, four hours awake: 0.6 + 0.4 × 0.931 = 0.9724, above today's 0.955.
        #expect(score(.great, hours: 6.5, awake: 240) == score(.great, hours: 6.5, awake: 0))
        #expect(abs(score(.great, hours: 6.5, awake: 240) - (0.6 + 0.4 * (0.70 * (6.5 / 7) + stageParts))) < 1e-9)
        #expect(score(.great, hours: 6.5, awake: 240) > FernletScoring.sleepScore(.great, sleepHours: 6.5, stages: stages(hours: 6.5, awake: 240)))
        // The same 8 h night rated ok, poor, or not rated does take it: 0.4 × 0.05 under a rating, 0.05 alone.
        #expect(abs((score(.ok, hours: 8, awake: 0) - score(.ok, hours: 8, awake: 240)) - 0.02) < 1e-9)
        #expect(abs((score(.poor, hours: 8, awake: 0) - score(.poor, hours: 8, awake: 240)) - 0.02) < 1e-9)
        #expect(abs((score(nil, hours: 8, awake: 0) - score(nil, hours: 8, awake: 240)) - 0.05) < 1e-9)
    }

    // MARK: - The hours band

    @Test func theBandFollowsTheAgeGroup() {
        #expect(DayScoringInputs.sleepHoursBand(forAge: nil) == .adult)
        for age in [5, 13, 14, 17] { #expect(DayScoringInputs.sleepHoursBand(forAge: age) == .teen, "age \(age)") }
        for age in [18, 30, 64] { #expect(DayScoringInputs.sleepHoursBand(forAge: age) == .adult, "age \(age)") }
        for age in [65, 80, 120] { #expect(DayScoringInputs.sleepHoursBand(forAge: age) == .olderAdult, "age \(age)") }
        #expect(SleepHoursBand.teen == SleepHoursBand(lowerHours: 8, upperHours: 10))
        #expect(SleepHoursBand.adult == SleepHoursBand(lowerHours: 7, upperHours: 9))
        #expect(SleepHoursBand.olderAdult == SleepHoursBand(lowerHours: 7, upperHours: 8))
        #expect(SleepScoringReading().hoursBand == .adult)
    }

    @Test func hoursAreMeasuredAgainstTheBand() {
        // Inside the band 1.0; short of it hours ÷ the lower edge, never under 0.3; an hour over 0.9; beyond 0.75.
        #expect(FernletScoring.sleepHoursScore(7, band: .adult) == 1)
        #expect(FernletScoring.sleepHoursScore(9, band: .adult) == 1)
        #expect(FernletScoring.sleepHoursScore(6, band: .adult) == 6.0 / 7.0)
        #expect(FernletScoring.sleepHoursScore(1, band: .adult) == 0.3)
        #expect(FernletScoring.sleepHoursScore(0, band: .adult) == 0.3)
        #expect(FernletScoring.sleepHoursScore(9.5, band: .adult) == 0.9)
        #expect(FernletScoring.sleepHoursScore(10, band: .adult) == 0.9)
        #expect(FernletScoring.sleepHoursScore(10.5, band: .adult) == 0.75)
        // 7.5 h is a full night for an adult and 0.9375 for a teenager; 8.5 h is over the band at 65.
        #expect(FernletScoring.sleepHoursScore(7.5, band: .teen) == 0.9375)
        #expect(FernletScoring.sleepHoursScore(9.5, band: .teen) == 1)
        #expect(FernletScoring.sleepHoursScore(8.5, band: .olderAdult) == 0.9)
        #expect(FernletScoring.sleepHoursScore(9.5, band: .olderAdult) == 0.75)
        // A band nobody should build still cannot divide by zero.
        let broken = SleepHoursBand(lowerHours: 0, upperHours: -.infinity)
        #expect(broken.lowerHours == 1 && broken.upperHours == 9)
        #expect(FernletScoring.sleepHoursScore(.nan, band: .adult) == 0.3)
    }

    // MARK: - Readiness keeps today's formula

    @Test func readinessStillReadsTodaysSleepFormula() throws {
        // HRV 50 ms → 40/70, resting 55 bpm → 0.8, and sleep rated ok with 8 h → today's 0.72 (the richer
        // score would be 0.76).
        let readiness = try #require(FernletScoring.recoveryReadinessScore(
            restingHeartRateBPM: 55, heartRateVariabilityMS: 50, sleepQuality: .ok, sleepHours: 8))
        #expect(abs(readiness - (40.0 / 70.0 + 0.8 + 0.72) / 3) < 1e-9)
    }

    // MARK: - The one input builder

    private static func day(sleep: SleepLog?, context: HealthDailyContext? = nil) -> FernletDay {
        var day = FernletDay(date: "2026-06-20", meals: [], workouts: [],
                             journals: [JournalEntry(text: "Quiet day.", tag: .neutral)], sleep: sleep)
        day.healthContext = context
        return day
    }

    @Test func typedHoursCountWhenAppleHealthHasNone() {
        let store = makeTestStore()
        let typed = Self.day(sleep: SleepLog(hours: 8, quality: .ok, note: ""))
        let inputs = store.diary.scoringInputs(for: typed)
        #expect(inputs.sleepHours == nil)
        #expect(inputs.sleepQuality == .ok, "hours the person typed leave their rating alone")
        #expect(inputs.sleepReading.loggedHours == 8)
        let breakdown = store.scoreBreakdown(for: typed)
        #expect(abs((breakdown.components["sleep"] ?? -1) - 0.76) < 1e-9)
        #expect(breakdown.components[FernletScoring.legacySleepComponentKey] == 0.6)
        // Apple Health's hours win over the log's when it has them.
        let both = Self.day(sleep: SleepLog(hours: 4, quality: .ok, note: "typed over"),
                            context: HealthDailyContext(body: HealthBodyContext(sleepHours: 8)))
        #expect(abs((store.scoreBreakdown(for: both).components["sleep"] ?? -1) - 0.76) < 1e-9)
    }

    @Test func aLogHealthSyncCreatedCarriesNoRating() {
        let store = makeTestStore()
        // What HealthKit sync leaves behind on a tracked night nobody rated: its hours in the log,
        // the default quality, no note, and the marker saying the hours are Health's.
        let context = HealthDailyContext(body: HealthBodyContext(sleepHours: 8), healthKitSleepLogHours: 8)
        let shell = Self.day(sleep: SleepLog(hours: 8, quality: .ok, note: ""), context: context)
        #expect(shell.sleepLogIsHealthKitShell)
        #expect(store.diary.scoringInputs(for: shell).sleepQuality == nil)
        let breakdown = store.scoreBreakdown(for: shell)
        #expect(breakdown.components["sleep"] == 1.0, "a tracked 8 h night with no rating is a full night")
        #expect(abs((breakdown.components[FernletScoring.legacySleepComponentKey] ?? -1) - 0.72) < 1e-9)

        // After 18:00 the body context no longer holds last night's hours; the log and the marker do.
        let evening = Self.day(sleep: SleepLog(hours: 8, quality: .ok, note: ""),
                               context: HealthDailyContext(body: HealthBodyContext(), healthKitSleepLogHours: 8))
        #expect(evening.sleepLogIsHealthKitShell)
        #expect(store.scoreBreakdown(for: evening).components["sleep"] == 1.0)
        #expect(store.scoreBreakdown(for: evening).components[FernletScoring.legacySleepComponentKey] == 0.6)

        // A rating or a note the person gave makes the log theirs; so do hours they typed themselves.
        let rated = Self.day(sleep: SleepLog(hours: 8, quality: .poor, note: ""), context: context)
        let noted = Self.day(sleep: SleepLog(hours: 8, quality: .ok, note: "woke once"), context: context)
        let typed = Self.day(sleep: SleepLog(hours: 6.5, quality: .ok, note: ""), context: context)
        #expect(store.diary.scoringInputs(for: rated).sleepQuality == .poor)
        #expect(store.diary.scoringInputs(for: noted).sleepQuality == .ok)
        #expect(store.diary.scoringInputs(for: typed).sleepQuality == .ok)
        #expect(!Self.day(sleep: nil, context: context).sleepLogIsHealthKitShell)
    }

    @Test func theBandComesFromTheEffectiveProfile() {
        let store = makeTestStore()
        let night = Self.day(sleep: SleepLog(hours: 7.5, quality: .ok, note: ""))
        #expect(store.diary.scoringInputs(for: night).sleepReading.hoursBand == .adult, "the default profile is 30")
        store.settings.userProfile.age = 70
        #expect(store.diary.scoringInputs(for: night).sleepReading.hoursBand == .olderAdult)
        // This device's Apple Health birth date wins over the typed age.
        _ = store.diary.recordHealthImportedBodyProfile(DeviceHealthBodyProfile(age: 16))
        #expect(store.diary.scoringInputs(for: night).sleepReading.hoursBand == .teen)
        // 7.5 h, rated ok: 0.36 + 0.4 × 7.5/8 for a teenager; 0.76 for an adult.
        #expect(abs((store.scoreBreakdown(for: night).components["sleep"] ?? -1) - (0.36 + 0.4 * 0.9375)) < 1e-9)
    }

    private static func nourishingMeal() -> Meal {
        var meal = Meal(name: "Lentil soup", mealType: .lunch, macros: Macros(protein: 30, carbs: 50, fat: 12),
                        quality: .good, confidence: "high", note: "", source: "manual")
        var micro = Micronutrients()
        micro.fiber = 9; micro.vitaminA = 300; micro.vitaminC = 40; micro.calcium = 200; micro.iron = 6; micro.potassium = 900
        meal.micronutrientSnapshot = micro
        return meal
    }

    private static func gaps(_ status: NutrientGapStatus, count: Int) -> [NutrientGap] {
        (0..<count).map {
            NutrientGap(nutrientKey: "nutrient\($0)", nutrientName: "Nutrient \($0)", unit: "mg", windowDays: 7,
                        coverageRatio: status == .covered ? 0.9 : 0.2, dataCoverageRatio: 0.9, status: status)
        }
    }

    @Test func homeAndTheSavedDayReadTheSameInputs() {
        let store = makeTestStore()
        store.day.meals = [Self.nourishingMeal(), Self.nourishingMeal(), Self.nourishingMeal()]
        store.setSleep(hours: 8, quality: .ok, note: "")
        store.diary.attachScoringNutrientGaps { _ in [] }
        let withoutNudge = store.score
        #expect(store.scoreBreakdown(for: store.day).components["meal"] == 0.9)

        store.diary.attachScoringNutrientGaps { _ in Self.gaps(.covered, count: 4) }
        let saved = store.dailyHealthScore(for: store.day.date, day: store.day)
        #expect(saved.componentScores?["meal"] == 0.93, "the saved day carries the micronutrient nudge")
        #expect(saved.score == store.score, "Home and the saved day differ")
        #expect(saved.score == store.scoreBreakdown(for: store.day).overall)
        #expect(saved.companionState == store.companionState, "the background recompute reads the same builder")
        let weight = GoalWeights.forGoal(store.settings.selectedGoal).mealWeight
        #expect(abs((store.score - withoutNudge) - 0.03 * weight) < 1e-9)

        store.diary.attachScoringNutrientGaps { _ in Self.gaps(.gap, count: 2) }
        #expect(store.dailyHealthScore(for: store.day.date, day: store.day).componentScores?["meal"] == 0.87)
        #expect(store.dailyHealthScore(for: store.day.date, day: store.day).score == store.score)
    }

    /// Home's score goes through the builder with the journal entries a surface may show, and matches
    /// the breakdown for the same day in an ordinary session.
    @Test func homesScoreIsTheBuildersScore() {
        let store = makeTestStore()
        store.addJournal(text: "A steady day.", tag: .good)
        store.addMeal(from: "chicken and rice")
        store.setSleep(hours: 7.5, quality: .good, note: "")
        #expect(store.score == store.diary.scoringInputs(for: store.day, journals: store.todayJournals).breakdown().overall)
        #expect(store.score == store.scoreBreakdown(for: store.day).overall)
    }

    @Test func aPastDayReadsTheGapsOnlyWhileTheWindowReachesIt() {
        let signals = [
            DerivedSignalRecord(signalName: "micronutrientGaps7Day", value: "2 possible gaps", windowStart: "2026-11-18",
                                windowEnd: "2026-12-01", sourceFields: [], nutrientGaps: Self.gaps(.gap, count: 2)),
            DerivedSignalRecord(signalName: "micronutrientGaps14Day", value: "2 possible gaps", windowStart: "2026-11-18",
                                windowEnd: "2026-12-01", sourceFields: [], nutrientGaps: Self.gaps(.gap, count: 2))
        ]
        // Today and a day inside the window: one entry per nutrient, as Home's score always read them.
        #expect(FernletStore.scoringNutrientGaps(from: signals, dayKey: "2026-12-01").count == 2)
        #expect(FernletStore.scoringNutrientGaps(from: signals, dayKey: "2026-11-18").count == 2)
        // A day from before the window is not nudged by what was eaten since.
        #expect(FernletStore.scoringNutrientGaps(from: signals, dayKey: "2026-11-17").isEmpty)
        #expect(FernletStore.scoringNutrientGaps(from: [], dayKey: "2026-12-01").isEmpty)
    }

    // MARK: - Saved days

    @Test func aSavedDayCarriesTheFormulaNumberAndTodaysSleepReading() throws {
        let store = makeTestStore()
        let past = "2026-11-18"
        store.setSleep(hours: 8, quality: .ok, note: "", date: past)
        store.storeDaySummary("A quiet day.", for: past)
        let row = try #require(store.dailyScores.first { $0.dateKey == past })
        #expect(FernletScoring.formulaVersion == 2)
        #expect(row.formulaVersion == FernletScoring.formulaVersion)
        #expect(abs((row.componentScores?["sleep"] ?? -1) - 0.76) < 1e-9)
        #expect(row.componentScores?[FernletScoring.legacySleepComponentKey] == 0.6)
        #expect(store.periodWellbeingByDay[past]?.sleep == 0.6, "the bridge read the richer sleep part")
    }

    @Test func aRowSavedBeforeTheRicherScoreIsKeptAsItIs() throws {
        let store = makeTestStore()
        let past = "2026-11-10"
        store.setSleep(hours: 8, quality: .ok, note: "", date: past)
        let old = DailyHealthScore(dateKey: past, score: 0.61, companionState: .okay,
                                   computedAt: Date(timeIntervalSince1970: 1_790_000_000),
                                   componentScores: ["journal": 0.55, "mood": 0.55, "sleep": 0.6])
        store.dailyScores = [old]
        let read = store.dailyHealthScore(for: past, day: store.loadDay(for: past))
        #expect(read == old, "a saved day was rescored")
        #expect(read.formulaVersion == nil)
    }

    @Test func theFormulaNumberIsAnAdditiveKeyThatSurvivesStorage() throws {
        let legacy = Data(#"{"dateKey":"2026-11-01","score":0.7,"companionState":"okay"}"#.utf8)
        #expect(try JSONDecoder().decode(DailyHealthScore.self, from: legacy).formulaVersion == nil)

        let row = DailyHealthScore(dateKey: "2026-12-01", score: 0.8, companionState: .thriving, computedAt: .now,
                                   componentScores: ["sleep": 0.76, FernletScoring.legacySleepComponentKey: 0.6],
                                   formulaVersion: FernletScoring.formulaVersion)
        let decoded = try JSONDecoder().decode(DailyHealthScore.self, from: JSONEncoder().encode(row))
        #expect(decoded.formulaVersion == 2)
        #expect(decoded.componentScores == row.componentScores)

        let snapshot = FernletSnapshot(
            todayKey: "2026-12-01", day: FernletDay(date: "2026-12-01"), settings: FernletSettings(), recentMeals: [],
            previousJournals: [], memories: [], goals: [], workshop: WorkshopData(), dailyScores: [row])
        let stored = SanitizedSnapshot.sanitizing(snapshot, sealedJournalIDs: []).snapshot
        #expect(stored.dailyScores.first?.formulaVersion == 2)
        #expect(stored.dailyScores.first?.componentScores?[FernletScoring.legacySleepComponentKey] == 0.6)
    }

    // MARK: - The period bridge

    @Test func thePeriodBridgeReadsTheLegacySleepValue() {
        let store = makeTestStore()
        store.dailyScores = [
            // Saved by the richer score: "sleep" is the new part, "legacySleep" today's formula.
            DailyHealthScore(dateKey: "2026-12-02", score: 0.8, companionState: .thriving, computedAt: Date(),
                             componentScores: ["journal": 1.0, "mood": 0.85, "sleep": 1.0, "legacySleep": 0.78,
                                               "workout": 0.9, "meal": 0.9],
                             formulaVersion: 2),
            // Saved before it: this row's "sleep" WAS today's formula, and it has no "legacySleep".
            DailyHealthScore(dateKey: "2026-11-30", score: 0.7, companionState: .okay, computedAt: Date(),
                             componentScores: ["journal": 1.0, "mood": 0.6, "sleep": 0.72, "workout": 0.45, "meal": 0.75])
        ]
        let byDay = store.periodWellbeingByDay
        #expect(byDay["2026-12-02"]?.sleep == 0.78, "the bridge mixed the richer sleep part into its history")
        #expect(byDay["2026-11-30"]?.sleep == 0.72, "a row saved before the richer score lost its sleep reading")
        #expect(byDay["2026-12-02"]?.mood == 0.85)
        #expect(byDay["2026-12-02"]?.exercise == 0.9)
        #expect(byDay["2026-12-02"]?.nutrition == 0.9)
    }
}
