import CryptoKit
@testable import FernletCoachPairing
import Foundation
import Testing

/// A coach who made a new key was paired again, and says an id that the phone has under the old one: the trainee is asked.
struct CoachHandOverQuestionTests {
    private static let sam = HandOverSamples.id(0xC0)

    private static func meeting(_ standing: CoachStanding? = nil, saved: CoachStanding? = nil, items: Int = 1) throws -> HandOverMeeting {
        let meeting = HandOverMeeting(standing: try standing ?? HandOverSamples.standing(edition: 2, key: 7), device: try HandOverSamples.device(0xD1), saved: saved, otherCoaches: [sam, HandOverSamples.id(0xC5)])
        for number in 0..<items { meeting.coach(.give(try HandOverSamples.item(UInt8(number + 1)))) }
        return meeting
    }

    private static func asking(items: Int = 1) throws -> HandOverMeeting {
        let meeting = try meeting(items: items)
        meeting.connect(afterPairing: true)
        meeting.deliver()
        #expect(meeting.asked == [sam] && meeting.phoneStage == .asking(sam) && meeting.coachStage == .phoneAsks(phone: meeting.keys.phoneKey))
        #expect(meeting.taken.isEmpty && meeting.kept.isEmpty && meeting.known.isEmpty && meeting.replies.isEmpty)
        return meeting
    }

    // MARK: Yes

    @Test(arguments: [0, 1, 3]) func afterYesEverythingComesOver(items: Int) throws {
        let meeting = try Self.asking(items: items)
        meeting.phone(.isSameCoach(Self.sam))
        #expect(meeting.kept.map(\.coach) == [Self.sam])
        meeting.deliver()
        #expect(meeting.known == meeting.kept && meeting.taken.count == items && meeting.replies.count == items)
        #expect(meeting.coachStage == .connected(phone: meeting.keys.phoneKey, allHandedOver: true) && meeting.phoneStage == .connected(everythingIsHere: true))
        // Said again it counts for nothing.
        #expect(meeting.phone(.isSameCoach(Self.sam)).isEmpty && meeting.phone(.isAnotherCoach(Self.sam)).isEmpty)
        meeting.coach(.finish)
        meeting.deliver()
        #expect(meeting.coachStage == .finished && meeting.phoneStage == .finished)
    }

    /// The trainee thinks for as long as they like. After yes the 60 seconds for the item start afresh.
    @Test func noClockRunsWhileTheTraineeThinks() throws {
        let meeting = try Self.asking()
        meeting.answer = nil
        meeting.now += .seconds(3_600)
        #expect(meeting.coach(.timePassed).isEmpty && meeting.phone(.timePassed).isEmpty)
        meeting.phone(.isSameCoach(Self.sam))
        meeting.deliver()
        meeting.now += .seconds(59)
        #expect(meeting.coach(.timePassed).isEmpty && meeting.coachStage == .connected(phone: meeting.keys.phoneKey, allHandedOver: false))
        meeting.now += .seconds(1)
        meeting.coach(.timePassed)
        #expect(meeting.coachStage == .ended(.noAnswer, by: .thisDevice))
    }

    /// The plan waits until the new key is in place, and not only until yes.
    @Test func nothingIsTakenBeforeItIsSaved() throws {
        let meeting = try Self.asking()
        meeting.saves = nil
        #expect(meeting.phone(.isSameCoach(Self.sam)) == [.keep(try HandOverSamples.standing(edition: 2, key: 7))])
        #expect(meeting.phoneStage == .asking(Self.sam) && meeting.taken.isEmpty && meeting.toCoach.isEmpty)
        meeting.phone(.kept(try HandOverSamples.standing(edition: 2, key: 7)))
        #expect(meeting.taken.count == 1)
        meeting.deliver()
        #expect(meeting.replies.count == 1 && meeting.known.count == 1)
    }

    @Test func aSaveThatFailsLeavesNoPairing() throws {
        let meeting = try Self.asking()
        meeting.saves = false
        meeting.phone(.isSameCoach(Self.sam))
        meeting.deliver()
        #expect(meeting.phoneStage == .ended(.notKept, by: .thisDevice) && meeting.coachStage == .ended(.notKept, by: .theOther))
        #expect(meeting.taken.isEmpty && meeting.known.isEmpty)
    }

    /// The connection goes and comes back while the app is saving: the plan still waits for it.
    @Test func aDropWhileSavingIsMadeUpFor() throws {
        for saves in [true, false] {
            let meeting = try Self.asking()
            meeting.saves = nil
            meeting.phone(.isSameCoach(Self.sam))
            meeting.drop()
            #expect(meeting.phoneStage == .lost && meeting.coachStage == .lost(phone: meeting.keys.phoneKey))
            meeting.connect()
            meeting.deliver()
            #expect(meeting.asked == [Self.sam] && meeting.taken.isEmpty && meeting.phoneStage == .asking(Self.sam))
            let standing = try HandOverSamples.standing(edition: 2, key: 7)
            meeting.phone(saves ? .kept(standing) : .couldNotKeep(standing))
            meeting.deliver()
            #expect(meeting.taken.count == (saves ? 1 : 0) && meeting.replies.count == (saves ? 1 : 0))
            #expect(meeting.phoneStage == (saves ? .connected(everythingIsHere: true) : .ended(.notKept, by: .thisDevice)))
        }
    }

    // MARK: No, and everything that counts as no

    @Test func afterNoNothingIsKept() throws {
        for answer in [HandOverPhoneEvent.isAnotherCoach(Self.sam), .cancel] {
            let meeting = try Self.asking()
            meeting.phone(answer)
            meeting.deliver()
            #expect(meeting.phoneStage == .ended(.notKept, by: .thisDevice) && meeting.coachStage == .ended(.notKept, by: .theOther))
            #expect(meeting.taken.isEmpty && meeting.kept.isEmpty && meeting.unanswered.count == 1 && meeting.hungUp.contains(meeting.line))
            #expect(meeting.phone(.isSameCoach(Self.sam)).isEmpty, "too late")
        }
    }

    @Test func aLostConnectionIsNo() throws {
        let meeting = try Self.asking()
        meeting.drop()
        #expect(meeting.phoneStage == .ended(.notKept, by: .thisDevice) && meeting.coachStage == .lost(phone: meeting.keys.phoneKey))
        #expect(meeting.phone(.isSameCoach(Self.sam)).isEmpty && meeting.kept.isEmpty)
    }

    /// Yes was said and saved, and only the word of it is lost.
    @Test func aDropJustAfterYesIsNoLoss() throws {
        let meeting = try Self.asking()
        meeting.phone(.isSameCoach(Self.sam))
        meeting.drop()
        meeting.connect()
        meeting.deliver()
        #expect(meeting.asked.count == 1 && meeting.known.count == 1 && meeting.replies.count == 1)
        #expect(meeting.coachStage == .connected(phone: meeting.keys.phoneKey, allHandedOver: true))
    }

    @Test func theCoachMayFinishOrStopMeanwhile() throws {
        let finishes = try Self.asking(), stops = try Self.asking()
        finishes.coach(.finish)
        finishes.deliver()
        #expect(finishes.phoneStage == .ended(.notKept, by: .thisDevice) && finishes.coachStage == .ended(.notKept, by: .theOther))
        stops.coach(.cancel)
        stops.deliver()
        #expect(stops.phoneStage == .ended(.cancelled, by: .theOther) && stops.phone(.isSameCoach(Self.sam)).isEmpty && stops.kept.isEmpty)
        // "Finish" and the question cross.
        let crossing = try Self.meeting()
        crossing.connect()
        for _ in 0..<20 where crossing.phoneStage != .asking(Self.sam) { crossing.deliver(most: 1) }
        crossing.coach(.finish)
        crossing.deliver()
        #expect(crossing.coachStage == .ended(.notKept, by: .theOther) && crossing.kept.isEmpty)
    }

    // MARK: Who may ask, and about whom

    /// Only a coach the phone has just been paired with raises the question. Every other id is as before.
    /// "Yes" is on its way when the coach finishes: what came is still answered, and both sides finish.
    @Test func yesMayCrossFinish() throws {
        let meeting = try Self.asking()
        meeting.coach(.finish)
        meeting.phone(.isSameCoach(Self.sam))
        meeting.deliver()
        #expect(meeting.coachStage == .finished && meeting.phoneStage == .finished)
        #expect(meeting.known == meeting.kept && meeting.taken.count == 1 && meeting.replies.values.map(\.self) == [.saved])
    }

    /// The app still had this item from before a drop. What it says during the question isn't told, and after yes the item goes to it again.
    @Test func aLateReplyWaitsForTheAnswer() throws {
        let item = try HandOverSamples.item(1), other = try HandOverSamples.standing(coach: 0xC9), keys = HandOverMeeting.Keys(), now = ContinuousClock.now
        let device = try HandOverSamples.device(0xD1), line = ConnectionMark.random()
        var phone = HandOverPhone(coach: KnownCoach(key: keys.coachKey, standing: nil, otherCoaches: [Self.sam]), key: PhoneLastingKey(keys.phone))
        func meet(_ standing: CoachStanding) -> [HandOverPhoneAction] {
            var coach = HandOverCoach(key: CoachLastingKey(keys.coach), device: device, standing: standing, phones: [keys.phoneKey: HandOverMeeting.address])
            _ = coach.handle(.give(item), at: now)
            _ = phone.handle(.connected(line, afterPairing: false), at: now)
            var asked: [HandOverPhoneAction] = [], says = coach.handle(.connected(line), at: now)
            for _ in 0..<32 where !says.isEmpty {
                guard case .send(let bytes, _) = says.removeFirst() else { continue }
                for action in phone.handle(.received(bytes, over: line), at: now) {
                    if case .send(let back, _) = action { says += coach.handle(.received(back, over: line), at: now) } else { asked.append(action) }
                }
            }
            return asked
        }
        #expect(meet(other) == [.keep(other), .take(item)])
        _ = phone.handle(.couldNotKeep(other), at: now)
        _ = phone.handle(.dropped(line), at: now)
        let sams = try HandOverSamples.standing()
        #expect(meet(sams) == [.ask(Self.sam)])
        #expect(phone.handle(.replies(item.id, .saved), at: now).isEmpty)
        #expect(phone.handle(.isSameCoach(Self.sam), at: now) == [.keep(sams)])
        #expect(phone.handle(.kept(sams), at: now).contains(.take(item)))
    }

    @Test func onlyANewCoachRaisesIt() throws {
        let stranger = try Self.meeting(try HandOverSamples.standing(coach: 0xC9))
        stranger.connect()
        stranger.deliver()
        #expect(stranger.asked.isEmpty && stranger.taken.count == 1)
        let known = try Self.meeting(saved: try HandOverSamples.standing(coach: 0xC9))
        known.connect()
        known.deliver()
        #expect(known.asked.isEmpty && known.phoneStage == .ended(.notGenuine, by: .thisDevice) && known.kept.isEmpty)
    }

    /// Yes to one coach says nothing about another.
    @Test func theAnswerCountsForTheOneAskedAbout() throws {
        let meeting = try Self.asking()
        #expect(meeting.phone(.isSameCoach(HandOverSamples.id(0xC5))).isEmpty && meeting.phone(.isAnotherCoach(HandOverSamples.id(0xC5))).isEmpty)
        #expect(meeting.phoneStage == .asking(Self.sam))
        let early = try Self.meeting()
        early.phone(.isSameCoach(Self.sam))
        early.connect()
        early.phone(.isSameCoach(Self.sam))
        early.deliver()
        #expect(early.asked == [Self.sam] && early.kept.isEmpty, "said before the question")
    }

    @Test func aRemovedDeviceDoesntGetToAsk() throws {
        let meeting = try Self.meeting(try HandOverSamples.standing(edition: 3, removed: [0xD1]))
        meeting.connect()
        meeting.deliver()
        #expect(meeting.asked.isEmpty && meeting.phoneStage == .ended(.removedDevice, by: .thisDevice))
    }

    /// What the coach's device may still send meanwhile is one item, and nothing twice.
    @Test func moreThanOneItemMeanwhileEndsIt() throws {
        for message in [CoachHandOverMessage.item(try HandOverSamples.item(2)), .item(try HandOverSamples.item(1)), .allHere, .standing(try HandOverSamples.standing(), from: try HandOverSamples.device(0xD1))] {
            let meeting = try Self.asking()
            meeting.phone(.received(message.bytes, over: meeting.line))
            #expect(meeting.phoneStage == .ended(.outOfTurn, by: .thisDevice) && meeting.taken.isEmpty && meeting.kept.isEmpty)
        }
    }

    // MARK: On the coach's device

    @Test func aPhoneAsksOnceAndFirst() throws {
        let twice = try Self.asking()
        twice.coach(.received(PhoneHandOverMessage.asks.bytes, over: twice.line))
        #expect(twice.coachStage == .ended(.outOfTurn, by: .thisDevice))
        // An item is answered only after the trainee was.
        let answers = try Self.asking()
        answers.coach(.received(PhoneHandOverMessage.replies(HandOverSamples.id(1), .saved).bytes, over: answers.line))
        #expect(answers.coachStage == .ended(.outOfTurn, by: .thisDevice) && answers.replies.isEmpty)
        // After it has said what it has, it can't stop the clock any more.
        let late = HandOverMeeting(standing: try HandOverSamples.standing(), device: try HandOverSamples.device(0xD1))
        late.connect()
        late.deliver()
        late.coach(.received(PhoneHandOverMessage.asks.bytes, over: late.line))
        #expect(late.coachStage == .ended(.outOfTurn, by: .thisDevice))
        let early = HandOverMeeting(standing: try HandOverSamples.standing(), device: try HandOverSamples.device(0xD1))
        early.connect()
        early.coach(.received(PhoneHandOverMessage.asks.bytes, over: early.line))
        #expect(early.coachStage == .waiting && early.lastSentAway == .outOfTurn)
    }

    /// Whatever a drop falls on, either both have the pairing in the end or the phone has said no to it.
    @Test func aDropAnywhereLeavesNothingHalf() throws {
        for step in 0...12 {
            let meeting = try Self.meeting()
            meeting.connect(afterPairing: true)
            meeting.deliver(most: step)
            if meeting.phoneStage == .asking(Self.sam) { meeting.phone(.isSameCoach(Self.sam)) }
            meeting.deliver(most: step % 3)
            meeting.drop()
            meeting.connect()
            meeting.deliver()
            if meeting.phoneStage == .asking(Self.sam) { meeting.phone(.isSameCoach(Self.sam)) }
            meeting.deliver()
            let isKept = meeting.replies.count == 1 && meeting.kept.count == 1 && meeting.phoneStage == .connected(everythingIsHere: true)
            let isNot = meeting.replies.isEmpty && meeting.kept.isEmpty && meeting.phoneStage == .ended(.notKept, by: .thisDevice)
            #expect((isKept || isNot) && meeting.asked.count == 1, "dropped after \(step)")
        }
    }
}
