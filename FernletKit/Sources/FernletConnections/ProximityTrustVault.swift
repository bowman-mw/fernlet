// ProximityTrustVault.swift
// FernletConnections
//
// Fernlet's trust vault: the records Fernlet keeps about the people its proximity radios meet, in
// Fernlet's persisted types (FernletDomainModel's `ProximityTrustedPeerRecord`, with its mode and
// report fields, and `TrainerAuditEvent`), which it mints, normalizes and caps and the app's
// `FernletStore` persists. They are Fernlet's records, so the vault lives with Fernlet's connection
// rules: Fernlet's features ask their trust questions through `ProximityTrustStore` beside it, which the
// vault answers, and the session policies beside it wrap it.

import Foundation
import Observation
import FernletDomainModel
import ProximityKit

/// The persistent record of every proximity relationship: kept friends, revoked ("Removed")
/// peers, blocked keys, reported sellers, and the trainer audit trail.
///
/// The subsystem's source of truth for peer lifecycle. Records key on the full Ed25519 signing
/// key (authorization identity); fingerprints are display/routing metadata, re-normalized to 16
/// chars from the signing key on every `apply` load so legacy 8-char rows can never weaken a
/// check. Lifecycle invariants: `block` also revokes (and mints a never-trusted stub when the key
/// is unknown); `unblock` deliberately leaves `revokedAt` alone (block and revoke are independent
/// states); `trust` clears both, re-activating a removed friend. `report` stamps report metadata
/// and, by default, blocks + revokes too.
///
/// Conforms to ``ProximityTrustStore``: the app answers FernletSocial's
/// `FernletSocialHost.proximityTrustStore` with its vault, as every test double answers with its
/// own, so the friend-state and moderation-report exchanges' kept-friend gates and the
/// heart-eligibility check (presence's and the session hearts') ask
/// ``isTrustedProximityPeer(signingPublicKey:)`` (an active, unrevoked record) and
/// ``isBlockedProximitySigningKey(_:)`` here. Not itself a `ProximityTrustPolicy`: the session
/// policies beside it (``FriendSessionTrustPolicy``, ``CoachSessionTrustPolicy``) wrap it, answer a
/// coordinator's questions from its records and keep each `ProximitySessionAudit` a coordinator
/// reports here, converted into a `TrainerAuditEvent` (``recordTrainerAudit(_:)``).
/// Persistence is delegated: the app's `FernletStore` supplies `initialPeers`/`initialAudit`
/// from the snapshot and observes `onChange` to save — the vault itself never touches disk.
/// Audit events are capped at 500, newest first. `@MainActor @Observable`: the Friends UI reads
/// `trustedPeers` directly.
@MainActor
@Observable
public final class ProximityTrustVault: ProximityTrustStore {
    /// Newest-first cap on the retained audit trail — the ONE definition, applied wherever
    /// events enter (init, snapshot apply, and each record).
    public static let maxAuditEvents = 500

    public private(set) var trustedPeers: [ProximityTrustedPeerRecord] = []
    public private(set) var auditEvents: [TrainerAuditEvent] = []

    // Mutable so FernletStore can wire it after all stored properties are initialized.
    @ObservationIgnored public var onChange: () -> Void = {}

    public init(
        initialPeers: [ProximityTrustedPeerRecord] = [],
        initialAudit: [TrainerAuditEvent] = [],
        onChange: @escaping () -> Void = {}
    ) {
        self.trustedPeers = Self.normalized(initialPeers)
        self.auditEvents = Array(initialAudit.prefix(Self.maxAuditEvents))
        self.onChange = onChange
    }

    // MARK: - Reads

    public func peer(signingPublicKey: Data) -> ProximityTrustedPeerRecord? {
        trustedPeers.first { $0.signingPublicKey == signingPublicKey }
    }

    public func peer(displayName: String) -> ProximityTrustedPeerRecord? {
        trustedPeers
            .filter { $0.displayName == displayName }
            .sorted { $0.lastSeenAt > $1.lastSeenAt }
            .first
    }

    /// The most-recently-seen peer whose fingerprint matches — used to resolve a shop seller's signing
    /// key from a catalog that only carries the verified fingerprint.
    public func peer(fingerprint: String) -> ProximityTrustedPeerRecord? {
        trustedPeers
            .filter { IdentityService.fingerprintsMatch($0.fingerprint, fingerprint) }
            .sorted { $0.lastSeenAt > $1.lastSeenAt }
            .first
    }

    public func isTrustedProximityPeer(signingPublicKey: Data) -> Bool {
        return trustedPeers.contains {
            $0.signingPublicKey == signingPublicKey && $0.revokedAt == nil
        }
    }

    public func isRevokedProximitySigningKey(_ publicKey: Data) -> Bool {
        trustedPeers.contains { $0.signingPublicKey == publicKey && $0.revokedAt != nil }
    }

    public func isBlockedProximitySigningKey(_ publicKey: Data) -> Bool {
        trustedPeers.contains { $0.signingPublicKey == publicKey && $0.blockedAt != nil }
    }

    public func isBlockedFingerprint(_ fingerprint: String) -> Bool {
        trustedPeers.contains {
            $0.blockedAt != nil && Self.blockMatches(stored: $0.fingerprint, query: fingerprint)
        }
    }

    /// Block matching keeps ONE narrow legacy affordance that the strict 16-char
    /// `fingerprintsMatch` (tightened 2026-07-25) dropped: photo-cache payloads written before
    /// 2026-06-12 carry 8-char sender fingerprints and have no key bytes to re-derive from, so an
    /// 8-hex QUERY may prefix-match a (normalized, 16-char) blocked row. This direction is
    /// hide-only — a grindable 32-bit prefix can only hide MORE cached photos, never grant
    /// anything — which is why the affordance lives here and nowhere else.
    private static func blockMatches(stored: String, query: String) -> Bool {
        if IdentityService.fingerprintsMatch(stored, query) { return true }
        let short = query.lowercased()
        return short.count == 8 && short.allSatisfy(\.isHexDigit) && stored.lowercased().hasPrefix(short)
    }

    // MARK: - Writes

    /// Remembers `peer`, or refreshes and revives the record already held for its signing key.
    ///
    /// - Parameters:
    ///   - peer: The verified peer.
    ///   - mode: What the person accepted them as. Never read off a connection's policy label.
    public func trust(_ peer: ProximityCoordinator.PeerIdentity, mode: ProximityMode) {
        let fingerprint = IdentityService.fingerprint(of: peer.signingPublicKey)
        if let index = trustedPeers.firstIndex(where: { $0.signingPublicKey == peer.signingPublicKey }) {
            trustedPeers[index].displayName = peer.displayNameOrFingerprint
            trustedPeers[index].fingerprint = fingerprint
            trustedPeers[index].keyAgreementPublicKey = peer.keyAgreementPublicKey
            trustedPeers[index].mode = mode
            trustedPeers[index].lastSeenAt = Date()
            trustedPeers[index].revokedAt = nil
            trustedPeers[index].blockedAt = nil
        } else {
            trustedPeers.append(ProximityTrustedPeerRecord(
                displayName: peer.displayNameOrFingerprint,
                fingerprint: fingerprint,
                signingPublicKey: peer.signingPublicKey,
                keyAgreementPublicKey: peer.keyAgreementPublicKey,
                mode: mode
            ))
        }
        onChange()
    }

    /// Blocks the person whose key this is, filing a record for someone the vault never held.
    ///
    /// - Parameters:
    ///   - signingPublicKey: Their full signing key.
    ///   - shownName: The name they showed, already cleaned for display: kept on a record that has none, so
    ///     the list of people blocked says who this is.
    public func block(signingPublicKey: Data, shownName: String? = nil) {
        // R5: the vault keys records on the FULL signing key, so an empty key would mint a stub
        // keyed on nothing (and fingerprinted from nothing) that no real peer can ever match.
        guard !signingPublicKey.isEmpty else { return }
        let now = Date()
        guard let index = trustedPeers.firstIndex(where: { $0.signingPublicKey == signingPublicKey }) else {
            let fingerprint = IdentityService.fingerprint(of: signingPublicKey)
            trustedPeers.append(ProximityTrustedPeerRecord(
                displayName: shownName ?? fingerprint,
                fingerprint: fingerprint,
                signingPublicKey: signingPublicKey,
                keyAgreementPublicKey: Data(),
                mode: .friend,
                firstAcceptedAt: now,
                lastSeenAt: now,
                revokedAt: now,
                blockedAt: now
            ))
            onChange()
            return
        }
        if let shownName, trustedPeers[index].displayName == trustedPeers[index].fingerprint {
            trustedPeers[index].displayName = shownName
        }
        trustedPeers[index].blockedAt = now
        trustedPeers[index].revokedAt = now
        recordAuditWithoutSaving(TrainerAuditEvent(
            kind: .revokedPeerBlocked,
            peerFingerprint: trustedPeers[index].fingerprint,
            peerDisplayName: trustedPeers[index].displayName,
            message: "Blocked \(trustedPeers[index].displayName)"
        ))
        onChange()
    }

    public func unblock(signingPublicKey: Data) {
        guard let index = trustedPeers.firstIndex(where: { $0.signingPublicKey == signingPublicKey }) else { return }
        trustedPeers[index].blockedAt = nil
        // Do not touch revokedAt: block and revoke are independent states.
        onChange()
    }

    public func revoke(signingPublicKey: Data) {
        guard let index = trustedPeers.firstIndex(where: { $0.signingPublicKey == signingPublicKey }) else { return }
        trustedPeers[index].revokedAt = Date()
        recordAuditWithoutSaving(TrainerAuditEvent(
            kind: .trainerRevoked,
            peerFingerprint: trustedPeers[index].fingerprint,
            peerDisplayName: trustedPeers[index].displayName,
            message: "Revoked \(trustedPeers[index].displayName)"
        ))
        onChange()
    }

    /// Reports a peer for objectionable content. Stamps `reportedAt`/`reportReason`; when `blockAlso`
    /// (the safe default) also blocks + revokes exactly like `block()`. Creates a blocked+reported stub
    /// when the key isn't already in the vault (a reported item's seller may not be a kept friend).
    public func report(signingPublicKey: Data, reason: String, blockAlso: Bool = true) {
        guard !signingPublicKey.isEmpty else { return }   // R5 — see `block(signingPublicKey:)`
        let now = Date()
        guard let index = trustedPeers.firstIndex(where: { $0.signingPublicKey == signingPublicKey }) else {
            let fingerprint = IdentityService.fingerprint(of: signingPublicKey)
            trustedPeers.append(ProximityTrustedPeerRecord(
                displayName: fingerprint,
                fingerprint: fingerprint,
                signingPublicKey: signingPublicKey,
                keyAgreementPublicKey: Data(),
                mode: .friend,
                firstAcceptedAt: now,
                lastSeenAt: now,
                revokedAt: blockAlso ? now : nil,
                blockedAt: blockAlso ? now : nil,
                reportedAt: now,
                reportReason: reason
            ))
            recordAuditWithoutSaving(TrainerAuditEvent(
                kind: .peerReported, peerFingerprint: fingerprint, peerDisplayName: fingerprint,
                message: "Reported \(fingerprint)"))
            onChange()
            return
        }
        trustedPeers[index].reportedAt = now
        trustedPeers[index].reportReason = reason
        if blockAlso {
            trustedPeers[index].blockedAt = now
            trustedPeers[index].revokedAt = now
        }
        recordAuditWithoutSaving(TrainerAuditEvent(
            kind: .peerReported,
            peerFingerprint: trustedPeers[index].fingerprint,
            peerDisplayName: trustedPeers[index].displayName,
            message: "Reported \(trustedPeers[index].displayName)"))
        onChange()
    }

    /// Withdraws this device's report of a peer (Friends & Blocks' "Withdraw report"): clears
    /// `reportedAt`/`reportReason` and records it. **The report only** — `blockedAt` and `revokedAt`
    /// are left exactly as they are, so a reported-and-blocked person stays blocked. A person report
    /// never leaves this device, so there is nothing to recall from anywhere else.
    ///
    /// - Parameter signingPublicKey: The reported peer's key; an unknown or unreported key does nothing.
    public func withdrawReport(signingPublicKey: Data) {
        guard let index = trustedPeers.firstIndex(where: { $0.signingPublicKey == signingPublicKey }),
              trustedPeers[index].reportedAt != nil else { return }
        trustedPeers[index].reportedAt = nil
        trustedPeers[index].reportReason = nil
        recordAuditWithoutSaving(TrainerAuditEvent(
            kind: .peerReportWithdrawn,
            peerFingerprint: trustedPeers[index].fingerprint,
            peerDisplayName: trustedPeers[index].displayName,
            message: "Withdrew report of \(trustedPeers[index].displayName)"))
        onChange()
    }

    /// Adds one line to the audit, and asks for a save unless the line is routine.
    ///
    /// A hangout writes three lines for every message it sends, and `onChange` saves the whole app a second
    /// later, on the main thread. A routine line (`isRoutine(_:)`) waits in memory for the next save anything
    /// else asks for; only the last few can be lost, if the app is killed first. Every line about who was let
    /// in, turned away or blocked, and how a session ended, still saves at once.
    public func recordTrainerAudit(_ event: TrainerAuditEvent) {
        recordAuditWithoutSaving(event)
        guard !Self.isRoutine(event.kind) else { return }
        onChange()
    }

    /// Whether a line only says that a session is working: its state moved, or a message went or came.
    private static func isRoutine(_ kind: TrainerAuditEvent.Kind) -> Bool {
        switch kind {
        case .stateTransition, .envelopeSent, .envelopeReceived: return true
        case .pairingStarted, .peerDiscovered, .disclosureShown, .peerAccepted, .peerRejected, .envelopeRejected,
             .revokedPeerBlocked, .peerReported, .trainerRevoked, .sessionEnded, .error, .peerReportWithdrawn:
            return false
        }
    }

    // MARK: - Snapshot

    public func apply(peers: [ProximityTrustedPeerRecord], audit: [TrainerAuditEvent]) {
        trustedPeers = Self.normalized(peers)
        // R3: the snapshot is external input, so the cap holds here too — not only after the
        // next `recordAuditWithoutSaving`.
        auditEvents = Array(audit.prefix(Self.maxAuditEvents))
    }

    private static func normalized(_ peers: [ProximityTrustedPeerRecord]) -> [ProximityTrustedPeerRecord] {
        peers.map { peer in
            guard !peer.signingPublicKey.isEmpty,
                  peer.fingerprint.count == 8,
                  peer.fingerprint.allSatisfy(\.isHexDigit) else { return peer }
            var normalizedPeer = peer
            normalizedPeer.fingerprint = IdentityService.fingerprint(of: peer.signingPublicKey)
            return normalizedPeer
        }
    }

    private func recordAuditWithoutSaving(_ event: TrainerAuditEvent) {
        auditEvents.insert(event, at: 0)
        auditEvents = Array(auditEvents.prefix(Self.maxAuditEvents))
    }
}
