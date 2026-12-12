// HouseholdReplacingAdd.swift
// FernletHousehold
//
// A new device of someone else who is in, added by another member in person (a lost phone's replacement;
// household step 2c, the hangout's "new device" ask): the person's devices that are in are taken out and the
// new one is put in, and nothing at all is kept until the new device has consented. The take-outs are signed
// first and held. A statement's id is a digest of it, known once it is drafted, so the request the new device
// consents to names them among the endings it comes after, exactly as it would name take-outs already kept.
// Once a consent that verifies comes, the take-outs and then the `added` are kept together. A new device that
// never consents, or a consent that does not verify, takes nobody out.

import Foundation

/// A new device for someone else who is in, with the take-outs of their devices that are in signed and held,
/// not kept (``HouseholdSession/prepareReplacingAdd(member:keys:access:now:)``).
public nonisolated struct HouseholdReplacingAdd: Hashable, Sendable {
    /// What the new device consents to. It names the held take-outs among the endings it comes after.
    public let request: HouseholdAddRequest
    /// The take-outs, signed by this device and not kept yet.
    let takeOuts: [HouseholdAuthoredRow]
    /// The `added` of each device the take-outs end.
    let ending: Set<HouseholdItemID>
}

extension HouseholdReplica {
    /// The request for a new device of `member`, someone else who is in, once `takeOuts` (this device's
    /// signed take-outs of that person's devices, not kept) end every device of theirs that is in. The seats
    /// are checked as if those devices were out; the request names, as the endings it comes after, the held
    /// take-outs and an ending of every earlier device of the person's.
    mutating func makeReplacingAdd(member: HouseholdMemberID, keys: HouseholdDeviceKeys, access: Data?,
                                   takeOuts: [HouseholdAuthoredRow], now: Date) throws(HouseholdEditError) -> HouseholdReplacingAdd {
        try checkMaySign()
        guard member != me else { throw .notAllowed }
        guard (access?.count ?? 0) <= HouseholdBounds.maxAccessBytes else { throw .tooLarge }
        let ending = try targets(of: takeOuts)
        let pending = HouseholdReplacingAdd(request: try replacingRequest(member: member, keys: keys, access: access,
                                                                          takeOuts: takeOuts, ending: ending, now: now),
                                            takeOuts: takeOuts, ending: ending)
        try checkReplacement(pending)
        return pending
    }

    /// The request itself: the earlier devices' first endings and the held take-outs, the take-outs first so
    /// that no bound ever drops one.
    private mutating func replacingRequest(member: HouseholdMemberID, keys: HouseholdDeviceKeys, access: Data?,
                                           takeOuts: [HouseholdAuthoredRow], ending: Set<HouseholdItemID>,
                                           now: Date) throws(HouseholdEditError) -> HouseholdAddRequest {
        let view = roster.view
        try checkSeats(member: member, keys: keys, in: view, ending: ending)
        guard !view.isCurrent(device: keys.signing) else { throw .notAllowed }
        let earlier = view.memberships.filter { $0.member == member && $0.endedAt != nil }.compactMap(\.endings.first)
        let after = Array((takeOuts.map(\.header.item).sorted() + earlier.sorted()).prefix(HouseholdAddRequest.maxAfter))
        return HouseholdAddRequest(household: household, host: device.signing, member: member, keys: keys,
                                   access: access, stamp: clock.tick(now: now), after: after)
    }

    /// The `added` each of `takeOuts` ends: each must be a take-out this device signed in this household.
    private func targets(of takeOuts: [HouseholdAuthoredRow]) throws(HouseholdEditError) -> Set<HouseholdItemID> {
        var ending = Set<HouseholdItemID>()
        // R2: bounded by the take-outs, one for each device of one person (three).
        for row in takeOuts.prefix(HouseholdBounds.maxDevicesPerMember) {
            guard row.author == me, row.device == device.signing, row.header.household == household,
                  let statement = HouseholdStatement(row: row), case .takenOut(let target, _) = statement.content else {
                throw .invalid
            }
            ending.insert(target)
        }
        guard ending.count == takeOuts.count else { throw .invalid }
        return ending
    }

    /// Whether the held take-outs still end every device of the person's that is in, and this device may
    /// still sign: another device of theirs put in meanwhile would stay in beside the new one.
    func checkReplacement(_ pending: HouseholdReplacingAdd) throws(HouseholdEditError) {
        try checkMaySign()
        let open = roster.openMemberships(of: pending.request.member)
        guard !pending.ending.isEmpty, open.allSatisfy({ pending.ending.contains($0.addID) }) else { throw .notAllowed }
    }

    /// Keeps the held take-outs and then the `added` they make room for, once the consent in `added` is
    /// known to verify: nothing is kept unless all of it is.
    mutating func commitReplacement(_ pending: HouseholdReplacingAdd, added: HouseholdAuthoredRow) throws(HouseholdEditError) {
        guard HouseholdStatement(row: added) != nil, added.author == me, added.device == device.signing else { throw .invalid }
        try checkReplacement(pending)
        for row in pending.takeOuts {
            try commit(row)
        }
        try commit(added)
    }
}

extension HouseholdSession {
    /// Starts adding a new device for `member`, someone else who is in on other devices (a lost phone's
    /// replacement): signs the take-outs of every device of theirs that is in and holds them, keeping
    /// nothing, and returns the request the new device consents to, which names them. Finish with
    /// ``completeReplacingAdd(_:consent:)`` once its consent comes; without one, nobody is taken out.
    public func prepareReplacingAdd(member: HouseholdMemberID, keys: HouseholdDeviceKeys, access: Data?,
                                    now: Date) async throws -> HouseholdReplacingAdd {
        guard mayRunNow else { throw HouseholdEditError.notIn }
        var takeOuts: [HouseholdAuthoredRow] = []
        for draft in try replica.draftTakeOut(member, now: now) {
            takeOuts.append(try await codeIdentity.sign(draft))
        }
        // Asked again: the roster may have moved while this device signed.
        guard mayRunNow else { throw HouseholdEditError.notIn }
        let pending = try replica.makeReplacingAdd(member: member, keys: keys, access: access, takeOuts: takeOuts, now: now)
        keepWhatChanged()
        return pending
    }

    /// Finishes a replacing add whose new device consented to its request: signs the `added`, then keeps the
    /// held take-outs and the `added` together, and returns the `added` to hand to the new device. Refused,
    /// keeping nothing, when the consent does not verify, when another device of the person's has come in
    /// meanwhile, or when the seats no longer hold.
    public func completeReplacingAdd(_ pending: HouseholdReplacingAdd, consent: Data) async throws -> HouseholdAuthoredRow {
        guard mayRunNow else { throw HouseholdEditError.notIn }
        try replica.checkReplacement(pending)
        let draft = try replica.draftAdd(pending.request, consent: consent, ending: pending.ending)
        let added = try await codeIdentity.sign(draft)
        // Asked again after signing: a decoy, a wipe or the roster may have moved meanwhile.
        guard mayRunNow else { throw HouseholdEditError.notIn }
        try replica.checkSeats(member: pending.request.member, keys: pending.request.keys, in: replica.roster.view,
                               ending: pending.ending)
        try replica.commitReplacement(pending, added: added)
        keepWhatChanged()
        return added
    }
}
