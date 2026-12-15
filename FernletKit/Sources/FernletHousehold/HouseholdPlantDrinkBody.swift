// HouseholdPlantDrinkBody.swift
// FernletHousehold
//
// The body of a plant's drink (household step 4b): one joint `plant-drink` row for each day a plant had a drink, one JSON object
// kept as it was read, so that a key a later Fernlet added survives.
//
// KEYS (frozen; they are inside rows):
//   v      the body's version, 1. A later one is a newer Fernlet's: kept, passed on, not counted, never written over
//   plant  the item of the plant's house row, 32 lower-case hex digits
//   day    the local day number (`HouseholdDay`) it had the drink on
//
// THE ITEM IS FROZEN: the first 16 bytes of SHA-256 of "fernlet.household.plant-drink.v1", the plant's item and the day (4 bytes,
// big-endian). Two people watering one plant on one day write the same row: once a day, from anyone. A full-grown plant has one
// late row instead, whose item is SHA-256 of "fernlet.household.plant-drink.grown.v1" and the plant's item, and whose day is the
// last drink's. A row whose item is neither is none.
//
// NOT CARRIED, because nothing knows it: who gave the drink, and at what time of day.

import CryptoKit
import FernletDomainModel
import Foundation

/// The body of a plant's drink: the JSON object as it was read, and what this build reads out of it.
nonisolated struct HouseholdPlantDrinkBody: Equatable, Sendable {
    /// The longest body that is read: an item and a number.
    static let maxBytes = 4 * 1024
    /// The version this build writes and counts.
    static let version: Int64 = 1

    /// The keys (see the head of this file).
    enum Key: String, CaseIterable {
        case v, plant, day
    }

    /// What a body says, as this build reads it.
    enum Reading: Equatable, Sendable {
        /// A drink for a plant on a day, in this build's version.
        case drink(plant: HouseholdItemID, day: UInt32)
        /// A newer Fernlet's: a later version. Kept, not counted, never written over.
        case newer
        /// Nothing a Fernlet writes: a missing key, an item that isn't a plant's. Not counted.
        case none
    }

    /// The object. A key this build does not know stays in it.
    private(set) var raw: [String: JSONValue]

    /// A new body: `plant` had a drink on `day`.
    init(plant: HouseholdItemID, day: UInt32) {
        raw = [Key.v.rawValue: .integer(Self.version), Key.plant.rawValue: .string(plant.hex)]
        set(day: day)
    }

    /// Reads a body, or `nil` when it is too large, not an object, or has no version.
    init?(decoding bytes: Data) {
        guard bytes.count <= Self.maxBytes, let object = try? JSONDecoder().decode([String: JSONValue].self, from: bytes),
              case .integer(let version)? = object[Key.v.rawValue], version >= 1 else { return nil }
        raw = object
    }

    /// What it says.
    var reading: Reading {
        guard case .integer(let version)? = raw[Key.v.rawValue] else { return .none }
        guard version == Self.version else { return version > Self.version ? .newer : .none }
        guard case .string(let hex)? = raw[Key.plant.rawValue], hex.utf8.count == 32, let bytes = HouseholdHex.bytes(hex),
              let plant = HouseholdItemID(bytes), case .integer(let day)? = raw[Key.day.rawValue],
              let number = UInt32(exactly: day) else { return .none }
        return .drink(plant: plant, day: number)
    }

    /// Sets the day: the other keys stay as they are.
    mutating func set(day: UInt32) {
        raw[Key.day.rawValue] = .integer(Int64(day))
    }

    /// The bytes of the body: sorted keys, so that the same body is the same bytes. `nil` when they are too many to be read.
    func encoded() -> Data? {
        guard let bytes = try? HouseholdRecipeCoding.encoder().encode(raw), bytes.count <= Self.maxBytes else { return nil }
        return bytes
    }

    // MARK: - Items (FROZEN)

    /// The item of `plant`'s drink on `day`.
    static func item(plant: HouseholdItemID, day: UInt32) -> HouseholdItemID {
        let dayBytes = Data([UInt8(day >> 24 & 0xFF), UInt8(day >> 16 & 0xFF), UInt8(day >> 8 & 0xFF), UInt8(day & 0xFF)])
        return digest("fernlet.household.plant-drink.v1", plant.bytes + dayBytes)
    }

    /// The item of a full-grown `plant`'s one late row.
    static func grownItem(plant: HouseholdItemID) -> HouseholdItemID {
        digest("fernlet.household.plant-drink.grown.v1", plant.bytes)
    }

    private static func digest(_ label: String, _ rest: Data) -> HouseholdItemID {
        HouseholdItemID(unchecked: Data(SHA256.hash(data: Data(label.utf8) + rest).prefix(16)))
    }
}
