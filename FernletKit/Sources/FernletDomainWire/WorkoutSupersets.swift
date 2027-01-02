// WorkoutSupersets.swift
// FernletDomainWire
//
// A superset's labels, its switch range and its FROZEN text cue, which a coach plan's decode reads. How a
// session's steps make groups, and the cue a screen draws, stay in FernletDomainModel.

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
}
