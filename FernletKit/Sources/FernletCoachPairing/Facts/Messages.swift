import CryptoKit
import Foundation

/// What anyone near by can see of a coach who waits for a phone. There is none while a phone is connected.
public enum Announcement: Equatable, Sendable {
    /// For a phone that was never here.
    case open(Invitation)
    /// After a lost connection: no name and no number. It tells only the phone that was here that it may come back.
    case comeBack(ComeBackMark)
}

/// The coach as Fernlet lists them. Anyone could send out the same one.
public struct Invitation: Equatable, Sendable {
    public let coachName: ShownName, listNumber: ListNumber
    public let version: Int

    public init(coachName: ShownName, listNumber: ListNumber, version: Int) {
        (self.coachName, self.listNumber, self.version) = (coachName, listNumber, version)
    }
}

/// Worked out from the throwaway key of the phone that was here, which nobody else near by has seen.
public struct ComeBackMark: Hashable, Sendable {
    public let bytes: Data

    public init(_ bytes: Data) { self.bytes = bytes }
    init(for phone: PublicHalf) { bytes = PairingText(.comeBack, version: PairingVersion.current).adding(phone.bytes).hash }
}

/// What the phone sends. ``PhoneMessage/bytes`` says how it is written.
public enum PhoneMessage: Equatable, Sendable {
    case asks(version: Int, name: String, throwaway: Data, signature: Data)
    /// Made from the secret in the scanned code, which is itself in no message. With it comes the phone's number, covered.
    case proof(Data, commitment: Data)
    /// The number that was covered. It goes only to who has signed the proof with the key in the code.
    case opens(OneTimeNumber)
    /// The trainee sees the same safety code.
    case same(signature: Data)
    /// The phone's lasting key, signed by the throwaway one and by itself.
    case lastingKey(Data, byThrowaway: Data, byItself: Data)
    case stops(PairingEnding)
}

/// What the coach's device sends. ``CoachMessage/bytes`` says how it is written.
public enum CoachMessage: Equatable, Sendable {
    case accepts(version: Int, throwaway: Data, signature: Data)
    case codeRanOut
    /// The proof was right. The coach's lasting key signs the same facts and the coach's own number.
    case signs(lastingKey: Data, number: OneTimeNumber, signature: Data)
    /// The coach sees the same safety code.
    case same(signature: Data)
    /// The phone's lasting key is saved.
    case hasKey(signature: Data)
    case stops(PairingEnding)
}

/// Why a pairing ended without one.
///
/// The other device can say any of these, true or not, so nothing may be concluded from one that came by message.
public enum PairingEnding: Error, Hashable, CaseIterable, Sendable {
    /// The coach said no to this phone.
    case declined
    case cancelled
    /// "They're different".
    case saidDifferent
    case codeExpired
    /// The proof doesn't fit this connection, these names and keys, and the code on the screen now.
    case wrongProof
    /// A signature, a key or an uncovered number that isn't right.
    case notGenuine
    /// Not what should come now, or it came twice.
    case outOfTurn
    /// The two apps don't have the same version of these rules.
    case otherVersion
    /// The phone read as many codes as one pairing allows.
    case tooManyTries
    /// The other device didn't answer in time.
    case noAnswer
    case couldNotSign
    case couldNotSave
}

/// Which device ended it.
public enum PairingSide: Hashable, Sendable { case thisDevice, theOther }
