// WorkoutRestLearning.swift
// FernletDomainModel
//
// The rest a person really takes between a lift's sets, learned from their last guided sessions (watch plan
// step 5, R1).

import Foundation

/// Learns a lift's rest from what the person did with the timer.
///
/// When three of the last four guided sessions moved the same way from the recommended rest
/// (``WorkoutRestGuidance``) by at least ``minimumShift`` seconds, the middle one of those is the rest from
/// then on. One long wait for a machine, or one rushed evening, changes nothing. An override the person or a
/// coach set always wins over this, and is not read here.
///
/// It undoes itself the same way: rests near the recommended one again, and the recommendation is back.
public nonisolated enum WorkoutRestLearning {
    /// Sessions looked at, newest first.
    public static let window = 4
    /// How many of them must have moved the same way.
    public static let needed = 3
    /// The least difference from the recommended rest that counts as a move, in seconds.
    public static let minimumShift = 15
    /// The step a learned rest is rounded to, the runner's own −15/+15 grain divided by three.
    public static let grain = 5

    /// The learned rest in seconds, or nil to keep the recommended one.
    ///
    /// - Parameters:
    ///   - taken: The usual rest of the lift's guided sessions (``ExerciseResult/restSeconds``), newest first.
    ///     Sessions with none are left out by the caller.
    ///   - recommended: The rest the runner would otherwise give.
    public static func learned(taken: [Int], recommended: Int) -> Int? {
        let recent = taken.prefix(window).filter { $0 > 0 }
        let longer = recent.filter { $0 >= recommended + minimumShift }
        let shorter = recent.filter { $0 <= recommended - minimumShift }
        let moved = longer.count >= needed ? longer : (shorter.count >= needed ? shorter : [])
        guard let middle = median(moved) else { return nil }
        let rest = WorkoutRestGuidance.clamp(Int((Double(middle) / Double(grain)).rounded()) * grain)
        return rest == recommended ? nil : rest
    }

    /// The middle value; of an even count, the mean of the two in the middle.
    private static func median(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let half = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[half] : (sorted[half - 1] + sorted[half]) / 2
    }
}
