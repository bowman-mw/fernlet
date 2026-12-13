//
//  FernletStore+WorkoutShare.swift
//  Fernlet
//
//  Finished workouts over the nearby radio (2026-12-12): the store's half of the workout lane.
//

import FernletConnections
import FernletExchange
import FernletFoundation
import FernletSocial
import Foundation
import ProximityKit

extension FernletStore {

    /// The workout lane's manager: the recipe manager's twin, with its name rule and this device's one
    /// identity, on the lane's own radio.
    func makeWorkoutShareManager() -> ProximityRecipeShareManager {
        let manager = ProximityRecipeShareManager(
            workoutsFor: self,
            makeIdentity: { .fernletApp(namespace: $0) },
            acceptsWorkoutPacket: { Self.isSharedWorkoutPacket($0) })
        manager.nameDisclosureInputs = { [weak self] in self?.recipeNameDisclosureInputs() }
        return manager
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

    /// Re-derives who sees this device's name on both share radios, after the switch or the roster changed
    /// (SEC-L29).
    func refreshShareNameDisclosure() {
        recipeShareManager.refreshNameDisclosure()
        workoutShareManager.refreshNameDisclosure()
    }
}
