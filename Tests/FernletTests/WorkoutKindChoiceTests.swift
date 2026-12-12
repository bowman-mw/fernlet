import Foundation
import Testing
import FernletDomainModel
import FernletFoundation
@testable import Fernlet

/// Pins the Suggest sheet's "What kind?" (``WorkoutKindChoice``, owner's picks 2026-12-02): a pick
/// overrides today's split day, the rotation waits for it, and muscles still tired from yesterday
/// make it lighter with one gentle line instead of moving it to another day.
@MainActor
struct WorkoutKindChoiceTests {

    // MARK: - Fixtures

    static let base = Date(timeIntervalSince1970: 1_790_000_000)

    func plan(
        _ split: TrainingSplit = WorkoutSplitCatalog.ppl3, day: Int, kind: WorkoutKindChoice = .plan,
        intensity: WorkoutIntensity = .moderate, recent: WorkoutRecoveryGuard.RecentTraining? = nil
    ) -> WorkoutProgram.DayPlan {
        WorkoutProgram.dayPlan(
            goal: .strength, intensity: intensity, profile: WorkoutProfile(experience: .intermediate),
            location: .fullGym, context: "", split: split, rotationIndex: day, recent: recent, kind: kind
        )
    }

    func notes(_ plan: WorkoutProgram.DayPlan) -> String {
        plan.sessions.map(\.suggestion.notes).joined(separator: " · ")
    }

    func hard(_ lifts: [String]) -> Set<MuscleGroup> {
        lifts.reduce(into: Set<MuscleGroup>()) { $0.formUnion(WorkoutRecoveryGuard.hardMuscles(ofLift: $1)) }
    }

    // MARK: - The menu

    /// "Everything", in the owner's order, with "Next in my plan" first: the default — and Pool swim
    /// (owner's picks 2026-12-11) after the owner's list.
    @Test func theMenuOffersEveryKindPlanFirst() {
        #expect(WorkoutKindChoice.allCases == [
            .plan, .fullBody, .upper, .lower, .push, .pull, .legs, .cardio, .mobility, .chest, .back, .shoulders, .arms,
            .poolSwim,
        ])
        #expect(WorkoutKindChoice.plan.displayName == "Next in my plan")
        #expect(Set(WorkoutKindChoice.allCases.map(\.displayName)).count == WorkoutKindChoice.allCases.count)
    }

    // MARK: - Override

    /// "Next in my plan" is exactly the plan the sheet built before the choice existed.
    @Test func nextInMyPlanIsTheRotationsDayUnchanged() {
        for day in WorkoutSplitCatalog.ppl3.days.indices {
            let chosen = plan(day: day, kind: .plan)
            let before = WorkoutProgram.dayPlan(
                goal: .strength, intensity: .moderate, profile: WorkoutProfile(experience: .intermediate),
                location: .fullGym, context: "", split: WorkoutSplitCatalog.ppl3, rotationIndex: day
            )
            #expect(chosen.dayTitle == before.dayTitle)
            #expect(chosen.sessions.map(\.suggestion.exercises) == before.sessions.map(\.suggestion.exercises))
            #expect(chosen.sessions.allSatisfy { !$0.offPlan })
        }
    }

    /// Push is due, Pull is asked for: today is Pull, under the person's own split, marked off-plan.
    @Test func aPickOverridesTodaysSplitDay() {
        let pull = plan(day: 0, kind: .pull)
        #expect(pull.dayTitle == "Pull")
        #expect(pull.splitName == WorkoutSplitCatalog.ppl3.name)
        #expect(pull.sessions.map { $0.suggestion.name } == ["Pull"])
        #expect(pull.sessions.allSatisfy { $0.offPlan })
        #expect(pull.sessions[0].suggestion.exercises == plan(day: 1).sessions[0].suggestion.exercises,
                "an off-plan Pull is the split's own Pull session")
        #expect(pull.sessions[0].workout(intensity: .moderate, loggedFromGuidedSession: true).offPlan == true)
        #expect(plan(day: 0).sessions[0].workout(intensity: .moderate).offPlan == nil)
    }

    /// Every kind maps to the session templates the owner named.
    @Test func everyKindMapsToItsSessions() {
        let expected: [WorkoutKindChoice: Set<String>] = [
            .fullBody: ["Full Body A", "Full Body B", "Full Body C"], .upper: ["Upper"], .lower: ["Lower"],
            .push: ["Push"], .pull: ["Pull"], .legs: ["Legs"], .mobility: ["Mobility"],
            .cardio: ["Easy cardio", "Steady cardio", "Intervals"], .chest: ["Chest"], .back: ["Back"],
            .shoulders: ["Shoulders"], .arms: ["Arms"], .poolSwim: ["Pool swim"],
        ]
        for kind in WorkoutKindChoice.allCases where kind != .plan {
            let built = plan(WorkoutSplitCatalog.fullBody3, day: 0, kind: kind)
            #expect(built.sessions.count == 1, "\(kind)")
            #expect(expected[kind]?.contains(built.sessions[0].suggestion.name) == true,
                    "\(kind) built \(built.sessions[0].suggestion.name)")
            #expect(built.sessions.allSatisfy { $0.offPlan }, "\(kind)")
        }
        #expect(plan(day: 0, kind: .cardio, intensity: .light).sessions[0].suggestion.name == "Easy cardio")
        #expect(plan(day: 0, kind: .cardio, intensity: .moderate).sessions[0].suggestion.name == "Steady cardio")
        #expect(plan(day: 0, kind: .cardio, intensity: .hard).sessions[0].suggestion.name == "Intervals")
    }

    /// Full body takes the full-body session that spares yesterday's tired muscles most, and goes
    /// round the three when nothing is tired.
    @Test func fullBodyPicksTheMostRestedVariant() throws {
        let names = (0..<3).map { plan(day: $0, kind: .fullBody).sessions[0].suggestion.name }
        #expect(names == ["Full Body A", "Full Body B", "Full Body C"])
        let tired = WorkoutRecoveryGuard.RecentTraining(hardMuscles: hard(["Back squat", "Bench press"]))
        let restedName = plan(day: 0, kind: .fullBody, recent: tired).sessions[0].suggestion.name
        let all = [WorkoutSessions.fullBodyA, WorkoutSessions.fullBodyB, WorkoutSessions.fullBodyC]
        let rested = try #require(all.first { $0.title == restedName })
        let overlap: (WorkoutSessionTemplate) -> Int = {
            WorkoutRecoveryGuard.hardMuscles(of: WorkoutSplitDay(title: $0.title, sessions: [$0]))
                .intersection(tired.hardMuscles).count
        }
        let fewest = all.map(overlap).min()
        #expect(overlap(rested) == fewest)
    }

    // MARK: - Rotation waits

    /// Push was due and Pull was picked and logged: tomorrow still offers Push.
    @Test func theRotationWaitsForAnOffPlanSession() {
        let split = WorkoutSplitCatalog.ppl3
        let due = WorkoutProgram.nextDayIndex(in: split, recentSessionNames: [["Legs"]])
        #expect(split.days[due].title == "Push")
        let offPlan = plan(day: due, kind: .pull).sessions[0].workout(intensity: .moderate, loggedFromGuidedSession: true)
        let onPlanLegs = plan(day: 2).sessions[0].workout(intensity: .moderate, loggedFromGuidedSession: true)
        let today = WorkoutProgram.rotationNames(of: [offPlan])
        #expect(today.isEmpty)
        // The rotation the app builds: a day of only off-plan rows is skipped, so Legs is still last.
        #expect(WorkoutProgram.nextDayIndex(in: split, recentSessionNames: [WorkoutProgram.rotationNames(of: [onPlanLegs])]) == due)
        // Without the mark, the same row would have moved the plan on to Legs.
        #expect(WorkoutProgram.nextDayIndex(in: split, recentSessionNames: [[offPlan.name], ["Legs"]]) == 2)
        // The planned day, logged with an extra off-plan session, still moves the plan on.
        let push = plan(day: due).sessions[0].workout(intensity: .moderate, loggedFromGuidedSession: true)
        #expect(WorkoutProgram.rotationNames(of: [push, offPlan]) == ["Push"])
    }

    /// The mark survives the day record's round trip, and an unmarked row stays byte-identical.
    @Test func theOffPlanMarkRoundTrips() throws {
        let offPlan = plan(day: 0, kind: .legs).sessions[0].workout(intensity: .moderate, loggedFromGuidedSession: true)
        let decoded = try JSONDecoder().decode(Workout.self, from: try JSONEncoder().encode(offPlan))
        #expect(decoded.offPlan == true)
        let onPlan = plan(day: 0).sessions[0].workout(intensity: .moderate)
        let json = try #require(String(data: try JSONEncoder().encode(onPlan), encoding: .utf8))
        #expect(!json.contains("offPlan"))
        #expect(try JSONDecoder().decode(Workout.self, from: try JSONEncoder().encode(onPlan)).offPlan == nil)
    }

    /// End to end through the app's history readers: yesterday's off-plan Pull leaves the rotation
    /// where it was, still counts toward tired muscles, and is not read as the split's previous day.
    @Test func theAppsHistoryLeavesOffPlanRowsOutOfTheOrder() throws {
        let todayKey = FernletDate.dayKey(for: Self.base)
        let today = try #require(FernletDate.date(fromDayKey: todayKey))
        let yesterday = FernletDate.dayKey(for: try #require(Calendar.current.date(byAdding: .day, value: -1, to: today)))
        var pull = Workout(name: "Pull", type: .fullBody, exercises: "Barbell row 4x8", rpe: nil, notes: "", duration: nil,
                           loggedFromGuidedSession: true, intensity: .moderate)
        pull.offPlan = true
        let recent = WorkoutRecentTrainingBuilder.build(days: [yesterday: FernletDay(date: yesterday, workouts: [pull])],
                                                        todayKey: todayKey)
        #expect(!recent.hardMuscles.isEmpty, "an off-plan session's sets still tire the muscles")
        #expect(recent.latestSessionNames.isEmpty, "but it is not one of the split's days")
    }

    // MARK: - Tired muscles: build it lighter, with one gentle line

    /// Legs worked hard yesterday and Legs is picked: Legs it is (never moved to another day), a set
    /// lighter where the tired muscles work, and the note opens with the one gentle line instead of
    /// the guard's "one set fewer on …".
    @Test func aTiredPickIsBuiltLighterWithOneGentleLine() throws {
        let tired = hard(["Back squat"])
        let recent = WorkoutRecoveryGuard.RecentTraining(hardMuscles: tired, latestSessionNames: ["Lower"])
        let legs = plan(day: 0, kind: .legs, recent: recent)
        let fresh = plan(day: 0, kind: .legs, recent: .empty)
        #expect(legs.dayTitle == "Legs")
        #expect(legs.recovery?.movedFrom == nil, "an off-plan pick is never swapped for another day")
        #expect(legs.recovery?.overlap.isEmpty == false)
        let before = fresh.sessions.flatMap(\.exercises)
        let after = legs.sessions.flatMap(\.exercises)
        #expect(before.map(\.name) == after.map(\.name), "the same session, only lighter")
        #expect(zip(before, after).contains { $0.sets > $1.sets }, "something gave up a set")
        #expect(zip(before, after).allSatisfy { $0.sets >= $1.sets })
        let line = try #require(WorkoutKindChoice.tiredLine(for: legs.recovery?.overlap ?? []))
        #expect(line == "Your legs worked hard yesterday — keeping it lighter.")
        #expect(notes(legs).hasPrefix(line))
        #expect(!notes(legs).contains("One set fewer"), "one soft line, not two")
        #expect(!notes(fresh).contains("worked hard yesterday"))
        // The rotation's own day still moves away from tired legs, as before.
        let planned = plan(day: 2, recent: recent)
        #expect(planned.recovery?.movedFrom == 2)
    }

    /// A pick that trains none of yesterday's tired muscles gets no line, and nothing is lighter.
    @Test func aRestedPickHasNoLine() {
        let recent = WorkoutRecoveryGuard.RecentTraining(hardMuscles: hard(["Back squat"]), latestSessionNames: ["Lower"])
        let upper = plan(day: 0, kind: .upper, recent: recent)
        #expect(upper.recovery?.overlap.isEmpty == true)
        #expect(!notes(upper).contains("worked hard yesterday"))
        let cardio = plan(day: 0, kind: .cardio, recent: recent)
        #expect(!notes(cardio).contains("worked hard yesterday"))
    }

    /// One area is named; two or more share a line that names none; nothing tired says nothing.
    @Test func theGentleLineNamesOneAreaOrNone() {
        #expect(WorkoutKindChoice.tiredLine(for: []) == nil)
        #expect(WorkoutKindChoice.tiredLine(for: [.fullBody]) == nil)
        #expect(WorkoutKindChoice.tiredLine(for: [.lats, .upperBack]) == "Your back worked hard yesterday — keeping it lighter.")
        #expect(WorkoutKindChoice.tiredLine(for: [.frontDelts]) == "Your shoulders worked hard yesterday — keeping it lighter.")
        #expect(WorkoutKindChoice.tiredLine(for: [.quads, .chest]) == "Some of these muscles worked hard yesterday — keeping it lighter.")
        for muscle in MuscleGroup.allCases where muscle != .fullBody {
            #expect(WorkoutKindChoice.tiredLine(for: [muscle]) != nil, "\(muscle)")
        }
    }

    // MARK: - Today's plan file

    /// An off-plan plan comes back from today's plan file still off-plan, with its pick, so a
    /// rebuild builds the same kind again; a record from before the choice reads as the plan.
    @Test func thePlanFileKeepsThePick() throws {
        let built = plan(day: 0, kind: .back)
        let stored = GuidedPlanRecord.StoredPlan(built)
        let record = GuidedPlanRecord(dayKey: "2026-12-02", intensity: "moderate", context: "", sessionLength: nil,
                                      approved: false, completedSessionIDs: [], editedSessionIDs: [], basis: nil,
                                      notice: nil, plan: stored, kind: WorkoutKindChoice.back.rawValue)
        let decoded = try JSONDecoder().decode(GuidedPlanRecord.self, from: try JSONEncoder().encode(record))
        #expect(decoded.kind == "back")
        #expect(decoded.plan.plan.sessions.allSatisfy { $0.offPlan })
        let onPlan = GuidedPlanRecord.StoredPlan(plan(day: 0))
        let json = try #require(String(data: try JSONEncoder().encode(onPlan), encoding: .utf8))
        #expect(!json.contains("offPlan"))
        #expect(onPlan.plan.sessions.allSatisfy { !$0.offPlan })
    }
}
