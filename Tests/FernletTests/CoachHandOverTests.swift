import CryptoKit
@testable import FernletCoachPairing
import Foundation
import Testing

/// Handing plans and recipes over between two devices that hold each other's keys.
struct CoachHandOverTests {
    private static func meeting(_ keys: HandOverMeeting.Keys = .init(), line: ConnectionMark = .random(), standing: CoachStanding? = nil, device: UInt8 = 0xD1, saved: CoachStanding? = nil,
                                phones: Set<Data>? = nil) throws -> HandOverMeeting {
        HandOverMeeting(keys, line: line, standing: try standing ?? HandOverSamples.standing(), device: try HandOverSamples.device(device), saved: saved, phones: phones)
    }

    // MARK: Two sides talking

    @Test func aPlanAndARecipeAreHandedOver() throws {
        let meeting = try Self.meeting(), plan = try HandOverSamples.item(1), recipe = try HandOverSamples.item(2, .recipe)
        meeting.coach(.give(plan))
        meeting.coach(.give(recipe))
        #expect(meeting.coachStage == .waiting && meeting.phoneStage == .connecting)
        meeting.connect()
        meeting.deliver()
        #expect(meeting.taken == [plan, recipe])
        #expect(meeting.replies == [plan.id: .saved, recipe.id: .saved])
        #expect(meeting.coachStage == .connected(phone: meeting.keys.phoneKey, allHandedOver: true) && meeting.phoneStage == .connected(everythingIsHere: true))
        // One more, while they are still together.
        let third = try HandOverSamples.item(3)
        meeting.coach(.give(third))
        meeting.coach(.give(third))
        #expect(meeting.coachStage == .connected(phone: meeting.keys.phoneKey, allHandedOver: false))
        meeting.deliver()
        #expect(meeting.taken == [plan, recipe, third] && meeting.phoneStage == .connected(everythingIsHere: true))
        meeting.coach(.finish)
        meeting.deliver()
        #expect(meeting.coachStage == .finished && meeting.phoneStage == .finished && meeting.hungUp == [meeting.line])
    }

    @Test(arguments: HandOverReply.allCases) func everyAnswerArrives(reply: HandOverReply) throws {
        let meeting = try Self.meeting(), item = try HandOverSamples.item(1)
        meeting.answer = reply
        meeting.coach(.give(item))
        meeting.connect()
        meeting.deliver()
        #expect(meeting.replies == [item.id: reply])
    }

    /// The trainee thinks about one while the next comes, and answers later.
    @Test func anAnswerMayComeLater() throws {
        let meeting = try Self.meeting(), one = try HandOverSamples.item(1), two = try HandOverSamples.item(2)
        meeting.answer = .waiting
        meeting.coach(.give(one))
        meeting.coach(.give(two))
        meeting.connect()
        meeting.deliver()
        #expect(meeting.taken.count == 2 && meeting.coachStage == .connected(phone: meeting.keys.phoneKey, allHandedOver: true))
        meeting.phone(.replies(one.id, .leftOut))
        // Said twice, or again the same: nothing goes out.
        #expect(meeting.phone(.replies(one.id, .saved)).isEmpty && meeting.phone(.replies(two.id, .waiting)).isEmpty)
        meeting.deliver()
        #expect(meeting.replies == [one.id: .leftOut, two.id: .waiting])
        // The coach finishes while the last word is on its way.
        meeting.phone(.replies(two.id, .saved))
        meeting.coach(.finish)
        meeting.deliver()
        #expect(meeting.replies[two.id] == .saved && meeting.coachStage == .finished)
    }

    @Test func oneItemGoesAtATime() throws {
        let meeting = try Self.meeting()
        meeting.answer = nil
        for number: UInt8 in 1...3 { meeting.coach(.give(try HandOverSamples.item(number))) }
        meeting.connect()
        meeting.deliver()
        #expect(meeting.taken.count == 1 && meeting.phoneStage == .connected(everythingIsHere: false))
        meeting.phone(.replies(HandOverSamples.id(1), .saved))
        meeting.deliver()
        #expect(meeting.taken.count == 2)
    }

    // MARK: A drop halfway

    @Test func afterADropOnlyWhatIsMissingGoesAgain() throws {
        let meeting = try Self.meeting(), items = try (1...3).map { try HandOverSamples.item($0) }
        items.forEach { meeting.coach(.give($0)) }
        meeting.connect()
        meeting.deliver()
        #expect(meeting.replies.count == 3)
        // The next one arrives and is saved, but its answer is lost.
        let late = try HandOverSamples.item(4)
        meeting.coach(.give(late))
        meeting.deliver(most: 1)
        meeting.drop()
        #expect(meeting.coachStage == .lost(phone: meeting.keys.phoneKey) && meeting.phoneStage == .lost)
        // An answer in between goes nowhere, and doesn't trip anything.
        #expect(meeting.phone(.replies(late.id, .saved)).isEmpty)
        meeting.answer = .alreadyHad
        meeting.connect()
        meeting.deliver()
        #expect(meeting.taken == items + [late, late] && meeting.replies[late.id] == .alreadyHad && meeting.replies[items[0].id] == .saved)
        #expect(meeting.phoneStage == .connected(everythingIsHere: true))
    }

    /// Wherever the connection goes, connecting again gets everything over.
    @Test func aDropAnywhereIsMadeUpFor() throws {
        for step in 0...12 {
            let meeting = try Self.meeting(), items = try (1...2).map { try HandOverSamples.item($0) }
            items.forEach { meeting.coach(.give($0)) }
            meeting.connect()
            meeting.deliver(most: step)
            meeting.drop()
            meeting.connect()
            meeting.deliver()
            #expect(meeting.replies == [items[0].id: .saved, items[1].id: .saved], "dropped after \(step)")
            #expect(meeting.known.last == meeting.kept.last && meeting.known.last != nil)
        }
    }

    @Test func onlyTheSamePhoneComesBack() throws {
        let other = HandOverMeeting.Keys(), keys = HandOverMeeting.Keys(), meeting = try Self.meeting(keys, phones: [keys.phoneKey, other.phoneKey])
        meeting.connect()
        meeting.deliver()
        meeting.drop()
        let second = HandPhoneCaller(phone: other.phone, coach: keys.coachKey)
        try second.call(meeting)
        #expect(meeting.coachStage == .lost(phone: keys.phoneKey) && meeting.lastSentAway == .unknownPhone)
    }

    // MARK: Strangers

    /// A phone that isn't paired learns two numbers and a signature, and nothing is handed over.
    @Test func aPhoneWithoutASavedKeyGetsNothing() throws {
        let meeting = try Self.meeting(), stranger = HandPhoneCaller(phone: .init(), coach: meeting.keys.coachKey)
        meeting.coach(.give(try HandOverSamples.item(1)))
        try stranger.call(meeting)
        #expect(meeting.coachStage == .waiting && meeting.lastSentAway == .unknownPhone && meeting.hungUp == [meeting.line])
        #expect(try meeting.coachSaid.map { try CoachHandOverMessage(bytes: $0, most: 1_024) }.allSatisfy {
            switch $0 { case .greets, .proves, .stops(.unknownPhone): true; default: false }
        })
        // The right phone is still let in.
        meeting.toPhone = []
        meeting.connect()
        meeting.deliver()
        #expect(meeting.taken.count == 1)
    }

    /// Saying a paired phone's key without having it.
    @Test func aKeyThatIsOnlySaidIsRefused() throws {
        let meeting = try Self.meeting(), stranger = HandPhoneCaller(phone: .init(), coach: meeting.keys.coachKey, says: meeting.keys.phoneKey)
        try stranger.call(meeting)
        #expect(meeting.coachStage == .waiting && meeting.lastSentAway == .notGenuine)
    }

    /// Someone who poses as the coach learns one number of the phone's, and not its key.
    @Test func aCoachWithoutTheKeyGetsNothing() throws {
        let meeting = try Self.meeting(), stranger = OwnKey()
        meeting.phone(.connected(meeting.line, afterPairing: false))
        meeting.phone(.received(CoachHandOverMessage.greets(try WireSamples.number(1)).bytes, over: meeting.line))
        guard case .answers(let theirs) = try PhoneHandOverMessage(bytes: try #require(meeting.phoneSaid.last), most: 1_024) else { throw Unexpected() }
        let greeting = Greeting(connection: meeting.line, coachNumber: try WireSamples.number(1), phoneNumber: theirs)
        let real = try #require(PublicHalf(meeting.keys.coachKey))
        meeting.phone(.received(CoachHandOverMessage.proves(signature: try stranger.sign(greeting.byCoach(real))).bytes, over: meeting.line))
        #expect(meeting.phoneStage == .ended(.notGenuine, by: .thisDevice) && meeting.phoneSaid.count == 2)
    }

    /// Someone between the two has two connections. What one side signs doesn't hold on the other.
    @Test func passingTheHelloOnDoesntWork() throws {
        let keys = HandOverMeeting.Keys(), toCoach = try Self.meeting(keys), toPhone = try Self.meeting(keys)
        toCoach.coach(.connected(toCoach.line))
        toPhone.phone(.connected(toPhone.line, afterPairing: false))
        toPhone.phone(.received(try #require(toCoach.coachSaid.last), over: toPhone.line))
        toCoach.coach(.received(try #require(toPhone.phoneSaid.last), over: toCoach.line))
        toPhone.phone(.received(try #require(toCoach.coachSaid.last), over: toPhone.line))
        #expect(toPhone.phoneStage == .ended(.notGenuine, by: .thisDevice))
    }

    /// Before the proof, nothing that belongs after it is taken, from either side.
    @Test func nothingIsTakenBeforeTheProof() throws {
        for message in [CoachHandOverMessage.standing(try HandOverSamples.standing(), from: try HandOverSamples.device(1)), .item(try HandOverSamples.item(1)), .allHere, .done] {
            let meeting = try Self.meeting()
            meeting.connect()
            meeting.phone(.received(message.bytes, over: meeting.line))
            #expect(meeting.phoneStage == .ended(.outOfTurn, by: .thisDevice) && meeting.taken.isEmpty && meeting.kept.isEmpty)
        }
        for message in [PhoneHandOverMessage.knows(WireSamples.bytes(1)), .replies(HandOverSamples.id(1), .saved), .done] {
            let meeting = try Self.meeting()
            meeting.coach(.give(try HandOverSamples.item(1)))
            meeting.connect()
            meeting.coach(.received(message.bytes, over: meeting.line))
            #expect(meeting.coachStage == .waiting && meeting.replies.isEmpty && meeting.lastSentAway == .outOfTurn)
        }
    }

    // MARK: Replays

    /// The connection's mark is the same after a drop, so the numbers are what keeps an old hello out.
    @Test func anOldHelloDoesntHoldOnTheSameConnection() throws {
        let keys = HandOverMeeting.Keys(), line = ConnectionMark.random(), first = try Self.meeting(keys, line: line)
        first.connect()
        first.deliver()
        #expect(first.coachStage == .connected(phone: keys.phoneKey, allHandedOver: true))
        let posingAsCoach = try Self.meeting(keys, line: line), posingAsPhone = try Self.meeting(keys, line: line)
        posingAsCoach.phone(.connected(line, afterPairing: false))
        first.coachSaid.forEach { posingAsCoach.phone(.received($0, over: line)) }
        #expect(posingAsCoach.phoneStage == .ended(.notGenuine, by: .thisDevice) && posingAsCoach.kept.isEmpty)
        posingAsPhone.coach(.connected(line))
        first.phoneSaid.prefix(2).forEach { posingAsPhone.coach(.received($0, over: line)) }
        #expect(posingAsPhone.coachStage == .waiting && posingAsPhone.lastSentAway == .notGenuine)
    }

    @Test func aMessageThatComesTwiceEndsIt() throws {
        for place in 0..<4 {
            let meeting = try Self.meeting()
            meeting.coach(.give(try HandOverSamples.item(1)))
            meeting.connect()
            meeting.deliver()
            meeting.phone(.received(meeting.coachSaid[place], over: meeting.line))
            #expect(meeting.phoneStage == .ended(.outOfTurn, by: .thisDevice) && meeting.taken.count == 1, "the coach's message \(place)")
        }
        for place in 0..<4 {
            let meeting = try Self.meeting()
            meeting.coach(.give(try HandOverSamples.item(1)))
            meeting.connect()
            meeting.deliver()
            meeting.coach(.received(meeting.phoneSaid[place], over: meeting.line))
            #expect(meeting.coachStage == .ended(.outOfTurn, by: .thisDevice), "the phone's message \(place)")
        }
    }

    /// An answer about something that was never sent, or a second one after the last word.
    @Test func answersThatBelongToNothingEndIt() throws {
        for id in [HandOverSamples.id(1), HandOverSamples.id(9)] {
            let meeting = try Self.meeting()
            meeting.coach(.give(try HandOverSamples.item(1)))
            meeting.connect()
            meeting.deliver()
            meeting.coach(.received(PhoneHandOverMessage.replies(id, .leftOut).bytes, over: meeting.line))
            #expect(meeting.coachStage == .ended(.outOfTurn, by: .thisDevice) && meeting.replies == [HandOverSamples.id(1): .saved])
        }
    }

    // MARK: Versions

    @Test func anotherVersionIsNamedOnBothSides() throws {
        for (version, ending) in [(1, HandOverEnding.otherIsTooOld), (3, .thisIsTooOld), (0xFFFF, .thisIsTooOld)] {
            let other = Data("FCH".utf8) + WireBytes.number(version, in: 2) + Data([0x81, 9, 9]), meeting = try Self.meeting()
            meeting.connect()
            meeting.phone(.received(other, over: meeting.line))
            meeting.coach(.received(other, over: meeting.line))
            #expect(meeting.phoneStage == .ended(ending, by: .thisDevice))
            #expect(meeting.coachStage == .waiting && meeting.lastSentAway == ending)
            // Both told the other before they hung up, in their own version.
            #expect(try CoachHandOverMessage(bytes: try #require(meeting.coachSaid.last), most: 1_024) == .stops(ending))
        }
        #expect(HandOverEnding(theirVersion: 0) == .otherIsTooOld)
    }

    // MARK: How the coach stands

    @Test func aNewReceivingKeyIsToldByItself() throws {
        let keys = HandOverMeeting.Keys(), old = try HandOverSamples.standing(edition: 3, key: 7), new = try HandOverSamples.standing(edition: 4, key: 8, removed: [0xEE])
        let meeting = try Self.meeting(keys, standing: new, saved: old)
        meeting.connect()
        meeting.deliver()
        #expect(meeting.kept == [new] && meeting.known == [new])
        // The next time there is nothing to save, and the coach still hears it.
        let again = try Self.meeting(keys, standing: new, saved: new)
        again.connect()
        again.deliver()
        #expect(again.kept.isEmpty && again.known == [new])
    }

    @Test func aStandingThatCantBeSavedIsntSaidToBe() throws {
        let meeting = try Self.meeting()
        meeting.saves = false
        meeting.coach(.give(try HandOverSamples.item(1)))
        meeting.connect()
        meeting.deliver()
        #expect(meeting.known.isEmpty && meeting.taken.count == 1)
    }

    /// One of the coach's devices that hasn't heard yet doesn't take the new key away again.
    @Test func anOlderStandingIsntSaved() throws {
        let old = try HandOverSamples.standing(edition: 3, key: 7), new = try HandOverSamples.standing(edition: 4, key: 8)
        let meeting = try Self.meeting(standing: old, saved: new)
        meeting.coach(.give(try HandOverSamples.item(1)))
        meeting.connect()
        meeting.deliver()
        #expect(meeting.kept.isEmpty && meeting.known.isEmpty && meeting.taken.count == 1)
    }

    /// Two devices made the same edition: every phone ends up with the same one, whichever it hears first.
    @Test func ofTwoWithTheSameEditionOneWins() throws {
        let one = try HandOverSamples.standing(edition: 5, key: 1), two = try HandOverSamples.standing(edition: 5, key: 2)
        #expect(one.replaces(two) != two.replaces(one) && !one.replaces(one))
        #expect(try HandOverSamples.standing(edition: 6).replaces(one))
    }

    @Test func aRemovedDeviceIsRefused() throws {
        for (says, saved) in [(try HandOverSamples.standing(edition: 1), try HandOverSamples.standing(edition: 2, removed: [0xD1])), (try HandOverSamples.standing(edition: 3, removed: [0xD1]), nil)] {
            let meeting = try Self.meeting(standing: says, saved: saved)
            meeting.coach(.give(try HandOverSamples.item(1)))
            meeting.connect()
            meeting.deliver()
            #expect(meeting.phoneStage == .ended(.removedDevice, by: .thisDevice) && meeting.coachStage == .ended(.removedDevice, by: .theOther))
            #expect(meeting.taken.isEmpty && meeting.kept.isEmpty)
        }
    }

    @Test func anotherCoachsIdUnderThisKeyIsRefused() throws {
        let meeting = try Self.meeting(standing: try HandOverSamples.standing(coach: 0xC1, edition: 9), saved: try HandOverSamples.standing())
        meeting.connect()
        meeting.deliver()
        #expect(meeting.phoneStage == .ended(.notGenuine, by: .thisDevice) && meeting.kept.isEmpty)
    }

    /// Nothing proves the id a coach says. One whose id is known can't become somebody else on this phone, and nobody is asked.
    @Test func aKnownCoachCantTakeAnotherCoachsId() throws {
        let keys = HandOverMeeting.Keys(), says = try HandOverSamples.standing(coach: 0xC1, edition: .max, key: 9)
        let meeting = HandOverMeeting(keys, standing: says, device: try HandOverSamples.device(0xD1), saved: try HandOverSamples.standing(), otherCoaches: [HandOverSamples.id(0xC1)])
        meeting.coach(.give(try HandOverSamples.item(1)))
        meeting.connect()
        meeting.deliver()
        #expect(meeting.asked.isEmpty && meeting.phoneStage == .ended(.notGenuine, by: .thisDevice) && meeting.kept.isEmpty && meeting.taken.isEmpty)
    }

    /// The phone is still saving that a device was taken off when that device comes.
    @Test func aSlowSaveLetsNothingOldInBetween() throws {
        let three = try HandOverSamples.standing(edition: 3), five = try HandOverSamples.standing(edition: 5, removed: [0xD2])
        for isRemoved in [true, false] {
            let phone = SlowPhone(saved: three)
            #expect(try phone.meets(says: five, device: 0xD1) == [.keep(five)])
            phone.drops()
            // An older standing from the device that was taken off, or from one that wasn't.
            let four = try HandOverSamples.standing(edition: 4)
            #expect(try phone.meets(says: four, device: isRemoved ? 0xD2 : 0xD3).contains(.keep(four)) == false)
            #expect((phone.stage == .ended(.removedDevice, by: .thisDevice)) == isRemoved)
            // The late word goes to nobody who said something else.
            #expect(phone.handle(.kept(five)).isEmpty)
            phone.drops()
            guard !isRemoved else { continue }
            #expect(try phone.meets(says: five, device: 0xD1) == [.send(PhoneHandOverMessage.knows(five.mark).bytes, over: phone.line)])
        }
    }

    @Test func aSaveIsAnsweredForItself() throws {
        let five = try HandOverSamples.standing(edition: 5), six = try HandOverSamples.standing(edition: 6), phone = SlowPhone(saved: nil)
        #expect(try phone.meets(says: five, device: 0xD1) == [.keep(five)])
        phone.drops()
        // The same again while it is being saved: once is enough, and the coach hears of it when it is.
        #expect(try phone.meets(says: five, device: 0xD1).isEmpty)
        phone.drops()
        #expect(try phone.meets(says: six, device: 0xD1) == [.keep(six)])
        #expect(phone.handle(.kept(five)).isEmpty && phone.handle(.couldNotKeep(five)).isEmpty)
        #expect(phone.handle(.kept(six)) == [.send(PhoneHandOverMessage.knows(six.mark).bytes, over: phone.line)])
        #expect(phone.handle(.kept(six)).isEmpty && phone.handle(.kept(five)).isEmpty, "said twice, or out of order")
        phone.drops()
        // What couldn't be saved is asked for again.
        let seven = try HandOverSamples.standing(edition: 7)
        #expect(try phone.meets(says: seven, device: 0xD1) == [.keep(seven)] && phone.handle(.couldNotKeep(seven)).isEmpty)
        phone.drops()
        #expect(try phone.meets(says: seven, device: 0xD1) == [.keep(seven)])
    }

    /// The app is slow with an item, the connection goes and comes back: it isn't asked twice, and its one answer counts.
    @Test func aSlowAnswerAboutAnItemCountsOnce() throws {
        let meeting = try Self.meeting(), item = try HandOverSamples.item(1)
        meeting.answer = nil
        meeting.coach(.give(item))
        meeting.connect()
        meeting.deliver()
        meeting.drop()
        meeting.connect()
        meeting.deliver()
        #expect(meeting.taken == [item])
        meeting.phone(.replies(item.id, .saved))
        meeting.deliver()
        #expect(meeting.replies == [item.id: .saved] && meeting.phoneStage == .connected(everythingIsHere: true))
        // An answer while there is no connection is lost, so then the item comes again.
        let other = try Self.meeting()
        other.answer = nil
        other.coach(.give(item))
        other.connect()
        other.deliver()
        other.drop()
        other.phone(.replies(item.id, .saved))
        other.answer = .alreadyHad
        other.connect()
        other.deliver()
        #expect(other.taken == [item, item] && other.replies == [item.id: .alreadyHad])
    }

    @Test func theMarkOfAnotherStandingIsRefused() throws {
        let meeting = try Self.meeting()
        meeting.saves = nil
        meeting.connect()
        meeting.deliver()
        meeting.coach(.received(PhoneHandOverMessage.knows(try HandOverSamples.standing(edition: 2).mark).bytes, over: meeting.line))
        #expect(meeting.coachStage == .ended(.outOfTurn, by: .thisDevice) && meeting.known.isEmpty)
    }

    /// "Finish" says what is left, and takes nothing more.
    @Test func finishingLeavesWhatHasNoAnswer() throws {
        let meeting = try Self.meeting(), items = try (1...3).map { try HandOverSamples.item($0) }
        meeting.answer = nil
        items.prefix(2).forEach { meeting.coach(.give($0)) }
        meeting.connect()
        meeting.deliver()
        meeting.coach(.finish)
        meeting.coach(.give(items[2]))
        meeting.deliver()
        #expect(meeting.coachStage == .finished && meeting.unanswered == Array(items.prefix(2)))
    }

    /// During the hello the phone is told, and doesn't wait for a coach who has gone.
    @Test func finishingDuringTheHelloIsSaid() throws {
        for steps in [1, 2] {
            let meeting = try Self.meeting()
            meeting.connect()
            meeting.deliver(most: steps)
            meeting.coach(.finish)
            meeting.deliver()
            #expect(meeting.coachStage == .finished && meeting.phoneStage == .ended(.cancelled, by: .theOther), "after \(steps)")
        }
    }

    // MARK: Waiting and ending

    @Test func nobodyWaitsForever() throws {
        let silent = try Self.meeting()
        silent.connect()
        silent.now += .seconds(10)
        silent.coach(.timePassed)
        #expect(silent.coachStage == .waiting && silent.lastSentAway == .noAnswer && silent.hungUp == [silent.line])
        silent.now += .seconds(20)
        silent.phone(.timePassed)
        #expect(silent.phoneStage == .ended(.noAnswer, by: .thisDevice))
        // After a pairing the coach may think for as long as it takes.
        let paired = try Self.meeting()
        paired.phone(.connected(paired.line, afterPairing: true))
        paired.now += .seconds(3_600)
        paired.phone(.timePassed)
        #expect(paired.phoneStage == .connecting)
        paired.coach(.connected(paired.line))
        paired.deliver()
        #expect(paired.phoneStage == .connected(everythingIsHere: true))
        // No word about an item, and no goodbye.
        let slow = try Self.meeting(), rude = try Self.meeting()
        slow.answer = nil
        slow.coach(.give(try HandOverSamples.item(1)))
        slow.connect()
        slow.deliver()
        slow.now += .seconds(60)
        slow.coach(.timePassed)
        #expect(slow.coachStage == .ended(.noAnswer, by: .thisDevice))
        rude.connect()
        rude.deliver()
        rude.coach(.finish)
        rude.now += .seconds(5)
        #expect(rude.coach(.timePassed) == [.hangUp(rude.line)] && rude.coachStage == .finished)
    }

    @Test func eitherSideMayStop() throws {
        let one = try Self.meeting(), other = try Self.meeting()
        for meeting in [one, other] {
            meeting.connect()
            meeting.deliver()
        }
        one.coach(.cancel)
        other.phone(.cancel)
        one.deliver()
        other.deliver()
        #expect(one.coachStage == .ended(.cancelled, by: .thisDevice) && one.phoneStage == .ended(.cancelled, by: .theOther))
        #expect(other.phoneStage == .ended(.cancelled, by: .thisDevice) && other.coachStage == .ended(.cancelled, by: .theOther))
    }

    @Test func aThirdConnectionChangesNothing() throws {
        let meeting = try Self.meeting(), third = ConnectionMark.random()
        meeting.connect()
        meeting.deliver()
        #expect(meeting.coach(.connected(third)) == [.hangUp(third)] && meeting.phone(.connected(third, afterPairing: false)) == [.hangUp(third)])
        #expect(meeting.coach(.received(Data(), over: third)) == [.hangUp(third)] && meeting.phone(.received(Data(), over: third)) == [.hangUp(third)])
        #expect(meeting.coachStage == .connected(phone: meeting.keys.phoneKey, allHandedOver: true) && meeting.phoneStage == .connected(everythingIsHere: true))
    }
}

/// A phone that does as the test likes: it answers the coach of a meeting, and signs with its own key whatever key it says it has.
struct HandPhoneCaller {
    let phone: Curve25519.Signing.PrivateKey, coach: Data
    var says: Data?

    func call(_ meeting: HandOverMeeting) throws {
        meeting.coach(.connected(meeting.line))
        guard case .greets(let theirs) = try CoachHandOverMessage(bytes: try #require(meeting.coachSaid.last), most: 1_024) else { throw Unexpected() }
        let own = OneTimeNumber()
        meeting.coach(.received(PhoneHandOverMessage.answers(own).bytes, over: meeting.line))
        let greeting = Greeting(connection: meeting.line, coachNumber: theirs, phoneNumber: own), key = try #require(PublicHalf(says ?? phone.publicKey.rawRepresentation))
        let signature = try OwnKey(phone).sign(greeting.byPhone(key, to: try #require(PublicHalf(coach))))
        meeting.coach(.received(PhoneHandOverMessage.proves(key: key.bytes, signature: signature).bytes, over: meeting.line))
    }
}

/// A phone whose app takes its time, and that meets several devices of one coach. The test says when something is saved.
final class SlowPhone {
    let line = ConnectionMark.random()
    private let coach = OwnKey()
    private var side: HandOverPhone

    init(saved: CoachStanding?) {
        side = HandOverPhone(coach: KnownCoach(key: coach.publicHalf.bytes, standing: saved, otherCoaches: []), key: PhoneLastingKey(Curve25519.Signing.PrivateKey()))
    }

    var stage: HandOverPhoneStage { side.stage }
    @discardableResult func handle(_ event: HandOverPhoneEvent) -> [HandOverPhoneAction] { side.handle(event, at: .now) }
    func drops() { handle(.dropped(line)) }

    /// A device of the coach goes through the hello and says how the coach stands. Gives back what the phone does about that.
    func meets(says standing: CoachStanding, device: UInt8) throws -> [HandOverPhoneAction] {
        handle(.connected(line, afterPairing: false))
        let own = OneTimeNumber()
        guard case .send(let bytes, _) = handle(.received(CoachHandOverMessage.greets(own).bytes, over: line)).first,
              case .answers(let theirs) = try PhoneHandOverMessage(bytes: bytes, most: 1_024) else { throw Unexpected() }
        let greeting = Greeting(connection: line, coachNumber: own, phoneNumber: theirs)
        handle(.received(CoachHandOverMessage.proves(signature: try coach.sign(greeting.byCoach(coach.publicHalf))).bytes, over: line))
        return handle(.received(CoachHandOverMessage.standing(standing, from: try HandOverSamples.device(device)).bytes, over: line))
    }
}
