// HouseholdGymPlace.swift
// FernletHousehold
//
// Between the home gym's list and a place of the person's (household step 3d), both ways. Pure.
//
// FROM A PLACE: its equipment and its weights, in the unit they are in. Not its name, id or map pin, and not the equipment a newer
// Fernlet ticked there: what goes into the household is what the person can see ticked.
// ONTO A PLACE: the list in place of what the place has, under its own id and name. What comes out is read by the planner and the
// screens and never saved, but for one case: a place without a list of its own gets it as a copy when it stops being the household's.

import FernletDomainModel
import Foundation

extension HouseholdGymList {
    /// What `place` has.
    public init(_ place: WorkoutLocation) {
        self.init()
        gear = Set(place.ownedEquipment.map(\.rawValue))
        take(place.weights)
    }

    /// The list on `place`: its equipment and weights are the household's, its id and name its own. `unit` is the person's, for a
    /// list whose weights are in both and that has no bar.
    public func applied(to place: WorkoutLocation, unit: LoadUnit) -> WorkoutLocation {
        var out = place
        out.ownedEquipment = equipment
        out.unknownEquipmentTokens = gear.filter { GymEquipment(rawValue: $0) == nil }.sorted()
        out.weights = inventory(in: mainUnit(else: unit))
        out.unreadableWeights = nil
        return out
    }

    /// The unit one inventory made of this list is in: the one all its weights are in, else the bar's, else `unit`.
    func mainUnit(else unit: LoadUnit) -> LoadUnit {
        var units = Set(dumbbells.map(\.unit)).union(kettlebells.map(\.unit)).union(plates.keys.map(\.unit))
        if let bar { units.insert(bar.unit) }
        if units.count == 1, let only = units.first { return only }
        return bar?.unit ?? unit
    }

    /// Every weight in one inventory, those in the other unit turned into `unit`.
    func inventory(in unit: LoadUnit) -> WorkoutWeightInventory {
        func value(_ weight: HouseholdGymWeight) -> Double { (unit.converted(weight.value, from: weight.unit) * 100).rounded() / 100 }
        var out = WorkoutWeightInventory(unit: unit)
        out.setDumbbells(dumbbells.map(value).sorted())
        out.setKettlebells(kettlebells.map(value).sorted())
        if let bar { out.setBar(value(bar)) }
        var pairs: [Double: Int] = [:]
        // R2: bounded by the plates of one list.
        for (weight, count) in plates { pairs[value(weight), default: 0] += count }
        // R2: the same.
        for (plate, count) in pairs.sorted(by: { $0.key < $1.key }) { out.setPairs(count, of: plate) }
        return out
    }

    /// Takes the weights of an inventory.
    mutating func take(_ weights: WorkoutWeightInventory) {
        func weight(_ value: Double) -> HouseholdGymWeight? { HouseholdGymWeight(value, unit: weights.unit) }
        dumbbells.formUnion(weights.dumbbells.compactMap(weight))
        kettlebells.formUnion(weights.kettlebells.compactMap(weight))
        bar = weights.barWeight.flatMap(weight) ?? bar
        let sizes = Set(weights.platePairs.compactMap(weight))
        // R2: bounded by the pairs one inventory holds.
        for size in sizes { plates[size] = weights.pairs(of: size.value) }
    }

    /// The weights in one unit, or all the others: the equipment is left out.
    func weights(in unit: LoadUnit, _ isIn: Bool) -> HouseholdGymList {
        var out = HouseholdGymList()
        out.dumbbells = dumbbells.filter { ($0.unit == unit) == isIn }
        out.kettlebells = kettlebells.filter { ($0.unit == unit) == isIn }
        out.plates = plates.filter { ($0.key.unit == unit) == isIn }
        if let bar, (bar.unit == unit) == isIn { out.bar = bar }
        return out
    }
}
