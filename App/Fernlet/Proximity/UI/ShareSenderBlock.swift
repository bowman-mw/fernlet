//
//  ShareSenderBlock.swift
//  Fernlet
//
//  Who sent a recipe or workout that waits for review, and the ••• menu that blocks them (owner's picks,
//  2026-12-19).
//

import FernletConnections
import FernletDomainModel
import FernletLook
import FernletSocial
import FernletUI
import Foundation
import ProximityKit
import SwiftUI

// MARK: - The sender

/// Who sent a share that waits for review, as its review shows them.
struct ReceivedShareSender: Equatable {
    /// The name to show; nil for someone nearby who showed none.
    let name: String?
    /// The key Block files them under; nil when the review has no Block.
    let blockKey: Data?
}

extension FernletStore {
    /// Who sent `share`, and whether its review can block them.
    func receivedShareSender(of share: PendingProximityRecipeShare) -> ReceivedShareSender {
        receivedShareSender(shownName: share.senderShownName, floor: share.senderDisplayName,
                            fingerprint: share.senderFingerprint, key: share.senderSigningPublicKey)
    }

    /// Who sent `share`, and whether its review can block them.
    func receivedShareSender(of share: PendingProximityWorkoutShare) -> ReceivedShareSender {
        receivedShareSender(shownName: share.senderShownName, floor: share.senderDisplayName,
                            fingerprint: share.senderFingerprint, key: share.senderSigningPublicKey)
    }

    /// A friend who showed no name keeps `floor` ("A friend"); anyone else without one is someone nearby.
    private func receivedShareSender(
        shownName: String?, floor: String, fingerprint: String?, key: Data?
    ) -> ReceivedShareSender {
        let isKept = proximityTrustVault.trustedPeers.contains { record in
            record.revokedAt == nil && fingerprint.map { IdentityService.fingerprintsMatch($0, record.fingerprint) } == true
        }
        return ReceivedShareSender(name: shownName ?? (isKept ? floor : nil), blockKey: key.flatMap(blockableShareKey))
    }

    /// `key` when a review offers to block it: someone who is not a kept friend, not blocked already, not in
    /// this person's household and not this phone. Never in a decoy, whose friends are not the real ones.
    private func blockableShareKey(_ key: Data) -> Data? {
        guard !key.isEmpty, !duressSessionActive, !isTrustedProximityPeer(signingPublicKey: key),
              !isBlockedProximitySigningKey(key),
              !IdentityService.fingerprintsMatch(IdentityService.fingerprint(of: key), meshNetworkManager.localFingerprint)
        else { return nil }
        if household.model.standing.isIn, let owner = household.deviceOwners[key],
           household.model.people.contains(where: { $0.member == owner }) { return nil }
        return key
    }
}

// MARK: - The menu

/// The ••• menu at the top right of a share's review, with Block in it, and the question Block asks first.
///
/// Laid over the review's header where Done would be, so it goes outside the header's own modifier. Nothing
/// is drawn for a sender with no ``ReceivedShareSender/blockKey``.
struct ShareSenderBlock: ViewModifier {
    /// What was shared, for the question's words.
    enum Subject {
        case recipe
        case workout
    }

    /// The sender; nil for a review nobody nearby sent (a card or a file).
    let sender: ReceivedShareSender?
    let subject: Subject
    /// Whether the menu is away: the share was just added.
    var isHidden = false
    /// Blocks the sender. The store drops their waiting shares, which closes the review.
    let onBlock: (Data) -> Void
    @State private var isAsking = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                if let sender, sender.blockKey != nil, !isHidden { menu(sender) }
            }
            .fernletPrompt(question, isPresented: $isAsking, presenting: sender?.blockKey, tone: .serious) { key in
                FernletPromptButton("Block", role: .destructive, identifier: "shareReview.block.confirm") { onBlock(key) }
                FernletPromptButton("Cancel", role: .cancel)
            } message: { _ in
                Text(message)
            }
    }

    private func menu(_ sender: ReceivedShareSender) -> some View {
        FernletMenu {
            FernletMenuButton(sender.name.map { Text("Block \($0)") } ?? Text("Block this person"), role: .destructive,
                              identifier: "shareReview.block") {
                isAsking = true
            } icon: {
                WorldSpriteView(sprite: WorldSprites.hand, scale: 2, tint: Color.terracottaInk)
            }
        } label: {
            SessionFramedSquare {
                Text(verbatim: "•••")
                    .font(FernletFramedFont.buttonSmall)
                    .foregroundStyle(WorldPalette.mossInk)
            }
        }
        .accessibilityLabel(sender.name.map { Text("Options for \($0)") } ?? Text("Options for this person"))
        .accessibilityIdentifier("shareReview.options")
        .padding(.trailing, 14)
        .padding(.top, 4)
    }

    private var question: Text {
        sender?.name.map { Text("Block \($0)?") } ?? Text("Block this person?")
    }

    private var message: LocalizedStringKey {
        switch (subject, sender?.name) {
        case (.recipe, let name?):
            "Blocking \(name) hides their content from you and yours from them. This recipe goes too. You can unblock them in Settings, under Friends & Blocks."
        case (.recipe, nil):
            "Blocking this person hides their content from you and yours from them. This recipe goes too. You can unblock them in Settings, under Friends & Blocks."
        case (.workout, let name?):
            "Blocking \(name) hides their content from you and yours from them. This workout goes too. You can unblock them in Settings, under Friends & Blocks."
        case (.workout, nil):
            "Blocking this person hides their content from you and yours from them. This workout goes too. You can unblock them in Settings, under Friends & Blocks."
        }
    }
}
