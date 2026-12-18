//
//  FernletStore+WorkoutShare.swift
//  Fernlet
//
//  Finished workouts to and from someone nearby (2026-12-12): the store's half. Since 2026-12-17 they ride
//  the recipe share manager and its one radio, and go to a person linked in a hangout over the hangout's
//  own link; the radio of their own they had for five days is retired.
//

import FernletConnections
import FernletDomainModel
import FernletExchange
import FernletFoundation
import FernletSocial
import Foundation
import ProximityKit

extension FernletStore {

    /// Wires the hangout's link for recipe and workout shares (2026-12-17): never in a decoy either way;
    /// a share somebody else began is taken only with the nearby-shares switch on and setup done, the
    /// terms the radio's listener runs on; and what arrives goes to the share manager, through the rules
    /// a radio's share passes. The manager lists the people linked from then on.
    func wireHangoutShares(_ exchange: HangoutShareExchange) {
        exchange.isEnabledProvider = { [weak self] in self.map { !$0.duressSessionActive } ?? false }
        exchange.takesSharesProvider = { [weak self] in
            self.map { $0.settings.allowNearbyRecipeShares && !$0.onboardingInProgress } ?? false
        }
        exchange.onShare = { [weak self] type, senderName, plaintext, peer in
            self?.recipeShareManager.receiveHangoutShare(type, senderName: senderName, plaintext: plaintext, from: peer)
        }
        recipeShareManager.hangoutShares = exchange
    }

    /// Whether `data` is a workout the review sheet can open: a packet no larger than a Messages card's,
    /// that decodes, and that one person shared with another. A trainer's plan is not one, so a plan
    /// can't reach the training calendar through this radio.
    static func isSharedWorkoutPacket(_ data: Data) -> Bool {
        guard data.count <= ExchangeLimits.maxMessagePacketBytes else { return false }
        do {
            return try WorkoutPlanExchangePacket.decode(data).sharedWorkout != nil
        } catch {
            // The error's kind only: nothing of what arrived.
            FernletAuditLog.log("workoutShare.packet.refused", context: ["error": String(describing: type(of: error))])
            return false
        }
    }

    /// The packet inside a waiting share. It passed ``isSharedWorkoutPacket(_:)`` when it arrived.
    static func sharedWorkoutPacket(in share: PendingProximityWorkoutShare) -> WorkoutPlanExchangePacket? {
        do {
            return try WorkoutPlanExchangePacket.decode(share.payload.packetData)
        } catch {
            FernletAuditLog.log("workoutShare.packet.unreadable", context: ["error": String(describing: type(of: error))])
            return nil
        }
    }

    /// Re-derives who sees this device's name on the share radio, after the switch or the roster changed
    /// (SEC-L29).
    func refreshShareNameDisclosure() {
        recipeShareManager.refreshNameDisclosure()
    }
}
