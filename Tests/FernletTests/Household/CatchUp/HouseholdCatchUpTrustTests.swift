// HouseholdCatchUpTrustTests.swift
// Who the household radio talks to, and how a connection ends (step 3a): strangers, repeated codes and forged
// introductions are refused before this phone says who it is; somebody blocked in the middle hears no more; and
// whatever ends a connection ends it once, with nothing sent or handed over afterwards.

import CryptoKit
import FernletConnections
import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold
@testable import FernletSocial
@testable import ProximityKit

@MainActor
@Suite(.serialized)
struct HouseholdCatchUpTrustTests {

    private func pair(_ home: CatchUpHome) throws -> (a: CatchUpPhone, b: CatchUpPhone, desks: [ScriptedDesk]) {
        let two = [try home.phone("one"), try home.phone("two")].sorted { $0.keys.signing.lexicographicallyPrecedes($1.keys.signing) }
        let desks = [ScriptedDesk([two[1].partner()]), ScriptedDesk([two[0].partner()])]
        for (phone, desk) in zip(two, desks) { phone.open(home.household, desk) }
        return (two[0], two[1], desks)
    }

    /// Both on and connected by `a`, as far as `phase`.
    private func connect(_ a: CatchUpPhone, _ b: CatchUpPhone) async {
        a.radio?.start()
        b.radio?.start()
        #expect(await comesTrue { a.radio?.sightings.count == 1 && b.radio?.sightings.count == 1 })
        a.radio?.tick()
    }

    /// As far as both desks at work.
    private func talk(_ a: CatchUpPhone, _ b: CatchUpPhone, _ desks: [ScriptedDesk]) async {
        await connect(a, b)
        #expect(await comesTrue { a.radio?.connections.first?.phase == .talking && b.radio?.connections.first?.phase == .talking })
        #expect(await comesTrue { await desks[0].begun.count == 1 })
        #expect(await comesTrue { await desks[1].begun.count == 1 })
    }

    /// Whether a frame is an introduction sealed for `receiver` inside the line's seal, and so says nothing to anybody else.
    private func isSealedIntroduction(_ sealed: Data, from sender: CatchUpPhone, to receiver: CatchUpPhone, in home: CatchUpHome) -> Bool {
        guard (try? JSONSerialization.jsonObject(with: sealed)) == nil,
              let frame = (try? receiver.line(to: sender, in: home.household))?.open(sealed) else { return false }
        guard let object = try? JSONSerialization.jsonObject(with: frame) as? [String: Any] else { return false }
        return object.count == 1 && (try? JSONDecoder().decode(SealedIntroductionEnvelope.self, from: frame)) != nil
    }

    private func frames(of phone: CatchUpPhone, in home: CatchUpHome) -> [Data] {
        let names = Set(phone.ups.flatMap { $0.records.map(\.name) })
        return home.air.frames.filter { names.contains($0.from) }.map(\.data)
    }

    // MARK: - Strangers

    /// Only a code that names a device this phone looks for, whose own record it hears, lets a dialler in.
    @Test func onlyAKnownCodeLetsADiallerIn() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, _) = try pair(home)
        let stranger = try home.phone("stranger")
        a.radio?.start()
        #expect(await comesTrue { a.radio?.isOnAir == true })
        let resolve = try #require(a.up?.resolveDialer)
        let epoch = IdentityService.presenceEpoch(at: a.date)
        func code(of phone: CatchUpPhone, _ epoch: UInt64) throws -> String {
            try #require(HouseholdCatchUpTags(identity: phone.identity, household: home.household, me: phone.keys.signing,
                                              partners: [a.keys], epoch: epoch).own[a.keys.signing])
        }
        #expect(resolve(try code(of: b, epoch)) == nil, "its code, but nobody's record on the air")
        b.radio?.start()
        #expect(await comesTrue { a.radio?.sightings.count == 1 })
        #expect(resolve(try code(of: b, epoch)) != nil)
        #expect(resolve(try code(of: b, epoch - 1)) != nil)
        #expect(resolve(try code(of: b, epoch - 2)) == nil)
        #expect(resolve(try code(of: stranger, epoch)) == nil)
        for own in a.codes { #expect(resolve(own) == nil, "this phone's own, repeated") }
        #expect(resolve("") == nil)
        a.radio?.stop()
        #expect(resolve(try code(of: b, epoch)) == nil)
    }

    /// Somebody who dials with a heard code is connected to, and gets one thing: an introduction sealed for somebody
    /// else. They can't open it, nothing else comes, not for a heartbeat and not for their own name, and after 25
    /// seconds the place is free again. (One who passes on what the real device answers is
    /// `HouseholdCatchUpSealedChannelTests.whoeverPassesTheFramesOnReadsNothingThatLasts`.)
    @Test func aDiallerWithARepeatedCodeLearnsNothing() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        b.radio?.start()
        #expect(await comesTrue { b.codes.count == 24 })
        let heard = b.codes, claimed = try #require(b.radio?.tags?.own[a.keys.signing])
        b.radio?.stop()
        let stranger = try home.phone("stranger")
        let theirs = CatchUpAirRadio(label: "stranger", air: home.air)
        a.radio?.start()
        #expect(await comesTrue { a.radio?.isOnAir == true })
        theirs.advertise(heard, as: "fn-stranger")
        #expect(a.radio?.meetings.count == 1, "they pass for that device on the air")
        #expect(a.radio?.here == [])
        let me = try #require(theirs.handle(of: a.up?.advertisedName ?? ""))
        theirs.dial(me, helloTag: claimed)
        #expect(await comesTrue { !frames(of: a, in: home).isEmpty })
        let heartbeat = try ProximityIdentityEnvelope.signed(
            identityService: stranger.identity, senderDisplayName: "", payloadTypeToken: PayloadType.sessionHeartbeat.rawValue,
            payloadSummary: PayloadSummary(title: "Heartbeat"), payload: Data(#"{"kind":"ping"}"#.utf8))
        try await theirs.send(try JSONEncoder().encode(heartbeat), to: me, mode: .reliable)
        await letThingsHappen()
        let said = frames(of: a, in: home)
        #expect(said.count == 1 && said.allSatisfy { isSealedIntroduction($0, from: a, to: b, in: home) })
        #expect(try stranger.line(to: a, in: home.household).open(try #require(said.first)) == nil)
        a.pass(25)
        // Its place is free; this phone may at most have dialled that record by itself meanwhile.
        #expect(a.radio?.connections.allSatisfy { $0.phase == .dialling } == true)
        #expect(await desks[0].begun.isEmpty)
        #expect(await desks[0].cuts.isEmpty)
        #expect(a.caughtUp.isEmpty && a.radio?.here == [])
    }

    /// A stranger who repeats b's code holds a connection that names b. This phone's own dial to b is put off until that
    /// ends, and it is no failure of b's: it is dialled then, not after the growing wait that follows one.
    @Test func aStrangerInAPlaceDoesNotCountAgainstTheRealDevice() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, _) = try pair(home)
        a.radio?.start()
        b.radio?.start()
        #expect(await comesTrue { a.radio?.sightings.count == 1 && b.codes.count == 24 })
        let claimed = try #require(b.radio?.tags?.own[a.keys.signing])
        let theirs = CatchUpAirRadio(label: "stranger", air: home.air)
        theirs.advertise(b.codes, as: "fn-stranger")
        theirs.dial(try #require(theirs.handle(of: a.up?.advertisedName ?? "")), helloTag: claimed)
        #expect(await comesTrue { a.radio?.connections.first?.phase == .verifying })
        a.radio?.tick()
        a.pass(20)
        #expect(a.up?.dials.isEmpty == true && a.radio?.connections.count == 1)
        a.pass(5)
        #expect(a.up?.dials.count == 1, "as soon as the place is free")
    }

    /// An introduction sealed to this phone that names the right agreement key, but is signed by somebody else, is not
    /// answered, sealed or open, though its sender asks with a heartbeat behind it: without the line's key it is dropped.
    /// And with it, which takes a private key of one of the two, the trust policy ends the connection: the line's seal
    /// says nothing of who signs.
    @Test func aForgedIntroductionIsRefused() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        b.radio?.start()
        #expect(await comesTrue { b.codes.count == 24 })
        let heard = b.codes, claimed = try #require(b.radio?.tags?.own[a.keys.signing])
        b.radio?.stop()
        let stranger = try home.phone("stranger")
        let theirs = CatchUpAirRadio(label: "stranger", air: home.air)
        a.radio?.start()
        #expect(await comesTrue { a.radio?.isOnAir == true })
        theirs.advertise(heard, as: "fn-stranger")
        let me = try #require(theirs.handle(of: a.up?.advertisedName ?? ""))
        theirs.dial(me, helloTag: claimed)
        #expect(await comesTrue { frames(of: a, in: home).count == 1 })
        let vocabulary = ProximityNamespace.fernlet.family.vocabulary.session
        func forged(_ token: String) throws -> Data {
            var envelope = ProximityIdentityEnvelope(
                schemaVersion: 2, envelopeID: UUID(), senderSigningPublicKey: stranger.keys.signing,
                senderKeyAgreementPublicKey: b.keys.agreement, senderDisplayName: "", recipientFingerprint: nil,
                payloadTypeToken: token, payloadEncryption: .none, payloadSummary: PayloadSummary(title: "Hello"),
                payload: Data(#"{"rangingMode":"rssi","kind":"ping"}"#.utf8), createdAt: Date(), expiresAt: nil, signature: Data())
            envelope.signature = try stranger.identity.sign(canonicalBytes(for: envelope, in: .fernlet),
                                                            purpose: stranger.identity.purposes.signature.identityEnvelopeV2)
            return try JSONEncoder().encode(envelope)
        }
        let sealed = try stranger.identity.seal(try forged(vocabulary.identityIntroduction.payloadType), to: a.keys.agreement)
        let introduction = try JSONEncoder().encode(SealedIntroductionEnvelope(sealedIntroduction: sealed))
        try await theirs.send(introduction, to: me, mode: .reliable)
        try await theirs.send(try stranger.line(to: a, in: home.household).seal(introduction), to: me, mode: .reliable)
        try await theirs.send(try forged(vocabulary.heartbeat.payloadType), to: me, mode: .reliable)
        await letThingsHappen()
        #expect(a.radio?.connections.first?.phase == .verifying && frames(of: a, in: home).count == 1, "none of it was heard")
        let line = try b.line(to: a, in: home.household)
        try await theirs.send(try line.seal(introduction), to: me, mode: .reliable)
        // Already gone, or refused when it comes.
        do {
            try await theirs.send(try line.seal(try forged(vocabulary.heartbeat.payloadType)), to: me, mode: .reliable)
        } catch {
            #expect(error is PeerTransportError)
        }
        #expect(await comesTrue { a.radio?.connections.isEmpty == true })
        await letThingsHappen()
        #expect(frames(of: a, in: home).count == 1, "nothing was answered")
        #expect(await desks[0].begun.isEmpty)
        #expect(theirs.tunnels.isEmpty)
    }

    /// A trust policy that lets one key through, and only while it is looked for.
    @Test func theTrustPolicyKnowsOneKey() {
        var isPartner = true
        let key = Data(repeating: 1, count: 32), other = Data(repeating: 2, count: 32)
        let policy = HouseholdCatchUpTrustPolicy(device: key) { isPartner }
        #expect(!policy.isRevokedProximitySigningKey(key) && !policy.isBlockedProximitySigningKey(key))
        #expect(policy.isRevokedProximitySigningKey(other) && policy.isBlockedProximitySigningKey(other))
        #expect(!policy.isTrustedProximityPeer(signingPublicKey: key), "nobody is confirmed for being trusted")
        isPartner = false
        #expect(policy.isRevokedProximitySigningKey(key) && policy.isBlockedProximitySigningKey(key))
    }

    // MARK: - Every payload is checked again

    /// On a verified connection: an envelope somebody else signed ends it, and its content goes nowhere. Where it does
    /// not even come under the line's seal it is not heard at all.
    @Test func anotherKeyOnTheSameConnectionEndsIt() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        let other = try home.phone("other")
        await talk(a, b, desks)
        #expect(await comesTrue { await desks[0].received.count >= 1 })
        let body = HouseholdCatchUpWire.payload(Data([9, 9]))
        let envelope = try ProximityIdentityEnvelope.signed(
            identityService: other.identity, senderDisplayName: "", payloadTypeToken: HouseholdCatchUpWire.token,
            payloadEncryption: .sealedTo(recipientKeyAgreementPublicKey: a.keys.agreement), payloadSummary: PayloadSummary(title: "Catch-up"),
            payload: try other.identity.seal(body, to: a.keys.agreement, format: .wire2))
        let peer = try #require(b.radio?.connections.first?.peer)
        let frame = try JSONEncoder().encode(envelope)
        try await b.up?.send(frame, to: peer, mode: .reliable)
        await letThingsHappen()
        #expect(a.radio?.connections.first?.phase == .talking)
        try await b.up?.send(try b.line(to: a, in: home.household).seal(frame), to: peer, mode: .reliable)
        #expect(await comesTrue { a.radio?.connections.isEmpty == true && a.radio?.talks.isEmpty == true })
        #expect(await desks[0].received == [Data([1])], "only what the other phone's desk began with")
        #expect(await desks[0].cuts == [b.keys.signing])
    }

    /// Another kind of payload from the right device is dropped, and the catch-up goes on.
    @Test func anotherKindOfPayloadIsDropped() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        await talk(a, b, desks)
        let line = try #require(b.radio?.connections.first?.coordinator)
        for type in [PayloadType.friendState, .householdJoin, .inspectorEcho] {
            try await line.sendPayload(payloadTypeToken: type.rawValue, summary: PayloadSummary(title: "x"),
                                       payload: HouseholdCatchUpWire.payload(Data([7])), sealed: true)
        }
        try await line.sendPayload(payloadTypeToken: HouseholdCatchUpWire.token, summary: PayloadSummary(title: "x"),
                                   payload: HouseholdCatchUpWire.payload(Data([8])), sealed: true)
        #expect(await comesTrue { await desks[0].received.count >= 2 })
        #expect(await desks[0].received == [Data([1]), Data([8])])
        #expect(a.radio?.connections.first?.phase == .talking)
        // The right kind, not sealed: refused by the envelope's own rule, and the connection ends.
        try await line.sendPayload(payloadTypeToken: HouseholdCatchUpWire.token, summary: PayloadSummary(title: "x"),
                                   payload: HouseholdCatchUpWire.payload(Data([9])), sealed: false)
        #expect(await comesTrue { a.radio?.connections.isEmpty == true })
        #expect(await desks[0].received.count == 2)
    }

    // MARK: - Somebody goes in the middle

    /// Blocked between the dial and the proof of who is there: the roster is read again, and this phone, which has
    /// said nothing yet that anybody but that device could read, says nothing more.
    @Test func blockedBeforeItIsVerified() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        a.radio?.start()
        b.radio?.start()
        #expect(await comesTrue { a.radio?.sightings.count == 1 && b.radio?.sightings.count == 1 })
        await desks[0].set([])
        a.radio?.tick()
        #expect(a.radio?.connections.count == 1)
        #expect(await comesTrue { a.radio?.connections.isEmpty == true && a.radio?.isOnAir == false })
        await letThingsHappen()
        #expect(await desks[0].begun.isEmpty)
        #expect(frames(of: a, in: home).allSatisfy { isSealedIntroduction($0, from: a, to: b, in: home) })
    }

    /// The other side commits first and asks whether this phone is there, while this one still reads its roster. It gets
    /// no answer: until that is read, all this phone has sent is its introduction. Read without them, nothing follows.
    @Test func nothingIsAnsweredBeforeTheRosterIsRead() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        a.radio?.start()
        b.radio?.start()
        #expect(await comesTrue { a.radio?.sightings.count == 1 && b.radio?.sightings.count == 1 })
        await desks[0].hold(.partners)
        a.radio?.tick()
        #expect(await comesTrue { await desks[0].isWaiting && a.radio?.connections.first?.isCommitting == true })
        // Its heartbeat, and what its desk begins with.
        #expect(await comesTrue { frames(of: b, in: home).filter { !isSealedIntroduction($0, from: b, to: a, in: home) }.count >= 2 })
        await letThingsHappen()
        #expect(frames(of: a, in: home).allSatisfy { isSealedIntroduction($0, from: a, to: b, in: home) })
        await desks[0].set([])
        await desks[0].letGo()
        #expect(await comesTrue { a.radio?.connections.isEmpty == true })
        await letThingsHappen()
        #expect(await desks[0].begun.isEmpty)
        #expect(frames(of: a, in: home).allSatisfy { isSealedIntroduction($0, from: a, to: b, in: home) })
    }

    /// Blocked or no longer looked for while the two talk: the connection ends, and what the desk still answers is
    /// not sent.
    @Test func blockedInTheMiddleOfTheTalk() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        await desks[0].hold(.receive)
        await desks[0].answer { _ in HouseholdTodayReply(messages: [Data([4, 4])]) }
        await talk(a, b, desks)
        #expect(await comesTrue { await desks[0].isWaiting })
        await desks[0].set([])
        a.radio?.refresh()
        #expect(await comesTrue { a.radio?.connections.isEmpty == true })
        let said = home.air.frames.count
        await desks[0].letGo()
        #expect(await comesTrue { a.radio?.talks.isEmpty == true })
        #expect(home.air.frames.count == said)
        #expect(await desks[0].cuts == [b.keys.signing])
        #expect(await desks[1].received.contains(Data([4, 4])) == false)
    }

    /// Taken out while an answer of many parts is on its way: the part under way goes, and none of the rest. The device is
    /// still looked for, to be told that it is out.
    @Test func takenOutInTheMiddleOfAnAnswer() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        let parts = (0 ..< 20).map { Data([4, UInt8($0)]) }
        await desks[0].answer { _ in HouseholdTodayReply(messages: parts) }
        await desks[0].hold(.receive)
        await talk(a, b, desks)
        #expect(await comesTrue { await desks[0].isWaiting })
        var isHeldUp = true
        a.up?.beforeSending = { while isHeldUp { try? await Task.sleep(for: .milliseconds(2)) } }
        await desks[0].letGo()
        await letThingsHappen()
        await desks[0].set([b.partner(isIn: false)])
        a.radio?.refresh()
        #expect(await comesTrue { a.radio?.partners[b.keys.signing]?.isIn == false })
        isHeldUp = false
        #expect(await comesTrue { a.radio?.connections.isEmpty == true && a.radio?.talks.isEmpty == true })
        #expect(await desks[1].received.filter { $0.first == 4 }.count <= 1)
        #expect(a.radio?.isOnAir == true, "and a later meeting tells the device")
        #expect(await desks[0].cuts == [b.keys.signing])
    }

    /// The same device under another agreement key is not the one the connection was made for.
    @Test func otherKeysAreAnotherDevice() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        await talk(a, b, desks)
        let changed = try #require(HouseholdDeviceKeys(signing: b.keys.signing, agreement: Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation))
        await desks[0].set([HouseholdTodayPartner(keys: changed, member: b.partner().member, isOwn: false, isIn: true)])
        a.radio?.refresh()
        #expect(await comesTrue { a.radio?.connections.isEmpty == true && a.radio?.isOnAir == true })
    }

    // MARK: - Every end

    /// 12 seconds to connect. The next try follows half a minute later.
    @Test func nobodyAnswersADial() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        a.radio?.start()
        b.radio?.start()
        #expect(await comesTrue { a.radio?.sightings.count == 1 && b.up != nil })
        b.up?.answersNobody = true
        a.radio?.tick()
        a.pass(11.5)
        #expect(a.radio?.connections.first?.phase == .dialling)
        a.pass(0.5)
        #expect(a.radio?.connections.isEmpty == true)
        a.pass(29)
        #expect(a.up?.dials.count == 1)
        a.pass(1)
        #expect(a.up?.dials.count == 2)
        #expect(await desks[0].begun.isEmpty)
        #expect(await desks[0].cuts.isEmpty)
    }

    /// 25 seconds to know who is there.
    @Test func nobodySaysWhoTheyAre() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        a.radio?.start()
        b.radio?.start()
        #expect(await comesTrue { a.radio?.sightings.count == 1 && b.radio?.sightings.count == 1 })
        var isMute = true
        b.up?.beforeSending = { while isMute { await Task.yield(); try? await Task.sleep(for: .milliseconds(5)) } }
        a.radio?.tick()
        #expect(await comesTrue { a.radio?.connections.first?.phase == .verifying })
        a.pass(24)
        #expect(a.radio?.connections.count == 1)
        a.pass(1)
        #expect(a.radio?.connections.isEmpty == true)
        isMute = false
        await letThingsHappen()
        #expect(await desks[0].begun.isEmpty)
        #expect(await desks[0].cuts.isEmpty)
    }

    /// 20 seconds to talk. The desk hears that it was cut, once.
    @Test func aTalkThatTakesTooLongIsCut() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        await talk(a, b, desks)
        a.pass(19)
        #expect(a.radio?.connections.first?.phase == .talking)
        a.pass(1)
        #expect(a.radio?.connections.isEmpty == true)
        #expect(await comesTrue { a.radio?.talks.isEmpty == true && b.radio?.talks.isEmpty == true && home.isQuiet })
        #expect(await desks[0].cuts == [b.keys.signing])
        #expect(await desks[1].cuts == [a.keys.signing], "and the other side, whose line went dead")
    }

    /// Stopped while the desk works: at each step, nothing is sent or handed over afterwards, and the desk is told
    /// at most once.
    @Test(arguments: [ScriptedDesk.Step.partners, .begin, .receive])
    func stoppedInTheMiddle(step: ScriptedDesk.Step) async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        await desks[0].answerBegin(HouseholdTodayReply(messages: [Data([1])]))
        await desks[0].answer { _ in HouseholdTodayReply(messages: [Data([5])], learnedSomething: true) }
        a.radio?.start()
        b.radio?.start()
        #expect(await comesTrue { a.radio?.sightings.count == 1 && b.radio?.sightings.count == 1 })
        await desks[0].hold(step)
        a.radio?.tick()
        #expect(await comesTrue { await desks[0].isWaiting })
        #expect(await desks[0].isWaiting)
        a.radio?.stop()
        #expect(a.radio?.isListening == false && a.radio?.connections.isEmpty == true && a.radio?.here == [])
        let said = frames(of: a, in: home).count, asked = await desks[0].received.count
        await desks[0].letGo()
        await letThingsHappen()
        #expect(frames(of: a, in: home).count == said)
        #expect(await desks[0].received.count == asked)
        #expect(await desks[0].cuts == (step == .partners ? [] : [b.keys.signing]))
        #expect(a.radio?.talks.isEmpty == true && a.learned == 0)
        #expect(home.air.openEnds == 0)
        #expect(a.radio?.schedule.nextDue == nil)
    }

    /// Stopped and started again at once, while the first talk hangs, as one does whose line ProximityKit never comes back
    /// from: the second begins all the same, and what the first one still does is told apart by its number.
    @Test func aNewTalkDoesNotWaitForOneThatHangs() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        await desks[0].hold(.begin)
        await talk(a, b, desks)
        #expect(await comesTrue { await desks[0].isWaiting })
        a.radio?.stop()
        a.radio?.start()
        #expect(await comesTrue { a.radio?.sightings.count == 1 && b.radio?.connections.isEmpty == true })
        for _ in 0 ..< 4 {
            a.pass(10)
            b.pass(10)
            await letThingsHappen()
        }
        #expect(await comesTrue { a.radio?.connections.first?.phase == .talking })
        #expect(await comesTrue { await desks[0].begun.count >= 2 }, "while the first still hangs")
        #expect(a.radio?.talks.count == 2)
        await desks[0].letGo()
        #expect(await comesTrue { a.radio?.talks.count == 1 })
        #expect(await desks[0].begun.count == 2)
        #expect(await desks[0].lines == [1, 2], "each under a number of its own")
        #expect(await desks[0].cuts.count == 1)
        #expect(a.radio?.connections.first?.phase == .talking)
    }

    /// The line breaks: each side's desk is told once. A talk the desk ended itself is never cut as well.
    @Test func aBrokenLineAndAFinishedOne() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        await talk(a, b, desks)
        let id = try #require(a.up?.tunnels.keys.first), other = try #require(b.up?.tunnels.keys.first)
        a.up?.lostTunnel(id)
        b.up?.lostTunnel(other)
        #expect(a.radio?.connections.isEmpty == true && b.radio?.connections.isEmpty == true)
        #expect(await comesTrue { a.radio?.talks.isEmpty == true && b.radio?.talks.isEmpty == true })
        #expect(await desks[0].cuts.count == 1)
        #expect(await desks[1].cuts.count == 1)
        for desk in desks { await desk.answerBegin(HouseholdTodayReply(ending: .outOfTurn)) }
        for _ in 0 ..< 4 { await home.pass(10) }
        #expect(await comesTrue { home.isQuiet })
        #expect(await desks[0].begun.count >= 2)
        #expect(await desks[0].cuts.count == 1)
        #expect(await desks[1].cuts.count == 1)
        #expect(a.caughtUp.isEmpty)
    }

    /// Let go of without a stop, in the middle of a talk: nothing keeps it, its line closes, and the desk is told.
    @Test func lettingGoOfTheRadioEndsEverything() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        await desks[0].hold(.receive)
        await talk(a, b, desks)
        #expect(await comesTrue { await desks[0].isWaiting })
        weak let radio = a.radio
        weak let coordinator = a.radio?.connections.first?.coordinator
        #expect(radio != nil && coordinator != nil)
        a.close()
        #expect(radio == nil)
        #expect(await comesTrue { home.air.openEnds == 0 })
        await desks[0].letGo()
        #expect(await comesTrue { await !desks[0].cuts.isEmpty })
        #expect(await desks[0].cuts == [b.keys.signing])
        #expect(await comesTrue { coordinator == nil })
        #expect(!home.air.radios.contains { $0.label == a.label })
    }

    /// The real desk in a task that was cancelled says nothing and writes nothing: its gate asks for both.
    @Test func aCancelledTaskGetsNothingFromTheDesk() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        try await home.live(["me", "sam"])
        let desk = try #require(home.desks["me"]), sam = home.the("sam").keys.signing, now = home.the("me").date
        #expect(await desk.partners(now: now).map(\.keys.signing) == [sam])
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return (await desk.begin(with: sam, now: now), await desk.partners(now: now))
        }
        let (reply, partners) = await task.value
        #expect(reply == HouseholdTodayReply(ending: .stopped) && partners.isEmpty)
    }

    /// An identity of another namespace, or with other keys than the household knows, starts nothing.
    @Test func onlyThisDevicesOwnIdentityStarts() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b) = (try home.phone("a"), try home.phone("b"))
        let desk = ScriptedDesk([b.partner()])
        let wrongRow = IdentityService(namespace: .fernlet, keychainService: a.service)
        let one = HouseholdCatchUpRadio(namespace: .fernlet, identity: wrongRow, household: home.household, device: a.keys, desk: desk)
        one.start()
        #expect(!one.isListening)
        let two = HouseholdCatchUpRadio(namespace: .fernlet, identity: a.identity, household: home.household, device: b.keys, desk: desk)
        two.start()
        #expect(!two.isListening)
        let three = a.open(home.household, desk)
        three.start()
        #expect(three.isListening)
        try three.wipeIdentityForDeleteAll()
        #expect(!three.isListening && a.identity.localSigningPublicKey.isEmpty)
    }

    /// Whose device each partner is, as the real desk says it: one's own, somebody's who is in, somebody's who went.
    @Test func theDeskSaysWhoseEachDeviceIs() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        try await home.live(["me", "me/ipad", "sam", "rae"])
        let now = home.the("me").date
        try await home.sessions["me"]?.takeOut(try #require(home.members["sam"]), now: now + 120)
        let list = await home.desks["me"]?.partners(now: now + 180) ?? []
        func one(_ label: String) -> HouseholdTodayPartner? { list.first { $0.keys == home.the(label).keys } }
        #expect(list.count == 3)
        #expect(one("me/ipad") == home.the("me/ipad").partner(home.members["me"], isOwn: true))
        #expect(one("rae") == home.the("rae").partner())
        #expect(one("sam") == home.the("sam").partner(isIn: false))
    }

    // MARK: - What is written to a log

    /// The radio's files write four events, three of them with the failure's type and nothing with the other. Nothing else is logged: no
    /// person, no household, no key and no code.
    @Test func nothingLoggedNamesAnybody() throws {
        let files = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources/FernletSocial/Household")
            .filter { URL(fileURLWithPath: $0.key).lastPathComponent.hasPrefix("HouseholdCatchUp") }
        // The ninth is the table's door (step 3b), which logs nothing.
        #expect(files.count == 9, "\(files.keys.sorted())")
        var lines: [String] = []
        for (path, text) in files {
            for word in ["print(", "Logger(", "os_log", "NSLog(", "debugPrint(", "recordDiagnostic"] {
                #expect(!text.contains(word), "\(word) in \(path)")
            }
            lines += text.split(separator: "\n").map(String.init).filter { $0.contains("FernletAuditLog.log(") }
        }
        #expect(lines.count == 4)
        for line in lines {
            let isBare = line.trimmingCharacters(in: .whitespaces) == #"FernletAuditLog.log("household.catchUp.failedInTheTalk")"#
            #expect(isBare || line.contains(#", context: ["error": String(describing: type(of: error))])"#), "\(line)")
        }
    }

    // MARK: - The household's radio decides for itself

    /// The policy that ProximityKit completes by itself, in either spelling.
    private static let decidesAlone = ["onceVerified", "OnceVerified"]

    /// **The household's catch-up radio never connects on ProximityKit's word alone.** It reads its roster once
    /// more after the other device proved who it is, and `onceVerified` would skip that. So no file of the
    /// household names it, in either spelling; the one place a household connection begins names the household's
    /// policy; and that policy is not one that completes by itself. `SealedIntroductionTests` drives both.
    @Test func theHouseholdRadioNeverConnectsOnceVerified() throws {
        let folder = "FernletKit/Sources/FernletSocial/Household"
        let names = try #require(FileManager.default.enumerator(atPath: RepoRoot.url(folder).path))
            .compactMap { $0 as? String }.filter { $0.hasSuffix(".swift") }
        #expect(names.contains("HouseholdCatchUpRadio+Connections.swift"), "the radio's file moved: \(names.count) files read")
        var begins: [String] = []
        for name in names {
            let code = SwiftSourceLexer.lex(try RepoRoot.source("\(folder)/\(name)")).code
            for word in Self.decidesAlone {
                #expect(!code.contains(word), "\(name) names \(word): the household's own check would be skipped")
            }
            begins += code.components(separatedBy: "\n").filter { $0.contains(".begin(role:") }
                .map { $0.trimmingCharacters(in: .whitespaces) }
        }
        #expect(begins == ["await coordinator.begin(role: .browser, policy: .householdCatchUp)"])
        guard case .whenClose = ProximityConnectionPolicy.householdCatchUp.confirmation else {
            Issue.record("the household's policy is \(ProximityConnectionPolicy.householdCatchUp.confirmation)")
            return
        }
    }

    // MARK: - The wait

    /// What the tests here wait by: with no time left at all, as when one turn on a busy machine took all of it, it still
    /// waits for what needs turns of its own. Last and short, since on such a machine each turn can take minutes.
    @Test func theWaitGoesByTurnsAndNotByTimeAlone() async {
        var turns = 0
        Task {
            for _ in 0 ..< 3 {
                await Task.yield()
                turns += 1
            }
        }
        #expect(await comesTrue(within: 0) { turns == 3 })
    }
}
