// FernletMeshSettings.swift
// FernletSocial/Mesh
//
// What Fernlet decides about its hangout's mesh, stated once for `ProximityHost.proximityMesh`: the app's store
// and the test target's host doubles all answer with it.

import FernletConnections
import ProximityKit

nonisolated extension ProximityMeshSettings {

    /// Fernlet's hangout: people are let in by holding the phones together (`friendWhenClose`), a search that
    /// finds nobody ends after five minutes, a request to join is declined after five (the owner's number), and
    /// a hangout nobody named gets two random words (``MeshNameGenerator``). The values ProximityKit held itself
    /// until 0.5.0.
    public static let fernlet = ProximityMeshSettings(
        policy: .friendWhenClose, searchGiveUpSeconds: 5 * 60, joinRequestSeconds: 5 * 60,
        newMeshName: { MeshNameGenerator.generate() })
}
