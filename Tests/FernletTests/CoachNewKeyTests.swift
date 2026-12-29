import CryptoKit
@testable import FernletCoachPairing
import Foundation
import Testing

/// A coach's new receiving key, told to a trainee who doesn't come by.
struct CoachNewKeyTests {
    private static let coach = try? Curve25519.Signing.PrivateKey(rawRepresentation: WireSamples.bytes(2))

    private struct Bench {
        let key: Curve25519.Signing.PrivateKey, new: CoachStanding, known: KnownCoach
        /// - Parameter edition: Of the new key. The phone has the third.
        init(edition: UInt32 = 4) throws {
            key = try #require(CoachNewKeyTests.coach)
            new = try HandOverSamples.standing(edition: edition, key: 8, removed: [0xE1])
            known = KnownCoach(key: key.publicKey.rawRepresentation, standing: try HandOverSamples.standing(edition: 3, key: 7), otherCoaches: [])
        }
        /// What the phone knows with another standing, or with the coach paired again.
        func phone(_ standing: CoachStanding?, key: Data? = nil) -> KnownCoach { KnownCoach(key: key ?? known.key, standing: standing, otherCoaches: []) }
        func notice() throws -> NewKeyNotice { try NewKeyNotice(of: new, signedBy: CoachLastingKey(key)) }
        var number: String { get throws { try #require(KeyNumber(of: new, coachKey: known.key)).digits } }
    }

    @Test func theRightNumberBringsTheNewKey() throws {
        let bench = try Bench(), notice = try NewKeyNotice(try bench.notice().bytes), number = try bench.number
        #expect(notice.answer(for: bench.known, accepted: nil) == .askForNumber && number.count == 6)
        let accepted = try #require(notice.accept(typed: number.prefix(3) + " " + number.suffix(3), for: bench.known, accepted: nil))
        #expect(accepted.coach == bench.new.coach && accepted.edition == 4 && accepted.key.bytes == bench.new.receivingKey)
        // It counts until the coach says something newer in person, and it never says who was taken off.
        #expect(AcceptedKey.current(for: bench.known, accepted) == accepted.key && AcceptedKey.current(for: bench.known, nil)?.bytes == bench.known.standing?.receivingKey)
        let inPerson = try HandOverSamples.standing(edition: 5, key: 9)
        #expect(AcceptedKey.current(for: bench.phone(inPerson), accepted)?.bytes == inPerson.receivingKey)
        #expect(AcceptedKey.current(for: bench.phone(try HandOverSamples.standing(coach: 1, edition: 1)), accepted) == nil && AcceptedKey.current(for: bench.phone(nil), accepted) == nil)
        #expect(notice.answer(for: bench.known, accepted: accepted) == .alreadyHas(save: nil) && notice.accept(typed: number, for: bench.known, accepted: accepted) == nil)
    }

    @Test func aWrongNumberChangesNothing() throws {
        let bench = try Bench(), notice = try bench.notice(), number = try bench.number
        for typed in ["", "000000", String(number.dropLast()), number + "0", String(number.reversed()) + "1", "-" + number.dropFirst()] { #expect(notice.accept(typed: typed, for: bench.known, accepted: nil) == nil) }
    }

    /// Whoever makes a notice without the coach's key gets nowhere, even with a number they know.
    @Test func aStrangersNoticeIsNotFromThisCoach() throws {
        let bench = try Bench(), stranger = Curve25519.Signing.PrivateKey(), forged = try NewKeyNotice(of: bench.new, signedBy: CoachLastingKey(stranger))
        let theirs = try #require(KeyNumber(of: bench.new, coachKey: stranger.publicKey.rawRepresentation)).digits
        #expect(forged.answer(for: bench.known, accepted: nil) == .notFromThisCoach)
        for typed in [theirs, try bench.number] { #expect(forged.accept(typed: typed, for: bench.known, accepted: nil) == nil) }
        // Every part of a real one is under the signature: the id, the edition, the key.
        let bytes = try bench.notice().bytes
        for place in [4, 23, 30, 1_239, 1_300] {
            var changed = bytes
            changed[place] ^= 1
            if let notice = try? NewKeyNotice(changed) { #expect(notice.answer(for: bench.known, accepted: nil) == .notFromThisCoach) }
        }
        // A phone that never heard this coach's id, and one that has the id under another key.
        #expect(try bench.notice().answer(for: KnownCoach(key: bench.known.key, standing: nil, otherCoaches: []), accepted: nil) == .notFromThisCoach)
        #expect(try bench.notice().answer(for: KnownCoach(key: stranger.publicKey.rawRepresentation, standing: bench.known.standing, otherCoaches: []), accepted: nil) == .notFromThisCoach)
    }

    /// An earlier notice sent again doesn't bring an old key back.
    @Test func anOldNoticeIsOld() throws {
        for edition: UInt32 in [1, 2] {
            let bench = try Bench(edition: edition), notice = try bench.notice()
            #expect(try notice.answer(for: bench.known, accepted: nil) == .isOld && notice.accept(typed: bench.number, for: bench.known, accepted: nil) == nil)
        }
        let bench = try Bench(), key = try #require(ReceivingKey(WireSamples.bytes(9, 1_216))), later = AcceptedKey(signedBy: bench.known.key, coach: bench.new.coach, edition: 5, key: key)
        #expect(try bench.notice().answer(for: bench.known, accepted: later) == .isOld)
    }

    /// One of the coach's devices made a new key while another, which hadn't heard of it, took a device off: the same edition twice. Meeting the second
    /// one doesn't bring the old key back, and a phone that met it first still takes the notice.
    @Test func theSameEditionInPersonDoesntBringTheOldKeyBack() throws {
        let bench = try Bench(), notice = try bench.notice(), accepted = try #require(notice.accept(typed: bench.number, for: bench.known, accepted: nil))
        let met = bench.phone(try HandOverSamples.standing(edition: 4, key: 7, removed: [0xE2]))
        #expect(AcceptedKey.current(for: met, accepted)?.bytes == bench.new.receivingKey && notice.answer(for: met, accepted: accepted) == .alreadyHas(save: nil))
        #expect(try notice.answer(for: met, accepted: nil) == .askForNumber && notice.accept(typed: bench.number, for: met, accepted: nil) == accepted)
    }

    /// The same key told again with a higher edition: a device that never heard of it, and took others off since, doesn't bring the old key back.
    @Test func theSameKeyAgainKeepsTheHigherEdition() throws {
        let bench = try Bench(edition: 7), has = bench.phone(try HandOverSamples.standing(edition: 5, key: 8)), notice = try bench.notice()
        guard case .alreadyHas(let save?) = notice.answer(for: has, accepted: nil) else { throw NewKeyNotice.NotMade.noReceivingKey }
        #expect(save.edition == 7 && notice.answer(for: has, accepted: save) == .alreadyHas(save: nil))
        #expect(AcceptedKey.current(for: bench.phone(try HandOverSamples.standing(edition: 6, key: 7)), save)?.bytes == bench.new.receivingKey)
    }

    /// The coach began anew with another signing key, and the editions began again. What the old key vouched for is worth nothing now.
    @Test func aNewSigningKeyEndsWhatTheOldOneBrought() throws {
        let bench = try Bench(edition: 7), accepted = try #require(try bench.notice().accept(typed: bench.number, for: bench.known, accepted: nil))
        let key = Curve25519.Signing.PrivateKey(), first = try HandOverSamples.standing(edition: 1, key: 5), again = bench.phone(first, key: key.publicKey.rawRepresentation)
        #expect(AcceptedKey.current(for: again, accepted)?.bytes == first.receivingKey)
        let next = try NewKeyNotice(of: try HandOverSamples.standing(edition: 2, key: 6), signedBy: CoachLastingKey(key))
        #expect(next.answer(for: again, accepted: accepted) == .askForNumber)
    }

    /// The coach took a device off after sending the notice. The number on their screen is still the one for it.
    @Test func theNumberStaysUntilTheKeyChanges() throws {
        let bench = try Bench(), notice = try bench.notice(), later = try HandOverSamples.standing(edition: 5, key: 8, removed: [0xE1, 0xE2])
        let onScreen = try #require(KeyNumber(of: later, coachKey: bench.known.key)).digits
        #expect(notice.accept(typed: onScreen, for: bench.known, accepted: nil) != nil)
        #expect(try KeyNumber(of: HandOverSamples.standing(edition: 5, key: 9), coachKey: bench.known.key)?.digits != onScreen)
    }

    @Test func otherBytesAreNoNotice() throws {
        let bytes = try Bench().notice().bytes
        for bad in [Data(), bytes.dropLast(), bytes + [0], Data("FC".utf8) + bytes.dropFirst(2), Data("FK".utf8) + [0, 0] + bytes.dropFirst(4)] { #expect(throws: NewKeyNotice.Unreadable.notANotice) { try NewKeyNotice(bad) } }
        #expect(throws: NewKeyNotice.Unreadable.needsUpdate) { try NewKeyNotice(Data("FK".utf8) + [0, 2]) }
        #expect(throws: NewKeyNotice.NotMade.noReceivingKey) { try NewKeyNotice(of: try HandOverSamples.standing(), signedBy: CoachLastingKey(.init())) }
        #expect(KeyNumber(of: try HandOverSamples.standing(), coachKey: WireSamples.bytes(2)) == nil)
        #expect(ReceivingKey(WireSamples.bytes(1)) == nil && ReceivingKey(WireSamples.bytes(1, 1_217)) == nil)
    }

    /// **Never changed.** A signature is another one each time, so one that was saved has to stay good.
    @Test func theBytesAndTheNumberAreFixed() throws {
        let key = try #require(Self.coach), standing = try HandOverSamples.standing(key: 0x77), signer = PublicHalf(of: key)
        let bytes = try NewKeyNotice(of: standing, signedBy: CoachLastingKey(key)).bytes
        #expect(WireSamples.hex(bytes.dropLast(64)) == WireSamples.spelled("464b 0001 c0 00*5 40 00 80 00*6 c0 00000001 77*1216"))
        #expect(KeyNumber(of: standing, coachKey: signer.bytes)?.digits == "516204")
        let saved = try #require(Data(base64Encoded: "w76lNZ2c+wl6SLCD+QQlF/Glv+kRSxtPIQdkg+J0b/WxA9p7u2nt3VXEQcefFvjQO2Cl356thafkLX0iyO+uDQ=="))
        let known = KnownCoach(key: signer.bytes, standing: try HandOverSamples.standing(edition: 0), otherCoaches: [])
        #expect(try NewKeyNotice(bytes.dropLast(64) + saved).answer(for: known, accepted: nil) == .askForNumber)
        let link = try #require(Data(base64Encoded: "i8a1CzP7YcVqcKCiBwYfR6hV/LZL6FwipN3GS0jnBarWCLVDnjHf+ESggoRK4gvIVXNth3YxJc79iwE4Fg9GBg=="))
        #expect(LinkSignature.isGood(link, over: Data("a link".utf8), by: signer.bytes) && !LinkSignature.isGood(link, over: Data("a lin".utf8), by: signer.bytes))
    }

    /// No word stands for two things, whatever it is made for.
    @Test func everyUseHasItsOwnWord() {
        let words = KeptUse.allCases.map { PairingText($0, version: 1).bytes } + HandOverUse.allCases.map { PairingText($0, version: 1).bytes } + PairingUse.allCases.map { PairingText($0, version: 1).bytes }
        #expect(Set(words).count == words.count && KeptUse.allCases.map(\.rawValue) == ["link|coach-signs", "receiving-key|coach-signs", "check-in|phone-signs", "receiving-key|number", "check-in|lock"])
    }
}
