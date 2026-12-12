// PoolSwimWorkout.swift
// FernletDomainModel
//
// The suggested pool swim (owner's picks 2026-12-11): a card to read at the pool, written the way
// swimmers read sets — warm-up, drills, main set, cool-down — with the total distance. Every distance
// is in the pool's own unit and a whole multiple of its length. This file holds the values; the
// deterministic generator is ``PoolSwimPlanner`` and the words on the card are ``PoolSwimCopy``.

import Foundation

/// The length of the pool a person swims in, asked in Workout setup (25 yd, 25 m or 50 m).
///
/// A synced workout preference (`FernletSettings.workoutPoolLength`). The raw values are FROZEN
/// tokens, persisted in the settings blob and decoded tolerantly with a parked side channel
/// (``EnumDecodeCompat``); ``yd25`` is the default, so a blob saved before has none. Screens read
/// ``displayName``.
public nonisolated enum PoolLength: String, Codable, CaseIterable, Identifiable, Sendable {
    case yd25
    case m25
    case m50

    public var id: String { rawValue }

    /// The pool length when none was chosen: a 25-yard pool.
    public static let defaultLength: PoolLength = .yd25

    /// One length of the pool, in its own unit (yards or metres).
    public var length: Int {
        switch self {
        case .yd25, .m25: 25
        case .m50: 50
        }
    }

    /// Whether the pool is measured in yards (else metres).
    public var isYards: Bool { self == .yd25 }

    /// Metres in one unit of this pool's distance: 0.9144 for yards, 1 for metres.
    public var metresPerUnit: Double { isYards ? 0.9144 : 1 }

    /// `distance` in this pool's unit as statute miles — what `Workout.distanceMiles` stores.
    public func miles(forDistance distance: Int) -> Double {
        Double(max(distance, 0)) * metresPerUnit / 1_609.344
    }

    /// The choice on screen, localized. Never persisted or matched — `rawValue` is the token.
    public var displayName: String {
        switch self {
        case .yd25: String(localized: "poolLength.yd25", defaultValue: "25 yd", bundle: .module,
                           comment: "Pool length choice in Workout setup: a 25-yard pool")
        case .m25: String(localized: "poolLength.m25", defaultValue: "25 m", bundle: .module,
                          comment: "Pool length choice in Workout setup: a 25-metre pool")
        case .m50: String(localized: "poolLength.m50", defaultValue: "50 m", bundle: .module,
                          comment: "Pool length choice in Workout setup: a 50-metre (Olympic) pool")
        }
    }
}

/// The four parts of a pool swim, in the order they are swum.
public nonisolated enum PoolSwimPart: String, CaseIterable, Sendable {
    case warmUp
    case drills
    case main
    case coolDown
}

/// The drills a drill set may name — plain, widely known technique drills, one per day.
public nonisolated enum PoolSwimDrill: String, CaseIterable, Sendable {
    /// Freestyle where one hand waits in front until the other catches it up.
    case catchUp
    /// Kicking with a board.
    case kick
    /// Kicking on the side, one arm forward.
    case sideKick
    /// Freestyle with the fingertips trailing the water on the recovery.
    case fingertipDrag
    /// Freestyle with one arm, the other resting forward.
    case singleArm
}

/// The stroke a main set asks for.
public nonisolated enum PoolSwimStroke: String, Sendable {
    /// Freestyle.
    case free
    /// Whatever stroke the swimmer likes.
    case choice
}

/// One line of a pool swim: `reps` × `distance`, with `restSeconds` between reps.
///
/// Distances are in the pool's unit and always whole multiples of its length. A warm-up and a
/// cool-down are one continuous swim (`reps` 1, no rest).
public nonisolated struct PoolSwimSet: Equatable, Sendable {
    /// Which part of the swim this is.
    public var part: PoolSwimPart
    /// How many repeats.
    public var reps: Int
    /// The distance of one repeat, in the pool's unit.
    public var distance: Int
    /// Rest between repeats, in seconds (0 for a continuous swim).
    public var restSeconds: Int
    /// The drill a drill set names; nil for every other part.
    public var drill: PoolSwimDrill?
    /// The stroke a main set asks for; nil for every other part.
    public var stroke: PoolSwimStroke?
    /// The estimated time this line takes, swimming and resting, in seconds.
    public var estimatedSeconds: Int

    /// Creates a line.
    public init(part: PoolSwimPart, reps: Int, distance: Int, restSeconds: Int = 0,
                drill: PoolSwimDrill? = nil, stroke: PoolSwimStroke? = nil, estimatedSeconds: Int) {
        self.part = part
        self.reps = reps
        self.distance = distance
        self.restSeconds = restSeconds
        self.drill = drill
        self.stroke = stroke
        self.estimatedSeconds = estimatedSeconds
    }

    /// The line's whole distance: `reps` × `distance`.
    public var totalDistance: Int { reps * distance }
}

/// A suggested pool swim: its four lines, the pool it is written for, and today's effort.
///
/// Built only by ``PoolSwimPlanner/workout(minutes:poolLength:intensity:dayKey:)``, deterministically,
/// and never stored: the card redraws it from today's plan line, the pool length and the date.
public nonisolated struct PoolSwimWorkout: Equatable, Sendable {
    /// The pool the distances are in.
    public var poolLength: PoolLength
    /// Today's effort, which sets the main set's effort word and its rest.
    public var intensity: WorkoutIntensity
    /// The lines, in swimming order.
    public var sets: [PoolSwimSet]

    /// Creates a swim.
    public init(poolLength: PoolLength, intensity: WorkoutIntensity, sets: [PoolSwimSet]) {
        self.poolLength = poolLength
        self.intensity = intensity
        self.sets = sets
    }

    /// The whole distance, in the pool's unit.
    public var totalDistance: Int { sets.reduce(0) { $0 + $1.totalDistance } }

    /// The estimated time, swimming and resting, in seconds.
    public var estimatedSeconds: Int { sets.reduce(0) { $0 + $1.estimatedSeconds } }

    /// The estimated time in whole minutes, rounded up — the activity log's prefilled duration.
    public var estimatedMinutes: Int { (estimatedSeconds + 59) / 60 }

    /// The whole distance in statute miles, what the logged row stores.
    public var distanceMiles: Double { poolLength.miles(forDistance: totalDistance) }
}
