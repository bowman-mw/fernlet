// HouseholdUnitKeyRingTests.swift
// The household's keys (plan section 4, "The key"): numbered secrets with a certificate their maker
// signed, the newest number winning and then the larger id, and wraps that seal a key to one phone.

import CryptoKit
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdUnitKeyRingTests {
    private let household = HouseholdID(unchecked: HouseholdUnitBytes.run(0x10, 16))
    private let stamp = HouseholdUnitBytes.stamp(1_800_000_000_000)

    private func keyID(_ first: UInt8) -> HouseholdKeyID {
        HouseholdKeyID(unchecked: Data([first] + [UInt8](repeating: 0x33, count: 15)))
    }

    private func key(_ number: UInt32, id first: UInt8, by maker: HouseholdUnitPerson) throws -> HouseholdKey {
        try #require(try HouseholdUnitCertificate.key(number: number, id: keyID(first), household: household, maker: maker,
                                                      madeAt: stamp, secret: HouseholdUnitBytes.run(first, 32)))
    }

    // MARK: - Certificates

    @Test func aCertificateVerifiesAndSaysWhoMadeTheKeyAndWhen() throws {
        let maker = HouseholdUnitPerson()
        let key = try maker.makeKey(number: 4, household: household, madeAt: stamp)
        let certificate = try HouseholdKeyCertificate.decode(key.certificate.bytes)
        #expect(certificate == key.certificate)
        #expect(certificate.number == 4)
        #expect(certificate.household == household)
        #expect(certificate.makerMember == maker.member)
        #expect(certificate.maker == maker.device)
        #expect(certificate.madeAt == stamp)
        #expect(certificate.commitment == HouseholdKey.commitment(to: key.secret))
        #expect(certificate.signature.count == 64)
        #expect(certificate.ended == HouseholdRosterView.empty.endedDigest)
        // 1 layout, 4 number, 16 id, 16 household, 16 member, 32 maker, 20 stamp, 32 commitment,
        // 32 digest of who had gone, 2 + 64 signature.
        #expect(certificate.bytes.count == 1 + 4 + 16 + 16 + 16 + 32 + 20 + 32 + 32 + 2 + 64)
        #expect(key.secret.count == 32)
    }

    @Test func aCertificateRejectsAnyFlippedBit() throws {
        let maker = HouseholdUnitPerson()
        let bytes = try maker.makeKey(number: 1, household: household, madeAt: stamp).certificate.bytes
        var accepted: [String] = []
        for index in 0 ..< bytes.count {
            for bit in 0 ..< 8 {
                let changed = HouseholdUnitBytes.flipped(bytes, at: index, mask: 1 << UInt8(bit))
                if (try? HouseholdKeyCertificate.decode(changed)) != nil { accepted.append("\(index).\(bit)") }
            }
        }
        #expect(accepted.isEmpty, "a certificate changed at byte.bit \(accepted) still verified")
    }

    @Test func aCertificateCutShortOrRunOnIsRefused() throws {
        let bytes = try HouseholdUnitPerson().makeKey(number: 1, household: household, madeAt: stamp).certificate.bytes
        for count in stride(from: 0, to: bytes.count, by: 7) {
            #expect(throws: HouseholdDecodingError.self) { try HouseholdKeyCertificate.decode(Data(bytes.prefix(count))) }
        }
        #expect(throws: HouseholdDecodingError.trailingBytes) { try HouseholdKeyCertificate.decode(bytes + Data([0])) }
        var otherLayout = bytes
        otherLayout[otherLayout.startIndex] = 2
        #expect(throws: HouseholdDecodingError.unknownLayout) { try HouseholdKeyCertificate.decode(otherLayout) }
    }

    @Test func aCertificateSignedByAnotherPhoneThanItNamesIsRefused() throws {
        let maker = HouseholdUnitPerson()
        let other = HouseholdUnitPerson()
        let draft = HouseholdKeyDraft(number: 1, household: household, makerMember: maker.member, maker: maker.device,
                                      madeAt: stamp, ended: HouseholdRosterView.empty.endedDigest)
        #expect(throws: HouseholdDecodingError.malformed) { try draft.signed(with: try other.signature(over: draft.transcript)) }
        #expect(throws: HouseholdDecodingError.malformed) { try draft.signed(with: Data(count: 64)) }
        #expect(try draft.signed(with: try maker.signature(over: draft.transcript)).certificate.number == 1)
    }

    @Test func aKeyRejectsASecretThatIsNotTheCommittedOne() throws {
        let key = try HouseholdUnitPerson().makeKey(number: 1, household: household, madeAt: stamp)
        #expect(HouseholdKey(certificate: key.certificate, secret: key.secret) == key)
        var other = key.secret
        other[0] ^= 1
        #expect(HouseholdKey(certificate: key.certificate, secret: other) == nil)
        #expect(HouseholdKey(certificate: key.certificate, secret: Data(count: 32)) == nil)
        #expect(HouseholdKey(certificate: key.certificate, secret: Data(key.secret.prefix(31))) == nil)
        #expect(HouseholdKey(certificate: key.certificate, secret: key.secret + Data([0])) == nil)
        #expect(HouseholdKey(certificate: key.certificate, secret: Data()) == nil)
    }

    @Test func twoFreshKeysShareNeitherIdNorSecret() throws {
        let maker = HouseholdUnitPerson()
        let one = try maker.makeKey(number: 1, household: household, madeAt: stamp)
        let two = try maker.makeKey(number: 1, household: household, madeAt: stamp)
        #expect(one.certificate.id != two.certificate.id)
        #expect(one.secret != two.secret)
    }

    // MARK: - Which key is newer

    @Test func theHigherNumberIsNewerThenTheLargerId() throws {
        let maker = HouseholdUnitPerson()
        let lowNumberHighID = try key(1, id: 0xff, by: maker).certificate
        let highNumberLowID = try key(2, id: 0x00, by: maker).certificate
        #expect(highNumberLowID.isNewer(than: lowNumberHighID))
        #expect(!lowNumberHighID.isNewer(than: highNumberLowID))

        let small = try key(5, id: 0x01, by: maker).certificate
        let large = try key(5, id: 0x02, by: maker).certificate
        #expect(large.isNewer(than: small))
        #expect(!small.isNewer(than: large))
        #expect(!small.isNewer(than: small))
    }

    @Test func theRingPicksTheNewestKeyThatMayWrite() throws {
        let maker = HouseholdUnitPerson()
        var ring = HouseholdKeyRing()
        let keys = [try key(1, id: 0x09, by: maker), try key(3, id: 0x01, by: maker), try key(3, id: 0x02, by: maker),
                    try key(2, id: 0xff, by: maker)]
        for key in keys.shuffled() { #expect(ring.add(key) == true) }
        #expect(ring.nextNumber == 4)
        #expect(ring.newestKey { _ in true } == keys[2])
        #expect(ring.newestKey { $0.number < 3 } == keys[3])
        #expect(ring.newestKey { $0.id != keys[2].certificate.id } == keys[1])
        #expect(ring.newestKey { _ in false } == nil)
        #expect(HouseholdKeyRing().newestKey { _ in true } == nil)
        #expect(HouseholdKeyRing().nextNumber == 1)
    }

    // MARK: - The ring

    @Test func aRingRoundTripsThroughItsBytes() throws {
        let maker = HouseholdUnitPerson()
        var ring = HouseholdKeyRing()
        for (number, first) in [(UInt32(1), UInt8(0x40)), (2, 0x10), (3, 0x90)] {
            ring.add(try key(number, id: first, by: maker))
        }
        let encoded = ring.encoded()
        let decoded = try HouseholdKeyRing(decoding: encoded)
        #expect(decoded == ring)
        #expect(decoded.keys.count == 3)
        #expect(decoded.encoded() == encoded)
        // The same keys added in another order give the same bytes.
        var reversed = HouseholdKeyRing()
        for key in ring.keys.values.sorted(by: { $0.certificate.number > $1.certificate.number }) { reversed.add(key) }
        #expect(reversed.encoded() == encoded)

        let empty = HouseholdKeyRing()
        #expect(try HouseholdKeyRing(decoding: empty.encoded()) == empty)
        #expect(HouseholdUnitBytes.hex(empty.encoded()) == "010000")
    }

    @Test func aRingsBytesRejectAnyFlippedByte() throws {
        let maker = HouseholdUnitPerson()
        var ring = HouseholdKeyRing()
        ring.add(try key(1, id: 0x40, by: maker))
        ring.add(try key(2, id: 0x10, by: maker))
        let encoded = ring.encoded()
        var accepted: [Int] = []
        for index in 0 ..< encoded.count {
            let changed = HouseholdUnitBytes.flipped(encoded, at: index, mask: 0x04)
            if (try? HouseholdKeyRing(decoding: changed)) != nil { accepted.append(index) }
        }
        #expect(accepted.isEmpty, "a ring changed at byte \(accepted) was still read")
        #expect(throws: HouseholdDecodingError.self) { try HouseholdKeyRing(decoding: Data(encoded.dropLast())) }
        #expect(throws: HouseholdDecodingError.trailingBytes) { try HouseholdKeyRing(decoding: encoded + Data([0])) }
        #expect(throws: HouseholdDecodingError.truncated) { try HouseholdKeyRing(decoding: Data()) }
    }

    @Test func aRingThatClaimsMoreKeysThanTheBoundIsRefused() {
        var writer = HouseholdByteWriter()
        writer.appendByte(1)
        writer.appendUInt16(UInt16(HouseholdBounds.maxKeys + 1))
        #expect(throws: HouseholdDecodingError.overLimit) { try HouseholdKeyRing(decoding: writer.bytes) }
    }

    @Test func aFullRingDropsItsOldestUnusedKeyToMakeRoom() throws {
        let maker = HouseholdUnitPerson()
        var ring = HouseholdKeyRing()
        var made: [HouseholdKey] = []
        for number in 1 ... HouseholdBounds.maxKeys {
            let key = try maker.makeKey(number: UInt32(number), household: household, madeAt: stamp)
            made.append(key)
            #expect(ring.add(key) == true)
        }
        #expect(ring.keys.count == 256)

        // Every held key still seals something: nothing may be dropped, and the new key is refused.
        let refused = try maker.makeKey(number: 300, household: household, madeAt: stamp)
        #expect(ring.add(refused) == false)
        #expect(ring.add(refused, isInUse: { _ in true }) == false)
        #expect(ring.keys.count == 256)
        #expect(ring.keys[refused.certificate.id] == nil)

        // Keys 1 and 2 still seal rows on a shelf; 3 is the oldest that nothing needs.
        let inUse: Set<HouseholdKeyID> = [made[0].certificate.id, made[1].certificate.id]
        let newer = try maker.makeKey(number: 301, household: household, madeAt: stamp)
        #expect(ring.add(newer, isInUse: { inUse.contains($0) }) == true)
        #expect(ring.keys.count == 256)
        #expect(ring.keys[newer.certificate.id] == newer)
        #expect(ring.keys[made[0].certificate.id] != nil)
        #expect(ring.keys[made[1].certificate.id] != nil)
        #expect(ring.keys[made[2].certificate.id] == nil)
        #expect(ring.keys[made[3].certificate.id] != nil)
        #expect(ring.nextNumber == 302)
        #expect(try HouseholdKeyRing(decoding: ring.encoded()) == ring)
    }

    @Test func addingAKeyTwiceChangesNothing() throws {
        let maker = HouseholdUnitPerson()
        var ring = HouseholdKeyRing()
        let key = try key(1, id: 0x40, by: maker)
        #expect(ring.add(key) == true)
        #expect(ring.add(key) == false)
        #expect(ring.keys.count == 1)
        ring.forgetAll()
        #expect(ring.keys.isEmpty)
        #expect(ring.nextNumber == 1)
    }

    @Test func keyNumbersStopAtTheLargestNumberInsteadOfWrapping() throws {
        let maker = HouseholdUnitPerson()
        var ring = HouseholdKeyRing()
        ring.add(try key(UInt32.max - 1, id: 0x01, by: maker))
        #expect(ring.nextNumber == UInt32.max)
        ring.add(try key(UInt32.max, id: 0x02, by: maker))
        #expect(ring.nextNumber == UInt32.max)
        // At the largest number the larger id is still the newer key, so two phones still agree.
        ring.add(try key(UInt32.max, id: 0x03, by: maker))
        #expect(ring.newestKey { _ in true }?.certificate.id == keyID(0x03))
    }

    // MARK: - Wraps

    @Test func aWrapOpensForThePhoneItWasMadeFor() async throws {
        let maker = HouseholdUnitPerson()
        let recipient = HouseholdUnitPerson()
        let key = try maker.makeKey(number: 1, household: household, madeAt: stamp)
        let wrap = try HouseholdKeyWrap.make(key, for: recipient.keys)
        #expect(wrap.recipient == recipient.device)
        #expect(wrap.certificate == key.certificate)
        #expect(wrap.sealed.range(of: key.secret) == nil)
        let secret = try await recipient.identity.sharedSecret(withEphemeralPublicKey: wrap.ephemeral)
        #expect(try wrap.open(sharedSecret: secret, recipient: recipient.keys) == key)
    }

    @Test func aWrapDoesNotOpenForAnotherPhone() async throws {
        let maker = HouseholdUnitPerson()
        let recipient = HouseholdUnitPerson()
        let other = HouseholdUnitPerson()
        let key = try maker.makeKey(number: 1, household: household, madeAt: stamp)
        let wrap = try HouseholdKeyWrap.make(key, for: recipient.keys)
        let otherSecret = try await other.identity.sharedSecret(withEphemeralPublicKey: wrap.ephemeral)
        // Another phone, as itself.
        #expect(throws: HouseholdCryptoError.openFailed) { try wrap.open(sharedSecret: otherSecret, recipient: other.keys) }
        // Another phone's secret, claiming to be the phone the wrap is for.
        #expect(throws: HouseholdCryptoError.openFailed) { try wrap.open(sharedSecret: otherSecret, recipient: recipient.keys) }
        // The maker cannot open it either: the ephemeral private key is gone.
        let makerSecret = try await maker.identity.sharedSecret(withEphemeralPublicKey: wrap.ephemeral)
        #expect(throws: HouseholdCryptoError.openFailed) { try wrap.open(sharedSecret: makerSecret, recipient: recipient.keys) }
    }

    @Test func aWrapNeedsTheRightSharedSecretAndTheRightAgreementKey() async throws {
        let maker = HouseholdUnitPerson()
        let recipient = HouseholdUnitPerson()
        let key = try maker.makeKey(number: 1, household: household, madeAt: stamp)
        let wrap = try HouseholdKeyWrap.make(key, for: recipient.keys)
        let secret = try await recipient.identity.sharedSecret(withEphemeralPublicKey: wrap.ephemeral)
        // The right secret with another agreement key in the derivation.
        let mixed = try #require(HouseholdDeviceKeys(signing: recipient.device, agreement: HouseholdUnitPerson().keys.agreement))
        #expect(throws: HouseholdCryptoError.openFailed) { try wrap.open(sharedSecret: secret, recipient: mixed) }
        // A secret agreed with some other ephemeral key.
        let stray = Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation
        let wrongSecret = try await recipient.identity.sharedSecret(withEphemeralPublicKey: stray)
        #expect(throws: HouseholdCryptoError.openFailed) { try wrap.open(sharedSecret: wrongSecret, recipient: recipient.keys) }
    }

    @Test func aWrapRoundTripsAsARowBodyAndRejectsChangedBytes() async throws {
        let maker = HouseholdUnitPerson()
        let recipient = HouseholdUnitPerson()
        let key = try maker.makeKey(number: 1, household: household, madeAt: stamp)
        let wrap = try HouseholdKeyWrap.make(key, for: recipient.keys)
        let body = wrap.body
        #expect(try HouseholdKeyWrap.decode(body) == wrap)
        #expect(throws: HouseholdDecodingError.trailingBytes) { try HouseholdKeyWrap.decode(body + Data([0])) }
        #expect(throws: HouseholdDecodingError.self) { try HouseholdKeyWrap.decode(Data(body.dropLast())) }

        let secret = try await recipient.identity.sharedSecret(withEphemeralPublicKey: wrap.ephemeral)
        var stillOpens: [Int] = []
        for index in 0 ..< body.count {
            let changed = HouseholdUnitBytes.flipped(body, at: index)
            guard let decoded = try? HouseholdKeyWrap.decode(changed) else { continue }
            // What still parses must not open: the recipient, the ephemeral key and the sealed secret
            // are all bound.
            if (try? decoded.open(sharedSecret: secret, recipient: recipient.keys)) != nil { stillOpens.append(index) }
        }
        #expect(stillOpens.isEmpty, "a wrap changed at byte \(stillOpens) still opened")
    }

    @Test func aWrapCannotBeMovedUnderAnotherKeysCertificate() async throws {
        let maker = HouseholdUnitPerson()
        let recipient = HouseholdUnitPerson()
        let key = try maker.makeKey(number: 1, household: household, madeAt: stamp)
        let other = try maker.makeKey(number: 2, household: household, madeAt: stamp)
        let wrap = try HouseholdKeyWrap.make(key, for: recipient.keys)
        let moved = HouseholdKeyWrap(certificate: other.certificate, recipient: wrap.recipient, ephemeral: wrap.ephemeral,
                                     sealed: wrap.sealed)
        let secret = try await recipient.identity.sharedSecret(withEphemeralPublicKey: wrap.ephemeral)
        #expect(throws: HouseholdCryptoError.openFailed) { try moved.open(sharedSecret: secret, recipient: recipient.keys) }
    }

    @Test func aWrapsItemIsOnePerKeyAndReceivingPhone() throws {
        let maker = HouseholdUnitPerson()
        let one = HouseholdUnitPerson()
        let two = HouseholdUnitPerson()
        let key = try maker.makeKey(number: 1, household: household, madeAt: stamp)
        let other = try maker.makeKey(number: 2, household: household, madeAt: stamp)
        let first = try HouseholdKeyWrap.make(key, for: one.keys)
        let again = try HouseholdKeyWrap.make(key, for: one.keys)
        #expect(first.item == again.item)
        #expect(first.sealed != again.sealed)
        #expect(first.item == HouseholdKeyWrap.item(key: key.certificate.id, recipient: one.device))
        #expect(first.item != (try HouseholdKeyWrap.make(key, for: two.keys)).item)
        #expect(first.item != (try HouseholdKeyWrap.make(other, for: one.keys)).item)
    }

    @Test func aWrapForAKeyThatIsNotACurvePointIsRefused() throws {
        let key = try HouseholdUnitPerson().makeKey(number: 1, household: household, madeAt: stamp)
        // 32 zero bytes are the identity point: X25519 with it gives an all-zero secret, which CryptoKit refuses.
        let zero = try #require(HouseholdDeviceKeys(signing: Data(count: 32), agreement: Data(count: 32)))
        #expect(throws: HouseholdCryptoError.invalidKey) { try HouseholdKeyWrap.make(key, for: zero) }
    }
}
