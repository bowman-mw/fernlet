@testable import FernletCoachPairing
import CryptoKit
import Foundation
import Testing

/// What someone near by could try.
struct CoachPairingAttackTests {
    // MARK: Between the phones

    /// Someone with keys of their own is the coach to the phone and the phone to the coach, and shows the phone the real code.
    @Test func someoneBetweenThePhonesHasNoProof() throws {
        let real = Meeting(), victim = Meeting(), thief = HandCoach(), thiefPhone = HandPhone()
        _ = try thiefPhone.reachShowing(real)
        let offer = try thief.reachChecking(victim, code: real.codeText)
        // The phone's proof, passed on: it is for another connection and other keys.
        real.coach(.heard(.proof(offer.proof, commitment: offer.commitment), over: real.line))
        #expect(real.coachStage == .ended(.wrongProof, by: .thisDevice) && real.nothingSaved)
        // To the phone, they can say the real coach's key without its signature, or sign with a key that isn't in the code.
        let number = OneTimeNumber(), signature = try thief.lasting.sign(offer.signed(adding: number))
        victim.phone(.heard(.signs(lastingKey: real.coachKey.publicKey.rawRepresentation, number: number, signature: signature), over: victim.line))
        #expect(victim.phoneStage == .ended(.notGenuine, by: .thisDevice) && victim.nothingSaved)
    }

    @Test func aCoachKeyThatIsntInTheCodeIsRefused() throws {
        let victim = Meeting(), thief = HandCoach(), offer = try thief.reachChecking(victim, code: HandCoach().code.text)
        victim.phone(.heard(try thief.signs(offer), over: victim.line))
        #expect(victim.phoneStage == .ended(.notGenuine, by: .thisDevice))
    }

    /// Someone who photographed the code while their own phone is the one connected gets as far as a safety code, which the trainee's
    /// phone doesn't show. ``CoachPairingSafetyCodeTests`` has what they could try about the digits.
    @Test func aPhotographedCodeStopsAtTheSafetyCode() throws {
        let real = Meeting(), proven = try HandPhone().reachComparing(real)
        #expect(real.nothingSaved && real.coachSafetyCode == proven.safetyCode)
        real.coach(.theyAreDifferent)
        #expect(real.nothingSaved && real.coachStage == .ended(.saidDifferent, by: .thisDevice))
    }

    // MARK: Changed on the way

    /// The list showed another name or number than the coach sent out.
    @Test(arguments: [Invitation(coachName: ShownName("Dana")!, listNumber: ListNumber("4821")!, version: 1),
                      Invitation(coachName: .sam, listNumber: ListNumber("4822")!, version: 1)])
    func aChangedAnnouncementIsRefused(picked: Invitation) {
        let meeting = Meeting(picked: picked)
        meeting.go(to: .asked)
        #expect(meeting.coachStage == .waitingForPhone && meeting.hungUp.contains(meeting.line) && meeting.nothingSaved)
    }

    @Test func aChangedPhoneNameOrKeyIsRefused() throws {
        let meeting = Meeting(), phone = HandPhone()
        guard case .asks(_, let name, let key, let signature) = try phone.asks(meeting.line) else { throw Unexpected() }
        for changed in [PhoneMessage.asks(version: 1, name: "Robin", throwaway: key, signature: signature),
                        .asks(version: 1, name: name, throwaway: OwnKey().publicHalf.bytes, signature: signature),
                        .asks(version: 1, name: name, throwaway: key.dropLast(), signature: signature),
                        .asks(version: 1, name: "", throwaway: key, signature: signature),
                        .asks(version: 1, name: name, throwaway: key, signature: Data())] {
            meeting.coach(.called(meeting.line))
            #expect(meeting.coach(.heard(changed, over: meeting.line)) == [.hangUp(meeting.line)])
            #expect(meeting.coachStage == .waitingForPhone)
        }
    }

    @Test func aChangedCoachThrowawayKeyIsRefused() throws {
        let meeting = Meeting(), coach = HandCoach()
        meeting.phone(.connected(meeting.line))
        guard case .accepts(_, _, let signature) = try coach.accepts(meeting) else { throw Unexpected() }
        meeting.phone(.heard(.accepts(version: 1, throwaway: OwnKey().publicHalf.bytes, signature: signature), over: meeting.line))
        #expect(meeting.phoneStage == .ended(.notGenuine, by: .thisDevice))
    }

    /// Each fact by itself changes the proof, the safety code and every signed text.
    @Test func everyFactCounts() throws {
        let secret = SymmetricKey(size: .bits256), meeting = Meeting()
        let facts = PairingFacts(opening: HandPhone().opening(meeting.line), coachThrowaway: OwnKey().publicHalf, fingerprint: HandCoach().code.fingerprint)
        var others = Array(repeating: facts, count: 8)
        others[0].opening.version = 2
        others[1].opening.connection = .random()
        others[2].opening.coachName = ShownName("Dana")!
        others[3].opening.listNumber = ListNumber("1067")!
        others[4].opening.phoneName = ShownName("Robin")!
        others[5].opening.phoneThrowaway = OwnKey().publicHalf
        others[6].coachThrowaway = OwnKey().publicHalf
        others[7].fingerprint = HandCoach().code.fingerprint
        let one = OneTimeNumber(), two = OneTimeNumber(), offer = facts.offer(one, by: secret), proof = offer.proof, cover = offer.commitment
        #expect(facts.holds(proof, commitment: cover, by: secret) && !facts.holds(proof, commitment: cover, by: SymmetricKey(size: .bits256)))
        #expect(!facts.holds(proof.dropLast(), commitment: cover, by: secret) && !facts.holds(Data(), commitment: cover, by: secret))
        for other in others {
            #expect(!other.holds(proof, commitment: cover, by: secret) && other.commitment(to: one) != cover)
            for use in PairingUse.allCases { #expect(other.text(use).bytes != facts.text(use).bytes) }
        }
        #expect(Set((others + [facts]).map { $0.offer(one, by: secret).opened(coachNumber: two, phoneNumber: one, secret: secret)?.safetyCode }).count > 7, "one chance pair in millions is let pass")
    }

    // MARK: Said again elsewhere

    /// Everything one phone said, played to the same coach over another connection.
    @Test func aRecordedPairingIsRefusedOnAnotherConnection() {
        let first = Meeting()
        first.go(to: .phoneSame)
        let again = Meeting(coachKey: first.coachKey)
        again.coach(.called(again.line))
        for message in first.phoneSaid { again.coach(.heard(message, over: again.line)) }
        #expect(again.coachStage == .waitingForPhone && again.nothingSaved)
    }

    /// And everything a coach said, to the same phone after it came back.
    @Test func anOldAcceptIsRefusedOnANewConnection() throws {
        let meeting = Meeting(), line = ConnectionMark.random()
        meeting.go(to: .showing)
        let accepts = try #require(meeting.coachSaid.first)
        meeting.phone(.dropped(meeting.line))
        meeting.phone(.connected(line))
        meeting.phone(.heard(accepts, over: line))
        #expect(meeting.phoneStage == .ended(.notGenuine, by: .thisDevice))
    }

    /// A proof made before the connection was lost isn't one afterwards, for the connection, the coach's throwaway key and the secret are new.
    @Test func anOldProofIsRefusedAfterComingBack() throws {
        let meeting = Meeting(), line = ConnectionMark.random()
        meeting.go(to: .showing)
        meeting.phone(.scanned(meeting.codeText))
        let proof = meeting.toCoach.removeFirst()
        meeting.coach(.dropped(meeting.line))
        meeting.phone(.dropped(meeting.line))
        meeting.go(to: .showing, over: line)
        meeting.coach(.heard(proof, over: line))
        #expect(meeting.coachStage == .ended(.wrongProof, by: .thisDevice))
    }

    /// The same two find each other again with the same mark, for it belongs to the pair. What was said before the connection was lost still pairs nobody.
    @Test func whatWasSaidBeforeADropPairsNobodyWithTheSameMark() throws {
        // The coach's old yes fits, as the phone asks with the same key. But the coach has a new one, so the proof made with the old yes doesn't.
        let accepted = Meeting()
        accepted.go(to: .showing)
        let accepts = try #require(accepted.coachSaid.first), oldCode = accepted.codeText
        accepted.drop()
        accepted.coach(.called(accepted.line))
        accepted.phone(.connected(accepted.line))
        accepted.phone(.heard(accepts, over: accepted.line))
        #expect(accepted.phoneStage == .scanning(nil))
        accepted.coach(.heard(accepted.toCoach.removeFirst(), over: accepted.line))
        accepted.accept()
        accepted.toPhone.removeAll()
        #expect(!accepted.codeText.text.isEmpty && accepted.codeText != oldCode)
        accepted.phone(.scanned(accepted.codeText))
        accepted.deliver()
        #expect(accepted.coachStage == .ended(.wrongProof, by: .thisDevice) && accepted.nothingSaved)
        // Everything else the two said, to the one who heard it before.
        for step in [Meeting.Step.comparing, .coachSame] {
            let toCoach = Meeting(), toPhone = Meeting()
            var oldCode = CodeText("")
            for meeting in [toCoach, toPhone] {
                meeting.go(to: .showing)
                oldCode = meeting.codeText
                meeting.phone(.scanned(oldCode))
                meeting.deliver()
                if step == .coachSame { meeting.coachSaysSame() }
                meeting.deliver()
                if step == .coachSame { meeting.phoneSaysSame() }
                meeting.drop()
            }
            toCoach.coach(.called(toCoach.line))
            for message in toCoach.phoneSaid {
                toCoach.coach(.heard(message, over: toCoach.line))
                toCoach.accept()
            }
            // The phone even reads the old code again. Its number is a new one.
            toPhone.phone(.connected(toPhone.line))
            toPhone.phone(.heard(try #require(toPhone.coachSaid.first), over: toPhone.line))
            toPhone.phone(.scanned(oldCode))
            #expect(toPhone.phoneStage == .checking)
            for message in toPhone.coachSaid.dropFirst() { toPhone.phone(.heard(message, over: toPhone.line)) }
            // The coach has seen that cover before, so the old proof isn't even checked.
            #expect(toCoach.coachStage == .ended(.outOfTurn, by: .thisDevice) && toCoach.nothingSaved)
            #expect(toPhone.nothingSaved && toPhone.phoneSafetyCode == nil)
        }
    }

    // MARK: Sent back

    /// The phone hears its own words again, as if they were the coach's.
    @Test func thePhonesOwnWordsAreNoAnswer() throws {
        let asked = Meeting()
        asked.phone(.connected(asked.line))
        guard case .asks(_, _, let key, let signature) = asked.phoneSaid.first else { throw Unexpected() }
        asked.phone(.heard(.accepts(version: 1, throwaway: key, signature: signature), over: asked.line))
        #expect(asked.phoneStage == .ended(.notGenuine, by: .thisDevice))

        let same = Meeting()
        _ = try HandCoach().reachComparing(same)
        same.phoneSaysSame()
        guard case .same(let own) = same.phoneSaid.last else { throw Unexpected() }
        same.phone(.heard(.same(signature: own), over: same.line))
        #expect(same.phoneStage == .ended(.notGenuine, by: .thisDevice) && same.nothingSaved)
    }

    /// The coach hears its own yes, and its own key, as if they were the phone's.
    @Test func theCoachsOwnWordsAreNoAnswer() throws {
        let same = Meeting()
        _ = try HandPhone().reachComparing(same)
        same.coachSaysSame()
        guard case .same(let own) = same.coachSaid.last else { throw Unexpected() }
        same.coach(.heard(.same(signature: own), over: same.line))
        #expect(same.coachStage == .ended(.notGenuine, by: .thisDevice) && same.nothingSaved)

        let real = Curve25519.Signing.PrivateKey(), keyed = Meeting(coachKey: real), phone = HandPhone(), proven = try phone.reachComparing(keyed)
        keyed.coachSaysSame()
        keyed.coach(.heard(try phone.same(proven), over: keyed.line))
        let coach = OwnKey(real), half = coach.publicHalf
        keyed.coach(.heard(.lastingKey(half.bytes, byThrowaway: try phone.throwaway.sign(proven.text(.phoneKeyFromThrowaway, phoneKey: half)),
                                       byItself: try coach.sign(proven.text(.phoneKeyFromItself, phoneKey: half))), over: keyed.line))
        #expect(keyed.coachStage == .ended(.notGenuine, by: .thisDevice) && keyed.nothingSaved, "well signed, but it is the coach's own key")
    }

    /// A phone that gives its throwaway key as the lasting one: it was meant to be known for one pairing.
    @Test func aThrowawayKeyIsNoLastingKey() throws {
        let meeting = Meeting(), phone = HandPhone(), proven = try phone.reachComparing(meeting), half = phone.throwaway.publicHalf
        meeting.coachSaysSame()
        meeting.coach(.heard(try phone.same(proven), over: meeting.line))
        meeting.coach(.heard(.lastingKey(half.bytes, byThrowaway: try phone.throwaway.sign(proven.text(.phoneKeyFromThrowaway, phoneKey: half)),
                                         byItself: try phone.throwaway.sign(proven.text(.phoneKeyFromItself, phoneKey: half))), over: meeting.line))
        #expect(meeting.coachStage == .ended(.notGenuine, by: .thisDevice) && meeting.nothingSaved)
    }

    @Test func swappedRolesFitNothing() throws {
        let secret = SymmetricKey(size: .bits256), line = ConnectionMark.random(), one = OwnKey().publicHalf, two = OwnKey().publicHalf, print = HandCoach().code.fingerprint
        func facts(coach: PublicHalf, phone: PublicHalf, coachName: ShownName, phoneName: ShownName) -> PairingFacts {
            PairingFacts(opening: Opening(connection: line, coachName: coachName, listNumber: ListNumber("4821")!, phoneName: phoneName, phoneThrowaway: phone), coachThrowaway: coach, fingerprint: print)
        }
        let right = facts(coach: one, phone: two, coachName: .sam, phoneName: .alex)
        for wrong in [facts(coach: two, phone: one, coachName: .sam, phoneName: .alex), facts(coach: one, phone: two, coachName: .alex, phoneName: .sam),
                      facts(coach: two, phone: one, coachName: .alex, phoneName: .sam)] {
            let offer = right.offer(OneTimeNumber(), by: secret)
            #expect(!wrong.holds(offer.proof, commitment: offer.commitment, by: secret))
        }
        // Whatever a text is for, its bytes differ, for every use there is.
        #expect(Set(PairingUse.allCases.map { right.text($0).bytes }).count == PairingUse.allCases.count)
    }

    // MARK: The secret

    @Test func aSecretIsUsedOnce() throws {
        let meeting = Meeting(), proven = try HandPhone().reachComparing(meeting)
        meeting.coach(.heard(.proof(proven.offer.proof, commitment: proven.offer.commitment), over: meeting.line))
        #expect(meeting.coachStage == .ended(.outOfTurn, by: .thisDevice) && meeting.nothingSaved)
    }

    @Test func aWrongProofBurnsTheSecret() throws {
        let meeting = Meeting(), (facts, secret) = try HandPhone().reachShowing(meeting), right = facts.offer(OneTimeNumber(), by: secret)
        #expect(meeting.coach(.heard(.proof(Data(count: 32), commitment: Data(count: 32)), over: meeting.line)) == [.send(.stops(.wrongProof), over: meeting.line), .hangUp(meeting.line)])
        meeting.coach(.heard(.proof(right.proof, commitment: right.commitment), over: meeting.line))
        #expect(meeting.coachStage == .ended(.wrongProof, by: .thisDevice) && meeting.nothingSaved)
    }

    /// Good until the last moment, and not at it.
    @Test func aLateProofIsRefused() {
        let inTime = Meeting(), late = Meeting()
        for meeting in [inTime, late] {
            meeting.go(to: .showing)
            meeting.phone(.scanned(meeting.codeText))
        }
        inTime.now += .seconds(300) - .nanoseconds(1)
        inTime.deliver()
        #expect(inTime.coachSafetyCode != nil)
        late.now += .seconds(300)
        late.coach(.heard(late.toCoach.removeFirst(), over: late.line))
        #expect(late.coachStage == .codeRanOut && late.coachSafetyCode == nil)
        #expect(late.coachSaid.allSatisfy { if case .signs = $0 { false } else { true } })
    }

    /// The code before the one that is shown now.
    @Test func anOldCodeDoesntWorkForTheNewOne() {
        let meeting = Meeting()
        meeting.go(to: .showing)
        let old = meeting.codeText
        meeting.now += .seconds(300)
        meeting.coach(.timePassed)
        meeting.coach(.showNewCode)
        meeting.deliver()
        meeting.phone(.scanned(old))
        meeting.deliver()
        #expect(meeting.coachStage == .ended(.wrongProof, by: .thisDevice))
    }

    @Test func aClockThatGoesBackwardsEndsTheCode() {
        let meeting = Meeting()
        meeting.go(to: .showing)
        meeting.now += .seconds(200)
        meeting.coach(.timePassed)
        meeting.now -= .seconds(100)
        meeting.phone(.scanned(meeting.codeText))
        meeting.coach(.heard(meeting.toCoach.removeFirst(), over: meeting.line))
        #expect(meeting.coachStage == .codeRanOut, "it is after the start and before the end, but time was turned back")

        let phone = Meeting()
        phone.go(to: .showing)
        phone.phone(.scanned(phone.codeText))
        phone.now -= .seconds(1)
        phone.phone(.timePassed)
        #expect(phone.phoneStage == .ended(.codeExpired, by: .thisDevice))
    }

    @Test func thePhoneDoesntWaitForALateAnswer() throws {
        let meeting = Meeting(), coach = HandCoach(), offer = try coach.reachChecking(meeting)
        meeting.now += .seconds(300)
        meeting.phone(.heard(try coach.signs(offer), over: meeting.line))
        #expect(meeting.phoneStage == .ended(.codeExpired, by: .thisDevice))
    }

    // MARK: Keys too early, and words that aren't for this

    /// Everything about the key is right but the time.
    @Test(arguments: [(coach: false, phone: false), (coach: true, phone: false), (coach: false, phone: true)])
    func aKeyBeforeBothSaidYesIsRefused(said: (coach: Bool, phone: Bool)) throws {
        let meeting = Meeting(), phone = HandPhone(), proven = try phone.reachComparing(meeting)
        if said.coach { meeting.coachSaysSame() }
        if said.phone { meeting.coach(.heard(try phone.same(proven), over: meeting.line)) }
        meeting.coach(.heard(try phone.lastingKey(proven), over: meeting.line))
        #expect(meeting.coachStage == .ended(.outOfTurn, by: .thisDevice) && meeting.nothingSaved)
    }

    /// The coach's device says it has the key before the phone sent one.
    @Test func thePhoneSavesNoCoachEarly() throws {
        let meeting = Meeting(), coach = HandCoach(), proven = try coach.reachComparing(meeting)
        let phoneKey = try #require(PublicHalf(meeting.phoneKey.publicKey.rawRepresentation))
        let hasKey = CoachMessage.hasKey(signature: try coach.lasting.sign(proven.text(.coachHasKey, phoneKey: phoneKey)))
        meeting.phone(.heard(hasKey, over: meeting.line))
        #expect(meeting.phoneStage == .ended(.outOfTurn, by: .thisDevice) && meeting.nothingSaved)
    }

    /// The last word names the phone's key and is signed by the coach's. Anything else saves nothing.
    @Test(arguments: [true, false]) func thePhoneChecksTheLastWord(rightKeyInIt: Bool) throws {
        let meeting = Meeting(), coach = HandCoach(), proven = try coach.reachComparing(meeting)
        meeting.phone(.heard(.same(signature: try coach.lasting.sign(proven.text(.coachSaysSame))), over: meeting.line))
        meeting.phoneSaysSame()
        #expect(meeting.phoneStage == .finishing)
        let phoneKey = rightKeyInIt ? try #require(PublicHalf(meeting.phoneKey.publicKey.rawRepresentation)) : OwnKey().publicHalf
        let signer = rightKeyInIt ? coach.throwaway : coach.lasting
        meeting.phone(.heard(.hasKey(signature: try signer.sign(proven.text(.coachHasKey, phoneKey: phoneKey))), over: meeting.line))
        #expect(meeting.phoneStage == .ended(.notGenuine, by: .thisDevice) && meeting.nothingSaved)
    }

    /// The coach's signature for one code isn't one for the next, though every fact is the same.
    @Test func aSignatureBelongsToOneCode() throws {
        let meeting = Meeting(), coach = HandCoach(), offer = try coach.reachChecking(meeting)
        let other = offer.facts.offer(OneTimeNumber(), by: SymmetricKey(size: .bits256))
        meeting.phone(.heard(try coach.signs(other), over: meeting.line))
        #expect(meeting.phoneStage == .ended(.notGenuine, by: .thisDevice))
    }

    @Test func aLastingKeyNeedsBothSignatures() throws {
        for part in 0..<3 {
            let meeting = Meeting(), phone = HandPhone(), proven = try phone.reachComparing(meeting)
            meeting.coachSaysSame()
            meeting.coach(.heard(try phone.same(proven), over: meeting.line))
            guard case .lastingKey(let key, let byThrowaway, let byItself) = try phone.lastingKey(proven) else { throw Unexpected() }
            let changed: PhoneMessage = switch part {
            case 0: .lastingKey(key, byThrowaway: byItself, byItself: byItself)
            case 1: .lastingKey(key, byThrowaway: byThrowaway, byItself: byThrowaway)
            default: .lastingKey(OwnKey().publicHalf.bytes, byThrowaway: byThrowaway, byItself: byItself)
            }
            meeting.coach(.heard(changed, over: meeting.line))
            #expect(meeting.coachStage == .ended(.notGenuine, by: .thisDevice) && meeting.nothingSaved)
        }
    }

    /// Signed by the right key, for another purpose: Fernlet's friends, the coach's own devices, or another step of this.
    @Test func aSignatureForSomethingElseIsRefused() throws {
        let meeting = Meeting(), coach = HandCoach(), offer = try coach.reachChecking(meeting), number = OneTimeNumber()
        let key = Curve25519.Signing.PrivateKey(), half = PublicHalf(of: key), right = offer.signed(adding: number)
        for label in ["fernlet|proximity|qr-response|v1", "fernlet-coach|nearby|draft|answer", ""] {
            #expect(!half.signed(right, by: try key.signature(for: Data(label.utf8) + right.bytes.dropFirst(8))))
        }
        for use in PairingUse.allCases where use != .coachSigns { #expect(!half.signed(right, by: try key.signature(for: offer.text(use).adding(number.bytes).bytes))) }
        meeting.phone(.heard(.signs(lastingKey: coach.lasting.publicHalf.bytes, number: number, signature: try coach.lasting.sign(offer.text(.coachSaysSame).adding(number.bytes))), over: meeting.line))
        #expect(meeting.phoneStage == .ended(.notGenuine, by: .thisDevice))
    }

    @Test func messagesOutOfOrderEndThePairing() throws {
        let twice = Meeting(), phone = HandPhone(), proven = try phone.reachComparing(twice), same = try phone.same(proven)
        twice.coach(.heard(same, over: twice.line))
        twice.coach(.heard(same, over: twice.line))
        #expect(twice.coachStage == .ended(.outOfTurn, by: .thisDevice))

        let early = Meeting()
        early.go(to: .asked)
        early.coach(.heard(.proof(Data(count: 32), commitment: Data(count: 32)), over: early.line))
        #expect(early.coachStage == .ended(.outOfTurn, by: .thisDevice))

        for message in [CoachMessage.codeRanOut, .signs(lastingKey: Data(), number: OneTimeNumber(), signature: Data()), .same(signature: Data()), .hasKey(signature: Data())] {
            let waiting = Meeting()
            waiting.go(to: .asked)
            waiting.phone(.heard(message, over: waiting.line))
            #expect(waiting.phoneStage == .ended(.outOfTurn, by: .thisDevice))
        }
    }

    /// An ended pairing hears nothing more, a paired one neither.
    @Test func theEndIsTheEnd() throws {
        let meeting = Meeting(), phone = HandPhone(), proven = try phone.reachComparing(meeting)
        meeting.coach(.cancel)
        meeting.coach(.theyMatch(proven.safetyCode))
        meeting.coach(.heard(try phone.same(proven), over: meeting.line))
        meeting.coach(.heard(try phone.lastingKey(proven), over: meeting.line))
        meeting.coach(.called(.random()))
        meeting.coach(.dropped(meeting.line))
        #expect(meeting.coachStage == .ended(.cancelled, by: .thisDevice) && meeting.nothingSaved && meeting.announcement == nil)
        let done = Meeting()
        done.go(to: .phoneSame)
        #expect(done.coach(.heard(.stops(.cancelled), over: done.line)).isEmpty && done.phone(.heard(.stops(.cancelled), over: done.line)).isEmpty)
        #expect(done.coach(.dropped(done.line)).isEmpty && done.phone(.dropped(done.line)).isEmpty)
        #expect(done.hungUp.isEmpty, "the connection goes on to the hand-over")
        #expect(done.coachStage == done.savedPhones.first.map { .paired($0) } && done.phoneStage == done.savedCoaches.first.map { .paired($0) })
    }
}
