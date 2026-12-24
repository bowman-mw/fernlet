import SwiftUI
import UIKit
import FernletDomainModel
import FernletFoundation
import ProximityKit
import FernletConnections
import FernletSocial
import AppServices
import FernletUI
import FernletProximityUI

/// The session's interruptive prompts: the join requests (`b3-join-request`), the session alert (a
/// refused routed share, or the mesh's own notice), the removal-proposal alert, and the "End hangout?"
/// confirmation (the person sees a session as a hangout, form answer 33; World Friends spec §2).
///
/// They used to hang off the disposable camera alone, which was the Friends tab's whole surface during
/// a session. The World build shows the album there and puts the camera behind a button, so the same
/// modifier now rides every surface a session can be seen from — Home's session button, the Friends
/// panel, the camera — each passing `isActive` only while it is the one on screen, so exactly one
/// presenter asks at a time and none asks from under a cover.
///
/// Applied as one modifier so the ordering of the admission sheet, the mesh-error alert, the removal
/// alert and the end-session confirmation is identical to the inline version it replaced. State stays
/// in the host; this only presents it. Every other surface is the root's
/// (``SessionAdmissionPromptHost``, state-map finding hangout-session#1), which each of these hosts
/// stands aside for while it is active.
struct SessionPromptsModifier: ViewModifier {
    let manager: MeshNetworkManager
    /// The session photos, whose own trouble (a spent film, a photo that couldn't be kept) shares the alert.
    let photos: MeshSessionPhotos
    /// Whether this host is the surface on screen; a host that is not presents nothing.
    var isActive = true
    @Binding var activeRemovalProposal: MeshRemovalProposalPayload?
    @Binding var leaveSessionConfirm: Bool
    /// "End hangout" in the confirmation: the host's leave (the camera develops first).
    let onConfirmEnd: () -> Void
    /// Where this host reports that it is the surface on screen, so the root's own join question
    /// (``SessionAdmissionPromptHost``) asks only while no surface host does. Absent outside the root
    /// (a test host), in which case nothing is reported.
    @Environment(SessionAdmissionHostRegistry.self) private var admissionHosts: SessionAdmissionHostRegistry?
    /// This host's id in ``admissionHosts``.
    @State private var hostID = UUID()

    /// The session alert's sentence: a refused routed share forks its frozen cause into localized
    /// copy (P5 review finding 5), and so does a mesh problem; a photo's trouble comes worded.
    private var sessionAlertMessage: Text {
        if let refusal = manager.routedShareRefusal {
            return Text(RoutedShareRefusalCopy.message(refusal))
        }
        if let problem = manager.meshProblem {
            return Text(MeshProblemCopy.message(problem))
        }
        return Text(verbatim: photos.captureProblem ?? "")
    }

    /// Whether the session has anything to say.
    private var hasSessionAlert: Bool {
        manager.routedShareRefusal != nil || manager.meshProblem != nil || photos.captureProblem != nil
    }

    /// Dismisses only the notice that was on screen, the first of the three ``sessionAlertMessage`` reads, so one
    /// written behind it is presented next rather than swallowed by one tap.
    private func dismissSessionAlert() {
        if manager.routedShareRefusal != nil {
            manager.clearRoutedShareRefusal()
        } else if manager.meshProblem != nil {
            manager.clearMeshProblem()
        } else {
            photos.clearCaptureProblem()
        }
    }

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(
                get: { isActive && !manager.pendingAdmissionRequests.isEmpty && manager.currentMesh != nil },
                set: { isPresented in
                    if !isPresented {
                        manager.pendingAdmissionRequests.forEach { manager.declineAdmission($0) }
                    }
                }
            )) {
                SessionAdmissionSheet(manager: manager)
            }
            .onChange(of: isActive, initial: true) { _, active in admissionHosts?.setActive(hostID, active) }
            .onDisappear { admissionHosts?.setActive(hostID, false) }
            .fernletPrompt(RoutedShareRefusalCopy.title, isPresented: Binding(
                get: { isActive && hasSessionAlert },
                set: { if !$0 { dismissSessionAlert() } }
            ), tone: .problem) {
                FernletPromptButton("OK", role: .cancel)
            } message: {
                sessionAlertMessage
            }
            .modifier(SessionRemovalPromptsModifier(
                manager: manager,
                isActive: isActive,
                activeRemovalProposal: $activeRemovalProposal,
                leaveSessionConfirm: $leaveSessionConfirm,
                onConfirmEnd: onConfirmEnd
            ))
    }
}

/// The two destructive session prompts: seconding a removal proposal, and ending the session.
struct SessionRemovalPromptsModifier: ViewModifier {
    let manager: MeshNetworkManager
    var isActive = true
    @Binding var activeRemovalProposal: MeshRemovalProposalPayload?
    @Binding var leaveSessionConfirm: Bool
    let onConfirmEnd: () -> Void

    func body(content: Content) -> some View {
        content
            .fernletPrompt(
                activeRemovalProposal.map {
                    "Remove \(PeerNameDisplay.shown($0.targetDisplayName, fingerprint: $0.targetFingerprint, in: .fernlet))?"
                } ?? "Remove participant?",
                isPresented: Binding(get: { isActive && activeRemovalProposal != nil },
                                     set: { if !$0 { activeRemovalProposal = nil } }),
                presenting: activeRemovalProposal, tone: .serious
            ) { proposal in
                if manager.canSecondRemoval(proposal) {
                    FernletPromptButton("Second Removal", role: .destructive) {
                        manager.secondRemoval(proposal)
                        activeRemovalProposal = nil
                    }
                }
                FernletPromptButton("Not Now", role: .cancel) {
                    activeRemovalProposal = nil
                }
            } message: { proposal in
                Text("\(PeerNameDisplay.shown(proposal.proposerDisplayName, fingerprint: proposal.proposerFingerprint, in: .fernlet)) asked to remove \(PeerNameDisplay.shown(proposal.targetDisplayName, fingerprint: proposal.targetFingerprint, in: .fernlet)) from this hangout. A different participant must second the decision.")
            }
            .fernletPrompt("End hangout?", isPresented: $leaveSessionConfirm, tone: .ask) {
                FernletPromptButton("End hangout", role: .destructive) { onConfirmEnd() }
                FernletPromptButton("Cancel", role: .cancel)
            } message: {
                Text("You will stop sharing with everyone in this hangout.")
            }
    }
}

/// The next removal proposal a host should ask about: the newest one somebody else made, or nil while
/// one is already up.
enum SessionRemovalQueue {
    /// - Parameters:
    ///   - current: The proposal the host is asking about now, if any.
    ///   - pending: The manager's pending proposals.
    ///   - localFingerprint: This device's fingerprint (its own proposals are never asked back).
    static func next(current: MeshRemovalProposalPayload?, pending: [MeshRemovalProposalPayload],
                     localFingerprint: String) -> MeshRemovalProposalPayload? {
        guard current == nil else { return current }
        return pending.last { $0.proposerFingerprint != localFingerprint }
    }
}
