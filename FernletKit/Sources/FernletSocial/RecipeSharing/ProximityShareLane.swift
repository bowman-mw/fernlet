// ProximityShareLane.swift
// FernletSocial/RecipeSharing
//
// The workout half of ``ProximityRecipeShareManager`` (2026-12-12): the lane, the send, the inbound
// rules and the English that names a workout. The manager's own file keeps the recipe's sentences and
// nothing else, because `FernletFeatureGoldenTests` 31e freezes every sentence spelled there.

import FernletConnections
import FernletDomainModel
import Foundation
import ProximityKit

/// What one ``ProximityRecipeShareManager`` shares. A recipe manager never reads a workout and a workout
/// manager never reads a recipe.
public nonisolated enum ProximityShareLane: Equatable, Sendable {
    /// Recipes: the payload `fernlet.recipe.share.v1`.
    case recipe
    /// Workouts: the payload `fernlet.workout.share.v1`, on a radio of its own.
    case workout

    /// The one payload the lane sends and accepts.
    var payloadType: PayloadType {
        switch self {
        case .recipe: return .recipeShare
        case .workout: return .workoutShare
        }
    }
}

// MARK: - Sending and receiving

extension ProximityRecipeShareManager {

    /// Sends a workout to the picked row: the token `fernlet.workout.share.v1`, the summary `Workout
    /// share` over the exercise count, and the payload's JSON. Does nothing on the recipe lane.
    ///
    /// - Parameters:
    ///   - payload: The workout, as its packet.
    ///   - title: The name this phone shows the sender. It stays here; the packet carries the workout's own.
    ///   - exerciseCount: How many exercises it has.
    ///   - recipient: The row it goes to.
    public func sendWorkoutShare(
        _ payload: ProximityWorkoutSharePayload, title: String, exerciseCount: Int, to recipient: ProximityPairPeer
    ) {
        guard lane == .workout else { return }
        pairSession.send(
            ProximityPairSession.Outgoing(
                payloadTypeToken: PayloadType.workoutShare.rawValue,
                // DO NOT LOCALIZE "Workout share": it is signed into the envelope and shown by the other
                // phone's Connection Inspector, as "Recipe share" is.
                summary: PayloadSummary(title: "Workout share", subtitle: nil, itemCount: exerciseCount),
                subject: title,
                encode: { try JSONEncoder().encode(payload) }
            ),
            to: recipient)
    }

    /// The workout lane's inbound rules: the size gate before any decoding, the format and version, the
    /// app's own check of the packet, then the rate limit and the queue both lanes share.
    func receiveWorkout(
        _ envelope: ProximityIdentityEnvelope, plaintext: Data, from peer: ProximityCoordinator.PeerIdentity?
    ) {
        let senderName = ProximityDisplayName.peerDisplayName(envelope.senderDisplayName, in: namespace)
        guard plaintext.count <= ProximityWorkoutSharePayload.maxWireBytes else {
            recordDiagnostic("Dropped an oversized workout share from \(senderName).")
            return
        }
        guard let payload = try? JSONDecoder().decode(ProximityWorkoutSharePayload.self, from: plaintext),
              payload.format == ProximityWorkoutSharePayload.wireFormat,
              payload.version == ProximityWorkoutSharePayload.wireVersion,
              payload.packetData.count <= ProximityWorkoutSharePayload.maxPacketBytes,
              acceptsWorkoutPacket(payload.packetData) else {
            recordDiagnostic("Dropped a workout share this Fernlet can't read from \(senderName).")
            return
        }
        switch admitSender(of: envelope, from: peer, waiting: pendingWorkoutShares.count) {
        case .accepted(let now):
            queue(PendingProximityWorkoutShare(
                senderDisplayName: senderName, senderFingerprint: peer?.fingerprint, receivedAt: now, payload: payload))
            recordDiagnostic("Received workout share from \(senderName).")
        case .rateLimited:
            recordDiagnostic("Rate-limited workout share from \(senderName).")
        case .queueFull:
            recordDiagnostic("Dropped workout share from \(senderName): queue full.")
        }
    }
}

// MARK: - The English the workout lane shows

extension ProximityRecipeShareManager {

    /// The status line for `status` on `lane`.
    static func sendState(for status: ProximityPairSession.Status, lane: ProximityShareLane) -> SendState {
        guard lane == .workout, case .failed(let failure) = status else { return sendState(for: status) }
        return .failed(message: workoutStatusMessage(for: failure))
    }

    /// A failed workout share's sentence: its own where the recipe's says "recipe", else the recipe's.
    private static func workoutStatusMessage(for failure: ProximityPairSession.Status.Failure) -> String {
        switch failure {
        case .searchRefusedWhilePaired(let name): return FernletSocialCopy.WorkoutShare.pairedAlready(name)
        case .connectingToAnother: return FernletSocialCopy.WorkoutShare.connectingToAnother
        case .pairedWithAnother(let name): return FernletSocialCopy.WorkoutShare.pairedWithAnother(name)
        case .duplicateSend, .sendFailed: return FernletSocialCopy.WorkoutShare.couldNotSend
        case .recipientUnavailable, .noAnswer, .couldNotConnect: return statusMessage(for: failure)
        }
    }

    /// The diagnostics line for `event` on `lane`.
    static func diagnostic(for event: ProximityPairSession.Event, lane: ProximityShareLane) -> String {
        switch lane {
        case .recipe: return diagnostic(for: event)
        case .workout: return workoutDiagnostic(for: event)
        }
    }

    /// A workout share's diagnostics line: its own where the recipe's names a recipe, else the recipe's.
    private static func workoutDiagnostic(for event: ProximityPairSession.Event) -> String {
        switch event {
        case .discoveryStarted: return "Workout share discovery started."
        case .discoveryStopped: return "Workout share discovery stopped."
        case .discoveryRefreshed: return "Workout share discovery refreshed."
        case .listeningWillRetry: return "Workout share radio failed to start — listening will retry on the next app event."
        case .radioDidNotStart(let error): return "The workout share radio could not start: \(error)"
        case .recipientUnavailable(let name): return "Workout share failed: \(name) is no longer available."
        case .couldNotConnect(let name):
            return "Workout share to \(name) ended before sending: the connection closed during setup."
        case .sendFailed(let name): return "Workout share failed while sending to \(name)."
        case .turnedAway(let name): return "Turned away \(name) — workout sharing links two Fernlets at a time."
        case .channelOpened(let name): return "Secure workout-share channel opened with \(name)."
        case .closedToOthers(let name): return "Workout sharing closed to others while paired with \(name)."
        case .confirming: return "Workout share recipient verified; confirming selected recipient."
        case .reopened: return "Workout sharing reopened to nearby Fernlets."
        case .radioFailed, .searchSkippedWhilePaired, .connecting, .connectingToAnother, .sendRefusedWhilePaired,
             .noAnswer, .sending, .duplicateSendRefused, .completionNotCounted, .sent, .outcomeSuperseded,
             .discovered, .lost, .disconnected, .verified, .droppedStalled:
            return diagnostic(for: event)
        }
    }
}
