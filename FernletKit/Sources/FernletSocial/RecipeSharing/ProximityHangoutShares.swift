// ProximityHangoutShares.swift
// FernletSocial/RecipeSharing
//
// The hangout half of ``ProximityRecipeShareManager`` (owner, 2026-12-17): the rows for the people linked
// in a hangout, the send over the hangout's own link, and the door a share arriving over it comes in by.
// The mesh half is `HangoutShareExchange`; the rules a received share is held to are the manager's own,
// the very ones the nearby radio's shares pass.

import CryptoKit
import FernletDomainModel
import Foundation
import ProximityKit

// MARK: - The rows

extension ProximityRecipeShareManager {

    /// The feature a hangout row carries besides the workout one: what tells it from a radio row. Never on
    /// the air (a radio row's features are read off a record, whose tokens have no hyphen).
    nonisolated static let hangoutRowFeature = "hangout-link"

    /// The picker's row for a person linked in a hangout: an id that is a function of their fingerprint
    /// (so the row is the same one every time the list is read, and "Try again" finds it), the name they
    /// are linked under, and their verified fingerprint. It takes a workout: only a build that does
    /// advertises `shares`.
    static func hangoutRow(for person: HangoutShareExchange.Person) -> ProximityPairPeer {
        ProximityPairPeer(
            id: hangoutRowID(for: person.fingerprint),
            displayName: person.displayName.isEmpty ? person.fingerprint : person.displayName,
            fingerprint: person.fingerprint,
            features: [hangoutRowFeature, ProximityPairProfile.takesWorkoutsFeature])
    }

    /// Whether `row` is a person linked in a hangout, to be sent to over its link.
    static func isHangoutRow(_ row: ProximityPairPeer) -> Bool {
        row.features.contains(hangoutRowFeature)
    }

    /// A hangout row's id: the first sixteen bytes of a SHA-256 over a label and the fingerprint, with no
    /// state behind it. It names a row on this phone only and is never sent.
    nonisolated static func hangoutRowID(for fingerprint: String) -> UUID {
        let digest = Array(SHA256.hash(data: Data(("fernlet.hangout-share.row:" + fingerprint.lowercased()).utf8)))
        return UUID(uuid: (digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6], digest[7],
                           digest[8], digest[9], digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]))
    }

    /// The people linked in a hangout a share can reach now, as rows; none while the app's mesh is not
    /// built, no hangout is up, or a decoy is in force.
    public func hangoutRows() -> [ProximityPairPeer] {
        (hangoutShares?.reachablePeople() ?? []).map(Self.hangoutRow)
    }

    /// Whether the radio's `row` is one of `linked`, the people a hangout already lists: by the
    /// fingerprint its pairing verified, or by a friend tag its record carries that belongs to one of them
    /// (this epoch's or a neighbour's, the same tags that name the row).
    func isHangoutPerson(_ row: ProximityPairPeer, among linked: [HangoutShareExchange.Person]) -> Bool {
        guard !linked.isEmpty else { return false }
        var candidates = row.friendTags.compactMap { friendFingerprintsByTag[$0] }
        if let verified = row.fingerprint { candidates.append(verified) }
        return candidates.contains { candidate in
            linked.contains { IdentityService.fingerprintsMatch($0.fingerprint, candidate) }
        }
    }
}

// MARK: - Sending and receiving

extension ProximityRecipeShareManager {

    /// Sends `payload` to the hangout row `recipient` over the hangout's link, sealed, as one envelope.
    ///
    /// The share ends in exactly one ``lastShareOutcome``, as a radio's does; the previous one is cleared
    /// first. `sent` means handed to the link, never delivered. A person who left the hangout since the
    /// list was drawn ends it as `recipientUnavailable`, and a hand-over that failed as `sendIncomplete`.
    /// A body that the mesh's own encoding would take past what the other phone accepts is not sent.
    ///
    /// - Parameters:
    ///   - type: `.recipeShare` or `.workoutShare`.
    ///   - payload: The share's wire body, as the radio would send it.
    ///   - subject: The name this phone shows for what is shared.
    ///   - recipient: A row of ``hangoutRows()``.
    func sendOverHangout(
        _ type: PayloadType, _ payload: some Encodable, subject: String, to recipient: ProximityPairPeer
    ) {
        guard hangoutSending == nil else { return }
        lastSendWentOverHangout = true
        hangoutOutcome = nil
        hangoutSendSerial += 1
        let serial = hangoutSendSerial
        let name = recipient.displayName
        guard let exchange = hangoutShares, let fingerprint = recipient.fingerprint,
              exchange.reachablePeople().contains(where: { IdentityService.fingerprintsMatch($0.fingerprint, fingerprint) })
        else {
            recordDiagnostic("Share over the hangout failed: \(name) is no longer linked.")
            finishHangoutSend(serial, to: recipient, subject: subject, result: .notSent(.recipientUnavailable))
            return
        }
        guard Self.fitsOneHangoutEnvelope(payload, type: type) else {
            recordDiagnostic("Share over the hangout to \(name) was not sent: more than the other phone takes.")
            finishHangoutSend(serial, to: recipient, subject: subject, result: .notSent(.interrupted))
            return
        }
        hangoutSending = recipient
        recordDiagnostic("Sending \(subject) to \(name) over the hangout.")
        // The exchange is held weakly here and strongly by the app's mesh composition, which the store
        // that owns this manager keeps for the process; the task's handle is not kept, and it ends after
        // one send.
        Task { @MainActor [weak self, weak exchange] in
            let handedOver = await exchange?.send(type, payload, to: fingerprint) ?? false
            guard let self else { return }
            self.recordDiagnostic(handedOver
                ? "Sent \(subject) to \(name) over the hangout."
                : "Share over the hangout failed while sending to \(name).")
            self.finishHangoutSend(
                serial, to: recipient, subject: subject, result: handedOver ? .sent : .notSent(.sendIncomplete))
        }
    }

    /// Publishes how share number `serial` over a hangout's link ended, unless a newer one has begun or a
    /// wipe forgot it.
    private func finishHangoutSend(
        _ serial: Int, to recipient: ProximityPairPeer, subject: String, result: ProximityPairSendOutcome.Result
    ) {
        guard serial == hangoutSendSerial, lastSendWentOverHangout else { return }
        hangoutSending = nil
        hangoutOutcome = ProximityPairSendOutcome(
            recipientID: recipient.id, recipientName: recipient.displayName, subject: subject, result: result)
    }

    /// Drops the hangout share under way and the last one's outcome (a privacy wipe). A send already
    /// handed to the link is not recalled; its ending is no longer published.
    func forgetHangoutSends() {
        hangoutSendSerial += 1
        hangoutSending = nil
        hangoutOutcome = nil
        lastSendWentOverHangout = false
    }

    /// Whether `payload`, encoded as the mesh encodes a feature's payload (a plain `JSONEncoder`, which
    /// escapes each `/`), is within what the other phone's size gate takes for `type`. The radio's own
    /// send writes a workout with its slashes plain, so a packet at the very top of its bound fits there
    /// and not here.
    static func fitsOneHangoutEnvelope(_ payload: some Encodable, type: PayloadType) -> Bool {
        guard let bytes = try? JSONEncoder().encode(payload).count else { return false }
        switch type {
        case .workoutShare: return bytes <= ProximityWorkoutSharePayload.maxWireBytes
        default: return bytes <= ProximityRecipeSharePayload.maxWireBytes
        }
    }

    /// A share that arrived over a hangout's link and passed the exchange's gates (no decoy, the nearby
    /// shares switch on, a linked and unblocked sender): on to the lane's inbound rules, the ones a
    /// radio's share passes, and the same queue. The app sets this as the exchange's sink.
    ///
    /// - Parameters:
    ///   - type: `.recipeShare` or `.workoutShare`; anything else is ignored.
    ///   - senderName: The sender's name, raw.
    ///   - plaintext: The opened body, not yet read.
    ///   - peer: The sender's verified identity.
    public func receiveHangoutShare(
        _ type: PayloadType, senderName: String, plaintext: Data, from peer: ProximityCoordinator.PeerIdentity
    ) {
        // A hangout's members meet under their own identities, so the key is one they will show again.
        receive(type, senderName: senderName, plaintext: plaintext, from: peer, keyLasts: true)
    }
}
