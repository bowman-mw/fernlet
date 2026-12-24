// HouseholdCatchUpRadio+Connections.swift
// FernletSocial/Household
//
// One connection of the household's radio from its first byte to its end (household step 3a):
//
//   dialling    the engine was asked for a connection                      12 s
//   verifying   each side proves who it is, every frame sealed to the     25 s
//               other device (`HouseholdCatchUpSealedChannel`); then the
//               roster is read once more, and only then this side commits
//   talking     the desk's messages go back and forth, in one task         20 s
//   lingering   over; open a moment longer for the last message            1 s
//
// A dialler begins at the second. Whatever happens, a connection ends in `end(_:)`, and there only once.

import CryptoKit
import FernletConnections
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import Foundation
import ProximityKit

extension HouseholdCatchUpRadio {

    func index(of id: UUID) -> Int? { connections.firstIndex { $0.id == id } }

    // MARK: - A connection comes up

    /// The engine has a connection: the one this device dialled, or one it let in a moment ago.
    func connected(_ channel: any ProximityPeerChannel) {
        if let index = connections.firstIndex(where: { $0.peer.isSameEndpoint(as: channel.peer) }) {
            guard connections[index].phase == .dialling else { return }
            return introduce(index, over: channel)
        }
        guard isRunning, isOnAir, connections.count < Self.maxConnections,
              let device = admitted.removeValue(forKey: channel.peer.id), let partner = partners[device],
              !connections.contains(where: { $0.device.signing == device }) else {
            return engine.disconnectPeer(channel.peer)
        }
        connections.append(Connection(device: partner.keys, peer: channel.peer, phase: .verifying,
                                      deadline: uptime() + limits.verify, isScheduled: false))
        introduce(connections.count - 1, over: channel)
    }

    /// Begins the introduction, over a line on which every frame is sealed to the one device the code named and only
    /// that device's are heard, on both sides. With no key for such a line nothing is said.
    private func introduce(_ index: Int, over raw: any ProximityPeerChannel) {
        let device = connections[index].device
        let key: SymmetricKey
        do {
            key = try identity.householdRadioLineKey(with: device.agreement)
        } catch {
            return end(connections[index].id)
        }
        let channel = HouseholdCatchUpSealedChannel(
            raw, line: HouseholdCatchUpLineSeal(key: key, household: household, me: me.signing, other: device.signing))
        let policy = HouseholdCatchUpTrustPolicy(device: device.signing) { [weak self] in self?.isPartner(device) ?? false }
        let coordinator = ProximityCoordinator(
            identity: identity, transport: channel, ranging: NoopRangingProvider(), payloadHandler: self, trustPolicy: policy,
            replayCache: replayCache, displayName: "", capabilities: [ProximityCapability.wire2.rawValue],
            sealedIntroductionPeerKeyAgreementKey: device.agreement, timeoutSeconds: limits.coordinatorVerify)
        connections[index].peer = channel.peer
        connections[index].phase = .verifying
        connections[index].deadline = uptime() + limits.verify
        connections[index].coordinator = coordinator
        connections[index].channel = channel
        connections[index].trustPolicy = policy
        let id = connections[index].id
        connections[index].task = Task { [weak self] in
            // Ended before it began: nothing may be said, not even sealed.
            guard self?.index(of: id) != nil else { return }
            // Waits for this radio's own yes (`commit(_:with:)`), after it has read the roster again.
            await coordinator.begin(role: .browser, policy: .householdCatchUp)
            guard self?.index(of: id) != nil else { return }
            channel.notifyConnected()
        }
        connectionsRevision += 1
        wakeInTime()
    }

    /// Looks at how far each introduction has come: the observation of the coordinators' states calls it.
    func lookAtConnections() {
        // R2: bounded by maxConnections.
        for connection in connections where connection.phase == .verifying {
            switch connection.coordinator?.state {
            case .awaitingManualCommit(let who), .awaitingProximityCommit(let who):
                commit(connection.id, with: who)
            case .connected(let who):
                beginTalking(connection.id, with: who)
            case .ended, .failed:
                end(connection.id)
            default:
                break
            }
        }
        // One that failed after it was verified: the talk is cut. Where it happens at every try, the usual reason is two
        // clocks more than five minutes apart: every envelope says when it lapses, five minutes after its sender's clock,
        // and one other than a heartbeat that comes late fails the connection. (Against a phone on ProximityKit 0.4.0 or
        // older, whose heartbeats lapse after 30 to 60 seconds, a smaller gap can still end it.) Nothing here can tell,
        // so the line says only that.
        for connection in connections where connection.phase == .talking {
            switch connection.coordinator?.state {
            case .ended: end(connection.id)
            case .failed:
                FernletAuditLog.log("household.catchUp.failedInTheTalk")
                end(connection.id)
            default: break
            }
        }
    }

    /// Whether `who` is the one device the connection is for, and that device is still looked for.
    private func isTheOne(_ who: ProximityCoordinator.PeerIdentity?, of connection: Connection) -> Bool {
        who?.signingPublicKey == connection.device.signing && who?.keyAgreementPublicKey == connection.device.agreement
            && isPartner(connection.device)
    }

    /// The other side has proved who it is. The roster is read again, since much can have happened since the dial,
    /// and only then does this side commit: from there on its envelopes carry its keys, inside the line's seal. Until
    /// then the line lets out nothing but introductions, not even the answer to a heartbeat.
    private func commit(_ id: UUID, with who: ProximityCoordinator.PeerIdentity) {
        guard let index = index(of: id), let coordinator = connections[index].coordinator,
              let channel = connections[index].channel else { return }
        guard isTheOne(who, of: connections[index]) else { return end(id) }
        guard !connections[index].isCommitting else { return }
        connections[index].isCommitting = true
        let desk = self.desk
        let now = nowProvider()
        let reading = beginReading()
        connections[index].task = Task { [weak self] in
            let list = await desk.partners(now: now)
            guard !Task.isCancelled, self?.mayCommit(id, list, reading: reading) == true else { return }
            channel.isCommitted = true
            await coordinator.commitManualProximity()
        }
    }

    /// Takes the reading; a connection with somebody who is in it no more has ended with that.
    private func mayCommit(_ id: UUID, _ list: [HouseholdTodayPartner], reading: Int) -> Bool {
        take(list, reading: reading)
        return index(of: id) != nil
    }

    // MARK: - The talk

    /// Who is there is known: hands the connection to the desk, in one task until its end.
    private func beginTalking(_ id: UUID, with who: ProximityCoordinator.PeerIdentity) {
        guard let index = index(of: id), let coordinator = connections[index].coordinator else { return }
        let device = connections[index].device.signing
        guard isTheOne(who, of: connections[index]) else { return end(id) }
        if !connections[index].isScheduled {
            guard schedule.answered(device, now: uptime()) else { return end(id) }
            connections[index].isScheduled = true
        }
        guard talks.count < Self.maxTalks else { return end(id) }
        connections[index].phase = .talking
        connections[index].wasIn = partners[device]?.isIn == true
        connections[index].deadline = uptime() + limits.swap
        lastTalk += 1
        let number = lastTalk
        talks.insert(number)
        let line = Line(
            desk: desk, partner: device, number: number, coordinator: coordinator, inbox: connections[index].inbox, now: nowProvider,
            mayGoOn: { [weak self] in !Task.isCancelled && self?.mayTalk(id) == true },
            learned: { [weak self] in self?.learned(from: device) },
            saidKind: { [weak self] in self?.noteKind(of: device, isIPhone: $0) })
        // It waits for no earlier one with this device, which may hang in a line that is gone: the desk knows them apart.
        connections[index].task = Task { [weak self] in
            let ending = await Self.talk(line)
            self?.talkIsOver(id, device, number: number, ending)
        }
        wakeInTime()
    }

    /// What one talk needs, so that its task holds no radio.
    private struct Line {
        let desk: any HouseholdCatchUpDesk
        let partner: Data
        /// Which talk this is, for the desk.
        let number: Int
        let coordinator: ProximityCoordinator
        let inbox: HouseholdCatchUpInbox
        let now: () -> Date
        let mayGoOn: () -> Bool
        let learned: () -> Void
        let saidKind: (Bool) -> Void
    }

    /// One catch-up over one connection. Returns how the desk ended it. Where it did not, because the connection was
    /// cut or stopped, the desk is told here, and the answer is nil.
    private static func talk(_ line: Line) async -> HouseholdTodayEnding? {
        guard line.mayGoOn() else { return nil }
        if let ending = await exchange(line) { return ending }
        await line.desk.cut(line.partner, line: line.number)
        return nil
    }

    private static func exchange(_ line: Line) async -> HouseholdTodayEnding? {
        let begun = await line.desk.begin(with: line.partner, line: line.number, now: line.now())
        guard await send(begun, line), begun.ending == nil else { return begun.ending }
        // R2: bounded by the inbox (maxMessages), which ends when the connection does.
        for await message in line.inbox.messages {
            line.inbox.handedOver(message)
            guard line.mayGoOn() else { return nil }
            let reply = await line.desk.receive(message, from: line.partner, line: line.number, now: line.now())
            guard await send(reply, line), reply.ending == nil else { return reply.ending }
        }
        return nil
    }

    /// Sends what the desk answered, then tells of what it learned: where that is that this device is out, the last word
    /// has to be on its way before the radio looks for nobody any more. Returns whether all of it went.
    private static func send(_ reply: HouseholdTodayReply, _ line: Line) async -> Bool {
        let allWent = await sendMessages(of: reply, line)
        if case .finished = reply.ending { line.saidKind(reply.partnerIsPhone) }
        if reply.learnedSomething { line.learned() }
        return allWent
    }

    /// The messages of a reply, in order, each sealed to the verified device.
    private static func sendMessages(of reply: HouseholdTodayReply, _ line: Line) async -> Bool {
        // R2: bounded by a talk's messages (its parts, and one of each other kind).
        for message in reply.messages {
            guard line.mayGoOn() else { return false }
            do {
                try await line.coordinator.sendPayload(
                    payloadTypeToken: HouseholdCatchUpWire.token, summary: PayloadSummary(title: HouseholdCatchUpWire.title),
                    payload: HouseholdCatchUpWire.payload(message), sealed: true)
            } catch {
                // The connection is gone: the caller ends the talk, and the next meeting compares again.
                return false
            }
        }
        return true
    }

    /// Whether the talk may go on. Asked before every message: an answer may be 32 parts, worked out once. Somebody who was
    /// in when it began and is not any more gets none of the rest; the next meeting tells them so, and nothing else.
    private func mayTalk(_ id: UUID) -> Bool {
        guard let index = index(of: id), connections[index].phase == .talking, isPartner(connections[index].device) else { return false }
        return !connections[index].wasIn || partners[connections[index].device.signing]?.isIn == true
    }

    /// A catch-up with `device` brought something. Told also where the connection has gone meanwhile: it is here now.
    private func learned(from device: Data) {
        guard isRunning else { return }
        var generator = SystemRandomNumberGenerator()
        schedule.changed(by: device, now: uptime(), using: &generator)
        onLearned?()
        refresh()
        wakeInTime()
    }

    /// The talk's task is done. `ending` is nil where it was cut.
    private func talkIsOver(_ id: UUID, _ device: Data, number: Int, _ ending: HouseholdTodayEnding?) {
        talks.remove(number)
        guard let index = index(of: id), connections[index].phase == .talking else { return }
        guard let ending, ending.isMet else { return end(id) }
        noteSuccess(with: device)
        tellSchedule(index, ending)
        connections[index].phase = .lingering
        connections[index].deadline = uptime() + limits.linger
        if case .finished = ending { caughtUp(with: device) }
        wakeInTime()
    }

    private func caughtUp(with device: Data) {
        guard let partner = partners[device], partner.isIn else { return }
        if meetings[device] != nil { metInEpoch[device] = IdentityService.presenceEpoch(at: nowProvider()) }
        updateHere()
        if !partner.isOwn { onCaughtUp?(partner.member, device) }
    }

    /// Takes a payload ProximityKit opened. Only a catch-up's message, only sealed, only from the connection's own
    /// device and only while that is looked for; one too large ends the connection before anybody reads it.
    public func proximityCoordinator(
        _ coordinator: ProximityCoordinator, didReceive envelope: ProximityIdentityEnvelope, plaintext: Data,
        from peer: ProximityCoordinator.PeerIdentity?
    ) {
        guard let connection = connections.first(where: { $0.coordinator === coordinator }),
              connection.phase == .verifying || connection.phase == .talking else { return }
        guard envelope.senderSigningPublicKey == connection.device.signing, isTheOne(peer, of: connection) else {
            return end(connection.id)
        }
        guard envelope.payloadType == .householdCatchUp, envelope.payloadEncryption != .none else { return }
        guard let message = HouseholdCatchUpWire.message(plaintext), connection.inbox.put(message) else { return end(connection.id) }
    }

    // MARK: - A connection ends

    /// The engine says that a connection is gone.
    func disconnected(_ peer: PeerHandle) {
        guard let connection = connections.first(where: { $0.peer.isSameEndpoint(as: peer) }) else { return }
        end(connection.id)
    }

    /// Ends the connections whose step has taken too long.
    func endTheLate() {
        let now = uptime()
        for connection in connections where connection.deadline <= now { end(connection.id) }
    }

    /// The one way a connection ends, whatever the reason: its task is cancelled, which tells the desk, the
    /// connection is closed, its place is free, and the schedule knows. Does nothing for one that has ended.
    func end(_ id: UUID) {
        guard let index = index(of: id) else { return }
        noteFailure(of: connections[index])
        if connections[index].isScheduled { schedule.failed(connections[index].device.signing, now: uptime()) }
        let connection = connections.remove(at: index)
        connectionsRevision += 1
        Self.release(connection)
        engine.disconnectPeer(connection.peer)
        wakeInTime()
    }

    private func tellSchedule(_ index: Int, _ ending: HouseholdTodayEnding) {
        let device = connections[index].device.signing
        connections[index].isScheduled = false
        schedule.finished(device, epoch: meetings[device]?.number ?? lastMeeting, again: ending.isCutShort, now: uptime())
    }

    /// Lets go of everything a connection holds.
    static func release(_ connection: Connection) {
        connection.task?.cancel()
        connection.inbox.close()
        guard let coordinator = connection.coordinator else { return }
        // Stops its own timers, and what it would do about a connection that was lost: come back.
        Task { await coordinator.cancel() }
    }
}
