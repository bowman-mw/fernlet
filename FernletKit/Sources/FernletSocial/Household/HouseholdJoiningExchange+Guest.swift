// HouseholdJoiningExchange+Guest.swift
// FernletSocial/Household
//
// Household step 2c, part 2: the asked phone's side of joining. An ask is shown (or, on a phone already in a
// household, shown to its person only and never answered); the person's yes is sent; the hand-over becomes a replica, checked to
// hold the host and to name the member the ask said, and the person's empty shelf is made before anything is
// consented to; the consent is written here, from what this phone knows and was handed, and signed; the signed
// statement puts this phone in.

import FernletCrypto
import FernletFoundation
import FernletHousehold
import Foundation
import ProximityKit

extension HouseholdJoiningExchange {

    // MARK: - The person's answer (the app's)

    /// The person's answer to ask `id`: Join (with the name and look they join with and, when the app has one, a
    /// mark of their iCloud account) or Not now. A phone in another household sends nothing at all, so a Not now
    /// (a person's, after a while) and no answer leave the asker seeing the same: Not yet. Whether it was sent.
    ///
    /// - Parameters:
    ///   - id: The ask.
    ///   - joins: Join (true) or Not now (false).
    ///   - person: With Join: who joins.
    ///   - account: With Join: the account mark, opaque here.
    public func answer(_ id: UUID, joins: Bool, as person: HouseholdJoinPerson?, account: Data?) -> Bool {
        guard isEnabled else { return false }
        sweep()
        guard let guest = guests[id], case .asked = guest.step else { return false }
        guard joins else {
            send(.answer(.notYet, id: id), to: guest.host)
            endGuest(id, tell: false)
            return true
        }
        guard !isInAHousehold else {
            endGuest(id, tell: false)
            return false
        }
        let yes = person.map { HouseholdJoinAnswer.yes($0, account: account) }
        guard let yes, yes.isWellFormed else { return false }
        // The step moves before the message goes, so the hand-over it brings always finds it.
        guests[id]?.step = .answered
        guard send(.answer(yes, id: id), to: guest.host) else {
            guests[id]?.step = .asked
            return false
        }
        return true
    }

    /// Takes back every yes this phone gave and has not signed yet, because its person began something else. Nothing
    /// is sent: the asker sees what they see when nobody answers. Whether none is left; a signed one may be in already.
    public func takeBackYes() -> Bool {
        sweep()
        var isSigned = false
        // R2: bounded by the asks kept (maxGuests).
        for guest in guests.values {
            switch guest.step {
            case .asked: continue
            case .consented: isSigned = true
            case .answered, .busy, .ready: endGuest(guest.id, tell: true)
            }
        }
        return !isSigned
    }

    /// Whether this phone is in a household now, or not wired to say.
    private var isInAHousehold: Bool { isInAHouseholdProvider?() ?? true }

    // MARK: - What the host sends

    /// An ask, a hand-over, a request, the statement or a withdrawal from a host, in the step it moves.
    func receiveAsGuest(_ payload: HouseholdJoinPayload, from link: HouseholdJoinLink) {
        if payload.kind == .ask {
            guard let ask = payload.ask else { return }
            receiveAsk(ask, id: payload.askID, from: link)
            return
        }
        guard let guest = guests[payload.askID], guest.host.signingKey == link.signingKey else {
            FernletAuditLog.log("mesh.household.droppedUnknownAsk")
            return
        }
        switch (payload.kind, guest.step) {
        case (.handover, .answered):
            guard let handover = payload.handover else { return }
            guests[payload.askID]?.step = .busy
            run { [weak self] in await self?.prepare(id: payload.askID, handover: handover) }
        case (.request, .ready(let replica, let access)):
            guard let request = payload.request else { return }
            consent(id: payload.askID, to: request, replica: replica, access: access)
        case (.added, .consented(let replica)):
            guard let added = payload.added else { return }
            join(id: payload.askID, replica: replica, statements: added.rows)
        case (.withdraw, _):
            endGuest(payload.askID, tell: true)
        default:
            FernletAuditLog.log("mesh.household.droppedOutOfStep", context: ["kind": payload.kind.rawValue])
        }
    }

    /// An ask: dropped when replayed or a second one from the same host within the interval; otherwise shown. On a
    /// phone already in a household only this person is told, and nothing is sent back: an answer at once would
    /// tell the asker, by its timing, that this phone is in another household. The ask runs out on the asker's
    /// phone as one nobody answered does, and the asker sees Not yet.
    private func receiveAsk(_ ask: HouseholdJoinAsk, id: UUID, from link: HouseholdJoinLink) {
        guard guests[id] == nil, !hasEnded(id), takeAskClock(from: link) else {
            FernletAuditLog.log("mesh.household.askDropped")
            return
        }
        // One ask from a host at a time: a new one ends the one before.
        // R2: bounded by the asks kept (maxGuests).
        for earlier in guests.values where earlier.host.key == link.key {
            endGuest(earlier.id, tell: true)
        }
        let isInAnother = isInAHousehold
        let incoming = HouseholdJoinIncomingAsk(id: id, fingerprint: link.fingerprint, ask: ask,
                                                isInAnotherHousehold: isInAnother)
        guard !isInAnother else {
            remember(id)
            onAsked?(incoming)
            return
        }
        guard guests.count < Self.maxGuests else { return }
        guests[id] = HouseholdJoinGuest(id: id, host: link, ask: ask, receivedAt: now(), step: .asked)
        onAsked?(incoming)
    }

    // MARK: - The steps

    /// After the hand-over: the replica, made off the main actor and checked to hold the host and to name the
    /// member the ask said; then this person's empty shelf, and its way in sent.
    private func prepare(id: UUID, handover: HouseholdJoinHandover) async {
        guard let guest = guests[id], let identity = deviceIdentity() else {
            endGuest(id, tell: true)
            return
        }
        let expected = guest.ask.asMember?.memberID ?? HouseholdMemberID(firstPhone: identity.keys.signing)
        guard let member = HouseholdMemberID(handover.member),
              let replica = await Self.replica(from: handover, me: member, device: identity.keys, now: now()),
              replica.roster.view.isCurrent(device: guest.host.signingKey) else {
            FernletAuditLog.log("mesh.household.handoverRefused")
            endGuest(id, tell: true)
            return
        }
        if replica.roster.view.isCurrent(device: identity.keys.signing, of: member) {
            await resume(id: id, replica: replica)
            return
        }
        guard member == expected, !replica.roster.view.isCurrent(device: identity.keys.signing) else {
            FernletAuditLog.log("mesh.household.handoverRefused")
            endGuest(id, tell: true)
            return
        }
        var access: Data?
        if let prepareShelf { access = await prepareShelf(replica) }
        guard isBusy(id) else { return }
        guard !isInAHousehold else {
            endGuest(id, tell: true)
            return
        }
        guests[id]?.step = .ready(replica, access)
        guard (access?.count ?? 0) <= HouseholdBounds.maxAccessBytes,
              send(.ready(HouseholdJoinReady(access: access), id: id), to: guest.host) else {
            endGuest(id, tell: true)
            return
        }
    }

    /// The hand-over's roster has this phone in already: it consented, was added, and never heard of it (the roster
    /// takes no `added` statement without this phone's own signature). Its person's shelf is made as for a newcomer, and
    /// it is in.
    private func resume(id: UUID, replica: HouseholdReplica) async {
        if let prepareShelf { _ = await prepareShelf(replica) }
        guard isBusy(id), let guest = guests.removeValue(forKey: id) else { return }
        remember(id)
        FernletAuditLog.log("mesh.household.joiningResumed")
        onJoined?(id, guest.host.fingerprint, replica)
    }

    /// After the request: the consent transcript written here, from the replica and this phone's own keys and way
    /// in, with the host's stamp and endings; signed; sent.
    private func consent(id: UUID, to request: HouseholdJoinRequest, replica: HouseholdReplica, access: Data?) {
        guard let guest = guests[id], let stamp = request.householdStamp, let after = request.afterIDs,
              !isInAHousehold, !stamp.isHeld(at: now()), let identity = deviceIdentity(), identity.keys == replica.device else {
            endGuest(id, tell: true)
            return
        }
        let transcript = HouseholdJoinConsentTranscript.bytes(
            household: replica.household, host: guest.host.signingKey, member: replica.me, keys: replica.device,
            access: access, stamp: stamp, after: after)
        guests[id]?.step = .busy
        run { [weak self] in
            let signature = try? await identity.sign(transcript, purpose: FernletCryptoPurpose.Signature.householdRosterV1)
            guard let self, self.isBusy(id) else { return }
            guard let signature else {
                self.endGuest(id, tell: true)
                return
            }
            self.guests[id]?.step = .consented(replica)
            guard self.send(.consent(HouseholdJoinConsent(signature: signature), id: id), to: guest.host) else {
                self.endGuest(id, tell: true)
                return
            }
        }
    }

    /// After the statement: taken in, exactly as signed; in when the roster now shows this phone in as the member.
    private func join(id: UUID, replica: HouseholdReplica, statements: [Data]) {
        var joined = replica
        joined.take(handedOver: statements, now: now())
        guard let guest = guests.removeValue(forKey: id) else { return }
        remember(id)
        guard joined.roster.view.isCurrent(device: joined.device.signing, of: joined.me) else {
            FernletAuditLog.log("mesh.household.statementRefused")
            onAskEnded?(id, guest.host.fingerprint)
            return
        }
        onJoined?(id, guest.host.fingerprint, joined)
    }

    /// A newcomer's replica from `handover`, made off the main actor (every row's signature is checked); nil when
    /// it is not one.
    @concurrent
    nonisolated static func replica(from handover: HouseholdJoinHandover, me: HouseholdMemberID,
                                    device: HouseholdDeviceKeys, now: Date) async -> HouseholdReplica? {
        guard let household = HouseholdID(handover.household) else { return nil }
        let whole = HouseholdHandover(household: household, nameKey: handover.nameKey, ring: handover.ring,
                                      rows: handover.rows)
        return try? HouseholdReplica(joining: whole, me: me, device: device, now: now)
    }

    // MARK: - Ends

    /// Whether ask `id` is still mid-step.
    private func isBusy(_ id: UUID) -> Bool {
        guard let step = guests[id]?.step, case .busy = step else { return false }
        return true
    }

    /// Ends ask `id` here; `tell` reports it to the app (the dialog closes).
    func endGuest(_ id: UUID, tell: Bool) {
        guard let guest = guests.removeValue(forKey: id) else { return }
        remember(id)
        if tell { onAskEnded?(id, guest.host.fingerprint) }
    }
}
