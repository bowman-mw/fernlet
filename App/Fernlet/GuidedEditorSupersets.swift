// GuidedEditorSupersets.swift
// Fernlet
//
// Supersets, step 3 (2026-12-21): the workout editor's rules for linking lifts into a superset, splitting
// one, and moving rows around a group. Pure functions over the editor's lifting rows (warm-up sets already
// taken out), so every rule is testable without the view; ``GuidedWorkoutEditorSheet`` only calls them.

import Foundation
import FernletDomainModel

/// The workout editor's superset rules: link and unlink neighbouring rows, move a group as one block, and
/// keep every label honest after any change (``normalized(_:)``).
///
/// Invariant: every function returns normalized rows. Only members of a valid group
/// (``WorkoutSupersets/groups(in:)``) carry a label and a switch, and the groups are lettered A, B, C… in plan
/// order, so two neighbouring groups never share a letter.
nonisolated enum GuidedEditorSupersets {

    // MARK: Normalize

    /// `rows` with labels cleared from rows in no valid group (a lone member, a lift that cannot group) and
    /// the groups relabelled A, B, C… in plan order. A group past the last letter loses its label.
    static func normalized(_ rows: [PrescribedExercise]) -> [PrescribedExercise] {
        var result = rows
        let groups = WorkoutSupersets.groups(in: rows)
        for index in result.indices {
            result[index].superset = nil
        }
        for (ordinal, group) in groups.enumerated() where ordinal < WorkoutSupersets.labels.count {
            for member in group.members where result.indices.contains(member) {
                result[member].superset = WorkoutSupersets.labels[ordinal]
            }
        }
        for index in result.indices where result[index].superset == nil {
            result[index].supersetSwitchSeconds = nil
        }
        return result
    }

    /// The group row `index` is a member of, or nil.
    static func group(containing index: Int, in rows: [PrescribedExercise]) -> WorkoutSupersets.Group? {
        WorkoutSupersets.groups(in: rows).first { $0.members.contains(index) }
    }

    // MARK: Link and unlink

    /// Whether row `index` and the row after it are members of one group.
    static func isLinked(_ rows: [PrescribedExercise], at index: Int) -> Bool {
        guard let group = group(containing: index, in: rows) else { return false }
        return group.members.contains(index + 1)
    }

    /// Whether row `index` and the next row could be linked at all: both can be in a group.
    static func canPair(_ rows: [PrescribedExercise], at index: Int) -> Bool {
        guard rows.indices.contains(index), rows.indices.contains(index + 1) else { return false }
        return WorkoutSupersets.canGroup(rows[index]) && WorkoutSupersets.canGroup(rows[index + 1])
    }

    /// Whether linking row `index` with the next row is allowed now: both can group, they are not linked
    /// already, the merged group stays within ``WorkoutSupersets/maximumMembers``, and a new group still has
    /// a letter.
    static func canLink(_ rows: [PrescribedExercise], at index: Int) -> Bool {
        guard canPair(rows, at: index), !isLinked(rows, at: index) else { return false }
        let first = group(containing: index, in: rows)
        let second = group(containing: index + 1, in: rows)
        let size = (first?.members.count ?? 1) + (second?.members.count ?? 1)
        guard size <= WorkoutSupersets.maximumMembers else { return false }
        let groupCount = WorkoutSupersets.groups(in: rows).count
        return first != nil || second != nil || groupCount < WorkoutSupersets.labels.count
    }

    /// `rows` with row `index` and the next row in one group. The group keeps the letter of either
    /// neighbour's group (the first's when both have one, so the second group joins it), else takes an
    /// unused letter; then everything is relabelled in plan order.
    static func linking(_ rows: [PrescribedExercise], at index: Int) -> [PrescribedExercise] {
        guard canLink(rows, at: index) else { return normalized(rows) }
        let first = group(containing: index, in: rows)
        let second = group(containing: index + 1, in: rows)
        guard let label = first?.label ?? second?.label ?? WorkoutSupersets.unusedLabel(in: rows) else {
            return normalized(rows)
        }
        var result = rows
        let members = (first?.members ?? [index]) + (second?.members ?? [index + 1])
        for member in members where result.indices.contains(member) {
            result[member].superset = label
        }
        return normalized(result)
    }

    /// `rows` with the group split between row `index` and the next row. A side left with one lift is no
    /// group and loses its label.
    static func unlinking(_ rows: [PrescribedExercise], at index: Int) -> [PrescribedExercise] {
        guard isLinked(rows, at: index), let group = group(containing: index, in: rows) else {
            return normalized(rows)
        }
        var result = rows
        let tail = group.members.filter { $0 > index }
        // The tail takes a letter no row carries for now; when none is left it goes without one (a
        // one-lift tail is dropped anyway, and normalize letters the rest).
        let tailLabel = WorkoutSupersets.unusedLabel(in: rows)
        for member in tail where result.indices.contains(member) {
            result[member].superset = tailLabel
        }
        return normalized(result)
    }

    // MARK: Move

    /// The rows that move together with row `index`: its whole group, or the row alone.
    static func unit(of index: Int, in rows: [PrescribedExercise]) -> ClosedRange<Int> {
        guard let group = group(containing: index, in: rows),
              let first = group.members.first, let last = group.members.last else { return index...index }
        return first...last
    }

    /// Whether row `index` can move by `delta` (−1 up, +1 down).
    static func canMove(_ rows: [PrescribedExercise], from index: Int, by delta: Int) -> Bool {
        guard rows.indices.contains(index), delta == -1 || delta == 1 else { return false }
        let block = unit(of: index, in: rows)
        let inside = block.contains(index + delta) && block.count > 1
        return inside || rows.indices.contains(delta < 0 ? block.lowerBound - 1 : block.upperBound + 1)
    }

    /// `rows` with row `index` moved by `delta` (−1 up, +1 down).
    ///
    /// Inside a group a member trades places with its neighbour. The first member moving up, or the last
    /// moving down, takes the whole group one place, past the neighbouring row or past the whole
    /// neighbouring group. A lift outside a group moving into one jumps past all of it.
    static func moving(_ rows: [PrescribedExercise], from index: Int, by delta: Int) -> [PrescribedExercise] {
        guard canMove(rows, from: index, by: delta) else { return normalized(rows) }
        let block = unit(of: index, in: rows)
        if block.count > 1, block.contains(index + delta) {
            var result = rows
            result.swapAt(index, index + delta)
            return normalized(result)
        }
        let neighbour = unit(of: delta < 0 ? block.lowerBound - 1 : block.upperBound + 1, in: rows)
        let upper = delta < 0 ? neighbour : block
        let lower = delta < 0 ? block : neighbour
        let result = Array(rows[..<upper.lowerBound]) + Array(rows[lower]) + Array(rows[upper])
            + Array(rows[(lower.upperBound + 1)...])
        return normalized(result)
    }

    // MARK: Remove

    /// `rows` without row `index`; a group left with one lift is no group.
    static func removing(_ rows: [PrescribedExercise], at index: Int) -> [PrescribedExercise] {
        guard rows.indices.contains(index) else { return normalized(rows) }
        var result = rows
        result.remove(at: index)
        return normalized(result)
    }
}
