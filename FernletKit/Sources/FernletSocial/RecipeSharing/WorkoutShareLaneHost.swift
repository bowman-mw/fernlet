// WorkoutShareLaneHost.swift
// FernletSocial/RecipeSharing
//
// The workout lane's host (2026-12-12): the app's own, under the namespace whose pair radio is the
// workout lane's. Everything a connection asks of a host is forwarded to the app's.

import FernletConnections
import Foundation
import ProximityKit

/// Forwards every `ProximityHost` requirement to `base`, changing only the namespace.
///
/// The manager holds this strongly and the app's store holds the manager, so `base` is weak: no cycle.
/// A pair session holds its host `unowned` but pins it for each task it spawns. Here that pins this
/// object and not the store, so a task that outlives the store reads the answers below, and every one of
/// them refuses: each key is blocked, revoked and untrusted.
final class WorkoutShareLaneHost: ProximityHost {
    private weak var base: (any ProximityHost)?
    private let makeIdentity: @MainActor (ProximityNamespace) -> IdentityService

    /// The app's namespace with the workout lane's pair radio (`forWorkoutShares()`).
    let proximityNamespace: ProximityNamespace
    /// The app's root and install binding, which a host answers the same for its whole life.
    let proximitySupportDirectory: URL
    let proximityInstallBinding: any ProximityInstallBinding

    /// The lane's host over the app's.
    ///
    /// - Parameters:
    ///   - base: The app's host.
    ///   - makeIdentity: The app's identity factory, handed the lane's namespace: a pair session refuses
    ///     an identity of any other. Its rows are the app identity's own, so "Delete everything" and the
    ///     backup escrow see one identity.
    init(base: any ProximityHost, makeIdentity: @escaping @MainActor (ProximityNamespace) -> IdentityService) {
        self.base = base
        self.makeIdentity = makeIdentity
        proximityNamespace = base.proximityNamespace.forWorkoutShares()
        proximitySupportDirectory = base.proximitySupportDirectory
        proximityInstallBinding = base.proximityInstallBinding
    }

    var proximityDisplayName: String { base?.proximityDisplayName ?? "" }
    var proximityFallbackDisplayName: String { base?.proximityFallbackDisplayName ?? "" }

    func isBlockedFingerprint(_ fingerprint: String) -> Bool { base?.isBlockedFingerprint(fingerprint) ?? true }
    func blockProximityPeer(signingPublicKey: Data) { base?.blockProximityPeer(signingPublicKey: signingPublicKey) }

    /// The mesh's two stores. A pair session opens neither.
    var meshSessionStorage: MeshSessionStorageScope {
        base?.meshSessionStorage ?? .production(
            for: proximityNamespace, directory: proximitySupportDirectory, installBinding: proximityInstallBinding)
    }
    var meshRoutedStorage: MeshRoutedStorageScope {
        base?.meshRoutedStorage ?? .production(
            for: proximityNamespace, directory: proximitySupportDirectory, installBinding: proximityInstallBinding)
    }
    var meshRoutedTypeEntries: [MeshRoutedTypeEntry] { base?.meshRoutedTypeEntries ?? [] }

    func makeProximityTrustPolicy() -> any ProximityTrustPolicy { base?.makeProximityTrustPolicy() ?? RefuseEveryone() }
    func makeProximityRangingProvider() -> any RangingProvider {
        base?.makeProximityRangingProvider() ?? NoopRangingProvider()
    }
    func makeProximityIdentity() -> IdentityService { makeIdentity(proximityNamespace) }
}

/// The trust policy once the app's store is gone: nobody passes.
private final class RefuseEveryone: ProximityTrustPolicy {
    func isRevokedProximitySigningKey(_ publicKey: Data) -> Bool { true }
    func isBlockedProximitySigningKey(_ publicKey: Data) -> Bool { true }
    func isTrustedProximityPeer(signingPublicKey: Data) -> Bool { false }
    func recordSessionAudit(_ audit: ProximitySessionAudit) {}
}
