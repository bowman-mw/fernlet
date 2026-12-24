// ProximityVocabularyGoldenTests.swift
// FernletTests
//
// ProximityKit takes Fernlet's payload vocabulary, its radios' presentation strings and its peer-name
// policy from the host's namespace, and Fernlet's session rules and records live in the host
// (Docs/Plan-FernletCoach-ProximityKit-2026-10-01.md §4 A0.3). This suite holds every token and byte
// string ProximityKit takes from its host, and the records and bodies that stay Fernlet's, to the
// value Fernlet ships: each by a hand-written literal, and wherever a production consumer can be
// reached without a new seam, by driving that consumer and reading what it emits.
//
// THE RULE. Every row pairs a FROZEN literal with the accessor production reads. The literal column
// never changes: a red row is a wire, keychain or at-rest decision, never re-pinned from Swift's
// output. When a value moves, only its accessor is re-pointed at the path production then reads, and
// a moved consumer no cell drives yet gains a cell. A behavioural cell needs no re-pointing at all:
// it pins the consumer along with the value, and it reads its expectations off the frozen column.
//
// Fifteen groups:
//
// 1. **Payload tokens.** All 60 `PayloadType` tokens, and a table that is exactly the type's cases.
// 2. **The sealing rule, by behaviour.** The 22 tokens an envelope must carry sealed; every one of
//    the 60 signed unsealed under a real identity is refused exactly when it is one of them, and a
//    token no build knows verifies unsealed, parked and empty; and the envelope seals and parks by
//    the payload rules of its identity's namespace.
// 3. **Capabilities.** The 12 tokens; the coordinator's receive bounds (24 kept, each cut to 32
//    characters) by driving it; the legacy default (no list means photos alone) where the
//    coordinator and the mesh's seats decide it; `wire2`'s role, framing sealed bodies; and the
//    coordinator and the mesh reading all of it off the namespace they hold.
// 4. **Session enums.** Fernlet's connection policies' labels, ProximityKit's `ProximityRole` and
//    `ProximityRangingMode`, and FernletDomainModel's `ProximityMode`, the session mode Fernlet
//    persists, each both ways; FernletConnections' conversion of the one mode into the other, case for
//    case; and the session log's own copies of the role and ranging mode, which spell the same values.
// 5. **Membership record kinds.** The 4 tokens, the digest's kind-first order and one known-answer
//    inventory digest over a ledger of one record per kind; and the digest, an identity's signed
//    digest and a verifier's own tagging records with the record kinds of the family they hold.
// 6. **Routed types.** The 4 routed-type tokens `.fernlet`'s routed types carry and the heart row's
//    cap; and the registry, its ack-stage projection and a mesh manager building their rows from the
//    routed types they are handed or their host holds.
// 7. **The coordinator's session messages.** The token and title of the introduction, the
//    acknowledgement, the heartbeat and its reply, read off what a live coordinator sends, and the
//    coordinator signing and dispatching by its identity's namespace's session messages; the mesh's
//    rule that an envelope's summary title is its payload token; and the mesh signing and
//    dispatching its own frames by its host namespace's mesh messages.
// 8. **Presentation strings.** The two instance-name prefixes and the certificate's common name,
//    read off `.fernlet`'s radios, off what the radios, the presence manager and the minting doors
//    mint under them and off what the name display hides, under `.fernlet` and under a namespace
//    whose strings are its own; and the coordinator's display default and its two service types,
//    deleted rather than moved, which no accessor reads and no transport is handed.
// 9. **The trainer export body.** Its format token, version, JSON bytes and two size caps, and the
//    trainer-mode coordinator's inbound bound, the mechanism's own, that the wire cap is.
// 10. **The generic types.** `PayloadEncryption` and `PayloadSummary`: one envelope's schema-v1
//     canonical bytes, both types' JSON, and the summary's decode bounds.
// 11. **Persisted records that stay Fernlet's.** A trusted peer, a trainer audit row and a session
//     log, each as the JSON Fernlet's repositories write, both ways; and a coordinator's audit,
//     converted, as that audit row's bytes, every kind under its persisted token.
// 12. **Display-name sanitizing.** ProximityKit's sanitizer (`ProximityDisplayName`) over a fixed
//     corpus under `.fernlet`'s cap, and the same as FernletDomainModel's `ItemNameModeration.sanitizedName`
//     it was copied from over that corpus and a generated set mixing every scalar class the corpus
//     names; `.fernlet`'s "A friend" floor under a name that sanitizes to nothing; and the coercion,
//     the envelope's sender reads, the name display, the advertised recipe name, the session message
//     store and a mesh and a recipe-share manager applying the cap and floor of `.fernlet` and of a
//     namespace whose peer-name policy alone is its own, the name display still hiding a mesh
//     instance name and a fingerprint filed as a name under either cap.
// 13. **`.fernlet`'s vocabulary and presentation strings.** Every token, title and presentation
//     string FernletConnections ships in `ProximityNamespace.fernlet` equals its frozen literal, its
//     twenty-nine mesh messages among them (each also one of the tokens it knows, and each the token of
//     the mesh role of its `PayloadType` case's name), its token sets and lists are the frozen tables
//     whole, reflection finds no field left unpinned, and the bounds the namespace's soundness rules
//     apply are those of the consumers they protect.
// 14. **The ranging seam and the local name.** A ranging provider without UWB, `NIRangingSession` told
//     it has none and, since plan step A0.6.3, ProximityKit's `NoopRangingProvider`, the provider a
//     host without ranging answers, each observed call by call (its state from construction through a
//     start, which does not throw, and a stop; a distance stream that never sends and never completes;
//     a discovery token refused as the protocol-level `RangingError.hardwareUnsupported`), and a
//     coordinator over each, and over the test target's mock without UWB, introducing itself as `rssi`
//     with exactly the keys `capabilities` and `rangingMode`, no discovery token and no prekey bundle,
//     and waiting at the manual-commit gate for an `rssi` peer and for a `uwb` peer that sends a token,
//     its provider never started (cut at plan step A0.6.0, before ProximityKit's doors asked their host
//     for the provider); and the local name over a host's own fallback (plan step A0.6.2, when the host
//     began stating it): the setting trimmed of spaces and tabs and never of line breaks, or, when
//     nothing is left, the host's fallback exactly as the host states it. Which provider a host hands
//     its doors, and so whether a UWB iPhone introduces itself as `uwb` with its token, is the host's:
//     Fernlet's, an `NIRangingSession` fresh per connection, is `FernletFeatureGoldenTests`' group 30,
//     as is the fallback Fernlet's host states, this device's name.
// 15. **The recipe pair session's advertisement and envelope.** The recipe radio's TXT record through
//     the production builder (`v`, `mode` and `name`, and a name too wide for a TXT value omitted
//     rather than cut) and through the radio's join (its own `sid` beside the owner's fields, `fp`
//     withheld, at most eight fields, every entry within DNS-SD's 255 bytes), the record's key
//     spellings and the dial hello's keys, which equal them, the recipe row a manager's radio is built
//     on, and the `sighted` audit line's `recipe` context; and one recipe envelope's schema-v2
//     canonical bytes, a gated vector on the recipe token of its own. What the recipe profile puts on
//     the wire through the production door is `FernletFeatureGoldenTests`' group 31.
//
// What another suite already pins literally is referenced, not repeated: the schema-v2 envelope
// golden (`ProximityIdentityEnvelopeTests.goldenEnvelopeHex`), the routed registry's columns and its
// photo and text caps (`MeshRoutedTypeRegistryTests`, `MeshRoutedTextBodyTests`), the tolerant
// record decodes (`ProximityRecordDecodeCompatTests`), and the one-admission inventory digest
// (`MeshMembershipEventGoldenTests.goldenRecordsHashHex`). The token tables are whole on purpose:
// a table that is exactly a type's cases is what makes a new case fail here until it has a row.
//
// Every identity and every label-taking consumer this suite builds names its namespace explicitly
// (`.fernlet`, group 8's namespace that differs from it in the presentation strings alone, groups 5
// and 6's that differs from it in its record kinds and routed types alone, groups 2, 3 and 7's that
// each differ from it in their payload rules, capabilities, session messages or mesh messages alone,
// or group 12's that differs from it in its peer-name policy alone), never a test binding
// (ProximityNamespaceTestBindings.swift). Every hex vector and JSON golden
// below was derived from the FORMAT by an independent Python re-implementation —
// `CanonicalByteWriter`'s fields, and Foundation's JSON output rules (keys sorted by code point,
// `/` escaped unless `.withoutEscapingSlashes`, a whole number printed without a fraction,
// ISO-8601 to the second), which a probe over unrelated keys confirmed on the iOS 26.5 simulator.
// The model was proved honest first by reproducing
// `MeshMembershipEventGoldenTests.goldenRecordsHashHex`; nothing here was copied out of Swift's
// output. Group 14's local-name rows were confirmed the same way, by a Python predicate for
// Foundation's `.whitespaces` (`c == "\t"` or Unicode category Zs; `str.strip()` is not that
// predicate: it strips a line break). Group 15's vectors were derived twice, by two independent Python
// implementations that agree byte for byte: one with `struct` and `json`, which first reproduced
// `ProximityIdentityEnvelopeTests.goldenEnvelopeHex`, and one writing big-endian fields by shifts into a
// `bytearray`; its TXT rows by a Python model of `MeshLinkAdvertisement`'s publishing rule (the `sid`
// hoisted, `fp` withheld, empty or over-64-byte values dropped, keys sorted, at most eight kept).

import Combine
import CryptoKit
import FernletConnections
import FernletDomainModel
import FernletFoundation
import Foundation
import Security
import Testing
import simd
@testable import FernletSocial
@testable import ProximityKit

// MARK: - The tables' rows

/// One token or byte string ProximityKit takes from its host, or a record value that stays Fernlet's:
/// what it is, its FROZEN literal, and where production reads it.
struct VocabularyGoldenRow: Sendable {
    /// A stable path naming the value, e.g. `payloadType.recipeShare` or `capability.wire2`.
    let field: String
    /// The bytes, written by hand from the A0.3 census. Never computed from a constant; never edited.
    let frozen: String
    /// The accessor production reads: **the only column a commit that moves a value may re-point.**
    /// `nil` where no test can name the value (an inline literal, a default argument) or where the
    /// value was deleted rather than moved (a "deleted: no value" row); a behaviour cell pins it
    /// instead and reads its expectation off `frozen`.
    let today: String?
}

/// One number ProximityKit or Fernlet reads beside a token: a bound, a version, a cap.
struct VocabularyGoldenNumber: Sendable {
    /// A stable path naming the value, e.g. `capability.maxAdvertised`.
    let field: String
    /// The number, written by hand. Never edited.
    let frozen: Int
    /// The accessor production reads, the only column a commit may re-point.
    let today: Int
}

// MARK: - The suite

/// Every token and byte string ProximityKit takes from its host, pinned by literal and by
/// behaviour, so that moving a value cannot change a byte unseen.
///
/// **The rule for every commit: re-point the `today:` column, never the `frozen:` one.** The
/// same holds for every hex vector and JSON golden here: a failing one is a WIRE or AT-REST decision,
/// so it is never re-pinned from Swift's output to go green. Failure messages print the actual bytes
/// so a deliberate change can be argued from them.
@MainActor
@Suite(.serialized)
struct ProximityVocabularyGoldenTests {

    /// Every string row, across the groups.
    static var allRows: [VocabularyGoldenRow] {
        payloadRows + capabilityRows + sessionEnumRows + recordKindRows + routedTypeRows
            + presentationRows + trainerExportRows + moderationRows
    }

    /// Every number row, across the groups.
    static var allNumbers: [VocabularyGoldenNumber] {
        capabilityBoundNumbers + routedTypeNumbers + trainerExportNumbers + summaryBoundNumbers
            + moderationNumbers
    }

    /// The tables hold every value once, in the shape the design counts: 60 payload tokens, 12
    /// capabilities, 9 session-enum values, 4 record kinds, 4 routed types, 7 presentation strings,
    /// the trainer format and the name floor, and ten numbers.
    @Test func theTablesHoldEveryValueOnce() {
        let counts = [Self.payloadRows.count, Self.capabilityRows.count, Self.sessionEnumRows.count,
                      Self.recordKindRows.count, Self.routedTypeRows.count, Self.presentationRows.count,
                      Self.trainerExportRows.count, Self.moderationRows.count]
        #expect(counts == [60, 12, 9, 4, 4, 7, 1, 1], "the tables hold \(counts) rows")
        #expect(Self.allNumbers.count == 10, "the number tables hold \(Self.allNumbers.count) rows")
        let fields = Self.allRows.map(\.field) + Self.allNumbers.map(\.field)
        #expect(Set(fields).count == fields.count, "a field appears twice")
    }

    // MARK: Group 1 — the payload tokens

    /// All 60 `PayloadType` tokens, in declaration order. Pieces of this table also have literal pins
    /// elsewhere — the fifteen spelled like a signature label in ProximityNamespaceGoldenTests group 3,
    /// the activity tokens in `ActivityTests`, the parked tokens in `MeshNetworkManagerTests` and
    /// `MeshRoutedDrainWallTests` — but this is the one place every token meets its case. The mesh
    /// manager reads twenty-nine of them, its own frames', off `.fernlet`'s mesh messages, which group 13
    /// holds to these rows; the features' are still read off their cases.
    static var payloadRows: [VocabularyGoldenRow] {
        handshakeAndTrainerRows + featureRows + meshControlRows + membershipRows + routedAndRotationRows
            + roadTripRows + householdRows + workoutShareRows + householdCatchUpRows + householdWalkRows
    }

    /// The handshake, verify ceremony, trainer and session tokens.
    private static var handshakeAndTrainerRows: [VocabularyGoldenRow] {
        [
            payload(.identityIntroduction, "fernlet.identity.intro.v1"),
            payload(.identityAcknowledge, "fernlet.identity.ack.v1"),
            payload(.verifyChallenge, "fernlet.verify.challenge.v1"),
            payload(.verifyResponse, "fernlet.verify.response.v1"),
            payload(.trainerPlan, "fernlet.trainer.plan.v1"),
            payload(.trainerPlanDelta, "fernlet.trainer.plan.delta.v1"),
            payload(.workoutCompletion, "fernlet.workout.completion.v1"),
            payload(.workoutLiveUpdate, "fernlet.workout.live.v1"),
            payload(.sessionHeartbeat, "fernlet.session.ping.v1"),
            payload(.sessionGoodbye, "fernlet.session.bye.v1")
        ]
    }

    /// The feature tokens: photos, recipes, the shop, hearts, messages, moderation, state, activities.
    private static var featureRows: [VocabularyGoldenRow] {
        [
            payload(.friendPhoto, "fernlet.friend.photo.v1"),
            payload(.friendPhotoManifest, "fernlet.friend.photo.manifest.v1"),
            payload(.friendPhotoRequest, "fernlet.friend.photo.request.v1"),
            payload(.recipeShare, "fernlet.recipe.share.v1"),
            payload(.clothingCatalog, "fernlet.clothing.catalog.v1"),
            payload(.clothingCatalogRequest, "fernlet.clothing.catalog.request.v1"),
            payload(.friendHeart, "fernlet.friend.heart.v1"),
            payload(.friendHeartDrop, "fernlet.friend.heart.drop.v1"),
            payload(.tempMessage, "fernlet.message.temp.v1"),
            payload(.itemReport, "fernlet.item.report.v1"),
            payload(.friendState, "fernlet.friend.state.v1"),
            payload(.activityOffer, "fernlet.activity.offer.v1"),
            payload(.activityJoinRequest, "fernlet.activity.join.request.v1"),
            payload(.activityJoinGrant, "fernlet.activity.join.grant.v1"),
            payload(.activityRosterSnapshot, "fernlet.activity.roster.v1"),
            payload(.activitySync, "fernlet.activity.sync.v1")
        ]
    }

    /// The mesh control tokens, the legacy two-party removal pair among them.
    private static var meshControlRows: [VocabularyGoldenRow] {
        [
            payload(.meshDescriptor, "fernlet.mesh.descriptor.v1"),
            payload(.meshAdmissionGrant, "fernlet.mesh.admission.grant.v1"),
            payload(.meshAdmissionToken, "fernlet.mesh.admission.token.v1"),
            payload(.meshAdmissionRequest, "fernlet.mesh.admission.request.v1"),
            payload(.meshStateChange, "fernlet.mesh.state.v1"),
            payload(.meshFriendVouchList, "fernlet.mesh.vouch.v1"),
            payload(.meshRemovalProposal, "fernlet.mesh.removal.proposal.v1"),
            payload(.meshRemovalSecond, "fernlet.mesh.removal.second.v1")
        ]
    }

    /// The signed membership tokens: records, digest, epoch heads, key agreement, the removal quorum.
    private static var membershipRows: [VocabularyGoldenRow] {
        [
            payload(.meshMemberDeparture, "fernlet.mesh.member-departure.v1"),
            payload(.meshMemberAdmission, "fernlet.mesh.member-admission.v1"),
            payload(.meshMemberRemoval, "fernlet.mesh.member-removal.v1"),
            payload(.meshTerminated, "fernlet.mesh.terminated.v1"),
            payload(.meshInventoryDigest, "fernlet.mesh.inventory-digest.v1"),
            payload(.meshEpochHeads, "fernlet.mesh.epoch-heads.v1"),
            payload(.meshKeyAgreement, "fernlet.mesh.key-agreement.v1"),
            payload(.meshRemovalProposalSigned, "fernlet.mesh.removal-proposal.v1"),
            payload(.meshRemovalVote, "fernlet.mesh.removal-vote.v1")
        ]
    }

    /// The routed-delivery tokens, the group-key rotation tokens, the metadata wrapper, the beacon and
    /// the diagnostic echo.
    private static var routedAndRotationRows: [VocabularyGoldenRow] {
        [
            payload(.meshRoutedManifest, "fernlet.mesh.routed-manifest.v1"),
            payload(.meshRoutedChunk, "fernlet.mesh.routed-chunk.v1"),
            payload(.meshCustodyReceipt, "fernlet.mesh.custody-receipt.v1"),
            payload(.meshRecipientReceipt, "fernlet.mesh.recipient-receipt.v1"),
            payload(.meshRoutedInventoryDigest, "fernlet.mesh.routed-inventory-digest.v1"),
            payload(.meshRoutedDrainAnswer, "fernlet.mesh.routed-drain-answer.v1"),
            payload(.meshKeyRotation, "fernlet.mesh.key.rotation.v1"),
            payload(.meshKeyAck, "fernlet.mesh.key.ack.v1"),
            payload(.meshRotationSync, "fernlet.mesh.rotation.sync.v1"),
            payload(.meshEncryptedMetadata, "fernlet.mesh.encrypted.meta.v1"),
            payload(.meshCoordinatorBeacon, "fernlet.mesh.coordinator.beacon.v1"),
            payload(.inspectorEcho, "fernlet.diagnostic.echo.v1")
        ]
    }

    /// The road trip's one token (World-RoadTrip-Spec PR 2, owner-approved 2026-11-10): the invite, the join
    /// answer and the catch-up swap, declared after the diagnostic echo, so it follows it here. Added 2026-11-10
    /// as a NEW row with its own hand-written literal; no earlier row moved.
    private static var roadTripRows: [VocabularyGoldenRow] {
        [
            payload(.roadTrip, "fernlet.road-trip.v1")
        ]
    }

    /// A household's one joining token (household step 2c, 2026-12-04): the ask, the answer, the hand-over and the
    /// steps that add a phone in person, declared after the road trip's, so it follows it here. Added as a NEW row with
    /// its own hand-written literal; no earlier row moved.
    private static var householdRows: [VocabularyGoldenRow] {
        [
            payload(.householdJoin, "fernlet.household.join.v1")
        ]
    }

    /// A workout shared with someone nearby (2026-12-12), declared after the household's token. Added as a
    /// NEW row with its own hand-written literal; no earlier row moved.
    private static var workoutShareRows: [VocabularyGoldenRow] {
        [
            payload(.workoutShare, "fernlet.workout.share.v1")
        ]
    }

    /// A household's devices catching up nearby (step 3a, 2026-12-13), declared after the shared workout. Added as
    /// a NEW row with its own hand-written literal; no earlier row moved.
    private static var householdCatchUpRows: [VocabularyGoldenRow] {
        [
            payload(.householdCatchUp, "fernlet.household.catch-up.v1")
        ]
    }

    /// Walks together in a hangout (household step 4c, 2026-12-15), declared after the catch-up. Added as a NEW row
    /// with its own hand-written literal; no earlier row moved.
    private static var householdWalkRows: [VocabularyGoldenRow] {
        [
            payload(.householdWalk, "fernlet.household.walk.v1")
        ]
    }

    /// A payload row: the field names the case, today's accessor is the case's `rawValue`.
    private static func payload(_ type: PayloadType, _ frozen: String) -> VocabularyGoldenRow {
        VocabularyGoldenRow(field: "payloadType.\(type)", frozen: frozen, today: type.rawValue)
    }

    /// The table is exactly `PayloadType`'s cases: 60 rows, 60 cases, one set. A new payload type
    /// fails here until it gets a row.
    @Test func thePayloadTableIsExactlyTheTypesCases() {
        let rows = Self.payloadRows
        #expect(rows.count == 60, "the payload table has \(rows.count) rows")
        #expect(PayloadType.allCases.count == 60, "PayloadType has \(PayloadType.allCases.count) cases")
        let frozen = Set(rows.map(\.frozen))
        #expect(frozen.count == rows.count, "two payload rows share a token")
        let shipped = Set(PayloadType.allCases.map(\.rawValue))
        #expect(frozen == shipped, """
            tokens no row holds: \(shipped.subtracting(frozen).sorted()); \
            rows no case spells: \(frozen.subtracting(shipped).sorted())
            """)
    }

    /// Every token, byte for byte, both ways: today's accessor spells the literal, and the literal
    /// decodes to the case whose row it is — what a receiver does with an envelope's `payloadType`.
    @Test func everyPayloadTokenIsItsFrozenSpelling() {
        #expect(Self.expectFrozen(Self.payloadRows) == 60)
        // R2: bounded by the 60 rows.
        for row in Self.payloadRows {
            let decoded = PayloadType(rawValue: row.frozen).map { "payloadType.\($0)" }
            #expect(decoded == row.field, "\(row.frozen) decodes to \(decoded ?? "no case"), not \(row.field)")
        }
    }

    // MARK: Group 2 — the sealing rule, by behaviour

    /// The 22 tokens an envelope must carry sealed (the road trip's, 2026-11-10, the eighteenth, and a
    /// household's joining token, household step 2c, the nineteenth, and a shared
    /// workout's, 2026-12-12, the twentieth, and a household's catch-up, step 3a, the twenty-first, and a walk in a hangout, step 4c, the twenty-second, each as a NEW literal). The envelope's `verify` reads its sealing set off its identity's namespace, `.fernlet`'s
    /// `family.vocabulary.payloads.sealingRequired`, which group 13 holds equal to this set whole; this group
    /// holds the set to what `verify` does with each token (and `SealedPayloadFramingTests` and
    /// `MeshRoutedDrainWallTests` read the same set for their own walls).
    static let sealingRequiredTokens: Set<String> = [
        "fernlet.verify.challenge.v1", "fernlet.verify.response.v1",
        "fernlet.trainer.plan.v1", "fernlet.trainer.plan.delta.v1",
        "fernlet.workout.completion.v1", "fernlet.workout.live.v1",
        "fernlet.friend.photo.v1", "fernlet.recipe.share.v1", "fernlet.clothing.catalog.v1",
        "fernlet.friend.heart.v1", "fernlet.message.temp.v1", "fernlet.item.report.v1",
        "fernlet.friend.state.v1", "fernlet.activity.offer.v1", "fernlet.activity.join.grant.v1",
        "fernlet.activity.roster.v1", "fernlet.activity.sync.v1",
        "fernlet.road-trip.v1",
        "fernlet.household.join.v1",
        "fernlet.workout.share.v1",
        "fernlet.household.catch-up.v1",
        "fernlet.household.walk.v1"
    ]

    /// A token no build has ever spelled.
    static let unknownToken = "example.unknown.v1"

    /// The set is twenty-two of the table's tokens.
    @Test func theSealingSetIsTwentyTwoOfTheTablesTokens() {
        #expect(Self.sealingRequiredTokens.count == 22)
        let table = Set(Self.payloadRows.map(\.frozen))
        #expect(Self.sealingRequiredTokens.isSubset(of: table),
                "sealing tokens the table does not hold: \(Self.sealingRequiredTokens.subtracting(table).sorted())")
    }

    /// For every one of the 60 tokens, an envelope signed UNSEALED under a real identity is refused
    /// with `.sealingRequired` exactly when its token is in the set, and otherwise verifies and hands
    /// back its payload: the rule's members and the point that enforces it, pinned together.
    @Test func anUnsealedEnvelopeIsRefusedExactlyWhenItsTokenRequiresSealing() throws {
        let service = Self.isolatedIdentityService()
        defer { KeychainItem.deleteAll(service: service) }
        let identity = IdentityService(namespace: .fernlet, keychainService: service)
        try identity.ensureProvisioned()
        let cache = ReplayCache()
        var refused: Set<String> = []
        // R2: bounded by the 60 rows.
        for row in Self.payloadRows {
            let type = try #require(PayloadType(rawValue: row.frozen), "\(row.field) decodes to no case")
            let payload = Data(row.field.utf8)
            let envelope = try ProximityIdentityEnvelope.signed(
                identityService: identity, senderDisplayName: "", payloadType: type,
                payloadEncryption: .none, payloadSummary: PayloadSummary(title: row.frozen), payload: payload)
            do {
                let opened = try envelope.verify(identityService: identity, replayCache: cache)
                #expect(opened == payload, "\(row.frozen) verified unsealed but handed back other bytes")
            } catch ProximityIdentityEnvelope.VerifyError.sealingRequired {
                refused.insert(row.frozen)
            }
        }
        #expect(refused == Self.sealingRequiredTokens, """
            refused but not frozen as sealing-required: \(refused.subtracting(Self.sealingRequiredTokens).sorted()); \
            frozen as sealing-required but verified unsealed: \(Self.sealingRequiredTokens.subtracting(refused).sorted())
            """)
    }

    /// A token this build has no case for verifies unsealed — the build has no sealing rule for a type
    /// it does not know — and is parked: `isUnknownPayloadType`, no case, and empty bytes back.
    @Test func anUnknownTokenVerifiesUnsealedButIsParked() throws {
        let service = Self.isolatedIdentityService()
        defer { KeychainItem.deleteAll(service: service) }
        let identity = IdentityService(namespace: .fernlet, keychainService: service)
        try identity.ensureProvisioned()
        var envelope = ProximityIdentityEnvelope(
            schemaVersion: ProximityIdentityEnvelope.currentSchemaVersion, envelopeID: UUID(),
            senderSigningPublicKey: identity.localSigningPublicKey,
            senderKeyAgreementPublicKey: identity.localKeyAgreementPublicKey,
            senderDisplayName: "", recipientFingerprint: nil, payloadTypeToken: Self.unknownToken,
            payloadEncryption: .none, payloadSummary: PayloadSummary(title: Self.unknownToken),
            payload: Data("parked".utf8), createdAt: Date(), expiresAt: nil, signature: Data())
        envelope.signature = try identity.sign(
            canonicalBytes(for: envelope, in: .fernlet),
            purpose: ProximityNamespace.fernlet.family.purposes.signature.identityEnvelopeV2)
        #expect(envelope.isUnknownPayloadType && envelope.payloadType == nil, "\(Self.unknownToken) decoded to a case")
        let opened = try envelope.verify(identityService: identity, replayCache: ReplayCache())
        #expect(opened.isEmpty, "a parked type handed back \(opened.count) bytes")
    }

    /// A token no `PayloadType` case spells that ``renamedPayloadRulesNamespace()`` knows and seals.
    static let renamedSealedToken = "golden.payload.sealed.v1"

    /// A token no `PayloadType` case spells that ``renamedPayloadRulesNamespace()`` knows and leaves
    /// unsealed.
    static let renamedOpenToken = "golden.payload.open.v1"

    /// The envelope seals and parks by the payload rules of its identity's namespace, never by a set
    /// of its own. Under a namespace that differs from `.fernlet` in its payload rules alone, an
    /// envelope signed unsealed is refused exactly when its token is in THAT sealing set, parked
    /// exactly when its token is outside THAT known set, and otherwise hands back its payload,
    /// whatever Fernlet's `PayloadType` makes of the token: the recipe share Fernlet seals opens, the
    /// mesh descriptor Fernlet leaves unsealed is refused, the friend state Fernlet dispatches is
    /// parked, and of the two tokens no case spells the sealed one is refused and the other opens.
    @Test func theEnvelopeSealsAndParksByThePayloadRulesOfItsIdentitysNamespace() throws {
        let namespace = Self.renamedPayloadRulesNamespace()
        #expect(namespace.soundness == .sound, "the renamed namespace is unsound: \(namespace.soundness)")
        let service = Self.isolatedIdentityService()
        defer { KeychainItem.deleteAll(service: service) }
        let identity = IdentityService(namespace: namespace, keychainService: service)
        try identity.ensureProvisioned()
        let cache = ReplayCache()
        let expected: [(token: String, outcome: String)] = [
            (Self.frozen("payloadType.recipeShare"), "opened"), (Self.frozen("payloadType.meshDescriptor"), "refused"),
            (Self.frozen("payloadType.friendState"), "parked"), (Self.renamedSealedToken, "refused"),
            (Self.renamedOpenToken, "opened")
        ]
        // R2: bounded by the five tokens.
        for (token, outcome) in expected {
            let actual = try Self.unsealedOutcome(of: token, under: identity, cache: cache)
            #expect(actual == outcome, "\(token) was \(actual) under the renamed payload rules, not \(outcome)")
        }
    }

    /// What `verify` does with an envelope `identity` signs UNSEALED under `token`: `refused`
    /// (`.sealingRequired`), `parked` (verified, empty bytes back), `opened` (its payload back) or
    /// `other bytes`.
    private static func unsealedOutcome(
        of token: String, under identity: IdentityService, cache: ReplayCache
    ) throws -> String {
        let payload = Data(token.utf8)
        let envelope = try ProximityIdentityEnvelope.signed(
            identityService: identity, senderDisplayName: "", payloadTypeToken: token,
            payloadSummary: PayloadSummary(title: token), payload: payload)
        do {
            let opened = try envelope.verify(identityService: identity, replayCache: cache)
            return opened == payload ? "opened" : opened.isEmpty ? "parked" : "other bytes"
        } catch ProximityIdentityEnvelope.VerifyError.sealingRequired {
            return "refused"
        }
    }

    /// `.fernlet` with its payload rules alone replaced: the recipe-share and friend-state tokens out
    /// of the sealing set, the friend-state token out of `known`, the mesh descriptor's token sealed,
    /// and ``renamedSealedToken`` (sealed) and ``renamedOpenToken`` known.
    static func renamedPayloadRulesNamespace() -> ProximityNamespace {
        let payloads = ProximityNamespace.fernlet.family.vocabulary.payloads
        let friendState = frozen("payloadType.friendState")
        return fernletReplacing(payloads: ProximityNamespace.PayloadRules(
            known: payloads.known.subtracting([friendState]).union([renamedSealedToken, renamedOpenToken]),
            sealingRequired: payloads.sealingRequired.subtracting([frozen("payloadType.recipeShare"), friendState])
                .union([frozen("payloadType.meshDescriptor"), renamedSealedToken])))
    }

    /// `.fernlet` with the vocabulary groups given replaced and nothing else changed (groups 2, 3 and
    /// 7), so a consumer that took one of them from anywhere but the namespace it holds would read
    /// Fernlet's where this namespace's belongs.
    static func fernletReplacing(
        session: ProximityNamespace.SessionMessages? = nil,
        payloads: ProximityNamespace.PayloadRules? = nil,
        capabilities: ProximityNamespace.Capabilities? = nil,
        mesh: ProximityNamespace.MeshMessages? = nil
    ) -> ProximityNamespace {
        let fernlet = ProximityNamespace.fernlet
        let vocabulary = fernlet.family.vocabulary
        return ProximityNamespace(
            family: ProximityNamespace.Family(
                purposes: fernlet.family.purposes,
                radios: fernlet.family.radios,
                verifyQR: fernlet.family.verifyQR,
                vocabulary: ProximityNamespace.Vocabulary(
                    session: session ?? vocabulary.session, payloads: payloads ?? vocabulary.payloads,
                    capabilities: capabilities ?? vocabulary.capabilities,
                    membershipRecordKinds: vocabulary.statedRecordKinds, routedTypes: vocabulary.statedRoutedTypes,
                    mesh: mesh ?? vocabulary.statedMesh)),
            installation: fernlet.installation)
    }

    // MARK: Group 3 — the capabilities

    /// The twelve capability tokens, implicit case names with no literal in their declaration — so a
    /// renamed case silently renames a wire token, which these rows refuse. Today's accessor is each
    /// case's raw value, which the features' gates and advertisements read, but for `wire2`: the
    /// coordinator and the mesh read that token off `.fernlet`'s `family.vocabulary.capabilities`.
    static var capabilityRows: [VocabularyGoldenRow] {
        [
            capability(.photos, "photos"),
            capability(.shop, "shop"),
            capability(.hearts, "hearts"),
            capability(.messages, "messages"),
            capability(.moderation, "moderation"),
            capability(.friendState, "friendState"),
            capability(.activities, "activities"),
            VocabularyGoldenRow(field: "capability.wire2", frozen: "wire2",
                                today: ProximityNamespace.fernlet.family.vocabulary.capabilities.wire2),
            capability(.heartsAway, "heartsAway"),
            // Road trips (World-RoadTrip-Spec PR 2, 2026-11-10): a NEW row.
            capability(.roadTrip, "roadTrip"),
            // Households (household step 2c, 2026-12-04): a NEW row, declared last.
            capability(.household, "household"),
            // Recipes and workouts over a hangout's link (2026-12-17): a NEW row, declared last.
            capability(.shares, "shares")
        ]
    }

    /// The coordinator's receive bounds on a peer's capability list: twice the count of
    /// `.fernlet`'s capability tokens, and its own cut. The count moved 18 -> 20 on 2026-11-10, 20 -> 22 on
    /// 2026-12-04 and 22 -> 24 on 2026-12-17, each a decision and not a re-pin: ProximityKit's coordinator keeps twice
    /// its host's known tokens, road trips made them ten, households eleven, and shares over a hangout's link twelve.
    static var capabilityBoundNumbers: [VocabularyGoldenNumber] {
        [
            VocabularyGoldenNumber(field: "capability.maxAdvertised", frozen: 24,
                                   today: ProximityCoordinator.maxAdvertisedCapabilities(
                                       in: ProximityNamespace.fernlet.family.vocabulary.capabilities)),
            VocabularyGoldenNumber(field: "capability.maxTokenLength", frozen: 32,
                                   today: ProximityCoordinator.maxCapabilityTokenLength)
        ]
    }

    /// A capability row: the field names the case, today's accessor is its `rawValue`.
    private static func capability(_ capability: ProximityCapability, _ frozen: String) -> VocabularyGoldenRow {
        VocabularyGoldenRow(field: "capability.\(capability)", frozen: frozen, today: capability.rawValue)
    }

    /// The table is exactly `ProximityCapability`'s cases, and every token is its frozen spelling.
    @Test func everyCapabilityIsItsFrozenSpelling() {
        let rows = Self.capabilityRows
        #expect(rows.count == ProximityCapability.allCases.count, "\(ProximityCapability.allCases.count) capabilities")
        #expect(Set(rows.map(\.frozen)) == Set(ProximityCapability.allCases.map(\.rawValue)))
        #expect(Self.expectFrozen(rows) == 12)
        // R2: bounded by the twelve rows.
        for row in rows {
            #expect(ProximityCapability(rawValue: row.frozen).map { "capability.\($0)" } == row.field,
                    "\(row.frozen) does not decode to \(row.field)")
        }
    }

    /// The bounds' two numbers, and by behaviour the cut: an introduction listing 30 tokens of 40
    /// characters leaves the coordinator holding the first 24, each cut to its first 32 characters.
    @Test func theCoordinatorKeepsTwentyFourTokensEachCutToThirtyTwoCharacters() async throws {
        #expect(Self.expectFrozen(Self.capabilityBoundNumbers) == 2)
        let kept = Self.frozenNumber("capability.maxAdvertised")
        let length = Self.frozenNumber("capability.maxTokenLength")
        let advertised = (0..<30).map {
            String(format: "capability-token-%02d-", $0).padding(toLength: 40, withPad: "x", startingAt: 0)
        }
        let rig = try VocabularyCoordinatorRig()
        defer { rig.forgetKeychainRows() }
        let body = VocabularyCoordinatorRig.IntroductionBody(rangingMode: "rssi", capabilities: advertised)
        let peer = try await rig.handshake(payload: JSONEncoder().encode(body))
        await rig.coordinator.cancel()
        let built = try #require(peer, "the handshake reached the manual-commit gate")
        let held = try #require(built.capabilities, "the coordinator dropped the list")
        #expect(held == advertised.prefix(kept).map { String($0.prefix(length)) }, "the coordinator kept \(held)")
    }

    /// A peer whose introduction carries NO capability list is treated as supporting photos and
    /// nothing else — where `PeerIdentity` decides it, on the identity the coordinator builds from
    /// such an introduction, and where the mesh's seats decide it, each asked under `.fernlet`'s
    /// capabilities, whose legacy assumption they apply. An empty list is not that peer.
    @Test func aPeerWithNoCapabilityListSupportsExactlyPhotos() async throws {
        let photos = Self.frozen("capability.photos")
        let fernlet = ProximityNamespace.fernlet.family.vocabulary.capabilities
        let legacy = Self.peerIdentity(capabilities: nil)
        let empty = Self.peerIdentity(capabilities: [])
        // R2: bounded by the twelve capabilities.
        for capability in ProximityCapability.allCases {
            #expect(legacy.supports(capability, in: fernlet) == (capability.rawValue == photos),
                    "a legacy peer and \(capability)")
            #expect(!empty.supports(capability, in: fernlet), "a peer that listed nothing supports \(capability)")
        }
        let rig = try VocabularyCoordinatorRig()
        defer { rig.forgetKeychainRows() }
        let quiet = VocabularyCoordinatorRig.IntroductionBody(rangingMode: "rssi", capabilities: nil)
        let peer = try await rig.handshake(payload: JSONEncoder().encode(quiet))
        await rig.coordinator.cancel()
        let built = try #require(peer, "the handshake reached the manual-commit gate")
        #expect(built.capabilities == nil, "an introduction with no list built \(built.capabilities ?? [])")
        let mesh = MeshNameWithholdingRig()
        #expect(!mesh.manager.slots.isEmpty, "the mesh rig seats its peers")
        // R2: bounded by the rig's three seats × twelve capabilities.
        for slot in mesh.manager.slots {
            #expect(slot.peerCapabilities == nil, "the rig's seats carry no list")
            for capability in ProximityCapability.allCases {
                #expect(slot.supports(capability, in: fernlet) == (capability.rawValue == photos),
                        "a legacy seat and \(capability)")
            }
        }
    }

    /// `wire2`'s role: a coordinator whose peer advertised the `wire2` token frames every body it
    /// seals (a frame tag, padded, which only a `.wire2` open undoes), and one whose peer did not
    /// seals the body as it is.
    @Test func aSessionBetweenTwoWire2PeersFramesItsSealedBodies() async throws {
        let body = Data(#"{"name":"Soup"}"#.utf8)
        let framed = try await Self.sealedBody(body, peerAdvertising: [Self.frozen("capability.wire2")])
        let plain = try await Self.sealedBody(body, peerAdvertising: [])
        #expect(SealedPayloadFraming.hasFrameTag(framed.legacy) && framed.legacy != body,
                "a wire2 peer was sent an unframed body: \(Self.hex(framed.legacy.prefix(8)))")
        #expect(framed.wire2 == body, "the wire2 open did not recover the body")
        #expect(plain.legacy == body, "a peer without wire2 was sent a framed body: \(Self.hex(plain.legacy.prefix(8)))")
    }

    /// Runs a `.fernlet` session to the commit with a peer advertising `capabilities`, has the
    /// coordinator send `body` sealed, and opens what it sent as a legacy and as a wire2 receiver would.
    private static func sealedBody(
        _ body: Data, peerAdvertising capabilities: [String]
    ) async throws -> (legacy: Data, wire2: Data) {
        try await sealedBody(body, peerAdvertising: capabilities, under: .fernlet)
    }

    /// Runs a session under `namespace` to the commit with a peer advertising `capabilities` (nil: an
    /// introduction with no list at all), has the coordinator send `body` sealed, and opens what it
    /// sent as a legacy and as a wire2 receiver would.
    private static func sealedBody(
        _ body: Data, peerAdvertising capabilities: [String]?, under namespace: ProximityNamespace
    ) async throws -> (legacy: Data, wire2: Data) {
        let rig = try VocabularyCoordinatorRig(namespace: namespace)
        defer { rig.forgetKeychainRows() }
        let introduction = VocabularyCoordinatorRig.IntroductionBody(rangingMode: "rssi", capabilities: capabilities)
        let peer = try await rig.handshake(payload: JSONEncoder().encode(introduction))
        _ = try #require(peer, "the handshake reached the manual-commit gate")
        await rig.coordinator.commitManualProximity()
        try await rig.coordinator.sendPayload(
            payloadTypeToken: PayloadType.recipeShare.rawValue, summary: PayloadSummary(title: "Recipe share"),
            payload: body, sealed: true)
        let envelopes = try rig.sentEnvelopes()
        await rig.coordinator.cancel()
        let sent = try #require(envelopes.last(where: { $0.payloadType == .recipeShare }), "the body was never sent")
        let from = sent.senderKeyAgreementPublicKey
        let legacy = try rig.remoteIdentity.open(sent.payload, from: from, format: .legacy)
        let wire2 = try rig.remoteIdentity.open(sent.payload, from: from, format: .wire2)
        return (legacy, wire2)
    }

    /// A handshake-verified identity with `capabilities` and nothing else of interest.
    private static func peerIdentity(capabilities: [String]?) -> ProximityCoordinator.PeerIdentity {
        ProximityCoordinator.PeerIdentity(
            id: UUID(), displayName: "", signingPublicKey: Data(repeating: 0x01, count: 32),
            keyAgreementPublicKey: Data(repeating: 0x02, count: 32), fingerprint: "0102030405060708",
            rangingMode: .rssi, firstSeenAt: Date(timeIntervalSince1970: 1_700_000_000), capabilities: capabilities)
    }

    /// The coordinator reads its capability rules off its identity's namespace, never off Fernlet's
    /// capability type. Under a namespace that differs from `.fernlet` in its capabilities alone —
    /// three tokens of its own, the second its wire2 token, and a peer that lists none taken to
    /// support the first two — the coordinator keeps twice three of a peer's tokens (each cut to 32
    /// characters), frames the bodies it seals for a peer that advertised THAT wire2 token and for a
    /// peer that listed nothing, and seals the body as it is for a peer that advertised Fernlet's.
    @Test func theCoordinatorReadsItsCapabilityRulesOffItsIdentitysNamespace() async throws {
        let namespace = Self.renamedCapabilitiesNamespace()
        #expect(namespace.soundness == .sound, "the renamed namespace is unsound: \(namespace.soundness)")
        let capabilities = namespace.family.vocabulary.capabilities
        let length = Self.frozenNumber("capability.maxTokenLength")
        let advertised = (0..<30).map {
            String(format: "golden-capability-%02d-", $0).padding(toLength: 40, withPad: "x", startingAt: 0)
        }
        let rig = try VocabularyCoordinatorRig(namespace: namespace)
        defer { rig.forgetKeychainRows() }
        let introduction = VocabularyCoordinatorRig.IntroductionBody(rangingMode: "rssi", capabilities: advertised)
        let peer = try await rig.handshake(payload: JSONEncoder().encode(introduction))
        await rig.coordinator.cancel()
        let built = try #require(peer, "the handshake reached the manual-commit gate")
        let held = try #require(built.capabilities, "the coordinator dropped the list")
        #expect(held == advertised.prefix(2 * capabilities.known.count).map { String($0.prefix(length)) },
                "the coordinator kept \(held.count) tokens: \(held)")
        let soup = Data(#"{"name":"Soup"}"#.utf8)
        let own = try await Self.sealedBody(soup, peerAdvertising: [capabilities.wire2], under: namespace)
        let legacy = try await Self.sealedBody(soup, peerAdvertising: nil, under: namespace)
        let fernlets = try await Self.sealedBody(soup, peerAdvertising: [Self.frozen("capability.wire2")], under: namespace)
        #expect(SealedPayloadFraming.hasFrameTag(own.legacy) && own.wire2 == soup,
                "a peer advertising this namespace's wire2 token was sent \(Self.hex(own.legacy.prefix(8)))")
        #expect(SealedPayloadFraming.hasFrameTag(legacy.legacy) && legacy.wire2 == soup,
                "a peer this namespace assumes wire2 of was sent \(Self.hex(legacy.legacy.prefix(8)))")
        #expect(fernlets.legacy == soup, "a peer advertising only Fernlet's token was sent \(Self.hex(fernlets.legacy.prefix(8)))")
    }

    /// The mesh frames the bodies it seals for a slot by its host's wire2 token. A manager over a host
    /// of `.fernlet` frames the catalog it seals for a peer that advertised the frozen `wire2`; over a
    /// host of the namespace whose capabilities alone are its own it frames the catalog for a peer that
    /// advertised THAT namespace's wire2 token, and seals it as it is for a peer that advertised only
    /// Fernlet's: the same slot but for the one token.
    @Test func theMeshFramesItsSealedSendsByItsHostsWire2Token() async throws {
        let fernletToken = Self.frozen("capability.wire2")
        let renamed = Self.renamedCapabilitiesNamespace()
        let renamedToken = renamed.family.vocabulary.capabilities.wire2
        let underFernlet = try await Self.sealedCatalog(underHostOf: .fernlet, peerAdvertising: fernletToken)
        let ownToken = try await Self.sealedCatalog(underHostOf: renamed, peerAdvertising: renamedToken)
        let fernletsToken = try await Self.sealedCatalog(underHostOf: renamed, peerAdvertising: fernletToken)
        #expect(SealedPayloadFraming.hasFrameTag(underFernlet),
                "a manager of .fernlet sealed \(Self.hex(underFernlet.prefix(8))) for a wire2 peer")
        #expect(SealedPayloadFraming.hasFrameTag(ownToken),
                "a manager of another namespace sealed \(Self.hex(ownToken.prefix(8))) for a peer advertising its token")
        #expect(fernletsToken.first == UInt8(ascii: "{"),
                "a manager of another namespace framed \(Self.hex(fernletsToken.prefix(8))) for a peer advertising Fernlet's")
    }

    /// `.fernlet` with its capabilities alone replaced: three tokens of its own, the second its wire2
    /// token, and a peer that lists none taken to support the first two.
    static func renamedCapabilitiesNamespace() -> ProximityNamespace {
        fernletReplacing(capabilities: ProximityNamespace.Capabilities(
            known: ["golden-snapshots", "golden-framing", "golden-extras"], wire2: "golden-framing",
            assumedForLegacyPeers: ["golden-snapshots", "golden-framing"]))
    }

    /// The clothing catalog Fernlet's mesh composition over a scratch host of `namespace` seals for a
    /// committed slot whose peer advertised `shop` and `wire2Token`, opened as a legacy receiver would,
    /// so a body sealed in the wire2 framing keeps its frame tag. The shop is the composition's since
    /// plan step A0.5.6, so the composition is built (the rig's `FernletMeshRig`) and its mesh seals
    /// the catalog the shop's exchange sends at the commit. The mesh runs on a fake radio with its
    /// identity and the peer's on throwaway services; the host's root and seal-key rows and both
    /// identities' rows are removed before this returns.
    static func sealedCatalog(
        underHostOf namespace: ProximityNamespace, peerAdvertising wire2Token: String
    ) async throws -> Data {
        let host = ScratchNamespaceHost(namespace: namespace)
        defer { withExtendedLifetime(host) { host.tearDown() } }   // `MeshNetworkManager.store` is `unowned`
        let services = [isolatedIdentityService(), isolatedIdentityService()]
        defer { services.forEach { KeychainItem.deleteAll(service: $0) } }
        let local = IdentityService(namespace: namespace, keychainService: services[0])
        let peer = IdentityService(namespace: namespace, keychainService: services[1])
        try peer.ensureProvisioned()
        let features = FernletMeshRig.features(store: host, transport: FakeMeshTransportSession(), identity: local)
        let manager = features.mesh
        let network = FakePeerNetwork()
        let link = network.addEndpoint(named: "vocabulary-mesh-peer")
        let capabilities = [frozen("capability.shop"), wire2Token]
        manager.addSlotForTesting(
            coordinator: ProximityCoordinator(
                identity: local, transport: MockMultipeerTransport(), ranging: MockRangingProvider(),
                replayCache: ReplayCache(), displayName: VocabularyCoordinatorRig.displayName, timeoutSeconds: 0),
            peer: link.handle, fingerprint: peer.localFingerprint,
            verifiedKeyAgreementPublicKey: peer.localKeyAgreementPublicKey, peerCapabilities: capabilities,
            channel: link.transport)
        features.clothingShop.isSharingEnabledProvider = { true }
        features.clothingShop.localCatalogProvider = {
            ClothingCatalogPayload(designerID: UUID(), displayName: VocabularyCoordinatorRig.displayName, items: [])
        }
        let slot = try #require(manager.slots.first, "the manager seated the slot")
        manager.noteSlotCommittedForShop(slot: slot, identity: ProximityCoordinator.PeerIdentity(
            id: slot.id, displayName: VocabularyCoordinatorRig.displayName, signingPublicKey: peer.localSigningPublicKey,
            keyAgreementPublicKey: peer.localKeyAgreementPublicKey, fingerprint: peer.localFingerprint,
            rangingMode: .rssi, firstSeenAt: at(0), capabilities: capabilities))
        let catalogToken = frozen("payloadType.clothingCatalog")
        let catalog = {
            link.transport.sentFrames.lazy
                .compactMap { try? JSONDecoder().decode(ProximityIdentityEnvelope.self, from: $0.data) }
                .first { $0.payloadTypeToken == catalogToken }
        }
        await VocabularyCoordinatorRig.settle { catalog() != nil }
        withExtendedLifetime(features) {}   // the shop's sends hold its exchange weakly, the exchange the mesh
        let sent = try #require(catalog(), "the manager never sent its catalog")
        return try peer.open(sent.payload, from: sent.senderKeyAgreementPublicKey, format: .legacy)
    }

    // MARK: Group 4 — the session enums

    /// `ProximityMode`, persisted in the trust vault and the session log; the labels of the
    /// connection policies Fernlet runs its connections under (ProximityKit 0.5.0; its `ProximitySessionMode`
    /// until then), which the coordinator writes into the pairing-started audit Fernlet persists and which
    /// Fernlet reads back as a `ProximityMode` (both held to the same spellings); and ProximityKit's `ProximityRole` and
    /// `ProximityRangingMode`, which the session log persists as copies of its own (held to these
    /// spellings below), the ranging mode also signed into every introduction's body.
    static var sessionEnumRows: [VocabularyGoldenRow] {
        [
            VocabularyGoldenRow(field: "mode.trainer", frozen: "trainer", today: ProximityMode.trainer.rawValue),
            VocabularyGoldenRow(field: "mode.friend", frozen: "friend", today: ProximityMode.friend.rawValue),
            VocabularyGoldenRow(field: "sessionMode.trainer", frozen: "trainer",
                                today: ProximityConnectionPolicy.trainer.label),
            VocabularyGoldenRow(field: "sessionMode.friend", frozen: "friend",
                                today: ProximityConnectionPolicy.friendWhenClose.label),
            VocabularyGoldenRow(field: "role.advertiser", frozen: "advertiser", today: ProximityRole.advertiser.rawValue),
            VocabularyGoldenRow(field: "role.browser", frozen: "browser", today: ProximityRole.browser.rawValue),
            VocabularyGoldenRow(field: "rangingMode.uwb", frozen: "uwb", today: ProximityRangingMode.uwb.rawValue),
            VocabularyGoldenRow(field: "rangingMode.rssi", frozen: "rssi", today: ProximityRangingMode.rssi.rawValue),
            VocabularyGoldenRow(field: "rangingMode.none", frozen: "none", today: ProximityRangingMode.none.rawValue)
        ]
    }

    /// Every value both ways: the case spells the literal, and the literal decodes to the case. And
    /// every policy Fernlet states is labelled with a frozen literal that `ProximityMode.init?(policyLabel:)`
    /// reads back as the mode it always was, so the audits and logs that keep one hold the bytes they did.
    @Test func everySessionEnumIsItsFrozenSpellingBothWays() {
        #expect(Self.expectFrozen(Self.sessionEnumRows) == 9)
        #expect(ProximityMode(rawValue: Self.frozen("mode.trainer")) == .trainer)
        #expect(ProximityMode(rawValue: Self.frozen("mode.friend")) == .friend)
        let policies: [(ProximityConnectionPolicy, ProximityMode, String)] = [
            (.trainer, .trainer, "sessionMode.trainer"), (.friendWhenClose, .friend, "sessionMode.friend"),
            (.friendOnceVerified, .friend, "sessionMode.friend"), (.householdCatchUp, .friend, "sessionMode.friend")
        ]
        // R2: bounded by Fernlet's four policies.
        for (policy, persisted, field) in policies {
            #expect(policy.label == Self.frozen(field), "a policy's label moved off \(field): \(policy.label)")
            #expect(ProximityMode(policyLabel: policy.label) == persisted, "\(field): the label reads as another mode")
        }
        #expect(ProximityRole(rawValue: Self.frozen("role.advertiser")) == .advertiser)
        #expect(ProximityRole(rawValue: Self.frozen("role.browser")) == .browser)
        #expect(ProximityRangingMode(rawValue: Self.frozen("rangingMode.uwb")) == .uwb)
        #expect(ProximityRangingMode(rawValue: Self.frozen("rangingMode.rssi")) == .rssi)
        #expect(ProximityRangingMode(rawValue: Self.frozen("rangingMode.none")) == ProximityRangingMode.none)
    }

    /// Fernlet's persisted session log keeps its own copies of the role and the ranging mode
    /// (`ConnectionSessionLog.Role` and `ConnectionSessionLog.RangingMode`): FernletDomainModel sits
    /// below ProximityKit and cannot name its enums. Each copy spells, case for case, the frozen
    /// literal ProximityKit's enum spells, and the literal decodes back to the same case. Group 11's
    /// session-log golden holds the JSON the copies write.
    @Test func theSessionLogsOwnRoleAndRangingModeSpellTheFrozenValues() {
        let roles: [(ConnectionSessionLog.Role, ProximityRole, String)] = [
            (.advertiser, .advertiser, "role.advertiser"), (.browser, .browser, "role.browser")
        ]
        // R2: bounded by the two roles.
        for (logged, reported, field) in roles {
            #expect(logged.rawValue == Self.frozen(field), "the log's \(field) spells \(logged.rawValue)")
            #expect(logged.rawValue == reported.rawValue, "the log's \(field) is not ProximityKit's")
            #expect(ConnectionSessionLog.Role(rawValue: Self.frozen(field)) == logged)
        }
        let modes: [(ConnectionSessionLog.RangingMode, ProximityRangingMode, String)] = [
            (.uwb, .uwb, "rangingMode.uwb"), (.rssi, .rssi, "rangingMode.rssi"), (.none, .none, "rangingMode.none")
        ]
        // R2: bounded by the three ranging modes.
        for (logged, reported, field) in modes {
            #expect(logged.rawValue == Self.frozen(field), "the log's \(field) spells \(logged.rawValue)")
            #expect(logged.rawValue == reported.rawValue, "the log's \(field) is not ProximityKit's")
            #expect(ConnectionSessionLog.RangingMode(rawValue: Self.frozen(field)) == logged)
        }
    }

    // MARK: Group 5 — the membership record kinds

    /// The four record kinds. Three are spelled like a signature label and the admission kind is
    /// not; ProximityNamespaceGoldenTests group 3 holds those three equal to their labels and the
    /// fourth by literal. Each kind's token is hashed into the signed inventory digest, kind first,
    /// and is read off the record kinds of the family the digest is handed.
    static var recordKindRows: [VocabularyGoldenRow] {
        [
            recordKind(.admission, "fernlet.mesh.member-admission.v1"),
            recordKind(.departure, "fernlet.mesh.member-departure.v1"),
            recordKind(.removal, "fernlet.mesh.member-removal.v1"),
            recordKind(.termination, "fernlet.mesh.terminated.v1")
        ]
    }

    /// A record-kind row: the field names the case, today's accessor is the case's token in
    /// `.fernlet`'s record kinds, the read the inventory digest makes.
    private static func recordKind(_ kind: MeshMembershipRecordKind, _ frozen: String) -> VocabularyGoldenRow {
        VocabularyGoldenRow(field: "recordKind.\(kind)", frozen: frozen,
                            today: kind.token(in: ProximityNamespace.fernlet.family.vocabulary.statedRecordKinds))
    }

    /// The table is exactly the kinds, and every kind is its frozen spelling.
    @Test func everyRecordKindIsItsFrozenSpelling() {
        let kinds = ProximityNamespace.fernlet.family.vocabulary.statedRecordKinds
        #expect(Self.recordKindRows.count == MeshMembershipRecordKind.allCases.count)
        #expect(Set(Self.recordKindRows.map(\.frozen)) == Set(MeshMembershipRecordKind.allCases.map { $0.token(in: kinds) }))
        #expect(Self.expectFrozen(Self.recordKindRows) == 4)
    }

    /// The digest lists a ledger's records kind first, by the kind token's bytes: the fixture's
    /// instants run opposite to its kinds, and the order that comes out is the kinds' — the frozen
    /// tokens sorted bytewise — not the clock's.
    @Test func theDigestOrdersRecordsByKindTokenBeforeTime() {
        let identities = MeshInventoryDigest.identities(
            in: Self.fourKindLedger(), recordKinds: ProximityNamespace.fernlet.family.vocabulary.statedRecordKinds)
        let byBytes = Self.recordKindRows.map(\.frozen).sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
        #expect(identities.map(\.kindToken) == byBytes, "the digest's kind order is \(identities.map(\.kindToken))")
        let instants = identities.map(\.occurredAt)
        #expect(instants == instants.sorted(by: >), "the fixture no longer runs its instants against its kinds")
    }

    /// One known answer for the inventory digest over a ledger holding one record of each kind: the
    /// preimage `canonicalInventoryDigestBytes(for:in: .fernlet)` writes over the identities tagged
    /// with `.fernlet`'s record kinds, and the records hash the digest takes of it under `.fernlet`'s
    /// family. (`MeshMembershipEventGoldenTests` pins the one-admission ledger's hash.)
    @Test func aLedgerOfOneRecordPerKindDigestsToItsKnownAnswer() {
        let ledger = Self.fourKindLedger()
        let identities = MeshInventoryDigest.identities(
            in: ledger, recordKinds: ProximityNamespace.fernlet.family.vocabulary.statedRecordKinds)
        let preimage = canonicalInventoryDigestBytes(for: identities, in: .fernlet)
        #expect(Self.hex(preimage) == Self.fourKindPreimageHex, "actual preimage hex = \(Self.hex(preimage))")
        let digest = MeshInventoryDigest(meshID: Self.uuid("1F1F1F1F-2E2E-4D4D-8C8C-0B0B0B0B0B0B"),
                                         ledger: ledger, family: ProximityNamespace.fernlet.family)
        #expect(Self.hex(digest.recordsHash) == Self.fourKindRecordsHashHex,
                "actual records hash = \(Self.hex(digest.recordsHash))")
        let counts: [Int] = [digest.admissionCount, digest.departureCount, digest.removalCount, digest.terminationCount]
        #expect(counts == [1, 1, 1, 1], "the digest counts \(counts) records per kind")
    }

    /// lp(`fernlet.mesh.inventory-digest.hash.v1`) ‖ u64 4 ‖ per record, in kind order:
    /// lp(kind) ‖ lp(member) ‖ i64 seconds ‖ lp(author) ‖ lp(signature).
    static let fourKindPreimageHex = [
        "00000000000000256665726e6c65742e6d6573682e696e76656e746f72792d6469676573742e686173682e7631000000",
        "000000000400000000000000206665726e6c65742e6d6573682e6d656d6265722d61646d697373696f6e2e7631000000",
        "000000000b66702d61646d6974746564000000006553f1f0000000000000000b66702d61646d69747465720000000000",
        "000004a1a1a1a100000000000000206665726e6c65742e6d6573682e6d656d6265722d6465706172747572652e763100",
        "0000000000000b66702d6465706172746564000000006553f1b4000000000000000b66702d6465706172746564000000",
        "0000000004d1d1d1d1000000000000001e6665726e6c65742e6d6573682e6d656d6265722d72656d6f76616c2e763100",
        "0000000000000a66702d72656d6f766564000000006553f178000000000000000a66702d74616c6c6965720000000000",
        "000004e1e1e1e1000000000000001a6665726e6c65742e6d6573682e7465726d696e617465642e763100000000000000",
        "0866702d66696e616c000000006553f13c000000000000000866702d66696e616c0000000000000004f1f1f1f1"
    ].joined()

    /// SHA-256 of ``fourKindPreimageHex``'s bytes.
    static let fourKindRecordsHashHex = "8289ac71f5efc08a63c689d44fc4ece8e2fdc9459aca219a62d274315985b975"

    /// One record of each kind, their instants in the REVERSE of the kind order (the termination
    /// earliest), so a digest that sorted by time would write a different preimage.
    static func fourKindLedger() -> MeshMembershipLedger {
        let meshID = uuid("1F1F1F1F-2E2E-4D4D-8C8C-0B0B0B0B0B0B")
        let admission = SignedAdmissionRecord(token: MeshAdmissionToken(
            meshID: meshID, joinerFingerprint: "fp-admitted", joinerSigningPublicKey: Data(repeating: 0x0A, count: 32),
            admitterFingerprint: "fp-admitter", grantedAt: at(240), expiresAt: at(7_440),
            admitterSigningPublicKey: Data(repeating: 0x0B, count: 32), admitterSignature: Data(repeating: 0xA1, count: 4)))
        let departure = SignedDepartureRecord(meshID: meshID, memberFingerprint: "fp-departed", occurredAt: at(180),
                                              signature: Data(repeating: 0xD1, count: 4))
        let removal = SignedRemovalRecord(meshID: meshID, memberFingerprint: "fp-removed",
                                          proposalID: uuid("2A2A2A2A-3B3B-4C4C-8D8D-0E0E0E0E0E0E"),
                                          voterFingerprints: ["fp-a", "fp-b"], occurredAt: at(120),
                                          authorFingerprint: "fp-tallier", signature: Data(repeating: 0xE1, count: 4))
        let termination = SignedTerminationRecord(meshID: meshID, memberFingerprint: "fp-final",
                                                  rosterAtSigning: ["fp-final", "fp-a"], occurredAt: at(60),
                                                  signature: Data(repeating: 0xF1, count: 4))
        return MeshMembershipLedger(
            admissions: MeshMembershipRecordSet([admission]), departures: MeshMembershipRecordSet([departure]),
            removals: MeshMembershipRecordSet([removal]), terminations: MeshMembershipRecordSet([termination]))
    }

    /// The digest's consumers tag every record with the record kinds of the family they hold, never
    /// a constant. Under a namespace that differs from `.fernlet` in its record kinds and routed types
    /// alone, the fixture's records are tagged with that namespace's kind tokens in their own byte
    /// order (removal, admission, termination, departure: neither Fernlet's kind order nor the
    /// fixture's time order), so the records hash leaves the known answer though every label is
    /// `.fernlet`'s; an identity of that namespace signs the same digest a verifier holding its family
    /// computes, and a verifier holding `.fernlet`'s family over the same ledger finds it different.
    @Test func theDigestTagsRecordsWithTheKindsOfTheFamilyItHolds() throws {
        let renamed = Self.renamedMeshTokensNamespace()
        #expect(renamed.soundness == .sound, "the renamed namespace is unsound: \(renamed.soundness)")
        let kinds = renamed.family.vocabulary.statedRecordKinds
        let ledger = Self.fourKindLedger()
        let tags = MeshInventoryDigest.identities(in: ledger, recordKinds: kinds).map(\.kindToken)
        #expect(tags == [kinds.removal, kinds.admission, kinds.termination, kinds.departure],
                "the renamed namespace's kinds tag the records \(tags)")
        let meshID = Self.uuid("1F1F1F1F-2E2E-4D4D-8C8C-0B0B0B0B0B0B")
        let digest = MeshInventoryDigest(meshID: meshID, ledger: ledger, family: renamed.family)
        #expect(Self.hex(digest.recordsHash) != Self.fourKindRecordsHashHex,
                "the renamed kinds hash the ledger to Fernlet's known answer")
        let service = Self.isolatedIdentityService()
        defer { KeychainItem.deleteAll(service: service) }
        let member = IdentityService(namespace: renamed, keychainService: service)
        try member.ensureProvisioned()
        let signed = try MeshInventoryDigestPayload.signed(meshID: meshID, ledger: ledger, identity: member)
        #expect(signed.digest == digest, "an identity of the renamed namespace digests the ledger otherwise")
        let own = MeshMembershipRecordVerifier(meshID: meshID, ledger: ledger, family: renamed.family)
        let fernlets = MeshMembershipRecordVerifier(meshID: meshID, ledger: ledger, family: ProximityNamespace.fernlet.family)
        #expect(own.matchesLocalInventory(signed.digest), "a verifier holding the signer's family digests the ledger otherwise")
        #expect(!fernlets.matchesLocalInventory(signed.digest), "a verifier holding Fernlet's family matched another's kinds")
    }

    /// `.fernlet` with its membership record kinds and routed types replaced by tokens of its own and
    /// nothing else changed, so a consumer that took a record kind or a routed type from anywhere but
    /// the family it holds would read Fernlet's where this namespace's belongs (groups 5 and 6). The
    /// record kinds sort removal, admission, termination, departure by their bytes.
    static func renamedMeshTokensNamespace() -> ProximityNamespace {
        let fernlet = ProximityNamespace.fernlet
        let vocabulary = fernlet.family.vocabulary
        return ProximityNamespace(
            family: ProximityNamespace.Family(
                purposes: fernlet.family.purposes,
                radios: fernlet.family.radios,
                verifyQR: fernlet.family.verifyQR,
                vocabulary: ProximityNamespace.Vocabulary(
                    session: vocabulary.session, payloads: vocabulary.payloads, capabilities: vocabulary.capabilities,
                    membershipRecordKinds: ProximityNamespace.MembershipRecordKinds(
                        admission: "golden.kind.b-admitted.v1", departure: "golden.kind.d-departed.v1",
                        removal: "golden.kind.a-removed.v1", termination: "golden.kind.c-ended.v1"),
                    routedTypes: ProximityNamespace.RoutedTypes(
                        photo: "golden.routed.picture.v1", tempMessage: "golden.routed.note.v1",
                        heart: "golden.routed.wave.v1", control: "golden.routed.signal.v1"),
                    mesh: vocabulary.statedMesh)),
            installation: fernlet.installation)
    }

    // MARK: Group 6 — the routed types

    /// The four routed-type tokens — the three the registry carries rows for, and the reserved
    /// `control` one — read off `.fernlet`'s routed types, which the registry builds its rows from.
    /// `MeshRoutedAckStageTests` pins the same spellings, and `MeshRoutedTypeRegistryTests` the
    /// registry's tokens and every column of its three rows.
    static var routedTypeRows: [VocabularyGoldenRow] {
        let routed = ProximityNamespace.fernlet.family.vocabulary.statedRoutedTypes
        return [
            VocabularyGoldenRow(field: "routedType.photo", frozen: "fernlet.mesh.routed-type.photo.v1",
                                today: routed.photo),
            VocabularyGoldenRow(field: "routedType.tempMessage", frozen: "fernlet.mesh.routed-type.temp-message.v1",
                                today: routed.tempMessage),
            VocabularyGoldenRow(field: "routedType.heart", frozen: "fernlet.mesh.routed-type.heart.v1",
                                today: routed.heart),
            VocabularyGoldenRow(field: "routedType.control", frozen: "fernlet.mesh.routed-type.control.v1",
                                today: routed.control)
        ]
    }

    /// The heart row's cap: framed header 8 + 512, seal overhead 5 + 12 + 16 = 553 bytes. The photo
    /// row's 10 551 337 (`MeshRoutedTypeRegistryTests`) and the text row's 9 065
    /// (`MeshRoutedTextBodyTests`) already have literal pins; the heart row's had only its formula.
    static var routedTypeNumbers: [VocabularyGoldenNumber] {
        [VocabularyGoldenNumber(field: "routedType.heart.maxItemByteCount", frozen: 553,
                                today: registeredCap(ProximityNamespace.fernlet.family.vocabulary.statedRoutedTypes.heart))]
    }

    /// The cap of `.fernlet`'s registry for `token`, or -1 when it has no row.
    private static func registeredCap(_ token: String) -> Int {
        let registry = MeshRoutedTypeRegistry.increment1(ProximityNamespace.fernlet.family.vocabulary.statedRoutedTypes)
        return registry.entry(for: token).map { Int(clamping: $0.maxItemByteCount) } ?? -1
    }

    /// Every routed-type token is its frozen spelling, and the heart row's cap its frozen bytes.
    @Test func everyRoutedTypeTokenAndTheHeartCapIsFrozen() {
        #expect(Self.expectFrozen(Self.routedTypeRows) == 4)
        #expect(Self.expectFrozen(Self.routedTypeNumbers) == 1)
    }

    /// The registry and its ack-stage projection take every row's token from the routed types they
    /// are handed and nothing else. Built from `.fernlet`'s, the registry holds exactly the three
    /// frozen tokens, each as its named row (``fernletRoutedRows(_:)``: the photo and heart rows the
    /// engine keeps resident and registers its built-ins under and mints under, plan step A0.5.2, and
    /// the temporary-message row FernletSocial declares through its host, plan step A0.5.9); built from
    /// a namespace whose record kinds and routed types alone are its own, it holds that namespace's
    /// three and none of Fernlet's, every row otherwise the very row Fernlet's registry holds under
    /// the same name, and the projection keys the same stages by them. The control type has no row
    /// under either.
    @Test func theRegistryIsBuiltFromTheRoutedTypesItIsHanded() throws {
        let fernlet = ProximityNamespace.fernlet.family.vocabulary.statedRoutedTypes
        let shipped = MeshRoutedTypeRegistry.increment1(fernlet)
        let frozen = ["routedType.photo", "routedType.tempMessage", "routedType.heart"].map { Self.frozen($0) }
        let resident = Self.fernletRoutedRows(fernlet)
        #expect(shipped.tokens == Set(frozen), "Fernlet's registry holds \(shipped.tokens.sorted())")
        #expect(resident.map(\.token) == frozen, "Fernlet's rows are named under other tokens")
        #expect(resident.allSatisfy { shipped.entry(for: $0.token) == $0 }, "Fernlet's registry is not its resident rows")
        let renamed = Self.renamedMeshTokensNamespace().family.vocabulary.statedRoutedTypes
        let other = MeshRoutedTypeRegistry.increment1(renamed)
        let stages = MeshRoutedAckStageTable.increment1(renamed)
        let theirs = [renamed.photo, renamed.tempMessage, renamed.heart]
        #expect(other.tokens == Set(theirs), "another namespace's registry holds \(other.tokens.sorted())")
        #expect(Self.fernletRoutedRows(renamed).map(\.token) == theirs, "its rows are named under other tokens")
        // R2: bounded by the three rows.
        for (token, twinToken) in zip(theirs, frozen) {
            let twin = try #require(shipped.entry(for: twinToken), "Fernlet's registry has no \(twinToken) row")
            let expected = MeshRoutedTypeEntry(
                token: token, maxItemByteCount: twin.maxItemByteCount, destinations: twin.destinations,
                relayRetention: twin.relayRetention, finalAck: twin.finalAck, expiry: twin.expiry,
                contentScope: twin.contentScope)
            #expect(other.entry(for: token) == expected, "the \(token) row is not Fernlet's \(twinToken) row")
            #expect(other.entry(for: twinToken) == nil && stages.stage(for: twinToken) == nil, "\(twinToken) is registered")
            #expect(stages.stage(for: token) == twin.finalAck, "the projection stages \(token) otherwise")
        }
        let shippedStages = MeshRoutedAckStageTable.increment1(fernlet)
        #expect(shipped.entry(for: fernlet.control) == nil && shippedStages.stage(for: fernlet.control) == nil,
                "Fernlet's control type is registered")
        #expect(other.entry(for: renamed.control) == nil && stages.stage(for: renamed.control) == nil,
                "another namespace's control type is registered")
    }

    /// Fernlet's three routed rows by name, in the order the registry declared them — photo,
    /// temporary message, heart — built from `routedTypes`: FernletSocial's photo, text and heart rows
    /// (`FernletRoutedTypes`, the host's since plan steps A0.5.9, A0.5.10 and A0.5.11, when the engine's
    /// resident rows, `MeshRoutedTypeRegistry.increment1Rows(_:)` until then, lost them). Re-pointed at
    /// A0.5.9, A0.5.10 and A0.5.11; the tokens it is held to are the group's frozen literals.
    static func fernletRoutedRows(_ routedTypes: ProximityNamespace.RoutedTypes) -> [MeshRoutedTypeEntry] {
        let rows = FernletRoutedTypes(routedTypes)
        return [rows.photo, rows.text, rows.heart]
    }

    /// A mesh's registry is built from its host namespace's routed types: what Fernlet's mesh can
    /// project once chat is allowed (the photo wall's type and the transcript's) is `.fernlet`'s frozen
    /// photo and temporary-message tokens under a host of `.fernlet`, and that namespace's own under a
    /// host of the namespace whose record kinds and routed types alone are its own.
    @Test func theManagersRegistryIsItsHostNamespaces() {
        let fernlet = Self.projectableRoutedTypes(underHostOf: .fernlet)
        #expect(fernlet == [Self.frozen("routedType.photo"), Self.frozen("routedType.tempMessage")],
                "a manager of .fernlet projects \(fernlet.sorted())")
        let renamed = Self.renamedMeshTokensNamespace()
        let other = Self.projectableRoutedTypes(underHostOf: renamed)
        let routed = renamed.family.vocabulary.statedRoutedTypes
        #expect(other == [routed.photo, routed.tempMessage], "a manager of another namespace projects \(other.sorted())")
    }

    /// The routed types Fernlet's mesh over a scratch host of `namespace` can project once chat is
    /// allowed: the app's composition through `FernletMeshRig`, because the transcript's projection
    /// handler is the composition's chat's since plan step A0.5.9 (the photo's is still the manager's
    /// built-in until A0.5.11), its chat gate opened. It runs on a fake radio, with an identity on a
    /// throwaway service; the host's root and seal-key rows and the identity's rows are removed before
    /// this returns. Re-pointed at A0.5.9 (setup only; the expected sets are unchanged).
    static func projectableRoutedTypes(underHostOf namespace: ProximityNamespace) -> Set<String> {
        let host = ScratchNamespaceHost(namespace: namespace)
        defer { withExtendedLifetime(host) { host.tearDown() } }   // `MeshNetworkManager.store` is `unowned`
        let service = isolatedIdentityService()
        defer { KeychainItem.deleteAll(service: service) }
        let features = FernletMeshRig.features(
            store: host, transport: FakeMeshTransportSession(),
            identity: IdentityService(namespace: namespace, keychainService: service))
        features.chat.chatAllowedProvider = { true }
        return features.mesh.projectableRoutedTypeTokensForTesting
    }

    // MARK: Group 7 — the coordinator's session messages

    /// One message the coordinator signs: the payload row whose token it carries, and its title.
    struct SessionMessage: Sendable {
        /// What the message is, for failure messages.
        let name: String
        /// The group 1 row holding the token the message carries.
        let tokenField: String
        /// The frozen `PayloadSummary.title`. The coordinator signs the message under the token and
        /// title its identity's namespace names (`family.vocabulary.session`); group 13 holds
        /// `.fernlet`'s to these.
        let title: String
    }

    /// The four messages a friend-mode coordinator signs on its own, in the order a session sends them.
    static let sessionMessages: [SessionMessage] = [
        SessionMessage(name: "identity introduction", tokenField: "payloadType.identityIntroduction", title: "Hello"),
        SessionMessage(name: "identity acknowledgement", tokenField: "payloadType.identityAcknowledge",
                       title: "Identity acknowledged"),
        SessionMessage(name: "heartbeat", tokenField: "payloadType.sessionHeartbeat", title: "Heartbeat"),
        SessionMessage(name: "heartbeat reply", tokenField: "payloadType.sessionHeartbeat", title: "Heartbeat ack")
    ]

    /// A live coordinator, driven over `FakePeerTransport` through the introduction, the commit and a
    /// peer's ping, signs its four messages under their frozen tokens and titles — and the two it
    /// sends after the commit disclose the display name the rig gave it, the two before it nothing.
    @Test func theCoordinatorSignsItsFourSessionMessagesUnderTheirTokensAndTitles() async throws {
        let rig = try VocabularyCoordinatorRig()
        defer { rig.forgetKeychainRows() }
        let quiet = VocabularyCoordinatorRig.IntroductionBody(rangingMode: "rssi", capabilities: nil)
        let peer = try await rig.handshake(payload: JSONEncoder().encode(quiet))
        _ = try #require(peer, "the handshake reached the manual-commit gate")
        await rig.coordinator.commitManualProximity()
        await VocabularyCoordinatorRig.settle { rig.local.sentFrames.count >= 3 }
        try await rig.deliver(rig.heartbeatPing())
        await VocabularyCoordinatorRig.settle { rig.local.sentFrames.count >= 4 }
        let sent = try rig.sentEnvelopes()
        await rig.coordinator.cancel()
        #expect(sent.count == Self.sessionMessages.count, "the coordinator sent \(sent.map(\.payloadTypeToken))")
        // R2: bounded by the four messages.
        for (message, envelope) in zip(Self.sessionMessages, sent) {
            #expect(envelope.payloadTypeToken == Self.frozen(message.tokenField),
                    "the \(message.name) carries \(envelope.payloadTypeToken)")
            #expect(envelope.payloadSummary.title == message.title,
                    "the \(message.name) is titled \(envelope.payloadSummary.title)")
        }
        let name = VocabularyCoordinatorRig.displayName
        #expect(sent.map(\.senderDisplayName) == ["", "", name, name], "they named \(sent.map(\.senderDisplayName))")
    }

    /// The coordinator signs and dispatches by the session messages of its identity's namespace, never
    /// by Fernlet's. Under a namespace that differs from `.fernlet` in its session messages alone (and
    /// in the three tokens its payload rules add, since a session token must be one they know), a
    /// peer's introduction under THAT namespace's token lands the coordinator at the commit gate, a
    /// peer's ping under THAT heartbeat token is answered, and the four messages the coordinator signs
    /// carry that namespace's tokens and titles, in the order a session sends them.
    @Test func theCoordinatorSignsAndDispatchesByItsIdentitysSessionMessages() async throws {
        let namespace = Self.renamedSessionNamespace()
        #expect(namespace.soundness == .sound, "the renamed namespace is unsound: \(namespace.soundness)")
        let session = namespace.family.vocabulary.session
        let rig = try VocabularyCoordinatorRig(namespace: namespace)
        defer { rig.forgetKeychainRows() }
        let quiet = VocabularyCoordinatorRig.IntroductionBody(rangingMode: "rssi", capabilities: nil)
        let peer = try await rig.handshake(payload: JSONEncoder().encode(quiet))
        _ = try #require(peer, "an introduction under the namespace's own token reached the manual-commit gate")
        await rig.coordinator.commitManualProximity()
        await VocabularyCoordinatorRig.settle { rig.local.sentFrames.count >= 3 }
        try await rig.deliver(rig.heartbeatPing())
        await VocabularyCoordinatorRig.settle { rig.local.sentFrames.count >= 4 }
        let sent = try rig.sentEnvelopes()
        await rig.coordinator.cancel()
        let tokens = [session.identityIntroduction.payloadType, session.identityAcknowledge.payloadType,
                      session.heartbeat.payloadType, session.heartbeat.payloadType]
        let titles = [session.identityIntroduction.summaryTitle, session.identityAcknowledge.summaryTitle,
                      session.heartbeat.pingTitle, session.heartbeat.replyTitle]
        #expect(sent.map(\.payloadTypeToken) == tokens, "the coordinator sent \(sent.map(\.payloadTypeToken))")
        #expect(sent.map(\.payloadSummary.title) == titles, "titled \(sent.map(\.payloadSummary.title))")
    }

    /// `.fernlet` with its session messages alone replaced by three tokens and four titles of its
    /// own, the three tokens added to what its payload rules know.
    static func renamedSessionNamespace() -> ProximityNamespace {
        let session = ProximityNamespace.SessionMessages(
            identityIntroduction: ProximityNamespace.SessionMessage(
                payloadType: "golden.session.hello.v1", summaryTitle: "Golden hello"),
            identityAcknowledge: ProximityNamespace.SessionMessage(
                payloadType: "golden.session.thanks.v1", summaryTitle: "Golden thanks"),
            heartbeat: ProximityNamespace.Heartbeat(
                payloadType: "golden.session.beat.v1", pingTitle: "Golden beat", replyTitle: "Golden beat back"))
        let payloads = ProximityNamespace.fernlet.family.vocabulary.payloads
        let tokens: Set<String> = [session.identityIntroduction.payloadType, session.identityAcknowledge.payloadType,
                                   session.heartbeat.payloadType]
        return fernletReplacing(session: session, payloads: ProximityNamespace.PayloadRules(
            known: payloads.known.union(tokens), sealingRequired: payloads.sealingRequired))
    }

    /// The mesh signs every envelope at one door, titling its summary with its payload token: the
    /// coordinator beacon reaches all three of the rig's seats under the frozen beacon token, as its
    /// title too.
    @Test func aMeshEnvelopesSummaryTitleIsItsPayloadToken() async throws {
        let rig = MeshNameWithholdingRig()
        rig.manager.broadcastCoordinatorBeaconForTesting()
        await rig.drain()
        let sent = try rig.envelopes(on: rig.memberA) + rig.envelopes(on: rig.memberB) + rig.envelopes(on: rig.stranger)
        let beacon = Self.frozen("payloadType.meshCoordinatorBeacon")
        #expect(sent.filter { $0.payloadTypeToken == beacon }.count == 3, "beacons sent: \(sent.map(\.payloadTypeToken))")
        // R2: bounded by the frames the three seats were sent.
        for envelope in sent {
            #expect(envelope.payloadSummary.title == envelope.payloadTypeToken,
                    "a mesh \(envelope.payloadTypeToken) envelope is titled \(envelope.payloadSummary.title)")
        }
    }

    /// The mesh signs and dispatches its own frames by its host namespace's mesh messages, never by
    /// Fernlet's `PayloadType`. Over a host of a namespace whose mesh messages alone are its own (the
    /// twenty-nine tokens added to what its payload rules know), the coordinator beacon goes out under THAT
    /// namespace's beacon token, titled with it; a goodbye under Fernlet's frozen goodbye token, which
    /// that namespace still knows but as no message of its mesh, closes nothing; and a goodbye under
    /// THAT namespace's goodbye token closes the link.
    @Test func theMeshSignsAndDispatchesByItsHostNamespacesMeshMessages() async throws {
        let namespace = Self.renamedMeshMessagesNamespace()
        #expect(namespace.soundness == .sound, "the renamed namespace is unsound: \(namespace.soundness)")
        let mesh = namespace.family.vocabulary.statedMesh
        let host = ScratchNamespaceHost(namespace: namespace)
        defer { withExtendedLifetime(host) { host.tearDown() } }   // `MeshNetworkManager.store` is `unowned`
        let services = [Self.isolatedIdentityService(), Self.isolatedIdentityService()]
        defer { services.forEach { KeychainItem.deleteAll(service: $0) } }
        let local = IdentityService(namespace: namespace, keychainService: services[0])
        let peer = IdentityService(namespace: namespace, keychainService: services[1])
        try peer.ensureProvisioned()
        let manager = MeshNetworkManager(store: host, transport: FakeMeshTransportSession(), identity: local)
        let network = FakePeerNetwork()
        let link = network.addEndpoint(named: "vocabulary-mesh-renamed")
        let coordinator = ProximityCoordinator(
            identity: local, transport: MockMultipeerTransport(), ranging: MockRangingProvider(),
            replayCache: ReplayCache(), displayName: VocabularyCoordinatorRig.displayName, timeoutSeconds: 0)
        manager.addSlotForTesting(coordinator: coordinator, peer: link.handle, fingerprint: peer.localFingerprint,
                                  channel: link.transport)
        manager.broadcastCoordinatorBeaconForTesting()
        let beacon = {
            link.transport.sentFrames.lazy
                .compactMap { try? JSONDecoder().decode(ProximityIdentityEnvelope.self, from: $0.data) }
                .first { $0.payloadTypeToken == mesh.coordinatorBeacon }
        }
        await VocabularyCoordinatorRig.settle { beacon() != nil }
        let sent = try #require(beacon(), "no beacon went out under the namespace's own token")
        #expect(sent.payloadSummary.title == mesh.coordinatorBeacon, "the beacon is titled \(sent.payloadSummary.title)")
        let fernlets = try Self.goodbye(under: Self.frozen("payloadType.sessionGoodbye"), from: peer)
        manager.proximityCoordinator(coordinator, didReceive: fernlets, plaintext: Data("{}".utf8), from: nil)
        #expect(manager.slots.count == 1, "a goodbye under Fernlet's token closed the link")
        let own = try Self.goodbye(under: mesh.sessionGoodbye, from: peer)
        manager.proximityCoordinator(coordinator, didReceive: own, plaintext: Data("{}".utf8), from: nil)
        #expect(manager.slots.isEmpty, "a goodbye under the namespace's own token left the link open")
        withExtendedLifetime(manager) {}   // its sends hold it weakly
    }

    /// `.fernlet` with its mesh messages alone replaced by twenty-nine tokens of its own, which its payload
    /// rules know beside Fernlet's: Fernlet's mesh tokens stay known, as no message of this mesh.
    static func renamedMeshMessagesNamespace() -> ProximityNamespace {
        let payloads = ProximityNamespace.fernlet.family.vocabulary.payloads
        let meshToken = { (name: String) in "golden.mesh.\(name).v1" }
        return fernletReplacing(
            payloads: ProximityNamespace.PayloadRules(
                known: payloads.known.union(ProximityNamespace.MeshMessages.tokens(meshToken)),
                sealingRequired: payloads.sealingRequired),
            mesh: .spelled(meshToken))
    }

    /// An unsealed goodbye under `token`, signed by `sender`, as a peer of a pre-departure build sends it.
    static func goodbye(under token: String, from sender: IdentityService) throws -> ProximityIdentityEnvelope {
        try ProximityIdentityEnvelope.signed(
            identityService: sender, senderDisplayName: "", payloadTypeToken: token,
            payloadSummary: PayloadSummary(title: token), payload: Data("{}".utf8))
    }

    // MARK: Group 8 — the presentation strings

    /// The strings that name Fernlet to a scanner, a TLS stack or a discovery dictionary without being
    /// a protocol label: free to change per host, frozen until a host supplies its own. The first four
    /// are read off `.fernlet`'s radios, where the radios and the name display take them from; the
    /// namespace carries the presence prefix and its separator as one field, so their two rows read
    /// its two parts. The coordinator's display default and its two service types were deleted, not
    /// moved: "deleted: no value" rows, which no accessor can read and
    /// ``theCoordinatorsDisplayDefaultAndServiceTypesAreDeleted()`` proves reach no transport.
    static var presentationRows: [VocabularyGoldenRow] {
        let radios = ProximityNamespace.fernlet.family.radios
        return [
            VocabularyGoldenRow(field: "presentation.meshInstanceNamePrefix", frozen: "fernlet-mesh-",
                                today: radios.meshInstanceNamePrefix),
            VocabularyGoldenRow(field: "presentation.presenceInstanceNamePrefix", frozen: "fn",
                                today: String(radios.presenceInstanceNamePrefix.dropLast())),
            VocabularyGoldenRow(field: "presentation.presenceInstanceNameSeparator", frozen: "-",
                                today: String(radios.presenceInstanceNamePrefix.suffix(1))),
            VocabularyGoldenRow(field: "presentation.tlsCommonName", frozen: "fernlet-mesh",
                                today: radios.tlsCommonName),
            VocabularyGoldenRow(field: "presentation.coordinatorDisplayName", frozen: "Fernlet", today: nil),
            VocabularyGoldenRow(field: "presentation.trainerServiceType", frozen: "fernlet-coach", today: nil),
            VocabularyGoldenRow(field: "presentation.friendServiceType", frozen: "fernlet-friend", today: nil)
        ]
    }

    /// The four with an accessor, byte for byte. The three deleted values have none.
    @Test func everyPresentationStringIsItsFrozenSpelling() {
        #expect(Self.expectFrozen(Self.presentationRows) == 4)
    }

    /// What the minting doors mint under `.fernlet`'s strings carries the frozen spellings: a mesh
    /// instance name is the prefix and 12 lowercase hex, a presence one the prefix, the separator and
    /// 16 (`fn-0123456789abcdef` from fixed entropy, every one as long as the presence length says),
    /// and a minted certificate's subject common name is the frozen token.
    @Test func theMintedNamesAndCertificateCarryTheFrozenSpellings() throws {
        let radios = ProximityNamespace.fernlet.family.radios
        let meshPattern = try Regex(#"^fernlet-mesh-[0-9a-f]{12}$"#)
        let presencePattern = try Regex(#"^fn-[0-9a-f]{16}$"#)
        let meshName = MeshLinkAdvertisement.randomInstanceName(prefix: radios.meshInstanceNamePrefix)
        #expect(meshName.wholeMatch(of: meshPattern) != nil, "a mesh instance name: \(meshName)")
        let presence = Self.frozen("presentation.presenceInstanceNamePrefix")
            + Self.frozen("presentation.presenceInstanceNameSeparator")
        let fixed = try PresenceEpochPosture.instanceName(
            prefix: radios.presenceInstanceNamePrefix, entropy: { _ in [0x01, 0x23, 0x45, 0x67, 0x89, 0xAB, 0xCD, 0xEF] })
        #expect(fixed == presence + "0123456789abcdef", "fixed entropy minted \(fixed)")
        let posture = try PresenceEpochPosture.minted(
            at: Date(), instanceNamePrefix: radios.presenceInstanceNamePrefix, commonName: radios.tlsCommonName)
        #expect(posture.instanceName.wholeMatch(of: presencePattern) != nil, "a presence instance name: \(posture.instanceName)")
        #expect(PresenceEpochPosture.instanceNameLength(prefix: radios.presenceInstanceNamePrefix) == presence.count + 16)
        let minted = try EphemeralMeshTLSIdentity.mint(commonName: radios.tlsCommonName)
        let named = Self.commonName(of: minted.certificateDER)
        #expect(named == Self.frozen("presentation.tlsCommonName"), "the certificate names \(named ?? "nothing")")
    }

    /// The consumers read the strings off the namespace they hold, never off a constant. Built from
    /// `.fernlet`, the mesh radio keeps the frozen prefix and common name as its copies, the recipe
    /// radio wears a posture named and certified under them, and the presence manager's own posture
    /// mint names and certifies its posture, and the one it rotates into at the next boundary, under
    /// the frozen presence prefix and common name. Built from a namespace that differs from `.fernlet`
    /// in its three presentation strings alone, each carries that namespace's strings instead: no
    /// consumer keeps a Fernlet spelling of its own, the presence prefix included, which spells no
    /// `fernlet` for the boundary wall to catch.
    @Test func theRadiosAndThePresenceManagerMintUnderTheirNamespacesStrings() throws {
        let frozenName = Self.frozen("presentation.tlsCommonName")
        let meshPattern = try Regex(#"^fernlet-mesh-[0-9a-f]{12}$"#)
        let presencePattern = try Regex(#"^fn-[0-9a-f]{16}$"#)
        let fernlet = try Self.presentationReadings(of: .fernlet)
        #expect(fernlet.meshPrefix == Self.frozen("presentation.meshInstanceNamePrefix") && fernlet.meshCommonName == frozenName,
                "the mesh radio keeps \(fernlet.meshPrefix) and \(fernlet.meshCommonName)")
        #expect(fernlet.recipeName.wholeMatch(of: meshPattern) != nil && fernlet.recipeCommonName == frozenName,
                "the recipe radio wears \(fernlet.recipeName), certified as \(fernlet.recipeCommonName ?? "nothing")")
        #expect(fernlet.presenceNames.count == 2 && fernlet.presenceNames.allSatisfy { $0.wholeMatch(of: presencePattern) != nil },
                "the presence manager minted \(fernlet.presenceNames)")
        #expect(fernlet.presenceCommonNames == [frozenName, frozenName], "its certificates name \(fernlet.presenceCommonNames)")

        let renamed = Self.renamedPresentationNamespace()
        let radios = renamed.family.radios
        #expect(renamed.soundness == .sound, "the renamed namespace is unsound: \(renamed.soundness)")
        let other = try Self.presentationReadings(of: renamed)
        let presenceLength = PresenceEpochPosture.instanceNameLength(prefix: radios.presenceInstanceNamePrefix)
        #expect(other.meshPrefix == radios.meshInstanceNamePrefix && other.meshCommonName == radios.tlsCommonName,
                "a mesh radio of another namespace keeps \(other.meshPrefix) and \(other.meshCommonName)")
        #expect(other.recipeName.hasPrefix(radios.meshInstanceNamePrefix) && other.recipeCommonName == radios.tlsCommonName,
                "a recipe radio of another namespace wears \(other.recipeName) (\(other.recipeCommonName ?? "nothing"))")
        #expect(other.presenceNames.count == 2 && other.presenceNames.allSatisfy {
            $0.hasPrefix(radios.presenceInstanceNamePrefix) && $0.count == presenceLength
        }, "a presence manager of another namespace minted \(other.presenceNames)")
        #expect(other.presenceCommonNames == [radios.tlsCommonName, radios.tlsCommonName],
                "its certificates name \(other.presenceCommonNames)")
    }

    /// The name display hides what the radios mint, by the namespace it is handed. Under `.fernlet`
    /// a name that begins with the frozen mesh prefix (whole, upper-cased, or in the participant
    /// projection's 24-character form) reads as no name while a name that only mentions Fernlet is
    /// one; under the renamed namespace its own prefix is hidden and Fernlet's instance name is text.
    @Test func theNameDisplayHidesTheMeshPrefixOfTheNamespaceItIsHanded() {
        let instanceName = Self.frozen("presentation.meshInstanceNamePrefix") + "0123456789ab"
        let forms = [instanceName, instanceName.uppercased(), ProximityDisplayName.peerDisplayName(instanceName, in: .fernlet)]
        // R2: bounded by the three forms.
        for form in forms {
            #expect(PeerNameDisplay.personName(form, fingerprint: nil, in: .fernlet) == nil, "\(form) reads as a name")
        }
        #expect(PeerNameDisplay.personName("Fernlet fan", fingerprint: nil, in: .fernlet) == "Fernlet fan")
        let renamed = Self.renamedPresentationNamespace()
        let ownName = renamed.family.radios.meshInstanceNamePrefix + "0123456789ab"
        #expect(PeerNameDisplay.personName(ownName, fingerprint: nil, in: renamed) == nil, "\(ownName) reads as a name")
        let text = PeerNameDisplay.personName(instanceName, fingerprint: nil, in: renamed)
        #expect(text == ProximityDisplayName.sanitized(instanceName, maxLength: renamed.installation.peerNames.maxLength),
                "under another namespace Fernlet's instance name is text, not hidden: \(text ?? "hidden")")
    }

    /// The coordinator's display default and its two per-mode service types are deleted, not moved,
    /// so their rows read no accessor. A coordinator advertises the name its caller gave it, the rig's,
    /// in trainer mode and on a friend join alike, and hands its transport a discovery dictionary and
    /// nothing else: `PeerTransport`'s discovery doors take no service type, which
    /// `FakePeerTransport`'s conformance holds at compile time. No deleted spelling reaches the
    /// transport either way, and `ProximityNamespaceBoundaryTests` holds the three literals out of
    /// ProximityKit's code.
    @Test func theCoordinatorsDisplayDefaultAndServiceTypesAreDeleted() async throws {
        let rig = try VocabularyCoordinatorRig()
        defer { rig.forgetKeychainRows() }
        await rig.coordinator.begin(role: .advertiser, policy: .trainer)
        let trainer = rig.local.lastDiscoveryInfo ?? [:]
        await rig.coordinator.beginJoin(policy: .friendWhenClose)
        let friend = rig.local.lastDiscoveryInfo ?? [:]
        let browses = rig.local.browseStartCount
        await rig.coordinator.cancel()
        let name = VocabularyCoordinatorRig.displayName
        #expect(trainer["name"] == name && friend["name"] == name,
                "the coordinator advertised \(trainer["name"] ?? "nothing") and \(friend["name"] ?? "nothing")")
        #expect(browses == 1, "a friend join browsed \(browses) times")
        let deleted = ["presentation.coordinatorDisplayName", "presentation.trainerServiceType",
                       "presentation.friendServiceType"].map { Self.frozen($0) }
        #expect(!deleted.contains(""), "a deleted value lost its row")
        // R2: bounded by the two dictionaries' values and the three spellings.
        for value in Array(trainer.values) + Array(friend.values) {
            #expect(!deleted.contains { value.contains($0) }, "the transport was handed \(value)")
        }
    }

    /// What the three consumers of the presentation strings hold and mint when built from one
    /// namespace.
    struct PresentationReadings {
        /// The mesh radio's copy of the instance-name prefix.
        let meshPrefix: String
        /// The mesh radio's copy of the common name.
        let meshCommonName: String
        /// The instance name of the recipe radio's posture.
        let recipeName: String
        /// The common name of the recipe radio's certificate.
        let recipeCommonName: String?
        /// The presence manager's minted posture's name, then its rotated posture's.
        let presenceNames: [String]
        /// The two presence postures' certificates' common names, in the same order.
        let presenceCommonNames: [String?]
    }

    /// Builds the mesh radio, the recipe radio (running without radios) and a presence manager over a
    /// host of `namespace`, and reads what each holds and mints. The manager's posture mint is called
    /// exactly as its epoch tick calls it, for a fresh posture and for the next epoch's rotation; its
    /// identity sits on a throwaway service it never writes.
    static func presentationReadings(of namespace: ProximityNamespace) throws -> PresentationReadings {
        let mesh = NetworkMeshSession(namespace: namespace)
        let recipe = NetworkPairSession(namespace: namespace, profile: .recipeShare(in: namespace))
        let recipePosture = try recipe.runWithoutRadiosForTesting()
        recipe.stop()
        let host = PresentationNamespaceHost(namespace: namespace)
        let ledgerURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("VocabularyGolden-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("HeartLedger.json")
        let postures: [PresenceEpochPosture] = try withExtendedLifetime(host) {
            let manager = PresenceManager(
                store: host, ledger: ProximityHeartLedger(fileURL: ledgerURL, now: { Self.at(0) }),
                identity: IdentityService(namespace: namespace, keychainService: Self.isolatedIdentityService()))
            let minted = try manager.postureMint(nil, Self.at(0))
            return [minted, try manager.postureMint(minted, Self.at(IdentityService.presenceEpochSeconds))]
        }
        return PresentationReadings(
            meshPrefix: mesh.instanceNamePrefix, meshCommonName: mesh.tlsCommonName,
            recipeName: recipePosture.instanceName,
            recipeCommonName: Self.commonName(of: recipePosture.tlsIdentity.certificateDER),
            presenceNames: postures.map(\.instanceName),
            presenceCommonNames: postures.map { Self.commonName(of: $0.tlsIdentity.certificateDER) })
    }

    /// `.fernlet` with its three presentation strings replaced by strings of its own and nothing else
    /// changed, so a reader that took a string from anywhere but its namespace would read Fernlet's
    /// where this namespace's belongs.
    static func renamedPresentationNamespace() -> ProximityNamespace {
        let fernlet = ProximityNamespace.fernlet
        let radios = fernlet.family.radios
        return ProximityNamespace(
            family: ProximityNamespace.Family(
                purposes: fernlet.family.purposes,
                radios: ProximityNamespace.Radios(
                    mesh: radios.statedMesh, presence: radios.presence, pair: radios.pair,
                    meshHeartbeat: radios.statedMeshHeartbeat, meshInstanceNamePrefix: "golden-link-",
                    presenceInstanceNamePrefix: "gl-", tlsCommonName: "golden-link"),
                verifyQR: fernlet.family.verifyQR,
                vocabulary: fernlet.family.vocabulary),
            installation: fernlet.installation)
    }

    // MARK: Group 9 — the trainer export body

    /// The export body's format token.
    static var trainerExportRows: [VocabularyGoldenRow] {
        [VocabularyGoldenRow(field: "trainerExport.format", frozen: "fernlet.trainer.export",
                             today: TrainerExportPayload(bundle: Data()).format)]
    }

    /// Its version and its two size caps: 2 MiB of bundle, and twice that on the wire; and the bound a
    /// trainer-mode coordinator enforces before decoding, ProximityKit's own, which the wire cap is.
    static var trainerExportNumbers: [VocabularyGoldenNumber] {
        [
            VocabularyGoldenNumber(field: "trainerExport.version", frozen: 1,
                                   today: TrainerExportPayload(bundle: Data()).version),
            VocabularyGoldenNumber(field: "trainerExport.maxBundleBytes", frozen: 2_097_152,
                                   today: TrainerExportPayload.maxBundleBytes),
            VocabularyGoldenNumber(field: "trainerExport.maxTrainerWireBytes", frozen: 4_194_304,
                                   today: TrainerExportPayload.maxTrainerWireBytes),
            VocabularyGoldenNumber(field: "trainerMode.maxInboundBytes", frozen: 4_194_304,
                                   today: ProximityConnectionPolicy.trainer.maximumInboundBytes)
        ]
    }

    /// A bundle of `{"weeks":4}`, as `JSONEncoder` with sorted keys writes it.
    static let trainerExportJSON = #"{"bundle":"eyJ3ZWVrcyI6NH0=","format":"fernlet.trainer.export","version":1}"#

    /// The body's bytes for a fixed bundle, both ways — and the format and version are checked on
    /// receipt, not merely written: a body one byte off in either is not well formed.
    @Test func theTrainerExportBodyIsItsFrozenBytes() throws {
        #expect(Self.expectFrozen(Self.trainerExportRows) == 1)
        #expect(Self.expectFrozen(Self.trainerExportNumbers) == 4)
        let payload = TrainerExportPayload(bundle: Data(#"{"weeks":4}"#.utf8))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let encoded = try encoder.encode(payload)
        #expect(encoded == Data(Self.trainerExportJSON.utf8), "the body encodes as \(String(decoding: encoded, as: UTF8.self))")
        let decoded = try JSONDecoder().decode(TrainerExportPayload.self, from: Data(Self.trainerExportJSON.utf8))
        #expect(decoded == payload && decoded.isWellFormed, "the golden decodes to \(decoded)")
        let otherFormat = Self.trainerExportJSON.replacingOccurrences(of: "trainer.export", with: "trainer.Export")
        let otherVersion = Self.trainerExportJSON.replacingOccurrences(of: #""version":1"#, with: #""version":2"#)
        // R2: bounded by the two variants.
        for variant in [otherFormat, otherVersion] {
            let parsed = try JSONDecoder().decode(TrainerExportPayload.self, from: Data(variant.utf8))
            #expect(!parsed.isWellFormed, "\(variant) is well formed")
        }
    }

    // MARK: Group 10 — the generic types

    /// The summary's two decode bounds.
    static var summaryBoundNumbers: [VocabularyGoldenNumber] {
        [
            VocabularyGoldenNumber(field: "payloadSummary.maxExtraDetails", frozen: 16, today: PayloadSummary.maxExtraDetails),
            VocabularyGoldenNumber(field: "payloadSummary.maxDetailCharacters", frozen: 200,
                                   today: PayloadSummary.maxDetailCharacters)
        ]
    }

    /// A sealed encryption whose key's base64 is `/+++`, so the two encoders' slash rules show.
    static let sealedEncryption = PayloadEncryption.sealedTo(recipientKeyAgreementPublicKey: Data([0xFF, 0xEF, 0xBE]))

    /// A summary with every field set, its details out of order and one carrying a slash.
    static var fullSummary: PayloadSummary {
        PayloadSummary(title: "Soup", subtitle: "Dinner", itemCount: 3,
                       dateRange: DateRange(start: at(0), end: at(3_600)),
                       extraDetails: ["z": "last", "a": "first", "m": "1/2 cup"])
    }

    /// One envelope's schema-v1 canonical bytes: the legacy encoder's sorted-keys JSON (`/` unescaped,
    /// ISO-8601 dates), the signature blanked. The schema-v2 golden is
    /// `ProximityIdentityEnvelopeTests.goldenEnvelopeHex`.
    static let legacyEnvelopeHex = [
        "7b22637265617465644174223a22323032332d31312d31345432323a31333a32305a222c22656e76656c6f7065494422",
        "3a2230413041304130412d314231422d344334432d384438442d324532453245324532453245222c2265787069726573",
        "4174223a22323032332d31312d31355430303a31333a32305a222c227061796c6f6164223a2263474635624739685a43",
        "31696558526c63773d3d222c227061796c6f6164456e6372797074696f6e223a7b227365616c6564546f223a7b227265",
        "63697069656e744b657941677265656d656e745075626c69634b6579223a222f2b2b2b227d7d2c227061796c6f616453",
        "756d6d617279223a7b226461746552616e6765223a7b22656e64223a22323032332d31312d31345432333a31333a3230",
        "5a222c227374617274223a22323032332d31312d31345432323a31333a32305a227d2c22657874726144657461696c73",
        "223a7b2261223a226669727374222c226d223a22312f3220637570222c227a223a226c617374227d2c226974656d436f",
        "756e74223a332c227375627469746c65223a2244696e6e6572222c227469746c65223a22536f7570227d2c227061796c",
        "6f616454797065223a226665726e6c65742e7265636970652e73686172652e7631222c22726563697069656e7446696e",
        "6765727072696e74223a2261626364656630313233343536373839222c22736368656d6156657273696f6e223a312c22",
        "73656e646572446973706c61794e616d65223a22416973686120f09f8cbf222c2273656e6465724b657941677265656d",
        "656e745075626c69634b6579223a224251594843413d3d222c2273656e6465725369676e696e675075626c69634b6579",
        "223a224151494442413d3d222c227369676e6174757265223a22227d"
    ].joined()

    /// `PayloadEncryption.none` under `JSONEncoder` with sorted keys.
    static let encryptionNoneJSON = #"{"none":{}}"#

    /// ``sealedEncryption`` under the same encoder, its slash escaped.
    static let encryptionSealedJSON = #"{"sealedTo":{"recipientKeyAgreementPublicKey":"\/+++"}}"#

    /// ``fullSummary`` under the same encoder, its dates as seconds since 2001.
    static let summaryJSON = [
        #"{"dateRange":{"end":721696400,"start":721692800},"extraDetails":{"a":"first","m":"1\/2 cup","#,
        #""z":"last"},"itemCount":3,"subtitle":"Dinner","title":"Soup"}"#
    ].joined()

    /// The schema-v1 canonical bytes of one fixed envelope, as `legacyCanonicalBytes(for:)` writes them.
    @Test func theSchemaV1CanonicalBytesOfOneEnvelopeAreTheirKnownAnswer() {
        let actual = Self.hex(legacyCanonicalBytes(for: Self.legacyEnvelope()))
        #expect(actual == Self.legacyEnvelopeHex, "actual schema-v1 canonical hex = \(actual)")
    }

    /// Both encryption cases and the full summary encode to their frozen JSON and decode back.
    @Test func theEncryptionAndSummaryEncodeToTheirFrozenJSON() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let none = try encoder.encode(PayloadEncryption.none)
        let sealed = try encoder.encode(Self.sealedEncryption)
        let summary = try encoder.encode(Self.fullSummary)
        let pairs: [(name: String, encoded: Data, golden: String)] = [
            ("PayloadEncryption.none", none, Self.encryptionNoneJSON),
            ("PayloadEncryption.sealedTo", sealed, Self.encryptionSealedJSON),
            ("PayloadSummary", summary, Self.summaryJSON)
        ]
        // R2: bounded by the three values.
        for pair in pairs {
            #expect(pair.encoded == Data(pair.golden.utf8),
                    "\(pair.name) encodes as \(String(decoding: pair.encoded, as: UTF8.self))")
        }
        let decoder = JSONDecoder()
        #expect(try decoder.decode(PayloadEncryption.self, from: Data(Self.encryptionNoneJSON.utf8)) == PayloadEncryption.none)
        #expect(try decoder.decode(PayloadEncryption.self, from: Data(Self.encryptionSealedJSON.utf8)) == Self.sealedEncryption)
        #expect(try decoder.decode(PayloadSummary.self, from: Data(Self.summaryJSON.utf8)) == Self.fullSummary)
    }

    /// A summary at its bounds decodes — 16 details, a 200-character title — and one past either
    /// is refused, so the receiver never holds or renders it.
    @Test func aSummaryDecodesUpToItsBoundsAndNoFurther() throws {
        #expect(Self.expectFrozen(Self.summaryBoundNumbers) == 2)
        let details = Self.frozenNumber("payloadSummary.maxExtraDetails")
        let characters = Self.frozenNumber("payloadSummary.maxDetailCharacters")
        let atBounds = PayloadSummary(title: String(repeating: "t", count: characters), extraDetails: Self.details(details))
        #expect(try Self.roundTrip(atBounds) == atBounds, "a summary at its bounds did not survive its own decode")
        #expect(throws: DecodingError.self, "\(details + 1) detail rows decoded") {
            _ = try Self.roundTrip(PayloadSummary(title: "t", extraDetails: Self.details(details + 1)))
        }
        #expect(throws: DecodingError.self, "a \(characters + 1)-character title decoded") {
            _ = try Self.roundTrip(PayloadSummary(title: String(repeating: "t", count: characters + 1)))
        }
    }

    /// The fixed envelope behind ``legacyEnvelopeHex``: non-ASCII name, a recipient, a sealed
    /// encryption, the full summary, an expiry — and a signature the canonical bytes leave out.
    static func legacyEnvelope() -> ProximityIdentityEnvelope {
        ProximityIdentityEnvelope(
            schemaVersion: ProximityIdentityEnvelope.legacySchemaVersion,
            envelopeID: uuid("0A0A0A0A-1B1B-4C4C-8D8D-2E2E2E2E2E2E"),
            senderSigningPublicKey: Data([0x01, 0x02, 0x03, 0x04]),
            senderKeyAgreementPublicKey: Data([0x05, 0x06, 0x07, 0x08]),
            senderDisplayName: "Aisha \u{1F33F}",
            recipientFingerprint: "abcdef0123456789",
            payloadType: .recipeShare,
            payloadEncryption: sealedEncryption,
            payloadSummary: fullSummary,
            payload: Data("payload-bytes".utf8),
            createdAt: at(0),
            expiresAt: at(7_200),
            signature: Data("left out of the canonical bytes".utf8)
        )
    }

    /// `count` distinct detail rows.
    private static func details(_ count: Int) -> [String: String] {
        Dictionary(uniqueKeysWithValues: (0..<count).map { ("detail-\($0)", "value") })
    }

    /// `summary` through `JSONEncoder` and back through its bounded decode.
    private static func roundTrip(_ summary: PayloadSummary) throws -> PayloadSummary {
        try JSONDecoder().decode(PayloadSummary.self, from: JSONEncoder().encode(summary))
    }

    // MARK: Group 11 — the persisted records that stay Fernlet's

    /// A trusted peer with its mode and report fields set, as the repositories write it.
    static let trustedPeerJSON = [
        #"{"blockedAt":"2023-11-15T00:13:20Z","displayName":"Robin","fingerprint":"a1b2c3d4e5f60718","#,
        #""firstAcceptedAt":"2023-11-14T22:13:20Z","id":"1A1A1A1A-2B2B-4C4C-8D8D-3E3E3E3E3E3E","#,
        #""keyAgreementPublicKey":"IiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiI=","#,
        #""lastSeenAt":"2023-11-14T23:13:20Z","mode":"friend","reportReason":"hateful","#,
        #""reportedAt":"2023-11-15T00:13:20Z","#,
        #""signingPublicKey":"ERERERERERERERERERERERERERERERERERERERERERE="}"#
    ].joined()

    /// A trainer audit row with its payload type set.
    static let trainerAuditJSON = [
        #"{"id":"2B2B2B2B-3C3C-4D4D-8E8E-4F4F4F4F4F4F","kind":"envelopeReceived","#,
        #""message":"Received fernlet.recipe.share.v1","payloadType":"fernlet.recipe.share.v1","#,
        #""peerDisplayName":"Robin","peerFingerprint":"a1b2c3d4e5f60718","#,
        #""timestamp":"2023-11-14T22:14:20Z"}"#
    ].joined()

    /// A session log with its role, mode and ranging mode, and one of each nested record.
    static let sessionLogJSON = [
        #"{"endState":"ended.completedSuccessfully","endedAt":"2023-11-14T22:18:20Z","#,
        #""envelopes":[{"direction":"sent","encrypted":false,"#,
        #""envelopeID":"7A7A7A7A-8B8B-4C4C-8D8D-9E9E9E9E9E9E","id":"6F6F6F6F-7A7A-4B4B-8C8C-8D8D8D8D8D8D","#,
        #""payloadByteCount":512,"payloadType":"fernlet.identity.intro.v1","signatureVerified":true,"#,
        #""summary":"Hello","timestamp":"2023-11-14T22:13:27Z"}],"errors":[{"domain":"Ranging","#,
        #""id":"8B8B8B8B-9C9C-4D4D-8E8E-AFAFAFAFAFAF","message":"fallback to rssi","recoverable":true,"#,
        #""timestamp":"2023-11-14T22:13:28Z"}],"events":[{"id":"5E5E5E5E-6F6F-4A4A-8B8B-7C7C7C7C7C7C","#,
        #""kind":"identityVerified","message":"identity verified","timestamp":"2023-11-14T22:13:26Z"}],"#,
        #""id":"3C3C3C3C-4D4D-4E4E-8F8F-5A5A5A5A5A5A","localFingerprint":"0f1e2d3c4b5a6978","#,
        #""mode":"trainer","peer":{"advertisedFingerprint":"a1b2c3d4e5f60718","#,
        #""confirmedFingerprint":"a1b2c3d4e5f60718","displayName":"Robin","#,
        #""firstSeenAt":"2023-11-14T22:13:30Z","lastSeenAt":"2023-11-14T22:18:10Z","#,
        #""signingPublicKey":"ERERERERERERERERERERERERERERERERERERERERERE="},"#,
        #""ranging":{"maxDistanceMeters":1.5,"minDistanceMeters":0.25,"mode":"uwb","#,
        #""samples":[{"directionX":0.5,"directionY":-0.25,"directionZ":0.75,"#,
        #""id":"4D4D4D4D-5E5E-4F4F-8A8A-6B6B6B6B6B6B","meters":0.5,"timestamp":"2023-11-14T22:13:35Z"}],"#,
        #""tapConfirmedAt":"2023-11-14T22:13:40Z"},"role":"advertiser","startedAt":"2023-11-14T22:13:20Z","#,
        #""transport":{"bluetoothActive":false,"bytesReceived":3400,"bytesSent":1200,"#,
        #""connectedAt":"2023-11-14T22:13:25Z","disconnectedAt":"2023-11-14T22:18:20Z","#,
        #""mcSessionState":"connected","rttSamplesMs":[12.5,20.25],"wifiActive":true}}"#
    ].joined()

    /// A trusted peer persists as its frozen JSON, and the JSON reads back as the record.
    @Test func aTrustedPeerRecordPersistsAsItsFrozenJSON() throws {
        try Self.expectPersisted(Self.trustedPeerRecord(), as: Self.trustedPeerJSON, "the trusted peer")
    }

    /// A trainer audit row persists as its frozen JSON, and the JSON reads back as the row.
    @Test func aTrainerAuditEventPersistsAsItsFrozenJSON() throws {
        try Self.expectPersisted(Self.trainerAuditEvent(), as: Self.trainerAuditJSON, "the audit row")
    }

    /// A session log persists as its frozen JSON, and the JSON reads back as the log.
    @Test func aConnectionSessionLogPersistsAsItsFrozenJSON() throws {
        try Self.expectPersisted(Self.sessionLog(), as: Self.sessionLogJSON, "the session log")
    }

    /// A coordinator's audit of an envelope it took in, in ProximityKit's own type (the envelope's
    /// token as it arrived, the coordinator's `Received <token>` message), converted by
    /// FernletConnections' one conversion, is the frozen audit row: the same fields, and for the
    /// fixed id and timestamp the same bytes, both ways.
    @Test func aCoordinatorsAuditConvertsToTheFrozenAuditRow() throws {
        let token = Self.frozen("payloadType.recipeShare")
        let audit = ProximitySessionAudit(
            id: Self.uuid("2B2B2B2B-3C3C-4D4D-8E8E-4F4F4F4F4F4F"), timestamp: Self.at(60), kind: .envelopeReceived,
            peerFingerprint: "a1b2c3d4e5f60718", peerDisplayName: "Robin", payloadType: token,
            message: "Received \(token)")
        let row = TrainerAuditEvent(audit)
        #expect(row == Self.trainerAuditEvent(), "the coordinator's audit converts to \(row)")
        try Self.expectPersisted(row, as: Self.trainerAuditJSON, "the converted audit")
    }

    /// The eight kinds a coordinator reports, in declaration order, each with the token its converted
    /// row persists under: the persisted kind of the same name.
    static let sessionAuditKindTokens: [(kind: ProximitySessionAudit.Kind, token: String)] = [
        (.pairingStarted, "pairingStarted"), (.stateTransition, "stateTransition"),
        (.envelopeReceived, "envelopeReceived"), (.envelopeSent, "envelopeSent"),
        (.envelopeRejected, "envelopeRejected"), (.revokedPeerBlocked, "revokedPeerBlocked"),
        (.sessionEnded, "sessionEnded"), (.error, "error")
    ]

    /// Every kind a coordinator reports persists, converted, under its frozen token (the table is
    /// exactly the kinds, so a new one fails here until it has a row), and a token no build knows
    /// converts to no payload type with nothing parked, as the envelope's typed view reads it: the
    /// row carries neither key.
    @Test func everyAuditKindPersistsUnderItsTokenAndAnUnknownTokenAsNone() throws {
        let kinds = Self.sessionAuditKindTokens.map(\.kind)
        #expect(kinds == ProximitySessionAudit.Kind.allCases, "the kind table holds \(kinds)")
        let encoder = RowPayloadCoders.makeEncoder()
        // R2: bounded by the eight kinds.
        for entry in Self.sessionAuditKindTokens {
            let row = TrainerAuditEvent(ProximitySessionAudit(kind: entry.kind, message: "audit"))
            let json = try String(decoding: encoder.encode(row), as: UTF8.self)
            #expect(json.contains(#""kind":"\#(entry.token)""#), "a \(entry.kind) audit persists as \(json)")
        }
        let unknown = TrainerAuditEvent(ProximitySessionAudit(
            kind: .envelopeReceived, payloadType: "example.unknown.v1", message: "Received example.unknown.v1"))
        let json = try String(decoding: encoder.encode(unknown), as: UTF8.self)
        #expect(unknown.payloadType == nil && unknown.unknownPayloadTypeToken == nil, "an unknown token converts to \(json)")
        #expect(!json.contains(#""payloadType""#) && !json.contains(#""unknownPayloadTypeToken""#),
                "an unknown token's row persists as \(json)")
    }

    /// `value` through the encoder Fernlet's synced repository writes with (`RowPayloadCoders`, the
    /// local one pretty-printing the same keys), equal to `golden`, and `golden` back through the
    /// matching decoder, equal to `value`.
    private static func expectPersisted<Value: Codable & Equatable>(_ value: Value, as golden: String, _ name: String) throws {
        let encoded = try RowPayloadCoders.makeEncoder().encode(value)
        #expect(encoded == Data(golden.utf8), "\(name) persists as \(String(decoding: encoded, as: UTF8.self))")
        let decoded = try RowPayloadCoders.makeDecoder().decode(Value.self, from: Data(golden.utf8))
        #expect(decoded == value, "\(name)'s golden reads back as \(decoded)")
    }

    /// The trusted peer behind ``trustedPeerJSON``: a friend, blocked and reported, never revoked.
    static func trustedPeerRecord() -> ProximityTrustedPeerRecord {
        ProximityTrustedPeerRecord(
            id: uuid("1A1A1A1A-2B2B-4C4C-8D8D-3E3E3E3E3E3E"), displayName: "Robin", fingerprint: "a1b2c3d4e5f60718",
            signingPublicKey: Data(repeating: 0x11, count: 32), keyAgreementPublicKey: Data(repeating: 0x22, count: 32),
            mode: .friend, firstAcceptedAt: at(0), lastSeenAt: at(3_600), blockedAt: at(7_200),
            reportedAt: at(7_200), reportReason: "hateful")
    }

    /// The audit row behind ``trainerAuditJSON``.
    static func trainerAuditEvent() -> TrainerAuditEvent {
        TrainerAuditEvent(
            id: uuid("2B2B2B2B-3C3C-4D4D-8E8E-4F4F4F4F4F4F"), timestamp: at(60), kind: .envelopeReceived,
            peerFingerprint: "a1b2c3d4e5f60718", peerDisplayName: "Robin", payloadType: .recipeShare,
            message: "Received fernlet.recipe.share.v1")
    }

    /// The session log behind ``sessionLogJSON``.
    static func sessionLog() -> ConnectionSessionLog {
        ConnectionSessionLog(
            id: uuid("3C3C3C3C-4D4D-4E4E-8F8F-5A5A5A5A5A5A"), startedAt: at(0), endedAt: at(300),
            role: .advertiser, mode: .trainer, localFingerprint: "0f1e2d3c4b5a6978",
            peer: ConnectionSessionLog.PeerInfo(
                displayName: "Robin", advertisedFingerprint: "a1b2c3d4e5f60718", confirmedFingerprint: "a1b2c3d4e5f60718",
                signingPublicKey: Data(repeating: 0x11, count: 32), firstSeenAt: at(10), lastSeenAt: at(290)),
            ranging: sessionRanging(),
            transport: ConnectionSessionLog.TransportInfo(
                mcSessionState: "connected", connectedAt: at(5), disconnectedAt: at(300), bytesSent: 1_200,
                bytesReceived: 3_400, bluetoothActive: false, wifiActive: true, rttSamplesMs: [12.5, 20.25]),
            events: [ConnectionSessionLog.Event(
                id: uuid("5E5E5E5E-6F6F-4A4A-8B8B-7C7C7C7C7C7C"), timestamp: at(6), kind: .identityVerified,
                message: "identity verified")],
            envelopes: [ConnectionSessionLog.EnvelopeRecord(
                id: uuid("6F6F6F6F-7A7A-4B4B-8C8C-8D8D8D8D8D8D"), envelopeID: uuid("7A7A7A7A-8B8B-4C4C-8D8D-9E9E9E9E9E9E"),
                direction: .sent, payloadType: "fernlet.identity.intro.v1", payloadByteCount: 512, timestamp: at(7),
                signatureVerified: true, encrypted: false, summary: "Hello")],
            errors: [ConnectionSessionLog.ErrorRecord(
                id: uuid("8B8B8B8B-9C9C-4D4D-8E8E-AFAFAFAFAFAF"), timestamp: at(8), domain: "Ranging",
                message: "fallback to rssi", recoverable: true)],
            endState: "ended.completedSuccessfully")
    }

    /// The log's ranging record: UWB, one sample with a direction, a tap, both distance bounds.
    private static func sessionRanging() -> ConnectionSessionLog.RangingInfo {
        var sample = ConnectionSessionLog.DistanceSample(timestamp: at(15), meters: 0.5, direction: simd_float3(0.5, -0.25, 0.75))
        sample.id = uuid("4D4D4D4D-5E5E-4F4F-8A8A-6B6B6B6B6B6B")
        return ConnectionSessionLog.RangingInfo(
            mode: .uwb, samples: [sample], tapConfirmedAt: at(20), minDistanceMeters: 0.25, maxDistanceMeters: 1.5)
    }

    // MARK: Group 12 — display-name sanitizing

    /// The floor a peer name that sanitizes to nothing is shown as: `.fernlet`'s
    /// `installation.peerNames.floor`, which ProximityKit's coercion reads off the namespace its
    /// caller holds.
    static var moderationRows: [VocabularyGoldenRow] {
        [VocabularyGoldenRow(field: "moderation.peerNameFallback", frozen: "A friend",
                             today: ProximityNamespace.fernlet.installation.peerNames.floor)]
    }

    /// The sanitizer's length cap, in characters: `.fernlet`'s `installation.peerNames.maxLength`.
    static var moderationNumbers: [VocabularyGoldenNumber] {
        [VocabularyGoldenNumber(field: "moderation.maxNameLength", frozen: 24,
                                today: ProximityNamespace.fernlet.installation.peerNames.maxLength)]
    }

    /// Raw names and what the sanitizer makes of them under the frozen cap, compared as UTF-8 so a
    /// recomposed or reordered scalar fails where `==`'s canonical equivalence would pass.
    static let sanitizerCorpus: [(raw: String, sanitized: String)] = [
        ("Ali\u{200B}ce", "Alice"),
        ("\u{202E}Bob\u{202C}", "Bob"),
        ("\u{2066}Eve\u{2069}\u{FEFF}", "Eve"),
        ("Sam\u{0007}my\u{001B}", "Sammy"),
        ("Soup\nIgnore this", "Soup Ignore this"),
        ("Tab\tSeparated", "Tab Separated"),
        ("  Lots   of\u{00A0}\u{3000}space  ", "Lots of space"),
        ("ABCDEFGHIJKLMNOPQRSTUVWXYZ1234", "ABCDEFGHIJKLMNOPQRSTUVWX"),
        ("Zo\u{00EB} \u{1F331}\u{2728}", "Zo\u{00EB} \u{1F331}\u{2728}"),
        ("\u{1F469}\u{200D}\u{1F4BB} Dev", "\u{1F469}\u{1F4BB} Dev"),
        ("Cafe\u{0301}", "Cafe\u{0301}"),
        (String(repeating: "e\u{0301}", count: 30), String(repeating: "e\u{0301}", count: 24)),
        ("", ""),
        ("\u{200B}\u{200D}\u{FEFF}", ""),
        ("   \n\t ", "")
    ]

    /// Zero-width and bidi scalars vanish (a joiner too, splitting its emoji), control characters
    /// vanish, a newline or tab becomes a space, whitespace runs collapse and trim, the cap counts
    /// characters (a combining mark rides its letter), and emoji and marks keep their scalars:
    /// ProximityKit's sanitizer under `.fernlet`'s cap, which is the frozen 24.
    @Test func theSanitizerTurnsItsCorpusIntoTheFrozenOutputs() {
        #expect(Self.expectFrozen(Self.moderationNumbers) == 1)
        let cap = ProximityNamespace.fernlet.installation.peerNames.maxLength
        // R2: bounded by the corpus.
        for entry in Self.sanitizerCorpus {
            let actual = ProximityDisplayName.sanitized(entry.raw, maxLength: cap)
            #expect(Data(actual.utf8) == Data(entry.sanitized.utf8),
                    "\(entry.raw.debugDescription) sanitized to \(actual.debugDescription) (UTF-8 \(Self.hex(Data(actual.utf8))))")
        }
    }

    /// A peer name that is empty, invisible or blank becomes "A friend", `.fernlet`'s frozen floor, in
    /// ProximityKit's coercion and in the envelope's display read built on it; a name with something
    /// left passes, sanitized.
    @Test func anEmptyOrInvisiblePeerNameBecomesAFriend() {
        #expect(Self.expectFrozen(Self.moderationRows) == 1)
        let fallback = Self.frozen("moderation.peerNameFallback")
        // R2: bounded by the four names.
        for raw in ["", "\u{200B}\u{2060}\u{FEFF}", "  \n\t  ", "\u{202E}\u{202C}"] {
            let moderated = ProximityDisplayName.peerDisplayName(raw, in: .fernlet)
            #expect(Data(moderated.utf8) == Data(fallback.utf8), "\(raw.debugDescription) became \(moderated)")
        }
        #expect(ProximityDisplayName.peerDisplayName("  Robin \u{200B} ", in: .fernlet) == "Robin")
        let blank = Self.envelope(senderDisplayName: "\u{200B}\u{FEFF}")
        #expect(blank.sanitizedSenderDisplayName(in: .fernlet) == fallback,
                "an invisible sender reads as \(blank.sanitizedSenderDisplayName(in: .fernlet))")
    }

    /// ProximityKit's sanitizer is FernletDomainModel's `ItemNameModeration.sanitizedName`, the one it
    /// was copied from, byte for byte: over the corpus at the frozen cap and at 60, and over a
    /// generated set of names mixing every scalar class the corpus names (zero-width and bidi
    /// scalars, control characters, newlines, tabs and other whitespace in runs, ASCII and accented
    /// letters, a combining mark, emoji and the joiner between them), every one of which it holds, at
    /// caps 7, 24 and 60.
    @Test func proximityKitsSanitizerIsTheDomainModelsByteForByte() {
        let generated = Self.mixedScalarNames(count: 400)
        let drawn = Set(generated.flatMap(\.unicodeScalars))
        #expect(drawn == Set(Self.mixedScalarPalette), "the generated names lack \(Set(Self.mixedScalarPalette).subtracting(drawn))")
        var agreed = 0
        // R2: bounded by the two caps and the corpus.
        for cap in [Self.frozenNumber("moderation.maxNameLength"), 60] {
            for entry in Self.sanitizerCorpus where Self.sanitizersAgree(on: entry.raw, maxLength: cap) {
                agreed += 1
            }
        }
        // R2: bounded by the three caps and the generated names.
        for cap in [7, 24, 60] {
            for raw in generated where Self.sanitizersAgree(on: raw, maxLength: cap) {
                agreed += 1
            }
        }
        let compared = 2 * Self.sanitizerCorpus.count + 3 * generated.count
        #expect(agreed == compared, "the two sanitizers agreed on \(agreed) of \(compared) names")
    }

    /// The consumers apply the peer-name policy of the namespace they are handed, never a constant of
    /// their own: under `.fernlet` and under a namespace whose cap and floor alone are its own, a long
    /// name is cut to that namespace's cap and a name with nothing displayable left reads as its
    /// floor, through the coercion, the envelope's two sender reads (a withheld, empty name still
    /// discloses nothing), the name display, the advertised recipe name and the session message store.
    /// Under either cap the name display, which cuts before it looks, still reads a mesh instance
    /// name and a fingerprint filed as a name as no one's: soundness keeps each cap long enough.
    @Test func theNameConsumersApplyThePeerNamePolicyOfTheirNamespace() {
        let (long, invisible) = (Self.longPeerName, "\u{202E}\u{200B}")
        let renamed = Self.renamedPeerNamesNamespace()
        #expect(renamed.soundness == .sound, "the renamed namespace is unsound: \(renamed.soundness)")
        #expect(renamed.installation.peerNames != ProximityNamespace.fernlet.installation.peerNames)
        // R2: bounded by the two namespaces.
        for namespace in [ProximityNamespace.fernlet, renamed] {
            let policy = namespace.installation.peerNames
            let capped = String(long.prefix(policy.maxLength))
            let note = Comment(rawValue: "under a cap of \(policy.maxLength) and the floor \(policy.floor)")
            #expect(ProximityDisplayName.peerDisplayName(long, in: namespace) == capped, note)
            #expect(ProximityDisplayName.peerDisplayName(invisible, in: namespace) == policy.floor, note)
            let named = Self.envelope(senderDisplayName: long)
            let blank = Self.envelope(senderDisplayName: invisible)
            #expect(named.sanitizedSenderDisplayName(in: namespace) == capped
                        && named.disclosedSenderDisplayName(in: namespace) == capped, note)
            #expect(blank.sanitizedSenderDisplayName(in: namespace) == policy.floor
                        && blank.disclosedSenderDisplayName(in: namespace) == policy.floor, note)
            #expect(Self.envelope(senderDisplayName: "").disclosedSenderDisplayName(in: namespace) == nil, note)
            #expect(PeerNameDisplay.personName(long, fingerprint: nil, in: namespace) == capped, note)
            let instanceName = namespace.family.radios.meshInstanceNamePrefix + "0123456789ab"
            #expect(PeerNameDisplay.personName(instanceName, fingerprint: nil, in: namespace) == nil, note)
            #expect(PeerNameDisplay.personName("a1b2c3d4e5f60718", fingerprint: nil, in: namespace) == nil, note)
            #expect(ProximityPairAdvertisedName.publishable(long, in: namespace) == capped, note)
            let transcript = Self.transcriptNames(of: ["fp-long": long, "fp-blank": invisible], in: namespace)
            #expect(transcript == ["fp-long": capped, "fp-blank": policy.floor], note)
        }
    }

    /// A mesh manager and a recipe-share manager apply their host namespace's peer-name policy: under
    /// a host of `.fernlet` and of a namespace whose cap and floor alone are its own, the mesh records
    /// a committed peer's long name at that cap and a blank one as its floor, renames a roster row and
    /// files a vouch's voucher name the same way, and the recipe-share manager advertises the host's
    /// long display name cut to that cap.
    @Test func theManagersApplyTheirHostNamespacesPeerNamePolicy() {
        let long = Self.longPeerName
        // R2: bounded by the two namespaces.
        for namespace in [ProximityNamespace.fernlet, Self.renamedPeerNamesNamespace()] {
            let policy = namespace.installation.peerNames
            let capped = String(long.prefix(policy.maxLength))
            let names = Self.meshRecordedNames(underHostOf: namespace)
            #expect(names.roster == ["fp-long": capped, "fp-blank": policy.floor, "fp-renamed": capped],
                    "a mesh manager under a cap of \(policy.maxLength) recorded \(names.roster)")
            #expect(names.voucher == policy.floor, "and filed the voucher as \(names.voucher ?? "nothing")")
            let host = PresentationNamespaceHost(namespace: namespace, displayName: long)
            let advertised = withExtendedLifetime(host) {   // the manager's `store` is `unowned`
                Self.recipeAdvertisedFields(host: host)[ProximityPairAdvertisement.nameKey]
            }
            #expect(advertised == capped, "a recipe-share manager under a cap of \(policy.maxLength) advertised \(advertised ?? "nothing")")
        }
    }

    /// A peer name of letters and hyphens alone, longer than any cap the cells use: the sanitizer only
    /// ever cuts it, so the expected name under a cap is its prefix, with no sanitizer in the oracle.
    static let longPeerName = "Maximiliana-Wolfgangina-Theodora-Quinn"

    /// The scalar classes the sanitizer corpus names, a few of each: zero-width and bidi scalars,
    /// control characters (NEL among them, which Foundation also counts as a newline), newline, tab,
    /// return and other whitespace, ASCII and accented letters and a bare `e` with a combining mark,
    /// and emoji with the zero-width joiner listed above.
    static let mixedScalarPalette: [Unicode.Scalar] = [
        "\u{200B}", "\u{200D}", "\u{202E}", "\u{2066}", "\u{2060}", "\u{FEFF}",
        "\u{0007}", "\u{001B}", "\u{007F}", "\u{0085}",
        "\n", "\t", "\r", " ", "\u{00A0}", "\u{3000}", "\u{2003}",
        "A", "b", "Z", "e", "\u{00EB}", "\u{00E9}", "\u{0301}",
        "\u{1F331}", "\u{2728}", "\u{1F469}", "\u{1F4BB}"
    ]

    /// `count` names of 0 to 40 scalars drawn from ``mixedScalarPalette`` by a fixed linear
    /// congruential sequence, so every run checks the same names.
    static func mixedScalarNames(count: Int) -> [String] {
        var state: UInt64 = 0x5EED_A031_2000_0001
        func next(below bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }
        var names: [String] = []
        // R2: bounded by `count` names of at most 40 scalars each.
        for _ in 0..<count {
            var scalars = String.UnicodeScalarView()
            for _ in 0..<next(below: 41) {
                scalars.append(mixedScalarPalette[next(below: mixedScalarPalette.count)])
            }
            names.append(String(scalars))
        }
        return names
    }

    /// Whether ProximityKit's sanitizer and the domain model's make the same bytes of `raw` at
    /// `maxLength`, recording both outputs when they do not.
    static func sanitizersAgree(on raw: String, maxLength: Int) -> Bool {
        let copy = ProximityDisplayName.sanitized(raw, maxLength: maxLength)
        let original = ItemNameModeration.sanitizedName(raw, maxLength: maxLength)
        let agree = Data(copy.utf8) == Data(original.utf8)
        #expect(agree, """
            \(raw.debugDescription) at \(maxLength): ProximityKit's sanitizer made \(copy.debugDescription), \
            the domain model's \(original.debugDescription)
            """)
        return agree
    }

    /// The legacy envelope with `senderDisplayName` as its sender's name and nothing sealed: the
    /// sender reads never look past the name.
    static func envelope(senderDisplayName: String) -> ProximityIdentityEnvelope {
        let envelope = legacyEnvelope()
        return ProximityIdentityEnvelope(
            schemaVersion: envelope.schemaVersion, envelopeID: envelope.envelopeID,
            senderSigningPublicKey: envelope.senderSigningPublicKey,
            senderKeyAgreementPublicKey: envelope.senderKeyAgreementPublicKey,
            senderDisplayName: senderDisplayName, recipientFingerprint: nil, payloadTypeToken: envelope.payloadTypeToken,
            payloadEncryption: .none, payloadSummary: envelope.payloadSummary, payload: envelope.payload,
            createdAt: envelope.createdAt, expiresAt: nil, signature: Data())
    }

    /// The display names a fresh session message store keeps for one message from each sender, each
    /// sent under the name `senders` gives it and ingested under `namespace`, by sender fingerprint.
    static func transcriptNames(of senders: [String: String], in namespace: ProximityNamespace) -> [String: String] {
        let store = SessionMessageStore()
        // R2: bounded by the senders.
        for (fingerprint, name) in senders {
            _ = store.receiveIncoming(id: UUID(), senderFingerprint: fingerprint, senderDisplayName: name,
                                      text: "hello", sentAt: at(0), seenAt: at(0), in: namespace)
        }
        return Dictionary(store.messages.map { ($0.senderFingerprint, $0.senderDisplayName) }, uniquingKeysWith: { first, _ in first })
    }

    /// What Fernlet's mesh over a scratch host of `namespace` records: its manager's session roster's
    /// names by fingerprint after it records a committed peer with a long name, one with an invisible
    /// name, and one with an invisible name that discloses the long one, and the voucher name its vouch
    /// list files for a vouch that names nothing displayable (the vouch list is the composition's since
    /// plan step A0.5.5, and reads the namespace its host was read for once). It runs on a fake radio,
    /// with an identity on a throwaway service; the host's root and seal-key rows and the identity's
    /// rows are removed before this returns.
    static func meshRecordedNames(underHostOf namespace: ProximityNamespace) -> (roster: [String: String], voucher: String?) {
        let host = ScratchNamespaceHost(namespace: namespace)
        defer { withExtendedLifetime(host) { host.tearDown() } }   // `MeshNetworkManager.store` is `unowned`
        let service = isolatedIdentityService()
        defer { KeychainItem.deleteAll(service: service) }
        let features = FernletMeshRig.features(store: host, transport: FakeMeshTransportSession(),
                                               identity: IdentityService(namespace: namespace, keychainService: service))
        let manager = features.mesh
        let (signing, agreement) = (Data(repeating: 0x5A, count: 32), Data(repeating: 0xA5, count: 32))
        manager.recordSessionParticipant(displayName: longPeerName, fingerprint: "fp-long",
                                         signingPublicKey: signing, keyAgreementPublicKey: agreement)
        manager.recordSessionParticipant(displayName: "\u{202E}", fingerprint: "fp-blank",
                                         signingPublicKey: signing, keyAgreementPublicKey: agreement)
        manager.recordSessionParticipant(displayName: "\u{2066}", fingerprint: "fp-renamed",
                                         signingPublicKey: signing, keyAgreementPublicKey: agreement)
        manager.renameSessionParticipant(fingerprint: "fp-renamed", to: longPeerName)
        features.vouchList.isVouchListBroadcastEnabled = true
        features.vouchList.receiveVouchList(MeshFriendVouchListPayload(
            voucherFingerprint: "fp-voucher", voucherDisplayName: "\u{200B}\u{FEFF}", trustedFingerprints: [],
            expiresAt: Date().addingTimeInterval(600)), senderFingerprint: "fp-voucher")
        let roster = Dictionary(manager.sessionRoster.map { ($0.fingerprint, $0.displayName) },
                                uniquingKeysWith: { first, _ in first })
        return (roster, features.vouchList.cachedVouchList(from: "fp-voucher")?.voucherDisplayName)
    }

    /// `.fernlet` with its peer-name policy replaced by one of its own (a 20-character cap and the
    /// floor "Golden pal") and nothing else changed, so a consumer that took the cap or the floor from
    /// anywhere but its namespace would show Fernlet's where this namespace's belongs. Its cap clears
    /// the soundness rule's lower bound (a fingerprint's 16 characters, longer than Fernlet's
    /// 13-character mesh prefix) and still differs from Fernlet's 24.
    static func renamedPeerNamesNamespace() -> ProximityNamespace {
        let fernlet = ProximityNamespace.fernlet
        let installation = fernlet.installation
        return ProximityNamespace(
            family: fernlet.family,
            installation: ProximityNamespace.Installation(
                keychain: installation.keychain, storage: installation.storage,
                logSubsystem: installation.logSubsystem,
                peerNames: ProximityNamespace.PeerNames(maxLength: 20, floor: "Golden pal")))
    }

    // MARK: Group 13 — `.fernlet`'s vocabulary and presentation strings

    /// One single value `ProximityNamespace.fernlet` carries, by its path in the namespace, beside the
    /// frozen literal it must equal.
    struct FernletValue: Sendable {
        /// The value's path from the namespace root, as reflection names it.
        let field: String
        /// What `.fernlet` carries there.
        let shipped: String
        /// The frozen literal it must equal, read off the tables above.
        let frozen: String
    }

    /// The vocabulary's token sets and lists, which ``fernletsTokenSetsAndListsAreTheFrozenTablesWhole()``
    /// compares whole.
    static let wholeVocabularyFields: Set<String> = [
        "family.vocabulary.payloads.known", "family.vocabulary.payloads.sealingRequired",
        "family.vocabulary.capabilities.known", "family.vocabulary.capabilities.assumedForLegacyPeers",
        "family.vocabulary.routedTypes.tokens", "family.vocabulary.routedTypes.reserved"
    ]

    /// The routed rows ``fernletValues`` reads by Fernlet's own names. Since ProximityKit 0.5.0 the namespace
    /// holds them as two lists, which ``wholeVocabularyFields`` names, so reflection does not find these.
    static let routedFieldsByFernletsNames: Set<String> = [
        "family.vocabulary.routedTypes.photo", "family.vocabulary.routedTypes.tempMessage",
        "family.vocabulary.routedTypes.heart", "family.vocabulary.routedTypes.control"
    ]

    /// The radio values `ProximityNamespaceGoldenTests` pins: the three service types and ALPNs and
    /// the mesh heartbeat.
    static let radioFieldsTheNamespaceGoldenPins: Set<String> = [
        "family.radios.mesh.serviceType", "family.radios.mesh.alpn",
        "family.radios.presence.serviceType", "family.radios.presence.alpn",
        "family.radios.pair.serviceType", "family.radios.pair.alpn",
        "family.radios.meshHeartbeat"
    ]

    /// Every single token and title of `.fernlet`'s vocabulary and its three presentation strings,
    /// each beside the frozen literal of the value ProximityKit's consumers read: the payload rows,
    /// the session messages' titles, the capability, record-kind, routed-type and presentation rows.
    /// The presence prefix is the frozen prefix and separator together, as the namespace carries it.
    static var fernletValues: [FernletValue] {
        let vocabulary = ProximityNamespace.fernlet.family.vocabulary
        let radios = ProximityNamespace.fernlet.family.radios
        let (session, kinds, routed) = (vocabulary.session, vocabulary.statedRecordKinds, vocabulary.statedRoutedTypes)
        let path = "family.vocabulary."
        return [
            FernletValue(field: path + "session.identityIntroduction.payloadType",
                         shipped: session.identityIntroduction.payloadType, frozen: frozen("payloadType.identityIntroduction")),
            FernletValue(field: path + "session.identityIntroduction.summaryTitle",
                         shipped: session.identityIntroduction.summaryTitle, frozen: frozenTitle("identity introduction")),
            FernletValue(field: path + "session.identityAcknowledge.payloadType",
                         shipped: session.identityAcknowledge.payloadType, frozen: frozen("payloadType.identityAcknowledge")),
            FernletValue(field: path + "session.identityAcknowledge.summaryTitle",
                         shipped: session.identityAcknowledge.summaryTitle, frozen: frozenTitle("identity acknowledgement")),
            FernletValue(field: path + "session.heartbeat.payloadType",
                         shipped: session.heartbeat.payloadType, frozen: frozen("payloadType.sessionHeartbeat")),
            FernletValue(field: path + "session.heartbeat.pingTitle",
                         shipped: session.heartbeat.pingTitle, frozen: frozenTitle("heartbeat")),
            FernletValue(field: path + "session.heartbeat.replyTitle",
                         shipped: session.heartbeat.replyTitle, frozen: frozenTitle("heartbeat reply")),
            FernletValue(field: path + "capabilities.wire2", shipped: vocabulary.capabilities.wire2,
                         frozen: frozen("capability.wire2")),
            FernletValue(field: path + "membershipRecordKinds.admission", shipped: kinds.admission,
                         frozen: frozen("recordKind.admission")),
            FernletValue(field: path + "membershipRecordKinds.departure", shipped: kinds.departure,
                         frozen: frozen("recordKind.departure")),
            FernletValue(field: path + "membershipRecordKinds.removal", shipped: kinds.removal,
                         frozen: frozen("recordKind.removal")),
            FernletValue(field: path + "membershipRecordKinds.termination", shipped: kinds.termination,
                         frozen: frozen("recordKind.termination")),
            FernletValue(field: path + "routedTypes.photo", shipped: routed.photo, frozen: frozen("routedType.photo")),
            FernletValue(field: path + "routedTypes.tempMessage", shipped: routed.tempMessage,
                         frozen: frozen("routedType.tempMessage")),
            FernletValue(field: path + "routedTypes.heart", shipped: routed.heart, frozen: frozen("routedType.heart")),
            FernletValue(field: path + "routedTypes.control", shipped: routed.control, frozen: frozen("routedType.control")),
            FernletValue(field: "family.radios.meshInstanceNamePrefix", shipped: radios.meshInstanceNamePrefix,
                         frozen: frozen("presentation.meshInstanceNamePrefix")),
            FernletValue(field: "family.radios.presenceInstanceNamePrefix", shipped: radios.presenceInstanceNamePrefix,
                         frozen: frozen("presentation.presenceInstanceNamePrefix")
                             + frozen("presentation.presenceInstanceNameSeparator")),
            FernletValue(field: "family.radios.tlsCommonName", shipped: radios.tlsCommonName,
                         frozen: frozen("presentation.tlsCommonName"))
        ]
    }

    /// Every single token and title of `.fernlet`'s vocabulary, and its three presentation strings,
    /// is its frozen literal byte for byte: FernletConnections spells exactly what ProximityKit's
    /// consumers read, so pointing a consumer at the namespace moves no byte.
    @Test func everyFernletVocabularyValueIsItsFrozenLiteral() {
        let values = Self.fernletValues
        #expect(values.count == 19, "\(values.count) single values compared")
        #expect(Set(values.map(\.field)).count == values.count, "a field is compared twice")
        // R2: bounded by the 19 values.
        for value in values {
            #expect(!value.frozen.isEmpty && Data(value.shipped.utf8) == Data(value.frozen.utf8), """
                ProximityNamespace.fernlet's \(value.field) is "\(value.shipped)" \
                (UTF-8 \(Self.hex(Data(value.shipped.utf8)))); its frozen literal is "\(value.frozen)". \
                The literal never moves: fix FernletConnections.
                """)
        }
    }

    /// `.fernlet`'s twenty-nine mesh messages, each beside the frozen group 1 row of the `PayloadType` case
    /// Fernlet's mesh sends that frame under: the tokens the mesh manager signs and dispatches its own
    /// frames by, read off `family.vocabulary.mesh`.
    static var fernletMeshValues: [FernletValue] {
        let mesh = ProximityNamespace.fernlet.family.vocabulary.statedMesh
        let rows: [(field: String, shipped: String, row: String)] = [
            ("descriptor", mesh.descriptor, "meshDescriptor"),
            ("admissionGrant", mesh.admissionGrant, "meshAdmissionGrant"),
            ("admissionRequest", mesh.admissionRequest, "meshAdmissionRequest"),
            ("stateChange", mesh.stateChange, "meshStateChange"),
            ("removalProposal", mesh.removalProposal, "meshRemovalProposal"),
            ("removalSecond", mesh.removalSecond, "meshRemovalSecond"),
            ("memberDeparture", mesh.memberDeparture, "meshMemberDeparture"),
            ("memberAdmission", mesh.memberAdmission, "meshMemberAdmission"),
            ("memberRemoval", mesh.memberRemoval, "meshMemberRemoval"),
            ("terminated", mesh.terminated, "meshTerminated"),
            ("inventoryDigest", mesh.inventoryDigest, "meshInventoryDigest"),
            ("epochHeads", mesh.epochHeads, "meshEpochHeads"),
            ("keyAgreement", mesh.keyAgreement, "meshKeyAgreement"),
            ("removalProposalSigned", mesh.removalProposalSigned, "meshRemovalProposalSigned"),
            ("removalVote", mesh.removalVote, "meshRemovalVote"),
            ("routedManifest", mesh.routedManifest, "meshRoutedManifest"),
            ("routedChunk", mesh.routedChunk, "meshRoutedChunk"),
            ("custodyReceipt", mesh.custodyReceipt, "meshCustodyReceipt"),
            ("recipientReceipt", mesh.recipientReceipt, "meshRecipientReceipt"),
            ("routedInventoryDigest", mesh.routedInventoryDigest, "meshRoutedInventoryDigest"),
            ("routedDrainAnswer", mesh.routedDrainAnswer, "meshRoutedDrainAnswer"),
            ("keyRotation", mesh.keyRotation, "meshKeyRotation"),
            ("keyAck", mesh.keyAck, "meshKeyAck"),
            ("rotationSync", mesh.rotationSync, "meshRotationSync"),
            ("encryptedMetadata", mesh.encryptedMetadata, "meshEncryptedMetadata"),
            ("coordinatorBeacon", mesh.coordinatorBeacon, "meshCoordinatorBeacon"),
            ("verifyChallenge", mesh.verifyChallenge, "verifyChallenge"),
            ("verifyResponse", mesh.verifyResponse, "verifyResponse"),
            ("sessionGoodbye", mesh.sessionGoodbye, "sessionGoodbye")
        ]
        // R2: bounded by the twenty-nine rows.
        return rows.map {
            FernletValue(field: "family.vocabulary.mesh." + $0.field, shipped: $0.shipped,
                         frozen: frozen("payloadType." + $0.row))
        }
    }

    /// Each of `.fernlet`'s twenty-nine mesh messages is its frozen token byte for byte and one of the
    /// tokens `.fernlet` knows, so the mesh manager reading its frames' tokens off the namespace moves
    /// no byte and parks none of its own frames. Every role resolves to that token and back, and the
    /// token decodes to the `PayloadType` case of the role's name.
    @Test func everyFernletMeshMessageIsItsFrozenTokenAndKnown() {
        let values = Self.fernletMeshValues
        let known = ProximityNamespace.fernlet.family.vocabulary.payloads.known
        #expect(values.count == 29 && Set(values.map(\.frozen)).count == 29, "\(values.count) mesh messages compared")
        // R2: bounded by the twenty-nine values.
        for value in values {
            #expect(!value.frozen.isEmpty && Data(value.shipped.utf8) == Data(value.frozen.utf8), """
                ProximityNamespace.fernlet's \(value.field) is "\(value.shipped)"; its frozen token is \
                "\(value.frozen)". The literal never moves: fix FernletConnections.
                """)
            #expect(known.contains(value.shipped), "\(value.field) is not a token .fernlet knows")
        }
        let mesh = ProximityNamespace.fernlet.family.vocabulary.statedMesh
        #expect(MeshPayloadRole.allCases.count == values.count, "\(MeshPayloadRole.allCases.count) roles")
        // R2: bounded by the twenty-nine roles.
        for role in MeshPayloadRole.allCases {
            let token = role.token(in: mesh)
            #expect(MeshPayloadRole.role(for: token, in: mesh) == role, "\(role)'s token resolves to another role")
            #expect(PayloadType(rawValue: token).map { "\($0)" } == "\(role)", "\(role)'s token is \(token)")
        }
    }

    /// `.fernlet`'s token sets and lists are the frozen tables whole: `known` is the 60 payload tokens,
    /// exactly `PayloadType`'s cases; the sealing set is the 22; the capabilities are the twelve in
    /// declaration order, photos alone assumed for a legacy peer; and twice their count is the
    /// coordinator's receive bound.
    @Test func fernletsTokenSetsAndListsAreTheFrozenTablesWhole() {
        let vocabulary = ProximityNamespace.fernlet.family.vocabulary
        let payloads = Set(Self.payloadRows.map(\.frozen))
        #expect(payloads.count == 60, "the frozen payload table holds \(payloads.count) tokens")
        #expect(vocabulary.payloads.known == payloads,
                "known and the frozen table differ by \(vocabulary.payloads.known.symmetricDifference(payloads).sorted())")
        #expect(vocabulary.payloads.known == Set(PayloadType.allCases.map(\.rawValue)), "known is not PayloadType's cases")
        #expect(vocabulary.payloads.sealingRequired == Self.sealingRequiredTokens, """
            the sealing set and the frozen 22 differ by \
            \(vocabulary.payloads.sealingRequired.symmetricDifference(Self.sealingRequiredTokens).sorted())
            """)
        let capabilities = Self.capabilityRows.map(\.frozen)
        #expect(vocabulary.capabilities.known == capabilities, "the capabilities are \(vocabulary.capabilities.known)")
        #expect(vocabulary.capabilities.assumedForLegacyPeers == [Self.frozen("capability.photos")],
                "a legacy peer is assumed to support \(vocabulary.capabilities.assumedForLegacyPeers)")
        #expect(vocabulary.capabilities.known.count * 2 == Self.frozenNumber("capability.maxAdvertised"),
                "twice the \(vocabulary.capabilities.known.count) capabilities is not the coordinator's receive bound")
        let routed = vocabulary.statedRoutedTypes
        #expect(routed.tokens == ["photo", "tempMessage", "heart"].map { Self.frozen("routedType.\($0)") },
                "the routed tokens are \(routed.tokens)")
        #expect(routed.reserved == [Self.frozen("routedType.control")], "the reserved ones are \(routed.reserved)")
    }

    /// Reflection over `.fernlet`'s vocabulary and radios finds no field the cells above and
    /// `ProximityNamespaceGoldenTests` leave out: a token added to the vocabulary, or a string to the
    /// radios, fails here until it has a frozen literal.
    @Test func reflectionFindsNoVocabularyOrPresentationFieldLeftUnpinned() {
        let family = ProximityNamespace.fernlet.family
        let reflected = Self.reflectedLeaves(of: family.vocabulary, under: "family.vocabulary")
            + Self.reflectedLeaves(of: family.radios, under: "family.radios")
        let pinned = Set(Self.fernletValues.map(\.field)).union(Self.fernletMeshValues.map(\.field))
            .union(Self.wholeVocabularyFields).union(Self.radioFieldsTheNamespaceGoldenPins)
            .subtracting(Self.routedFieldsByFernletsNames)
        #expect(reflected.count == 57, "reflection found \(reflected.count) leaves: \(reflected.sorted())")
        #expect(Set(reflected) == pinned, """
            reflected but unpinned: \(Set(reflected).subtracting(pinned).sorted()); \
            pinned but not reflected: \(pinned.subtracting(reflected).sorted())
            """)
    }

    /// The bounds the namespace's soundness rules hold a vocabulary, the presentation strings and the
    /// peer-name cap to are those of the consumers they protect, so a sound namespace names no value a
    /// receiver refuses or cuts: the summary decode's 200 characters (`PayloadSummary`'s, in
    /// ProximityKit's `Wire/`, out of `Namespace/`'s reach), which bound the session messages' titles
    /// and every mesh message, signed as its frame's title; the coordinator's 32-character capability
    /// cut; the routed manifest's 64-byte type token; the 12 and 16 hex characters after each
    /// instance-name prefix; and the name display's 16-character fingerprint, which the peer-name cap
    /// may not cut short.
    @Test func theNamespacesSoundnessBoundsAreItsConsumersBounds() {
        let bounds: [(name: String, namespace: Int, consumer: Int)] = [
            ("summary title characters", ProximityNamespace.maximumSummaryTitleCharacters,
             PayloadSummary.maxDetailCharacters),
            ("capability token bytes", ProximityNamespace.maximumCapabilityTokenBytes,
             ProximityCoordinator.maxCapabilityTokenLength),
            ("routed-type token bytes", ProximityNamespace.maximumRoutedTypeTokenBytes,
             MeshRoutedManifestFormat.maxTypeTokenLength),
            ("mesh instance-name hex characters", ProximityNamespace.meshInstanceNameTokenLength,
             MeshLinkAdvertisement.instanceNameTokenLength),
            ("presence instance-name hex characters", ProximityNamespace.presenceInstanceNameTokenLength,
             2 * PresenceEpochPosture.instanceNameEntropyByteCount),
            ("fingerprint characters", ProximityNamespace.peerNameFingerprintLength,
             PeerNameDisplay.fingerprintLength)
        ]
        // R2: bounded by the six bounds.
        for bound in bounds {
            #expect(bound.namespace == bound.consumer,
                    "the namespace allows \(bound.namespace) \(bound.name); its consumer \(bound.consumer)")
        }
        #expect(ProximityNamespace.maximumSummaryTitleCharacters == Self.frozenNumber("payloadSummary.maxDetailCharacters"))
        #expect(ProximityNamespace.maximumCapabilityTokenBytes == Self.frozenNumber("capability.maxTokenLength"))
        let meshBounds = Set(ProximityNamespace.fernlet.family.vocabulary.tokenFields
            .filter { $0.field.hasPrefix("family.vocabulary.mesh.") }.map(\.maximumBytes))
        #expect(meshBounds == [PayloadSummary.maxDetailCharacters], "the mesh messages are judged at \(meshBounds) bytes")
    }

    /// The frozen title of the session message named `name`; empty for a name the table does not hold.
    static func frozenTitle(_ name: String) -> String {
        sessionMessages.first { $0.name == name }?.title ?? ""
    }

    /// The paths of every string, token set or list and byte string under `value`, by reflection over
    /// its labeled children; empty if the walk was cut short, which fails the cell that reads it.
    private static func reflectedLeaves(of value: Any, under root: String) -> [String] {
        var leaves: [String] = []
        var pending: [(path: String, value: Any)] = [(path: root, value: value)]
        var visits = 0
        // R2: at most 128 nodes; the vocabulary and the radios hold 74 between them.
        while visits < 128, let node = pending.popLast() {
            visits += 1
            if node.value is String || node.value is Set<String> || node.value is [String] || node.value is Data {
                leaves.append(node.path)
                continue
            }
            pending += Mirror(reflecting: node.value).children.compactMap { child in
                // An optional's own `some` is no part of the path.
                child.label.map { (path: $0 == "some" ? node.path : node.path + "." + $0, value: child.value) }
            }
        }
        return pending.isEmpty ? leaves : []
    }

    // MARK: Group 14 — the ranging seam and the local name

    /// One provider row: what the provider is, for failure messages, and how to build a fresh one.
    typealias ProviderRow = (name: String, make: @MainActor () -> any RangingProvider)

    /// The ranging providers this group observes without UWB, each built fresh by its row:
    /// `NIRangingSession` told it has none, which reads no capability and creates no `NISession`, and,
    /// since plan step A0.6.3, ProximityKit's `NoopRangingProvider`, the provider a host without
    /// ranging answers, which touches no framework.
    static func noHardwareProviders() -> [ProviderRow] {
        let session: ProviderRow = ("NIRangingSession(isHardwareSupported: false)",
                                    { NIRangingSession(isHardwareSupported: false) })
        let noop: ProviderRow = ("NoopRangingProvider()", { NoopRangingProvider() })
        return [session, noop]
    }

    /// The providers without UWB a coordinator is built over: the test target's `MockRangingProvider`
    /// told it has none, first, then ``noHardwareProviders()``.
    static func coordinatorProviders() -> [ProviderRow] {
        let mock: ProviderRow = ("MockRangingProvider(isHardwareSupported: false)",
                                 { MockRangingProvider(isHardwareSupported: false) })
        return [mock] + noHardwareProviders()
    }

    /// Whether `error` is a provider's refusal for want of ranging hardware: since plan step A0.6.3 the
    /// protocol-level `RangingError.hardwareUnsupported`, which `NIRangingSession`,
    /// `NoopRangingProvider` and the mock all throw; until then `NIRangingSession.RangingError`.
    static func isHardwareUnsupported(_ error: any Error) -> Bool {
        (error as? RangingError) == .hardwareUnsupported
    }

    /// A ranging provider without UWB, observed call by call: it says it has none; its state reads the
    /// manual-commit fallback, `fallback(rssiOnly: true)`, from construction and again when it is
    /// started (a start that does not throw), then `idle` when it is stopped; its distance stream never
    /// sends a value and never completes; and it refuses a discovery token as `hardwareUnsupported`.
    /// What a coordinator degrades to the manual commit on: what an iPad runs, and what a host without
    /// ranging answers.
    @Test func aProviderWithoutUWBReportsTheFallbackAndOffersNoToken() async throws {
        // R2: bounded by the providers.
        for provider in Self.noHardwareProviders() {
            let ranging = provider.make()
            #expect(!ranging.isHardwareSupported, "\(provider.name) claims UWB")
            var states: [RangingState] = []
            var distances = 0
            var completions = 0
            let stateSink = ranging.state.sink { states.append($0) }
            let distanceSink = ranging.distance.sink(receiveCompletion: { _ in completions += 1 },
                                                     receiveValue: { _ in distances += 1 })
            try await ranging.start(with: Data([1, 2, 3]))
            await ranging.stop()
            #expect(states == [.fallback(rssiOnly: true), .fallback(rssiOnly: true), .idle],
                    "\(provider.name)'s state read \(states)")
            #expect(distances == 0 && completions == 0,
                    "\(provider.name)'s distance stream sent \(distances) values and \(completions) completions")
            do {
                _ = try await ranging.myDiscoveryToken()
                Issue.record("\(provider.name) offered a discovery token")
            } catch {
                #expect(Self.isHardwareUnsupported(error), "\(provider.name) refused the token with \(error)")
            }
            stateSink.cancel()
            distanceSink.cancel()
        }
    }

    /// A coordinator over a provider without UWB introduces itself as `rssi` with exactly the keys
    /// `capabilities` and `rangingMode`, the list empty, with no discovery token and no prekey bundle,
    /// and waits at the manual-commit gate whether its peer introduced itself as `rssi` or as `uwb`
    /// with a token; a provider without hardware is never started. Driven over the rig, as every
    /// session message here is.
    @Test func aCoordinatorWithoutUWBIntroducesItselfAsRSSIWithNoToken() async throws {
        let peers = [
            VocabularyCoordinatorRig.IntroductionBody(rangingMode: "rssi", capabilities: nil),
            VocabularyCoordinatorRig.IntroductionBody(rangingMode: "uwb", capabilities: nil,
                                                      discoveryToken: Data(repeating: 0xAB, count: 32))
        ]
        // R2: bounded by the providers × the two peers.
        for provider in Self.coordinatorProviders() {
            for body in peers {
                let ranging = provider.make()
                let rig = try VocabularyCoordinatorRig(namespace: .fernlet, ranging: ranging)
                defer { rig.forgetKeychainRows() }
                let peer = try await rig.handshake(payload: JSONEncoder().encode(body))
                let sent = try rig.sentEnvelopes()
                await rig.coordinator.cancel()
                let over = "over \(provider.name), with a \(body.rangingMode) peer"
                #expect(peer != nil, "\(over), the coordinator never reached the manual-commit gate")
                let introduction = try #require(sent.first, "\(over), the coordinator sent nothing")
                #expect(introduction.payloadTypeToken == Self.frozen("payloadType.identityIntroduction"),
                        "\(over), the first frame was \(introduction.payloadTypeToken)")
                let fields = try #require(
                    try JSONSerialization.jsonObject(with: introduction.payload) as? [String: Any],
                    "\(over), the introduction's body is no JSON object")
                #expect(Set(fields.keys) == ["capabilities", "rangingMode"], "\(over), it carries \(fields.keys.sorted())")
                #expect(fields["rangingMode"] as? String == Self.frozen("rangingMode.rssi"),
                        "\(over), it introduced itself as \(String(describing: fields["rangingMode"]))")
                #expect(fields["capabilities"] as? [String] == [], "\(over), it advertised \(String(describing: fields["capabilities"]))")
                if let mock = ranging as? MockRangingProvider {
                    #expect(!mock.startCalled, "\(over), a provider without hardware was started")
                }
            }
        }
    }

    /// The local name's rows over a host's own fallback: a `proximityDisplayName` setting, the fallback
    /// its host states and the name it resolves to. Spaces and tabs (`CharacterSet.whitespaces`: Unicode
    /// Zs, the no-break space among them, and U+0009) are trimmed from both ends of the setting and line
    /// breaks are not; the fallback is taken only when nothing is left, and exactly as the host states
    /// it, never trimmed. Written by hand, and confirmed by a Python predicate (`c == "\t"` or category
    /// Zs), never by `str.strip()`, which strips a line break.
    static let fallbackNameRows: [(setting: String, fallback: String, resolved: String)] = [
        ("Ada", "Golden Device", "Ada"),
        ("  Ada  ", "Golden Device", "Ada"),
        ("\tAda\t", "Golden Device", "Ada"),
        ("\u{00A0}Ada\u{00A0}", "Golden Device", "Ada"),
        ("", "Golden Device", "Golden Device"),
        ("   ", " Spaced ", " Spaced "),
        ("\n", "Golden Device", "\n"),
        ("\nAda\n", "Golden Device", "\nAda\n")
    ]

    /// `resolvedProximityDisplayName` over a host that states its own fallback (plan step A0.6.2): the
    /// setting trimmed by ``fallbackNameRows``' rule, or, when that leaves nothing, the host's fallback,
    /// untrimmed. ProximityKit's rule alone, on a host of `.fernlet` this cell builds per row; the
    /// fallback Fernlet's host states, this device's name, is `FernletFeatureGoldenTests`' group 30.
    @Test func theLocalNameIsThePreferenceTrimmedOrTheHostsFallback() {
        // R2: bounded by the rows.
        for row in Self.fallbackNameRows {
            let host = PresentationNamespaceHost(namespace: .fernlet, displayName: row.setting,
                                                 fallbackName: row.fallback)
            let resolved = host.resolvedProximityDisplayName
            #expect(resolved == row.resolved, """
                \(row.setting.debugDescription) over the fallback \(row.fallback.debugDescription) \
                resolved to \(resolved.debugDescription)
                """)
        }
    }

    // MARK: Group 15 — the recipe pair session's advertisement and envelope

    /// The TXT fields a recipe-share manager over `host` hands its radio to advertise: since plan step
    /// A0.7.3 its pair session's, `ProximityRecipeShareManager(store: host).pairSession.discoveryInfoForTesting`,
    /// the production builder (read on the session directly, never through a test binding); until then
    /// the manager's own.
    ///
    /// Since ProximityKit 0.2.0 (SEC-L29) the record names the device only under the person's opt-in,
    /// so the manager is opted in first: the cap is what this reads, and the cap binds the opt-in's name.
    static func recipeAdvertisedFields(host: any ProximityHost) -> [String: String] {
        let manager = ProximityRecipeShareManager(store: host)
        manager.pairSession.setNameDisclosure(toEveryone: true, friendTags: [])
        return manager.pairSession.discoveryInfoForTesting
    }

    /// The radio a recipe-share manager over `host` builds: since plan step A0.7.3 its pair session's,
    /// `ProximityRecipeShareManager(store: host).pairSession.radioForTesting`; until then the manager's own.
    static func recipeManagerRadio(host: any ProximityHost) -> any ProximityPairRadioSession {
        ProximityRecipeShareManager(store: host).pairSession.radioForTesting
    }

    /// The recipe radio for `namespace`, built explicitly: since plan step A0.7.3
    /// `NetworkPairSession(namespace:profile:)` under Fernlet's recipe profile on `namespace`,
    /// FernletConnections' `recipeShare(in:)`; until then the radio's own `init(namespace:)`.
    static func recipeRadio(namespace: ProximityNamespace) -> NetworkPairSession {
        NetworkPairSession(namespace: namespace, profile: .recipeShare(in: namespace))
    }

    /// The canonical bytes of 15b's recipe envelope, schema 2 under `.fernlet`'s labels: 336 bytes,
    /// derived by two independent Python implementations from `CanonicalByteWriter`'s fields.
    static let recipeEnvelopeCanonicalHex = [
        "00000000000000266665726e6c65742e63616e6f6e6963616c2e6964656e746974792d656e76656c6f70652e76320000",
        "0000000000020a0a0a0a1b1b4c4c8d8d2e2e2e2e2e2e0000000000000020010101010101010101010101010101010101",
        "010101010101010101010101010100000000000000200202020202020202020202020202020202020202020202020202",
        "0202020202020000000000000005526f62696e0100000000000000106234636234623933633430323763653300000000",
        "000000176665726e6c65742e7265636970652e73686172652e7631010000000000000020030303030303030303030303",
        "0303030303030303030303030303030303030303000000000000000c5265636970652073686172650000000000000000",
        "03000000000000000000000000000000000d7365616c65642d726563697065000000006553f10001000000006553f22c"
    ].joined()

    /// SHA-256 over ``recipeEnvelopeCanonicalHex``'s bytes, by the same two computations.
    static let recipeEnvelopeCanonicalSHA256 = "5d826c78080fec0b18ac4a8d1df3589790a46acab45cd346e48b3d916eddc0ef"

    /// **15a.** The recipe radio advertises its frozen fields on its own row. The owner's half, through
    /// the production builder, is exactly `v`, `mode`, `name`, `si` (ProximityKit 0.3.0: this phone reads a
    /// sealed introduction) and `f` (ProximityKit 0.3.1, the one-radio decision of 2026-12-17: workouts ride the
    /// recipe radio and the record says so with the feature `workout`, a decision and not a re-pin; a Fernlet from
    /// before it carries the key through and reads nothing from it) for a host named Alex, and the name is
    /// omitted, not cut, for one grapheme wider than a TXT value; the radio joins its own `sid`, withholds
    /// `fp` and keeps at most eight fields, each entry within DNS-SD's 255 bytes; the record's keys and
    /// version are their frozen spellings, which the dial hello's keys equal; the radio a manager builds
    /// is the recipe row's service type and ALPN; and the `sighted` audit line says whether a browsed
    /// record is a recipe advertisement.
    @Test func theRecipeRadioAdvertisesItsFrozenFieldsOnItsOwnRow() throws {
        Self.expectRecipeOwnerFields()
        try Self.expectRecipeRadioJoin()
        try Self.expectRecipeKeySpellings()
        Self.expectRecipeRadioRow()
        Self.expectRecipeSightingContext()
    }

    /// 15a's owner half: the fields the manager builds for a host named Alex, and for a host whose name
    /// is one grapheme of 81 UTF-8 bytes (`e` under forty U+0301), which no TXT value can carry.
    static func expectRecipeOwnerFields() {
        let named = recipeAdvertisedFields(host: PresentationNamespaceHost(namespace: .fernlet, displayName: "Alex"))
        #expect(named == ["v": "1", "mode": "recipe", "name": "Alex", "si": "1", "f": "workout"],
                "the owner's fields for Alex are \(named)")
        let wide = "e" + String(repeating: "\u{0301}", count: 40)
        #expect(wide.count == 1 && wide.utf8.count == 81, "the wide name is \(wide.count) graphemes, \(wide.utf8.count) bytes")
        let unnamed = recipeAdvertisedFields(host: PresentationNamespaceHost(namespace: .fernlet, displayName: wide))
        #expect(unnamed == ["v": "1", "mode": "recipe", "si": "1", "f": "workout"],
                "a name no TXT value can carry was advertised as \(unnamed)")
        // SEC-L29 (ProximityKit 0.2.0): without the person's opt-in the record names nobody.
        let host = PresentationNamespaceHost(namespace: .fernlet, displayName: "Alex")
        let quiet = withExtendedLifetime(host) {   // the session's `store` is `unowned`
            ProximityRecipeShareManager(store: host).pairSession.discoveryInfoForTesting
        }
        #expect(quiet == ["v": "1", "mode": "recipe", "si": "1", "f": "workout"], "the default record names the device: \(quiet)")
    }

    /// 15a's join: the radio's published record for Alex's fields plus `fp` is the four fields with its
    /// own `sid` and no `fp`, each `key=value` entry its frozen byte count; and an owner with nine keys
    /// keeps the `sid` and the first seven keys alone.
    static func expectRecipeRadioJoin() throws {
        let radio = recipeRadio(namespace: .fernlet)
        defer { radio.stop() }
        let posture = try radio.runWithoutRadiosForTesting(
            advertisement: ["v": "1", "mode": "recipe", "name": "Alex", "fp": "abcd"])
        let fields = radio.advertisedFieldsForTesting
        #expect(posture.sessionID.utf8.count == 36, "the radio's sid is \(posture.sessionID)")
        #expect(fields == ["mode": "recipe", "name": "Alex", "sid": posture.sessionID, "v": "1"], "published \(fields)")
        let entries = Dictionary(uniqueKeysWithValues: fields.map { ($0.key, "\($0.key)=\($0.value)".utf8.count) })
        #expect(entries == ["mode": 11, "name": 9, "sid": 40, "v": 3], "the entries' byte counts are \(entries)")
        let crowded = recipeRadio(namespace: .fernlet)
        defer { crowded.stop() }
        let nine = Dictionary(uniqueKeysWithValues: (0..<9).map { ("k\($0)", "x") })
        let crowdedPosture = try crowded.runWithoutRadiosForTesting(advertisement: nine)
        var seven = Dictionary(uniqueKeysWithValues: (0..<7).map { ("k\($0)", "x") })
        seven["sid"] = crowdedPosture.sessionID
        let kept = crowded.advertisedFieldsForTesting
        #expect(kept == seven, "an owner of nine keys published \(kept.keys.sorted())")
        let widest = (Array(fields) + Array(kept)).map { "\($0.key)=\($0.value)".utf8.count }.max() ?? 0
        #expect(widest <= 255, "an entry of \(widest) bytes was published")
    }

    /// 15a's spellings: the record's keys, its version and its entry bound as frozen literals, and the
    /// dial hello's keys exactly the record's `sid` and `v`.
    static func expectRecipeKeySpellings() throws {
        let spellings = [ProximityPairAdvertisement.versionKey, ProximityPairAdvertisement.sessionIDKey,
                         ProximityPairAdvertisement.nameKey, ProximityPairAdvertisement.modeKey,
                         ProximityPairAdvertisement.version]
        #expect(spellings == ["v", "sid", "name", "mode", "1"], "the record's keys and version are \(spellings)")
        #expect(ProximityPairAdvertisement.maxEntryByteCount == 255,
                "an entry may hold \(ProximityPairAdvertisement.maxEntryByteCount) bytes")
        let hello = try ProximityPairDialHello.encoded(sessionID: "550e8400-e29b-41d4-a716-446655440000")
        let object = try #require(try JSONSerialization.jsonObject(with: hello) as? [String: Any], "the hello is no JSON object")
        #expect(Set(object.keys) == ["sid", "v"], "the hello's keys are \(object.keys.sorted())")
    }

    /// 15a's row: the radio a recipe-share manager over a host of `.fernlet` builds advertises and
    /// browses the recipe row's service type and binds its ALPN.
    static func expectRecipeRadioRow() {
        let host = PresentationNamespaceHost(namespace: .fernlet, displayName: "Alex")
        let radio = recipeManagerRadio(host: host) as? NetworkPairSession
        #expect(radio?.serviceType == "_fernlet-recipe2._udp", "the manager's radio browses \(radio?.serviceType ?? "nothing")")
        #expect(radio?.alpn == "fernlet-recipe-v1", "the manager's radio binds \(radio?.alpn ?? "nothing")")
    }

    /// 15a's sighting: one `pair.quic.sighted` line per browsed record, its `recipe` context `true` for
    /// a recipe advertisement and `false` for another mode. The capture is process-global and other
    /// suites write `pair.quic.*` lines, so each record is browsed under an instance name no other
    /// suite uses, and only the lines whose `peer` is this radio's salted label for that key count.
    static func expectRecipeSightingContext() {
        let radio = recipeRadio(namespace: .fernlet)
        let prefix = ProximityNamespace.fernlet.family.radios.meshInstanceNamePrefix
        let rows = [(name: prefix + "a07015a0000000a1", mode: "recipe", recipe: "true"),
                    (name: prefix + "a07015a0000000a2", mode: "near", recipe: "false")]
        let capture = MeshRoutedBackpressureAuditCapture()
        capture.install()
        defer { capture.uninstall() }
        // R2: bounded by the two rows.
        for row in rows {
            let key = MeshLinkKey("\(row.name).\(radio.serviceType).local.")
            radio.noteBrowsedForTesting(key, instanceName: row.name, advertisement: ["v": "1", "mode": row.mode, "sid": "abc"])
            let label = radio.peerLabel(for: key)
            let lines = capture.count(of: "pair.quic.sighted", where: { $0["peer"] == label })
            let marked = capture.count(of: "pair.quic.sighted", where: { $0["peer"] == label && $0["recipe"] == row.recipe })
            #expect(lines == 1 && marked == 1, "a `\(row.mode)` record was sighted \(lines) times, \(marked) with recipe=\(row.recipe)")
        }
    }

    /// **15b.** A recipe envelope signs its frozen canonical bytes: schema 2 under `.fernlet`'s labels,
    /// built with the raw-token initializer (sender keys `0x01` and `0x02` × 32, `Robin`, bob's
    /// fingerprint as recipient, sealed to `0x03` × 32, the summary `Recipe share` with three items,
    /// the payload `sealed-recipe`, created at 1 700 000 000 s and expiring 300 s later), is
    /// ``recipeEnvelopeCanonicalHex``, 336 bytes, whose SHA-256 is ``recipeEnvelopeCanonicalSHA256``.
    /// A second, independent vector on the recipe token beside `ProximityIdentityEnvelopeTests`' own
    /// golden, whose input differs.
    @Test func aRecipeEnvelopeSignsItsFrozenCanonicalBytes() {
        let envelope = ProximityIdentityEnvelope(
            schemaVersion: 2, envelopeID: Self.uuid("0A0A0A0A-1B1B-4C4C-8D8D-2E2E2E2E2E2E"),
            senderSigningPublicKey: Data(repeating: 0x01, count: 32),
            senderKeyAgreementPublicKey: Data(repeating: 0x02, count: 32),
            senderDisplayName: "Robin", recipientFingerprint: "b4cb4b93c4027ce3",
            payloadTypeToken: "fernlet.recipe.share.v1",
            payloadEncryption: .sealedTo(recipientKeyAgreementPublicKey: Data(repeating: 0x03, count: 32)),
            payloadSummary: PayloadSummary(title: "Recipe share", subtitle: nil, itemCount: 3, dateRange: nil, extraDetails: [:]),
            payload: Data("sealed-recipe".utf8), createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            expiresAt: Date(timeIntervalSince1970: 1_700_000_300), signature: Data())
        let bytes = canonicalBytes(for: envelope, in: .fernlet)
        #expect(bytes.count == 336, "the recipe envelope's canonical bytes are \(bytes.count) bytes")
        #expect(Self.hex(bytes) == Self.recipeEnvelopeCanonicalHex, "actual recipe envelope canonical hex = \(Self.hex(bytes))")
        let digest = Self.hex(Data(SHA256.hash(data: bytes)))
        #expect(digest == Self.recipeEnvelopeCanonicalSHA256, "actual recipe envelope canonical SHA-256 = \(digest)")
    }

    // MARK: Helpers

    /// Compares every row that has an accessor with its frozen literal, byte for byte, recording each
    /// mismatch with today's bytes; returns how many rows were compared.
    @discardableResult
    static func expectFrozen(_ rows: [VocabularyGoldenRow]) -> Int {
        var compared = 0
        // R2: bounded by the rows.
        for row in rows {
            guard let today = row.today else { continue }
            compared += 1
            #expect(Data(today.utf8) == Data(row.frozen.utf8),
                    "\(row.field) is \(today) (UTF-8 \(Self.hex(Data(today.utf8)))); its frozen spelling is \(row.frozen)")
        }
        return compared
    }

    /// Compares every number row with its frozen value; returns how many rows were compared.
    @discardableResult
    static func expectFrozen(_ rows: [VocabularyGoldenNumber]) -> Int {
        // R2: bounded by the rows.
        for row in rows {
            #expect(row.today == row.frozen, "\(row.field) is \(row.today); it is frozen at \(row.frozen)")
        }
        return rows.count
    }

    /// The frozen literal of `field`; empty for a field no table holds, which fails what reads it.
    static func frozen(_ field: String) -> String {
        allRows.first { $0.field == field }?.frozen ?? ""
    }

    /// The frozen number of `field`; -1 for a field no table holds.
    static func frozenNumber(_ field: String) -> Int {
        allNumbers.first { $0.field == field }?.frozen ?? -1
    }

    /// `seconds` after the fixtures' fixed instant, 2023-11-14T22:13:20Z.
    static func at(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: 1_700_000_000 + seconds)
    }

    /// A fixture id; a malformed literal falls back to a random id, which fails every golden it reaches.
    static func uuid(_ text: String) -> UUID {
        UUID(uuidString: text) ?? UUID()
    }

    /// Lowercase hex.
    static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    /// The subject common name Security reads out of a certificate's DER; nil when it parses no
    /// certificate or no common name.
    static func commonName(of certificateDER: Data) -> String? {
        guard let certificate = SecCertificateCreateWithData(nil, certificateDER as CFData) else { return nil }
        var commonName: CFString?
        guard SecCertificateCopyCommonName(certificate, &commonName) == errSecSuccess else { return nil }
        return commonName.map { $0 as String }
    }

    /// A keychain service no other test uses, in the `.test.` family the wipe wall's discovery skips.
    static func isolatedIdentityService() -> String {
        "com.fernlet.identity.test.vocabularygolden.\(UUID().uuidString)"
    }
}

// MARK: - A coordinator on a fabric endpoint

/// One friend-mode coordinator on one endpoint of a two-endpoint `FakePeerNetwork`, its peer driven by
/// hand: the peer signs what it sends with an identity of its own, the fabric carries it on the
/// virtual clock, and every frame the coordinator sends is read back off its endpoint.
///
/// The coordinator is built with ``displayName``, the rig's own (the engine has no default name),
/// and on a ranging provider with no UWB (a `MockRangingProvider` told it has none, or the provider
/// without UWB a cell hands it), so a verified introduction lands it at the manual-commit gate. Both
/// identities are of the namespace the cell hands the rig (`.fernlet` for the argument-less
/// initializer), and the peer sends its introduction and its ping under that namespace's session
/// messages, as a peer of its family does.
@MainActor
final class VocabularyCoordinatorRig {

    /// The name the coordinator advertises and discloses after its commit. Spells no `fernlet`, so a
    /// deleted spelling can never pass for it.
    static let displayName = "Golden Rig"

    /// The body of an identity introduction as a peer sends it: its ranging mode, its capability list
    /// or none at all — an older peer's introduction carries no `capabilities` key — and the discovery
    /// token a UWB peer sends, or none. The synthesized encoder omits a nil key, so a body without a
    /// token is the bytes it was before group 14 added the key.
    struct IntroductionBody: Encodable {
        /// The sender's ranging mode token.
        let rangingMode: String
        /// The advertised capability tokens, or nil for no key at all.
        let capabilities: [String]?
        /// The sender's discovery token, or nil for no key at all.
        var discoveryToken: Data? = nil
    }

    /// The body of a session heartbeat ping as a peer sends it.
    struct HeartbeatBody: Encodable {
        /// `ping`.
        let kind: String
        /// The id an acknowledgement quotes back.
        let heartbeatID: UUID
        /// When the ping was sent.
        let sentAt: Date
    }

    /// Held strongly: an endpoint points at its fabric weakly.
    let network: FakePeerNetwork
    /// The coordinator's endpoint; its `sentFrames` are what the coordinator signed.
    let local: FakePeerTransport
    /// The coordinator's handle on the fabric.
    let localHandle: PeerHandle
    /// The hand-driven peer's endpoint.
    let remote: FakePeerTransport
    /// The peer's handle, which the coordinator sees as its peer.
    let remoteHandle: PeerHandle
    /// The coordinator's identity.
    let identity: IdentityService
    /// The peer's identity, which signs everything the peer sends and opens what it is sent.
    let remoteIdentity: IdentityService
    /// The namespace both identities are of.
    let namespace: ProximityNamespace
    /// The coordinator under test.
    let coordinator: ProximityCoordinator
    /// The two throwaway keychain services, removed by ``forgetKeychainRows()``.
    private let services: [String]

    /// The rig under `.fernlet`.
    convenience init() throws {
        try self.init(namespace: .fernlet)
    }

    /// Two provisioned identities of `namespace` on throwaway services, the fabric, and the
    /// coordinator, ranging over `ranging`, or over a `MockRangingProvider` with no UWB when a cell hands
    /// none (resolved here: a main-actor value cannot be a default argument).
    init(namespace: ProximityNamespace, ranging: (any RangingProvider)? = nil) throws {
        let localService = ProximityVocabularyGoldenTests.isolatedIdentityService()
        let remoteService = ProximityVocabularyGoldenTests.isolatedIdentityService()
        let localIdentity = IdentityService(namespace: namespace, keychainService: localService)
        let peerIdentity = IdentityService(namespace: namespace, keychainService: remoteService)
        try localIdentity.ensureProvisioned()
        try peerIdentity.ensureProvisioned()
        let fabric = FakePeerNetwork()
        let near = fabric.addEndpoint(named: "vocabulary-local")
        let far = fabric.addEndpoint(named: "vocabulary-remote")
        services = [localService, remoteService]
        self.namespace = namespace
        identity = localIdentity
        remoteIdentity = peerIdentity
        network = fabric
        local = near.transport
        localHandle = near.handle
        remote = far.transport
        remoteHandle = far.handle
        coordinator = ProximityCoordinator(
            identity: localIdentity, transport: near.transport,
            ranging: ranging ?? MockRangingProvider(isHardwareSupported: false),
            replayCache: ReplayCache(), displayName: Self.displayName, timeoutSeconds: 0)
    }

    /// Removes both identities' keychain rows.
    func forgetKeychainRows() {
        // R2: bounded by the two services.
        for service in services {
            KeychainItem.deleteAll(service: service)
        }
    }

    /// Starts the coordinator in friend mode as the browser, opens the link, and lets the peer's
    /// introduction (built over `payload`, under the rig's namespace's introduction token and title)
    /// arrive. Returns the peer identity the coordinator holds at the manual-commit gate, or nil when
    /// it never got there.
    func handshake(payload: Data) async throws -> ProximityCoordinator.PeerIdentity? {
        await coordinator.begin(role: .browser, policy: .friendWhenClose)
        network.connect(localHandle, remoteHandle)
        network.clock.advance(by: FakePeerNetwork.defaultLatency)
        await Self.settle { self.local.sentFrames.count >= 1 }
        let introduction = namespace.family.vocabulary.session.identityIntroduction
        try await deliver(ProximityIdentityEnvelope.signed(
            identityService: remoteIdentity, senderDisplayName: "", payloadTypeToken: introduction.payloadType,
            payloadSummary: PayloadSummary(title: introduction.summaryTitle), payload: payload))
        await Self.settle {
            if case .awaitingManualCommit = self.coordinator.state { return true }
            return false
        }
        guard case .awaitingManualCommit(let peer) = coordinator.state else { return nil }
        return peer
    }

    /// A ping from the peer, under the rig's namespace's heartbeat, which a connected coordinator
    /// must answer.
    func heartbeatPing() throws -> ProximityIdentityEnvelope {
        let body = HeartbeatBody(kind: "ping", heartbeatID: UUID(), sentAt: Date())
        let heartbeat = namespace.family.vocabulary.session.heartbeat
        return try ProximityIdentityEnvelope.signed(
            identityService: remoteIdentity, senderDisplayName: "", payloadTypeToken: heartbeat.payloadType,
            payloadSummary: PayloadSummary(title: heartbeat.pingTitle), payload: JSONEncoder().encode(body))
    }

    /// Sends `envelope` from the peer across the fabric and runs the clock until it lands.
    func deliver(_ envelope: ProximityIdentityEnvelope) async throws {
        try await remote.send(JSONEncoder().encode(envelope), to: localHandle, mode: .reliable)
        network.clock.advance(by: FakePeerNetwork.defaultLatency)
    }

    /// Every frame the coordinator sent, decoded as the envelope it is.
    func sentEnvelopes() throws -> [ProximityIdentityEnvelope] {
        try local.sentFrames.map { try JSONDecoder().decode(ProximityIdentityEnvelope.self, from: $0.data) }
    }

    /// Yields until `condition` holds, a bounded number of times: the coordinator reacts to its
    /// transport on main-actor tasks it spawns, and nothing here sleeps or reads a wall clock.
    @discardableResult
    static func settle(_ condition: () -> Bool) async -> Bool {
        // R2: bounded by 2 000 yields.
        for _ in 0..<2_000 {
            if condition() { return true }
            await Task.yield()
        }
        return condition()
    }
}

// MARK: - A host of one namespace

/// A `FernletSocialHost` that supplies the namespace a cell hands it, the fallback name a cell may hand
/// it and the requirements with no default, so a presence or recipe-share manager can be built over
/// `.fernlet` or over a namespace whose presentation strings or peer-name policy are its own, and the
/// local name read over a fallback of the cell's choosing. Building one touches no disk and no keychain.
@MainActor
private final class PresentationNamespaceHost: FernletSocialHost {
    let proximityNamespace: ProximityNamespace
    let proximityInstallBinding: any ProximityInstallBinding = FernletDeviceBindingAdapter()
    let proximityTrustVault = ProximityTrustVault()
    var proximityTrustStore: any ProximityTrustStore { proximityTrustVault }
    let proximityDisplayName: String
    let proximityFallbackDisplayName: String
    var trustedProximityPeers: [ProximityTrustedPeerRecord] { proximityTrustVault.trustedPeers }

    /// A host of `namespace` whose user goes by `displayName`, or by the coordinator rig's name when a
    /// cell hands it none, and which, when that name trims to nothing, goes by `fallbackName`.
    init(namespace: ProximityNamespace, displayName: String? = nil, fallbackName: String = "Golden Device") {
        proximityNamespace = namespace
        proximityDisplayName = displayName ?? VocabularyCoordinatorRig.displayName
        proximityFallbackDisplayName = fallbackName
    }

    func isBlockedFingerprint(_ fingerprint: String) -> Bool { proximityTrustVault.isBlockedFingerprint(fingerprint) }
    func blockProximityPeer(signingPublicKey: Data) { proximityTrustVault.block(signingPublicKey: signingPublicKey) }
    func makeProximityTrustPolicy() -> any ProximityTrustPolicy { FriendSessionTrustPolicy(vault: proximityTrustVault) }
}

// MARK: - A host of one namespace on a scratch root

/// A `FernletSocialHost` that supplies the namespace a cell hands it on a scratch sidecar root and
/// seal-key services of its own, so a mesh manager, or Fernlet's composition over one, can be built over
/// `.fernlet` or over a namespace whose tokens are its own and touch nothing another suite holds.
/// ``tearDown()`` removes the root and both seal-key rows.
@MainActor
private final class ScratchNamespaceHost: FernletSocialHost {
    let proximityNamespace: ProximityNamespace
    let proximityInstallBinding: any ProximityInstallBinding = FernletDeviceBindingAdapter()
    let proximitySupportDirectory: URL
    let meshSessionStorage: MeshSessionStorageScope
    let meshRoutedStorage: MeshRoutedStorageScope
    let proximityTrustVault = ProximityTrustVault()
    var proximityTrustStore: any ProximityTrustStore { proximityTrustVault }
    var proximityDisplayName: String { VocabularyCoordinatorRig.displayName }
    var trustedProximityPeers: [ProximityTrustedPeerRecord] { proximityTrustVault.trustedPeers }

    /// A host of `namespace` on a fresh scratch root and fresh `.test.` seal-key services.
    init(namespace: ProximityNamespace) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("VocabularyGoldenHost-\(UUID().uuidString)", isDirectory: true)
        proximityNamespace = namespace
        proximitySupportDirectory = root
        meshSessionStorage = MeshSessionStorageScope(
            namespace: namespace, directory: root,
            keychainService: "com.fernlet.mesh-session.test.vocabularygolden.\(UUID().uuidString)",
            installBinding: FernletDeviceBindingAdapter())
        meshRoutedStorage = MeshRoutedStorageScope(
            namespace: namespace, directory: root,
            keychainService: "com.fernlet.mesh-routed.test.vocabularygolden.\(UUID().uuidString)",
            installBinding: FernletDeviceBindingAdapter())
    }

    func isBlockedFingerprint(_ fingerprint: String) -> Bool { proximityTrustVault.isBlockedFingerprint(fingerprint) }
    func blockProximityPeer(signingPublicKey: Data) { proximityTrustVault.block(signingPublicKey: signingPublicKey) }
    func makeProximityTrustPolicy() -> any ProximityTrustPolicy { FriendSessionTrustPolicy(vault: proximityTrustVault) }

    /// Removes the scratch root and both seal-key rows.
    func tearDown() {
        MeshSessionStore.wipeForDeleteAll(scope: meshSessionStorage)
        MeshRoutedStore.wipeForDeleteAll(scope: meshRoutedStorage)
        try? FileManager.default.removeItem(at: proximitySupportDirectory)
    }
}
