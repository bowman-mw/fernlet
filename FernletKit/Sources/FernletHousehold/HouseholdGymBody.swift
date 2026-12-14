// HouseholdGymBody.swift
// FernletHousehold
//
// The body of a home gym row (household step 3d): one joint `gym-item` row for each thing, one JSON object kept as it was read, so
// that a key a later Fernlet added is carried through an edit made here. The last change to a thing wins whole.
//
// KEYS (frozen; they are inside rows):
//   thing       what it is (`HouseholdGymThing/token`); the row's item is its digest, and a row where it isn't is none
//   unit        for the bar: the unit it was put in with, and
//   hundredths  its weight in hundredths of that unit
//   pairs       for plates: how many pairs
//
// NOT CARRIED, because nothing knows it: who put a thing in, and when. A joint row has no author.

import FernletDomainModel
import Foundation

/// The body of a home gym row: the JSON object as it was read, and what this build reads out of it.
nonisolated struct HouseholdGymBody: Equatable, Sendable {
    /// The longest body that is read: a thing is a token and two numbers.
    static let maxBytes = 4 * 1024

    /// The object. A key this build does not know stays in it.
    private(set) var raw: [String: JSONValue]
    /// The thing.
    let thing: HouseholdGymThing

    /// The keys (see the head of this file).
    enum Key: String, CaseIterable {
        case thing, unit, hundredths, pairs
    }

    /// A new body.
    init(_ thing: HouseholdGymThing, _ entry: HouseholdGymEntry) {
        raw = [Key.thing.rawValue: .string(thing.token)]
        self.thing = thing
        self.entry = entry
    }

    /// Reads the body of the row of `item`, or `nil` for what is none: too large, not an object, about a thing whose row this
    /// isn't, or with a weight or a number of pairs no gym has.
    init?(decoding bytes: Data, item: HouseholdItemID) {
        guard bytes.count <= Self.maxBytes, let object = try? JSONDecoder().decode([String: JSONValue].self, from: bytes),
              case .string(let token)? = object[Key.thing.rawValue], let thing = HouseholdGymThing(token: token), thing.item == item else { return nil }
        raw = object
        self.thing = thing
        guard entry != nil else { return nil }
    }

    /// The bytes of the body: sorted keys, so that the same body is the same bytes. `nil` when they are too many to be read.
    func encoded() -> Data? {
        guard let bytes = try? HouseholdRecipeCoding.encoder().encode(raw), bytes.count <= Self.maxBytes else { return nil }
        return bytes
    }

    /// What it says of the thing.
    var entry: HouseholdGymEntry? {
        get {
            switch thing {
            case .gear, .dumbbells, .kettlebell: return .there
            case .bar:
                guard case .string(let token)? = raw[Key.unit.rawValue], let unit = LoadUnit(rawValue: token),
                      case .integer(let hundredths)? = raw[Key.hundredths.rawValue],
                      let weight = Int(exactly: hundredths).flatMap({ HouseholdGymWeight(hundredths: $0, unit: unit) }) else { return nil }
                return .bar(weight)
            case .plates:
                guard case .integer(let pairs)? = raw[Key.pairs.rawValue],
                      (1 ... Int64(WorkoutWeightInventory.maxPlatePairs)).contains(pairs) else { return nil }
                return .pairs(Int(pairs))
            }
        }
        set {
            switch newValue {
            case .bar(let weight)?:
                raw[Key.unit.rawValue] = .string(weight.unit.rawValue)
                raw[Key.hundredths.rawValue] = .integer(Int64(weight.hundredths))
            case .pairs(let pairs)?:
                raw[Key.pairs.rawValue] = .integer(Int64(min(max(pairs, 1), WorkoutWeightInventory.maxPlatePairs)))
            case .there?, nil: break
            }
        }
    }
}
