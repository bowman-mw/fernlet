// WorkoutSupersets.swift
// FernletDomainModel
//
// Supersets (the owner's pick A + D, 2026-12-21): two to six lifts done as a group, one set of each in
// turn with a short switch between them and the rest after the round. A superset is a PLAN concept, not an
// exercise's: each lift keeps its own step, its own sets and its own logged result under its own name, so
// history, progression and the harder-variation offer see it exactly as before. Only the order the run walks
// the sets and the session's time change.
//
// A group is marked by a label ("A", "B" …) on its members, which sit next to each other in the plan (a
// member's own warm-up sets may sit between them). In plan TEXT — a calendar plan, a pasted or coach plan, a
// friend's share, a logged row — the label travels as a cue at the end of the line, "Leg curl - 3 x 12
// (superset A)". The cue is FROZEN English: a build without supersets reads it as a cue in parentheses (the
// history parser drops it, the runner shows the line as written) and runs the lifts as ordinary sets.

import Foundation

/// The rules of a superset: its labels, its text cue, how its members are found in a session, and the
/// switch between them.
public nonisolated enum WorkoutSupersets {

    /// The most lifts one group holds: a superset is two, a tri-set three, a circuit up to six (the owner,
    /// 2026-12-21). A seventh lift with the same label starts a new group.
    public static let maximumMembers = 6

    /// The labels a group can carry, in the order a plan hands them out. FROZEN: they are written into plan
    /// text.
    public static let labels = ["A", "B", "C", "D", "E", "F", "G", "H", "J", "K"]

    /// The switch from one member's set to the next member's, when the plan names none: long enough to
    /// walk to the next station.
    public static let defaultSwitchSeconds = 10

    /// The switch a person can set (the owner: "adjustable", 2026-12-21). Zero is "go straight on".
    public static let switchRange: ClosedRange<Int> = 0...30

    /// The word of the text cue. FROZEN.
    static let cueWord = "superset"

    /// The cue that marks a plan line as a member of group `label`: " (superset A)".
    public static func cue(_ label: String) -> String { " (\(cueWord) \(label))" }

    /// The cue a screen draws after a member's line, in the app's language: " (superset A)".
    public static func displayedCue(_ label: String) -> String {
        " " + String(localized: "workoutSuperset.lineCue", defaultValue: "(superset \(label))", bundle: .module,
                     comment: "After an exercise in a workout plan: it is done as a superset with the exercises around it carrying the same letter. The argument is the group's letter, e.g. A.")
    }

    /// The text cue as it is matched: the word, one label, at the very end of the line.
    private static var cuePattern: Regex<(Substring, Substring)> {
        #/\s*\(\s*superset\s+([A-Za-z])\s*\)\s*$/#.ignoresCase()
    }

    /// The group a plan line's cue names ("Leg curl - 3 x 12 (superset A)" → "A"), or nil.
    public static func label(inLine line: String) -> String? {
        guard let match = line.firstMatch(of: cuePattern) else { return nil }
        let label = String(match.output.1).uppercased()
        return labels.contains(label) ? label : nil
    }

    /// `line` without its superset cue.
    public static func removingCue(_ line: String) -> String {
        guard let match = line.firstMatch(of: cuePattern) else { return line }
        return String(line[..<match.range.lowerBound])
    }

    /// The switch after `step`'s set, within the range a person can set.
    public static func switchSeconds(after step: PrescribedExercise) -> Int {
        let seconds = step.supersetSwitchSeconds ?? defaultSwitchSeconds
        return min(switchRange.upperBound, max(switchRange.lowerBound, seconds))
    }

    /// Whether `step` can be in a group: a counted lift of the lifting block, not one of a lift's warm-up sets.
    public static func canGroup(_ step: PrescribedExercise) -> Bool {
        step.block == .lifting && step.sets >= 1 && step.segment == nil && !WorkoutWarmUpSets.isWarmUpSet(step)
    }

    /// One group of a session: its label, its members' indices in plan order, and the run of steps it spans
    /// (its first member's warm-up sets through its last member).
    public struct Group: Equatable, Sendable {
        /// The group's label, as its members carry it.
        public var label: String
        /// The members' indices in the session's steps, in plan order: two or more.
        public var members: [Int]
        /// The indices from the first member's warm-up sets (or the first member) to the last member.
        public var span: ClosedRange<Int>

        /// Creates a group.
        public init(label: String, members: [Int], span: ClosedRange<Int>) {
            self.label = label
            self.members = members
            self.span = span
        }
    }

    /// The groups in `steps`, in plan order.
    ///
    /// Members are consecutive steps carrying the same label (``canGroup(_:)``); a member's warm-up sets may
    /// sit before it. Any other step ends a group, a lone labelled lift is no group, and a group stops at
    /// ``maximumMembers``.
    public static func groups(in steps: [PrescribedExercise]) -> [Group] {
        var groups: [Group] = []
        var current: Group?
        var warmUpStart: Int?
        for index in steps.indices {
            let step = steps[index]
            if WorkoutWarmUpSets.isWarmUpSet(step) {
                warmUpStart = warmUpStart ?? index
                continue
            }
            let lead = warmUpStart ?? index
            warmUpStart = nil
            guard let label = step.superset, canGroup(step) else {
                close(current, into: &groups)
                current = nil
                continue
            }
            if var group = current, group.label == label, group.members.count < maximumMembers {
                group.members.append(index)
                group.span = group.span.lowerBound...index
                current = group
            } else {
                close(current, into: &groups)
                current = Group(label: label, members: [index], span: lead...index)
            }
        }
        close(current, into: &groups)
        return groups
    }

    /// Appends `group` to `groups` when it has two members or more.
    private static func close(_ group: Group?, into groups: inout [Group]) {
        guard let group, group.members.count >= 2 else { return }
        groups.append(group)
    }

    /// `steps` with every label that makes no group taken off: a lift left alone with its label (its
    /// partner dropped by the time budget or an AI adjustment) or no longer next to its group's other
    /// members is done on its own again, with no cue and no switch. Steps that make a group are left as
    /// they are, so a session whose groups all stand comes back unchanged.
    public static func normalized(_ steps: [PrescribedExercise]) -> [PrescribedExercise] {
        let members = Set(groups(in: steps).flatMap(\.members))
        var result = steps
        for index in result.indices where result[index].superset != nil && !members.contains(index) {
            result[index].superset = nil
            result[index].supersetSwitchSeconds = nil
        }
        return result
    }

    /// The first label in ``labels`` that no step of `steps` carries, or nil when all are taken.
    public static func unusedLabel(in steps: [PrescribedExercise]) -> String? {
        let used = Set(steps.compactMap(\.superset))
        return labels.first { !used.contains($0) }
    }

    /// Seconds a group takes: round after round, each member still with a set left does one (its set's time),
    /// with the switch after each but the round's last, and the round rest (the first member's rest) between
    /// rounds. A member with fewer sets drops out of the later rounds.
    static func seconds(of group: Group, in steps: [PrescribedExercise], rest: (PrescribedExercise) -> Int) -> Int {
        let members = group.members.compactMap { steps.indices.contains($0) ? steps[$0] : nil }
        guard let first = members.first else { return 0 }
        let rounds = members.map(\.sets).max() ?? 0
        var total = 0
        for round in 0..<max(0, rounds) {
            let doing = members.filter { $0.sets > round }
            total += doing.reduce(0) { $0 + WorkoutSessionTime.setSeconds(of: $1) }
            total += doing.dropLast().reduce(0) { $0 + switchSeconds(after: $1) }
        }
        return total + max(0, rounds - 1) * max(0, rest(first))
    }
}
