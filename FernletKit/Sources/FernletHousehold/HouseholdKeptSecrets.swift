// HouseholdKeptSecrets.swift
// FernletHousehold
//
// Keys without a store (household step 2c; plan section 18, "Reinstalled Fernlet keeps its identity").
// Fernlet deleted and put back is the same device, still in, with an empty store: its identity and the
// household's secrets are in the keychain, which outlives the app, and its store and the carrier's
// file went with it. With the secrets it needs no statement, no key change and no line for anyone: it
// begins again as a newcomer does, from the person's own shelf, read whole before anything is arranged,
// and the roster there says it is in. Without them, the device that is in shows it the `again` code.
//
// The keychain item holds the name key, the key ring and (from step 2c) the household, the person and
// the signing key of the device it belongs to: secrets are only ever begun again from on that device.

import Foundation

/// The household's secrets as the keychain kept them, read without the rest of the store.
public nonisolated struct HouseholdKeptSecrets: Equatable, Sendable {
    /// The household.
    public let household: HouseholdID
    /// The person this device is.
    public let member: HouseholdMemberID
    /// The signing key of the device whose secrets they are.
    public let device: Data
    /// The key that names records.
    let nameKey: Data
    /// The key ring, as ``HouseholdKeyRing/encoded()`` writes it.
    let ring: Data

    /// Reads the keychain item's bytes, or returns `nil` when they are not the household's secrets or
    /// were written before step 2c (they do not say whose they are).
    public init?(_ secrets: Data) {
        var reader = HouseholdByteReader(secrets)
        guard let nameKey = try? reader.readFixed(HouseholdRecordNamer.keyByteCount),
              let ring = try? reader.readData(limit: HouseholdBounds.maxPayloadBytes),
              let household = (try? reader.readFixed(HouseholdID.byteCount)).flatMap(HouseholdID.init),
              let member = (try? reader.readFixed(HouseholdMemberID.byteCount)).flatMap(HouseholdMemberID.init),
              let device = try? reader.readFixed(HouseholdDeviceKeys.keyByteCount),
              (try? reader.finish()) != nil else { return nil }
        self.household = household
        self.member = member
        self.device = device
        self.nameKey = nameKey
        self.ring = ring
    }
}

extension HouseholdReplica {
    /// A device's replica made again from the secrets its keychain kept: the ring and the name key and
    /// nothing else. Like a newcomer's, it reads its person's shelf whole before it arranges anything,
    /// and asks every shelf for everything; the roster on the shelf says it is in. Only on the device
    /// they belong to: secrets kept for another signing key (another identity in the keychain) are
    /// refused as ``HouseholdDecodingError/malformed``.
    public init(beginningAgainFrom kept: HouseholdKeptSecrets, device: HouseholdDeviceKeys,
                now: Date) throws(HouseholdDecodingError) {
        guard kept.device == device.signing else { throw .malformed }
        let handover = HouseholdHandover(household: kept.household, nameKey: kept.nameKey, ring: kept.ring, rows: [])
        try self.init(joining: handover, me: kept.member, device: device, now: now)
        guard !ring.keys.isEmpty else { throw .malformed }
    }
}
