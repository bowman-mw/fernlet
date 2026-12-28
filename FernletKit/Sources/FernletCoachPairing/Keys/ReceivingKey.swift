import CryptoKit
import Foundation

/// The public half of the key a coach's check-ins are locked to: X-Wing, which a later quantum computer doesn't open either.
///
/// All of the coach's devices share the private half. A new one is told in person by the ``CoachStanding`` or else by a ``NewKeyNotice``.
public struct ReceivingKey: Hashable, Sendable {
    public static let length = 1_216

    /// As ``CoachStanding/receivingKey`` has it.
    public let bytes: Data

    /// Nil for anything but the bytes of such a key.
    public init?(_ bytes: Data) {
        guard bytes.count == Self.length, let key = try? XWingMLKEM768X25519.PublicKey(rawRepresentation: bytes) else { return nil }
        self.bytes = key.rawRepresentation
    }

    init(of key: XWingMLKEM768X25519.PrivateKey) { bytes = key.publicKey.rawRepresentation }

    /// What stands for this key in a signed text.
    var hash: Data { Data(SHA256.hash(data: bytes)) }
}

/// The private half, for the coach's app alone. There is no way to ask for its bytes: the app keeps the key it made this from.
public struct ReceivingPrivateKey: Sendable, Unprinted {
    let own: XWingMLKEM768X25519.PrivateKey

    public init(_ key: XWingMLKEM768X25519.PrivateKey) { own = key }

    /// What goes in the ``CoachStanding``.
    public var publicHalf: ReceivingKey { ReceivingKey(of: own) }
}

/// The six digits a coach tells a trainee who can't come by when there is a new receiving key ("key number" on the screens). One number for
/// everyone, not one for each trainee.
///
/// It is worked out from the coach's signing key, their id and the new key, so it stays the same until there is another key. Someone who has no signing key of the coach's can't
/// make a ``NewKeyNotice`` at all, so the number isn't what keeps strangers out. It is there so that the trainee hears of the new key from
/// the coach, by voice or in a message they trust, before anything more is locked to it. Whoever has the signing key could look for another
/// key with the same number, in about a million tries: this number doesn't stop them.
public struct KeyNumber: Hashable, Sendable {
    public let digits: String

    /// The number of what this standing says, for the coach's screen. Nil while there is no receiving key.
    ///
    /// - Parameter coachKey: The coach's public signing key, ``PairedCoach/key``.
    public init?(of standing: CoachStanding, coachKey: Data) {
        guard let signer = PublicHalf(coachKey), let key = standing.receivingKey.flatMap(ReceivingKey.init) else { return nil }
        self.init(signer: signer, coach: standing.coach, key: key)
    }

    init(signer: PublicHalf, coach: UUID, key: ReceivingKey) {
        let text = PairingText(.keyNumber, version: NewKeyNotice.version).adding(signer.bytes, coach.wireBytes, key.bytes)
        digits = Digits.six(from: text.hash)
    }

    /// Whether `typed` is this number. Blanks between the digits don't count.
    func isSame(as typed: String) -> Bool { typed.filter { !$0.isWhitespace } == digits }
}
