// HouseholdGymOtherWeights.swift
// Fernlet
//
// The weights of the household's list that are in the other unit than the rest (step 3d). A weight keeps the unit it was put in
// with, and the editor holds one unit, so these stand beside it: a chip each, in their own unit, that can be taken off.

import FernletHousehold
import SwiftUI

/// The household's weights in the other unit, for `WorkoutWeightInventorySection`.
struct HouseholdGymOtherWeights {
    /// Which block of the section a weight belongs to.
    enum Kind {
        case dumbbells, kettlebells, plates
    }

    /// One chip.
    struct Chip: Equatable {
        let thing: HouseholdGymThing
        /// "16 kg", "10 kg plates"
        let text: String
    }

    /// The weights, in the order things are listed in.
    let things: [HouseholdGymThing]
    /// How many pairs of each plate there are.
    let pairs: [HouseholdGymWeight: Int]
    /// Takes one off.
    let remove: (HouseholdGymThing) -> Void

    init(_ draft: HouseholdGymDraft, remove: @escaping (HouseholdGymThing) -> Void) {
        things = draft.otherWeights
        pairs = draft.others.plates
        self.remove = remove
    }

    /// The chips of one block.
    func chips(_ kind: Kind) -> [Chip] {
        things.compactMap { thing in
            switch (kind, thing) {
            case (.dumbbells, .dumbbells(let weight)), (.kettlebells, .kettlebell(let weight)):
                return Chip(thing: thing, text: HouseholdGymWording.text(weight))
            case (.plates, .plates(let weight)):
                let name = String(localized: "\(HouseholdGymWording.text(weight)) plates"), count = pairs[weight] ?? 1
                return Chip(thing: thing, text: count > 1 ? "\(count) × \(name)" : name)
            default:
                return nil
            }
        }
    }
}
