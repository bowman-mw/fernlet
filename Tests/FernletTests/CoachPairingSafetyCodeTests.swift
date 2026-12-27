@testable import FernletCoachPairing
import CryptoKit
import Foundation
import Testing

/// Six digits can be searched in a moment. These are the ways to make a safety code come out as one likes, and why none is left.
///
/// The searches compare three digits, so that they take about a thousand tries. By chance, one round in a thousand matches.
struct CoachPairingSafetyCodeTests {
    private static let rounds = 10
    private func end(_ code: SafetyCode?) -> Substring? { code?.digits.suffix(3) }

    private func code(_ facts: PairingFacts, _ secret: SymmetricKey, coach: OneTimeNumber, phone: OneTimeNumber) -> SafetyCode? {
        facts.offer(phone, by: secret).opened(coachNumber: coach, phoneNumber: phone, secret: secret)?.safetyCode
    }

    /// The digits another coach's screen shows, from a real pairing with somebody's phone.
    private func shownElsewhere() throws -> SafetyCode { try HandPhone().reachComparing(Meeting()).safetyCode }

    /// Somebody who is the phone to the real coach, and so knows what its screen shows, is the coach to the trainee's phone. They choose
    /// the secret and their number, and try secrets until the trainee's phone would show the same. They have to guess the phone's number.
    @Test func aFalseCoachCantSearchSecrets() throws {
        var matches = 0
        for _ in 0..<Self.rounds {
            let wanted = try shownElsewhere(), victim = Meeting(), thief = HandCoach(), facts = try thief.reachScanning(victim)
            let number = OneTimeNumber(), guess = OneTimeNumber()
            let secret = try #require((0..<100_000).lazy.map { _ in SymmetricKey(size: .bits256) }.first { end(code(facts, $0, coach: number, phone: guess)) == end(wanted) },
                                      "whoever knows both numbers finds a secret")
            victim.phone(.scanned(PairingCode(for: thief.lasting.publicHalf, secret: secret).text))
            victim.phone(.heard(try thief.signs(try thief.offered(victim, facts), number), over: victim.line))
            #expect(victim.phoneSafetyCode != nil)
            if end(victim.phoneSafetyCode) == end(wanted) { matches += 1 }
        }
        #expect(matches < 4)
    }

    /// The same person, once the trainee has scanned: the secret and the cover are known, and they try numbers of their own.
    @Test func aFalseCoachCantSearchItsNumber() throws {
        var matches = 0
        for _ in 0..<Self.rounds {
            let wanted = try shownElsewhere(), victim = Meeting(), thief = HandCoach(), offer = try thief.reachChecking(victim), guess = OneTimeNumber()
            let number = try #require((0..<100_000).lazy.map { _ in OneTimeNumber() }
                .first { end(offer.safetyCode(coachNumber: $0, phoneNumber: guess, secret: thief.code.secret)) == end(wanted) })
            victim.phone(.heard(try thief.signs(offer, number), over: victim.line))
            #expect(victim.phoneSafetyCode != nil)
            if end(victim.phoneSafetyCode) == end(wanted) { matches += 1 }
        }
        #expect(matches < 4)
    }

    /// The other way round: the trainee's phone shows a code already, and the false phone tries numbers before it covers one. They have to guess the
    /// real coach's number.
    @Test func aFalsePhoneCantSearchBeforehand() throws {
        var matches = 0
        for _ in 0..<Self.rounds {
            let wanted = try shownElsewhere(), real = Meeting(), thief = HandPhone(), (facts, secret) = try thief.reachShowing(real), guess = OneTimeNumber()
            let number = try #require((0..<100_000).lazy.map { _ in OneTimeNumber() }.first { end(code(facts, secret, coach: guess, phone: $0)) == end(wanted) })
            let offer = facts.offer(number, by: secret)
            real.coach(.heard(.proof(offer.proof, commitment: offer.commitment), over: real.line))
            real.coach(.heard(.opens(number), over: real.line))
            #expect(real.coachSafetyCode != nil)
            if end(real.coachSafetyCode) == end(wanted) { matches += 1 }
        }
        #expect(matches < 4)
    }

    /// Once the coach's number is known a fitting number is found at once, but another one was covered.
    @Test func aFalsePhoneCantSearchAfterwards() throws {
        let wanted = try shownElsewhere(), real = Meeting(), (offer, coachNumber, secret) = try HandPhone().reachSigned(real, number: OneTimeNumber())
        let number = try #require((0..<100_000).lazy.map { _ in OneTimeNumber() }.first { end(code(offer.facts, secret, coach: coachNumber, phone: $0)) == end(wanted) })
        #expect(real.coachStage == .checking && real.coachSafetyCode == nil)
        real.coach(.heard(.opens(number), over: real.line))
        #expect(real.coachStage == .ended(.notGenuine, by: .thisDevice) && real.nothingSaved)
    }

    /// Both at once: they pass the trainee's cover on to the real coach, having read its code, and open it once the trainee's phone has.
    @Test func aCoverFromTheOtherSideDoesntOpen() throws {
        let real = Meeting(), victim = Meeting(), thief = HandCoach(), (facts, secret) = try HandPhone().reachShowing(real), theirs = try thief.reachChecking(victim)
        let proof = HMAC<SHA256>.authenticationCode(for: facts.text(.phoneProof).adding(theirs.commitment).bytes, using: facts.key(.proofKey, secret))
        real.coach(.heard(.proof(Data(proof), commitment: theirs.commitment), over: real.line))
        guard case .signs(_, let coachNumber, _) = real.coachSaid.last else {
            Issue.record("the proof is right as far as the coach can see")
            return
        }
        // The real coach's number goes to the trainee's phone, which opens.
        victim.phone(.heard(try thief.signs(theirs, coachNumber), over: victim.line))
        guard case .opens(let number) = victim.phoneSaid.last else { throw Unexpected() }
        real.coach(.heard(.opens(number), over: real.line))
        #expect(real.coachStage == .ended(.notGenuine, by: .thisDevice))
    }

    // MARK: Trying again

    /// A false coach drops the connection, calls the phone back, accepts by itself and shows another code: five times and no more.
    @Test func aPhoneReadsFiveCodes() throws {
        let meeting = Meeting()
        var shown = 0
        for _ in 0..<5 {
            meeting.go(to: .comparing, over: .random())
            if meeting.phoneSafetyCode != nil { shown += 1 }
            let line = try #require(meeting.phoneLine)
            meeting.coach(.dropped(line))
            meeting.phone(.dropped(line))
            #expect(meeting.phoneMayComeBack())
        }
        meeting.go(to: .showing, over: .random())
        #expect(meeting.phone(.scanned(CodeText("a friend's code"))).isEmpty, "only a coach's code is counted")
        let last = meeting.phone(.scanned(meeting.codeText)), line = try #require(meeting.phoneLine)
        #expect(shown == 5 && last == [.send(.stops(.tooManyTries), over: line), .hangUp(line)])
        #expect(meeting.phoneStage == .ended(.tooManyTries, by: .thisDevice) && !meeting.phoneMayComeBack())
    }

    /// New codes on one connection count as well.
    @Test func newCodesCountToo() throws {
        let meeting = Meeting(), coach = HandCoach()
        _ = try coach.reachScanning(meeting)
        for _ in 0..<5 {
            meeting.phone(.scanned(coach.code.text))
            #expect(meeting.phoneStage == .checking)
            meeting.phone(.heard(.codeRanOut, over: meeting.line))
        }
        meeting.phone(.scanned(coach.code.text))
        #expect(meeting.phoneStage == .ended(.tooManyTries, by: .thisDevice))
    }

    /// The tap was for the digits before these.
    @Test func aTapIsForTheDigitsThatWereShown() throws {
        let meeting = Meeting(), other = try shownElsewhere()
        meeting.go(to: .comparing)
        #expect(meeting.coach(.theyMatch(other)).isEmpty && meeting.phone(.theyMatch(other)).isEmpty)
        let shown = try #require(meeting.coachSafetyCode)
        #expect(meeting.coachStage == .comparing(shown, saidSameHere: false) && meeting.phoneStage == .comparing(shown, saidSameHere: false))
    }

    // MARK: Changed on the way

    /// Another number from the coach, under the signature for the first: the phone keeps its own number to itself.
    @Test func aChangedCoachNumberIsRefused() throws {
        let meeting = Meeting()
        meeting.go(to: .showing)
        meeting.phone(.scanned(meeting.codeText))
        meeting.coach(.heard(meeting.toCoach.removeFirst(), over: meeting.line))
        guard case .signs(let key, _, let signature) = meeting.toPhone.removeFirst() else { throw Unexpected() }
        meeting.phone(.heard(.signs(lastingKey: key, number: OneTimeNumber(), signature: signature), over: meeting.line))
        #expect(meeting.phoneStage == .ended(.notGenuine, by: .thisDevice) && !meeting.phoneHasOpened)
    }

    @Test func aChangedPhoneNumberIsRefused() throws {
        for reflected in [false, true] {
            let meeting = Meeting(), (_, coachNumber, _) = try HandPhone().reachSigned(meeting, number: OneTimeNumber())
            meeting.coach(.heard(.opens(reflected ? coachNumber : OneTimeNumber()), over: meeting.line))
            #expect(meeting.coachStage == .ended(.notGenuine, by: .thisDevice), "the coach's own number is no answer either")
        }
    }

    @Test func aChangedCoverIsRefused() throws {
        for wrong in [Data(SHA256.hash(data: Data())), Data(), Data(count: 33)] {
            let meeting = Meeting(), (facts, secret) = try HandPhone().reachShowing(meeting), offer = facts.offer(OneTimeNumber(), by: secret)
            meeting.coach(.heard(.proof(offer.proof, commitment: wrong), over: meeting.line))
            #expect(meeting.coachStage == .ended(wrong.count == 32 ? .wrongProof : .outOfTurn, by: .thisDevice))
            #expect(!meeting.coachHasSigned)
        }
    }

    /// The phone's own cover or proof as the coach's number and signature.
    @Test func thePhonesBytesAreNoSignature() throws {
        let meeting = Meeting(), coach = HandCoach(), offer = try coach.reachChecking(meeting), cover = try #require(OneTimeNumber(offer.commitment))
        meeting.phone(.heard(.signs(lastingKey: coach.lasting.publicHalf.bytes, number: cover, signature: offer.proof + offer.proof), over: meeting.line))
        #expect(meeting.phoneStage == .ended(.notGenuine, by: .thisDevice) && !meeting.phoneHasOpened)
    }

    // MARK: Early, late, twice

    @Test func aNumberComesOnceAndInTime() throws {
        let early = Meeting(), number = OneTimeNumber()
        _ = try HandPhone().reachShowing(early)
        early.coach(.heard(.opens(number), over: early.line))
        #expect(early.coachStage == .ended(.outOfTurn, by: .thisDevice) && !early.coachHasSigned)

        let twice = Meeting(), proven = try HandPhone().reachComparing(twice)
        twice.coach(.heard(.opens(proven.phoneNumber), over: twice.line))
        #expect(twice.coachStage == .ended(.outOfTurn, by: .thisDevice))

        for (wait, inTime) in [(Duration.seconds(30) - .nanoseconds(1), true), (.seconds(30), false)] {
            let meeting = Meeting()
            _ = try HandPhone().reachSigned(meeting, number: number)
            meeting.now += wait
            meeting.coach(.heard(.opens(number), over: meeting.line))
            #expect((meeting.coachSafetyCode != nil) == inTime)
            if !inTime { #expect(meeting.coachStage == .ended(.noAnswer, by: .thisDevice)) }
        }
    }

    /// A late proof's cover, used again for the next code.
    @Test func aCoverIsTakenOnce() throws {
        let meeting = Meeting(), phone = HandPhone(), number = OneTimeNumber(), (facts, old) = try phone.reachShowing(meeting), late = facts.offer(number, by: old)
        meeting.now += .seconds(300)
        meeting.coach(.heard(.proof(late.proof, commitment: late.commitment), over: meeting.line))
        #expect(meeting.coachStage == .codeRanOut)
        meeting.coach(.showNewCode)
        let again = facts.offer(number, by: try PairingCode(scanned: meeting.codeText).secret)
        #expect(again.commitment == late.commitment && again.proof != late.proof)
        meeting.coach(.heard(.proof(again.proof, commitment: again.commitment), over: meeting.line))
        #expect(meeting.coachStage == .ended(.outOfTurn, by: .thisDevice) && !meeting.coachHasSigned)
    }

    /// The order itself, between two honest devices: covered, signed, opened, and a new number for every scan.
    @Test func nothingIsShownBeforeItsTime() throws {
        let meeting = Meeting()
        meeting.go(to: .showing)
        #expect(!meeting.coachHasSigned)
        meeting.phone(.scanned(meeting.codeText))
        #expect(!meeting.phoneHasOpened && meeting.phoneSafetyCode == nil)
        guard case .proof(_, let first) = meeting.toCoach.first else { throw Unexpected() }
        meeting.phone(.heard(.codeRanOut, over: meeting.line))
        meeting.phone(.scanned(meeting.codeText))
        guard case .proof(_, let second) = meeting.toCoach.removeLast() else { throw Unexpected() }
        #expect(first != second)
        let one = Meeting(), proven = try HandPhone().reachComparing(one)
        let others = [OneTimeNumber(), proven.coachNumber].map { proven.offer.facts.commitment(to: $0) }
        #expect(!others.contains(proven.offer.commitment))
    }

    /// Either number changes the safety code and every signature after it.
    @Test func bothNumbersCount() throws {
        let facts = PairingFacts(opening: HandPhone().opening(.random()), coachThrowaway: OwnKey().publicHalf, fingerprint: HandCoach().code.fingerprint)
        let secret = SymmetricKey(size: .bits256), mine = OneTimeNumber(), offer = facts.offer(mine, by: secret), one = OneTimeNumber(), two = OneTimeNumber()
        let first = try #require(offer.opened(coachNumber: one, phoneNumber: mine, secret: secret)), second = try #require(offer.opened(coachNumber: two, phoneNumber: mine, secret: secret))
        #expect(first.safetyCode != second.safetyCode, "one chance in a million is let pass")
        #expect(offer.opened(coachNumber: one, phoneNumber: two, secret: secret) == nil)
        for use in PairingUse.allCases { #expect(first.text(use).bytes != second.text(use).bytes && first.text(use).bytes.range(of: mine.bytes) != nil) }
    }
}
