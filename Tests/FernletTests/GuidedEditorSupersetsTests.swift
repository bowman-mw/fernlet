import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// Pins the workout editor's superset rules (supersets, step 3, 2026-12-21): link and unlink between
/// neighbours, merging two groups, the six-lift cap, labels kept honest and lettered in plan order after every
/// change, a group moving as one block, and a removal that leaves one lift ungrouped.
@MainActor
struct GuidedEditorSupersetsTests {

    func lift(_ name: String, superset: String? = nil, switchSeconds: Int? = nil) -> PrescribedExercise {
        PrescribedExercise(name: name, sets: 3, reps: "12", role: .accessory, fromCatalog: true,
                           superset: superset, supersetSwitchSeconds: switchSeconds)
    }

    func names(_ rows: [PrescribedExercise]) -> [String] { rows.map(\.name) }
    func labels(_ rows: [PrescribedExercise]) -> [String?] { rows.map(\.superset) }

    // MARK: - Link and unlink

    @Test func linkingTwoLoneLiftsMakesGroupA() {
        let rows = [lift("Squat"), lift("Leg extension"), lift("Leg curl")]
        #expect(GuidedEditorSupersets.canLink(rows, at: 1))
        let linked = GuidedEditorSupersets.linking(rows, at: 1)
        #expect(labels(linked) == [nil, "A", "A"])
        #expect(GuidedEditorSupersets.isLinked(linked, at: 1))
        #expect(!GuidedEditorSupersets.isLinked(linked, at: 0))
        #expect(!GuidedEditorSupersets.canLink(linked, at: 1))
    }

    @Test func linkingALiftOntoAGroupJoinsIt() {
        let rows = [lift("Leg extension", superset: "A"), lift("Leg curl", superset: "A"), lift("Calf raise")]
        #expect(labels(GuidedEditorSupersets.linking(rows, at: 1)) == ["A", "A", "A"])
        let before = [lift("Calf raise"), lift("Leg extension", superset: "A"), lift("Leg curl", superset: "A")]
        #expect(labels(GuidedEditorSupersets.linking(before, at: 0)) == ["A", "A", "A"])
    }

    @Test func linkingTwoGroupsMergesThemUnderTheFirstLetter() {
        let rows = [lift("Curl", superset: "A"), lift("Pushdown", superset: "A"),
                    lift("Leg extension", superset: "B"), lift("Leg curl", superset: "B")]
        let merged = GuidedEditorSupersets.linking(rows, at: 1)
        #expect(labels(merged) == ["A", "A", "A", "A"])
        #expect(WorkoutSupersets.groups(in: merged).map(\.members) == [[0, 1, 2, 3]])
    }

    @Test func linkingStopsAtSixLifts() {
        let group = (1...5).map { lift("Move \($0)", superset: "A") }
        let five = group + [lift("Sixth"), lift("Seventh")]
        #expect(GuidedEditorSupersets.canLink(five, at: 4))
        let six = GuidedEditorSupersets.linking(five, at: 4)
        #expect(WorkoutSupersets.groups(in: six).map(\.members.count) == [6])
        #expect(!GuidedEditorSupersets.canLink(six, at: 5))
        #expect(GuidedEditorSupersets.linking(six, at: 5) == six)
        // Two groups whose sum passes six cannot merge either.
        let pairs = (1...4).map { lift("A\($0)", superset: "A") } + (1...3).map { lift("B\($0)", superset: "B") }
        #expect(!GuidedEditorSupersets.canLink(pairs, at: 3))
    }

    @Test func aLiftThatCannotGroupOffersNoLink() {
        var timed = lift("Plank")
        timed.block = .coolDown
        let rows = [lift("Curl"), timed]
        #expect(!GuidedEditorSupersets.canPair(rows, at: 0))
        #expect(!GuidedEditorSupersets.canLink(rows, at: 0))
        #expect(!GuidedEditorSupersets.canPair(rows, at: 1))
    }

    @Test func unlinkingSplitsTheGroupAtThatPoint() {
        let rows = (1...4).map { lift("Move \($0)", superset: "A") }
        let split = GuidedEditorSupersets.unlinking(rows, at: 1)
        #expect(labels(split) == ["A", "A", "B", "B"])
        #expect(!GuidedEditorSupersets.isLinked(split, at: 1))
        let lone = GuidedEditorSupersets.unlinking(rows, at: 0)
        #expect(labels(lone) == [nil, "A", "A", "A"])
    }

    @Test func unlinkingAPairLeavesTwoLoneLiftsWithoutTheirSwitch() {
        let rows = [lift("Curl", superset: "A", switchSeconds: 20), lift("Pushdown", superset: "A")]
        let split = GuidedEditorSupersets.unlinking(rows, at: 0)
        #expect(labels(split) == [nil, nil])
        #expect(split.map(\.supersetSwitchSeconds) == [nil, nil])
    }

    // MARK: - Normalize

    @Test func normalizeClearsLoneLabelsAndLettersGroupsInOrder() {
        let rows = [lift("Lone", superset: "K"), lift("Squat"),
                    lift("Curl", superset: "C", switchSeconds: 0), lift("Pushdown", superset: "C"),
                    lift("Leg extension", superset: "A"), lift("Leg curl", superset: "A")]
        let normal = GuidedEditorSupersets.normalized(rows)
        // The first group in plan order is A, whatever it was called.
        #expect(labels(normal) == [nil, nil, "A", "A", "B", "B"])
        #expect(normal[2].supersetSwitchSeconds == 0)
        #expect(GuidedEditorSupersets.normalized(normal) == normal)
    }

    @Test func aRelabelledPlanStillHasTwoGroupsNextToEachOther() {
        // Two groups side by side keep apart: they get different letters.
        let rows = [lift("Curl", superset: "B"), lift("Pushdown", superset: "B"),
                    lift("Leg extension", superset: "A"), lift("Leg curl", superset: "A")]
        let normal = GuidedEditorSupersets.normalized(rows)
        #expect(labels(normal) == ["A", "A", "B", "B"])
        #expect(WorkoutSupersets.groups(in: normal).count == 2)
    }

    // MARK: - Moves

    @Test func aMemberMovesInsideItsGroup() {
        let rows = [lift("Squat"), lift("Curl", superset: "A"), lift("Pushdown", superset: "A"), lift("Row")]
        let moved = GuidedEditorSupersets.moving(rows, from: 2, by: -1)
        #expect(names(moved) == ["Squat", "Pushdown", "Curl", "Row"])
        #expect(labels(moved) == [nil, "A", "A", nil])
    }

    @Test func theGroupsEdgeMemberMovesTheWholeGroup() {
        let rows = [lift("Squat"), lift("Curl", superset: "A"), lift("Pushdown", superset: "A"), lift("Row")]
        let up = GuidedEditorSupersets.moving(rows, from: 1, by: -1)
        #expect(names(up) == ["Curl", "Pushdown", "Squat", "Row"])
        #expect(labels(up) == ["A", "A", nil, nil])
        let down = GuidedEditorSupersets.moving(rows, from: 2, by: 1)
        #expect(names(down) == ["Squat", "Row", "Curl", "Pushdown"])
        #expect(labels(down) == [nil, nil, "A", "A"])
    }

    @Test func aLoneLiftJumpsPastAWholeGroup() {
        let rows = [lift("Squat"), lift("Curl", superset: "A"), lift("Pushdown", superset: "A"), lift("Row")]
        let down = GuidedEditorSupersets.moving(rows, from: 0, by: 1)
        #expect(names(down) == ["Curl", "Pushdown", "Squat", "Row"])
        let up = GuidedEditorSupersets.moving(rows, from: 3, by: -1)
        #expect(names(up) == ["Squat", "Row", "Curl", "Pushdown"])
        #expect(labels(up) == [nil, nil, "A", "A"])
    }

    @Test func aGroupJumpsPastANeighbouringGroupAndTheLettersFollowPlanOrder() {
        let rows = [lift("Curl", superset: "A"), lift("Pushdown", superset: "A"),
                    lift("Leg extension", superset: "B"), lift("Leg curl", superset: "B")]
        let moved = GuidedEditorSupersets.moving(rows, from: 2, by: -1)
        #expect(names(moved) == ["Leg extension", "Leg curl", "Curl", "Pushdown"])
        #expect(labels(moved) == ["A", "A", "B", "B"])
    }

    @Test func movesStopAtTheEnds() {
        let rows = [lift("Curl", superset: "A"), lift("Pushdown", superset: "A"), lift("Row")]
        #expect(!GuidedEditorSupersets.canMove(rows, from: 0, by: -1))
        #expect(GuidedEditorSupersets.canMove(rows, from: 1, by: -1))
        #expect(GuidedEditorSupersets.canMove(rows, from: 1, by: 1))
        #expect(!GuidedEditorSupersets.canMove(rows, from: 2, by: 1))
        #expect(GuidedEditorSupersets.moving(rows, from: 0, by: -1) == rows)
    }

    // MARK: - Remove, add, swap

    @Test func removingAMemberOfAPairLeavesTheOtherAlone() {
        let rows = [lift("Curl", superset: "A", switchSeconds: 15), lift("Pushdown", superset: "A"),
                    lift("Leg extension", superset: "B"), lift("Leg curl", superset: "B")]
        let removed = GuidedEditorSupersets.removing(rows, at: 1)
        #expect(names(removed) == ["Curl", "Leg extension", "Leg curl"])
        #expect(labels(removed) == [nil, "A", "A"])
        #expect(removed[0].supersetSwitchSeconds == nil)
    }

    @Test func removingAMiddleMemberKeepsTheGroupTogether() {
        let rows = (1...3).map { lift("Move \($0)", superset: "A") }
        #expect(labels(GuidedEditorSupersets.removing(rows, at: 1)) == ["A", "A"])
    }

    @Test func swappingARowToAHoldDropsItsDropSet() throws {
        var row = lift("Curl", superset: "A")
        row.dropSet = WorkoutDropSet()
        let target = try #require(WorkoutExerciseCatalog.exercise(named: "Plank"))
        #expect(target.measure == .seconds)
        let swapped = GuidedWorkoutEditorSheet.swapped(row, to: target, goal: .strength)
        #expect(swapped.dropSet == nil)
        #expect(swapped.superset == "A")
    }
}
