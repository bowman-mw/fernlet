@testable import FernletCoachPairing
import CryptoKit
import Foundation
import Testing

/// Two honest devices: being paired, and every way it can end.
struct CoachPairingRulesTests {
    @Test func twoDevicesPair() throws {
        let meeting = Meeting()
        #expect(meeting.announcement == .open(Meeting.invitation) && meeting.phoneStage == .connecting)
        meeting.go(to: .asked)
        #expect(meeting.callerID.map { meeting.coachStage == .someoneAsks(.alex, $0) } == true && meeting.phoneStage == .waitingForCoach && meeting.announcement == nil)
        meeting.accept()
        meeting.deliver()
        #expect(meeting.phoneStage == .scanning(nil) && meeting.codeText != CodeText(""))
        meeting.phone(.scanned(meeting.codeText))
        #expect(meeting.phoneStage == .checking)
        meeting.deliver()
        #expect(meeting.coachSafetyCode != nil && meeting.coachSafetyCode == meeting.phoneSafetyCode)
        meeting.coachSaysSame()
        meeting.phoneSaysSame()
        meeting.deliver()
        #expect(meeting.savedPhones.map(\.key) == [meeting.phoneKey.publicKey.rawRepresentation] && meeting.savedPhones.map(\.name) == [.alex])
        #expect(meeting.savedCoaches.map(\.key) == [meeting.coachKey.publicKey.rawRepresentation] && meeting.savedCoaches.map(\.name) == [.sam])
        #expect(meeting.coachStage == meeting.savedPhones.first.map { .paired($0) } && meeting.phoneStage == meeting.savedCoaches.first.map { .paired($0) })
        #expect(meeting.announcement == nil)
    }

    /// Either person may be first, and nothing is saved, or sent of the phone's lasting key, before the second.
    @Test(arguments: [true, false]) func nothingLastsBeforeBothSaidYes(coachFirst: Bool) {
        let meeting = Meeting()
        meeting.go(to: .comparing)
        #expect(meeting.nothingSaved)
        if coachFirst { meeting.coachSaysSame() } else { meeting.phoneSaysSame() }
        meeting.deliver()
        #expect(meeting.nothingSaved && !meeting.phoneSaid.contains { if case .lastingKey = $0 { true } else { false } })
        if coachFirst { meeting.phoneSaysSame() } else { meeting.coachSaysSame() }
        meeting.deliver()
        #expect(meeting.savedPhones.count == 1 && meeting.savedCoaches.count == 1)
    }

    /// The coach's device saves before it tells the phone, so a save that fails leaves the phone without one too.
    @Test func savingComesBeforeTelling() throws {
        let meeting = Meeting()
        meeting.coachSaves = nil
        meeting.go(to: .phoneSame)
        #expect(meeting.coachStage == .saving && meeting.phoneStage == .finishing && meeting.savedCoaches.isEmpty)
        #expect(!meeting.coachSaid.contains { if case .hasKey = $0 { true } else { false } })
        meeting.coach(.saved(wasNew: true))
        meeting.deliver()
        #expect(meeting.savedCoaches.count == 1)
    }

    /// The secret is in the code on the screen and nowhere else, and the coach's lasting key goes to nobody who hasn't read it.
    @Test func theSecretIsNeverSent() throws {
        let meeting = Meeting()
        meeting.go(to: .showing)
        let code = try PairingCode(scanned: meeting.codeText), secret = code.secret.withUnsafeBytes { Data($0) }
        let lasting = meeting.coachKey.publicKey.rawRepresentation
        #expect(!meeting.coachSaid.contains { "\($0)".contains("signs") })
        meeting.phone(.scanned(meeting.codeText))
        meeting.deliver()
        meeting.coachSaysSame()
        meeting.phoneSaysSame()
        meeting.deliver()
        var sent: [Data] = []
        for message in meeting.phoneSaid {
            switch message {
            case .asks(_, _, let key, let signature): sent += [key, signature]
            case .proof(let proof, let commitment): sent += [proof, commitment]
            case .opens(let number): sent.append(number.bytes)
            case .same(let signature): sent.append(signature)
            case .lastingKey(let key, let one, let two): sent += [key, one, two]
            case .stops: break
            }
        }
        for message in meeting.coachSaid {
            switch message {
            case .accepts(_, let key, let signature):
                #expect(key != lasting)
                sent += [key, signature]
            case .signs(let key, let number, let signature): sent += [key, number.bytes, signature]
            case .same(let signature), .hasKey(let signature): sent.append(signature)
            case .codeRanOut, .stops: break
            }
        }
        #expect(sent.count == 16 && sent.allSatisfy { $0.range(of: secret) == nil })
    }

    // MARK: Endings

    @Test func theCoachDeclines() {
        let meeting = Meeting()
        meeting.go(to: .asked)
        meeting.callerID.map { _ = meeting.coach(.decline($0)) }
        meeting.deliver()
        #expect(meeting.coachStage == .ended(.declined, by: .thisDevice) && meeting.phoneStage == .ended(.declined, by: .theOther))
        #expect(meeting.nothingSaved && meeting.announcement == nil)
    }

    @Test(arguments: Meeting.Step.allCases.dropLast()) func eitherCancels(at step: Meeting.Step) {
        let one = Meeting(), two = Meeting()
        one.go(to: step)
        one.coach(.cancel)
        one.deliver()
        #expect(one.coachStage == .ended(.cancelled, by: .thisDevice) && one.phoneStage == .ended(.cancelled, by: .theOther) && one.nothingSaved)
        two.go(to: step)
        two.phone(.cancel)
        two.deliver()
        #expect(two.phoneStage == .ended(.cancelled, by: .thisDevice) && two.coachStage == .ended(.cancelled, by: .theOther) && two.nothingSaved)
    }

    /// Also when the other person has already said that they match.
    @Test(arguments: [Meeting.Step.comparing, .coachSame]) func eitherSaysTheyAreDifferent(after step: Meeting.Step) {
        let one = Meeting(), two = Meeting()
        one.go(to: step)
        one.phone(.theyAreDifferent)
        one.deliver()
        #expect(one.phoneStage == .ended(.saidDifferent, by: .thisDevice) && one.coachStage == .ended(.saidDifferent, by: .theOther) && one.nothingSaved)
        two.go(to: .comparing)
        if step == .coachSame { two.phoneSaysSame(); two.deliver() }
        two.coach(.theyAreDifferent)
        two.deliver()
        #expect(two.coachStage == .ended(.saidDifferent, by: .thisDevice) && two.phoneStage == .ended(.saidDifferent, by: .theOther) && two.nothingSaved)
    }

    /// "Show a new code", then scan that one, on the same connection.
    @Test func aCodeRunsOutAndANewOneWorks() throws {
        let meeting = Meeting()
        meeting.go(to: .showing)
        let old = meeting.codeText
        meeting.now += .seconds(300)
        meeting.coach(.timePassed)
        meeting.deliver()
        #expect(meeting.coachStage == .codeRanOut && meeting.phoneStage == .scanning(.codeRanOut) && meeting.announcement == nil)
        meeting.coach(.showNewCode)
        #expect(meeting.codeText != CodeText("") && meeting.codeText != old)
        meeting.phone(.scanned(meeting.codeText))
        meeting.deliver()
        meeting.coachSaysSame()
        meeting.phoneSaysSame()
        meeting.deliver()
        #expect(meeting.savedPhones.count == 1 && meeting.savedCoaches.count == 1)
    }

    @Test func otherVersionsAreTold() throws {
        let newer = Invitation(coachName: .sam, listNumber: Meeting.invitation.listNumber, version: 2)
        #expect(PhoneSide(picking: newer, name: .alex, key: PhoneLastingKey(.init())).stage == .ended(.otherVersion, by: .thisDevice))

        let called = Meeting()
        called.coach(.called(called.line))
        called.coach(.heard(try HandPhone().asks(called.line, version: 2), over: called.line))
        #expect(called.coachSaid == [.stops(.otherVersion)] && called.hungUp == [called.line] && called.otherVersionCalled)
        #expect(called.coachStage == .waitingForPhone && called.announcement == .open(Meeting.invitation), "a stranger's word doesn't stop the waiting")
        called.toPhone.removeAll()
        called.go(to: .phoneSame, over: .random())
        #expect(!called.otherVersionCalled && called.savedPhones.count == 1)

        let accepted = Meeting(), coach = HandCoach()
        accepted.phone(.connected(accepted.line))
        accepted.phone(.heard(.accepts(version: 2, throwaway: coach.throwaway.publicHalf.bytes, signature: Data()), over: accepted.line))
        #expect(accepted.phoneStage == .ended(.otherVersion, by: .thisDevice))

        let scanned = Meeting()
        scanned.go(to: .showing)
        scanned.phone(.scanned(CodeText(scanned.codeText.text.replacing("pair:1:", with: "pair:2:"))))
        #expect(scanned.phoneStage == .ended(.otherVersion, by: .thisDevice))
    }

    /// A tap that comes late or twice changes nothing.
    @Test func tapsOutOfTurnDoNothing() {
        let meeting = Meeting()
        for event in [CoachEvent.accept(CallerID()), .decline(CallerID()), .showNewCode, .theyMatch(SafetyCode(from: Data(count: 8))), .theyAreDifferent, .saved(wasNew: true), .couldNotSave, .timePassed] { #expect(meeting.coach(event).isEmpty) }
        for event in [PhoneEvent.scanned(CodeText("x")), .theyMatch(SafetyCode(from: Data(count: 8))), .theyAreDifferent, .saved, .couldNotSave, .timePassed] { #expect(meeting.phone(event).isEmpty) }
        #expect(meeting.coachStage == .waitingForPhone && meeting.phoneStage == .connecting)
        meeting.go(to: .comparing)
        meeting.coachSaysSame()
        #expect(meeting.coachSaysSame().isEmpty)
        meeting.phoneSaysSame()
        #expect(meeting.phoneSaysSame().isEmpty)
        meeting.deliver()
        #expect(meeting.savedPhones.count == 1)
        #expect(meeting.coach(.cancel).isEmpty && meeting.phone(.cancel).isEmpty && meeting.coach(.theyAreDifferent).isEmpty)
        #expect(meeting.phoneStage == meeting.savedCoaches.first.map { .paired($0) })
    }

    // MARK: One caller, and coming back

    @Test(arguments: Meeting.Step.allCases) func aThirdPhoneIsSentAway(at step: Meeting.Step) throws {
        let meeting = Meeting(), third = ConnectionMark.random()
        meeting.go(to: step)
        let before = meeting.coachStage
        #expect(meeting.announcement == nil)
        #expect(meeting.coach(.called(third)) == [.hangUp(third)])
        #expect(meeting.coach(.heard(try HandPhone().asks(third), over: third)) == [.hangUp(third)])
        #expect(meeting.coach(.heard(.stops(.cancelled), over: third)) == [.hangUp(third)])
        #expect(meeting.coach(.dropped(third)).isEmpty)
        #expect(meeting.coachStage == before && meeting.announcement == nil)
        let phoneBefore = meeting.phoneStage
        #expect(meeting.phone(.heard(.stops(.declined), over: third)) == [.hangUp(third)])
        #expect(meeting.phone(.connected(third)) == [.hangUp(third)])
        #expect(meeting.phoneStage == phoneBefore)
    }

    /// After a lost connection: no name, no number, only the same phone, and everything from the start.
    @Test(arguments: [Meeting.Step.showing, .comparing, .coachSame]) func onlyTheSamePhoneComesBack(after step: Meeting.Step) throws {
        let meeting = Meeting(), other = Meeting()
        meeting.go(to: step)
        meeting.coach(.dropped(meeting.line))
        meeting.phone(.dropped(meeting.line))
        #expect(meeting.coachStage == .waitingForSamePhone && meeting.phoneStage == .lost)
        guard case .comeBack = meeting.announcement else {
            Issue.record("it isn't told that it may come back")
            return
        }
        #expect(meeting.phoneMayComeBack())
        other.go(to: .showing)
        other.coach(.dropped(other.line))
        other.phone(.dropped(other.line))
        let otherMark = try #require(other.announcement)
        #expect(other.phoneMayComeBack() && !meeting.phoneMayComeBack(to: otherMark))

        let stranger = ConnectionMark.random()
        meeting.coach(.called(stranger))
        #expect(meeting.announcement == nil)
        #expect(meeting.coach(.heard(try HandPhone().asks(stranger), over: stranger)) == [.hangUp(stranger)])
        #expect(meeting.coachStage == .waitingForSamePhone && meeting.phoneMayComeBack())
        meeting.coach(.called(stranger))
        #expect(meeting.coach(.heard(try HandPhone().asks(stranger, version: 2), over: stranger)) == [.send(.stops(.otherVersion), over: stranger), .hangUp(stranger)])
        meeting.toPhone.removeAll()
        #expect(meeting.coachStage == .waitingForSamePhone)

        meeting.go(to: .phoneSame, over: .random())
        #expect(meeting.savedPhones.count == 1 && meeting.savedCoaches.count == 1)
    }

    /// Someone who connects and leaves, or talks nonsense, leaves the coach waiting as before.
    @Test func aCallerWhoNeverAsksChangesNothing() {
        let meeting = Meeting()
        meeting.coach(.called(meeting.line))
        #expect(meeting.announcement == nil && meeting.coachStage == .waitingForPhone)
        meeting.coach(.dropped(meeting.line))
        #expect(meeting.announcement == .open(Meeting.invitation))
        meeting.coach(.called(meeting.line))
        #expect(meeting.coach(.heard(.proof(Data(), commitment: Data()), over: meeting.line)) == [.hangUp(meeting.line)])
        #expect(meeting.announcement == .open(Meeting.invitation))
    }

    /// The last message was lost. The coach has the phone's key and the phone has nothing, so they pair again.
    @Test func aLostLastMessageLeavesThePhoneWithoutACoach() {
        let meeting = Meeting()
        meeting.go(to: .coachSame)
        meeting.phoneSaysSame()
        while !meeting.toCoach.isEmpty { meeting.coach(.heard(meeting.toCoach.removeFirst(), over: meeting.line)) }
        #expect(meeting.toPhone.count == 1)
        meeting.coach(.dropped(meeting.line))
        meeting.phone(.dropped(meeting.line))
        #expect(meeting.savedPhones.count == 1 && meeting.savedCoaches.isEmpty)
        #expect(meeting.phoneStage == .lost && meeting.announcement == nil)
    }
}
