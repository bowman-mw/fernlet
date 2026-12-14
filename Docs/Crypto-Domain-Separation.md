# Cryptographic Domain Separation

**Status:** Enforced. The registry is
[`FernletKit/Sources/FernletCrypto/CryptographicPurpose.swift`](../FernletKit/Sources/FernletCrypto/CryptographicPurpose.swift).
Mechanical enforcement is split across two suites that check different things and are easy to
confuse:
[`CryptographicPurposeBoundaryTests`](../Tests/FernletTests/CryptographicPurposeBoundaryTests.swift)
proves every purpose is **used** (a raw primitive call names one, and the named one matches the bytes
its serializer produces), and
[`CryptographicDomainSeparationTests`](../Tests/FernletTests/CryptographicDomainSeparationTests.swift)
proves the registry's values are **usable** for separation (distinct spellings, distinct derived
keys, non-interchangeable authenticated data). This document is the human half.

**Sibling walls:** the [S3 privacy wall](SPM-Module-Carveup-Plan.md) answers *"which code may touch
sealed data?"*; the [no-tracking wall](No-Tracking-Wall.md) answers *"where may bytes go at all?"*
This one answers a third, narrower question: *"once bytes are encrypted, signed, or hashed, what
stops one context's output being accepted by another?"*

**History.** Domain separation landed in `91c3956` (2026-08-26) and was repaired by `216f1ba` and
`500bee3` the following day. This document was written on 2026-08-27; the round shipped without one,
which is why several of the notes below read as archaeology rather than design.

**ProximityKit's own labels are not read from this registry** since its plan step A0.2
(2026-10-02): they are fields of the namespace its host supplies, with roles ProximityKit fixes. §8
says how that relates to the registry, which keeps 39 twins of them, twins of the four feature
salts Fernlet's namespace declares, and, since plan step A1.0, twins of the signature labels
Fernlet mints for its own features with ProximityKit's host mint (six, ten since household
step 2c, and eleven since step 3a), until they retire.

---

## 1. What a purpose is

A `CryptographicPurpose` is an opaque, immutable string used as a **domain tag**: an extra input,
distinct per context, mixed into a key derivation, an authenticated-data blob, a MAC message, a hash
preimage, or a signature transcript. Its job is to make an output from one context useless in
another.

Concretely, without it:

- The journal, worry-box, menstrual and intimacy columns all derive their encryption key from the
  **same** unlocked content key. Nothing but the HKDF `info` separates them, so a shared domain makes
  every intimacy row readable by the journal's key.
- The heart-drop day tag and the presence epoch tag are both HMACs over time-derived values under a
  shared pair key. A shared domain makes one replayable as the other.
- Every `fernlet.canonical.*` signature is Ed25519 over a serialized struct under the same identity
  key. A shared domain lets a signature collected in one protocol be presented in another.

The type is deliberately hard to misuse:

- **The initializer is `fileprivate`.** No call site can construct a purpose. Production code selects
  a reviewed constant from `FernletCryptoPurpose`, which is the point — a domain assembled at a call
  site is a domain nobody reviewed, and one assembled from *peer or user input* is an attacker
  choosing where their bytes are accepted.
- **It carries its transcript framing.** See §4.
- **It exposes only `rawValue` and `data`.** There is no `init(rawValue:)`, no `Codable`
  conformance, and no decoding path — a purpose can never arrive over the wire.

## 2. The rule: purpose values are frozen protocol data

> **A purpose spelling is an input to a shipped key, digest, or signature. Changing one changes what
> it protects. Treat every spelling in the registry as immutable.**

Three specific prohibitions follow, and each has a different failure mode:

**Never localize a purpose.** This is the token half of the token/display separation the
[localization wall](../Tests/FernletTests/LocalizationBoundaryTests.swift) enforces. A localized
domain derives a different key in every language, so a user who changes their device language loses
every sealed column — silently, because a failed open is indistinguishable from a row that was never
written. No purpose is a display string and none ever will be; they are ASCII protocol tokens and
never reach a screen.

**Never assemble a purpose from input.** Not from a peer's advertised name, not from a user's text,
not from a filename. A domain the other side chooses is not a domain. The `fileprivate` initializer
makes this structural rather than a convention.

**Never rename a purpose casually.** "Casually" is doing real work in that sentence: a rename is a
FORMAT CHANGE, and it needs the same care as any other. The registry's own comment is the short
version — *"A new spelling therefore needs an explicit versioned write format and a legacy read path
at its consumer."*

The tell that a rename is wrong is usually that it looks like an improvement.
`com.fernlet.sealed-backup` is not spelled like its neighbours; `journal-narrative`, `worry-box`,
`menstrual-narrative` and `intimacy-log` carry no namespace or version at all. Every one of those is
load-bearing: they are the exact strings that derive the keys for sealed data already on users'
devices. Tidying them orphans that data permanently — there is no migration, because the old key
cannot be re-derived from the new name.

## 3. The domain inventory

The registry holds **83** purposes across five families. The tables below were generated from it
on 2026-08-27, when it held 47, and have grown by hand since; they list 69. The twelve they lack are
the nine the drift notes after them name, plus three KeyDerivation entries no note recorded until
2026-10-02: `meshTLSExporterV1` (`fernlet.mesh.tls-exporter.v1`, the QUIC channel binding's exporter
label), `meshProbeTLSExporterV1` (`fernlet.mesh.probe.tls-exporter.v1`, the DEBUG probe's) and
`meshSessionContextV1` (`fernlet.mesh.session-context.v1`, the sealed mesh-session context's column
seal). "Consumer" lists the files that name each constant, so an unused entry is visible as an empty
cell; for the 38 entries ProximityKit's protocol used, the consumer is now the twin label in
ProximityKit's namespace (§8). `heartDropPairV1` and `presencePairV1` are twinned too, by the two
feature salts `.fernlet` declares for ProximityKit's pair-secret door (§8): FernletSocial's heart-drop
and presence pair secrets derive under the declared twins.

On 2026-12-03 the household core (step 2a, the `FernletHousehold` module) registered fourteen more:
three signatures, two key derivations, one HMAC label, three AEAD labels and five hashes, all spelled
`fernlet.household.*`. Step 2b registered four more the same day, for what a person owns in their own
iCloud: one HMAC label that names their zones, and the drawer's key derivation, record-name label and
AEAD label. Each has a row in the tables below. With the eighteen the registry held **120** entries
(102 before them); the counts in the paragraph above are older and were not brought forward. None of
the eighteen is a twin: ProximityKit's namespace carries no household label.

On 2026-12-04 step 2c registered three more, for adding one's own device by code (plan section 18):
the codes' signature, the key derivation that seals the add request and the hand-over of the keys to
the new device, and the hash of a device's account (inner tag `0x01` for the new device's, bound to its
keys; `0x03` for the other device's own, made from its own account) and of a whole code that a moving
code's pieces carry (inner tag `0x02`). With them the registry holds **123** entries, which is what
`CryptographicDomainSeparationTests.allDomains` lists. The code signature is signed through
`HouseholdDeviceIdentity`, so the identity adapter over ProximityKit needs a fourth signature twin
(`fernlet.household.device-code.v1`, `.lengthPrefixed`) beside the core's three.

On 2026-12-11 step 2d registered one more, the digests a shared recipe is recognised by (**124**), and
on 2026-12-13 an offer to keep a friend that waits registered its at-rest AEAD label (**125**). On
2026-12-13 step 3a registered the signature of a today row, a row that passes only in person
(`fernlet.household.today-row.v1`, with its twin in `HouseholdSignatureLabels`) and the digest two
phones that meet compare such rows by (`fernlet.household.today-key.hash.v1`). With them the registry
held **127** entries. The radio of the same step registered two more (**129**): the salt of the secret
two devices of a household share for the codes they put on the air (`fernlet.household.radio.pair.v1`,
a third feature salt with its twin in `FernletFeaturePurposes`) and the label of such a code
(`fernlet.household.radio.tag.v1`). Its review added two the same day (**131**): the salt of the key
every frame between two such devices is sealed under (`fernlet.household.radio.line.v1`, a fourth
feature salt) and the authenticated data of that seal (`fernlet.household.radio.frame.v1`). On
2026-12-14 step 3b registered one more (**132**), the digest the shared table's two ids are made by
(`fernlet.household.dish-id.hash.v1`).

`CryptographicDomainSeparationTests.theInventoryCoversEveryDeclaredPurpose()` reads the registry off
disk and requires its own pinned list to match, so a purpose added without a test line fails loudly.
This table is not machine-checked and can drift; the test is the authority on the SET, this document
on the reasoning.

#### Signature

| Constant | Spelling | Framing | Consumer |
|---|---|---|---|
| `identityEnvelopeV2` | `fernlet.canonical.identity-envelope.v2` | `.lengthPrefixed` | `CanonicalSignatureSerializer`, `ProximityIdentityEnvelope` |
| `identityEnvelopeLegacyV1` | `fernlet.canonical.identity-envelope.v1` | `.absent` | `ProximityIdentityEnvelope` |
| `meshAdmissionTokenV2` | `fernlet.canonical.mesh-admission-token.v2` | `.lengthPrefixed` | `CanonicalSignatureSerializer`, `MeshPayloads` |
| `meshAdmissionTokenLegacyV1` | `fernlet.canonical.mesh-admission-token.v1` | `.absent` | `MeshPayloads` |
| `activityDescriptorV2` | `fernlet.canonical.activity-descriptor.v2` | `.lengthPrefixed` | `FeatureCanonicalBytes` |
| `activityJoinTokenV2` | `fernlet.canonical.activity-join-token.v2` | `.lengthPrefixed` | `ActivityPayloads`, `FeatureCanonicalBytes` |
| `activityRosterSnapshotV2` | `fernlet.canonical.activity-roster-snapshot.v2` | `.lengthPrefixed` | `ActivityPayloads`, `FeatureCanonicalBytes` |
| `moderationReportV2` | `fernlet.canonical.moderation-report.v2` | `.lengthPrefixed` | `FeatureCanonicalBytes`, `ModerationReportRelay` |
| `meshProbeChannelIntroductionV1` | `fernlet.mesh.probe.channel-introduction.v1` | `.rawPrefix` | `NetworkMeshFeasibilityProbe` |
| `proximityQRIdentityV1` | `fernlet.verify.qr.v1` | `.rawPrefix` | `ProximityVerification` |
| `proximityQRResponseV1` | `fernlet.verify.response.v1` | `.rawPrefix` | `CoachVerificationCeremony`, `DuressRecoveryCoordinator`, `MeshNetworkManager`, `ProximityVerification` |
| `duressRecoveryRequestV1` | `fernlet.duress.recovery.request.v1` | `.rawPrefix` | `DuressRecoveryCoordinator` |
| `duressRecoveryReplyV1` | `fernlet.duress.recovery.reply.v1` | `.rawPrefix` | `DuressRecoveryCoordinator` |
| `meshRoutedManifestV1` | `fernlet.mesh.routed-manifest.v1` | `.lengthPrefixed` | `CanonicalSignatureSerializer`, `MeshRoutedManifest`, `MeshRoutedManifestVerifier` |
| `meshRoutedChunkV1` | `fernlet.mesh.routed-chunk.v1` | `.lengthPrefixed` | `CanonicalSignatureSerializer`, `MeshChunker`, `MeshChunkVerifier` |
| `meshCustodyReceiptV1` | `fernlet.mesh.custody-receipt.v1` | `.lengthPrefixed` | `CanonicalSignatureSerializer`, `MeshCustodyReceipt`, `MeshCustodyReceiptVerifier` |
| `meshRecipientReceiptV1` | `fernlet.mesh.recipient-receipt.v1` | `.lengthPrefixed` | `CanonicalSignatureSerializer`, `MeshRecipientReceipt`, `MeshRecipientReceiptVerifier` |
| `meshRoutedInventoryDigestV1` | `fernlet.mesh.routed-inventory-digest.v1` | `.lengthPrefixed` | `CanonicalSignatureSerializer`, `MeshRoutedInventory`, `MeshRoutedInventoryVerifier` |
| `meshRoutedDrainAnswerV1` | `fernlet.mesh.routed-drain-answer.v1` | `.lengthPrefixed` | `CanonicalSignatureSerializer`, `MeshRoutedDrainAnswer`, `MeshRoutedDrainAnswerVerifier` |
| `meshKeyAgreementV1` | `fernlet.mesh.key-agreement.v1` | `.lengthPrefixed` | `CanonicalSignatureSerializer`, `MeshKeyAgreementAdvertisement`, `MeshMembershipRecordVerifier` |
| `householdRowV1` | `fernlet.household.row.v1` | `.lengthPrefixed` | `HouseholdRowLayout` (FernletHousehold: the transcript an authored row is signed over, built by `HouseholdAuthoredDraft` and checked when `HouseholdLastingRow` decodes; household step 2a, 2026-12-03) |
| `householdRosterV1` | `fernlet.household.roster.v1` | `.lengthPrefixed` | `HouseholdAddRequest` (FernletHousehold: a newcomer's consent inside an `added` roster statement, over the household, the host, the member id, the phone's keys, the way to its shelf, the stamp and the statements the host relied on; checked when `HouseholdStatement` decodes) |
| `householdKeyCertificateV1` | `fernlet.household.key-certificate.v1` | `.lengthPrefixed` | `HouseholdKeyDraft`, `HouseholdKeyCertificate` (FernletHousehold: the key maker's signature over a household key's certificate: number, id, household, maker, stamp, a commitment to the secret and the digest of who had gone) |
| `householdDeviceCodeV1` | `fernlet.household.device-code.v1` | `.lengthPrefixed` | `HouseholdDeviceCode`, `HouseholdNewDeviceRun`, `HouseholdDeviceOffer`, `HouseholdSession.ownDeviceCode2/4/Again` (FernletHousehold, step 2c, 2026-12-04: the signature over each code two devices of one person show each other to add one of them, over the code's step, the run's random number and its fields; the sealed ones also over the recipient's signing key) |
| `householdTodayRowV1` | `fernlet.household.today-row.v1` | `.lengthPrefixed` | `HouseholdTodayLayout` (FernletHousehold, step 3a, 2026-12-13: the transcript a today row (a dish on the table, what became of it, a walk) is signed over by the device that wrote it, built by `HouseholdTodayDraft` and checked when `HouseholdTodayRow` decodes; such a row passes only in person and is no lasting row) |

#### KeyDerivation

| Constant | Spelling | Consumer |
|---|---|---|
| `sealedBackupLegacyV1` | `com.fernlet.sealed-backup` | `SealedBackupEscrowKey` (the app) |
| `sealedBackupV2` | `com.fernlet.sealed-backup.v2` | `SealedBackupEscrowKey` (the app) |
| `recoveryCodeX25519V1` | `fernlet.recovery-code.x25519.v1` | `RecoveryCode` (FernletCrypto): HKDF-SHA256 `info` turning a recovery code's 128-bit entropy (empty salt) into the X25519 recovery private key (G9-2, 2026-11-15) |
| `recoveryEscrowHPKEV1` | `fernlet.recovery-escrow.hpke.v1` | `RecoveryEscrowSeal` (FernletCrypto): the HPKE `info` each sealed-backup escrow key is sealed to the recovery public key under (base mode, DHKEM(X25519, HKDF-SHA256), HKDF-SHA256, ChaCha20-Poly1305; AAD = SHA-256 of the escrow public key) (G9-2) |
| `proximityTransportV1` | `fernlet.proximity.v1` | `IdentityService` |
| `heartDropPairV1` | `fernlet.heartdrop.v1` | — (FernletSocial's `IdentityService+HeartDrop` derives under its twin, `FernletFeaturePurposes.heartDropPairV1`; §8) |
| `presencePairV1` | `fernlet.presence.tag.v1` | — (FernletSocial's `IdentityService+PresenceTags` derives under its twin, `FernletFeaturePurposes.presencePairV1`; §8) |
| `meshGroupKeyWrapV1` | `fernlet.mesh.groupkey.v1` | `IdentityService` |
| `meshRoutedContentKeyWrapV1` | `fernlet.mesh.routed.content-key.v1` | `MeshRoutedContentKeyWrapper` |
| `meshRoutedStoreV1` | `fernlet.mesh.routed-store.v1` | `MeshRoutedStore` (the at-rest seal for `MeshRoutedIndex.sealed` and every `MeshRoutedChunks/<uuid>.chunk` file) |
| `meshDialProofV1` | `fernlet.mesh.dial-proof.v1` | ProximityKit 0.2.0's `IdentityService.meshDialProofKey(with:)`: the HKDF salt of the pairwise key the mesh's dial proof tags and accepts are HMACs under, before either side sends its hello |
| `heartDropOuterSealV1` | `fernlet.heartdrop.seal.v1` | `HeartDropSealer` |
| `lockScryptWrappingV1` | `fernlet.lock.scrypt.wrapping.v1` | — |
| `journalNarrativeLegacyV1` | `journal-narrative` | `ColumnCrypto`, `JournalNarrativeRepository` |
| `worryNarrativeLegacyV1` | `worry-box` | `ColumnCrypto`, `WorryNarrativeRepository` |
| `menstrualNarrativeLegacyV1` | `menstrual-narrative` | `ColumnCrypto`, `MenstrualNarrativeRepository` |
| `intimacyLogLegacyV1` | `intimacy-log` | `ColumnCrypto`, `IntimacyLogRepository` |
| `cycleRecordV1` | `fernlet.cycle-record.v1` | `ColumnCrypto`, `CycleRecordRepository` (the sealed cycle record's one blob column — period-data design 2026-09-30, §5.2) |
| `householdRowKeyV1` | `fernlet.household.row-key.v1` | `HouseholdSealer` (FernletHousehold): the HKDF-SHA256 `info`, followed by the key's id, that turns one key of the ring into the ChaChaPoly key rows and photos are sealed under (salt: the household id; household step 2a, 2026-12-03) |
| `householdKeyWrapV1` | `fernlet.household.key-wrap.v1` | `HouseholdKeyWrap` (FernletHousehold): the HKDF-SHA256 `info` that turns the X25519 secret between a fresh ephemeral key and one phone's agreement key into the key a household key is sealed to that phone under |
| `householdDrawerKeyV1` | `fernlet.household.drawer-key.v1` | `HouseholdDrawerSealer` (FernletHousehold): the HKDF-SHA256 `info`, followed by one byte naming the zone and the member id, that turns the household's name key into the ChaChaPoly key one person's drawer, or their list of who is blocked, is sealed under (salt: the household id; household step 2b, 2026-12-03) |
| `householdDeviceCodeSealV1` | `fernlet.household.device-code-seal.v1` | `HouseholdDeviceCode` (FernletHousehold, step 2c, 2026-12-04): the HKDF-SHA256 `info`, followed by the code's step, the ephemeral public key and the new device's agreement key, that turns the X25519 secret between a fresh ephemeral key and the new device into the ChaChaPoly key the add request (code 2) and the hand-over of the household's keys (code 4, and the `again` code) are sealed under (salt: the run's random number; authenticated data: the code's head and the recipient's signing key) |
| `householdRadioPairV1` | `fernlet.household.radio.pair.v1` | — (FernletSocial's `HouseholdCatchUpTags`, step 3a, 2026-12-13, derives under its twin, `FernletFeaturePurposes.householdRadioPairV1`: the HKDF-SHA256 salt over the X25519 secret of two devices' agreement keys, as presence's pair secret; §8) |
| `householdRadioLineV1` | `fernlet.household.radio.line.v1` | — (FernletSocial's `HouseholdCatchUpSealedChannel`, step 3a, 2026-12-13, derives under its twin, `FernletFeaturePurposes.householdRadioLineV1`: the HKDF-SHA256 salt over the same X25519 secret, giving the ChaChaPoly key every frame between the two devices is sealed under; never the key the codes are made with; §8) |

#### HMAC

| Constant | Spelling | Consumer |
|---|---|---|
| `heartDropDayTagV1` | `fernlet.heartdrop.day.v1` | `IdentityService+HeartDrop` (FernletSocial) |
| `presenceEpochTagV1` | `fernlet.presence.epoch.v1` | `IdentityService+PresenceTags` (FernletSocial) |
| `recipeFriendEpochTagV1` | `fernlet.recipe.friend.epoch.v1` | `IdentityService+PresenceTags` (FernletSocial): the recipe radio's friend tag (SEC-L29), never the presence tag |
| `householdRadioTagV1` | `fernlet.household.radio.tag.v1` | `HouseholdCatchUpTags` (FernletSocial, step 3a, 2026-12-13): a code on the household radio: HMAC-SHA256 with the pair secret over the label, the 15-minute epoch (8 bytes), the household id (16) and the signing key of the device that advertises it (32), of which 8 bytes are kept. The direction is in it, so two devices put different codes on the air for each other and neither takes the other for its own echo. The places no partner fills carry codes under the same label and the secret of this device with itself, over one byte where the key would be, so none is ever a real one and they stay the same for the epoch |
| `householdRecordNameV1` | `fernlet.household.record-name.v1` | `HouseholdRecordNamer` (FernletHousehold): the label that leads the HMAC-SHA256 message a record's name is, over a row's class, kind, author and item under the household's name key (household step 2a, 2026-12-03) |
| `householdZoneNameV1` | `fernlet.household.zone-name.v1` | `HouseholdRecordNamer.zoneName` (FernletHousehold): the label that leads the HMAC-SHA256 message a person's own zone is named by, over one byte naming the zone (shelf, drawer, blocks), the member id and a generation number, under the household's name key; 16 bytes are kept (household step 2b, 2026-12-03) |
| `householdDrawerRecordNameV1` | `fernlet.household.drawer-record-name.v1` | `HouseholdDrawerSealer` (FernletHousehold): the label that leads the HMAC-SHA256 message a drawer record's name is, over one byte naming the zone, the member id, the kind's token and the item, under the household's name key, so no drawer record is ever named like a shelf's |

#### AEAD

| Constant | Spelling | Consumer |
|---|---|---|
| `sealedBackupV2` | `fernlet.sealed-backup.aad.v2` | `SealedBackupService` |
| `sealedPhotoBackupV3` | `fernlet.sealed-photo.aad.v3` | `SealedPhotoBackupService` |
| `proximityTransportV2` | `fernlet.proximity.transport.aead.v2` | `IdentityService` |
| `meshGroupKeyWrapV2` | `fernlet.mesh.groupkey.wrap.aead.v2` | `IdentityService` |
| `meshGroupPhotoV2` | `fernlet.mesh.group-photo.aead.v2` | — (retired with the group-key photo path, P5 item 13) |
| `meshEncryptedMetadataV2` | `fernlet.mesh.encrypted-metadata.aead.v2` | `MeshNetworkManager.decryptPayload` (the surviving receive half; the seal half retired with P5 item 13) |
| `meshRoutedContentKeyWrapV1` | `fernlet.mesh.routed.content-key.wrap.aead.v1` | `MeshRoutedContentKeyWrapper` |
| `meshRoutedItemV1` | `fernlet.mesh.routed.item.aead.v1` | `MeshRoutedItemSealer` (P5 item 13) |
| `heartDropSidecarV2` | `fernlet.heartdrop.sidecar.aead.v2` | `HeartDropSidecarKey` |
| `pendingNarrativeBufferV2` | `fernlet.pending-narrative-buffer.aead.v2` | `PendingNarrativeBuffer` |
| `lockContentKeyWrapV2` | `fernlet.lock.content-key-wrap.aead.v2` | `FernletLockService` |
| `columnDeviceBoundV3` | `fernlet.private-column.device-bound.aead.v3` | — |
| `privateFriendPhotoImageV2` | `fernlet.private-media.friend-photo.image.aead.v2` | `PrivateMediaStore`, `MediaAtRestFormatMigration` |
| `privateFriendPhotoThumbnailV2` | `fernlet.private-media.friend-photo.thumbnail.aead.v2` | `PrivateMediaStore`, `MediaAtRestFormatMigration` |
| `privateFriendPhotoIndexV2` | `fernlet.private-media.friend-photo.index.aead.v2` | `PrivateMediaStore`, `MediaAtRestFormatMigration` |
| `privatePendingSessionPhotoImageV1` | `fernlet.private-media.pending-session-photo.image.aead.v1` | `PendingSessionPhotoStore` (2026-09-30; its own domain so a pending file can never open as a wall photo, or the reverse) |
| `privatePendingSessionPhotoThumbnailV1` | `fernlet.private-media.pending-session-photo.thumbnail.aead.v1` | `PendingSessionPhotoStore` |
| `privatePendingSessionPhotoIndexV1` | `fernlet.private-media.pending-session-photo.index.aead.v1` | `PendingSessionPhotoStore` |
| `privatePendingSessionFriendOfferV1` | `fernlet.private-media.pending-session-friend-offer.aead.v1` | `PendingSessionPhotoStore` (2026-12-12; the unanswered keep-as-friends offer, so it can never open as the photo index or the reverse) |
| `mealPhotoV2` | `fernlet.private-media.meal-photo.aead.v2` | `MealPhotoStore`, `OwnPhotoBackupCoordinator`, `OwnPhotoKeyMigration`, `MediaAtRestFormatMigration` |
| `recipePhotoV2` | `fernlet.private-media.recipe-photo.aead.v2` | `FernletStore`, `OwnPhotoBackupCoordinator`, `OwnPhotoKeyMigration`, `MediaAtRestFormatMigration` |
| `progressPhotoV2` | `fernlet.private-media.progress-photo.aead.v2` | `OwnPhotoKeyMigration`, `ProgressPhotoStore`, `MediaAtRestFormatMigration` |
| `progressPhotoIndexV2` | `fernlet.private-media.progress-photo.index.aead.v2` | `OwnPhotoKeyMigration`, `ProgressPhotoStore`, `MediaAtRestFormatMigration` |
| `householdRowV1` | `fernlet.household.row.aead.v1` | `HouseholdSealer` (FernletHousehold): leads a sealed row's authenticated data, before the household, the shelf it is written to (its owner's member id), the record's name and the key's id, so a sealed record cannot be moved to another shelf, name, household or key (household step 2a, 2026-12-03) |
| `householdPhotoV1` | `fernlet.household.photo.aead.v1` | `HouseholdSealer` (FernletHousehold): the same for a row's sealed photo, so a photo never opens as a row or the reverse |
| `householdKeyWrapV1` | `fernlet.household.key-wrap.aead.v1` | `HouseholdKeyWrap` (FernletHousehold): leads a key wrap's authenticated data, before the key's certificate and the receiving phone |
| `householdDrawerRowV1` | `fernlet.household.drawer-row.aead.v1` | `HouseholdDrawerSealer` (FernletHousehold): leads a sealed drawer row's authenticated data, before the household, the member, one byte naming the zone and the record's name, so a drawer row put on a shelf opens as nothing, and the other way round (household step 2b, 2026-12-03) |
| `householdRadioFrameV1` | `fernlet.household.radio.frame.v1` | `HouseholdCatchUpSealedChannel` (FernletSocial, step 3a, 2026-12-13): leads the authenticated data of every frame the household radio sends, before the household id (16), the sender's signing key (32) and the recipient's (32). ProximityKit's envelopes carry both public keys and a payload's token in the clear after the introduction, and the TLS under them accepts any certificate, so without it somebody passing frames on between two phones reads who they are. Only the two devices have the key: a frame that opens is the other's, and one sent back or from another pair does not open. Who signed what is inside is still ProximityKit's signature check and the connection's trust policy |

#### Hash

| Constant | Spelling | Consumer |
|---|---|---|
| `sealedPhotoContentV2` | `fernlet.sealed-photo.content-hash.v2` | `SealedPhotoBackupService` |
| `lockVerifierV2` | `fernlet.lock.verifier.v2` | `FernletLockService` |
| `meshRoutedContentV1` | `fernlet.mesh.routed-content.hash.v1` | `MeshRoutedContentDigest` (the whole sealed blob a manifest's `contentHash` measures) |
| `meshRoutedChunkV1` | `fernlet.mesh.routed-chunk.hash.v1` | `MeshRoutedContentDigest` (one chunk's payload — its own domain so a one-chunk item's two digests are not interchangeable) |
| `meshRoutedChunkIDV1` | `fernlet.mesh.routed-chunk-id.hash.v1` | `MeshRoutedContentDigest` (the derived replay-window id item 12 keys on) |
| `meshCustodyReceiptIDV1` | `fernlet.mesh.custody-receipt-id.hash.v1` | `MeshCustodyReceipt` (the derived dedup id — `(itemID, origin, custodian)`, excluding both the hedged signature and `custodiedAt`, so a re-mint of the same claim is the same id) |
| `meshRecipientReceiptIDV1` | `fernlet.mesh.recipient-receipt-id.hash.v1` | `MeshRecipientReceipt` (the derived dedup id — `(itemID, origin, recipient)`, excluding both the hedged signature and `receivedAt`; ONE id per `(recipient, item)`, which is the wire-level statement that a recipient receipt is whole-item and never per chunk) |
| `recoveryContentKeyV1` | `fernlet.lock.recovery.contentkey.v1` | `FernletLockService` |
| `moderationBanReporterTagV1` | `fernlet.moderation.ban-evidence.reporter-tag.hash.v1` | `ModerationBanStore` (the salted reporter tag a store ban's evidence records instead of a key — 2026-09-24, tracker §3.5) |
| `sealedBackupWriterTagV1` | `fernlet.sealed-backup.writer-tag.v1` | The Sealed backup v2 writer tag (period-data design §9.10; journal and intimacy Sealed backup v2 design 2026-09-30 §5.1): the first 16 bytes of `SHA256(tag ‖ DeviceBindingID)`, hex, carried inside every chunk of a v2 set's escrow-sealed plaintext (`SealedBackupWriterTag`, `App/Fernlet/SealedBackupV2Format.swift`) — the writer-first compare-and-swap that keeps two iPhones from silently overwriting one account-wide slot, and the acceptor stamp that binds the accepted and observed heads to this install. One purpose for every v2 payload (no new purpose for journal or intimacy). An identifier, not a secret |
| `householdIDV1` | `fernlet.household.id.hash.v1` | `HouseholdStatement`, `HouseholdMemberID` (FernletHousehold): a household's id, 16 bytes of the digest of the founder's signing key and member id and the founding statement's stamp and whole body, so a household has exactly one founding statement; and (inner tag `0x02`) a person's member id, 16 bytes of the digest of the signing key of the first phone they joined with (household step 2a, 2026-12-03); and (inner tag `0x03`, `HouseholdDeviceRow`, step 2c) the item id of a device's own row, 16 bytes of the digest of that device's signing key, so only that device can write under it; and (inner tag `0x04`, `HouseholdGroceryNames.basicID`, step 3c) the item id of one of the household's basics, 16 bytes of the digest of its folded name, so the same basic added on two phones is one row; and (inner tag `0x05`, `HouseholdGymThing`, step 3d) the item id of a thing in the home gym, 16 bytes of the digest of its token (`gear:weightBench`, `kettlebell:kg:1600`), so the same thing put in on two phones is one row |
| `householdStatementIDV1` | `fernlet.household.statement-id.hash.v1` | `HouseholdStatement` (FernletHousehold): a roster statement's id, 16 bytes of the digest of the signer's key, the stamp and the statement |
| `householdRowDigestV1` | `fernlet.household.row-digest.hash.v1` | `HouseholdLastingRow`, `HouseholdSealer`, `HouseholdReplica` (FernletHousehold): the digest of a row as held, the digest of a photo (inner tag `0x01`) and the item id of a departed member's removal row (inner tag `0x02`) |
| `householdKeeperV1` | `fernlet.household.keeper.hash.v1` | `HouseholdReplica` (FernletHousehold): which member keeps a row whose shelf is gone, the lowest digest of the record's name with the id of each member who is in and whose own shelf is not gone |
| `householdKeyCommitmentV1` | `fernlet.household.key-commitment.hash.v1` | `HouseholdKey`, `HouseholdKeyWrap`, `HouseholdRosterView` (FernletHousehold): the commitment to a key's secret its certificate carries (inner tag `0x01`), the item id of a wrap row (inner tag `0x02`), and the digest of the ids of every `added` that has ended, which a certificate carries so that a key stops sealing new rows once anyone else goes (inner tag `0x03`) |
| `householdDeviceCodeV1` | `fernlet.household.device-code.hash.v1` | `HouseholdDeviceCode`, `HouseholdDeviceCodePieces` (FernletHousehold, step 2c, 2026-12-04): the digest of a device's account for one run, so two devices learn they share an account without a code carrying the id: code 1's over the run's random number, the record id Apple made for the person in this app and the new device's two public keys (inner tag `0x01`), and code 2's over the number, the record id the device that is in is signed in to and the new device's signing key (inner tag `0x03`), so neither can be made from the other; and 16 bytes of the digest of a whole code that each piece of a moving code carries (inner tag `0x02`) |
| `householdRecipeV1` | `fernlet.household.recipe.hash.v1` | `HouseholdTextDigest`, `HouseholdPartDigest`, `HouseholdKeptOriginal`, `HouseholdRecipeAnswer`, `HouseholdRecipeCopies` (FernletHousehold, step 2d, 2026-12-11): what a shared recipe is recognised by, one inner tag a use: the digest of one part of it (`0x08`, 8 bytes, inside rows), the full digest versions compare (`0x02`, 8 bytes, inside rows), what a version keeps of its original's numbers (`0x07`, 8 bytes, inside rows), which change the person is asked about (`0x09`, 8 bytes), the drawer item of an answer about a recipe (`0x03`), the id of a copy made when the person goes out (`0x04`), the id a deleted recipe comes back under (`0x05`) and the id of a food a copy brings (`0x06`), 16 bytes each |
| `householdTodayKeyV1` | `fernlet.household.today-key.hash.v1` | `HouseholdTodayName`, `HouseholdTodayMark` (FernletHousehold, step 3a, 2026-12-13): how two phones that meet say which today rows they hold: the name of the place a row takes, 16 bytes over the household, the kind, the owner, the item and the writer (inner tag `0x01`), and the mark of one very row, 8 bytes over its signed bytes (inner tag `0x02`) |
| `householdDishIDV1` | `fernlet.household.dish-id.hash.v1` | `HouseholdItemID.init(dishOf:meal:)`, `HouseholdItemID.init(answerTo:device:)` (FernletHousehold, step 3b, 2026-12-14): the two ids the shared table is kept by, 16 bytes each: a dish, over the cook's member id and the random id of the cook's meal, which no housemate ever sees (inner tag `0x01`); and what one device of a person said about a dish, in that person's own drawer, over the cook, the dish and the device's signing key (inner tag `0x02`). Neither is ever made from a name, a recipe or a time |

### A drift note, 2026-09-03 (P5 item 3)

Three purposes were added together and are stated here because each sits one character from a
neighbour:

- `fernlet.mesh.custody-receipt.v1` (Signature) vs `fernlet.mesh.custody-receipt-id.hash.v1` (Hash):
  they diverge at `.` vs `-`, so neither prefixes the other. One tags the bytes that are SIGNED, the
  other the bytes that are hashed into a derived dedup id.
- `fernlet.mesh.routed-store.v1` (KeyDerivation) vs `fernlet.mesh.routed-manifest.v1`,
  `fernlet.mesh.routed-chunk.v1`, `fernlet.mesh.routed-content.hash.v1` and
  `fernlet.mesh.routed.content-key.v1`: they diverge at `-s` vs `-m`/`-c`/`.`. It is the at-rest seal
  for a whole surface, and **changing its spelling orphans every sealed routed file already on disk**
  — a routed chunk file is other people's ciphertext this device promised to hold.
- The routed store's AAD is purpose ‖ install binding with **no file name in it**, so under one key
  and one install every `MeshRoutedChunks/<uuid>.chunk` blob authenticates in any slot. The binding of
  a file to a slot is restored by comparing the opened chunk's descriptor and payload length to the
  index's, on every read — a comparison that is not redundant and must not be removed as such.

### A drift note, 2026-09-03 (P5 item 4)

Two purposes were added together, and the pair that matters is the one between the two RECEIPT
families:

- `fernlet.mesh.recipient-receipt.v1` (Signature) vs `fernlet.mesh.custody-receipt.v1` (Signature):
  the two records are the same shape with two signer roles — a custodian says "I am holding it", a
  destination says "it reached me". A signature that satisfied both domains would let one be replayed
  as the other under the wrong key, which is exactly the custody-is-not-delivery distinction plan §11
  requires in every surface. They diverge at `r` vs `c`.
- `fernlet.mesh.recipient-receipt.v1` vs `fernlet.mesh.recipient-receipt-id.hash.v1`: `.` vs `-`, so
  neither prefixes the other. One tags the bytes that are SIGNED, the other the bytes hashed into the
  derived dedup id — and that id is one per `(recipient, item)`, never one per chunk.
- Two receipt id families now derive from an `(itemID, origin, member)` triple under two different
  hash domains. **A future third receipt family must pick a third domain**, not reuse either.

### A drift note, 2026-09-03 (P5 item 5)

One purpose was added, and no `Hash` sibling — the routed inventory digest carries **no rollup
hash**, because the entry list IS the digest and a hash would be a second representation of one fact
that can disagree with it. The pair that matters is the one the English word hides:

- `fernlet.mesh.routed-inventory-digest.v1` (Signature) vs `fernlet.mesh.inventory-digest.v1`
  (Signature): the second summarises a **membership ledger** — four counts and a rollup hash over the
  record identities — while the first summarises a **routed content store** — a minimal fingerprint
  table plus one entry per held item, with an exact held-chunk bitmap and the receipt signers. A
  signature satisfying both domains would let "what records I hold" be replayed as "what content I am
  carrying, and for whom". They diverge at `r` vs `i`, the first character after `fernlet.mesh.`, so
  neither prefixes the other.
- The wire spellings deliberately **share** the `inventory-digest` stem, so `grep` finds both
  families and is not a separation mechanism. What separates them is the Swift value-type stems: no
  routed value type carries `InventoryDigest`, no membership value type carries `Routed`.
  `MeshRoutedInventoryGoldenTests.theDigestNamesDoNotCollide` asserts exactly that.

### A drift note, 2026-09-04 (P5 item 6)

One purpose was added, and again **no `Hash` and no `AEAD` sibling** — the drain answer carries one
Bool and two binding scalars, so there is nothing to digest and nothing to seal. The family now has
three tokens under one English word, and the pair that matters is the new one:

- `fernlet.mesh.routed-drain-answer.v1` (Signature) vs `fernlet.mesh.routed-inventory-digest.v1`
  (Signature): the second says what a **disk holds**; the first says what **comparing two** such
  statements produced — which advertisement is being answered, and whether the answerer's own delta
  against it is empty. A signature satisfying both would let "we are in sync" be replayed as "here is
  everything I hold", and, in the direction that actually matters, would let a stale or forged
  `quiescent: true` close a merge window that should still be open. They diverge at `d` vs `i`, the
  first character after `routed-`, so neither prefixes the other; and neither prefixes
  `fernlet.mesh.inventory-digest.v1`.
- `MeshRoutedDrainAnswerGoldenTests.theDrainAnswerNamesDoNotCollide` and
  `CryptographicPurposeBoundaryTests.assertRoutedDrainAnswerFramingHolds` are the mechanical halves,
  the second checking both digest domains against the answer's transcript in both directions.

### A drift note, 2026-09-05 (P5 item 13)

**No purpose was added — a reserved one was written.** `AEAD.meshRoutedItemV1` was registered by P5
item 1 beside its wrap and left with an empty consumer column; item 13 built `MeshRoutedItemSealer`
against it, so the row above names a consumer for the first time. The spelling did not move, the
`allDomains` set did not move, and no `Hash`, `KeyDerivation` or `Signature` sibling was needed:

- The item seal reuses the routed **content hash** (`fernlet.mesh.routed-content.hash.v1`) rather
  than adding one, because C12 fixes `contentHash` and `size` as measurements of the COMPLETE sealed
  blob — a second digest domain would let the origin's manifest field and a custodian's whole-item
  check measure different things.
- It needs **no derivation domain**: the content key is a single-use 256-bit CSPRNG value from
  `MeshRoutedContentKeyWrapper.makeContentKey()`, so an HKDF at the seal would separate nothing the
  authenticated data does not already separate.
- It needs **no framing case**: an AEAD purpose never reaches `signingBytes(_:)`, so
  `CryptographicPurposeBoundaryTests.canonicalSerializerTranscriptsMatchTheirDeclaredFraming` owes
  it nothing. `MeshRoutedItemSealGoldenTests.theItemSealAddsNoSignatureFramingAndNoDomainRow`
  asserts that as a **non-change**, in both directions, so "we forgot the trio" and "we grew the
  registry" are both failures rather than silences.

**And one purpose lost its last consumer, in the same commit** (D-13.26). `meshGroupPhotoV2`'s only
two consumers were `MeshNetworkManager.encryptPhoto` / `decryptPhoto`, which retired with the whole
group-key photo path; its row's consumer column is now `—`, the shape `columnDeviceBoundV3` already
had. `meshEncryptedMetadataV2` lost its SEAL half with `sendEncryptedMetadata` — whose only two call
sites were the photo manifest and request — and keeps its open half, so its row is narrowed to
`decryptPayload` rather than emptied.

**The count did not move in either direction, which is exactly why this has to be written down.**
Item 13 both wrote one reserved purpose and emptied another's consumer column; `allDomains` is
unchanged, so nothing mechanical would have noticed either. The spellings are **not** deleted: a
retired AEAD domain stays registered and stays distinct, exactly as a parked wire token does, so no
future purpose can reuse a string an older build's blobs were sealed under.

The pair to keep apart is the routed family's own two AEAD spellings:
`fernlet.mesh.routed.content-key.wrap.aead.v1` (what seals the KEY, once per recipient) and
`fernlet.mesh.routed.item.aead.v1` (what seals the ITEM, once). They are byte-identical in shape —
purpose, mesh id, item id, origin, then one variable field — and differ only in that last slot: the
wrap's is the recipient fingerprint, the item's is the routed type token. A shared domain would let a
32-byte wrapped key be replayed as an item body at a shared key; they diverge at `c` vs `i`, the first
character after `fernlet.mesh.routed.`, so neither prefixes the other.

### Two notes on the inventory

**`meshProbeChannelIntroductionV1` is deliberately not a production domain.** It belongs to the
Network.framework feasibility spike. Keeping it distinct is what stops the device probe becoming a
signing oracle for a shipping protocol: the identity key signs both, so a shared domain would let a
transcript collected from the probe be replayed as a real mesh admission.

**The four un-namespaced KDF spellings** — `journal-narrative`, `worry-box`, `menstrual-narrative`,
`intimacy-log` — predate the registry. `ColumnCrypto.init(label:)` exists solely to map those four
strings back to their typed constants for fixtures, and it fails closed on anything else: an unknown
label hits `assertionFailure` rather than deriving a silently orphaned key.

**The table predates P2–P4's mesh signature purposes (note added 2026-09-03).** Eight spellings
the test inventories are not in the Signature table above — `channel-introduction`, the three
signed membership records (`member-departure`, `member-removal`, `terminated`; the admission frame
reuses `meshAdmissionTokenV2`, which is listed), `inventory-digest`, `epoch-heads`,
`removal-proposal` and `removal-vote` — because those frame commits added registry constants and
`allDomains` rows without a row here.
P5 item 1 added only its own four routed rows (one signature, one derivation, two AEAD) and P5 item
2 only its own four (one signature, three hash); both record the drift rather than backfilling it,
and the test remains the authority on the SET. P5 item 13 added **none**: it wrote one of item 1's
two AEAD rows rather than registering a new spelling, so the count is unmoved in both directions.

**`meshInventoryDigestV1` is absent from the Hash table for the same reason** (note added
2026-09-03, P5 item 2): P3 item 3 added the constant and its `allDomains` row without a row here.
Item 2's three routed hash rows above are listed; the inventory's is still owed.

### A drift note, 2026-09-11 (P6 item 1) — one purpose added, and §6's seven steps answered

`Signature.meshKeyAgreementV1` / `fernlet.mesh.key-agreement.v1`: a member's signature over its own
`SignedKeyAgreementAdvertisement` — this mesh, this fingerprint, this durable key-agreement public
key, at this instant. Self-signed (subject == author). It is **listed in §3's Signature table
above**, so this addition does not grow the eight-spelling backlog the note before it records; the
backlog itself is untouched, which is a deliberate choice not to backfill seven unrelated rows in a
commit about one new domain.

§6 step 7's checklist, answered:

- **Frozen from this commit forward?** Yes. Nothing had ever been signed under it (the spelling
  appeared nowhere in the repo), and from the first advertisement it is a wire format.
- **Prefix relations, both directions?** None against any of the registry's signature, derivation,
  HMAC, AEAD or hash spellings. The nearest neighbours are `fernlet.mesh.groupkey.v1` (diverging at
  `g` vs `k` immediately after `fernlet.mesh.`) and the frame-only `PayloadType` spellings
  `fernlet.mesh.key.rotation.v1` / `fernlet.mesh.key.ack.v1`, which diverge at `-` vs `.` after
  `key` — byte-for-byte the divergence §2 already blesses. No purpose is spelled
  `fernlet.mesh.key.` at all.
- **Reachable from user or peer input?** No. The constant is selected in two places — the signing
  factory and the verifier — and never assembled from a field.
- **Legacy read path?** None needed: it replaces no domain. A peer that does not speak the family
  parks the frame and stays on the handshake-verified sources, so the fallback is the old *visible*
  refusal rather than a silent downgrade. There is deliberately no capability negotiation.
- **Does the primitive call actually pass it?** Yes, at both ends, and the pairing is walled rather
  than asserted in prose: `CryptographicPurposeBoundaryTests.assertKeyAgreementFramingHolds()`
  checks the declared framing against the real transcript and cross-checks it against the
  **departure**'s domain in both directions (the two are the only same-shape, same-author pair in
  the family, so only the domain stops "here is my key" being replayable as the permanent "I have
  left").

That same commit closed a hole in step 4's enforcement:
`CryptographicPurposeBoundaryTests.everySignaturePurposeIsHeldToADeclaredFraming()` now reads the
registry's `Signature` block off disk with a hard floor and requires every spelling to be named
either in this file's framing coverage set or in a written exemption list. Until then the framing
half was a **hand-written list with no exhaustiveness check of any kind**, so a purpose could land
with an `allDomains` row (which *is* forced) and no framing case at all — and with the framing
argument defaulting to `.rawPrefix`, that is precisely the `91c3956` shape.

## 4. Transcript framing

Signature purposes carry a `TranscriptFraming` because Fernlet's transcript builders do not agree on
one byte layout, and **they must not be forced to** — the layouts are already signed by shipped
peers, so the check adapts to the format rather than the format to the check.

| Framing | Layout | Used by |
|---|---|---|
| `.rawPrefix` | `domain ‖ payload` — the domain's bytes verbatim, first | The `fernlet.verify.*`, `fernlet.duress.*` and probe transcripts, which concatenate directly |
| `.lengthPrefixed` | `<8-byte big-endian count> ‖ domain ‖ payload` | Every `fernlet.canonical.*` purpose. `CanonicalByteWriter` length-prefixes **every** variable-length field, and the domain is one of them |
| `.absent` | no domain at all | The two legacy signature read paths only. Never a write format |

`signingBytes(_:)` checks this **positionally**, not by substring, and that distinction is the whole
guard: a substring search would accept a transcript carrying the domain in an attacker-chosen field
and still reach the identity key. A length-prefixed purpose therefore rejects its own raw spelling,
which is exactly what `CryptographicPurposeBoundaryTests` asserts.

**This is what `91c3956` got wrong, and it is worth recording.** The registry declared `.rawPrefix`
for the canonical purposes while `CanonicalByteWriter` was writing them length-prefixed. Every
canonical signature then threw at the signing boundary and every canonical verify returned false —
which reached the suite as well over a hundred unexplained failures rather than one named cause, and
looked enough like stale fixtures to be nearly dismissed as such. `216f1ba` fixed the framing;
`canonicalSerializerTranscriptsMatchTheirDeclaredFraming()` is the test that would have named it in
one line.

The related trap: `.absent` accepts **everything**, including an empty transcript. That is correct
for reading signatures shipped peers made before any domain existed, and catastrophic for a write
format. `absentFramingAcceptsAnythingByDesign()` pins the set at exactly the two known entries, so a
third one cannot appear quietly.

## 5. Versioned formats, and what still reads older bytes

Every read path below is compatibility, not choice. Nothing writes a legacy format — and after the
crypto standardization round, the at-rest surfaces no longer READ one either: what remains here is
the wire and the sealed-backup key, where the bytes come from a peer or from a cloud copy rather
than from this device's disk.

| Format | Current write | Older readers still live | Where |
|---|---|---|---|
| Sealed column blob | **v3**: `0x03 ‖ ChaChaPoly(nonce‖ct‖tag)` with `purpose ‖ deviceBindingID` as AAD | **None.** v2 (`0x02`, binding-only AAD) and legacy (bare `combined`, no version byte) are CLASSIFIED and refused, never opened | `ColumnCrypto.openBlob` requires `0x03`; anything else throws `SealedColumnOpenError.retiredFormat(_:)` |
| Identity envelope signature | `identityEnvelopeV2` over the binary canonical serializer | `identityEnvelopeLegacyV1` over the old `.sortedKeys`/`.iso8601` JSON, selected by `schemaVersion` | `ProximityIdentityEnvelope.verify` |
| Mesh admission token | `meshAdmissionTokenV2` | `meshAdmissionTokenLegacyV1`, tried as a **fallback** after v2 fails | `MeshPayloads` |
| Sealed backup key | `sealedBackupV2` info + a real salt | `sealedBackupLegacyV1` info + an empty salt, selected by `formatVersion` | `SealedBackupEscrowKey.deriveSealedBackupKey` (the app) |

Three things about the sealed-column table row are easy to miss, and the first two were true in the
opposite direction until the crypto standardization round:

- **There is no fallback left.** Phase 3 deleted both lower rungs (owner decision D2 took v2), and
  the migrator that converted through them went in the same change — a healer that can no longer
  heal is worse than either alone. The classifier `ColumnCryptoStoredFormat` outlives them so the
  refusal can name what it refused.
- **`ColumnCrypto` now fails CLOSED on the write side too.** It used to write the legacy unbound
  format when no device binding was available, on the argument that binding is defense-in-depth and
  never a gate. `DeviceBindingID.current()` returns nil on any keychain read/add failure and the
  binding row is `AfterFirstUnlockThisDeviceOnly`, so the pre-first-unlock window alone could mint a
  fresh legacy blob at any time — which is why every format-census zero was "a moment, not a latch".
  Owner decision D4 closed it: `sealPlaintextV3Strict` throws
  `SealedColumnStrictSealError.bindingUnavailable`, and a sealed save can now FAIL where it used to
  succeed in the wrong format. That is the accepted cost.
- **The retryable case survives, and the distinction is load-bearing.** A transient keychain read
  *error* is not an authoritative absence: it surfaces as `DeviceBindingID.ReadError` rather than an
  authentication failure or a terminal `SealedColumnOpenError`, so a keychain hiccup reads as "try
  again" and never as corruption. `currentForOpen()` exists for exactly that split.

**One resolution was lost with the rungs, and it is stated rather than glossed.** The unconditional
legacy fallback used to disambiguate the ~1-in-256 legacy blob whose first ciphertext byte happens
to equal `0x02` or `0x03` — by *attempting* the open, which is something no byte-only classifier can
do. The keyed migrator pass resolved the remainder. With both gone, a `0x02` collision is reported
as a retired v2 row (true enough — it is unopenable either way) and a `0x03` collision is tried as
V3 and fails AUTHENTICATION, unable to name itself. It is the one refusal in the tree that cannot
say what it found, and it is pinned as such in `ColumnCryptoDeviceBindingTests`.

## 6. Adding a new domain

1. **Add the constant to `FernletCryptoPurpose`**, in the family that matches how it is consumed
   (`Signature`, `KeyDerivation`, `HMAC`, `AEAD`, `Hash`). The family is documentation, not
   behaviour — but a purpose filed under the wrong one is a purpose nobody will find.
2. **Choose a spelling that prefixes nothing and that nothing prefixes.** `signingBytes` matches by
   `starts(with:)`, and several call sites build AAD by bare concatenation (`purpose.data +
   binding`), which is ambiguous exactly when one domain prefixes another. Follow the
   `fernlet.<area>.<thing>.v<N>` convention and end with the version; that makes a prefix relation
   nearly impossible by construction.
3. **Give it a version suffix even for a first version.** `…v1` costs nothing now and is the
   difference between adding a v2 later and inventing a naming scheme under pressure.
4. **If it is a signature purpose, set its framing to match the serializer you will actually use** —
   `.lengthPrefixed` for anything going through `CanonicalByteWriter`, `.rawPrefix` for a direct
   concatenation. Never `.absent`: that is a read-compatibility marker, and a new format has nothing
   to be compatible with.
5. **Add a `Domain(…)` line to `CryptographicDomainSeparationTests.allDomains`.** The suite will
   tell you if you forget — `theInventoryCoversEveryDeclaredPurpose()` fails with the missing
   spelling — but adding it in the same commit is what makes the all-pairs separation checks cover
   the new entry from its first day.
6. **Add a row to §3 of this document**, including its consumer.
7. **Get it reviewed as a format change, not as a constant.** The reviewer's checklist:
   - Is the spelling frozen from this commit forward? (Yes, once anything is written under it.)
   - Does anything already persisted, signed, or sent use a spelling this one prefixes?
   - Is it reachable from user or peer input anywhere? (It must not be.)
   - If it replaces an existing domain, where is the legacy read path, and what version marker
     selects between them?
   - Does the primitive call actually pass it — as `info`, as `authenticating:`, or into the
     transcript — rather than merely mentioning it nearby? See §7 for why that question needs
     asking.

## 7. What the boundary tests catch, and what they cannot

### `CryptographicPurposeBoundaryTests` — a grep wall

It scans the five shipping roots (see below), which hold no ProximityKit source since plan step A1.3
(a package of its own, from its own repository), for nine primitive markers
(`signature(for:`, `isValidSignature(`, `hkdfDerivedSymmetricKey`, `HKDF<`, `HMAC<`,
`ChaChaPoly.seal/open`, `AES.GCM.seal/open`) and requires a purpose to be named within an asymmetric
window: three lines above the call, six below (a multi-line call names its purpose inside its own
argument list, which sits below the opening line). ProximityKit's raw calls are held to the same
markers and window by ProximityKit's own package suite, `ProximitySourceWallTests` (ProximityKit plan
step A1.1.16), so the rule travels with the package: its purpose words leave out
`FernletCryptoPurpose`, a name ProximityKit never spells, and it reads at least 16 primitive-call
lines, so a broken marker list cannot read none and pass. Fernlet's half reads at least 18 such lines
of Fernlet's code (since A1.1.18), and both halves hold the matcher to one bare call per marker, the
samples equal to the marker list, and to the window's edges, so a marker the list loses or a window
widened below fails.

**What it catches:** a newly added primitive call that names no purpose at all — the case where a
reviewer would have to remember the policy.

**What it cannot catch, and never will:**

- **Whether the purpose is actually PASSED.** "Named within the window" is a text match. A call with
  `FernletCryptoPurpose` on a nearby line, or the bare word `purpose` in a comment, satisfies it. The
  matcher accepts `purpose`, `authenticated`, and the escape-hatch marker
  `// cryptographic-domain:` — deliberately broad, because the alternative was a wall so noisy
  nobody would keep it. **This is the gap `CryptographicDomainSeparationTests` was written to cover
  for the one path it can reach** (`theProductionSealBindsThePurposeIntoTheAuthenticatedData`), and
  it remains open for every other call site.
- **Whether the purpose is the RIGHT one.** Journal copy sealed under the worry-box purpose separates
  perfectly from everything and is still wrong. No test can see this; review is the only control.
- **A primitive whose marker is not on the list.** The nine markers are an enumeration. A different
  CryptoKit entry point, a helper that wraps one, or a future primitive is invisible until someone
  adds it.
- **Anything outside the five scanned roots.** The roots are `FernletKit/Sources`, `App/Fernlet`,
  `App/FernletWidgets`, `App/FernletShareExtension` and `App/FernletMessagesExtension` — every
  directory whose Swift reaches a device, and the same list `Scripts/power-of-10-scan.py` calls
  `SHIPPING_ROOTS`. The three extension roots were added in the crypto standardization round's
  Phase 5; before that the wall scanned two roots and the other three were clean only by inspection
  (verified 2026-08-27, checked by nothing), which is what happened to the Messages extension under
  the localization wall (see
  [MessagesExtensionReleaseChecklist.md](MessagesExtensionReleaseChecklist.md) §Localization).
  ProximityKit's sources are in none of them: since plan step A1.3 they are a package of their own,
  from its own repository, and its own package suite reads them instead (above). A root that stops
  resolving to Swift now throws `CryptographicWallScan.MissingRoot` rather than scanning an empty
  directory and reporting green —
  the one failure a grep-wall cannot survive. A sixth shipping target is still invisible until
  someone adds it to `CryptographicWallScan.roots`.
- **Escape-hatch abuse — now counted, and no longer any debt.** `// cryptographic-domain: …`
  silences the wall by design, for the paths that genuinely have no domain to name. **There are 6
  of them in Fernlet's code, across 3 files.** This document used to add that "nothing tracks the
  number, so a nineteenth passes unremarked"; `CryptographicEscapeHatchCensusTests` now does, and the
  next one added fails it. It pins four things, not one: the total, the count **per label**, the
  number of files, and the set of labels that exist at all — so a hatch added while another is
  removed, a hatch relabelled into a more benign category, and a brand-new category of exemption each
  fail separately. The table below and the pins are one fact in two places, and move in the same commit.

  By the label each one gives itself:

  | Label | Count | What it means |
  |---|---:|---|
  | `purpose-derived salt` | 2 | The domain reached the primitive through the KDF salt, not as a visible argument |
  | `key-derived` | 2 | The domain is bound in the key rather than at this call |
  | `authenticatedData-bound aad` | 2 | The domain is inside the `aad` local, built above the window |

  **All six are annotations, and none of them is debt.** The domain IS bound at all six; the marker
  only silences a grep that cannot see three lines up, and re-reading them is the only way to tell an
  annotation from an exemption. There is no reader hatch left in the tree and no write-side one
  either.

  ProximityKit's one hatch, `x509-self-signature` (an X.509 certificate's self-signature, over a
  format no host owns, added with the QUIC mesh transport), is ProximityKit's to count. Its own
  package suite, `ProximitySourceWallTests`, pins it by the same rules, with its justification beside
  the pin (ProximityKit plan step A1.1.16).

  **How the count got here, and why `legacy-read` is not a row at 0.**

  The crypto standardization round
  ([Plan-Crypto-Standardization-2026-08-27.md](Plan-Crypto-Standardization-2026-08-27.md)) took the
  total from 18 to 6 and `legacy-read` from 10 to **0**. Rows that reached zero were **removed**
  from the table and from `pinnedByLabel` rather than left at 0: a label pinned at zero reads as a
  category that still exists and happens to be empty, when what actually happened is that the
  category was retired. A re-introduced legacy reader now fails the per-label pin as "1 found, 0
  pinned" — the absence IS the wall — and both censuses' legacy cells refuse the label in any spelling
  or qualification (`legacy-read (v1 envelope)` as well, since A1.1.18), in the pin and at any site.

  Four steps, each landing with its deletion in one commit:

  - **18 → 17** when Phase 3 closed `ColumnCrypto.sealPlaintext`'s legacy WRITE (owner decision D4,
    fail close). That deleted the single `purpose-derived legacy-write` hatch, and with it the last
    line in the tree that could *mint* an un-domained blob — which is what turns a format-census
    zero from a moment into a latch. The file count was unmoved.
  - **17 → 13, 10 files → 8** when Phase 4 deleted the four Class-B WIRE readers (owner decision
    D1(a), hard cutover on the no-peers premise). Nothing was migrated because nothing is stored in
    those formats: the bytes arrive from a peer, so the readers existed solely for a peer on an
    older build. `MeshNetworkManager.swift` and `IdentityService.swift` held *only* those four and
    dropped out of the set.
  - **13 → 10, 8 files → 6** when Phase 3 deleted three of the six Class-A AT-REST readers:
    `PendingNarrativeBuffer`'s unmarked buffer-file open, `MediaAtRestCrypto.gcmOpen`'s unprefixed
    no-AAD branch, and `SealedPhotoBackupService`'s v1 digest comparison.
  - **10 → 6, 6 files → 3** when Phase 3 deleted the last three — the DELICATE ones, whose failure
    mode is "the user's sealed data becomes unopenable": `ColumnCrypto`'s sealed corpora (journal,
    cycle, intimacy, worry), `FernletLockService`'s content-key wrap, and `HeartDropSidecarKey`.
    The same change removed the last `v2 device-bound read` — `ColumnCrypto`'s `0x02` rung, owner
    decision D2 — so V3 is the only sealed-column format on the read side and the write side alike,
    and that label left the pin too.

  These deletions proceed on the owner's RISK judgement under §0 of the plan — one install, test
  data only — not on a discharged gate. The distinction is recorded because the two are easy to
  conflate later.

  After the round, the QUIC mesh transport added ProximityKit's `x509-self-signature` hatch (6 → 7,
  3 files → 4), and ProximityKit plan step A1.1.16 (2026-10-14) moved its count to ProximityKit's
  own package suite with the rest of the census's ProximityKit half (7 → 6, 4 files → 3 here). No
  hatch was deleted: the two censuses together count the seven.

  **Every refusal is NAMED.** That is the through-line, and it is worth more than the count:
  `PendingNarrativeBufferError.legacyUnprefixedFormat`; a `privateMedia.legacyFormatRefused` audit
  line; `SealedPhotoRestoreSummary.unverifiableLegacyDigest` (deliberately a TERMINAL list rather
  than the retryable one, because a permanently unverifiable entry in the repair ledger would re-run
  a doomed restore on every launch); `MeshEncryptionError.legacyWireFormat`,
  `IdentityError.legacyWireFormat` and `ProximityIdentityEnvelope.VerifyError.payloadLegacyWireFormat`
  on the wire; `ColumnCrypto.SealedColumnOpenError.retiredFormat(_:)`, which says *which* generation
  the marker reports, beside `emptyBlob` and `installBindingMissing` so a store fault and a lost
  binding row can never be filed as a legacy row; `FernletLockError.contentKeyWrapFormatRetired`,
  which is neither `invalidPasscode` (the entry was right) nor `contentKeyUnrecoverable` (no enclave
  key was destroyed); and `SidecarSeal.SealError.legacyFormatRetired`. "Decryption failed" is not
  actionable; "the bytes are V2 and this build only reads V3" is.

  **The classifiers OUTLIVE the readers, and that is load-bearing rather than tidy.** Every format
  census, and every marker constant they classify by — `legacyHashVersion`, `FMA2`, `FNB2`, `FGK2`,
  `FSC1`, `FLW2`, `ColumnCrypto`'s `0x02` — is KEPT. Counting bytes nothing can open is still the
  only way to know they are there, and a refusal that cannot recognize what it is refusing cannot
  explain itself. `HeartDropSidecarSeal` is the sharpest case: `isSealed` must keep answering true
  for `FSC1`, because `ProtectedSidecar` splits on that predicate into "sealed" and "legacy
  PLAINTEXT v0 — read it as JSON and re-seal it", so a marker that stopped classifying would send
  ciphertext down the plaintext branch, fail to decode, and take the *corrupt* path — destroyed
  rather than quarantined. Deleting a reader is not deleting its classifier.

  **What was lost, stated rather than glossed.** Each deletion took its HEALER with it wherever the
  healer converted *through* the deleted branch — a migrator left standing that can no longer heal
  is worse than either alone — so the `PendingNarrativeBuffer`, `ColumnCrypto`, `FernletLockService`
  and `HeartDropSidecarKey` migrators are gone, `MediaAtRestFormatMigration` was cut back to the
  plaintext-JPEG generation it still converts, and `SealedPhotoBackupService`'s was left untouched
  (its heal is a re-upload triggered by a digest MISMATCH and never used the deleted comparison).
  One resolution went with them: the ~1-in-256 sealed-column blob whose first nonce byte collides
  with a marker used to be resolved *by open* by the keyed migrator pass, and nothing can resolve it
  now — a `0x02` collision reports as a retired v2 row, and a `0x03` collision fails authentication
  without being able to name itself. That is the one refusal in the tree that cannot say what it
  found.

  (The file count was **11** here until 2026-08-28. It was wrong when it was written, not stale:
  the tree held 18 hatches across 10 files at the commit that wrote the sentence. An uncounted
  number drifts in both directions.)

  One shape the pin has to defend against by itself: the wall reads a raw context window, so a
  `///` line that merely *mentions* the marker near a primitive call silences it exactly as a real
  hatch would while reading as documentation to a human. The census classifies documentation
  mentions separately, pins where they are (**none** today — the single entry was
  `PendingNarrativeBufferFormatCensus`'s sentence about the buffer's legacy branch, rewritten in
  the commit that deleted that branch), and asserts none of them sits within reach of a primitive
  call.

### `CryptographicDomainSeparationTests` — a property suite

Every test is a negative: it performs a cross-domain operation and requires it to fail. Coverage is
all-pairs over the registry's 83 entries rather than sampled, because what is at risk is one entry —
the new or copy-pasted one — not the primitive. (ProximityKit's namespace labels are checked
against these 83 by `ProximityNamespaceGoldenTests`; see §8.)

**What it catches:** two purposes sharing a spelling; a purpose whose bytes no longer separate a
derived key, an HMAC tag, or a digest; an AEAD ciphertext that opens under a foreign domain with the
key held constant; the production v3 seal dropping the domain from its AAD; a signature purpose that
accepts a foreign transcript; and a prefix relation between two spellings.

**What it cannot catch:**

- **Whether production passes these values at all**, except for the single `ColumnCrypto` path it
  drives end to end. Every other test seals its own ciphertext, so it proves the registry's values
  work as domains, not that any call site uses them that way.
- **Whether a purpose is the right one for its data.** Same limit as above, same answer: review.
- **A framing that is wrong in a way both sides share.** If a serializer and its purpose are changed
  together, the round trip and the framing check both pass. That is exactly what a deliberate format
  change looks like, which is why step 7 of §6 asks about the legacy read path.

### The one live allowlist

`prefixExceptions` holds a single entry: `com.fernlet.sealed-backup` is a proper prefix of
`com.fernlet.sealed-backup.v2`. It is not exploitable — both are HKDF `info` inputs at one call site,
never reaching `signingBytes` and never concatenated, and HKDF commits to the info's length — and it
is not fixable, because the v1 spelling derives the key for every sealed backup written before the v2
format. The entry carries an explicit expiry: it dies the moment either value reaches a signature
transcript or an AAD blob, at which point the fix is a new, non-prefixing v3 spelling with a
migration.

## 8. ProximityKit's namespace: labels the host supplies

Since ProximityKit plan step A0.2 ([Plan-FernletCoach-ProximityKit-2026-10-01.md](Plan-FernletCoach-ProximityKit-2026-10-01.md)
§4), ProximityKit reads none of its protocol labels from this registry. Each of the 39 labels its
own protocol uses — 21 signature transcripts (the verify-only legacy pair included), three HKDF
salts, the QUIC channel binding's TLS exporter label, two column seals, five AEAD labels and seven
hash domains — is a field of `ProximityNamespace`
(`Sources/ProximityKit/Namespace/` in its own repository since plan step A1.3), a value the host
builds once and hands down. Every
ProximityKit reader takes its label from a copy it already holds: a manager's stored namespace, an
identity's `purposes`, a storage scope's namespace, a verifier's own copy (the membership verifier
keeps the whole family, its record kinds beside its labels, and the inventory digest and the ledger
adoption are handed one), or an `in purposes:` argument. ProximityKit keeps no instance and offers
no default, so a host that supplies none fails to compile rather than signing under another app's
labels.

- **Labels are host-supplied source literals.** A namespace's labels are
  `ProximityCryptographicPurpose` values, minted only by the namespace's group initializers from
  `StaticString` arguments, or by the two host-callable mints, also from a `StaticString`:
  `ProximityCryptographicPurpose.featureKeyDerivationSalt(_:)`, for the one key-derivation role a host
  may mint itself (see the feature salts below), and
  `ProximityCryptographicPurpose.featureSignature(_:framing:)`, for a signature a host's own feature
  makes (see the host signature labels below). So, as with this registry's `fileprivate`
  initializer (§1), every label
  is a reviewed literal in somebody's source: none is assembled at run time, and none arrives over
  the wire (no public initializer, no `Codable`, no decoding path). `ProximityNamespaceBoundaryTests`
  holds ProximityKit itself to building no namespace, group or purpose, and minting no feature salt
  or feature signature label, outside `Namespace/`.
- **Roles are fixed by ProximityKit.** The field a label fills decides how ProximityKit consumes
  it — a length-prefixed or raw-prefix signature transcript, a verify-only legacy label, a
  length-prefixed or raw hash preimage, an HKDF salt, a column seal, an AEAD prefix, a TLS exporter
  label — and no initializer takes a role. That is §4's framing rule made structural: a host
  supplies bytes, never a framing, so it cannot declare a raw prefix on a transcript the serializer
  length-prefixes (the `91c3956` failure) or put a live transcript under the accept-everything
  `.absent` framing. A label in a non-signature role verifies nothing. A role records what the
  consumer does: the six mesh hashes are length-prefixed, though this registry declares their twins
  with the default raw framing.
- **Soundness is judged when a namespace is built.** Its initializer records every broken rule in
  `soundness` (labels, the declared feature salts among them, well-formed, distinct and prefix-free
  among themselves; radio, QR, keychain and
  storage values well-formed and distinct; the payload vocabulary's tokens, titles and the radios'
  presentation strings well-formed, no token repeated within its group or left unknown by a rule
  that names it; the installation's peer-name cap and floor within bounds), `validated(family:installation:)`
  throws the same, and
  `familyCollisions(with:)` lets a host's tests show its labels collide with no other app's.
  `ProximityNamespaceSoundnessTests` holds the rules. ProximityKit acts on the recorded verdict at
  run time: under an unsound namespace an identity refuses to provision and to wrap a group key, and
  a radio refuses to start, each failing closed with a named audit event before any label is used
  (`ProximityNamespaceGateTests`).
- **A host's feature salts are declared, and only a declared salt derives.** A host's own feature
  that derives a pair secret (Fernlet's heart dead-drop and presence) needs an HKDF salt the protocol
  has no field for. The host mints it with `featureKeyDerivationSalt(_:)` (role `.keyDerivationSalt`,
  taken whole) and declares it in its family's feature group, `ProximityNamespace.FeaturePurposes`,
  under a name: each declared salt is a row of `labelRows` at `family.purposes.feature.<name>`, after
  the hash rows, so the namespace's one soundness verdict and `familyCollisions(with:)` judge it with
  every protocol label. ProximityKit's one door for it, `IdentityService.pairSecret(with:purpose:)`
  (X25519 between the two identities' keys, then HKDF-SHA256 under the salt, empty info, 32 bytes),
  refuses any purpose its namespace does not declare as a feature salt with
  `IdentityError.undeclaredPurpose` before it reads a key, the protocol's own salts included, so no
  pair secret is derived under a label no verdict judged or under a protocol label. A declaration
  matches by bytes and role, never by Unicode text (a spelling Swift's `String` calls equal to a
  declared salt, the Kelvin sign for a `K`, is other bytes, and refused), and the door derives under
  the declared label's bytes. `.fernlet` declares four, `fernlet.heartdrop.v1`,
  `fernlet.presence.tag.v1` and, since household step 3a, `fernlet.household.radio.pair.v1` and
  `fernlet.household.radio.line.v1`
  (`FernletKit/Sources/FernletConnections/FernletFeaturePurposes.swift`), twins of this registry's
  `KeyDerivation.heartDropPairV1`, `KeyDerivation.presencePairV1`,
  `KeyDerivation.householdRadioPairV1` and `KeyDerivation.householdRadioLineV1`. FernletSocial's heart-drop, presence and household radio pair
  secrets pass the declared salts to the door.
  `ProximityNamespaceSoundnessTests` and `ProximityNamespaceGateTests` hold the rule and the door,
  and `FernletFeatureGoldenTests` the door's known answers under the first two (`HouseholdCatchUpTagsTests` the third's, `HouseholdCatchUpSealedChannelTests` the fourth's). Only a salt a
  ProximityKit door consumes is declared: the feature labels Fernlet's features hand CryptoKit
  themselves stay entries here.
- **A host's own signature labels are minted, and ProximityKit's identity signs under nothing
  else.** A transcript a host's feature writes and signs through ProximityKit's `IdentityService`
  needs a label the protocol has no field for. The host mints it with
  `featureSignature(_:framing:)` from a `StaticString` and the one fact it states, the framing its
  serializer writes: `.lengthPrefixed` or `.rawPrefix`, the only cases of the framing type the mint
  takes, so a host can never mint the accept-everything `.absent`. The label's role is the
  matching writable signature role, so the identity's `sign` and `verify` treat it as they treat
  a namespace signature label (§4's positional check, no other role). They take no other type: since
  plan step A1.0 ProximityKit has no FernletCrypto edge and its identity has no overload that takes
  this registry's `CryptographicPurpose`. Such a label is declared in no namespace, so the
  soundness verdict does not judge it: keeping it distinct from every other label, and no byte
  prefix of one, is §6's review in the host's own module. Fernlet mints eleven:
  `FernletFeatureSignatures` in FernletSocial (`activityJoinTokenV2`, `activityRosterSnapshotV2`,
  `moderationReportV2`, length-prefixed), `HouseholdSignatureLabels` in FernletSocial since
  household step 2c (`householdRowV1`, `householdRosterV1`, `householdKeyCertificateV1`, `householdDeviceCodeV1` and,
  since step 3a, `householdTodayRowV1`, length-prefixed: the household core's five, which it signs through the identity adapter
  `HouseholdProximityIdentity`, one line of its twin table a purpose) and, in the app, `DuressRecoveryTranscript`'s
  `requestPurpose` and `replyPurpose` and `MeshProbeConstants.channelIntroductionPurpose` (raw
  prefix), each spelled and framed exactly as the registry entry it was copied from, its twin
  here until plan step C1. `ProximityNamespaceGoldenTests` holds each pair to the same spelling,
  framing and accepted bytes over every fixed transcript, so a drift on either side is red, and
  the twins keep the eleven inside this registry's all-pairs and prefix checks.
- **Fernlet's namespace is `.fernlet`, in FernletConnections.** `ProximityNamespace.fernlet`
  (`FernletKit/Sources/FernletConnections/FernletProtocolNamespace.swift`) spells the 39 labels
  byte for byte as they shipped, and declares the four feature salts beside them. It lives in a
  module that depends on ProximityKit, so ProximityKit cannot name it, and the app supplies it as
  its `ProximityHost.proximityNamespace`. CODEOWNERS protects `Namespace/` and FernletConnections as
  it protects this registry.
- **43 of `.fernlet`'s 44 labels are twins of entries here, kept equal until they retire.** Every
  `.fernlet` label but the epoch-id domain, its four feature salts included, has a twin in this
  registry with the same spelling, kept until the twins retire (plan step C1).
  `ProximityNamespaceGoldenTests` pins each pair equal — the same spelling and bytes, and for each of
  the 21 signature twins the same acceptance over a length-prefixed, a raw-prefixed, a bare and an
  empty transcript — so the two cannot drift. Until then a twin's §3 row describes the protocol its
  label serves, and the reader of a protocol label is the `.fernlet` field.
- **The epoch label is a namespace label, and is now inside the joint prefix check.**
  `fernlet.mesh.epoch.v1`, the raw-prefix SHA-256 domain of every epoch id, was a ProximityKit-local
  constant (`MeshEpochBounds.derivationDomain`, deleted at plan step A0.2.6) in no registry, so no
  domain-separation test saw it. It is `.fernlet`'s `family.purposes.hash.meshEpochIDV1` now, and
  `ProximityNamespaceGoldenTests.noLabelOfTheRegistryAndFernletTogetherIsAPrefixOfAnother()` runs
  this document's prefix rule over this registry's 131 entries and `.fernlet`'s 44 labels together,
  deduplicated by bytes (132 distinct: the twins are entries here already): no label is a
  byte prefix of another but for §7's one
  sealed-backup exception. Its nearest neighbour, `fernlet.mesh.epoch-heads.v1`, diverges at `.`
  versus `-`.
- **Tokens are not labels.** The family's payload vocabulary (the payload, capability, record-kind,
  routed-type and mesh-message tokens, and the session messages' signed titles) is plain `String`
  wire data: ProximityKit signs, hashes, seals and dispatches by it as data that follows a label,
  never as a domain prefix, so §2's rules for purposes do not reach it, and the namespace's own
  soundness rules bound each token's bytes. Fifteen mesh messages and three record kinds are spelled
  exactly like signature labels, which `ProximityNamespaceGoldenTests` holds equal so that one grep
  finds both.
- **Where Fernlet's thirteen feature labels are read** (beside the household's, whose rows say it). The
  pair-secret salts, `heartDropPairV1`, `presencePairV1` and the household's `householdRadioPairV1` and `householdRadioLineV1`, are read from here by nobody: ProximityKit's pair-secret
  door derives under their `.fernlet` twins, the feature salts above, which `FernletSocial` passes.
  `FernletSocial` names nine entries here itself. It hands five to CryptoKit: the heart dead-drop's
  sealed-drop salt, day-tag prefix and sidecar authenticated data, presence's epoch-tag prefix, and
  the ban store's evidence reporter tag. And its mesh features frame their canonical bytes under
  four (`FeatureCanonicalBytes.swift`): the activities' three (the descriptor the params hash is
  taken over, the join token and the roster snapshot) and the moderation report's, the last three
  signed and verified through ProximityKit's `IdentityService` under their host-label twins (above).
  The app names the sealed-backup escrow's two (`SealedBackupEscrowKey`, the provisioning
  participant of every identity the app builds), a prefix pair no namespace can declare (§7's one
  exception). ProximityKit names none: `ProximityNamespaceBoundaryTests` fails any
  `FernletCryptoPurpose` in its code, and depends on no FernletKit module. The app frames its duress
  and probe transcripts under their entries here and signs them under their host-label twins.

Adding a ProximityKit protocol label is therefore a namespace change, not a registry change: a field
in a `Namespace/` group (which fixes its role), the host's literal in `.fernlet`, and a golden row in
`ProximityNamespaceGoldenTests`. A salt a ProximityKit door derives a Fernlet feature's key under is a
host feature salt: a `featureKeyDerivationSalt` literal declared in `.fernlet`'s feature group, with
its golden row. A label a Fernlet feature signs its own transcript under through ProximityKit's
identity is a host signature label: a `featureSignature` literal in the feature's module, with its
golden row. §6's review questions apply unchanged.
