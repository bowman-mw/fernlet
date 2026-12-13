import Foundation
import FernletCrypto
import FernletDomainModel
import FernletConnections
import FernletSocial
import Testing
@testable import ProximityKit

/// Grep-wall for purpose separation at the raw CryptoKit boundary. It deliberately scans source,
/// rather than testing a few hand-picked code paths, so a newly-added primitive call cannot rely on
/// a reviewer remembering this policy.
///
/// The roots, the primitive markers and the context window live in ``CryptographicWallScan``, shared
/// with ``CryptographicEscapeHatchCensusTests`` so the pinned escape-hatch count cannot describe a
/// different set of bytes than the wall enforces over. Both read every shipping root of this
/// repository (``CryptographicWallScan/sourceFiles()``); ProximityKit is a package dependency, and its
/// own package suite, `ProximitySourceWallTests`, holds its raw calls to the same markers and window
/// (ProximityKit plan step A1.1.16).
struct CryptographicPurposeBoundaryTests {

    /// The fewest primitive-call lines the wall may read in Fernlet's code: about four fifths of the
    /// 22, in eleven files, MEASURED at ProximityKit plan step A1.1.18 (2026-10-14), so a marker list or a
    /// walk that stops seeing the calls fails rather than reading as clean. It does not move for an added
    /// call; a removal lowers it only with the removal argued.
    static let primitiveCallFloor = 18

    /// Every line of Fernlet's code that opens a raw primitive call names a purpose within the window
    /// around it, over every shipping root, and at least
    /// ``primitiveCallFloor`` such lines are read; the matcher is held to its samples first
    /// (``expectThePurposeMatcherTripsOnPlantedCalls()``).
    @Test func rawCryptographicCallsNameAPurpose() throws {
        expectThePurposeMatcherTripsOnPlantedCalls()
        var callLines = 0
        for sourceURL in try CryptographicWallScan.sourceFiles() {
            let lines = try String(contentsOf: sourceURL, encoding: .utf8)
                .components(separatedBy: .newlines)
            let path = CryptographicWallScan.repoRelativePath(sourceURL)
            for index in lines.indices where CryptographicWallScan.isPrimitiveCall(lines[index]) {
                callLines += 1
                let context = CryptographicWallScan.context(around: index, in: lines)
                #expect(
                    hasPurpose(context),
                    "Raw crypto call without a purpose at \(path):\(index + 1)"
                )
            }
        }
        #expect(callLines >= Self.primitiveCallFloor, """
            the purpose wall read only \(callLines) primitive-call lines in Fernlet's code (floor \
            \(Self.primitiveCallFloor)): the marker list or the walk is broken
            """)
    }

    /// The purpose matcher trips on a planted call and passes its near-misses: a call with no purpose
    /// word in reach is reported, and one whose `purpose:` argument sits below it is not; the window
    /// reaches six lines below a call but not seven, and three above it but not four; and every marker
    /// opens a call by itself: a bare call of each, holding that marker and no other, is reported, and the
    /// samples are the marker list exactly, so a marker the list loses, or one it gains without a sample,
    /// fails here.
    private func expectThePurposeMatcherTripsOnPlantedCalls() {
        let call = "let s = try key.signature(for: bytes)"
        let filler = { (count: Int) in Array(repeating: "let a = 1", count: count) }
        #expect(purposeNamed(in: [call]) == [false], "a raw call with no purpose word in reach must be reported")
        #expect(purposeNamed(in: ["let s = try identity.sign(", "    key.signature(for: bytes),", "    purpose: label)"]) == [true],
                "a call whose `purpose:` argument sits below it names a purpose")
        #expect(purposeNamed(in: [call] + filler(5) + ["let p = purpose"]) == [true], "the window reaches six lines below a call")
        #expect(purposeNamed(in: [call] + filler(6) + ["let p = purpose"]) == [false], "the window does not reach seven below")
        #expect(purposeNamed(in: ["let p = purpose"] + filler(2) + [call]) == [true], "the window reaches three lines above a call")
        #expect(purposeNamed(in: ["let p = purpose"] + filler(3) + [call]) == [false], "the window does not reach four above")
        let samples: [(marker: String, line: String)] = [
            (marker: "signature(for:", line: "let s = try k.signature(for: d)"),
            (marker: "isValidSignature(", line: "let ok = p.isValidSignature(s, for: d)"),
            (marker: "hkdfDerivedSymmetricKey",
             line: "let k = s.hkdfDerivedSymmetricKey(using: SHA256.self, salt: x, sharedInfo: y, outputByteCount: 32)"),
            (marker: "HKDF<", line: "let k = HKDF<SHA256>.deriveKey(inputKeyMaterial: m, salt: x, info: y, outputByteCount: 32)"),
            (marker: "HMAC<", line: "let c = HMAC<SHA256>.authenticationCode(for: d, using: k)"),
            (marker: "ChaChaPoly.seal", line: "let b = try ChaChaPoly.seal(m, using: k)"),
            (marker: "ChaChaPoly.open", line: "let m = try ChaChaPoly.open(b, using: k)"),
            (marker: "AES.GCM.seal", line: "let b = try AES.GCM.seal(m, using: k)"),
            (marker: "AES.GCM.open", line: "let m = try AES.GCM.open(b, using: k)")
        ]
        let markers = CryptographicWallScan.primitiveMarkers
        #expect(samples.count == markers.count && samples.map(\.marker).sorted() == markers.sorted(),
                "the bare samples name \(samples.map(\.marker)), not the marker list \(markers)")
        // R2: bounded by the fixed list.
        for sample in samples {
            let held = markers.filter(sample.line.contains)
            #expect(held == [sample.marker], "`\(sample.line)` holds \(held), not its marker alone")
            #expect(purposeNamed(in: [sample.line]) == [false], "a bare `\(sample.marker)` call must be reported")
        }
    }

    /// For each line of `lines` that opens a primitive call, whether its window names a purpose: the
    /// wall's own reading, over a sample.
    private func purposeNamed(in lines: [String]) -> [Bool] {
        lines.indices.filter { CryptographicWallScan.isPrimitiveCall(lines[$0]) }
            .map { hasPurpose(CryptographicWallScan.context(around: $0, in: lines)) }
    }

    // MARK: - Declared framing vs. the real transcript builders

    /// The grep-wall above proves a purpose is NAMED wherever a primitive is called. This proves the
    /// named purpose actually MATCHES the bytes its serializer produces — the pairing that broke in
    /// 91c3956, where `CanonicalByteWriter` writes the domain as a length-prefixed FIELD but the
    /// registry declared a raw prefix. Every canonical signature then threw `.invalidKeyData` at the
    /// signing boundary and every canonical verify returned false, which reached the suite as ~200
    /// unexplained failures rather than one named cause.
    ///
    /// The envelope and the moderation row are two independent `canonicalBytes(for:)` overloads (the
    /// row's FernletSocial's since ProximityKit plan step A0.5.7, over the same public writer); the
    /// remaining `fernlet.canonical.*` types share that same writer and their own round-trip suites.
    @MainActor
    @Test func canonicalSerializerTranscriptsMatchTheirDeclaredFraming() {
        let envelopePurpose = FernletCryptoPurpose.Signature.identityEnvelopeV2
        let envelope = ProximityIdentityEnvelope(
            schemaVersion: ProximityIdentityEnvelope.currentSchemaVersion,
            envelopeID: UUID(),
            senderSigningPublicKey: Data(repeating: 1, count: 32),
            senderKeyAgreementPublicKey: Data(repeating: 2, count: 32),
            senderDisplayName: "Framing Probe",
            recipientFingerprint: nil,
            payloadType: .inspectorEcho,
            payloadEncryption: .none,
            payloadSummary: PayloadSummary(title: "Framing Probe"),
            payload: Data("probe".utf8),
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            expiresAt: nil,
            signature: Data()
        )
        #expect(
            envelopePurpose.signingBytes(canonicalBytes(for: envelope)) != nil,
            "canonicalBytes(for: envelope) must satisfy identityEnvelopeV2's declared framing"
        )

        let reportPurpose = FernletCryptoPurpose.Signature.moderationReportV2
        let entry = ModerationLedgerEntry(
            id: "framing-probe",
            kind: .report,
            reporterSigningPublicKey: Data(repeating: 3, count: 32),
            subjectSigningPublicKey: Data(repeating: 4, count: 32),
            itemID: UUID(),
            contentHash: Data(repeating: 5, count: 32),
            reasonToken: "other",
            reporterSeq: 1,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        #expect(
            reportPurpose.signingBytes(canonicalBytes(for: entry)) != nil,
            "canonicalBytes(for: entry) must satisfy moderationReportV2's declared framing"
        )

        // The QUIC mesh channel introduction (network migration P2, plan §7.2). Registered as
        // `.lengthPrefixed` before anything signed under it; this is the serializer arriving and
        // being held to that declaration in the same change, which is the pairing 91c3956 broke.
        let introductionPurpose = FernletCryptoPurpose.Signature.meshChannelIntroductionV1
        let transcript = MeshChannelIntroductionTranscript(
            protocolVersion: MeshChannelIntroductionFormat.protocolVersion,
            meshID: UUID(),
            epochRef: "7",
            initiatorSigningPublicKey: Data(repeating: 6, count: 32),
            responderSigningPublicKey: Data(repeating: 7, count: 32),
            initiatorNonce: Data(repeating: 8, count: 16),
            responderNonce: Data(repeating: 9, count: 16),
            channelBindingHash: Data(repeating: 10, count: 32)
        )
        #expect(
            introductionPurpose.signingBytes(canonicalBytes(for: transcript)) != nil,
            "canonicalBytes(for: transcript) must satisfy meshChannelIntroductionV1's declared framing"
        )

        // The membership events (network migration P3 item 3, plan §8.3). Four purposes, four
        // serializers, registered and held to their declaration in the SAME change — the pairing
        // 91c3956 broke. Each record's own signature is excluded from its bytes, so the fixtures
        // below carry a placeholder one.
        assertMembershipFramingHolds()

        // The routed-content manifest (network migration P5 item 1, plan §11). Registered
        // `.lengthPrefixed` in P0 before anything signed under it; this is the serializer arriving
        // and being held to that declaration in the same change — the 91c3956 pairing.
        assertRoutedFramingHolds()

        // The routed CHUNK (network migration P5 item 2, plan §11). Its purpose, its serializer,
        // its golden and this case land in the same change — the 91c3956 pairing again.
        assertRoutedChunkFramingHolds()
        assertCustodyReceiptFramingHolds()
        assertRecipientReceiptFramingHolds()
        assertRoutedInventoryFramingHolds()

        // The routed DRAIN ANSWER (network migration P5 item 6, plan §11, §10.3). Its purpose, its
        // serializer, its golden and this case land in the same change — the 91c3956 pairing again.
        assertRoutedDrainAnswerFramingHolds()

        // The KEY ADVERTISEMENT (network migration P6 item 1). Its purpose, its serializer, its
        // golden and this case land in the same change — the 91c3956 pairing again.
        assertKeyAgreementFramingHolds()

        // Still POSITIONAL, not a substring search: a length-prefixed purpose rejects its own raw
        // spelling. Accepting that would let a transcript carry the domain in an attacker-chosen
        // field and still reach the identity key.
        #expect(envelopePurpose.signingBytes(envelopePurpose.data) == nil)
        #expect(reportPurpose.signingBytes(reportPurpose.data) == nil)
        #expect(introductionPurpose.signingBytes(introductionPurpose.data) == nil)
    }

    /// The seven membership-event transcripts against their declared `.lengthPrefixed` framing, and
    /// against each OTHER's — a departure that satisfied the termination purpose would mean a
    /// member removing itself and a member ending the mesh for everyone shared a signature.
    ///
    /// Split out of ``canonicalSerializerTranscriptsMatchTheirDeclaredFraming()`` so neither
    /// function grows past the 60-line rule; both halves run in the same test.
    private func assertMembershipFramingHolds() {
        let departure = canonicalBytes(for: MeshMembershipEventFixtures.departure())
        let removal = canonicalBytes(for: MeshMembershipEventFixtures.removal())
        let termination = canonicalBytes(for: MeshMembershipEventFixtures.termination())
        let inventory = canonicalBytes(for: MeshMembershipEventFixtures.inventoryPayload())
        let epochHeads = canonicalBytes(for: MeshMembershipEventFixtures.epochHeadsPayload())
        let proposal = canonicalBytes(for: MeshMembershipEventFixtures.removalProposal())
        let vote = canonicalBytes(for: MeshMembershipEventFixtures.removalVote())

        let departurePurpose = FernletCryptoPurpose.Signature.meshMemberDepartureV1
        let removalPurpose = FernletCryptoPurpose.Signature.meshMemberRemovalV1
        let terminationPurpose = FernletCryptoPurpose.Signature.meshTerminatedV1
        let inventoryPurpose = FernletCryptoPurpose.Signature.meshInventoryDigestV1
        let epochHeadsPurpose = FernletCryptoPurpose.Signature.meshEpochHeadsV1
        let proposalPurpose = FernletCryptoPurpose.Signature.meshRemovalProposalV1
        let votePurpose = FernletCryptoPurpose.Signature.meshRemovalVoteV1

        #expect(departurePurpose.signingBytes(departure) != nil)
        #expect(removalPurpose.signingBytes(removal) != nil)
        #expect(terminationPurpose.signingBytes(termination) != nil)
        #expect(inventoryPurpose.signingBytes(inventory) != nil)
        #expect(epochHeadsPurpose.signingBytes(epochHeads) != nil)
        #expect(proposalPurpose.signingBytes(proposal) != nil)
        #expect(votePurpose.signingBytes(vote) != nil)

        #expect(departurePurpose.signingBytes(termination) == nil)
        #expect(terminationPurpose.signingBytes(departure) == nil)
        #expect(removalPurpose.signingBytes(inventory) == nil)
        #expect(inventoryPurpose.signingBytes(removal) == nil)
        // The pair P4 item 3 adds: the digest and the head set travel the same reconnect, so a
        // signature that satisfied both domains would let a peer's "what I hold" be replayed as
        // "what epoch I am on" — which is the input to the counter a merge mints at.
        #expect(inventoryPurpose.signingBytes(epochHeads) == nil)
        #expect(epochHeadsPurpose.signingBytes(inventory) == nil)
        // The pair P4 item 5 adds: a proposal and a vote are the same field shape with the author
        // in the same position, so ONLY the domain keeps them apart — and neither may satisfy the
        // completed removal's domain, or one live vote could be replayed as a finished quorum.
        #expect(proposalPurpose.signingBytes(vote) == nil)
        #expect(votePurpose.signingBytes(proposal) == nil)
        #expect(removalPurpose.signingBytes(vote) == nil)
        #expect(votePurpose.signingBytes(removal) == nil)

        #expect(departurePurpose.signingBytes(departurePurpose.data) == nil)
        #expect(inventoryPurpose.signingBytes(inventoryPurpose.data) == nil)
        #expect(epochHeadsPurpose.signingBytes(epochHeadsPurpose.data) == nil)
    }

    /// The routed manifest against its declared `.lengthPrefixed` framing and against the
    /// membership frames it travels beside: a manifest that satisfied the inventory digest's
    /// purpose would let "what I am sending" be replayed as "what I hold", and one that satisfied
    /// the departure's would let content stand in for a member leaving.
    private func assertRoutedFramingHolds() {
        let manifestPurpose = FernletCryptoPurpose.Signature.meshRoutedManifestV1
        let inventoryPurpose = FernletCryptoPurpose.Signature.meshInventoryDigestV1
        let epochHeadsPurpose = FernletCryptoPurpose.Signature.meshEpochHeadsV1
        let departurePurpose = FernletCryptoPurpose.Signature.meshMemberDepartureV1
        let manifest = canonicalBytes(for: MeshRoutedManifestFixtures.manifest())
        let inventory = canonicalBytes(for: MeshMembershipEventFixtures.inventoryPayload())
        let epochHeads = canonicalBytes(for: MeshMembershipEventFixtures.epochHeadsPayload())
        let departure = canonicalBytes(for: MeshMembershipEventFixtures.departure())
        #expect(manifestPurpose.signingBytes(manifest) != nil)                 // declared == emitted
        #expect(inventoryPurpose.signingBytes(manifest) == nil)                // cross-domain, both ways
        #expect(manifestPurpose.signingBytes(inventory) == nil)
        #expect(epochHeadsPurpose.signingBytes(manifest) == nil)
        #expect(manifestPurpose.signingBytes(epochHeads) == nil)
        #expect(departurePurpose.signingBytes(manifest) == nil)
        #expect(manifestPurpose.signingBytes(departure) == nil)
        #expect(manifestPurpose.signingBytes(manifestPurpose.data) == nil)     // positional: rejects its own raw spelling
    }

    /// The routed chunk against its declared `.lengthPrefixed` framing and against the manifest it
    /// travels beside for every routed item: a chunk that satisfied the manifest's purpose would
    /// let "these bytes are part of it" be replayed as "this is who the item is for and who can
    /// open it", which is a destination set and a key-wrap list swapped under an authentic-looking
    /// transfer. The fixture is the same one the golden pins, so the framing case and the golden
    /// cannot drift apart.
    private func assertRoutedChunkFramingHolds() {
        let chunkPurpose = FernletCryptoPurpose.Signature.meshRoutedChunkV1
        let manifestPurpose = FernletCryptoPurpose.Signature.meshRoutedManifestV1
        let inventoryPurpose = FernletCryptoPurpose.Signature.meshInventoryDigestV1
        let chunk = canonicalBytes(for: MeshChunkFixtures.chunk())
        let manifest = canonicalBytes(for: MeshRoutedManifestFixtures.manifest())
        #expect(chunkPurpose.signingBytes(chunk) != nil)                 // declared == emitted
        #expect(manifestPurpose.signingBytes(chunk) == nil)              // cross-domain, both ways
        #expect(chunkPurpose.signingBytes(manifest) == nil)
        #expect(inventoryPurpose.signingBytes(chunk) == nil)             // and against the digest
        #expect(chunkPurpose.signingBytes(chunkPurpose.data) == nil)     // positional: its own raw spelling
    }

    /// The custody receipt against its declared `.lengthPrefixed` framing, and against BOTH routed
    /// domains — the receipt travels the same transfer as the manifest and the chunk it is about, so
    /// a signature satisfying two of the three would let "I am holding it" stand in for "this is who
    /// it is for" or "these bytes are part of it", under the wrong key.
    ///
    /// Split out of ``canonicalSerializerTranscriptsMatchTheirDeclaredFraming()`` so neither function
    /// grows past the 60-line rule; both halves run in the same test. Purposes are declared
    /// function-local because sibling helpers cannot see each other's `let`s.
    private func assertCustodyReceiptFramingHolds() {
        let receiptPurpose = FernletCryptoPurpose.Signature.meshCustodyReceiptV1
        let manifestPurpose = FernletCryptoPurpose.Signature.meshRoutedManifestV1
        let chunkPurpose = FernletCryptoPurpose.Signature.meshRoutedChunkV1
        let receipt = canonicalBytes(for: MeshCustodyReceiptFixtures.receipt())
        let manifest = canonicalBytes(for: MeshRoutedManifestFixtures.manifest())
        let chunk = canonicalBytes(for: MeshChunkFixtures.chunk())
        #expect(receiptPurpose.signingBytes(receipt) != nil)          // declared == emitted
        #expect(manifestPurpose.signingBytes(receipt) == nil)         // cross-domain, both ways
        #expect(receiptPurpose.signingBytes(manifest) == nil)
        #expect(chunkPurpose.signingBytes(receipt) == nil)
        #expect(receiptPurpose.signingBytes(chunk) == nil)
        #expect(receiptPurpose.signingBytes(receiptPurpose.data) == nil)  // positional self-rejection
    }

    /// The recipient receipt against its declared `.lengthPrefixed` framing, and against the custody
    /// receipt's domain and BOTH routed domains — the two receipts are the same shape with two signer
    /// roles, so a signature satisfying both would let "it reached me" be replayed as "I am holding
    /// it", under the wrong key.
    ///
    /// Split out of ``canonicalSerializerTranscriptsMatchTheirDeclaredFraming()`` so neither function
    /// grows past the 60-line rule; both halves run in the same test. Purposes are declared
    /// function-local because sibling helpers cannot see each other's `let`s.
    private func assertRecipientReceiptFramingHolds() {
        let recipientPurpose = FernletCryptoPurpose.Signature.meshRecipientReceiptV1
        let custodyPurpose = FernletCryptoPurpose.Signature.meshCustodyReceiptV1
        let manifestPurpose = FernletCryptoPurpose.Signature.meshRoutedManifestV1
        let chunkPurpose = FernletCryptoPurpose.Signature.meshRoutedChunkV1
        let recipient = canonicalBytes(for: MeshRecipientReceiptFixtures.receipt())
        let custody = canonicalBytes(for: MeshCustodyReceiptFixtures.receipt())
        let manifest = canonicalBytes(for: MeshRoutedManifestFixtures.manifest())
        let chunk = canonicalBytes(for: MeshChunkFixtures.chunk())
        #expect(recipientPurpose.signingBytes(recipient) != nil)   // declared == emitted
        #expect(custodyPurpose.signingBytes(recipient) == nil)     // cross-domain, both ways
        #expect(recipientPurpose.signingBytes(custody) == nil)
        #expect(manifestPurpose.signingBytes(recipient) == nil)
        #expect(recipientPurpose.signingBytes(manifest) == nil)
        #expect(chunkPurpose.signingBytes(recipient) == nil)
        #expect(recipientPurpose.signingBytes(chunk) == nil)
        #expect(recipientPurpose.signingBytes(recipientPurpose.data) == nil)  // positional
    }

    /// The routed inventory digest against its declared `.lengthPrefixed` framing, and against the
    /// MEMBERSHIP inventory digest's domain and the three other routed domains — the two digests
    /// summarise different things under one English word, so a signature satisfying both would let
    /// "what records I hold" be replayed as "what content I am carrying, and for whom".
    ///
    /// Split out of ``canonicalSerializerTranscriptsMatchTheirDeclaredFraming()`` so neither function
    /// grows past the 60-line rule; both halves run in the same test. Purposes are declared
    /// function-local because sibling helpers cannot see each other's `let`s.
    private func assertRoutedInventoryFramingHolds() {
        let routedPurpose = FernletCryptoPurpose.Signature.meshRoutedInventoryDigestV1
        let membershipPurpose = FernletCryptoPurpose.Signature.meshInventoryDigestV1
        let recipientPurpose = FernletCryptoPurpose.Signature.meshRecipientReceiptV1
        let custodyPurpose = FernletCryptoPurpose.Signature.meshCustodyReceiptV1
        let manifestPurpose = FernletCryptoPurpose.Signature.meshRoutedManifestV1
        let chunkPurpose = FernletCryptoPurpose.Signature.meshRoutedChunkV1
        let routed = canonicalBytes(for: MeshRoutedInventoryFixtures.payload())
        let membership = canonicalBytes(for: MeshMembershipEventFixtures.inventoryPayload())
        let recipient = canonicalBytes(for: MeshRecipientReceiptFixtures.receipt())
        let custody = canonicalBytes(for: MeshCustodyReceiptFixtures.receipt())
        let manifest = canonicalBytes(for: MeshRoutedManifestFixtures.manifest())
        let chunk = canonicalBytes(for: MeshChunkFixtures.chunk())
        #expect(routedPurpose.signingBytes(routed) != nil)      // declared == emitted
        #expect(membershipPurpose.signingBytes(routed) == nil)  // the collision, both ways
        #expect(routedPurpose.signingBytes(membership) == nil)
        #expect(recipientPurpose.signingBytes(routed) == nil)
        #expect(routedPurpose.signingBytes(recipient) == nil)
        #expect(custodyPurpose.signingBytes(routed) == nil)
        #expect(routedPurpose.signingBytes(custody) == nil)
        #expect(manifestPurpose.signingBytes(routed) == nil)
        #expect(routedPurpose.signingBytes(manifest) == nil)
        #expect(chunkPurpose.signingBytes(routed) == nil)
        #expect(routedPurpose.signingBytes(chunk) == nil)
        #expect(routedPurpose.signingBytes(routedPurpose.data) == nil)  // positional
    }

    /// The drain answer against its declared `.lengthPrefixed` framing, and against BOTH digest
    /// domains — the routed inventory's (what a disk holds) and the membership inventory's (what a
    /// ledger holds). A signature satisfying the answer's domain and either digest's would let "we
    /// are in sync" be replayed as a statement of holdings, and — the direction that matters — let a
    /// stale quiescence bit close a merge window that should still be open.
    ///
    /// Split out of ``canonicalSerializerTranscriptsMatchTheirDeclaredFraming()`` so neither function
    /// grows past the 60-line rule; both halves run in the same test.
    private func assertRoutedDrainAnswerFramingHolds() {
        let answerPurpose = FernletCryptoPurpose.Signature.meshRoutedDrainAnswerV1
        let routedPurpose = FernletCryptoPurpose.Signature.meshRoutedInventoryDigestV1
        let membershipPurpose = FernletCryptoPurpose.Signature.meshInventoryDigestV1
        let manifestPurpose = FernletCryptoPurpose.Signature.meshRoutedManifestV1
        let answer = canonicalBytes(for: MeshRoutedDrainAnswerFixtures.payload())
        let routed = canonicalBytes(for: MeshRoutedInventoryFixtures.payload())
        let membership = canonicalBytes(for: MeshMembershipEventFixtures.inventoryPayload())
        let manifest = canonicalBytes(for: MeshRoutedManifestFixtures.manifest())
        #expect(answerPurpose.signingBytes(answer) != nil)      // declared == emitted
        #expect(routedPurpose.signingBytes(answer) == nil)      // the collision, both ways
        #expect(answerPurpose.signingBytes(routed) == nil)
        #expect(membershipPurpose.signingBytes(answer) == nil)
        #expect(answerPurpose.signingBytes(membership) == nil)
        #expect(manifestPurpose.signingBytes(answer) == nil)
        #expect(answerPurpose.signingBytes(manifest) == nil)
        #expect(answerPurpose.signingBytes(answerPurpose.data) == nil)  // positional
    }

    /// The key advertisement against its declared `.lengthPrefixed` framing, and against the
    /// **departure**'s domain in both directions — the two are the only pair in the family that are
    /// the same shape with the same author in the same position (a self-signed statement over mesh,
    /// fingerprint and instant), so only the domain keeps them apart. A signature satisfying both
    /// would let "here is my key" be replayed as "I have left", which is a permanent, grow-only
    /// eviction. Also against the digest's and the head set's, which it travels the same link-open
    /// moment as.
    ///
    /// Split out of ``canonicalSerializerTranscriptsMatchTheirDeclaredFraming()`` so neither
    /// function grows past the 60-line rule; both halves run in the same test.
    private func assertKeyAgreementFramingHolds() {
        let keyPurpose = FernletCryptoPurpose.Signature.meshKeyAgreementV1
        let departurePurpose = FernletCryptoPurpose.Signature.meshMemberDepartureV1
        let inventoryPurpose = FernletCryptoPurpose.Signature.meshInventoryDigestV1
        let epochHeadsPurpose = FernletCryptoPurpose.Signature.meshEpochHeadsV1
        let advertisement = canonicalBytes(for: MeshMembershipEventFixtures.keyAdvertisement())
        let departure = canonicalBytes(for: MeshMembershipEventFixtures.departure())
        let inventory = canonicalBytes(for: MeshMembershipEventFixtures.inventoryPayload())
        let epochHeads = canonicalBytes(for: MeshMembershipEventFixtures.epochHeadsPayload())
        #expect(keyPurpose.signingBytes(advertisement) != nil)       // declared == emitted
        #expect(departurePurpose.signingBytes(advertisement) == nil) // the pair, both ways
        #expect(keyPurpose.signingBytes(departure) == nil)
        #expect(inventoryPurpose.signingBytes(advertisement) == nil)
        #expect(keyPurpose.signingBytes(inventory) == nil)
        #expect(epochHeadsPurpose.signingBytes(advertisement) == nil)
        #expect(keyPurpose.signingBytes(epochHeads) == nil)
        #expect(keyPurpose.signingBytes(keyPurpose.data) == nil)     // positional self-rejection
    }

    // MARK: - Which purposes this file actually holds to a framing

    /// Every signature purpose the registry declares is **named** in this file's coverage table.
    ///
    /// This suite is otherwise a hand-written list of transcripts, purposes and cross-domain pairs,
    /// with no `allCases` and no source scan anywhere: a new purpose could land with an
    /// `allDomains` row (which `CryptographicDomainSeparationTests` does force) and **no framing
    /// case at all**, and every test here would stay green. That is not theoretical — the
    /// registry's framing argument defaults to `.rawPrefix`, and a `CanonicalByteWriter` transcript
    /// that forgets `framing: .lengthPrefixed` is precisely the `91c3956` outage: every signature
    /// threw at the signing boundary and every verify returned false.
    ///
    /// So the framing half gets the same treatment the inventory half has: the input is discovered
    /// from disk with a hard floor, and a purpose that appears in neither table below fails here
    /// with the two tables named. Moving a purpose into ``framingHeldElsewhere`` is then a
    /// deliberate act with a written reason, which is the standard every other allowlist in this
    /// repo is held to.
    @Test func everySignaturePurposeIsHeldToADeclaredFraming() throws {
        let source = try RepoRoot.source("FernletKit/Sources/FernletCrypto/CryptographicPurpose.swift")
        let declared = Self.declaredSignatureRawValues(in: source)
        #expect(
            declared.count >= Self.minimumSignaturePurposes,
            """
            Found only \(declared.count) signature purposes (floor \(Self.minimumSignaturePurposes)) —
            the registry moved or the `enum Signature` block's shape changed, and this scan is now
            reading nothing. The whole check would pass vacuously.
            """
        )
        let covered = Self.framingHeldInThisFile.union(Set(Self.framingHeldElsewhere.keys))
        let uncovered = declared.subtracting(covered)
        #expect(
            uncovered.isEmpty,
            """
            \(uncovered.count) signature purpose(s) are declared but held to NO framing assertion.
            Add a transcript case to this file and list the spelling in `framingHeldInThisFile`, or
            — if the transcript is asserted somewhere else — add it to `framingHeldElsewhere` with
            the reason:
            \(uncovered.sorted().joined(separator: "\n"))
            """
        )
        let stale = covered.subtracting(declared)
        #expect(stale.isEmpty, "no longer declared: \(stale.sorted().joined(separator: ", "))")
    }

    /// Floor for the source scan (31 signature purposes since the household core's three, 2026-12-03; 32 since step 2c's code signature, 2026-12-04; 33 since step 3a's today row, 2026-12-13).
    static let minimumSignaturePurposes = 20

    /// The spellings whose transcripts this file asserts a framing for.
    static let framingHeldInThisFile: Set<String> = [
        "fernlet.canonical.identity-envelope.v2",
        "fernlet.canonical.moderation-report.v2",
        "fernlet.mesh.channel-introduction.v1",
        "fernlet.mesh.member-departure.v1",
        "fernlet.mesh.member-removal.v1",
        "fernlet.mesh.terminated.v1",
        "fernlet.mesh.inventory-digest.v1",
        "fernlet.mesh.epoch-heads.v1",
        "fernlet.mesh.removal-proposal.v1",
        "fernlet.mesh.removal-vote.v1",
        "fernlet.mesh.routed-manifest.v1",
        "fernlet.mesh.routed-chunk.v1",
        "fernlet.mesh.custody-receipt.v1",
        "fernlet.mesh.recipient-receipt.v1",
        "fernlet.mesh.routed-inventory-digest.v1",
        "fernlet.mesh.routed-drain-answer.v1",
        "fernlet.mesh.key-agreement.v1",
        "fernlet.verify.response.v1"
    ]

    /// The spellings deliberately NOT asserted here, each with the reason. Every entry is a claim
    /// that the framing is held somewhere; none is "we did not get round to it".
    static let framingHeldElsewhere: [String: String] = [
        "fernlet.canonical.identity-envelope.v1":
            "legacy `.absent` read purpose — held by legacyPurposesAcceptUntaggedTranscripts()",
        "fernlet.canonical.mesh-admission-token.v1":
            "legacy `.absent` read purpose — held by legacyPurposesAcceptUntaggedTranscripts()",
        "fernlet.canonical.mesh-admission-token.v2":
            "held by the admission-token round-trip and verify suites, which sign and verify real tokens",
        "fernlet.canonical.activity-descriptor.v2":
            "held by FernletFeatureGoldenTests' activity transcripts; a descriptor is hashed, never signed",
        "fernlet.canonical.activity-join-token.v2":
            "held by the group-activity signing suites",
        "fernlet.canonical.activity-roster-snapshot.v2":
            "held by the group-activity signing suites",
        "fernlet.mesh.probe.channel-introduction.v1":
            "DEBUG-only feasibility transcript; it has no shipping serializer to hold",
        "fernlet.verify.qr.v1":
            "raw-prefix QR transcript, held by the proximity-verify suites",
        "fernlet.duress.recovery.request.v1":
            "raw-prefix duress transcript, held by the duress recovery suites",
        "fernlet.duress.recovery.reply.v1":
            "raw-prefix duress transcript, held by the duress recovery suites",
        "fernlet.household.row.v1":
            "length-prefixed row transcript (`HouseholdRowLayout.transcript`, FernletHousehold); held by the household suites, whose test identity signs only what `signingBytes` accepts and whose rows `HouseholdSignature.isValid` verifies through it (HouseholdCoreSmokeTests)",
        "fernlet.household.roster.v1":
            "length-prefixed consent transcript (`HouseholdAddRequest.consentTranscript`, FernletHousehold); held by the household suites, where a newcomer joins only if the consent signs and verifies through `signingBytes` (HouseholdCoreSmokeTests)",
        "fernlet.household.key-certificate.v1":
            "length-prefixed certificate transcript (`HouseholdKeyDraft.transcript`, FernletHousehold); held by the household suites, where a household's first key is signed and checked through `signingBytes` (HouseholdCoreSmokeTests)",
        "fernlet.household.device-code.v1":
            "length-prefixed code transcript (`HouseholdDeviceCode.transcript`, FernletHousehold, step 2c); held by the household suites, where a device is added by code only if each code signs and verifies through `signingBytes` (HouseholdDeviceCodeTests)",
        "fernlet.household.today-row.v1":
            "length-prefixed today-row transcript (`HouseholdTodayLayout.transcript`, FernletHousehold, step 3a); held by the household suites, whose golden row verifies through `signingBytes` and whose transcript is pinned byte for byte (HouseholdTodayRowTests)"
    ]

    /// Every `CryptographicPurpose("…")` spelling declared inside the registry's `enum Signature`
    /// block, and nothing from the other four families.
    static func declaredSignatureRawValues(in source: String) -> Set<String> {
        var found: Set<String> = []
        var inSignatureBlock = false
        // R2: bounded by the file's line count.
        for line in source.components(separatedBy: "\n") {
            if line.contains("enum Signature {") {
                inSignatureBlock = true
                continue
            }
            if inSignatureBlock, line.contains("enum "), line.contains("{") { break }
            guard inSignatureBlock, let head = line.range(of: "CryptographicPurpose(\"") else { continue }
            let rest = line[head.upperBound...]
            guard let close = rest.firstIndex(of: "\"") else { continue }
            found.insert(String(rest[..<close]))
        }
        return found
    }

    /// Fixture: the block scanner reads the `Signature` family and stops at the next one, so a
    /// KDF or AEAD spelling can never be counted as a transcript owing a framing case.
    @Test func theSignatureBlockScannerStopsAtTheNextFamily() {
        let sample = """
            public nonisolated enum Signature {
                public static let one = CryptographicPurpose("fernlet.a.v1", framing: .lengthPrefixed)
            }
            public nonisolated enum KeyDerivation {
                public static let two = CryptographicPurpose("fernlet.b.v1")
            }
            """
        #expect(Self.declaredSignatureRawValues(in: sample) == ["fernlet.a.v1"])
        #expect(Self.declaredSignatureRawValues(in: "no enum here").isEmpty)
    }

    /// The raw-prefix family: transcripts that concatenate their domain directly. Rejecting a
    /// one-byte-shifted transcript is what stops the check degrading into "contains the domain".
    @Test func rawPrefixTranscriptsMatchTheirDeclaredFraming() {
        let purpose = FernletCryptoPurpose.Signature.proximityQRResponseV1
        let message = ProximityVerifySignature.message(
            scannerKeyAgreementPublicKey: Data(repeating: 6, count: 32),
            challengeNonce: Data(repeating: 7, count: 16),
            qrNonce: Data(repeating: 8, count: 16)
        )
        #expect(purpose.signingBytes(message) != nil)
        #expect(purpose.signingBytes(Data([0x00]) + message) == nil)
    }

    /// Legacy read-only purposes embed no domain at all, so they must accept the untagged bytes
    /// their pre-separation formats actually carry — otherwise old peers stop verifying.
    @Test func legacyPurposesAcceptUntaggedTranscripts() {
        let legacy = FernletCryptoPurpose.Signature.identityEnvelopeLegacyV1
        #expect(legacy.signingBytes(Data("{\"schemaVersion\":1}".utf8)) != nil)
        #expect(FernletCryptoPurpose.Signature.meshAdmissionTokenLegacyV1.signingBytes(Data()) != nil)
    }

    private func hasPurpose(_ context: String) -> Bool {
        context.contains("FernletCryptoPurpose")
            || context.contains("CryptographicPurpose")
            || context.contains("purpose")
            || context.contains("authenticated")
            || context.contains("cryptographic-domain:")
    }
}
