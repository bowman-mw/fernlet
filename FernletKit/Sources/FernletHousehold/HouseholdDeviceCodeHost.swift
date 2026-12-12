// HouseholdDeviceCodeHost.swift
// FernletHousehold
//
// The side of the device that is in (plan section 18, "Adding one's own device by code"): it reads code 1,
// shows code 2 once it has read its own shelf in this opening and its roster rows are up there, reads
// code 3 and, after Face ID or the passcode (the app's), signs the `added` and shows code 4. From the
// device list it can also show the `again` code to a device of the person that is in and lost its keys.
//
// Code 2: head ‖ 32 ephemeral ‖ u32+n sealed (the add request ‖ 32 account digest ‖ u32+n display ‖
//         u64 time ‖ u16+n signature). The digest is this device's own (`HouseholdDeviceCode.requestDigest`),
//         never code 1's handed back.
// Code 4 and `again`: head ‖ 32 ephemeral ‖ u32+n sealed (16 household ‖ 32 name key ‖ u32+n ring ‖
//         u16 count ‖ count × u32+n roster rows ‖ u64 time ‖ 32 signing key of the device that is in ‖
//         u16+n signature over those fields and the recipient's signing key).

import CryptoKit
import FernletCrypto
import Foundation

/// The new device's offer, as the device that is in read it from code 1.
public nonisolated struct HouseholdDeviceOffer: Equatable, Sendable {
    /// The new device's keys.
    public let keys: HouseholdDeviceKeys
    /// What it says it is: the question names it ("Add this iPad as yours?").
    public let kind: HouseholdDeviceKind
    /// The run's random number.
    public let number: Data
    /// When the new device made the code, on its clock.
    public let madeAt: Date
    /// When this device read it, on its own clock: the run ends five minutes later here.
    public let readAt: Date

    /// Reads code 1. Checks its signature, that it is fresh, and that the new device is on this device's
    /// Apple Account (`account`: the record id Apple made for the person in this app). The digest is
    /// bound to the keys code 1 carries, so a photo of one gives no other keys a way past this check.
    public static func read(code1 code: Data, account: String, now: Date) throws(HouseholdDeviceCodeError) -> HouseholdDeviceOffer {
        var reader = HouseholdByteReader(code)
        let number = try HouseholdDeviceCode.readHead(code, expecting: .offer, into: &reader)
        let head = HouseholdDeviceCode.head(.offer, number: number)
        let parsed = try HouseholdDeviceCode.reading { () throws(HouseholdDecodingError) in
            let signing = try reader.readFixed(HouseholdDeviceKeys.keyByteCount)
            let agreement = try reader.readFixed(HouseholdDeviceKeys.keyByteCount)
            let madeAt = HouseholdDeviceCode.date(try reader.readUInt64())
            let digest = try reader.readFixed(SHA256.byteCount)
            let kind = HouseholdDeviceKind(byte: try reader.readByte())
            let signed = reader.consumed
            let signature = try reader.readFixed(Int(try reader.readUInt16()))
            try reader.finish()
            guard let keys = HouseholdDeviceKeys(signing: signing, agreement: agreement) else { throw .malformed }
            return (keys, madeAt, digest, kind, Data(code[code.startIndex + head.count ..< code.startIndex + signed]), signature)
        }
        let (keys, madeAt, digest, kind, fields, signature) = parsed
        guard HouseholdDeviceCode.verifies(signature, head: head, fields: fields, signer: keys.signing) else { throw .notGenuine }
        guard HouseholdDeviceCode.isFresh(madeAt, now: now) else { throw .expired }
        guard digest == HouseholdDeviceCode.offerDigest(number: number, account: account, keys: keys) else { throw .anotherAccount }
        return HouseholdDeviceOffer(keys: keys, kind: kind, number: number, madeAt: madeAt, readAt: now)
    }

    /// Whether the run is over on this device: five minutes after it read code 1.
    public func hasExpired(now: Date) -> Bool {
        now.timeIntervalSince(readAt) > HouseholdDeviceCode.lifeSeconds || now < readAt
    }
}

/// The side of the device that is in, between code 2 and code 4.
public nonisolated struct HouseholdOwnDeviceHostRun: Equatable, Sendable {
    /// What code 1 said.
    public let offer: HouseholdDeviceOffer
    /// The add request code 2 carried.
    public let request: HouseholdAddRequest
}

extension HouseholdSession {
    /// Code 2: the add request for the device code 1 offered, signed and sealed to it. Only while this
    /// device is in, has read its person's shelf whole and has its roster statements up there, and the
    /// person has a shelf (`HouseholdReplica.isReadyToAddOwnDevice`). `display` is what the new device's
    /// question shows (the household's and the person's names, as the app writes them). `account` is the
    /// record id of the account this device is signed in to, asked again now: code 2 carries this
    /// device's own digest of it. Each run is answered once: a code 1 of a run this device has answered
    /// is refused as ``HouseholdDeviceCodeError/anotherRun``. Only an answer counts: a code 2 refused
    /// (three devices in, say) leaves the run unanswered, so the same code 1 read again is asked again
    /// (second 2c review, finding 4). The run is held while code 2 is made, so two readings of one
    /// code 1 at once still make one code 2.
    public func ownDeviceCode2(for offer: HouseholdDeviceOffer, display: Data, account: String,
                               now: Date) async throws(HouseholdDeviceCodeError) -> (run: HouseholdOwnDeviceHostRun, code: Data) {
        guard mayRunNow else { throw .refused(.notIn) }
        guard !offer.hasExpired(now: now) else { throw .expired }
        guard replica.isReadyToAddOwnDevice else { throw .notReady }
        guard display.count <= HouseholdDeviceCode.maxDisplayBytes else { throw .refused(.tooLarge) }
        guard noteAnsweredRun(offer.number) else { throw .anotherRun }
        do throws(HouseholdDeviceCodeError) {
            return try await answer(offer, display: display, account: account, now: now)
        } catch {
            forgetAnsweredRun(offer.number)
            throw error
        }
    }

    /// Code 2 itself: the add request for `offer`, its digest, `display` and the time, signed and sealed to the
    /// new device.
    private func answer(_ offer: HouseholdDeviceOffer, display: Data, account: String,
                        now: Date) async throws(HouseholdDeviceCodeError) -> (run: HouseholdOwnDeviceHostRun, code: Data) {
        let request: HouseholdAddRequest
        do {
            request = try replica.makeAddRequest(member: replica.me, keys: offer.keys, access: nil, now: now)
        } catch {
            throw .refused(error)
        }
        var fields = HouseholdByteWriter()
        HouseholdDeviceCodeRequest.write(request, to: &fields)
        fields.appendFixed(HouseholdDeviceCode.requestDigest(number: offer.number, account: account, newDevice: offer.keys.signing))
        fields.appendData(display)
        fields.appendUInt64(HouseholdDeviceCode.milliseconds(now))
        let head = HouseholdDeviceCode.head(.request, number: offer.number)
        let code = try await sealedCode(head: head, fields: fields.bytes, signedAlso: Data(), step: .request, offer.number, to: offer.keys)
        keepWhatChanged()
        return (HouseholdOwnDeviceHostRun(offer: offer, request: request), code)
    }

    /// Code 4: reads code 3 (the new device's consent to exactly the request, with this run's number),
    /// signs the `added` statement, and hands over, sealed to the new device, the household id, the name
    /// key, the whole key ring and that statement. The app asks for Face ID or the passcode first.
    public func ownDeviceCode4(_ run: HouseholdOwnDeviceHostRun, code3 code: Data,
                               now: Date) async throws(HouseholdDeviceCodeError) -> Data {
        guard mayRunNow else { throw .refused(.notIn) }
        let consent = try HouseholdDeviceCodeConsent.read(code, run: run, now: now)
        let added: HouseholdAuthoredRow
        do {
            added = try await completeAdd(run.request, consent: consent)
        } catch let error as HouseholdEditError {
            throw .refused(error)
        } catch {
            throw .notGenuine
        }
        replica.noteAddedDeviceKind(run.offer.keys.signing, run.offer.kind)
        keepWhatChanged()
        let head = HouseholdDeviceCode.head(.keys, number: run.offer.number)
        let fields = HouseholdDeviceCodeKeys.fields(replica, rows: [added.bytes], now: now)
        return try await sealedCode(head: head, fields: fields, signedAlso: run.offer.keys.signing, step: .keys,
                                    run.offer.number, to: run.offer.keys)
    }

    /// The `again` code: the ring, the name key and the person's own `added` statements, sealed to a device
    /// of the person's that is in (as the roster has its keys) and has no keys here: Fernlet deleted and
    /// put back, or code 4 never scanned. No new statement, no key change, no line for anyone.
    public func ownDeviceCodeAgain(for signingKey: Data, now: Date) async throws(HouseholdDeviceCodeError) -> Data {
        guard mayRunNow else { throw .refused(.notIn) }
        guard replica.isReadyToAddOwnDevice else { throw .notReady }
        let open = replica.roster.openMemberships(of: replica.me)
        guard signingKey != replica.device.signing,
              let target = open.first(where: { $0.keys.signing == signingKey }) else { throw .refused(.notFound) }
        let rows = open.compactMap { replica.roster.statements[$0.addID]?.row.bytes }
        let number = HouseholdRandom.bytes(HouseholdDeviceCode.numberByteCount)
        let head = HouseholdDeviceCode.head(.again, number: number)
        let fields = HouseholdDeviceCodeKeys.fields(replica, rows: rows, now: now)
        return try await sealedCode(head: head, fields: fields, signedAlso: target.keys.signing, step: .again, number, to: target.keys)
    }

    /// Signs `fields` (and `signedAlso`, which is not carried) under the code purpose, and seals them with
    /// the signature to `recipient`.
    private func sealedCode(head: Data, fields: Data, signedAlso: Data, step: HouseholdDeviceCode.Step, _ number: Data,
                            to recipient: HouseholdDeviceKeys) async throws(HouseholdDeviceCodeError) -> Data {
        let signature: Data
        do {
            signature = try await codeIdentity.sign(HouseholdDeviceCode.transcript(head, fields + signedAlso),
                                                    purpose: FernletCryptoPurpose.Signature.householdDeviceCodeV1)
        } catch {
            throw .notGenuine
        }
        var plain = HouseholdByteWriter()
        plain.appendFixed(fields)
        plain.appendUInt16(UInt16(signature.count))
        plain.appendFixed(signature)
        let sealed: (ephemeral: Data, box: Data)
        do {
            sealed = try HouseholdDeviceCode.seal(plain.bytes, to: recipient, step: step, number: number)
        } catch {
            throw .notForThisDevice
        }
        var code = HouseholdByteWriter()
        code.appendFixed(head)
        code.appendFixed(sealed.ephemeral)
        code.appendData(sealed.box)
        return code.bytes
    }
}

extension HouseholdReplica {
    /// Whether this device may add a device of its person's by code now: it is in and running, it has
    /// read its person's shelf whole, every roster statement that counts is up there (the new device
    /// reads the roster from it), and the person has a shelf to be reached by (iCloud).
    public var isReadyToAddOwnDevice: Bool {
        guard status == .active, roster.view.isCurrent(device: device.signing, of: me), !ownShelfIsStale,
              shelves[me] == .readable, roster.view.access(for: me) != nil else { return false }
        let onShelf = holdings[me] ?? [:]
        let valid = roster.view.validStatements
        return rows.allSatisfy { name, row in
            guard row.header.kind.known == .roster, valid.contains(row.header.item) else { return true }
            return onShelf[name]?.digest == row.digest
        }
    }

    /// Remembers what a device this one added by code said it was. Only the person's devices that are in
    /// are remembered, so there are never more than three.
    mutating func noteAddedDeviceKind(_ signingKey: Data, _ kind: HouseholdDeviceKind) {
        addedDeviceKinds = addedDeviceKinds.filter { roster.view.isCurrent(device: $0.key, of: me) }
        addedDeviceKinds[signingKey] = kind
        isDirty = true
    }
}

/// An add request as code 2 carries it.
nonisolated enum HouseholdDeviceCodeRequest {
    static func write(_ request: HouseholdAddRequest, to writer: inout HouseholdByteWriter) {
        writer.appendFixed(request.household.bytes)
        writer.appendFixed(request.host)
        writer.appendFixed(request.member.bytes)
        writer.appendFixed(request.keys.signing)
        writer.appendFixed(request.keys.agreement)
        writer.appendData(request.access ?? Data())
        request.stamp.write(to: &writer)
        let after = request.after.prefix(HouseholdAddRequest.maxAfter)
        writer.appendByte(UInt8(after.count))
        for id in after {
            writer.appendFixed(id.bytes)
        }
    }

    static func read(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> HouseholdAddRequest {
        guard let household = HouseholdID(try reader.readFixed(HouseholdID.byteCount)) else { throw .malformed }
        let host = try reader.readFixed(HouseholdDeviceKeys.keyByteCount)
        guard let member = HouseholdMemberID(try reader.readFixed(HouseholdMemberID.byteCount)),
              let keys = HouseholdDeviceKeys(signing: try reader.readFixed(HouseholdDeviceKeys.keyByteCount),
                                             agreement: try reader.readFixed(HouseholdDeviceKeys.keyByteCount)) else {
            throw .malformed
        }
        let access = try reader.readData(limit: HouseholdBounds.maxAccessBytes)
        let stamp = try HouseholdStamp.read(from: &reader)
        let count = Int(try reader.readByte())
        guard count <= HouseholdAddRequest.maxAfter else { throw .overLimit }
        var after: [HouseholdItemID] = []
        // R2: bounded by maxAfter.
        for _ in 0 ..< count {
            guard let id = HouseholdItemID(try reader.readFixed(HouseholdItemID.byteCount)) else { throw .malformed }
            after.append(id)
        }
        return HouseholdAddRequest(household: household, host: host, member: member, keys: keys,
                                   access: access.isEmpty ? nil : access, stamp: stamp, after: after)
    }
}

/// Code 3 as the device that is in reads it.
nonisolated enum HouseholdDeviceCodeConsent {
    /// The new device's consent, once code 3 is this run's, signed by the new device, fresh, and a
    /// consent to exactly the run's request.
    static func read(_ code: Data, run: HouseholdOwnDeviceHostRun, now: Date) throws(HouseholdDeviceCodeError) -> Data {
        var reader = HouseholdByteReader(code)
        guard try HouseholdDeviceCode.readHead(code, expecting: .consent, into: &reader) == run.offer.number else {
            throw .anotherRun
        }
        let head = HouseholdDeviceCode.head(.consent, number: run.offer.number)
        let parsed = try HouseholdDeviceCode.reading { () throws(HouseholdDecodingError) in
            let consent = try reader.readFixed(Int(try reader.readUInt16()))
            let madeAt = HouseholdDeviceCode.date(try reader.readUInt64())
            let signed = reader.consumed
            let signature = try reader.readFixed(Int(try reader.readUInt16()))
            try reader.finish()
            return (consent, madeAt, Data(code[code.startIndex + head.count ..< code.startIndex + signed]), signature)
        }
        let (consent, madeAt, fields, signature) = parsed
        let signer = run.offer.keys.signing
        guard HouseholdDeviceCode.verifies(signature, head: head, fields: fields, signer: signer) else { throw .notGenuine }
        guard !run.offer.hasExpired(now: now), HouseholdDeviceCode.isFresh(madeAt, now: now) else { throw .expired }
        guard HouseholdSignature.isValid(consent, over: run.request.consentTranscript, by: signer,
                                         purpose: FernletCryptoPurpose.Signature.householdRosterV1) else { throw .notGenuine }
        return consent
    }
}

/// What code 4 and the `again` code hand over, inside the seal.
nonisolated struct HouseholdDeviceCodeKeys {
    /// The most roster rows one code carries: the new `added`, or the person's own (three at most).
    static let maxRows = 2 * HouseholdBounds.maxDevicesPerMember

    let household: HouseholdID
    let nameKey: Data
    let ring: Data
    let rows: [Data]
    let madeAt: Date
    let host: Data
    /// The rows that are roster statements of this household.
    let statements: [HouseholdStatement]

    /// The fields a device that is in hands over: everything but the signature.
    static func fields(_ replica: HouseholdReplica, rows: [Data], now: Date) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendFixed(replica.household.bytes)
        writer.appendFixed(replica.namer.nameKey)
        writer.appendData(replica.ring.encoded())
        let carried = rows.prefix(maxRows)
        writer.appendUInt16(UInt16(carried.count))
        for row in carried {
            writer.appendData(row)
        }
        writer.appendUInt64(HouseholdDeviceCode.milliseconds(now))
        writer.appendFixed(replica.device.signing)
        return writer.bytes
    }

    /// Reads what was handed over and checks the signature of the device that handed it over, over the
    /// fields and `recipient`'s signing key.
    static func read(_ plain: Data, head: Data, recipient: HouseholdDeviceKeys) throws(HouseholdDeviceCodeError) -> HouseholdDeviceCodeKeys {
        var reader = HouseholdByteReader(plain)
        let parsed = try HouseholdDeviceCode.reading { () throws(HouseholdDecodingError) in
            guard let household = HouseholdID(try reader.readFixed(HouseholdID.byteCount)) else { throw .malformed }
            let nameKey = try reader.readFixed(HouseholdRecordNamer.keyByteCount)
            let ring = try reader.readData(limit: HouseholdDeviceCode.maxCodeBytes)
            let count = Int(try reader.readUInt16())
            guard count <= maxRows else { throw .overLimit }
            var rows: [Data] = []
            // R2: bounded by maxRows.
            for _ in 0 ..< count {
                rows.append(try reader.readData(limit: HouseholdBounds.maxPayloadBytes))
            }
            let madeAt = HouseholdDeviceCode.date(try reader.readUInt64())
            let host = try reader.readFixed(HouseholdDeviceKeys.keyByteCount)
            let signed = reader.consumed
            let signature = try reader.readFixed(Int(try reader.readUInt16()))
            try reader.finish()
            return (household, nameKey, ring, rows, madeAt, host, Data(plain.prefix(signed)), signature)
        }
        let (household, nameKey, ring, rows, madeAt, host, fields, signature) = parsed
        guard HouseholdDeviceCode.verifies(signature, head: head, fields: fields + recipient.signing, signer: host) else {
            throw .notGenuine
        }
        let statements = rows.compactMap { bytes -> HouseholdStatement? in
            guard case .authored(let row) = try? HouseholdLastingRow.decode(bytes), row.header.household == household else { return nil }
            return HouseholdStatement(row: row)
        }
        return HouseholdDeviceCodeKeys(household: household, nameKey: nameKey, ring: ring, rows: rows, madeAt: madeAt,
                                       host: host, statements: statements)
    }

    /// The receiving device's replica: the ring and the name key, the statements handed over, and the
    /// person's own shelf to be read whole before anything is arranged.
    func replica(me: HouseholdMemberID, device: HouseholdDeviceKeys, now: Date) throws(HouseholdDeviceCodeError) -> HouseholdReplica {
        let handover = HouseholdHandover(household: household, nameKey: nameKey, ring: ring, rows: statements.map(\.row.bytes))
        let replica: HouseholdReplica
        do {
            replica = try HouseholdReplica(joining: handover, me: me, device: device, now: now)
        } catch {
            throw .malformed
        }
        guard !replica.ring.keys.isEmpty else { throw .malformed }
        return replica
    }
}
