import Foundation
import Testing
@testable import FernletDomainModel
@testable import Fernlet

/// Pins the planner pairing good matches (the owner's pick D, 2026-12-21): opposing isolation accessories —
/// Leg extension and Leg curl, a curl and a triceps lift, the hip adduction and abduction machines — are
/// planned as a superset whatever the session length, main lifts never are, the time counts the pair, an AI
/// adjustment keeps the labels of the lifts it keeps, and an edited session is never paired again.
@MainActor
struct WorkoutSupersetPairingTests {

    // MARK: - Fixtures

    private func plan(
        _ session: WorkoutSessionTemplate = WorkoutSessions.lower, experience: ExperienceLevel = .intermediate,
        interests: [String] = [], options: WorkoutSessionOptions = WorkoutSessionOptions()
    ) -> WorkoutProgram.DayPlan {
        let split = TrainingSplit(id: "probe", name: "Probe", specificity: .balanced, goalFit: [.strength],
                                  days: [WorkoutSplitDay(title: "Day", sessions: [session])])
        return WorkoutProgram.dayPlan(
            goal: .strength, intensity: .moderate,
            profile: WorkoutProfile(interests: interests, trainingDaysPerWeek: 4, experience: experience),
            location: .fullGym, context: "", split: split, rotationIndex: 0, options: options
        )
    }

    /// The lifting block's working lifts, in run order.
    private func lifting(_ session: WorkoutProgram.SessionSuggestion) -> [PrescribedExercise] {
        session.exercises.filter { $0.block == .lifting && $0.fromCatalog && !WorkoutWarmUpSets.isWarmUpSet($0) }
    }

    /// The groups' members by name, in plan order.
    private func pairs(_ session: WorkoutProgram.SessionSuggestion) -> [[String]] {
        WorkoutSupersets.groups(in: session.exercises).map { $0.members.map { session.exercises[$0].name } }
    }

    /// The session's minutes with every label taken off: what it took before pairing.
    private func unpairedMinutes(_ session: WorkoutProgram.SessionSuggestion) -> Int {
        var steps = session.exercises
        for index in steps.indices { steps[index].superset = nil }
        return WorkoutSessionTime.minutes(of: steps, goal: .strength)
    }

    private func step(_ name: String, role: SlotRole = .accessory, superset: String? = nil) -> PrescribedExercise {
        PrescribedExercise(name: name, sets: 3, reps: "10-12", role: role, fromCatalog: true, superset: superset)
    }

    private func lifting(_ names: [String], roles: [SlotRole]? = nil) -> WorkoutSupersetPairing.Lifting {
        let steps = names.indices.map { step(names[$0], role: roles?[$0] ?? .accessory) }
        return WorkoutSupersetPairing.Lifting(steps: steps, targets: names.map(WorkoutExerciseCatalog.exercise(named:)))
    }

    /// The pass on its own, at a level (intermediate unless a test says otherwise).
    private func paired(
        _ lifting: WorkoutSupersetPairing.Lifting, _ experience: ExperienceLevel = .intermediate
    ) -> WorkoutSupersetPairing.Lifting {
        WorkoutSupersetPairing.paired(lifting, experience: experience)
    }

    // MARK: - Planner sessions

    /// A full gym's leg day (Upper / Lower, intermediate) pairs Leg extension and Leg curl, and the plan runs
    /// shorter by the pair's saved rests and changeover.
    @Test func aLegDayPairsLegExtensionAndLegCurl() throws {
        let session = try #require(plan().sessions.first)
        #expect(pairs(session) == [["Leg extension", "Leg curl"]], "\(lifting(session).map(\.line))")
        let paired = WorkoutSessionTime.minutes(of: session.exercises, goal: .strength)
        #expect(paired < unpairedMinutes(session), "\(paired) vs \(unpairedMinutes(session))")
        let names = lifting(session).map(\.name)
        #expect(names == ["Back squat", "Deadlift", "Bulgarian split squat", "Leg extension", "Leg curl", "Seated calf raise"])
        #expect(lifting(session).filter { $0.superset != nil }.allSatisfy { $0.role == .accessory })
    }

    /// Asked for glutes, the leg day keeps its one pair: the glutes move has no opposing lift and is done alone.
    @Test func aGlutesDayKeepsItsOnePair() throws {
        let session = try #require(plan(interests: ["glutes"]).sessions.first)
        #expect(pairs(session) == [["Leg extension", "Leg curl"]])
        let glutes = try #require(lifting(session).last, "the asked-for Glutes slot runs last")
        #expect(WorkoutExerciseCatalog.exercise(named: glutes.name)?.primaryMuscles.contains(.glutes) == true, "\(glutes.name)")
        #expect(glutes.superset == nil, "\(lifting(session).map(\.line))")
    }

    /// An arm day pairs its accessory curl and triceps lift, never its main lifts; an upper day pairs its
    /// curl and triceps lift.
    @Test func armAndUpperDaysPairACurlWithATricepsLift() throws {
        let arms = try #require(plan(WorkoutSessions.arms).sessions.first)
        let armPairs = pairs(arms)
        #expect(armPairs.count == 1, "\(lifting(arms).map(\.line))")
        for member in armPairs.joined() {
            #expect(lifting(arms).first { $0.name == member }?.role == .accessory, "\(member)")
        }
        #expect(lifting(arms).filter { $0.role == .main }.allSatisfy { $0.superset == nil })
        let upper = try #require(plan(WorkoutSessions.upper).sessions.first)
        #expect(pairs(upper).count == 1, "\(lifting(upper).map(\.line))")
        let muscles = pairs(upper).joined().compactMap { WorkoutExerciseCatalog.exercise(named: $0)?.primaryMuscles }
        #expect(muscles.contains { $0.contains(.biceps) } && muscles.contains { $0.contains(.triceps) })
    }

    /// A shoulder day pairs its front and rear delt lifts, with no drop set.
    @Test func aShoulderDayPairsFrontAndRearDelts() throws {
        for experience in [ExperienceLevel.intermediate, .advanced] {
            let session = try #require(plan(WorkoutSessions.shoulders, experience: experience).sessions.first)
            let rows = lifting(session)
            #expect(pairs(session) == [["Rear delt fly", "Front raise"]], "\(rows.map(\.line))")
            #expect(rows.allSatisfy { $0.dropSet == nil }, "\(rows.map(\.line))")
        }
    }

    /// Every library session at every level: a planned drop set only ever sits on a paired hip lift, never
    /// for a beginner.
    @Test func plannedDropSetsOnlySitOnPairedHipLifts() {
        for template in WorkoutSplitCatalog.all.flatMap({ $0.days.flatMap(\.sessions) }) {
            for experience in ExperienceLevel.allCases {
                for step in plan(template, experience: experience).sessions.flatMap(\.exercises) where step.dropSet != nil {
                    let muscles = WorkoutExerciseCatalog.exercise(named: step.name)?.primaryMuscles ?? []
                    #expect(experience != .beginner && step.superset != nil
                            && !muscles.isDisjoint(with: [.adductors, .abductors]), "\(template.title): \(step.line)")
                }
            }
        }
    }

    /// Pairing is always on: a time budget still sees the pair, and planning twice pairs the same way.
    @Test func pairingIsAlwaysOnAndDeterministic() throws {
        let short = try #require(plan(options: WorkoutSessionOptions(length: .min60)).sessions.first)
        #expect(pairs(short).allSatisfy { $0 == ["Leg extension", "Leg curl"] })
        for template in [WorkoutSessions.lower, WorkoutSessions.arms, WorkoutSessions.upper] {
            let first = try #require(plan(template).sessions.first).exercises.map(\.line)
            let second = try #require(plan(template).sessions.first).exercises.map(\.line)
            #expect(first == second, "\(template.title)")
        }
    }

    // MARK: - The pass on its own

    /// The hip adduction and abduction machines pair, the later one moving up across an accessory lift to
    /// sit right after the earlier one.
    @Test func adductionAndAbductionPairAndSitTogether() {
        let result = paired(lifting(["Hip adduction machine", "Seated calf raise", "Hip abduction machine"]))
        #expect(result.steps.map(\.name) == ["Hip adduction machine", "Hip abduction machine", "Seated calf raise"])
        #expect(result.steps.map(\.superset) == ["A", "A", nil])
        #expect(result.targets.map { $0?.name } == result.steps.map(\.name), "the parallel rows move along")
    }

    /// The hip machines drop to half the weight, to failure, after each set — both of them, for an
    /// intermediate or advanced lifter; a beginner's pair has no drop, and no other pair ever does.
    @Test func theHipMachinesDropForIntermediateAndAdvancedOnly() {
        let hips = lifting(["Hip adduction machine", "Hip abduction machine"])
        for experience in [ExperienceLevel.intermediate, .advanced] {
            let steps = paired(hips, experience).steps
            #expect(steps.map(\.dropSet) == [WorkoutDropSet(), WorkoutDropSet()], "\(experience)")
            #expect(steps.first?.line == "Hip adduction machine - 3 x 10-12 (drop set: 50%, to failure) (superset A)")
        }
        let beginner = paired(hips, .beginner).steps
        #expect(beginner.map(\.superset) == ["A", "A"])
        #expect(beginner.allSatisfy { $0.dropSet == nil })
        let others = paired(lifting(["Leg extension", "Leg curl", "Pec deck", "Reverse pec deck"]), .advanced).steps
        #expect(others.map(\.superset) == ["A", "A", "B", "B"])
        #expect(others.allSatisfy { $0.dropSet == nil })
    }

    /// A hip lift done with a band or bodyweight pairs without a drop set, and so does one that could be.
    @Test func aBandOrBodyweightHipLiftNeverDrops() throws {
        for name in ["Lateral band walk", "Clamshell"] {
            let steps = paired(lifting(["Hip adduction machine", name]), .advanced).steps
            #expect(steps.map(\.superset) == ["A", "A"], "\(name)")
            #expect(steps.allSatisfy { $0.dropSet == nil }, "\(name)")
        }
        var either = lifting(["Hip adduction machine", "Hip abduction machine"])
        either.targets[1]?.alternativeEquipment = [.band]
        let steps = paired(either, .advanced).steps
        #expect(steps.map(\.superset) == ["A", "A"])
        #expect(steps.allSatisfy { $0.dropSet == nil })
    }

    /// A hip lift whose partner the budget dropped is a normal lift again; a standing pair keeps its drops.
    @Test func aHipLiftLeftAloneLosesItsDropSet() {
        let steps = paired(lifting(["Hip adduction machine", "Hip abduction machine"])).steps
        #expect(WorkoutSupersetPairing.withoutLoneDrops(steps) == steps)
        let alone = WorkoutSupersetPairing.withoutLoneDrops(WorkoutSupersets.normalized([steps[0]]))
        #expect(alone.map(\.line) == ["Hip adduction machine - 3 x 10-12"])
    }

    /// The chest and the front delts pair with the rear delts; lifts for muscles that do not oppose never do.
    @Test(arguments: [
        ("Pec deck", "Reverse pec deck", true), ("Cable fly", "Rear delt fly", true),
        ("Front raise", "Reverse pec deck", true), ("Front raise", "Rear delt fly", true),
        ("Pec deck", "Front raise", false), ("Lateral raise", "Rear delt fly", false), ("Shrug", "Front raise", false),
    ])
    func chestAndFrontDeltsPairWithRearDelts(_ first: String, _ second: String, _ pair: Bool) {
        for names in [[first, second], [second, first]] {
            let steps = paired(lifting(names)).steps
            #expect(steps.map(\.superset) == (pair ? ["A", "A"] : [nil, nil]), "\(names)")
        }
    }

    /// A main lift never pairs, and no lift moves across one.
    @Test func mainLiftsNeverPairOrMove() {
        let mains = paired(lifting(["Biceps curl", "Triceps pushdown"], roles: [.main, .main]))
        #expect(mains.steps.allSatisfy { $0.superset == nil })
        let across = paired(lifting(["Leg extension", "Back squat", "Leg curl"],
                                                           roles: [.accessory, .main, .accessory]))
        #expect(across.steps.map(\.name) == ["Leg extension", "Back squat", "Leg curl"])
        #expect(across.steps.allSatisfy { $0.superset == nil })
    }

    /// Each lift is in one pair at most, a labelled lift keeps its label, and a timed hold or core move
    /// never pairs.
    @Test func eachLiftPairsOnceAndExistingLabelsStand() {
        let two = paired(lifting(["Biceps curl", "Triceps pushdown", "Hammer curl", "Skullcrusher"]))
        #expect(two.steps.map(\.superset) == ["A", "A", "B", "B"])
        var labelled = lifting(["Biceps curl", "Triceps pushdown", "Leg extension", "Leg curl"])
        labelled.steps[0].superset = "A"
        labelled.steps[1].superset = "A"
        let kept = paired(labelled)
        #expect(kept.steps.map(\.superset) == ["A", "A", "B", "B"])
        let core = paired(lifting(["Plank", "Cable crunch"], roles: [.core, .core]))
        #expect(core.steps.allSatisfy { $0.superset == nil })
    }

    /// A label left alone — its partner dropped — is taken off; a standing group is left as it is.
    @Test func aLoneLabelIsTakenOff() {
        let lone = WorkoutSupersets.normalized([step("Leg extension", superset: "A"), step("Seated calf raise")])
        #expect(lone.allSatisfy { $0.superset == nil })
        let standing = [step("Leg extension", superset: "A"), step("Leg curl", superset: "A")]
        #expect(WorkoutSupersets.normalized(standing) == standing)
    }

    // MARK: - Edits

    private func context() -> WorkoutPlanFinisher.Context {
        WorkoutPlanFinisher.Context(goal: .strength, intensity: .moderate, location: .fullGym)
    }

    /// An AI adjustment keeps the labels of the lifts it keeps, and a pair it breaks loses its label.
    @Test func anAdjustmentKeepsTheLabelsOfTheLiftsItKeeps() throws {
        let session = try #require(plan().sessions.first)
        let kept = lifting(session).filter { $0.name != "Seated calf raise" }
        let picks = kept.map { PrescribedExercise(name: $0.name, sets: $0.sets, reps: $0.reps, role: $0.role, fromCatalog: true) }
        let request = WorkoutAdjustmentRequest.read("skip calves")
        let pool = WorkoutExerciseCatalog.allExercises
        guard case .changed(let adjusted) = WorkoutPlanFinisher.adjusted(session, picks: picks, request: request,
                                                                          pool: pool, context: context()) else {
            Issue.record("the adjustment changed nothing")
            return
        }
        #expect(pairs(adjusted) == [["Leg extension", "Leg curl"]], "\(lifting(adjusted).map(\.line))")
        let broken = picks.filter { $0.name != "Leg curl" }
        guard case .changed(let alone) = WorkoutPlanFinisher.adjusted(session, picks: broken, request: request,
                                                                       pool: pool, context: context()) else {
            Issue.record("the adjustment changed nothing")
            return
        }
        #expect(lifting(alone).allSatisfy { $0.superset == nil }, "\(lifting(alone).map(\.line))")
    }

    /// The editor's save re-enters the finishing pass, which never pairs: a pair the person unlinked stays
    /// unlinked, and a session saved as it was comes back as it was.
    @Test func anEditedSessionIsNeverPairedAgain() throws {
        let session = try #require(plan().sessions.first)
        var unlinked = session
        for index in unlinked.exercises.indices { unlinked.exercises[index].superset = nil }
        let saved = WorkoutPlanFinisher.finish(unlinked, previous: session, origin: .handEdit, context: context())
        #expect(saved.exercises.allSatisfy { $0.superset == nil }, "\(lifting(saved).map(\.line))")
        let same = WorkoutPlanFinisher.finish(session, previous: session, origin: .handEdit, context: context())
        #expect(same.exercises == session.exercises)
    }
}
