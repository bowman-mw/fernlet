import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// Pins supersets' plan half (the owner's pick A + D, 2026-12-21): the frozen text cue and how it is read
/// back, which steps make a group, the group's time (round after round, a switch between members, one rest
/// per round, uneven sets), its one changeover, and today's plan file keeping the label.
@MainActor
struct WorkoutSupersetsTests {

    func lift(_ name: String, sets: Int = 3, rest: Int = 90, superset: String? = nil, switchSeconds: Int? = nil) -> PrescribedExercise {
        PrescribedExercise(name: name, sets: sets, reps: "12", role: .accessory, fromCatalog: true,
                           restSecondsOverride: rest, superset: superset, supersetSwitchSeconds: switchSeconds)
    }

    // MARK: - The text cue

    @Test func aMemberLineCarriesTheFrozenCue() {
        #expect(lift("Leg curl", superset: "A").line == "Leg curl - 3 x 12 (superset A)")
        #expect(lift("Leg curl").line == "Leg curl - 3 x 12")
    }

    @Test func theCueIsReadBackFromTheEndOfALineOnly() {
        #expect(WorkoutSupersets.label(inLine: "Leg curl - 3 x 12 (superset A)") == "A")
        #expect(WorkoutSupersets.label(inLine: "Leg curl - 3 x 12 (Superset b)") == "B")
        #expect(WorkoutSupersets.label(inLine: "Hip adduction machine - 3 x 6-8 (drop to half weight, to failure) (superset A)") == "A")
        #expect(WorkoutSupersets.label(inLine: "Leg curl - 3 x 12 (superset A) then stretch") == nil)
        #expect(WorkoutSupersets.label(inLine: "Leg curl - 3 x 12 (superset I)") == nil)
        #expect(WorkoutSupersets.removingCue("Leg curl - 3 x 12 (superset A)") == "Leg curl - 3 x 12")
    }

    // MARK: - Groups

    @Test func consecutiveLiftsWithOneLabelMakeAGroup() {
        let steps = [lift("Back squat"), lift("Leg extension", superset: "A"), lift("Leg curl", superset: "A"),
                     lift("Calf raise", superset: "B")]
        let groups = WorkoutSupersets.groups(in: steps)
        #expect(groups == [WorkoutSupersets.Group(label: "A", members: [1, 2], span: 1...2)])
    }

    @Test func aStepBetweenEndsTheGroupAndALoneMemberIsNone() {
        let steps = [lift("Leg extension", superset: "A"), lift("Back squat"), lift("Leg curl", superset: "A")]
        #expect(WorkoutSupersets.groups(in: steps).isEmpty)
    }

    @Test func aGroupHoldsAtMostSix() {
        let steps = (1...8).map { lift("Move \($0)", superset: "A") }
        let groups = WorkoutSupersets.groups(in: steps)
        #expect(groups.map(\.members.count) == [6, 2])
    }

    // MARK: - Time

    @Test func aPairTakesItsRoundsAndOneRestPerRound() {
        let straight = [lift("Leg extension"), lift("Leg curl")]
        let paired = [lift("Leg extension", superset: "A"), lift("Leg curl", superset: "A")]
        // 315 + the 90 s rest between two lifts + 315, against 3 × (45 + 10 + 45) + 2 × 90.
        #expect(WorkoutSessionTime.seconds(of: straight, goal: .strength) == 720)
        #expect(WorkoutSessionTime.seconds(of: paired, goal: .strength) == 480)
    }

    @Test func theSwitchIsAdjustableAndClamped() {
        let straightOn = [lift("Leg extension", superset: "A", switchSeconds: 0), lift("Leg curl", superset: "A")]
        #expect(WorkoutSessionTime.seconds(of: straightOn, goal: .strength) == 450)
        let tooLong = [lift("Leg extension", superset: "A", switchSeconds: 300), lift("Leg curl", superset: "A")]
        #expect(WorkoutSessionTime.seconds(of: tooLong, goal: .strength) == 3 * (45 + 30 + 45) + 2 * 90)
    }

    @Test func aMemberWithFewerSetsDropsOutOfTheLaterRounds() {
        let steps = [lift("Hip adduction machine", sets: 3, superset: "A"),
                     lift("Hip abduction machine", sets: 2, superset: "A")]
        // Rounds 1–2: 45 + 10 + 45; round 3: 45 alone; two round rests.
        #expect(WorkoutSessionTime.seconds(of: steps, goal: .strength) == 2 * 100 + 45 + 2 * 90)
    }

    @Test func aGroupIsOneChangeover() {
        let steps = [lift("Back squat"), lift("Leg extension", superset: "A"), lift("Leg curl", superset: "A"),
                     lift("Calf raise")]
        #expect(WorkoutSessionTime.changeovers(in: steps) == 2)
    }

    /// The rest between two lifts (the finished lift's own, at least a changeover) counts a group as one lift:
    /// nothing inside it, and after it the round's rest, its first member's.
    @Test func aGroupRestsAsOneLiftBeforeTheNext() {
        let steps = [lift("Back squat", rest: 120), lift("Leg extension", rest: 150, superset: "A"),
                     lift("Leg curl", rest: 30, superset: "A"), lift("Calf raise")]
        #expect(WorkoutSessionTime.changeoverSeconds(in: steps) { $0.restSecondsOverride ?? 0 } == 120 + 150)
        let quick = [lift("Leg extension", rest: 30, superset: "A"), lift("Leg curl", rest: 150, superset: "A"), lift("Calf raise")]
        #expect(WorkoutSessionTime.changeoverSeconds(in: quick) { $0.restSecondsOverride ?? 0 } == WorkoutSessionTime.changeoverSeconds)
    }

    // MARK: - Today's plan file

    @Test func todaysPlanFileKeepsTheLabelAndReadsOlderRecords() throws {
        let step = lift("Leg curl", superset: "A", switchSeconds: 20)
        let stored = GuidedPlanRecord.StoredStep(step)
        let data = try JSONEncoder().encode(stored)
        let back = try JSONDecoder().decode(GuidedPlanRecord.StoredStep.self, from: data).step
        #expect(back.superset == "A")
        #expect(back.supersetSwitchSeconds == 20)

        var older = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        older["superset"] = nil
        older["supersetSwitchSeconds"] = nil
        let olderData = try JSONSerialization.data(withJSONObject: older)
        let olderStep = try JSONDecoder().decode(GuidedPlanRecord.StoredStep.self, from: olderData).step
        #expect(olderStep.superset == nil)
    }

    @Test func aHandEditedLabelOutsideTheListIsDropped() throws {
        var stored = GuidedPlanRecord.StoredStep(lift("Leg curl", superset: "A"))
        stored.superset = "Z9"
        #expect(stored.step.superset == nil)
    }
}
