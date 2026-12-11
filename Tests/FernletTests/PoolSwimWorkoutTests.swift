import Foundation
import Testing
import FernletDomainModel
import FernletFoundation
@testable import Fernlet

/// Pins the suggested pool swim (owner's picks 2026-12-11): the generator's distances and time
/// budget, Workout setup's pool length, the swimmer's pool days, the Suggest sheet's "Pool swim", and
/// the log prefill's conversion to the stored miles.
@MainActor
struct PoolSwimWorkoutTests {

    static let lengths: [WorkoutSessionLength] = [.min20, .min30, .min45, .min60]
    static let days = (1...14).map { String(format: "2026-12-%02d", $0) }

    func swim(_ minutes: Int = 30, pool: PoolLength = .yd25, intensity: WorkoutIntensity = .moderate,
              day: String = "2026-12-11") -> PoolSwimWorkout {
        PoolSwimPlanner.workout(minutes: minutes, poolLength: pool, intensity: intensity, dayKey: day)
    }

    func plan(_ split: TrainingSplit, day: Int, kind: WorkoutKindChoice = .plan,
              length: WorkoutSessionLength = .noLimit) -> WorkoutProgram.DayPlan {
        WorkoutProgram.dayPlan(
            goal: .sportsPrep, intensity: .moderate, profile: WorkoutProfile(sport: "swimming", experience: .intermediate),
            location: .fullGym, context: "", split: split, rotationIndex: day,
            options: WorkoutSessionOptions(length: length), kind: kind
        )
    }

    // MARK: - The generator

    /// Every distance is a whole number of lengths, in every pool, at every length, energy and day.
    @Test func everyDistanceIsAWholeNumberOfLengths() {
        for pool in PoolLength.allCases {
            for length in Self.lengths {
                for intensity in WorkoutIntensity.allCases {
                    for day in Self.days {
                        let built = swim(length.minutes ?? 0, pool: pool, intensity: intensity, day: day)
                        for set in built.sets {
                            #expect(set.distance > 0 && set.distance % pool.length == 0, "\(pool) \(length) \(day) \(set)")
                            #expect(set.totalDistance % pool.length == 0)
                            #expect(set.reps >= 1)
                        }
                        #expect(built.totalDistance % pool.length == 0)
                    }
                }
            }
        }
    }

    /// Warm-up, drills, main set, cool-down, in that order; the totals add up; the estimate fits.
    @Test func theSwimHasFourPartsAddsUpAndFitsTheTime() {
        for pool in PoolLength.allCases {
            for length in Self.lengths {
                for intensity in WorkoutIntensity.allCases {
                    for day in Self.days {
                        let minutes = length.minutes ?? 0
                        let built = swim(minutes, pool: pool, intensity: intensity, day: day)
                        #expect(built.sets.map(\.part) == [.warmUp, .drills, .main, .coolDown])
                        #expect(built.totalDistance == built.sets.reduce(0) { $0 + $1.reps * $1.distance })
                        #expect(built.estimatedSeconds == built.sets.reduce(0) { $0 + $1.estimatedSeconds })
                        #expect(built.estimatedSeconds <= minutes * 60, "\(pool) \(minutes) \(intensity) \(day)")
                        #expect(built.estimatedMinutes <= minutes)
                        #expect(built.estimatedSeconds >= minutes * 60 * 4 / 5, "a swim fills most of its time")
                    }
                }
            }
        }
    }

    /// The same day builds the same swim; the main set changes from one day to the next.
    @Test func theSwimIsDeterministicByDateAndVariesByDay() {
        for day in Self.days {
            #expect(swim(day: day) == swim(day: day))
        }
        let mains = Self.days.prefix(4).compactMap { day in swim(day: day).sets.first { $0.part == .main } }
        #expect(Set(mains.map { "\($0.distance)-\($0.stroke?.rawValue ?? "")" }).count == 4)
        let drills = Set(Self.days.prefix(5).compactMap { swim(day: $0).sets[1].drill })
        #expect(drills.count == PoolSwimDrill.allCases.count)
        #expect(PoolSwimPlanner.daySeed("2026-12-12") == PoolSwimPlanner.daySeed("2026-12-11") + 1)
        #expect(PoolSwimPlanner.daySeed("not a day") == 0)
    }

    /// The example: 30 minutes in a 25-yard pool on 11 December, steady.
    @Test func thirtyMinutesInATwentyFiveYardPool() {
        let built = swim(30, pool: .yd25, intensity: .moderate, day: "2026-12-11")
        #expect(built.sets.map(\.totalDistance) == [200, 150, 500, 100])
        #expect(built.sets[1] == PoolSwimSet(part: .drills, reps: 3, distance: 50, restSeconds: 15,
                                              drill: .singleArm, estimatedSeconds: 348))
        #expect(built.sets[2].reps == 5 && built.sets[2].distance == 100 && built.sets[2].stroke == .choice)
        #expect(built.totalDistance == 950)
        #expect(built.estimatedMinutes == 29)
        #expect(PoolSwimCopy.detail(built.sets[2], intensity: .moderate) == "5 × 100 choice, steady, 20 s rest")
        #expect(PoolSwimCopy.total(built) == "Total 950 yd · about 29 min")
    }

    /// A light day rests ten seconds longer; a hard day swims a little more in the same time.
    @Test func todaysEnergyShapesTheMainSet() {
        let light = swim(45, intensity: .light).sets[2]
        let steady = swim(45, intensity: .moderate).sets[2]
        let hard = swim(45, intensity: .hard).sets[2]
        #expect(light.restSeconds == steady.restSeconds + 10)
        #expect(light.totalDistance <= steady.totalDistance)
        #expect(hard.totalDistance >= steady.totalDistance)
    }

    /// Yards and metres become the stored miles exactly.
    @Test func distancesConvertToMiles() {
        #expect(abs(PoolLength.yd25.miles(forDistance: 1_760) - 1) < 1e-12)
        #expect(abs(PoolLength.m50.miles(forDistance: 1_609) - 1_609 / 1_609.344) < 1e-12)
        #expect(abs(PoolLength.m25.miles(forDistance: 1_000) - 1_000 / 1_609.344) < 1e-12)
        let built = swim(30, pool: .m25)
        #expect(abs(built.distanceMiles - Double(built.totalDistance) / 1_609.344) < 1e-12)
    }

    // MARK: - Workout setup's pool length

    /// The pool length syncs as a frozen token, defaults to 25 yd when a blob has none, is written
    /// only once chosen, and parks a newer build's length.
    @Test func thePoolLengthDecodesTolerantlyAndDefaultsToTwentyFiveYards() throws {
        func object(_ settings: FernletSettings) throws -> [String: Any] {
            try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any])
        }
        #expect(PoolLength.allCases.map(\.rawValue) == ["yd25", "m25", "m50"])
        let old = try JSONDecoder().decode(FernletSettings.self, from: Data("{}".utf8))
        #expect(old.workoutPoolLength == .yd25)
        let freshHasKey = try object(FernletSettings())["workoutPoolLength"] != nil
        #expect(!freshHasKey, "the default keeps every blob's old shape")
        var chosen = FernletSettings()
        chosen.workoutPoolLength = .m50
        let back = try JSONDecoder().decode(FernletSettings.self, from: JSONEncoder().encode(chosen))
        #expect(back.workoutPoolLength == .m50)
        let newer = try JSONDecoder().decode(FernletSettings.self, from: Data(#"{"workoutPoolLength":"yd33"}"#.utf8))
        #expect(newer.workoutPoolLength == .yd25)
        #expect(newer.unknownWorkoutPoolLengthToken == "yd33")
        #expect(try object(newer)["unknownWorkoutPoolLengthToken"] as? String == "yd33")
        let store = makeTestStore()
        store.setWorkoutPoolLength(.m25)
        #expect(store.settings.workoutPoolLength == .m25)
    }

    // MARK: - The plan

    /// A swimmer's split gets one pool day after its first half; every gym day stays.
    @Test func aSwimmersSplitGainsOnePoolDay() {
        let split = WorkoutSplitCatalog.sportPrep
        let swimmer = WorkoutProfile(sport: "Swimming")
        let planned = PoolSwimPlanner.plannedSplit(split, profile: swimmer, goal: .sportsPrep)
        #expect(planned.days.map(\.title) == ["Day 1", "Day 2", "Pool swim", "Day 3", "Day 4"])
        #expect(PoolSwimPlanner.withPoolDays(planned).days.count == 5, "added once")
        let openWater = WorkoutProfile(sport: "open water swimming")
        #expect(PoolSwimPlanner.plannedSplit(split, profile: openWater, goal: .sportsPrep).days.count == 5)
        #expect(PoolSwimPlanner.plannedSplit(WorkoutSplitCatalog.ppl3, profile: swimmer, goal: .sportsPrep).days.count == 4)
    }

    /// Nobody else's plan changes: another sport, or swimming named under another goal.
    @Test func onlySwimmersGetPoolDays() {
        let split = WorkoutSplitCatalog.sportPrep
        #expect(PoolSwimPlanner.plannedSplit(split, profile: WorkoutProfile(sport: "basketball"), goal: .sportsPrep).days.count == 4)
        #expect(PoolSwimPlanner.plannedSplit(split, profile: WorkoutProfile(sport: "swimming"), goal: .strength).days.count == 4)
        #expect(PoolSwimPlanner.plannedSplit(split, profile: WorkoutProfile(), goal: .sportsPrep).days.count == 4)
        let store = makeTestStore()
        var settings = store.settings
        settings.selectedGoal = .sportsPrep
        settings.workoutProfile.selectedSplitID = split.id
        settings.workoutProfile.sport = "basketball"
        store.settings = settings
        #expect(!store.activeWorkoutSplit().days.contains { $0.title == "Pool swim" })
        settings.workoutProfile.sport = "swimming"
        store.settings = settings
        #expect(store.activeWorkoutSplit().days.map(\.title) == ["Day 1", "Day 2", "Pool swim", "Day 3", "Day 4"])
    }

    /// The pool day plans one cardio line sized to the session length, never timed by the runner,
    /// logged as a Pool Swim.
    @Test func thePoolDayIsOneLineSizedToTheSessionLength() throws {
        let split = PoolSwimPlanner.withPoolDays(WorkoutSplitCatalog.sportPrep)
        for (length, minutes) in [(WorkoutSessionLength.noLimit, 45), (.min20, 20), (.min30, 30), (.min45, 45), (.min60, 60)] {
            let day = plan(split, day: 2, length: length)
            #expect(day.dayTitle == "Pool swim")
            let session = try #require(day.sessions.first)
            #expect(day.sessions.count == 1)
            #expect(session.suggestion.name == "Pool swim")
            #expect(session.exercises.map(\.name) == ["Pool swim - \(minutes) min"])
            #expect(PoolSwimPlanner.minutes(in: session) == minutes)
            #expect(!GuidedWorkoutAvailability.isGuidable(session), "a card to read, not a run")
            #expect(session.workout(intensity: .moderate).activityType == .swimmingPool)
        }
        #expect(!plan(split, day: 1).sessions.contains(where: PoolSwimPlanner.isPoolSwim), "gym days stay gym days")
        let card = GuidedWorkoutCardState.resolve(plan: plan(split, day: 2), completed: [])
        guard case .noneToGuide(let reason) = card else { Issue.record("expected noneToGuide, got \(card)"); return }
        #expect(reason.contains("pool swim"))
    }

    /// "Pool swim" on the Suggest sheet's "What kind?" is a one-off: off the plan, the rotation waits.
    @Test func poolSwimOnTheSuggestSheetIsOffPlan() throws {
        let day = plan(WorkoutSplitCatalog.ppl3, day: 0, kind: .poolSwim, length: .min30)
        let session = try #require(day.sessions.first)
        #expect(PoolSwimPlanner.minutes(in: session) == 30)
        #expect(session.offPlan)
        #expect(session.workout(intensity: .moderate, loggedFromGuidedSession: true).offPlan == true)
        #expect(WorkoutKindChoice.poolSwim.displayName == "Pool swim")
    }

    // MARK: - Logging the swim

    /// "Log this swim" fills a Pool Swim under the session's name with the swim's minutes and
    /// distance; left as filled in, the exact miles are stored.
    @Test func theLogPrefillStoresTheSwimsDistanceInMiles() throws {
        let session = try #require(plan(WorkoutSplitCatalog.ppl3, day: 0, kind: .poolSwim, length: .min30).sessions.first)
        let built = swim(30)
        let prefill = PoolSwimLogPrefill(session: session, swim: built, intensity: .moderate)
        #expect(prefill.minutes == built.estimatedMinutes)
        #expect(prefill.template.name == "Pool swim")
        #expect(prefill.template.activityType == .swimmingPool)
        #expect(abs(prefill.distanceMiles - 950 * 0.9144 / 1_609.344) < 1e-12)
        let posix = Locale(identifier: "en_US_POSIX")
        #expect(PoolSwimLogPrefill.entryText(miles: prefill.distanceMiles, imperial: true, locale: posix) == "0.54")
        #expect(PoolSwimLogPrefill.entryText(miles: prefill.distanceMiles, imperial: false, locale: posix) == "0.87")

        var row = Workout(name: "Pool swim", type: .cardio, mode: .activity, activityType: .swimmingPool, exercises: "",
                          rpe: nil, notes: "", duration: 29, distanceMiles: 0.5, intensity: .moderate)
        prefill.apply(to: &row, typedDistance: prefill.distanceText)
        #expect(row.distanceMiles == prefill.distanceMiles, "untouched text stores the exact distance")
        #expect(row.loggedFromGuidedSession == true)
        #expect(row.offPlan == true)
        var edited = row
        edited.distanceMiles = 0.6
        prefill.apply(to: &edited, typedDistance: "0.6")
        #expect(edited.distanceMiles == 0.6, "an edited distance is the person's")
    }

    // MARK: - Review fixes (2026-12-11)

    /// A swim logged from the plain Log sheet ("Pool Swim") or imported from Apple Health moves a
    /// swimmer's rotation past the pool day; other names still match exactly.
    @Test func aSwimLoggedAnyWayMovesThePoolDayOn() {
        let split = PoolSwimPlanner.withPoolDays(WorkoutSplitCatalog.sportPrep)
        func swum(_ name: String, _ type: WorkoutActivityType, health: Bool = false) -> Workout {
            Workout(name: name, type: .cardio, mode: .activity, activityType: type, exercises: "", rpe: nil, notes: "",
                    duration: 30, healthKitUUID: health ? UUID() : nil, intensity: .moderate)
        }
        let logged = [swum(WorkoutActivityType.swimmingPool.defaultName, .swimmingPool)]
        let imported = [swum("Swimming", .swimmingPool, health: true)]
        let openWater = [swum("Lake swim", .swimmingOpenWater)]
        for day in [logged, imported, openWater] {
            let names = WorkoutProgram.rotationNames(of: day)
            #expect(names.contains("Pool swim"))
            #expect(WorkoutProgram.nextDayIndex(in: split, recentSessionNames: [names]) == 3, "Day 3 follows the pool day")
        }
        let run = [Workout(name: "Pool Swim", type: .cardio, mode: .activity, activityType: .running, exercises: "",
                           rpe: nil, notes: "", duration: 30, intensity: .moderate)]
        #expect(WorkoutProgram.rotationNames(of: run) == ["Pool Swim"], "only a swim counts as the pool day")
        let planned = [swum("Pool swim", .swimmingPool)]
        #expect(WorkoutProgram.rotationNames(of: planned) == ["Pool swim"], "no duplicate for the plan's own name")
        var offPlan = swum("Pool Swim", .swimmingPool)
        offPlan.offPlan = true
        #expect(WorkoutProgram.rotationNames(of: [offPlan]).isEmpty, "an off-plan swim still waits")
    }

    /// Only the pool swim's own line is kept from the runner: a "Pool run" stays a timed run.
    @Test func onlyThePoolSwimLineIsUntimed() {
        #expect(WorkoutTimedSessions.classify("Pool swim - 30 min") == nil)
        #expect(WorkoutTimedSessions.classify("Pool run - 20 min") == .steady(minutes: 20, pace: .steady))
        #expect(PoolSwimPlanner.isPoolSwimLine("Pool swim - 30 min"))
        #expect(!PoolSwimPlanner.isPoolSwimLine("Pool run - 20 min"))
    }

    /// The swim's distance and plan mark go on a save only while the sheet still logs that swim.
    @Test func theSwimPrefillAppliesOnlyWhileTheSheetLogsTheSwim() throws {
        let session = try #require(plan(WorkoutSplitCatalog.ppl3, day: 0, kind: .poolSwim, length: .min30).sessions.first)
        let prefill = PoolSwimLogPrefill(session: session, swim: swim(30), intensity: .moderate)
        #expect(prefill.applies(activityType: .swimmingPool, prefilledFrom: prefill.template))
        #expect(!prefill.applies(activityType: .rowing, prefilledFrom: prefill.template), "switched to another activity")
        let again = Workout(name: "Pool Swim", type: .cardio, mode: .activity, activityType: .swimmingPool, exercises: "",
                            rpe: nil, notes: "", duration: 40, intensity: .moderate)
        #expect(!prefill.applies(activityType: .swimmingPool, prefilledFrom: again), "Log it again refilled the sheet")
    }

    /// The card and its log read one intensity; the trainer export names a swimmer's pool day.
    @Test func theCardAndLogShareAnIntensityAndTheExportNamesThePoolDay() {
        let store = makeTestStore()
        #expect(store.poolSwimIntensity == .moderate)
        var settings = store.settings
        settings.selectedGoal = .sportsPrep
        settings.workoutProfile.selectedSplitID = WorkoutSplitCatalog.sportPrep.id
        settings.workoutProfile.sport = "basketball"
        store.settings = settings
        var setup = store.buildTrainerExport(options: .coreOnly).trainingSetup
        #expect(setup?.poolSwimDaysPerRound == nil && setup?.poolLength == nil)
        settings.workoutProfile.sport = "swimming"
        settings.workoutPoolLength = .m50
        store.settings = settings
        setup = store.buildTrainerExport(options: .coreOnly).trainingSetup
        #expect(setup?.poolSwimDaysPerRound == 1)
        #expect(setup?.poolLength == "50 m")
        #expect(setup?.splitName == WorkoutSplitCatalog.sportPrep.name)
    }
}
