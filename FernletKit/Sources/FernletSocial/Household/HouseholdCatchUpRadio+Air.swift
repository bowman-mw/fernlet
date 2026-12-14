// HouseholdCatchUpRadio+Air.swift
// FernletSocial/Household
//
// Whom the household's radio looks for, what it puts on the air, whom it hears and whom it dials (household
// step 3a). Hearing a device's code is no proof of it: here it only decides whom to ask.

import FernletFoundation
import FernletHousehold
import Foundation
import ProximityKit

extension HouseholdCatchUpRadio {

    // MARK: - Whom to look for

    /// The number of a reading of whom to look for that begins now.
    func beginReading() -> Int {
        lastReading += 1
        return lastReading
    }

    /// Takes a reading of whom to look for, unless a later one was taken already. Ends the connections with
    /// devices that are in it no more, and changes what is on the air where it changed.
    func take(_ list: [HouseholdTodayPartner], reading: Int) {
        guard isRunning, reading > lastReadingTaken else { return }
        lastReadingTaken = reading
        let others = list.filter { $0.keys.signing != me.signing }.prefix(HouseholdCatchUpTags.advertisedCount)
        let now = Dictionary(others.map { ($0.keys.signing, $0) }, uniquingKeysWith: { first, _ in first })
        guard now != partners || tags == nil else { return }
        partners = now
        // R2: bounded by maxConnections.
        for connection in connections where !isPartner(connection.device) { end(connection.id) }
        changeCodes()
    }

    /// Whether `device` is looked for, with these very keys.
    func isPartner(_ device: HouseholdDeviceKeys) -> Bool { partners[device.signing]?.keys == device }

    // MARK: - On the air

    /// Puts this epoch's codes on the air, under a name and a certificate made for it. With nobody to look for
    /// there is nothing on the air.
    func changeCodes() {
        guard isRunning else { return }
        let now = nowProvider()
        let epoch = IdentityService.presenceEpoch(at: now)
        guard !partners.isEmpty, hasPosture(for: epoch, at: now) else { return leaveTheAir() }
        let fresh = HouseholdCatchUpTags(identity: identity, household: household, me: me.signing,
                                         partners: partners.values.map(\.keys), epoch: epoch)
        let isNew = fresh.epoch != tags?.epoch || fresh.advertised != tags?.advertised
        tags = fresh
        if !isOnAir {
            isOnAir = true
            do {
                try engine.start(tags: fresh.advertised)
            } catch {
                FernletAuditLog.log("household.catchUp.startFailed", context: ["error": String(describing: type(of: error))])
                return stop()
            }
        } else if isNew {
            // Only then: it withdraws this device's record for a moment.
            engine.republish(tags: fresh.advertised)
        }
        // R2: bounded by maxSightings.
        for (id, sighting) in sightings { sightings[id]?.match = fresh.match(sighting.codes) }
        noteWhoIsNear()
        wakeInTime()
    }

    /// Whether the engine has a name and a certificate for `epoch`. They are made once an epoch, also when that
    /// fails: then this device is off the air until the next, rather than under an old name.
    private func hasPosture(for epoch: UInt64, at now: Date) -> Bool {
        if engine.postureEpoch == epoch { return true }
        guard postureFailedEpoch != epoch else { return false }
        do {
            _ = try engine.rotatePosture(at: now)
            postureFailedEpoch = nil
            return true
        } catch {
            postureFailedEpoch = epoch
            FernletAuditLog.log("household.catchUp.postureFailed", context: ["error": String(describing: type(of: error))])
            return false
        }
    }

    /// Ends every connection and takes this device off the air. What the schedule knows of each device stays.
    func leaveTheAir() {
        // R2: bounded by maxConnections.
        for connection in connections { end(connection.id) }
        engine.stop()
        isOnAir = false
        tags = nil
        sightings = [:]
        admitted = [:]
        noteWhoIsNear()
    }

    // MARK: - Whom this device hears

    /// A record is on the air, or changed.
    func heard(_ peer: PeerHandle, codes: Set<String>) {
        guard isRunning, isOnAir else { return }
        if sightings[peer.id] == nil, sightings.count >= Self.maxSightings {
            guard let other = sightings.first(where: { $0.value.match == nil })?.key else { return }
            sightings[other] = nil
        }
        var sighting = Sighting(peer: peer, codes: codes, match: tags?.match(codes))
        sighting.dialledAt = sightings[peer.id]?.dialledAt ?? sighting.dialledAt
        sightings[peer.id] = sighting
        noteWhoIsNear()
        wakeInTime()
    }

    /// A record left the air. Its device counts as near a little longer.
    func lost(_ peer: PeerHandle) {
        guard sightings[peer.id] != nil else { return }
        sightings[peer.id]?.lostAt = uptime()
        wakeInTime()
    }

    /// Forgets the records that did not come back in time.
    func dropTheGone() {
        let now = uptime()
        let gone = sightings.filter { $0.value.lostAt.map { now - $0 >= limits.lostGrace } ?? false }.keys
        guard !gone.isEmpty else { return }
        // R2: bounded by maxSightings.
        for id in gone {
            sightings[id] = nil
            admitted[id] = nil
        }
        noteWhoIsNear()
    }

    /// Works out which devices are near and tells the schedule.
    private func noteWhoIsNear() {
        var newest: [Data: UInt64] = [:]
        var onAir: Set<Data> = []
        // R2: bounded by maxSightings.
        for sighting in sightings.values {
            guard let match = sighting.match else { continue }
            newest[match.device] = max(newest[match.device] ?? 0, match.epoch)
            if sighting.lostAt == nil { onAir.insert(match.device) }
        }
        for device in Array(meetings.keys) where newest[device] == nil {
            meetings[device] = nil
            metInEpoch[device] = nil
            schedule.lost(device)
        }
        for (device, epoch) in newest where meetings[device].map({ epoch > $0.epoch }) ?? true {
            lastMeeting += 1
            meetings[device] = Meeting(epoch: epoch, number: lastMeeting)
        }
        let now = uptime()
        for device in onAir {
            if let meeting = meetings[device] { schedule.sighted(device, epoch: meeting.number, now: now) }
        }
        updateHere()
    }

    /// The record to reach `device` by: the one with the newest code, and of two such the one not dialled last,
    /// so that a stranger who repeats a code cannot keep this device from the real one.
    private func sighting(of device: Data, evenIfLost: Bool) -> Sighting? {
        sightings.values.filter { $0.match?.device == device && (evenIfLost || $0.lostAt == nil) }.max {
            ($0.lostAt == nil ? 1 : 0, $0.match?.epoch ?? 0, -$0.dialledAt) < ($1.lostAt == nil ? 1 : 0, $1.match?.epoch ?? 0, -$1.dialledAt)
        }
    }

    // MARK: - Dialling and being dialled

    /// Dials whom the schedule says, with the code this device has on the air for them.
    func dialWhoIsDue() {
        guard isOnAir else { return }
        let now = uptime()
        // R2: bounded by the schedule's two connections at a time.
        for device in schedule.takeDue(now: now) {
            if let ready = whenThereIsRoom(for: device) {
                schedule.putOff(device, until: ready)
                continue
            }
            guard connections.count < Self.maxConnections, !connections.contains(where: { $0.device.signing == device }),
                  let partner = partners[device], let code = tags?.own[device],
                  let sighting = sighting(of: device, evenIfLost: false) else {
                schedule.failed(device, now: now)
                continue
            }
            sightings[sighting.peer.id]?.dialledAt = now
            connections.append(Connection(device: partner.keys, peer: sighting.peer, phase: .dialling,
                                          deadline: now + limits.connect, isScheduled: true))
            connectionsRevision += 1
            engine.dial(sighting.peer, helloTag: code)
        }
    }

    /// When `device` can be dialled, where it can't be now: a connection that names it is open already, or every place is
    /// taken. Neither is a failure of that device's, whoever is at the other end: somebody who repeats its code could
    /// else keep this phone from trying the real one.
    private func whenThereIsRoom(for device: Data) -> TimeInterval? {
        if let open = connections.first(where: { $0.device.signing == device }) { return open.deadline }
        guard connections.count >= Self.maxConnections else { return nil }
        return connections.map(\.deadline).min()
    }

    /// Whether somebody who dialled and claims `code` may connect: only the device the code names, only while its
    /// own record is on the air too, and only where a place is free. Answers with that record, or with the one
    /// already connected to, where the engine settles which of the two connections stays.
    func answerDialler(_ code: String) -> PeerHandle? {
        guard isRunning, isOnAir, let device = tags?.expected[code]?.device, partners[device] != nil else { return nil }
        let peer: PeerHandle
        if let connection = connections.first(where: { $0.device.signing == device }) {
            peer = connection.peer
        } else if connections.count < Self.maxConnections, let sighting = sighting(of: device, evenIfLost: true) {
            peer = sighting.peer
        } else {
            return nil
        }
        admitted[peer.id] = device
        return peer
    }
}
