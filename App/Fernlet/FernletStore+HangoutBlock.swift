// FernletStore+HangoutBlock.swift
// Fernlet
//
// State-map finding friend-record#1 (owner 2026-12-01, "ask to remove + honest copy"): a block or a
// report (Friends & Blocks, Hangout info's Block — which ProximityKit's `block(_:)` routes to
// `blockProximityPeer` — and a report from a hangout's messages or photos) of someone in the live
// hangout also asks the hangout to remove them, and the mesh's doors are re-narrowed at once.

import Foundation
import FernletConnections
import ProximityKit

extension FernletStore {

    /// After a block or report: re-runs the run policy so the mesh's join doors and dial-proof list
    /// drop the person now rather than at the next edge, and — when they are in this phone's live
    /// hangout — asks the hangout to remove them (``HangoutBlockOutcome``). With just the two of you
    /// that ends the hangout; with three or more the removal waits for a second, and
    /// ``hangoutBlockNotice`` says so, with Leave.
    ///
    /// - Parameter signingPublicKey: The blocked or reported person's signing key.
    func askHangoutToRemoveBlockedPerson(signingPublicKey: Data) {
        _ = reapplyProximityRunPolicy()
        let manager = meshNetworkManager
        let outcome = HangoutBlockOutcome.decide(
            blockedFingerprint: IdentityService.fingerprint(of: signingPublicKey),
            participants: manager.sessionParticipants, sessionLive: manager.isSessionLive
        )
        switch outcome {
        case .notInHangout:
            return
        case .hangoutEnds(let participant):
            manager.proposeRemoval(of: participant)
        case .staysUntilSomeoneAgrees(let participant):
            manager.proposeRemoval(of: participant)
            hangoutBlockNotice = HangoutBlockNotice(
                shownName: PeerNameDisplay.shown(participant.displayName, fingerprint: participant.fingerprint, in: .fernlet),
                meshID: manager.currentMesh?.meshID
            )
        }
    }
}
