// HouseholdCatchUpTagsTests.swift
// The codes a household's devices find each other by (step 3a): that they name one device, in one direction, for
// one quarter of an hour, and that there are always 24 of them.

import CryptoKit
import FernletConnections
import FernletCrypto
import Foundation
import Testing
@testable import FernletHousehold
@testable import FernletSocial
@testable import ProximityKit

@MainActor
@Suite(.serialized)
struct HouseholdCatchUpTagsTests {
    private let household = HouseholdID.random()
    private let epoch: UInt64 = 2_000_000

    private func phone() throws -> CatchUpPhone { try CatchUpPhone("x", on: CatchUpAir()) }

    /// Somebody's device, of which only the public keys matter.
    private func stranger() throws -> HouseholdDeviceKeys {
        try #require(HouseholdDeviceKeys(signing: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation,
                                         agreement: Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation))
    }

    private func tags(_ phone: CatchUpPhone, _ partners: [HouseholdDeviceKeys], _ epoch: UInt64? = nil,
                      in household: HouseholdID? = nil) -> HouseholdCatchUpTags {
        HouseholdCatchUpTags(identity: phone.identity, household: household ?? self.household, me: phone.keys.signing,
                             partners: partners, epoch: epoch ?? self.epoch)
    }

    /// Whatever the household's size, 24 codes are on the air, and ProximityKit's record carries every one.
    @Test(arguments: [0, 1, 2, 7, 23, 24, 30])
    func thereAreAlwaysTwentyFour(count: Int) throws {
        let me = try phone()
        defer { me.forget() }
        let partners = try (0 ..< count).map { _ in try stranger() }
        let tags = tags(me, partners)
        #expect(HouseholdCatchUpTags.advertisedCount == 24)
        #expect(tags.advertised.count == 24)
        #expect(tags.advertised.allSatisfy { $0.count == 12 && Data(base64Encoded: $0)?.count == 8 })
        #expect(tags.own.count == min(count, 24) && Set(tags.own.values).isSubset(of: tags.advertised))
        #expect(tags.expected.count == min(count, 24) * 3)
        #expect(PresenceAdvertisement.tags(from: ProximityPresenceSession.advertisedFields(for: tags.advertised)) == tags.advertised)
    }

    /// A home of two: each finds the other by what it advertises, and neither takes the other for its own echo.
    @Test func aHomeOfTwoDevicesFindsItself() throws {
        let (a, b) = (try phone(), try phone())
        defer { a.forget(); b.forget() }
        let ofA = tags(a, [b.keys]), ofB = tags(b, [a.keys])
        #expect(ofA.match(ofB.advertised) == .init(device: b.keys.signing, epoch: epoch))
        #expect(ofB.match(ofA.advertised) == .init(device: a.keys.signing, epoch: epoch))
        #expect(ofA.advertised.isDisjoint(with: ofB.advertised), "each direction has a code of its own")
        #expect(ofA.own[b.keys.signing] != ofB.own[a.keys.signing])
    }

    /// One's own record, of this epoch or the last, names nobody.
    @Test func anEchoNamesNobody() throws {
        let (a, b) = (try phone(), try phone())
        defer { a.forget(); b.forget() }
        let now = tags(a, [b.keys])
        for one in [epoch - 1, epoch, epoch + 1] { #expect(now.match(tags(a, [b.keys], one).advertised) == nil) }
    }

    /// Clocks one epoch apart still find each other, two apart do not.
    @Test func theEpochsOnEitherSideCount() throws {
        let (a, b) = (try phone(), try phone())
        defer { a.forget(); b.forget() }
        let now = tags(a, [b.keys])
        for one in [epoch - 1, epoch, epoch + 1] {
            #expect(now.match(tags(b, [a.keys], one).advertised) == .init(device: b.keys.signing, epoch: one))
        }
        for one in [epoch - 2, epoch + 2] { #expect(now.match(tags(b, [a.keys], one).advertised) == nil) }
    }

    /// Nobody else is recognised: not a device nobody named, not the same two in another household.
    @Test func nobodyElseIsRecognised() throws {
        let (a, b, c) = (try phone(), try phone(), try phone())
        defer { a.forget(); b.forget(); c.forget() }
        let now = tags(a, [b.keys])
        #expect(now.match(tags(c, [a.keys, b.keys]).advertised) == nil, "a device this one does not look for")
        #expect(now.match(tags(b, [a.keys], in: .random()).advertised) == nil, "another household of the same two")
        #expect(now.match([]) == nil)
        #expect(now.match(["", "nonsense"]) == nil)
    }

    /// A record with the codes of two devices is put together from what somebody heard. One with two of one
    /// device's is that device, by the newer.
    @Test func codesOfTwoDevicesNameNobody() throws {
        let (a, b, c) = (try phone(), try phone(), try phone())
        defer { a.forget(); b.forget(); c.forget() }
        let now = tags(a, [b.keys, c.keys])
        let ofB = tags(b, [a.keys]).advertised, ofC = tags(c, [a.keys]).advertised
        #expect(now.match(ofB)?.device == b.keys.signing && now.match(ofC)?.device == c.keys.signing)
        #expect(now.match(ofB.union(ofC)) == nil)
        #expect(now.match(ofB.union(tags(b, [a.keys], epoch + 1).advertised)) == .init(device: b.keys.signing, epoch: epoch + 1))
    }

    /// Seven people with three devices each, and one's own other two: 23, every one with a code, one place over.
    @Test func twentyThreePartnersAllHaveACode() throws {
        let me = try phone(), last = try phone()
        defer { me.forget(); last.forget() }
        let others = try (0 ..< 22).map { _ in try stranger() } + [last.keys]
        let tags = tags(me, others)
        #expect(tags.own.count == 23 && tags.advertised.subtracting(tags.own.values).count == 1)
        #expect(self.tags(last, [me.keys]).match(tags.advertised)?.device == me.keys.signing)
    }

    /// Every code changes with the epoch, those for nobody too. Within one they stay, so that somebody who listens
    /// twice cannot tell which are for nobody: a partner more changes exactly one place.
    @Test func theCodesForNobodyCannotBeToldApart() throws {
        let me = try phone()
        defer { me.forget() }
        let partners = try (0 ..< 3).map { _ in try stranger() }
        let first = tags(me, partners)
        #expect(tags(me, partners) == first, "worked out again, after a new start too, they are the same")
        #expect(tags(me, partners, epoch + 1).advertised.isDisjoint(with: first.advertised))
        let oneMore = tags(me, partners + [try stranger()])
        #expect(oneMore.advertised.subtracting(first.advertised).count == 1)
        #expect(first.advertised.subtracting(oneMore.advertised).count == 1)
        #expect(tags(me, []).advertised.isDisjoint(with: tags(me, [], in: .random()).advertised))
    }

    /// The code worked out by the book, with CryptoKit and literal labels: frozen, or phones of two builds would no
    /// longer find each other.
    @Test func aCodeIsWhatTheDesignSays() throws {
        let (a, b) = (try phone(), try phone())
        defer { a.forget(); b.forget() }
        let mine = Curve25519.KeyAgreement.PrivateKey()
        let theirs = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: a.keys.agreement)
        let secret = try mine.sharedSecretFromKeyAgreement(with: theirs).hkdfDerivedSymmetricKey(
            using: SHA256.self, salt: Data("fernlet.household.radio.pair.v1".utf8), sharedInfo: Data(), outputByteCount: 32)
        let known = try #require(HouseholdDeviceKeys(signing: Data(repeating: 7, count: 32), agreement: mine.publicKey.rawRepresentation))
        var message = Data("fernlet.household.radio.tag.v1".utf8)
        message += [0, 0, 0, 0, 0, 0x1E, 0x84, 0x80]
        message += household.bytes + a.keys.signing
        let expected = Data(HMAC<SHA256>.authenticationCode(for: message, using: secret)).prefix(8).base64EncodedString()
        #expect(tags(a, [known]).own[known.signing] == expected, "and 0x1E8480 is the epoch 2000000")
        // Under a label of its own: no code of presence's is ever one of these.
        let presence = try a.identity.presenceTag(for: known.agreement, epoch: epoch).base64EncodedString()
        #expect(!tags(a, [known]).advertised.contains(presence))
    }

    /// The row on the air, and that everything else is Fernlet's own.
    @Test func theRadiosNamespaceIsFernletsButForThePresenceRow() throws {
        let fernlet = ProximityNamespace.fernlet, own = fernlet.forHouseholdCatchUps()
        #expect(own.soundness == .sound)
        #expect(own.family.radios.presence == ProximityNamespace.Radio(serviceType: "_fernlet-catchup._udp", alpn: "fernlet-catchup-v1"))
        let name = try #require(own.family.radios.presence.serviceType.split(separator: ".").first).dropFirst()
        #expect(name.count == 15, "the most Bonjour allows")
        #expect(own.installation == fernlet.installation)
        #expect(own.family.purposes == fernlet.family.purposes && own.family.vocabulary == fernlet.family.vocabulary)
        #expect(own.family.verifyQR == fernlet.family.verifyQR)
        #expect(own.family.radios.statedMesh == fernlet.family.radios.statedMesh && own.family.radios.pair == fernlet.family.radios.pair)
        #expect(own.forHouseholdCatchUps() == own && own != fernlet)
        #expect(try NoTrackingBoundaryTests.declaredBonjourServiceTypes().contains("_fernlet-catchup._udp"),
                "undeclared, discovery dies silently on a device")
    }
}
