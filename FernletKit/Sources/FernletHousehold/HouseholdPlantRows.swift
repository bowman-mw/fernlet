// HouseholdPlantRows.swift
// FernletHousehold
//
// The plants' drinks in a replica (household step 4b): reading them into how many days each plant had one, and writing today's.
// The one place that writes them. A plant is a thing of the house (step 4a); taking it out of the room takes its drinks with it
// (`changeHouse`). A drink goes straight into the replica, offline too, and up with the person's other edits.

import Foundation

/// The drinks one plant had, as read.
nonisolated struct HouseholdPlantDrinks: Equatable, Sendable {
    /// The days it had a drink on, its late row's included.
    var days: Set<UInt32> = []
    /// The items of its live drink rows.
    var items: [HouseholdItemID] = []

    /// On how many days it had a drink, at most ``HouseholdBounds/plantGrownDrinks``.
    var count: Int { min(days.count, HouseholdBounds.plantGrownDrinks) }
}

extension HouseholdReplica {
    /// The drinks of every plant, read from the live drink rows by item, the first ``HouseholdBounds/maxPlantDrinksRead``. `waiting`
    /// grows by every drink row of this device's not in iCloud yet, removed ones too; `newer` is set by a newer Fernlet's row.
    func plantDrinks(counting waiting: inout Int, newer: inout Bool) -> [HouseholdItemID: HouseholdPlantDrinks] {
        let kind = HouseholdRowKind(.plantDrink)
        var live: [HouseholdLastingRow] = []
        // R2: bounded by the rows one phone holds.
        for (name, row) in rows where row.header.kind == kind {
            if pendingOwn.contains(name) { waiting += 1 }
            if row.header.state == .live { live.append(row) }
        }
        var out: [HouseholdItemID: HouseholdPlantDrinks] = [:]
        // R2: bounded by maxPlantDrinksRead.
        for row in live.sorted(by: { $0.header.item < $1.header.item }).prefix(HouseholdBounds.maxPlantDrinksRead) {
            switch Self.drinkReading(row) {
            case .drink(let plant, let day):
                out[plant, default: HouseholdPlantDrinks()].days.insert(day)
                out[plant, default: HouseholdPlantDrinks()].items.append(row.header.item)
            case .newer: newer = true
            case .none: continue
            }
        }
        return out
    }

    /// What a live drink row says: a newer Fernlet's row whatever its body; none where its item is not its plant's and day's, or
    /// its plant's late row's.
    static func drinkReading(_ row: HouseholdLastingRow) -> HouseholdPlantDrinkBody.Reading {
        guard row.header.isReadable, !isFromANewerFernlet(row) else { return .newer }
        let reading = HouseholdPlantDrinkBody(decoding: row.body)?.reading ?? .none
        guard case .drink(let plant, let day) = reading else { return reading }
        let item = row.header.item
        let isItsOwn = item == HouseholdPlantDrinkBody.item(plant: plant, day: day) || item == HouseholdPlantDrinkBody.grownItem(plant: plant)
        return isItsOwn ? reading : .none
    }

    /// Gives `plant` its drink of `day`: nothing where it had one that day (from anybody), where it is no plant standing in the
    /// room, or with the house off on this device. Up to full grown a drink is a row of its own day; after it, the plant's one late
    /// row says the day. Returns how many rows were written.
    mutating func water(_ plant: HouseholdItemID, day: UInt32, now: Date) throws(HouseholdEditError) -> Int {
        guard isOn(HouseholdRowKind(.plantDrink)), isPlantStanding(plant) else { return 0 }
        var ignored = 0, newer = false
        let drinks = plantDrinks(counting: &ignored, newer: &newer)[plant] ?? HouseholdPlantDrinks()
        guard !drinks.days.contains(day) else { return 0 }
        let isGrown = drinks.days.count >= HouseholdBounds.plantGrownDrinks
        let item = isGrown ? HouseholdPlantDrinkBody.grownItem(plant: plant) : HouseholdPlantDrinkBody.item(plant: plant, day: day)
        var body = HouseholdPlantDrinkBody(plant: plant, day: day)
        if let held = rows[namer.name(kind: HouseholdRowKind(.plantDrink), author: nil, item: item)], held.header.state == .live {
            // Somebody's newer Fernlet wrote it: it stays as it is.
            guard !Self.isFromANewerFernlet(held) else { return 0 }
            if let kept = HouseholdPlantDrinkBody(decoding: held.body), case .drink(let heldPlant, _) = kept.reading, heldPlant == plant {
                body = kept
                body.set(day: day)
            }
        }
        guard let bytes = body.encoded() else { throw .tooLarge }
        try putJoint(.plantDrink, item: item, body: bytes, now: now)
        return 1
    }

    /// Removes the live drink rows of plants taken out of the room, within what is read. Returns how many.
    mutating func removeDrinks(ofPlants plants: Set<HouseholdItemID>, now: Date) throws(HouseholdEditError) -> Int {
        guard !plants.isEmpty else { return 0 }
        var ignored = 0, newer = false
        let drinks = plantDrinks(counting: &ignored, newer: &newer)
        var removed = 0
        // R2: bounded by the things of one room, and by maxPlantDrinksRead within them.
        for plant in plants {
            for item in drinks[plant]?.items ?? [] {
                try removeJoint(.plantDrink, item: item, now: now)
                removed += 1
            }
        }
        return removed
    }

    /// Whether `plant` is the item of a live house row of a plant.
    private func isPlantStanding(_ plant: HouseholdItemID) -> Bool {
        guard let row = rows[namer.name(kind: HouseholdRowKind(.houseItem), author: nil, item: plant)], row.header.state == .live,
              case .piece(let thing, _) = HouseholdHouseShelf.reading(row) else { return false }
        return thing.isPlant
    }
}
