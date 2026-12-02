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

    /// After a block or report: re-runs the run policy so the mesh's join doors, dial-proof list and
    /// barred keys drop the person now rather than at the next edge, and — when they are in this
    /// phone's live hangout — asks the hangout to remove them (``HangoutBlockOutcome``). With just the
    /// two of you that ends the hangout; with three or more this phone drops them at once
    /// (`MeshNetworkManager.removeLocally(_:)`, ProximityKit 0.2.1) while the hangout's removal waits for
    /// a second, and ``hangoutBlockNotice`` says so, with Leave.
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
            // The removal is asked for FIRST (it names a participant this phone still lists), then
            // ProximityKit 0.2.1 drops them from this phone at once: the live link is cut and their next
            // introduction refused here. The others keep them until someone agrees, as the notice says.
            // A final pair is never removed locally: its proposal IS the ending, and the signed
            // termination needs the link.
            manager.proposeRemoval(of: participant)
            manager.removeLocally(participant)
            hangoutBlockNotice = HangoutBlockNotice(
                shownName: PeerNameDisplay.shown(participant.displayName, fingerprint: participant.fingerprint, in: .fernlet),
                meshID: manager.currentMesh?.meshID
            )
        }
    }
}

extension MeshNetworkManager {

    /// Leaves the hangout this phone holds the right way for where it stands (ProximityKit 0.2.1): a
    /// session a record already ended (`endedSessionState`) is left quietly, since there is nobody left
    /// to tell and the signed leave would emit a fresh departure for it; a running one, or one whose
    /// search gave up, is left with the signed departure/termination its peers wait for.
    func leaveHangout() async {
        if endedSessionState != nil {
            // The one silent teardown outside the seams (ProximityRunSeamsTests names this home): an
            // ended session's ending is already signed or verified, so there is nothing to send.
            self.leaveSession()
        } else {
            await leaveSessionAfterNotifyingPeers()
        }
    }
}
