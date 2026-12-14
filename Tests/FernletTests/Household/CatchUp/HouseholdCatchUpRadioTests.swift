// HouseholdCatchUpRadioTests.swift
// The household radio at work between its own devices (step 3a): finding each other, catching up, who is here, when
// it dials, what is on the air, and that everything it began has an end.

import FernletConnections
import FernletDomainModel
import Foundation
import Observation
import Synchronization
import Testing
@testable import FernletHousehold
@testable import FernletSocial
@testable import ProximityKit

@MainActor
@Suite(.serialized)
struct HouseholdCatchUpRadioTests {

    /// Two phones of one household, each with a desk the test writes. `a` has the lower key, so `a` dials.
    private func pair(_ home: CatchUpHome) throws -> (a: CatchUpPhone, b: CatchUpPhone, desks: [ScriptedDesk]) {
        let two = [try home.phone("one"), try home.phone("two")].sorted { $0.keys.signing.lexicographicallyPrecedes($1.keys.signing) }
        let desks = [ScriptedDesk([two[1].partner()]), ScriptedDesk([two[0].partner()])]
        for (phone, desk) in zip(two, desks) { phone.open(home.household, desk) }
        return (two[0], two[1], desks)
    }

    /// Both on, each having heard the other, and the first dial made.
    private func meet(_ phones: [CatchUpPhone]) async {
        for phone in phones { phone.radio?.start() }
        #expect(await comesTrue { phones.allSatisfy { !($0.radio?.sightings.isEmpty ?? true) } })
        for phone in phones { phone.radio?.tick() }
    }

    private func isTalking(_ phone: CatchUpPhone) -> Bool { phone.radio?.connections.first?.phase == .talking }

    // MARK: - The whole way

    /// A dish gets across with nothing but the radio; each then knows the other is here, once, and the line is closed.
    @Test func aDishGetsAcross() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        try await home.live(["me", "sam"])
        let stew = try await home.cook("me", bytes: 90_000), soup = try await home.cook("sam")
        let (me, sam) = (home.the("me"), home.the("sam"))
        await meet([me, sam])
        #expect(await comesTrue { me.caughtUp.count == 1 && sam.caughtUp.count == 1 })
        #expect(await home.items("me") == [stew, soup])
        #expect(await home.items("sam") == [stew, soup])
        let (myself, sams) = (try #require(home.members["me"]), try #require(home.members["sam"]))
        #expect(me.radio?.here == [sams] && sam.radio?.here == [myself])
        #expect(me.caughtUp == [sams] && sam.caughtUp == [myself])
        #expect(me.learned > 0 && sam.learned > 0)
        await home.pass(2)
        #expect(home.isQuiet, "the line stays open a second for the last word, and no longer")
        #expect(me.radio?.talks.isEmpty == true)
    }

    /// What is put on the table while both are near follows in a few seconds, and then the air is quiet.
    @Test func aChangeFollowsWhileBothAreNear() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        try await home.live(["me", "sam"])
        let (me, sam) = (home.the("me"), home.the("sam"))
        await meet([me, sam])
        #expect(await comesTrue { me.caughtUp.count == 1 && sam.caughtUp.count == 1 })
        await home.pass(31)
        let pie = try await home.cook("sam")
        sam.radio?.changedHere()
        await home.pass(1)
        #expect(sam.caughtUp.count == 1, "not at once")
        await home.pass(3)
        #expect(await comesTrue { me.caughtUp.count == 2 && sam.caughtUp.count == 2 })
        #expect(await home.items("me").contains(pie))
        for _ in 0 ..< 10 { await home.pass(30) }
        #expect(me.caughtUp.count == 2 && sam.caughtUp.count == 2 && home.isQuiet)
    }

    /// A person's own iPad gets everything, is never here, and moves no date.
    @Test func onesOwnOtherDeviceIsNeverHere() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        try await home.live(["me", "me/ipad"])
        let stew = try await home.cook("me")
        let (me, ipad) = (home.the("me"), home.the("me/ipad"))
        await meet([me, ipad])
        #expect(await comesTrue { ipad.learned > 0 })
        await home.pass(2)
        #expect(await home.items("me/ipad") == [stew])
        #expect(me.radio?.metInEpoch.count == 1 && ipad.radio?.metInEpoch.count == 1, "they did finish")
        #expect(me.radio?.here == [] && ipad.radio?.here == [])
        #expect(me.caughtUp.isEmpty && ipad.caughtUp.isEmpty)
    }

    /// Somebody taken out is told so and nothing else; they are not here.
    @Test func somebodyTakenOutHearsOfItAndNothingElse() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        try await home.live(["me", "sam", "rae"])
        try await home.cook("me")
        let sam = try #require(home.members["sam"])
        try await home.sessions["me"]?.takeOut(sam, now: home.the("me").date + 120)
        await meet([home.the("me"), home.the("sam")])
        #expect(await comesTrue { home.the("sam").learned > 0 })
        await home.pass(2)
        let standing = await home.sessions["sam"]?.replica.roster.view.memberships.first { $0.member == sam }
        #expect(standing?.endedAt != nil)
        #expect(await home.items("sam").isEmpty)
        #expect(home.the("me").radio?.here == [] && home.the("sam").radio?.here == [])
        #expect(home.the("me").caughtUp.isEmpty && home.the("sam").caughtUp.isEmpty)
    }

    /// A stopped household looks for nobody: the gate closes and the next reading takes the radio off the air.
    @Test func aStoppedHouseholdIsOffTheAir() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        try await home.live(["me", "sam"])
        let me = home.the("me")
        me.radio?.start()
        #expect(await comesTrue { me.radio?.isOnAir == true })
        home.gates["me"]?.close(because: .decoy)
        me.radio?.refresh()
        #expect(await comesTrue { me.radio?.isOnAir == false })
        #expect(home.air.radios.isEmpty)
    }

    // MARK: - Who is here

    /// Here ends when the device leaves the air for longer than a change of codes takes, and with the switch.
    @Test func hereEndsWithTheSighting() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        for desk in desks { await desk.answerBegin(HouseholdTodayReply(ending: .finished(again: false))) }
        await meet([a, b])
        #expect(await comesTrue { a.radio?.here.count == 1 })
        b.radio?.stop()
        #expect(b.radio?.here == [])
        a.pass(44)
        #expect(a.radio?.here.count == 1, "a moment off the air is a change of codes")
        a.pass(2)
        #expect(a.radio?.here == [])
        // Back on the air is a new sighting: met again, though the codes are the same.
        b.radio?.start()
        #expect(await comesTrue { !(a.radio?.meetings.isEmpty ?? true) })
        #expect(a.radio?.here == [], "a code alone puts nobody here")
        a.pass(31)
        #expect(await comesTrue { a.caughtUp.count == 2 && a.radio?.here.count == 1 })
    }

    /// Somebody who goes on repeating a code keeps nobody here: it has to be met again as the codes change.
    @Test func aRepeatedCodeKeepsNobodyHereForLong() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        for desk in desks { await desk.answerBegin(HouseholdTodayReply(ending: .finished(again: false))) }
        await meet([a, b])
        #expect(await comesTrue { a.radio?.here.count == 1 })
        let epoch = IdentityService.presenceEpoch(at: a.date)
        b.radio?.stop()
        let echo = CatchUpAirRadio(label: "echo", air: home.air)
        for later in 0 ... 2 {
            let codes = HouseholdCatchUpTags(identity: b.identity, household: home.household, me: b.keys.signing,
                                             partners: [a.keys], epoch: epoch + UInt64(later)).advertised
            echo.advertise(codes, as: "fn-echo-\(later)")
            a.pass(900)
            await letThingsHappen()
        }
        #expect(!(a.radio?.meetings.isEmpty ?? true), "its code is still heard")
        #expect(a.radio?.here == [])
        #expect(a.caughtUp.count == 1)
    }

    // MARK: - What is on the air

    /// With nobody to look for nothing is on the air. Then 24 codes are, however many there are to look for, and the
    /// record changes only when a code does.
    @Test func whatIsOnTheAir() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let me = try home.phone("me")
        let others = try (0 ..< 3).map { try home.phone("other \($0)") }
        let desk = ScriptedDesk([])
        let radio = me.open(home.household, desk)
        radio.start()
        radio.start()
        await letThingsHappen()
        #expect(radio.isListening && me.ups.isEmpty)
        await desk.set([others[0].partner()])
        radio.refresh()
        #expect(await comesTrue { me.codes.count == 24 })
        let first = me.codes
        radio.refresh()
        await letThingsHappen()
        #expect(me.up?.records.count == 1, "nothing changed, so the record was not withdrawn")
        await desk.set(others.map { $0.partner() })
        radio.refresh()
        #expect(await comesTrue { me.up?.records.count == 2 })
        #expect(me.codes.count == 24 && me.codes.subtracting(first).count == 2)
        // A new epoch: a new name, and not one code of the old.
        let before = me.codes, name = me.up?.advertisedName
        me.pass(900)
        #expect(me.codes.count == 24 && me.codes.isDisjoint(with: before) && me.up?.advertisedName != name)
        let keys = Set((me.up?.fields ?? [:]).keys)
        #expect(keys.isSubset(of: ["v", "t", "t1"]))
        await desk.set([])
        radio.refresh()
        #expect(await comesTrue { home.air.radios.isEmpty })
        #expect(radio.isListening)
        radio.stop()
        #expect(!radio.isListening)
    }

    /// The timer never sleeps past a change of codes by more than its longest step, nor past anything else that is due.
    @Test func theTimerSleepsToTheNextThing() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, _) = try pair(home)
        var waits: [TimeInterval] = []
        a.radio?.sleep = { wait in
            waits.append(wait)
            try await Task.sleep(for: .seconds(3600))
        }
        a.date = Date(timeIntervalSince1970: 1_800_000_000 - 10)
        a.radio?.start()
        #expect(await comesTrue { waits.contains { abs($0 - 10.5) < 0.001 } }, "\(waits)")
        a.date = CatchUpPhone.start
        a.radio?.tick()
        #expect(await comesTrue { waits.last == 30 })
        b.up?.answersNobody = true
        b.radio?.start()
        #expect(await comesTrue { !(a.radio?.sightings.isEmpty ?? true) })
        b.up?.answersNobody = true
        a.radio?.tick()
        #expect(await comesTrue { waits.last == 12 }, "the dial's own limit: \(waits)")
        #expect(waits.allSatisfy { $0 >= 0.05 && $0 <= 30 })
    }

    /// No name and certificate for an epoch: off the air until the next one, with one try each.
    @Test func withNoPostureNothingIsOnTheAir() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, _, _) = try pair(home)
        let radio = try #require(a.radio)
        var tries = 0
        let mint = radio.engine.postureMint
        radio.engine.postureMint = { _, _ in
            tries += 1
            throw MeshTransportError.tlsIdentityUnavailable
        }
        radio.start()
        #expect(await comesTrue { tries == 1 })
        radio.stop()
        radio.start()
        await letThingsHappen()
        a.pass(60)
        #expect(tries == 1 && a.ups.isEmpty && radio.isListening)
        radio.engine.postureMint = mint
        a.pass(900)
        #expect(a.codes.count == 24)
    }

    /// The engine reports that it could not start: the radio stops by its own account, so that the app's policy sees it.
    @Test func aFailedEngineStopsTheRadio() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        await meet([a, b])
        #expect(await comesTrue { isTalking(a) })
        #expect(await comesTrue { await desks[0].begun.count == 1 })
        let wasHeard = Mutex(false)
        withObservationTracking { _ = a.radio?.isListening } onChange: { wasHeard.withLock { $0 = true } }
        a.up?.onTransportError?("The presence listener failed.")
        #expect(wasHeard.withLock { $0 }, "whoever watches it hears of it")
        #expect(a.radio?.isListening == false && a.radio?.connections.isEmpty == true)
        #expect(await comesTrue { home.air.openEnds == 0 })
        #expect(await comesTrue { a.radio?.talks.isEmpty == true })
        #expect(await desks[0].cuts == [b.keys.signing])
        a.radio?.start()
        #expect(await comesTrue { a.ups.count == 2 && a.codes.count == 24 }, "and can be started again")
    }

    // MARK: - Dialling

    /// Of two that see each other the one with the lower key dials. Its dial claims its own code for the other.
    @Test func theLowerKeyDials() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, _) = try pair(home)
        await meet([a, b])
        #expect(a.up?.dials.count == 1 && b.up?.dials.isEmpty == true)
        #expect(a.up?.dials.first?.code == a.radio?.tags?.own[b.keys.signing])
        #expect(await comesTrue { isTalking(a) && isTalking(b) })
    }

    /// Two at a time, however many are near; the others as a place comes free. And four in all.
    @Test func twoAtATime() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let me = try home.phone("me")
        let others = try (0 ..< 5).map { try home.phone("other \($0)") }
        let desk = ScriptedDesk(others.map { $0.partner() })
        let radio = me.open(home.household, desk)
        for other in others { other.open(home.household, ScriptedDesk([me.partner()])) }
        radio.start()
        for other in others { other.radio?.start() }
        #expect(await comesTrue { radio.sightings.count == 5 && others.allSatisfy { $0.radio?.meetings.count == 1 } })
        me.pass(11)
        #expect(me.up?.dials.count == 2 && radio.connections.count == 2)
        #expect(await comesTrue { radio.connections.allSatisfy { $0.phase == .talking } })
        // Nobody comes to an end: 20 seconds later they are cut, and the next two are dialled.
        me.pass(20)
        #expect(Set(me.up?.dials.map(\.name) ?? []).count == 4 && radio.connections.count == 2)
        // The rest dial by themselves, and find room up to four.
        for other in others { other.pass(31) }
        await letThingsHappen()
        #expect(radio.connections.count <= HouseholdCatchUpRadio.maxConnections)
        #expect(Set(radio.connections.map(\.device)).count == radio.connections.count, "one a device")
    }

    /// What this radio does when the engine, of two connections with one device, keeps the one that came in: the first is
    /// let go, the other goes on. The engine's choice is played by hand here; ProximityKit's own tests run it.
    @Test func whereTheEngineKeepsTheOtherDialTheRadioGoesWithIt() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        a.radio?.start()
        b.radio?.start()
        #expect(await comesTrue { a.radio?.sightings.count == 1 && b.radio?.sightings.count == 1 })
        b.up?.answersNobody = true
        a.radio?.tick()
        let up = try #require(a.up), dialled = try #require(a.radio?.connections.first)
        let code = try #require(b.radio?.tags?.own[a.keys.signing])
        // What the engine does with an incoming connection that wins.
        let peer = try #require(up.resolveDialer?(code))
        #expect(peer.isSameEndpoint(as: dialled.peer))
        up.onPeerDisconnected?(peer, "redundant")
        #expect(a.radio?.connections.isEmpty == true)
        up.onPeerChannelReady?(up.channel(for: peer))
        #expect(a.radio?.connections.count == 1 && a.radio?.connections.first?.id != dialled.id)
        #expect(a.radio?.connections.first?.phase == .verifying)
        // A second channel nobody was let in for is closed.
        let before = a.radio?.connections.map(\.id)
        a.up?.onPeerChannelReady?(up.channel(for: PeerHandle(id: UUID(), displayHint: "x", discoveryInfo: nil, advertisedFingerprint: nil)))
        #expect(a.radio?.connections.map(\.id) == before)
        #expect(await desks[0].begun.isEmpty)
    }

    // MARK: - The talk

    /// Messages reach the desk one at a time and in the order they were sent, whatever the desk takes over each.
    @Test func messagesAreHandedOverInOrder() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        let sent = (1 ... 30).map { Data([UInt8($0), 9, 9]) }
        await desks[0].answerBegin(HouseholdTodayReply(messages: sent))
        await meet([a, b])
        #expect(await comesTrue { await desks[1].received.count >= 30 })
        #expect(await desks[1].received == sent)
        #expect(await desks[1].mostAtOnce == 1)
    }

    /// A message larger than any the core makes ends the connection, and the desk never sees it. So does one too many.
    @Test func tooMuchEndsItBeforeTheDeskSeesIt() async throws {
        for (reply, seen) in [(HouseholdTodayReply(messages: [Data(count: HouseholdTodayBounds.maxMessageBytes + 1)]), 0),
                              (HouseholdTodayReply(messages: (0 ... HouseholdCatchUpInbox.maxMessages).map { Data([UInt8($0)]) }), HouseholdCatchUpInbox.maxMessages)] {
            let home = CatchUpHome()
            defer { home.forget() }
            let (a, b, desks) = try pair(home)
            await desks[0].answerBegin(reply)
            await desks[0].hold(.begin)
            await meet([a, b])
            #expect(await comesTrue { await desks[1].begun.count == 1 })
            #expect(await comesTrue { await desks[0].isWaiting })
            await desks[0].letGo()
            #expect(await comesTrue { b.radio?.lastTalk == 1 && b.radio?.connections.isEmpty == true })
            #expect(await comesTrue { b.radio?.talks.isEmpty == true })
            #expect(await desks[1].received.count <= seen)
            #expect(await desks[1].cuts == [a.keys.signing])
        }
        #expect(HouseholdCatchUpWire.message(Data()) == nil && HouseholdCatchUpWire.message(Data([0x68])) == nil)
        #expect(HouseholdCatchUpWire.message(Data([1, 2])) == nil, "not marked")
    }

    /// The codes change in the middle: the connection goes on, and both count as met with the new codes too.
    @Test func theCodesMayChangeInTheMiddle() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        for desk in desks {
            await desk.hold(.receive)
            await desk.answer { _ in HouseholdTodayReply(ending: .finished(again: false)) }
        }
        a.date = Date(timeIntervalSince1970: 1_800_000_000 + 895)
        b.date = a.date
        await meet([a, b])
        for desk in desks { #expect(await comesTrue { await desk.isWaiting }) }
        let line = a.radio?.connections.first?.id
        await home.pass(6)
        #expect(a.up?.records.count == 2 && b.up?.records.count == 2 && a.ups.count == 1)
        #expect(a.radio?.connections.first?.id == line && isTalking(a) && isTalking(b))
        for desk in desks { await desk.letGo() }
        #expect(await comesTrue { a.caughtUp.count == 1 && b.caughtUp.count == 1 })
        for _ in 0 ..< 4 { await home.pass(30) }
        #expect(a.caughtUp.count == 1 && b.caughtUp.count == 1, "met once is enough")
        #expect(await desks[0].cuts.isEmpty)
        #expect(await desks[1].cuts.isEmpty)
        #expect(a.radio?.here.count == 1)
    }

    /// More is left: the next catch-up follows five seconds later.
    @Test func whatDidNotFitFollowsSoon() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        for desk in desks { await desk.answerBegin(HouseholdTodayReply(ending: .moreRoster)) }
        await meet([a, b])
        #expect(await comesTrue { a.radio?.connections.first?.phase == .lingering })
        #expect(a.caughtUp.isEmpty && a.radio?.here == [], "only a finished one counts")
        await home.pass(2)
        #expect(home.isQuiet)
        a.pass(4)
        #expect(a.up?.dials.count == 2)
    }
}
