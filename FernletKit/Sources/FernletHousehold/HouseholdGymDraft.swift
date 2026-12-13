// HouseholdGymDraft.swift
// FernletHousehold
//
// The home gym's list while a person has it open (household step 3d): what they saw, what they made of it, and how somebody else's
// change comes into it meanwhile. A value the equipment page holds; nothing is written before it is saved, and then only what
// differs between ``base`` and ``list`` (`HouseholdGymDesk.apply(from:to:)`).
//
// TWO UNITS. A weight keeps the unit it was put in with. Today's editor holds one inventory in one unit, so it gets the weights of
// the list's main unit, and the others stay beside it in ``others``, each a chip that can be taken off and nothing more.

import FernletDomainModel
import Foundation

/// The household's list as one person is changing it.
public nonisolated struct HouseholdGymDraft: Equatable, Sendable {
    /// The list as the person sees it without their own changes: what it was when they opened it, with what others did since.
    public private(set) var base: HouseholdGymList
    /// The ticked equipment, by frozen token. What a newer Fernlet ticked stays in it.
    public var gear: Set<String>
    /// The weights of the main unit, for the editor.
    public var weights: WorkoutWeightInventory
    /// The weights in the other unit, with no equipment among them.
    public private(set) var others: HouseholdGymList
    /// The person's own unit, for a list that doesn't say which is its main one.
    private let unit: LoadUnit

    /// Opens `list`. `unit` is the person's.
    public init(_ list: HouseholdGymList, unit: LoadUnit) {
        base = list
        gear = list.gear
        self.unit = unit
        let main = list.mainUnit(else: unit)
        weights = list.weights(in: main, true).inventory(in: main)
        others = list.weights(in: main, false)
    }

    /// The list as the person has made it.
    public var list: HouseholdGymList {
        var out = others
        out.gear = gear
        out.take(weights)
        return out
    }

    /// The weights in the other unit, one chip each, in the order things are listed in.
    public var otherWeights: [HouseholdGymThing] { others.things }

    /// What the person changed.
    public var changes: HouseholdGymChanges { HouseholdGymList.changes(from: base, to: list) }

    /// Whether the person changed anything: what Save has to write, and what leaving the page would lose.
    public var hasChanges: Bool { !changes.isEmpty }

    /// The ticked equipment this build shows.
    public var equipment: Set<GymEquipment> { Set(gear.compactMap(GymEquipment.init(rawValue:))) }

    /// Ticks `item`, or takes the tick off.
    public mutating func toggle(_ item: GymEquipment) {
        if gear.remove(item.rawValue) == nil { gear.insert(item.rawValue) }
    }

    /// Takes off a weight of ``otherWeights``, plates with all their pairs.
    public mutating func removeOther(_ thing: HouseholdGymThing) {
        var entries = others.entries
        entries[thing] = nil
        others = HouseholdGymList(entries: entries)
    }

    /// Takes in the list as it is now. Everything the person hasn't touched follows it; what they changed stays as they made it.
    /// Returns what changed on their screen, for "This list just changed": nothing for their own save coming back.
    @discardableResult
    public mutating func rebase(onto new: HouseholdGymList) -> HouseholdGymChanges {
        guard new != base else { return HouseholdGymChanges() }
        let shown = list, mine = shown.entries, before = base.entries, now = new.entries
        var merged: [HouseholdGymThing: HouseholdGymEntry] = [:]
        // R2: bounded by the things of the two lists.
        for thing in Set(mine.keys).union(now.keys) {
            merged[thing] = mine[thing] == before[thing] ? now[thing] : mine[thing]
        }
        let result = HouseholdGymList(entries: merged)
        let main = result.mainUnit(else: weights.isEmpty ? unit : weights.unit)
        base = new
        gear = result.gear
        weights = result.weights(in: main, true).inventory(in: main)
        others = result.weights(in: main, false)
        return HouseholdGymList.changes(from: shown, to: list)
    }
}
