// MeshProblemCopy.swift
// Fernlet
//
// The sentence for each thing that can go wrong inside a hangout (`MeshNetworkManager.meshProblem`). ProximityKit
// wrote these four in English itself until 0.5.0, whatever the phone's language; it hands over a typed
// reason now, and the words are the app's, in the app's catalog. The English is ProximityKit's, unchanged.

import ProximityKit
import SwiftUI

/// The copy for a mesh problem, one sentence per reason, shown by the session alert
/// (``SessionPromptsModifier``). An exhaustive `switch`, so a reason ProximityKit adds is a build error here
/// until it has a sentence.
enum MeshProblemCopy {

    /// The sentence for one reason.
    ///
    /// - Parameter problem: What the mesh reported.
    /// - Returns: a `LocalizedStringKey`, never a `String`, which `Text` would draw verbatim.
    static func message(_ problem: MeshSessionProblem) -> LocalizedStringKey {
        switch problem {
        case .joinerNotLetIn:
            return "Couldn't let them in just now — ask them to try again."
        case .newKeyNotStarted:
            return "Couldn't start the new session key. Rejoining…"
        case .leftOutOfNewKey:
            return "You were excluded from the key rotation. Rejoining…"
        case .newKeyNotOpened:
            return "Couldn't join the new session key. Rejoining…"
        case .namespaceHasNoMesh:
            // Never for Fernlet, whose namespace states its mesh whole: an existing sentence, not one of its own.
            return "Something went wrong on this iPhone, so nothing was changed. Try again."
        }
    }
}
