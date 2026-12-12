// PoolSwimCopy.swift
// FernletDomainModel
//
// The words on the pool swim card (``PoolSwimWorkout``), localized. Written the way swimmers read
// sets — "6 × 100 free, steady, 20 s rest" — with the unit on the total and the pool line only.
// Display only: nothing here is stored or matched.

import Foundation

/// The pool swim card's words, each resolved against this module's catalog.
public nonisolated enum PoolSwimCopy {

    /// A part's name, the label of its line: "Warm-up", "Drills", "Main set", "Cool-down".
    public static func partName(_ part: PoolSwimPart) -> String {
        switch part {
        case .warmUp: String(localized: "poolSwim.part.warmUp", defaultValue: "Warm-up", bundle: .module,
                             comment: "Pool swim card: label of the easy swim that starts the workout")
        case .drills: String(localized: "poolSwim.part.drills", defaultValue: "Drills", bundle: .module,
                             comment: "Pool swim card: label of the technique drill set")
        case .main: String(localized: "poolSwim.part.main", defaultValue: "Main set", bundle: .module,
                           comment: "Pool swim card: label of the main set of repeats")
        case .coolDown: String(localized: "poolSwim.part.coolDown", defaultValue: "Cool-down", bundle: .module,
                               comment: "Pool swim card: label of the easy swim that ends the workout")
        }
    }

    /// A line's set as swimmers write it: "200 easy, any stroke", "4 × 50 catch-up, 15 s rest",
    /// "6 × 100 free, steady, 20 s rest", "100 easy".
    public static func detail(_ set: PoolSwimSet, intensity: WorkoutIntensity) -> String {
        let reps = set.reps, distance = set.distance, rest = set.restSeconds
        switch set.part {
        case .warmUp:
            return String(localized: "poolSwim.detail.warmUp", defaultValue: "\(set.totalDistance) easy, any stroke", bundle: .module,
                          comment: "Pool swim card: the warm-up, one easy swim. The argument is the distance, in the pool's unit (no unit written, as swimmers write sets).")
        case .drills:
            let drill = drillName(set.drill ?? .catchUp)
            return String(localized: "poolSwim.detail.drills", defaultValue: "\(reps) × \(distance) \(drill), \(rest) s rest", bundle: .module,
                          comment: "Pool swim card: the drill set. Arguments: repeats, the distance of each, the drill's name, then rest seconds between repeats.")
        case .main:
            let stroke = strokeWord(set.stroke ?? .free)
            let effort = effortWord(intensity)
            return String(localized: "poolSwim.detail.main", defaultValue: "\(reps) × \(distance) \(stroke), \(effort), \(rest) s rest", bundle: .module,
                          comment: "Pool swim card: the main set. Arguments: repeats, the distance of each, the stroke (free or choice), the effort (relaxed, steady or strong), then rest seconds between repeats.")
        case .coolDown:
            return String(localized: "poolSwim.detail.coolDown", defaultValue: "\(set.totalDistance) easy", bundle: .module,
                          comment: "Pool swim card: the cool-down, one easy swim. The argument is the distance, in the pool's unit.")
        }
    }

    /// A drill's name as it sits in a set line.
    public static func drillName(_ drill: PoolSwimDrill) -> String {
        switch drill {
        case .catchUp: String(localized: "poolSwim.drill.catchUp", defaultValue: "catch-up", bundle: .module,
                              comment: "Pool swim drill, lower case mid-sentence: freestyle where one hand waits in front until the other reaches it")
        case .kick: String(localized: "poolSwim.drill.kick", defaultValue: "kick with a board", bundle: .module,
                           comment: "Pool swim drill, lower case mid-sentence: kicking while holding a kickboard")
        case .sideKick: String(localized: "poolSwim.drill.sideKick", defaultValue: "side kick", bundle: .module,
                               comment: "Pool swim drill, lower case mid-sentence: kicking on one side with one arm stretched forward")
        case .fingertipDrag: String(localized: "poolSwim.drill.fingertipDrag", defaultValue: "fingertip drag", bundle: .module,
                                    comment: "Pool swim drill, lower case mid-sentence: freestyle with the fingertips trailing along the water as the arm comes forward")
        case .singleArm: String(localized: "poolSwim.drill.singleArm", defaultValue: "single-arm free", bundle: .module,
                                comment: "Pool swim drill, lower case mid-sentence: freestyle with one arm while the other rests forward")
        }
    }

    /// The main set's stroke, lower case: "free" or "choice".
    public static func strokeWord(_ stroke: PoolSwimStroke) -> String {
        switch stroke {
        case .free: String(localized: "poolSwim.stroke.free", defaultValue: "free", bundle: .module,
                           comment: "Pool swim card, lower case mid-sentence: freestyle, as swimmers write it in a set ('6 × 100 free')")
        case .choice: String(localized: "poolSwim.stroke.choice", defaultValue: "choice", bundle: .module,
                             comment: "Pool swim card, lower case mid-sentence: any stroke the swimmer likes, as swimmers write it in a set ('4 × 100 choice')")
        }
    }

    /// The main set's effort for today's energy: relaxed, steady or strong. Never all-out.
    public static func effortWord(_ intensity: WorkoutIntensity) -> String {
        switch intensity {
        case .light: String(localized: "poolSwim.effort.light", defaultValue: "relaxed", bundle: .module,
                            comment: "Pool swim card, lower case mid-sentence: the main set's effort on a light day")
        case .moderate: String(localized: "poolSwim.effort.moderate", defaultValue: "steady", bundle: .module,
                               comment: "Pool swim card, lower case mid-sentence: the main set's effort on an ordinary day, an even pace")
        case .hard: String(localized: "poolSwim.effort.hard", defaultValue: "strong", bundle: .module,
                           comment: "Pool swim card, lower case mid-sentence: the main set's effort on a high-energy day — strong, not all-out")
        }
    }

    /// The card's total line: "Total 950 yd · about 29 min".
    public static func total(_ workout: PoolSwimWorkout) -> String {
        let distance = workout.totalDistance, minutes = workout.estimatedMinutes
        if workout.poolLength.isYards {
            return String(localized: "poolSwim.total.yards", defaultValue: "Total \(distance) yd · about \(minutes) min", bundle: .module,
                          comment: "Pool swim card: the whole distance in yards and the estimated minutes")
        }
        return String(localized: "poolSwim.total.metres", defaultValue: "Total \(distance) m · about \(minutes) min", bundle: .module,
                      comment: "Pool swim card: the whole distance in metres and the estimated minutes")
    }

    /// The card's pool line: "For a 25 yd pool".
    public static func poolLine(_ length: PoolLength) -> String {
        let name = length.displayName
        return String(localized: "poolSwim.poolLine", defaultValue: "For a \(name) pool", bundle: .module,
                      comment: "Pool swim card: which pool the distances are written for. The argument is the pool length, e.g. '25 yd'.")
    }

    /// The card's one gentle line.
    public static var gentleLine: String {
        String(localized: "poolSwim.gentleLine", defaultValue: "Swim at a pace you could chat at, and rest longer whenever you like.", bundle: .module,
               comment: "Pool swim card: one gentle line under the sets")
    }
}
