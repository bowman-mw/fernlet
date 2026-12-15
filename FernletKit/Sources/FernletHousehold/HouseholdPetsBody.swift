// HouseholdPetsBody.swift
// FernletHousehold
//
// The body of a pet's row (household step 4b): one joint `pet` row for each pet, one JSON object kept as it was read, so that a
// key a later Fernlet added is carried through a change of look made here. The newest change of a pet wins whole.
//
// KEYS (frozen; they are inside rows):
//   v       the body's version, 1. A later one is a newer Fernlet's: kept, passed on, not shown, never written over
//   name    the name the household gave it, 1 to 30 characters once trimmed
//   kind    dog | cat | rabbit | bird (`HouseholdPetKind`). One this build doesn't know is a newer Fernlet's
//   coat    a `HouseholdPetCoat` token. One this build doesn't know is a newer Fernlet's; one not of the kind reads as its first
//   main    the coat's main colour, 0 to 5
//   second  the coat's second colour, 0 to 5
//   ears    pointy | floppy; absent for a bird
//   eyes    the eyes' colour, 0 to 4
//   collar  0 (none) to 5
//   size    small | medium | large. One this build doesn't know is a newer Fernlet's
//
// NOT CARRIED, because nothing knows it: who added the pet or changed it, and when. A joint row has no author.

import FernletDomainModel
import Foundation

/// The body of a pet's row: the JSON object as it was read, and what this build reads out of it.
nonisolated struct HouseholdPetBody: Equatable, Sendable {
    /// The longest body that is read: a name, tokens and numbers.
    static let maxBytes = 4 * 1024
    /// The version this build writes and shows.
    static let version: Int64 = 1

    /// The keys (see the head of this file).
    enum Key: String, CaseIterable {
        case v, name, kind, coat, main, second, ears, eyes, collar, size
    }

    /// What a body says, as this build reads it.
    enum Reading: Equatable, Sendable {
        /// A pet, in this build's version, its look normalized.
        case pet(HouseholdPetLook)
        /// A newer Fernlet's: a later version, or a token this build doesn't know. Kept, not shown, never written over.
        case newer
        /// Nothing a Fernlet writes: a missing key, a name of nothing. Not shown.
        case none
    }

    /// The object. A key this build does not know stays in it.
    private(set) var raw: [String: JSONValue]

    /// A new body saying `look`.
    init(_ look: HouseholdPetLook) {
        raw = [Key.v.rawValue: .integer(Self.version)]
        set(look)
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
        guard let kind = token(.kind), let coat = token(.coat), let size = token(.size) else { return .none }
        guard let petKind = HouseholdPetKind(rawValue: kind), let petCoat = HouseholdPetCoat(rawValue: coat),
              let petSize = HouseholdPetSize(rawValue: size) else { return .newer }
        var ears: HouseholdPetEars?
        if let token = token(.ears) {
            guard let known = HouseholdPetEars(rawValue: token) else { return .newer }
            ears = known
        }
        guard case .string(let name)? = raw[Key.name.rawValue], let main = number(.main), let second = number(.second),
              let eyes = number(.eyes), let collar = number(.collar) else { return .none }
        let look = HouseholdPetLook(name: name, kind: petKind, coat: petCoat, main: main, second: second, ears: ears, eyes: eyes,
                                    collar: collar, size: petSize).normalized
        return look.name.isEmpty ? .none : .pet(look)
    }

    /// Says `look`, normalized: the other keys stay as they are, and a bird's body has no ears.
    mutating func set(_ look: HouseholdPetLook) {
        let look = look.normalized
        raw[Key.name.rawValue] = .string(look.name)
        raw[Key.kind.rawValue] = .string(look.kind.rawValue)
        raw[Key.coat.rawValue] = .string(look.coat.rawValue)
        raw[Key.main.rawValue] = .integer(Int64(look.main))
        raw[Key.second.rawValue] = .integer(Int64(look.second))
        raw[Key.ears.rawValue] = look.ears.map { .string($0.rawValue) }
        raw[Key.eyes.rawValue] = .integer(Int64(look.eyes))
        raw[Key.collar.rawValue] = .integer(Int64(look.collar))
        raw[Key.size.rawValue] = .string(look.size.rawValue)
    }

    /// The bytes of the body: sorted keys, so that the same body is the same bytes. `nil` when they are too many to be read.
    func encoded() -> Data? {
        guard let bytes = try? HouseholdRecipeCoding.encoder().encode(raw), bytes.count <= Self.maxBytes else { return nil }
        return bytes
    }

    private func token(_ key: Key) -> String? {
        guard case .string(let token)? = raw[key.rawValue] else { return nil }
        return token
    }

    /// A small whole number under `key`; out of its range it is brought into it by ``HouseholdPetLook/normalized``.
    private func number(_ key: Key) -> Int? {
        guard case .integer(let value)? = raw[key.rawValue] else { return nil }
        return Int(clamping: max(-1, min(value, 1_000)))
    }
}
