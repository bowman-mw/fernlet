// HouseholdHouseItemBody.swift
// FernletHousehold
//
// The body of a house row (household step 4a): one joint `house-item` row for each thing standing in the room, one JSON object
// kept as it was read, so that a key a later Fernlet added is carried through a move made here. The last move of a thing wins whole.
//
// KEYS (frozen; they are inside rows):
//   v      the body's version, 1. A later one is a newer Fernlet's: kept, passed on, not drawn, never written over
//   thing  what it is (`HouseholdHouseThing`, a frozen token). One this build doesn't know is kept the same way
//   col    the column of its spot, 0 to 7 from the left
//   row    the row of its spot: 0 the wall, 1 to 3 the floor from the back
//
// NOT CARRIED, because nothing knows it: who put a thing in or moved it, and when. A joint row has no author. Nothing of
// anybody's home is in it either: the room is the same wherever each person's home stands.

import FernletDomainModel
import Foundation

/// The body of a house row: the JSON object as it was read, and what this build reads out of it.
nonisolated struct HouseholdHouseItemBody: Equatable, Sendable {
    /// The longest body that is read: a thing is a token and three numbers.
    static let maxBytes = 4 * 1024
    /// The version this build writes and draws.
    static let version: Int64 = 1

    /// The keys (see the head of this file).
    enum Key: String, CaseIterable {
        case v, thing, col, row
    }

    /// What a body says, as this build reads it.
    enum Reading: Equatable, Sendable {
        /// A thing on a spot of the grid, in this build's version.
        case piece(HouseholdHouseThing, HouseholdHouseSpot)
        /// A newer Fernlet's: a later version, or a thing this build doesn't know. Kept, not drawn, never written over.
        case newer
        /// Nothing a Fernlet writes: a spot off the grid, a missing key. Not drawn.
        case none
    }

    /// The object. A key this build does not know stays in it.
    private(set) var raw: [String: JSONValue]

    /// A new body: `thing` on `spot`.
    init(_ thing: HouseholdHouseThing, at spot: HouseholdHouseSpot) {
        raw = [Key.v.rawValue: .integer(Self.version), Key.thing.rawValue: .string(thing.rawValue)]
        place(at: spot)
    }

    /// Reads a body, or `nil` when it is too large, not an object, or has no version.
    init?(decoding bytes: Data) {
        guard bytes.count <= Self.maxBytes, let object = try? JSONDecoder().decode([String: JSONValue].self, from: bytes),
              case .integer(let version)? = object[Key.v.rawValue], version >= 1 else { return nil }
        raw = object
    }

    /// What it says.
    var reading: Reading {
        guard case .integer(let version)? = raw[Key.v.rawValue], version == Self.version,
              case .string(let token)? = raw[Key.thing.rawValue] else { return raw[Key.v.rawValue].map { Self.isLater($0) } == true ? .newer : .none }
        guard let thing = HouseholdHouseThing(rawValue: token) else { return .newer }
        guard case .integer(let col)? = raw[Key.col.rawValue], case .integer(let row)? = raw[Key.row.rawValue],
              let col = Int(exactly: col), let row = Int(exactly: row), let spot = HouseholdHouseSpot(col: col, row: row) else { return .none }
        return .piece(thing, spot)
    }

    /// Moves the thing onto `spot`: the other keys stay as they are.
    mutating func place(at spot: HouseholdHouseSpot) {
        raw[Key.col.rawValue] = .integer(Int64(spot.col))
        raw[Key.row.rawValue] = .integer(Int64(spot.row))
    }

    /// The bytes of the body: sorted keys, so that the same body is the same bytes. `nil` when they are too many to be read.
    func encoded() -> Data? {
        guard let bytes = try? HouseholdRecipeCoding.encoder().encode(raw), bytes.count <= Self.maxBytes else { return nil }
        return bytes
    }

    private static func isLater(_ value: JSONValue) -> Bool {
        guard case .integer(let version) = value else { return false }
        return version > Self.version
    }
}
