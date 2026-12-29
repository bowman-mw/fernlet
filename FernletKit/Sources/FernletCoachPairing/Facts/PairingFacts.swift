import CryptoKit
import Foundation

/// What both devices know once the phone has asked, before the coach answers.
struct Opening: Equatable, Sendable {
    var version = PairingVersion.current
    var connection: ConnectionMark
    var coachName: ShownName, listNumber: ListNumber
    var phoneName: ShownName, phoneThrowaway: PublicHalf

    /// The parts always stand in the same order, whichever side writes them.
    func text(_ use: PairingUse) -> PairingText {
        PairingText(use, version: version)
            .adding(connection.bytes, coachName.bytes, listNumber.bytes, phoneName.bytes, phoneThrowaway.bytes)
    }

    func accepted(_ coachThrowaway: PublicHalf) -> PairingText { text(.coachAccepts).adding(coachThrowaway.bytes) }
}

/// Everything a pairing is about. Both devices write these down for themselves, from what each saw. They are never sent, so a
/// difference shows as a proof, a signature and a safety code that don't fit.
struct PairingFacts: Equatable, Sendable {
    var opening: Opening
    var coachThrowaway: PublicHalf
    /// Of the coach's lasting key.
    var fingerprint: Data

    func text(_ use: PairingUse) -> PairingText { opening.text(use).adding(coachThrowaway.bytes, fingerprint) }

    /// The phone's number, covered. It binds the phone to that number and tells nothing about it.
    func commitment(to number: OneTimeNumber) -> Data { text(.phoneCommits).adding(number.bytes).hash }

    /// What the phone sends once it has read a code.
    func offer(_ number: OneTimeNumber, by secret: SymmetricKey) -> Offer {
        let commitment = commitment(to: number)
        // Two purposes: the text starts with `phone-proof`, and the key is made for proofs alone.
        let proof = HMAC<SHA256>.authenticationCode(for: text(.phoneProof).adding(commitment).bytes, using: key(.proofKey, secret))
        return Offer(facts: self, commitment: commitment, proof: Data(proof))
    }

    /// Takes the same time whatever the proof is. The text starts with its purpose, as when it was made.
    func holds(_ proof: Data, commitment: Data, by secret: SymmetricKey) -> Bool {
        HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: text(.phoneProof).adding(commitment).bytes, using: key(.proofKey, secret))
    }

    /// The secret itself is no key. Each use gets its own.
    func key(_ purpose: PairingUse, _ secret: SymmetricKey) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: secret, info: PairingText(purpose, version: opening.version).bytes, outputByteCount: 32)
    }
}

/// The phone's proof that it saw the code on the coach's screen, with its number still covered. The proof is made over the cover too.
struct Offer: Equatable, Sendable {
    let facts: PairingFacts, commitment: Data, proof: Data

    func text(_ use: PairingUse) -> PairingText { facts.text(use).adding(commitment, proof) }

    /// What the coach's lasting key signs: it saw this proof and this cover, and then added this number.
    func signed(adding coachNumber: OneTimeNumber) -> PairingText { text(.coachSigns).adding(coachNumber.bytes) }

    /// The safety code is made from the facts, the secret and both numbers.
    ///
    /// Six digits can be searched in a moment by anyone who knows all that goes in and may choose some of it last. So nobody chooses last:
    /// the phone covers its number before it sees the coach's, and the coach's device, or whoever poses as it, has fixed the
    /// secret and its own number before it sees the phone's. Each honest side thus adds something the other couldn't know in time.
    /// What is left is one chance in a million for each time two people compare.
    ///
    /// The cover is no stand-in for the phone's number: whoever poses as the coach sees it before choosing a number.
    func safetyCode(coachNumber: OneTimeNumber, phoneNumber: OneTimeNumber, secret: SymmetricKey) -> SafetyCode {
        // Two purposes again: `safety-code` in the text, and a key made for safety codes alone.
        let text = text(.safetyCode).adding(coachNumber.bytes, phoneNumber.bytes)
        return SafetyCode(from: Data(HMAC<SHA256>.authenticationCode(for: text.bytes, using: facts.key(.safetyCodeKey, secret))))
    }

    /// Nil unless the phone's number is the one that was covered.
    func opened(coachNumber: OneTimeNumber, phoneNumber: OneTimeNumber, secret: SymmetricKey) -> Proven? {
        guard facts.commitment(to: phoneNumber) == commitment else { return nil }
        return Proven(offer: self, coachNumber: coachNumber, phoneNumber: phoneNumber, safetyCode: safetyCode(coachNumber: coachNumber, phoneNumber: phoneNumber, secret: secret))
    }
}

/// The offer with both numbers known. All that is signed from here on names all of it, so a signature belongs to one scan.
struct Proven: Equatable, Sendable {
    let offer: Offer, coachNumber: OneTimeNumber, phoneNumber: OneTimeNumber
    /// What the two people compare.
    let safetyCode: SafetyCode

    /// Only an ``Offer`` makes one, once the number fits its cover.
    fileprivate init(offer: Offer, coachNumber: OneTimeNumber, phoneNumber: OneTimeNumber, safetyCode: SafetyCode) {
        (self.offer, self.coachNumber, self.phoneNumber, self.safetyCode) = (offer, coachNumber, phoneNumber, safetyCode)
    }

    func text(_ use: PairingUse) -> PairingText { offer.text(use).adding(coachNumber.bytes, phoneNumber.bytes) }

    /// About the phone's lasting key.
    func text(_ use: PairingUse, phoneKey: PublicHalf) -> PairingText { text(use).adding(phoneKey.bytes) }
}
