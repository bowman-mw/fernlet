import CryptoKit
import Foundation

/// The public half of a signing key, whoever has it.
struct PublicHalf: Hashable, Sendable {
    let bytes: Data

    /// Nil for anything but the 32 bytes of a key.
    init?(_ bytes: Data) {
        guard let key = try? Curve25519.Signing.PublicKey(rawRepresentation: bytes) else { return nil }
        self.bytes = key.rawRepresentation
    }

    init(of key: Curve25519.Signing.PrivateKey) { bytes = key.publicKey.rawRepresentation }

    /// Only a text that starts with its purpose can be checked, never bare bytes.
    func signed(_ text: PairingText, by signature: Data) -> Bool {
        (try? Curve25519.Signing.PublicKey(rawRepresentation: bytes))?.isValidSignature(signature, for: text.bytes) ?? false
    }

    /// What stands for a coach's key in the code on the screen.
    func fingerprint(version: Int) -> Data { PairingText(.keyFingerprint, version: version).adding(bytes).hash }
}

/// A key this device signs with. There is no way to ask for its private half, so it can't be put in a message.
struct OwnKey: Sendable, Unprinted {
    private let key: Curve25519.Signing.PrivateKey

    /// A throwaway key: made for one pairing, never saved.
    init() { key = Curve25519.Signing.PrivateKey() }
    init(_ key: Curve25519.Signing.PrivateKey) { self.key = key }

    var publicHalf: PublicHalf { PublicHalf(of: key) }

    /// Only a text that starts with its purpose can be signed, never bare bytes.
    func sign(_ text: PairingText) throws(PairingEnding) -> Data {
        do { return try key.signature(for: text.bytes) } catch { throw .couldNotSign }
    }
}

/// The key the coach signs with for good, to be known by at every later meeting.
public struct CoachLastingKey: Sendable, Unprinted {
    let own: OwnKey
    public init(_ key: Curve25519.Signing.PrivateKey) { own = OwnKey(key) }
}

/// The key a trainee's phone is known by at every later meeting with this coach.
///
/// Fernlet should make one for each coach: with one key for all, two coaches who compare notes can tell that they have the same trainee.
public struct PhoneLastingKey: Sendable, Unprinted {
    let own: OwnKey
    public init(_ key: Curve25519.Signing.PrivateKey) { own = OwnKey(key) }
}

/// For the coach to save: the key of a phone that was paired. A pairing that went all the way makes one, and what was saved of it.
public struct PairedPhone: Hashable, Sendable {
    /// The public key, 32 bytes.
    public let key: Data
    /// What the phone calls its owner. The coach's own name for a trainee stays as it is.
    public let name: ShownName

    init(key: PublicHalf, name: ShownName) { (self.key, self.name) = (key.bytes, name) }

    /// A phone from what the coach's app saved of it: its ``key`` and the text of its ``name``. Nil when either isn't one.
    /// It proves nothing about the phone, so nothing that came over the air belongs in here.
    public init?(kept key: Data, name: String) {
        guard let key = PublicHalf(key), let name = ShownName(name) else { return nil }
        self.init(key: key, name: name)
    }
}

/// For the phone to save: the key of the coach it was paired with. Only a pairing that went all the way makes one.
public struct PairedCoach: Hashable, Sendable {
    /// The public key, 32 bytes.
    public let key: Data
    public let name: ShownName

    init(key: PublicHalf, name: ShownName) { (self.key, self.name) = (key.bytes, name) }
}
