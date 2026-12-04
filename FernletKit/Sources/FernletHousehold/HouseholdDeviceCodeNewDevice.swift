// HouseholdDeviceCodeNewDevice.swift
// FernletHousehold
//
// The new device's side of adding one's own device by code (plan section 18): it shows code 1, reads
// code 2 and asks its person, shows code 3, and reads code 4, which makes its replica. A device of the
// person that is already in and lost its keys (Fernlet deleted and put back, or code 4 never scanned)
// reads the `again` code instead, which carries no new statement.
//
// Code 1: head ‖ 32 signing ‖ 32 agreement ‖ u64 time ‖ 32 account digest (`HouseholdDeviceCode.offerDigest`,
//         bound to the two keys) ‖ u8 kind ‖ u16+n signature.
// Code 3: head ‖ u16+n consent ‖ u64 time ‖ u16+n signature.

import CryptoKit
import FernletCrypto
import Foundation

/// What the new device asks its person after reading code 2 ("Join Maple Street on this iPad? You'll be
/// here as Mike").
public nonisolated struct HouseholdDeviceCodeAsk: Equatable, Sendable {
    /// The household it would join.
    public let household: HouseholdID
    /// The person it would join as.
    public let member: HouseholdMemberID
    /// What the device that is in wrote for the question (the household's and the person's names, as
    /// the app writes them). At most ``HouseholdDeviceCode/maxDisplayBytes``.
    public let display: Data
}

/// The new device's side of one run of the codes.
public nonisolated struct HouseholdNewDeviceRun: Sendable {
    /// This device's keys.
    public let keys: HouseholdDeviceKeys
    /// What this device says it is.
    public let kind: HouseholdDeviceKind
    /// The run's random number.
    public let number: Data
    /// When the run began, on this device's clock: it ends five minutes later.
    public let startedAt: Date
    /// The add request read from code 2, once it has been.
    public private(set) var request: HouseholdAddRequest?
    /// What code 2 asked, once it has been read.
    public private(set) var ask: HouseholdDeviceCodeAsk?

    /// Begins a run and makes code 1. Refused while this device is in a household, or joining one
    /// (`current` is what it holds, if anything). `account` is the record id Apple made for the person
    /// in this app, as the carrier reads it.
    public static func begin(identity: any HouseholdDeviceIdentity, kind: HouseholdDeviceKind, account: String,
                             current: HouseholdReplica?, now: Date) async throws(HouseholdDeviceCodeError) -> (run: HouseholdNewDeviceRun, code: Data) {
        if let current, !current.isOutOfItsHousehold { throw .alreadyInAHousehold }
        let number = HouseholdRandom.bytes(HouseholdDeviceCode.numberByteCount)
        let run = HouseholdNewDeviceRun(keys: identity.keys, kind: kind, number: number, startedAt: now)
        var fields = HouseholdByteWriter()
        fields.appendFixed(run.keys.signing)
        fields.appendFixed(run.keys.agreement)
        fields.appendUInt64(HouseholdDeviceCode.milliseconds(now))
        fields.appendFixed(HouseholdDeviceCode.offerDigest(number: number, account: account, keys: run.keys))
        fields.appendByte(kind.rawValue)
        let head = HouseholdDeviceCode.head(.offer, number: number)
        let signature = try await sign(HouseholdDeviceCode.transcript(head, fields.bytes), identity: identity)
        var code = HouseholdByteWriter()
        code.appendFixed(head + fields.bytes)
        code.appendUInt16(UInt16(signature.count))
        code.appendFixed(signature)
        return (run, code.bytes)
    }

    private init(keys: HouseholdDeviceKeys, kind: HouseholdDeviceKind, number: Data, startedAt: Date) {
        self.keys = keys
        self.kind = kind
        self.number = number
        self.startedAt = startedAt
    }

    /// Whether the run is over: five minutes after it began, on this device's clock.
    public func hasExpired(now: Date) -> Bool {
        now.timeIntervalSince(startedAt) > HouseholdDeviceCode.lifeSeconds || now < startedAt
    }

    // MARK: - Code 2

    /// Reads code 2: the add request the device that is in made for this device, sealed to it. Checks
    /// that it is this run's, that both devices are on one account (`account` is this device's own, asked
    /// again now: code 2 carries the other device's digest of its own account, which this one works out
    /// again from `account`), that it is for this device's keys, and that its signature is the requesting
    /// device's. Returns what to ask the person.
    public mutating func read(code2 code: Data, identity: any HouseholdDeviceIdentity, account: String,
                              now: Date) async throws(HouseholdDeviceCodeError) -> HouseholdDeviceCodeAsk {
        guard !hasExpired(now: now) else { throw .expired }
        let plain = try await openSealed(code, step: .request, identity: identity)
        var reader = HouseholdByteReader(plain)
        let parsed = try HouseholdDeviceCode.reading { () throws(HouseholdDecodingError) in
            let request = try HouseholdDeviceCodeRequest.read(&reader)
            let digest = try reader.readFixed(SHA256.byteCount)
            let display = try reader.readData(limit: HouseholdDeviceCode.maxDisplayBytes)
            let madeAt = HouseholdDeviceCode.date(try reader.readUInt64())
            let signed = reader.consumed
            let signature = try reader.readFixed(Int(try reader.readUInt16()))
            try reader.finish()
            return (request, digest, display, madeAt, Data(plain.prefix(signed)), signature)
        }
        let (request, digest, display, madeAt, fields, signature) = parsed
        let head = HouseholdDeviceCode.head(.request, number: number)
        guard HouseholdDeviceCode.verifies(signature, head: head, fields: fields, signer: request.host) else { throw .notGenuine }
        guard request.keys == keys else { throw .notGenuine }
        guard digest == HouseholdDeviceCode.requestDigest(number: number, account: account, newDevice: keys.signing) else {
            throw .anotherAccount
        }
        guard HouseholdDeviceCode.isFresh(madeAt, now: now) else { throw .expired }
        let ask = HouseholdDeviceCodeAsk(household: request.household, member: request.member, display: display)
        self.request = request
        self.ask = ask
        return ask
    }

    // MARK: - Code 3

    /// Code 3: this device's consent to exactly the request code 2 carried, with the run's number. Made
    /// after the person's yes.
    public func consent(identity: any HouseholdDeviceIdentity, now: Date) async throws(HouseholdDeviceCodeError) -> Data {
        guard let request else { throw .notThisStep }
        guard !hasExpired(now: now) else { throw .expired }
        let consent: Data
        do {
            consent = try await identity.consent(to: request)
        } catch {
            throw .notGenuine
        }
        var fields = HouseholdByteWriter()
        fields.appendUInt16(UInt16(consent.count))
        fields.appendFixed(consent)
        fields.appendUInt64(HouseholdDeviceCode.milliseconds(now))
        let head = HouseholdDeviceCode.head(.consent, number: number)
        let signature = try await Self.sign(HouseholdDeviceCode.transcript(head, fields.bytes), identity: identity)
        var code = HouseholdByteWriter()
        code.appendFixed(head + fields.bytes)
        code.appendUInt16(UInt16(signature.count))
        code.appendFixed(signature)
        return code.bytes
    }

    // MARK: - Code 4

    /// Reads code 4 and makes this device's replica: the household id, the name key, the whole key ring
    /// and the signed `added` statement for exactly the request it consented to. The roster, the wraps
    /// and every row then come from the person's own shelf, which this device reads whole first.
    public func read(code4 code: Data, identity: any HouseholdDeviceIdentity,
                     now: Date) async throws(HouseholdDeviceCodeError) -> HouseholdReplica {
        guard let request else { throw .notThisStep }
        guard !hasExpired(now: now) else { throw .expired }
        let plain = try await openSealed(code, step: .keys, identity: identity)
        let keysHandedOver = try HouseholdDeviceCodeKeys.read(plain, head: HouseholdDeviceCode.head(.keys, number: number),
                                                               recipient: keys)
        guard keysHandedOver.host == request.host, keysHandedOver.household == request.household else { throw .notGenuine }
        guard HouseholdDeviceCode.isFresh(keysHandedOver.madeAt, now: now) else { throw .expired }
        let agreed = keysHandedOver.statements.contains { statement in
            guard case .added(let member, let added, let access, let after) = statement.content else { return false }
            return statement.signer == request.host && statement.stamp == request.stamp && member == request.member
                && added == keys && access == request.access && after == request.after
        }
        guard agreed else { throw .notGenuine }
        return try keysHandedOver.replica(me: request.member, device: keys, now: now)
    }

    /// Reads the `again` code that a device of this person that is in shows to this one, which is also
    /// in and lost its keys (Fernlet deleted and put back) or never scanned code 4: the ring, the name
    /// key and the person's own `added` statements, among them this device's own, and no new statement.
    /// No run: the code is sealed to this device's keys as the roster has them.
    public static func read(againCode code: Data, identity: any HouseholdDeviceIdentity,
                            now: Date) async throws(HouseholdDeviceCodeError) -> HouseholdReplica {
        var reader = HouseholdByteReader(code)
        let number = try HouseholdDeviceCode.readHead(code, expecting: .again, into: &reader)
        let run = HouseholdNewDeviceRun(keys: identity.keys, kind: .unknown, number: number, startedAt: now)
        let plain = try await run.openSealed(code, step: .again, identity: identity)
        let handedOver = try HouseholdDeviceCodeKeys.read(plain, head: HouseholdDeviceCode.head(.again, number: number),
                                                           recipient: identity.keys)
        guard HouseholdDeviceCode.isFresh(handedOver.madeAt, now: now) else { throw .expired }
        let own = handedOver.statements.first { statement in
            guard case .added(_, let added, _, _) = statement.content else { return false }
            return added == identity.keys
        }
        guard let own, let member = own.addition?.member else { throw .notGenuine }
        return try handedOver.replica(me: member, device: identity.keys, now: now)
    }

    // MARK: - Helpers

    /// Opens a sealed code of this run with this device's identity.
    private func openSealed(_ code: Data, step: HouseholdDeviceCode.Step,
                            identity: any HouseholdDeviceIdentity) async throws(HouseholdDeviceCodeError) -> Data {
        var reader = HouseholdByteReader(code)
        guard try HouseholdDeviceCode.readHead(code, expecting: step, into: &reader) == number else { throw .anotherRun }
        let (ephemeral, box) = try HouseholdDeviceCode.reading { () throws(HouseholdDecodingError) in
            let ephemeral = try reader.readFixed(HouseholdDeviceKeys.keyByteCount)
            let box = try reader.readData(limit: HouseholdDeviceCode.maxCodeBytes)
            try reader.finish()
            return (ephemeral, box)
        }
        let secret: SharedSecret
        do {
            secret = try await identity.sharedSecret(withEphemeralPublicKey: ephemeral)
        } catch {
            throw .notForThisDevice
        }
        return try HouseholdDeviceCode.open(box, secret: secret, step: step, number: number, ephemeral: ephemeral, recipient: keys)
    }

    private static func sign(_ transcript: Data, identity: any HouseholdDeviceIdentity) async throws(HouseholdDeviceCodeError) -> Data {
        do {
            return try await identity.sign(transcript, purpose: FernletCryptoPurpose.Signature.householdDeviceCodeV1)
        } catch {
            throw .notGenuine
        }
    }
}

extension HouseholdReplica {
    /// Whether this replica's device is out of its household for good: it left or was taken out, and
    /// its day of reading on has passed. Such a device may begin a run of the codes for another one.
    var isOutOfItsHousehold: Bool {
        switch status {
        case .left: return true
        case .takenOut: return ring.keys.isEmpty
        case .active, .ownShelfGone, .suspended, .askingToLeave, .leaving: return false
        }
    }
}
