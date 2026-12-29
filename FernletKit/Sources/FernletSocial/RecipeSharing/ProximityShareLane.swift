// ProximityShareLane.swift
// FernletSocial/RecipeSharing
//
// The workout half of ``ProximityRecipeShareManager`` (2026-12-12): the lane, the send, the inbound
// rules and the English that names a workout. The manager's own file keeps the recipe's sentences and
// nothing else, because `FernletFeatureGoldenTests` 31e freezes every sentence spelled there.
//
// Since 2026-12-17 both lanes are one manager on one radio: the lane is what a share is, no longer which
// manager and radio carry it. The radio's record says a phone takes a workout
// (`ProximityPairProfile.takesWorkoutsFeature`), and a workout is offered only to a row that says so.

import FernletConnections
import FernletDomainModel
import Foundation
import ProximityKit

/// What a nearby share is: a share sheet is open on one, a send is of one, and each has its own inbound
/// rules, queue and sentences. Both ride the one ``ProximityRecipeShareManager`` and its one radio.
public nonisolated enum ProximityShareLane: Hashable, Sendable {
    /// Recipes: the payload `fernlet.recipe.share.v1`.
    case recipe
    /// Workouts: the payload `fernlet.workout.share.v1`, to a phone whose record says it takes one.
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

    /// The picker's rows for `lane`: the people linked in a hangout first, then the radio's rows, leaving
    /// out one that is a person the hangout already lists, so nobody shows twice. A workout's list keeps
    /// only the radio rows whose record says the phone takes one: a Fernlet from before 2026-12-17 would
    /// drop it unread, and the sender would be told "Sent".
    ///
    /// - Parameter lane: What the sheet shares.
    public func nearbyRecipients(for lane: ProximityShareLane) -> [ProximityPairPeer] {
        let linked = hangoutShares?.reachablePeople() ?? []
        let radio = pairSession.nearbyPeers.filter { row in
            (lane == .recipe || row.features.contains(ProximityPairProfile.takesWorkoutsFeature))
                && !isHangoutPerson(row, among: linked)
        }
        return linked.map(Self.hangoutRow) + radio
    }

    /// Sends a workout to the picked row: the token `fernlet.workout.share.v1`, the summary `Workout
    /// share` over the exercise count, and the payload's JSON. Nothing goes to a radio row whose record
    /// does not say it takes one (the list never shows such a row); a row that is a person linked in a
    /// hangout is sent to over the hangout's link.
    ///
    /// - Parameters:
    ///   - payload: The workout, as its packet.
    ///   - title: The name this phone shows the sender. It stays here; the packet carries the workout's own.
    ///   - exerciseCount: How many exercises it has.
    ///   - recipient: The row it goes to.
    public func sendWorkoutShare(
        _ payload: ProximityWorkoutSharePayload, title: String, exerciseCount: Int, to recipient: ProximityPairPeer
    ) {
        if Self.isHangoutRow(recipient) {
            sendLane = .workout
            sendOverHangout(.workoutShare, payload, subject: title, to: recipient)
            return
        }
        guard recipient.features.contains(ProximityPairProfile.takesWorkoutsFeature) else { return }
        sendLane = .workout
        lastSendWentOverHangout = false
        pairSession.send(
            ProximityPairSession.Outgoing(
                payloadTypeToken: PayloadType.workoutShare.rawValue,
                // DO NOT LOCALIZE "Workout share": it is signed into the envelope and shown by the other
                // phone's Connection Inspector, as "Recipe share" is.
                summary: PayloadSummary(title: "Workout share", subtitle: nil, itemCount: exerciseCount),
                subject: title,
                encode: { try payload.wireData() }
            ),
            to: recipient)
    }

    /// The workout lane's inbound rules: the size gate before any decoding, the format and version, the
    /// app's own check of the packet, then the rate limit and the queue both lanes share.
    func receiveWorkout(
        senderName rawSenderName: String, plaintext: Data, from peer: ProximityCoordinator.PeerIdentity?,
        keyLasts: Bool
    ) {
        let senderName = ProximityDisplayName.peerDisplayName(rawSenderName, in: namespace)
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
        switch admitSender(named: rawSenderName, from: peer, waiting: pendingWorkoutShares.count) {
        case .accepted(let now):
            queue(PendingProximityWorkoutShare(
                senderDisplayName: senderName, senderFingerprint: peer?.fingerprint,
                senderShownName: shownName(rawSenderName, of: peer),
                senderSigningPublicKey: keyLasts ? peer?.signingPublicKey : nil, receivedAt: now, payload: payload))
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
