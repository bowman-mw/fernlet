// ProximityMode+PolicyLabel.swift
// FernletConnections
//
// Fernlet's one conversion between the mode it persists and the word a connection runs under. Since
// ProximityKit 0.5.0 a coordinator has no modes: it takes a `ProximityConnectionPolicy`, whose `label` is
// the app's own word, written where the mode's name was. Fernlet's policies
// (FernletConnectionPolicies.swift) label themselves with a `ProximityMode`'s frozen raw value, `trainer`
// or `friend`, which `ProximityVocabularyGoldenTests` holds, so the audits and logs that keep one hold the
// bytes they always did.

import FernletDomainModel
import ProximityKit

nonisolated extension ProximityMode {

    /// The persisted mode a policy's label names, or nil for a label that names none.
    ///
    /// The label is free text to ProximityKit, so an unknown one is possible, and **it is never guessed**:
    /// a caller that got `trainer` for a word it does not know could remember a stranger as a coach. The app's
    /// `ConnectionInspector`, the one caller, files such a session as `ConnectionSessionLog` files a newer
    /// build's: the plain `friend` default with the word itself parked beside it. The trust vault is
    /// never handed a label at all: `ProximityTrustVault.trust(_:mode:)` takes a `ProximityMode`.
    ///
    /// - Parameter policyLabel: The label of the policy a coordinator ran under.
    public nonisolated init?(policyLabel: String) {
        self.init(rawValue: policyLabel)
    }
}
