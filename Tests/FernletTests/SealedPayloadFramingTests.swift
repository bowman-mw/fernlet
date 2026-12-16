// SealedPayloadFramingTests.swift
// FernletTests
//
// wire2 sealed-payload framing (bitchat adoptions Increment 2,
// Docs/Plan-Bitchat-Adoptions-2026-07-25.md): codec round-trips, bucket padding, the inflate
// bomb guard, and the IdentityService seal/open integration including the legacy-tolerant
// receive path. IdentityService tests use UUID-scoped keychain services + defer cleanup, per
// IdentityServiceTests convention.

import Foundation
import Testing
import CryptoKit
import ProximityKit
import FernletConnections
import FernletFoundation
import FernletDomainModel
@testable import FernletSocial
@testable import Fernlet

@MainActor
@Suite(.serialized)
struct SealedPayloadFramingTests {

    // MARK: - Harness

    private func makeService() throws -> (IdentityService, String) {
        let serviceID = "com.fernlet.identity.test.\(UUID().uuidString)"
        let service = IdentityService(keychainService: serviceID)
        try service.ensureProvisioned()
        return (service, serviceID)
    }

    private func cleanup(_ serviceID: String) {
        KeychainItem.deleteAll(service: serviceID)
    }

    private func randomBytes(_ count: Int) -> Data {
        Data((0..<count).map { _ in UInt8.random(in: .min ... .max) })
    }

    // MARK: - Codec

    @Test func rawRoundTripPadsToSmallestBucket() throws {
        let original = randomBytes(64) // below the compression threshold → raw tag
        let framed = SealedPayloadFraming.frame(original)
        #expect(framed.first == 0x02)
        #expect(framed.count == 256)
        #expect(try SealedPayloadFraming.unframe(framed) == original)
    }

    @Test func compressibleBodyRoundTripsAndShrinks() throws {
        let original = Data(String(repeating: #"{"kind":"vibes","value":"gentle"},"#, count: 64).utf8)
        #expect(original.count > 1024)
        let framed = SealedPayloadFraming.frame(original)
        #expect(framed.first == 0x01)
        #expect(framed.count < original.count) // deflate + pad still beats the raw body
        #expect(try SealedPayloadFraming.unframe(framed) == original)
    }

    @Test func bucketBoundariesAreExact() throws {
        // Random bodies don't deflate smaller, so the raw path is taken deterministically.
        // 253 raw bytes → 1 + 253 + 2 == 256 exactly (zero padding).
        let exact = SealedPayloadFraming.frame(randomBytes(253))
        #expect(exact.count == 256)
        // One more byte spills into the next bucket.
        let spilled = SealedPayloadFraming.frame(randomBytes(254))
        #expect(spilled.count == 512)
        // Past 4096, buckets continue at 4 KiB multiples: 1 + 5000 + 2 → 8192.
        let large = SealedPayloadFraming.frame(randomBytes(5000))
        #expect(large.count == 8192)
    }

    @Test func equalSizeClassesAreIndistinguishable() throws {
        // The point of padding: a tiny heart and a mid-size message land in the same bucket.
        let heartish = SealedPayloadFraming.frame(Data(#"{"id":"x"}"#.utf8))
        let messageish = SealedPayloadFraming.frame(randomBytes(200))
        #expect(heartish.count == messageish.count)
    }

    @Test func unframeRejectsMalformedInput() {
        #expect(throws: SealedPayloadFraming.FramingError.malformed) {
            try SealedPayloadFraming.unframe(Data())
        }
        #expect(throws: SealedPayloadFraming.FramingError.malformed) {
            try SealedPayloadFraming.unframe(Data([0x02, 0x00]))
        }
        // Legacy JSON must never parse as a frame.
        #expect(throws: SealedPayloadFraming.FramingError.malformed) {
            try SealedPayloadFraming.unframe(Data(#"{"a":1}"#.utf8))
        }
        // padCount larger than the frame allows.
        #expect(throws: SealedPayloadFraming.FramingError.malformed) {
            try SealedPayloadFraming.unframe(Data([0x02, 0xFF, 0xFF]))
        }
    }

    @Test func inflateBombIsRejected() throws {
        // 16 MiB + 1 of zeros deflates to a few KiB; unframe must refuse to inflate it.
        let bomb = Data(count: SealedPayloadFraming.maxInflatedByteCount + 1)
        let framed = SealedPayloadFraming.frame(bomb)
        #expect(framed.first == 0x01)
        #expect(throws: SealedPayloadFraming.FramingError.inflatedTooLarge) {
            try SealedPayloadFraming.unframe(framed)
        }
    }

    /// The 16 MiB default is a DEFAULT, not the only ceiling: a caller whose plaintext is bounded
    /// by construction passes its own. Pins the defaulted-parameter contract so a later refactor
    /// cannot quietly drop the argument at the heart-drop call site and restore the ~1000:1 gap
    /// between an 8 KiB wire cap and what it can inflate to.
    @Test func unframeHonoursACallerSuppliedCeiling() throws {
        let payload = Data(count: 200 * 1024)
        let framed = SealedPayloadFraming.frame(payload)
        #expect(framed.count < 64 * 1024, "a deflate bomb must be small on the wire for this to test anything")
        #expect(try SealedPayloadFraming.unframe(framed) == payload)
        #expect(throws: SealedPayloadFraming.FramingError.inflatedTooLarge) {
            try SealedPayloadFraming.unframe(framed, maxInflated: 64 * 1024)
        }
    }

    @Test func frameTagDetection() {
        #expect(!SealedPayloadFraming.hasFrameTag(Data(#"{"a":1}"#.utf8)))
        #expect(!SealedPayloadFraming.hasFrameTag(Data()))
        #expect(SealedPayloadFraming.hasFrameTag(SealedPayloadFraming.frame(Data([0x00]))))
    }

    // MARK: - IdentityService integration

    @Test func wire2SealOpenRoundTripsAndPadsCiphertext() throws {
        let (alice, aliceID) = try makeService()
        defer { cleanup(aliceID) }
        let (bob, bobID) = try makeService()
        defer { cleanup(bobID) }

        let payload = Data(#"{"format":"fernlet.proximity.heart","version":1}"#.utf8)
        let sealed = try alice.seal(payload, to: bob.localKeyAgreementPublicKey, format: .wire2)
        // `FPT2` (4) + eph pub (32) + nonce (12) + 256-bucket frame + tag (16): padding is visible
        // on the wire, behind the transport's v2 format marker.
        #expect(sealed.count == 4 + 32 + 12 + 256 + 16)
        let opened = try bob.open(sealed, from: alice.localKeyAgreementPublicKey, format: .wire2)
        #expect(opened == payload)
    }

    @Test func wire2OpenToleratesLegacySealedBody() throws {
        // The handshake race: a wire2-capable sender sealed legacy before learning our
        // capabilities. The receiver's .wire2 open must pass the JSON body through unchanged.
        let (alice, aliceID) = try makeService()
        defer { cleanup(aliceID) }
        let (bob, bobID) = try makeService()
        defer { cleanup(bobID) }

        let payload = Data(#"{"hello":"there"}"#.utf8)
        let sealedLegacy = try alice.seal(payload, to: bob.localKeyAgreementPublicKey)
        let opened = try bob.open(sealedLegacy, from: alice.localKeyAgreementPublicKey, format: .wire2)
        #expect(opened == payload)
    }

    // MARK: - The 0x7B compatibility invariant

    // SealedPayloadFraming's load-bearing precondition (its file header): every legacy (unframed)
    // sealed body in this codebase is a JSON OBJECT, first byte 0x7B, which is what makes 0x01/0x02
    // collision-free frame tags. Before this it was prose, enforced by nothing — and the tolerant
    // receive path (`hasFrameTag` + the sender's advertised `wire2`) silently mis-reads any sealed
    // body that starts with a tag byte.
    //
    // The property that actually matters is that the four PRODUCTION seal sites all feed
    // `JSONEncoder` output into `IdentityService.seal`:
    //   • `ProximityCoordinator.sealIfNeeded` — every presence / recipe-share sealed payload;
    //   • `ProximityCoordinator.encodeIdentityEnvelopeForTransport` — the sealed introduction, which
    //     seals an encoded `ProximityIdentityEnvelope` rather than a payload struct;
    //   • `MeshNetworkManager.sendEnvelope(_:encodable:via:sealed:)`;
    //   • `MeshNetworkManager.sendVerifyEnvelope(...)`.
    // So the tests below encode a representative value of each sealed payload type (plus the envelope
    // itself) exactly the way those sites do, and assert the leading byte.

    /// One representative value per `PayloadType` in `.fernlet`'s sealing set
    /// (`family.vocabulary.payloads.sealingRequired`) that has a concrete payload type in this repo. Values are shape-only — nothing is signed or
    /// sent — because the assertion is about the ENCODING, not the contents.
    private static func sealedPayloadRepresentatives() -> [(caseName: String, payload: any Encodable)] {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let descriptor = ActivityDescriptor(
            activityID: UUID(), hostFingerprint: "abc", hostSigningPublicKey: Data([1]),
            title: "Sunset walk", activityTypeToken: "walk", coarseLocation: "the park",
            createdAt: now, expiresAt: now.addingTimeInterval(3600)
        )
        let snapshot = ActivityRosterSnapshot(
            activityID: descriptor.activityID, version: 1, participants: [], issuedAt: now,
            hostSigningPublicKey: Data([1]), hostSignature: Data([2])
        )
        let token = ActivityJoinToken(
            activityID: descriptor.activityID, activityParamsHash: Data([3]),
            joinerFingerprint: "def", joinerSigningPublicKey: Data([4]),
            hostFingerprint: "abc", hostSigningPublicKey: Data([1]),
            grantedAt: now, expiresAt: now.addingTimeInterval(3600),
            rosterVersionAtGrant: 1, hostSignature: Data([5])
        )
        return [
            ("friendPhoto", FriendPhotoPayload(imageData: Data([1, 2, 3]), senderName: "Friend")),
            ("recipeShare", SharedRecipePayload(name: "Soup", servings: 2, notes: "", ingredients: [])),
            ("clothingCatalog", ClothingCatalogPayload(designerID: UUID(), displayName: "Friend", items: [])),
            ("friendHeart", HeartPayload(sentAtDayKey: "2026-07-25")),
            ("tempMessage", TempMessagePayload(text: "hi")),
            ("itemReport", ModerationReportPayload(reports: [])),
            ("friendState", FriendStatePayload(state: .okay, appearance: .standard)),
            ("activityOffer", ActivityOfferPayload(descriptor: descriptor, rosterVersion: 1)),
            ("activityJoinGrant", ActivityJoinGrantPayload(token: token, snapshot: snapshot)),
            ("activityRosterSnapshot", ActivityRosterSnapshotPayload(snapshot: snapshot)),
            ("activitySync", ActivitySyncPayload(held: [])),
            ("workoutCompletion", TrainerExportPayload(bundle: Data([0x7B, 0x7D]))),
            ("verifyChallenge", VerifyChallengePayload(qrNonce: Data([1]), challengeNonce: Data([2]))),
            ("verifyResponse", VerifyResponsePayload(challengeNonce: Data([2]), signature: Data([3]))),
            // Road trips (World-RoadTrip-Spec PR 2, 2026-11-10): the one body every kind rides in.
            ("roadTrip", RoadTripPayload.join(RoadTripJoinPayload(tripID: UUID(), joins: true))),
            // Households (household step 2c): the one body every joining kind rides in.
            ("householdJoin", HouseholdJoinPayload.answer(.notYet, id: UUID())),
            // Workout shares (2026-12-12).
            ("workoutShare", ProximityWorkoutSharePayload(packetData: Data([1, 2, 3]))),
            // Walks together in a hangout (household step 4c): the one body every walk kind rides in (an Optional
            // encodes as the message it holds; the walk id is well formed, so it holds one).
            ("householdWalk", HouseholdWalkMessage(kind: .offer, walk: String(repeating: "a", count: 32),
                                                   startMilliseconds: 1_780_000_000_000))
        ]
    }

    /// Sealed types with no concrete payload struct in this repo yet: the trainer plan/live wire is a
    /// declared seam whose transport is deferred to the separate coach app (TrainerPayloads.swift), so
    /// there is nothing to encode. `sealedPayloadTypeCoverageIsComplete` fails if a NEW sealed type
    /// joins them without a representative here.
    ///
    /// And one whose body is no JSON at all: a household's catch-up (step 3a) carries the core's own binary
    /// messages behind a byte that is no frame's mark, which ``aCatchUpBodyIsNeverReadAsAFrame()`` holds.
    private static let uncoveredSealedTypes: Set<String> = [
        "trainerPlan", "trainerPlanDelta", "workoutLiveUpdate", "householdCatchUp"
    ]

    /// The one sealed body that is not a JSON object begins with a byte of its own, whatever the message, so it is
    /// never taken for a frame, and it opens again through the tolerant path as it was.
    @Test func aCatchUpBodyIsNeverReadAsAFrame() throws {
        for first in UInt8.min ... UInt8.max {
            let message = Data([first, 1, 2, 3])
            let body = HouseholdCatchUpWire.payload(message)
            #expect(!SealedPayloadFraming.hasFrameTag(body), "a message that begins with \(first)")
            #expect(body.first != 0x7B)
            #expect(HouseholdCatchUpWire.message(body) == message)
            #expect(HouseholdCatchUpWire.message(try SealedPayloadFraming.unframe(SealedPayloadFraming.frame(body))) == message)
        }
    }

    @Test func everySealedPayloadEncodesToAJSONObject() throws {
        for (caseName, payload) in Self.sealedPayloadRepresentatives() {
            let encoded = try JSONEncoder().encode(payload)
            #expect(
                encoded.first == 0x7B,
                "\(caseName) does not encode to a JSON object — the wire2 frame tags stop being collision-free and a legacy body from this type can be mis-read as a frame."
            )
            // The receive-side consequence, stated directly.
            #expect(!SealedPayloadFraming.hasFrameTag(encoded), "\(caseName) encodes to something the tolerant receive path would try to unframe.")
        }
    }

    /// The tag bytes can never be the first byte of ANY JSON text, so the discriminator holds for
    /// payload shapes this repo hasn't written yet (an array body, a bare string, a number).
    @Test func framingTagsCannotCollideWithAnyJSONFirstByte() {
        // RFC 8259: a JSON text starts with insignificant whitespace (only 0x20/0x09/0x0A/0x0D) or the
        // first byte of a value — `{ [ "` , `-`, a digit, or the leading letter of true/false/null.
        var possibleFirstBytes: Set<UInt8> = [0x20, 0x09, 0x0A, 0x0D,
                                              0x7B, 0x5B, 0x22, 0x2D, 0x74, 0x66, 0x6E]
        possibleFirstBytes.formUnion((UInt8(ascii: "0")...UInt8(ascii: "9")))

        for byte in possibleFirstBytes.sorted() {
            #expect(!SealedPayloadFraming.hasFrameTag(Data([byte])), "0x\(String(byte, radix: 16)) is a legal JSON first byte AND reads as a frame tag.")
        }
        // And the inverse: the two tags are outside that set entirely.
        #expect(!possibleFirstBytes.contains(0x01))
        #expect(!possibleFirstBytes.contains(0x02))
        #expect(SealedPayloadFraming.hasFrameTag(Data([0x01])))
        #expect(SealedPayloadFraming.hasFrameTag(Data([0x02])))
    }

    /// Coverage guard: every token in `.fernlet`'s sealing set must either have a representative
    /// above or be a documented gap. The set is what the envelope's `verify` reads off its identity's
    /// namespace (`family.vocabulary.payloads.sealingRequired`), so this reads it there, by case name.
    @Test func sealedPayloadTypeCoverageIsComplete() throws {
        let tokens = ProximityNamespace.fernlet.family.vocabulary.payloads.sealingRequired
        let required = Set(tokens.compactMap { token in PayloadType(rawValue: token).map { "\($0)" } })
        #expect(required.count == tokens.count,
                "Sealing-required token(s) \(tokens.filter { PayloadType(rawValue: $0) == nil }.sorted()) name no PayloadType case.")
        #expect(required.count >= 14, "Read only \(required.count) sealed types — the set lost its members, not the wall.")

        let covered = Set(Self.sealedPayloadRepresentatives().map(\.caseName)).union(Self.uncoveredSealedTypes)
        let unguarded = required.subtracting(covered).sorted()
        #expect(unguarded.isEmpty, "Sealed payload type(s) \(unguarded) have no 0x7B representative — add one (or add to `uncoveredSealedTypes` with a reason). A sealed body that isn't a JSON object breaks the wire2 frame-tag discriminator.")
    }

    /// The sealed INTRODUCTION seals an encoded envelope, not a payload struct — so the invariant has
    /// to hold for `ProximityIdentityEnvelope` itself, over a real signed value.
    @Test func theSealedIntroductionBodyIsAlsoAJSONObject() throws {
        let (alice, aliceID) = try makeService()
        defer { cleanup(aliceID) }

        let envelope = try ProximityIdentityEnvelope.signed(
            identityService: alice,
            senderDisplayName: "Alice",
            payloadType: .identityIntroduction,
            payloadSummary: PayloadSummary(title: PayloadType.identityIntroduction.rawValue),
            payload: Data()
        )
        let encoded = try JSONEncoder().encode(envelope)
        #expect(encoded.first == 0x7B)
        #expect(!SealedPayloadFraming.hasFrameTag(encoded))
    }

    @Test func legacySealOpenIsUnchanged() throws {
        let (alice, aliceID) = try makeService()
        defer { cleanup(aliceID) }
        let (bob, bobID) = try makeService()
        defer { cleanup(bobID) }

        let payload = randomBytes(300)
        let sealed = try alice.seal(payload, to: bob.localKeyAgreementPublicKey)
        // "Legacy" here is `SealedPayloadFormat.legacy` — the UNPADDED body, not the pre-v2
        // transport. Its length still tracks the plaintext exactly (no framing, no padding) behind
        // the same `FPT2` (4) marker every current write carries.
        #expect(sealed.count == 4 + 32 + 12 + payload.count + 16)
        #expect(try bob.open(sealed, from: alice.localKeyAgreementPublicKey) == payload)
    }
}
