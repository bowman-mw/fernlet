// HouseholdFridgeMineBody.swift
// FernletHousehold
//
// The body of a `mine-tub` row (household step 4d): a tub that is this person's alone. It is in their own drawer, which goes from
// device to device of theirs by their own iCloud and to nobody else, and it is NEVER a today row: nothing of it is on the board that
// passes from phone to phone (`HouseholdFridgeWallTests`). The row's item is the dish's item.
//
// KEYS (frozen; they are inside rows):
//   owner   the cook, in hex: this person, or whoever cooked the dish they had a helping of
//   dish    the dish's body as it was read (`HouseholdDishBody`), with every key in it, also those this build doesn't know
//
// A key this build doesn't know stays in the object.

import FernletDomainModel
import Foundation

/// The body of a Mine tub: the JSON object as it was read, and what this build reads out of it.
nonisolated struct HouseholdMineTubBody: Equatable, Sendable {
    /// The largest body the drawer takes: a dish this large can't be kept as a Mine tub.
    static let maxBytes = HouseholdBounds.maxBodyBytes

    /// The object. A key this build does not know stays in it.
    private var raw: [String: JSONValue]

    /// The top-level keys (see the head of this file).
    private enum Key: String {
        case owner, dish
    }

    /// Makes one of a dish's body; `nil` for bytes that are no dish.
    init?(owner: HouseholdMemberID, dish bytes: Data) {
        guard let dish = try? HouseholdDishBody(decoding: bytes) else { return nil }
        raw = [Key.owner.rawValue: .string(owner.hex), Key.dish.rawValue: .object(dish.raw)]
    }

    /// Reads a row's body; `nil` for what is none.
    init?(decoding bytes: Data) {
        guard bytes.count <= Self.maxBytes, let object = try? JSONDecoder().decode([String: JSONValue].self, from: bytes),
              case .object? = object[Key.dish.rawValue], case .string? = object[Key.owner.rawValue] else { return nil }
        raw = object
    }

    /// The bytes of the body: sorted keys. `nil` when they are more than the drawer takes.
    func encoded() -> Data? {
        guard let bytes = try? HouseholdRecipeCoding.encoder().encode(raw), bytes.count <= Self.maxBytes else { return nil }
        return bytes
    }

    /// The cook, or `nil` for what is none.
    var owner: HouseholdMemberID? {
        guard case .string(let hex)? = raw[Key.owner.rawValue] else { return nil }
        return HouseholdHex.bytes(hex).flatMap { HouseholdMemberID($0) }
    }

    /// The dish's body as bytes, to be read as one on the board is; `nil` for what is none.
    var dish: Data? {
        guard case .object(let object)? = raw[Key.dish.rawValue] else { return nil }
        return try? HouseholdRecipeCoding.encoder().encode(object)
    }
}
