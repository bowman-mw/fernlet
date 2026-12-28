import Foundation

/// A stable cryptographic domain identifier.
///
/// A purpose is cryptographic format data, never display text. Its spelling is immutable once it
/// reaches a signed transcript, a KDF, an authenticated-data layout, or a persisted digest. The
/// initializer is intentionally unavailable outside this file: production call sites select a
/// reviewed constant from ``FernletCryptoPurpose`` rather than supplying a string (especially not
/// one assembled from peer or user input).
public nonisolated struct CryptographicPurpose: Hashable, Sendable {
    /// The protocol-format spelling. Exposed for diagnostics and format documentation only.
    public let rawValue: String

    /// UTF-8 bytes used by CryptoKit APIs. Purpose strings are ASCII protocol tokens, so UTF-8 is
    /// a stable one-byte-per-character representation.
    public var data: Data { Data(rawValue.utf8) }

    /// How a signed transcript carries this purpose's bytes.
    ///
    /// Fernlet's transcript builders do not agree on one shape, and they must not be forced to:
    /// the byte layouts here are already signed by shipped peers, so the CHECK adapts to the
    /// format rather than the format to the check. Naming the shape per purpose keeps
    /// ``signingBytes(_:)`` an exact positional match — a substring search would accept a purpose
    /// buried in attacker-chosen fields, which is the whole property this guard exists to deny.
    public nonisolated enum TranscriptFraming: Hashable, Sendable {
        /// The transcript begins with the purpose's bytes verbatim, e.g. `domain ‖ nonce ‖ …`.
        case rawPrefix
        /// The purpose is the transcript's first length-prefixed field: an 8-byte big-endian byte
        /// count, then the bytes. This is what `CanonicalByteWriter` (ProximityKit's canonical
        /// signing serializer) emits for every variable-length field, the domain included.
        case lengthPrefixed
        /// A pre-domain-separation format that embeds no purpose at all. Read compatibility only —
        /// never the framing of a new write format.
        case absent
    }

    /// The shape this purpose takes inside a signed transcript. Meaningful only for signature
    /// purposes: a KDF salt, an HKDF `info`, or an AEAD authenticated-data blob never reaches
    /// ``signingBytes(_:)``, so those registry entries keep the default.
    private let framing: TranscriptFraming

    fileprivate init(_ rawValue: String, framing: TranscriptFraming = .rawPrefix) {
        self.rawValue = rawValue
        self.framing = framing
    }

    /// The exact bytes a domain-tagged transcript must begin with under this purpose's framing.
    /// Empty for ``TranscriptFraming/absent``, which every transcript trivially satisfies.
    private var expectedTranscriptPrefix: Data {
        switch framing {
        case .rawPrefix:
            return data
        case .lengthPrefixed:
            let purposeBytes = data
            var prefix = Data()
            // 8-byte big-endian count, shifted out to match `CanonicalByteWriter.appendUInt64`.
            let count = UInt64(purposeBytes.count)
            for shift in stride(from: 56, through: 0, by: -8) {
                prefix.append(UInt8(truncatingIfNeeded: count >> UInt64(shift)))
            }
            prefix.append(purposeBytes)
            return prefix
        case .absent:
            return Data()
        }
    }

    /// Validates that a domain-tagged signature transcript begins with its reviewed purpose.
    /// This returns the unmodified bytes so it can sit directly at the raw signing boundary.
    public func signingBytes(_ bytes: Data) -> Data? {
        guard bytes.starts(with: expectedTranscriptPrefix) else { return nil }
        return bytes
    }
}

/// The single registry of Fernlet's cryptographic protocol purposes.
///
/// Keep existing spellings exactly: changing one changes a key, a digest, or the bytes an
/// existing signature verifies. A new spelling therefore needs an explicit versioned write format
/// and a legacy read path at its consumer.
///
/// **42 entries are twins.** ProximityKit's 38 protocol labels here — the identity envelope,
/// admission, membership, quorum, key-agreement, channel-introduction, routed and verify-QR
/// signatures with the verify-only legacy pair, the transport, group-key, routed key-wrap and
/// TLS-exporter derivations, the two mesh column seals, the five transport and mesh AEAD labels
/// and the six mesh hashes — and the heart dead-drop's, presence's and (since household step 3a) the household
/// radio's two pair-secret salts (`KeyDerivation.heartDropPairV1`, `.presencePairV1`, `.householdRadioPairV1`,
/// `.householdRadioLineV1`)
/// are not read from here. Every ProximityKit
/// reader takes its label from the namespace its host hands down, and Fernlet's,
/// `ProximityNamespace.fernlet` in FernletConnections, spells each of the 38 identically (beside the
/// epoch-id domain, which this registry never held) and declares the four salts as the feature
/// purposes ProximityKit's pair-secret door derives under (`FernletFeaturePurposes`, which
/// FernletSocial passes). They stay as twins until they retire (plan step C1):
/// `ProximityNamespaceGoldenTests` pins each to its `.fernlet` field (the same spelling and bytes,
/// and for a signature the same acceptance), and `CryptographicDomainSeparationTests` keeps them in
/// its all-pairs checks. Where a note below names a ProximityKit consumer, that consumer reads the
/// twin. ProximityKit names no entry here and has no FernletCrypto edge (plan step A1.0): its
/// identity signs and verifies only under its own purpose type.
///
/// **11 more are twins** of the signature labels Fernlet mints with ProximityKit's
/// `ProximityCryptographicPurpose.featureSignature(_:framing:)`, the labels its identity signs and
/// verifies them under: FernletSocial's activity join token, roster snapshot and moderation report
/// (`FernletFeatureSignatures`) and, since household step 2c, its household row, roster statement,
/// key certificate, device code and today row (`HouseholdSignatureLabels`, the household core's five, which it signs through the
/// identity adapter `HouseholdProximityIdentity`), and the app's duress recovery request and reply
/// (`DuressRecoveryTranscript`) and DEBUG probe introduction (`MeshProbeConstants`), each spelled and
/// framed identically until the twins retire (plan step C1). `ProximityNamespaceGoldenTests` holds
/// each pair to the same spelling, framing and accepted bytes. FernletSocial names this registry for
/// the heart dead-drop's sealing salt, day-tag prefix and sidecar authenticated data, for presence's
/// epoch-tag prefix, for the ban evidence's reporter tag, for the 4 feature labels of the
/// activities and the moderation report, which frame its canonical bytes, and for the household
/// core's 5 signature purposes, which its identity adapter maps to their twins (the roster's also
/// frames the consent a newcomer writes when joining in person); the app names the
/// sealed-backup escrow's two (its `SealedBackupEscrowKey`) and frames its duress and probe
/// transcripts under entries here.
public nonisolated enum FernletCryptoPurpose {
    /// Domains embedded in Ed25519 signature transcripts.
    ///
    /// Every `fernlet.canonical.*` spelling below is serialized by `CanonicalByteWriter`, which
    /// length-prefixes its fields — so the domain reaches the signing boundary behind its own
    /// 8-byte count, hence `.lengthPrefixed`. The remaining transcripts concatenate their domain
    /// raw and keep the default. That split is a property of the SHIPPED byte layouts; do not
    /// "unify" it by rewriting a serializer, which would invalidate every signature already in
    /// the field.
    public nonisolated enum Signature {
        public static let identityEnvelopeV2 = CryptographicPurpose("fernlet.canonical.identity-envelope.v2", framing: .lengthPrefixed)
        public static let identityEnvelopeLegacyV1 = CryptographicPurpose("fernlet.canonical.identity-envelope.v1", framing: .absent)
        public static let meshAdmissionTokenV2 = CryptographicPurpose("fernlet.canonical.mesh-admission-token.v2", framing: .lengthPrefixed)
        public static let meshAdmissionTokenLegacyV1 = CryptographicPurpose("fernlet.canonical.mesh-admission-token.v1", framing: .absent)
        public static let activityDescriptorV2 = CryptographicPurpose("fernlet.canonical.activity-descriptor.v2", framing: .lengthPrefixed)
        public static let activityJoinTokenV2 = CryptographicPurpose("fernlet.canonical.activity-join-token.v2", framing: .lengthPrefixed)
        public static let activityRosterSnapshotV2 = CryptographicPurpose("fernlet.canonical.activity-roster-snapshot.v2", framing: .lengthPrefixed)
        public static let moderationReportV2 = CryptographicPurpose("fernlet.canonical.moderation-report.v2", framing: .lengthPrefixed)
        /// Debug-only Network.framework feasibility transcript. This is deliberately distinct
        /// from production mesh admissions so the device spike cannot become a signing oracle
        /// for a future shipping protocol.
        public static let meshProbeChannelIntroductionV1 = CryptographicPurpose("fernlet.mesh.probe.channel-introduction.v1")
        /// The production successor to ``meshProbeChannelIntroductionV1``: the mutually-signed QUIC
        /// channel introduction that authenticates a `NetworkMeshSession` peer (plan §7.2 —
        /// purpose ‖ version ‖ meshID ‖ epochRef ‖ both signing public keys ‖ both nonces ‖
        /// TLS-exporter hash). Distinct from the probe spelling on purpose: the DEBUG spike must
        /// never be able to mint bytes a shipping peer would accept.
        ///
        /// **Written since P2 item 7.** `MeshChannelIntroductionTranscript` is serialized by
        /// `canonicalBytes(for:)` with `CanonicalByteWriter`, like every other production canonical
        /// signature, so the domain reaches the signing boundary behind its own 8-byte count —
        /// hence `.lengthPrefixed`. `CryptographicPurposeBoundaryTests` holds the serializer to that
        /// declaration; changing one without the other is what broke in `91c3956`.
        public static let meshChannelIntroductionV1 = CryptographicPurpose("fernlet.mesh.channel-introduction.v1", framing: .lengthPrefixed)
        /// **Written since P3 item 3.** A leaver's own signature over its `SignedDepartureRecord`
        /// (plan §8.3, wire token `fernlet.mesh.member-departure.v1`). The spelling is deliberately
        /// IDENTICAL to the record kind's `rawValue` and to the payload type it travels as: record
        /// kind, wire token and crypto domain are ONE vocabulary, so a reader grepping the token
        /// finds every layer that touches those bytes. Serialized by `canonicalBytes(for:)` with
        /// `CanonicalByteWriter`, hence `.lengthPrefixed`.
        public static let meshMemberDepartureV1 = CryptographicPurpose("fernlet.mesh.member-departure.v1", framing: .lengthPrefixed)
        /// **Written since P3 item 3.** The tallier's signature over a completed
        /// `SignedRemovalRecord` (plan §8.3/§10.4). The record carries its quorum evidence, so
        /// this signature attests to the tally, and the receiver re-checks the arithmetic against
        /// its own merged roster rather than trusting the tallier.
        public static let meshMemberRemovalV1 = CryptographicPurpose("fernlet.mesh.member-removal.v1", framing: .lengthPrefixed)
        /// **Written since P3 item 3.** A final-pair member's signature over its
        /// `SignedTerminationRecord` (plan §8.3). Distinct from the departure domain even though
        /// the record downgrades to a departure at a receiver whose roster is larger: the downgrade
        /// is a DERIVATION over an already-verified termination, never a re-interpretation of the
        /// bytes, so the two signatures must not cross-validate.
        public static let meshTerminatedV1 = CryptographicPurpose("fernlet.mesh.terminated.v1", framing: .lengthPrefixed)
        /// **Written since P3 item 3.** The sender's signature over a
        /// `MeshInventoryDigestPayload` — "here is what my ledger holds" (plan §8.3, §10.5). The
        /// digest itself is only a hint, but it is the input to a bounded re-gossip, so it is
        /// signed: an unsigned digest arriving on a relayed path could be forged to spend a peer's
        /// re-gossip budget, and an attributable one cannot.
        public static let meshInventoryDigestV1 = CryptographicPurpose("fernlet.mesh.inventory-digest.v1", framing: .lengthPrefixed)
        /// **Written since P4 item 3.** The sender's signature over a `MeshEpochHeadsPayload` — the
        /// epoch branch head(s) it is on (plan §10.3's union exchange). Signed, and distinct from
        /// the inventory digest's domain, because the heads decide the counter the merge's
        /// successor is minted at: an unsigned or cross-validating head set would let a peer walk a
        /// mesh toward `MeshEpochBounds/counterCap`, where the only legal answer is to terminate.
        /// Length-prefixed, like every other `CanonicalByteWriter` transcript.
        public static let meshEpochHeadsV1 = CryptographicPurpose("fernlet.mesh.epoch-heads.v1", framing: .lengthPrefixed)
        /// **Written since P4 item 5.** A proposer's signature over a `SignedRemovalProposal` —
        /// "I propose removing this member, and this is my vote" (plan §10.4). Distinct from the
        /// vote domain even though the proposal *is* the proposer's vote: the proposal is the only
        /// object that binds `proposalID → (mesh, target, proposer)`, so a vote's signature must
        /// never validate as one, or a member could re-point somebody else's proposal at a
        /// different target. Length-prefixed, like every other `CanonicalByteWriter` transcript.
        public static let meshRemovalProposalV1 = CryptographicPurpose("fernlet.mesh.removal-proposal.v1", framing: .lengthPrefixed)
        /// **Written since P6 item 1.** A member's signature over its own
        /// `SignedKeyAgreementAdvertisement` — "this mesh, this fingerprint, this durable
        /// key-agreement public key, at this instant" (plan §11.3 item 13(ii)). Self-signed: the
        /// subject is the author, so the worst a bad signature costs is the signer's own
        /// addressability.
        ///
        /// Its own domain, and the one it must be distinct from is the **departure**'s: both are
        /// self-signed statements over `(meshID, fingerprint, date)`, so only the domain keeps them
        /// apart — a signature satisfying both would let "here is my key" be replayed as "I have
        /// left", which is a permanent, grow-only eviction. Distinct from the inventory digest's and
        /// the head set's for the same reason those two are distinct from each other: they travel
        /// the same link-open moment.
        ///
        /// No prefix relation in either direction with any registered purpose: the nearest
        /// neighbours are `fernlet.mesh.groupkey.v1` (diverging at `g` vs `k`) and the
        /// frame-only spellings `fernlet.mesh.key.rotation.v1` / `fernlet.mesh.key.ack.v1`
        /// (diverging at `-` vs `.` after `key`). Length-prefixed, like every other
        /// `CanonicalByteWriter` transcript — the registry's framing default is `.rawPrefix`, and a
        /// canonical transcript that forgets to say `.lengthPrefixed` is the `91c3956` outage.
        public static let meshKeyAgreementV1 = CryptographicPurpose("fernlet.mesh.key-agreement.v1", framing: .lengthPrefixed)
        /// **Written since P4 item 5.** A voter's signature over a `SignedRemovalVote` (plan
        /// §10.4). Distinct from the removal record's domain: a vote is *live* state that expires
        /// after five minutes and never reaches a ledger, while `meshMemberRemovalV1` signs the
        /// permanent, quorum-complete record — a signature that satisfied both would let a single
        /// vote be replayed as a completed removal.
        public static let meshRemovalVoteV1 = CryptographicPurpose("fernlet.mesh.removal-vote.v1", framing: .lengthPrefixed)
        /// **Written since P5 item 1.** P5's routed-content manifest signature (plan §11): item
        /// ID, type token, content hash, size, immutable destination set, expiry, and the
        /// per-recipient key wraps. Signed by the ORIGIN only — relays forward the origin's exact
        /// signed object and never re-sign, so this purpose has exactly one signer per manifest.
        /// Same framing reservation as ``meshChannelIntroductionV1``.
        public static let meshRoutedManifestV1 = CryptographicPurpose("fernlet.mesh.routed-manifest.v1", framing: .lengthPrefixed)
        /// **Written since P5 item 2.** P5's routed-content CHUNK signature (plan §11): mesh, item,
        /// origin, the whole item's content hash, `chunkIndex` of `chunkCount`, the chunk's own
        /// payload hash, and the item's expiry. The payload itself is excluded from the transcript
        /// and bound through that hash. Signed by the ORIGIN only — a custodian forwards the exact
        /// signed object and never re-signs.
        ///
        /// Distinct from ``meshRoutedManifestV1`` (`routed-chunk` vs `routed-manifest`, diverging
        /// at `c`/`m`): a chunk describes a slice and a manifest describes who an item is for and
        /// who can open it, so a signature satisfying both would let one stand in for the other.
        /// Distinct from ``FernletCryptoPurpose/Hash/meshRoutedChunkV1``, which tags the bytes that
        /// are hashed rather than the bytes that are signed — the `.hash.` infix in the Hash
        /// spelling is what keeps neither a prefix of the other. Same framing reservation as
        /// ``meshRoutedManifestV1``.
        public static let meshRoutedChunkV1 = CryptographicPurpose("fernlet.mesh.routed-chunk.v1", framing: .lengthPrefixed)
        /// **Written since P5 item 3.** P5's CUSTODY-RECEIPT signature (plan §11, §3.6): mesh,
        /// item, the item's ORIGIN, its content hash, the CUSTODIAN, the durable custody instant and
        /// the item's expiry. Signed by the **custodian**, about the origin's item — the one routed
        /// record whose subject did not author it — and forwarded verbatim by relays, which never
        /// re-sign.
        ///
        /// Distinct from ``meshRoutedManifestV1`` and ``meshRoutedChunkV1`` (`custody-receipt` vs
        /// `routed-…`, diverging at `c`/`r`): a manifest says who an item is for, a chunk says
        /// "these bytes are part of it", and a receipt says "I am holding all of it" — a signature
        /// satisfying two of those would let one stand in for another. Distinct from
        /// ``FernletCryptoPurpose/Hash/meshCustodyReceiptIDV1``, which tags the bytes hashed into the
        /// derived dedup id rather than the bytes that are signed; `custody-receipt.v1` and
        /// `custody-receipt-id.hash.v1` diverge at `.` vs `-`, so neither prefixes the other. Same
        /// framing reservation as ``meshRoutedManifestV1``.
        public static let meshCustodyReceiptV1 = CryptographicPurpose("fernlet.mesh.custody-receipt.v1", framing: .lengthPrefixed)
        /// **Written since P5 item 4.** P5's RECIPIENT-RECEIPT signature (plan §11, §3.6): mesh,
        /// item, the item's ORIGIN, its content hash, the RECIPIENT, the durable final-ack instant
        /// and the item's expiry. Signed by the **destination**, about the origin's item, and
        /// forwarded verbatim by relays, which never re-sign.
        ///
        /// Distinct from ``meshCustodyReceiptV1`` (`recipient-…` vs `custody-…`, diverging at the
        /// first character after the mesh prefix) because the two receipts say different things
        /// under two signer roles: a signature satisfying both would let "it reached me" be replayed
        /// as "I am holding it", under the wrong key. Distinct from ``meshRoutedManifestV1`` and
        /// ``meshRoutedChunkV1`` for the same reason the custody receipt is. Distinct from
        /// ``FernletCryptoPurpose/Hash/meshRecipientReceiptIDV1``, which tags the bytes hashed into
        /// the derived dedup id rather than the bytes that are signed; `recipient-receipt.v1` and
        /// `recipient-receipt-id.hash.v1` diverge at `.` vs `-`, so neither prefixes the other. Same
        /// framing reservation as ``meshRoutedManifestV1``.
        public static let meshRecipientReceiptV1 = CryptographicPurpose("fernlet.mesh.recipient-receipt.v1", framing: .lengthPrefixed)
        /// **Written since P5 item 5.** P5's ROUTED-INVENTORY-DIGEST signature (plan §11, §10.3):
        /// the mesh, a minimal fingerprint table and one entry per live held item — the signed
        /// `(origin, itemID)` pair, whether the manifest is held, the chunk count, the exact
        /// held-chunk bitmap and the two receipt-signer index lists — plus the ADVERTISER and the
        /// instant it was signed.
        ///
        /// Distinct from ``meshInventoryDigestV1`` (`routed-inventory-digest` vs `inventory-digest`,
        /// diverging at the first character after `fernlet.mesh.`, `r` vs `i`), and the distinction
        /// is the point: that domain signs a summary of a MEMBERSHIP LEDGER, this one a summary of a
        /// routed content STORE. A signature satisfying both would let "what records I hold" be
        /// replayed as "what content I am carrying, and for whom". Distinct from
        /// ``meshRoutedManifestV1``, ``meshRoutedChunkV1``, ``meshCustodyReceiptV1`` and
        /// ``meshRecipientReceiptV1`` at the character after `routed-`/`fernlet.mesh.`. There is
        /// deliberately **no** `Hash` sibling: the digest carries no rollup hash — the entry list IS
        /// the digest, and a hash would be a second representation of one fact that can disagree with
        /// it. Same framing reservation as ``meshRoutedManifestV1``.
        public static let meshRoutedInventoryDigestV1 = CryptographicPurpose("fernlet.mesh.routed-inventory-digest.v1", framing: .lengthPrefixed)
        /// **Written since P5 item 6.** P5's ROUTED-DRAIN-ANSWER signature (plan §11, §10.3, §22.1):
        /// the mesh, the ADVERTISER whose routed inventory is being answered, that advertisement's
        /// own instant, the one quiescence bit, and the answering device with the instant it signed.
        ///
        /// Distinct from ``meshRoutedInventoryDigestV1`` (`routed-drain-answer` vs
        /// `routed-inventory-digest`, diverging at `d` vs `i` immediately after `routed-`, so
        /// neither prefixes the other), and the distinction is the point: that domain signs what a
        /// **disk holds**, this one the result of **comparing two** such statements. A signature
        /// satisfying both would let "we are in sync" be replayed as "here is everything I hold",
        /// and — in the direction that actually matters — let a stale `quiescent: true` close a
        /// merge window that should still be open. Distinct from ``meshInventoryDigestV1``,
        /// ``meshRoutedManifestV1``, ``meshRoutedChunkV1``, ``meshCustodyReceiptV1`` and
        /// ``meshRecipientReceiptV1`` at the character after `routed-`/`fernlet.mesh.`. There is
        /// deliberately **no** `Hash` or `AEAD` sibling: the frame carries one Bool and two binding
        /// scalars, so there is nothing to digest and nothing to seal. Same framing reservation as
        /// ``meshRoutedManifestV1``.
        public static let meshRoutedDrainAnswerV1 = CryptographicPurpose("fernlet.mesh.routed-drain-answer.v1", framing: .lengthPrefixed)
        public static let proximityQRIdentityV1 = CryptographicPurpose("fernlet.verify.qr.v1")
        public static let proximityQRResponseV1 = CryptographicPurpose("fernlet.verify.response.v1")
        public static let duressRecoveryRequestV1 = CryptographicPurpose("fernlet.duress.recovery.request.v1")
        public static let duressRecoveryReplyV1 = CryptographicPurpose("fernlet.duress.recovery.reply.v1")
        /// **Registered 2026-12-03 (household step 2a, plan section 2).** The author's signature over an
        /// authored household row: the row's frozen header (household, kind, author, device, item, stamp,
        /// state, photo digest) and its body, byte for byte. Signed by the author's phone only; a keeper
        /// copies the signed bytes and never signs again. Length-prefixed, like every canonical transcript.
        /// `row.v1` and the `row-key`, `row-digest` and `row.aead` spellings below diverge at the character
        /// after `row`, so none is a prefix of another.
        public static let householdRowV1 = CryptographicPurpose("fernlet.household.row.v1", framing: .lengthPrefixed)
        /// **Registered 2026-12-03 (household step 2a, plan section 4).** A newcomer's consent inside an
        /// `added` roster statement: "this household, this host, this member id, these device keys, this
        /// stamp". Its own domain, so a consent can never be replayed as a row and a row never as a consent.
        public static let householdRosterV1 = CryptographicPurpose("fernlet.household.roster.v1", framing: .lengthPrefixed)
        /// **Registered 2026-12-03 (household step 2a, plan section 4).** A key maker's signature over a
        /// household key's certificate: its number, id, the stamp it was made at and a commitment to the
        /// secret. Travels inside every wrap of that key, so a phone that passes a key on cannot say
        /// somebody else made it, or when.
        public static let householdKeyCertificateV1 = CryptographicPurpose("fernlet.household.key-certificate.v1", framing: .lengthPrefixed)
        /// **Registered 2026-12-04 (household step 2c, plan section 18, "Adding one's own device by
        /// code").** The signature over each of the four codes a person's two devices show each other to
        /// add one of them: the new device's offer (its keys, a random number, the time, a digest of its
        /// account, what it is), the add request, the new device's consent with the number, and the keys
        /// handed over. Each transcript carries the code's step and the run's random number, so a code of
        /// one step or one run never passes for another. Its own domain, so a code can never be replayed as
        /// a row, a consent or a certificate, nor one of those as a code.
        public static let householdDeviceCodeV1 = CryptographicPurpose("fernlet.household.device-code.v1", framing: .lengthPrefixed)
        /// **Registered 2026-12-13 (household step 3a).** The signature over a today row (a dish on the table,
        /// what became of it, a walk), by the device that wrote it: its whole frozen header and its body, byte
        /// for byte. Such a row passes only in person. Its own domain beside ``householdRowV1``, so that a
        /// signature over a row that must never reach a shelf can never be shown as one over a row that may,
        /// nor the other way round.
        public static let householdTodayRowV1 = CryptographicPurpose("fernlet.household.today-row.v1", framing: .lengthPrefixed)
    }

    /// HKDF or otherwise named key-derivation purposes. The legacy spellings stay present because
    /// they are input to already-persisted derivations.
    public nonisolated enum KeyDerivation {
        public static let sealedBackupLegacyV1 = CryptographicPurpose("com.fernlet.sealed-backup")
        public static let sealedBackupV2 = CryptographicPurpose("com.fernlet.sealed-backup.v2")
        /// **Written since G9-2 (2026-11-15, plan Part 2).** The HKDF-SHA256 `info` that turns a
        /// recovery code's 128 bits of entropy (empty salt) into the 32-byte X25519 recovery
        /// private key (``RecoveryCode/recoveryPrivateKey()``). Phones keep only its public half.
        public static let recoveryCodeX25519V1 = CryptographicPurpose("fernlet.recovery-code.x25519.v1")
        /// **Written since G9-2.** The HPKE `info` (RFC 9180 key schedule context) every
        /// sealed-backup escrow private key is sealed under to the recovery public key
        /// (``RecoveryEscrowSeal``: DHKEM(X25519, HKDF-SHA256), HKDF-SHA256, ChaCha20-Poly1305),
        /// with the escrow public key's SHA-256 as the authenticated data. A key derivation
        /// context, so it sits in this family; `-escrow.hpke` keeps it apart from
        /// ``recoveryCodeX25519V1`` and from the lock's `fernlet.lock.recovery.contentkey.v1`.
        public static let recoveryEscrowHPKEV1 = CryptographicPurpose("fernlet.recovery-escrow.hpke.v1")
        public static let proximityTransportV1 = CryptographicPurpose("fernlet.proximity.v1")
        public static let heartDropPairV1 = CryptographicPurpose("fernlet.heartdrop.v1")
        public static let presencePairV1 = CryptographicPurpose("fernlet.presence.tag.v1")
        public static let meshGroupKeyWrapV1 = CryptographicPurpose("fernlet.mesh.groupkey.v1")
        /// TLS-exporter label for the DEBUG Network.framework spike's channel binding — the value
        /// handed to `sec_protocol_metadata_create_secret`, whose SHA-256 the probe's signed
        /// introduction commits to. An exporter label never reaches `signingBytes(_:)`, so the
        /// framing is immaterial; what matters is that it is a reviewed constant rather than a bare
        /// string literal in the probe, and that it stays distinct from ``meshTLSExporterV1``.
        public static let meshProbeTLSExporterV1 = CryptographicPurpose("fernlet.mesh.probe.tls-exporter.v1")
        /// The production TLS-exporter label for the QUIC mesh channel binding (plan §7.2), the
        /// shipping counterpart to ``meshProbeTLSExporterV1``. Keeping the two apart is what stops a
        /// spike build and a shipping build deriving the same binding secret from the same
        /// connection. **In use since P2 item 7**, as the label the mesh radio's channel binding hands
        /// to `sec_protocol_metadata_create_secret`, whose secret's SHA-256 is signed into
        /// ``FernletCryptoPurpose/Signature/meshChannelIntroductionV1``'s transcript. Since
        /// ProximityKit plan step A0.2.7 `NetworkMeshSession` reads it as this entry's twin off its
        /// host's namespace (`channelBindingHash(for:exporterLabel:)`): the same bytes.
        public static let meshTLSExporterV1 = CryptographicPurpose("fernlet.mesh.tls-exporter.v1")
        /// **Written since P5 item 1.** P5's per-recipient content-key wrap (plan §11): the
        /// X25519 shared secret between the origin and one destination is run through HKDF under
        /// this purpose to derive the key-wrapping key. Mirrors the ``meshGroupKeyWrapV1`` /
        /// ``FernletCryptoPurpose/AEAD/meshGroupKeyWrapV2`` pair — a derivation purpose plus the
        /// AEAD purpose that authenticates the wrap.
        public static let meshRoutedContentKeyWrapV1 = CryptographicPurpose("fernlet.mesh.routed.content-key.v1")
        /// The sealed `MeshSessionContext` sidecar (P3 item 2, plan §8.1). Its column seal, so it is
        /// BOTH the HKDF `info` that derives the file's column key from the mesh-session seal key
        /// AND — inside the v3 at-rest format — half of the additional authenticated data, beside
        /// this install's ``DeviceBindingID``. Handed to ``ColumnCrypto/init(purpose:)`` until
        /// ProximityKit plan step A0.2.9; since then `MeshSessionStore` seals through ProximityKit's
        /// byte-for-byte copy of the column seal under this entry's twin in its host's namespace,
        /// so the sealed bytes are unchanged.
        ///
        /// Its own domain rather than a reuse of ``meshGroupKeyWrapV1``: the group key is
        /// memory-only and dies with the process, while this seals the one durable thing a mesh
        /// session has. Sharing a domain would let a context blob and a key-wrap blob authenticate
        /// under each other's derived key, which is exactly what the registry exists to prevent.
        /// Changing this spelling orphans every sealed context already on disk.
        public static let meshSessionContextV1 = CryptographicPurpose("fernlet.mesh.session-context.v1")
        /// **Written since P5 item 3.** The sealed routed-content store (plan §11, §19.5) — its
        /// `MeshRoutedIndex.sealed` catalogue and every `MeshRoutedChunks/<uuid>.chunk` payload
        /// file. Its column seal, so it is BOTH the HKDF `info` that derives each file's column key
        /// from the routed seal key AND — inside the v3 at-rest format — half of the additional
        /// authenticated data, beside this install's ``DeviceBindingID``. Handed to
        /// ``ColumnCrypto/init(purpose:)`` until ProximityKit plan step A0.2.9; since then
        /// `MeshRoutedStore` seals through ProximityKit's byte-for-byte copy of the column seal under
        /// this entry's twin in its host's namespace, so the sealed bytes are unchanged.
        ///
        /// Its own domain rather than a reuse of ``meshSessionContextV1``: the two surfaces have
        /// separate keychain services and separate fates, and sharing a domain would let a session
        /// blob and a routed blob authenticate under each other's derived key. Note that the AAD
        /// carries no file name, so under one key and one install every routed chunk blob
        /// authenticates in any slot — the routed index restores that binding by comparing each
        /// opened chunk's descriptor to the one holding its slot, on every read.
        ///
        /// Changing this spelling orphans every sealed routed file already on disk.
        public static let meshRoutedStoreV1 = CryptographicPurpose("fernlet.mesh.routed-store.v1")
        /// The mesh dial proof's HKDF salt (ProximityKit 0.2.0), the twin of the Fernlet namespace's label.
        public static let meshDialProofV1 = CryptographicPurpose("fernlet.mesh.dial-proof.v1")
        public static let heartDropOuterSealV1 = CryptographicPurpose("fernlet.heartdrop.seal.v1")
        /// Scrypt has no `info` argument. This constant names its sole consumer; the v2 wrapping
        /// AEAD below authenticates the same purpose beside the derived key.
        public static let lockScryptWrappingV1 = CryptographicPurpose("fernlet.lock.scrypt.wrapping.v1")
        public static let journalNarrativeLegacyV1 = CryptographicPurpose("journal-narrative")
        public static let worryNarrativeLegacyV1 = CryptographicPurpose("worry-box")
        public static let menstrualNarrativeLegacyV1 = CryptographicPurpose("menstrual-narrative")
        public static let intimacyLogLegacyV1 = CryptographicPurpose("intimacy-log")
        /// **Registered 2026-09-30 (period-data design §5.2).** The `ColumnCrypto` purpose of the
        /// sealed `CycleRecord` entity's one ciphertext column: the HKDF `info` its column key is
        /// derived under from the Private tab's hub key, and — with the install's binding ID — the
        /// column's authenticated data. One purpose for the whole record, because the record is one
        /// blob (no plaintext date, day key or HealthKit id beside it).
        ///
        /// Its own versioned spelling rather than a reuse of ``menstrualNarrativeLegacyV1``: a
        /// cycle-record blob must never open as a narrative column or the reverse, and the two
        /// entities coexist in one store while the legacy import runs. No registered spelling is a
        /// prefix of it and it prefixes none (`noPurposeIsAPrefixOfAnother`). Changing it orphans
        /// every cycle record on every device.
        public static let cycleRecordV1 = CryptographicPurpose("fernlet.cycle-record.v1")
        /// **Registered 2026-10-29 (World bodybuilding, round 7, piece B1).** The `ColumnCrypto`
        /// purpose of the sealed `BodyTally` entity's one ciphertext column — one blob per day holding
        /// that day's bathroom-visit count and free-meal tags: the HKDF `info` its column key is
        /// derived under and, with the install's binding ID, the column's authenticated data. The key
        /// it derives from is the journal's device fallback key (`BodyTallyRepository` explains why
        /// the tallies, which show outside the Private tab, are sealed under it), so this purpose is
        /// also what keeps a tally blob from ever opening as a journal column under that same key.
        ///
        /// Its own versioned spelling: no registered spelling is a prefix of it and it prefixes none
        /// (`noPurposeIsAPrefixOfAnother`). Changing it orphans every body tally on every device.
        public static let bodyTallyV1 = CryptographicPurpose("fernlet.body-tally.v1")
        /// **Registered 2026-11-15 (G9-3, owner call M6 = A).** The `ColumnCrypto` purpose of the sealed
        /// `PrivateMemory` entity's one ciphertext column — one blob per Core memory the person chose
        /// to keep private (its category, words, source date and edited flag): the HKDF `info` its
        /// column key is derived under from the Private tab's content key (the journal's key, so it
        /// opens exactly when the journal does) and, with the install's binding ID, the column's
        /// authenticated data. Its own domain, so a private-memory blob can never open as a journal
        /// column under that same key, nor the reverse.
        ///
        /// Its own versioned spelling: no registered spelling is a prefix of it and it prefixes none
        /// (`noPurposeIsAPrefixOfAnother`). Changing it orphans every private memory on every device.
        public static let privateMemoryV1 = CryptographicPurpose("fernlet.private-memory.v1")
        /// **Registered 2026-12-03 (household step 2a, plan section 4).** The HKDF-SHA256 `info` that turns
        /// one key of a household's key ring into the ChaChaPoly key its rows and photos are sealed under
        /// (salt: the household id; the key's id follows the label). Changing it orphans every sealed row.
        public static let householdRowKeyV1 = CryptographicPurpose("fernlet.household.row-key.v1")
        /// **Registered 2026-12-03 (household step 2a).** The HKDF-SHA256 `info` for a key wrap: the X25519
        /// secret between a fresh ephemeral key and one device's agreement key becomes the key that seals a
        /// household key to that device. The derivation half of the pair whose sealing half is
        /// ``FernletCryptoPurpose/AEAD/householdKeyWrapV1``.
        public static let householdKeyWrapV1 = CryptographicPurpose("fernlet.household.key-wrap.v1")
        /// **Registered 2026-12-03 (household step 2b, plan section 18).** The HKDF-SHA256 `info`, followed
        /// by one byte naming the zone and the member id, that turns a household's name key into the
        /// ChaChaPoly key one person's drawer (or their list of blocked people) is sealed under (salt: the
        /// household id). Housemates could derive it and cannot reach the zone. Changing it orphans every
        /// drawer row.
        public static let householdDrawerKeyV1 = CryptographicPurpose("fernlet.household.drawer-key.v1")
        /// **Registered 2026-12-04 (household step 2c, plan section 18).** The HKDF-SHA256 `info`, followed
        /// by one byte naming the code's step, the ephemeral public key and the new device's agreement key,
        /// that turns the X25519 secret between a fresh ephemeral key and the new device into the ChaChaPoly
        /// key the add request and the hand-over of the household's keys are sealed under (salt: the run's
        /// random number). Only the device whose keys the first code carried can open them, so a photo of
        /// a screen gives nothing.
        public static let householdDeviceCodeSealV1 = CryptographicPurpose("fernlet.household.device-code-seal.v1")
        /// **Registered 2026-12-13 (household step 3a).** The HKDF-SHA256 salt of the secret two devices of a
        /// household share for the codes they put on the air when they look for each other nearby: X25519
        /// between their two agreement keys, as presence's pair secret, under a label of its own so that no
        /// code of the one radio is ever a code of the other. ProximityKit derives under its twin,
        /// `FernletFeaturePurposes.householdRadioPairV1`. Changing it, and phones of two builds no longer
        /// find each other.
        public static let householdRadioPairV1 = CryptographicPurpose("fernlet.household.radio.pair.v1")
        /// **Registered 2026-12-13 (household step 3a).** The HKDF-SHA256 salt of the key every frame between two
        /// devices of a household is sealed under (``FernletCryptoPurpose/AEAD/householdRadioFrameV1``): X25519 between
        /// their two agreement keys, as for ``householdRadioPairV1``, under a label of its own, so that what seals is
        /// never what the codes on the air are made with. ProximityKit derives under its twin,
        /// `FernletFeaturePurposes.householdRadioLineV1`.
        public static let householdRadioLineV1 = CryptographicPurpose("fernlet.household.radio.line.v1")
    }

    /// Domains embedded in HMAC messages.
    public nonisolated enum HMAC {
        public static let heartDropDayTagV1 = CryptographicPurpose("fernlet.heartdrop.day.v1")
        public static let presenceEpochTagV1 = CryptographicPurpose("fernlet.presence.epoch.v1")
        /// The recipe radio's friend tag (SEC-L29, 2026-11-15): the presence pair secret over this
        /// label instead of presence's, so the two radios never publish the same token.
        public static let recipeFriendEpochTagV1 = CryptographicPurpose("fernlet.recipe.friend.epoch.v1")
        /// **Registered 2026-12-03 (household step 2a, plan section 2).** The label a household record's
        /// name is computed under: HMAC-SHA256 with the household's name key over this label and the row's
        /// (kind, author, item). Names are stable and say nothing to whoever stores the records.
        public static let householdRecordNameV1 = CryptographicPurpose("fernlet.household.record-name.v1")
        /// **Registered 2026-12-03 (household step 2b, plan section 18).** The label the names of a person's
        /// own zones are computed under: HMAC-SHA256 with the household's name key over this label, one byte
        /// naming the zone (shelf, drawer, blocks), the member id and a generation number, of which 16 bytes
        /// are kept. Every device of the person works out the same names. Frozen before the first zone exists.
        public static let householdZoneNameV1 = CryptographicPurpose("fernlet.household.zone-name.v1")
        /// **Registered 2026-12-03 (household step 2b, plan section 18).** The label a drawer record's name is
        /// computed under: HMAC-SHA256 with the household's name key over this label, one byte naming the
        /// zone, the member id and the row's (kind, item). Its own label, so no drawer record is ever named
        /// like a shelf's.
        public static let householdDrawerRecordNameV1 = CryptographicPurpose("fernlet.household.drawer-record-name.v1")
        /// **Registered 2026-12-13 (household step 3a).** The label of a code on the air: HMAC-SHA256 with the
        /// pair secret (``FernletCryptoPurpose/KeyDerivation/householdRadioPairV1``) over this label, the
        /// quarter of an hour, the household id and the signing key of the device that advertises it, of which
        /// 8 bytes are kept. The places no partner fills are codes under the same label and a secret only this
        /// device can work out.
        public static let householdRadioTagV1 = CryptographicPurpose("fernlet.household.radio.tag.v1")
    }

    /// Additional-authenticated-data domains for symmetric encryption formats.
    public nonisolated enum AEAD {
        public static let sealedBackupV2 = CryptographicPurpose("fernlet.sealed-backup.aad.v2")
        public static let sealedPhotoBackupV3 = CryptographicPurpose("fernlet.sealed-photo.aad.v3")
        public static let proximityTransportV2 = CryptographicPurpose("fernlet.proximity.transport.aead.v2")
        public static let meshGroupKeyWrapV2 = CryptographicPurpose("fernlet.mesh.groupkey.wrap.aead.v2")
        public static let meshGroupPhotoV2 = CryptographicPurpose("fernlet.mesh.group-photo.aead.v2")
        public static let meshEncryptedMetadataV2 = CryptographicPurpose("fernlet.mesh.encrypted-metadata.aead.v2")
        /// **Written since P5 item 1.** Authenticated data for P5's per-recipient content-key
        /// wrap — the sealing half of the pair whose derivation half is
        /// ``FernletCryptoPurpose/KeyDerivation/meshRoutedContentKeyWrapV1``.
        public static let meshRoutedContentKeyWrapV1 = CryptographicPurpose("fernlet.mesh.routed.content-key.wrap.aead.v1")
        /// **Written since P5 item 13.** Authenticated data for a routed item's own content-key
        /// seal (plan §11 — "content encryption is independent of the group key"). Registered
        /// beside the wrap because the two are one review: a wrap purpose with no item purpose
        /// would leave P5 to invent the second spelling alone, which is how copy-paste collisions
        /// enter a registry. Its consumer is `MeshRoutedItemSealer`, which authenticates this
        /// domain together with the mesh, item, origin and routed type token, so a blob cannot be
        /// transplanted between items and its type is authenticated by the same tag as its bytes.
        /// The spelling is unchanged from the reservation: item 13 wrote a registered purpose, it
        /// did not add one.
        public static let meshRoutedItemV1 = CryptographicPurpose("fernlet.mesh.routed.item.aead.v1")
        public static let heartDropSidecarV2 = CryptographicPurpose("fernlet.heartdrop.sidecar.aead.v2")
        public static let pendingNarrativeBufferV2 = CryptographicPurpose("fernlet.pending-narrative-buffer.aead.v2")
        public static let lockContentKeyWrapV2 = CryptographicPurpose("fernlet.lock.content-key-wrap.aead.v2")
        public static let columnDeviceBoundV3 = CryptographicPurpose("fernlet.private-column.device-bound.aead.v3")
        public static let privateFriendPhotoImageV2 = CryptographicPurpose("fernlet.private-media.friend-photo.image.aead.v2")
        public static let privateFriendPhotoThumbnailV2 = CryptographicPurpose("fernlet.private-media.friend-photo.thumbnail.aead.v2")
        public static let privateFriendPhotoIndexV2 = CryptographicPurpose("fernlet.private-media.friend-photo.index.aead.v2")
        /// **Written since the 2026-09-30 session-photo review round.** A session photo's
        /// full-size bytes while it waits in `PendingSessionPhotoStore` — held from capture or
        /// receipt until the person chooses, never on the friend wall until then — sealed under the
        /// device-bound pending media key.
        ///
        /// Its own domain rather than a reuse of ``privateFriendPhotoImageV2``: a pending file moved
        /// into the wall's directory must not open as a wall photo (and a wall file must not open as
        /// a pending one), so a photo can enter the wall only through the wall's own write path. The
        /// three pending spellings diverge from the wall's at `pending-session-photo` vs
        /// `friend-photo`, and from each other at `image` / `thumbnail` / `index`; none is a prefix
        /// of another.
        public static let privatePendingSessionPhotoImageV1 = CryptographicPurpose("fernlet.private-media.pending-session-photo.image.aead.v1")
        /// **Written since the 2026-09-30 session-photo review round.** A held session photo's
        /// thumbnail (the review grid's tile), same corpus and key as
        /// ``privatePendingSessionPhotoImageV1``; separate so a thumbnail cannot stand in for the
        /// full-size photo or vice versa.
        public static let privatePendingSessionPhotoThumbnailV1 = CryptographicPurpose("fernlet.private-media.pending-session-photo.thumbnail.aead.v1")
        /// **Written since the 2026-09-30 session-photo review round.** The pending corpus's sealed
        /// index (`PendingSessionPhotoIndex.sealed`): held photos' sender names, fingerprints and
        /// times, plus the answered tombstones that refuse a re-delivery. The durable truth the
        /// review is rebuilt from after a process kill.
        public static let privatePendingSessionPhotoIndexV1 = CryptographicPurpose("fernlet.private-media.pending-session-photo.index.aead.v1")
        /// **Written since the 2026-12-12 hangout round.** The unanswered "keep as friends" question of a
        /// finished hangout (`PendingFriendOffer.sealed`, beside the pending photos and under their
        /// device-bound key): the people it may still ask about. Its own domain, so the offer can never
        /// open as a photo index or the reverse.
        public static let privatePendingSessionFriendOfferV1 = CryptographicPurpose("fernlet.private-media.pending-session-friend-offer.aead.v1")
        /// **World build only (branch `world-ui`).** The World Home's lifted fog cells, sealed under the
        /// `WorldMapStore` vault's when-unlocked device key (`WorldMapVault`): a coarse record of where
        /// someone has been, kept on this iPhone only. Its own domain, so a fog file can never open as
        /// any other map file, or as anything else sealed in the app.
        public static let worldMapFogV1 = CryptographicPurpose("fernlet.world-map.fog.aead.v1")
        /// **World build only.** The World map's locked-phone buffer: cells lifted while the phone is
        /// locked (a walk with the screen off, Always mode's visits), sealed under the vault's
        /// after-first-unlock buffer key and drained into the fog store on the next unlock. Separate
        /// from ``worldMapFogV1`` so a buffer file moved into the store's name cannot open as the store.
        public static let worldMapPendingV1 = CryptographicPurpose("fernlet.world-map.pending.aead.v1")
        /// **World build only.** One saved walk line (`WorldRouteStore`), sealed under the vault's
        /// when-unlocked store key with its workout id as further authenticated data, so a line can
        /// open only as its own workout's line, never as the fog or another walk.
        public static let worldMapRouteV1 = CryptographicPurpose("fernlet.world-map.route.aead.v1")
        /// **World build only.** Where the person's workout spaces are (`SpacePinStore`), sealed under the
        /// vault's when-unlocked store key: one point per space, keyed by the space's id, never in the
        /// synced settings.
        public static let worldMapPinsV1 = CryptographicPurpose("fernlet.world-map.pins.aead.v1")
        /// **World build only.** "Where you've been" in Private (`PlaceLogStore`): the rolling 30-day
        /// timeline of stops and Places you return to (a visit count, never dates), sealed with the
        /// Private tab's hub key rather than a vault key, so it opens only while Private is open, and a
        /// decoy, which never holds that key, sees none of it.
        public static let worldMapPlacesV1 = CryptographicPurpose("fernlet.world-map.places.aead.v1")
        /// **World build only.** The places log's device side (`PlaceLogStore`): stops captured while
        /// Private is closed, waiting to be folded under the hub key, and the allowed places' points and references that
        /// background visits are matched against, under the vault's after-first-unlock buffer key.
        public static let worldMapPlacesDeviceV1 = CryptographicPurpose("fernlet.world-map.places-device.aead.v1")
        /// **World build only.** Where each solo camera photo was taken (`PhotoPlaceStore`): a point per
        /// photo id, kept only for a photo taken at an everyday place, under the vault's store key.
        public static let worldMapPhotoPlacesV1 = CryptographicPurpose("fernlet.world-map.photo-places.aead.v1")
        /// **World build only (round 7, owner 2026-10-29).** The World passport (`PassportStore`): every
        /// country, continent, ocean, sea, city and terrain class the person has been to, with the date of
        /// the first visit, sealed under the vault's when-unlocked store key like journal text, kept on this
        /// iPhone. Its own domain, so a passport file can never open as the fog or any other map file.
        public static let worldMapPassportV1 = CryptographicPurpose("fernlet.world-map.passport.aead.v1")
        /// **World build only (round 7, spec §5).** The week's new corner (`FogCornerStore`): the week it was
        /// picked for, one fog cell within about 1 km of home and whether it was reached, sealed under the
        /// vault's when-unlocked store key, kept on this iPhone. Its own domain, so a corner file can never
        /// open as the fog, the passport or any other map file.
        public static let worldMapCornerV1 = CryptographicPurpose("fernlet.world-map.corner.aead.v1")
        /// One piece of a file a paired coach handed over: their video of an exercise, or a clip or the document of a copy
        /// (`CoachFileVault`). The coach's id, the kind, the stored file and the piece's number follow it, so a piece
        /// opens only in its own place.
        public static let coachFilePieceV1 = CryptographicPurpose("fernlet.coach-files.piece.aead.v1")
        /// The list of those files. Its own domain, so a piece never opens as the list.
        public static let coachFileIndexV1 = CryptographicPurpose("fernlet.coach-files.index.aead.v1")
        /// **World build only.** A photo taken with the disposable camera on your own
        /// (`SoloCameraPhotoStore`, owner 2026-10-24: kept in the Friends area, ten a day, shown after
        /// the companion sleeps), sealed under the device-bound solo-camera media key. Its own domain,
        /// so a solo photo can never open as a session photo, a wall photo or an own photo.
        public static let privateSoloCameraPhotoImageV1 = CryptographicPurpose("fernlet.private-media.solo-camera-photo.image.aead.v1")
        /// **World build only.** A solo photo's thumbnail, same corpus and key as
        /// ``privateSoloCameraPhotoImageV1``; separate so a thumbnail cannot stand in for the photo.
        public static let privateSoloCameraPhotoThumbnailV1 = CryptographicPurpose("fernlet.private-media.solo-camera-photo.thumbnail.aead.v1")
        /// **World build only.** The solo camera's sealed index (`SoloCameraIndex.sealed`): each photo's
        /// id, when it was taken and when it shows, plus the day's film count.
        public static let privateSoloCameraIndexV1 = CryptographicPurpose("fernlet.private-media.solo-camera-photo.index.aead.v1")
        /// **World build only (road trip mode PR 3, owner-approved 2026-11-10).** A photo on a road trip's roll
        /// (`RoadTripPhotoStore`): one this iPhone took during a trip, or one a friend on the trip handed over at
        /// a catch-up. Sealed under the device-bound solo-camera media key (the same custody: device-only, never
        /// escrowed, excluded from backup) but in its own domain, so a trip photo can never open as a solo,
        /// session, wall or own photo, nor one of those as a trip photo.
        public static let privateRoadTripPhotoImageV1 = CryptographicPurpose("fernlet.private-media.road-trip-photo.image.aead.v1")
        /// **World build only.** A trip photo's thumbnail, same corpus and key as ``privateRoadTripPhotoImageV1``;
        /// separate so a thumbnail cannot stand in for the photo.
        public static let privateRoadTripPhotoThumbnailV1 = CryptographicPurpose("fernlet.private-media.road-trip-photo.thumbnail.aead.v1")
        /// **World build only.** The trip photos' sealed index (`RoadTripPhotoIndex.sealed`): each photo's trip,
        /// who took it, its id on their phone, when it was taken and whether it is hidden from the map.
        public static let privateRoadTripPhotoIndexV1 = CryptographicPurpose("fernlet.private-media.road-trip-photo.index.aead.v1")
        /// **Registered 2026-12-03 (household step 2a, plan section 4).** Authenticated data for a sealed
        /// household row, with the household, the shelf it is written to, the record's name and the key's
        /// id, so a sealed row cannot be moved to another household, shelf, record or key.
        public static let householdRowV1 = CryptographicPurpose("fernlet.household.row.aead.v1")
        /// **Registered 2026-12-03 (household step 2a).** Authenticated data for a household row's sealed
        /// photo, bound like the row. Its own domain, so a photo can never open as a row or the reverse.
        public static let householdPhotoV1 = CryptographicPurpose("fernlet.household.photo.aead.v1")
        /// **Registered 2026-12-03 (household step 2a).** Authenticated data for a household key wrap, with
        /// the key's certificate and the receiving device, so a wrap opens only as that key for that device.
        public static let householdKeyWrapV1 = CryptographicPurpose("fernlet.household.key-wrap.aead.v1")
        /// **Registered 2026-12-03 (household step 2b, plan section 18).** Authenticated data for a sealed
        /// drawer row, with the household, the person, the zone it is written to and the record's name, so a
        /// drawer row put on a shelf opens as nothing, and the other way round.
        public static let householdDrawerRowV1 = CryptographicPurpose("fernlet.household.drawer-row.aead.v1")
        /// **Registered 2026-12-13 (household step 3a).** Authenticated data for one frame between two devices of a
        /// household (`HouseholdCatchUpSealedChannel`), with the household, the signing key of the device that sends it and
        /// that of the one it is for. ProximityKit's envelopes carry both public keys and a payload's token in the
        /// clear; inside this seal nobody who passes frames on between two phones reads them, and a frame opens only
        /// as that device's to this one, never sent back or moved to another pair.
        public static let householdRadioFrameV1 = CryptographicPurpose("fernlet.household.radio.frame.v1")
        public static let mealPhotoV2 = CryptographicPurpose("fernlet.private-media.meal-photo.aead.v2")
        public static let recipePhotoV2 = CryptographicPurpose("fernlet.private-media.recipe-photo.aead.v2")
        public static let progressPhotoV2 = CryptographicPurpose("fernlet.private-media.progress-photo.aead.v2")
        public static let progressPhotoIndexV2 = CryptographicPurpose("fernlet.private-media.progress-photo.index.aead.v2")
    }

    /// Inputs to persisted security digests.
    public nonisolated enum Hash {
        public static let sealedPhotoContentV2 = CryptographicPurpose("fernlet.sealed-photo.content-hash.v2")
        public static let lockVerifierV2 = CryptographicPurpose("fernlet.lock.verifier.v2")
        /// **Written since P3 item 3.** The domain the membership-inventory digest is computed
        /// under (plan §10.5): SHA-256 over this tag followed by the canonical, sorted identities
        /// of every record a ledger holds.
        ///
        /// Its own domain rather than a reuse of
        /// ``FernletCryptoPurpose/Signature/meshInventoryDigestV1``: the signature domain tags the
        /// bytes a peer signs, this one tags the bytes that are hashed INTO those. Sharing one
        /// spelling would let a signed digest message and a raw digest input be the same bytes,
        /// which is precisely the confusion the registry exists to deny. The `.hash.` infix also
        /// keeps neither spelling a prefix of the other.
        public static let meshInventoryDigestV1 = CryptographicPurpose("fernlet.mesh.inventory-digest.hash.v1")
        /// **Written since P5 item 2.** The domain a routed ITEM's content hash is computed under
        /// (plan §11): SHA-256 over this tag, length-prefixed, followed by the complete sealed
        /// blob. It is what `MeshRoutedManifest.contentHash` measures and what a reassembled item
        /// is finally checked against.
        ///
        /// Not the neighbouring spelling twice over. It is not
        /// ``FernletCryptoPurpose/KeyDerivation/meshRoutedContentKeyWrapV1``
        /// (`fernlet.mesh.routed.content-key.v1`), which sits one character away — `routed.content-`
        /// then `key` vs `hash` — and is a KDF input rather than a digest tag; the `.hash.` infix
        /// is what keeps them apart. And it is not ``meshRoutedChunkV1`` below: untagged, a
        /// one-chunk item's item hash and its chunk hash would be the SAME 32 bytes, so a chunk
        /// hash could be replayed as a content hash.
        public static let meshRoutedContentV1 = CryptographicPurpose("fernlet.mesh.routed-content.hash.v1")
        /// **Written since P5 item 2.** The domain ONE chunk's payload hash is computed under
        /// (plan §11): SHA-256 over this tag, length-prefixed, followed by that chunk's slice. It
        /// is the field a chunk's origin signature binds the payload through, since the payload is
        /// excluded from the signed transcript.
        ///
        /// Its own domain rather than a reuse of ``meshRoutedContentV1``: for a one-chunk item the
        /// two digests would otherwise cover identical bytes and be interchangeable. Distinct from
        /// the signature spelling ``FernletCryptoPurpose/Signature/meshRoutedChunkV1``
        /// (`fernlet.mesh.routed-chunk.v1`) by the `.hash.` infix, so neither prefixes the other.
        public static let meshRoutedChunkV1 = CryptographicPurpose("fernlet.mesh.routed-chunk.hash.v1")
        /// **Written since P5 item 2.** The domain a chunk's DERIVED replay-window id is computed
        /// under (plan §11, item 12's dedup key): SHA-256 over this tag, length-prefixed, then the
        /// item id and the chunk index, of which the first 16 bytes are read as a `UUID`.
        ///
        /// Its own domain rather than a reuse of ``meshRoutedChunkV1``: that one hashes payload
        /// BYTES and this one hashes an `(item, index)` pair, so a shared spelling would let a
        /// crafted payload collide with an id. `routed-chunk-id.hash` diverges from
        /// `routed-chunk.hash` at `-` vs `.`, so neither is a prefix of the other.
        public static let meshRoutedChunkIDV1 = CryptographicPurpose("fernlet.mesh.routed-chunk-id.hash.v1")
        /// **Written since P5 item 3.** The domain a custody receipt's DERIVED id is computed
        /// under (plan §11, item 12's dedup key): SHA-256 over this tag, length-prefixed, then the
        /// item id, the origin and the custodian, of which the first 16 bytes are read as a `UUID`.
        ///
        /// `custodiedAt` is deliberately not an input: a re-mint of the same claim is the same
        /// claim, and CryptoKit's Ed25519 signing is hedged, so the id is what stays stable across
        /// two mints of one receipt. Its own domain rather than a reuse of
        /// ``FernletCryptoPurpose/Signature/meshCustodyReceiptV1``: that one tags the bytes that are
        /// SIGNED and this one the bytes that are hashed, and the `-id.hash` infix keeps neither a
        /// prefix of the other.
        public static let meshCustodyReceiptIDV1 = CryptographicPurpose("fernlet.mesh.custody-receipt-id.hash.v1")
        /// **Written since P5 item 4.** The domain a RECIPIENT receipt's DERIVED id is computed
        /// under (plan §11, item 12's dedup key): SHA-256 over this tag, length-prefixed, then the
        /// item id, the origin and the recipient, of which the first 16 bytes are read as a `UUID`.
        ///
        /// `receivedAt` is deliberately not an input: a re-mint of the same claim is the same claim,
        /// and CryptoKit's Ed25519 signing is hedged, so the id is what stays stable across two
        /// mints of one receipt. There is one id per `(recipient, item)`, which is the wire-level
        /// statement that a recipient receipt is whole-item and never per chunk. Its own domain
        /// rather than a reuse of ``FernletCryptoPurpose/Signature/meshRecipientReceiptV1``: that
        /// one tags the bytes that are SIGNED and this one the bytes that are hashed, and the
        /// `-id.hash` infix keeps neither a prefix of the other. Distinct from
        /// ``meshCustodyReceiptIDV1`` so the two receipt families cannot collide on one id.
        public static let meshRecipientReceiptIDV1 = CryptographicPurpose("fernlet.mesh.recipient-receipt-id.hash.v1")
        public static let recoveryContentKeyV1 = CryptographicPurpose("fernlet.lock.recovery.contentkey.v1")
        /// **Written since 2026-09-24 (tracker §3.5).** The domain a store ban's evidence records a
        /// REPORTER under: SHA-256 over this tag, then the ban record's own 32-byte random salt, then
        /// the reporter's signing key (`ModerationBanStore.reporterTagger(salt:)`). The tag lets a ban
        /// recognize the same reporter's later withdrawal while the keychain row — which outlives
        /// "Delete everything" by design — never holds another person's key; the per-record salt keeps
        /// two records' tags unlinkable. Its own domain rather than a reuse of
        /// ``FernletCryptoPurpose/Signature/moderationReportV2``: that one tags bytes a reporter SIGNS,
        /// this one bytes that are hashed, and the spellings share no prefix.
        public static let moderationBanReporterTagV1 = CryptographicPurpose("fernlet.moderation.ban-evidence.reporter-tag.hash.v1")
        /// **Registered 2026-09-30, written by the period backup v2 (period-data design §9.10).** The
        /// domain a Sealed backup set's WRITER tag is computed under: SHA-256 over this tag followed
        /// by the install's `DeviceBindingID`, of which the first 16 bytes (hex) name the install that
        /// wrote a period backup set. It rides inside the escrow-sealed head chunk, so it adds no
        /// plaintext field to CloudKit; the export's compare-and-swap reads it to refuse overwriting
        /// another iPhone's set without the user choosing to.
        ///
        /// Registered with ``FernletCryptoPurpose/KeyDerivation/cycleRecordV1`` in one review so the
        /// registry's pinned size moves once (76 → 78). Its own domain rather than a reuse of the
        /// backup's AEAD domain (`fernlet.sealed-backup.aad.v2`): that one tags bytes a seal
        /// authenticates, this one bytes that are hashed. Neither spelling prefixes the other.
        public static let sealedBackupWriterTagV1 = CryptographicPurpose("fernlet.sealed-backup.writer-tag.v1")
        /// **Registered 2026-12-03 (household step 2a).** A household's id: SHA-256 over this label, the
        /// founder's signing key and member id, and the founding statement's stamp and whole body (which
        /// carries a random nonce), of which 16 bytes are kept. A household has exactly one founding
        /// statement, and anyone can check who founded it from its id alone. Under an inner tag, also a
        /// person's member id: 16 bytes of the digest of the signing key of the first phone they joined with
        /// (tag `0x02`); and (tag `0x03`, step 2c) the item id of a device's own row, 16 bytes of the digest
        /// of that device's signing key, which only that device can write under; and (tag `0x05`, step 3d) the item
        /// id of a thing in the home gym, 16 bytes of the digest of its token. Tag `0x04` is for a basic's (step 3c).
        public static let householdIDV1 = CryptographicPurpose("fernlet.household.id.hash.v1")
        /// **Registered 2026-12-03 (household step 2a).** A roster statement's id: SHA-256 over this label,
        /// the signer's key and the statement, of which 16 bytes are kept. An id is therefore one statement
        /// and no other, which is what lets a `left` or `takenOut` name the statements it still honours.
        public static let householdStatementIDV1 = CryptographicPurpose("fernlet.household.statement-id.hash.v1")
        /// **Registered 2026-12-03 (household step 2a).** The digest of a household row or photo as held:
        /// what a phone compares to tell whether a shelf already has the bytes it would upload.
        public static let householdRowDigestV1 = CryptographicPurpose("fernlet.household.row-digest.hash.v1")
        /// **Registered 2026-12-03 (household step 2a, plan section 5).** Which member keeps a row whose
        /// shelf is gone: SHA-256 over this label, the record's name and the id of each member who is in
        /// and whose own shelf is not gone; the lowest wins, so every phone picks the same keeper without
        /// asking.
        public static let householdKeeperV1 = CryptographicPurpose("fernlet.household.keeper.hash.v1")
        /// **Registered 2026-12-03 (household step 2a).** A commitment to a household key's secret, carried
        /// in its certificate; under a second inner tag the item id of a wrap row; and under a third the
        /// digest of the ids of every `added` that has ended, which a certificate carries so that a key
        /// stops sealing new rows once anyone else goes.
        public static let householdKeyCommitmentV1 = CryptographicPurpose("fernlet.household.key-commitment.hash.v1")
        /// **Registered 2026-12-04 (household step 2c, plan section 18).** Under inner tag `0x01`, the new
        /// device's account as code 1 carries it: SHA-256 over this label, the run's random number, the record
        /// id Apple made for the person in this app and the new device's two public keys, so two devices learn
        /// they are on one Apple Account without either code carrying the id, and a photo of code 1 lets no
        /// other keys pass. Under inner tag `0x03`, the account of the device that is in as code 2 carries it:
        /// the number, that device's own record id and the new device's signing key, so code 1's digest
        /// handed back proves nothing. Under inner tag `0x02`, the digest of a whole code that its numbered
        /// pieces carry, so a moving code is put back together only from pieces of one code.
        public static let householdDeviceCodeV1 = CryptographicPurpose("fernlet.household.device-code.hash.v1")
        /// **Registered 2026-12-11 (household step 2d, plan section 18, "What goes up, and when").** What a
        /// shared recipe is recognised by, one inner tag a use: `0x02` the full digest versions compare, `0x03` the
        /// drawer item of an answer about a recipe, `0x04` the id of a copy made when the person goes out, `0x05` the
        /// id a recipe comes back under when its own was deleted, `0x06` the id of a food such a copy brings, `0x07` what
        /// a version keeps of its original's numbers, `0x08` the digest of one part of a recipe (its name, its steps, one
        /// food), `0x09` which change of the person's is asked about. `0x01` was never shipped. The digests keep 8 bytes,
        /// the ids 16. Those of parts travel inside rows: changing the label makes every device take its book for changed.
        public static let householdRecipeV1 = CryptographicPurpose("fernlet.household.recipe.hash.v1")
        /// **Registered 2026-12-13 (household step 3a).** How two phones that meet say which today rows they
        /// hold without sending them. Under inner tag `0x01` the name of the place a row takes, 16 bytes of the
        /// digest of the household, the kind, whose thing it is, which one, and who wrote it. Under inner tag `0x02`
        /// the mark of one very row, 8 bytes of the digest of its signed bytes, which tells two rows of one rank and stamp apart.
        public static let householdTodayKeyV1 = CryptographicPurpose("fernlet.household.today-key.hash.v1")
        /// **Registered 2026-12-14 (household step 3b).** The two ids the shared table is kept by, 16 bytes each. Under
        /// inner tag `0x01` a dish: the cook's member id and the id of the cook's meal, a random one no housemate ever sees,
        /// so the cook's devices find the dish of a meal and nobody finds the meal of a dish. Under inner tag `0x02` what one
        /// device of a person said about a dish, in that person's own drawer: the cook, the dish and the device's signing key.
        public static let householdDishIDV1 = CryptographicPurpose("fernlet.household.dish-id.hash.v1")
    }
}
