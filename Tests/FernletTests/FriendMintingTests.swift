// FriendMintingTests.swift
// Phase 2 — one-sided friend minting (Docs/Proximity-Mesh-Redesign-2026-07-10.md).
//
// Covers: the session roster (captured at commit via the internal seam, deduped by fingerprint,
// promoted into the pendingFriendReview batch at teardown, reset on the next session via the
// radio-free seam, consumed scoped), the review batch (merge by fingerprint, id-scoped consume,
// removal purges), the presentation-time eligibility filter (already-trusted / blocked /
// empty-KA stubs excluded; fresh AND revoked-only "Removed" peers included per the Phase-2
// friend lifecycle semantics), the keep-path mint through FernletStore (full-key vault record,
// sanitized display name, save-scheduling hook fires, revoked-only revive), and the vouch-list
// gate (broadcast off by default + inbound dropped while off; capped TTL + sanitized name when on).

@testable import ProximityKit
import FernletConnections
import Foundation
import Testing
import FernletDomainModel
@testable import FernletSocial
@testable import Fernlet

// MARK: - Shared fixtures

private func makeRosterEntry(
    name: String = "Alice",
    signingPublicKey: Data = Data([1, 2, 3]),
    keyAgreementPublicKey: Data = Data([4, 5, 6])
) -> MeshSessionRosterEntry {
    MeshSessionRosterEntry(
        displayName: name,
        fingerprint: IdentityService.fingerprint(of: signingPublicKey),
        signingPublicKey: signingPublicKey,
        keyAgreementPublicKey: keyAgreementPublicKey
    )
}

@MainActor
private func makePeerIdentity(
    name: String = "Alice",
    signingPublicKey: Data = Data([1, 2, 3]),
    keyAgreementPublicKey: Data = Data([4, 5, 6])
) -> ProximityCoordinator.PeerIdentity {
    ProximityCoordinator.PeerIdentity(
        id: UUID(),
        displayName: name,
        signingPublicKey: signingPublicKey,
        keyAgreementPublicKey: keyAgreementPublicKey,
        fingerprint: IdentityService.fingerprint(of: signingPublicKey),
        rangingMode: .none,
        firstSeenAt: Date()
    )
}

// MARK: - Session roster

// Serialized + a per-test store, mirroring MeshNetworkManagerTests: the store property keeps
// the FernletStore alive past the manager's `unowned let store`.
@Suite(.serialized) @MainActor
struct SessionRosterTests {
    let store = makeTestStore()

    @Test func roster_capturesAndDedupesByFingerprint() {
        let manager = MeshNetworkManager(store: store)

        manager.recordSessionParticipant(
            displayName: "Alice", fingerprint: "aabbccdd11223344",
            signingPublicKey: Data([1]), keyAgreementPublicKey: Data([2]))
        manager.recordSessionParticipant(
            displayName: "Bob", fingerprint: "eeff001122334455",
            signingPublicKey: Data([3]), keyAgreementPublicKey: Data([4]))
        // Re-commit of the same peer must not duplicate the entry.
        manager.recordSessionParticipant(
            displayName: "Alice", fingerprint: "aabbccdd11223344",
            signingPublicKey: Data([1]), keyAgreementPublicKey: Data([2]))

        #expect(manager.sessionRoster.count == 2)
        #expect(manager.sessionRoster.map(\.fingerprint) == ["aabbccdd11223344", "eeff001122334455"])
    }

    @Test func roster_displayNameIsLastWriteWins() {
        let manager = MeshNetworkManager(store: store)

        manager.recordSessionParticipant(
            displayName: "Alice", fingerprint: "aabbccdd11223344",
            signingPublicKey: Data([1]), keyAgreementPublicKey: Data([2]))
        manager.recordSessionParticipant(
            displayName: "Alice Renamed", fingerprint: "aabbccdd11223344",
            signingPublicKey: Data([1]), keyAgreementPublicKey: Data([2]))

        #expect(manager.sessionRoster.count == 1)
        #expect(manager.sessionRoster[0].displayName == "Alice Renamed")
        // The keys captured at first commit stay authoritative.
        #expect(manager.sessionRoster[0].signingPublicKey == Data([1]))
        #expect(manager.sessionRoster[0].keyAgreementPublicKey == Data([2]))
    }

    /// Session-end review is model-state (spec bullet, settled by the Phase-2 capstone review):
    /// teardown PROMOTES the roster into the observable `pendingFriendReview` batch — the
    /// entries survive slot teardown, just no longer on the live roster. (This test previously
    /// pinned "roster survives leaveSession untouched"; the spec moved consumption from
    /// view-events to the promoted batch, so the pinned semantics changed with it.)
    @Test func roster_promotesToPendingReviewOnLeaveSession() {
        let features = FernletMeshRig.features(store: store)
        let manager = features.mesh
        let photos = features.photos
        manager.recordSessionParticipant(
            displayName: "Alice", fingerprint: "aabbccdd11223344",
            signingPublicKey: Data([1]), keyAgreementPublicKey: Data([2]))

        manager.leaveSession()

        #expect(manager.sessionRoster.isEmpty,
                "Teardown moves the roster into the pending review batch")
        #expect(photos.pendingFriendReview?.entries.map(\.fingerprint) == ["aabbccdd11223344"],
                "leaveSession must promote the roster — the keep-as-friend prompt consumes the batch post-teardown")
    }

    /// Driven through the internal seam (called by startJoin/startNewMesh) so the unit test
    /// never starts real Bonjour radios.
    @Test func roster_resetsWhenNewSessionStarts() {
        let manager = MeshNetworkManager(store: store)
        manager.recordSessionParticipant(
            displayName: "Alice", fingerprint: "aabbccdd11223344",
            signingPublicKey: Data([1]), keyAgreementPublicKey: Data([2]))

        manager.resetSessionRosterForNewSession()

        #expect(manager.sessionRoster.isEmpty,
                "A new session (startJoin/startNewMesh) must drop any unconsumed live roster from the last one")
    }

    @Test func newSessionReset_neverTouchesPendingFriendReview() {
        let features = FernletMeshRig.features(store: store)
        let manager = features.mesh
        let photos = features.photos
        manager.recordSessionParticipant(
            displayName: "Alice", fingerprint: "aabbccdd11223344",
            signingPublicKey: Data([1]), keyAgreementPublicKey: Data([2]))
        manager.leaveSession()   // promotes into the batch
        let batchID = photos.pendingFriendReview?.id

        manager.resetSessionRosterForNewSession()

        #expect(photos.pendingFriendReview?.id == batchID,
                "An unreviewed batch survives into the next search cycle")
    }

    @Test func roster_clearedByClearSessionRoster() {
        let manager = MeshNetworkManager(store: store)
        manager.recordSessionParticipant(
            displayName: "Alice", fingerprint: "aabbccdd11223344",
            signingPublicKey: Data([1]), keyAgreementPublicKey: Data([2]))

        manager.clearSessionRoster()

        #expect(manager.sessionRoster.isEmpty)
    }

    /// Scoped consume for the in-session camera review: only the presented fingerprints leave
    /// the live roster — a peer who committed mid-review stays and is offered at session end.
    @Test func roster_consumeRosterEntriesIsScoped() {
        let manager = MeshNetworkManager(store: store)
        manager.recordSessionParticipant(
            displayName: "Alice", fingerprint: "aabbccdd11223344",
            signingPublicKey: Data([1]), keyAgreementPublicKey: Data([2]))
        manager.recordSessionParticipant(
            displayName: "Bob", fingerprint: "eeff001122334455",
            signingPublicKey: Data([3]), keyAgreementPublicKey: Data([4]))

        manager.consumeRosterEntries(fingerprints: ["aabbccdd11223344"])

        #expect(manager.sessionRoster.map(\.fingerprint) == ["eeff001122334455"],
                "Mid-review committer must survive the scoped consume")
    }
}

// MARK: - Pending friend-review batch (session-end review is model-state)

@Suite(.serialized) @MainActor
struct FriendReviewBatchTests {
    let store = makeTestStore()

    @Test func promotion_mergesIntoUnconsumedBatchByFingerprint() {
        let features = FernletMeshRig.features(store: store)
        let manager = features.mesh
        let photos = features.photos
        manager.recordSessionParticipant(
            displayName: "Alice", fingerprint: "aabbccdd11223344",
            signingPublicKey: Data([1]), keyAgreementPublicKey: Data([2]))
        manager.leaveSession()
        let firstBatchID = photos.pendingFriendReview?.id

        // Next session: Alice re-commits (new display name) and Bob commits; batch unconsumed.
        manager.resetSessionRosterForNewSession()
        manager.recordSessionParticipant(
            displayName: "Alice Renamed", fingerprint: "aabbccdd11223344",
            signingPublicKey: Data([1]), keyAgreementPublicKey: Data([2]))
        manager.recordSessionParticipant(
            displayName: "Bob", fingerprint: "eeff001122334455",
            signingPublicKey: Data([3]), keyAgreementPublicKey: Data([4]))
        manager.leaveSession()

        let batch = photos.pendingFriendReview
        #expect(batch?.id == firstBatchID, "Merges into the existing unconsumed batch, never a new one")
        #expect(batch?.entries.map(\.fingerprint) == ["aabbccdd11223344", "eeff001122334455"],
                "Candidates are never dropped by a merge")
        #expect(batch?.entries.first?.displayName == "Alice Renamed", "Merge is last-write-wins per fingerprint")
        #expect(manager.sessionRoster.isEmpty)
    }

    @Test func completeFriendReview_clearsOnlyTheMatchingBatch() {
        let features = FernletMeshRig.features(store: store)
        let manager = features.mesh
        let photos = features.photos
        manager.recordSessionParticipant(
            displayName: "Alice", fingerprint: "aabbccdd11223344",
            signingPublicKey: Data([1]), keyAgreementPublicKey: Data([2]))
        manager.leaveSession()
        let batchID = photos.pendingFriendReview!.id

        photos.completeFriendReview(UUID())
        #expect(photos.pendingFriendReview != nil, "A stale/foreign id must not consume the batch")

        photos.completeFriendReview(batchID)
        #expect(photos.pendingFriendReview == nil)
    }

    @Test func promotion_isIdempotentAcrossRepeatedTeardownPaths() {
        let features = FernletMeshRig.features(store: store)
        let manager = features.mesh
        let photos = features.photos
        manager.recordSessionParticipant(
            displayName: "Alice", fingerprint: "aabbccdd11223344",
            signingPublicKey: Data([1]), keyAgreementPublicKey: Data([2]))

        manager.leaveSession()
        let batchID = photos.pendingFriendReview?.id
        manager.leaveSession()   // second teardown: roster already empty — nothing changes

        #expect(photos.pendingFriendReview?.id == batchID)
        #expect(photos.pendingFriendReview?.entries.count == 1)
    }

    /// Finding 5: a peer removed by the session vote must never be offered by the keep prompt —
    /// purged from the live roster, refused on re-record, absent from the promoted batch.
    @Test func votedOutPeerIsAbsentFromThePromotedBatch() {
        let features = FernletMeshRig.features(store: store)
        let manager = features.mesh
        let photos = features.photos
        manager.recordSessionParticipant(
            displayName: "Bob", fingerprint: "bob-fp-0011223344",
            signingPublicKey: Data([3]), keyAgreementPublicKey: Data([4]))
        manager.recordSessionParticipant(
            displayName: "Cara", fingerprint: "cara-fp-99887766",
            signingPublicKey: Data([5]), keyAgreementPublicKey: Data([6]))

        // Approved removal (proposed by another member, seconded locally) targets Bob.
        let proposal = MeshRemovalProposalPayload(
            id: UUID(),
            targetFingerprint: "bob-fp-0011223344",
            targetDisplayName: "Bob",
            proposerFingerprint: "alice-fp-55667788",
            proposerDisplayName: "Alice",
            createdAt: Date(),
            expiresAt: Date().addingTimeInterval(60)
        )
        manager.secondRemoval(proposal)

        #expect(manager.sessionRoster.map(\.fingerprint) == ["cara-fp-99887766"],
                "The voted-out peer is purged from the live roster")

        // Belt-and-braces: a late re-commit of the removed peer is refused.
        manager.recordSessionParticipant(
            displayName: "Bob", fingerprint: "bob-fp-0011223344",
            signingPublicKey: Data([3]), keyAgreementPublicKey: Data([4]))
        #expect(manager.sessionRoster.count == 1)

        manager.leaveSession()
        #expect(photos.pendingFriendReview?.entries.map(\.fingerprint) == ["cara-fp-99887766"],
                "The promoted batch never offers a voted-out peer")
    }

    /// Finding 6: the pairwise ask-to-remove shortcut (sole other peer ⇒ just leave) must not
    /// end in a keep prompt for the very peer the user asked to remove.
    ///
    /// Awaited since 2026-09-22: the shortcut leaves through `leaveSessionAfterNotifyingPeers()`,
    /// which tells the partner before the teardown (`MeshReturningMemberReseatTests` proves the
    /// partner's side), so the session ends one hop after the call rather than inside it. The roster
    /// is pruned synchronously, before that hop, which is what keeps the peer out of the batch.
    @Test func pairwiseAskToRemoveYieldsNoKeepPromptForThatPeer() async {
        let features = FernletMeshRig.features(store: store)
        let manager = features.mesh
        let photos = features.photos
        manager.recordSessionParticipant(
            displayName: "Bob", fingerprint: "bob-fp-0011223344",
            signingPublicKey: Data([3]), keyAgreementPublicKey: Data([4]))
        let now = Date()
        manager.currentMesh = MeshDescriptor(
            meshID: UUID(),
            name: "Pairwise",
            mode: .open,
            members: [MeshMember(
                fingerprint: "bob-fp-0011223344",
                displayName: "Bob",
                signingPublicKey: Data([3]),
                keyAgreementPublicKey: Data([4]),
                joinedAt: now
            )],
            nameSetAt: now, nameSetBy: "bob-fp-0011223344",
            modeSetAt: now, modeSetBy: "bob-fp-0011223344",
            createdAt: now
        )

        manager.proposeRemoval(of: MeshSessionParticipant(
            fingerprint: "bob-fp-0011223344", displayName: "Bob", isLocal: false))
        #expect(manager.sessionRoster.isEmpty, "pruned before the teardown can promote it")

        await waitForTeardown { manager.currentMesh == nil }
        #expect(manager.currentMesh == nil, "The shortcut ends the session")
        #expect(manager.sessionRoster.isEmpty)
        #expect(photos.pendingFriendReview == nil,
                "No batch promotes — the only roster entry was the peer being removed")
    }

    /// Gives up only once the deadline has passed AND `minimumPolls` observations have been made
    /// (wall-clock alone expires while a `@MainActor` suite is starved in a loaded full-suite run).
    private func waitForTeardown(
        timeout: Duration = .seconds(2),
        minimumPolls: Int = 400,
        condition: @escaping @MainActor () -> Bool
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        var polls = 0
        while !condition() {
            polls += 1
            if polls >= minimumPolls, clock.now >= deadline { return }
            // A cancelled sleep ends the wait; the cell's own expectation then reports the state.
            do { try await Task.sleep(for: .milliseconds(5)) } catch { return }
        }
    }
}

// MARK: - Eligibility

@MainActor
struct FriendMintingEligibilityTests {

    @Test func freshPeerIsEligible() {
        let entry = makeRosterEntry()
        let eligible = FriendMintingReview.eligibleCandidates(roster: [entry], trustedPeers: [])
        #expect(eligible == [entry])
    }

    @Test func alreadyTrustedPeerIsExcluded() {
        let vault = ProximityTrustVault()
        vault.trust(makePeerIdentity(), mode: .friend)

        let eligible = FriendMintingReview.eligibleCandidates(
            roster: [makeRosterEntry()],
            trustedPeers: vault.trustedPeers
        )
        #expect(eligible.isEmpty, "An unrevoked, unblocked record means the peer is already a friend")
    }

    @Test func blockedPeerIsExcluded() {
        let vault = ProximityTrustVault()
        vault.trust(makePeerIdentity(), mode: .friend)
        vault.block(signingPublicKey: Data([1, 2, 3]))

        let eligible = FriendMintingReview.eligibleCandidates(
            roster: [makeRosterEntry()],
            trustedPeers: vault.trustedPeers
        )
        #expect(eligible.isEmpty)
    }

    /// Phase-2 friend lifecycle semantics (settled by the capstone review — this test previously
    /// pinned "revoked excludes"; the spec now defines *Remove* as a reversible unfriend): a
    /// revoked-only ("Removed") record does NOT exclude the peer — the fresh verified in-person
    /// session re-offers them.
    @Test func revokedOnlyPeerIsEligibleAgain() {
        let vault = ProximityTrustVault()
        vault.trust(makePeerIdentity(), mode: .friend)
        vault.revoke(signingPublicKey: Data([1, 2, 3]))

        let entry = makeRosterEntry()
        let eligible = FriendMintingReview.eligibleCandidates(
            roster: [entry],
            trustedPeers: vault.trustedPeers
        )
        #expect(eligible == [entry], "Removed = reversible unfriend — re-offer after a fresh verified session")
    }

    /// *Unblock* demotes a ban to "removed" (block sets both timestamps; unblock clears only
    /// blockedAt) — re-friendable in person via a fresh session-roster entry, not silently restored.
    @Test func unblockedPeerBecomesEligibleAgain() {
        let vault = ProximityTrustVault()
        vault.trust(makePeerIdentity(), mode: .friend)
        vault.block(signingPublicKey: Data([1, 2, 3]))
        vault.unblock(signingPublicKey: Data([1, 2, 3]))
        #expect(vault.trustedPeers[0].revokedAt != nil, "Precondition: unblock leaves the record revoked-only")

        let entry = makeRosterEntry()
        let eligible = FriendMintingReview.eligibleCandidates(
            roster: [entry],
            trustedPeers: vault.trustedPeers
        )
        #expect(eligible == [entry])
    }

    /// `ProximityTrustVault.block` mints an empty-KA stub record for never-trusted peers; a
    /// roster entry matching such a stub (here: by fingerprint) must not be offered.
    @Test func emptyKeyAgreementStubIsExcluded() {
        let vault = ProximityTrustVault()
        vault.block(signingPublicKey: Data([1, 2, 3]))
        #expect(vault.trustedPeers[0].keyAgreementPublicKey.isEmpty, "Precondition: block() mints a stub")

        let eligible = FriendMintingReview.eligibleCandidates(
            roster: [makeRosterEntry()],
            trustedPeers: vault.trustedPeers
        )
        #expect(eligible.isEmpty)
    }

    /// Legacy 8-char records (older builds) still exclude their roster counterparts — but via the
    /// vault's load-time normalization (fingerprint re-derived from the row's full signing key),
    /// NOT via prefix matching, which was removed 2026-07-25 (32-bit bindings are grindable).
    @Test func legacyShortFingerprintRecordStillExcludesAfterVaultNormalization() {
        let entry = makeRosterEntry()
        let legacyRecord = ProximityTrustedPeerRecord(
            displayName: "Alice",
            fingerprint: String(entry.fingerprint.prefix(8)),
            signingPublicKey: entry.signingPublicKey,   // the same person: same key, short stored fp
            keyAgreementPublicKey: Data([8, 8, 8]),
            mode: .friend
        )

        let vault = ProximityTrustVault(initialPeers: [legacyRecord])
        #expect(vault.trustedPeers.first?.fingerprint == entry.fingerprint, "vault must re-derive the 16-char fingerprint on load")
        let eligible = FriendMintingReview.eligibleCandidates(roster: [entry], trustedPeers: vault.trustedPeers)
        #expect(eligible.isEmpty)
    }

    /// The tightened matcher's other half: a record whose 8-char fingerprint prefix-matches the
    /// roster entry but whose KEY is different (a ground/planted row) must no longer suppress the
    /// keep-friends sheet — the real person stays offerable.
    @Test func plantedShortPrefixRecordNoLongerExcludes() {
        let entry = makeRosterEntry()
        let planted = ProximityTrustedPeerRecord(
            displayName: "Someone Else",
            fingerprint: String(entry.fingerprint.prefix(8)),
            signingPublicKey: Data([9, 9, 9]),
            keyAgreementPublicKey: Data([8, 8, 8]),
            mode: .friend
        )

        let eligible = FriendMintingReview.eligibleCandidates(roster: [entry], trustedPeers: [planted])
        #expect(eligible.count == 1)
    }

    /// Defensive: a roster entry missing either key never reaches the sheet (a committed
    /// handshake always carries both).
    @Test func rosterEntryWithEmptyKeysIsExcluded() {
        let noKA = makeRosterEntry(keyAgreementPublicKey: Data())
        let noSigning = MeshSessionRosterEntry(
            displayName: "Ghost", fingerprint: "0011223344556677",
            signingPublicKey: Data(), keyAgreementPublicKey: Data([1]))

        let eligible = FriendMintingReview.eligibleCandidates(roster: [noKA, noSigning], trustedPeers: [])
        #expect(eligible.isEmpty)
    }

    @Test func sessionEndReviewDecision() {
        #expect(FriendMintingReview.sessionEndReview(hasPhotos: true, eligibleCandidateCount: 0) == .photoReview)
        #expect(FriendMintingReview.sessionEndReview(hasPhotos: true, eligibleCandidateCount: 2) == .photoReview)
        #expect(FriendMintingReview.sessionEndReview(hasPhotos: false, eligibleCandidateCount: 2) == .friendPromptOnly)
        #expect(FriendMintingReview.sessionEndReview(hasPhotos: false, eligibleCandidateCount: 0) == .none)
    }
}

// MARK: - Keep-path minting through the store

@Suite(.serialized) @MainActor
struct FriendMintingStoreTests {
    let store = makeTestStore()

    @Test func keepPathWritesFullKeyRecordAndSchedulesSave() {
        // FernletStore wires vault.onChange to snapshotSaveCoordinator.schedule(); replace it
        // with a spy to pin that the mint fires that hook (the pattern ProximityTrustVaultTests
        // uses to assert save scheduling).
        var onChangeFired = 0
        store.proximityTrustVault.onChange = { onChangeFired += 1 }

        // Zero-width space in the peer-supplied name must be sanitized out before persisting.
        let kept = makeRosterEntry(name: "Ali\u{200B}ce", signingPublicKey: Data([1, 2, 3]))
        let skipped = makeRosterEntry(name: "Bob", signingPublicKey: Data([7, 7, 7]))

        store.keepProximityFriends(from: [kept, skipped], keptFingerprints: [kept.fingerprint])

        #expect(store.proximityTrustVault.trustedPeers.count == 1, "Only the kept candidate is minted")
        let record = store.proximityTrustVault.trustedPeers[0]
        #expect(record.displayName == "Alice", "Peer-supplied display name is sanitized before persisting")
        #expect(record.signingPublicKey == Data([1, 2, 3]))
        #expect(record.keyAgreementPublicKey == Data([4, 5, 6]), "The record carries the full KA key — not a stub")
        #expect(record.fingerprint == IdentityService.fingerprint(of: Data([1, 2, 3])))
        #expect(record.mode == .friend)
        #expect(record.revokedAt == nil)
        #expect(record.blockedAt == nil)
        #expect(onChangeFired == 1, "The mint must fire the vault onChange hook that schedules a snapshot save")
    }

    @Test func skipAllMintsNothing() {
        var onChangeFired = 0
        store.proximityTrustVault.onChange = { onChangeFired += 1 }

        store.keepProximityFriends(from: [makeRosterEntry()], keptFingerprints: [])

        #expect(store.proximityTrustVault.trustedPeers.isEmpty)
        #expect(onChangeFired == 0, "Skipping is a pure no-op — no record, no save, no wire message")
    }

    @Test func keepIsIdempotentAcrossSessions() {
        let entry = makeRosterEntry()
        store.keepProximityFriends(from: [entry], keptFingerprints: [entry.fingerprint])
        store.keepProximityFriends(from: [entry], keptFingerprints: [entry.fingerprint])

        #expect(store.proximityTrustVault.trustedPeers.count == 1)
    }

    /// The re-friend path: keeping a revoked-only ("Removed") peer after a fresh session revives
    /// the record — revocation cleared, mode back to .friend, keys refreshed from the new handshake.
    @Test func keepRevivesARevokedOnlyRecord() {
        let entry = makeRosterEntry()
        store.keepProximityFriends(from: [entry], keptFingerprints: [entry.fingerprint])
        store.revokeTrustedProximityPeer(signingPublicKey: entry.signingPublicKey)

        // A later session: same signing identity, fresh handshake KA key.
        let freshEntry = makeRosterEntry(keyAgreementPublicKey: Data([9, 9, 9]))
        store.keepProximityFriends(from: [freshEntry], keptFingerprints: [freshEntry.fingerprint])

        #expect(store.proximityTrustVault.trustedPeers.count == 1, "Revive, not duplicate")
        let record = store.proximityTrustVault.trustedPeers[0]
        #expect(record.revokedAt == nil, "The keep clears the revocation — desired re-friend path")
        #expect(record.blockedAt == nil)
        #expect(record.mode == .friend)
        #expect(record.keyAgreementPublicKey == Data([9, 9, 9]), "Keys refresh from the new handshake")
    }

    @Test func keepDoesNotReviveAPeerBlockedMidPrompt() {
        // Eligibility runs at presentation time; a peer blocked (e.g. from FriendListView)
        // between the prompt appearing and Done must NOT be revived — trust() clears
        // blockedAt/revokedAt, so keepProximityFriends re-checks the vault at finalize time.
        let entry = makeRosterEntry()
        store.proximityTrustVault.block(signingPublicKey: entry.signingPublicKey)

        store.keepProximityFriends(from: [entry], keptFingerprints: [entry.fingerprint])

        let record = store.proximityTrustVault.trustedPeers.first {
            $0.signingPublicKey == entry.signingPublicKey
        }
        #expect(record?.blockedAt != nil, "The block must survive the keep attempt")
        #expect(record?.revokedAt != nil, "Block implies revoke; the keep must not clear it")
        // block() mints its stub with an empty KA key; trust() would have written the full key —
        // an empty key here proves the keep never reached trust().
        #expect(record?.keyAgreementPublicKey == Data(), "The stub must not be upgraded by the keep")
    }
}

// MARK: - Vouch-list broadcast gate

/// The vouch list's content, on the mesh composition the app builds (`FernletMeshFeatures.vouchList`,
/// plan step A0.5.5): the engine keeps the frame and asks this content through its exchange.
@Suite(.serialized) @MainActor
struct VouchListBroadcastGateTests {
    let store = makeTestStore()

    @Test func vouchBroadcastIsDisabledByDefault() {
        let features = FernletMeshRig.features(store: store)
        let vouchList = features.vouchList
        // Seed a friend so the payload WOULD be non-empty if the gate were open.
        store.trustProximityPeer(makePeerIdentity(), mode: .friend)

        // Phase 2 disables the vouch-list broadcast (Docs/Proximity-Mesh-Redesign-2026-07-10.md):
        // friend minting is what would have switched this friend-graph disclosure on.
        #expect(vouchList.isVouchListBroadcastEnabled == false)
        #expect(vouchList.vouchListPayloadForBroadcast() == nil,
                "Gate off ⇒ sendVouchList must be a no-op even with trusted peers in the vault")
    }

    /// The machinery stays tested: forcing the flag on yields a payload with exactly the
    /// unblocked, unrevoked fingerprints.
    @Test func vouchMachineryStillFiltersWhenForcedOn() throws {
        let features = FernletMeshRig.features(store: store)
        let vouchList = features.vouchList
        let activeKey = Data([1, 1, 1])
        let revokedKey = Data([2, 2, 2])
        let blockedKey = Data([3, 3, 3])
        store.trustProximityPeer(makePeerIdentity(name: "Active", signingPublicKey: activeKey), mode: .friend)
        store.trustProximityPeer(makePeerIdentity(name: "Revoked", signingPublicKey: revokedKey), mode: .friend)
        store.trustProximityPeer(makePeerIdentity(name: "Blocked", signingPublicKey: blockedKey), mode: .friend)
        store.revokeTrustedProximityPeer(signingPublicKey: revokedKey)
        store.blockProximityPeer(signingPublicKey: blockedKey)

        vouchList.isVouchListBroadcastEnabled = true
        let payload = try #require(vouchList.vouchListPayloadForBroadcast())

        #expect(payload.trustedFingerprints == [IdentityService.fingerprint(of: activeKey)])
        #expect(payload.voucherFingerprint == features.mesh.localFingerprint)
        #expect(payload.expiresAt > Date().addingTimeInterval(3600), "2 h TTL")
    }

    /// Finding 1: the Phase-2 gate must hold on the RECEIVE side too — while disabled, inbound
    /// vouch lists are dropped wholesale (no cache write, no "Friend of …" label).
    @Test func inboundVouchListIsDroppedWhileGateIsOff() {
        let features = FernletMeshRig.features(store: store)
        let vouchList = features.vouchList
        let payload = MeshFriendVouchListPayload(
            voucherFingerprint: "voucher-fp-001122",
            voucherDisplayName: "Mallory",
            trustedFingerprints: ["vouched-fp-334455"],
            expiresAt: Date().addingTimeInterval(3600)
        )

        vouchList.receiveVouchList(payload, senderFingerprint: "voucher-fp-001122")

        #expect(vouchList.isVouchListBroadcastEnabled == false, "Precondition: gate defaults off")
        #expect(vouchList.cachedVouchList(from: "voucher-fp-001122") == nil)
        #expect(vouchList.vouchLabel(for: "vouched-fp-334455") == nil)
    }

    /// Forced on, the receive path hygienes what it caches: expiry capped at the protocol's 2 h
    /// TTL (the wire value is sender-controlled) and the peer-supplied display name sanitized.
    @Test func inboundVouchListIsCappedAndSanitizedWhenForcedOn() throws {
        let features = FernletMeshRig.features(store: store)
        let vouchList = features.vouchList
        vouchList.isVouchListBroadcastEnabled = true
        let payload = MeshFriendVouchListPayload(
            voucherFingerprint: "voucher-fp-001122",
            voucherDisplayName: "Ali\u{200B}ce",   // zero-width space must not survive
            trustedFingerprints: ["vouched-fp-334455"],
            expiresAt: Date().addingTimeInterval(10 * 3600)   // sender claims 10 h
        )

        vouchList.receiveVouchList(payload, senderFingerprint: "voucher-fp-001122")

        let cached = try #require(vouchList.cachedVouchList(from: "voucher-fp-001122"))
        #expect(cached.expiresAt <= Date().addingTimeInterval(2 * 3600 + 5), "Wire TTL capped at 2 h")
        #expect(cached.voucherDisplayName == "Alice")
        #expect(vouchList.vouchLabel(for: "vouched-fp-334455") == "Friend of Alice")
    }

    /// The list's bytes are the ones ProximityKit 0.1.0 wrote, both ways: they decode to the list, and the
    /// list encodes to the same four fields, so an older Fernlet and this one read each other's.
    @Test func theVouchListsBytesAreProximityKit010s() throws {
        let frozen = Data(#"{"trustedFingerprints":["d9c3377b65a9c11b","56d314f3caa1a152"],"voucherDisplayName":"Alice","voucherFingerprint":"bed3ec5f2fbe494b","expiresAt":813762000}"#.utf8)
        let list = MeshFriendVouchListPayload(
            voucherFingerprint: "bed3ec5f2fbe494b", voucherDisplayName: "Alice",
            trustedFingerprints: ["d9c3377b65a9c11b", "56d314f3caa1a152"],
            expiresAt: Date(timeIntervalSinceReferenceDate: 813_762_000))
        #expect(try JSONDecoder().decode(MeshFriendVouchListPayload.self, from: frozen) == list)
        let written = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(list)) as? NSDictionary)
        #expect(written == (try JSONSerialization.jsonObject(with: frozen) as? NSDictionary))
        #expect(PayloadType.meshFriendVouchList.rawValue == "fernlet.mesh.vouch.v1")
    }

    /// The composition registers the list as a join message before the mesh can start, and the mesh takes it.
    /// What a peer sends reaches the list bound to that peer: nothing is kept from another's name, from no
    /// verified peer, from bytes that are no list, or while the gate is off.
    @Test func theJoinMessageIsRegisteredAndBindsTheVoucherToTheSender() throws {
        let features = FernletMeshRig.features(store: store)
        #expect(features.refusedRoutedRegistrations.isEmpty, "refused: \(features.refusedRoutedRegistrations)")
        #expect(features.mesh.hasPayloadHandlerForTesting(forToken: PayloadType.meshFriendVouchList.rawValue))
        let vouchList = features.vouchList
        let sent = try JSONEncoder().encode(MeshFriendVouchListPayload(
            voucherFingerprint: "voucher-fp-001122", voucherDisplayName: "Alice",
            trustedFingerprints: ["vouched-fp-334455"], expiresAt: Date().addingTimeInterval(3600)))
        vouchList.receive(sent, from: "voucher-fp-001122")
        #expect(vouchList.cachedVouchList(from: "voucher-fp-001122") == nil, "the gate is off in shipping builds")
        vouchList.isVouchListBroadcastEnabled = true
        vouchList.receive(sent, from: nil)
        vouchList.receive(sent, from: "someone-else-778899")
        vouchList.receive(Data("not a list".utf8), from: "voucher-fp-001122")
        #expect(vouchList.cachedVouchList(from: "voucher-fp-001122") == nil)
        vouchList.receive(sent, from: "voucher-fp-001122")
        #expect(vouchList.vouchLabel(for: "vouched-fp-334455") == "Friend of Alice")
    }

    /// Sender binding is unchanged: a vouch list whose claimed voucher fingerprint doesn't match
    /// the authenticated envelope sender is dropped even with the gate on.
    @Test func inboundVouchListRequiresAuthenticatedSenderMatch() {
        let features = FernletMeshRig.features(store: store)
        let vouchList = features.vouchList
        vouchList.isVouchListBroadcastEnabled = true
        let payload = MeshFriendVouchListPayload(
            voucherFingerprint: "voucher-fp-001122",
            voucherDisplayName: "Mallory",
            trustedFingerprints: ["vouched-fp-334455"],
            expiresAt: Date().addingTimeInterval(3600)
        )

        vouchList.receiveVouchList(payload, senderFingerprint: "someone-else-778899")

        #expect(vouchList.cachedVouchList(from: "voucher-fp-001122") == nil)
    }
}
