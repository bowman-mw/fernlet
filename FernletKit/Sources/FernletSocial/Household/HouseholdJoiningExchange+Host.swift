// HouseholdJoiningExchange+Host.swift
// FernletSocial/Household
//
// Household step 2c, part 2: the host's side of joining. The host asks; a yes gets the household (made at the
// first yes) and the bounded hand-over; the newcomer's way in gets the request (for a new device of someone who
// lives there, with the take-outs of their old devices signed and held: nobody is taken out before the new
// device consents); their consent gets the signed `added` statement, kept with any take-outs. Eight
// people and three devices a person are checked here, by the core's own `makeAddRequest`, and the seats before
// anything is handed over, and again by the core when the consent comes (two yeses at once may not both take the
// last seat); one iCloud account is never let in twice.
//
// ADDED, AND NEVER HEARD OF IT. The `added` statement is sent once. Where the link dropped or the app closed just then, the
// roster has the device and the device has no household. Asked again, its yes gets the hand-over alone: the roster in
// it holds the statement it consented to, so it is in at once, and nothing is signed again (`resumes(_:in:asking:)`).

import FernletCrypto
import FernletFoundation
import FernletHousehold
import Foundation
import ProximityKit

extension HouseholdJoiningExchange {

    // MARK: - Asking (the app's)

    /// Asks each of `fingerprints` this phone is linked to now to join, in one round. The ask carries the
    /// household's name, who lives there and how it shares food; nothing else. Returns the round's id, or nil
    /// when nobody could be asked (joining off, a malformed ask, nobody linked). Every person starts at Not yet.
    ///
    /// - Parameters:
    ///   - ask: What to ask.
    ///   - fingerprints: Who: at most seven, each linked directly now.
    public func ask(_ ask: HouseholdJoinAsk, to fingerprints: [String]) -> UUID? {
        guard isEnabled, ask.isWellFormed else { return nil }
        sweep()
        var seats: [String: HouseholdJoinSeat] = [:]
        // R2: bounded by the people one round may ask (seven).
        for fingerprint in fingerprints.prefix(HouseholdBounds.maxMembers - 1) {
            guard let link = link(for: fingerprint), seats[link.key] == nil else { continue }
            seats[link.key] = HouseholdJoinSeat(link: link, step: .asked, session: nil)
        }
        guard !seats.isEmpty else { return nil }
        if rounds.count >= Self.maxRounds, let oldest = rounds.values.min(by: { $0.startedAt < $1.startedAt }) {
            endRound(oldest.id, telling: true)
        }
        let id = UUID()
        rounds[id] = HouseholdJoinRound(id: id, ask: ask, startedAt: now(), seats: seats)
        // R2: bounded by the seats just made (seven).
        for seat in seats.values { send(.ask(ask, id: id), to: seat.link) }
        return id
    }

    /// The person asking stops: everyone in the round not in yet sees the ask end; nothing more is taken for it.
    public func stopAsking(_ id: UUID) {
        endRound(id, telling: true)
    }

    /// Where `fingerprint` stands in round `id`: Joined or Not yet; nil for someone not asked in it.
    public func status(of fingerprint: String, in id: UUID) -> HouseholdJoinStatus? {
        guard let seat = rounds[id]?.seats[fingerprint.lowercased()] else { return nil }
        if case .joined = seat.step { return .joined }
        return .notYet
    }

    /// Ends round `id`: the people still open are sent a withdrawal when `telling` (and still linked).
    func endRound(_ id: UUID, telling: Bool) {
        guard let round = rounds.removeValue(forKey: id) else { return }
        remember(id)
        // R2: bounded by the round's seats (seven).
        for seat in round.seats.values where seat.step.isOpen && telling {
            send(.withdraw(id: id), to: seat.link)
        }
    }

    // MARK: - What the person asked sends

    /// An answer, a way in or a consent from someone this phone asked, in the step it moves.
    func receiveAsHost(_ payload: HouseholdJoinPayload, from link: HouseholdJoinLink) {
        guard let seat = rounds[payload.askID]?.seats[link.key], seat.link.signingKey == link.signingKey else {
            FernletAuditLog.log("mesh.household.droppedUnasked")
            return
        }
        switch (payload.kind, seat.step) {
        case (.answer, .asked):
            guard let answer = payload.answer else { return }
            receiveAnswer(answer, round: payload.askID, from: link)
        case (.ready, .handedOver(let member)):
            guard let ready = payload.ready else { return }
            setStep(.busy, round: payload.askID, key: link.key)
            run { [weak self] in await self?.request(round: payload.askID, key: link.key, member: member, access: ready.access) }
        case (.consent, .requested(let request, let replacing)):
            guard let consent = payload.consent else { return }
            receiveConsent(consent, to: request, replacing: replacing, round: payload.askID, from: link)
        default:
            FernletAuditLog.log("mesh.household.droppedOutOfStep", context: ["kind": payload.kind.rawValue])
        }
    }

    /// A yes starts the hand-over; Not yet closes the person's ask (they stay Not yet).
    private func receiveAnswer(_ answer: HouseholdJoinAnswer, round: UUID, from link: HouseholdJoinLink) {
        guard answer.joins, let person = answer.person else {
            setStep(.ended, round: round, key: link.key)
            return
        }
        setStep(.busy, round: round, key: link.key)
        run { [weak self] in await self?.handOver(round: round, key: link.key, person: person, account: answer.account) }
    }

    /// A consent that verifies against the request gets the statement; one that does not ends the person's ask
    /// (and the held take-outs of a new device's person are dropped unkept).
    private func receiveConsent(_ consent: HouseholdJoinConsent, to request: HouseholdAddRequest,
                                replacing: HouseholdReplacingAdd?, round: UUID, from link: HouseholdJoinLink) {
        guard IdentityService.verify(consent.signature, of: request.consentTranscript, by: link.signingKey,
                                     purpose: HouseholdSignatureLabels.householdRosterV1) else {
            FernletAuditLog.log("mesh.household.consentRefused")
            refuse(.unavailable, round: round, key: link.key)
            return
        }
        setStep(.busy, round: round, key: link.key)
        run { [weak self] in
            await self?.complete(round: round, key: link.key, request: request, replacing: replacing,
                                 consent: consent.signature)
        }
    }

    // MARK: - The steps

    /// After a yes: the household (made at the first yes), the checks, and the bounded hand-over.
    private func handOver(round id: UUID, key: String, person: HouseholdJoinPerson, account: Data?) async {
        guard let round = rounds[id], let seat = round.seats[key] else { return }
        guard let session = await sessionForYes?(id, seat.link.fingerprint, person) else {
            refuse(.unavailable, round: id, key: key)
            return
        }
        let replica = await session.replica
        guard isBusy(round: id, key: key) else { return }
        if let member = Self.resumes(seat.link, in: replica, asking: round.ask) {
            await handOverAgain(round: id, key: key, replica: replica, member: member)
            return
        }
        let member: HouseholdMemberID
        switch plannedMember(for: seat.link, in: replica, asking: round.ask, account: account) {
        case .success(let planned): member = planned
        case .failure(let refusal):
            refuse(refusal, round: id, key: key)
            return
        }
        guard let handover = await Self.handover(of: replica, to: member) else {
            refuse(.tooLarge, round: id, key: key)
            return
        }
        guard isBusy(round: id, key: key) else { return }
        rounds[id]?.seats[key]?.session = session
        setStep(.handedOver(member), round: id, key: key)
        send(.handover(handover, id: id), to: seat.link)
    }

    /// The hand-over again, to a device that is in by the roster: that is all it lacks.
    private func handOverAgain(round id: UUID, key: String, replica: HouseholdReplica, member: HouseholdMemberID) async {
        guard let handover = await Self.handover(of: replica, to: member) else {
            refuse(.tooLarge, round: id, key: key)
            return
        }
        guard isBusy(round: id, key: key), let seat = rounds[id]?.seats[key] else { return }
        setStep(.joined, round: id, key: key)
        send(.handover(handover, id: id), to: seat.link)
        FernletAuditLog.log("mesh.household.handedOverAgain")
        onStatus?(id, seat.link.fingerprint, .joined)
    }

    /// Whom `link`'s phone is in the household as already, when its yes is to be answered with the hand-over again: this
    /// phone is in, and the ask names nobody else. Its yes says that it holds no household: a phone in one sends none.
    nonisolated static func resumes(_ link: HouseholdJoinLink, in replica: HouseholdReplica,
                                    asking ask: HouseholdJoinAsk) -> HouseholdMemberID? {
        let view = replica.roster.view
        guard replica.status.isIn, view.isCurrent(device: replica.device.signing, of: replica.me),
              let member = view.memberships.first(where: { $0.keys.signing == link.signingKey && $0.endedAt == nil })?.member,
              member != replica.me, ask.asMember == nil || ask.asMember?.memberID == member else { return nil }
        return member
    }

    /// After the way in: the account checked again, and the request made and sent. For a new device of someone
    /// who lives there and has devices in, the take-outs of those are signed and held, not kept: the request
    /// names them, and they are kept only with the new device's consent (`HouseholdReplacingAdd`).
    private func request(round id: UUID, key: String, member: HouseholdMemberID, access: Data?) async {
        guard let round = rounds[id], let seat = round.seats[key], let session = seat.session,
              let keys = seat.link.keys else {
            refuse(.unavailable, round: id, key: key)
            return
        }
        let view = await session.replica.roster.view
        guard !accountIsTaken(access, in: view, besides: member) else {
            refuse(.sameAccount, round: id, key: key)
            return
        }
        do {
            let instant = now()
            var replacing: HouseholdReplacingAdd?
            let request: HouseholdAddRequest
            if round.ask.asMember != nil, !view.currentDevices(of: member).isEmpty {
                let pending = try await session.prepareReplacingAdd(member: member, keys: keys, access: access, now: instant)
                replacing = pending
                request = pending.request
            } else {
                request = try await session.edit { replica in
                    try replica.makeAddRequest(member: member, keys: keys, access: access, now: instant)
                }
            }
            guard isBusy(round: id, key: key) else { return }
            setStep(.requested(request, replacing: replacing), round: id, key: key)
            send(.request(HouseholdJoinRequest(stamp: request.stamp, after: request.after), id: id), to: seat.link)
        } catch {
            refuse(Self.refusal(for: error), round: id, key: key)
        }
    }

    /// After the consent: the statement signed and kept (with the held take-outs, for a new device of someone
    /// who lives there), then handed over with every roster statement.
    private func complete(round id: UUID, key: String, request: HouseholdAddRequest, replacing: HouseholdReplacingAdd?,
                          consent: Data) async {
        // Before anything is signed: if the round ends meanwhile, nobody is in halfway.
        await untilOwnShelfIsLinked?()
        guard isBusy(round: id, key: key), let seat = rounds[id]?.seats[key], let session = seat.session else { return }
        do {
            if let replacing {
                _ = try await session.completeReplacingAdd(replacing, consent: consent)
            } else {
                _ = try await session.completeAdd(request, consent: consent)
            }
        } catch {
            refuse(Self.refusal(for: error), round: id, key: key)
            return
        }
        let replica = await session.replica
        guard let statements = HouseholdJoinHandoverBudget.rosterRows(of: replica) else {
            refuse(.tooLarge, round: id, key: key)
            return
        }
        // The statement is signed and kept whether or not this round is still open: the person is in.
        setStep(.joined, round: id, key: key)
        send(.added(HouseholdJoinAdded(rows: statements), id: id), to: seat.link)
        onStatus?(id, seat.link.fingerprint, .joined)
    }

    // MARK: - Checks

    /// Who `link`'s phone joins as, or why it cannot: this phone must be in, the phone must not be, the seats
    /// must hold (a new person needs a free one of eight), and the account mark must be nobody's in the household.
    func plannedMember(for link: HouseholdJoinLink, in replica: HouseholdReplica, asking ask: HouseholdJoinAsk,
                       account: Data?) -> Result<HouseholdMemberID, HouseholdJoinRefusal> {
        let view = replica.roster.view
        guard replica.status.isIn, view.isCurrent(device: replica.device.signing, of: replica.me) else {
            return .failure(.notIn)
        }
        guard !view.isCurrent(device: link.signingKey) else { return .failure(.alreadyIn) }
        let member: HouseholdMemberID
        if let named = ask.asMember?.memberID {
            // A new device of someone who lives here (or lived here): never this phone's own person, who adds
            // their own devices with codes.
            guard named != replica.me, view.everMembers.contains(named) else { return .failure(.unavailable) }
            member = named
        } else {
            member = HouseholdMemberID(firstPhone: link.signingKey)
            guard !view.isCurrent(member) else { return .failure(.alreadyIn) }
            guard view.currentMembers.count < HouseholdBounds.maxMembers else { return .failure(.householdFull) }
        }
        // An account that cannot be compared is never let in: nothing is handed over without the check.
        guard accountsMatch != nil else { return .failure(.unavailable) }
        // A guest with no account mark is compared again at its way in (`request`). One with neither has no
        // iCloud now (owner's answer 5: they can join, and the rest waits) and is let in with nothing to compare:
        // its own session compares the way in it announces once it has one (`HouseholdSession`'s
        // `accountsMatch`), and never points anyone at another member's account.
        guard account == nil || !accountIsTaken(account, in: view, besides: member) else {
            return .failure(.sameAccount)
        }
        return .success(member)
    }

    /// Whether `access` names the iCloud account of anyone in the household other than `member`; true when the
    /// app cannot compare accounts (no closure), so an account that cannot be told apart is never let in.
    func accountIsTaken(_ access: Data?, in view: HouseholdRosterView, besides member: HouseholdMemberID) -> Bool {
        guard let accountsMatch else { return true }
        // R2: bounded by the members in (eight).
        for other in view.currentMembers.prefix(HouseholdBounds.maxMembers) where other != member {
            if accountsMatch(view.access(for: other), access) { return true }
        }
        return false
    }

    /// The hand-over of `replica` to someone joining as `member`, bounded, worked out off the main actor; nil when
    /// the roster and keys alone would not fit.
    @concurrent
    nonisolated static func handover(of replica: HouseholdReplica, to member: HouseholdMemberID) async -> HouseholdJoinHandover? {
        let whole = replica.handover()
        guard let selection = HouseholdJoinHandoverBudget.select(from: replica, ring: whole.ring) else { return nil }
        return HouseholdJoinHandover(household: whole.household.bytes, member: member.bytes, nameKey: whole.nameKey,
                                     ring: whole.ring, rows: selection.rows)
    }

    /// The refusal a core error stands for.
    nonisolated static func refusal(for error: any Error) -> HouseholdJoinRefusal {
        switch error as? HouseholdEditError {
        case .householdFull?: return .householdFull
        case .tooManyDevices?: return .tooManyDevices
        case .rosterFull?: return .rosterFull
        case .notIn?: return .notIn
        case .notAllowed?: return .alreadyIn
        case .tooLarge?: return .tooLarge
        default: return .unavailable
        }
    }

    // MARK: - Seats

    /// Whether `key`'s seat in round `id` is still mid-step (the round open, nothing ended it meanwhile).
    private func isBusy(round id: UUID, key: String) -> Bool {
        guard let step = rounds[id]?.seats[key]?.step, case .busy = step else { return false }
        return true
    }

    /// Moves `key`'s seat in round `id` to `step`.
    private func setStep(_ step: HouseholdJoinHostStep, round id: UUID, key: String) {
        rounds[id]?.seats[key]?.step = step
    }

    /// Ends `key`'s seat in round `id` for `refusal`: they see the ask end, this phone's prompt is told why.
    private func refuse(_ refusal: HouseholdJoinRefusal, round id: UUID, key: String) {
        guard let seat = rounds[id]?.seats[key], seat.step.isOpen else { return }
        setStep(.ended, round: id, key: key)
        send(.withdraw(id: id), to: seat.link)
        FernletAuditLog.log("mesh.household.refused", context: ["reason": "\(refusal)"])
        onRefused?(id, seat.link.fingerprint, refusal)
    }
}
