// FernletStore+HouseholdSafety.swift
// Fernlet
//
// Blocking and reporting someone you live with (household step 2c; spec `bl1`, `bl2`, `rp1`, `rp2`, `rp3`).
//
// - ONE BLOCK. Friends & Blocks is where a block lives (`proximityTrustVault`; "Unblock Sam in Friends &
//   Blocks"). Its four doors (`blockProximityPeer`, `unblockProximityPeer`, `reportProximityPeer`,
//   `withdrawProximityPeerReport`) tell the household which key changed (``householdPeerBlockChanged``): the key
//   is mapped to the person whose device it is, and the person, on all of their devices, is blocked in the
//   household while any of their keys is blocked here (`replica.setBlocked`: nothing new reaches them, and
//   nothing goes up until the shelf's readers are arranged without them).
// - BY PERSON, ON EVERY DEVICE OF MINE. The block is written to this person's own `hb-` zone
//   (`HouseholdRuntime.keepBlock`), and each of their devices takes the zone's blocks after every refresh
//   (``reconcileHouseholdBlocks(_:hasRead:)``), so a block made on the iPhone holds on the iPad. Without iCloud, two of
//   their devices that meet hand each other the zone's rows in person (spec section 20), and the same reconciling
//   follows (``reconcileHouseholdBlocksHeldHere()``).
// - SOMEONE WHO IS NOT A FRIEND can be blocked or reported from the household page too: their device key goes
//   to Friends & Blocks as any blocked key does, and the same door does the rest.
// - A REPORTED HOUSEHOLD NAME shows as "Household" on this device from now on; nothing is sent.
// - In a decoy, nothing of the household is read or changed.

import FernletConnections
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import Foundation

extension FernletStore {
    /// Wires blocking, reporting and the name's report into the screens' actions.
    func wireHouseholdSafetyActions(_ actions: inout HouseholdActions) {
        actions.block = { [weak self] member in await self?.blockHouseholdMember(member) ?? false }
        actions.report = { [weak self] member, reason in await self?.reportHouseholdMember(member, reason: reason) ?? false }
        actions.reportName = { [weak self] reason in self?.reportHouseholdName(reason) }
    }

    // MARK: - The doors of Friends & Blocks

    /// A key was blocked, unblocked, reported or had its report withdrawn: the household follows for the
    /// person whose device it is. Returns the work, for a caller that waits; `nil` with no household open.
    @discardableResult
    func householdPeerBlockChanged(signingPublicKey key: Data) -> Task<Void, Never>? {
        guard householdRuntime != nil, !duressSessionActive else { return nil }
        return Task { [weak self] in await self?.followHouseholdBlock(of: key) }
    }

    /// Blocks or unblocks, in the household, the person whose device `key` is, as Friends & Blocks now says
    /// for any of their devices.
    func followHouseholdBlock(of key: Data) async {
        guard let runtime = householdRuntime, householdGateInputs.mayRun else { return }
        let replica = await runtime.session.replica
        guard let member = HouseholdState.owners(in: replica)[key], member != replica.me else { return }
        let isBlocked = householdKeysAreBlocked(of: member, in: replica)
        guard replica.blocked.contains(member) != isBlocked else { return }
        await setHouseholdBlock(member, isBlocked, on: runtime)
    }

    /// Whether Friends & Blocks blocks any device `member` ever had in the household.
    func householdKeysAreBlocked(of member: HouseholdMemberID, in replica: HouseholdReplica) -> Bool {
        replica.roster.view.memberships.contains { $0.member == member && isBlockedProximitySigningKey($0.keys.signing) }
    }

    /// Sets the household's block of `member` and writes it to this person's blocks zone.
    private func setHouseholdBlock(_ member: HouseholdMemberID, _ isBlocked: Bool, on runtime: HouseholdRuntime) async {
        do {
            try await runtime.session.edit { $0.setBlocked(member, isBlocked) }
            try await runtime.keepBlock(member, isBlocked: isBlocked)
            FernletAuditLog.log("household.block.followed", context: ["blocked": isBlocked ? "true" : "false"])
        } catch {
            FernletAuditLog.log("household.block.failed", context: ["errorType": "\(type(of: error))"])
        }
        householdDidEdit()
    }

    // MARK: - From the household page

    /// Blocks someone who lives here (`bl1`), friend or not: their device's key goes to Friends & Blocks, and the
    /// household blocks them on all of their devices.
    func blockHouseholdMember(_ member: HouseholdMemberID) async -> Bool {
        guard let key = await householdKey(of: member) else { return false }
        blockProximityPeer(signingPublicKey: key)
        await householdPeerBlockChanged(signingPublicKey: key)?.value
        return true
    }

    /// Reports someone who lives here (`rp1`): it blocks them, in the household too, and the report stays on
    /// this device.
    func reportHouseholdMember(_ member: HouseholdMemberID, reason: ReportReason) async -> Bool {
        guard let key = await householdKey(of: member) else { return false }
        reportProximityPeer(signingPublicKey: key, reason: reason)
        await householdPeerBlockChanged(signingPublicKey: key)?.value
        return true
    }

    /// The key Friends & Blocks knows `member` by: a device of theirs kept there already (a friend), else
    /// their newest device in the household. `nil` for this person, or one the household does not know.
    func householdKey(of member: HouseholdMemberID) async -> Data? {
        guard let runtime = householdRuntime, householdGateInputs.mayRun else { return nil }
        let replica = await runtime.session.replica
        guard member != replica.me else { return nil }
        let theirs = replica.roster.view.memberships.filter { $0.member == member }.sorted { $0.addedAt > $1.addedAt }
        let known = theirs.first { proximityTrustVault.peer(signingPublicKey: $0.keys.signing) != nil }
        return (known ?? theirs.first { $0.endedAt == nil } ?? theirs.first)?.keys.signing
    }

    /// Reports the household's name (`rp2`): "Household" on this device from now on. Nothing is sent.
    func reportHouseholdName(_ reason: ReportReason) {
        guard householdRuntime != nil, !duressSessionActive else { return }
        household.reportName()
        FernletAuditLog.log("household.name.reported", context: ["reason": reason.rawValue])
    }

    // MARK: - The blocks zone

    /// After a refresh: reads this person's blocks zone and brings the household's blocks in line with it and
    /// with Friends & Blocks here.
    func refreshHouseholdBlocks() {
        guard let runtime = householdRuntime, !duressSessionActive else { return }
        runtime.refreshBlocks { [weak self] held, hasRead in
            await self?.reconcileHouseholdBlocks(held, hasRead: hasRead)
        }
    }

    /// Another device of this person's own handed over its blocks in person: the household's blocks are brought in line
    /// with the zone as it is held here now. Returns the work, for a caller that waits; `nil` with no household open.
    @discardableResult
    func reconcileHouseholdBlocksHeldHere() -> Task<Void, Never>? {
        guard let runtime = householdRuntime, !duressSessionActive else { return nil }
        return Task { [weak self] in
            let held = await runtime.heldBlocks()
            await self?.reconcileHouseholdBlocks(held, hasRead: false)
        }
    }

    /// Blocks in the household whom the blocks zone or Friends & Blocks names, unblocks whom neither does once
    /// the zone was read to the end, or whom the zone holds a removal of, and puts in the zone this device's own blocks
    /// it does not hold yet. Of everyone who was
    /// ever in, as ``followHouseholdBlock(of:)`` has it: a block holds after its person has gone, for what they cooked is on the
    /// table for 2 days all the same (step 3b).
    func reconcileHouseholdBlocks(_ held: HouseholdHeldBlocks, hasRead: Bool) async {
        guard let runtime = householdRuntime, householdGateInputs.mayRun else { return }
        let replica = await runtime.session.replica
        let others = Set(replica.roster.view.everMembers).subtracting([replica.me])
        let here = others.filter { householdKeysAreBlocked(of: $0, in: replica) }
        let changes = HouseholdBlocks.changes(zone: held.blocked.intersection(others), zoneHasRead: hasRead,
                                              unblocked: held.unblocked, here: here, replica: replica.blocked)
        guard !changes.isEmpty else { return }
        do {
            try await runtime.session.edit { replica in
                for member in changes.block { replica.setBlocked(member, true) }
                for member in changes.unblock { replica.setBlocked(member, false) }
            }
            // R2: bounded by the people one roster ever names (HouseholdBounds.maxRosterStatements), each put there once.
            for member in changes.keep { try await runtime.keepBlock(member, isBlocked: true) }
        } catch {
            FernletAuditLog.log("household.blocks.reconcileFailed", context: ["errorType": "\(type(of: error))"])
        }
        householdDidEdit()
    }
}
