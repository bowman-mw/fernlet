@testable import FernletCoachPairing
import CryptoKit
import Foundation
import Testing

/// Callers who come and go, saving that fails, and what is never printed.
struct CoachPairingWaitingTests {
    // MARK: Before the coach's yes

    /// Whoever asks and goes leaves the coach in everybody's list, and the same phone may ask again.
    @Test func aCallerWhoGoesBeforeTheYesLeavesNoTrace() throws {
        let meeting = Meeting()
        meeting.go(to: .asked)
        meeting.coach(.dropped(meeting.line))
        meeting.phone(.dropped(meeting.line))
        #expect(meeting.coachStage == .waitingForPhone && meeting.announcement == .open(Meeting.invitation) && meeting.phoneMayComeBack())
        let other = ConnectionMark.random()
        meeting.coach(.called(other))
        meeting.coach(.heard(try HandPhone().asks(other), over: other))
        #expect(meeting.callerID != nil, "another phone may ask now")
    }

    /// The phone the coach said yes to stays the only one, also when it asked again and went.
    @Test func aYesIsRemembered() throws {
        let meeting = Meeting(), second = ConnectionMark.random()
        meeting.go(to: .showing)
        meeting.coach(.dropped(meeting.line))
        meeting.phone(.dropped(meeting.line))
        meeting.go(to: .asked, over: second)
        #expect(meeting.callerID != nil)
        meeting.coach(.dropped(second))
        meeting.phone(.dropped(second))
        #expect(meeting.coachStage == .waitingForSamePhone && meeting.phoneMayComeBack())
    }

    /// After a yes the phone goes by its own mark alone, not by a name and number anyone can send.
    @Test func anAcceptedPhoneWantsItsMark() {
        let meeting = Meeting(), other = Meeting()
        meeting.go(to: .showing)
        meeting.coach(.cancel)
        meeting.phone(.dropped(meeting.line))
        #expect(meeting.phoneStage == .lost && other.announcement == .open(Meeting.invitation))
        var phone = PhoneSide(picking: Meeting.invitation, name: .alex, key: PhoneLastingKey(.init()))
        _ = phone.handle(.connected(meeting.line), at: meeting.now)
        _ = phone.handle(.dropped(meeting.line), at: meeting.now)
        let before = phone.mayComeBack(to: .open(Meeting.invitation))
        #expect(before && !meeting.phoneMayComeBack(to: .open(Meeting.invitation)))
    }

    /// A tap on the first caller's name, when the next one is already on the screen.
    @Test func aTapIsForOneCaller() throws {
        let meeting = Meeting(), next = ConnectionMark.random()
        meeting.go(to: .asked)
        let first = try #require(meeting.callerID)
        meeting.coach(.dropped(meeting.line))
        meeting.coach(.called(next))
        meeting.coach(.heard(try HandPhone().asks(next), over: next))
        let second = try #require(meeting.callerID)
        #expect(first != second)
        #expect(meeting.coach(.accept(first)).isEmpty && meeting.coach(.decline(first)).isEmpty && meeting.callerID == second)
        #expect(!meeting.coach(.accept(second)).isEmpty)
    }

    /// Someone who connects and says nothing keeps the place for ten seconds.
    @Test func aSilentCallerIsLetGo() {
        let meeting = Meeting()
        meeting.coach(.called(meeting.line))
        meeting.now += .seconds(10) - .nanoseconds(1)
        #expect(meeting.coach(.timePassed).isEmpty && meeting.announcement == nil)
        meeting.now += .nanoseconds(1)
        #expect(meeting.coach(.timePassed) == [.hangUp(meeting.line)] && meeting.announcement == .open(Meeting.invitation))
        // One who asked in time is the coach's to answer.
        meeting.go(to: .asked, over: .random())
        meeting.now += .seconds(1_000)
        #expect(meeting.coach(.timePassed).isEmpty && meeting.callerID != nil)
    }

    // MARK: Saving

    @Test func aCoachWhoCantSaveSaysSo() {
        let meeting = Meeting()
        meeting.coachSaves = false
        meeting.go(to: .phoneSame)
        #expect(meeting.coachStage == .ended(.couldNotSave, by: .thisDevice) && meeting.phoneStage == .ended(.couldNotSave, by: .theOther) && meeting.nothingSaved)
        #expect(meeting.coachSaid.last == .stops(.couldNotSave))
    }

    @Test func aPhoneThatCantSaveIsNotPaired() {
        let meeting = Meeting()
        meeting.phoneSaves = nil
        meeting.go(to: .phoneSame)
        #expect(meeting.phoneStage == .finishing)
        #expect(meeting.phone(.cancel).isEmpty && meeting.phone(.dropped(meeting.line)).isEmpty && meeting.phoneStage == .finishing, "the coach has saved it by now")
        meeting.phone(.couldNotSave)
        #expect(meeting.phoneStage == .ended(.couldNotSave, by: .thisDevice) && meeting.savedCoaches.isEmpty)
    }

    /// The phone waits thirty seconds, says that it stops, and what the coach saved meanwhile is taken back.
    @Test func aPhoneThatStoppedIsTakenBack() {
        let meeting = Meeting()
        meeting.coachSaves = nil
        meeting.go(to: .phoneSame)
        meeting.now += .seconds(30) - .nanoseconds(1)
        #expect(meeting.phone(.timePassed).isEmpty)
        meeting.now += .nanoseconds(1)
        meeting.phone(.timePassed)
        #expect(meeting.phoneStage == .ended(.noAnswer, by: .thisDevice))
        meeting.deliver()
        #expect(meeting.coachStage == .saving && meeting.announcement == nil)
        let last = meeting.coach(.saved(wasNew: true))
        #expect(last.count == 1 && last.allSatisfy { if case .takeBack = $0 { true } else { false } })
        #expect(meeting.coachStage == .ended(.noAnswer, by: .theOther) && !meeting.coachSaid.contains { if case .hasKey = $0 { true } else { false } })
    }

    /// The same phone had paired before, with the key it still has. That pairing stays.
    @Test(arguments: [true, false]) func anEarlierPairingIsNeverTakenBack(dropped: Bool) {
        let meeting = Meeting()
        meeting.coachSaves = nil
        meeting.go(to: .phoneSame)
        if dropped { meeting.coach(.dropped(meeting.line)) } else { meeting.coach(.heard(.stops(.noAnswer), over: meeting.line)) }
        #expect(meeting.coach(.saved(wasNew: false)).isEmpty)
        #expect(meeting.coachStage == (dropped ? .waitingForSamePhone : .ended(.noAnswer, by: .theOther)))
    }

    /// The phone stops while the coach's last word is on its way: it can't save, or it waited too long, or the trainee cancelled. The coach's
    /// device is told and deletes nothing.
    @Test(arguments: [PairingEnding.couldNotSave, .noAnswer, .cancelled]) func aPhoneThatDidntKeepItIsNoted(why: PairingEnding) throws {
        let meeting = Meeting()
        meeting.phoneSaves = false
        meeting.go(to: .coachSame)
        meeting.phoneSaysSame()
        while !meeting.toCoach.isEmpty { meeting.coach(.heard(meeting.toCoach.removeFirst(), over: meeting.line)) }
        #expect(!meeting.phoneSaysNotKept && meeting.phoneStage == .finishing)
        switch why {
        case .cancelled: meeting.phone(.cancel)
        case .noAnswer:
            meeting.now += .seconds(30)
            meeting.phone(.timePassed)
        default: meeting.phone(.heard(meeting.toPhone.removeFirst(), over: meeting.line))
        }
        #expect(meeting.phoneStage == .ended(why, by: .thisDevice) && meeting.toCoach == [.stops(why)])
        #expect(meeting.coach(.heard(.stops(why), over: .random())).count == 1 && !meeting.phoneSaysNotKept, "from another connection")
        #expect(meeting.coach(.heard(meeting.toCoach.removeFirst(), over: meeting.line)).isEmpty)
        let phone = try #require(meeting.savedPhones.first)
        #expect(meeting.phoneSaysNotKept && meeting.coachStage == .paired(phone) && meeting.savedCoaches.isEmpty)
    }

    /// The connection goes while the coach's device saves: taken back too, and the same phone may come.
    @Test(arguments: [true, false]) func aPhoneLostWhileSavingMayComeBack(saves: Bool) {
        let meeting = Meeting()
        meeting.coachSaves = nil
        meeting.go(to: .phoneSame)
        meeting.coach(.dropped(meeting.line))
        meeting.phone(.dropped(meeting.line))
        #expect(meeting.coachStage == .saving && meeting.announcement == nil)
        #expect(meeting.coach(saves ? .saved(wasNew: true) : .couldNotSave).count == (saves ? 1 : 0))
        #expect(meeting.coachStage == .waitingForSamePhone && meeting.phoneMayComeBack())
        meeting.coachSaves = true
        meeting.go(to: .phoneSame, over: .random())
        #expect(meeting.savedPhones.count == 1 && meeting.savedCoaches.count == 1)
    }

    // MARK: Never printed

    @Test func theCodeAndTheNumbersArentPrinted() throws {
        let meeting = Meeting(), number = OneTimeNumber()
        meeting.go(to: .showing)
        let code = meeting.codeText, letters = String(code.text.suffix(86)), secret = try PairingCode(scanned: code)
        let hidden = [letters, "\(Array(number.bytes))", number.bytes.map { String($0, radix: 16) }.joined(), number.bytes.base64EncodedString()]
        func check(_ value: some Any) {
            var dumped = ""
            dump(value, to: &dumped)
            for text in ["\(value)", String(describing: value), String(reflecting: value), dumped] {
                #expect(text.contains("(not shown)") && !hidden.contains { text.contains($0) }, "\(type(of: value))")
            }
        }
        let key = Curve25519.Signing.PrivateKey()
        for own in [OwnKey(key) as Any, CoachLastingKey(key), PhoneLastingKey(key)] {
            var dumped = ""
            dump(own, to: &dumped)
            for text in ["\(own)", String(reflecting: own), dumped] { #expect(text.contains("(not shown)") && !text.contains("rivateKey")) }
            #expect("\(own)" == "(not shown)" && String(reflecting: own) == "(not shown)", "each hides itself, whatever is in it")
        }
        check(code)
        check(secret)
        check(meeting.coachStage)
        check(PhoneEvent.scanned(code))
        check(number)
        check(PhoneMessage.opens(number))
        check(CoachMessage.signs(lastingKey: Data(), number: number, signature: Data()))
        check(PhoneAction.send(.opens(number), over: meeting.line))
        check(PhoneEvent.heard(.signs(lastingKey: Data(), number: number, signature: Data()), over: meeting.line))
        check(CoachEvent.heard(.opens(number), over: meeting.line))
    }
}
