// HouseholdCloudTransport+Others.swift
// CloudKitSync
//
// Reading the shelves other people share with this account. Every loss of somebody else's shelf, for
// whatever reason iCloud gives, is one case: gone, and the core removes nothing for it. A shelf that was
// never read, or cannot be reached just now, is only unreachable.

import FernletDomainModel
import FernletFoundation
import Foundation

extension HouseholdCloudTransport {
    /// Follows what changed among the zones others share with this account to its end. `nil` when it
    /// could not be.
    func followSharedZones() async -> HouseholdCloudZoneChanges? {
        guard gate.mayAsk else { return nil }
        do throws(HouseholdCloudError) {
            let changes = try await followShared()
            apply(changes)
            return changes
        } catch {
            note(error)
            return nil
        }
    }

    private func followShared() async throws(HouseholdCloudError) -> HouseholdCloudZoneChanges {
        do throws(HouseholdCloudError) {
            return try await database.sharedZoneChanges(since: working?.sharedPosition)
        } catch .positionExpired {
            var changes = try await database.sharedZoneChanges(since: nil)
            // From the start only what is there is told. What this device believed it could see and is
            // not among it has been lost meanwhile.
            let present = Set(changes.changed)
            for peer in (working?.peers ?? [:]).values where peer.isJoined && !present.contains(peer.zone) {
                changes.lost[peer.zone] = .missing
            }
            return changes
        }
    }

    private func apply(_ changes: HouseholdCloudZoneChanges) {
        guard var current = working else { return }
        let changed = Set(changes.changed)
        for (member, known) in current.peers {
            var peer = known
            if let loss = changes.lost[peer.zone], !changed.contains(peer.zone) {
                peer.isJoined = false
                peer.loss = loss
                // Told since the grace began: this one is not the leaving of one's own other device.
                peer.graceUntil = nil
            } else if changed.contains(peer.zone) {
                peer.isJoined = true
                peer.needsReading = true
                peer.loss = nil
            }
            current.peers[member] = peer
        }
        current.sharedPosition = changes.position
        working = current
    }

    /// The person shares again. Their other device may have left every share of the household's when it
    /// deleted everything, and each comes back only when its owner's phone lets this account in again:
    /// until one answers, until iCloud says from now on that it is no more, or for 30 days, such a shelf
    /// is unreachable and not gone (plan section 18).
    ///
    /// - Parameter anew: `true` when a shelf made again is found or made: every shelf waits anew. Otherwise
    ///   only once for each sharing again, not again at each refresh while the shelf waits to be made.
    func startGrace(anew: Bool = false) {
        guard anew || working?.graceBegun != true else { return }
        let until = now().addingTimeInterval(HouseholdCloudLimits.sharedAgainGrace)
        commit {
            for member in $0.peers.keys { $0.peers[member]?.graceUntil = until }
            $0.graceBegun = true
        }
    }

    /// Reads the shelves asked for. One answer for each, always.
    func readOthers(_ plan: HouseholdTransportPlan, zoneChanges: HouseholdCloudZoneChanges?) async -> [HouseholdShelfChanges] {
        // Each shelf has its share of what one fetch reads beside this person's own, so none can leave the
        // others nothing.
        let forOthers = Self.maxBytesPerFetch - HouseholdCloudLimits.maxBytesPerReading
        let budget = min(HouseholdCloudLimits.maxBytesPerReading, forOthers / max(1, plan.shelves.count))
        var out: [HouseholdShelfChanges] = []
        // R2: bounded by the shelves one person may read.
        for (index, peer) in plan.shelves.enumerated() {
            let unreachable = HouseholdShelfChanges(member: peer.member, state: .unreachable)
            guard index < HouseholdCloudLimits.maxShelves, zoneChanges != nil, gate.mayAsk,
                  let wayIn = HouseholdCloudWayIn(peer.access), wayIn.owner != account else {
                out.append(unreachable)
                continue
            }
            out.append(await readOther(peer.member, wayIn: wayIn, isNew: zoneChanges?.changed.contains(wayIn.sharedZone) == true,
                                       whole: plan.needsEverything, budget: budget))
        }
        return out
    }

    private func readOther(_ member: Data, wayIn: HouseholdCloudWayIn, isNew: Bool, whole: Bool,
                           budget: Int) async -> HouseholdShelfChanges {
        let id = member.map { String(format: "%02x", $0) }.joined()
        var peer = known(id, wayIn: wayIn, isNew: isNew)
        defer { working?.peers[id] = peer }
        if !peer.isJoined { await join(&peer) }
        guard peer.isJoined else {
            return HouseholdShelfChanges(member: member, state: standing(of: peer))
        }
        let key = HouseholdCloudReadingKey.peer(id)
        guard peer.needsReading || whole || workingWhole[key] != nil || peer.position == nil else {
            // It can be seen, so it is no longer waited for.
            peer.graceUntil = nil
            return HouseholdShelfChanges(member: member, state: .readable)
        }
        do throws(HouseholdCloudError) {
            let (reading, position) = try await readZone(peer.zone, key: key, position: peer.position, whole: whole, budget: budget)
            return taken(reading, position: position, member: member, peer: &peer)
        } catch .zoneLost(let reason) {
            peer.isJoined = false
            peer.loss = reason
            workingWhole[key] = nil
            return HouseholdShelfChanges(member: member, state: standing(of: peer))
        } catch {
            note(error)
            peer.needsReading = true
            return HouseholdShelfChanges(member: member, state: .unreachable)
        }
    }

    private func taken(_ reading: ZoneReading, position: Data?, member: Data,
                       peer: inout HouseholdCloudPeerState) -> HouseholdShelfChanges {
        var report = Self.report(reading, member: member)
        peer.position = position
        peer.hasBeenRead = true
        peer.graceUntil = nil
        peer.loss = nil
        peer.needsReading = reading.moreComing
        peer.partialReadings = reading.moreComing ? peer.partialReadings + 1 : 0
        if peer.partialReadings > Self.maxPartialReadings {
            // Somebody who keeps writing must not keep this person from arranging their own shelf.
            report.moreComing = false
        }
        return report
    }

    /// What is known of a shelf, as the roster says it is reached now. A new zone or a new link has to
    /// be joined again; a new zone is also read from the start.
    private func known(_ id: String, wayIn: HouseholdCloudWayIn, isNew: Bool) -> HouseholdCloudPeerState {
        var peer = working?.peers[id] ?? HouseholdCloudPeerState(zone: wayIn.sharedZone, link: wayIn.link, isJoined: isNew,
                                                                  needsReading: isNew)
        if peer.zone != wayIn.sharedZone {
            workingWhole[.peer(id)] = nil
            let wasRead = peer.hasBeenRead
            peer = HouseholdCloudPeerState(zone: wayIn.sharedZone, link: wayIn.link, isJoined: isNew, needsReading: isNew)
            peer.hasBeenRead = wasRead
        } else if peer.link != wayIn.link {
            peer.link = wayIn.link
            peer.loss = nil
        }
        return peer
    }

    /// Joins a shelf this account cannot see yet. Tried at every refresh, for every way in known: one's
    /// own other device may have left, or the owner may have let this account in again.
    private func join(_ peer: inout HouseholdCloudPeerState) async {
        // No link yet: their shelf could not be shared. They let this account in by its record id later.
        guard gate.mayAsk, !peer.link.isEmpty else { return }
        do throws(HouseholdCloudError) {
            try await database.join(link: peer.link, expecting: peer.zone)
            peer.isJoined = true
            peer.needsReading = true
            // Joined again after the share was lost: read from the start. A position from before says
            // nothing about what this device missed meanwhile, photos included.
            peer.position = nil
            peer.loss = nil
        } catch {
            switch error {
            case .notFound, .refused: peer.loss = peer.loss ?? .shareEnded
            case .zoneLost(let reason): peer.loss = reason
            case .unreachable, .pause, .noAccount, .restricted, .storageFull, .positionExpired, .tooLarge, .changedOnServer:
                note(error)
                // It could not be asked, so nothing is concluded this time.
                peer.loss = nil
            }
        }
    }

    /// What a shelf this account cannot see is to the core: gone if it once was read and iCloud has said
    /// it is no more, and otherwise only unreachable.
    private func standing(of peer: HouseholdCloudPeerState) -> HouseholdShelfState {
        guard peer.hasBeenRead, let loss = peer.loss else { return .unreachable }
        if let until = peer.graceUntil, now() < until { return .unreachable }
        return .gone(reason: loss.rawValue)
    }
}
