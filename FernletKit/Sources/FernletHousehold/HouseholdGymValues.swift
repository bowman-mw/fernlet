// HouseholdGymValues.swift
// FernletHousehold
//
// What a household's home gym holds (household step 3d): pieces of equipment and weights, each a thing of its own. Plain values
// the screens, the planner's overlay and the rules share. Nothing here says who put a thing in or when: a joint row keeps no
// author. Plans, workouts and the weights somebody lifted are nowhere near this file.

import FernletDomainModel
import Foundation

/// A weight as it was put in: its unit stays what it was, so a 16 kg kettlebell is never 35.27 lb for somebody else.
public nonisolated struct HouseholdGymWeight: Hashable, Codable, Sendable, Comparable {
    /// The unit it was put in with.
    public let unit: LoadUnit
    /// The weight in hundredths of ``unit``.
    public let hundredths: Int

    /// `nil` for something no dumbbell, kettlebell, bar or plate weighs (``WorkoutWeightInventory/maxLoad``).
    public init?(_ value: Double, unit: LoadUnit) {
        guard value.isFinite, value > 0, value <= WorkoutWeightInventory.maxLoad else { return nil }
        let hundredths = Int((value * 100).rounded())
        guard hundredths > 0 else { return nil }
        self.unit = unit
        self.hundredths = hundredths
    }

    /// A weight as a token or a row says it; `nil` outside the same bounds.
    init?(hundredths: Int, unit: LoadUnit) {
        guard hundredths > 0, hundredths <= Int(WorkoutWeightInventory.maxLoad) * 100 else { return nil }
        self.unit = unit
        self.hundredths = hundredths
    }

    /// The weight in ``unit``.
    public var value: Double { Double(hundredths) / 100 }

    /// Lightest first, whatever the units; equal weights in two units keep a fixed order.
    public static func < (one: HouseholdGymWeight, other: HouseholdGymWeight) -> Bool {
        let left = LoadUnit.kg.converted(one.value, from: one.unit), right = LoadUnit.kg.converted(other.value, from: other.unit)
        return left == right ? one.unit.rawValue < other.unit.rawValue : left < right
    }
}

/// One thing in the home gym: what its row is about. Two people adding the same thing make one row.
public nonisolated enum HouseholdGymThing: Hashable, Codable, Sendable {
    /// A piece of equipment, by `GymEquipment`'s frozen token. A newer Fernlet's token is kept and not shown.
    case gear(String)
    /// A pair of dumbbells, by the weight of one.
    case dumbbells(HouseholdGymWeight)
    /// A kettlebell.
    case kettlebell(HouseholdGymWeight)
    /// The bar. A gym has one, so its weight is in the row's body and the last change wins.
    case bar
    /// Plates of one size. How many pairs is in the row's body.
    case plates(HouseholdGymWeight)
}

/// The home gym's list: each thing once.
public nonisolated struct HouseholdGymList: Equatable, Codable, Sendable {
    /// The equipment, by `GymEquipment`'s frozen tokens, those this build doesn't know too.
    public var gear: Set<String> = []
    /// The dumbbell pairs.
    public var dumbbells: Set<HouseholdGymWeight> = []
    /// The kettlebells.
    public var kettlebells: Set<HouseholdGymWeight> = []
    /// The bar, where one is set.
    public var bar: HouseholdGymWeight?
    /// How many pairs of each plate, at least one.
    public var plates: [HouseholdGymWeight: Int] = [:]

    /// An empty list.
    public init() {}

    /// The equipment this build knows.
    public var equipment: Set<GymEquipment> { Set(gear.compactMap(GymEquipment.init(rawValue:))) }

    /// "9 things": the equipment this build shows.
    public var thingCount: Int { equipment.count }

    /// "7 weights": each dumbbell pair, kettlebell and plate size, and the bar.
    public var weightCount: Int { dumbbells.count + kettlebells.count + plates.count + (bar == nil ? 0 : 1) }

    /// Whether nothing a person can see is on it.
    public var isEmpty: Bool { thingCount == 0 && weightCount == 0 }
}
