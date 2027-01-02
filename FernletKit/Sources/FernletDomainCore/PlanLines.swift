// PlanLines.swift
// FernletDomainCore
//
// What two of a plan's frozen cardio lines say, read without the planner: the machine a line names and whether a line
// is a pool swim's. `WorkoutCardioMachines.machine(in:)` and `PoolSwimPlanner.isPoolSwimLine(_:)` in FernletDomainModel
// answer through these; writing the lines, and everything else about them, stays there.

import Foundation

/// A plan's cardio line that names a machine ("Rowing machine - 20 min").
public nonisolated enum CardioMachineLine {
    /// Every machine a line can name, by its frozen catalog name.
    public static let machineNames: Set<String> = [
        "Stationary bike", "Recumbent bike", "Elliptical", "Rowing machine", "Stair climber", "Treadmill walk",
    ]

    /// The machine a plan line names ("Rowing machine - 20 min" → "Rowing machine"), or nil. `storedName` gives the
    /// catalogue's stored name for the line's own, so a line with a name a screen drew is read too; a caller with no
    /// catalogue hands the name back.
    public static func machine(in line: String, storedName: (String) -> String) -> String? {
        guard let range = line.range(of: " - ") else { return nil }
        let head = storedName(String(line[..<range.lowerBound]))
        return machineNames.contains(head) ? head : nil
    }
}

/// A pool swim's plan line ("Pool swim - 30 min").
public nonisolated enum PoolSwimLine {
    /// The pool swim session's title, and its line's head. FROZEN English plan text.
    public static let sessionTitle = "Pool swim"

    /// Whether `line` is a pool swim's plan line.
    public static func isPoolSwimLine(_ line: String) -> Bool {
        line.hasPrefix("\(sessionTitle) - ")
    }
}
