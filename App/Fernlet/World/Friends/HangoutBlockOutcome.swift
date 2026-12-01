import FernletConnections
import Foundation
import ProximityKit
import SwiftUI

// State-map finding friend-record#1 (owner 2026-12-01, "ask to remove + honest copy"): blocking or
// reporting someone kept them in the hangout — the vault, the presence tags and the chat view moved,
// but nothing touched the mesh, so this phone's photos and messages still reached them until the
// person left. ProximityKit offers no one-sided drop: a removal is ASKED for, and with three or more
// people another member must second it. So a block or report of a current member now asks, and says
// what that means: with just the two of you the hangout ends at once; otherwise they stay until
// someone else agrees, and the person can leave now.

// MARK: - HangoutBlockOutcome

/// What blocking or reporting someone does to the hangout this phone is in.
///
/// Concurrency: an immutable value; main-actor callers only (it carries ProximityKit's participant row).
enum HangoutBlockOutcome: Equatable {
    /// They are not in a live hangout with this phone: nothing to ask.
    case notInHangout
    /// Just the two of you: asking to remove them ends the hangout.
    case hangoutEnds(MeshSessionParticipant)
    /// Three or more: the removal is asked for and waits for a second.
    case staysUntilSomeoneAgrees(MeshSessionParticipant)

    /// The decision.
    ///
    /// - Parameters:
    ///   - blockedFingerprint: The fingerprint of the person blocked or reported.
    ///   - participants: `MeshNetworkManager.sessionParticipants`, this device included.
    ///   - sessionLive: `MeshNetworkManager.isSessionLive`: an ended hangout keeps nobody.
    /// - Returns: The outcome.
    static func decide(
        blockedFingerprint: String, participants: [MeshSessionParticipant], sessionLive: Bool
    ) -> HangoutBlockOutcome {
        guard sessionLive else { return .notInHangout }
        let others = participants.filter { !$0.isLocal }
        guard let target = others.first(where: { IdentityService.fingerprintsMatch($0.fingerprint, blockedFingerprint) }) else {
            return .notInHangout
        }
        return others.count == 1 ? .hangoutEnds(target) : .staysUntilSomeoneAgrees(target)
    }
}

// MARK: - HangoutBlockNotice

/// "They stay until someone else in the hangout agrees" — shown after a block or report of someone in
/// a hangout of three or more, with Leave. Memory-only, and only for the mesh it was raised in.
struct HangoutBlockNotice: Equatable, Identifiable {
    /// A fresh id per notice, so a second block re-presents.
    let id = UUID()
    /// The name the person sees for whoever was blocked (never an identifier).
    let shownName: String
    /// The mesh the block happened in; another mesh never shows it.
    let meshID: UUID?
}

// MARK: - HangoutBlockNoticeAlert

/// Presents ``FernletStore/hangoutBlockNotice`` on a surface while `isActive`, with Leave hangout and
/// Stay. Hung on Hangout info, the hangout's messages, Home's hangout button and Friends & Blocks —
/// wherever a block or report of a hangout member can be made.
struct HangoutBlockNoticeAlert: ViewModifier {
    var store: FernletStore
    /// Whether this surface is the one on screen.
    var isActive = true

    private var manager: MeshNetworkManager { store.meshNetworkManager }

    /// The notice, while it is about the hangout this phone is still in.
    private var liveNotice: HangoutBlockNotice? {
        guard let notice = store.hangoutBlockNotice, manager.isInSession,
              notice.meshID == manager.currentMesh?.meshID else { return nil }
        return notice
    }

    func body(content: Content) -> some View {
        content.alert(
            Text(HangoutBlockNoticeCopy.title(liveNotice?.shownName ?? "")),
            isPresented: Binding(get: { isActive && liveNotice != nil },
                                 set: { if !$0 { store.hangoutBlockNotice = nil } }),
            presenting: liveNotice
        ) { _ in
            Button(role: .destructive) {
                store.hangoutBlockNotice = nil
                Task { await manager.leaveSessionAfterNotifyingPeers() }
            } label: {
                Text(HangoutBlockNoticeCopy.leave)
            }
            .accessibilityIdentifier("hangout.blockNotice.leave")
            Button(role: .cancel) {
                store.hangoutBlockNotice = nil
            } label: {
                Text(HangoutBlockNoticeCopy.stay)
            }
            .accessibilityIdentifier("hangout.blockNotice.stay")
        } message: { _ in
            Text(HangoutBlockNoticeCopy.message)
        }
    }
}

// MARK: - HangoutBlockNoticeCopy

/// The notice's words.
enum HangoutBlockNoticeCopy {

    /// "Sam is blocked"
    ///
    /// - Parameter name: The name shown for the blocked person.
    /// - Returns: The title.
    static func title(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "hangout.blockNotice.title", defaultValue: "\(name) is blocked",
            comment: "Alert title after blocking or reporting someone who is in the person's current in-person hangout of three or more people. The name is the blocked person's first name, or 'Someone nearby'."
        )
    }

    /// The sentence under the title.
    static var message: LocalizedStringResource {
        LocalizedStringResource(
            "hangout.blockNotice.message",
            defaultValue: "They stay until someone else in the hangout agrees. You can leave now.",
            comment: "Alert message after blocking someone in an in-person hangout of three or more: the blocked person stays in the hangout until another member agrees to remove them; the person can leave the hangout now."
        )
    }

    /// The button that leaves the hangout.
    static var leave: LocalizedStringResource {
        LocalizedStringResource(
            "hangout.blockNotice.leave", defaultValue: "Leave hangout",
            comment: "Destructive alert button: leave the in-person hangout now, after blocking someone in it."
        )
    }

    /// The button that keeps the person in the hangout.
    static var stay: LocalizedStringResource {
        LocalizedStringResource(
            "hangout.blockNotice.stay", defaultValue: "Stay",
            comment: "Cancel alert button: stay in the in-person hangout after blocking someone in it (they stay until another member agrees)."
        )
    }
}
